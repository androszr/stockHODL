import Decimal from 'decimal.js';

import { addDaysIso } from '@/lib/dates';
import { dec, ZERO } from '@/lib/money';
import { aggregateOptionLots } from '@/lib/options/aggregate-lots';
import { dayReportOptionLabel, type OptionPositionRow } from '@/lib/options/options-payload';
import { quantityHeldBefore, type EngineTransaction } from '@/lib/position-engine';
import type { ClosePoint } from '@/lib/trend/day-trend';

/**
 * One trading day's gain or loss per holding, in exact decimals.
 *
 * A day's amount is "what the market did to what you held": end value minus
 * start value minus the cash put in (or plus the cash taken out) that day, so
 * buying or selling is never counted as a gain or a loss. Every contributor is
 * ROUNDED to the grosz here, and every total is the sum of those rounded
 * values — that is what makes the rows add up to the day exactly.
 *
 * Pure: no IO, no formatting.
 */

export type Priced = 'close' | 'mark' | 'missing';

export interface StockContribution {
  instrumentId: string;
  symbol: string;
  displayName: string;
  /** PLN, rounded to the grosz; null when `priced === 'missing'`. */
  amountPLN: Decimal | null;
  priced: 'close' | 'missing';
}

export interface OptionContribution {
  key: string;
  label: string;
  quantity: string;
  /** USD, rounded to the cent; null when `priced === 'missing'`. */
  amountUSD: Decimal | null;
  /** PLN, rounded to the grosz; null when `priced === 'missing'`. */
  amountPLN: Decimal | null;
  priced: Priced;
}

export function roundGrosz(value: Decimal): Decimal {
  return value.toDecimalPlaces(2, Decimal.ROUND_HALF_UP);
}

export function sumRounded(values: readonly Decimal[]): Decimal {
  return values.reduce((sum, value) => sum.plus(value), ZERO);
}

function compareFlows(a: EngineTransaction, b: EngineTransaction): number {
  if (a.tradeDate !== b.tradeDate) return a.tradeDate < b.tradeDate ? -1 : 1;
  const at = a.createdAt.getTime();
  const bt = b.createdAt.getTime();
  if (at !== bt) return at - bt;
  return a.id < b.id ? -1 : a.id > b.id ? 1 : 0;
}

/** The newest close on or before `dateISO`: the start price may carry forward over a thin day. */
function closeOnOrBefore(closes: ReadonlyMap<string, string> | undefined, dateISO: string): Decimal | null {
  if (!closes) return null;
  let bestDate: string | null = null;
  for (const date of closes.keys()) {
    if (date <= dateISO && (bestDate === null || date > bestDate)) bestDate = date;
  }
  const raw = bestDate === null ? undefined : closes.get(bestDate);
  return raw === undefined ? null : dec(raw);
}

export function computeStockContributions(input: {
  txs: readonly EngineTransaction[];
  dayISO: string;
  prevSessionISO: string;
  closesByInstrument: ReadonlyMap<string, ReadonlyMap<string, string>>;
  fxByCurrency: ReadonlyMap<string, ReadonlyMap<string, string>>;
}): StockContribution[] {
  const { dayISO, prevSessionISO } = input;
  const byInstrument = new Map<string, EngineTransaction[]>();
  for (const tx of input.txs) {
    if (tx.tradeDate > dayISO) continue;
    const list = byInstrument.get(tx.instrumentId);
    if (list) list.push(tx);
    else byInstrument.set(tx.instrumentId, [tx]);
  }

  const out: StockContribution[] = [];
  for (const [instrumentId, txs] of byInstrument) {
    const first = txs[0] as EngineTransaction;
    // Trades dated on the previous session count as held at its close.
    const qtyStart = quantityHeldBefore(txs, addDaysIso(prevSessionISO, 1));
    const flows = txs
      .filter((tx) => tx.tradeDate > prevSessionISO && tx.tradeDate <= dayISO)
      .sort(compareFlows);
    if (qtyStart.isZero() && flows.length === 0) continue;

    const base = {
      instrumentId,
      symbol: first.symbol,
      displayName: first.displayName,
    };
    const missing = (): StockContribution => ({ ...base, amountPLN: null, priced: 'missing' });

    let qty = qtyStart;
    let cash = ZERO; // net cash put in (+) / taken out (-), trading currency
    for (const flow of flows) {
      const q = dec(flow.quantity);
      const price = dec(flow.price);
      const fees = dec(flow.fees);
      if (flow.side === 'buy') {
        qty = qty.plus(q);
        cash = cash.plus(q.times(price)).plus(fees);
      } else {
        const sold = q.greaterThan(qty) ? qty : q;
        qty = qty.minus(sold);
        cash = cash.minus(sold.times(price)).plus(fees);
      }
    }
    const qtyEnd = qty;

    const currency = first.currency;
    if (currency !== 'USD' && currency !== 'PLN') {
      out.push(missing());
      continue;
    }
    const fxRaw = currency === 'PLN' ? '1' : input.fxByCurrency.get(currency)?.get(dayISO);
    if (fxRaw === undefined) {
      out.push(missing());
      continue;
    }
    const closes = input.closesByInstrument.get(instrumentId);
    const rawDay = closes?.get(dayISO);
    const closeDayDec = qtyEnd.isZero() ? ZERO : rawDay === undefined ? null : dec(rawDay);
    const closePrev = qtyStart.isZero() ? ZERO : closeOnOrBefore(closes, prevSessionISO);
    if (closeDayDec === null || closePrev === null) {
      out.push(missing());
      continue;
    }

    const amount = qtyEnd.times(closeDayDec).minus(qtyStart.times(closePrev)).minus(cash);
    out.push({
      ...base,
      amountPLN: roundGrosz(amount.times(dec(fxRaw))),
      priced: 'close',
    });
  }
  return out;
}

export function computeOptionContributions(input: {
  lots: readonly OptionPositionRow[];
  dayISO: string;
  prevSessionISO: string;
  valuations: ReadonlyMap<string, readonly ClosePoint[]>;
  fxUsd: string | undefined;
}): OptionContribution[] {
  const { dayISO, prevSessionISO } = input;
  const active = input.lots.filter((lot) => lot.tradeDate <= dayISO && lot.expirationDate >= dayISO);
  const out: OptionContribution[] = [];

  for (const group of aggregateOptionLots(active)) {
    const point = (asOf: string): ClosePoint | undefined =>
      input.valuations.get(group.ticker)?.find((candidate) => candidate.asOf === asOf);

    let usd = ZERO;
    let complete = true;
    let estimated = false;
    for (const lot of group.lots) {
      const multiplier = dec(lot.quantity).times(dec(lot.sharesPerContract));
      const end = point(dayISO);
      if (!end) {
        complete = false;
        break;
      }
      if (end.source === 'mark') estimated = true;
      if (lot.tradeDate <= prevSessionISO) {
        const start = point(prevSessionISO);
        if (!start) {
          complete = false;
          break;
        }
        if (start.source === 'mark') estimated = true;
        usd = usd.plus(multiplier.times(dec(end.close).minus(dec(start.close))));
      } else {
        usd = usd.plus(multiplier.times(dec(end.close).minus(dec(lot.entryPrice)))).minus(dec(lot.fees));
      }
    }

    const quantity = group.lots.reduce((sum, lot) => sum.plus(dec(lot.quantity)), ZERO).toString();
    const base = { key: group.key, label: dayReportOptionLabel(group), quantity };
    const fx = input.fxUsd === undefined ? null : dec(input.fxUsd);
    if (!complete || fx === null) {
      out.push({ ...base, amountUSD: null, amountPLN: null, priced: 'missing' });
      continue;
    }
    const amountUSD = roundGrosz(usd);
    out.push({
      ...base,
      amountUSD,
      amountPLN: roundGrosz(amountUSD.times(fx)),
      priced: estimated ? 'mark' : 'close',
    });
  }
  return out;
}
