import { describe, expect, it } from 'vitest';

import { dec } from '@/lib/money';
import { monthSessions } from '@/lib/performance/calendar';
import { composePerformanceMonth, type DayContributions } from '@/lib/performance/compose';
import { computeOptionContributions, computeStockContributions } from '@/lib/performance/compute';
import type { OptionPositionRow } from '@/lib/options/options-payload';
import type { EngineTransaction } from '@/lib/position-engine';

import { performanceMonthQuerySchema, performanceMonthResponseSchema } from './performance';

const NOW = Date.parse('2026-11-30T23:00:00Z');

function txOf(id: string, symbol: string): EngineTransaction {
  return {
    id: `tx-${id}`,
    instrumentId: id,
    symbol,
    displayName: symbol,
    currency: 'USD',
    side: 'buy',
    quantity: '3',
    price: '10',
    fees: '0',
    fxRateToBase: '4',
    tradeDate: '2026-10-01',
    createdAt: new Date('2026-10-01T00:00:00Z'),
  };
}

const lot: OptionPositionRow = {
  id: 'l1',
  ticker: 'O:AAPL261231C00200000',
  underlying: 'AAPL',
  contractType: 'call',
  strikePrice: '200',
  expirationDate: '2026-12-31',
  sharesPerContract: '100',
  quantity: '1',
  entryPrice: '1',
  tradeDate: '2026-10-01',
  fees: '0',
};

function build() {
  const days = monthSessions('2026-11', [{ date: '2026-11-26', status: 'closed' }], NOW);
  const txs = [txOf('a', 'AAA'), txOf('b', 'BBB'), txOf('c', 'CCC')];
  const closes = new Map(
    ['a', 'b', 'c'].map((id, i) => [
      id,
      new Map(days.map((d, n) => [d.day, `${10 + ((n * 7 + i * 3) % 11) / 8 + 0.00123 * n}`])),
    ]),
  );
  const fx = new Map([['USD', new Map(days.map((d) => [d.day, '3.9876']))]]);
  const valuations = new Map([
    [
      lot.ticker,
      days.map((d, n) => ({ asOf: d.day, close: `${1 + n * 0.0137}`, source: n % 2 ? ('mark' as const) : ('close' as const) })),
    ],
  ]);
  const perDay = new Map<string, DayContributions>();
  days.forEach((d, n) => {
    const prev = days[n - 1];
    if (d.status !== 'session' || !prev) return;
    perDay.set(d.day, {
      stocks: computeStockContributions({
        txs,
        dayISO: d.day,
        prevSessionISO: d.day === '2026-11-27' ? '2026-11-25' : prev.day,
        closesByInstrument: closes,
        fxByCurrency: fx,
      }),
      options: computeOptionContributions({
        lots: [lot],
        dayISO: d.day,
        prevSessionISO: d.day === '2026-11-27' ? '2026-11-25' : prev.day,
        valuations,
        fxUsd: '3.9876',
      }),
    });
  });
  return composePerformanceMonth({
    month: '2026-11',
    days,
    perDay,
    earliestMonth: '2026-10',
    latestMonth: '2026-11',
    todayNY: '2026-11-30',
  });
}

describe('performance contract', () => {
  const result = build();

  it('parses the real compose output', () => {
    expect(() => performanceMonthResponseSchema.parse(result)).not.toThrow();
  });

  it('adds contributors up to each day exactly, per kind', () => {
    const priced = result.days.filter((d) => d.stocks !== null);
    expect(priced.length).toBeGreaterThan(10);
    for (const day of result.days) {
      const sum = (kind: 'stock' | 'option') =>
        day.contributors
          .filter((c) => c.kind === kind && c.figure !== null)
          .reduce((acc, c) => acc.plus(dec(c.figure?.raw ?? '0')), dec(0));
      if (day.stocks) expect(sum('stock').toFixed(2)).toBe(day.stocks.raw);
      if (day.options) expect(sum('option').toFixed(2)).toBe(day.options.raw);
      if (day.both) {
        expect(dec(day.stocks?.raw ?? '0').plus(dec(day.options?.raw ?? '0')).toFixed(2)).toBe(day.both.raw);
      }
    }
  });

  it('adds days up to the month exactly, per mode', () => {
    for (const mode of ['stocks', 'options', 'both'] as const) {
      const total = result.days.reduce((acc, d) => acc.plus(dec(d[mode]?.raw ?? '0')), dec(0));
      expect(total.toFixed(2)).toBe(result.totals[mode]?.raw);
    }
  });

  it('flags a day that used an option estimate', () => {
    expect(result.days.some((d) => d.options?.estimated)).toBe(true);
    expect(result.days.every((d) => d.stocks?.estimated !== true)).toBe(true);
  });

  it('accepts a month query and rejects malformed ones', () => {
    expect(performanceMonthQuerySchema.safeParse({ month: '2026-11' }).success).toBe(true);
    expect(performanceMonthQuerySchema.safeParse({}).success).toBe(true);
    for (const bad of ['2026-13', '202611', '2026-11-01', '2026-00']) {
      expect(performanceMonthQuerySchema.safeParse({ month: bad }).success).toBe(false);
    }
  });
});
