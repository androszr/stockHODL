import { beforeEach, describe, expect, it, vi } from 'vitest';

const h = vi.hoisted(() => ({
  sessionUserId: vi.fn(),
  loadHoldingDayLines: vi.fn(),
}));

vi.mock('server-only', () => ({}));
vi.mock('@/lib/api/mobile/session', () => ({ sessionUserId: h.sessionUserId }));
vi.mock('@/lib/holdings/day-lines-load', () => ({ loadHoldingDayLines: h.loadHoldingDayLines }));

import { GET } from './route';

const PAYLOAD = { sessionDate: null, live: false, window: null, delaySeconds: 900, lines: [] };

beforeEach(() => {
  vi.clearAllMocks();
  h.sessionUserId.mockResolvedValue('user-1');
  h.loadHoldingDayLines.mockResolvedValue(PAYLOAD);
});

describe('GET /api/mobile/v1/series/holdings-day', () => {
  it('401s without a session and never loads', async () => {
    h.sessionUserId.mockResolvedValue(null);
    const response = await GET(new Request('http://localhost/api/mobile/v1/series/holdings-day'));
    expect(response.status).toBe(401);
    expect(h.loadHoldingDayLines).not.toHaveBeenCalled();
    expect(response.headers.get('Cache-Control')).toBe('private, no-store');
  });

  it("loads the session user's own lines", async () => {
    const response = await GET(new Request('http://localhost/api/mobile/v1/series/holdings-day'));
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual(PAYLOAD);
    expect(h.loadHoldingDayLines).toHaveBeenCalledExactlyOnceWith('user-1');
    expect(response.headers.get('Cache-Control')).toBe('private, no-store');
  });

  it('answers 503 when the loader failed', async () => {
    h.loadHoldingDayLines.mockResolvedValue(null);
    const response = await GET(new Request('http://localhost/api/mobile/v1/series/holdings-day'));
    expect(response.status).toBe(503);
    expect(response.headers.get('Cache-Control')).toBe('private, no-store');
  });

  it('ignores a symbols query parameter', async () => {
    await GET(new Request('http://localhost/api/mobile/v1/series/holdings-day?symbols=TSLA'));
    expect(h.loadHoldingDayLines).toHaveBeenCalledExactlyOnceWith('user-1');
  });

  it('answers 200 with private no-store on a successful load', async () => {
    const response = await GET(new Request('http://localhost/api/mobile/v1/series/holdings-day'));
    expect(response.headers.get('Cache-Control')).toContain('no-store');
  });
});
