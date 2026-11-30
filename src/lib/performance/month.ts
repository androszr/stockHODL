import 'server-only';

import type { PerformanceMonthResponse } from '@/lib/api/contracts/performance';
import { addDaysIso } from '@/lib/dates';
import { getFxRatesForRange } from '@/lib/fx/nbp';
import { loadDailyClosesByInstrument } from '@/lib/history/portfolio-series';
import { loadHoldingsInputs } from '@/lib/holdings/live-view';
import { readStoredCalendar } from '@/lib/market-data/calendar-store';
import { nyDateISOAt, type CalendarOverride } from '@/lib/market-data/market-clock';
import type { OptionPositionRow } from '@/lib/options/options-payload';
import { loadUserOptionLots } from '@/lib/options/portfolio-series';
import { getRecentOptionValuations } from '@/lib/options/recent-valuations';
import { quantityHeldBefore, type EngineTransaction } from '@/lib/position-engine';
import type { ClosePoint } from '@/lib/trend/day-trend';

import { monthOf, monthSessions, previousSessionISO } from './calendar';
import { composePerformanceMonth, type DayContributions } from './compose';
import { computeOptionContributions, computeStockContributions } from './compute';

/**
 * The Performance tab's one read: a month of closed trading days, computed on
 * the fly from the immutable inputs (the split-adjusted ledger, saved daily
 * closes, saved option marks and closes, NBP rates). No table holds these
 * figures — a backdated edit would invalidate the tail of any snapshot.
 */

const MEMO_TTL_MS = 60_000;
const CLOSE_LOOKBACK_DAYS = 14;

const memo = new Map<string, { at: number; value: PerformanceMonthResponse }>();

export function invalidatePerformanceMemo(userId: string): void {
  for (const key of memo.keys()) {
    if (key.startsWith(`performance:${userId}:`)) memo.delete(key);
  }
}

export interface PerformanceDeps {
  readOverrides(): Promise<CalendarOverride[]>;
  loadTransactions(userId: string): Promise<EngineTransaction[]>;
  loadCloses(
    refs: Array<{ id: string; symbol: string; currency: string }>,
    window: { from: string; to: string },
  ): Promise<Map<string, Map<string, string>>>;
  loadFx(currency: string, from: string, to: string): Promise<Map<string, string>>;
  loadOptionLots(userId: string): Promise<OptionPositionRow[]>;
  loadValuations(tickers: string[], sessions: string[]): Promise<Map<string, ClosePoint[]>>;
}

const liveDeps: PerformanceDeps = {
  readOverrides: async () => (await readStoredCalendar()).overrides,
  loadTransactions: async (userId) => (await loadHoldingsInputs(userId)).rows,
  loadCloses: loadDailyClosesByInstrument,
  loadFx: getFxRatesForRange,
  loadOptionLots: loadUserOptionLots,
  loadValuations: getRecentOptionValuations,
};

export async function getPerformanceMonth(
  userId: string,
  month?: string,
  options: { deps?: PerformanceDeps; nowMs?: number } = {},
): Promise<PerformanceMonthResponse> {
  const deps = options.deps ?? liveDeps;
  const nowMs = options.nowMs ?? Date.now();
  const todayNY = nyDateISOAt(nowMs);
  const latestMonth = monthOf(todayNY);
  const target = month ?? latestMonth;

  const memoKey = `performance:${userId}:${target}`;
  const hit = memo.get(memoKey);
  if (hit && nowMs - hit.at < MEMO_TTL_MS && nowMs >= hit.at) return hit.value;

  const [overrides, txs, lots] = await Promise.all([
    deps.readOverrides(),
    deps.loadTransactions(userId),
    deps.loadOptionLots(userId),
  ]);

  const firstTrade = [...txs.map((tx) => tx.tradeDate), ...lots.map((lot) => lot.tradeDate)].sort()[0];
  const earliestMonth = firstTrade === undefined ? null : monthOf(firstTrade);

  const days = monthSessions(target, overrides, nowMs);
  const sessionDays = days.filter((day) => day.status === 'session').map((day) => day.day);
  const previousOf = new Map<string, string>();
  for (const day of sessionDays) {
    const previous = previousSessionISO(day, overrides);
    if (previous !== null) previousOf.set(day, previous);
  }

  const perDay = new Map<string, DayContributions>();
  if (previousOf.size > 0 && (txs.length > 0 || lots.length > 0)) {
    const computable = [...previousOf.keys()];
    const first = computable[0] as string;
    const last = computable[computable.length - 1] as string;
    const from = addDaysIso(first, -CLOSE_LOOKBACK_DAYS);

    // Only instruments that matter this month: held at the start of the window
    // or traded inside it. A long-closed position must not spend one of the
    // limited provider-backfill slots.
    const windowStart = previousOf.get(first) ?? addDaysIso(first, -1);
    const heldByInstrument = new Map<string, EngineTransaction[]>();
    for (const tx of txs) {
      const list = heldByInstrument.get(tx.instrumentId);
      if (list) list.push(tx);
      else heldByInstrument.set(tx.instrumentId, [tx]);
    }
    const relevant = txs.filter((tx) => {
      const own = heldByInstrument.get(tx.instrumentId) ?? [];
      if (own.some((t) => t.tradeDate > windowStart && t.tradeDate <= last)) return true;
      return quantityHeldBefore(own, addDaysIso(windowStart, 1)).gt(0);
    });
    const refs = [
      ...new Map(
        relevant.map((tx) => [
          tx.instrumentId,
          { id: tx.instrumentId, symbol: tx.symbol, currency: tx.currency },
        ]),
      ).values(),
    ];
    const currencies = new Set(refs.map((ref) => ref.currency));
    if (lots.length > 0) currencies.add('USD');
    currencies.delete('PLN');

    const optionTickers = [...new Set(lots.map((lot) => lot.ticker))];
    const optionSessions = [...new Set([...previousOf.keys(), ...previousOf.values()])];

    const [closesByInstrument, fxEntries, valuations] = await Promise.all([
      refs.length === 0
        ? Promise.resolve(new Map<string, Map<string, string>>())
        : deps.loadCloses(refs, { from, to: last }),
      Promise.all(
        [...currencies].map(
          async (currency) => [currency, await deps.loadFx(currency, from, last)] as const,
        ),
      ),
      deps.loadValuations(optionTickers, optionSessions).catch((error: unknown) => {
        // A missing option reading is named on the day, never zeroed.
        const message = error instanceof Error ? error.message : 'option valuations failed';
        console.error(`Performance options failed: ${message}`);
        return new Map<string, ClosePoint[]>();
      }),
    ]);
    const fxByCurrency = new Map(fxEntries);

    for (const [day, previous] of previousOf) {
      perDay.set(day, {
        stocks: computeStockContributions({
          txs,
          dayISO: day,
          prevSessionISO: previous,
          closesByInstrument,
          fxByCurrency,
        }),
        options: computeOptionContributions({
          lots,
          dayISO: day,
          prevSessionISO: previous,
          valuations,
          fxUsd: fxByCurrency.get('USD')?.get(day),
        }),
      });
    }
  }

  const value = composePerformanceMonth({
    month: target,
    days,
    perDay,
    earliestMonth,
    latestMonth,
    todayNY,
  });
  memo.set(memoKey, { at: nowMs, value });
  return value;
}
