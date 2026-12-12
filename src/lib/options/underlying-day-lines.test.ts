import { describe, expect, it } from 'vitest';

import { openUnderlyings, priorCloseFromDailyBars } from './underlying-day-lines';

function bar(t: number, close: string) {
  return { t, open: close, high: close, low: close, close, volume: '1' };
}
// Daily bars are stamped at 00:00 UTC-ish; noon UTC is the same NY date.
const day = (y: number, m: number, d: number) => Date.UTC(y, m - 1, d, 17, 0);

describe('openUnderlyings', () => {
  it('drops expired lots', () => {
    expect(
      openUnderlyings(
        [
          { underlying: 'AAPL', expirationDate: '2026-12-07' },
          { underlying: 'MSFT', expirationDate: '2026-12-18' },
        ],
        '2026-12-08',
      ),
    ).toEqual(['MSFT']);
  });
  it('keeps a lot expiring today', () => {
    expect(openUnderlyings([{ underlying: 'AAPL', expirationDate: '2026-12-08' }], '2026-12-08')).toEqual(['AAPL']);
  });
  it('dedupes two contracts on one underlying', () => {
    expect(
      openUnderlyings(
        [
          { underlying: 'AAPL', expirationDate: '2026-12-18' },
          { underlying: 'AAPL', expirationDate: '2027-01-15' },
        ],
        '2026-12-08',
      ),
    ).toEqual(['AAPL']);
  });
  it('keeps first-seen order', () => {
    expect(
      openUnderlyings(
        [
          { underlying: 'MSFT', expirationDate: '2026-12-18' },
          { underlying: 'AAPL', expirationDate: '2026-12-18' },
          { underlying: 'MSFT', expirationDate: '2026-12-18' },
        ],
        '2026-12-08',
      ),
    ).toEqual(['MSFT', 'AAPL']);
  });
  it('returns [] for no rows', () => {
    expect(openUnderlyings([], '2026-12-08')).toEqual([]);
  });
});

describe('priorCloseFromDailyBars', () => {
  it('picks the newest bar strictly before the date, ignoring a bar on it', () => {
    const candles = [bar(day(2026, 12, 3), '100'), bar(day(2026, 12, 4), '101.5'), bar(day(2026, 12, 7), '999')];
    expect(priorCloseFromDailyBars(candles, '2026-12-07')).toBe('101.5');
  });
  it('skips across a weekend gap', () => {
    const candles = [bar(day(2026, 12, 3), '100'), bar(day(2026, 12, 4), '102')];
    expect(priorCloseFromDailyBars(candles, '2026-12-07')).toBe('102');
  });
  it('is order independent', () => {
    const candles = [bar(day(2026, 12, 4), '102'), bar(day(2026, 12, 3), '100')];
    expect(priorCloseFromDailyBars(candles, '2026-12-07')).toBe('102');
  });
  it('returns null when there is no earlier bar', () => {
    expect(priorCloseFromDailyBars([bar(day(2026, 12, 7), '100')], '2026-12-07')).toBeNull();
    expect(priorCloseFromDailyBars([], '2026-12-07')).toBeNull();
  });
  it('returns null for a zero close, never "0"', () => {
    expect(priorCloseFromDailyBars([bar(day(2026, 12, 4), '0')], '2026-12-07')).toBeNull();
    expect(priorCloseFromDailyBars([bar(day(2026, 12, 4), '0.00000000')], '2026-12-07')).toBeNull();
  });
  it('normalises the close string', () => {
    expect(priorCloseFromDailyBars([bar(day(2026, 12, 4), '101.50000000')], '2026-12-07')).toBe('101.5');
  });
});
