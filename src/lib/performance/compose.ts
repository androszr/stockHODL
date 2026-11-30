import Decimal from 'decimal.js';

import type {
  PerformanceContributor,
  PerformanceDay,
  PerformanceFigure,
  PerformanceMonthResponse,
} from '@/lib/api/contracts/performance';
import { shortDayLabel } from '@/lib/day-report/history-compose';
import { signedMoney } from '@/lib/holdings/live-payload';
import { directionOf, fmtDecimal, ZERO } from '@/lib/money';

import { monthLabel, type CalendarDay } from './calendar';
import { sumRounded, type OptionContribution, type StockContribution } from './compute';

/**
 * The pure shaping half of the Performance month: contributions in, the wire
 * shape out. Formats once, at the very end; every total is a sum of values
 * that were already rounded to the grosz.
 */

export interface DayContributions {
  stocks: readonly StockContribution[];
  options: readonly OptionContribution[];
}

interface FigureInput {
  pln: Decimal;
  usd: Decimal | null;
  partial: boolean;
  estimated: boolean;
}

/** '+1 235' — whole złoty, signed by hand because Intl only signs losses. */
function compactText(value: Decimal): string {
  const rounded = value.toDecimalPlaces(0, Decimal.ROUND_HALF_UP);
  if (rounded.isZero()) {
    // A move under half a złoty keeps its direction: "+0" / "-0", never a bare
    // "0" on a gain or loss fill. Only an exact zero is "0".
    if (value.isZero()) return '0';
    const minus = fmtDecimal(new Decimal(-1), 0, 0).replace('1', '');
    return value.isPositive() ? '+0' : `${minus}0`;
  }
  const text = fmtDecimal(rounded, 0, 0);
  return rounded.isPositive() ? `+${text}` : text;
}

export function figureOf(input: FigureInput): PerformanceFigure {
  return {
    text: signedMoney(input.pln, 'PLN'),
    compact: compactText(input.pln),
    raw: input.pln.toFixed(2),
    direction: directionOf(input.pln),
    usdText: input.usd === null ? null : signedMoney(input.usd, 'USD'),
    usdRaw: input.usd === null ? null : input.usd.toFixed(2),
    partial: input.partial,
    estimated: input.estimated,
  };
}

interface Sums {
  pln: Decimal;
  usd: Decimal | null;
  partial: boolean;
  estimated: boolean;
}

function stockSums(stocks: readonly StockContribution[]): Sums | null {
  const priced = stocks.flatMap((row) => (row.amountPLN === null ? [] : [row.amountPLN]));
  if (priced.length === 0) return null;
  return {
    pln: sumRounded(priced),
    usd: null,
    partial: priced.length < stocks.length,
    estimated: false,
  };
}

function optionSums(options: readonly OptionContribution[]): Sums | null {
  const pricedPln = options.flatMap((row) => (row.amountPLN === null ? [] : [row.amountPLN]));
  if (pricedPln.length === 0) return null;
  const pricedUsd = options.flatMap((row) => (row.amountUSD === null ? [] : [row.amountUSD]));
  return {
    pln: sumRounded(pricedPln),
    usd: sumRounded(pricedUsd),
    partial: pricedPln.length < options.length,
    estimated: options.some((row) => row.priced === 'mark'),
  };
}

function bothSums(stocks: Sums | null, options: Sums | null, partial: boolean): Sums | null {
  if (stocks === null && options === null) return null;
  return {
    pln: (stocks?.pln ?? ZERO).plus(options?.pln ?? ZERO),
    usd: null,
    // From the raw contributors: a kind whose every row was unpriced has no
    // sums at all, but the day is still incomplete.
    partial: partial || Boolean(stocks?.partial) || Boolean(options?.partial),
    estimated: Boolean(options?.estimated),
  };
}

function wire(sums: Sums | null): PerformanceFigure | null {
  return sums === null ? null : figureOf(sums);
}

function contributorsOf(day: DayContributions): PerformanceContributor[] {
  const rows: Array<{ abs: Decimal | null; row: PerformanceContributor }> = [];
  for (const stock of day.stocks) {
    rows.push({
      abs: stock.amountPLN === null ? null : stock.amountPLN.abs(),
      row: {
        key: stock.instrumentId,
        kind: 'stock',
        label: stock.symbol,
        detail: stock.displayName,
        figure:
          stock.amountPLN === null
            ? null
            : figureOf({ pln: stock.amountPLN, usd: null, partial: false, estimated: false }),
        priced: stock.priced,
      },
    });
  }
  for (const option of day.options) {
    rows.push({
      abs: option.amountPLN === null ? null : option.amountPLN.abs(),
      row: {
        key: option.key,
        kind: 'option',
        label: option.label,
        detail: `${option.quantity} ${option.quantity === '1' ? 'contract' : 'contracts'}`,
        figure:
          option.amountPLN === null
            ? null
            : figureOf({
                pln: option.amountPLN,
                usd: option.amountUSD,
                partial: false,
                estimated: option.priced === 'mark',
              }),
        priced: option.priced,
      },
    });
  }
  rows.sort((a, b) => {
    if ((a.abs === null) !== (b.abs === null)) return a.abs === null ? 1 : -1;
    if (a.abs !== null && b.abs !== null) {
      const cmp = b.abs.comparedTo(a.abs);
      if (cmp !== 0) return cmp;
    }
    return a.row.label < b.row.label ? -1 : a.row.label > b.row.label ? 1 : 0;
  });
  return rows.map((entry) => entry.row);
}

export function composePerformanceMonth(input: {
  month: string;
  days: readonly CalendarDay[];
  perDay: ReadonlyMap<string, DayContributions>;
  earliestMonth: string | null;
  latestMonth: string;
  todayNY: string;
}): PerformanceMonthResponse {
  const totalsStocks: Decimal[] = [];
  const totalsOptions: Decimal[] = [];
  const totalsUsd: Decimal[] = [];
  const flags = { stocksPartial: false, optionsPartial: false, optionsEstimated: false };
  let stocksSeen = false;
  let optionsSeen = false;

  const days: PerformanceDay[] = input.days.map((calendarDay) => {
    const contributions =
      calendarDay.status === 'session' ? input.perDay.get(calendarDay.day) : undefined;
    const stocks = contributions ? stockSums(contributions.stocks) : null;
    const options = contributions ? optionSums(contributions.options) : null;
    const stocksUnpriced = contributions?.stocks.some((row) => row.priced === 'missing') ?? false;
    const optionsUnpriced = contributions?.options.some((row) => row.priced === 'missing') ?? false;
    flags.stocksPartial ||= stocksUnpriced;
    flags.optionsPartial ||= optionsUnpriced;
    const both = bothSums(stocks, options, stocksUnpriced || optionsUnpriced);
    if (stocks) {
      stocksSeen = true;
      totalsStocks.push(stocks.pln);
      flags.stocksPartial ||= stocks.partial;
    }
    if (options) {
      optionsSeen = true;
      totalsOptions.push(options.pln);
      totalsUsd.push(options.usd ?? ZERO);
      flags.optionsPartial ||= options.partial;
      flags.optionsEstimated ||= options.estimated;
    }
    const missing = contributions
      ? [
          ...contributions.stocks.filter((row) => row.priced === 'missing').map((row) => row.symbol),
          ...contributions.options.filter((row) => row.priced === 'missing').map((row) => row.label),
        ]
      : [];
    return {
      day: calendarDay.day,
      weekday: calendarDay.weekday,
      label: shortDayLabel(calendarDay.day, input.todayNY),
      status: calendarDay.status,
      stocks: wire(stocks),
      options: wire(options),
      both: wire(both),
      contributors: contributions ? contributorsOf(contributions) : [],
      missing,
    };
  });

  const stocksTotal: Sums | null = stocksSeen
    ? { pln: sumRounded(totalsStocks), usd: null, partial: flags.stocksPartial, estimated: false }
    : null;
  const optionsTotal: Sums | null = optionsSeen
    ? {
        pln: sumRounded(totalsOptions),
        usd: sumRounded(totalsUsd),
        partial: flags.optionsPartial,
        estimated: flags.optionsEstimated,
      }
    : null;

  return {
    month: input.month,
    label: monthLabel(input.month),
    earliestMonth: input.earliestMonth,
    latestMonth: input.latestMonth,
    days,
    totals: {
      stocks: wire(stocksTotal),
      options: wire(optionsTotal),
      both: wire(bothSums(stocksTotal, optionsTotal, flags.stocksPartial || flags.optionsPartial)),
    },
    tradingDays: input.days.filter((day) => day.status !== 'holiday').length,
  };
}
