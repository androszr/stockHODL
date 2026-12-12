import { jsonError, jsonOk, unauthorized } from '@/lib/api/mobile/respond';
import { sessionUserId } from '@/lib/api/mobile/session';
import { loadOptionUnderlyingDayLines } from '@/lib/options/underlying-day-lines-load';

/**
 * The trading day of every stock the caller holds an unexpired option on, in
 * ONE answer — the Options cards' underlying charts. The sibling of
 * `series/holdings-day`: same contract, lines keyed by the underlying symbol,
 * and option data never enters the Holdings door.
 *
 * Deliberately NO query parameters (the `/live` rule): the symbol set comes
 * from the caller's own rows.
 */
export async function GET(request: Request) {
  const userId = await sessionUserId(request);
  if (!userId) return unauthorized();

  // A failed load is a failure on the wire, so the phone keeps its last charts.
  const lines = await loadOptionUnderlyingDayLines(userId);
  if (lines === null) return jsonError('Day charts are unavailable.', 503);
  return jsonOk(lines);
}
