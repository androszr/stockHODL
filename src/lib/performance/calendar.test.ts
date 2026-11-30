import { describe, expect, it } from 'vitest';

import { monthLabel, monthOf, monthSessions, previousSessionISO } from './calendar';

// November 2026 is on EST (UTC-5): 12:00 NY = 17:00Z, 18:00 NY = 23:00Z.
const noon = (day: string) => Date.parse(`${day}T17:00:00Z`);
const evening = (day: string) => Date.parse(`${day}T23:00:00Z`);

describe('performance calendar', () => {
  it('lists Monday to Friday only', () => {
    const days = monthSessions('2026-11', [], evening('2026-12-15'));
    expect(days).toHaveLength(21);
    expect(days[0]).toMatchObject({ day: '2026-11-02', weekday: 1 });
    expect(days.every((d) => d.weekday >= 1 && d.weekday <= 5)).toBe(true);
    expect(days.some((d) => d.day === '2026-11-07')).toBe(false);
  });

  it('marks a holiday override', () => {
    const days = monthSessions('2026-11', [{ date: '2026-11-26', status: 'closed' }], evening('2026-12-15'));
    expect(days.find((d) => d.day === '2026-11-26')?.status).toBe('holiday');
    expect(days.find((d) => d.day === '2026-11-25')?.status).toBe('session');
  });

  it('keeps today open before the close and a session after it', () => {
    expect(monthSessions('2026-11', [], noon('2026-11-18')).find((d) => d.day === '2026-11-18')?.status).toBe('open');
    expect(monthSessions('2026-11', [], evening('2026-11-18')).find((d) => d.day === '2026-11-18')?.status).toBe('session');
  });

  it('marks later weekdays as future', () => {
    const days = monthSessions('2026-11', [], noon('2026-11-18'));
    expect(days.find((d) => d.day === '2026-11-19')?.status).toBe('future');
    expect(days.find((d) => d.day === '2026-11-17')?.status).toBe('session');
  });

  it('finds the previous session across a weekend and a holiday', () => {
    expect(previousSessionISO('2026-11-23', [])).toBe('2026-11-20');
    expect(previousSessionISO('2026-11-27', [{ date: '2026-11-26', status: 'closed' }])).toBe('2026-11-25');
  });

  it('labels months', () => {
    expect(monthLabel('2026-11')).toBe('November 2026');
    expect(monthOf('2026-11-18')).toBe('2026-11');
  });
});
