import { describe, expect, it } from 'vitest';

import { dec } from '@/lib/money';

import { composePerformanceMonth, figureOf } from './compose';

const days = [
  { day: '2026-11-03', weekday: 2 as const, status: 'session' as const },
  { day: '2026-11-04', weekday: 3 as const, status: 'session' as const },
];
const stock = (symbol: string, amount: string | null) => ({
  instrumentId: symbol,
  symbol,
  displayName: symbol,
  amountPLN: amount === null ? null : dec(amount),
  priced: amount === null ? ('missing' as const) : ('close' as const),
});
const option = {
  key: 'o',
  label: 'OPT',
  quantity: '1',
  amountUSD: dec('2'),
  amountPLN: dec('8'),
  priced: 'close' as const,
};

describe('composePerformanceMonth partial flags', () => {
  const result = composePerformanceMonth({
    month: '2026-11',
    days,
    perDay: new Map([
      ['2026-11-03', { stocks: [stock('AAA', null)], options: [option] }],
      ['2026-11-04', { stocks: [stock('AAA', '5')], options: [] }],
    ]),
    earliestMonth: '2026-10',
    latestMonth: '2026-11',
    todayNY: '2026-11-30',
  });

  it('marks both partial when every stock of a day is unpriced', () => {
    expect(result.days[0]?.stocks).toBeNull();
    expect(result.days[0]?.both?.partial).toBe(true);
    expect(result.days[0]?.both?.raw).toBe('8.00');
  });

  it('carries the partial flag into the month totals', () => {
    expect(result.totals.stocks?.partial).toBe(true);
    expect(result.totals.both?.partial).toBe(true);
    expect(result.totals.options?.partial).toBe(false);
  });
});

describe('compact figure sign', () => {
  it('keeps the direction on a move under half a złoty', () => {
    expect(figureOf({ pln: dec('0.40'), usd: null, partial: false, estimated: false }).compact).toBe('+0');
    expect(figureOf({ pln: dec('-0.40'), usd: null, partial: false, estimated: false }).compact).toMatch(/^[-−]0$/);
    expect(figureOf({ pln: dec('0'), usd: null, partial: false, estimated: false }).compact).toBe('0');
  });
});
