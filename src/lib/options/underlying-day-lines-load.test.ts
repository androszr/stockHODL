import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

const h = vi.hoisted(() => ({
  selects: [] as unknown[],
  loadIntradayCandles: vi.fn(),
  getPriorClosesBySymbol: vi.fn(),
  loadSplits: vi.fn(),
  getCalendarOverrides: vi.fn(),
  getDailyCloses: vi.fn(),
  fetchMarketStatusBestEffort: vi.fn(),
}));

vi.mock('server-only', () => ({}));
vi.mock('@/lib/db', () => ({
  // Each select().from().where() consumes the next queued result; a queued
  // Error rejects.
  db: {
    select: () => ({
      from: () => ({
        where: () => {
          const next = h.selects.shift();
          return next instanceof Error ? Promise.reject(next) : Promise.resolve(next ?? []);
        },
      }),
    }),
  },
  optionPositions: { underlying: 'underlying', expirationDate: 'expirationDate', userId: 'userId' },
  instruments: { id: 'id', symbol: 'symbol' },
}));
vi.mock('@/lib/holdings/live-view', () => ({
  fetchMarketStatusBestEffort: h.fetchMarketStatusBestEffort,
}));
vi.mock('@/lib/history/portfolio-series', () => ({
  loadIntradayCandles: h.loadIntradayCandles,
  MAX_INTRADAY_SYMBOLS: 60,
}));
vi.mock('@/lib/history/prior-closes', () => ({
  getPriorClosesBySymbol: h.getPriorClosesBySymbol,
}));
vi.mock('@/lib/splits/store', () => ({ loadSplits: h.loadSplits }));
vi.mock('@/lib/market-data/massive', () => ({
  massiveProvider: {
    delaySeconds: 900,
    getCalendarOverrides: h.getCalendarOverrides,
    getDailyCloses: h.getDailyCloses,
  },
}));

import { loadOptionUnderlyingDayLines } from './underlying-day-lines-load';

function candle(t: number, close: string) {
  return { t, open: close, high: close, low: close, close, volume: '1' };
}

// Wed 2026-12-02, 10:00 ET (EST) for the bars; "now" is that evening.
const BAR_T = Date.UTC(2026, 11, 2, 15, 0);
const NOW = Date.UTC(2026, 11, 2, 23, 30);
// The previous session's daily bar.
const PRIOR_DAY = Date.UTC(2026, 11, 1, 17, 0);

const lot = (underlying: string, expirationDate = '2026-12-18') => ({ underlying, expirationDate });

function bars(...symbols: string[]) {
  return new Map(symbols.map((symbol) => [symbol, [candle(BAR_T, '101')]]));
}

beforeEach(() => {
  vi.clearAllMocks();
  h.selects.length = 0;
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(NOW);
  vi.spyOn(console, 'error').mockImplementation(() => {});
  h.getCalendarOverrides.mockResolvedValue([]);
  h.loadSplits.mockResolvedValue(new Map());
  h.getPriorClosesBySymbol.mockResolvedValue(new Map());
  h.getDailyCloses.mockResolvedValue([candle(PRIOR_DAY, '100')]);
  h.fetchMarketStatusBestEffort.mockResolvedValue({ status: 'closed' });
  h.loadIntradayCandles.mockResolvedValue(bars('AAPL', 'MSFT'));
});

afterEach(() => {
  vi.useRealTimers();
});

describe('loadOptionUnderlyingDayLines', () => {
  it('draws one line per underlying, keyed by symbol', async () => {
    h.selects.push([lot('AAPL'), lot('AAPL', '2027-01-15'), lot('MSFT')], []);
    h.getPriorClosesBySymbol.mockResolvedValue(
      new Map([
        ['AAPL', '100'],
        ['MSFT', '100'],
      ]),
    );
    const payload = (await loadOptionUnderlyingDayLines('user-1'))!;
    expect(payload.sessionDate).toBe('2026-12-02');
    expect(payload.lines.map((l) => l.instrumentId)).toEqual(['AAPL', 'MSFT']);
    expect(payload.lines.every((l) => l.state === 'ok')).toBe(true);
    expect(h.getPriorClosesBySymbol).toHaveBeenCalledWith(['AAPL', 'MSFT'], '2026-12-02');
  });

  it('answers the empty payload with no vendor call for an expired-only book', async () => {
    h.selects.push([lot('AAPL', '2026-12-01')]);
    const payload = await loadOptionUnderlyingDayLines('user-1');
    expect(payload?.lines).toEqual([]);
    expect(payload?.sessionDate).toBeNull();
    expect(h.loadIntradayCandles).not.toHaveBeenCalled();
  });

  it('answers the empty payload for no rows', async () => {
    h.selects.push([]);
    const payload = await loadOptionUnderlyingDayLines('user-1');
    expect(payload?.lines).toEqual([]);
    expect(h.loadIntradayCandles).not.toHaveBeenCalled();
  });

  it('asks the vendor for nothing past the intraday bound', async () => {
    h.selects.push(Array.from({ length: 61 }, (_, i) => lot(`S${i}`)));
    const payload = await loadOptionUnderlyingDayLines('user-1');
    expect(h.loadIntradayCandles).not.toHaveBeenCalled();
    expect(payload?.lines).toEqual([]);
  });

  it('answers null when no underlying printed a bar', async () => {
    h.selects.push([lot('AAPL')]);
    h.loadIntradayCandles.mockResolvedValue(new Map([['AAPL', []]]));
    await expect(loadOptionUnderlyingDayLines('user-1')).resolves.toBeNull();
  });

  it('does not ask for daily bars of a symbol with a stored close', async () => {
    h.selects.push([lot('AAPL')], []);
    h.loadIntradayCandles.mockResolvedValue(bars('AAPL'));
    h.getPriorClosesBySymbol.mockResolvedValue(new Map([['AAPL', '100']]));
    await loadOptionUnderlyingDayLines('user-1');
    expect(h.getDailyCloses).not.toHaveBeenCalled();
  });

  it('falls back to the daily bar before the charted date', async () => {
    h.selects.push([lot('KO')], []);
    h.loadIntradayCandles.mockResolvedValue(bars('KO'));
    const payload = (await loadOptionUnderlyingDayLines('user-1'))!;
    expect(h.getDailyCloses).toHaveBeenCalledExactlyOnceWith('KO', '2026-11-22', '2026-12-01');
    expect(payload.lines[0].state).toBe('ok');
    expect(payload.lines[0].baselineText).toContain('100');
    expect(payload.lines[0].points[0].pct).toBe('1.00000000');
  });

  it('marks only the symbol whose daily bars failed as no_baseline', async () => {
    h.selects.push([lot('PEP'), lot('MSFT')], []);
    h.loadIntradayCandles.mockResolvedValue(bars('PEP', 'MSFT'));
    h.getPriorClosesBySymbol.mockResolvedValue(new Map([['MSFT', '100']]));
    h.getDailyCloses.mockRejectedValue(new Error('vendor down'));
    const payload = (await loadOptionUnderlyingDayLines('user-1'))!;
    expect(payload.lines.map((l) => [l.instrumentId, l.state])).toEqual([
      ['PEP', 'no_baseline'],
      ['MSFT', 'ok'],
    ]);
  });

  it('still answers, via the fallback, when the stored-close read rejects', async () => {
    h.selects.push([lot('JNJ')], []);
    h.loadIntradayCandles.mockResolvedValue(bars('JNJ'));
    h.getPriorClosesBySymbol.mockRejectedValue(new Error('db down'));
    const payload = (await loadOptionUnderlyingDayLines('user-1'))!;
    expect(payload.lines[0].state).toBe('ok');
  });

  it('withholds a line whose underlying split on the charted day', async () => {
    h.selects.push([lot('AAPL')], [{ id: 'inst-1', symbol: 'AAPL' }]);
    h.loadIntradayCandles.mockResolvedValue(bars('AAPL'));
    h.getPriorClosesBySymbol.mockResolvedValue(new Map([['AAPL', '100']]));
    h.loadSplits.mockResolvedValue(new Map([['inst-1', [{ executionDate: '2026-12-02' }]]]));
    const payload = (await loadOptionUnderlyingDayLines('user-1'))!;
    expect(h.loadSplits).toHaveBeenCalledWith(['inst-1']);
    expect(payload.lines[0].state).toBe('split');
  });

  it('answers null when the option read rejects', async () => {
    h.selects.push(new Error('boom'));
    await expect(loadOptionUnderlyingDayLines('user-1')).resolves.toBeNull();
  });

  it('fetches a completed day daily bar only once per symbol and date', async () => {
    h.loadIntradayCandles.mockResolvedValue(bars('XOM'));
    h.selects.push([lot('XOM')], [], [lot('XOM')], []);
    await loadOptionUnderlyingDayLines('user-1');
    await loadOptionUnderlyingDayLines('user-1');
    expect(h.getDailyCloses).toHaveBeenCalledTimes(1);
  });
});
