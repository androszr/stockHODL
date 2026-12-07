import 'server-only';

import type { HoldingsDayLinesContract } from '@/lib/api/contracts/holdings-day-lines';
import { resolveRange } from '@/lib/charts/ranges';
import { addDaysIso } from '@/lib/dates';
import { getPriorClosesBySymbol } from '@/lib/history/prior-closes';
import { loadIntradayCandles, MAX_INTRADAY_SYMBOLS } from '@/lib/history/portfolio-series';
import { massiveProvider } from '@/lib/market-data/massive';
import { nyDateISOAt } from '@/lib/market-data/market-clock';
import { computePositions } from '@/lib/position-engine';
import { loadSplits } from '@/lib/splits/store';

import { buildHoldingDayLines, chartedSessionDate, type DayLineInstrument } from './day-lines';
import { loadHoldingsInputs } from './live-view';

/**
 * The server half of the Holdings row day charts: load everything the pure
 * builder needs, once, for ALL held stocks (plans/2026-12-07-holdings-row-day-
 * chart.md). NEVER throws. A FAILED load answers `null` (logged with its
 * message only) and the route turns that into a 503, so the phone keeps
 * drawing what it already has instead of applying an empty "success". The
 * deliberate empty payload is reserved for the intraday bound and for a book
 * with nothing to chart.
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
  console.error(`[holding-day-lines] ${what}: ${message}`);
}

export async function loadHoldingDayLines(
  userId: string,
): Promise<HoldingsDayLinesContract | null> {
  try {
    const { rows, inputs, quotes } = await loadHoldingsInputs(userId);

    // Open positions only — a fully sold stock has no card.
    const openIds = new Set(
      computePositions(rows)
        .filter((position) => position.quantity.greaterThan(0))
        .map((position) => position.instrumentId),
    );
    const byId = new Map<string, DayLineInstrument>();
    for (const row of rows) {
      if (!openIds.has(row.instrumentId) || byId.has(row.instrumentId)) continue;
      byId.set(row.instrumentId, {
        instrumentId: row.instrumentId,
        symbol: row.symbol,
        currency: row.currency,
      });
    }
    const instruments = [...byId.values()];
    if (instruments.length === 0) return emptyPayload();

    const usd = instruments.filter((instrument) => instrument.currency === 'USD');
    if (usd.length > MAX_INTRADAY_SYMBOLS) {
      console.error(
        `[holding-day-lines] ${usd.length} US stocks exceed the intraday bound of ${MAX_INTRADAY_SYMBOLS}; no row charts`,
      );
      return emptyPayload();
    }

    const nowMs = Date.now();
    const today = nyDateISOAt(nowMs);
    const resolved = resolveRange('1D', { today, anchorDate: addDaysIso(today, -30) });
    if (resolved === null || resolved.kind !== 'intraday') return null;

    const [candles, overrides] = await Promise.all([
      loadIntradayCandles(
        usd.map((instrument) => ({
          id: instrument.instrumentId,
          symbol: instrument.symbol,
          currency: instrument.currency,
        })),
        resolved,
      ),
      massiveProvider.getCalendarOverrides(),
    ]);

    const sessionDate = chartedSessionDate({ instruments, candles, overrides });
    if (sessionDate === null && usd.length > 0) {
      // `loadIntradayCandles` swallows per-symbol errors into `[]`; no bar for
      // any held US stock in the whole lookback is a failed read, not a day.
      logFailure('no intraday bars for any held stock', new Error('empty'));
      return null;
    }

    // The baseline lookup throws by contract; contain it so the payload
    // degrades to the vendor fallback / `no_baseline` instead of failing.
    let priorCloses = new Map<string, string>();
    if (sessionDate !== null) {
      try {
        priorCloses = await getPriorClosesBySymbol(
          usd.map((instrument) => instrument.symbol),
          sessionDate,
        );
      } catch (error) {
        logFailure('prior closes unavailable', error);
      }
    }

    const splits = await loadSplits(usd.map((instrument) => instrument.instrumentId));
    const splitDates = new Map<string, Set<string>>();
    for (const [instrumentId, events] of splits) {
      splitDates.set(instrumentId, new Set(events.map((event) => event.executionDate)));
    }

    const vendorPrevCloses = new Map<string, string | null>();
    for (const instrument of usd) {
      vendorPrevCloses.set(instrument.symbol, quotes.get(instrument.symbol)?.prevClose ?? null);
    }

    return buildHoldingDayLines({
      instruments,
      candles,
      priorCloses,
      vendorPrevCloses,
      splitDates,
      overrides,
      nowMs,
      marketStatus: inputs.market.status,
      delaySeconds: massiveProvider.delaySeconds,
    });
  } catch (error) {
    logFailure('load failed', error);
    return null;
  }
}
