import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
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
import { SYSTEM_CONTROL_ACCOUNT_IDS } from './sharedFoundation';
import {
  buildManualSplitPortionInspection,
  presentUnifiedTransaction,
} from './unifiedTransactionPresenter';
import { FinanceTransactionDetailModal } from '../components/finance/FinanceTransactionDetailModal';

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
      colorHex: '#1B4D3E',
      isDefault: true,
      isArchived: false,
    },
    {
      id: 'cat-transport',
      name: 'Transport',
      type: 'expense',
      colorHex: '#2563EB',
      isDefault: true,
      isArchived: false,
    },
    {
      id: 'cat-fees',
      name: 'Financial Fees',
      type: 'expense',
      colorHex: '#64748B',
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
    id: 'sms-1',
    provider: 'telebirr',
    fingerprint: 'fp-sms-2e2',
    transactionReference: 'TB-2E2-1',
    suggestedType: 'expense',
    direction: 'outgoing',
    principalCents: 20000,
    serviceFeeCents: 0,
    vatCents: 0,
    otherChargesCents: 0,
    totalAmountCents: 20000,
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
    rawSmsText: 'Paid ETB 200.00',
    createdAt: now,
    updatedAt: now,
    ...overrides,
  };
}

function renderDetailModal(params: {
  accounts: Account[];
  categories: TransactionCategory[];
  parties: Party[];
  entries: JournalEntry[];
  postings: Posting[];
  debts: Debt[];
  smsDrafts?: FinanceSmsDraft[];
  entryId: string;
  initialInspectManualPortionIndex?: number;
}): string {
  return renderToStaticMarkup(
    React.createElement(FinanceTransactionDetailModal, {
      isOpen: true,
      entryId: params.entryId,
      initialInspectManualPortionIndex: params.initialInspectManualPortionIndex,
      onClose: () => {},
      accounts: params.accounts,
      entries: params.entries,
      postings: params.postings,
      categories: params.categories,
      parties: params.parties,
      debts: params.debts,
      smsDrafts: params.smsDrafts ?? [],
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
}

function extractPortionDialogHtml(html: string): string {
  const marker = 'aria-label="Manual split portion ';
  const idx = html.indexOf(marker);
  assert.ok(idx >= 0, 'Expected nested manual split portion dialog to be rendered');
  return html.slice(idx);
}

describe('Stage 2E.2 — Manual Split Portion Inspection (Web)', () => {
  it('1-4 & 8-9. renders interactive manual split portions and read-only nested personal & receivable portion dialogs with clear parent context', () => {
    const f = createFixture();
    const split500 = buildMultiAllocationSplitExpense({
      entryId: 'je-split-500',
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

    const entries = [split500.entry];
    const postings = [...split500.postings];
    const debts = [...split500.debts];
    const initialEntryCount = entries.length;
    const initialPostingCount = postings.length;

    const vm = presentUnifiedTransaction({
      entryId: 'je-split-500',
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries,
      postings,
      debts,
    });
    assert.ok(vm);
    assert.equal(vm.splitGroup?.kind, 'manual_split');
    assert.equal(vm.splitGroup?.portions.length, 2);

    // Parent detail renders clickable portion buttons without "Current" badge
    const parentHtml = renderDetailModal({
      ...f,
      entries,
      postings,
      debts,
      entryId: 'je-split-500',
    });
    assert.ok(parentHtml.includes('Manual split portions (2)'));
    assert.ok(parentHtml.includes('Tap any portion to inspect its allocation details.'));
    assert.ok(parentHtml.includes('My dinner plate'));
    assert.ok(parentHtml.includes('300.00 ETB'));
    assert.ok(parentHtml.includes('Sara share'));
    assert.ok(parentHtml.includes('200.00 ETB'));
    assert.ok(!parentHtml.includes('>Current<'));
    // Parent contextual actions remain intact
    assert.ok(parentHtml.includes('Open in People &amp; Balances'));
    assert.ok(parentHtml.includes('Settle'));
    assert.ok(parentHtml.includes('Void Entry'));

    // Inspect portion 0: Personal expense (300 ETB within 500 ETB parent)
    const expModel = buildManualSplitPortionInspection(vm, 0);
    assert.ok(expModel);
    assert.equal(expModel.isReadOnly, true);
    assert.equal(expModel.hasSeparateLedgerEntry, false);
    assert.equal(expModel.allocationKind, 'personal_expense');
    assert.equal(expModel.portionAmountCents, 30000);
    assert.equal(expModel.categoryName, 'Food & Dining');
    assert.equal(expModel.parentTotalOutflowCents, 50000);

    const portion0FullHtml = renderDetailModal({
      ...f,
      entries,
      postings,
      debts,
      entryId: 'je-split-500',
      initialInspectManualPortionIndex: 0,
    });
    const portion0DialogHtml = extractPortionDialogHtml(portion0FullHtml);
    assert.ok(portion0DialogHtml.includes('Manual Split Allocation'));
    assert.ok(portion0DialogHtml.includes('Personal expense allocation'));
    assert.ok(portion0DialogHtml.includes('Portion 1 of 2 · Allocation within manual split'));
    assert.ok(portion0DialogHtml.includes('300.00 ETB'));
    assert.ok(portion0DialogHtml.includes('500.00 ETB'));
    assert.ok(portion0DialogHtml.includes('Food &amp; Dining'));
    assert.ok(portion0DialogHtml.includes('Dinner bill with Sara'));
    assert.ok(portion0DialogHtml.includes('CBE Main'));
    assert.ok(portion0DialogHtml.includes('Back to Parent Transaction'));
    // Strict read-only: NO financial mutation actions or Accounting details inside portion dialog
    assert.ok(!portion0DialogHtml.includes('Correct / Edit'));
    assert.ok(!portion0DialogHtml.includes('Refund Expense'));
    assert.ok(!portion0DialogHtml.includes('Void Entry'));
    assert.ok(!portion0DialogHtml.includes('Settle'));
    assert.ok(!portion0DialogHtml.includes('Assign Person'));
    assert.ok(!portion0DialogHtml.includes('Accounting details'));

    // Inspect portion 1: Receivable (200 ETB for Sara within 500 ETB parent)
    const recModel = buildManualSplitPortionInspection(vm, 1);
    assert.ok(recModel);
    assert.equal(recModel.allocationKind, 'receivable');
    assert.equal(recModel.personDisplayLabel, 'Sara Tadesse');
    assert.equal(recModel.debtDueDate, '2026-11-20');
    assert.equal(recModel.portionAmountCents, 20000);

    const portion1FullHtml = renderDetailModal({
      ...f,
      entries,
      postings,
      debts,
      entryId: 'je-split-500',
      initialInspectManualPortionIndex: 1,
    });
    const portion1DialogHtml = extractPortionDialogHtml(portion1FullHtml);
    assert.ok(portion1DialogHtml.includes('Receivable allocation'));
    assert.ok(portion1DialogHtml.includes('Portion 2 of 2 · Allocation within manual split'));
    assert.ok(portion1DialogHtml.includes('200.00 ETB'));
    assert.ok(portion1DialogHtml.includes('Sara Tadesse'));
    assert.ok(portion1DialogHtml.includes('Active'));
    assert.ok(portion1DialogHtml.includes('Outstanding balance'));
    assert.ok(portion1DialogHtml.includes('Due date'));
    assert.ok(!portion1DialogHtml.includes('Settle'));
    assert.ok(!portion1DialogHtml.includes('Void Entry'));

    // Strict accounting immutability: zero extra entries or postings created
    assert.equal(entries.length, initialEntryCount);
    assert.equal(postings.length, initialPostingCount);
  });

  it('5-6. handles incomplete optional portion fields, multi-expense manual splits, and parent transaction fee context safely', () => {
    const f = createFixture();
    const multi = buildMultiAllocationSplitExpense({
      entryId: 'je-split-incomplete',
      paidAssetAccountId: 'acc-telebirr',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      expectedTotalPrincipalCents: 20000,
      feeCents: 100,
      feeExpenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      feeCategoryId: 'cat-fees',
      occurrenceDate: '2026-11-12',
      description: 'Market run',
      allocations: [
        {
          id: 'm1',
          type: 'personal_expense',
          amountCents: 7000,
          categoryId: 'cat-food',
          description: 'Groceries',
        },
        {
          id: 'm2',
          type: 'personal_expense',
          amountCents: 5000,
          categoryId: 'cat-food',
        },
        {
          id: 'm3',
          type: 'receivable',
          amountCents: 8000,
          // Unassigned receivable without partyId or description!
        },
      ],
    });

    // Simulate legacy/incomplete persisted posting missing categoryId and note
    const incompletePostings: Posting[] = multi.postings.map((p) =>
      p.amountCents === 5000 && p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.expense
        ? { ...p, categoryId: undefined, note: undefined }
        : p
    );

    const vm = presentUnifiedTransaction({
      entryId: 'je-split-incomplete',
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries: [multi.entry],
      postings: incompletePostings,
      debts: multi.debts,
    });
    assert.ok(vm);
    assert.equal(vm.splitGroup?.portions.length, 3);

    // Incomplete expense portion (index 1)
    const missingCatModel = buildManualSplitPortionInspection(vm, 1);
    assert.ok(missingCatModel);
    assert.equal(missingCatModel.categoryName, undefined);
    assert.equal(missingCatModel.description, undefined);
    assert.equal(missingCatModel.parentFeeCents, 100);

    const incompleteExpHtml = extractPortionDialogHtml(
      renderDetailModal({
        ...f,
        entries: [multi.entry],
        postings: incompletePostings,
        debts: multi.debts,
        entryId: 'je-split-incomplete',
        initialInspectManualPortionIndex: 1,
      })
    );
    assert.ok(incompleteExpHtml.includes('Not specified'));
    assert.ok(incompleteExpHtml.includes('50.00 ETB'));
    assert.ok(incompleteExpHtml.includes('201.00 ETB'));
    assert.ok(incompleteExpHtml.includes('Parent transaction fee'));
    assert.ok(incompleteExpHtml.includes('1.00 ETB'));
    assert.ok(incompleteExpHtml.includes('Applied on parent'));

    // Unassigned receivable portion without description (index 2)
    const unassignedModel = buildManualSplitPortionInspection(vm, 2);
    assert.ok(unassignedModel);
    assert.equal(unassignedModel.isUnassignedReceivable, true);
    assert.equal(unassignedModel.personDisplayLabel, 'Unassigned (To Identify)');

    const unassignedHtml = extractPortionDialogHtml(
      renderDetailModal({
        ...f,
        entries: [multi.entry],
        postings: incompletePostings,
        debts: multi.debts,
        entryId: 'je-split-incomplete',
        initialInspectManualPortionIndex: 2,
      })
    );
    assert.ok(unassignedHtml.includes('Unassigned (To Identify)'));
    assert.ok(unassignedHtml.includes('80.00 ETB'));
  });

  it('7 & 10. leaves non-split expenses and SMS split sibling switching completely unaffected', () => {
    const f = createFixture();
    const direct = buildDirectExpense({
      id: 'je-direct-1',
      assetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 15000,
      occurrenceDate: '2026-11-12',
      movementDate: '2026-11-12',
      description: 'Solo lunch',
    });

    const smsDraft = makeSmsDraft();
    const smsBuilt = buildApprovedSmsLedgerEntry({
      draft: smsDraft,
      entryId: 'je-sms-1',
      finalType: 'expense',
      accountId: 'acc-telebirr',
      occurrenceDate: '2026-11-12',
      description: 'SMS Coffee Split',
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      splitAllocations: [
        {
          id: 'sp-1',
          type: 'personal_expense',
          amountCents: 12000,
          categoryId: 'cat-food',
          description: 'My Coffee',
        },
        {
          id: 'sp-2',
          type: 'receivable',
          amountCents: 8000,
          partyId: 'party-sara',
          description: 'Sara Coffee',
        },
      ],
    });

    const entries = [direct.entry, ...smsBuilt.entries];
    const postings = [...direct.postings, ...smsBuilt.postings];
    const debts = [...smsBuilt.debts];

    // Non-split expense must return null and never show manual split dialog
    const directVm = presentUnifiedTransaction({
      entryId: 'je-direct-1',
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries,
      postings,
      debts,
    });
    assert.ok(directVm);
    assert.equal(buildManualSplitPortionInspection(directVm, 0), null);
    const directHtml = renderDetailModal({
      ...f,
      entries,
      postings,
      debts,
      entryId: 'je-direct-1',
      initialInspectManualPortionIndex: 0,
    });
    assert.ok(!directHtml.includes('Manual Split Allocation'));
    assert.ok(!directHtml.includes('Manual split portions'));

    // SMS split must keep "Current" on active sibling, button on other sibling, and null manual inspection
    const smsVm = presentUnifiedTransaction({
      entryId: 'je-sms-1-p1',
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries,
      postings,
      debts,
      smsDrafts: [smsBuilt.updatedDraft],
    });
    assert.ok(smsVm);
    assert.equal(smsVm.splitGroup?.kind, 'sms_split');
    assert.equal(buildManualSplitPortionInspection(smsVm, 0), null);

    const smsHtml = renderDetailModal({
      ...f,
      entries,
      postings,
      debts,
      smsDrafts: [smsBuilt.updatedDraft],
      entryId: 'je-sms-1-p1',
      initialInspectManualPortionIndex: 0,
    });
    assert.ok(!smsHtml.includes('Manual Split Allocation'));
    assert.ok(smsHtml.includes('>Current<'));
    assert.ok(smsHtml.includes('Sara Coffee'));
    assert.ok(smsHtml.includes('Split portions (1 of 2)'));
  });
});
