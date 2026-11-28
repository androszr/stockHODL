import { describe, expect, it, vi } from 'vitest';

vi.mock('server-only', () => ({}));
vi.mock('@/lib/db', () => ({
  db: {},
  priceHistoryCoverage: {},
  priceSnapshots: {},
  stockSplits: {},
}));

import type { SplitInfo } from '@/lib/market-data/provider';

import { syncSplitsWith, type SplitSyncDeps, type StoredSplitRow } from './store';

const SNDK_VENDOR: SplitInfo[] = [
  { vendorId: 'old', executionDate: '2004-02-19', splitFrom: '1', splitTo: '2' },
  { vendorId: 'new', executionDate: '2026-11-20', splitFrom: '1', splitTo: '8' },
];

function harness(over: Partial<SplitSyncDeps> & { known?: string[] } = {}) {
  const stored: { instrumentId: string; rows: StoredSplitRow[] }[] = [];
  const deps: SplitSyncDeps = {
    fetchSplits: vi.fn(async () => SNDK_VENDOR),
    storedVendorIds: vi.fn(async () => new Set(over.known ?? [])),
    storeAndPurge: vi.fn(async (instrumentId, rows) => {
      stored.push({ instrumentId, rows });
    }),
    todayISO: () => '2026-11-28',
    ...over,
  };
  return { deps, stored };
}

const SNDK = { id: 'inst-sndk', symbol: 'SNDK', currency: 'USD' };

describe('syncSplitsWith', () => {
  it('stores new executed splits and purges history in the same call', async () => {
    const { deps, stored } = harness();
    expect(await syncSplitsWith(deps, [SNDK])).toBe(2);
    expect(stored).toHaveLength(1);
    expect(stored[0].instrumentId).toBe('inst-sndk');
    expect(stored[0].rows.map((r) => r.vendorEventId)).toEqual(['old', 'new']);
    expect(stored[0].rows[1]).toMatchObject({
      executionDate: '2026-11-20',
      splitFrom: '1',
      splitTo: '8',
    });
  });

  it('does nothing — no purge — when every split is already stored', async () => {
    const { deps, stored } = harness({ known: ['old', 'new'] });
    expect(await syncSplitsWith(deps, [SNDK])).toBe(0);
    expect(stored).toHaveLength(0);
  });

  it('stores only the split it has not seen', async () => {
    const { deps, stored } = harness({ known: ['old'] });
    expect(await syncSplitsWith(deps, [SNDK])).toBe(1);
    expect(stored[0].rows.map((r) => r.vendorEventId)).toEqual(['new']);
  });

  it('never stores a split whose execution date has not arrived', async () => {
    const { deps, stored } = harness({ todayISO: () => '2026-11-19', known: ['old'] });
    expect(await syncSplitsWith(deps, [SNDK])).toBe(0);
    expect(stored).toHaveLength(0);
  });

  it('skips non-USD instruments without asking the vendor', async () => {
    const { deps } = harness();
    await syncSplitsWith(deps, [{ id: 'x', symbol: 'CDR.WA', currency: 'PLN' }]);
    expect(deps.fetchSplits).not.toHaveBeenCalled();
  });

  it('a vendor failure on one symbol does not stop the next', async () => {
    const { deps, stored } = harness({
      fetchSplits: vi.fn(async (symbol: string) => {
        if (symbol === 'BAD') throw new Error('boom');
        return SNDK_VENDOR;
      }),
    });
    vi.spyOn(console, 'error').mockImplementation(() => {});
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    const n = await syncSplitsWith(deps, [{ id: 'b', symbol: 'BAD', currency: 'USD' }, SNDK]);
    expect(n).toBe(2);
    expect(stored.map((s) => s.instrumentId)).toEqual(['inst-sndk']);
  });
});
