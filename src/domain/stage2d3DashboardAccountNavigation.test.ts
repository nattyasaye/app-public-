import { afterEach, beforeEach, describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import {
  Account,
  buildDirectExpense,
  buildLendMoney,
  Debt,
  JournalEntry,
  Party,
  Posting,
  TransactionCategory,
} from './doubleEntryFinance';
import { buildApprovedSmsLedgerEntry, FinanceSmsDraft } from './financeSms';
import { SYSTEM_CONTROL_ACCOUNT_IDS } from './sharedFoundation';
import { AccountReconciliationSummary } from './financeReconciliation';
import { DashboardRecentFinanceActivityList } from '../components/finance/DashboardRecentFinanceActivityList';
import { FinanceAccountsTab } from '../components/finance/FinanceAccountsTab';
import { FinanceTransactionDetailModal } from '../components/finance/FinanceTransactionDetailModal';
import {
  assignDebtPartyFromCanonicalStorage,
  createPartyFromCanonicalStorage,
  refundExpenseFromCanonicalStorage,
  settleDebtFromCanonicalStorage,
  unvoidJournalEntryFromCanonicalStorage,
  updateDebtMetadataFromCanonicalStorage,
  voidJournalEntryFromCanonicalStorage,
} from '../services/financeWebActions';
import { SharedStateBridge } from '../services/sharedStateBridge';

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

function makeSmsDraft(overrides: Partial<FinanceSmsDraft> = {}): FinanceSmsDraft {
  const now = '2026-11-12T09:00:00.000Z';
  return {
    id: 'sms-1',
    provider: 'telebirr',
    fingerprint: 'fp-2d3-1',
    transactionReference: 'TB-2D3-185',
    suggestedType: 'expense',
    direction: 'outgoing',
    principalCents: 18500,
    serviceFeeCents: 0,
    vatCents: 0,
    otherChargesCents: 0,
    totalAmountCents: 18500,
    hasAmountMismatch: false,
    currencyCode: 'ETB',
    counterpartyName: 'Tomoca Coffee',
    transactionDateIso: '2026-11-12',
    receivedAtUtc: now,
    confidence: 'high',
    status: 'needs_review',
    isNonLedgerNotice: false,
    suggestedAccountId: 'acc-telebirr',
    suggestedCategoryId: 'cat-food',
    rawSmsText: 'Paid ETB 185.00 to Coffee Shop',
    createdAt: now,
    updatedAt: now,
    ...overrides,
  };
}

function createFixture() {
  const now = '2026-11-10T08:00:00.000Z';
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
      openingBalanceCents: 2500000,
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
      openingBalanceCents: 800000,
      openingBalanceDate: '2026-11-01',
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
      partyType: 'person',
      phone: '+251911223344',
      isArchived: false,
      createdAt: now,
    },
  ];

  const expense = buildDirectExpense({
    id: 'je-exp-1',
    assetAccountId: 'acc-cbe',
    expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
    categoryId: 'cat-food',
    amountCents: 18500,
    occurrenceDate: '2026-11-12',
    movementDate: '2026-11-12',
    description: 'Dashboard Coffee Shop',
  });

  const voidedExpense = buildDirectExpense({
    id: 'je-exp-voided',
    assetAccountId: 'acc-cbe',
    expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
    categoryId: 'cat-food',
    amountCents: 9900,
    occurrenceDate: '2026-11-11',
    movementDate: '2026-11-11',
    description: 'Voided Taxi Ride',
  });
  voidedExpense.entry = {
    ...voidedExpense.entry,
    isVoided: true,
    voidReason: 'Duplicate capture',
  };

  const lend = buildLendMoney({
    entryId: 'je-lend-1',
    debtId: 'debt-lend-1',
    partyId: 'party-sara',
    sourceAssetAccountId: 'acc-telebirr',
    receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
    amountCents: 50000,
    date: '2026-11-10',
    description: 'Bus fare advance to Sara',
  });

  const smsDraft = makeSmsDraft();

  const smsSplit = buildApprovedSmsLedgerEntry({
    draft: smsDraft,
    entryId: 'je-sms-2d3',
    finalType: 'expense',
    accountId: 'acc-telebirr',
    occurrenceDate: '2026-11-12',
    description: 'Telebirr split coffee',
    accounts,
    categories,
    parties,
    principalCentsOverride: 18500,
    feeCentsOverride: 0,
    splitAllocations: [
      {
        id: 'sp-1',
        type: 'personal_expense',
        amountCents: 10000,
        categoryId: 'cat-food',
        description: 'My Telebirr coffee',
      },
      {
        id: 'sp-2',
        type: 'receivable',
        amountCents: 8500,
        description: 'Sara Telebirr coffee',
      },
    ],
  });

  const entries: JournalEntry[] = [
    expense.entry,
    voidedExpense.entry,
    lend.entry,
    ...smsSplit.entries,
  ];
  const postings: Posting[] = [
    ...expense.postings,
    ...voidedExpense.postings,
    ...lend.postings,
    ...smsSplit.postings,
  ];
  const debts: Debt[] = [lend.debt, ...smsSplit.debts];
  const reconciliationSummaries: AccountReconciliationSummary[] = [];

  return {
    accounts,
    categories,
    parties,
    entries,
    postings,
    debts,
    smsDrafts: [smsSplit.updatedDraft],
    reconciliationSummaries,
  };
}

describe('Stage 2D.3 — Web Today Dashboard & Account Detail Transaction Navigation', () => {
  const originalWindow = (globalThis as { window?: unknown }).window;
  const originalLocalStorage = (globalThis as { localStorage?: unknown }).localStorage;

  beforeEach(() => {
    const storage = new MockLocalStorage();
    const fakeWindow = {
      dispatchEvent: () => true,
      addEventListener: () => {},
      removeEventListener: () => {},
    };
    (globalThis as { localStorage?: unknown }).localStorage = storage;
    (globalThis as { window?: unknown }).window = fakeWindow;
  });

  afterEach(() => {
    (globalThis as { window?: unknown }).window = originalWindow;
    (globalThis as { localStorage?: unknown }).localStorage = originalLocalStorage;
  });

  it('1. DashboardRecentFinanceActivityList renders accessible button rows preserving entry IDs and voided display', () => {
    const fixture = createFixture();
    const html = renderToStaticMarkup(
      React.createElement(DashboardRecentFinanceActivityList, {
        items: [
          { entry: fixture.entries[0], formattedAmount: '185.00 ETB' },
          { entry: fixture.entries[1], formattedAmount: '99.00 ETB' },
        ],
        onSelectEntry: () => {},
      })
    );

    assert.ok(html.includes('Recent activity'));
    assert.ok(html.includes('type="button"'));
    assert.ok(html.includes('min-h-[44px]'));
    assert.ok(html.includes('Inspect transaction Dashboard Coffee Shop'));
    assert.ok(html.includes('Inspect transaction Voided Taxi Ride'));
    assert.ok(html.includes('Voided'));
    assert.ok(html.includes('185.00 ETB'));
    assert.ok(html.includes('99.00 ETB'));
  });

  it('2. Reusable FinanceTransactionDetailModal resolves dashboard entries including voided and missing entry fallback', () => {
    const fixture = createFixture();

    const activeHtml = renderToStaticMarkup(
      React.createElement(FinanceTransactionDetailModal, {
        isOpen: true,
        entryId: 'je-exp-1',
        onClose: () => {},
        accounts: fixture.accounts,
        entries: fixture.entries,
        postings: fixture.postings,
        categories: fixture.categories,
        parties: fixture.parties,
        debts: fixture.debts,
        allocations: [],
        commitments: [],
        commitmentSettlements: [],
        smsDrafts: fixture.smsDrafts,
        simpleTransactions: [],
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
        onRequestConfirm: () => {},
      })
    );

    assert.ok(activeHtml.includes('Dashboard Coffee Shop'));
    assert.ok(activeHtml.includes('-185.00 ETB'));
    assert.ok(activeHtml.includes('Transaction information'));
    assert.ok(activeHtml.includes('Accounting details'));

    const voidedHtml = renderToStaticMarkup(
      React.createElement(FinanceTransactionDetailModal, {
        isOpen: true,
        entryId: 'je-exp-voided',
        onClose: () => {},
        accounts: fixture.accounts,
        entries: fixture.entries,
        postings: fixture.postings,
        categories: fixture.categories,
        parties: fixture.parties,
        debts: fixture.debts,
        allocations: [],
        commitments: [],
        commitmentSettlements: [],
        smsDrafts: fixture.smsDrafts,
        simpleTransactions: [],
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
        onRequestConfirm: () => {},
      })
    );

    assert.ok(voidedHtml.includes('Voided Taxi Ride'));
    assert.ok(voidedHtml.includes('Restore Entry'));

    const missingHtml = renderToStaticMarkup(
      React.createElement(FinanceTransactionDetailModal, {
        isOpen: true,
        entryId: 'missing-dashboard-entry',
        onClose: () => {},
        accounts: fixture.accounts,
        entries: fixture.entries,
        postings: fixture.postings,
        categories: fixture.categories,
        parties: fixture.parties,
        debts: fixture.debts,
        allocations: [],
        commitments: [],
        commitmentSettlements: [],
        smsDrafts: fixture.smsDrafts,
        simpleTransactions: [],
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
        onRequestConfirm: () => {},
      })
    );

    assert.ok(missingHtml.includes('This transaction is no longer available.'));
  });

  it('3. FinanceAccountsTab Account Detail renders interactive recent transactions and opens reusable FinanceTransactionDetailModal on top', () => {
    const fixture = createFixture();

    const html = renderToStaticMarkup(
      React.createElement(FinanceAccountsTab, {
        accounts: fixture.accounts,
        categories: fixture.categories,
        entries: fixture.entries,
        postings: fixture.postings,
        simpleTransactions: [],
        reconciliationSummaries: fixture.reconciliationSummaries,
        parties: fixture.parties,
        debts: fixture.debts,
        allocations: [],
        commitments: [],
        commitmentSettlements: [],
        smsDrafts: fixture.smsDrafts,
        initialSelectedAccountId: 'acc-telebirr',
        initialInspectEntryId: 'je-sms-2d3-p2',
        onSaveAccount: () => ({ ok: true }),
        onToggleArchiveAccount: () => ({ ok: true }),
        onDeleteAccount: () => ({ ok: true }),
        onOpenComposer: () => {},
        onOpenSmsDrafts: () => {},
        onNavigateTab: () => {},
        onOpenPeopleBalances: () => {},
        onRequestConfirm: () => {},
      })
    );

    // Account Detail modal shows Telebirr Wallet + Recent Activity buttons (and excludes voided rows from Account Detail).
    assert.ok(html.includes('Telebirr Wallet'));
    assert.ok(html.includes('Recent Activity'));
    assert.ok(html.includes('Inspect transaction Bus fare advance to Sara'));
    assert.ok(html.includes('Inspect transaction My Telebirr coffee'));
    assert.ok(html.includes('Inspect transaction Sara Telebirr coffee'));
    assert.ok(!html.includes('Voided Taxi Ride'));

    // Detail modal renders all 5 Stage 2C sections + contextual navigation buttons.
    assert.ok(html.includes('Transaction information'));
    assert.ok(html.includes('Original payment &amp; split context'));
    assert.ok(html.includes('Open in People &amp; Balances'));
    assert.ok(html.includes('SMS Drafts'));
    assert.ok(html.includes('Accounting details'));
  });

  it('4. financeWebActions canonical storage mutations round-trip void, restore, refund, party creation/assignment, and debt settlement', () => {
    const fixture = createFixture();
    const state = SharedStateBridge.loadCanonicalState();
    SharedStateBridge.saveCanonicalState({
      ...state,
      isFinanceSetupCompleted: true,
      accounts: fixture.accounts.map((a) => ({
        ...a,
        openingBalanceCents: a.openingBalanceCents ?? 0,
      })),
      categories: fixture.categories.map((c) => ({
        ...c,
        isDefault: c.isDefault ?? false,
        isArchived: c.isArchived ?? false,
      })),
      parties: fixture.parties,
      journalEntries: fixture.entries,
      postings: fixture.postings,
      debts: fixture.debts,
      settlementAllocations: [],
      commitments: [],
      commitmentSettlements: [],
      savingsGoals: [],
      budgets: [],
      recurringRules: [],
      transactions: [],
    });

    const voidRes = voidJournalEntryFromCanonicalStorage('je-exp-1', 'Test void');
    assert.equal(voidRes.ok, true);
    assert.equal(
      SharedStateBridge.loadCanonicalState().journalEntries?.find((e) => e.id === 'je-exp-1')?.isVoided,
      true
    );

    const restoreRes = unvoidJournalEntryFromCanonicalStorage('je-exp-1');
    assert.equal(restoreRes.ok, true);
    assert.equal(
      SharedStateBridge.loadCanonicalState().journalEntries?.find((e) => e.id === 'je-exp-1')?.isVoided,
      false
    );

    const refundRes = refundExpenseFromCanonicalStorage({
      originalEntryId: 'je-exp-1',
      refundAccountId: 'acc-cbe',
      refundCents: 5000,
      refundDateIso: '2026-11-12',
    });
    assert.equal(refundRes.ok, true);
    assert.ok(
      SharedStateBridge.loadCanonicalState().journalEntries!.length > fixture.entries.length
    );

    const newParty = createPartyFromCanonicalStorage('Abebe Kebede');
    assert.equal(newParty.name, 'Abebe Kebede');
    const receivableDebt = fixture.debts.find((d) => d.originEntryId === 'je-sms-2d3-p2')!;
    const assignRes = assignDebtPartyFromCanonicalStorage(receivableDebt.id, newParty.id);
    assert.equal(assignRes.ok, true);
    assert.equal(
      SharedStateBridge.loadCanonicalState().debts?.find((d) => d.id === receivableDebt.id)?.partyId,
      newParty.id
    );

    const metaRes = updateDebtMetadataFromCanonicalStorage({
      debtId: 'debt-lend-1',
      description: 'Updated advance description',
      dueDate: '2026-12-01',
    });
    assert.equal(metaRes.ok, true);

    const settleRes = settleDebtFromCanonicalStorage({
      debtId: 'debt-lend-1',
      accountId: 'acc-telebirr',
      principalCents: 20000,
      interestCents: 0,
      feeCents: 0,
      dateIso: '2026-11-12',
    });
    assert.equal(settleRes.ok, true);
    assert.equal(
      SharedStateBridge.loadCanonicalState().debts?.find((d) => d.id === 'debt-lend-1')?.outstandingCents,
      30000
    );
  });

  it('5. Source-level guards confirm zero duplicate detail implementations, stale state cleanup, and full Account Detail cleanup on navigation', () => {
    const appSrc = fs.readFileSync(path.join(REPO_ROOT, 'src/App.tsx'), 'utf8');
    const accountsSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'src/components/finance/FinanceAccountsTab.tsx'),
      'utf8'
    );
    const financeModuleSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'src/components/DaywellFinanceModule.tsx'),
      'utf8'
    );

    assert.ok(appSrc.includes('DashboardRecentFinanceActivityList'));
    assert.ok(appSrc.includes('<FinanceTransactionDetailModal'));
    assert.ok(appSrc.includes("if (activeScreen !== 'today')"));
    assert.ok(accountsSrc.includes('<FinanceTransactionDetailModal'));
    assert.ok(accountsSrc.includes('setInspectEntryId(null);\n            setSelectedAccountId(null);'));
    assert.ok(financeModuleSrc.includes('requestedTab?.openSmsDraftsNonce'));
    assert.ok(financeModuleSrc.includes('requestedTab.peopleFocus'));
  });
});
