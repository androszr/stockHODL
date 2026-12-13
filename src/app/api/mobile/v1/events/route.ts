import { badRequest, unauthorized } from '@/lib/api/mobile/respond';
import { sessionUserId } from '@/lib/api/mobile/session';
import { recordTelemetry } from '@/lib/telemetry';

/**
 * The app's anonymous usage events (analytics/events.md). Validation, the
 * anonymous id and the forward to PostHog all live in `src/lib/telemetry`;
 * this handler only guards and hands over. 202 when forwarded, 204 when
 * dropped (telemetry off, nothing valid, or PostHog unreachable) — a PostHog
 * failure is never the app's problem, so it is never reported back.
 */

const NO_STORE = { 'Cache-Control': 'private, no-store' } as const;

export async function POST(request: Request) {
  const userId = await sessionUserId(request);
  if (!userId) return unauthorized();

  const outcome = await recordTelemetry(userId, await request.json().catch(() => null));
  if (outcome === 'invalid') return badRequest('Invalid events.');
  return new Response(null, { status: outcome === 'forwarded' ? 202 : 204, headers: NO_STORE });
}
