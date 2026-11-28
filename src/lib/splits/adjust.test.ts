import { describe, expect, it } from 'vitest';

import { computePositions, quantityHeldBefore, type EngineTransaction } from '@/lib/position-engine';

import { applySplits, groupSplits, splitFactor, type SplitEvent } from './adjust';

const SNDK = 'inst-sndk';

function tx(over: Partial<EngineTransaction>): EngineTransaction {
  return {
    id: over.id ?? 't1',
    instrumentId: SNDK,
    symbol: 'SNDK',
    displayName: 'Sandisk',
    currency: 'USD',
    side: 'buy',
    quantity: '5',
    price: '837.14',
    fees: '0',
    fxRateToBase: '4',
    tradeDate: '2026-11-05',
    createdAt: new Date('2026-11-05T19:34:43Z'),
    ...over,
  };
}

// The real vendor answer for SNDK: today's 1→8, plus the previous SanDisk's
// 2004 split under the reused ticker.
const SNDK_SPLITS: SplitEvent[] = [
  { instrumentId: SNDK, executionDate: '2026-11-20', splitFrom: '1', splitTo: '8' },
  { instrumentId: SNDK, executionDate: '2004-02-19', splitFrom: '1', splitTo: '2' },
];
const splits = groupSplits(SNDK_SPLITS);

describe('splitFactor', () => {
  it('applies a split that executed after the trade', () => {
    expect(splitFactor(SNDK_SPLITS, '2026-11-05').toString()).toBe('8');
  });

  it('does not apply a split on the trade date — that trade is already post-split', () => {
    expect(splitFactor(SNDK_SPLITS, '2026-11-20').toString()).toBe('1');
  });

  it('ignores a reused ticker’s ancient split before the ledger starts', () => {
    expect(splitFactor(SNDK_SPLITS, '2025-02-24').toString()).toBe('8');
  });

  it('compounds successive splits', () => {
    expect(splitFactor(SNDK_SPLITS, '2003-01-01').toString()).toBe('16');
  });

  it('handles a reverse split', () => {
    const reverse = [{ instrumentId: 'x', executionDate: '2026-01-10', splitFrom: '10', splitTo: '1' }];
    expect(splitFactor(reverse, '2025-12-01').toString()).toBe('0.1');
  });

  it('with an as-of date, only counts splits strictly before it', () => {
    expect(splitFactor(SNDK_SPLITS, '2026-11-05', '2026-11-20').toString()).toBe('1');
    expect(splitFactor(SNDK_SPLITS, '2026-11-05', '2026-11-21').toString()).toBe('8');
  });

  it('ignores a malformed ratio instead of dividing by zero', () => {
    const bad = [{ instrumentId: 'x', executionDate: '2026-01-10', splitFrom: '0', splitTo: '8' }];
    expect(splitFactor(bad, '2025-12-01').toString()).toBe('1');
  });
});

describe('applySplits', () => {
  it('re-expresses quantity and price, keeping the cash and every other field', () => {
    const [adjusted] = applySplits([tx({})], splits);
    expect(adjusted.quantity).toBe('40');
    expect(adjusted.price).toBe('104.6425');
    expect(adjusted.fees).toBe('0');
    expect(adjusted.tradeDate).toBe('2026-11-05');
    expect(adjusted.fxRateToBase).toBe('4');
  });

  it('carries a richer row type through (portfolio scope)', () => {
    const rows = [{ ...tx({}), portfolioId: 'p1' }];
    const [adjusted] = applySplits(rows, splits);
    expect(adjusted.portfolioId).toBe('p1');
  });

  it('leaves other instruments and post-split trades alone', () => {
    const other = tx({ id: 't2', instrumentId: 'inst-aapl', symbol: 'AAPL' });
    const after = tx({ id: 't3', tradeDate: '2026-11-24', quantity: '10', price: '78' });
    const [a, b] = applySplits([other, after], splits);
    expect(a).toBe(other);
    expect(b).toBe(after);
  });

  it('with no splits returns the rows unchanged', () => {
    const row = tx({});
    expect(applySplits([row], new Map())[0]).toBe(row);
  });
});

describe('the SNDK regression, end to end through the engine', () => {
  const quote = new Map([['SNDK', { price: '85.36', currency: 'USD' }]]);
  const fx = new Map([['USD', '4']]);

  it('unadjusted, the position shows a ~90% phantom loss (the bug)', () => {
    const [p] = computePositions([tx({})], quote, fx);
    expect(p.quantity.toString()).toBe('5');
    expect(p.unrealizedPLN?.toString()).toBe('-15035.6'); // 5×85.36×4 − 4185.7×4
  });

  it('adjusted, it holds 40 shares at the same cost and shows the real result', () => {
    const [p] = computePositions(applySplits([tx({})], splits), quote, fx);
    expect(p.quantity.toString()).toBe('40');
    expect(p.costBasisPLN.toString()).toBe('16742.8');
    expect(p.avgCost?.toString()).toBe('104.6425');
    // 40 × 85.36 × 4 − 16742.8
    expect(p.unrealizedPLN?.toString()).toBe('-3085.2');
  });

  it('a sell entered in post-split shares closes the adjusted position cleanly', () => {
    const sell = tx({ id: 's1', side: 'sell', quantity: '40', price: '90', tradeDate: '2026-11-25' });
    const [p] = computePositions(applySplits([tx({}), sell], splits), quote, fx);
    expect(p.quantity.isZero()).toBe(true);
    expect(p.oversold).toBe(false);
    // (40×90 − 4185.7) × 4
    expect(p.realizedPLN.toString()).toBe('-2342.8');
  });

  it('dividend eligibility counts shares in the ex-date’s own terms', () => {
    const rows = [tx({})];
    const before = '2026-11-20';
    const after = '2026-12-10';
    expect(quantityHeldBefore(applySplits(rows, splits, before), before).toString()).toBe('5');
    expect(quantityHeldBefore(applySplits(rows, splits, after), after).toString()).toBe('40');
  });
});
