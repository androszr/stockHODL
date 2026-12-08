import { jsonError, jsonOk, unauthorized } from '@/lib/api/mobile/respond';
import { sessionUserId } from '@/lib/api/mobile/session';
import { loadHoldingDayLines } from '@/lib/holdings/day-lines-load';

/**
 * Every held stock's trading day in ONE answer — the Holdings row charts.
 *
 * Deliberately NO query parameters, on the `/live` rule: the symbol set comes
 * from the caller's own rows. And deliberately its own door rather than a
 * rider on `/live`: that route is pumped every 10 s (and by SSE) and must
 * never fan out to intraday bars.
 */
export async function GET(request: Request) {
  const userId = await sessionUserId(request);
  if (!userId) return unauthorized();

  // A failed load is a failure on the wire: a 200 with an empty payload would
  // blank every chart (and the phone's cached last-good copy) on one blip.
  const lines = await loadHoldingDayLines(userId);
  if (lines === null) return jsonError('Day charts are unavailable.', 503);
  return jsonOk(lines);
}
