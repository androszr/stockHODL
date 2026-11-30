import { beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('server-only', () => ({}));

import type { OptionPositionRow } from '@/lib/options/options-payload';
import type { EngineTransaction } from '@/lib/position-engine';

import { getPerformanceMonth, invalidatePerformanceMemo, type PerformanceDeps } from './month';

// Wed 2026-11-18 after the close (EST: 18:00 NY = 23:00Z).
const NOW = Date.parse('2026-11-18T23:00:00Z');

const buy: EngineTransaction = {
  id: 'tx-1',
  instrumentId: 'i-aapl',
  symbol: 'AAPL',
  displayName: 'Apple',
  currency: 'USD',
  side: 'buy',
  quantity: '10',
  price: '100',
  fees: '0',
  fxRateToBase: '4',
  tradeDate: '2026-10-20',
  createdAt: new Date('2026-10-20T12:00:00Z'),
};

function deps(over: Partial<PerformanceDeps> = {}): PerformanceDeps & { calls: { closes: number } } {
  const calls = { closes: 0 };
  return {
    calls,
    readOverrides: async () => [],
    loadTransactions: async () => [buy],
    loadOptionLots: async () => [] as OptionPositionRow[],
    loadCloses: async () => {
      calls.closes += 1;
      return new Map([
        [
          'i-aapl',
          new Map([
            ['2026-11-16', '100'],
            ['2026-11-17', '102'],
            ['2026-11-18', '101'],
          ]),
        ],
      ]);
    },
    loadFx: async () =>
      new Map([
        ['2026-11-16', '4'],
        ['2026-11-17', '4'],
        ['2026-11-18', '4'],
      ]),
    loadValuations: async () => new Map(),
    ...over,
  };
}

beforeEach(() => invalidatePerformanceMemo('u1'));

describe('getPerformanceMonth', () => {
  it('composes a month from the loaders', async () => {
    const result = await getPerformanceMonth('u1', undefined, { deps: deps(), nowMs: NOW });
    expect(result.month).toBe('2026-11');
    expect(result.label).toBe('November 2026');
    expect(result.earliestMonth).toBe('2026-10');
    expect(result.latestMonth).toBe('2026-11');
    const day17 = result.days.find((d) => d.day === '2026-11-17');
    const day18 = result.days.find((d) => d.day === '2026-11-18');
    expect(day17?.stocks?.raw).toBe('80.00'); // 10 * 2 * 4
    expect(day18?.stocks?.raw).toBe('-40.00');
    expect(result.totals.stocks?.raw).toBe('40.00');
    expect(result.totals.both?.raw).toBe('40.00');
    expect(result.days.find((d) => d.day === '2026-11-19')?.status).toBe('future');
    expect(result.days.find((d) => d.day === '2026-11-19')?.stocks).toBeNull();
  });

  it('names a day with no closing price instead of zeroing it', async () => {
    const result = await getPerformanceMonth('u1', undefined, { deps: deps(), nowMs: NOW });
    const day = result.days.find((d) => d.day === '2026-11-10');
    expect(day?.stocks).toBeNull();
    expect(day?.missing).toEqual(['AAPL']);
  });

  it('serves a repeat inside a minute from the memo and recomputes after', async () => {
    const d = deps();
    await getPerformanceMonth('u1', undefined, { deps: d, nowMs: NOW });
    await getPerformanceMonth('u1', undefined, { deps: d, nowMs: NOW + 30_000 });
    expect(d.calls.closes).toBe(1);
    await getPerformanceMonth('u1', undefined, { deps: d, nowMs: NOW + 61_000 });
    expect(d.calls.closes).toBe(2);
  });

  it('drops the memo on invalidation', async () => {
    const d = deps();
    await getPerformanceMonth('u1', undefined, { deps: d, nowMs: NOW });
    invalidatePerformanceMemo('u1');
    await getPerformanceMonth('u1', undefined, { deps: d, nowMs: NOW + 1000 });
    expect(d.calls.closes).toBe(2);
  });

  it('asks for closes only of instruments held or traded in the window', async () => {
    const seen: string[][] = [];
    const sold = { ...buy, id: 'tx-old', instrumentId: 'i-old', symbol: 'OLD', tradeDate: '2026-01-05' };
    const closed = { ...sold, id: 'tx-old2', side: 'sell' as const, tradeDate: '2026-02-05' };
    const d = deps({
      loadTransactions: async () => [sold, closed, buy],
      loadCloses: async (refs) => {
        seen.push(refs.map((r) => r.symbol));
        return new Map();
      },
    });
    await getPerformanceMonth('u1', undefined, { deps: d, nowMs: NOW });
    expect(seen).toEqual([['AAPL']]);
  });

  it('shows an empty ledger as dashes with no bounds', async () => {
    const result = await getPerformanceMonth('u1', undefined, {
      deps: deps({ loadTransactions: async () => [] }),
      nowMs: NOW,
    });
    expect(result.earliestMonth).toBeNull();
    expect(result.days.every((d) => d.both === null)).toBe(true);
    expect(result.tradingDays).toBe(21);
  });
});
