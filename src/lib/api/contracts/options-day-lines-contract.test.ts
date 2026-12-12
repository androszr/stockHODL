import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

const h = vi.hoisted(() => ({
  selects: [] as unknown[],
  loadIntradayCandles: vi.fn(),
  getPriorClosesBySymbol: vi.fn(),
  loadSplits: vi.fn(),
}));

vi.mock('server-only', () => ({}));
vi.mock('@/lib/db', () => ({
  db: {
    select: () => ({
      from: () => ({ where: () => Promise.resolve(h.selects.shift() ?? []) }),
    }),
  },
  optionPositions: {},
  instruments: {},
}));
vi.mock('@/lib/holdings/live-view', () => ({
  fetchMarketStatusBestEffort: async () => ({ status: 'late_trading' }),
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
    getCalendarOverrides: async () => [],
    getDailyCloses: async () => [],
  },
}));

import { loadOptionUnderlyingDayLines } from '@/lib/options/underlying-day-lines-load';

import { holdingsDayLinesSchema } from './holdings-day-lines';

function bar(t: number, close: string) {
  return { t, open: close, high: close, low: close, close, volume: '1' };
}

const REG = Date.UTC(2026, 11, 2, 15, 0);

beforeEach(() => {
  h.selects.length = 0;
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(Date.UTC(2026, 11, 2, 22, 30));
  h.loadSplits.mockResolvedValue(new Map());
  h.getPriorClosesBySymbol.mockResolvedValue(new Map([['AAPL', '100']]));
  h.loadIntradayCandles.mockResolvedValue(
    new Map([
      ['AAPL', [bar(REG, '101.5')]],
      ['MSFT', [bar(REG, '99')]],
    ]),
  );
});

afterEach(() => vi.useRealTimers());

describe('options-day payload', () => {
  it('parses strictly through holdingsDayLinesSchema', async () => {
    h.selects.push(
      [
        { underlying: 'AAPL', expirationDate: '2026-12-18' },
        { underlying: 'MSFT', expirationDate: '2026-12-18' },
      ],
      [],
    );
    const payload = await loadOptionUnderlyingDayLines('user-1');
    expect(holdingsDayLinesSchema.strict().safeParse(payload).success).toBe(true);
  });

  it('keys every line by an underlying symbol from the fixture', async () => {
    h.selects.push(
      [
        { underlying: 'AAPL', expirationDate: '2026-12-18' },
        { underlying: 'MSFT', expirationDate: '2026-12-18' },
      ],
      [],
    );
    const payload = (await loadOptionUnderlyingDayLines('user-1'))!;
    expect(payload.lines.map((l) => l.instrumentId)).toEqual(['AAPL', 'MSFT']);
  });
});
