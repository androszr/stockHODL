import 'server-only';

import { and, eq, inArray, lte } from 'drizzle-orm';

import { db, priceHistoryCoverage, priceSnapshots, stockSplits } from '@/lib/db';
import { nyDateISOAt } from '@/lib/market-data/market-clock';
import type { SplitInfo } from '@/lib/market-data/provider';
import type { EngineTransaction } from '@/lib/position-engine';

import { applySplits, groupSplits, type SplitEvent, type SplitsByInstrument } from './adjust';

/**
 * The split store — the ONLY module that touches `stock_splits`, reads
 * included — plus the sync that fills it.
 */

/**
 * Splits for these instruments that have already executed. Best-effort: a
 * failed read (including the table not existing yet, while a migration is in
 * flight) degrades to "no splits" — the screen is then exactly as it was
 * before splits were handled, never broken.
 */
export async function loadSplits(instrumentIds: readonly string[]): Promise<SplitsByInstrument> {
  const ids = [...new Set(instrumentIds)];
  if (ids.length === 0) return new Map();
  try {
    const rows = await db
      .select({
        instrumentId: stockSplits.instrumentId,
        executionDate: stockSplits.executionDate,
        splitFrom: stockSplits.splitFrom,
        splitTo: stockSplits.splitTo,
      })
      .from(stockSplits)
      .where(
        and(
          inArray(stockSplits.instrumentId, ids),
          // Stored rows are already effective; this keeps that true even if
          // a future writer stored one early.
          lte(stockSplits.executionDate, nyDateISOAt(Date.now())),
        ),
      );
    return groupSplits(rows);
  } catch (error) {
    const message = error instanceof Error ? error.message : 'split read failed';
    console.error(`[splits] read failed, positions shown unadjusted: ${message}`);
    return new Map();
  }
}

/**
 * Load and apply in one step — what every ledger loader calls on its rows.
 * `asOfISO` is the dividend-eligibility variant (see `splitFactor`).
 */
export async function splitAdjusted<T extends EngineTransaction>(
  txs: readonly T[],
  asOfISO?: string,
): Promise<T[]> {
  if (txs.length === 0) return [];
  const splits = await loadSplits(txs.map((t) => t.instrumentId));
  return applySplits(txs, splits, asOfISO);
}

export interface SplitSyncInstrument {
  id: string;
  symbol: string;
  currency: string;
}

export interface SplitSyncDeps {
  fetchSplits(symbol: string): Promise<SplitInfo[]>;
  /** Vendor event ids already stored for this instrument. */
  storedVendorIds(instrumentId: string): Promise<Set<string>>;
  /**
   * In ONE transaction: drop the instrument's cached daily bars and their
   * coverage receipt, and insert the new splits. Atomic on purpose — a split
   * stored without its purge would leave pre-split bars cached forever (the
   * purge only runs for a NEW split), and a purge without the split would
   * re-fetch for nothing every night.
   */
  storeAndPurge(instrumentId: string, rows: StoredSplitRow[]): Promise<void>;
  todayISO(): string;
}

export type StoredSplitRow = SplitEvent & { vendorEventId: string };

/**
 * Ask the vendor for each instrument's splits and store the ones that have
 * executed. A split we learn about for the FIRST time also purges that
 * instrument's cached daily bars: bars stored before the split are in
 * pre-split prices (the cache is append-only), while the vendor now serves
 * every day split-adjusted — mixing the two draws a cliff on the chart and
 * values the history at the wrong share count. The next history read or
 * refresh re-fetches the whole window, adjusted.
 *
 * Best-effort per instrument: a vendor failure skips that symbol (the next
 * run retries), never the rest. Returns how many new splits were stored.
 */
export async function syncSplitsWith(
  deps: SplitSyncDeps,
  instruments: readonly SplitSyncInstrument[],
): Promise<number> {
  const today = deps.todayISO();
  let stored = 0;
  for (const instrument of instruments) {
    // The vendor is US-only, like the history sync.
    if (instrument.currency !== 'USD') continue;
    try {
      // A future split is not stored yet: it must not reshape today's
      // holdings. The run on or after its execution date picks it up.
      const effective = (await deps.fetchSplits(instrument.symbol)).filter(
        (s) => s.executionDate <= today,
      );
      if (effective.length === 0) continue;
      const known = await deps.storedVendorIds(instrument.id);
      const fresh: StoredSplitRow[] = effective
        .filter((s) => !known.has(s.vendorId))
        .map((s) => ({
          instrumentId: instrument.id,
          vendorEventId: s.vendorId,
          executionDate: s.executionDate,
          splitFrom: s.splitFrom,
          splitTo: s.splitTo,
        }));
      if (fresh.length === 0) continue;
      await deps.storeAndPurge(instrument.id, fresh);
      stored += fresh.length;
      console.warn(
        `[splits] ${instrument.symbol}: stored ${fresh
          .map((s) => `${s.splitFrom}→${s.splitTo} on ${s.executionDate}`)
          .join(', ')}; cached price history purged for an adjusted re-fetch`,
      );
    } catch (error) {
      const message = error instanceof Error ? error.message : 'split sync failed';
      console.error(`[splits] sync failed (${instrument.symbol}): ${message}`);
    }
  }
  return stored;
}

const realDeps = (fetchSplits: SplitSyncDeps['fetchSplits']): SplitSyncDeps => ({
  fetchSplits,
  async storedVendorIds(instrumentId) {
    const rows = await db
      .select({ vendorEventId: stockSplits.vendorEventId })
      .from(stockSplits)
      .where(eq(stockSplits.instrumentId, instrumentId));
    return new Set(rows.map((r) => r.vendorEventId));
  },
  async storeAndPurge(instrumentId, rows) {
    await db.batch([
      db.delete(priceHistoryCoverage).where(eq(priceHistoryCoverage.instrumentId, instrumentId)),
      db.delete(priceSnapshots).where(eq(priceSnapshots.instrumentId, instrumentId)),
      db
        .insert(stockSplits)
        .values(rows)
        .onConflictDoNothing({ target: [stockSplits.instrumentId, stockSplits.vendorEventId] }),
    ]);
  },
  todayISO: () => nyDateISOAt(Date.now()),
});

export async function syncSplits(
  instruments: readonly SplitSyncInstrument[],
  fetchSplits: SplitSyncDeps['fetchSplits'],
): Promise<number> {
  return syncSplitsWith(realDeps(fetchSplits), instruments);
}
