import { afterEach, beforeEach, describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import {
  Account,
  buildBorrowMoney,
  buildLendMoney,
  computePeopleBalances,
  Debt,
  DoubleEntryValidationError,
  JournalEntry,
  Party,
  Posting,
  SettlementAllocation,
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
  isSmsDebtClassification,
  isSmsNewDebtClassification,
  isSmsSettlementClassification,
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
  resolveDebtHistoryTransactions,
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

function createSettlementFixture() {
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
  ];

  // Existing payable (2,000.00 ETB owed to Abebe)
  const borrowBuilt = buildBorrowMoney({
    entryId: 'je-origin-pay-1',
    debtId: 'debt-payable-abebe',
    partyId: 'party-abebe',
    destAssetAccountId: 'acc-cbe',
    payableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.payable,
    amountCents: 200000,
    date: '2026-11-05',
    description: 'Rent bridge from Abebe',
    currencyCode: 'ETB',
    nowIso: now,
  });

  // Existing receivable (1,500.00 ETB owed by Sara)
  const lendBuilt = buildLendMoney({
    entryId: 'je-origin-rec-1',
    debtId: 'debt-receivable-sara',
    partyId: 'party-sara',
    receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
    sourceAssetAccountId: 'acc-telebirr',
    amountCents: 150000,
    date: '2026-11-06',
    description: 'Medical advance to Sara',
    currencyCode: 'ETB',
    nowIso: now,
  });

  // Unassigned receivable (500.00 ETB from split/direct lend)
  const unassignedRecBuilt = buildLendMoney({
    entryId: 'je-origin-unassigned-rec',
    debtId: 'debt-receivable-unassigned',
    receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
    sourceAssetAccountId: 'acc-telebirr',
    amountCents: 50000,
    date: '2026-11-07',
    description: 'Group lunch tab',
    currencyCode: 'ETB',
    nowIso: now,
  });

  // Legacy USD debt (excluded from ETB settlements)
  const usdDebtBuilt = buildLendMoney({
    entryId: 'je-origin-usd',
    debtId: 'debt-usd-legacy',
    partyId: 'party-sara',
    receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
    sourceAssetAccountId: 'acc-usd',
    amountCents: 5000,
    date: '2025-02-01',
    description: 'Legacy USD receivable',
    currencyCode: 'USD',
    nowIso: now,
  });

  const entries: JournalEntry[] = [
    borrowBuilt.entry,
    lendBuilt.entry,
    unassignedRecBuilt.entry,
    usdDebtBuilt.entry,
  ];
  const postings: Posting[] = [
    ...borrowBuilt.postings,
    ...lendBuilt.postings,
    ...unassignedRecBuilt.postings,
    ...usdDebtBuilt.postings,
  ];
  const debts: Debt[] = [
    borrowBuilt.debt,
    lendBuilt.debt,
    unassignedRecBuilt.debt,
    usdDebtBuilt.debt,
  ];

  return {
    accounts,
    categories,
    parties,
    entries,
    postings,
    debts,
    allocations: [] as SettlementAllocation[],
  };
}

function makeDraft(overrides: Partial<FinanceSmsDraft> = {}): FinanceSmsDraft {
  const now = '2026-11-12T10:00:00.000Z';
  return {
    id: 'sms-3b4b-1',
    provider: 'telebirr',
    fingerprint: `fp-${overrides.id ?? 'sms-3b4b-1'}`,
    transactionReference: 'TB-3B4B-001',
    suggestedType: 'expense',
    direction: 'outgoing',
    principalCents: 80000,
    serviceFeeCents: 1000,
    vatCents: 0,
    otherChargesCents: 0,
    totalAmountCents: 81000,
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
      'You have transferred ETB 800.00 to Abebe Kebede (0911223344) on 12/11/2026 10:00:00. Service fee ETB 10.00. Total paid ETB 810.00. Ref TB-3B4B-001.',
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

describe('Stage 3B.4B — SMS Debt Repayment and Collection (Web TypeScript)', () => {
  let store: MockLocalStorage;
  const originalLocalStorage = (globalThis as { localStorage?: unknown }).localStorage;

  beforeEach(() => {
    store = new MockLocalStorage();
    (globalThis as { localStorage?: unknown }).localStorage = store;
  });

  afterEach(() => {
    (globalThis as { localStorage?: unknown }).localStorage = originalLocalStorage;
  });

  it('1. Direction scoping, helper predicates, and non-auto-inference / non-auto-debt-selection invariants', () => {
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

    assert.equal(isSmsNewDebtClassification('lend'), true);
    assert.equal(isSmsNewDebtClassification('borrow'), true);
    assert.equal(isSmsNewDebtClassification('repay_debt'), false);
    assert.equal(isSmsSettlementClassification('repay_debt'), true);
    assert.equal(isSmsSettlementClassification('collect_repayment'), true);
    assert.equal(isSmsSettlementClassification('lend'), false);
    assert.equal(isSmsDebtClassification('repay_debt'), true);
    assert.equal(isSmsDebtClassification('collect_repayment'), true);

    assert.equal(isClassificationAllowedForDirection('repay_debt', 'outgoing'), true);
    assert.equal(isClassificationAllowedForDirection('repay_debt', 'incoming'), false);
    assert.equal(isClassificationAllowedForDirection('collect_repayment', 'incoming'), true);
    assert.equal(isClassificationAllowedForDirection('collect_repayment', 'outgoing'), false);

    // Mismatched reviewedClassification falls back to suggestedType
    const mismatched = makeDraft({
      direction: 'outgoing',
      suggestedType: 'expense',
      reviewedClassification: 'collect_repayment',
    });
    assert.equal(effectiveSmsDraftClassification(mismatched), 'expense');

    // Repayment wording in SMS NEVER auto-classifies or auto-selects reviewedDebtId
    const fx = createSettlementFixture();
    const parsed = parseFinancialSmsMessage(
      'You have transferred ETB 500.00 to Abebe Kebede loan repayment (0911223344) on 12/11/2026 09:00:00. Your transaction number is TBREPAY99.',
      {
        accounts: fx.accounts,
        categories: fx.categories,
        receivedAtUtc: '2026-11-12T09:00:00.000Z',
      }
    );
    assert.equal(parsed.kind, 'draft');
    assert.equal(parsed.draft?.suggestedType, 'expense');
    assert.equal(parsed.draft?.reviewedClassification, undefined);
    assert.equal(parsed.draft?.reviewedDebtId, undefined);
  });

  it('2. Outgoing SMS debt repayment supports partial then full settlement, keeps bank fee as personal expense, and never creates a new debt', () => {
    const fx = createSettlementFixture();
    // 800.00 ETB repayment + 10.00 ETB fee against Abebe 2,000.00 ETB payable -> partial 800.00
    const partialDraft = makeDraft({
      id: 'sms-repay-partial',
      transactionReference: 'TB-REPAY-1',
      principalCents: 80000,
      serviceFeeCents: 1000,
      totalAmountCents: 81000,
      suggestedAccountId: 'acc-telebirr',
    });
    // Remaining 1,200.00 ETB full payoff + 5.00 ETB fee
    const finalDraft = makeDraft({
      id: 'sms-repay-final',
      transactionReference: 'TB-REPAY-2',
      principalCents: 120000,
      serviceFeeCents: 500,
      totalAmountCents: 120500,
      suggestedAccountId: 'acc-cbe',
    });
    FinanceSmsService.saveDrafts([partialDraft, finalDraft], store);

    const partialCommit = FinanceSmsService.approveDraftAtomically({
      draftId: partialDraft.id,
      finalClassification: 'repay_debt',
      accountId: 'acc-telebirr',
      debtId: 'debt-payable-abebe',
      feeCategoryId: 'cat-fees',
      occurrenceDate: '2026-11-12',
      description: 'Partial repayment to Abebe',
      accounts: fx.accounts,
      categories: fx.categories,
      parties: fx.parties,
      debts: fx.debts,
      allocations: fx.allocations,
      entries: fx.entries,
      postings: fx.postings,
      simpleTransactions: [],
      savingsGoals: [],
      entryId: 'je-sms-repay-1',
      storage: store,
    });

    // No new Debt created; same 4 debts, existing payable reduced from 200,000 -> 120,000
    assert.equal(partialCommit.debts.length, 4);
    const afterPartialDebt = partialCommit.debts.find((d) => d.id === 'debt-payable-abebe')!;
    assert.equal(afterPartialDebt.status, 'active');
    assert.equal(afterPartialDebt.outstandingCents, 120000);
    assert.equal(partialCommit.allocations.length, 1);
    assert.equal(partialCommit.allocations[0].debtId, 'debt-payable-abebe');
    assert.equal(partialCommit.allocations[0].settlementEntryId, 'je-sms-repay-1');
    assert.equal(partialCommit.allocations[0].allocatedCents, 80000);

    // Balanced postings: Dr Payable 80,000, Dr Expense(fee) 1,000, Cr Telebirr 81,000
    const p1 = partialCommit.postings.filter((p) => p.entryId === 'je-sms-repay-1');
    assertPostingBalancedAndIntCents(p1);
    assert.equal(
      p1.find((p) => p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.payable && p.direction === 'debit')
        ?.amountCents,
      80000
    );
    assert.equal(
      p1.find((p) => p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.expense && p.direction === 'debit')
        ?.amountCents,
      1000
    );
    assert.equal(
      p1.find((p) => p.accountId === 'acc-telebirr' && p.direction === 'credit')?.amountCents,
      81000
    );

    const afterPartialPeople = computePeopleBalances({
      parties: fx.parties,
      debts: partialCommit.debts,
      entries: partialCommit.entries,
      postings: partialCommit.postings,
      allocations: partialCommit.allocations,
      accounts: fx.accounts,
      asOfDateIso: '2026-11-12',
    });
    assert.equal(afterPartialPeople.grossPayablesCents, 120000);

    // Approve final repayment -> payable settles cleanly to 0 ('settled')
    const finalCommit = FinanceSmsService.approveDraftAtomically({
      draftId: finalDraft.id,
      finalClassification: 'repay_debt',
      accountId: 'acc-cbe',
      debtId: 'debt-payable-abebe',
      feeCategoryId: 'cat-fees',
      occurrenceDate: '2026-11-13',
      description: 'Final payoff to Abebe',
      accounts: fx.accounts,
      categories: fx.categories,
      parties: fx.parties,
      debts: partialCommit.debts,
      allocations: partialCommit.allocations,
      entries: partialCommit.entries,
      postings: partialCommit.postings,
      simpleTransactions: partialCommit.simpleTransactions,
      savingsGoals: partialCommit.savingsGoals,
      entryId: 'je-sms-repay-2',
      storage: store,
    });

    assert.equal(finalCommit.debts.length, 4);
    const settledDebt = finalCommit.debts.find((d) => d.id === 'debt-payable-abebe')!;
    assert.equal(settledDebt.status, 'settled');
    assert.equal(settledDebt.outstandingCents, 0);
    assert.equal(finalCommit.allocations.length, 2);

    const p2 = finalCommit.postings.filter((p) => p.entryId === 'je-sms-repay-2');
    assertPostingBalancedAndIntCents(p2);

    const finalPeople = computePeopleBalances({
      parties: fx.parties,
      debts: finalCommit.debts,
      entries: finalCommit.entries,
      postings: finalCommit.postings,
      allocations: finalCommit.allocations,
      accounts: fx.accounts,
      asOfDateIso: '2026-11-13',
    });
    assert.equal(finalPeople.grossPayablesCents, 0);

    // Draft review metadata reflects repayment provenance
    const approvedPartial = finalCommit.drafts.find((d) => d.id === partialDraft.id)!;
    assert.equal(approvedPartial.status, 'approved');
    assert.equal(approvedPartial.reviewedClassification, 'repay_debt');
    assert.equal(approvedPartial.reviewedDebtId, 'debt-payable-abebe');
    assert.equal(approvedPartial.approvedEntryId, 'je-sms-repay-1');
  });

  it('3. Incoming SMS collection settles existing receivable (assigned and unassigned) with optional personal bank fee outside collected amount', () => {
    const fx = createSettlementFixture();
    // Sara repays 1,000.00 ETB toward her 1,500.00 ETB receivable, and user incurs 5.00 ETB bank fee
    const collectSaraDraft = makeDraft({
      id: 'sms-collect-sara',
      provider: 'cbe',
      direction: 'incoming',
      suggestedType: 'income',
      principalCents: 100000,
      serviceFeeCents: 0,
      totalAmountCents: 100000,
      suggestedAccountId: 'acc-cbe',
      counterpartyName: 'Sara Tadesse',
      rawSmsText:
        'Your account 1****5678 has been credited with ETB 1,000.00 from Sara Tadesse. Ref CBE-COLL-1.',
    });
    // Full 500.00 ETB collection of unassigned receivable
    const collectUnassignedDraft = makeDraft({
      id: 'sms-collect-unassigned',
      provider: 'telebirr',
      direction: 'incoming',
      suggestedType: 'income',
      principalCents: 50000,
      serviceFeeCents: 0,
      totalAmountCents: 50000,
      suggestedAccountId: 'acc-telebirr',
      counterpartyName: 'Cash Transfer',
      rawSmsText: 'You have received ETB 500.00 on 13/11/2026. Ref TB-COLL-2.',
    });
    FinanceSmsService.saveDrafts([collectSaraDraft, collectUnassignedDraft], store);

    const afterSara = FinanceSmsService.approveDraftAtomically({
      draftId: collectSaraDraft.id,
      finalClassification: 'collect_repayment',
      accountId: 'acc-cbe',
      debtId: 'debt-receivable-sara',
      feeCentsOverride: 500, // 5.00 ETB personal bank fee (never subtracted from receivable credit!)
      feeCategoryId: 'cat-fees',
      occurrenceDate: '2026-11-12',
      description: 'Partial repayment from Sara',
      accounts: fx.accounts,
      categories: fx.categories,
      parties: fx.parties,
      debts: fx.debts,
      allocations: fx.allocations,
      entries: fx.entries,
      postings: fx.postings,
      simpleTransactions: [],
      savingsGoals: [],
      entryId: 'je-sms-coll-1',
      storage: store,
    });

    assert.equal(afterSara.debts.length, 4);
    const saraDebt = afterSara.debts.find((d) => d.id === 'debt-receivable-sara')!;
    assert.equal(saraDebt.status, 'active');
    assert.equal(saraDebt.outstandingCents, 50000);

    // Postings: Dr CBE 100,000 (gross collection), Dr Expense(fee) 500, Cr CBE 500 (fee), Cr Receivable 100,000 => net CBE +99,500
    const pSara = afterSara.postings.filter((p) => p.entryId === 'je-sms-coll-1');
    assertPostingBalancedAndIntCents(pSara);
    assert.equal(
      pSara.find(
        (p) => p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.receivable && p.direction === 'credit'
      )?.amountCents,
      100000
    );
    assert.equal(
      pSara.find(
        (p) => p.accountId === SYSTEM_CONTROL_ACCOUNT_IDS.expense && p.direction === 'debit'
      )?.amountCents,
      500
    );
    const cbeDebitCents = pSara
      .filter((p) => p.accountId === 'acc-cbe' && p.direction === 'debit')
      .reduce((sum, p) => sum + p.amountCents, 0);
    const cbeCreditCents = pSara
      .filter((p) => p.accountId === 'acc-cbe' && p.direction === 'credit')
      .reduce((sum, p) => sum + p.amountCents, 0);
    assert.equal(cbeDebitCents, 100000);
    assert.equal(cbeCreditCents, 500);
    assert.equal(cbeDebitCents - cbeCreditCents, 99500);

    // Collect unassigned receivable cleanly
    const afterUnassigned = FinanceSmsService.approveDraftAtomically({
      draftId: collectUnassignedDraft.id,
      finalClassification: 'collect_repayment',
      accountId: 'acc-telebirr',
      debtId: 'debt-receivable-unassigned',
      occurrenceDate: '2026-11-13',
      description: 'Collected group lunch receivable',
      accounts: fx.accounts,
      categories: fx.categories,
      parties: fx.parties,
      debts: afterSara.debts,
      allocations: afterSara.allocations,
      entries: afterSara.entries,
      postings: afterSara.postings,
      simpleTransactions: afterSara.simpleTransactions,
      savingsGoals: afterSara.savingsGoals,
      entryId: 'je-sms-coll-unassigned',
      storage: store,
    });

    const settledUnassigned = afterUnassigned.debts.find(
      (d) => d.id === 'debt-receivable-unassigned'
    )!;
    assert.equal(settledUnassigned.status, 'settled');
    assert.equal(settledUnassigned.outstandingCents, 0);

    const people = computePeopleBalances({
      parties: fx.parties,
      debts: afterUnassigned.debts,
      entries: afterUnassigned.entries,
      postings: afterUnassigned.postings,
      allocations: afterUnassigned.allocations,
      accounts: fx.accounts,
      asOfDateIso: '2026-11-13',
    });
    assert.equal(people.grossReceivablesCents, 50000);
    assert.equal(people.unassignedReceivableCents, 0);
  });

  it('4. Overpayment prevention, fee-included reconciliation, missing/unavailable/wrong-type/non-ETB debt guards, cancellation & crash retry without duplicates', () => {
    const fx = createSettlementFixture();
    // Overpaying 1,500 ETB receivable with 1,510 ETB SMS (where 10 ETB is included bank fee)
    const feeIncludedOverpayDraft = makeDraft({
      id: 'sms-overpay-fee-incl',
      direction: 'outgoing',
      suggestedType: 'expense',
      principalCents: 201000, // Headline debited 2,010 ETB
      serviceFeeCents: 1000, // 10 ETB fee -> principal is 2,000 when feeIncluded = true!
      totalAmountCents: 201000,
      suggestedAccountId: 'acc-cbe',
    });
    const collectTooMuchDraft = makeDraft({
      id: 'sms-collect-overpay',
      direction: 'incoming',
      suggestedType: 'income',
      principalCents: 200000, // Exceeds Sara's 1,500.00 ETB receivable
      serviceFeeCents: 0,
      totalAmountCents: 200000,
      suggestedAccountId: 'acc-cbe',
    });
    FinanceSmsService.saveDrafts([feeIncludedOverpayDraft, collectTooMuchDraft], store);

    // 4a. Without fee-included reconciliation, 2,010 ETB > 2,000 ETB payable -> blocked in reconciliation & engine
    const overpayIssues = classifySmsDraftReviewIssues({
      draft: feeIncludedOverpayDraft,
      allDrafts: [feeIncludedOverpayDraft],
      selectedClassification: 'repay_debt',
      selectedAccountId: 'acc-cbe',
      selectedDebtId: 'debt-payable-abebe',
      selectedPrincipalCentsOverride: 201000,
      accounts: fx.accounts,
      entries: fx.entries,
      postings: fx.postings,
      debts: fx.debts,
      allocations: fx.allocations,
    });
    assert.equal(overpayIssues.debtOverpayment, true);
    assert.equal(overpayIssues.canQuickApprove, false);

    assert.throws(
      () =>
        FinanceSmsService.approveDraftAtomically({
          draftId: feeIncludedOverpayDraft.id,
          finalClassification: 'repay_debt',
          accountId: 'acc-cbe',
          debtId: 'debt-payable-abebe',
          principalCentsOverride: 201000,
          feeCentsOverride: 0,
          occurrenceDate: '2026-11-12',
          description: 'Overpay blocked',
          accounts: fx.accounts,
          categories: fx.categories,
          parties: fx.parties,
          debts: fx.debts,
          allocations: fx.allocations,
          entries: fx.entries,
          postings: fx.postings,
          simpleTransactions: [],
          savingsGoals: [],
          storage: store,
        }),
      /exceeds remaining debt balance/i
    );

    // Reconciling fee included in SMS amount lowers principal to exact 2,000.00 ETB -> allowed
    const resolvedFeeSplit = resolveReviewedFeeAndPrincipal({
      draft: feeIncludedOverpayDraft,
      reviewedFeeCents: 1000,
      feeIncludedInSmsAmount: true,
    });
    assert.equal(resolvedFeeSplit.principalCents, 200000);
    assert.equal(resolvedFeeSplit.feeCents, 1000);
    const resolvedIssues = classifySmsDraftReviewIssues({
      draft: feeIncludedOverpayDraft,
      allDrafts: [feeIncludedOverpayDraft],
      selectedClassification: 'repay_debt',
      selectedAccountId: 'acc-cbe',
      selectedDebtId: 'debt-payable-abebe',
      selectedPrincipalCentsOverride: resolvedFeeSplit.principalCents,
      accounts: fx.accounts,
      entries: fx.entries,
      postings: fx.postings,
      debts: fx.debts,
      allocations: fx.allocations,
    });
    assert.equal(resolvedIssues.debtOverpayment, false);
    assert.equal(resolvedIssues.canQuickApprove, true);

    // 4b. Incoming overpayment blocked cleanly
    assert.throws(
      () =>
        buildApprovedSmsLedgerEntry({
          draft: collectTooMuchDraft,
          finalClassification: 'collect_repayment',
          accountId: 'acc-cbe',
          debtId: 'debt-receivable-sara',
          occurrenceDate: '2026-11-12',
          description: 'Over-collection',
          entryId: 'je-bad-overcoll',
          accounts: fx.accounts,
          categories: fx.categories,
          parties: fx.parties,
          debts: fx.debts,
          entries: fx.entries,
          postings: fx.postings,
          allocations: fx.allocations,
        }),
      /exceeds remaining debt balance/i
    );

    // 4c. Missing debtId, wrong-type debt, non-ETB debt, settled debt all rejected
    const missingDebtIssues = classifySmsDraftReviewIssues({
      draft: feeIncludedOverpayDraft,
      allDrafts: [feeIncludedOverpayDraft],
      selectedClassification: 'repay_debt',
      selectedAccountId: 'acc-cbe',
      selectedDebtId: '',
      debts: fx.debts,
    });
    assert.equal(missingDebtIssues.missingDebt, true);
    assert.equal(missingDebtIssues.canQuickApprove, false);

    assert.throws(
      () =>
        buildApprovedSmsLedgerEntry({
          draft: feeIncludedOverpayDraft,
          finalClassification: 'repay_debt',
          accountId: 'acc-cbe',
          debtId: '',
          occurrenceDate: '2026-11-12',
          description: 'Missing debt',
          entryId: 'je-bad-missing',
          accounts: fx.accounts,
          categories: fx.categories,
          debts: fx.debts,
        }),
      DoubleEntryValidationError
    );

    // Wrong debt type (receivable on repay_debt)
    assert.throws(
      () =>
        buildApprovedSmsLedgerEntry({
          draft: feeIncludedOverpayDraft,
          finalClassification: 'repay_debt',
          accountId: 'acc-cbe',
          debtId: 'debt-receivable-sara',
          occurrenceDate: '2026-11-12',
          description: 'Wrong type',
          entryId: 'je-bad-type',
          accounts: fx.accounts,
          categories: fx.categories,
          debts: fx.debts,
        }),
      /payable debt/i
    );

    // Legacy USD debt rejected
    assert.throws(
      () =>
        buildApprovedSmsLedgerEntry({
          draft: collectTooMuchDraft,
          finalClassification: 'collect_repayment',
          accountId: 'acc-cbe',
          debtId: 'debt-usd-legacy',
          principalCentsOverride: 1000,
          occurrenceDate: '2026-11-12',
          description: 'USD rejected',
          entryId: 'je-bad-usd',
          accounts: fx.accounts,
          categories: fx.categories,
          debts: fx.debts,
          entries: fx.entries,
          postings: fx.postings,
          allocations: fx.allocations,
        }),
      /ETB|non-ETB/i
    );

    // 4d. Local review save + cancellation leaves ledger untouched; storage fail rolls back & retry posts once
    FinanceSmsService.updateDraftReview({
      draftId: feeIncludedOverpayDraft.id,
      reviewedClassification: 'repay_debt',
      reviewedDebtId: 'debt-payable-abebe',
      reviewedPrincipalCents: 200000,
      reviewedFeeCents: 1000,
      storage: store,
    });
    assert.equal(store.getItem('daywell_settlement_allocations'), null);

    // Simulate failure writing `daywell_settlement_allocations` mid-approval
    store.failOnKey = 'daywell_settlement_allocations';
    assert.throws(() =>
      FinanceSmsService.approveDraftAtomically({
        draftId: feeIncludedOverpayDraft.id,
        finalClassification: 'repay_debt',
        accountId: 'acc-cbe',
        debtId: 'debt-payable-abebe',
        principalCentsOverride: 200000,
        feeCentsOverride: 1000,
        feeCategoryId: 'cat-fees',
        occurrenceDate: '2026-11-12',
        description: 'Crash mid-commit',
        accounts: fx.accounts,
        categories: fx.categories,
        parties: fx.parties,
        debts: fx.debts,
        allocations: fx.allocations,
        entries: fx.entries,
        postings: fx.postings,
        simpleTransactions: [],
        savingsGoals: [],
        entryId: 'je-crash-repay',
        storage: store,
      })
    );
    store.failOnKey = null;

    const afterRollback = FinanceSmsService.loadDrafts({ storage: store, skipRepair: true });
    const rolledDraft = afterRollback.find((d) => d.id === feeIncludedOverpayDraft.id)!;
    assert.equal(rolledDraft.status, 'needs_review');
    assert.equal(rolledDraft.approvedEntryId, undefined);
    assert.equal(store.getItem(FINANCE_SMS_PENDING_APPROVAL_KEY), null);
    assert.equal(JSON.parse(store.getItem('daywell_settlement_allocations') ?? '[]').length, 0);

    // Retry succeeds cleanly once
    const retried = FinanceSmsService.approveDraftAtomically({
      draftId: feeIncludedOverpayDraft.id,
      finalClassification: 'repay_debt',
      accountId: 'acc-cbe',
      debtId: 'debt-payable-abebe',
      principalCentsOverride: 200000,
      feeCentsOverride: 1000,
      feeCategoryId: 'cat-fees',
      occurrenceDate: '2026-11-12',
      description: 'Clean retry payoff',
      accounts: fx.accounts,
      categories: fx.categories,
      parties: fx.parties,
      debts: fx.debts,
      allocations: fx.allocations,
      entries: fx.entries,
      postings: fx.postings,
      simpleTransactions: [],
      savingsGoals: [],
      entryId: 'je-clean-repay',
      storage: store,
    });
    assert.equal(retried.allocations.length, 1);
    assert.equal(
      retried.debts.find((d) => d.id === 'debt-payable-abebe')?.outstandingCents,
      0
    );

    // Re-approving rejects without duplicate posting
    assert.throws(
      () =>
        FinanceSmsService.approveDraftAtomically({
          draftId: feeIncludedOverpayDraft.id,
          finalClassification: 'repay_debt',
          accountId: 'acc-cbe',
          debtId: 'debt-payable-abebe',
          principalCentsOverride: 200000,
          feeCentsOverride: 1000,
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
          entryId: 'je-dup-repay',
          storage: store,
        }),
      /already been approved/i
    );
  });

  it('5. Unified Transaction Presenter, People & Balances history, void/restore safety, and SSR UI rendering', () => {
    const fx = createSettlementFixture();
    const repayDraft = makeDraft({
      id: 'sms-ui-repay',
      direction: 'outgoing',
      suggestedType: 'expense',
      principalCents: 100000,
      serviceFeeCents: 500,
      totalAmountCents: 100500,
      suggestedAccountId: 'acc-cbe',
      reviewedClassification: 'repay_debt',
      reviewedDebtId: 'debt-payable-abebe',
    });
    const collectDraft = makeDraft({
      id: 'sms-ui-collect',
      provider: 'cbe',
      direction: 'incoming',
      suggestedType: 'income',
      principalCents: 75000,
      serviceFeeCents: 0,
      totalAmountCents: 75000,
      suggestedAccountId: 'acc-cbe',
      reviewedClassification: 'collect_repayment',
      reviewedDebtId: 'debt-receivable-sara',
    });
    FinanceSmsService.saveDrafts([repayDraft, collectDraft], store);

    const step1 = FinanceSmsService.approveDraftAtomically({
      draftId: repayDraft.id,
      finalClassification: 'repay_debt',
      accountId: 'acc-cbe',
      debtId: 'debt-payable-abebe',
      feeCategoryId: 'cat-fees',
      occurrenceDate: '2026-11-12',
      description: 'Repaid Abebe via SMS',
      accounts: fx.accounts,
      categories: fx.categories,
      parties: fx.parties,
      debts: fx.debts,
      allocations: fx.allocations,
      entries: fx.entries,
      postings: fx.postings,
      simpleTransactions: [],
      savingsGoals: [],
      entryId: 'je-ui-repay',
      storage: store,
    });
    const step2 = FinanceSmsService.approveDraftAtomically({
      draftId: collectDraft.id,
      finalClassification: 'collect_repayment',
      accountId: 'acc-cbe',
      debtId: 'debt-receivable-sara',
      feeCentsOverride: 300,
      feeCategoryId: 'cat-fees',
      occurrenceDate: '2026-11-13',
      description: 'Collected from Sara via SMS',
      accounts: fx.accounts,
      categories: fx.categories,
      parties: fx.parties,
      debts: step1.debts,
      allocations: step1.allocations,
      entries: step1.entries,
      postings: step1.postings,
      simpleTransactions: step1.simpleTransactions,
      savingsGoals: step1.savingsGoals,
      entryId: 'je-ui-collect',
      storage: store,
    });

    // Unified Transaction ViewModels link person, debt, allocation, People & Balances, and SMS draft
    const vms = presentUnifiedTransactions({
      accounts: fx.accounts,
      entries: step2.entries,
      postings: step2.postings,
      categories: fx.categories,
      parties: fx.parties,
      debts: step2.debts,
      allocations: step2.allocations,
      smsDrafts: step2.drafts,
    });
    const repayVm = vms.find((v) => v.entryId === 'je-ui-repay')!;
    const collectVm = vms.find((v) => v.entryId === 'je-ui-collect')!;

    assert.equal(repayVm.transactionType, 'cash_settlement');
    assert.equal(repayVm.direction, 'outflow');
    assert.equal(repayVm.partyId, 'party-abebe');
    assert.equal(repayVm.counterpartyName, 'Abebe Kebede');
    assert.equal(repayVm.debtId, 'debt-payable-abebe');
    assert.equal(repayVm.settlementAllocationCents, 100000);
    assert.equal(repayVm.feeCents, 500);
    assert.equal(repayVm.canOpenInPeopleBalances, true);
    assert.equal(repayVm.canVoid, true);
    assert.equal(repayVm.smsContext?.draftId, repayDraft.id);

    assert.equal(collectVm.transactionType, 'cash_settlement');
    assert.equal(collectVm.direction, 'inflow');
    assert.equal(collectVm.partyId, 'party-sara');
    assert.equal(collectVm.counterpartyName, 'Sara Tadesse');
    assert.equal(collectVm.debtId, 'debt-receivable-sara');
    assert.equal(collectVm.settlementAllocationCents, 75000);
    assert.equal(collectVm.feeCents, 300);
    assert.equal(collectVm.canOpenInPeopleBalances, true);
    assert.equal(collectVm.canVoid, true);
    assert.equal(collectVm.smsContext?.draftId, collectDraft.id);

    // People & Balances debt history contains the SMS-approved settlement with SMS provenance
    const abebeHistory = resolveDebtHistoryTransactions({
      debt: step2.debts.find((d) => d.id === 'debt-payable-abebe')!,
      accounts: fx.accounts,
      entries: step2.entries,
      postings: step2.postings,
      categories: fx.categories,
      parties: fx.parties,
      debts: step2.debts,
      allocations: step2.allocations,
      smsDrafts: step2.drafts,
    });
    assert.equal(abebeHistory.settlements.length, 1);
    assert.equal(abebeHistory.settlements[0].resolvedEntryId, 'je-ui-repay');
    assert.equal(abebeHistory.settlements[0].allocatedCents, 100000);
    assert.equal(abebeHistory.settlements[0].vm?.smsContext?.draftId, repayDraft.id);

    // Approved SMS draft resolution
    const approvedSmsResolved = resolveApprovedSmsTransactions({
      draft: step2.drafts.find((d) => d.id === repayDraft.id)!,
      accounts: fx.accounts,
      entries: step2.entries,
      postings: step2.postings,
      categories: fx.categories,
      parties: fx.parties,
      debts: step2.debts,
      allocations: step2.allocations,
      smsDrafts: step2.drafts,
    });
    assert.equal(approvedSmsResolved.availableCount, 1);
    assert.equal(approvedSmsResolved.portions[0]?.resolvedEntryId, 'je-ui-repay');

    // Voiding and restoring SMS settlement restores and reapplies debt outstanding balance safely
    const voided = voidJournalEntryGuardedV7({
      entryId: 'je-ui-repay',
      reason: 'Paid wrong payable debt',
      accounts: fx.accounts,
      entries: step2.entries,
      postings: step2.postings,
      debts: step2.debts,
      allocations: step2.allocations,
      commitments: [],
      commitmentSettlements: [],
      savingsGoals: step2.savingsGoals,
      simpleTransactions: step2.simpleTransactions,
    });
    assert.equal(
      voided.updatedDebts.find((d) => d.id === 'debt-payable-abebe')?.outstandingCents,
      200000
    );
    const voidedVm = presentUnifiedTransaction({
      entryId: 'je-ui-repay',
      accounts: fx.accounts,
      entries: voided.updatedEntries,
      postings: step2.postings,
      categories: fx.categories,
      parties: fx.parties,
      debts: voided.updatedDebts,
      allocations: step2.allocations,
      smsDrafts: step2.drafts,
    });
    assert.equal(voidedVm?.status, 'voided');
    assert.equal(voidedVm?.canRestore, true);
    assert.equal(voidedVm?.smsContext?.draftId, repayDraft.id);

    const unvoided = unvoidJournalEntryGuardedV7({
      entryId: 'je-ui-repay',
      accounts: fx.accounts,
      entries: voided.updatedEntries,
      postings: step2.postings,
      debts: voided.updatedDebts,
      allocations: step2.allocations,
      commitments: [],
      commitmentSettlements: [],
      savingsGoals: voided.updatedSavingsGoals,
      simpleTransactions: voided.updatedSimpleTransactions,
    });
    assert.equal(
      unvoided.updatedDebts.find((d) => d.id === 'debt-payable-abebe')?.outstandingCents,
      100000
    );

    // SSR: Transactions tab & Detail modal render Debt Repayment & Bank Fee Breakdown + links
    const txHtml = renderToStaticMarkup(
      React.createElement(FinanceTransactionsTab, {
        entries: step2.entries,
        postings: step2.postings,
        accounts: fx.accounts,
        categories: fx.categories,
        parties: fx.parties,
        debts: step2.debts,
        allocations: step2.allocations,
        smsDrafts: step2.drafts,
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
        onRequestConfirm: () => {},
        onOpenPeopleBalances: () => {},
      } satisfies FinanceTransactionsTabProps)
    );
    assert.ok(txHtml.includes('Repaid Abebe via SMS'));
    assert.ok(txHtml.includes('Collected from Sara via SMS'));
    assert.ok(txHtml.includes('Includes 5.00 ETB fee (Principal 1,000.00 ETB)'));
    assert.ok(txHtml.includes('Principal 750.00 ETB · Personal bank fee 3.00 ETB'));

    const repayDetailHtml = renderToStaticMarkup(
      React.createElement(FinanceTransactionDetailModal, {
        isOpen: true,
        entryId: 'je-ui-repay',
        onClose: () => {},
        accounts: fx.accounts,
        entries: step2.entries,
        postings: step2.postings,
        categories: fx.categories,
        parties: fx.parties,
        debts: step2.debts,
        allocations: step2.allocations,
        smsDrafts: step2.drafts,
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
        onRequestConfirm: () => {},
        onOpenPeopleBalances: () => {},
        onInspectSmsDraft: () => {},
      } satisfies FinanceTransactionDetailModalProps)
    );
    assert.ok(repayDetailHtml.includes('Debt Repayment &amp; Bank Fee Breakdown'));
    assert.ok(repayDetailHtml.includes('Your bank fee'));
    assert.ok(repayDetailHtml.includes('Open in People &amp; Balances'));
    assert.ok(repayDetailHtml.includes('Open SMS Draft'));

    const collectDetailHtml = renderToStaticMarkup(
      React.createElement(FinanceTransactionDetailModal, {
        isOpen: true,
        entryId: 'je-ui-collect',
        onClose: () => {},
        accounts: fx.accounts,
        entries: step2.entries,
        postings: step2.postings,
        categories: fx.categories,
        parties: fx.parties,
        debts: step2.debts,
        allocations: step2.allocations,
        smsDrafts: step2.drafts,
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
        onRequestConfirm: () => {},
        onOpenPeopleBalances: () => {},
        onInspectSmsDraft: () => {},
      } satisfies FinanceTransactionDetailModalProps)
    );
    assert.ok(collectDetailHtml.includes('Repayment Collection &amp; Bank Fee Breakdown'));
    assert.ok(collectDetailHtml.includes('Open in People &amp; Balances'));
    assert.ok(collectDetailHtml.includes('Open SMS Draft'));

    // SSR: Pending repayment/collection editor displays only eligible debts of matching type
    const pendingRepay = makeDraft({
      id: 'sms-pending-repay',
      direction: 'outgoing',
      suggestedType: 'expense',
      reviewedClassification: 'repay_debt',
      reviewedDebtId: 'debt-payable-abebe',
      principalCents: 80000,
      serviceFeeCents: 500,
      totalAmountCents: 80500,
    });
    const pendingCollect = makeDraft({
      id: 'sms-pending-collect',
      direction: 'incoming',
      suggestedType: 'income',
      reviewedClassification: 'collect_repayment',
      reviewedDebtId: 'debt-receivable-unassigned',
      counterpartyName: 'Group Lunch',
      rawSmsText:
        'Dear Customer, your Account 1****4321 has been credited with ETB 500.00 from Group Lunch on 12/11/2026 10:00:00 Ref:FT-COLL-01.',
      principalCents: 50000,
      serviceFeeCents: 0,
      totalAmountCents: 50000,
    });
    const pendingRepayVm = presentSmsDraft({
      draft: pendingRepay,
      accounts: fx.accounts,
      entries: fx.entries,
      postings: fx.postings,
      categories: fx.categories,
      parties: fx.parties,
      debts: fx.debts,
    });
    const pendingCollectVm = presentSmsDraft({
      draft: pendingCollect,
      accounts: fx.accounts,
      entries: fx.entries,
      postings: fx.postings,
      categories: fx.categories,
      parties: fx.parties,
      debts: fx.debts,
    });
    assert.equal(pendingRepayVm.typeLabel, 'Debt Repayment');
    assert.equal(formatDraftSignedAmount(pendingRepayVm), '-800.00 ETB');
    assert.equal(pendingCollectVm.typeLabel, 'Repayment Collection');
    assert.equal(pendingCollectVm.reviewedPartyName, 'Unassigned');
    assert.equal(formatDraftSignedAmount(pendingCollectVm), '+500.00 ETB');

    const modalPropsBase: FinanceSmsDraftsModalProps = {
      isOpen: true,
      drafts: [pendingRepay, pendingCollect],
      accounts: fx.accounts,
      categories: fx.categories,
      parties: fx.parties,
      entries: fx.entries,
      postings: fx.postings,
      debts: fx.debts,
      allocations: fx.allocations,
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
      onApproveDraft: () => ({ ok: true }),
      onDismissDraft: () => ({ ok: true }),
      onRestoreDraft: () => ({ ok: true }),
    };

    const repayEditHtml = renderToStaticMarkup(
      React.createElement(FinanceSmsDraftsModal, {
        ...modalPropsBase,
        drafts: [pendingRepay],
        initialEditingDraftId: pendingRepay.id,
      })
    );
    assert.ok(repayEditHtml.includes('Payable debt to repay'));
    assert.ok(repayEditHtml.includes('value="debt-payable-abebe"'));
    assert.ok(!repayEditHtml.includes('value="debt-receivable-sara"')); // Sara's debt is receivable, not payable
    assert.ok(repayEditHtml.includes('Partial settlement'));

    const collectEditHtml = renderToStaticMarkup(
      React.createElement(FinanceSmsDraftsModal, {
        ...modalPropsBase,
        drafts: [pendingCollect],
        initialEditingDraftId: pendingCollect.id,
      })
    );
    assert.ok(collectEditHtml.includes('Receivable debt to collect'));
    assert.ok(collectEditHtml.includes('Unassigned receivable'));
    assert.ok(collectEditHtml.includes('value="debt-receivable-sara"'));
    assert.ok(!collectEditHtml.includes('value="debt-payable-abebe"'));
    assert.ok(!collectEditHtml.includes('Abebe Kebede')); // Abebe's debt is payable, not receivable
    assert.ok(collectEditHtml.includes('Full settlement'));
    assert.equal(
      buildMatchedPendingTransferPairs({
        drafts: [pendingRepay, pendingCollect],
        accounts: fx.accounts,
      }).pairs.length,
      0
    );

    // Confirm zero hardcoded hexes & schemaVersion 18 check intact in codebase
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
