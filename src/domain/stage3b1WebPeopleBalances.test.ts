import { afterEach, beforeEach, describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import {
  Account,
  applyDebtMetadataEdit,
  assignDebtParty,
  buildBorrowMoney,
  buildDebtSettlement,
  buildDebtWriteOff,
  buildLendMoney,
  buildNonCashDebtSettlement,
  buildOpeningDebt,
  computePeopleBalances,
  Debt,
  JournalEntry,
  Party,
  Posting,
  SettlementAllocation,
  TransactionCategory,
} from './doubleEntryFinance';
import { verifyFinanceV7Integrity } from './financeV7Engine';
import { SYSTEM_CONTROL_ACCOUNT_IDS } from './sharedFoundation';
import { assignDebtPartyFromCanonicalStorage } from '../services/financeWebActions';
import { PeopleBalancesWorkspace } from '../components/finance/PeopleBalancesWorkspace';
import {
  AddBalanceModal,
  CashSettlementModal,
  EditDebtInfoModal,
  NonCashSettlementModal,
  PersonFormModal,
} from '../components/finance/PeopleBalancesModals';
import { FinancePlanTab } from '../components/finance/FinancePlanTab';
import { FinanceMoreTab } from '../components/finance/FinanceMoreTab';

const REPO_ROOT = process.cwd();

class MockLocalStorage {
  private readonly store = new Map<string, string>();

  public get length(): number {
    return this.store.size;
  }

  public key(index: number): string | null {
    return Array.from(this.store.keys())[index] ?? null;
  }

  public getItem(key: string): string | null {
    return this.store.has(key) ? this.store.get(key)! : null;
  }

  public setItem(key: string, value: string): void {
    this.store.set(key, String(value));
  }

  public removeItem(key: string): void {
    this.store.delete(key);
  }

  public clear(): void {
    this.store.clear();
  }
}

function createFixture() {
  const now = '2026-11-15T08:00:00.000Z';
  const accounts: Account[] = [
    {
      id: SYSTEM_CONTROL_ACCOUNT_IDS.equity,
      name: 'Opening Balance Equity',
      type: 'equity',
      subType: 'opening_equity',
      currencyCode: 'ETB',
      openingBalanceCents: 0,
      isArchived: false,
      isSystem: true,
      createdAt: now,
    },
    {
      id: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      name: 'System Expense',
      type: 'expense',
      subType: 'nominal_expense',
      currencyCode: 'ETB',
      openingBalanceCents: 0,
      isArchived: false,
      isSystem: true,
      createdAt: now,
    },
    {
      id: SYSTEM_CONTROL_ACCOUNT_IDS.income,
      name: 'System Income',
      type: 'income',
      subType: 'nominal_income',
      currencyCode: 'ETB',
      openingBalanceCents: 0,
      isArchived: false,
      isSystem: true,
      createdAt: now,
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
      createdAt: now,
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
      createdAt: now,
    },
    {
      id: 'acc-cbe',
      name: 'CBE Main',
      type: 'asset',
      subType: 'bank',
      currencyCode: 'ETB',
      openingBalanceCents: 3000000,
      openingBalanceDate: '2026-11-01',
      isArchived: false,
      isSystem: false,
      createdAt: now,
    },
    {
      id: 'acc-telebirr',
      name: 'Telebirr Wallet',
      type: 'asset',
      subType: 'mobile_money',
      currencyCode: 'ETB',
      openingBalanceCents: 900000,
      openingBalanceDate: '2026-11-01',
      isArchived: false,
      isSystem: false,
      createdAt: now,
    },
    {
      id: 'acc-usd',
      name: 'Legacy USD Cash',
      type: 'asset',
      subType: 'cash',
      currencyCode: 'USD',
      openingBalanceCents: 50000,
      openingBalanceDate: '2026-01-01',
      isArchived: false,
      isSystem: false,
      createdAt: now,
    },
  ];

  const categories: TransactionCategory[] = [
    { id: 'cat-food', name: 'Food & Dining', type: 'expense', colorHex: '#1B4D3E', isDefault: true, isArchived: false },
    { id: 'cat-fees', name: 'Financial Fees', type: 'expense', colorHex: '#64748B', isDefault: true, isArchived: false },
  ];

  const parties: Party[] = [
    {
      id: 'party-sara',
      name: 'Sara Tadesse',
      partyType: 'friend',
      phone: '+251911223344',
      notes: 'Coffee and shared rides',
      isArchived: false,
      createdAt: now,
    },
    {
      id: 'party-dawit',
      name: 'Dawit Bekele',
      partyType: 'colleague',
      isArchived: false,
      createdAt: now,
    },
    {
      id: 'party-archived',
      name: 'Mekdes Hailu',
      partyType: 'person',
      notes: 'All closed out',
      isArchived: true,
      createdAt: now,
    },
  ];

  return { accounts, categories, parties };
}

function makeWorkspaceProps(
  overrides: Partial<React.ComponentProps<typeof PeopleBalancesWorkspace>> = {}
): React.ComponentProps<typeof PeopleBalancesWorkspace> {
  const { accounts, categories, parties } = createFixture();
  return {
    accounts,
    categories,
    parties,
    entries: [],
    postings: [],
    debts: [],
    allocations: [],
    commitments: [],
    commitmentSettlements: [],
    smsDrafts: [],
    onInspectEntry: () => {},
    onOpenComposer: () => {},
    onSettleDebt: () => ({ ok: true }),
    onNonCashSettleDebt: () => ({ ok: true }),
    onRecordOpeningDebt: () => ({ ok: true }),
    onWriteOffDebt: () => {},
    onVoidDebtWriteOff: () => ({ ok: true }),
    onVoidDebtOrigin: () => ({ ok: true }),
    onVoidEntry: () => ({ ok: true }),
    onAssignDebtParty: () => ({ ok: true }),
    onCreateParty: (name, options) => ({
      id: 'party-new',
      name,
      partyType: options?.partyType || 'person',
      phone: options?.phone,
      notes: options?.notes,
      isArchived: false,
      createdAt: '2026-11-15T08:00:00.000Z',
    }),
    onUpdateParty: ({ partyId, name, partyType, phone, notes }) => ({
      ok: true,
      party: {
        id: partyId,
        name,
        partyType,
        phone,
        notes,
        isArchived: false,
        createdAt: '2026-11-15T08:00:00.000Z',
      },
    }),
    onArchiveParty: () => ({ ok: true }),
    onUnarchiveParty: () => ({ ok: true }),
    onUpdateDebtMetadata: () => ({ ok: true }),
    onRequestConfirm: () => {},
    ...overrides,
  };
}

describe('Stage 3B.1 — Web People & Balances Foundation', () => {
  const originalWindow = (globalThis as { window?: unknown }).window;
  const originalLocalStorage = (globalThis as { localStorage?: unknown }).localStorage;

  beforeEach(() => {
    (globalThis as { localStorage?: unknown }).localStorage = new MockLocalStorage();
    (globalThis as { window?: unknown }).window = {
      dispatchEvent: () => true,
      addEventListener: () => {},
      removeEventListener: () => {},
    };
  });

  afterEach(() => {
    (globalThis as { window?: unknown }).window = originalWindow;
    (globalThis as { localStorage?: unknown }).localStorage = originalLocalStorage;
  });

  it('1. Summary KPIs and person cards mirror computePeopleBalances cleanly with separated receivables, payables, and unassigned totals', () => {
    const { accounts, categories, parties } = createFixture();
    const lendSara = buildLendMoney({
      entryId: 'je-lend-sara',
      debtId: 'debt-lend-sara',
      partyId: 'party-sara',
      sourceAssetAccountId: 'acc-cbe',
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      amountCents: 120000, // 1,200 ETB owed to me by Sara
      date: '2026-11-01',
      dueDate: '2026-11-05',
      description: 'Camera lens deposit',
    });
    const borrowSara = buildBorrowMoney({
      entryId: 'je-borrow-sara',
      debtId: 'debt-borrow-sara',
      partyId: 'party-sara',
      destAssetAccountId: 'acc-telebirr',
      payableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.payable,
      amountCents: 45000, // 450 ETB I owe Sara (never auto-offset!)
      date: '2026-11-10',
      description: 'Dinner advance',
    });
    const unassignedSplit = buildOpeningDebt({
      entryId: 'je-open-unassigned',
      debtId: 'debt-open-unassigned',
      debtType: 'receivable',
      principalCents: 30000, // 300 ETB unassigned receivable
      occurrenceDate: '2026-11-12',
      description: 'Shared cab unassigned',
    });
    const legacyUsdEntry: JournalEntry = {
      id: 'je-usd-1',
      entryType: 'debt_issuance',
      description: 'Legacy USD receivable',
      occurrenceDate: '2026-01-05',
      isVoided: false,
      createdAt: '2026-01-05T08:00:00.000Z',
    };
    const legacyUsdPostings: Posting[] = [
      {
        id: 'p-usd-1',
        entryId: 'je-usd-1',
        accountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
        amountCents: 5000,
        direction: 'debit',
        accountMovementDate: '2026-01-05',
      },
      {
        id: 'p-usd-2',
        entryId: 'je-usd-1',
        accountId: 'acc-usd',
        amountCents: 5000,
        direction: 'credit',
        accountMovementDate: '2026-01-05',
      },
    ];
    const legacyUsdDebt: Debt = {
      id: 'debt-usd-1',
      debtType: 'receivable',
      partyId: 'party-dawit',
      principalCents: 5000,
      outstandingCents: 5000,
      currencyCode: 'USD',
      originEntryId: 'je-usd-1',
      sourceType: 'manual_debt',
      description: 'USD gear loan',
      status: 'active',
      createdAt: '2026-01-05T08:00:00.000Z',
    };

    const entries = [lendSara.entry, borrowSara.entry, unassignedSplit.entry, legacyUsdEntry];
    const postings = [
      ...lendSara.postings,
      ...borrowSara.postings,
      ...unassignedSplit.postings,
      ...legacyUsdPostings,
    ];
    const debts = [lendSara.debt, borrowSara.debt, unassignedSplit.debt, legacyUsdDebt];

    const summary = computePeopleBalances({
      parties,
      debts,
      entries,
      postings,
      allocations: [],
      accounts,
      asOfDateIso: '2026-11-20',
    });

    // Total Owed to Me = 1,200 + 300 = 1,500 ETB (USD excluded), Total I Owe = 450 ETB
    assert.equal(summary.grossReceivablesCents, 150000);
    assert.equal(summary.grossPayablesCents, 45000);
    assert.equal(summary.netPositionCents, 105000);
    assert.equal(summary.unassignedReceivableCount, 1);
    assert.equal(summary.unassignedReceivableCents, 30000);
    assert.equal(summary.excludedHistoricalOrNonEtbCount, 1);

    const html = renderToStaticMarkup(
      React.createElement(
        PeopleBalancesWorkspace,
        makeWorkspaceProps({
          accounts,
          categories,
          parties,
          entries,
          postings,
          debts,
        })
      )
    );

    assert.ok(html.includes('People &amp; Balances'));
    assert.ok(html.includes('Total Owed to Me'));
    assert.ok(html.includes('1,500.00 ETB'));
    assert.ok(html.includes('Total I Owe'));
    assert.ok(html.includes('450.00 ETB'));
    assert.ok(html.includes('Net Position'));
    assert.ok(html.includes('Display only'));
    assert.ok(html.includes('Separate debts are never auto-offset'));
    assert.ok(html.includes('Unassigned / To Identify (1)'));
    assert.ok(html.includes('Shared cab unassigned'));
    assert.ok(html.includes('Assign person'));
    assert.ok(html.includes('They Owe Me · Receivables'));
    assert.ok(html.includes('I Owe Them · Payables'));
    assert.ok(html.includes('Legacy (USD) · Read-only'));
    assert.ok(html.includes('Historical &amp; Non-ETB'));
    assert.ok(html.includes('Archived People'));
  });

  it('2. Unassigned receivables retain exact balance and ledger origin when assigned to a person (both domain and canonical storage)', () => {
    const { accounts, parties } = createFixture();
    const unassigned = buildOpeningDebt({
      entryId: 'je-unassigned-1',
      debtId: 'debt-unassigned-1',
      debtType: 'receivable',
      principalCents: 25000,
      occurrenceDate: '2026-11-10',
      description: 'Group lunch split',
      sourceType: 'sms_split',
    });

    const assigned = assignDebtParty({
      debt: unassigned.debt,
      partyId: 'party-sara',
      parties,
    });
    assert.equal(assigned.partyId, 'party-sara');
    assert.equal(assigned.principalCents, 25000);
    assert.equal(assigned.outstandingCents, 25000);
    assert.equal(assigned.originEntryId, 'je-unassigned-1');
    assert.equal(assigned.sourceType, 'sms_split');

    // Verify canonical storage helper preserves balances & blocks archived party assignment
    globalThis.localStorage.setItem(
      'daywell_canonical_database_v3',
      JSON.stringify({
        schemaVersion: 5,
        accounts,
        parties,
        entries: [unassigned.entry],
        postings: unassigned.postings,
        debts: [unassigned.debt],
        allocations: [],
      })
    );

    const archivedErr = assignDebtPartyFromCanonicalStorage('debt-unassigned-1', 'party-archived');
    assert.equal(archivedErr.ok, false);

    const okRes = assignDebtPartyFromCanonicalStorage('debt-unassigned-1', 'party-sara');
    assert.equal(okRes.ok, true);
    const updatedDb = JSON.parse(
      globalThis.localStorage.getItem('daywell_canonical_database_v3') || '{}'
    );
    assert.equal(updatedDb.debts[0].partyId, 'party-sara');
    assert.equal(updatedDb.debts[0].outstandingCents, 25000);
    assert.equal(updatedDb.debts[0].originEntryId, 'je-unassigned-1');
  });

  it('3. Opening balance debt, non-cash settlement, cash settlement, and debt metadata editing preserve balanced ledger integrity', () => {
    const { accounts, parties } = createFixture();
    const opening = buildOpeningDebt({
      entryId: 'je-open-payable',
      debtId: 'debt-open-payable',
      debtType: 'payable',
      partyId: 'party-dawit',
      principalCents: 80000,
      occurrenceDate: '2026-11-01',
      dueDate: '2026-12-01',
      description: 'Prior hardware balance',
      notes: 'Agreed installment plan',
      currencyCode: 'ETB',
    });
    assert.equal(opening.entry.entryType, 'debt_issuance');
    assert.equal(opening.debt.sourceType, 'opening_balance');
    assert.equal(opening.debt.outstandingCents, 80000);

    const edited = applyDebtMetadataEdit({
      debt: opening.debt,
      description: 'Prior studio hardware balance',
      clearDueDate: true,
      notes: 'Settling half in kind',
    });
    assert.equal(edited.description, 'Prior studio hardware balance');
    assert.equal(edited.dueDate, undefined);
    assert.equal(edited.notes, 'Settling half in kind');
    assert.equal(edited.principalCents, 80000);
    assert.equal(edited.outstandingCents, 80000);

    const nonCash = buildNonCashDebtSettlement({
      settlementEntryId: 'je-noncash-1',
      debt: edited,
      allocatedPrincipalCents: 30000,
      settlementDate: '2026-11-12',
      description: 'Offset freelance edit',
      currencyCode: 'ETB',
    });
    assert.equal(nonCash.updatedDebt.outstandingCents, 50000);
    assert.equal(nonCash.updatedDebt.status, 'active');
    assert.equal(nonCash.entry.entryType, 'settlement');
    assert.equal(
      nonCash.postings.every((p) => p.accountId !== 'acc-cbe' && p.accountId !== 'acc-telebirr'),
      true
    );

    const cashFinal = buildDebtSettlement({
      settlementEntryId: 'je-cash-1',
      debt: nonCash.updatedDebt,
      settlementAccountId: 'acc-cbe',
      debtAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.payable,
      feeAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      feeCategoryId: 'cat-fees',
      allocatedPrincipalCents: 50000,
      interestCents: 0,
      feeCents: 1500, // 15 ETB bank transfer fee (user's own expense)
      settlementDate: '2026-11-14',
      description: 'Final CBE transfer',
    });
    assert.equal(cashFinal.updatedDebt.outstandingCents, 0);
    assert.equal(cashFinal.updatedDebt.status, 'settled');

    const entries = [opening.entry, nonCash.entry, cashFinal.entry];
    const postings = [...opening.postings, ...nonCash.postings, ...cashFinal.postings];
    const debts = [cashFinal.updatedDebt];
    const allocations: SettlementAllocation[] = [nonCash.allocation, cashFinal.allocation];

    const integrity = verifyFinanceV7Integrity({
      accounts,
      entries,
      postings,
      debts,
      commitments: [],
      allocations,
    });
    assert.equal(integrity.isHealthy, true);
    assert.equal(integrity.unbalancedEntriesCount, 0);

    // Once settled, Dawit has zero open ETB balance so archiving is allowed while history stays intact
    const peopleSummary = computePeopleBalances({
      parties,
      debts,
      entries,
      postings,
      allocations,
      accounts,
    });
    const dawit = peopleSummary.people.find((p) => p.party.id === 'party-dawit')!;
    assert.equal(dawit.grossReceivablesCents, 0);
    assert.equal(dawit.grossPayablesCents, 0);
    assert.equal(dawit.settledOrClosedCount, 1);
  });

  it('4. Modals render cleanly for Person create/edit (with duplicate warning), Add Balance, Cash Settlement, Non-Cash Settlement, and Edit Debt Info', () => {
    const { accounts, categories, parties } = createFixture();
    const lend = buildLendMoney({
      entryId: 'je-modal-lend',
      debtId: 'debt-modal-lend',
      partyId: 'party-sara',
      sourceAssetAccountId: 'acc-cbe',
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      amountCents: 50000,
      date: '2026-11-10',
      description: 'Loan for gear',
    });

    const personCreateHtml = renderToStaticMarkup(
      React.createElement(PersonFormModal, {
        isOpen: true,
        editingParty: parties[0],
        parties: [
          ...parties,
          {
            id: 'party-sara-dup',
            name: 'Sara Tadesse',
            isArchived: true,
            createdAt: '2026-11-01T00:00:00Z',
          },
        ],
        onClose: () => {},
        onUpdateParty: () => ({ ok: true }),
      })
    );
    assert.ok(personCreateHtml.includes('Edit Person'));
    assert.ok(personCreateHtml.includes('already exists'));
    assert.ok(personCreateHtml.includes('Save Changes'));

    const addBalanceHtml = renderToStaticMarkup(
      React.createElement(AddBalanceModal, {
        isOpen: true,
        defaultPartyId: 'party-sara',
        parties,
        onClose: () => {},
        onOpenComposer: () => {},
        onRecordOpeningDebt: () => ({ ok: true }),
      })
    );
    assert.ok(addBalanceHtml.includes('Money moved now'));
    assert.ok(addBalanceHtml.includes('Existing balance from before'));
    assert.ok(addBalanceHtml.includes('Lend Money'));
    assert.ok(addBalanceHtml.includes('Borrow Money'));
    assert.ok(addBalanceHtml.includes('Split Expense'));

    const cashHtml = renderToStaticMarkup(
      React.createElement(CashSettlementModal, {
        debt: lend.debt,
        partyName: 'Sara Tadesse',
        accounts,
        categories,
        onClose: () => {},
        onSettleDebt: () => ({ ok: true }),
      })
    );
    assert.ok(cashHtml.includes('Cash Settlement · Sara Tadesse'));
    assert.ok(cashHtml.includes('Deposit To Account'));
    assert.ok(cashHtml.includes('CBE Main'));
    assert.ok(cashHtml.includes('Post Settlement'));

    const nonCashHtml = renderToStaticMarkup(
      React.createElement(NonCashSettlementModal, {
        debt: lend.debt,
        partyName: 'Sara Tadesse',
        onClose: () => {},
        onNonCashSettleDebt: () => ({ ok: true }),
      })
    );
    assert.ok(nonCashHtml.includes('Non-Cash Settlement · Sara Tadesse'));
    assert.ok(nonCashHtml.includes('Opening Balance Equity'));
    assert.ok(nonCashHtml.includes('Post Non-Cash Settlement'));

    const editDebtHtml = renderToStaticMarkup(
      React.createElement(EditDebtInfoModal, {
        debt: lend.debt,
        onClose: () => {},
        onUpdateDebtMetadata: () => ({ ok: true }),
      })
    );
    assert.ok(editDebtHtml.includes('Edit Debt Information'));
    assert.ok(editDebtHtml.includes('Save Info'));
  });

  it('5. FinanceMoreTab exposes People & Balances quick-access summary card and opens unified transaction detail with onOpenPeopleBalances omitted', () => {
    const { accounts, categories, parties } = createFixture();
    const lend = buildLendMoney({
      entryId: 'je-pb-detail',
      debtId: 'debt-pb-detail',
      partyId: 'party-sara',
      sourceAssetAccountId: 'acc-cbe',
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      amountCents: 60000,
      date: '2026-11-11',
      description: 'Projector deposit',
    });
    const integrityReport = verifyFinanceV7Integrity({
      accounts,
      entries: [lend.entry],
      postings: lend.postings,
      debts: [lend.debt],
      commitments: [],
      allocations: [],
    });

    const moreHtml = renderToStaticMarkup(
      React.createElement(FinanceMoreTab, {
        focusSection: 'planning',
        accounts,
        categories,
        parties,
        entries: [lend.entry],
        postings: lend.postings,
        debts: [lend.debt],
        allocations: [],
        commitments: [],
        commitmentSettlements: [],
        savingsGoals: [],
        budgets: [],
        recurringRules: [],
        simpleTransactions: [],
        availableLiquidCashCents: 3900000,
        integrityReport,
        reconciliationSummaries: [],
        onAddCommitment: () => ({ ok: true }),
        onRecordCommitmentSettlement: () => ({ ok: true }),
        onVoidCommitmentSettlement: () => ({ ok: true }),
        onMarkLegacyUnpaid: () => {},
        onOpenComposer: () => {},
        onSettleDebt: () => ({ ok: true }),
        onWriteOffDebt: () => {},
        onVoidDebtWriteOff: () => ({ ok: true }),
        onVoidDebtOrigin: () => ({ ok: true }),
        onAddSavingsGoal: () => ({ ok: true }),
        onFundSavingsGoal: () => ({ ok: true }),
        onReleaseAndArchiveGoal: () => ({ ok: true }),
        onUpsertBudget: () => {},
        onAddRecurringRule: () => ({ ok: true }),
        onToggleRecurringActive: () => {},
        onToggleRecurringAutoPost: () => {},
        onSkipNextRecurring: () => {},
        onProcessDueRules: () => 0,
        onSaveCategory: () => ({ ok: true }),
        onToggleArchiveCategory: () => {},
        onDeleteCategory: () => ({ ok: true }),
        onOpenSmsDrafts: () => {},
        onNavigateTab: () => {},
        onReopenSetup: () => {},
        onRequestConfirm: () => {},
      })
    );
    assert.ok(moreHtml.includes('People &amp; Balances'));
    assert.ok(moreHtml.includes('Owed to me:'));
    assert.ok(moreHtml.includes('600.00 ETB'));
    assert.ok(moreHtml.includes('People &amp; Balances Open'));

    const planWithDetailHtml = renderToStaticMarkup(
      React.createElement(FinancePlanTab, {
        accounts,
        categories,
        parties,
        entries: [lend.entry],
        postings: lend.postings,
        debts: [lend.debt],
        allocations: [],
        commitments: [],
        commitmentSettlements: [],
        savingsGoals: [],
        budgets: [],
        recurringRules: [],
        simpleTransactions: [],
        initialInspectEntryId: 'je-pb-detail',
        availableLiquidCashCents: 3900000,
        onAddCommitment: () => ({ ok: true }),
        onRecordCommitmentSettlement: () => ({ ok: true }),
        onVoidCommitmentSettlement: () => ({ ok: true }),
        onMarkLegacyUnpaid: () => {},
        onOpenComposer: () => {},
        onSettleDebt: () => ({ ok: true }),
        onWriteOffDebt: () => {},
        onVoidDebtWriteOff: () => ({ ok: true }),
        onVoidDebtOrigin: () => ({ ok: true }),
        onAddSavingsGoal: () => ({ ok: true }),
        onFundSavingsGoal: () => ({ ok: true }),
        onReleaseAndArchiveGoal: () => ({ ok: true }),
        onUpsertBudget: () => {},
        onAddRecurringRule: () => ({ ok: true }),
        onToggleRecurringActive: () => {},
        onToggleRecurringAutoPost: () => {},
        onSkipNextRecurring: () => {},
        onProcessDueRules: () => 0,
        onRequestConfirm: () => {},
      })
    );
    assert.ok(planWithDetailHtml.includes('role="dialog"'));
    assert.ok(planWithDetailHtml.includes('Projector deposit'));
    assert.ok(!planWithDetailHtml.includes('Open in People &amp; Balances'));
  });

  it('6. Static inspection confirms zero hardcoded hexes, zero forbidden Stage 3 strings, and no permanent party deletion UI/actions', () => {
    const files = [
      'src/components/finance/PeopleBalancesWorkspace.tsx',
      'src/components/finance/PeopleBalancesModals.tsx',
      'src/components/finance/FinancePlanTab.tsx',
      'src/components/finance/FinanceMoreTab.tsx',
      'src/components/DaywellFinanceModule.tsx',
    ];
    const forbiddenStage3Strings = [
      'Currency Review',
      'first-release',
      'First-Release',
      'All Currency Statuses',
      'All Currencies',
      'Non-ETB Accounts Excluded',
      'ETB Currency Isolation Summary',
    ];
    for (const rel of files) {
      const src = fs.readFileSync(path.join(REPO_ROOT, rel), 'utf8');
      assert.equal(
        /#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})\b/.test(src),
        false,
        `${rel} must contain zero hardcoded hex literals`
      );
      for (const forbidden of forbiddenStage3Strings) {
        assert.equal(
          src.includes(forbidden),
          false,
          `${rel} must not contain removed marker "${forbidden}"`
        );
      }
    }

    const pbWorkspaceSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'src/components/finance/PeopleBalancesWorkspace.tsx'),
      'utf8'
    );
    assert.equal(/Delete Person|onDeleteParty|deleteParty/i.test(pbWorkspaceSrc), false);
    assert.ok(pbWorkspaceSrc.includes('computePeopleBalances'));
    assert.ok(pbWorkspaceSrc.includes('People are never permanently deleted'));
  });
});
