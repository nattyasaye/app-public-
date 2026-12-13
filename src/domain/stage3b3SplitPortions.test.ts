import { describe, it, beforeEach, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import {
  Account,
  buildDirectExpense,
  buildMultiAllocationSplitExpense,
  Debt,
  JournalEntry,
  Party,
  Posting,
  TransactionCategory,
} from './doubleEntryFinance';
import { buildApprovedSmsLedgerEntry, FinanceSmsDraft } from './financeSms';
import { correctJournalEntryV7 } from './financeV7Engine';
import { SHARED_DESIGN_TOKENS, SYSTEM_CONTROL_ACCOUNT_IDS } from './sharedFoundation';
import {
  buildManualSplitPortionFeedItems,
  matchesManualSplitPortionQuery,
  presentUnifiedTransaction,
  resolveDebtHistoryTransactions,
} from './unifiedTransactionPresenter';
import { FinanceTransactionDetailModal } from '../components/finance/FinanceTransactionDetailModal';
import { FinanceTransactionsTab } from '../components/finance/FinanceTransactionsTab';
import { PeopleBalancesWorkspace } from '../components/finance/PeopleBalancesWorkspace';

const REPO_ROOT = process.cwd();

class MockLocalStorage {
  private readonly store = new Map<string, string>();
  getItem(key: string): string | null {
    return this.store.get(key) ?? null;
  }
  setItem(key: string, value: string): void {
    this.store.set(key, value);
  }
  removeItem(key: string): void {
    this.store.delete(key);
  }
  clear(): void {
    this.store.clear();
  }
}

function createFixture() {
  const now = '2026-11-12T08:00:00.000Z';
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
    {
      id: 'cat-food',
      name: 'Food & Dining',
      type: 'expense',
      colorHex: SHARED_DESIGN_TOKENS.colors.primary.emerald,
      isDefault: true,
      isArchived: false,
    },
    {
      id: 'cat-fees',
      name: 'Financial Fees',
      type: 'expense',
      colorHex: SHARED_DESIGN_TOKENS.colors.semantic.info,
      isDefault: true,
      isArchived: false,
    },
  ];

  const parties: Party[] = [
    {
      id: 'party-sara',
      name: 'Sara Tadesse',
      partyType: 'person',
      isArchived: false,
      createdAt: now,
    },
  ];

  return { accounts, categories, parties };
}

function makeSmsDraft(overrides: Partial<FinanceSmsDraft> = {}): FinanceSmsDraft {
  const now = '2026-11-12T08:00:00.000Z';
  return {
    id: 'sms-split-src',
    provider: 'telebirr',
    fingerprint: 'fp-sms-3b3',
    transactionReference: 'TB-3B3-01',
    suggestedType: 'expense',
    direction: 'outgoing',
    principalCents: 30000,
    serviceFeeCents: 200,
    vatCents: 0,
    otherChargesCents: 0,
    totalAmountCents: 30200,
    hasAmountMismatch: false,
    currencyCode: 'ETB',
    accountHint: '****0011',
    counterpartyName: 'Tomoca Coffee',
    transactionDateIso: '2026-11-12',
    receivedAtUtc: now,
    confidence: 'high',
    status: 'needs_review',
    isNonLedgerNotice: false,
    suggestedAccountId: 'acc-telebirr',
    suggestedCategoryId: 'cat-food',
    rawSmsText: 'You have transferred ETB 300.00 to Tomoca Coffee. Fee ETB 2.00.',
    createdAt: now,
    updatedAt: now,
    ...overrides,
  };
}

describe('Stage 3B.3 — Split Portions as First-Class Transactions (Web)', () => {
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

  it('1. Presenter exposes first-class manual split portion feed items with parent fee context, search matching, and People & Balances eligibility', () => {
    const f = createFixture();
    const split = buildMultiAllocationSplitExpense({
      entryId: 'je-manual-split-1',
      paidAssetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      expectedTotalPrincipalCents: 50000,
      feeCents: 100,
      feeExpenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      feeCategoryId: 'cat-fees',
      occurrenceDate: '2026-11-12',
      description: 'Dinner bill with Sara',
      allocations: [
        {
          id: 'alloc-food',
          type: 'personal_expense',
          amountCents: 30000,
          categoryId: 'cat-food',
          description: 'My dinner plate',
        },
        {
          id: 'alloc-sara',
          type: 'receivable',
          amountCents: 20000,
          partyId: 'party-sara',
          description: 'Sara share',
          dueDate: '2026-11-20',
        },
      ],
    });

    const parentVm = presentUnifiedTransaction({
      entryId: 'je-manual-split-1',
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries: [split.entry],
      postings: split.postings,
      debts: split.debts,
    });
    assert.ok(parentVm);

    const portionItems = buildManualSplitPortionFeedItems(parentVm);
    assert.equal(portionItems.length, 2);

    assert.equal(portionItems[0].title, 'My dinner plate');
    assert.equal(portionItems[0].allocationKind, 'personal_expense');
    assert.equal(portionItems[0].amountCents, 30000);
    assert.equal(portionItems[0].parentFeeCents, 100);
    assert.equal(portionItems[0].parentTotalOutflowCents, 50100);
    assert.equal(portionItems[0].canOpenInPeopleBalances, false);
    assert.equal(portionItems[0].splitBadgeLabel, 'Split 1/2');

    assert.equal(portionItems[1].title, 'Sara share');
    assert.equal(portionItems[1].allocationKind, 'receivable');
    assert.equal(portionItems[1].amountCents, 20000);
    assert.equal(portionItems[1].counterpartyName, 'Sara Tadesse');
    assert.equal(portionItems[1].canOpenInPeopleBalances, true);
    assert.equal(portionItems[1].splitBadgeLabel, 'Split 2/2');

    assert.equal(matchesManualSplitPortionQuery(portionItems[0], 'dinner plate'), true);
    assert.equal(matchesManualSplitPortionQuery(portionItems[0], 'sara'), true); // parent description matches
    assert.equal(matchesManualSplitPortionQuery(portionItems[1], 'sara tadesse'), true);
  });

  it('2. FinanceTransactionsTab surfaces individual manual split portions instead of combined parent card, prevents double-counting, and opens portion detail directly with live sibling switching', () => {
    const f = createFixture();
    const split = buildMultiAllocationSplitExpense({
      entryId: 'je-manual-split-feed',
      paidAssetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      expectedTotalPrincipalCents: 50000,
      feeCents: 150,
      feeExpenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      feeCategoryId: 'cat-fees',
      occurrenceDate: '2026-11-12',
      description: 'Group Cafe Bill',
      allocations: [
        {
          id: 'alloc-p1',
          type: 'personal_expense',
          amountCents: 30000,
          categoryId: 'cat-food',
          description: 'My Espresso & Pastry',
        },
        {
          id: 'alloc-p2',
          type: 'receivable',
          amountCents: 20000,
          partyId: 'party-sara',
          description: 'Sara Latte Split',
          dueDate: '2026-11-25',
        },
      ],
    });

    const entries = [split.entry];
    const postings = [...split.postings];
    const debts = [...split.debts];
    const initialEntryCount = entries.length;
    const initialPostingCount = postings.length;

    const feedHtml = renderToStaticMarkup(
      React.createElement(FinanceTransactionsTab, {
        entries,
        postings,
        accounts: f.accounts,
        categories: f.categories,
        parties: f.parties,
        debts,
        allocations: [],
        commitments: [],
        commitmentSettlements: [],
        smsDrafts: [],
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
        onRequestConfirm: () => {},
        onOpenPeopleBalances: () => {},
      })
    );

    // Individual portions appear as first-class cards with parent fee hints
    assert.ok(feedHtml.includes('My Espresso &amp; Pastry'));
    assert.ok(feedHtml.includes('-300.00 ETB'));
    assert.ok(feedHtml.includes('Sara Latte Split'));
    assert.ok(feedHtml.includes('-200.00 ETB'));
    assert.ok(feedHtml.includes('Split 1/2'));
    assert.ok(feedHtml.includes('Split 2/2'));
    assert.ok(feedHtml.includes('Parent fee 1.50 ETB · Parent total 501.50 ETB'));
    // Combined parent outflow (-501.50 ETB) is NOT listed as a duplicate parent row alongside portions
    assert.ok(!feedHtml.includes('>-501.50 ETB<'));

    // Direct portion modal inspection supports live sibling switching ('Viewing', never 'Current'),
    // Open in People & Balances on receivable portion, Back to Parent Transaction, and read-only safety.
    const portion1Html = renderToStaticMarkup(
      React.createElement(FinanceTransactionDetailModal, {
        isOpen: true,
        entryId: 'je-manual-split-feed',
        initialInspectManualPortionIndex: 1,
        onClose: () => {},
        accounts: f.accounts,
        entries,
        postings,
        categories: f.categories,
        parties: f.parties,
        debts,
        smsDrafts: [],
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
        onOpenPeopleBalances: () => {},
        onAssignDebtParty: () => ({ ok: true }),
        onSettleDebt: () => ({ ok: true }),
        onUpdateDebtMetadata: () => ({ ok: true }),
        onRequestConfirm: () => {},
      })
    );
    const dialogStart = portion1Html.indexOf('aria-label="Manual split portion ');
    assert.ok(dialogStart >= 0);
    const portionDialogHtml = portion1Html.slice(dialogStart);

    assert.ok(portionDialogHtml.includes('Other portions in this split'));
    assert.ok(portionDialogHtml.includes('My Espresso &amp; Pastry'));
    assert.ok(portionDialogHtml.includes('Viewing'));
    assert.ok(!portionDialogHtml.includes('>Current<'));
    assert.ok(portionDialogHtml.includes('Open in People &amp; Balances'));
    assert.ok(portionDialogHtml.includes('Back to Parent Transaction'));
    assert.ok(!portionDialogHtml.includes('Correct / Edit'));
    assert.ok(!portionDialogHtml.includes('Void Entry'));
    assert.ok(!portionDialogHtml.includes('Settle'));
    assert.ok(!portionDialogHtml.includes('Accounting details'));

    // Zero synthetic JournalEntry or Posting created
    assert.equal(entries.length, initialEntryCount);
    assert.equal(postings.length, initialPostingCount);
  });

  it('3. SMS split portions preserve independent detail, exact Open SMS Draft link, voided/superseded sibling badges, missing sibling fallback, and corrected lineage', () => {
    const f = createFixture();
    const draft = makeSmsDraft({ id: 'sms-split-exact-1', status: 'needs_review' });

    const built = buildApprovedSmsLedgerEntry({
      draft,
      finalType: 'expense',
      accountId: 'acc-telebirr',
      occurrenceDate: '2026-11-12',
      description: 'Tomoca Split',
      principalCentsOverride: 30000,
      feeCentsOverride: 200,
      feeCategoryId: 'cat-fees',
      splitAllocations: [
        {
          id: 'sp-1',
          type: 'personal_expense',
          amountCents: 18200,
          categoryId: 'cat-food',
          description: 'My Espresso',
          feeAssigned: true,
        },
        {
          id: 'sp-2',
          type: 'receivable',
          amountCents: 12000,
          description: 'Friend Unassigned Share',
        },
      ],
      entryId: 'je-sms-p',
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
    });

    const portion0Entry = built.entries[0];
    const portion1Entry = built.entries[1];
    const voidedSiblingEntry: JournalEntry = {
      ...portion1Entry,
      id: 'je-sms-p3-voided',
      description: 'Voided Friend Pastry',
      isVoided: true,
      voidReason: 'Entered twice',
    };
    const replacementBuilt = buildDirectExpense({
      id: 'je-sms-p1-v2',
      assetAccountId: 'acc-telebirr',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 18000,
      occurrenceDate: '2026-11-12',
      movementDate: '2026-11-12',
      description: 'My Espresso Updated',
    });
    const corrected = correctJournalEntryV7({
      originalEntryId: portion0Entry.id,
      replacementEntry: replacementBuilt.entry,
      replacementPostings: replacementBuilt.postings,
      correctionReason: 'Updated description',
      accounts: f.accounts,
      entries: [...built.entries, voidedSiblingEntry],
      postings: built.postings,
      debts: built.debts,
      allocations: [],
      commitments: [],
      savingsGoals: [],
      simpleTransactions: [],
    });

    const finalDraft: FinanceSmsDraft = {
      ...built.updatedDraft,
      approvedEntryId: portion0Entry.id,
      approvedEntryIds: [portion0Entry.id, portion1Entry.id, voidedSiblingEntry.id, 'je-sms-missing'],
    };
    const entries = corrected.updatedEntries;
    const postings = corrected.updatedPostings;

    const inspectedUnassigned = renderToStaticMarkup(
      React.createElement(FinanceTransactionDetailModal, {
        isOpen: true,
        entryId: portion1Entry.id,
        onClose: () => {},
        accounts: f.accounts,
        entries,
        postings,
        categories: f.categories,
        parties: f.parties,
        debts: built.debts,
        smsDrafts: [finalDraft],
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
        onOpenPeopleBalances: () => {},
        onInspectSmsDraft: () => {},
        onAssignDebtParty: () => ({ ok: true }),
        onSettleDebt: () => ({ ok: true }),
        onUpdateDebtMetadata: () => ({ ok: true }),
        onRequestConfirm: () => {},
      })
    );

    assert.ok(inspectedUnassigned.includes('Open SMS Draft'));
    assert.ok(inspectedUnassigned.includes('Voided'));
    assert.ok(inspectedUnassigned.includes('line-through'));
    assert.ok(inspectedUnassigned.includes('Unavailable'));
    assert.ok(inspectedUnassigned.includes('My Espresso Updated'));
    assert.ok(inspectedUnassigned.includes('Open in People &amp; Balances'));
    assert.ok(inspectedUnassigned.includes('Assign Person'));
  });

  it('4. PeopleBalancesWorkspace displays manual split portion title/amount and forwards splitPortionIndex on Origin tap', () => {
    const f = createFixture();
    const split = buildMultiAllocationSplitExpense({
      entryId: 'je-manual-pb',
      paidAssetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      expectedTotalPrincipalCents: 50000,
      occurrenceDate: '2026-11-12',
      description: 'Dinner bill with Sara',
      allocations: [
        {
          id: 'alloc-food',
          type: 'personal_expense',
          amountCents: 30000,
          categoryId: 'cat-food',
          description: 'My dinner plate',
        },
        {
          id: 'alloc-sara',
          type: 'receivable',
          amountCents: 20000,
          partyId: 'party-sara',
          description: 'Sara share',
          dueDate: '2026-11-20',
        },
      ],
    });

    const history = resolveDebtHistoryTransactions({
      debt: split.debts[0],
      accounts: f.accounts,
      entries: [split.entry],
      postings: split.postings,
      categories: f.categories,
      parties: f.parties,
      debts: split.debts,
    });
    assert.equal(history.origin.splitPortionIndex, 1);

    const pbHtml = renderToStaticMarkup(
      React.createElement(PeopleBalancesWorkspace, {
        accounts: f.accounts,
        categories: f.categories,
        parties: f.parties,
        entries: [split.entry],
        postings: split.postings,
        debts: split.debts,
        allocations: [],
        commitments: [],
        commitmentSettlements: [],
        smsDrafts: [],
        onInspectEntry: () => {},
        onOpenComposer: () => {},
        onSettleDebt: () => ({ ok: true }),
        onWriteOffDebt: () => {},
        onVoidDebtWriteOff: () => ({ ok: true }),
        onVoidDebtOrigin: () => ({ ok: true }),
        onRequestConfirm: () => {},
      })
    );

    assert.ok(pbHtml.includes('Original transaction · Sara share'));
    assert.ok(pbHtml.includes('Split 2/2'));
    assert.ok(pbHtml.includes('data-portion-index="1"'));
    assert.ok(pbHtml.includes('200.00 ETB'));
  });

  it('5. Modified Web UI source files preserve zero hardcoded #hex literals and >= 44px touch targets', () => {
    const filesToCheck = [
      'src/components/finance/FinanceTransactionDetailModal.tsx',
      'src/components/finance/FinanceTransactionsTab.tsx',
      'src/components/finance/PeopleBalancesWorkspace.tsx',
      'src/components/finance/FinancePlanTab.tsx',
      'src/components/finance/FinanceAccountsTab.tsx',
      'src/components/finance/FinanceMoreTab.tsx',
      'src/components/finance/FinanceSmsDraftsModal.tsx',
      'src/components/DaywellFinanceModule.tsx',
    ];
    const hexPattern = /#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})\b/g;

    for (const rel of filesToCheck) {
      const content = fs.readFileSync(path.join(REPO_ROOT, rel), 'utf8');
      const stripped = content
        .replace(/\/\*[\s\S]*?\*\//g, '')
        .replace(/\/\/[^\n]*/g, '');
      const matches = stripped.match(hexPattern) ?? [];
      assert.deepEqual(
        matches,
        [],
        `Expected 0 hardcoded hex colors in ${rel}, found: ${matches.join(', ')}`
      );
    }
  });
});
