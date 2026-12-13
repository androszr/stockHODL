import { createHash } from 'node:crypto';

/**
 * Product telemetry, the pure half: validate what the app posts and build the
 * one request PostHog's capture API takes. No env, no `server-only`, no
 * database — the IO seam (`fetch`) is passed in, so the whole path is
 * unit-tested (`batch.test.ts`). `index.ts` next door reads the env and
 * supplies the real `fetch`.
 *
 * Named `telemetry` because `src/lib/analytics` is the portfolio-returns
 * feature. The catalogue of events is `analytics/events.md`.
 *
 * Safe by construction (the analytics contract, rule 4): an event name must be
 * snake_case `object_verb`; a property is a string of at most 64 characters,
 * a finite number or a boolean, under a plain lowercase key; anything else is
 * dropped, never forwarded. The client sanitises the same way
 * (`ios/StockHODL/Telemetry/Telemetry.swift`); this is the second lock.
 */

export const MAX_EVENTS = 50;
export const MAX_PROPERTIES = 20;
export const MAX_STRING = 64;
export const APP_ID = 'stockhodl';

const EVENT_NAME = /^[a-z][a-z0-9]*(_[a-z0-9]+)+$/;
/** No `$` keys: the client never sets PostHog's own fields (`$set`, `distinct_id`, …). */
const PROPERTY_KEY = /^[a-z][a-z0-9_]{0,39}$/;
const RESERVED_KEYS = new Set(['distinct_id', 'app', 'token', 'api_key']);
/** An event older than this, or this far in the future, keeps no client timestamp. */
const TIMESTAMP_WINDOW_MS = 7 * 24 * 60 * 60 * 1000;

export type TelemetryValue = string | number | boolean;

export interface TelemetryEvent {
  event: string;
  properties: Record<string, TelemetryValue>;
  /** ISO 8601, only when the client sent a plausible one. */
  timestamp?: string;
}

function sanitizeProperties(raw: unknown): Record<string, TelemetryValue> {
  const out: Record<string, TelemetryValue> = {};
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return out;
  let kept = 0;
  for (const [key, value] of Object.entries(raw as Record<string, unknown>)) {
    if (kept >= MAX_PROPERTIES) break;
    if (!PROPERTY_KEY.test(key) || RESERVED_KEYS.has(key)) continue;
    if (typeof value === 'string') {
      if (value.length > MAX_STRING) continue;
      out[key] = value;
    } else if (typeof value === 'number') {
      if (!Number.isFinite(value)) continue;
      out[key] = value;
    } else if (typeof value === 'boolean') {
      out[key] = value;
    } else {
      continue;
    }
    kept += 1;
  }
  return out;
}

function sanitizeTimestamp(raw: unknown, now: number): string | undefined {
  if (typeof raw !== 'string' || raw.length > 40) return undefined;
  const at = Date.parse(raw);
  if (Number.isNaN(at) || Math.abs(now - at) > TIMESTAMP_WINDOW_MS) return undefined;
  return new Date(at).toISOString();
}

/**
 * The posted body → the events worth forwarding. Never throws: a body of the
 * wrong shape is `null` (the route answers 400 without detail); a body of the
 * right shape keeps only its well-formed events, at most `MAX_EVENTS`.
 */
export function sanitizeBatch(raw: unknown, now = Date.now()): TelemetryEvent[] | null {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  const events = (raw as { events?: unknown }).events;
  if (!Array.isArray(events)) return null;

  const out: TelemetryEvent[] = [];
  for (const item of events.slice(0, MAX_EVENTS)) {
    if (!item || typeof item !== 'object') continue;
    const { event, properties, timestamp } = item as Record<string, unknown>;
    if (typeof event !== 'string' || event.length > MAX_STRING || !EVENT_NAME.test(event)) continue;
    const at = sanitizeTimestamp(timestamp, now);
    out.push({ event, properties: sanitizeProperties(properties), ...(at ? { timestamp: at } : {}) });
  }
  return out;
}

/**
 * One anonymous id per account, stable across devices and reinstalls, and
 * not reversible to the account id without the salt. Never the email, never
 * the raw user id (the analytics contract, rule 6).
 */
export function distinctIdFor(userId: string, salt: string): string {
  return createHash('sha256').update(`${salt}:${userId}`).digest('hex').slice(0, 32);
}

export interface ForwardConfig {
  apiKey: string;
  host: string;
  salt: string;
}

export type FetchLike = (input: string, init: RequestInit) => Promise<{ ok: boolean; status: number }>;

/** PostHog's batch body: `app` is set here, so a client cannot claim another app. */
export function posthogBatchBody(
  apiKey: string,
  distinctId: string,
  events: TelemetryEvent[],
): { api_key: string; batch: unknown[] } {
  return {
    api_key: apiKey,
    batch: events.map((e) => ({
      event: e.event,
      ...(e.timestamp ? { timestamp: e.timestamp } : {}),
      properties: {
        ...e.properties,
        app: APP_ID,
        distinct_id: distinctId,
        // Anonymous events: no person profile is created or updated.
        $process_person_profile: false,
        $lib: 'stockhodl-server',
      },
    })),
  };
}

/**
 * Forward the events to `${host}/batch/`. Resolves `true` when PostHog took
 * them and `false` on any failure — a network error, a timeout or a non-2xx.
 * Never throws: telemetry must never cost the caller a request.
 */
export async function forwardEvents(
  userId: string,
  events: TelemetryEvent[],
  config: ForwardConfig,
  fetchImpl: FetchLike,
): Promise<boolean> {
  if (events.length === 0) return false;
  const url = `${config.host.replace(/\/+$/, '')}/batch/`;
  try {
    const response = await fetchImpl(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(posthogBatchBody(config.apiKey, distinctIdFor(userId, config.salt), events)),
      signal: AbortSignal.timeout(3000),
    });
    return response.ok;
  } catch {
    return false;
  }
}
