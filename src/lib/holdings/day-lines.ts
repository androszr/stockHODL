import { lastSharedSessionDates } from '@/lib/charts/ranges';
import { tagSessionPhases } from '@/lib/charts/session-phase';
import { downsample, type ChartPoint } from '@/lib/charts/series';
import {
  nyDateISOAt,
  tradingWindowFor,
  type CalendarOverride,
} from '@/lib/market-data/market-clock';
import type { Candle, Quote } from '@/lib/market-data/provider';
import { dec, directionOf, fmtMoney, fmtPct, pctChange, toNumeric } from '@/lib/money';
import type Decimal from 'decimal.js';

import type {
  HoldingDayLineContract,
  HoldingsDayLinesContract,
} from '@/lib/api/contracts/holdings-day-lines';

/**
 * The Holdings tab's per-row day line, as a PURE builder (plans/2026-12-07-
 * holdings-row-day-chart.md). Isomorphic: no `server-only`, no I/O, no clock
 * reads — `nowMs` is injected. Decimal end to end; a percent leaves here as a
 * `toNumeric` string and a figure a person reads as an `fmtPct`/`fmtMoney` one.
 *
 * Three rules carry the whole thing:
 *  1. Only bars inside `[earlyOpenMs, lateCloseMs)` of their OWN NY date's
 *     trading window count, and a date with no session counts for nothing —
 *     so the vendor's overnight-venue bars are never drawn, never tagged
 *     `pre`/`post`, and never pick the charted date.
 *  2. ONE charted date for every row: the newest trading day any held stock
 *     printed on. A quiet stock shows `no_trades`, never yesterday.
 *  3. The baseline is the stored official close before the charted day. The
 *     vendor's `prevClose` is a fallback ONLY while that day is today and a
 *     session is running (while closed it may be rolled to the day's own
 *     close). A split on the charted day withholds the chart.
 */

/** Points kept per row after the extremes are read off the full series. */
export const ROW_DAY_LINE_MAX_POINTS = 96;

export interface DayLineInstrument {
  instrumentId: string;
  symbol: string;
  currency: string;
}

export interface DayLineInput {
  instruments: readonly DayLineInstrument[];
  candles: ReadonlyMap<string, readonly Candle[]>;
  /** Newest stored close strictly before the charted date, by symbol. */
  priorCloses: ReadonlyMap<string, string>;
  /** The vendor's `previous_close`, by symbol — a fallback, see rule 3. */
  vendorPrevCloses: ReadonlyMap<string, string | null>;
  /** NY dates on which a split executed, by instrument id. */
  splitDates: ReadonlyMap<string, ReadonlySet<string>>;
  overrides: readonly CalendarOverride[];
  nowMs: number;
  marketStatus: Quote['marketStatus'];
  delaySeconds: number;
}

const LIVE_STATUSES: ReadonlySet<Quote['marketStatus']> = new Set([
  'early_trading',
  'open',
  'late_trading',
]);

/** Rule 1: the bars inside their own date's trading window, nothing else. */
function barsInsideWindow(
  candles: readonly Candle[],
  overrides: readonly CalendarOverride[],
): Candle[] {
  const windows = new Map<string, ReturnType<typeof tradingWindowFor>>();
  return candles.filter((candle) => {
    const date = nyDateISOAt(candle.t);
    if (!windows.has(date)) windows.set(date, tradingWindowFor(date, overrides));
    const window = windows.get(date);
    return window != null && candle.t >= window.earlyOpenMs && candle.t < window.lateCloseMs;
  });
}

function filteredByInstrument(
  input: Pick<DayLineInput, 'instruments' | 'candles' | 'overrides'>,
): Map<string, Candle[]> {
  const out = new Map<string, Candle[]>();
  for (const instrument of input.instruments) {
    if (instrument.currency !== 'USD') continue;
    out.set(
      instrument.instrumentId,
      barsInsideWindow(input.candles.get(instrument.instrumentId) ?? [], input.overrides),
    );
  }
  return out;
}

/**
 * Rule 2, exposed so the loader can ask for the baseline of the right date
 * before building. Null when no USD instrument printed inside a window.
 */
export function chartedSessionDate(
  input: Pick<DayLineInput, 'instruments' | 'candles' | 'overrides'>,
): string | null {
  return lastSharedSessionDates(filteredByInstrument(input).values(), 1)[0] ?? null;
}

const EMPTY_LINE = {
  baselineText: null,
  points: [],
  lastPctText: null,
  lowPctText: null,
  highPctText: null,
  lastPhase: null,
  direction: 'neutral',
} as const;

function emptyLine(
  instrumentId: string,
  state: HoldingDayLineContract['state'],
  baselineText: string | null = null,
  baseline?: { baseline: string; currency: string },
): HoldingDayLineContract {
  return {
    ...EMPTY_LINE,
    points: [],
    instrumentId,
    state,
    baselineText,
    ...(baseline === undefined ? {} : baseline),
  };
}

export function buildHoldingDayLines(input: DayLineInput): HoldingsDayLinesContract {
  const filtered = filteredByInstrument(input);
  const sessionDate = lastSharedSessionDates(filtered.values(), 1)[0] ?? null;
  const window = sessionDate === null ? null : tradingWindowFor(sessionDate, input.overrides);
  const live =
    sessionDate !== null &&
    LIVE_STATUSES.has(input.marketStatus) &&
    sessionDate === nyDateISOAt(input.nowMs);

  const lines = input.instruments.map((instrument): HoldingDayLineContract => {
    const id = instrument.instrumentId;
    if (instrument.currency !== 'USD') return emptyLine(id, 'unsupported');
    if (sessionDate === null) return emptyLine(id, 'no_trades');
    if (input.splitDates.get(id)?.has(sessionDate)) return emptyLine(id, 'split');

    let baseline = input.priorCloses.get(instrument.symbol) ?? null;
    if (baseline === null && live) {
      baseline = input.vendorPrevCloses.get(instrument.symbol) ?? null;
    }
    if (baseline === null) return emptyLine(id, 'no_baseline');
    const base = dec(baseline);
    if (base.isZero()) return emptyLine(id, 'no_baseline');
    const baselineText = fmtMoney(base, instrument.currency);
    const baselineFields = { baseline: toNumeric(base), currency: instrument.currency };

    const bars = (filtered.get(id) ?? []).filter((bar) => nyDateISOAt(bar.t) === sessionDate);
    if (bars.length === 0) return emptyLine(id, 'no_trades', baselineText, baselineFields);

    const pcts: Decimal[] = [];
    const chartPoints: ChartPoint[] = [];
    const closeByT = new Map<number, string>();
    for (const bar of bars) {
      const pct = pctChange(base, dec(bar.close));
      if (pct === null) continue;
      pcts.push(pct);
      chartPoints.push({ t: bar.t, v: toNumeric(pct) });
      closeByT.set(bar.t, toNumeric(dec(bar.close)));
    }
    if (chartPoints.length === 0) return emptyLine(id, 'no_trades', baselineText, baselineFields);

    // Extremes and the last reading come off ALL bars, before downsampling
    // can drop the bar that held them.
    let low = pcts[0];
    let high = pcts[0];
    for (const pct of pcts) {
      if (pct.lessThan(low)) low = pct;
      if (pct.greaterThan(high)) high = pct;
    }
    const last = pcts[pcts.length - 1];

    const tagged = tagSessionPhases(chartPoints, input.overrides);
    const lastPhase = tagged[tagged.length - 1].p ?? null;
    const points = downsample(tagged, ROW_DAY_LINE_MAX_POINTS).map((point) => {
      const price = closeByT.get(point.t);
      return {
        t: point.t,
        pct: point.v,
        ...(point.p === undefined ? {} : { phase: point.p }),
        ...(price === undefined ? {} : { price }),
      };
    });

    return {
      instrumentId: id,
      state: 'ok',
      baselineText,
      points,
      lastPctText: fmtPct(last),
      lowPctText: fmtPct(low),
      highPctText: fmtPct(high),
      lastPhase,
      direction: directionOf(last),
      ...baselineFields,
    };
  });

  return {
    sessionDate,
    live,
    window,
    delaySeconds: input.delaySeconds,
    lines,
  };
}
