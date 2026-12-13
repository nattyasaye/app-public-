import { describe, it } from 'node:test';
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
import { FinanceTransactionDetailModal } from '../components/finance/FinanceTransactionDetailModal';
import { FinanceTransactionsTab } from '../components/finance/FinanceTransactionsTab';
import { FinanceMoreTab } from '../components/finance/FinanceMoreTab';
import {
  FinancePlanTab,
  resolvePeopleBalancesFocus,
} from '../components/finance/FinancePlanTab';
import { AccountReconciliationSummary } from './financeReconciliation';
import { FinanceV7IntegrityReport } from './financeV7Engine';

const REPO_ROOT = process.cwd();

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
    { id: 'cat-food', name: 'Food & Dining', type: 'expense', colorHex: '#1B4D3E', isArchived: false },
    { id: 'cat-fees', name: 'Financial Fees', type: 'expense', colorHex: '#64748B', isArchived: false },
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
    {
      id: 'party-dawit',
      name: 'Dawit Bekele',
      partyType: 'person',
      phone: '+251922334455',
      isArchived: false,
      createdAt: now,
    },
  ];

  const integrityReport: FinanceV7IntegrityReport = {
    isHealthy: true,
    errors: [],
    warnings: [],
    debtControlAudit: {
      receivableControlBalanceCents: 0,
      activeReceivableSumCents: 0,
      payableControlBalanceCents: 0,
      activePayableSumCents: 0,
      receivableDeltaCents: 0,
      payableDeltaCents: 0,
      isTierABalanced: true,
      mismatchDetails: [],
    },
    unbalancedEntriesCount: 0,
    totalEntriesCount: 0,
    nonEtbAccountCount: 0,
    unverifiedAccountCount: 0,
    unverifiedLegacyPaidCount: 0,
    excludedNonEtbEntryCount: 0,
    currencyReviewEntryCount: 0,
    excludedNonEtbDebtCount: 0,
    excludedNonEtbCommitmentCount: 0,
  };

  const reconciliationSummaries: AccountReconciliationSummary[] = [];

  return { accounts, categories, parties, integrityReport, reconciliationSummaries, now };
}

function makeSmsDraft(overrides: Partial<FinanceSmsDraft> = {}): FinanceSmsDraft {
  const now = '2026-11-12T09:00:00.000Z';
  return {
    id: 'sms-draft-2d2',
    provider: 'telebirr',
    fingerprint: 'fp-2d2',
    transactionReference: 'TB-2D2-200',
    suggestedType: 'expense',
    direction: 'outgoing',
    principalCents: 20000,
    serviceFeeCents: 100,
    vatCents: 0,
    otherChargesCents: 0,
    totalAmountCents: 20100,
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
    rawSmsText: 'You have transferred ETB 200.00. Service fee ETB 1.00. Total paid ETB 201.00.',
    createdAt: now,
    updatedAt: now,
    ...overrides,
  };
}

describe('Daywell Finance Stage 2D.2 — Reusable Detail Modal & Bidirectional People Navigation (Web)', () => {
  it('1. renders FinanceTransactionDetailModal directly outside FinanceTransactionsTab with all 5 sections, collapsed details, SMS Drafts link, and People & Balances action', () => {
    const f = createFixture();
    const smsBuilt = buildApprovedSmsLedgerEntry({
      draft: makeSmsDraft(),
      entryId: 'je-sms-2d2',
      finalType: 'expense',
      accountId: 'acc-telebirr',
      occurrenceDate: '2026-11-12',
      description: 'Tomoca split',
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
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
          description: 'Friend share',
        },
      ],
    });

    const html = renderToStaticMarkup(
      React.createElement(FinanceTransactionDetailModal, {
        isOpen: true,
        entryId: 'je-sms-2d2-p2',
        onClose: () => {},
        accounts: f.accounts,
        entries: smsBuilt.entries,
        postings: smsBuilt.postings,
        categories: f.categories,
        parties: f.parties,
        debts: smsBuilt.debts,
        smsDrafts: [smsBuilt.updatedDraft],
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
        onOpenSmsDrafts: () => {},
        onOpenPeopleBalances: () => {},
        onAssignDebtParty: () => ({ ok: true }),
        onSettleDebt: () => ({ ok: true }),
        onUpdateDebtMetadata: () => ({ ok: true }),
        onRequestConfirm: () => {},
      })
    );

    assert.ok(html.includes('role="dialog"'));
    assert.ok(html.includes('Transaction information'));
    assert.ok(html.includes('Original payment &amp; split context'));
    assert.ok(html.includes('Telebirr SMS'));
    assert.ok(html.includes('SMS Drafts'));
    assert.ok(html.includes('My coffee'));
    assert.ok(html.includes('Open in People &amp; Balances'));
    assert.ok(html.includes('Assign Person'));
    assert.ok(html.includes('Accounting details'));
    assert.ok(!/<details[^>]*\bopen\b[^>]*>[^]*?Original SMS message/.test(html));
    assert.ok(!/<details[^>]*\bopen\b[^>]*>[^]*?Accounting details/.test(html));
  });

  it('2. handles missing/deleted entryId safely and renders nothing when isOpen is false', () => {
    const f = createFixture();
    const exp = buildDirectExpense({
      id: 'je-exp-1',
      assetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 5000,
      occurrenceDate: '2026-11-10',
      movementDate: '2026-11-10',
      description: 'Snack',
    });

    const missingHtml = renderToStaticMarkup(
      React.createElement(FinanceTransactionDetailModal, {
        isOpen: true,
        entryId: 'non-existent-entry',
        onClose: () => {},
        accounts: f.accounts,
        entries: [exp.entry],
        postings: exp.postings,
        categories: f.categories,
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
        onRequestConfirm: () => {},
      })
    );
    assert.ok(missingHtml.includes('role="dialog"'));
    assert.ok(missingHtml.includes('This transaction is no longer available.'));
    assert.ok(missingHtml.includes('Close'));

    const closedHtml = renderToStaticMarkup(
      React.createElement(FinanceTransactionDetailModal, {
        isOpen: false,
        entryId: 'je-exp-1',
        onClose: () => {},
        accounts: f.accounts,
        entries: [exp.entry],
        postings: exp.postings,
        categories: f.categories,
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
        onRequestConfirm: () => {},
      })
    );
    assert.equal(closedHtml, '');
  });

  it('3. FinanceTransactionsTab supports requestedInspectEntry and preserves token hygiene across extracted detail modal and plan tab', () => {
    const f = createFixture();
    const exp = buildDirectExpense({
      id: 'je-tab-1',
      assetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 12000,
      occurrenceDate: '2026-11-10',
      movementDate: '2026-11-10',
      description: 'Lunch combo',
    });

    const html = renderToStaticMarkup(
      React.createElement(FinanceTransactionsTab, {
        entries: [exp.entry],
        postings: exp.postings,
        accounts: f.accounts,
        categories: f.categories,
        requestedInspectEntry: { entryId: 'je-tab-1', nonce: 1 },
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
        onRequestConfirm: () => {},
      })
    );
    assert.ok(html.includes('role="dialog"'));
    assert.ok(html.includes('Lunch combo'));
    assert.ok(html.includes('Transaction information'));

    for (const relPath of [
      'src/components/finance/FinanceTransactionDetailModal.tsx',
      'src/components/finance/FinanceTransactionsTab.tsx',
      'src/components/finance/FinancePlanTab.tsx',
    ]) {
      const source = fs.readFileSync(path.join(REPO_ROOT, relPath), 'utf8');
      assert.equal(/#[0-9a-fA-F]{3,8}\b/.test(source), false, `Hex literal found in ${relPath}`);
      assert.equal(source.includes('refundNote'), false, `refundNote found in ${relPath}`);
      assert.equal(source.includes('Note (Optional)'), false, `Note (Optional) found in ${relPath}`);
    }

    const modalSource = fs.readFileSync(
      path.join(REPO_ROOT, 'src/components/finance/FinanceTransactionDetailModal.tsx'),
      'utf8'
    );
    assert.ok(modalSource.includes('min-h-[44px]'));
  });

  it('4. resolvePeopleBalancesFocus, FinanceMoreTab, FinancePlanTab, and DaywellFinanceModule handle party+debt, unassigned debt, missing records, and repeated identical requests with nonce', () => {
    const f = createFixture();
    const saraLend = buildLendMoney({
      entryId: 'je-lend-sara',
      debtId: 'debt-sara',
      partyId: 'party-sara',
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      sourceAssetAccountId: 'acc-cbe',
      amountCents: 50000,
      date: '2026-11-10',
      description: 'Sara laptop advance',
    });
    const dawitLend = buildLendMoney({
      entryId: 'je-lend-dawit',
      debtId: 'debt-dawit',
      partyId: 'party-dawit',
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      sourceAssetAccountId: 'acc-cbe',
      amountCents: 30000,
      date: '2026-11-11',
      description: 'Dawit taxi loan',
    });
    const unassignedReceivable: Debt = {
      id: 'debt-unassigned-1',
      partyId: undefined,
      debtType: 'receivable',
      originEntryId: 'je-unassigned-origin',
      principalCents: 8000,
      outstandingCents: 8000,
      status: 'active',
      createdAt: '2026-11-12',
      description: 'Unassigned lunch share',
    };
    const unassignedOriginEntry: JournalEntry = {
      id: 'je-unassigned-origin',
      entryType: 'split_expense',
      description: 'Lunch split',
      occurrenceDate: '2026-11-12',
      isVoided: false,
      createdAt: '2026-11-12T10:00:00Z',
    };
    const unassignedOriginPostings: Posting[] = [
      {
        id: 'p-u-1',
        entryId: 'je-unassigned-origin',
        accountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
        amountCents: 8000,
        direction: 'debit',
        accountMovementDate: '2026-11-12',
      },
      {
        id: 'p-u-2',
        entryId: 'je-unassigned-origin',
        accountId: 'acc-telebirr',
        amountCents: 8000,
        direction: 'credit',
        accountMovementDate: '2026-11-12',
      },
    ];

    const debts = [saraLend.debt, dawitLend.debt, unassignedReceivable];
    const entries = [saraLend.entry, dawitLend.entry, unassignedOriginEntry];
    const postings = [...saraLend.postings, ...dawitLend.postings, ...unassignedOriginPostings];

    // Pure resolver checks
    const exactMatch = resolvePeopleBalancesFocus({
      focus: { partyId: 'party-sara', debtId: 'debt-sara', nonce: 1 },
      debts,
      parties: f.parties,
    });
    assert.equal(exactMatch.matchedPartyId, 'party-sara');
    assert.equal(exactMatch.matchedDebtId, 'debt-sara');
    assert.equal(exactMatch.isMissingRecord, false);

    const unassignedMatch = resolvePeopleBalancesFocus({
      focus: { debtId: 'debt-unassigned-1', nonce: 2 },
      debts,
      parties: f.parties,
    });
    assert.equal(unassignedMatch.matchedPartyId, undefined);
    assert.equal(unassignedMatch.matchedDebtId, 'debt-unassigned-1');
    assert.equal(unassignedMatch.isUnassignedSection, true);
    assert.equal(unassignedMatch.isMissingRecord, false);

    const partyOnlyMatch = resolvePeopleBalancesFocus({
      focus: { partyId: 'party-dawit', debtId: 'deleted-debt', nonce: 3 },
      debts,
      parties: f.parties,
    });
    assert.equal(partyOnlyMatch.matchedPartyId, 'party-dawit');
    assert.equal(partyOnlyMatch.matchedDebtId, undefined);
    assert.equal(partyOnlyMatch.isMissingRecord, false);

    const missingMatch = resolvePeopleBalancesFocus({
      focus: { partyId: 'deleted-party', debtId: 'deleted-debt', nonce: 4 },
      debts,
      parties: f.parties,
    });
    assert.equal(missingMatch.isMissingRecord, true);
    assert.equal(missingMatch.matchedDebtId, undefined);
    assert.equal(missingMatch.matchedPartyId, undefined);
    assert.ok(missingMatch.noticeMessage?.includes('no longer available'));

    // FinanceMoreTab auto-expands Planning even if focusSection === 'advanced'
    const moreHtml = renderToStaticMarkup(
      React.createElement(FinanceMoreTab, {
        focusSection: 'advanced',
        requestedPeopleFocus: { partyId: 'party-sara', debtId: 'debt-sara', nonce: 1 },
        accounts: f.accounts,
        categories: f.categories,
        parties: f.parties,
        entries,
        postings,
        debts,
        allocations: [],
        commitments: [],
        commitmentSettlements: [],
        savingsGoals: [],
        budgets: [],
        recurringRules: [],
        simpleTransactions: [],
        availableLiquidCashCents: 3300000,
        integrityReport: f.integrityReport,
        reconciliationSummaries: f.reconciliationSummaries,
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
    assert.ok(moreHtml.includes('Focused from transaction detail: Sara Tadesse'));
    assert.ok(
      /data-debt-id="debt-sara"[^>]*data-highlighted="true"/.test(moreHtml),
      'Target debt row for Sara should be highlighted'
    );
    assert.ok(
      !/data-debt-id="debt-dawit"[^>]*data-highlighted="true"/.test(moreHtml),
      'Unrelated debt row should not be highlighted'
    );

    // Unassigned receivable focus in FinancePlanTab
    const unassignedHtml = renderToStaticMarkup(
      React.createElement(FinancePlanTab, {
        requestedPeopleFocus: { debtId: 'debt-unassigned-1', nonce: 2 },
        accounts: f.accounts,
        categories: f.categories,
        parties: f.parties,
        entries,
        postings,
        debts,
        allocations: [],
        commitments: [],
        commitmentSettlements: [],
        savingsGoals: [],
        budgets: [],
        recurringRules: [],
        availableLiquidCashCents: 3300000,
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
    assert.ok(unassignedHtml.includes('Focused on unassigned receivable from transaction detail'));
    assert.ok(/data-debt-id="debt-unassigned-1"[^>]*data-highlighted="true"/.test(unassignedHtml));

    // Missing record renders safe warning banner and highlights nothing
    const missingPlanHtml = renderToStaticMarkup(
      React.createElement(FinancePlanTab, {
        requestedPeopleFocus: { partyId: 'missing-p', debtId: 'missing-d', nonce: 5 },
        accounts: f.accounts,
        categories: f.categories,
        parties: f.parties,
        entries,
        postings,
        debts,
        allocations: [],
        commitments: [],
        commitmentSettlements: [],
        savingsGoals: [],
        budgets: [],
        recurringRules: [],
        availableLiquidCashCents: 3300000,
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
    assert.ok(missingPlanHtml.includes('The requested person or debt record is no longer available.'));
    assert.equal(missingPlanHtml.includes('data-highlighted="true"'), false);

    // DaywellFinanceModule forwards focus?.partyId and focus?.debtId with nonce instead of dropping arguments
    const moduleSource = fs.readFileSync(
      path.join(REPO_ROOT, 'src/components/DaywellFinanceModule.tsx'),
      'utf8'
    );
    assert.ok(moduleSource.includes('partyId: focus?.partyId'));
    assert.ok(moduleSource.includes('debtId: focus?.debtId'));
    assert.ok(moduleSource.includes('requestedPeopleFocus={requestedPeopleFocus}'));
  });
});
