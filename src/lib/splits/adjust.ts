import type Decimal from 'decimal.js';

import { dec } from '@/lib/money';
import type { EngineTransaction } from '@/lib/position-engine';

/**
 * Stock-split adjustment — pure, no env, no database (the position-engine
 * discipline), so every rule here is a unit test.
 *
 * The ledger keeps what the user typed: 5 SNDK bought at $837.14. After a
 * 1→8 split the vendor quotes ~$85 and re-states every past bar in the same
 * post-split terms, so a reader that multiplies the raw 5 by today's price
 * reports a ~90% loss that never happened. The fix is to re-express each
 * transaction in post-split shares — quantity × ratio, price ÷ ratio — so the
 * cash it moved (quantity × price + fees) is unchanged and the share count
 * matches the quote it is priced against.
 *
 * A split applies to a transaction when the trade happened STRICTLY BEFORE
 * the split's execution date: a trade on the execution day is already in
 * post-split shares (the broker records it that way). This also keeps a
 * reused ticker's ancient splits (SNDK: 2004, the previous SanDisk) away
 * from a ledger that starts long after them.
 */

export interface SplitEvent {
  instrumentId: string;
  /** 'YYYY-MM-DD' — the first session trading in post-split shares. */
  executionDate: string;
  /** Decimal string; 1→8 is `splitFrom: '1', splitTo: '8'`. */
  splitFrom: string;
  splitTo: string;
}

/**
 * The cumulative share multiplier for one trade: the product of `to / from`
 * over every split that executed after `tradeDate` and — when `asOfISO` is
 * given — STRICTLY before `asOfISO` (shares held at the end of the day before
 * `asOfISO`, the dividend-eligibility question, are only multiplied by splits
 * that had already happened by then).
 */
export function splitFactor(
  splits: readonly SplitEvent[],
  tradeDate: string,
  asOfISO?: string,
): Decimal {
  let factor = dec(1);
  for (const split of splits) {
    if (split.executionDate <= tradeDate) continue;
    if (asOfISO !== undefined && split.executionDate >= asOfISO) continue;
    const from = dec(split.splitFrom);
    const to = dec(split.splitTo);
    // A malformed ratio is ignored, never divided by: the store only accepts
    // positive values, so this is defence in depth.
    if (!from.greaterThan(0) || !to.greaterThan(0)) continue;
    factor = factor.times(to).dividedBy(from);
  }
  return factor;
}

/** Splits grouped by instrument, the shape every loader passes around. */
export type SplitsByInstrument = ReadonlyMap<string, readonly SplitEvent[]>;

export function groupSplits(splits: readonly SplitEvent[]): Map<string, SplitEvent[]> {
  const byInstrument = new Map<string, SplitEvent[]>();
  for (const split of splits) {
    const group = byInstrument.get(split.instrumentId);
    if (group) group.push(split);
    else byInstrument.set(split.instrumentId, [split]);
  }
  return byInstrument;
}

/**
 * Re-express transactions in post-split shares. Returns NEW objects (every
 * other field — portfolio scope, ids, dates, fees, FX — is carried through
 * untouched, so the generic keeps the caller's richer row type); a row whose
 * factor is 1 is returned as-is. Fees are a cash amount, not per share, and
 * never change.
 */
export function applySplits<T extends EngineTransaction>(
  txs: readonly T[],
  splits: SplitsByInstrument,
  asOfISO?: string,
): T[] {
  if (splits.size === 0) return [...txs];
  return txs.map((tx) => {
    const forInstrument = splits.get(tx.instrumentId);
    if (!forInstrument || forInstrument.length === 0) return tx;
    const factor = splitFactor(forInstrument, tx.tradeDate, asOfISO);
    if (factor.equals(1)) return tx;
    return {
      ...tx,
      quantity: dec(tx.quantity).times(factor).toString(),
      price: dec(tx.price).dividedBy(factor).toString(),
    };
  });
}
