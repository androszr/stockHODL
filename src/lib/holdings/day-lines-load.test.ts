import { beforeEach, describe, expect, it, vi } from 'vitest';

const h = vi.hoisted(() => ({
  loadHoldingsInputs: vi.fn(),
  loadIntradayCandles: vi.fn(),
  getPriorClosesBySymbol: vi.fn(),
  loadSplits: vi.fn(),
  getCalendarOverrides: vi.fn(),
}));

vi.mock('server-only', () => ({}));
vi.mock('./live-view', () => ({ loadHoldingsInputs: h.loadHoldingsInputs }));
vi.mock('@/lib/history/portfolio-series', () => ({
  loadIntradayCandles: h.loadIntradayCandles,
  MAX_INTRADAY_SYMBOLS: 60,
}));
vi.mock('@/lib/history/prior-closes', () => ({
  getPriorClosesBySymbol: h.getPriorClosesBySymbol,
}));
vi.mock('@/lib/splits/store', () => ({ loadSplits: h.loadSplits }));
vi.mock('@/lib/market-data/massive', () => ({
  massiveProvider: { delaySeconds: 900, getCalendarOverrides: h.getCalendarOverrides },
}));

import { loadHoldingDayLines } from './day-lines-load';

const A = '11111111-1111-4111-8111-111111111111';
const B = '22222222-2222-4222-8222-222222222222';

function row(instrumentId: string, symbol: string, side: 'buy' | 'sell', quantity: string, n = 0) {
  return {
    id: `t-${instrumentId}-${side}-${n}`,
    instrumentId,
    symbol,
    displayName: symbol,
    currency: 'USD',
    side,
    quantity,
    price: '100',
    fees: '0',
    fxRateToBase: '4',
    tradeDate: `2026-01-0${n + 1}`,
    createdAt: new Date(Date.UTC(2026, 0, n + 1)),
    portfolioId: 'p1',
    portfolioName: 'Main',
  };
}

function loaded(rows: ReturnType<typeof row>[], status = 'closed') {
  return {
    rows,
    inputs: { market: { status } },
    quotes: new Map([['AAPL', { prevClose: '100' }]]),
  };
}

function candle(t: number, close: string) {
  return { t, open: close, high: close, low: close, close, volume: '1' };
}

// Most recent weekday bars: a fixed Wednesday 10:00 ET (EST).
const BAR_T = Date.UTC(2026, 11, 2, 15, 0);

beforeEach(() => {
  vi.clearAllMocks();
  vi.spyOn(console, 'error').mockImplementation(() => {});
  h.getCalendarOverrides.mockResolvedValue([]);
  h.loadSplits.mockResolvedValue(new Map());
  h.getPriorClosesBySymbol.mockResolvedValue(new Map([['AAPL', '100']]));
  h.loadIntradayCandles.mockResolvedValue(new Map([[A, [candle(BAR_T, '101')]]]));
  h.loadHoldingsInputs.mockResolvedValue(loaded([row(A, 'AAPL', 'buy', '5')]));
});

describe('loadHoldingDayLines', () => {
  it('wires the loaders into one payload', async () => {
    const payload = (await loadHoldingDayLines('user-1'))!;
    expect(h.loadHoldingsInputs).toHaveBeenCalledExactlyOnceWith('user-1');
    expect(h.getPriorClosesBySymbol).toHaveBeenCalledWith(['AAPL'], '2026-12-02');
    expect(payload.sessionDate).toBe('2026-12-02');
    expect(payload.delaySeconds).toBe(900);
    expect(payload.lines).toHaveLength(1);
    expect(payload.lines[0].state).toBe('ok');
    expect(payload.lines[0].points[0].pct).toBe('1.00000000');
  });

  it('still answers when the prior-close read rejects', async () => {
    h.getPriorClosesBySymbol.mockRejectedValue(new Error('db down'));
    const payload = (await loadHoldingDayLines('user-1'))!;
    expect(payload.lines[0].state).toBe('no_baseline');
  });

  it('answers null, not an empty success, when the holdings read rejects', async () => {
    h.loadHoldingsInputs.mockRejectedValue(new Error('boom'));
    await expect(loadHoldingDayLines('user-1')).resolves.toBeNull();
  });

  it('answers null when every intraday fetch came back empty', async () => {
    h.loadIntradayCandles.mockResolvedValue(new Map([[A, []]]));
    await expect(loadHoldingDayLines('user-1')).resolves.toBeNull();
  });

  it('asks the vendor for nothing past the intraday bound', async () => {
    const many = Array.from({ length: 61 }, (_, i) => {
      const id = `00000000-0000-4000-8000-${String(i).padStart(12, '0')}`;
      return row(id, `S${i}`, 'buy', '1');
    });
    h.loadHoldingsInputs.mockResolvedValue(loaded(many));
    const payload = await loadHoldingDayLines('user-1');
    expect(h.loadIntradayCandles).not.toHaveBeenCalled();
    expect(payload?.lines).toEqual([]);
  });

  it('does not ask for a fully sold position', async () => {
    h.loadHoldingsInputs.mockResolvedValue(
      loaded([
        row(A, 'AAPL', 'buy', '5'),
        row(B, 'MSFT', 'buy', '3', 0),
        row(B, 'MSFT', 'sell', '3', 1),
      ]),
    );
    const payload = (await loadHoldingDayLines('user-1'))!;
    const asked = h.loadIntradayCandles.mock.calls[0][0].map((i: { id: string }) => i.id);
    expect(asked).toEqual([A]);
    expect(payload.lines.map((l) => l.instrumentId)).toEqual([A]);
  });
});
