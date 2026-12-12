import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import {
  Account,
  Debt,
  DoubleEntryValidationError,
  JournalEntry,
  Party,
  Posting,
  SettlementAllocation,
  applyDebtMetadataEdit,
  buildBorrowMoney,
  buildDebtSettlement,
  buildLendMoney,
  buildNonCashDebtSettlement,
  buildOpeningDebt,
  buildPersonDebtTimeline,
  buildVoidEntry,
  classifyAllJournalEntries,
  computePeopleBalances,
  validateBalancedEntry,
} from './doubleEntryFinance';
import {
  FinanceSmsDraft,
  buildApprovedSmsLedgerEntry,
  computeSmsFingerprint,
} from './financeSms';
import { SYSTEM_CONTROL_ACCOUNT_IDS } from './sharedFoundation';
import { SharedStateBridge } from '../services/sharedStateBridge';

function makeBaseAccounts(): Account[] {
  const created = '2026-11-01T00:00:00.000Z';
  return [
    {
      id: SYSTEM_CONTROL_ACCOUNT_IDS.equity,
      name: 'Opening Balance Equity',
      type: 'equity',
      subType: 'opening_equity',
      currencyCode: 'ETB',
      openingBalanceCents: 0,
      isArchived: false,
      isSystem: true,
      createdAt: created,
    },
    {
      id: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      name: 'Accounts Receivable',
      type: 'asset',
      subType: 'receivable',
      currencyCode: 'ETB',
      openingBalanceCents: 0,
      isArchived: false,
      isSystem: true,
      createdAt: created,
    },
    {
      id: SYSTEM_CONTROL_ACCOUNT_IDS.payable,
      name: 'Accounts Payable',
      type: 'liability',
      subType: 'payable',
      currencyCode: 'ETB',
      openingBalanceCents: 0,
      isArchived: false,
      isSystem: true,
      createdAt: created,
    },
    {
      id: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      name: 'Expense Control',
      type: 'expense',
      currencyCode: 'ETB',
      openingBalanceCents: 0,
      isArchived: false,
      isSystem: true,
      createdAt: created,
    },
    {
      id: SYSTEM_CONTROL_ACCOUNT_IDS.income,
      name: 'Income Control',
      type: 'income',
      currencyCode: 'ETB',
      openingBalanceCents: 0,
      isArchived: false,
      isSystem: true,
      createdAt: created,
    },
    {
      id: 'acc-cbe',
      name: 'CBE Main',
      type: 'asset',
      subType: 'bank',
      currencyCode: 'ETB',
      openingBalanceCents: 1000000,
      openingBalanceDate: '2026-11-01',
      isArchived: false,
      isSystem: false,
      createdAt: created,
    },
    {
      id: 'acc-usd',
      name: 'USD Cash',
      type: 'asset',
      subType: 'cash',
      currencyCode: 'USD',
      openingBalanceCents: 50000,
      openingBalanceDate: '2026-11-01',
      isArchived: false,
      isSystem: false,
      createdAt: created,
    },
  ];
}

function withMockBrowserStorage<T>(run: () => T): T {
  const prevWindow = (globalThis as any).window;
  const prevLocalStorage = (globalThis as any).localStorage;
  const store = new Map<string, string>();
  const mockLocalStorage = {
    getItem: (key: string) => (store.has(key) ? store.get(key)! : null),
    setItem: (key: string, value: string) => {
      store.set(key, String(value));
    },
    removeItem: (key: string) => {
      store.delete(key);
    },
    clear: () => {
      store.clear();
    },
  };
  (globalThis as any).localStorage = mockLocalStorage;
  (globalThis as any).window = {
    localStorage: mockLocalStorage,
    dispatchEvent: () => true,
    CustomEvent: class CustomEvent {
      type: string;
      detail: any;
      constructor(type: string, init?: { detail?: any }) {
        this.type = type;
        this.detail = init?.detail;
      }
    },
  };
  try {
    return run();
  } finally {
    (globalThis as any).window = prevWindow;
    (globalThis as any).localStorage = prevLocalStorage;
  }
}

describe('Stage P4: People & Balances Web Domain Engine & Provenance Parity', () => {
  it('1. Opening debt accounting creates balanced Dr/Cr control <-> equity postings with zero cash or P&L movement', () => {
    const rec = buildOpeningDebt({
      entryId: 'je-open-rec',
      debtId: 'debt-open-rec',
      debtType: 'receivable',
      partyId: 'party-abebe',
      principalCents: 45000,
      occurrenceDate: '2026-11-01',
      dueDate: '2026-12-01',
      description: 'Pre-Daywell receivable',
      notes: 'Old handoff',
      currencyCode: 'ETB',
    });

    assert.doesNotThrow(() => validateBalancedEntry(rec.postings));
    assert.strictEqual(rec.debt.originEntryId, rec.entry.id);
    assert.strictEqual(rec.debt.sourceType, 'opening_balance');
    assert.strictEqual(rec.debt.currencyCode, 'ETB');
    assert.strictEqual(rec.debt.principalCents, 45000);
    assert.strictEqual(rec.debt.outstandingCents, 45000);
    assert.strictEqual(rec.postings.length, 2);
    assert.ok(
      rec.postings.some(
        (p) =>
          p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.receivable &&
          p.direction === 'debit' &&
          p.amountCents === 45000
      )
    );
    assert.ok(
      rec.postings.some(
        (p) =>
          p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.equity &&
          p.direction === 'credit' &&
          p.amountCents === 45000
      )
    );

    const unassignedRec = buildOpeningDebt({
      entryId: 'je-open-unassigned',
      debtId: 'debt-open-unassigned',
      debtType: 'receivable',
      principalCents: 15000,
      occurrenceDate: '2026-11-02',
      description: 'Shared bill before Daywell',
    });
    assert.strictEqual(unassignedRec.debt.partyId, undefined);
    assert.strictEqual(unassignedRec.debt.currencyCode, 'ETB');

    const pay = buildOpeningDebt({
      entryId: 'je-open-pay',
      debtId: 'debt-open-pay',
      debtType: 'payable',
      partyId: 'party-abebe',
      principalCents: 20000,
      occurrenceDate: '2026-11-03',
      description: 'Pre-Daywell payable',
      currencyCode: 'ETB',
    });
    assert.doesNotThrow(() => validateBalancedEntry(pay.postings));
    assert.ok(
      pay.postings.some(
        (p) =>
          p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.equity &&
          p.direction === 'debit' &&
          p.amountCents === 20000
      )
    );
    assert.ok(
      pay.postings.some(
        (p) =>
          p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.payable &&
          p.direction === 'credit' &&
          p.amountCents === 20000
      )
    );

    // Payable without party, zero principal, and blank currency reject
    assert.throws(
      () =>
        buildOpeningDebt({
          entryId: 'je-bad-1',
          debtId: 'd-bad-1',
          debtType: 'payable',
          principalCents: 5000,
          occurrenceDate: '2026-11-03',
          description: 'Missing person',
        }),
      DoubleEntryValidationError
    );
    assert.throws(
      () =>
        buildOpeningDebt({
          entryId: 'je-bad-2',
          debtId: 'd-bad-2',
          debtType: 'receivable',
          principalCents: 0,
          occurrenceDate: '2026-11-03',
          description: 'Zero principal',
        }),
      DoubleEntryValidationError
    );
    assert.throws(
      () =>
        buildOpeningDebt({
          entryId: 'je-bad-3',
          debtId: 'd-bad-3',
          debtType: 'receivable',
          principalCents: 5000,
          occurrenceDate: '2026-11-03',
          description: 'Missing currency',
          currencyCode: '  ',
        }),
      DoubleEntryValidationError
    );
  });

  it('2. Non-cash settlement settles receivable/payable partially or fully without cash/fee/interest and rejects over-settlement', () => {
    const openRec = buildOpeningDebt({
      entryId: 'je-r',
      debtId: 'd-r',
      debtType: 'receivable',
      partyId: 'party-sara',
      principalCents: 30000,
      occurrenceDate: '2026-11-01',
      description: 'Camera advance',
    });

    const partialRec = buildNonCashDebtSettlement({
      settlementEntryId: 'je-nc-r1',
      debt: openRec.debt,
      allocatedPrincipalCents: 10000,
      settlementDate: '2026-11-08',
      description: 'Settled offline',
      currencyCode: 'ETB',
    });
    assert.doesNotThrow(() => validateBalancedEntry(partialRec.postings));
    assert.strictEqual(partialRec.updatedDebt.outstandingCents, 20000);
    assert.strictEqual(partialRec.updatedDebt.status, 'active');
    assert.ok(
      partialRec.postings.some(
        (p) =>
          p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.equity &&
          p.direction === 'debit' &&
          p.amountCents === 10000
      )
    );
    assert.ok(
      partialRec.postings.some(
        (p) =>
          p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.receivable &&
          p.direction === 'credit' &&
          p.amountCents === 10000
      )
    );

    const openPay = buildOpeningDebt({
      entryId: 'je-p',
      debtId: 'd-p',
      debtType: 'payable',
      partyId: 'party-sara',
      principalCents: 18000,
      occurrenceDate: '2026-11-02',
      description: 'Vendor credit',
    });
    const fullPay = buildNonCashDebtSettlement({
      settlementEntryId: 'je-nc-p1',
      debt: openPay.debt,
      allocatedPrincipalCents: 18000,
      settlementDate: '2026-11-09',
      description: 'Barters / non-cash write-down',
      currencyCode: 'ETB',
    });
    assert.strictEqual(fullPay.updatedDebt.outstandingCents, 0);
    assert.strictEqual(fullPay.updatedDebt.status, 'settled');
    assert.ok(
      fullPay.postings.some(
        (p) =>
          p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.payable &&
          p.direction === 'debit' &&
          p.amountCents === 18000
      )
    );
    assert.ok(
      fullPay.postings.some(
        (p) =>
          p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.equity &&
          p.direction === 'credit' &&
          p.amountCents === 18000
      )
    );

    // Over-allocation & cross-currency rejected
    assert.throws(
      () =>
        buildNonCashDebtSettlement({
          settlementEntryId: 'je-nc-over',
          debt: partialRec.updatedDebt,
          allocatedPrincipalCents: 25000,
          settlementDate: '2026-11-10',
          description: 'Too much',
          currencyCode: 'ETB',
        }),
      DoubleEntryValidationError
    );
    assert.throws(
      () =>
        buildNonCashDebtSettlement({
          settlementEntryId: 'je-nc-ccy',
          debt: partialRec.updatedDebt,
          allocatedPrincipalCents: 5000,
          settlementDate: '2026-11-10',
          description: 'Wrong currency',
          currencyCode: 'USD',
        }),
      DoubleEntryValidationError
    );
  });

  it('3. ETB currency classification handles opening debts, inherits non-cash origin, fails closed on historical NULL, and avoids promoting system-only entries', () => {
    const accounts = makeBaseAccounts();
    const etbOpen = buildOpeningDebt({
      entryId: 'je-open-etb',
      debtId: 'd-open-etb',
      debtType: 'receivable',
      partyId: 'p1',
      principalCents: 20000,
      occurrenceDate: '2026-11-01',
      description: 'ETB opening receivable',
      currencyCode: 'ETB',
    });
    const etbNc = buildNonCashDebtSettlement({
      settlementEntryId: 'je-nc-etb',
      debt: etbOpen.debt,
      allocatedPrincipalCents: 5000,
      settlementDate: '2026-11-05',
      description: 'ETB non-cash settlement',
      currencyCode: 'ETB',
    });

    const usdOpen = buildOpeningDebt({
      entryId: 'je-open-usd',
      debtId: 'd-open-usd',
      debtType: 'payable',
      partyId: 'p1',
      principalCents: 3000,
      occurrenceDate: '2026-11-01',
      description: 'USD opening payable',
      currencyCode: 'USD',
    });
    const usdNc = buildNonCashDebtSettlement({
      settlementEntryId: 'je-nc-usd',
      debt: usdOpen.debt,
      allocatedPrincipalCents: 1000,
      settlementDate: '2026-11-06',
      description: 'USD non-cash settlement',
      currencyCode: 'USD',
    });

    const histNullEntry: JournalEntry = {
      id: 'je-hist-null',
      entryType: 'debt_issuance',
      description: 'Historical opening',
      occurrenceDate: '2025-05-01',
      isVoided: false,
      createdAt: '2025-05-01T00:00:00.000Z',
    };
    const histNullDebt: Debt = {
      id: 'd-hist-null',
      originEntryId: 'je-hist-null',
      partyId: 'p1',
      debtType: 'receivable',
      principalCents: 7500,
      outstandingCents: 7500,
      sourceType: 'opening_balance',
      currencyCode: undefined,
      status: 'active',
      createdAt: '2025-05-01T00:00:00.000Z',
    };
    const histNullPostings: Posting[] = [
      {
        id: 'p-hn-1',
        entryId: 'je-hist-null',
        accountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
        amountCents: 7500,
        direction: 'debit',
        accountMovementDate: '2025-05-01',
      },
      {
        id: 'p-hn-2',
        entryId: 'je-hist-null',
        accountId: SYSTEM_CONTROL_ACCOUNT_IDS.equity,
        amountCents: 7500,
        direction: 'credit',
        accountMovementDate: '2025-05-01',
      },
    ];

    const unlinkedSysEntry: JournalEntry = {
      id: 'je-sys-only',
      entryType: 'standard',
      description: 'Unlinked system-only entry',
      occurrenceDate: '2026-11-02',
      isVoided: false,
      createdAt: '2026-11-02T00:00:00.000Z',
    };
    const unlinkedSysPostings: Posting[] = [
      {
        id: 'p-sys-1',
        entryId: 'je-sys-only',
        accountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
        amountCents: 1200,
        direction: 'debit',
        accountMovementDate: '2026-11-02',
      },
      {
        id: 'p-sys-2',
        entryId: 'je-sys-only',
        accountId: SYSTEM_CONTROL_ACCOUNT_IDS.equity,
        amountCents: 1200,
        direction: 'credit',
        accountMovementDate: '2026-11-02',
      },
    ];

    const classes = classifyAllJournalEntries({
      accounts,
      entries: [
        etbOpen.entry,
        etbNc.entry,
        usdOpen.entry,
        usdNc.entry,
        histNullEntry,
        unlinkedSysEntry,
      ],
      postings: [
        ...etbOpen.postings,
        ...etbNc.postings,
        ...usdOpen.postings,
        ...usdNc.postings,
        ...histNullPostings,
        ...unlinkedSysPostings,
      ],
      debts: [etbOpen.debt, usdOpen.debt, histNullDebt],
      allocations: [etbNc.allocation, usdNc.allocation],
    });

    assert.strictEqual(classes.get('je-open-etb')?.status, 'eligible_etb');
    assert.strictEqual(classes.get('je-nc-etb')?.status, 'eligible_etb');
    assert.strictEqual(classes.get('je-open-usd')?.status, 'excluded_non_etb');
    assert.strictEqual(classes.get('je-nc-usd')?.status, 'excluded_non_etb');
    assert.strictEqual(classes.get('je-hist-null')?.status, 'mixed_or_ambiguous');
    assert.strictEqual(classes.get('je-sys-only')?.status, 'mixed_or_ambiguous');
  });

  it('4. applyDebtMetadataEdit preserves amounts/currency/origin and computePeopleBalances + buildPersonDebtTimeline keep gross balances separate', () => {
    const accounts = makeBaseAccounts();
    const hanna: Party = {
      id: 'party-hanna',
      name: 'Hanna',
      partyType: 'person',
      isArchived: false,
      createdAt: '2026-11-01T00:00:00.000Z',
    };
    const bini: Party = {
      id: 'party-bini',
      name: 'Bini',
      partyType: 'merchant',
      isArchived: false,
      createdAt: '2026-11-01T00:00:00.000Z',
    };

    const lent = buildLendMoney({
      entryId: 'je-lent',
      debtId: 'd-lent',
      partyId: hanna.id,
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      sourceAssetAccountId: 'acc-cbe',
      amountCents: 50000,
      feeCents: 1500,
      feeExpenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      date: '2026-11-01',
      dueDate: '2026-11-10',
      description: 'Original description',
      notes: 'Original notes',
      currencyCode: 'ETB',
    });

    const editedDebt = applyDebtMetadataEdit({
      debt: lent.debt,
      description: 'Updated description',
      dueDate: '2026-11-12',
      notes: 'Updated notes',
    });
    assert.strictEqual(editedDebt.description, 'Updated description');
    assert.strictEqual(editedDebt.dueDate, '2026-11-12');
    assert.strictEqual(editedDebt.notes, 'Updated notes');
    assert.strictEqual(editedDebt.principalCents, 50000);
    assert.strictEqual(editedDebt.outstandingCents, 50000);
    assert.strictEqual(editedDebt.currencyCode, 'ETB');

    const borrowed = buildBorrowMoney({
      entryId: 'je-bor',
      debtId: 'd-bor',
      partyId: hanna.id,
      destAssetAccountId: 'acc-cbe',
      payableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.payable,
      amountCents: 20000,
      feeCents: 500,
      feeExpenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      date: '2026-11-05',
      dueDate: '2026-12-05',
      description: 'Borrowed from Hanna',
      currencyCode: 'ETB',
    });
    assert.strictEqual(borrowed.debt.principalCents, 20000);
    assert.strictEqual(borrowed.debt.outstandingCents, 20000);

    const unassigned = buildLendMoney({
      entryId: 'je-unassigned',
      debtId: 'd-unassigned',
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      sourceAssetAccountId: 'acc-cbe',
      amountCents: 12000,
      date: '2026-11-06',
      description: 'Unassigned split',
      currencyCode: 'ETB',
    });

    const ncPartial = buildNonCashDebtSettlement({
      settlementEntryId: 'je-nc-1',
      debt: editedDebt,
      allocatedPrincipalCents: 10000,
      settlementDate: '2026-11-08',
      description: 'Offline repayment',
      currencyCode: 'ETB',
    });

    const voidedSettlement = buildVoidEntry(
      ncPartial.entry,
      'Mistaken settlement'
    ).updatedEntry;
    const activeNonCash = buildNonCashDebtSettlement({
      settlementEntryId: 'je-nc-2',
      debt: editedDebt,
      allocatedPrincipalCents: 10000,
      settlementDate: '2026-11-09',
      description: 'Confirmed offline repayment',
      currencyCode: 'ETB',
    });

    const histNullEntry: JournalEntry = {
      id: 'je-hist-null',
      entryType: 'debt_issuance',
      description: 'Legacy null currency',
      occurrenceDate: '2025-05-01',
      isVoided: false,
      createdAt: '2025-05-01T00:00:00.000Z',
    };
    const histNullDebt: Debt = {
      id: 'd-hist-null',
      originEntryId: 'je-hist-null',
      partyId: bini.id,
      debtType: 'receivable',
      principalCents: 99000,
      outstandingCents: 99000,
      sourceType: 'opening_balance',
      status: 'active',
      createdAt: '2025-05-01T00:00:00.000Z',
    };

    const summary = computePeopleBalances({
      parties: [hanna, bini],
      debts: [activeNonCash.updatedDebt, borrowed.debt, unassigned.debt, histNullDebt],
      entries: [
        lent.entry,
        borrowed.entry,
        unassigned.entry,
        voidedSettlement,
        activeNonCash.entry,
        histNullEntry,
      ],
      postings: [
        ...lent.postings,
        ...borrowed.postings,
        ...unassigned.postings,
        ...ncPartial.postings,
        ...activeNonCash.postings,
        {
          id: 'p-hn-1',
          entryId: 'je-hist-null',
          accountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
          amountCents: 99000,
          direction: 'debit',
          accountMovementDate: '2025-05-01',
        },
        {
          id: 'p-hn-2',
          entryId: 'je-hist-null',
          accountId: SYSTEM_CONTROL_ACCOUNT_IDS.equity,
          amountCents: 99000,
          direction: 'credit',
          accountMovementDate: '2025-05-01',
        },
      ],
      allocations: [ncPartial.allocation, activeNonCash.allocation],
      accounts,
      asOfDateIso: '2026-11-15',
    });

    // Gross totals: (50,000 - 10,000) + 12,000 = 52,000 receivables; 20,000 payables
    assert.strictEqual(summary.grossReceivablesCents, 52000);
    assert.strictEqual(summary.grossPayablesCents, 20000);
    assert.strictEqual(summary.netPositionCents, 32000);
    assert.strictEqual(summary.overdueReceivableCount, 1);
    assert.strictEqual(summary.overdueReceivableCents, 40000);
    assert.strictEqual(summary.unassignedReceivableCount, 1);
    assert.strictEqual(summary.unassignedReceivableCents, 12000);
    assert.strictEqual(summary.excludedHistoricalOrNonEtbCount, 1);

    const hannaRow = summary.people.find((p) => p.party.id === hanna.id)!;
    assert.strictEqual(hannaRow.grossReceivablesCents, 40000);
    assert.strictEqual(hannaRow.grossPayablesCents, 20000);
    assert.strictEqual(hannaRow.netPositionCents, 20000);

    const timeline = buildPersonDebtTimeline({
      partyId: hanna.id,
      parties: [hanna, bini],
      debts: [activeNonCash.updatedDebt, borrowed.debt, unassigned.debt, histNullDebt],
      entries: [
        lent.entry,
        borrowed.entry,
        unassigned.entry,
        voidedSettlement,
        activeNonCash.entry,
        histNullEntry,
      ],
      postings: [
        ...lent.postings,
        ...borrowed.postings,
        ...unassigned.postings,
        ...ncPartial.postings,
        ...activeNonCash.postings,
      ],
      allocations: [ncPartial.allocation, activeNonCash.allocation],
      accounts,
      asOfDateIso: '2026-11-15',
    });
    assert.strictEqual(timeline.length, 2);
    const lentItem = timeline.find((t) => t.debt.id === activeNonCash.updatedDebt.id)!;
    assert.strictEqual(lentItem.activeSettledCents, 10000);
    assert.strictEqual(lentItem.settlements.length, 2);
    assert.ok(lentItem.settlements.some((s) => s.isVoided && s.isNonCash));
    assert.ok(lentItem.settlements.some((s) => !s.isVoided && s.isNonCash));
  });

  it('5. User-owned fees on cash settlement stay strictly user expense, SMS split sets sms_split/ETB provenance, and SharedStateBridge round-trips P4 debts', () => {
    const accounts = makeBaseAccounts();
    const party: Party = {
      id: 'party-marta',
      name: 'Marta',
      partyType: 'person',
      isArchived: false,
      createdAt: '2026-11-01T00:00:00.000Z',
    };

    // Cash settlement with user-owned fee
    const openRec = buildOpeningDebt({
      entryId: 'je-open-marta',
      debtId: 'd-open-marta',
      debtType: 'receivable',
      partyId: party.id,
      principalCents: 40000,
      occurrenceDate: '2026-11-01',
      description: 'Opening claim on Marta',
      currencyCode: 'ETB',
    });
    const cashSettle = buildDebtSettlement({
      settlementEntryId: 'je-cash-settle',
      debt: openRec.debt,
      settlementAccountId: 'acc-cbe',
      debtAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      allocatedPrincipalCents: 15000,
      feeCents: 400,
      feeAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      feeCategoryId: 'cat-fees',
      feeNote: 'Collection fee',
      settlementDate: '2026-11-07',
      description: 'Marta partial transfer',
    });
    assert.strictEqual(cashSettle.updatedDebt.outstandingCents, 25000);
    assert.ok(
      cashSettle.postings.some(
        (p) =>
          p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.expense &&
          p.direction === 'debit' &&
          p.amountCents === 400 &&
          p.categoryId === 'cat-fees'
      )
    );

    // SMS split receivable provenance
    const rawSms = 'Account debited ETB 2,000.00 + fee ETB 10.00';
    const draft: FinanceSmsDraft = {
      id: 'sms-draft-p4',
      provider: 'cbe',
      rawSmsText: rawSms,
      fingerprint: computeSmsFingerprint(rawSms),
      suggestedType: 'expense',
      direction: 'outgoing',
      principalCents: 200000,
      serviceFeeCents: 1000,
      vatCents: 0,
      otherChargesCents: 0,
      hasAmountMismatch: false,
      currencyCode: 'ETB',
      receivedAtUtc: '2026-11-10T09:00:00.000Z',
      confidence: 'high',
      status: 'needs_review',
      isNonLedgerNotice: false,
      createdAt: '2026-11-10T09:00:00.000Z',
      updatedAt: '2026-11-10T09:00:00.000Z',
    };
    const smsRes = buildApprovedSmsLedgerEntry({
      draft,
      finalType: 'expense',
      accountId: 'acc-cbe',
      occurrenceDate: '2026-11-10',
      description: 'Group lunch split',
      entryId: 'je-sms-split-1',
      accounts,
      categories: [
        { id: 'cat-food', name: 'Food', type: 'expense', colorHex: '#1B4D3E', isArchived: false },
        { id: 'cat-fees', name: 'Financial Fees', type: 'expense', colorHex: '#64748B', isArchived: false },
      ],
      parties: [party],
      splitAllocations: [
        {
          id: 'sp-1',
          type: 'personal_expense',
          amountCents: 101000,
          categoryId: 'cat-food',
          description: 'My portion + fee',
          feeAssigned: true,
        },
        {
          id: 'sp-2',
          type: 'receivable',
          amountCents: 100000,
          partyId: party.id,
          description: 'Marta portion',
        },
      ],
    });
    assert.strictEqual(smsRes.debts.length, 1);
    const smsDebt = smsRes.debts[0];
    assert.strictEqual(smsDebt.sourceType, 'sms_split');
    assert.strictEqual(smsDebt.sourceRef, draft.id);
    assert.strictEqual(smsDebt.currencyCode, 'ETB');
    assert.strictEqual(smsDebt.principalCents, 100000);
    assert.strictEqual(smsDebt.outstandingCents, 100000);

    // SharedStateBridge round-trips opening & SMS split debts faithfully
    withMockBrowserStorage(() => {
      const snapshot = JSON.stringify({
        schemaVersion: 5,
        snapshotFormatVersion: 2,
        databaseSchemaVersion: 18,
        financeSchemaVersion: 7,
        isFinanceSetupCompleted: true,
        accounts: accounts.filter((a) => !a.isSystem),
        categories: [
          { id: 'cat-fees', name: 'Financial Fees', type: 'expense', colorHex: '#64748B', isArchived: false },
        ],
        parties: [party],
        journalEntries: [openRec.entry, cashSettle.entry, ...smsRes.entries],
        postings: [...openRec.postings, ...cashSettle.postings, ...smsRes.postings],
        debts: [cashSettle.updatedDebt, smsDebt],
        settlementAllocations: [cashSettle.allocation],
        transactions: smsRes.simpleTxs,
      });
      const imp = SharedStateBridge.importFromAndroidJson(snapshot);
      assert.strictEqual(imp.success, true, imp.error);
      const state = SharedStateBridge.assembleLiveDatabaseState();
      const restoredOpen = state.debts?.find((d) => d.id === openRec.debt.id);
      const restoredSms = state.debts?.find((d) => d.id === smsDebt.id);
      assert.strictEqual(restoredOpen?.sourceType, 'opening_balance');
      assert.strictEqual(restoredOpen?.currencyCode, 'ETB');
      assert.strictEqual(restoredOpen?.outstandingCents, 25000);
      assert.strictEqual(restoredSms?.sourceType, 'sms_split');
      assert.strictEqual(restoredSms?.sourceRef, draft.id);
      assert.strictEqual(restoredSms?.currencyCode, 'ETB');
    });
  });
});
