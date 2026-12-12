import { describe, expect, it } from 'vitest';

import { buildHoldingDayLines } from '@/lib/holdings/day-lines';
import type { Candle } from '@/lib/market-data/provider';

import { holdingsDayLinesSchema } from './holdings-day-lines';

/**
 * Anti-drift: a REAL builder output through the schema, strictly, so a field
 * the builder gains without the schema (or the reverse) fails here.
 */

const AAPL = '11111111-1111-4111-8111-111111111111';
const BMW = '22222222-2222-4222-8222-222222222222';

function bar(t: number, close: string): Candle {
  return { t, open: close, high: close, low: close, close, volume: '1' };
}

// Wed 2026-12-02 EST: 04:00 ET = 09:00Z.
const PRE = Date.UTC(2026, 11, 2, 12, 0);
const REG = Date.UTC(2026, 11, 2, 15, 0);
const POST = Date.UTC(2026, 11, 2, 22, 0);

function build() {
  return buildHoldingDayLines({
    instruments: [
      { instrumentId: AAPL, symbol: 'AAPL', currency: 'USD' },
      { instrumentId: BMW, symbol: 'BMW', currency: 'EUR' },
    ],
    candles: new Map([[AAPL, [bar(PRE, '99'), bar(REG, '101.5'), bar(POST, '100.25')]]]),
    priorCloses: new Map([['AAPL', '100']]),
    vendorPrevCloses: new Map(),
    splitDates: new Map(),
    overrides: [],
    nowMs: Date.UTC(2026, 11, 2, 22, 30),
    marketStatus: 'late_trading',
    delaySeconds: 900,
  });
}

describe('holdingsDayLinesSchema', () => {
  it('accepts a real builder output strictly', () => {
    const payload = build();
    const result = holdingsDayLinesSchema.strict().safeParse(payload);
    expect(result.success).toBe(true);
    expect(payload.lines[0].state).toBe('ok');
    expect(payload.lines[1].state).toBe('unsupported');
  });

  it('carries no number except instants and the delay', () => {
    const payload = build();
    const numbers: string[] = [];
    const walk = (value: unknown, path: string) => {
      if (typeof value === 'number') numbers.push(path);
      else if (Array.isArray(value)) value.forEach((v, i) => walk(v, `${path}[${i}]`));
      else if (value && typeof value === 'object') {
        for (const [k, v] of Object.entries(value)) walk(v, `${path}.${k}`);
      }
    };
    walk(payload, '$');
    const allowed = /\.(t|earlyOpenMs|regularOpenMs|regularCloseMs|lateCloseMs|delaySeconds)$/;
    expect(numbers.filter((p) => !allowed.test(p))).toEqual([]);
  });
  it('carries price, baseline and currency from the real builder through the strict schema', () => {
    const payload = build();
    const line = payload.lines[0];
    expect(line.baseline).toBe('100.00000000');
    expect(line.currency).toBe('USD');
    expect(line.points.every((p) => typeof p.price === 'string')).toBe(true);
    expect(holdingsDayLinesSchema.strict().safeParse(payload).success).toBe(true);
  });

  it('still parses today\'s shape with no price, baseline or currency', () => {
    const payload = build();
    const old = structuredClone(payload) as Record<string, unknown> & {
      lines: Array<Record<string, unknown> & { points: Array<Record<string, unknown>> }>;
    };
    for (const line of old.lines) {
      delete line.baseline;
      delete line.currency;
      for (const point of line.points) delete point.price;
    }
    expect(holdingsDayLinesSchema.strict().safeParse(old).success).toBe(true);
  });
});
