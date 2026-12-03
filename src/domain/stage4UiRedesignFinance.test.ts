import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import {
  Account,
  DEFAULT_EXPENSE_CATEGORIES,
  JournalEntry,
  Posting,
} from './doubleEntryFinance';
import {
  buildDirectExpense,
  calculateAvailableToSpendBreakdownV7,
  FOUNDATION_DEFAULT_INCOME_CATEGORIES,
  SharedSavingsGoal,
  verifyFinanceV7Integrity,
} from './financeV7Engine';
import { buildApprovedSmsLedgerEntry, FinanceSmsDraft } from './financeSms';
import {
  buildAccountReconciliationSummaries,
  classifySmsDraftReviewIssues,
} from './financeReconciliation';
import { SYSTEM_CONTROL_ACCOUNT_IDS } from './sharedFoundation';
import { normalizeFinanceTabRequest } from '../components/finance/financeV7Types';
import { FinanceOverviewTab } from '../components/finance/FinanceOverviewTab';
import { FinanceTransactionsTab } from '../components/finance/FinanceTransactionsTab';
import { FinanceAccountsTab } from '../components/finance/FinanceAccountsTab';
import { FinanceReportsTab } from '../components/finance/FinanceReportsTab';
import { FinanceMoreTab } from '../components/finance/FinanceMoreTab';
import { FinanceSmsDraftsModal } from '../components/finance/FinanceSmsDraftsModal';
import { FinanceComposerModal } from '../components/finance/FinanceComposerModal';

const REPO_ROOT = process.cwd();

function makeSampleAccounts(): Account[] {
  return [
    {
      id: 'acc-cbe',
      name: 'CBE Checking',
      type: 'asset',
      subType: 'bank',
      currencyCode: 'ETB',
      openingBalanceCents: 250000, // 2,500 ETB
      isArchived: false,
      createdAt: '2026-11-01T00:00:00Z',
    },
    {
      id: 'acc-telebirr',
      name: 'Telebirr Wallet',
      type: 'asset',
      subType: 'mobile_money',
      currencyCode: 'ETB',
      openingBalanceCents: 50000, // 500 ETB
      isArchived: false,
      createdAt: '2026-11-01T00:00:00Z',
    },
    {
      id: 'acc-vault',
      name: 'Emergency Vault',
      type: 'asset',
      subType: 'savings_vault',
      currencyCode: 'ETB',
      openingBalanceCents: 100000, // 1,000 ETB
      isArchived: false,
      createdAt: '2026-11-01T00:00:00Z',
    },
    {
      id: 'acc-card',
      name: 'Dashen Card',
      type: 'liability',
      subType: 'credit_card',
      currencyCode: 'ETB',
      openingBalanceCents: -20000, // 200 ETB prepaid overpayment credit
      isArchived: false,
      createdAt: '2026-11-01T00:00:00Z',
    },
    {
      id: 'acc-usd-legacy',
      name: 'Legacy USD Cash',
      type: 'asset',
      subType: 'cash',
      currencyCode: 'USD',
      openingBalanceCents: 40000, // Excluded from ETB
      isArchived: false,
      createdAt: '2026-10-01T00:00:00Z',
    },
    {
      id: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      name: 'Expense Control',
      type: 'expense',
      subType: 'nominal_expense',
      currencyCode: 'ETB',
      isSystem: true,
      isArchived: false,
      createdAt: '2026-11-01T00:00:00Z',
    },
    {
      id: SYSTEM_CONTROL_ACCOUNT_IDS.income,
      name: 'Income Control',
      type: 'income',
      subType: 'nominal_income',
      currencyCode: 'ETB',
      isSystem: true,
      isArchived: false,
      createdAt: '2026-11-01T00:00:00Z',
    },
    {
      id: SYSTEM_CONTROL_ACCOUNT_IDS.equity,
      name: 'Opening Balance Equity',
      type: 'equity',
      subType: 'opening_equity',
      currencyCode: 'ETB',
      isSystem: true,
      isArchived: false,
      createdAt: '2026-11-01T00:00:00Z',
    },
  ];
}

function makeDraft(overrides: Partial<FinanceSmsDraft> = {}): FinanceSmsDraft {
  return {
    id: 'draft-1',
    provider: 'cbe',
    fingerprint: 'fp-1',
    transactionReference: 'FT2611120001',
    suggestedType: 'expense',
    direction: 'outgoing',
    principalCents: 35000,
    serviceFeeCents: 0,
    vatCents: 0,
    otherChargesCents: 0,
    hasAmountMismatch: false,
    currencyCode: 'ETB',
    accountHint: 'CBE',
    reportedBalanceCents: 180000,
    transactionTimestampIso: '2026-11-12T08:00:00Z',
    transactionDateIso: '2026-11-12',
    isDateEstimated: false,
    receivedAtUtc: '2026-11-12T08:00:00Z',
    confidence: 'high',
    status: 'needs_review',
    isNonLedgerNotice: false,
    suggestedAccountId: 'acc-cbe',
    suggestedCategoryId: 'cat-food',
    rawSmsText: 'Dear Customer, Your CBE account debited ETB 350.00. Current Balance is ETB 1,800.00.',
    createdAt: '2026-11-12T08:00:00Z',
    updatedAt: '2026-11-12T08:00:00Z',
    ...overrides,
  };
}

describe('UI Redesign Stage 4 — Finance Redesign (Web & Cross-Platform Parity)', () => {
  it('1. Normalizes 5-tab Finance navigation requests and legacy plan/advanced routes cleanly', () => {
    assert.deepEqual(normalizeFinanceTabRequest('overview'), { tab: 'overview' });
    assert.deepEqual(normalizeFinanceTabRequest('transactions'), { tab: 'transactions' });
    assert.deepEqual(normalizeFinanceTabRequest('accounts'), { tab: 'accounts' });
    assert.deepEqual(normalizeFinanceTabRequest('reports'), { tab: 'reports' });
    assert.deepEqual(normalizeFinanceTabRequest('more'), { tab: 'more' });
    assert.deepEqual(normalizeFinanceTabRequest('plan'), {
      tab: 'more',
      moreFocus: 'planning',
    });
    assert.deepEqual(normalizeFinanceTabRequest('advanced'), {
      tab: 'more',
      moreFocus: 'advanced',
    });
  });

  it('2. Reconciliation helper compares recorded ETB balances against latest SMS balance without modifying ledger state', () => {
    const accounts = makeSampleAccounts();
    const etbExpense = buildDirectExpense({
      id: 'je-etb-1',
      assetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 50000, // CBE recorded: 2,500 - 500 = 2,000 ETB (200,000 cents)
      occurrenceDate: '2026-11-12',
      movementDate: '2026-11-12',
      description: 'Groceries',
    });

    const drafts: FinanceSmsDraft[] = [
      makeDraft({
        id: 'draft-cbe-old',
        reportedBalanceCents: 195000,
        transactionTimestampIso: '2026-11-12T06:00:00Z',
      }),
      makeDraft({
        id: 'draft-cbe-latest',
        reportedBalanceCents: 185000, // 150 ETB lower than recorded 200,000 cents
        transactionTimestampIso: '2026-11-12T09:00:00Z',
      }),
      makeDraft({
        id: 'draft-telebirr-dismissed',
        provider: 'telebirr',
        suggestedAccountId: 'acc-telebirr',
        reportedBalanceCents: 999999,
        status: 'dismissed', // Dismissed drafts must be excluded
      }),
    ];

    const summaries = buildAccountReconciliationSummaries({
      accounts,
      entries: [etbExpense.entry],
      postings: etbExpense.postings,
      smsDrafts: drafts,
    });

    // Only active ETB user accounts are included (USD legacy & system accounts excluded)
    assert.deepEqual(
      summaries.map((s) => s.accountId),
      ['acc-cbe', 'acc-telebirr', 'acc-vault', 'acc-card']
    );

    const cbe = summaries.find((s) => s.accountId === 'acc-cbe')!;
    assert.equal(cbe.recordedBalanceCents, 200000);
    assert.equal(cbe.reportedBalanceCents, 185000);
    assert.equal(cbe.differenceCents, -15000);
    assert.equal(cbe.isDiscrepancy, true);
    assert.equal(cbe.latestDraftId, 'draft-cbe-latest');
    assert.equal(cbe.pendingDraftCountForAccount, 2);

    const telebirr = summaries.find((s) => s.accountId === 'acc-telebirr')!;
    assert.equal(telebirr.reportedBalanceCents, undefined);
    assert.equal(telebirr.isDiscrepancy, false);
    assert.equal(telebirr.pendingDraftCountForAccount, 0);
  });

  it('3. SMS draft issue classifier highlights uncertainty, non-ledger notices, duplicates/pairs, and gates quick approval', () => {
    const cleanDraft = makeDraft({ id: 'draft-clean' });
    const cleanIssues = classifySmsDraftReviewIssues({
      draft: cleanDraft,
      allDrafts: [cleanDraft],
    });
    assert.equal(cleanIssues.isUncertain, false);
    assert.equal(cleanIssues.canQuickApprove, true);
    assert.deepEqual(cleanIssues.warnings, []);

    const uncertainTransfer = makeDraft({
      id: 'draft-transfer-out',
      suggestedType: 'transfer',
      direction: 'outgoing',
      principalCents: 40000,
      hasAmountMismatch: true,
      isDateEstimated: true,
      suggestedAccountId: 'acc-cbe',
      transactionTimestampIso: '2026-11-12T10:00:00Z',
    });
    const pairIncoming = makeDraft({
      id: 'draft-transfer-in',
      provider: 'telebirr',
      suggestedType: 'income',
      direction: 'incoming',
      principalCents: 40000,
      suggestedAccountId: 'acc-telebirr',
      transactionTimestampIso: '2026-11-12T10:05:00Z',
    });

    const uncertainIssues = classifySmsDraftReviewIssues({
      draft: uncertainTransfer,
      allDrafts: [uncertainTransfer, pairIncoming],
      selectedType: 'transfer',
      selectedAccountId: 'acc-cbe',
      selectedDestinationAccountId: 'acc-cbe', // Invalid same source/dest
    });
    assert.equal(uncertainIssues.isUncertain, true);
    assert.equal(uncertainIssues.canQuickApprove, false);
    assert.equal(uncertainIssues.missingDestination, true);
    assert.equal(uncertainIssues.amountMismatch, true);
    assert.equal(uncertainIssues.estimatedDate, true);
    assert.ok(uncertainIssues.possiblePairOrDuplicateTitle?.includes('Possible transfer pair'));

    const noticeDraft = makeDraft({
      id: 'draft-notice',
      isNonLedgerNotice: true,
      suggestedType: 'unknown',
      direction: 'uncertain',
    });
    const noticeIssues = classifySmsDraftReviewIssues({
      draft: noticeDraft,
      allDrafts: [noticeDraft],
    });
    assert.equal(noticeIssues.nonLedgerNotice, true);
    assert.equal(noticeIssues.canQuickApprove, false);

    // Properly matched pending transfer pair is Ready (not flagged as suspicious duplicate)
    const matchedTransferOut = makeDraft({
      id: 'draft-matched-out',
      provider: 'cbe',
      suggestedType: 'transfer',
      direction: 'outgoing',
      principalCents: 60000,
      suggestedAccountId: 'acc-cbe',
      transactionTimestampIso: '2026-11-12T11:00:00Z',
    });
    const matchedTransferIn = makeDraft({
      id: 'draft-matched-in',
      provider: 'telebirr',
      suggestedType: 'income',
      direction: 'incoming',
      principalCents: 60000,
      suggestedAccountId: 'acc-telebirr',
      transactionTimestampIso: '2026-11-12T11:02:00Z',
    });
    const matchedIssues = classifySmsDraftReviewIssues({
      draft: matchedTransferOut,
      allDrafts: [matchedTransferOut, matchedTransferIn],
      selectedType: 'transfer',
      selectedAccountId: 'acc-cbe',
      selectedDestinationAccountId: 'acc-telebirr',
    });
    assert.equal(matchedIssues.isUncertain, false);
    assert.equal(matchedIssues.canQuickApprove, true);
    assert.equal(matchedIssues.possiblePairOrDuplicateTitle, undefined);
    assert.deepEqual(matchedIssues.warnings, []);

    // Approving one leg creates one transfer JournalEntry and alerts the remaining leg if reviewed
    const sampleAccounts = makeSampleAccounts();
    const allCats = [...DEFAULT_EXPENSE_CATEGORIES, ...FOUNDATION_DEFAULT_INCOME_CATEGORIES];
    const approvedLeg = buildApprovedSmsLedgerEntry({
      draft: matchedTransferOut,
      finalType: 'transfer',
      accountId: 'acc-cbe',
      destinationAccountId: 'acc-telebirr',
      occurrenceDate: '2026-11-12',
      description: 'CBE to Telebirr transfer',
      entryId: 'je-sms-transfer-1',
      accounts: sampleAccounts,
      categories: allCats,
    });
    assert.equal(approvedLeg.entry.entryType, 'transfer');
    assert.equal(matchedTransferIn.status, 'needs_review');

    const remainingLegIssues = classifySmsDraftReviewIssues({
      draft: matchedTransferIn,
      allDrafts: [approvedLeg.updatedDraft, matchedTransferIn],
      selectedType: 'income',
      selectedAccountId: 'acc-telebirr',
    });
    assert.equal(remainingLegIssues.isUncertain, true);
    assert.ok(remainingLegIssues.possiblePairOrDuplicateTitle?.includes('already-approved'));

    // Genuine same-direction same-provider duplicate is still flagged even on complete transfers
    const duplicateTransferOut = makeDraft({
      id: 'draft-dup-out',
      provider: 'cbe',
      suggestedType: 'transfer',
      direction: 'outgoing',
      principalCents: 60000,
      suggestedAccountId: 'acc-cbe',
      transactionTimestampIso: '2026-11-12T11:03:00Z',
    });
    const dupIssues = classifySmsDraftReviewIssues({
      draft: matchedTransferOut,
      allDrafts: [matchedTransferOut, duplicateTransferOut],
      selectedType: 'transfer',
      selectedAccountId: 'acc-cbe',
      selectedDestinationAccountId: 'acc-telebirr',
    });
    assert.equal(dupIssues.isUncertain, true);
    assert.ok(dupIssues.possiblePairOrDuplicateTitle?.includes('Check for duplicates'));
  });

  it('4. Stage 4 UI components render simplified hierarchy while preserving Safe Harbor, Prepaid Card Credit, Legacy isolation, and SMS review controls', () => {
    const accounts = makeSampleAccounts();
    const allCategories = [...DEFAULT_EXPENSE_CATEGORIES, ...FOUNDATION_DEFAULT_INCOME_CATEGORIES];
    const etbExpense = buildDirectExpense({
      id: 'je-etb-ui-1',
      assetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 30000,
      occurrenceDate: '2026-11-12',
      movementDate: '2026-11-12',
      description: 'Shiro Dinner',
    });
    const legacyUsdEntry: JournalEntry = {
      id: 'je-legacy-usd-1',
      entryType: 'standard',
      description: 'Hotel USD',
      occurrenceDate: '2026-10-15',
      isVoided: false,
      createdAt: '2026-10-15T10:00:00Z',
    };
    const legacyUsdPostings: Posting[] = [
      {
        id: 'post-usd-dr',
        entryId: legacyUsdEntry.id,
        accountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
        amountCents: 10000,
        direction: 'debit',
        accountMovementDate: '2026-10-15',
        categoryId: 'cat-food',
      },
      {
        id: 'post-usd-cr',
        entryId: legacyUsdEntry.id,
        accountId: 'acc-usd-legacy',
        amountCents: 10000,
        direction: 'credit',
        accountMovementDate: '2026-10-15',
      },
    ];
    const entries = [etbExpense.entry, legacyUsdEntry];
    const postings = [...etbExpense.postings, ...legacyUsdPostings];
    const breakdown = calculateAvailableToSpendBreakdownV7({
      accounts,
      entries,
      postings,
      debts: [],
      commitments: [],
      commitmentSettlements: [],
      savingsGoals: [],
    });
    const integrity = verifyFinanceV7Integrity({
      accounts,
      entries,
      postings,
      debts: [],
      allocations: [],
      commitments: [],
      commitmentSettlements: [],
      savingsGoals: [] as SharedSavingsGoal[],
    });
    const cleanDraft = makeDraft({ id: 'draft-clean-ui' });
    const uncertainDraft = makeDraft({
      id: 'draft-uncertain-ui',
      principalCents: 12000,
      suggestedAccountId: undefined,
      confidence: 'low',
    });
    const reconSummaries = buildAccountReconciliationSummaries({
      accounts,
      entries,
      postings,
      smsDrafts: [cleanDraft],
    });

    const overviewHtml = renderToStaticMarkup(
      React.createElement(FinanceOverviewTab, {
        accounts,
        categories: allCategories,
        entries,
        postings,
        simpleTransactions: [],
        breakdown,
        planningPeriodEnd: null,
        onChangePlanningPeriodEnd: () => {},
        onOpenComposer: () => {},
        onNavigateTab: () => {},
        hasIntegrityNotices: false,
        legacyNoticeDismissed: false,
        onDismissLegacyNotice: () => {},
        pendingSmsDraftCount: 2,
        onOpenSmsDrafts: () => {},
        reconciliationSummaries: reconSummaries,
      })
    );
    assert.ok(overviewHtml.includes('Available to Spend'));
    assert.ok(overviewHtml.includes('Prepaid Card Credit'));
    assert.ok(overviewHtml.includes('This Month Summary'));
    assert.ok(overviewHtml.includes('How it works'));
    assert.ok(overviewHtml.includes('Accounts'));
    assert.ok(overviewHtml.includes('Account Balance Differs from Latest SMS'));
    assert.ok(overviewHtml.includes('Legacy Non-ETB Archive (Read-Only)'));

    const accountsHtml = renderToStaticMarkup(
      React.createElement(FinanceAccountsTab, {
        accounts,
        categories: allCategories,
        entries,
        postings,
        simpleTransactions: [],
        reconciliationSummaries: reconSummaries,
        onSaveAccount: () => ({ ok: true }),
        onToggleArchiveAccount: () => ({ ok: true }),
        onDeleteAccount: () => ({ ok: true }),
        onOpenComposer: () => {},
        onOpenSmsDrafts: () => {},
        onNavigateTab: () => {},
        onRequestConfirm: () => {},
      })
    );
    assert.ok(accountsHtml.includes('Everyday Accounts'));
    assert.ok(accountsHtml.includes('Savings Vaults'));
    assert.ok(accountsHtml.includes('Credit Cards'));
    assert.ok(accountsHtml.includes('CBE Checking'));
    assert.ok(accountsHtml.includes('Some Account Balances Differ from Recent SMS Alerts'));
    assert.ok(accountsHtml.includes('Legacy Non-ETB Archive (Read-Only)'));

    const txHtml = renderToStaticMarkup(
      React.createElement(FinanceTransactionsTab, {
        entries,
        postings,
        accounts,
        categories: allCategories,
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
        onRequestConfirm: () => {},
        pendingSmsDraftCount: 2,
        onOpenSmsDrafts: () => {},
      })
    );
    assert.ok(txHtml.includes('Filters'));
    assert.ok(txHtml.includes('Transfers'));
    assert.ok(txHtml.includes('Shiro Dinner'));
    assert.ok(txHtml.includes('Legacy Non-ETB Entries (1) · Read-Only'));

    const reportsHtml = renderToStaticMarkup(
      React.createElement(FinanceReportsTab, {
        accounts,
        categories: allCategories,
        entries,
        postings,
        debts: [],
        commitments: [],
        breakdown,
        integrityReport: integrity,
        onRefreshState: () => {},
      })
    );
    const incVsExpIdx = reportsHtml.indexOf('Income vs. Expenses');
    const spendingIdx = reportsHtml.indexOf('Where Your Money Goes');
    const statementsIdx = reportsHtml.indexOf('Detailed Statements &amp; Account Balances (ETB)');
    assert.ok(incVsExpIdx > -1 && spendingIdx > -1 && statementsIdx > -1);
    assert.ok(incVsExpIdx < spendingIdx && spendingIdx < statementsIdx);
    assert.ok(reportsHtml.includes('Account Balances (ETB)'));
    assert.equal(
      /<details[^>]*\bopen\b[^>]*>[\s\S]{0,200}Detailed Statements &amp; Account Balances \(ETB\)/.test(
        reportsHtml
      ),
      false,
      'Detailed Statements disclosure must default to collapsed on Web'
    );

    const moreHtml = renderToStaticMarkup(
      React.createElement(FinanceMoreTab, {
        focusSection: 'planning',
        accounts,
        categories: allCategories,
        parties: [],
        entries,
        postings,
        debts: [],
        allocations: [],
        commitments: [],
        commitmentSettlements: [],
        savingsGoals: [],
        budgets: [],
        recurringRules: [],
        simpleTransactions: [],
        availableLiquidCashCents: breakdown.liquidCashCents,
        integrityReport: integrity,
        reconciliationSummaries: reconSummaries,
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
    assert.ok(moreHtml.includes('Planning: Bills, Budgets, Goals &amp; People'));
    assert.ok(moreHtml.includes('Balance Check &amp; Reconciliation'));
    assert.ok(moreHtml.includes('Categories'));
    assert.ok(moreHtml.includes('Advanced Tools, Exports &amp; Diagnostics'));

    const smsHtml = renderToStaticMarkup(
      React.createElement(FinanceSmsDraftsModal, {
        isOpen: true,
        drafts: [cleanDraft, uncertainDraft],
        accounts,
        categories: allCategories,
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
        onDismissDraft: () => ({ ok: true }),
        onApproveDraft: () => ({ ok: true }),
      })
    );
    assert.ok(smsHtml.includes('Inbox ('));
    assert.ok(smsHtml.includes('Notices ('));
    assert.ok(smsHtml.includes('Approved ('));
    assert.ok(smsHtml.includes('Ignored ('));
    assert.ok(smsHtml.includes('Import SMS'));
    assert.ok(smsHtml.includes('Ready'));
    assert.ok(smsHtml.includes('Needs attention'));
    assert.ok(smsHtml.includes('Approve'));
    assert.ok(smsHtml.includes('Edit'));
    assert.ok(smsHtml.includes('Ignore'));
    assert.ok(smsHtml.includes('Details &amp; original SMS'));

    const composerHtml = renderToStaticMarkup(
      React.createElement(FinanceComposerModal, {
        isOpen: true,
        prefill: { nonce: 1, kind: 'expense' },
        accounts,
        categories: allCategories,
        parties: [],
        onClose: () => {},
        onCreateParty: (name: string) => ({
          id: 'p-1',
          name,
          isArchived: false,
          createdAt: '2026-11-12T00:00:00Z',
        }),
        onSubmit: () => ({ ok: true }),
      })
    );
    assert.ok(composerHtml.includes('Record Transaction'));
    assert.ok(composerHtml.includes('Split &amp; Loans (Split Expense, Lend, Borrow)'));
  });

  it('5. Static inspection confirms Stage 4 Web and Flutter Finance files obey zero-hardcoded-color governance and clean Stage 3 copy rules', () => {
    const webFinanceFiles = [
      'src/components/DaywellFinanceModule.tsx',
      'src/components/finance/FinanceOverviewTab.tsx',
      'src/components/finance/FinanceTransactionsTab.tsx',
      'src/components/finance/FinanceAccountsTab.tsx',
      'src/components/finance/FinanceReportsTab.tsx',
      'src/components/finance/FinanceMoreTab.tsx',
      'src/components/finance/FinanceComposerModal.tsx',
      'src/components/finance/FinanceSmsDraftsModal.tsx',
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
    for (const rel of webFinanceFiles) {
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

    const flutterFinanceFiles = [
      'flutter_app/lib/ui/screens/finance_view.dart',
      'flutter_app/lib/ui/screens/finance/finance_overview_tab.dart',
      'flutter_app/lib/ui/screens/finance/finance_transactions_tab.dart',
      'flutter_app/lib/ui/screens/finance/finance_accounts_tab.dart',
      'flutter_app/lib/ui/screens/finance/finance_reports_tab.dart',
      'flutter_app/lib/ui/screens/finance/finance_more_tab.dart',
      'flutter_app/lib/ui/screens/finance/finance_composer_sheet.dart',
      'flutter_app/lib/ui/screens/finance/finance_sms_drafts_sheet.dart',
      'flutter_app/lib/ui/screens/finance/finance_setup_wizard.dart',
    ];
    for (const rel of flutterFinanceFiles) {
      const src = fs.readFileSync(path.join(REPO_ROOT, rel), 'utf8');
      assert.equal(
        /Color\(\s*0x/i.test(src),
        false,
        `${rel} must contain zero raw Color(0x...) literals`
      );
      const materialColors = (src.match(/\bColors\.[a-zA-Z0-9_]+/g) || []).filter(
        (m) => m !== 'Colors.transparent'
      );
      assert.equal(
        materialColors.length,
        0,
        `${rel} must contain zero Material Colors.* literals, found: ${materialColors.join(', ')}`
      );
    }
  });
});
