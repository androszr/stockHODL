import { beforeEach, describe, expect, it, vi } from 'vitest';

const h = vi.hoisted(() => ({
  sessionUserId: vi.fn(),
  loadOptionUnderlyingDayLines: vi.fn(),
}));

vi.mock('server-only', () => ({}));
vi.mock('@/lib/api/mobile/session', () => ({ sessionUserId: h.sessionUserId }));
vi.mock('@/lib/options/underlying-day-lines-load', () => ({
  loadOptionUnderlyingDayLines: h.loadOptionUnderlyingDayLines,
}));

import { GET } from './route';

const URL_ = 'http://localhost/api/mobile/v1/series/options-day';
const PAYLOAD = { sessionDate: null, live: false, window: null, delaySeconds: 900, lines: [] };

beforeEach(() => {
  vi.clearAllMocks();
  h.sessionUserId.mockResolvedValue('user-1');
  h.loadOptionUnderlyingDayLines.mockResolvedValue(PAYLOAD);
});

describe('GET /api/mobile/v1/series/options-day', () => {
  it('401s without a session and never loads', async () => {
    h.sessionUserId.mockResolvedValue(null);
    const response = await GET(new Request(URL_));
    expect(response.status).toBe(401);
    expect(h.loadOptionUnderlyingDayLines).not.toHaveBeenCalled();
    expect(response.headers.get('Cache-Control')).toBe('private, no-store');
  });

  it("loads the session user's own lines", async () => {
    const response = await GET(new Request(URL_));
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual(PAYLOAD);
    expect(h.loadOptionUnderlyingDayLines).toHaveBeenCalledExactlyOnceWith('user-1');
    expect(response.headers.get('Cache-Control')).toBe('private, no-store');
  });

  it('answers 503 when the loader failed', async () => {
    h.loadOptionUnderlyingDayLines.mockResolvedValue(null);
    const response = await GET(new Request(URL_));
    expect(response.status).toBe(503);
    expect(response.headers.get('Cache-Control')).toBe('private, no-store');
  });

  it('ignores a symbols query parameter', async () => {
    await GET(new Request(`${URL_}?symbols=TSLA`));
    expect(h.loadOptionUnderlyingDayLines).toHaveBeenCalledExactlyOnceWith('user-1');
  });
});
