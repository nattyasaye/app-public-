import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import {
  Account,
  buildDirectExpense,
  Party,
  TransactionCategory,
} from './doubleEntryFinance';
import { correctJournalEntryV7 } from './financeV7Engine';
import { buildApprovedSmsLedgerEntry, FinanceSmsDraft } from './financeSms';
import { SHARED_DESIGN_TOKENS, SYSTEM_CONTROL_ACCOUNT_IDS } from './sharedFoundation';
import {
  formatDraftSignedAmount,
  presentSmsDraft,
  presentSmsDrafts,
} from './unifiedTransactionPresenter';
import {
  FinanceSmsDraftsModal,
  FinanceSmsDraftsModalProps,
} from '../components/finance/FinanceSmsDraftsModal';
import {
  FinanceTransactionsTab,
  FinanceTransactionsTabProps,
} from '../components/finance/FinanceTransactionsTab';

const REPO_ROOT = process.cwd();

function makeDraft(overrides: Partial<FinanceSmsDraft> = {}): FinanceSmsDraft {
  const now = '2026-11-12T09:00:00.000Z';
  return {
    id: 'sms-base',
    provider: 'telebirr',
    fingerprint: 'fp-3b2-base',
    transactionReference: 'TB-3B2-001',
    suggestedType: 'expense',
    direction: 'outgoing',
    principalCents: 25000,
    serviceFeeCents: 500,
    vatCents: 0,
    otherChargesCents: 0,
    totalAmountCents: 25500,
    hasAmountMismatch: false,
    currencyCode: 'ETB',
    counterpartyName: 'Bole Bakery',
    transactionDateIso: '2026-11-12',
    receivedAtUtc: now,
    confidence: 'high',
    status: 'needs_review',
    isNonLedgerNotice: false,
    suggestedAccountId: 'acc-telebirr',
    suggestedCategoryId: 'cat-food',
    rawSmsText:
      'You have transferred ETB 250.00 to Bole Bakery (0911000099) on 12/11/2026 09:00:00. The service fee is ETB 5.00. Total paid is ETB 255.00. Your transaction number is TB-3B2-001.',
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
  const catColor = SHARED_DESIGN_TOKENS.colors.text.mutedLight;
  const categories: TransactionCategory[] = [
    { id: 'cat-food', name: 'Food & Dining', type: 'expense', colorHex: catColor, isDefault: true, isArchived: false },
    { id: 'cat-transport', name: 'Transport', type: 'expense', colorHex: catColor, isDefault: true, isArchived: false },
    { id: 'cat-fees', name: 'Bank & Transfer Fees', type: 'expense', colorHex: catColor, isDefault: true, isArchived: false },
    { id: 'cat-salary', name: 'Salary', type: 'income', colorHex: catColor, isDefault: true, isArchived: false },
  ];
  const parties: Party[] = [
    { id: 'party-sara', name: 'Sara Tadesse', isArchived: false, createdAt: now },
  ];

  return { accounts, categories, parties };
}

describe('Stage 3B.2 — SMS Drafts as First-Class Transactions', () => {
  describe('1. Presenter (presentSmsDraft / presentSmsDrafts / formatDraftSignedAmount)', () => {
    it('presents pending outgoing, incoming, transfer, notice, and dismissed drafts with non-posted lifecycle semantics', () => {
      const fx = createFixture();
      const outgoing = makeDraft({ id: 'sms-out' });
      const incoming = makeDraft({
        id: 'sms-in',
        provider: 'cbe',
        suggestedType: 'income',
        direction: 'incoming',
        principalCents: 150000,
        serviceFeeCents: 0,
        totalAmountCents: 150000,
        counterpartyName: 'Acme Payroll',
        suggestedAccountId: 'acc-cbe',
        suggestedCategoryId: 'cat-salary',
        rawSmsText: 'Your account 1****5678 has been credited with ETB 1,500.00 from Acme Payroll.',
      });
      const transfer = makeDraft({
        id: 'sms-xfer',
        provider: 'cbe',
        suggestedType: 'transfer',
        direction: 'outgoing',
        principalCents: 100000,
        serviceFeeCents: 150,
        totalAmountCents: 100150,
        counterpartyName: 'Telebirr Transfer',
        suggestedAccountId: 'acc-cbe',
        reviewedDestinationAccountId: 'acc-telebirr',
        suggestedCategoryId: undefined,
      });
      const notice = makeDraft({
        id: 'sms-notice',
        provider: 'boa',
        status: 'unrecognized',
        isNonLedgerNotice: true,
        suggestedType: 'unknown',
        direction: 'uncertain',
        principalCents: 0,
        serviceFeeCents: 0,
        totalAmountCents: 0,
        counterpartyName: undefined,
        suggestedAccountId: undefined,
        suggestedCategoryId: undefined,
        parseNotes: 'Card pre-authorization hold',
        rawSmsText: 'Dear Customer, your debit card request was approved.',
      });
      const dismissed = makeDraft({
        id: 'sms-ignored',
        status: 'dismissed',
        principalCents: 7500,
        serviceFeeCents: 0,
        totalAmountCents: 7500,
      });

      const vms = presentSmsDrafts({
        drafts: [outgoing, incoming, transfer, notice, dismissed],
        accounts: fx.accounts,
        entries: [],
        postings: [],
        categories: fx.categories,
        parties: fx.parties,
      });

      const vmOut = vms[0];
      assert.equal(vmOut.lifecycleStatus, 'pending');
      assert.equal(vmOut.lifecycleLabel, 'Pending · Not in balances');
      assert.equal(vmOut.isPending, true);
      assert.equal(vmOut.isPostedToLedger, false);
      assert.equal(vmOut.direction, 'outflow');
      assert.equal(vmOut.typeLabel, 'Expense');
      assert.equal(vmOut.accountsDisplayLabel, 'Telebirr Wallet');
      assert.equal(vmOut.categoryName, 'Food & Dining');
      assert.equal(vmOut.counterpartyName, 'Bole Bakery');
      assert.equal(vmOut.occurrenceDate, '2026-11-12');
      assert.equal(vmOut.feeCents, 500);
      assert.equal(formatDraftSignedAmount(vmOut), '-250.00 ETB');

      const vmIn = vms[1];
      assert.equal(vmIn.lifecycleStatus, 'pending');
      assert.equal(vmIn.direction, 'inflow');
      assert.equal(vmIn.typeLabel, 'Income');
      assert.equal(vmIn.categoryName, 'Salary');
      assert.equal(formatDraftSignedAmount(vmIn), '+1,500.00 ETB');

      const vmXfer = vms[2];
      assert.equal(vmXfer.lifecycleStatus, 'pending');
      assert.equal(vmXfer.direction, 'internal_transfer');
      assert.equal(vmXfer.typeLabel, 'Transfer');
      assert.equal(vmXfer.accountsDisplayLabel, 'CBE Main → Telebirr Wallet');
      assert.equal(vmXfer.categoryName, undefined);
      assert.equal(formatDraftSignedAmount(vmXfer), '1,000.00 ETB');

      const vmNotice = vms[3];
      assert.equal(vmNotice.lifecycleStatus, 'notice');
      assert.equal(vmNotice.lifecycleLabel, 'Notice · Not in balances');
      assert.equal(vmNotice.isPostedToLedger, false);
      assert.equal(vmNotice.direction, 'non_cash');
      assert.equal(formatDraftSignedAmount(vmNotice), 'Notice');

      const vmDismissed = vms[4];
      assert.equal(vmDismissed.lifecycleStatus, 'dismissed');
      assert.equal(vmDismissed.lifecycleLabel, 'Ignored · Not in balances');
      assert.equal(vmDismissed.isPending, false);
      assert.equal(vmDismissed.isPostedToLedger, false);
      assert.equal(formatDraftSignedAmount(vmDismissed), '-75.00 ETB');
    });

    it('handles missing optional fields safely with fallback dates, account hints, and labels', () => {
      const fx = createFixture();
      const sparse = makeDraft({
        id: 'sms-sparse',
        provider: 'boa',
        suggestedType: 'unknown',
        direction: 'outgoing',
        principalCents: 4200,
        serviceFeeCents: 0,
        totalAmountCents: 4200,
        counterpartyName: undefined,
        transactionDateIso: undefined,
        receivedAtUtc: '2026-11-18T11:30:00.000Z',
        isDateEstimated: true,
        transactionReference: undefined,
        receiptUrl: undefined,
        reportedBalanceCents: undefined,
        suggestedAccountId: undefined,
        accountHint: '1****9999',
        suggestedCategoryId: undefined,
      });

      const vm = presentSmsDraft({
        draft: sparse,
        accounts: fx.accounts,
        entries: [],
        postings: [],
        categories: fx.categories,
      });

      assert.equal(vm.lifecycleStatus, 'pending');
      assert.equal(vm.typeLabel, 'Needs Classification');
      assert.equal(vm.direction, 'outflow');
      assert.equal(vm.isDateEstimated, true);
      assert.equal(vm.occurrenceDate, '2026-11-18');
      assert.equal(vm.accountsDisplayLabel, '1****9999');
      assert.equal(vm.categoryName, undefined);
      assert.equal(vm.counterpartyName, undefined);
      assert.equal(formatDraftSignedAmount(vm), '-42.00 ETB');
    });

    it('resolves approved single, split, corrected-lineage, and missing-entry drafts accurately', () => {
      const fx = createFixture();

      const singleDraft = makeDraft({
        id: 'sms-appr-single',
        status: 'needs_review',
        serviceFeeCents: 0,
        totalAmountCents: 25000,
      });
      const singleBuilt = buildApprovedSmsLedgerEntry({
        draft: singleDraft,
        finalType: 'expense',
        accountId: 'acc-telebirr',
        categoryId: 'cat-food',
        occurrenceDate: '2026-11-12',
        description: 'Bole Bakery breakfast',
        payee: 'Bole Bakery',
        entryId: 'je-sms-single-1',
        accounts: fx.accounts,
        categories: fx.categories,
        parties: fx.parties,
      });
      const approvedSingle: FinanceSmsDraft = {
        ...singleDraft,
        status: 'approved',
        approvedEntryId: singleBuilt.entry.id,
        approvedEntryIds: [singleBuilt.entry.id],
      };

      const corrDraftOrig = makeDraft({
        id: 'sms-appr-corr',
        serviceFeeCents: 0,
        totalAmountCents: 9000,
        principalCents: 9000,
      });
      const corrBuiltOrig = buildApprovedSmsLedgerEntry({
        draft: corrDraftOrig,
        finalType: 'expense',
        accountId: 'acc-telebirr',
        categoryId: 'cat-food',
        occurrenceDate: '2026-11-12',
        description: 'Original cafe expense',
        entryId: 'je-sms-corr-orig',
        accounts: fx.accounts,
        categories: fx.categories,
        parties: fx.parties,
      });
      const replacementBuilt = buildDirectExpense({
        id: 'je-sms-corr-replacement',
        assetAccountId: 'acc-telebirr',
        expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
        categoryId: 'cat-transport',
        amountCents: 9500,
        occurrenceDate: '2026-11-12',
        movementDate: '2026-11-12',
        description: 'Corrected taxi ride',
      });
      const corrRes = correctJournalEntryV7({
        originalEntryId: corrBuiltOrig.entry.id,
        replacementEntry: replacementBuilt.entry,
        replacementPostings: replacementBuilt.postings,
        correctionReason: 'Updated category & amount',
        accounts: fx.accounts,
        entries: [corrBuiltOrig.entry],
        postings: corrBuiltOrig.postings,
        debts: [],
        allocations: [],
        commitments: [],
        savingsGoals: [],
        simpleTransactions: [],
      });
      const approvedCorr: FinanceSmsDraft = {
        ...corrDraftOrig,
        status: 'approved',
        approvedEntryId: corrBuiltOrig.entry.id,
        approvedEntryIds: [corrBuiltOrig.entry.id],
      };

      const splitDraft = makeDraft({
        id: 'sms-appr-split',
        principalCents: 20000,
        serviceFeeCents: 100,
        totalAmountCents: 20100,
      });
      const splitBuilt = buildApprovedSmsLedgerEntry({
        draft: splitDraft,
        finalType: 'expense',
        accountId: 'acc-telebirr',
        occurrenceDate: '2026-11-12',
        description: 'Tomoca split',
        entryId: 'je-sms-split-1',
        accounts: fx.accounts,
        categories: fx.categories,
        parties: fx.parties,
        splitAllocations: [
          {
            id: 'sp-1',
            type: 'personal_expense',
            amountCents: 12100,
            categoryId: 'cat-food',
            description: 'My coffee',
            feeAssigned: true,
          },
          {
            id: 'sp-2',
            type: 'receivable',
            amountCents: 8000,
            partyId: 'party-sara',
            description: 'Sara coffee',
          },
        ],
      });
      const approvedSplit: FinanceSmsDraft = {
        ...splitDraft,
        status: 'approved',
        approvedEntryId: splitBuilt.entry.id,
        approvedEntryIds: splitBuilt.entries.map((e) => e.id),
      };

      const missingRefDraft = makeDraft({
        id: 'sms-appr-missing',
        status: 'approved',
        approvedEntryId: 'je-deleted-entry',
        approvedEntryIds: ['je-deleted-entry'],
      });

      const entries = [
        singleBuilt.entry,
        ...corrRes.updatedEntries,
        ...splitBuilt.entries,
      ];
      const postings = [
        ...singleBuilt.postings,
        ...corrRes.updatedPostings,
        ...splitBuilt.postings,
      ];
      const debts = splitBuilt.debts;

      const vms = presentSmsDrafts({
        drafts: [approvedSingle, approvedCorr, approvedSplit, missingRefDraft],
        accounts: fx.accounts,
        entries,
        postings,
        categories: fx.categories,
        parties: fx.parties,
        debts,
      });

      const vmSingle = vms[0];
      assert.equal(vmSingle.lifecycleStatus, 'approved');
      assert.equal(vmSingle.lifecycleLabel, 'Approved');
      assert.equal(vmSingle.isPostedToLedger, true);
      assert.equal(vmSingle.resolvedEntryId, singleBuilt.entry.id);
      assert.equal(vmSingle.title, 'Bole Bakery — Bole Bakery breakfast');
      assert.equal(vmSingle.hasMissingLinkedEntry, false);

      const vmCorr = vms[1];
      assert.equal(vmCorr.isPostedToLedger, true);
      assert.equal(vmCorr.hasCorrectedLinkedEntry, true);
      assert.equal(vmCorr.resolvedEntryId, 'je-sms-corr-replacement');
      assert.equal(vmCorr.title, 'Corrected taxi ride');
      assert.equal(formatDraftSignedAmount(vmCorr), '-95.00 ETB');

      const vmSplit = vms[2];
      assert.equal(vmSplit.isPostedToLedger, true);
      assert.equal(vmSplit.approvedResolution?.isSplit, true);
      assert.equal(vmSplit.approvedResolution?.portions.length, 2);
      assert.equal(vmSplit.resolvedEntryId, splitBuilt.entries[0].id);

      const vmMissing = vms[3];
      assert.equal(vmMissing.lifecycleStatus, 'approved');
      assert.equal(vmMissing.isPostedToLedger, false);
      assert.equal(vmMissing.hasMissingLinkedEntry, true);
      assert.equal(vmMissing.resolvedEntryId, undefined);
      assert.equal(vmMissing.resolvedTransaction, undefined);
    });
  });

  describe('2. Web UI (FinanceSmsDraftsModal, FinanceTransactionsTab & DaywellFinanceModule)', () => {
    it('renders transaction-style pending rows, Draft Detail modal via initialInspectDraftId, missing/approved/dismissed states, and preserves review actions', () => {
      const fx = createFixture();
      const pendingExp = makeDraft({ id: 'sms-ui-pending' });
      const pendingInc = makeDraft({
        id: 'sms-ui-inc',
        provider: 'cbe',
        suggestedType: 'income',
        direction: 'incoming',
        principalCents: 150000,
        serviceFeeCents: 0,
        totalAmountCents: 150000,
        counterpartyName: 'Acme Payroll',
        suggestedAccountId: 'acc-cbe',
        suggestedCategoryId: 'cat-salary',
      });
      const dismissedDraft = makeDraft({
        id: 'sms-ui-dismissed',
        status: 'dismissed',
        principalCents: 6000,
        serviceFeeCents: 0,
        totalAmountCents: 6000,
        counterpartyName: 'Ignored Taxi',
      });
      const approvedBase = makeDraft({
        id: 'sms-ui-appr',
        serviceFeeCents: 0,
        totalAmountCents: 15000,
        principalCents: 15000,
      });
      const approvedBuilt = buildApprovedSmsLedgerEntry({
        draft: approvedBase,
        finalType: 'expense',
        accountId: 'acc-telebirr',
        categoryId: 'cat-food',
        occurrenceDate: '2026-11-12',
        description: 'Bole Bakery breakfast',
        entryId: 'je-sms-ui-appr-1',
        accounts: fx.accounts,
        categories: fx.categories,
        parties: fx.parties,
      });
      const approvedDraft: FinanceSmsDraft = {
        ...approvedBase,
        status: 'approved',
        approvedEntryId: approvedBuilt.entry.id,
        approvedEntryIds: [approvedBuilt.entry.id],
      };
      const approvedMissingDraft: FinanceSmsDraft = {
        ...makeDraft({ id: 'sms-ui-appr-missing' }),
        status: 'approved',
        approvedEntryId: 'je-no-longer-exists',
        approvedEntryIds: ['je-no-longer-exists'],
      };

      const baseProps: FinanceSmsDraftsModalProps = {
        isOpen: true,
        onClose: () => {},
        drafts: [pendingExp, pendingInc, dismissedDraft, approvedDraft, approvedMissingDraft],
        accounts: fx.accounts,
        entries: [approvedBuilt.entry],
        postings: approvedBuilt.postings,
        categories: fx.categories,
        parties: fx.parties,
        debts: [],
        allocations: [],
        commitments: [],
        commitmentSettlements: [],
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
        onApproveDraft: () => ({ ok: true }),
        onDismissDraft: () => ({ ok: true }),
        onRestoreDraft: () => ({ ok: true }),
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
      };

      // Inbox list shows transaction-style rows with Pending · Not in balances & signed amounts
      const listHtml = renderToStaticMarkup(React.createElement(FinanceSmsDraftsModal, baseProps));
      assert.ok(listHtml.includes('Pending · Not in balances'));
      assert.ok(listHtml.includes('-250.00 ETB'));
      assert.ok(listHtml.includes('+1,500.00 ETB'));
      assert.ok(listHtml.includes('Edit'));
      assert.ok(listHtml.includes('Ignore'));
      assert.ok(listHtml.includes('Approve'));

      // initialInspectDraftId opens pending Draft Detail modal with collapsed raw SMS
      const pendingDetailHtml = renderToStaticMarkup(
        React.createElement(FinanceSmsDraftsModal, {
          ...baseProps,
          initialInspectDraftId: 'sms-ui-pending',
        })
      );
      assert.ok(pendingDetailHtml.includes('SMS Draft Detail'));
      assert.ok(pendingDetailHtml.includes('Pending · Not in balances — Balances update only after approval.'));
      assert.ok(pendingDetailHtml.includes('Transaction information'));
      assert.ok(pendingDetailHtml.includes('Original SMS context'));
      assert.ok(!pendingDetailHtml.includes('<details open'));
      assert.ok(pendingDetailHtml.includes('Back to SMS Drafts'));

      // Missing draft ID produces safe fallback
      const missingDraftHtml = renderToStaticMarkup(
        React.createElement(FinanceSmsDraftsModal, {
          ...baseProps,
          initialInspectDraftId: 'sms-does-not-exist',
        })
      );
      assert.ok(missingDraftHtml.includes('Draft unavailable — This SMS draft is no longer available.'));

      // Approved draft detail surfaces Posted Ledger Transaction + Open Transaction
      const approvedDetailHtml = renderToStaticMarkup(
        React.createElement(FinanceSmsDraftsModal, {
          ...baseProps,
          initialInspectDraftId: 'sms-ui-appr',
        })
      );
      assert.ok(approvedDetailHtml.includes('Posted Ledger Transaction'));
      assert.ok(approvedDetailHtml.includes('Open Transaction'));
      assert.ok(approvedDetailHtml.includes('Bole Bakery breakfast'));

      // Approved draft with deleted linked entry renders safe unavailable fallback
      const approvedMissingDetailHtml = renderToStaticMarkup(
        React.createElement(FinanceSmsDraftsModal, {
          ...baseProps,
          initialInspectDraftId: 'sms-ui-appr-missing',
        })
      );
      assert.ok(
        approvedMissingDetailHtml.includes(
          'Transaction unavailable — Linked entry was removed or unavailable.'
        )
      );

      // Dismissed draft detail shows Ignored lifecycle & Restore to Inbox action
      const dismissedDetailHtml = renderToStaticMarkup(
        React.createElement(FinanceSmsDraftsModal, {
          ...baseProps,
          initialInspectDraftId: 'sms-ui-dismissed',
        })
      );
      assert.ok(dismissedDetailHtml.includes('Ignored · Not in balances'));
      assert.ok(dismissedDetailHtml.includes('Restore to Inbox'));
    });

    it('renders collapsible Pending SMS Review (N) in FinanceTransactionsTab without inflating ledger ETB totals or rows', () => {
      const fx = createFixture();
      const ledgerBuilt = buildDirectExpense({
        id: 'je-ledger-1',
        assetAccountId: 'acc-cbe',
        expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
        categoryId: 'cat-food',
        amountCents: 12000,
        occurrenceDate: '2026-11-11',
        movementDate: '2026-11-11',
        description: 'Posted Lunch',
      });
      const pending1 = makeDraft({ id: 'sms-tx-p1' });
      const pending2 = makeDraft({
        id: 'sms-tx-p2',
        provider: 'cbe',
        suggestedType: 'income',
        direction: 'incoming',
        principalCents: 40000,
        serviceFeeCents: 0,
        totalAmountCents: 40000,
      });
      const notice = makeDraft({
        id: 'sms-tx-notice',
        status: 'unrecognized',
        isNonLedgerNotice: true,
        principalCents: 0,
        serviceFeeCents: 0,
        totalAmountCents: 0,
      });

      const txProps: FinanceTransactionsTabProps = {
        entries: [ledgerBuilt.entry],
        postings: ledgerBuilt.postings,
        accounts: fx.accounts,
        categories: fx.categories,
        parties: fx.parties,
        debts: [],
        allocations: [],
        commitments: [],
        commitmentSettlements: [],
        smsDrafts: [pending1, pending2, notice],
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
        onRequestConfirm: () => {},
        onOpenSmsDrafts: () => {},
        onInspectSmsDraft: () => {},
      };

      const html = renderToStaticMarkup(React.createElement(FinanceTransactionsTab, txProps));
      assert.ok(html.includes('Pending SMS Review (2)'));
      assert.ok(html.includes('Not in ledger balances · Review before posting'));
      assert.ok(html.includes('aria-expanded="false"'));
      // Ledger list renders strictly Posted Lunch (-120.00 ETB); pending drafts stay out of ledger rows
      assert.ok(html.includes('Posted Lunch'));
      assert.ok(html.includes('-120.00 ETB'));
      assert.ok(!html.includes('-250.00 ETB'));
      assert.ok(!html.includes('+400.00 ETB'));
    });

    it('preserves Escape close order, DaywellFinanceModule inspect wiring, and zero hardcoded hex colors', () => {
      const modalSrc = fs.readFileSync(
        path.join(REPO_ROOT, 'src/components/finance/FinanceSmsDraftsModal.tsx'),
        'utf8'
      );
      const txTabSrc = fs.readFileSync(
        path.join(REPO_ROOT, 'src/components/finance/FinanceTransactionsTab.tsx'),
        'utf8'
      );
      const moduleSrc = fs.readFileSync(
        path.join(REPO_ROOT, 'src/components/DaywellFinanceModule.tsx'),
        'utf8'
      );

      // Escape closes nested FinanceTransactionDetailModal before Draft Detail before closing modal
      const idxEntryEsc = modalSrc.indexOf('if (inspectEntryId !== null)');
      const idxDraftEsc = modalSrc.indexOf('if (inspectDraftId !== null)');
      assert.ok(idxEntryEsc > 0 && idxDraftEsc > idxEntryEsc);

      // DaywellFinanceModule passes initialInspectDraftId and clears it on close
      assert.ok(moduleSrc.includes('inspectSmsDraftId'));
      assert.ok(moduleSrc.includes('onInspectSmsDraft={(draftId) =>'));
      assert.ok(moduleSrc.includes('initialInspectDraftId={inspectSmsDraftId}'));
      assert.ok(moduleSrc.includes('setInspectSmsDraftId(null);'));

      // Zero hardcoded hex literals across modified Web Finance components
      const hexRegex = /#[0-9a-fA-F]{3,8}\b/;
      assert.equal(hexRegex.test(modalSrc), false);
      assert.equal(hexRegex.test(txTabSrc), false);
      assert.equal(hexRegex.test(moduleSrc), false);
    });
  });

  describe('3. Cross-Platform Parity (TypeScript vs Dart Contracts)', () => {
    it('maintains equivalent lifecycle semantics, signed-amount rules, and UI terms across TS and Dart', () => {
      const dartPresenter = fs.readFileSync(
        path.join(REPO_ROOT, 'flutter_app/lib/domain/finance/unified_transaction_presenter.dart'),
        'utf8'
      );
      const dartDraftSheet = fs.readFileSync(
        path.join(REPO_ROOT, 'flutter_app/lib/ui/screens/finance/finance_sms_drafts_sheet.dart'),
        'utf8'
      );
      const dartTxTab = fs.readFileSync(
        path.join(REPO_ROOT, 'flutter_app/lib/ui/screens/finance/finance_transactions_tab.dart'),
        'utf8'
      );
      const dartHost = fs.readFileSync(
        path.join(
          REPO_ROOT,
          'flutter_app/lib/ui/widgets/finance/finance_workspace_content_host.dart'
        ),
        'utf8'
      );
      const dartView = fs.readFileSync(
        path.join(REPO_ROOT, 'flutter_app/lib/ui/screens/finance_view.dart'),
        'utf8'
      );

      assert.ok(dartPresenter.includes('enum UnifiedSmsDraftLifecycleStatus'));
      assert.ok(dartPresenter.includes('class UnifiedSmsDraftViewModel'));
      assert.ok(dartPresenter.includes('static UnifiedSmsDraftViewModel presentSmsDraft('));
      assert.ok(dartPresenter.includes('static List<UnifiedSmsDraftViewModel> presentSmsDrafts('));
      assert.ok(dartPresenter.includes('static String formatDraftSignedAmount('));
      assert.ok(dartPresenter.includes("'Pending · Not in balances'"));
      assert.ok(dartPresenter.includes("'Notice · Not in balances'"));
      assert.ok(dartPresenter.includes("'Ignored · Not in balances'"));
      assert.ok(dartPresenter.includes("'Approved'"));

      assert.ok(dartDraftSheet.includes('initialInspectDraftId'));
      assert.ok(dartDraftSheet.includes('SMS Draft Detail'));
      assert.ok(dartDraftSheet.includes('Original SMS context'));
      assert.ok(dartDraftSheet.includes('Draft unavailable'));
      assert.ok(dartDraftSheet.includes('Back to SMS Drafts'));
      assert.ok(dartDraftSheet.includes('Open Transaction'));

      assert.ok(dartTxTab.includes('Pending SMS Review ('));
      assert.ok(dartTxTab.includes('onInspectSmsDraft'));
      assert.ok(dartHost.includes('requestedSmsDraftInspect'));
      assert.ok(dartView.includes('_openSmsDraftDetail'));
    });
  });
});
