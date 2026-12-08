import 'server-only';

import { eq, inArray } from 'drizzle-orm';

import type { HoldingsDayLinesContract } from '@/lib/api/contracts/holdings-day-lines';
import { resolveRange } from '@/lib/charts/ranges';
import { addDaysIso } from '@/lib/dates';
import { db, instruments, optionPositions } from '@/lib/db';
import { fetchMarketStatusBestEffort } from '@/lib/holdings/live-view';
import {
  buildHoldingDayLines,
  chartedSessionDate,
  type DayLineInstrument,
} from '@/lib/holdings/day-lines';
import { loadIntradayCandles, MAX_INTRADAY_SYMBOLS } from '@/lib/history/portfolio-series';
import { getPriorClosesBySymbol } from '@/lib/history/prior-closes';
import { massiveProvider } from '@/lib/market-data/massive';
import { nyDateISOAt } from '@/lib/market-data/market-clock';
import { loadSplits } from '@/lib/splits/store';

import { openUnderlyings, priorCloseFromDailyBars } from './underlying-day-lines';

/**
 * The server half of the Options cards' underlying day charts
 * (plans/2026-12-08-options-price-and-day-chart.md). A SIBLING of
 * `loadHoldingDayLines`, deliberately: option data never enters the Holdings
 * loader, vendor batch or door (the options/holdings isolation rule), so the
 * same PURE builder runs here over the distinct underlyings of the caller's
 * unexpired option lots instead. The answer is the Holdings contract
 * verbatim, with one difference a reader must not miss: each line's
 * `instrumentId` is the underlying SYMBOL, not an instrument uuid.
 *
 * Baseline order: the stored `price_snapshots` close before the charted date
 * (an underlying also held as stock shows the same baseline as its Holdings
 * card), then the provider's adjusted daily bar strictly before that date
 * (an underlying held only through options has no stored close), else
 * `no_baseline`. The vendor-quote `prevClose` fallback is not used: no equity
 * quote is loaded here.
 *
 * NEVER throws. A failed load is `null` (the route's 503); the deliberate
 * empty payload is only for "no unexpired lots" and the intraday bound.
 */

function emptyPayload(): HoldingsDayLinesContract {
  return {
    sessionDate: null,
    live: false,
    window: null,
    delaySeconds: massiveProvider.delaySeconds,
    lines: [],
  };
}

function logFailure(what: string, error: unknown): void {
  const message = error instanceof Error ? error.message : 'unknown failure';
  console.error(`[option-underlying-day-lines] ${what}: ${message}`);
}

/**
 * A completed session's close never changes, so a FOUND daily-bar close is
 * memoised per `symbol:date`; misses are not. Bounded, insertion order is
 * eviction order (the `prior-closes.ts` shape).
 */
const MAX_MEMO_ENTRIES = 200;
const dailyCloseMemo = new Map<string, string>();

function remember(key: string, close: string): void {
  if (dailyCloseMemo.size >= MAX_MEMO_ENTRIES) {
    const oldest = dailyCloseMemo.keys().next().value;
    if (oldest !== undefined) dailyCloseMemo.delete(oldest);
  }
  dailyCloseMemo.set(key, close);
}

export async function loadOptionUnderlyingDayLines(
  userId: string,
): Promise<HoldingsDayLinesContract | null> {
  try {
    const nowMs = Date.now();
    const today = nyDateISOAt(nowMs);

    const rows = await db
      .select({
        underlying: optionPositions.underlying,
        expirationDate: optionPositions.expirationDate,
      })
      .from(optionPositions)
      .where(eq(optionPositions.userId, userId));

    const symbols = openUnderlyings(rows, today);
    if (symbols.length === 0) return emptyPayload();
    if (symbols.length > MAX_INTRADAY_SYMBOLS) {
      console.error(
        `[option-underlying-day-lines] ${symbols.length} underlyings exceed the intraday bound of ${MAX_INTRADAY_SYMBOLS}; no card charts`,
      );
      return emptyPayload();
    }

    // The line key is the symbol (see the header); every underlying is USD.
    const dayInstruments: DayLineInstrument[] = symbols.map((symbol) => ({
      instrumentId: symbol,
      symbol,
      currency: 'USD',
    }));

    const resolved = resolveRange('1D', { today, anchorDate: addDaysIso(today, -30) });
    if (resolved === null || resolved.kind !== 'intraday') return null;

    const [candles, overrides] = await Promise.all([
      loadIntradayCandles(
        dayInstruments.map((instrument) => ({
          id: instrument.instrumentId,
          symbol: instrument.symbol,
          currency: instrument.currency,
        })),
        resolved,
      ),
      massiveProvider.getCalendarOverrides(),
    ]);

    const sessionDate = chartedSessionDate({ instruments: dayInstruments, candles, overrides });
    if (sessionDate === null) {
      // `loadIntradayCandles` swallows per-symbol errors into `[]`; no bar for
      // any underlying in the whole lookback is a failed read, not a day.
      logFailure('no intraday bars for any underlying', new Error('empty'));
      return null;
    }

    let priorCloses = new Map<string, string>();
    try {
      priorCloses = new Map(await getPriorClosesBySymbol(symbols, sessionDate));
    } catch (error) {
      logFailure('prior closes unavailable', error);
    }

    // Underlyings with no stored close: the adjusted daily bar before the
    // charted date. Sequential — the provider says never Promise.all a set.
    for (const symbol of symbols) {
      if (priorCloses.has(symbol)) continue;
      const key = `${symbol}:${sessionDate}`;
      const known = dailyCloseMemo.get(key);
      if (known !== undefined) {
        priorCloses.set(symbol, known);
        continue;
      }
      try {
        const bars = await massiveProvider.getDailyCloses(
          symbol,
          addDaysIso(sessionDate, -10),
          addDaysIso(sessionDate, -1),
        );
        const close = priorCloseFromDailyBars(bars, sessionDate);
        if (close !== null) {
          remember(key, close);
          priorCloses.set(symbol, close);
        }
      } catch (error) {
        logFailure(`daily bars unavailable for ${symbol}`, error);
      }
    }

    // Splits: ids by symbol for the underlyings that have an instruments row,
    // then the split dates mapped back to the symbol key.
    const splitDates = new Map<string, Set<string>>();
    try {
      const idRows = await db
        .select({ id: instruments.id, symbol: instruments.symbol })
        .from(instruments)
        .where(inArray(instruments.symbol, symbols));
      const symbolById = new Map(idRows.map((row) => [row.id, row.symbol]));
      const splits = await loadSplits(idRows.map((row) => row.id));
      for (const [instrumentId, events] of splits) {
        const symbol = symbolById.get(instrumentId);
        if (symbol === undefined) continue;
        splitDates.set(symbol, new Set(events.map((event) => event.executionDate)));
      }
    } catch (error) {
      logFailure('split lookup unavailable', error);
    }

    const market = await fetchMarketStatusBestEffort();

    return buildHoldingDayLines({
      instruments: dayInstruments,
      candles,
      priorCloses,
      vendorPrevCloses: new Map(),
      splitDates,
      overrides,
      nowMs,
      marketStatus: market.status,
      delaySeconds: massiveProvider.delaySeconds,
    });
  } catch (error) {
    logFailure('load failed', error);
    return null;
  }
}
