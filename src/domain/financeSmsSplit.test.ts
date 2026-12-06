import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import {
  Account,
  Debt,
  JournalEntry,
  Party,
  Posting,
  SettlementAllocation,
  TransactionCategory,
  assignDebtParty,
  buildDebtSettlement,
  calculateAccountBalance,
  calculateAvailableToSpend,
  calculateLiquidCash,
  calculateNetPosition,
  generateOccurrenceReport,
  validateBalancedEntry,
} from './doubleEntryFinance';
import {
  FinanceSmsDraft,
  SmsSplitAllocation,
  buildApprovedSmsLedgerEntry,
  computeSmsFingerprint,
  findDuplicateSmsDraft,
  parseFinancialSmsMessage,
  validateSmsSplitAllocations,
} from './financeSms';
import { SYSTEM_CONTROL_ACCOUNT_IDS } from './sharedFoundation';
import { voidJournalEntryGuardedV7 } from './financeV7Engine';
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

  it('Example 1: splits single SMS across multiple personal expense categories with zero debts', () => {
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

    assert.equal(built.entry.entryType, 'split_expense');
    assert.equal(built.debts.length, 0);
    assert.doesNotThrow(() => validateBalancedEntry(built.postings));

    const bankPostings = built.postings.filter((p) => p.accountId === 'acc-cbe');
    assert.equal(bankPostings.length, 1);
    assert.equal(bankPostings[0].direction, 'credit');
    assert.equal(bankPostings[0].amountCents, 250000);

    const entries = [...openingEntries, built.entry];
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

  it('Example 2 & 3: mixed personal expenses + assigned and unassigned receivables with separate bank fee', () => {
    const { accounts, openingEntries, openingPostings, categories, parties } = makeFixtures();
    const draft = makeExpenseDraft(300000, { serviceFeeCents: 500, vatCents: 75 });
    const allocations: SmsSplitAllocation[] = [
      { id: 'p1', type: 'personal_expense', amountCents: 100000, categoryId: 'cat-food', description: 'My groceries' },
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

    assert.doesNotThrow(() => validateBalancedEntry(built.postings));
    assert.equal(built.debts.length, 2);
    const assigned = built.debts.find((d) => d.partyId === 'party-sara')!;
    const unassigned = built.debts.find((d) => !d.partyId)!;
    assert.equal(assigned.principalCents, 120000);
    assert.equal(assigned.dueDate, '2026-04-20');
    assert.equal(unassigned.partyId, undefined);
    assert.equal(unassigned.principalCents, 80000);
    assert.equal(unassigned.description, 'Office snack run (TBD)');
    assert.equal(parties.length, 3);

    const bankCredits = built.postings.filter((p) => p.accountId === 'acc-cbe');
    assert.equal(bankCredits.length, 1);
    assert.equal(bankCredits[0].amountCents, 300575);

    const entries = [...openingEntries, built.entry];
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
    assert.equal(reExported.databaseSchemaVersion, 16);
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
