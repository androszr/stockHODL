import { z } from 'zod';

import {
  decimalStringSchema,
  directionSchema,
  displayStringSchema,
  epochMsSchema,
  isoDateSchema,
} from './common';
import { sessionMarkerSchema } from './series';

/**
 * The Holdings tab's per-row day line (plans/2026-12-07-holdings-row-day-chart.md).
 *
 * ONE batched door answers every held stock's trading day, because a request
 * per row would be fifteen round trips for one screen. Every percent and
 * price is a decimal STRING (the phone turns percents into geometry in
 * `PlotPoints.swift` only); the only numbers are instants and the delay.
 *
 * No delay label is rendered from `delaySeconds` — the 2026-08-10 decision
 * (docs/context.md, "Delay disclosure is contract data"); it rides along as
 * contract data only.
 */

export const holdingDayPointSchema = z.object({
  /** Bar start, epoch ms. */
  t: epochMsSchema,
  /** Percent above/below the previous official close, decimal string. */
  pct: decimalStringSchema,
  /** Extended-hours marker; absent = regular session. */
  phase: sessionMarkerSchema.optional(),
  /**
   * The bar's close, decimal string, for the press-and-hold readout
   * (plans/2026-12-12-press-and-hold-chart-readout.md). OPTIONAL: an older
   * phone ignores it, a newer phone tolerates a cached payload without it, and
   * the options door shares this shape.
   */
  price: decimalStringSchema.optional(),
});

export const holdingDayLineStateSchema = z
  .enum(['ok', 'no_trades', 'no_baseline', 'split', 'unsupported'])
  .meta({ title: 'HoldingDayLineState' });

export const holdingDayLineSchema = z.object({
  instrumentId: z.string(),
  state: holdingDayLineStateSchema,
  /** The previous official close, formatted ("187,40 USD"); null without one. */
  baselineText: displayStringSchema.nullable(),
  points: z.array(holdingDayPointSchema),
  lastPctText: displayStringSchema.nullable(),
  lowPctText: displayStringSchema.nullable(),
  highPctText: displayStringSchema.nullable(),
  lastPhase: sessionMarkerSchema.nullable(),
  direction: directionSchema,
  /**
   * The previous official close as a decimal string (the base the percents are
   * measured from) and its currency, for the press-and-hold readout. OPTIONAL
   * for the same reasons as `price`; never parse `baselineText` instead.
   */
  baseline: decimalStringSchema.nullable().optional(),
  currency: z.string().optional(),
});

/** The charted day's window. No field is named `open` — quicktype mangles it. */
export const holdingsDayTradingWindowSchema = z.object({
  earlyOpenMs: epochMsSchema,
  regularOpenMs: epochMsSchema,
  regularCloseMs: epochMsSchema,
  lateCloseMs: epochMsSchema,
});

export const holdingsDayLinesSchema = z.object({
  /** The one NY date every line shows; null when nothing has traded. */
  sessionDate: isoDateSchema.nullable(),
  /** True only while a session is running on `sessionDate` (today). */
  live: z.boolean(),
  window: holdingsDayTradingWindowSchema.nullable(),
  delaySeconds: z.number().int(),
  lines: z.array(holdingDayLineSchema),
});

export type HoldingsDayLinesContract = z.output<typeof holdingsDayLinesSchema>;
export type HoldingDayLineContract = z.output<typeof holdingDayLineSchema>;
