import { describe, expect, it } from 'vitest';

import type { CalendarOverride } from '@/lib/market-data/market-clock';
import type { Candle } from '@/lib/market-data/provider';
import { dec } from '@/lib/money';

import {
  buildHoldingDayLines,
  chartedSessionDate,
  ROW_DAY_LINE_MAX_POINTS,
  type DayLineInput,
} from './day-lines';

/**
 * Fixed instants, no clock reads. December is EST (UTC-5): an ET wall time is
 * `h + 5` in UTC. D = Wed 2026-12-02, D-1 = Tue 2026-12-01.
 */

const A = '11111111-1111-4111-8111-111111111111';
const B = '22222222-2222-4222-8222-222222222222';
const C = '33333333-3333-4333-8333-333333333333';

const AAPL = { instrumentId: A, symbol: 'AAPL', currency: 'USD' };
const MSFT = { instrumentId: B, symbol: 'MSFT', currency: 'USD' };
const SAP = { instrumentId: C, symbol: 'SAP', currency: 'EUR' };

/** ET wall time on a December date → epoch ms. */
function et(day: number, hour: number, minute = 0): number {
  return Date.UTC(2026, 11, day, hour + 5, minute);
}

function bar(t: number, close: string): Candle {
  return { t, open: close, high: close, low: close, close, volume: '1' };
}

function build(overrides: Partial<DayLineInput> = {}) {
  return buildHoldingDayLines({
    instruments: [AAPL],
    candles: new Map(),
    priorCloses: new Map([['AAPL', '100']]),
    vendorPrevCloses: new Map(),
    splitDates: new Map(),
    overrides: [],
    nowMs: et(2, 12),
    marketStatus: 'open',
    delaySeconds: 900,
    ...overrides,
  });
}

describe('buildHoldingDayLines', () => {
  it('drops overnight bars and never tags them pre/post (1)', () => {
    const payload = build({
      candles: new Map([
        [A, [bar(et(1, 10), '100'), bar(et(1, 20, 30), '105'), bar(et(2, 2), '106')]],
      ]),
      nowMs: et(2, 2, 30),
      marketStatus: 'closed',
    });
    expect(payload.sessionDate).toBe('2026-12-01');
    const line = payload.lines[0];
    expect(line.points).toHaveLength(1);
    expect(line.points.some((p) => p.phase !== undefined)).toBe(false);
  });

  it('at 02:00 ET with only overnight bars on D, charts D-1 and is not live (2)', () => {
    const payload = build({
      candles: new Map([[A, [bar(et(1, 15), '101'), bar(et(2, 2), '110'), bar(et(2, 3, 30), '111')]]]),
      nowMs: et(2, 2, 30),
      marketStatus: 'closed',
    });
    expect(payload.sessionDate).toBe('2026-12-01');
    expect(payload.live).toBe(false);
  });

  it('shares one date: a quiet stock is no_trades with its baseline text (3)', () => {
    const payload = build({
      instruments: [AAPL, MSFT],
      candles: new Map([
        [A, [bar(et(2, 8), '101')]],
        [B, [bar(et(1, 11), '200')]],
      ]),
      priorCloses: new Map([
        ['AAPL', '100'],
        ['MSFT', '199'],
      ]),
    });
    expect(payload.sessionDate).toBe('2026-12-02');
    expect(payload.lines[0].state).toBe('ok');
    expect(payload.lines[1].state).toBe('no_trades');
    expect(payload.lines[1].baselineText).toContain('199,00');
    expect(payload.lines[1].points).toEqual([]);
  });

  it('measures exact percents from the stored prior close (4)', () => {
    const up = build({ candles: new Map([[A, [bar(et(2, 10), '101.5')]]]) });
    expect(up.lines[0].points[0].pct).toBe('1.50000000');
    const down = build({
      candles: new Map([[A, [bar(et(2, 10), '99')]]]),
    });
    expect(down.lines[0].points[0].pct).toBe('-1.00000000');
    expect(down.lines[0].baselineText).toContain('100,00');
  });

  it('falls back to the vendor prevClose only for today while live (5)', () => {
    const candles = new Map([[A, [bar(et(2, 10), '101')]]]);
    const vendorPrevCloses = new Map<string, string | null>([['AAPL', '100']]);
    const open = build({ candles, priorCloses: new Map(), vendorPrevCloses });
    expect(open.lines[0].state).toBe('ok');
    const closed = build({
      candles,
      priorCloses: new Map(),
      vendorPrevCloses,
      marketStatus: 'closed',
    });
    expect(closed.lines[0].state).toBe('no_baseline');
    const notToday = build({
      candles,
      priorCloses: new Map(),
      vendorPrevCloses,
      nowMs: et(3, 12),
    });
    expect(notToday.lines[0].state).toBe('no_baseline');
  });

  it('a zero baseline is no_baseline with no points and no "0" (6)', () => {
    const payload = build({
      candles: new Map([[A, [bar(et(2, 10), '101')]]]),
      priorCloses: new Map([['AAPL', '0']]),
    });
    expect(payload.lines[0].state).toBe('no_baseline');
    expect(payload.lines[0].points).toEqual([]);
    expect(JSON.stringify(payload)).not.toContain('"0"');
  });

  it('withholds a split on the charted day, not one the day before (7)', () => {
    const candles = new Map([[A, [bar(et(2, 10), '101')]]]);
    const onD = build({ candles, splitDates: new Map([[A, new Set(['2026-12-02'])]]) });
    expect(onD.lines[0].state).toBe('split');
    expect(onD.lines[0].points).toEqual([]);
    const before = build({ candles, splitDates: new Map([[A, new Set(['2026-12-01'])]]) });
    expect(before.lines[0].state).toBe('ok');
  });

  it('marks a non-USD instrument unsupported (8)', () => {
    const payload = build({
      instruments: [SAP],
      candles: new Map([[C, [bar(et(2, 10), '100')]]]),
    });
    expect(payload.lines[0].state).toBe('unsupported');
    expect(payload.sessionDate).toBeNull();
  });

  it('tags pre and post and leaves the regular session bare (9)', () => {
    const payload = build({
      candles: new Map([
        [A, [bar(et(2, 8), '100.5'), bar(et(2, 10), '101'), bar(et(2, 17), '101.5')]],
      ]),
    });
    expect(payload.lines[0].points.map((p) => p.phase)).toEqual(['pre', undefined, 'post']);
  });

  it('handles an early close: after-hours to 17:00, later bars dropped (10)', () => {
    const halfDay: CalendarOverride = { date: '2026-12-24', status: 'early-close' };
    const t = (h: number, m = 0) => Date.UTC(2026, 11, 24, h + 5, m);
    const payload = build({
      overrides: [halfDay],
      candles: new Map([[A, [bar(t(10), '101'), bar(t(14), '102'), bar(t(17, 30), '103')]]]),
      nowMs: t(18),
      marketStatus: 'closed',
    });
    expect(payload.sessionDate).toBe('2026-12-24');
    expect(payload.lines[0].points.map((p) => p.phase)).toEqual([undefined, 'post']);
    expect(payload.window?.lateCloseMs).toBe(t(17));
    expect(payload.window?.regularCloseMs).toBe(t(13));
  });

  it('ignores bars on a holiday and charts the previous session (11)', () => {
    const holiday: CalendarOverride = { date: '2026-12-03', status: 'closed' };
    const payload = build({
      overrides: [holiday],
      candles: new Map([[A, [bar(et(2, 10), '101'), bar(et(3, 10), '150')]]]),
      nowMs: et(3, 12),
    });
    expect(payload.sessionDate).toBe('2026-12-02');
    expect(payload.live).toBe(false);
  });

  it('reads the extremes off the full series, before downsampling (12)', () => {
    const bars: Candle[] = [];
    for (let i = 0; i < 150; i++) bars.push(bar(et(2, 9, 30) + i * 300_000, '100'));
    // Two bars the every-nth sampler skips: find them from a flat run.
    const kept = new Set(
      build({ candles: new Map([[A, bars]]) }).lines[0].points.map((p) => p.t),
    );
    const skipped = bars.map((b, i) => (kept.has(b.t) ? -1 : i)).filter((i) => i > 0);
    expect(skipped.length).toBeGreaterThan(2);
    bars[skipped[0]] = bar(bars[skipped[0]].t, '90');
    bars[skipped[1]] = bar(bars[skipped[1]].t, '110');
    const line = build({ candles: new Map([[A, bars]]) }).lines[0];
    expect(line.lowPctText).toContain('10,00');
    expect(line.lowPctText?.startsWith('-') || line.lowPctText?.startsWith('−')).toBe(true);
    expect(line.highPctText).toContain('10,00');
    const pcts = line.points.map((p) => p.pct);
    expect(pcts).not.toContain('-10.00000000');
  });

  it('downsamples to at most the cap, keeping first and last (13)', () => {
    const bars: Candle[] = [];
    for (let i = 0; i < 190; i++) bars.push(bar(et(2, 4) + i * 300_000, String(100 + i / 100)));
    const line = build({ candles: new Map([[A, bars]]) }).lines[0];
    expect(line.points.length).toBeLessThanOrEqual(ROW_DAY_LINE_MAX_POINTS);
    expect(line.points[0].t).toBe(bars[0].t);
    expect(line.points[line.points.length - 1].t).toBe(bars[bars.length - 1].t);
  });

  it('derives direction and lastPhase from the last bar (14)', () => {
    const gain = build({
      candles: new Map([[A, [bar(et(2, 10), '99'), bar(et(2, 17), '102')]]]),
    }).lines[0];
    expect(gain.direction).toBe('gain');
    expect(gain.lastPhase).toBe('post');
    const loss = build({ candles: new Map([[A, [bar(et(2, 10), '98')]]]) }).lines[0];
    expect(loss.direction).toBe('loss');
    expect(loss.lastPhase).toBeNull();
    const flat = build({ candles: new Map([[A, [bar(et(2, 10), '100')]]]) }).lines[0];
    expect(flat.direction).toBe('neutral');
  });

  it('is live only in a running session on today (15)', () => {
    const candles = new Map([[A, [bar(et(2, 10), '101')]]]);
    for (const status of ['early_trading', 'open', 'late_trading'] as const) {
      expect(build({ candles, marketStatus: status }).live).toBe(true);
    }
    expect(build({ candles, marketStatus: 'closed' }).live).toBe(false);
    expect(build({ candles, marketStatus: 'unknown' }).live).toBe(false);
    expect(build({ candles, nowMs: et(3, 10) }).live).toBe(false);
  });

  it('answers an empty book with nothing (16)', () => {
    const payload = build({ instruments: [] });
    expect(payload).toEqual({
      sessionDate: null,
      live: false,
      window: null,
      delaySeconds: 900,
      lines: [],
    });
  });

  it('keeps output order and exposes the charted date to the loader', () => {
    const input = {
      instruments: [MSFT, AAPL],
      candles: new Map([[A, [bar(et(2, 10), '101')]]]),
      overrides: [],
    };
    expect(chartedSessionDate(input)).toBe('2026-12-02');
    const payload = build({ ...input, priorCloses: new Map([['AAPL', '100'], ['MSFT', '1']]) });
    expect(payload.lines.map((l) => l.instrumentId)).toEqual([B, A]);
  });
  describe('press-and-hold readout fields', () => {
    it('gives every ok point the close of its own bar', () => {
      const line = build({
        candles: new Map([[A, [bar(et(2, 10), '101.5'), bar(et(2, 11), '99')]]]),
      }).lines[0];
      expect(line.points.map((p) => p.price)).toEqual(['101.50000000', '99.00000000']);
    });

    it('keeps each point its own close after downsampling', () => {
      const bars: Candle[] = [];
      for (let i = 0; i < 190; i++) bars.push(bar(et(2, 4) + i * 300_000, String(100 + i / 100)));
      const closeAt = new Map(bars.map((b) => [b.t, b.close]));
      const line = build({ candles: new Map([[A, bars]]) }).lines[0];
      expect(line.points.length).toBeLessThanOrEqual(ROW_DAY_LINE_MAX_POINTS);
      for (const point of line.points) {
        expect(point.price).toBeDefined();
        expect(dec(point.price!).eq(dec(closeAt.get(point.t)!))).toBe(true);
      }
    });

    it('carries the baseline and currency on an ok line', () => {
      const line = build({ candles: new Map([[A, [bar(et(2, 10), '101')]]]) }).lines[0];
      expect(line.baseline).toBe('100.00000000');
      expect(line.currency).toBe('USD');
    });

    it('carries the baseline on a no_trades line that has one', () => {
      const line = build({
        instruments: [AAPL, MSFT],
        candles: new Map([
          [A, [bar(et(2, 8), '101')]],
          [B, [bar(et(1, 11), '200')]],
        ]),
        priorCloses: new Map([
          ['AAPL', '100'],
          ['MSFT', '199'],
        ]),
      }).lines[1];
      expect(line.state).toBe('no_trades');
      expect(line.baseline).toBe('199.00000000');
      expect(line.currency).toBe('USD');
    });

    it('leaves unsupported, split and no_baseline lines without either', () => {
      const unsupported = build({
        instruments: [SAP],
        candles: new Map([[C, [bar(et(2, 10), '100')]]]),
      }).lines[0];
      const split = build({
        candles: new Map([[A, [bar(et(2, 10), '101')]]]),
        splitDates: new Map([[A, new Set(['2026-12-02'])]]),
      }).lines[0];
      const noBaseline = build({
        candles: new Map([[A, [bar(et(2, 10), '101')]]]),
        priorCloses: new Map(),
      }).lines[0];
      for (const line of [unsupported, split, noBaseline]) {
        expect('baseline' in line).toBe(false);
        expect('currency' in line).toBe(false);
      }
    });

    it('uses the vendor prevClose fallback as the baseline', () => {
      const line = build({
        candles: new Map([[A, [bar(et(2, 10), '101')]]]),
        priorCloses: new Map(),
        vendorPrevCloses: new Map<string, string | null>([['AAPL', '98.5']]),
      }).lines[0];
      expect(line.state).toBe('ok');
      expect(line.baseline).toBe('98.50000000');
    });
  });
});
