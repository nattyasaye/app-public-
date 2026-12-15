import { afterEach, beforeEach, describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import {
  Account,
  buildDirectExpense,
  computePeopleBalances,
  Debt,
  DoubleEntryValidationError,
  Party,
  Posting,
  SettlementAllocation,
  SimpleTransaction,
  TransactionCategory,
  validateBalancedEntry,
} from './doubleEntryFinance';
import {
  unvoidJournalEntryGuardedV7,
  voidJournalEntryGuardedV7,
} from './financeV7Engine';
import {
  buildApprovedSmsLedgerEntry,
  effectiveSmsDraftClassification,
  FinanceSmsDraft,
  getAllowedSmsClassificationsForDirection,
  isClassificationAllowedForDirection,
  parseFinancialSmsMessage,
  resolveReviewedFeeAndPrincipal,
} from './financeSms';
import {
  buildMatchedPendingTransferPairs,
  classifySmsDraftReviewIssues,
} from './financeReconciliation';
import {
  FINANCE_SMS_DRAFTS_STORAGE_KEY,
  FINANCE_SMS_PENDING_APPROVAL_KEY,
  FinanceSmsService,
  SmsDraftStorageLike,
} from '../services/financeSmsService';
import {
  formatDraftSignedAmount,
  presentSmsDraft,
  presentUnifiedTransaction,
  presentUnifiedTransactions,
  resolveApprovedSmsTransactions,
} from './unifiedTransactionPresenter';
import { SHARED_DESIGN_TOKENS, SYSTEM_CONTROL_ACCOUNT_IDS } from './sharedFoundation';
import {
  FinanceSmsDraftsModal,
  FinanceSmsDraftsModalProps,
} from '../components/finance/FinanceSmsDraftsModal';
import {
  FinanceTransactionsTab,
  FinanceTransactionsTabProps,
} from '../components/finance/FinanceTransactionsTab';
import {
  FinanceTransactionDetailModal,
  FinanceTransactionDetailModalProps,
} from '../components/finance/FinanceTransactionDetailModal';

const REPO_ROOT = process.cwd();

class MockLocalStorage implements SmsDraftStorageLike {
  private map = new Map<string, string>();
  public failOnKey: string | null = null;

  getItem(key: string): string | null {
    return this.map.get(key) ?? null;
  }

  setItem(key: string, value: string): void {
    if (this.failOnKey && key === this.failOnKey) {
      throw new Error(`Simulated storage write failure for ${key}`);
    }
    this.map.set(key, value);
  }

  removeItem(key: string): void {
    this.map.delete(key);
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
      openingBalanceCents: 5000000,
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
      openingBalanceCents: 1500000,
      openingBalanceDate: '2026-11-01',
      isArchived: false,
      isSystem: false,
      createdAt: now,
    },
    {
      id: 'acc-vault',
      name: 'Emergency Vault',
      type: 'asset',
      subType: 'savings_vault',
      currencyCode: 'ETB',
      openingBalanceCents: 200000,
      openingBalanceDate: '2026-11-01',
      isArchived: false,
      isSystem: false,
      createdAt: now,
    },
    {
      id: 'acc-usd',
      name: 'Legacy USD Account',
      type: 'asset',
      subType: 'bank',
      currencyCode: 'USD',
      openingBalanceCents: 10000,
      openingBalanceDate: '2025-01-01',
      isArchived: false,
      isSystem: false,
      createdAt: now,
    },
  ];
  const catColor = SHARED_DESIGN_TOKENS.colors.text.mutedLight;
  const categories: TransactionCategory[] = [
    {
      id: 'cat-food',
      name: 'Food & Dining',
      type: 'expense',
      colorHex: catColor,
      isDefault: true,
      isArchived: false,
    },
    {
      id: 'cat-fees',
      name: 'Bank & Transfer Fees',
      type: 'expense',
      colorHex: catColor,
      isDefault: true,
      isArchived: false,
    },
    {
      id: 'cat-salary',
      name: 'Salary',
      type: 'income',
      colorHex: catColor,
      isDefault: true,
      isArchived: false,
    },
    {
      id: 'cat-other-exp',
      name: 'Other Expense',
      type: 'expense',
      colorHex: catColor,
      isDefault: true,
      isArchived: false,
    },
  ];
  const parties: Party[] = [
    { id: 'party-abebe', name: 'Abebe Kebede', isArchived: false, createdAt: now },
    { id: 'party-sara', name: 'Sara Tadesse', isArchived: false, createdAt: now },
    { id: 'party-archived', name: 'Archived Contact', isArchived: true, createdAt: now },
  ];
  return { accounts, categories, parties };
}

function makeDraft(overrides: Partial<FinanceSmsDraft> = {}): FinanceSmsDraft {
  const now = '2026-11-12T10:00:00.000Z';
  return {
    id: 'sms-draft-1',
    provider: 'telebirr',
    fingerprint: `fp-${overrides.id ?? 'sms-draft-1'}`,
    transactionReference: 'TB-3B4A-001',
    suggestedType: 'expense',
    direction: 'outgoing',
    principalCents: 100000,
    serviceFeeCents: 1000,
    vatCents: 0,
    otherChargesCents: 0,
    totalAmountCents: 101000,
    hasAmountMismatch: false,
    currencyCode: 'ETB',
    counterpartyName: 'Abebe Kebede',
    transactionDateIso: '2026-11-12',
    receivedAtUtc: now,
    confidence: 'high',
    status: 'needs_review',
    isNonLedgerNotice: false,
    suggestedAccountId: 'acc-telebirr',
    suggestedCategoryId: 'cat-food',
    rawSmsText:
      'You have transferred ETB 1,000.00 to Abebe Kebede (0911223344) on 12/11/2026 10:00:00. Service fee ETB 10.00. Total paid ETB 1,010.00. Ref TB-3B4A-001.',
    createdAt: now,
    updatedAt: now,
    ...overrides,
  };
}

function assertPostingBalancedAndIntCents(postings: Posting[]): void {
  assert.ok(postings.length >= 2);
  let dr = 0;
  let cr = 0;
  for (const p of postings) {
    assert.ok(Number.isInteger(p.amountCents), `Non-integer cents: ${p.amountCents}`);
    assert.ok(p.amountCents > 0, `Non-positive posting cents: ${p.amountCents}`);
    if (p.direction === 'debit') dr += p.amountCents;
    else cr += p.amountCents;
  }
  assert.equal(dr, cr, `Unbalanced postings: debit=${dr}, credit=${cr}`);
  validateBalancedEntry(postings);
}

describe('Stage 3B.4A — SMS Lending and Borrowing (Web TypeScript)', () => {
  let store: MockLocalStorage;
  const originalLocalStorage = (globalThis as { localStorage?: unknown }).localStorage;

  beforeEach(() => {
    store = new MockLocalStorage();
    (globalThis as { localStorage?: unknown }).localStorage = store;
  });

  afterEach(() => {
    (globalThis as { localStorage?: unknown }).localStorage = originalLocalStorage;
  });

  it('1. Direction-scoped classifications expose only applicable choices and reject cross-direction or unknown types', () => {
    assert.deepEqual(getAllowedSmsClassificationsForDirection('outgoing'), [
      'expense',
      'transfer',
      'lend',
      'repay_debt',
    ]);
    assert.deepEqual(getAllowedSmsClassificationsForDirection('incoming'), [
      'income',
      'transfer',
      'borrow',
      'collect_repayment',
    ]);
    assert.deepEqual(getAllowedSmsClassificationsForDirection('uncertain'), [
      'expense',
      'income',
      'transfer',
      'lend',
      'borrow',
      'repay_debt',
      'collect_repayment',
    ]);

    assert.equal(isClassificationAllowedForDirection('lend', 'outgoing'), true);
    assert.equal(isClassificationAllowedForDirection('repay_debt', 'outgoing'), true);
    assert.equal(isClassificationAllowedForDirection('borrow', 'outgoing'), false);
    assert.equal(isClassificationAllowedForDirection('collect_repayment', 'outgoing'), false);
    assert.equal(isClassificationAllowedForDirection('income', 'outgoing'), false);

    assert.equal(isClassificationAllowedForDirection('borrow', 'incoming'), true);
    assert.equal(isClassificationAllowedForDirection('collect_repayment', 'incoming'), true);
    assert.equal(isClassificationAllowedForDirection('lend', 'incoming'), false);
    assert.equal(isClassificationAllowedForDirection('repay_debt', 'incoming'), false);
    assert.equal(isClassificationAllowedForDirection('expense', 'incoming'), false);
    assert.equal(isClassificationAllowedForDirection('unknown', 'uncertain'), false);

    // Effective classification ignores mismatched reviewedClassification
    const mismatched = makeDraft({
      direction: 'outgoing',
      suggestedType: 'expense',
      reviewedClassification: 'borrow',
    });
    assert.equal(effectiveSmsDraftClassification(mismatched), 'expense');
  });

  it('2. SMS parser NEVER auto-infers or auto-posts lend/borrow from SMS wording and NEVER auto-assigns a person', () => {
    const fx = createFixture();
    const importOut = FinanceSmsService.importSmsMessages({
      rawMessages: [
        'Dear Customer, You have successfully transferred ETB 2,500.00 from account 1****5678 to account 1****9900 (Abebe Kebede loan). Your current balance is ETB 17,500.00. https://apps.cbe.com.et:100/?id=FT26326LEND01',
        'Dear Customer, You have received ETB 3,000.00 from account 1****2211 (Sara Tadesse borrowed cash) to your account 1****5678. Your current balance is ETB 20,500.00. https://apps.cbe.com.et:100/?id=FT26326BORROW02',
      ],
      receivedAtUtc: '2026-11-12T09:30:00.000Z',
      accounts: fx.accounts,
      categories: fx.categories,
      storage: store,
    });

    assert.equal(importOut.summary.importedCount, 2);
    const outDraft = importOut.drafts.find((d) => d.transactionReference === 'FT26326LEND01');
    const inDraft = importOut.drafts.find((d) => d.transactionReference === 'FT26326BORROW02');
    assert.ok(outDraft);
    assert.ok(inDraft);

    assert.equal(outDraft.status, 'needs_review');
    assert.equal(outDraft.suggestedType, 'expense');
    assert.equal(outDraft.reviewedClassification, undefined);
    assert.equal(outDraft.reviewedPartyId, undefined);

    assert.equal(inDraft.status, 'needs_review');
    assert.equal(inDraft.suggestedType, 'income');
    assert.equal(inDraft.reviewedClassification, undefined);
    assert.equal(inDraft.reviewedPartyId, undefined);

    // Sanity check direct parser on Telebirr wording mentioning loan
    const parsedDirect = parseFinancialSmsMessage(
      'You have transferred ETB 500.00 to Abebe Kebede loan (0911223344) on 12/11/2026 09:00:00. Your transaction number is TBLOAN99.',
      {
        accounts: fx.accounts,
        categories: fx.categories,
        receivedAtUtc: '2026-11-12T09:00:00.000Z',
      }
    );
    assert.equal(parsedDirect.kind, 'draft');
    assert.equal(parsedDirect.draft?.suggestedType, 'expense');
    assert.equal(parsedDirect.draft?.status, 'needs_review');
    assert.equal(parsedDirect.draft?.reviewedPartyId, undefined);
  });

  it('3. Outgoing SMS classified as Lend money requires explicit active person, creates receivable + balanced postings, keeps fee as personal expense, and preserves provenance', () => {
    const fx = createFixture();
    // Fee-inclusive SMS deduction: headline 1,000 ETB out of bank with 10 ETB fee included -> 990 ETB principal + 10 ETB fee
    const draft = makeDraft({
      id: 'sms-lend-fee-incl',
      provider: 'cbe',
      transactionReference: 'CBE-LEND-3B4A',
      suggestedType: 'expense',
      direction: 'outgoing',
      principalCents: 99000,
      serviceFeeCents: 1000,
      totalAmountCents: 100000,
      suggestedAccountId: 'acc-cbe',
      counterpartyName: 'Abebe Kebede',
      rawSmsText:
        'Your account 1****5678 has been debited with ETB 1,000.00 including service fee ETB 10.00. Ref CBE-LEND-3B4A.',
    });
    FinanceSmsService.saveDrafts([draft], store);

    // Fee-included breakdown preserves 990.00 ETB receivable principal + 10.00 ETB personal fee
    const reviewedFee = resolveReviewedFeeAndPrincipal({
      draft,
      reviewedFeeCents: 1000,
      feeIncludedInSmsAmount: true,
    });
    assert.equal(reviewedFee.principalCents, 99000);
    assert.equal(reviewedFee.feeCents, 1000);
    assert.equal(reviewedFee.totalOutflowCents, 100000);

    // Save review draft locally first (no ledger posting yet)
    const reviewSaved = FinanceSmsService.updateDraftReview({
      draftId: draft.id,
      reviewedClassification: 'lend',
      reviewedPartyId: 'party-abebe',
      reviewedDueDate: '2026-12-01',
      suggestedAccountId: 'acc-cbe',
      reviewedDescription: 'Lent cash to Abebe',
      storage: store,
    });
    assert.equal(reviewSaved.updatedDraft.status, 'needs_review');
    assert.equal(reviewSaved.updatedDraft.reviewedClassification, 'lend');
    assert.equal(reviewSaved.updatedDraft.reviewedPartyId, 'party-abebe');
    assert.equal(reviewSaved.updatedDraft.reviewedDueDate, '2026-12-01');

    const committed = FinanceSmsService.approveDraftAtomically({
      draftId: draft.id,
      finalClassification: 'lend',
      accountId: 'acc-cbe',
      partyId: 'party-abebe',
      dueDate: '2026-12-01',
      feeCategoryId: 'cat-fees',
      occurrenceDate: '2026-11-12',
      description: 'Lent cash to Abebe',
      accounts: fx.accounts,
      categories: fx.categories,
      parties: fx.parties,
      debts: [],
      allocations: [],
      entries: [],
      postings: [],
      simpleTransactions: [],
      savingsGoals: [],
      entryId: 'je-sms-lend-1',
      storage: store,
    });

    // Exactly 1 entry and 1 receivable debt created
    assert.equal(committed.entries.length, 1);
    assert.equal(committed.debts.length, 1);
    const entry = committed.entries[0];
    const debt = committed.debts[0];

    assert.equal(entry.id, 'je-sms-lend-1');
    assert.equal(entry.entryType, 'debt_issuance');
    assert.equal(entry.isVoided, false);

    assert.equal(debt.debtType, 'receivable');
    assert.equal(debt.partyId, 'party-abebe');
    assert.equal(debt.principalCents, 99000);
    assert.equal(debt.outstandingCents, 99000);
    assert.equal(debt.dueDate, '2026-12-01');
    assert.equal(debt.currencyCode, 'ETB');
    assert.equal(debt.sourceType, 'sms_lend');
    assert.equal(debt.sourceRef, draft.id);
    assert.equal(debt.originEntryId, entry.id);
    assert.ok(debt.notes?.includes('SMS Ref: CBE-LEND-3B4A'));

    // Fee NEVER added to receivable; fee posts strictly to user expense
    assertPostingBalancedAndIntCents(committed.postings);
    const receivablePosting = committed.postings.find(
      (p) => p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.receivable
    );
    const feePosting = committed.postings.find(
      (p) => p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.expense
    );
    const assetPosting = committed.postings.find((p) => p.accountId === 'acc-cbe');
    assert.equal(receivablePosting?.direction, 'debit');
    assert.equal(receivablePosting?.amountCents, 99000);
    assert.equal(feePosting?.direction, 'debit');
    assert.equal(feePosting?.amountCents, 1000);
    assert.equal(feePosting?.categoryId, 'cat-fees');
    assert.equal(assetPosting?.direction, 'credit');
    assert.equal(assetPosting?.amountCents, 100000);

    // Approved draft records provenance and debt/party links
    const approvedDraft = committed.drafts.find((d) => d.id === draft.id)!;
    assert.equal(approvedDraft.status, 'approved');
    assert.equal(approvedDraft.approvedEntryId, entry.id);
    assert.equal(approvedDraft.reviewedClassification, 'lend');
    assert.equal(approvedDraft.reviewedPartyId, 'party-abebe');
    assert.equal(approvedDraft.reviewedDebtId, debt.id);

    // People & Balances totals reflect 990.00 ETB owed to user (fee excluded)
    const peopleSummary = computePeopleBalances({
      parties: fx.parties,
      debts: committed.debts,
      entries: committed.entries,
      postings: committed.postings,
      allocations: committed.allocations,
      accounts: fx.accounts,
      asOfDateIso: '2026-11-12',
    });
    assert.equal(peopleSummary.grossReceivablesCents, 99000);
    assert.equal(peopleSummary.grossPayablesCents, 0);
    const abebeSummary = peopleSummary.people.find((p) => p.party.id === 'party-abebe');
    assert.equal(abebeSummary?.grossReceivablesCents, 99000);
    assert.equal(abebeSummary?.activeReceivableCount, 1);
  });

  it('4. Incoming SMS classified as Borrow money creates payable with exact principal, keeps optional bank fee as personal expense, and supports newly created person', () => {
    const fx = createFixture();
    // Simulate user creating a brand-new person via People workflow before approval
    const newLender: Party = {
      id: 'party-dawit-new',
      name: 'Dawit Bekele',
      phone: '0911998877',
      isArchived: false,
      createdAt: '2026-11-12T10:15:00.000Z',
    };
    const partiesWithNew = [...fx.parties, newLender];

    const borrowDraft = makeDraft({
      id: 'sms-borrow-1',
      provider: 'cbe',
      transactionReference: 'CBE-BORROW-3B4A',
      suggestedType: 'income',
      direction: 'incoming',
      principalCents: 200000,
      serviceFeeCents: 0,
      totalAmountCents: 200000,
      counterpartyName: 'Unknown Sender 8877',
      suggestedAccountId: 'acc-cbe',
      suggestedCategoryId: 'cat-salary',
      rawSmsText:
        'Your account 1****5678 has been credited with ETB 2,000.00 on 12/11/2026. Ref CBE-BORROW-3B4A.',
    });
    FinanceSmsService.saveDrafts([borrowDraft], store);

    const committed = FinanceSmsService.approveDraftAtomically({
      draftId: borrowDraft.id,
      finalClassification: 'borrow',
      accountId: 'acc-cbe',
      partyId: newLender.id,
      dueDate: '2026-12-20',
      feeCentsOverride: 500, // Optional user bank fee: 5.00 ETB (NEVER added to payable!)
      feeCategoryId: 'cat-fees',
      occurrenceDate: '2026-11-12',
      description: 'Borrowed rent bridge from Dawit',
      accounts: fx.accounts,
      categories: fx.categories,
      parties: partiesWithNew,
      debts: [],
      allocations: [],
      entries: [],
      postings: [],
      simpleTransactions: [],
      savingsGoals: [],
      entryId: 'je-sms-borrow-1',
      storage: store,
    });

    assert.equal(committed.entries.length, 1);
    assert.equal(committed.debts.length, 1);
    const entry = committed.entries[0];
    const debt = committed.debts[0];

    assert.equal(entry.entryType, 'debt_issuance');
    assert.equal(entry.isVoided, false);

    assert.equal(debt.debtType, 'payable');
    assert.equal(debt.partyId, newLender.id);
    assert.equal(debt.principalCents, 200000);
    assert.equal(debt.outstandingCents, 200000);
    assert.equal(debt.dueDate, '2026-12-20');
    assert.equal(debt.sourceType, 'sms_borrow');
    assert.equal(debt.sourceRef, borrowDraft.id);
    assert.equal(debt.originEntryId, entry.id);
    assert.ok(debt.notes?.includes('SMS Ref: CBE-BORROW-3B4A'));

    assertPostingBalancedAndIntCents(committed.postings);
    const payablePosting = committed.postings.find(
      (p) => p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.payable
    );
    const feePosting = committed.postings.find(
      (p) => p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.expense
    );
    assert.equal(payablePosting?.direction, 'credit');
    assert.equal(payablePosting?.amountCents, 200000);
    assert.equal(feePosting?.direction, 'debit');
    assert.equal(feePosting?.amountCents, 500);
    assert.equal(feePosting?.categoryId, 'cat-fees');

    const peopleSummary = computePeopleBalances({
      parties: partiesWithNew,
      debts: committed.debts,
      entries: committed.entries,
      postings: committed.postings,
      allocations: committed.allocations,
      accounts: fx.accounts,
      asOfDateIso: '2026-11-12',
    });
    assert.equal(peopleSummary.grossReceivablesCents, 0);
    assert.equal(peopleSummary.grossPayablesCents, 200000);
    const dawitSummary = peopleSummary.people.find((p) => p.party.id === newLender.id);
    assert.equal(dawitSummary?.grossPayablesCents, 200000);
    assert.equal(dawitSummary?.activePayableCount, 1);
  });

  it('5. Missing person, archived person, missing account, vault/non-ETB account fail cleanly without posting; retry succeeds without duplicate posting', () => {
    const fx = createFixture();
    const draft = makeDraft({
      id: 'sms-lend-retry',
      direction: 'outgoing',
      suggestedType: 'expense',
      suggestedAccountId: undefined,
      reviewedClassification: 'lend',
      principalCents: 65000,
      serviceFeeCents: 0,
      totalAmountCents: 65000,
    });
    FinanceSmsService.saveDrafts([draft], store);

    // Reconciliation flags both missing account & missing person for lend classification
    const issues = classifySmsDraftReviewIssues({
      draft,
      allDrafts: [draft],
      accounts: fx.accounts,
      parties: fx.parties,
      selectedClassification: 'lend',
      selectedAccountId: '',
      selectedPartyId: '',
    });
    assert.equal(issues.missingAccount, true);
    assert.equal(issues.missingPerson, true);
    assert.equal(issues.canQuickApprove, false);

    // 5a: Missing person -> throws & leaves zero ledger mutations
    assert.throws(
      () =>
        buildApprovedSmsLedgerEntry({
          draft,
          finalClassification: 'lend',
          accountId: 'acc-telebirr',
          occurrenceDate: '2026-11-12',
          description: 'Lend missing person',
          entryId: 'je-missing-person-domain',
          accounts: fx.accounts,
          categories: fx.categories,
          parties: fx.parties,
        }),
      /person|recipient/i
    );
    assert.throws(
      () =>
        FinanceSmsService.approveDraftAtomically({
          draftId: draft.id,
          finalClassification: 'lend',
          accountId: 'acc-telebirr',
          partyId: '',
          occurrenceDate: '2026-11-12',
          description: 'Lend missing person',
          accounts: fx.accounts,
          categories: fx.categories,
          parties: fx.parties,
          debts: [],
          allocations: [],
          entries: [],
          postings: [],
          simpleTransactions: [],
          savingsGoals: [],
          storage: store,
        }),
      DoubleEntryValidationError
    );

    // 5b: Archived person rejected
    assert.throws(
      () =>
        FinanceSmsService.approveDraftAtomically({
          draftId: draft.id,
          finalClassification: 'lend',
          accountId: 'acc-telebirr',
          partyId: 'party-archived',
          occurrenceDate: '2026-11-12',
          description: 'Lend archived person',
          accounts: fx.accounts,
          categories: fx.categories,
          parties: fx.parties,
          debts: [],
          allocations: [],
          entries: [],
          postings: [],
          simpleTransactions: [],
          savingsGoals: [],
          storage: store,
        }),
      DoubleEntryValidationError
    );

    // 5c: Missing account, vault account, and USD account rejected
    for (const badAccId of ['', 'acc-vault', 'acc-usd']) {
      assert.throws(() =>
        FinanceSmsService.approveDraftAtomically({
          draftId: draft.id,
          finalClassification: 'lend',
          accountId: badAccId,
          partyId: 'party-sara',
          occurrenceDate: '2026-11-12',
          description: 'Lend bad account',
          accounts: fx.accounts,
          categories: fx.categories,
          parties: fx.parties,
          debts: [],
          allocations: [],
          entries: [],
          postings: [],
          simpleTransactions: [],
          savingsGoals: [],
          storage: store,
        })
      );
    }

    // 5d: Simulate storage write failure mid-commit on `daywell_debts` -> atomic rollback -> clean retry
    store.failOnKey = 'daywell_debts';
    assert.throws(() =>
      FinanceSmsService.approveDraftAtomically({
        draftId: draft.id,
        finalClassification: 'lend',
        accountId: 'acc-telebirr',
        partyId: 'party-sara',
        occurrenceDate: '2026-11-12',
        description: 'Lend transient fail',
        accounts: fx.accounts,
        categories: fx.categories,
        parties: fx.parties,
        debts: [],
        allocations: [],
        entries: [],
        postings: [],
        simpleTransactions: [],
        savingsGoals: [],
        entryId: 'je-sms-retry-fail',
        storage: store,
      })
    );
    store.failOnKey = null;

    // Draft remains unapproved and no partial records remain in localStorage
    const afterRollbackDrafts = FinanceSmsService.loadDrafts({
      storage: store,
      skipRepair: true,
    });
    assert.equal(afterRollbackDrafts[0].status, 'needs_review');
    assert.equal(afterRollbackDrafts[0].approvedEntryId, undefined);
    assert.equal(store.getItem(FINANCE_SMS_PENDING_APPROVAL_KEY), null);
    assert.equal(JSON.parse(store.getItem('daywell_journal_entries') ?? '[]').length, 0);
    assert.equal(JSON.parse(store.getItem('daywell_debts') ?? '[]').length, 0);

    // Retry cleanly -> posts once without duplicates; second approval throws already-approved
    const retried = FinanceSmsService.approveDraftAtomically({
      draftId: draft.id,
      finalClassification: 'lend',
      accountId: 'acc-telebirr',
      partyId: 'party-sara',
      occurrenceDate: '2026-11-12',
      description: 'Lent to Sara',
      accounts: fx.accounts,
      categories: fx.categories,
      parties: fx.parties,
      debts: [],
      allocations: [],
      entries: [],
      postings: [],
      simpleTransactions: [],
      savingsGoals: [],
      entryId: 'je-sms-retry-ok',
      storage: store,
    });
    assert.equal(retried.entries.length, 1);
    assert.equal(retried.debts.length, 1);
    assert.equal(retried.drafts[0].status, 'approved');

    assert.throws(
      () =>
        FinanceSmsService.approveDraftAtomically({
          draftId: draft.id,
          finalClassification: 'lend',
          accountId: 'acc-telebirr',
          partyId: 'party-sara',
          occurrenceDate: '2026-11-12',
          description: 'Duplicate retry',
          accounts: fx.accounts,
          categories: fx.categories,
          parties: fx.parties,
          debts: retried.debts,
          allocations: retried.allocations,
          entries: retried.entries,
          postings: retried.postings,
          simpleTransactions: retried.simpleTransactions,
          savingsGoals: retried.savingsGoals,
          entryId: 'je-sms-retry-dup',
          storage: store,
        }),
      /already been approved/i
    );
  });

  it('6. Unified Transaction Presenter & UI surfaces present lend/borrow SMS transactions, SMS provenance, People & Balances links, void/restore & correction lineage', () => {
    const fx = createFixture();
    const lendDraft = makeDraft({
      id: 'sms-ui-lend',
      direction: 'outgoing',
      suggestedType: 'expense',
      principalCents: 100000,
      serviceFeeCents: 1000,
      totalAmountCents: 101000,
      suggestedAccountId: 'acc-cbe',
      counterpartyName: 'Abebe Kebede',
    });
    const borrowDraft = makeDraft({
      id: 'sms-ui-borrow',
      provider: 'cbe',
      direction: 'incoming',
      suggestedType: 'income',
      principalCents: 200000,
      serviceFeeCents: 0,
      totalAmountCents: 200000,
      suggestedAccountId: 'acc-cbe',
      counterpartyName: 'Sara Tadesse',
    });
    FinanceSmsService.saveDrafts([lendDraft, borrowDraft], store);

    const lendRes = FinanceSmsService.approveDraftAtomically({
      draftId: lendDraft.id,
      finalClassification: 'lend',
      accountId: 'acc-cbe',
      partyId: 'party-abebe',
      dueDate: '2026-12-01',
      feeCategoryId: 'cat-fees',
      occurrenceDate: '2026-11-12',
      description: 'Lent to Abebe',
      accounts: fx.accounts,
      categories: fx.categories,
      parties: fx.parties,
      debts: [],
      allocations: [],
      entries: [],
      postings: [],
      simpleTransactions: [],
      savingsGoals: [],
      entryId: 'je-ui-lend',
      storage: store,
    });
    const bothRes = FinanceSmsService.approveDraftAtomically({
      draftId: borrowDraft.id,
      finalClassification: 'borrow',
      accountId: 'acc-cbe',
      partyId: 'party-sara',
      feeCentsOverride: 250,
      feeCategoryId: 'cat-fees',
      occurrenceDate: '2026-11-12',
      description: 'Borrowed from Sara',
      accounts: fx.accounts,
      categories: fx.categories,
      parties: fx.parties,
      debts: lendRes.debts,
      allocations: lendRes.allocations,
      entries: lendRes.entries,
      postings: lendRes.postings,
      simpleTransactions: lendRes.simpleTransactions,
      savingsGoals: lendRes.savingsGoals,
      entryId: 'je-ui-borrow',
      storage: store,
    });

    const vms = presentUnifiedTransactions({
      accounts: fx.accounts,
      entries: bothRes.entries,
      postings: bothRes.postings,
      categories: fx.categories,
      parties: fx.parties,
      debts: bothRes.debts,
      allocations: bothRes.allocations,
      smsDrafts: bothRes.drafts,
    });
    const lendVm = vms.find((v) => v.entryId === 'je-ui-lend')!;
    const borrowVm = vms.find((v) => v.entryId === 'je-ui-borrow')!;

    assert.equal(lendVm.transactionType, 'lend');
    assert.equal(lendVm.partyId, 'party-abebe');
    assert.equal(lendVm.counterpartyName, 'Abebe Kebede');
    assert.equal(lendVm.principalCents, 100000);
    assert.equal(lendVm.feeCents, 1000);
    assert.equal(lendVm.smsContext?.draftId, 'sms-ui-lend');
    assert.equal(lendVm.canVoid, true);
    assert.equal(lendVm.canEdit, false);
    assert.equal(lendVm.canEditDebtInfo, true);

    assert.equal(borrowVm.transactionType, 'borrow');
    assert.equal(borrowVm.partyId, 'party-sara');
    assert.equal(borrowVm.counterpartyName, 'Sara Tadesse');
    assert.equal(borrowVm.principalCents, 200000);
    assert.equal(borrowVm.feeCents, 250);
    assert.equal(borrowVm.smsContext?.draftId, 'sms-ui-borrow');

    // Approved SMS resolution links both entries cleanly
    const resolvedLend = resolveApprovedSmsTransactions({
      draft: bothRes.drafts.find((d) => d.id === 'sms-ui-lend')!,
      accounts: fx.accounts,
      entries: bothRes.entries,
      postings: bothRes.postings,
      categories: fx.categories,
      parties: fx.parties,
      debts: bothRes.debts,
      allocations: bothRes.allocations,
      smsDrafts: bothRes.drafts,
    });
    assert.equal(resolvedLend.availableCount, 1);
    assert.equal(resolvedLend.portions[0]?.resolvedEntryId, 'je-ui-lend');
    assert.equal(resolvedLend.portions[0]?.vm?.entryId, 'je-ui-lend');

    // Void and restore remain preserved cleanly while retaining original SMS provenance
    const voided = voidJournalEntryGuardedV7({
      entryId: 'je-ui-lend',
      reason: 'Entered on wrong account',
      accounts: fx.accounts,
      entries: bothRes.entries,
      postings: bothRes.postings,
      debts: bothRes.debts,
      allocations: bothRes.allocations,
      commitments: [],
      commitmentSettlements: [],
      savingsGoals: bothRes.savingsGoals,
      simpleTransactions: bothRes.simpleTransactions,
    });
    assert.equal(voided.updatedDebts.find((d) => d.originEntryId === 'je-ui-lend')?.status, 'voided');
    const voidedVm = presentUnifiedTransaction({
      entryId: 'je-ui-lend',
      accounts: fx.accounts,
      entries: voided.updatedEntries,
      postings: bothRes.postings,
      categories: fx.categories,
      parties: fx.parties,
      debts: voided.updatedDebts,
      allocations: bothRes.allocations,
      smsDrafts: bothRes.drafts,
    });
    assert.equal(voidedVm?.status, 'voided');
    assert.equal(voidedVm?.canRestore, true);
    assert.equal(voidedVm?.smsContext?.draftId, 'sms-ui-lend');

    const restored = unvoidJournalEntryGuardedV7({
      entryId: 'je-ui-lend',
      accounts: fx.accounts,
      entries: voided.updatedEntries,
      postings: bothRes.postings,
      debts: voided.updatedDebts,
      allocations: bothRes.allocations,
      commitments: [],
      commitmentSettlements: [],
      savingsGoals: voided.updatedSavingsGoals,
      simpleTransactions: voided.updatedSimpleTransactions,
    });
    assert.equal(restored.updatedDebts.find((d) => d.originEntryId === 'je-ui-lend')?.status, 'active');
    const restoredVm = presentUnifiedTransaction({
      entryId: 'je-ui-lend',
      accounts: fx.accounts,
      entries: restored.updatedEntries,
      postings: bothRes.postings,
      categories: fx.categories,
      parties: fx.parties,
      debts: restored.updatedDebts,
      allocations: bothRes.allocations,
      smsDrafts: bothRes.drafts,
    });
    assert.equal(restoredVm?.status, 'active');
    assert.equal(restoredVm?.smsContext?.draftId, 'sms-ui-lend');

    // Transactions tab renders both ordinary lend/borrow records with clear person & fee lines
    const txHtml = renderToStaticMarkup(
      React.createElement(FinanceTransactionsTab, {
        entries: bothRes.entries,
        postings: bothRes.postings,
        accounts: fx.accounts,
        categories: fx.categories,
        parties: fx.parties,
        debts: bothRes.debts,
        allocations: bothRes.allocations,
        smsDrafts: bothRes.drafts,
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
        onRequestConfirm: () => {},
        onOpenPeopleBalances: () => {},
      } satisfies FinanceTransactionsTabProps)
    );
    assert.ok(txHtml.includes('Lent to Abebe'));
    assert.ok(txHtml.includes('Borrowed from Sara'));
    assert.ok(txHtml.includes('Your bank fee 10.00 ETB'));

    // Unified Transaction Detail Modal shows Borrow fee breakdown & Open in People & Balances & Open SMS Draft
    const borrowDetailHtml = renderToStaticMarkup(
      React.createElement(FinanceTransactionDetailModal, {
        isOpen: true,
        entryId: 'je-ui-borrow',
        onClose: () => {},
        accounts: fx.accounts,
        entries: bothRes.entries,
        postings: bothRes.postings,
        categories: fx.categories,
        parties: fx.parties,
        debts: bothRes.debts,
        allocations: bothRes.allocations,
        smsDrafts: bothRes.drafts,
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
        onRequestConfirm: () => {},
        onOpenPeopleBalances: () => {},
        onInspectSmsDraft: () => {},
      } satisfies FinanceTransactionDetailModalProps)
    );
    assert.ok(borrowDetailHtml.includes('Payable &amp; Bank Fee Breakdown'));
    assert.ok(borrowDetailHtml.includes('Your bank fee'));
    assert.ok(borrowDetailHtml.includes('Open in People &amp; Balances'));
    assert.ok(borrowDetailHtml.includes('Open SMS Draft'));

    // Draft Modal SSR: pending outgoing shows Lend money & never Borrow money; pending incoming shows Borrow money & never Lend money
    const pendingOut = makeDraft({
      id: 'sms-pending-out',
      direction: 'outgoing',
      suggestedType: 'expense',
      reviewedClassification: 'lend',
      suggestedAccountId: 'acc-telebirr',
    });
    const pendingIn = makeDraft({
      id: 'sms-pending-in',
      direction: 'incoming',
      suggestedType: 'income',
      reviewedClassification: 'borrow',
      suggestedAccountId: 'acc-cbe',
    });
    const outVm = presentSmsDraft({
      draft: pendingOut,
      accounts: fx.accounts,
      entries: [],
      postings: [],
      categories: fx.categories,
      parties: fx.parties,
    });
    const inVm = presentSmsDraft({
      draft: pendingIn,
      accounts: fx.accounts,
      entries: [],
      postings: [],
      categories: fx.categories,
      parties: fx.parties,
    });
    assert.equal(outVm.typeLabel, 'Lent Money');
    assert.equal(inVm.typeLabel, 'Borrowed Money');
    assert.equal(formatDraftSignedAmount(outVm), '-1,000.00 ETB');
    assert.equal(formatDraftSignedAmount(inVm), '+1,000.00 ETB');

    const modalPropsBase: FinanceSmsDraftsModalProps = {
      isOpen: true,
      drafts: [pendingOut, pendingIn],
      accounts: fx.accounts,
      categories: fx.categories,
      parties: fx.parties,
      entries: bothRes.entries,
      postings: bothRes.postings,
      debts: bothRes.debts,
      allocations: bothRes.allocations,
      onClose: () => {},
      onCreateParty: (name) => ({
        id: 'party-created',
        name,
        isArchived: false,
        createdAt: '2026-11-12T12:00:00.000Z',
      }),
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
    };

    const outDetailHtml = renderToStaticMarkup(
      React.createElement(FinanceSmsDraftsModal, {
        ...modalPropsBase,
        initialInspectDraftId: 'sms-pending-out',
      })
    );
    assert.ok(outDetailHtml.includes('SMS Draft Detail'));
    assert.ok(outDetailHtml.includes('Lend money'));

    const outEditHtml = renderToStaticMarkup(
      React.createElement(FinanceSmsDraftsModal, {
        ...modalPropsBase,
        drafts: [pendingOut],
        initialEditingDraftId: 'sms-pending-out',
      })
    );
    assert.ok(outEditHtml.includes('Ordinary expense'));
    assert.ok(outEditHtml.includes('Transfer'));
    assert.ok(outEditHtml.includes('Lend money'));
    assert.ok(outEditHtml.includes('Pay back debt'));
    assert.ok(outEditHtml.includes('+ New person'));
    assert.ok(outEditHtml.includes('Explicit selection required — SMS names are never auto-assigned.'));
    assert.ok(!outEditHtml.includes('Borrow money'));
    assert.ok(!outEditHtml.includes('Collect repayment'));

    const inEditHtml = renderToStaticMarkup(
      React.createElement(FinanceSmsDraftsModal, {
        ...modalPropsBase,
        drafts: [pendingIn],
        initialEditingDraftId: 'sms-pending-in',
      })
    );
    assert.ok(inEditHtml.includes('Ordinary income'));
    assert.ok(inEditHtml.includes('Transfer'));
    assert.ok(inEditHtml.includes('Borrow money'));
    assert.ok(inEditHtml.includes('Collect repayment'));
    assert.ok(inEditHtml.includes('+ New person'));
    assert.ok(inEditHtml.includes('Your bank fee (ETB · optional, never added to debt)'));
    assert.ok(!inEditHtml.includes('Lend money'));
    assert.ok(!inEditHtml.includes('Pay back debt'));
  });

  it('7. Preserves ordinary expense, income, transfer, matched pending transfer exclusion, and Stage 3B.3 split approval', () => {
    const fx = createFixture();
    const expDraft = makeDraft({
      id: 'sms-ord-exp',
      direction: 'outgoing',
      suggestedType: 'expense',
      principalCents: 45000,
      serviceFeeCents: 0,
      totalAmountCents: 45000,
      suggestedAccountId: 'acc-telebirr',
      suggestedCategoryId: 'cat-food',
    });
    const incDraft = makeDraft({
      id: 'sms-ord-inc',
      provider: 'cbe',
      direction: 'incoming',
      suggestedType: 'income',
      principalCents: 120000,
      serviceFeeCents: 0,
      totalAmountCents: 120000,
      suggestedAccountId: 'acc-cbe',
      suggestedCategoryId: 'cat-salary',
    });
    const xferOut = makeDraft({
      id: 'sms-xfer-out',
      provider: 'cbe',
      direction: 'outgoing',
      suggestedType: 'transfer',
      principalCents: 80000,
      serviceFeeCents: 150,
      totalAmountCents: 80150,
      suggestedAccountId: 'acc-cbe',
      reviewedDestinationAccountId: 'acc-telebirr',
      counterpartyName: 'Telebirr',
    });
    const xferIn = makeDraft({
      id: 'sms-xfer-in',
      provider: 'telebirr',
      direction: 'incoming',
      suggestedType: 'income',
      principalCents: 80000,
      serviceFeeCents: 0,
      totalAmountCents: 80000,
      suggestedAccountId: 'acc-telebirr',
      counterpartyName: 'CBE Transfer',
    });
    const splitDraft = makeDraft({
      id: 'sms-split-exp',
      direction: 'outgoing',
      suggestedType: 'expense',
      principalCents: 50000,
      serviceFeeCents: 0,
      totalAmountCents: 50000,
      suggestedAccountId: 'acc-telebirr',
      suggestedCategoryId: 'cat-food',
    });

    // Matched pending transfer pairing skips debt-classified drafts
    const debtClassifiedPairCandidate = { ...xferOut, reviewedClassification: 'lend' as const };
    const ignoredPairs = buildMatchedPendingTransferPairs({
      drafts: [debtClassifiedPairCandidate, xferIn],
      accounts: fx.accounts,
    });
    assert.equal(ignoredPairs.pairs.length, 0);

    const activePairs = buildMatchedPendingTransferPairs({
      drafts: [xferOut, xferIn],
      accounts: fx.accounts,
    });
    assert.equal(activePairs.pairs.length, 1);

    // Ordinary expense
    const expBuilt = buildApprovedSmsLedgerEntry({
      draft: expDraft,
      finalClassification: 'expense',
      accountId: 'acc-telebirr',
      categoryId: 'cat-food',
      occurrenceDate: '2026-11-12',
      description: 'Groceries',
      entryId: 'je-ord-exp',
      accounts: fx.accounts,
      categories: fx.categories,
    });
    assert.equal(expBuilt.entry.entryType, 'standard');
    assert.equal(expBuilt.debts.length, 0);
    assertPostingBalancedAndIntCents(expBuilt.postings);

    // Ordinary income
    const incBuilt = buildApprovedSmsLedgerEntry({
      draft: incDraft,
      finalClassification: 'income',
      accountId: 'acc-cbe',
      categoryId: 'cat-salary',
      occurrenceDate: '2026-11-12',
      description: 'Bonus',
      entryId: 'je-ord-inc',
      accounts: fx.accounts,
      categories: fx.categories,
    });
    assert.equal(incBuilt.entry.entryType, 'standard');
    assert.equal(incBuilt.debts.length, 0);
    assertPostingBalancedAndIntCents(incBuilt.postings);

    // Ordinary transfer
    const xferBuilt = buildApprovedSmsLedgerEntry({
      draft: xferOut,
      finalClassification: 'transfer',
      accountId: 'acc-cbe',
      destinationAccountId: 'acc-telebirr',
      feeCategoryId: 'cat-fees',
      occurrenceDate: '2026-11-12',
      description: 'CBE to Telebirr',
      entryId: 'je-ord-xfer',
      accounts: fx.accounts,
      categories: fx.categories,
    });
    assert.equal(xferBuilt.entry.entryType, 'transfer');
    assert.equal(xferBuilt.debts.length, 0);
    assertPostingBalancedAndIntCents(xferBuilt.postings);

    // Stage 3B.3 split approval remains intact
    const splitBuilt = buildApprovedSmsLedgerEntry({
      draft: splitDraft,
      finalClassification: 'expense',
      accountId: 'acc-telebirr',
      occurrenceDate: '2026-11-12',
      description: 'Split dinner',
      splitAllocations: [
        { id: 'sp-1', type: 'personal_expense', amountCents: 20000, categoryId: 'cat-food' },
        { id: 'sp-2', type: 'receivable', amountCents: 30000, partyId: 'party-abebe' },
      ],
      entryId: 'je-split-root',
      accounts: fx.accounts,
      categories: fx.categories,
      parties: fx.parties,
    });
    assert.equal(splitBuilt.entries.length, 2);
    assert.equal(splitBuilt.debts.length, 1);
    assert.equal(splitBuilt.debts[0].principalCents, 30000);
    for (const e of splitBuilt.entries) {
      assertPostingBalancedAndIntCents(splitBuilt.postings.filter((p) => p.entryId === e.id));
    }

    // Also verify buildDirectExpense compatibility for existing UI state check
    const manual = buildDirectExpense({
      id: 'je-manual',
      assetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 1000,
      occurrenceDate: '2026-11-12',
      movementDate: '2026-11-12',
      description: 'Snack',
    });
    assertPostingBalancedAndIntCents(manual.postings);

    // Zero hardcoded hex literals across modified Web Finance components
    const hexRegex = /#[0-9a-fA-F]{3,8}\b/;
    for (const rel of [
      'src/components/finance/FinanceSmsDraftsModal.tsx',
      'src/components/finance/FinanceTransactionDetailModal.tsx',
      'src/components/DaywellFinanceModule.tsx',
    ]) {
      const content = fs.readFileSync(path.join(REPO_ROOT, rel), 'utf8');
      assert.equal(hexRegex.test(content), false, `Found hardcoded hex in ${rel}`);
    }
    assert.equal(FINANCE_SMS_DRAFTS_STORAGE_KEY, 'daywell_finance_sms_drafts');
  });
});
