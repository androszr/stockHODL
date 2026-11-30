import { addDaysIso } from '@/lib/dates';
import {
  nyDateISOAt,
  regularSessionFor,
  type CalendarOverride,
} from '@/lib/market-data/market-clock';

/**
 * The pure calendar half of the Performance tab: which Monday-to-Friday dates
 * a month has and what each one is right now. No money, no IO.
 */

export type PerformanceDayStatus = 'session' | 'open' | 'future' | 'holiday';

export interface CalendarDay {
  /** 'YYYY-MM-DD'. */
  day: string;
  /** 1 = Monday … 5 = Friday. */
  weekday: 1 | 2 | 3 | 4 | 5;
  status: PerformanceDayStatus;
}

const MONTH_NAMES = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
] as const;

/** 'YYYY-MM-DD' → 'YYYY-MM'. */
export function monthOf(dateISO: string): string {
  return dateISO.slice(0, 7);
}

/** '2026-11' → 'November 2026'. Hand-rolled so every ICU prints the same text. */
export function monthLabel(month: string): string {
  const [year, monthNumber] = month.split('-');
  const name = MONTH_NAMES[Number.parseInt(monthNumber ?? '1', 10) - 1] ?? '';
  return `${name} ${year}`;
}

function weekdayOfISO(dateISO: string): number {
  // A calendar date, not money: noon UTC keeps the weekday stable on any host.
  return new Date(`${dateISO}T12:00:00Z`).getUTCDay();
}

/** Every Monday-to-Friday date of `month`, oldest first, with its status at `nowMs`. */
export function monthSessions(
  month: string,
  overrides: readonly CalendarOverride[],
  nowMs: number,
): CalendarDay[] {
  const today = nyDateISOAt(nowMs);
  const days: CalendarDay[] = [];
  for (let day = `${month}-01`; monthOf(day) === month; day = addDaysIso(day, 1)) {
    const weekday = weekdayOfISO(day);
    if (weekday === 0 || weekday === 6) continue;
    const session = regularSessionFor(day, overrides);
    let status: PerformanceDayStatus;
    if (session === null) status = 'holiday';
    else if (day > today) status = 'future';
    else if (day === today && nowMs < session.closeMs) status = 'open';
    else status = 'session';
    days.push({ day, weekday: weekday as CalendarDay['weekday'], status });
  }
  return days;
}

/** The newest session strictly before `dayISO` (a 14-day backward scan), or null. */
export function previousSessionISO(
  dayISO: string,
  overrides: readonly CalendarOverride[],
): string | null {
  let day = dayISO;
  for (let index = 0; index < 14; index++) {
    day = addDaysIso(day, -1);
    if (regularSessionFor(day, overrides)) return day;
  }
  return null;
}
