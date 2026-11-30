import { describe, expect, it } from 'vitest';

import type { OptionPositionRow } from '@/lib/options/options-payload';
import type { EngineTransaction } from '@/lib/position-engine';

import { computeOptionContributions, computeStockContributions, roundGrosz, sumRounded } from './compute';
import { dec } from '@/lib/money';

let seq = 0;
function tx(over: Partial<EngineTransaction> & Pick<EngineTransaction, 'side' | 'quantity' | 'price' | 'tradeDate'>): EngineTransaction {
  seq += 1;
  return {
    id: `tx-${String(seq).padStart(4, '0')}`,
    instrumentId: 'i-aapl',
    symbol: 'AAPL',
    displayName: 'Apple',
    currency: 'USD',
    fees: '0',
    fxRateToBase: '4',
    createdAt: new Date(2026, 0, 1, 0, 0, seq),
    ...over,
  };
}

// Mon 2026-11-16 is the day, Fri 2026-11-13 the previous session.
const D = '2026-11-16';
const P = '2026-11-13';
const fx = new Map([['USD', new Map([[D, '4']])]]);
const closes = (entries: Record<string, string>, id = 'i-aapl') =>
  new Map([[id, new Map(Object.entries(entries))]]);

function stocks(txs: EngineTransaction[], c: ReturnType<typeof closes>, fxMap = fx) {
  return computeStockContributions({ txs, dayISO: D, prevSessionISO: P, closesByInstrument: c, fxByCurrency: fxMap });
}

describe('computeStockContributions', () => {
  it('(a) prices a holding held through the day by its move', () => {
    const [row] = stocks([tx({ side: 'buy', quantity: '10', price: '100', tradeDate: '2026-11-02' })], closes({ [P]: '100', [D]: '103.333' }));
    expect(row.amountPLN?.toString()).toBe('133.32'); // 10 * 3.333 * 4 = 133.32
    expect(row.priced).toBe('close');
  });

  it('(b) a buy on the day measures from its own price, not the previous close', () => {
    const [row] = stocks(
      [tx({ side: 'buy', quantity: '10', price: '101', fees: '1', tradeDate: D })],
      closes({ [D]: '103' }), // no close on P at all
    );
    expect(row.amountPLN?.toString()).toBe(String((10 * 2 - 1) * 4)); // 76
  });

  it('(c) a full sell needs no close on the day', () => {
    const [row] = stocks(
      [
        tx({ side: 'buy', quantity: '10', price: '90', tradeDate: '2026-11-02' }),
        tx({ side: 'sell', quantity: '10', price: '105', fees: '2', tradeDate: D }),
      ],
      closes({ [P]: '100' }),
    );
    expect(row.amountPLN?.toString()).toBe(String((10 * 5 - 2) * 4)); // 192
  });

  it('(d) a buy and a sell of the same shares on one day nets the spread less both fees', () => {
    const [row] = stocks(
      [
        tx({ side: 'buy', quantity: '5', price: '100', fees: '1', tradeDate: D }),
        tx({ side: 'sell', quantity: '5', price: '104', fees: '1', tradeDate: D }),
      ],
      closes({}),
    );
    expect(row.amountPLN?.toString()).toBe(String((5 * 4 - 2) * 4)); // 72
  });

  it('(e) a Saturday buy counts on Monday', () => {
    const [row] = stocks(
      [tx({ side: 'buy', quantity: '2', price: '100', tradeDate: '2026-11-14' })],
      closes({ [D]: '110' }),
    );
    expect(row.amountPLN?.toString()).toBe(String(2 * 10 * 4));
  });

  it('(f) a missing close names the holding and leaves the others priced', () => {
    const rows = stocks(
      [
        tx({ side: 'buy', quantity: '1', price: '10', tradeDate: '2026-11-02' }),
        tx({ side: 'buy', quantity: '1', price: '10', tradeDate: '2026-11-02', instrumentId: 'i-msft', symbol: 'MSFT' }),
      ],
      new Map([
        ['i-aapl', new Map([[P, '10']])],
        ['i-msft', new Map([[P, '10'], [D, '12']])],
      ]),
    );
    const aapl = rows.find((r) => r.symbol === 'AAPL');
    const msft = rows.find((r) => r.symbol === 'MSFT');
    expect(aapl).toMatchObject({ priced: 'missing', amountPLN: null });
    expect(msft?.amountPLN?.toString()).toBe('8');
  });

  it('(g) a currency other than USD or PLN is missing', () => {
    const [row] = stocks(
      [tx({ side: 'buy', quantity: '1', price: '10', tradeDate: '2026-11-02', currency: 'EUR' })],
      closes({ [P]: '10', [D]: '11' }),
    );
    expect(row.priced).toBe('missing');
  });

  it('(h) the start price carries forward from two sessions back', () => {
    const [row] = stocks(
      [tx({ side: 'buy', quantity: '10', price: '90', tradeDate: '2026-11-02' })],
      closes({ '2026-11-12': '100', [D]: '101' }),
    );
    expect(row.amountPLN?.toString()).toBe('40');
  });

  it('(i) rows add up to the day when raw values do not sum to a grosz', () => {
    const rows = stocks(
      [
        tx({ side: 'buy', quantity: '1', price: '1', tradeDate: '2026-11-02', instrumentId: 'a', symbol: 'A' }),
        tx({ side: 'buy', quantity: '1', price: '1', tradeDate: '2026-11-02', instrumentId: 'b', symbol: 'B' }),
        tx({ side: 'buy', quantity: '1', price: '1', tradeDate: '2026-11-02', instrumentId: 'c', symbol: 'C' }),
      ],
      new Map(['a', 'b', 'c'].map((id) => [id, new Map([[P, '1'], [D, '1.00125']])])),
    );
    const amounts = rows.map((r) => r.amountPLN as ReturnType<typeof dec>);
    expect(amounts.every((a) => a.decimalPlaces() <= 2)).toBe(true);
    expect(sumRounded(amounts).decimalPlaces()).toBeLessThanOrEqual(2);
    expect(roundGrosz(dec('0.005')).toString()).toBe('0.01');
  });

  it('(k) a PLN instrument uses a rate of one', () => {
    const [row] = stocks(
      [tx({ side: 'buy', quantity: '10', price: '10', tradeDate: '2026-11-02', currency: 'PLN' })],
      closes({ [P]: '10', [D]: '12' }),
      new Map(),
    );
    expect(row.amountPLN?.toString()).toBe('20');
  });

  it('skips an instrument that was neither held nor traded', () => {
    expect(stocks([tx({ side: 'buy', quantity: '1', price: '1', tradeDate: '2026-12-01' })], closes({}))).toEqual([]);
  });
});

function lot(over: Partial<OptionPositionRow> = {}): OptionPositionRow {
  return {
    id: 'lot-1',
    ticker: 'O:AAPL261120C00200000',
    underlying: 'AAPL',
    contractType: 'call',
    strikePrice: '200',
    expirationDate: '2026-11-20',
    sharesPerContract: '100',
    quantity: '2',
    entryPrice: '1',
    tradeDate: '2026-11-02',
    fees: '0',
    ...over,
  };
}
const T = 'O:AAPL261120C00200000';
const vals = (entries: Array<[string, string, 'mark' | 'close']>) =>
  new Map([[T, entries.map(([asOf, close, source]) => ({ asOf, close, source }))]]);
const opt = (lots: OptionPositionRow[], valuations: ReturnType<typeof vals>, fxUsd: string | undefined = '4') =>
  computeOptionContributions({ lots, dayISO: D, prevSessionISO: P, valuations, fxUsd });

describe('computeOptionContributions', () => {
  it('(j) a lot held earlier measures valuation to valuation and flags a mark', () => {
    const [row] = opt([lot()], vals([[P, '1.00', 'close'], [D, '1.50', 'mark']]));
    expect(row.amountUSD?.toString()).toBe('100');
    expect(row.amountPLN?.toString()).toBe('400');
    expect(row.priced).toBe('mark');
  });

  it('(j) a lot bought on the day measures from its entry price, less fees', () => {
    const [row] = opt([lot({ tradeDate: D, entryPrice: '1.2', fees: '1.3' })], vals([[D, '1.5', 'close']]));
    expect(row.amountUSD?.toString()).toBe('58.7'); // 2*100*0.3 - 1.3
    expect(row.priced).toBe('close');
  });

  it('(j) a missing valuation is missing, not zero', () => {
    const [row] = opt([lot()], vals([[P, '1', 'close']]));
    expect(row).toMatchObject({ priced: 'missing', amountUSD: null, amountPLN: null });
  });

  it('ignores a lot that expired before the day', () => {
    expect(opt([lot({ expirationDate: '2026-11-13' })], vals([]))).toEqual([]);
  });
});
