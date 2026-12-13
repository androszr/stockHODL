import { describe, expect, it, vi } from 'vitest';

import {
  distinctIdFor,
  type FetchLike,
  forwardEvents,
  MAX_EVENTS,
  posthogBatchBody,
  sanitizeBatch,
} from '@/lib/telemetry/batch';

const NOW = Date.parse('2026-12-13T12:00:00Z');
const CONFIG = { apiKey: 'phc_test', host: 'https://eu.i.posthog.com/', salt: 'salt-salt' };

describe('sanitizeBatch', () => {
  it('refuses a body of the wrong shape', () => {
    expect(sanitizeBatch(null, NOW)).toBeNull();
    expect(sanitizeBatch([], NOW)).toBeNull();
    expect(sanitizeBatch({ events: 'x' }, NOW)).toBeNull();
    expect(sanitizeBatch({}, NOW)).toBeNull();
  });

  it('keeps only snake_case object_verb names', () => {
    const out = sanitizeBatch(
      {
        events: [
          { event: 'transaction_created' },
          { event: 'Transaction_Created' },
          { event: 'created' },
          { event: '$pageview' },
          { event: 'a'.repeat(70) + '_x' },
          { event: 42 },
          'nope',
        ],
      },
      NOW,
    );
    expect(out?.map((e) => e.event)).toEqual(['transaction_created']);
  });

  it('caps the batch at MAX_EVENTS', () => {
    const events = Array.from({ length: MAX_EVENTS + 10 }, () => ({ event: 'screen_viewed' }));
    expect(sanitizeBatch({ events }, NOW)).toHaveLength(MAX_EVENTS);
  });

  it('strips unsafe properties and reserved keys', () => {
    const [event] = sanitizeBatch(
      {
        events: [
          {
            event: 'screen_viewed',
            properties: {
              screen: 'holdings',
              count: 3,
              ok: true,
              long: 'x'.repeat(65),
              nested: { a: 1 },
              list: [1],
              nan: Number.NaN,
              nothing: null,
              $set: 'x',
              distinct_id: 'spoof',
              app: 'other',
              'Bad Key': 'x',
            },
          },
        ],
      },
      NOW,
    )!;
    expect(event.properties).toEqual({ screen: 'holdings', count: 3, ok: true });
  });

  it('keeps at most 20 properties', () => {
    const properties = Object.fromEntries(Array.from({ length: 30 }, (_, i) => [`k${i}`, i]));
    const [event] = sanitizeBatch({ events: [{ event: 'screen_viewed', properties }] }, NOW)!;
    expect(Object.keys(event.properties)).toHaveLength(20);
  });

  it('keeps a plausible timestamp and drops an implausible one', () => {
    const out = sanitizeBatch(
      {
        events: [
          { event: 'app_opened', timestamp: '2026-12-13T11:59:00Z' },
          { event: 'app_opened', timestamp: '2020-01-01T00:00:00Z' },
          { event: 'app_opened', timestamp: 'yesterday' },
        ],
      },
      NOW,
    )!;
    expect(out[0].timestamp).toBe('2026-12-13T11:59:00.000Z');
    expect(out[1].timestamp).toBeUndefined();
    expect(out[2].timestamp).toBeUndefined();
  });
});

describe('distinctIdFor', () => {
  it('is stable, salted, and never the user id', () => {
    const a = distinctIdFor('user-1', 'salt-a');
    expect(a).toBe(distinctIdFor('user-1', 'salt-a'));
    expect(a).not.toBe(distinctIdFor('user-1', 'salt-b'));
    expect(a).not.toContain('user-1');
    expect(a).toMatch(/^[0-9a-f]{32}$/);
  });
});

describe('posthogBatchBody', () => {
  it('sets app and the anonymous id over anything the client sent', () => {
    const body = posthogBatchBody('phc_test', 'anon', [
      { event: 'app_opened', properties: { platform: 'ios' }, timestamp: '2026-12-13T11:59:00.000Z' },
    ]);
    expect(body.api_key).toBe('phc_test');
    expect(body.batch[0]).toEqual({
      event: 'app_opened',
      timestamp: '2026-12-13T11:59:00.000Z',
      properties: {
        platform: 'ios',
        app: 'stockhodl',
        distinct_id: 'anon',
        $process_person_profile: false,
        $lib: 'stockhodl-server',
      },
    });
  });
});

describe('forwardEvents', () => {
  const events = [{ event: 'app_opened', properties: {} }];

  it('posts the batch to <host>/batch/', async () => {
    const fetchImpl = vi.fn<FetchLike>().mockResolvedValue({ ok: true, status: 200 });
    expect(await forwardEvents('user-1', events, CONFIG, fetchImpl)).toBe(true);
    const [url, init] = fetchImpl.mock.calls[0];
    expect(url).toBe('https://eu.i.posthog.com/batch/');
    expect(init.method).toBe('POST');
    const body = JSON.parse(init.body as string);
    expect(body.batch[0].properties.distinct_id).toBe(distinctIdFor('user-1', 'salt-salt'));
    expect(init.body).not.toContain('user-1');
  });

  it('never throws, and reports false on failure', async () => {
    const throwing = vi.fn<FetchLike>().mockRejectedValue(new Error('down'));
    expect(await forwardEvents('user-1', events, CONFIG, throwing)).toBe(false);
    const refusing = vi.fn<FetchLike>().mockResolvedValue({ ok: false, status: 401 });
    expect(await forwardEvents('user-1', events, CONFIG, refusing)).toBe(false);
  });

  it('sends nothing for an empty batch', async () => {
    const fetchImpl = vi.fn<FetchLike>();
    expect(await forwardEvents('user-1', [], CONFIG, fetchImpl)).toBe(false);
    expect(fetchImpl).not.toHaveBeenCalled();
  });
});
