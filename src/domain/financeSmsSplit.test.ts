import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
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
  SimpleTransaction,
  TransactionCategory,
  assignDebtParty,
  buildDebtSettlement,
  buildDirectExpense,
  calculateAccountBalance,
  calculateAvailableToSpend,
  calculateLiquidCash,
  calculateNetPosition,
  generateOccurrenceReport,
  validateBalancedEntry,
} from './doubleEntryFinance';
import { FinanceSmsDraftsModal } from '../components/finance/FinanceSmsDraftsModal';
import { SharedSavingsGoal } from './sharedFoundation';
import {
  FinanceSmsDraft,
  SmsSplitAllocation,
  addSmsSplitPortion,
  buildApprovedSmsLedgerEntry,
  computeSmsFingerprint,
  effectiveDraftFeeCents,
  effectiveDraftPrincipalCents,
  ensureDefaultSplitFeeAssignment,
  findDuplicateSmsDraft,
  initializeSmsSplitAllocations,
  parseFinancialSmsMessage,
  recalculateSplitPortionsOnAmountEdit,
  removeSmsSplitPortion,
  resolveFeeIncludedBaseCents,
  resolveReviewedFeeAndPrincipal,
  shouldInitialFeeIncludedInSmsAmount,
  SMS_FEE_DEFAULT_CATEGORY_ID,
  validateSmsSplitAllocations,
  wasParsedFeeIncluded,
} from './financeSms';
import { SYSTEM_CONTROL_ACCOUNT_IDS } from './sharedFoundation';
import {
  calculateAvailableToSpendBreakdownV7,
  calculateCanonicalCategorySpendV7,
  correctJournalEntryV7,
  unvoidJournalEntryGuardedV7,
  voidJournalEntryGuardedV7,
} from './financeV7Engine';
import { FinanceSmsService } from '../services/financeSmsService';
import { SharedStateBridge } from '../services/sharedStateBridge';

function installMemoryLocalStorage() {
  const store = new Map<string, string>();
  const mock = {
    getItem: (k: string) => (store.has(k) ? store.get(k)! : null),
    setItem: (k: string, v: string) => {
      store.set(k, String(v));
    },
    removeItem: (k: string) => {
      store.delete(k);
    },
    clear: () => store.clear(),
    key: (i: number) => Array.from(store.keys())[i] ?? null,
    get length() {
      return store.size;
    },
  };
  Object.defineProperty(globalThis, 'localStorage', {
    value: mock,
    configurable: true,
    writable: true,
  });
  return store;
}

function makeFixtures() {
  const sysAccounts: Account[] = [
    { id: SYSTEM_CONTROL_ACCOUNT_IDS.equity, name: 'System Equity', type: 'equity', currencyCode: 'ETB', openingBalanceCents: 0, isArchived: false, isSystem: true, createdAt: '2026-01-01T00:00:00.000Z' },
    { id: SYSTEM_CONTROL_ACCOUNT_IDS.expense, name: 'System Expense', type: 'expense', currencyCode: 'ETB', openingBalanceCents: 0, isArchived: false, isSystem: true, createdAt: '2026-01-01T00:00:00.000Z' },
    { id: SYSTEM_CONTROL_ACCOUNT_IDS.income, name: 'System Income', type: 'income', currencyCode: 'ETB', openingBalanceCents: 0, isArchived: false, isSystem: true, createdAt: '2026-01-01T00:00:00.000Z' },
    { id: SYSTEM_CONTROL_ACCOUNT_IDS.receivable, name: 'System Receivable', type: 'asset', currencyCode: 'ETB', openingBalanceCents: 0, isArchived: false, isSystem: true, createdAt: '2026-01-01T00:00:00.000Z' },
    { id: SYSTEM_CONTROL_ACCOUNT_IDS.payable, name: 'System Payable', type: 'liability', currencyCode: 'ETB', openingBalanceCents: 0, isArchived: false, isSystem: true, createdAt: '2026-01-01T00:00:00.000Z' },
  ];
  const cbe: Account = {
    id: 'acc-cbe',
    name: 'CBE Main',
    type: 'asset',
    subType: 'bank',
    currencyCode: 'ETB',
    openingBalanceCents: 0,
    isArchived: false,
    isSystem: false,
    createdAt: '2026-01-01T00:00:00.000Z',
  };
  const telebirr: Account = {
    id: 'acc-telebirr',
    name: 'Telebirr',
    type: 'asset',
    subType: 'mobile_money',
    currencyCode: 'ETB',
    openingBalanceCents: 0,
    isArchived: false,
    isSystem: false,
    createdAt: '2026-01-01T00:00:00.000Z',
  };
  const accounts: Account[] = [...sysAccounts, cbe, telebirr];

  const openingEntries: JournalEntry[] = [
    {
      id: 'entry-open-cbe',
      entryType: 'adjustment',
      description: 'Opening CBE',
      occurrenceDate: '2026-01-01',
      isVoided: false,
      createdAt: '2026-01-01T00:00:00.000Z',
    },
    {
      id: 'entry-open-tb',
      entryType: 'adjustment',
      description: 'Opening Telebirr',
      occurrenceDate: '2026-01-01',
      isVoided: false,
      createdAt: '2026-01-01T00:00:00.000Z',
    },
  ];
  const openingPostings: Posting[] = [
    {
      id: 'p-open-cbe-dr',
      entryId: 'entry-open-cbe',
      accountId: 'acc-cbe',
      amountCents: 1000000,
      direction: 'debit',
      accountMovementDate: '2026-01-01',
    },
    {
      id: 'p-open-cbe-cr',
      entryId: 'entry-open-cbe',
      accountId: SYSTEM_CONTROL_ACCOUNT_IDS.equity,
      amountCents: 1000000,
      direction: 'credit',
      accountMovementDate: '2026-01-01',
    },
    {
      id: 'p-open-tb-dr',
      entryId: 'entry-open-tb',
      accountId: 'acc-telebirr',
      amountCents: 500000,
      direction: 'debit',
      accountMovementDate: '2026-01-01',
    },
    {
      id: 'p-open-tb-cr',
      entryId: 'entry-open-tb',
      accountId: SYSTEM_CONTROL_ACCOUNT_IDS.equity,
      amountCents: 500000,
      direction: 'credit',
      accountMovementDate: '2026-01-01',
    },
  ];

  const categories: TransactionCategory[] = [
    { id: 'cat-food', name: 'Food & Dining', type: 'expense', colorHex: '#1B4D3E', isDefault: true, isArchived: false },
    { id: 'cat-home', name: 'Household', type: 'expense', colorHex: '#2E6B55', isDefault: true, isArchived: false },
    { id: 'cat-health', name: 'Health', type: 'expense', colorHex: '#3B7A62', isDefault: true, isArchived: false },
    { id: 'cat-fee', name: 'Bank Fees', type: 'expense', colorHex: '#6B7280', isDefault: true, isArchived: false },
    { id: 'cat-archived', name: 'Old Cat', type: 'expense', colorHex: '#9CA3AF', isDefault: false, isArchived: true },
    { id: 'cat-salary', name: 'Salary', type: 'income', colorHex: '#16A34A', isDefault: true, isArchived: false },
  ];

  const parties: Party[] = [
    { id: 'party-sara', name: 'Sara', isArchived: false, createdAt: '2026-01-01T00:00:00.000Z' },
    { id: 'party-dawit', name: 'Dawit', isArchived: false, createdAt: '2026-01-01T00:00:00.000Z' },
    { id: 'party-archived', name: 'Archived Friend', isArchived: true, createdAt: '2026-01-01T00:00:00.000Z' },
  ];

  return { accounts, openingEntries, openingPostings, categories, parties };
}

function makeExpenseDraft(principalCents: number, overrides: Partial<FinanceSmsDraft> = {}): FinanceSmsDraft {
  const rawSmsText =
    overrides.rawSmsText ??
    'Dear Customer, your Account 1000****4567 has been debited with ETB 2,500.00 Ref FT26099TEST1.';
  return {
    id: 'draft-sms-1',
    provider: 'cbe',
    fingerprint: computeSmsFingerprint(rawSmsText),
    transactionReference: 'FT26099TEST1',
    suggestedType: 'expense',
    direction: 'outgoing',
    principalCents,
    serviceFeeCents: 0,
    vatCents: 0,
    otherChargesCents: 0,
    totalAmountCents: principalCents,
    hasAmountMismatch: false,
    currencyCode: 'ETB',
    accountHint: '1000****4567',
    counterpartyName: 'Shoa Supermarket',
    transactionDateIso: '2026-04-05',
    receivedAtUtc: '2026-04-05T09:00:00.000Z',
    isDateEstimated: false,
    confidence: 'high',
    status: 'needs_review',
    isNonLedgerNotice: false,
    suggestedAccountId: 'acc-cbe',
    suggestedCategoryId: 'cat-food',
    rawSmsText,
    createdAt: '2026-04-05T09:00:00.000Z',
    updatedAt: '2026-04-05T09:00:00.000Z',
    ...overrides,
  };
}

describe('Finance SMS Flexible Transaction Splitting & Optional Receivables', () => {
  it('validates incomplete, excess, zero, negative, missing category, archived category/party, and exact sums', () => {
    const { categories, parties } = makeFixtures();

    const under = validateSmsSplitAllocations({
      originalCents: 100000,
      allocations: [
        { id: 'a1', type: 'personal_expense', amountCents: 60000, categoryId: 'cat-food' },
      ],
      categories,
      parties,
    });
    assert.equal(under.ok, false);
    assert.equal(under.remainingCents, 40000);

    const over = validateSmsSplitAllocations({
      originalCents: 100000,
      allocations: [
        { id: 'a1', type: 'personal_expense', amountCents: 70000, categoryId: 'cat-food' },
        { id: 'a2', type: 'personal_expense', amountCents: 40000, categoryId: 'cat-home' },
      ],
      categories,
      parties,
    });
    assert.equal(over.ok, false);
    assert.equal(over.remainingCents, -10000);

    assert.equal(
      validateSmsSplitAllocations({
        originalCents: 100000,
        allocations: [
          { id: 'a1', type: 'personal_expense', amountCents: 100000, categoryId: 'cat-food' },
          { id: 'a2', type: 'receivable', amountCents: 0 },
        ],
        categories,
        parties,
      }).ok,
      false,
    );
    assert.equal(
      validateSmsSplitAllocations({
        originalCents: 100000,
        allocations: [
          { id: 'a1', type: 'personal_expense', amountCents: 120000, categoryId: 'cat-food' },
          { id: 'a2', type: 'receivable', amountCents: -20000 },
        ],
        categories,
        parties,
      }).ok,
      false,
    );

    assert.equal(
      validateSmsSplitAllocations({
        originalCents: 100000,
        allocations: [{ id: 'a1', type: 'personal_expense', amountCents: 100000 }],
        categories,
        parties,
      }).ok,
      false,
    );

    assert.equal(
      validateSmsSplitAllocations({
        originalCents: 100000,
        allocations: [{ id: 'a1', type: 'personal_expense', amountCents: 100000, categoryId: 'cat-archived' }],
        categories,
        parties,
      }).ok,
      false,
    );
    assert.equal(
      validateSmsSplitAllocations({
        originalCents: 100000,
        allocations: [{ id: 'a1', type: 'personal_expense', amountCents: 100000, categoryId: 'cat-salary' }],
        categories,
        parties,
      }).ok,
      false,
    );

    assert.equal(
      validateSmsSplitAllocations({
        originalCents: 100000,
        allocations: [{ id: 'a1', type: 'receivable', amountCents: 100000, partyId: 'party-archived' }],
        categories,
        parties,
      }).ok,
      false,
    );

    const exact = validateSmsSplitAllocations({
      originalCents: 100000,
      allocations: [
        { id: 'a1', type: 'personal_expense', amountCents: 35000, categoryId: 'cat-food' },
        { id: 'a2', type: 'receivable', amountCents: 65000, description: 'Team lunch share' },
      ],
      categories,
      parties,
    });
    assert.equal(exact.ok, true);
    assert.equal(exact.remainingCents, 0);
  });

  it('Example 1: splits single SMS into independent personal expense transactions with zero debts', () => {
    const { accounts, openingEntries, openingPostings, categories, parties } = makeFixtures();
    const draft = makeExpenseDraft(250000);
    const allocations: SmsSplitAllocation[] = [
      { id: 'p1', type: 'personal_expense', amountCents: 120000, categoryId: 'cat-food', description: 'Groceries' },
      { id: 'p2', type: 'personal_expense', amountCents: 80000, categoryId: 'cat-home', description: 'Detergent' },
      { id: 'p3', type: 'personal_expense', amountCents: 50000, categoryId: 'cat-health', description: 'Vitamins' },
    ];

    const built = buildApprovedSmsLedgerEntry({
      entryId: 'entry-sms-split-1',
      draft,
      finalType: 'expense',
      accountId: 'acc-cbe',
      occurrenceDate: '2026-04-05',
      description: 'Supermarket run',
      accounts,
      categories,
      parties,
      splitAllocations: allocations,
    });

    assert.equal(built.entries.length, 3);
    assert.deepEqual(
      built.entries.map((e) => e.id),
      ['entry-sms-split-1-p1', 'entry-sms-split-1-p2', 'entry-sms-split-1-p3']
    );
    assert.ok(built.entries.every((e) => e.entryType === 'standard'));
    assert.deepEqual(
      built.entries.map((e) => e.description),
      ['Groceries', 'Detergent', 'Vitamins']
    );
    assert.equal(built.debts.length, 0);
    assert.equal(built.simpleTxs.length, 3);
    for (const created of built.entries) {
      assert.doesNotThrow(() =>
        validateBalancedEntry(built.postings.filter((p) => p.entryId === created.id))
      );
    }

    const bankPostings = built.postings.filter((p) => p.accountId === 'acc-cbe');
    assert.equal(bankPostings.length, 3);
    assert.ok(bankPostings.every((p) => p.direction === 'credit'));
    assert.equal(
      bankPostings.reduce((sum, p) => sum + p.amountCents, 0),
      250000
    );

    const entries = [...openingEntries, ...built.entries];
    const postings = [...openingPostings, ...built.postings];
    const report = generateOccurrenceReport({
      entries,
      postings,
      accounts,
      categories,
      startDate: '2026-04-01',
      endDate: '2026-04-30',
    });
    assert.equal(report.totalExpenseCents, 250000);
    assert.equal(
      calculateAccountBalance(accounts.find((a) => a.id === 'acc-cbe')!, postings, undefined, entries),
      750000,
    );
  });

  it('Example 2 & 3: mixed personal expenses + assigned and unassigned receivables with fee assigned to one portion', () => {
    const { accounts, openingEntries, openingPostings, categories, parties } = makeFixtures();
    const draft = makeExpenseDraft(300000, { serviceFeeCents: 500, vatCents: 75 });
    const allocations: SmsSplitAllocation[] = [
      { id: 'p1', type: 'personal_expense', amountCents: 100575, categoryId: 'cat-food', description: 'My groceries', feeAssigned: true },
      { id: 'p2', type: 'receivable', amountCents: 120000, partyId: 'party-sara', dueDate: '2026-04-20', description: 'Sara items' },
      { id: 'p3', type: 'receivable', amountCents: 80000, description: 'Office snack run (TBD)' },
    ];

    const built = buildApprovedSmsLedgerEntry({
      entryId: 'entry-sms-split-2',
      draft,
      finalType: 'expense',
      accountId: 'acc-cbe',
      feeCategoryId: 'cat-fee',
      occurrenceDate: '2026-04-05',
      description: 'Group order',
      accounts,
      categories,
      parties,
      splitAllocations: allocations,
    });

    assert.equal(built.entries.length, 3);
    assert.equal(built.entries[0].entryType, 'standard');
    assert.equal(built.entries[1].entryType, 'debt_issuance');
    assert.equal(built.entries[2].entryType, 'debt_issuance');
    for (const created of built.entries) {
      assert.doesNotThrow(() =>
        validateBalancedEntry(built.postings.filter((p) => p.entryId === created.id))
      );
    }
    assert.equal(built.debts.length, 2);
    const assigned = built.debts.find((d) => d.partyId === 'party-sara')!;
    const unassigned = built.debts.find((d) => !d.partyId)!;
    assert.equal(assigned.principalCents, 120000);
    assert.equal(assigned.dueDate, '2026-04-20');
    assert.equal(assigned.originEntryId, 'entry-sms-split-2-p2');
    assert.equal(unassigned.partyId, undefined);
    assert.equal(unassigned.principalCents, 80000);
    assert.equal(unassigned.description, 'Office snack run (TBD)');
    assert.equal(unassigned.originEntryId, 'entry-sms-split-2-p3');
    assert.equal(parties.length, 3);

    const bankCredits = built.postings.filter((p) => p.accountId === 'acc-cbe');
    assert.equal(bankCredits.length, 3);
    assert.equal(
      bankCredits.reduce((sum, p) => sum + p.amountCents, 0),
      300575
    );

    const entries = [...openingEntries, ...built.entries];
    const postings = [...openingPostings, ...built.postings];

    const report = generateOccurrenceReport({
      entries,
      postings,
      accounts,
      categories,
      debts: built.debts,
      startDate: '2026-04-01',
      endDate: '2026-04-30',
    });
    assert.equal(report.totalExpenseCents, 100575);
    assert.equal(report.totalIncomeCents, 0);
    assert.equal(
      calculateAccountBalance(accounts.find((a) => a.id === 'acc-cbe')!, postings, undefined, entries),
      699425,
    );

    const liquidCashCents = calculateLiquidCash(accounts, postings, entries);
    const avail = calculateAvailableToSpend({
      liquidCashCents,
      unpaidPayablesDueInPeriodCents: 0,
      reservedSavingsCents: 0,
    });
    assert.equal(avail, 1199425);
    assert.equal(calculateNetPosition(accounts, postings, built.debts, entries), 1399425);

    assert.equal(built.updatedDraft.principalCents, 300000);
    assert.equal(built.updatedDraft.transactionReference, 'FT26099TEST1');
    assert.equal(built.updatedDraft.rawSmsText, draft.rawSmsText);
    assert.equal(built.updatedDraft.status, 'approved');
    assert.equal(built.updatedDraft.approvedEntryId, built.entry.id);
    assert.deepEqual(
      built.updatedDraft.approvedEntryIds,
      ['entry-sms-split-2-p1', 'entry-sms-split-2-p2', 'entry-sms-split-2-p3']
    );
  });

  it('Example 4: 100% unassigned receivable with partial repayment before assignment, void guard, later assignment, and full repayment after assignment', () => {
    const { accounts, openingEntries, openingPostings, categories, parties } = makeFixtures();
    const draft = makeExpenseDraft(200000);

    const built = buildApprovedSmsLedgerEntry({
      entryId: 'entry-sms-split-3',
      draft,
      finalType: 'expense',
      accountId: 'acc-cbe',
      occurrenceDate: '2026-04-05',
      description: 'Paid for colleague',
      accounts,
      categories,
      parties,
      splitAllocations: [
        { id: 'r1', type: 'receivable', amountCents: 200000, description: 'Printer ink' },
      ],
    });

    assert.equal(built.debts.length, 1);
    let debt: Debt = built.debts[0];
    assert.equal(debt.partyId, undefined);

    let entries = [...openingEntries, built.entry];
    let postings = [...openingPostings, ...built.postings];
    const allocations: SettlementAllocation[] = [];

    const report0 = generateOccurrenceReport({
      entries,
      postings,
      accounts,
      categories,
      debts: [debt],
      startDate: '2026-04-01',
      endDate: '2026-04-30',
    });
    assert.equal(report0.totalExpenseCents, 0);
    assert.equal(report0.totalIncomeCents, 0);

    const partial = buildDebtSettlement({
      settlementEntryId: 'entry-settle-1',
      debt,
      settlementAccountId: 'acc-telebirr',
      debtAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      allocatedPrincipalCents: 75000,
      settlementDate: '2026-04-07',
      description: 'Partial repayment',
    });
    debt = partial.updatedDebt;
    entries = [...entries, partial.entry];
    postings = [...postings, ...partial.postings];
    allocations.push(partial.allocation);

    assert.equal(debt.outstandingCents, 125000);
    assert.equal(debt.status, 'active');
    assert.equal(debt.partyId, undefined);
    assert.equal(
      generateOccurrenceReport({
        entries,
        postings,
        accounts,
        categories,
        debts: [debt],
        allocations,
        startDate: '2026-04-01',
        endDate: '2026-04-30',
      }).totalIncomeCents,
      0,
    );
    assert.equal(
      calculateAccountBalance(accounts.find((a) => a.id === 'acc-telebirr')!, postings, undefined, entries),
      575000,
    );

    assert.throws(() =>
      voidJournalEntryGuardedV7({
        entryId: built.entry.id,
        reason: 'oops',
        entries,
        postings,
        debts: [debt],
        allocations,
        accounts,
        commitments: [],
        commitmentSettlements: [],
        savingsGoals: [],
        simpleTransactions: [],
      }),
    );

    const entryCountBefore = entries.length;
    const assignedDebt = assignDebtParty({ debt, partyId: 'party-dawit', parties });
    assert.equal(assignedDebt.id, debt.id);
    assert.equal(assignedDebt.partyId, 'party-dawit');
    assert.equal(assignedDebt.principalCents, 200000);
    assert.equal(assignedDebt.outstandingCents, 125000);
    assert.equal(assignedDebt.originEntryId, built.entry.id);
    assert.equal(assignedDebt.description, 'Printer ink');
    assert.equal(entries.length, entryCountBefore);

    const finalPay = buildDebtSettlement({
      settlementEntryId: 'entry-settle-2',
      debt: assignedDebt,
      settlementAccountId: 'acc-telebirr',
      debtAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      allocatedPrincipalCents: 125000,
      settlementDate: '2026-04-10',
      description: 'Final repayment',
    });
    assert.equal(finalPay.updatedDebt.outstandingCents, 0);
    assert.equal(finalPay.updatedDebt.status, 'settled');
    entries = [...entries, finalPay.entry];
    postings = [...postings, ...finalPay.postings];
    assert.equal(
      generateOccurrenceReport({
        entries,
        postings,
        accounts,
        categories,
        debts: [finalPay.updatedDebt],
        allocations: [...allocations, finalPay.allocation],
        startDate: '2026-04-01',
        endDate: '2026-04-30',
      }).totalIncomeCents,
      0,
    );
    assert.equal(
      calculateNetPosition(accounts, postings, [finalPay.updatedDebt], entries, [...allocations, finalPay.allocation]),
      1500000,
    );
  });

  it('rejects split allocations on non-expense types and preserves ordinary unsplit SMS approval & duplicate detection', () => {
    const { accounts, categories, parties } = makeFixtures();
    const incomeDraft = makeExpenseDraft(50000, { suggestedType: 'income', direction: 'incoming' });

    assert.throws(() =>
      buildApprovedSmsLedgerEntry({
        entryId: 'entry-sms-income-bad',
        draft: incomeDraft,
        finalType: 'income',
        accountId: 'acc-cbe',
        categoryId: 'cat-salary',
        occurrenceDate: '2026-04-05',
        description: 'Bonus',
        accounts,
        categories,
        parties,
        splitAllocations: [
          { id: 'p1', type: 'personal_expense', amountCents: 50000, categoryId: 'cat-food' },
        ],
      }),
    );

    const plainDraft = makeExpenseDraft(45000);
    const plain = buildApprovedSmsLedgerEntry({
      entryId: 'entry-sms-plain-1',
      draft: plainDraft,
      finalType: 'expense',
      accountId: 'acc-cbe',
      categoryId: 'cat-food',
      occurrenceDate: '2026-04-05',
      description: 'Coffee',
      accounts,
      categories,
      parties,
    });
    assert.equal(plain.entry.entryType, 'standard');
    assert.equal(plain.debts.length, 0);

    const parsed = parseFinancialSmsMessage(plainDraft.rawSmsText, {
      receivedAtUtc: '2026-04-05T09:05:00.000Z',
      accounts,
      categories,
    });
    if (parsed.kind === 'draft' && parsed.draft) {
      const dup = findDuplicateSmsDraft(parsed.draft, [plain.updatedDraft]);
      assert.equal(dup.isDuplicate, true);
    }
  });

  it('round-trips unassigned receivable (partyId null) and description through SharedStateBridge while rejecting unassigned payable and bad FK', () => {
    installMemoryLocalStorage();
    const { accounts, categories, parties } = makeFixtures();
    const baseSnapshot = {
      schemaVersion: 5,
      snapshotFormatVersion: 2,
      databaseSchemaVersion: 16,
      financeSchemaVersion: 7,
      exportedAt: '2026-04-05T10:00:00.000Z',
      accounts: accounts.map((a) => ({ ...a })),
      categories,
      parties,
      journalEntries: [
        {
          id: 'entry-split-1',
          entryType: 'split_expense',
          description: 'Group bill',
          occurrenceDate: '2026-04-05',
          isVoided: false,
          createdAt: '2026-04-05T10:00:00.000Z',
        },
      ],
      postings: [
        {
          id: 'p-dr',
          entryId: 'entry-split-1',
          accountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
          amountCents: 50000,
          direction: 'debit',
          accountMovementDate: '2026-04-05',
        },
        {
          id: 'p-cr',
          entryId: 'entry-split-1',
          accountId: 'acc-cbe',
          amountCents: 50000,
          direction: 'credit',
          accountMovementDate: '2026-04-05',
        },
      ],
      debts: [
        {
          id: 'debt-unassigned-1',
          originEntryId: 'entry-split-1',
          partyId: null,
          debtType: 'receivable',
          principalCents: 50000,
          outstandingCents: 50000,
          description: 'Unidentified share',
          status: 'active',
          createdAt: '2026-04-05T10:00:00.000Z',
        },
      ],
      settlementAllocations: [],
      transactions: [],
      commitments: [],
      commitmentSettlements: [],
      savingsGoals: [],
      budgets: [],
      recurringRules: [],
      tasks: [],
      notes: [],
      projects: [],
      goals: [],
      events: [],
      inboxItems: [],
      reminders: [],
      dailyPlanningEntries: [],
      dailyRhythmDays: [],
    };

    const okRes = SharedStateBridge.importFromAndroidJson(JSON.stringify(baseSnapshot));
    assert.equal(okRes.success, true, okRes.error);
    const reExported = JSON.parse(SharedStateBridge.exportFinanceOnlyJson(okRes.state));
    assert.equal(reExported.databaseSchemaVersion, 18);
    assert.equal(reExported.debts.length, 1);
    assert.equal(reExported.debts[0].partyId ?? null, null);
    assert.equal(reExported.debts[0].description, 'Unidentified share');

    const badPayable = {
      ...baseSnapshot,
      debts: [{ ...baseSnapshot.debts[0], debtType: 'payable' }],
    };
    const badPayableRes = SharedStateBridge.importFromAndroidJson(JSON.stringify(badPayable));
    assert.equal(badPayableRes.success, false);

    const badFk = {
      ...baseSnapshot,
      debts: [{ ...baseSnapshot.debts[0], partyId: 'party-does-not-exist' }],
    };
    const badFkRes = SharedStateBridge.importFromAndroidJson(JSON.stringify(badFk));
    assert.equal(badFkRes.success, false);
  });
});

describe('Daywell Finance — Transfer Fee Allocation & Split Accounting', () => {
  function makeFeeTestFixtures() {
    const base = makeFixtures();
    const categories: TransactionCategory[] = [
      ...base.categories.filter((c) => c.id !== 'cat-fee'),
      {
        id: SMS_FEE_DEFAULT_CATEGORY_ID,
        name: 'Financial Fees',
        type: 'expense',
        colorHex: '#64748B',
        isDefault: true,
        isArchived: false,
      },
    ];
    return { ...base, categories };
  }

  it('1. Records personal expense (ETB 120) + transfer fee (ETB 1) + friend receivable (ETB 80) as independent balanced entries without inflating receivable', () => {
    const { accounts, openingEntries, openingPostings, categories, parties } = makeFeeTestFixtures();

    // Case A: Additive fee on top of principal split (120 + 1 fee = 121 on p1; 80 on r1 => ETB 201 total bank deduction)
    const additiveDraft = makeExpenseDraft(20000, {
      id: 'draft-fee-201',
      serviceFeeCents: 100,
      totalAmountCents: 20100,
      rawSmsText:
        'Dear Customer, your Account 1000****4567 has been debited with ETB 200.00 for Group Store. ' +
        'Service charge of ETB 1.00. Total amount deducted: ETB 201.00. Ref FT26100ADD1.',
    });
    const additiveBuilt = buildApprovedSmsLedgerEntry({
      entryId: 'entry-fee-201',
      draft: additiveDraft,
      finalType: 'expense',
      accountId: 'acc-cbe',
      occurrenceDate: '2026-04-12',
      description: 'Group purchase with transfer fee',
      accounts,
      categories,
      parties,
      splitAllocations: [
        { id: 'p1', type: 'personal_expense', amountCents: 12100, categoryId: 'cat-food', description: 'My share', feeAssigned: true },
        { id: 'r1', type: 'receivable', amountCents: 8000, partyId: 'party-sara', description: 'Sara share' },
      ],
    });

    assert.equal(additiveBuilt.entries.length, 2);
    for (const created of additiveBuilt.entries) {
      assert.doesNotThrow(() =>
        validateBalancedEntry(additiveBuilt.postings.filter((p) => p.entryId === created.id))
      );
    }
    const additiveBankCredits = additiveBuilt.postings.filter((p) => p.accountId === 'acc-cbe');
    assert.equal(additiveBankCredits.length, 2);
    assert.ok(additiveBankCredits.every((p) => p.direction === 'credit'));
    assert.equal(
      additiveBankCredits.reduce((sum, p) => sum + p.amountCents, 0),
      20100
    );

    const additiveFeePostings = additiveBuilt.postings.filter(
      (p) => p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.expense && p.categoryId === SMS_FEE_DEFAULT_CATEGORY_ID
    );
    assert.equal(additiveFeePostings.length, 1);
    assert.equal(additiveFeePostings[0].entryId, 'entry-fee-201-p1');
    assert.equal(additiveFeePostings[0].amountCents, 100);

    assert.equal(additiveBuilt.debts.length, 1);
    assert.equal(additiveBuilt.debts[0].principalCents, 8000);
    assert.equal(additiveBuilt.debts[0].outstandingCents, 8000);
    assert.equal(additiveBuilt.debts[0].originEntryId, 'entry-fee-201-p2');

    const additiveEntries = [...openingEntries, ...additiveBuilt.entries];
    const additivePostings = [...openingPostings, ...additiveBuilt.postings];
    const additiveSpend = calculateCanonicalCategorySpendV7({
      entries: additiveEntries,
      postings: additivePostings,
      accounts,
      categories,
      debts: additiveBuilt.debts,
      startDate: '2026-04-01',
      endDate: '2026-04-30',
    });
    assert.equal(additiveSpend.directSpendByCategoryId['cat-food'], 12000);
    assert.equal(additiveSpend.directSpendByCategoryId[SMS_FEE_DEFAULT_CATEGORY_ID], 100);
    assert.equal(additiveSpend.totalExpenseCents, 12100);

    // Case B: Fee-inclusive ETB 200 total bank deduction (119 personal + 1 fee = 120 on p1; 80 receivable on r1 => ETB 200)
    const parsedInclusive = parseFinancialSmsMessage(
      'You have transferred ETB 200.00 to Merchant (0911000001) on 12/04/2026 14:00:00. ' +
        'The service fee is ETB 1.00. Total paid is ETB 200.00. Your transaction number is TB26100INC1.',
      { receivedAtUtc: '2026-04-12T11:00:00.000Z', accounts, categories }
    );
    assert.equal(parsedInclusive.kind, 'draft');
    const incDraft = parsedInclusive.draft!;
    assert.equal(incDraft.principalCents, 19900);
    assert.equal(incDraft.serviceFeeCents, 100);
    assert.equal(incDraft.totalAmountCents, 20000);
    assert.equal(wasParsedFeeIncluded(incDraft), true);
    assert.equal(shouldInitialFeeIncludedInSmsAmount(incDraft), true);

    const incBuilt = buildApprovedSmsLedgerEntry({
      entryId: 'entry-fee-200',
      draft: incDraft,
      finalType: 'expense',
      accountId: 'acc-telebirr',
      occurrenceDate: '2026-04-12',
      description: 'Telebirr split fee-inclusive',
      accounts,
      categories,
      parties,
      splitAllocations: [
        { id: 'p1', type: 'personal_expense', amountCents: 12000, categoryId: 'cat-food', feeAssigned: true },
        { id: 'r1', type: 'receivable', amountCents: 8000, partyId: 'party-sara' },
      ],
    });
    assert.equal(incBuilt.entries.length, 2);
    for (const created of incBuilt.entries) {
      assert.doesNotThrow(() =>
        validateBalancedEntry(incBuilt.postings.filter((p) => p.entryId === created.id))
      );
    }
    const tbCredits = incBuilt.postings.filter((p) => p.accountId === 'acc-telebirr');
    assert.equal(tbCredits.length, 2);
    assert.equal(
      tbCredits.reduce((sum, p) => sum + p.amountCents, 0),
      20000
    );
    assert.equal(incBuilt.debts[0].principalCents, 8000);
  });

  it('2, 3, 4 & 5. Enforces zero-fee-on-receivables across multiple receivables (assigned & unassigned), multiple personal categories, and preserves no-fee splits', () => {
    const { accounts, categories, parties } = makeFeeTestFixtures();

    const multiDraft = makeExpenseDraft(35000, {
      id: 'draft-multi-fee',
      serviceFeeCents: 300,
      vatCents: 45,
      totalAmountCents: 35345,
    });
    const built = buildApprovedSmsLedgerEntry({
      entryId: 'entry-multi-fee',
      draft: multiDraft,
      finalType: 'expense',
      accountId: 'acc-cbe',
      occurrenceDate: '2026-04-12',
      description: 'Multi-category & multi-receivable split',
      accounts,
      categories,
      parties,
      splitAllocations: [
        { id: 'p1', type: 'personal_expense', amountCents: 10345, categoryId: 'cat-food', feeAssigned: true },
        { id: 'p2', type: 'personal_expense', amountCents: 5000, categoryId: 'cat-home' },
        { id: 'r1', type: 'receivable', amountCents: 12000, partyId: 'party-sara', description: 'Sara share' },
        { id: 'r2', type: 'receivable', amountCents: 8000, description: 'Unassigned share' },
      ],
    });
    assert.equal(built.entries.length, 4);
    for (const created of built.entries) {
      assert.doesNotThrow(() =>
        validateBalancedEntry(built.postings.filter((p) => p.entryId === created.id))
      );
    }
    const bankCredit = built.postings.filter((p) => p.accountId === 'acc-cbe');
    assert.equal(bankCredit.length, 4);
    assert.equal(
      bankCredit.reduce((sum, p) => sum + p.amountCents, 0),
      35345
    );
    assert.equal(built.debts.length, 2);
    assert.equal(built.debts.find((d) => d.partyId === 'party-sara')?.principalCents, 12000);
    assert.equal(built.debts.find((d) => !d.partyId)?.principalCents, 8000);

    // No-fee split produces independent entries with zero fee postings
    const noFeeDraft = makeExpenseDraft(20000, { id: 'draft-nofee', serviceFeeCents: 0, vatCents: 0, totalAmountCents: 20000 });
    const noFeeBuilt = buildApprovedSmsLedgerEntry({
      entryId: 'entry-nofee',
      draft: noFeeDraft,
      finalType: 'expense',
      accountId: 'acc-cbe',
      occurrenceDate: '2026-04-12',
      description: 'No-fee split',
      accounts,
      categories,
      parties,
      splitAllocations: [
        { id: 'p1', type: 'personal_expense', amountCents: 12000, categoryId: 'cat-food' },
        { id: 'r1', type: 'receivable', amountCents: 8000, partyId: 'party-sara' },
      ],
    });
    assert.equal(noFeeBuilt.entries.length, 2);
    assert.equal(noFeeBuilt.postings.filter((p) => p.categoryId === SMS_FEE_DEFAULT_CATEGORY_ID).length, 0);
    assert.equal(
      noFeeBuilt.postings.filter((p) => p.accountId === 'acc-cbe').reduce((sum, p) => sum + p.amountCents, 0),
      20000
    );
    assert.equal(noFeeBuilt.debts[0].principalCents, 8000);
  });

  it('6, 7 & 8. Handles fee-included SMS without double-counting, fixes unstated-total fee toggle, saves review without posting, and approves once', () => {
    installMemoryLocalStorage();
    const { accounts, openingEntries, openingPostings, categories, parties } = makeFeeTestFixtures();

    // Unstated-total BOA debit SMS: "debited with ETB 200.00 ... Service charge of ETB 1.00."
    const boaRaw =
      'Your account 1****4321 was debited with ETB 200.00 for Coffee House. Service charge of ETB 1.00. Available balance: ETB 4,800.00.';
    const imported = FinanceSmsService.importSmsMessages({
      rawMessages: [boaRaw],
      providerHint: 'boa',
      receivedAtUtc: '2026-04-12T10:00:00.000Z',
      accounts,
      categories,
    });
    assert.equal(imported.summary.importedCount, 1);
    const boaDraft = imported.drafts[0];
    // Parser saw no explicit total, so it assumed additive 200 + 1 = 201.
    assert.equal(boaDraft.principalCents, 20000);
    assert.equal(boaDraft.serviceFeeCents, 100);
    assert.equal(resolveFeeIncludedBaseCents(boaDraft), 20000);

    // Toggling "Fee included in SMS amount" must split 200.00 -> 199.00 principal + 1.00 fee (total 200.00), NOT 201 - 1 = 200!
    const toggled = resolveReviewedFeeAndPrincipal({
      draft: boaDraft,
      reviewedFeeCents: 100,
      feeIncludedInSmsAmount: true,
    });
    assert.equal(toggled.valid, true);
    assert.equal(toggled.principalCents, 19900);
    assert.equal(toggled.feeCents, 100);
    assert.equal(toggled.totalOutflowCents, 20000);

    // Clearing fee to 0 while feeIncludedInSmsAmount is checked must restore full 200.00 principal (not leave 199.00)
    const zeroFeeIncluded = resolveReviewedFeeAndPrincipal({
      draft: {
        ...boaDraft,
        principalCents: 19900,
        totalAmountCents: 20000,
        rawSmsText: 'Your account 1****4321 was debited with ETB 200.00 including service charge of ETB 1.00.',
      },
      reviewedFeeCents: 0,
      feeIncludedInSmsAmount: true,
    });
    assert.equal(zeroFeeIncluded.valid, true);
    assert.equal(zeroFeeIncluded.principalCents, 20000);
    assert.equal(zeroFeeIncluded.feeCents, 0);
    assert.equal(zeroFeeIncluded.totalOutflowCents, 20000);

    // Save draft review only (fee corrected to ETB 2.00 included in ETB 200.00 -> principal 198.00, gross bank outflow 200.00) => zero ledger entries posted
    const saved = FinanceSmsService.updateDraftReview({
      draftId: boaDraft.id,
      suggestedType: 'expense',
      suggestedAccountId: 'acc-cbe',
      reviewedPrincipalCents: 19800,
      reviewedFeeCents: 200,
      reviewedSplitAllocations: [
        { id: 's1', type: 'personal_expense', amountCents: 12000, categoryId: 'cat-food', feeAssigned: true },
        { id: 's2', type: 'receivable', amountCents: 8000, partyId: 'party-sara' },
      ],
    });
    const savedDraft = saved.updatedDraft;
    assert.equal(effectiveDraftPrincipalCents(savedDraft), 19800);
    assert.equal(effectiveDraftFeeCents(savedDraft), 200);
    assert.equal(shouldInitialFeeIncludedInSmsAmount(savedDraft), true);
    assert.equal(openingEntries.length, 2);

    // Save & Approve posts independent transactions once with exact non-doubled total outflow (ETB 200.00)
    const approved = FinanceSmsService.approveDraftAtomically({
      draftId: boaDraft.id,
      finalType: 'expense',
      accountId: 'acc-cbe',
      occurrenceDate: '2026-04-12',
      description: 'Coffee House split',
      accounts,
      categories,
      parties,
      debts: [],
      entries: openingEntries,
      postings: openingPostings,
      simpleTransactions: [],
      savingsGoals: [],
      splitAllocations: savedDraft.reviewedSplitAllocations,
    });
    assert.equal(approved.result.entries.length, 2);
    const cbeCredit = approved.result.postings.filter((p) => p.accountId === 'acc-cbe');
    assert.equal(cbeCredit.length, 2);
    assert.equal(
      cbeCredit.reduce((sum, p) => sum + p.amountCents, 0),
      20000
    );
    assert.equal(approved.debts[0].principalCents, 8000);
    assert.equal(approved.entries.length, 4);
  });

  it('9, 10, 11 & 12. Verifies Available-to-Spend, expense reports, partial repayment of ETB 80 receivable, duplicate protection with overrides, and backup/restore preservation', () => {
    installMemoryLocalStorage();
    const { accounts, openingEntries, openingPostings, categories, parties } = makeFeeTestFixtures();

    const draft = makeExpenseDraft(20000, {
      id: 'draft-e2e-fee',
      serviceFeeCents: 100,
      totalAmountCents: 20100,
    });
    const approved = buildApprovedSmsLedgerEntry({
      entryId: 'entry-e2e-fee',
      draft,
      finalType: 'expense',
      accountId: 'acc-cbe',
      occurrenceDate: '2026-04-12',
      description: 'Split with fee & receivable',
      accounts,
      categories,
      parties,
      splitAllocations: [
        { id: 'p1', type: 'personal_expense', amountCents: 12100, categoryId: 'cat-food', feeAssigned: true },
        { id: 'r1', type: 'receivable', amountCents: 8000, partyId: 'party-sara', description: 'Sara owed 80' },
      ],
    });
    let entries = [...openingEntries, ...approved.entries];
    let postings = [...openingPostings, ...approved.postings];
    let debts: Debt[] = [...approved.debts];
    const allocations: SettlementAllocation[] = [];

    // 9. Expense reports & Available to Spend
    const report = generateOccurrenceReport({
      entries,
      postings,
      accounts,
      categories,
      debts,
      startDate: '2026-04-01',
      endDate: '2026-04-30',
    });
    assert.equal(report.totalExpenseCents, 12100);
    const availBeforeRepay = calculateAvailableToSpendBreakdownV7({
      accounts,
      entries,
      postings,
      debts,
      commitments: [],
      commitmentSettlements: [],
      savingsGoals: [],
      planningPeriodEndIso: '2026-04-30',
    });
    assert.equal(availBeforeRepay.liquidCashCents, 1500000 - 20100);
    assert.equal(availBeforeRepay.availableToSpendCents, 1500000 - 20100);

    // 10. Partial repayment of ETB 80 receivable (ETB 30 repaid -> ETB 50 remaining; fee untouched)
    const repay = buildDebtSettlement({
      settlementEntryId: 'entry-repay-30',
      debt: debts[0],
      settlementAccountId: 'acc-telebirr',
      debtAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      allocatedPrincipalCents: 3000,
      settlementDate: '2026-04-14',
      description: 'Partial repayment from Sara',
    });
    entries = [...entries, repay.entry];
    postings = [...postings, ...repay.postings];
    debts = [repay.updatedDebt];
    allocations.push(repay.allocation);
    assert.equal(debts[0].principalCents, 8000);
    assert.equal(debts[0].outstandingCents, 5000);
    assert.equal(
      calculateAvailableToSpendBreakdownV7({
        accounts,
        entries,
        postings,
        debts,
        allocations,
        commitments: [],
        commitmentSettlements: [],
        savingsGoals: [],
        planningPeriodEndIso: '2026-04-30',
      }).availableToSpendCents,
      1500000 - 20100 + 3000
    );

    // 11. Duplicate approval & matched-transfer counterpart protection with fee/principal overrides
    const cbeXfer = parseFinancialSmsMessage(
      'You have successfully transferred ETB 1,000.00 from account 1****4567 to account 1****8888 (My Wallet) ' +
        'with total amount of ETB 1,005.00. https://apps.cbe.com.et:100/?id=FT26330FEEMATCH',
      { receivedAtUtc: '2026-04-15T08:00:00.000Z', accounts, categories }
    );
    const tbXfer = parseFinancialSmsMessage(
      'You have received ETB 1,000.00 from Wallet Transfer (1****4567) on 15/04/2026 11:02:00. ' +
        'Your transaction number is TB26330FEEMATCH.',
      { receivedAtUtc: '2026-04-15T08:02:00.000Z', accounts, categories }
    );
    assert.equal(cbeXfer.kind, 'draft');
    assert.equal(tbXfer.kind, 'draft');
    FinanceSmsService.saveDrafts([cbeXfer.draft!, tbXfer.draft!]);
    const cbeApproved = FinanceSmsService.approveDraftAtomically({
      draftId: cbeXfer.draft!.id,
      finalType: 'transfer',
      accountId: 'acc-cbe',
      destinationAccountId: 'acc-telebirr',
      feeCentsOverride: 500,
      occurrenceDate: '2026-04-15',
      description: 'Matched transfer with fee',
      accounts,
      categories,
      parties,
      debts,
      entries,
      postings,
      simpleTransactions: [],
      savingsGoals: [],
    });
    // Re-approving same draft fails
    assert.throws(() =>
      FinanceSmsService.approveDraftAtomically({
        draftId: cbeXfer.draft!.id,
        finalType: 'transfer',
        accountId: 'acc-cbe',
        destinationAccountId: 'acc-telebirr',
        occurrenceDate: '2026-04-15',
        description: 'Dup retry',
        accounts,
        categories,
        parties,
        debts: cbeApproved.debts,
        entries: cbeApproved.entries,
        postings: cbeApproved.postings,
        simpleTransactions: [],
        savingsGoals: [],
      })
    );
    // Approving matched Telebirr incoming leg fails (even if principal override applied)
    assert.throws(() =>
      FinanceSmsService.approveDraftAtomically({
        draftId: tbXfer.draft!.id,
        finalType: 'income',
        accountId: 'acc-telebirr',
        categoryId: 'cat-salary',
        principalCentsOverride: 100000,
        occurrenceDate: '2026-04-15',
        description: 'Matched leg dup',
        accounts,
        categories,
        parties,
        debts: cbeApproved.debts,
        entries: cbeApproved.entries,
        postings: cbeApproved.postings,
        simpleTransactions: [],
        savingsGoals: [],
      })
    );

    // 12. Backup & restore preservation of fee category, fee postings, notes, and receivables
    const snapshot = {
      schemaVersion: 5,
      snapshotFormatVersion: 2,
      databaseSchemaVersion: 16,
      financeSchemaVersion: 7,
      exportedAt: '2026-04-16T00:00:00.000Z',
      accounts,
      categories,
      parties,
      journalEntries: entries,
      postings,
      debts,
      settlementAllocations: allocations,
      transactions: [],
      commitments: [],
      commitmentSettlements: [],
      savingsGoals: [],
      budgets: [],
      recurringRules: [],
      tasks: [],
      notes: [],
      projects: [],
      goals: [],
      events: [],
      inboxItems: [],
      reminders: [],
      dailyPlanningEntries: [],
      dailyRhythmDays: [],
    };
    const importedBackup = SharedStateBridge.importFromAndroidJson(JSON.stringify(snapshot));
    assert.equal(importedBackup.success, true, importedBackup.error);
    assert.ok(importedBackup.state);
    assert.ok(importedBackup.state.postings);
    assert.ok(importedBackup.state.debts);
    const feePostingRestored = importedBackup.state.postings.find(
      (p) => p.entryId === 'entry-e2e-fee-p1' && p.categoryId === SMS_FEE_DEFAULT_CATEGORY_ID
    );
    assert.ok(feePostingRestored);
    assert.equal(feePostingRestored.amountCents, 100);
    assert.equal(importedBackup.state.debts[0].principalCents, 8000);
    assert.equal(importedBackup.state.debts[0].outstandingCents, 5000);
  });
});

describe('Daywell Finance — SMS Splitting Rework: Auto-Allocation, Independent Transactions, Single Fee Assignment & Lifecycle', () => {
  function makeReworkFixtures() {
    const base = makeFixtures();
    const categories: TransactionCategory[] = [
      ...base.categories.filter((c) => c.id !== 'cat-fee'),
      { id: 'cat-transport', name: 'Transport', type: 'expense', colorHex: '#0F766E', isDefault: true, isArchived: false },
      { id: SMS_FEE_DEFAULT_CATEGORY_ID, name: 'Financial Fees', type: 'expense', colorHex: '#64748B', isDefault: true, isArchived: false },
    ];
    return { ...base, categories };
  }

  it('auto-initializes 2 portions (full amount + 0), auto-recalculates final remainder, handles add/remove safely, and preserves manual final-portion override', () => {
    const initialized = initializeSmsSplitAllocations({
      totalAmountCents: 20000,
      defaultCategoryId: 'cat-food',
      defaultOccurrenceDate: '2026-12-06',
      feeCents: 100,
    });
    assert.equal(initialized.length, 2);
    assert.equal(initialized[0].amountCents, 20000);
    assert.equal(initialized[0].feeAssigned, undefined);
    assert.equal(initialized[1].amountCents, 0);
    assert.equal(initialized[1].feeAssigned, undefined);
    assert.equal(
      validateSmsSplitAllocations({
        originalCents: 20000,
        feeCents: 100,
        allocations: initialized,
      }).ok,
      false
    );

    // Editing Portion 1 to 120.00 ETB auto-calculates Portion 2 as 80.00 ETB.
    const editedFirst = recalculateSplitPortionsOnAmountEdit({
      allocations: initialized,
      editedIndex: 0,
      newAmountCents: 12000,
      targetTotalCents: 20000,
      finalPortionManualOverride: false,
    });
    assert.equal(editedFirst.finalPortionManualOverride, false);
    assert.equal(editedFirst.allocations[0].amountCents, 12000);
    assert.equal(editedFirst.allocations[1].amountCents, 8000);

    // Adding Portion 3 after shortening Portion 2 auto-fills remaining into Portion 3.
    const shortenedSecond = recalculateSplitPortionsOnAmountEdit({
      allocations: editedFirst.allocations,
      editedIndex: 1,
      newAmountCents: 5000,
      targetTotalCents: 20000,
      finalPortionManualOverride: false,
    });
    assert.equal(shortenedSecond.finalPortionManualOverride, true);

    const addedThird = addSmsSplitPortion({
      allocations: shortenedSecond.allocations,
      targetTotalCents: 20000,
      defaultCategoryId: 'cat-transport',
      defaultOccurrenceDate: '2026-12-07',
      feeCents: 100,
    });
    assert.equal(addedThird.finalPortionManualOverride, false);
    assert.equal(addedThird.allocations.length, 3);
    assert.equal(addedThird.allocations[2].amountCents, 3000);

    // Explicitly assign fee to Portion 1, then remove Portion 1 -> fee selection clears so user must re-select explicitly.
    const withFeeOnFirst = addedThird.allocations.map((item, idx) =>
      idx === 0 ? { ...item, feeAssigned: true } : item
    );
    const removedFirst = removeSmsSplitPortion({
      allocations: withFeeOnFirst,
      index: 0,
      targetTotalCents: 20000,
      finalPortionManualOverride: false,
      feeCents: 100,
    });
    assert.equal(removedFirst.allocations.length, 2);
    assert.equal(removedFirst.allocations[0].amountCents, 5000);
    assert.equal(removedFirst.allocations[1].amountCents, 15000);
    assert.equal(removedFirst.allocations.filter((a) => a.feeAssigned).length, 0);
    assert.equal(
      validateSmsSplitAllocations({
        originalCents: 20000,
        feeCents: 100,
        allocations: removedFirst.allocations,
      }).ok,
      false
    );

    // Deliberately editing final portion preserves manual override and blocks mismatched approval.
    const manualFinal = recalculateSplitPortionsOnAmountEdit({
      allocations: editedFirst.allocations,
      editedIndex: 1,
      newAmountCents: 7500,
      targetTotalCents: 20000,
      finalPortionManualOverride: false,
    });
    assert.equal(manualFinal.finalPortionManualOverride, true);
    const editFirstAfterManual = recalculateSplitPortionsOnAmountEdit({
      allocations: manualFinal.allocations,
      editedIndex: 0,
      newAmountCents: 11000,
      targetTotalCents: 20000,
      finalPortionManualOverride: manualFinal.finalPortionManualOverride,
    });
    assert.equal(editFirstAfterManual.allocations[1].amountCents, 7500);
    const mismatchValidation = validateSmsSplitAllocations({
      originalCents: 20000,
      feeCents: 100,
      allocations: editFirstAfterManual.allocations,
    });
    assert.equal(mismatchValidation.ok, false);
    assert.equal(mismatchValidation.remainingCents, 1500);
  });

  it('creates genuinely independent transactions across types, dates, categories, recipients, due dates, accounts, and descriptions while keeping SMS movementDate', () => {
    const { accounts, openingEntries, openingPostings, categories, parties } = makeReworkFixtures();
    const draft = makeExpenseDraft(20000, {
      id: 'draft-indep-4',
      transactionDateIso: '2026-12-06',
    });

    const built = buildApprovedSmsLedgerEntry({
      entryId: 'entry-indep-4',
      draft,
      finalType: 'expense',
      accountId: 'acc-cbe',
      occurrenceDate: '2026-12-06',
      movementDate: '2026-12-06',
      description: 'Original bank debit',
      accounts,
      categories,
      parties,
      splitAllocations: [
        {
          id: 'p1',
          type: 'personal_expense',
          amountCents: 10000,
          occurrenceDate: '2026-12-06',
          categoryId: 'cat-food',
          description: 'Market groceries',
        },
        {
          id: 'p2',
          type: 'personal_expense',
          amountCents: 4000,
          occurrenceDate: '2026-12-07',
          categoryId: 'cat-transport',
          description: 'Taxi ride',
        },
        {
          id: 'p3',
          type: 'receivable',
          amountCents: 3500,
          occurrenceDate: '2026-12-08',
          partyId: 'party-sara',
          dueDate: '2026-12-20',
          description: 'Sara shared lunch',
        },
        {
          id: 'p4',
          type: 'transfer',
          amountCents: 2500,
          occurrenceDate: '2026-12-09',
          destinationAccountId: 'acc-telebirr',
          description: 'Top-up Telebirr',
        },
      ],
    });

    assert.equal(built.entries.length, 4);
    assert.deepEqual(
      built.entries.map((e) => e.entryType),
      ['standard', 'standard', 'debt_issuance', 'transfer']
    );
    assert.deepEqual(
      built.entries.map((e) => e.occurrenceDate),
      ['2026-12-06', '2026-12-07', '2026-12-08', '2026-12-09']
    );
    assert.deepEqual(
      built.entries.map((e) => e.description),
      ['Market groceries', 'Taxi ride', 'Sara shared lunch', 'Top-up Telebirr']
    );
    const bankAssetPostings = built.postings.filter(
      (p) => p.accountId === 'acc-cbe' || p.accountId === 'acc-telebirr'
    );
    assert.equal(bankAssetPostings.length, 5);
    assert.ok(bankAssetPostings.every((p) => p.accountMovementDate === '2026-12-06'));

    assert.equal(built.debts.length, 1);
    assert.equal(built.debts[0].originEntryId, 'entry-indep-4-p3');
    assert.equal(built.debts[0].dueDate, '2026-12-20');
    assert.equal(built.debts[0].principalCents, 3500);

    const entries = [...openingEntries, ...built.entries];
    const postings = [...openingPostings, ...built.postings];
    assert.equal(
      calculateAccountBalance(accounts.find((a) => a.id === 'acc-cbe')!, postings, undefined, entries),
      1000000 - 20000
    );
    assert.equal(
      calculateAccountBalance(accounts.find((a) => a.id === 'acc-telebirr')!, postings, undefined, entries),
      500000 + 2500
    );

    const report = generateOccurrenceReport({
      entries,
      postings,
      accounts,
      categories,
      debts: built.debts,
      startDate: '2026-12-01',
      endDate: '2026-12-31',
    });
    assert.equal(report.totalExpenseCents, 14000);
    assert.equal(report.totalIncomeCents, 0);
  });

  it('supports single-portion fee assignment on receivable and transfer portions and rejects invalid fee configurations', () => {
    const { accounts, openingEntries, openingPostings, categories, parties } = makeReworkFixtures();
    const draft = makeExpenseDraft(20000, {
      id: 'draft-fee-rec-xfer',
      serviceFeeCents: 100,
      totalAmountCents: 20100,
    });

    // Validation errors for fee configurations
    assert.equal(
      validateSmsSplitAllocations({
        originalCents: 20100,
        feeCents: 100,
        sourceAccountId: 'acc-cbe',
        accounts,
        categories,
        parties,
        allocations: [
          { id: 'p1', type: 'personal_expense', amountCents: 12100, categoryId: 'cat-food' },
          { id: 'p2', type: 'receivable', amountCents: 8000, partyId: 'party-sara' },
        ],
      }).ok,
      false
    );
    assert.equal(
      validateSmsSplitAllocations({
        originalCents: 20100,
        feeCents: 100,
        sourceAccountId: 'acc-cbe',
        accounts,
        categories,
        parties,
        allocations: [
          { id: 'p1', type: 'personal_expense', amountCents: 12050, categoryId: 'cat-food', feeAssigned: true },
          { id: 'p2', type: 'receivable', amountCents: 8050, partyId: 'party-sara', feeAssigned: true },
        ],
      }).ok,
      false
    );
    assert.equal(
      validateSmsSplitAllocations({
        originalCents: 20100,
        feeCents: 100,
        sourceAccountId: 'acc-cbe',
        accounts,
        categories,
        parties,
        allocations: [
          { id: 'p1', type: 'personal_expense', amountCents: 20000, categoryId: 'cat-food' },
          { id: 'p2', type: 'receivable', amountCents: 100, partyId: 'party-sara', feeAssigned: true },
        ],
      }).ok,
      false
    );

    // Case 1: Fee assigned to receivable portion (8,100 = 8,000 friend debt + 100 user fee)
    const feeOnReceivable = buildApprovedSmsLedgerEntry({
      entryId: 'entry-fee-on-rec',
      draft,
      finalType: 'expense',
      accountId: 'acc-cbe',
      occurrenceDate: '2026-12-06',
      description: 'Fee on receivable',
      accounts,
      categories,
      parties,
      splitAllocations: [
        { id: 'p1', type: 'personal_expense', amountCents: 12000, categoryId: 'cat-food' },
        { id: 'p2', type: 'receivable', amountCents: 8100, partyId: 'party-sara', feeAssigned: true },
      ],
    });
    assert.equal(feeOnReceivable.debts.length, 1);
    assert.equal(feeOnReceivable.debts[0].principalCents, 8000);
    const recFeePost = feeOnReceivable.postings.find(
      (p) => p.entryId === 'entry-fee-on-rec-p2' && p.categoryId === SMS_FEE_DEFAULT_CATEGORY_ID
    );
    assert.ok(recFeePost);
    assert.equal(recFeePost.amountCents, 100);
    assert.equal(
      calculateAccountBalance(
        accounts.find((a) => a.id === 'acc-cbe')!,
        [...openingPostings, ...feeOnReceivable.postings],
        undefined,
        [...openingEntries, ...feeOnReceivable.entries]
      ),
      1000000 - 20100
    );

    // Case 2: Fee assigned to transfer portion (8,100 = 8,000 destination transfer + 100 user fee)
    const ensured = ensureDefaultSplitFeeAssignment(
      [
        { id: 'p1', type: 'personal_expense', amountCents: 12000, categoryId: 'cat-food' },
        { id: 'p2', type: 'transfer', amountCents: 8100, destinationAccountId: 'acc-telebirr', feeAssigned: true },
      ],
      100
    );
    const feeOnTransfer = buildApprovedSmsLedgerEntry({
      entryId: 'entry-fee-on-xfer',
      draft,
      finalType: 'expense',
      accountId: 'acc-cbe',
      occurrenceDate: '2026-12-06',
      description: 'Fee on transfer',
      accounts,
      categories,
      parties,
      splitAllocations: ensured,
    });
    const xferEntries = [...openingEntries, ...feeOnTransfer.entries];
    const xferPostings = [...openingPostings, ...feeOnTransfer.postings];
    assert.equal(
      calculateAccountBalance(accounts.find((a) => a.id === 'acc-telebirr')!, xferPostings, undefined, xferEntries),
      500000 + 8000
    );
    assert.equal(
      calculateAccountBalance(accounts.find((a) => a.id === 'acc-cbe')!, xferPostings, undefined, xferEntries),
      1000000 - 20100
    );
    const xferSpend = calculateCanonicalCategorySpendV7({
      entries: xferEntries,
      postings: xferPostings,
      accounts,
      categories,
      debts: [],
      startDate: '2026-12-01',
      endDate: '2026-12-31',
    });
    assert.equal(xferSpend.directSpendByCategoryId['cat-food'], 12000);
    assert.equal(xferSpend.directSpendByCategoryId[SMS_FEE_DEFAULT_CATEGORY_ID], 100);
    assert.equal(xferSpend.totalExpenseCents, 12100);
  });

  it('allows editing, voiding, restoring, and settling each split transaction independently without affecting sibling transactions from the same SMS', () => {
    const { accounts, openingEntries, openingPostings, categories, parties } = makeReworkFixtures();
    const draft = makeExpenseDraft(20000, { id: 'draft-indep-lifecycle' });
    const built = buildApprovedSmsLedgerEntry({
      entryId: 'entry-indep-life',
      draft,
      finalType: 'expense',
      accountId: 'acc-cbe',
      occurrenceDate: '2026-12-06',
      description: 'Split lifecycle',
      accounts,
      categories,
      parties,
      splitAllocations: [
        { id: 'p1', type: 'personal_expense', amountCents: 10000, categoryId: 'cat-food', occurrenceDate: '2026-12-06', description: 'Groceries' },
        { id: 'p2', type: 'receivable', amountCents: 6000, partyId: 'party-sara', occurrenceDate: '2026-12-07', description: 'Sara dinner' },
        { id: 'p3', type: 'transfer', amountCents: 4000, destinationAccountId: 'acc-telebirr', occurrenceDate: '2026-12-08', description: 'Wallet top-up' },
      ],
    });

    let entries = [...openingEntries, ...built.entries];
    let postings = [...openingPostings, ...built.postings];
    let debts = [...built.debts];
    let simpleTxs = [...built.simpleTxs];

    // 1. Edit only portion 1 (change category to cat-transport & date to 2026-12-10)
    const replacement = buildDirectExpense({
      id: 'entry-indep-life-p1-corr',
      assetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-transport',
      amountCents: 10000,
      occurrenceDate: '2026-12-10',
      movementDate: '2026-12-06',
      description: 'Edited Taxi instead of Groceries',
    });
    const corrected = correctJournalEntryV7({
      originalEntryId: 'entry-indep-life-p1',
      replacementEntry: replacement.entry,
      replacementPostings: replacement.postings,
      correctionReason: 'Wrong category',
      accounts,
      entries,
      postings,
      debts,
      allocations: [],
      commitments: [],
      savingsGoals: [],
      simpleTransactions: simpleTxs,
    });
    entries = corrected.updatedEntries;
    postings = corrected.updatedPostings;
    debts = corrected.updatedDebts;
    simpleTxs = corrected.updatedSimpleTransactions;

    assert.equal(entries.find((e) => e.id === 'entry-indep-life-p1')?.isVoided, true);
    assert.equal(entries.find((e) => e.id === 'entry-indep-life-p2')?.isVoided, false);
    assert.equal(entries.find((e) => e.id === 'entry-indep-life-p3')?.isVoided, false);

    // 2. Void portion 3 (transfer) without touching p1 correction or p2 receivable
    const voidedXfer = voidJournalEntryGuardedV7({
      entryId: 'entry-indep-life-p3',
      reason: 'Transfer cancelled',
      accounts,
      entries,
      postings,
      debts,
      allocations: [],
      commitments: [],
      commitmentSettlements: [],
      savingsGoals: [],
      simpleTransactions: simpleTxs,
    });
    entries = voidedXfer.updatedEntries;
    assert.equal(
      calculateAccountBalance(accounts.find((a) => a.id === 'acc-telebirr')!, postings, undefined, entries),
      500000
    );
    assert.equal(
      calculateAccountBalance(accounts.find((a) => a.id === 'acc-cbe')!, postings, undefined, entries),
      1000000 - 16000
    );
    assert.equal(debts[0].status, 'active');

    // 3. Restore portion 3
    const unvoidedXfer = unvoidJournalEntryGuardedV7({
      entryId: 'entry-indep-life-p3',
      accounts,
      entries,
      postings,
      debts,
      allocations: [],
      commitments: [],
      commitmentSettlements: [],
      savingsGoals: [],
      simpleTransactions: simpleTxs,
    });
    entries = unvoidedXfer.updatedEntries;
    assert.equal(
      calculateAccountBalance(accounts.find((a) => a.id === 'acc-telebirr')!, postings, undefined, entries),
      504000
    );
  });

  it('UI renders fee visibly with no silent Portion 1 default, updates principal on selection, and blocks Save & Approve on missing or duplicate fee selection', () => {
    const { accounts, categories, parties } = makeReworkFixtures();
    const draftBase = makeExpenseDraft(20000, {
      id: 'draft-ui-fee-select',
      principalCents: 19425,
      serviceFeeCents: 575,
      totalAmountCents: 20000,
    });

    const renderModalHtml = (draft: FinanceSmsDraft): string =>
      renderToStaticMarkup(
        React.createElement(FinanceSmsDraftsModal, {
          isOpen: true,
          drafts: [draft],
          accounts,
          categories,
          parties,
          initialEditingDraftId: draft.id,
          initialSplitEnabled: true,
          onClose: () => {},
          onImportMessages: () => ({
            importedCount: 0,
            unrecognizedCount: 0,
            duplicateCount: 0,
            ignoredCount: 0,
            importedDrafts: [],
            duplicateMatches: [],
            ignoredReasons: [],
          }),
          onUpdateDraftReview: () => ({ ok: true }),
          onDismissDraft: () => ({ ok: true }),
          onApproveDraft: () => ({ ok: true }),
        })
      );

    const isSaveApproveDisabled = (html: string): boolean => {
      const m = html.match(
        /<button([^>]*)>(?:(?!<\/button>).)*?Save &amp; Approve<\/span><\/button>/s
      );
      assert.ok(m, 'Save & Approve button should be rendered');
      const attrsWithoutClass = m[1].replace(/\sclass="[^"]*"/g, '');
      return /\bdisabled\b/.test(attrsWithoutClass);
    };

    // 1. Default split initialization: 5.75 ETB fee is clearly visible, no radio is checked, Save & Approve is disabled.
    const initialHtml = renderModalHtml(draftBase);
    assert.ok(initialHtml.includes('Transfer fee: 5.75 ETB (personal bank fee)'));
    assert.ok(initialHtml.includes('Select which single portion covers this fee before approving.'));
    assert.equal(isSaveApproveDisabled(initialHtml), true);
    assert.ok(!initialHtml.includes('checked=""'));

    // 1b. Even when amounts sum to exact 200.00 ETB, missing fee selection still blocks Save & Approve.
    const missingFeePositiveDraft: FinanceSmsDraft = {
      ...draftBase,
      reviewedSplitAllocations: [
        {
          id: 'split-1',
          type: 'personal_expense',
          amountCents: 11425,
          occurrenceDate: '2026-12-06',
          categoryId: 'cat-food',
          description: 'Groceries',
        },
        {
          id: 'split-2',
          type: 'receivable',
          amountCents: 8575,
          occurrenceDate: '2026-12-06',
          partyId: 'party-sara',
          description: 'Sara share',
        },
      ],
    };
    const missingFeeHtml = renderModalHtml(missingFeePositiveDraft);
    assert.ok(missingFeeHtml.includes('Select which single portion covers this fee before approving.'));
    assert.ok(missingFeeHtml.includes('Select which portion covers the bank transfer fee.'));
    assert.equal(isSaveApproveDisabled(missingFeeHtml), true);

    // 2. Explicit selection on Portion 2 (receivable 85.75 ETB = 80.00 principal + 5.75 user fee) recalculates principal and enables Save & Approve.
    const selectedPortion2Draft: FinanceSmsDraft = {
      ...draftBase,
      reviewedSplitAllocations: [
        {
          id: 'split-1',
          type: 'personal_expense',
          amountCents: 11425,
          occurrenceDate: '2026-12-06',
          categoryId: 'cat-food',
          description: 'Groceries',
        },
        {
          id: 'split-2',
          type: 'receivable',
          amountCents: 8575,
          occurrenceDate: '2026-12-06',
          partyId: 'party-sara',
          description: 'Sara share',
          feeAssigned: true,
        },
      ],
    };
    const selectedHtml = renderModalHtml(selectedPortion2Draft);
    assert.ok(selectedHtml.includes('Transfer fee: 5.75 ETB (personal bank fee) assigned to Portion 2.'));
    assert.ok(selectedHtml.includes('Friend owes 80.00 ETB + your personal fee 5.75 ETB = 85.75 ETB'));
    assert.ok(selectedHtml.includes('Ready to approve'));
    assert.equal(isSaveApproveDisabled(selectedHtml), false);

    // 3. Invalid duplicate fee selection blocks Save & Approve with error banner.
    const duplicateFeeDraft: FinanceSmsDraft = {
      ...draftBase,
      reviewedSplitAllocations: [
        {
          id: 'split-1',
          type: 'personal_expense',
          amountCents: 11425,
          occurrenceDate: '2026-12-06',
          categoryId: 'cat-food',
          feeAssigned: true,
        },
        {
          id: 'split-2',
          type: 'receivable',
          amountCents: 8575,
          occurrenceDate: '2026-12-06',
          partyId: 'party-sara',
          feeAssigned: true,
        },
      ],
    };
    const duplicateHtml = renderModalHtml(duplicateFeeDraft);
    assert.ok(duplicateHtml.includes('Select exactly one portion (currently 2 selected).'));
    assert.equal(isSaveApproveDisabled(duplicateHtml), true);
  });

  it('repository service proves ETB 200 split into 4 portions deducts original bank account once in aggregate, records fee once, isolates sibling actions, and blocks duplicate approval', () => {
    const store = installMemoryLocalStorage();
    const { accounts, openingEntries, openingPostings, categories, parties } = makeReworkFixtures();
    const cbe = accounts.find((a) => a.id === 'acc-cbe')!;
    const telebirr = accounts.find((a) => a.id === 'acc-telebirr')!;

    // Import an ETB 200.00 CBE SMS (195.00 principal + 5.00 service charge = 200.00 total bank deduction)
    const rawSms =
      'Dear Customer, your Account 1000****4567 has been debited with ETB 195.00. ' +
      'Service charge of ETB 5.00. Total amount deducted: ETB 200.00. Ref FT26120PROOF200.';
    const imported = FinanceSmsService.importSmsMessages({
      rawMessages: [rawSms],
      providerHint: 'cbe',
      accounts,
      categories,
      receivedAtUtc: '2026-12-06T10:00:00.000Z',
    });
    assert.equal(imported.summary.importedCount, 1);
    const draft = imported.summary.importedDrafts[0];
    assert.equal(draft.totalAmountCents, 20000);
    assert.equal(draft.serviceFeeCents, 500);

    let entries: JournalEntry[] = [...openingEntries];
    let postings: Posting[] = [...openingPostings];
    let debts: Debt[] = [];
    let simpleTransactions: SimpleTransaction[] = [];
    let savingsGoals: SharedSavingsGoal[] = [];

    // Guard 1: Missing feeAssigned blocks atomic repository approval without mutating balances.
    assert.throws(() => {
      FinanceSmsService.approveDraftAtomically({
        draftId: draft.id,
        finalType: 'expense',
        accountId: cbe.id,
        occurrenceDate: '2026-12-06',
        movementDate: '2026-12-06',
        description: 'ETB 200 4-way split',
        accounts,
        categories,
        parties,
        debts,
        entries,
        postings,
        simpleTransactions,
        savingsGoals,
        entryId: 'entry-proof-200',
        splitAllocations: [
          { id: 'p1', type: 'personal_expense', amountCents: 9000, occurrenceDate: '2026-12-06', categoryId: 'cat-food', description: 'Groceries' },
          { id: 'p2', type: 'personal_expense', amountCents: 4000, occurrenceDate: '2026-12-07', categoryId: 'cat-transport', description: 'Transport' },
          { id: 'p3', type: 'receivable', amountCents: 3500, occurrenceDate: '2026-12-08', partyId: 'party-sara', dueDate: '2026-12-20', description: 'Sara share' },
          { id: 'p4', type: 'transfer', amountCents: 3500, occurrenceDate: '2026-12-09', destinationAccountId: telebirr.id, description: 'Wallet top-up' },
        ],
      });
    }, DoubleEntryValidationError);
    assert.equal(entries.length, openingEntries.length);
    assert.equal(calculateAccountBalance(cbe, postings, undefined, entries), 1000000);

    // Guard 2: Duplicate feeAssigned across two portions blocks approval.
    assert.throws(() => {
      FinanceSmsService.approveDraftAtomically({
        draftId: draft.id,
        finalType: 'expense',
        accountId: cbe.id,
        occurrenceDate: '2026-12-06',
        movementDate: '2026-12-06',
        description: 'ETB 200 4-way split',
        accounts,
        categories,
        parties,
        debts,
        entries,
        postings,
        simpleTransactions,
        savingsGoals,
        entryId: 'entry-proof-200',
        splitAllocations: [
          { id: 'p1', type: 'personal_expense', amountCents: 9000, occurrenceDate: '2026-12-06', categoryId: 'cat-food', feeAssigned: true },
          { id: 'p2', type: 'personal_expense', amountCents: 4000, occurrenceDate: '2026-12-07', categoryId: 'cat-transport' },
          { id: 'p3', type: 'receivable', amountCents: 3500, occurrenceDate: '2026-12-08', partyId: 'party-sara', feeAssigned: true },
          { id: 'p4', type: 'transfer', amountCents: 3500, occurrenceDate: '2026-12-09', destinationAccountId: telebirr.id },
        ],
      });
    }, DoubleEntryValidationError);
    assert.equal(entries.length, openingEntries.length);

    // Approve with explicit single-portion fee on Portion 3 (Receivable 35.00 gross = 30.00 Sara debt + 5.00 personal fee).
    const committed = FinanceSmsService.approveDraftAtomically({
      draftId: draft.id,
      finalType: 'expense',
      accountId: cbe.id,
      occurrenceDate: '2026-12-06',
      movementDate: '2026-12-06',
      description: 'ETB 200 4-way split',
      accounts,
      categories,
      parties,
      debts,
      entries,
      postings,
      simpleTransactions,
      savingsGoals,
      entryId: 'entry-proof-200',
      splitAllocations: [
        { id: 'p1', type: 'personal_expense', amountCents: 9000, occurrenceDate: '2026-12-06', categoryId: 'cat-food', description: 'Market groceries' },
        { id: 'p2', type: 'personal_expense', amountCents: 4000, occurrenceDate: '2026-12-07', categoryId: 'cat-transport', description: 'Bus fare' },
        { id: 'p3', type: 'receivable', amountCents: 3500, occurrenceDate: '2026-12-08', partyId: 'party-sara', dueDate: '2026-12-20', description: 'Sara dinner', feeAssigned: true },
        { id: 'p4', type: 'transfer', amountCents: 3500, occurrenceDate: '2026-12-09', destinationAccountId: telebirr.id, description: 'Telebirr refill' },
      ],
    });
    entries = committed.entries;
    postings = committed.postings;
    debts = committed.debts;
    simpleTransactions = committed.simpleTransactions;
    savingsGoals = committed.savingsGoals;

    // Proof A: 4 independent balanced JournalEntry rows with independent dates & descriptions.
    const splitEntries = committed.result.entries;
    assert.equal(splitEntries.length, 4);
    assert.deepEqual(
      splitEntries.map((e) => e.occurrenceDate),
      ['2026-12-06', '2026-12-07', '2026-12-08', '2026-12-09']
    );
    assert.deepEqual(
      splitEntries.map((e) => e.description),
      ['Market groceries', 'Bus fare', 'Sara dinner', 'Telebirr refill']
    );
    for (const e of splitEntries) {
      assert.doesNotThrow(() =>
        validateBalancedEntry(postings.filter((p) => p.entryId === e.id))
      );
    }

    // Proof B: Original bank withdrawal (ETB 200.00 = 20,000 cents) is represented ONCE in aggregate, never per portion.
    const splitEntryIds = new Set(splitEntries.map((e) => e.id));
    const cbeCreditPostings = postings.filter(
      (p) => splitEntryIds.has(p.entryId) && p.accountId === cbe.id && p.direction === 'credit'
    );
    assert.equal(cbeCreditPostings.length, 4);
    assert.equal(cbeCreditPostings.some((p) => p.amountCents === 20000), false);
    assert.equal(
      cbeCreditPostings.reduce((sum, p) => sum + p.amountCents, 0),
      20000
    );
    assert.equal(calculateAccountBalance(cbe, postings, undefined, entries), 1000000 - 20000);
    assert.equal(calculateAccountBalance(telebirr, postings, undefined, entries), 500000 + 3500);

    // Proof C: Transfer fee (5.00 ETB) recorded ONCE on cat-fees, never inflated into Sara's receivable.
    const feePostings = postings.filter(
      (p) => splitEntryIds.has(p.entryId) && p.categoryId === SMS_FEE_DEFAULT_CATEGORY_ID
    );
    assert.equal(feePostings.length, 1);
    assert.equal(feePostings[0].amountCents, 500);
    assert.equal(feePostings[0].entryId, 'entry-proof-200-p3');
    assert.equal(debts.length, 1);
    assert.equal(debts[0].principalCents, 3000);
    assert.equal(debts[0].outstandingCents, 3000);

    // Proof D: Correcting, voiding, and settling individual portions leaves sibling entries & non-duplication intact.
    const correctedP2 = correctJournalEntryV7({
      originalEntryId: 'entry-proof-200-p2',
      replacementEntry: buildDirectExpense({
        id: 'entry-proof-200-p2-corr',
        assetAccountId: cbe.id,
        expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
        categoryId: 'cat-home',
        amountCents: 4000,
        occurrenceDate: '2026-12-10',
        movementDate: '2026-12-06',
        description: 'Household detergent',
      }).entry,
      replacementPostings: buildDirectExpense({
        id: 'entry-proof-200-p2-corr',
        assetAccountId: cbe.id,
        expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
        categoryId: 'cat-home',
        amountCents: 4000,
        occurrenceDate: '2026-12-10',
        movementDate: '2026-12-06',
        description: 'Household detergent',
      }).postings,
      correctionReason: 'Reclassify transport to household',
      accounts,
      entries,
      postings,
      debts,
      allocations: [],
      commitments: [],
      savingsGoals,
      simpleTransactions,
    });
    entries = correctedP2.updatedEntries;
    postings = correctedP2.updatedPostings;
    assert.equal(calculateAccountBalance(cbe, postings, undefined, entries), 1000000 - 20000);

    const voidedP1 = voidJournalEntryGuardedV7({
      entryId: 'entry-proof-200-p1',
      reason: 'Remove groceries portion',
      accounts,
      entries,
      postings,
      debts,
      allocations: [],
      commitments: [],
      commitmentSettlements: [],
      savingsGoals,
      simpleTransactions,
    });
    entries = voidedP1.updatedEntries;
    assert.equal(calculateAccountBalance(cbe, postings, undefined, entries), 1000000 - 11000);
    assert.equal(entries.find((e) => e.id === 'entry-proof-200-p3')?.isVoided, false);
    assert.equal(entries.find((e) => e.id === 'entry-proof-200-p4')?.isVoided, false);

    // Restore portion 1 and partially settle Sara's receivable (p3) without disturbing siblings.
    const restoredP1 = unvoidJournalEntryGuardedV7({
      entryId: 'entry-proof-200-p1',
      accounts,
      entries,
      postings,
      debts,
      allocations: [],
      commitments: [],
      commitmentSettlements: [],
      savingsGoals,
      simpleTransactions,
    });
    entries = restoredP1.updatedEntries;
    const partialSettle = buildDebtSettlement({
      settlementEntryId: 'entry-proof-200-settle-p3',
      debt: debts[0],
      settlementAccountId: telebirr.id,
      debtAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      allocatedPrincipalCents: 1500,
      settlementDate: '2026-12-11',
      description: 'Sara partial repayment',
    });
    entries = [...entries, partialSettle.entry];
    postings = [...postings, ...partialSettle.postings];
    debts = [partialSettle.updatedDebt];
    assert.equal(debts[0].outstandingCents, 1500);
    assert.equal(calculateAccountBalance(cbe, postings, undefined, entries), 1000000 - 20000);
    assert.equal(calculateAccountBalance(telebirr, postings, undefined, entries), 500000 + 3500 + 1500);

    // Proof E: Duplicate approval attempt on the approved SMS draft is blocked and leaves persisted store & balances unchanged.
    const persistedEntriesBeforeDup = (
      JSON.parse(store.get('daywell_journal_entries')!) as JournalEntry[]
    ).length;
    const persistedPostingsBeforeDup = (
      JSON.parse(store.get('daywell_postings')!) as Posting[]
    ).length;
    assert.throws(() => {
      FinanceSmsService.approveDraftAtomically({
        draftId: draft.id,
        finalType: 'expense',
        accountId: cbe.id,
        occurrenceDate: '2026-12-06',
        description: 'Duplicate retry',
        accounts,
        categories,
        parties,
        debts,
        entries,
        postings,
        simpleTransactions,
        savingsGoals,
        entryId: 'entry-proof-200-dup',
        splitAllocations: [
          { id: 'd1', type: 'personal_expense', amountCents: 10000, categoryId: 'cat-food', feeAssigned: true },
          { id: 'd2', type: 'personal_expense', amountCents: 10000, categoryId: 'cat-home' },
        ],
      });
    }, DoubleEntryValidationError);
    assert.equal(
      (JSON.parse(store.get('daywell_journal_entries')!) as JournalEntry[]).length,
      persistedEntriesBeforeDup
    );
    assert.equal(
      (JSON.parse(store.get('daywell_postings')!) as Posting[]).length,
      persistedPostingsBeforeDup
    );
    assert.equal(calculateAccountBalance(cbe, postings, undefined, entries), 1000000 - 20000);
  });
});
