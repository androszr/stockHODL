import { z } from 'zod';

import { decimalStringSchema, directionSchema, displayStringSchema, isoDateSchema } from './common';

/**
 * The iPhone Performance tab: one month of closed trading days, each with the
 * day's gain or loss measured at the US close and the holdings that made it.
 *
 * Every amount is a string. The server rounds each contributor to the grosz
 * and sums the ROUNDED values, so a day's rows add up to its figure exactly
 * and the phone never adds anything itself.
 */

export const performanceMonthQuerySchema = z
  .object({ month: z.string().regex(/^\d{4}-(0[1-9]|1[0-2])$/).optional() })
  .meta({ title: 'PerformanceMonthQuery' });

/** One signed amount, already formatted, with its exact decimal beside it. */
export const performanceFigureSchema = z
  .object({
    /** '+1 234,56 zł' — the full signed figure. */
    text: displayStringSchema,
    /** '+1 235' — whole złoty for a calendar cell. */
    compact: displayStringSchema,
    /** Exact two-decimal złoty value, '1234.56'. */
    raw: decimalStringSchema,
    direction: directionSchema,
    /** Options only: the same amount in dollars. */
    usdText: displayStringSchema.nullable(),
    usdRaw: decimalStringSchema.nullable(),
    /** A holding behind this figure had no price, so it is missing from it. */
    partial: z.boolean(),
    /** Part of it was priced from an option model estimate. */
    estimated: z.boolean(),
  })
  .meta({ title: 'PerformanceFigure' });

export const performancePriceSourceSchema = z
  .enum(['close', 'mark', 'missing'])
  .meta({ title: 'PerformancePriceSource' });

export const performanceContributorKindSchema = z
  .enum(['stock', 'option'])
  .meta({ title: 'PerformanceContributorKind' });

export const performanceContributorSchema = z
  .object({
    key: z.string(),
    kind: performanceContributorKindSchema,
    label: z.string(),
    detail: z.string(),
    /** Null when the holding had no price that day. */
    figure: performanceFigureSchema.nullable(),
    priced: performancePriceSourceSchema,
  })
  .meta({ title: 'PerformanceContributor' });

export const performanceDayStatusSchema = z
  .enum(['session', 'open', 'future', 'holiday'])
  .meta({ title: 'PerformanceDayStatus' });

export const performanceDaySchema = z
  .object({
    day: isoDateSchema,
    /** 1 = Monday … 5 = Friday. */
    weekday: z.number().int().min(1).max(5),
    label: z.string(),
    status: performanceDayStatusSchema,
    stocks: performanceFigureSchema.nullable(),
    options: performanceFigureSchema.nullable(),
    both: performanceFigureSchema.nullable(),
    contributors: z.array(performanceContributorSchema),
    /** Names of holdings that could not be priced that day. */
    missing: z.array(z.string()),
  })
  .meta({ title: 'PerformanceDay' });

export const performanceTotalsSchema = z
  .object({
    stocks: performanceFigureSchema.nullable(),
    options: performanceFigureSchema.nullable(),
    both: performanceFigureSchema.nullable(),
  })
  .meta({ title: 'PerformanceTotals' });

export const performanceMonthResponseSchema = z
  .object({
    month: z.string(),
    label: z.string(),
    earliestMonth: z.string().nullable(),
    latestMonth: z.string(),
    days: z.array(performanceDaySchema),
    totals: performanceTotalsSchema,
    tradingDays: z.number().int(),
  })
  .meta({ title: 'PerformanceMonthResponse' });

export type PerformanceMonthResponse = z.output<typeof performanceMonthResponseSchema>;
export type PerformanceDay = z.output<typeof performanceDaySchema>;
export type PerformanceFigure = z.output<typeof performanceFigureSchema>;
export type PerformanceContributor = z.output<typeof performanceContributorSchema>;
