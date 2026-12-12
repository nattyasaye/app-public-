import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import {
  Account,
  buildBorrowMoney,
  buildDebtSettlement,
  buildDirectExpense,
  buildDirectIncome,
  buildLendMoney,
  buildMultiAllocationSplitExpense,
  buildNonCashDebtSettlement,
  buildTransfer,
  Debt,
  JournalEntry,
  Party,
  Posting,
  SettlementAllocation,
  TransactionCategory,
} from './doubleEntryFinance';
import {
  correctJournalEntryV7,
  recordExpenseRefundV7,
} from './financeV7Engine';
import { buildApprovedSmsLedgerEntry, FinanceSmsDraft } from './financeSms';
import { SYSTEM_CONTROL_ACCOUNT_IDS } from './sharedFoundation';
import {
  FinanceTransactionsTab,
  FinanceTransactionsTabProps,
} from '../components/finance/FinanceTransactionsTab';

const REPO_ROOT = process.cwd();

function createUiFixture() {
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
      id: SYSTEM_CONTROL_ACCOUNT_IDS.legacyOffset,
      name: 'Legacy Clearing',
      type: 'equity',
      subType: 'legacy_clearing',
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
    {
      id: 'acc-cash',
      name: 'Cash Pocket',
      type: 'asset',
      subType: 'cash',
      currencyCode: 'ETB',
      openingBalanceCents: 300000,
      openingBalanceDate: '2026-11-01',
      isArchived: false,
      isSystem: false,
      createdAt: now,
    },
    {
      id: 'acc-usd',
      name: 'USD Savings',
      type: 'asset',
      subType: 'bank',
      currencyCode: 'USD',
      openingBalanceCents: 50000,
      openingBalanceDate: '2026-11-01',
      isArchived: false,
      isSystem: false,
      createdAt: now,
    },
  ];

  const categories: TransactionCategory[] = [
    { id: 'cat-food', name: 'Food & Dining', type: 'expense', colorHex: '#1B4D3E', isArchived: false },
    { id: 'cat-transport', name: 'Transport', type: 'expense', colorHex: '#2563EB', isArchived: false },
    { id: 'cat-fees', name: 'Financial Fees', type: 'expense', colorHex: '#64748B', isArchived: false },
    { id: 'cat-salary', name: 'Salary', type: 'income', colorHex: '#0F766E', isArchived: false },
  ];

  const parties: Party[] = [
    { id: 'party-sara', name: 'Sara Tadesse', partyType: 'person', phone: '+251911223344', isArchived: false, createdAt: now },
    { id: 'party-dawit', name: 'Dawit Bekele', partyType: 'person', phone: '+251922334455', isArchived: false, createdAt: now },
  ];

  return { accounts, categories, parties, now };
}

function makeSmsDraft(overrides: Partial<FinanceSmsDraft> = {}): FinanceSmsDraft {
  const now = '2026-11-12T09:00:00.000Z';
  return {
    id: 'sms-draft-1',
    provider: 'telebirr',
    fingerprint: 'fp-sms-1',
    transactionReference: 'TB-REF-200',
    receiptUrl: 'https://telebirr.example/receipt/TB-REF-200',
    suggestedType: 'expense',
    direction: 'outgoing',
    principalCents: 20000,
    serviceFeeCents: 100,
    vatCents: 0,
    otherChargesCents: 0,
    totalAmountCents: 20100,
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
    rawSmsText: 'You have transferred ETB 200.00. Service fee ETB 1.00. Total paid ETB 201.00.',
    createdAt: now,
    updatedAt: now,
    ...overrides,
  };
}

function renderTab(props: Partial<FinanceTransactionsTabProps> & Pick<FinanceTransactionsTabProps, 'accounts' | 'categories' | 'entries' | 'postings'>): string {
  return renderToStaticMarkup(
    React.createElement(FinanceTransactionsTab, {
      onOpenComposer: () => {},
      onVoidEntry: () => ({ ok: true }),
      onRestoreEntry: () => ({ ok: true }),
      onRefundExpense: () => ({ ok: true }),
      onOpenPeopleBalances: () => {},
      onAssignDebtParty: () => ({ ok: true }),
      onCreateParty: (name) => ({
        id: 'party-new',
        name,
        partyType: 'person',
        isArchived: false,
        createdAt: '2026-11-12T00:00:00Z',
      }),
      onSettleDebt: () => ({ ok: true }),
      onUpdateDebtMetadata: () => ({ ok: true }),
      onRequestConfirm: () => {},
      ...props,
    })
  );
}

describe('Daywell Finance Stage 2C — Unified Transaction Rows & Detail Experience (Web)', () => {
  it('1. renders ordinary expense & income rows + detail Sections A, B, D, E with collapsed Accounting details', () => {
    const f = createUiFixture();
    const expBuilt = buildDirectExpense({
      id: 'je-exp-1',
      assetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 100000,
      feeCents: 1500,
      feeExpenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      feeCategoryId: 'cat-fees',
      occurrenceDate: '2026-11-10',
      movementDate: '2026-11-10',
      description: 'Weekly groceries',
    });
    const incBuilt = buildDirectIncome({
      id: 'je-inc-1',
      assetAccountId: 'acc-cbe',
      incomeAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.income,
      categoryId: 'cat-salary',
      amountCents: 2500000,
      occurrenceDate: '2026-11-11',
      movementDate: '2026-11-11',
      description: 'Monthly Salary',
    });

    const expHtml = renderTab({
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries: [expBuilt.entry, incBuilt.entry],
      postings: [...expBuilt.postings, ...incBuilt.postings],
      initialInspectEntryId: 'je-exp-1',
    });

    // List & Detail Summary
    assert.ok(expHtml.includes('Weekly groceries'));
    assert.ok(expHtml.includes('-1,015.00 ETB'));
    assert.ok(expHtml.includes('Includes 15.00 ETB fee'));
    assert.ok(expHtml.includes('Principal 1,000.00 ETB'));
    assert.ok(expHtml.includes('Food &amp; Dining'));
    assert.ok(expHtml.includes('Monthly Salary'));
    assert.ok(expHtml.includes('+25,000.00 ETB'));

    // Detail Sections A, B, D, E
    assert.ok(expHtml.includes('Money Out'));
    assert.ok(expHtml.includes('Transaction information'));
    assert.ok(expHtml.includes('Transaction fee'));
    assert.ok(expHtml.includes('15.00 ETB (Financial Fees)'));
    assert.ok(expHtml.includes('Refund Expense'));
    assert.ok(expHtml.includes('Edit / Replace'));
    assert.ok(expHtml.includes('Void Entry'));

    // Accounting details is collapsed by default (<details ...> without open)
    assert.ok(expHtml.includes('Accounting details'));
    assert.ok(!/<details[^>]*\bopen\b[^>]*>[^]*?Accounting details/.test(expHtml));
    // Unused sections omitted cleanly
    assert.ok(!expHtml.includes('Original payment &amp; split context'));
    assert.ok(!expHtml.includes('Debt principal'));

    // Income detail omits refund & fee breakdown
    const incHtml = renderTab({
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries: [expBuilt.entry, incBuilt.entry],
      postings: [...expBuilt.postings, ...incBuilt.postings],
      initialInspectEntryId: 'je-inc-1',
    });
    assert.ok(incHtml.includes('Money In'));
    assert.ok(incHtml.includes('+25,000.00 ETB'));
    assert.ok(!incHtml.includes('Refund Expense'));
    assert.ok(!incHtml.includes('Transaction fee'));
  });

  it('2. renders transfer rows and detail with endpoints, omitted Category, and separate transfer fee', () => {
    const f = createUiFixture();
    const trfBuilt = buildTransfer({
      id: 'je-trf-1',
      fromAssetAccountId: 'acc-cbe',
      toAssetAccountId: 'acc-telebirr',
      amountCents: 100000,
      date: '2026-11-10',
      description: 'Top up Telebirr',
      transferFeeCents: 500,
      feeExpenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      feeCategoryId: 'cat-fees',
    });

    const html = renderTab({
      accounts: f.accounts,
      categories: f.categories,
      entries: [trfBuilt.entry],
      postings: trfBuilt.postings,
      initialInspectEntryId: 'je-trf-1',
    });

    assert.ok(html.includes('CBE Main → Telebirr Wallet'));
    assert.ok(html.includes('1,000.00 ETB'));
    assert.ok(html.includes('Internal Transfer'));
    assert.ok(html.includes('From account'));
    assert.ok(html.includes('To account'));
    assert.ok(html.includes('Includes 5.00 ETB fee'));
    assert.ok(html.includes('Destination credited 1,000.00 ETB + Fees 5.00 ETB = Source debited 1,005.00 ETB.'));
    // Transfer detail does not force an expense Category row
    const modalSlice = html.slice(html.indexOf('role="dialog"'));
    assert.ok(!modalSlice.includes('>Category<'));
    assert.ok(!modalSlice.includes('Refund Expense'));
  });

  it('3. renders expense refunds and partially refunded expenses cleanly', () => {
    const f = createUiFixture();
    const expBuilt = buildDirectExpense({
      id: 'je-exp-ref-orig',
      assetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 20000,
      feeCents: 100,
      feeExpenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      feeCategoryId: 'cat-fees',
      occurrenceDate: '2026-11-10',
      movementDate: '2026-11-10',
      description: 'Groceries order',
    });
    const refundBuilt = recordExpenseRefundV7({
      refundEntryId: 'je-ref-1',
      originalEntryId: 'je-exp-ref-orig',
      refundAccountId: 'acc-cbe',
      refundCents: 8000,
      refundDateIso: '2026-11-12',
      note: 'Returned coffee beans',
      entries: [expBuilt.entry],
      postings: expBuilt.postings,
      accounts: f.accounts,
    });

    const origHtml = renderTab({
      accounts: f.accounts,
      categories: f.categories,
      entries: [expBuilt.entry, refundBuilt.entry],
      postings: [...expBuilt.postings, ...refundBuilt.postings],
      initialInspectEntryId: 'je-exp-ref-orig',
    });
    assert.ok(origHtml.includes('Partial Refund'));
    assert.ok(origHtml.includes('Refunded so far: 80.00 ETB of 200.00 ETB principal (120.00 ETB remaining refundable; excludes 1.00 ETB fee).'));

    const refHtml = renderTab({
      accounts: f.accounts,
      categories: f.categories,
      entries: [expBuilt.entry, refundBuilt.entry],
      postings: [...expBuilt.postings, ...refundBuilt.postings],
      initialInspectEntryId: 'je-ref-1',
    });
    assert.ok(refHtml.includes('Expense Refund'));
    assert.ok(refHtml.includes('+80.00 ETB'));
    assert.ok(refHtml.includes('Refund'));
  });

  it('4. renders lend, borrow, cash settlement, and non-cash settlement with synthesized meaningful titles and debt actions', () => {
    const f = createUiFixture();
    const lendBuilt = buildLendMoney({
      entryId: 'je-lend-1',
      debtId: 'debt-lend-1',
      partyId: 'party-sara',
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      sourceAssetAccountId: 'acc-cbe',
      amountCents: 50000,
      feeCents: 300,
      feeExpenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      feeCategoryId: 'cat-fees',
      date: '2026-11-10',
      dueDate: '2026-12-10',
      description: 'Debt',
    });
    const cashSettle = buildDebtSettlement({
      settlementEntryId: 'je-settle-1',
      debt: lendBuilt.debt,
      settlementAccountId: 'acc-telebirr',
      debtAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      allocatedPrincipalCents: 20000,
      interestCents: 500,
      interestAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.income,
      feeCents: 100,
      feeAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      feeCategoryId: 'cat-fees',
      settlementDate: '2026-11-11',
      description: 'Settlement',
    });
    const borrowBuilt = buildBorrowMoney({
      entryId: 'je-borrow-1',
      debtId: 'debt-borrow-1',
      partyId: 'party-dawit',
      destAssetAccountId: 'acc-cash',
      payableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.payable,
      amountCents: 30000,
      date: '2026-11-10',
      description: 'Debt',
    });
    const nonCashSettle = buildNonCashDebtSettlement({
      settlementEntryId: 'je-noncash-1',
      debt: borrowBuilt.debt,
      allocatedPrincipalCents: 10000,
      settlementDate: '2026-11-12',
      description: 'Settlement',
    });

    const lendHtml = renderTab({
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries: [lendBuilt.entry, cashSettle.entry, borrowBuilt.entry, nonCashSettle.entry],
      postings: [
        ...lendBuilt.postings,
        ...cashSettle.postings,
        ...borrowBuilt.postings,
        ...nonCashSettle.postings,
      ],
      debts: [cashSettle.updatedDebt, nonCashSettle.updatedDebt],
      allocations: [cashSettle.allocation, nonCashSettle.allocation],
      initialInspectEntryId: 'je-lend-1',
    });

    // Meaningful synthesized titles replace generic 'Debt'/'Settlement'
    assert.ok(lendHtml.includes('Lent to Sara Tadesse'));
    assert.ok(lendHtml.includes('Repayment from Sara Tadesse'));
    assert.ok(lendHtml.includes('Borrowed from Dawit Bekele'));
    assert.ok(lendHtml.includes('Non-cash settlement with Dawit Bekele'));

    // Detail Section B + D for Lend
    assert.ok(lendHtml.includes('Lent Money'));
    assert.ok(lendHtml.includes('Sara Tadesse'));
    assert.ok(lendHtml.includes('Debt principal'));
    assert.ok(lendHtml.includes('500.00 ETB'));
    assert.ok(lendHtml.includes('Outstanding balance'));
    assert.ok(lendHtml.includes('300.00 ETB'));
    assert.ok(lendHtml.includes('Due date'));
    assert.ok(lendHtml.includes('Your bank fee'));
    assert.ok(lendHtml.includes('3.00 ETB'));
    assert.ok(lendHtml.includes('Open in People &amp; Balances'));
    assert.ok(lendHtml.includes('Settle'));
    assert.ok(lendHtml.includes('Edit Debt Information'));
  });

  it('5. renders manual split expense and SMS split (200 ETB + 1 ETB fee -> 80 ETB unassigned friend + 120 ETB personal) without fee inflation', () => {
    const f = createUiFixture();

    const manualSplit = buildMultiAllocationSplitExpense({
      entryId: 'je-man-split-1',
      paidAssetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      expectedTotalPrincipalCents: 10000,
      occurrenceDate: '2026-11-11',
      description: 'Team lunch',
      allocations: [
        { id: 'ma-1', type: 'personal_expense', amountCents: 6000, categoryId: 'cat-food', description: 'My plate' },
        { id: 'ma-2', type: 'receivable', amountCents: 4000, partyId: 'party-sara', description: 'Sara plate' },
      ],
    });

    const smsDraft = makeSmsDraft({
      id: 'sms-200-fee',
      principalCents: 20000,
      serviceFeeCents: 100,
      totalAmountCents: 20100,
    });
    const smsBuilt = buildApprovedSmsLedgerEntry({
      draft: smsDraft,
      entryId: 'je-sms-200',
      finalType: 'expense',
      accountId: 'acc-telebirr',
      occurrenceDate: '2026-11-12',
      description: 'Tomoca split bill',
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      splitAllocations: [
        {
          id: 'sp-personal',
          type: 'personal_expense',
          amountCents: 12100,
          categoryId: 'cat-food',
          description: 'My coffee & snacks',
          feeAssigned: true,
        },
        {
          id: 'sp-friend',
          type: 'receivable',
          amountCents: 8000,
          description: 'Friend coffee (unassigned)',
        },
      ],
    });

    const allEntries = [manualSplit.entry, ...smsBuilt.entries];
    const allPostings = [...manualSplit.postings, ...smsBuilt.postings];
    const allDebts = [...manualSplit.debts, ...smsBuilt.debts];

    // Manual split detail
    const manualHtml = renderTab({
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries: allEntries,
      postings: allPostings,
      debts: allDebts,
      smsDrafts: [smsBuilt.updatedDraft],
      initialInspectEntryId: 'je-man-split-1',
    });
    assert.ok(manualHtml.includes('Personal expense'));
    assert.ok(manualHtml.includes('60.00 ETB'));
    assert.ok(manualHtml.includes('Receivable portion'));
    assert.ok(manualHtml.includes('40.00 ETB'));
    assert.ok(manualHtml.includes('Manual split portions (2)'));

    // SMS Split Receivable portion (strictly 80.00 ETB, never 81.00 ETB!)
    const recHtml = renderTab({
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries: allEntries,
      postings: allPostings,
      debts: allDebts,
      smsDrafts: [smsBuilt.updatedDraft],
      initialInspectEntryId: 'je-sms-200-p2',
    });

    assert.ok(recHtml.includes('SMS Split Receivable'));
    assert.ok(recHtml.includes('Telebirr SMS'));
    assert.ok(recHtml.includes('SMS Split (2/2)'));
    assert.ok(recHtml.includes('Unassigned'));
    assert.ok(recHtml.includes('Assign Person'));
    assert.ok(recHtml.includes('Open in People &amp; Balances'));
    assert.ok(recHtml.includes('80.00 ETB'));
    assert.ok(!recHtml.includes('81.00 ETB'));
    assert.ok(recHtml.includes('Original payment:'));
    assert.ok(recHtml.includes('201.00 ETB'));
    assert.ok(recHtml.includes('Original SMS message'));
    assert.ok(recHtml.includes('You have transferred ETB 200.00. Service fee ETB 1.00. Total paid ETB 201.00.'));
    // Original SMS message collapsed by default
    assert.ok(!/<details[^>]*\bopen\b[^>]*>[^]*?Original SMS message/.test(recHtml));
    // Navigable button to sibling personal portion
    assert.ok(recHtml.includes('My coffee &amp; snacks'));
    assert.ok(recHtml.includes('120.00 ETB'));

    // Also verify personal portion detail shows separate 1.00 ETB fee + 120.00 ETB principal
    const persHtml = renderTab({
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries: allEntries,
      postings: allPostings,
      debts: allDebts,
      smsDrafts: [smsBuilt.updatedDraft],
      initialInspectEntryId: 'je-sms-200-p1',
    });
    assert.ok(persHtml.includes('-121.00 ETB'));
    assert.ok(persHtml.includes('Includes 1.00 ETB fee'));
    assert.ok(persHtml.includes('Principal 120.00 ETB'));
    assert.ok(persHtml.includes('Friend coffee (unassigned)'));
  });

  it('6. handles unavailable siblings, missing SMS text, voided/superseded lineage, and legacy non-ETB read-only entries safely', () => {
    const f = createUiFixture();

    const brokenDraft = makeSmsDraft({
      id: 'sms-broken',
      status: 'approved',
      rawSmsText: '',
      approvedEntryId: 'je-broken-p1',
      approvedEntryIds: ['je-broken-p1', 'je-missing-p2'],
    });
    const brokenExp = buildDirectExpense({
      id: 'je-broken-p1',
      assetAccountId: 'acc-telebirr',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 10000,
      occurrenceDate: '2026-11-12',
      movementDate: '2026-11-12',
      description: 'Partial SMS record',
    });

    const origExp = buildDirectExpense({
      id: 'je-orig-1',
      assetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 5000,
      occurrenceDate: '2026-11-10',
      movementDate: '2026-11-10',
      description: 'Old snack',
    });
    const replExp = buildDirectExpense({
      id: 'je-edited-2',
      assetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-transport',
      amountCents: 5500,
      occurrenceDate: '2026-11-10',
      movementDate: '2026-11-10',
      description: 'Corrected taxi fare',
    });
    const corrRes = correctJournalEntryV7({
      originalEntryId: 'je-orig-1',
      replacementEntry: replExp.entry,
      replacementPostings: replExp.postings,
      correctionReason: 'Wrong category & amount',
      accounts: f.accounts,
      entries: [origExp.entry],
      postings: origExp.postings,
      debts: [],
      allocations: [],
      commitments: [],
      savingsGoals: [],
      simpleTransactions: [],
    });

    const voidExp = buildDirectExpense({
      id: 'je-voided-1',
      assetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 2500,
      occurrenceDate: '2026-11-11',
      movementDate: '2026-11-11',
      description: 'Voided pastry',
    });
    const voidedEntry: JournalEntry = {
      ...voidExp.entry,
      isVoided: true,
      voidReason: 'Accidental duplicate',
    };

    const usdExp = buildDirectExpense({
      id: 'je-usd-1',
      assetAccountId: 'acc-usd',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 2000,
      occurrenceDate: '2026-10-01',
      movementDate: '2026-10-01',
      description: 'USD Hotel Dinner',
    });

    const brokenHtml = renderTab({
      accounts: f.accounts,
      categories: f.categories,
      entries: [brokenExp.entry, ...corrRes.updatedEntries, voidedEntry, usdExp.entry],
      postings: [...brokenExp.postings, ...corrRes.updatedPostings, ...voidExp.postings, ...usdExp.postings],
      smsDrafts: [brokenDraft],
      initialInspectEntryId: 'je-broken-p1',
    });
    assert.ok(brokenHtml.includes('Original SMS text is unavailable for this entry.'));
    assert.ok(brokenHtml.includes('Unavailable'));
    assert.ok(brokenHtml.includes('Some sibling entries in this split could not be resolved.'));
    assert.ok(brokenHtml.includes('Legacy Non-ETB Entries (1) · Read-Only'));

    const editedHtml = renderTab({
      accounts: f.accounts,
      categories: f.categories,
      entries: [brokenExp.entry, ...corrRes.updatedEntries, voidedEntry, usdExp.entry],
      postings: [...brokenExp.postings, ...corrRes.updatedPostings, ...voidExp.postings, ...usdExp.postings],
      smsDrafts: [brokenDraft],
      initialInspectEntryId: 'je-edited-2',
    });
    assert.ok(editedHtml.includes('Edited'));
    assert.ok(editedHtml.includes('je-orig-1 → je-edited-2'));

    const voidHtml = renderTab({
      accounts: f.accounts,
      categories: f.categories,
      entries: [brokenExp.entry, ...corrRes.updatedEntries, voidedEntry, usdExp.entry],
      postings: [...brokenExp.postings, ...corrRes.updatedPostings, ...voidExp.postings, ...usdExp.postings],
      smsDrafts: [brokenDraft],
      initialInspectEntryId: 'je-voided-1',
    });
    assert.ok(voidHtml.includes('Voided: Accidental duplicate'));
    assert.ok(voidHtml.includes('Restore Entry'));

    const usdHtml = renderTab({
      accounts: f.accounts,
      categories: f.categories,
      entries: [brokenExp.entry, ...corrRes.updatedEntries, voidedEntry, usdExp.entry],
      postings: [...brokenExp.postings, ...corrRes.updatedPostings, ...voidExp.postings, ...usdExp.postings],
      smsDrafts: [brokenDraft],
      initialInspectEntryId: 'je-usd-1',
    });
    const usdModal = usdHtml.slice(usdHtml.indexOf('role="dialog"'));
    assert.ok(usdModal.includes('USD'));
    assert.ok(usdModal.includes('Non-ETB (USD) native transaction.'));
    assert.ok(!usdModal.includes('Edit / Replace'));
    assert.ok(!usdModal.includes('Void Entry'));
    assert.ok(!usdModal.includes('Refund Expense'));
  });

  it('7. preserves Stage 4 token hygiene (0 hex literals, 0 forbidden strings) and >= 44px touch targets on Web', () => {
    const tsxPath = path.join(REPO_ROOT, 'src/components/finance/FinanceTransactionsTab.tsx');
    const source = fs.readFileSync(tsxPath, 'utf8');

    // No hardcoded hex colors in component source
    assert.equal(/#[0-9a-fA-F]{3,8}\b/.test(source), false);

    // No forbidden Stage 3 strings
    for (const forbidden of [
      'Currency Review',
      'first-release',
      'First-Release',
      'All Currency Statuses',
      'All Currencies',
      'Non-ETB Accounts Excluded',
      'ETB Currency Isolation Summary',
    ]) {
      assert.equal(source.includes(forbidden), false, `Forbidden string found: ${forbidden}`);
    }

    // Touch targets >= 44px
    assert.ok(source.includes('min-h-[44px]'));
  });
});
