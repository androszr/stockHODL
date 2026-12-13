import 'server-only';

import { env } from '@/lib/env';
import { forwardEvents, sanitizeBatch } from '@/lib/telemetry/batch';

/**
 * Product telemetry, the server half (analytics/events.md). The app posts its
 * events here and this module alone talks to PostHog, so the phone keeps its
 * promise of never contacting a vendor (SECURITY.md, "What reaches out").
 *
 * The ONE file allowed to read the `POSTHOG_*` settings — the single-door
 * rule `massive.ts` and `apns.ts` follow. Absent `POSTHOG_PROJECT_KEY` means
 * telemetry is off: events are accepted and dropped. Never forwards under
 * Vitest.
 */

const DEFAULT_HOST = 'https://eu.i.posthog.com';
/** Used when `POSTHOG_ID_SALT` is unset; the id is still not the account id. */
const DEFAULT_SALT = 'stockhodl-telemetry-v1';

export type TelemetryOutcome = 'invalid' | 'dropped' | 'forwarded';

export async function recordTelemetry(userId: string, raw: unknown): Promise<TelemetryOutcome> {
  const events = sanitizeBatch(raw);
  if (events === null) return 'invalid';

  const { POSTHOG_PROJECT_KEY, POSTHOG_HOST, POSTHOG_ID_SALT } = env();
  if (!POSTHOG_PROJECT_KEY || events.length === 0 || process.env.VITEST) return 'dropped';

  const sent = await forwardEvents(
    userId,
    events,
    { apiKey: POSTHOG_PROJECT_KEY, host: POSTHOG_HOST ?? DEFAULT_HOST, salt: POSTHOG_ID_SALT ?? DEFAULT_SALT },
    fetch,
  );
  return sent ? 'forwarded' : 'dropped';
}
