import { nyDateISOAt } from '@/lib/market-data/market-clock';
import type { Candle } from '@/lib/market-data/provider';
import { dec } from '@/lib/money';

/**
 * Pure helpers behind the Options cards' underlying day charts
 * (plans/2026-12-08-options-price-and-day-chart.md). Isomorphic: no
 * `server-only`, no I/O, no clock — the date is injected.
 */

/**
 * The distinct underlyings of the lots that have not expired (an
 * `expirationDate` of today is still live), in first-seen order. The
 * symbol is kept as stored.
 */
export function openUnderlyings(
  rows: readonly { underlying: string; expirationDate: string }[],
  todayISO: string,
): string[] {
  const seen = new Set<string>();
  const out: string[] = [];
  for (const row of rows) {
    if (row.expirationDate < todayISO || seen.has(row.underlying)) continue;
    seen.add(row.underlying);
    out.push(row.underlying);
  }
  return out;
}

/**
 * The close of the newest daily bar whose NY date is STRICTLY before the
 * charted session date — the bar FOR that date is the day's own close and
 * would draw the day against itself. A zero or unparseable close is no
 * baseline (`null`), never `"0"`.
 */
export function priorCloseFromDailyBars(
  candles: readonly Candle[],
  sessionDateISO: string,
): string | null {
  let best: Candle | null = null;
  for (const candle of candles) {
    if (nyDateISOAt(candle.t) >= sessionDateISO) continue;
    if (best === null || candle.t > best.t) best = candle;
  }
  if (best === null) return null;
  try {
    const close = dec(best.close);
    if (!close.isFinite() || close.lte(0)) return null;
    return close.toString();
  } catch {
    return null;
  }
}
