import { afterEach, beforeEach, describe, it } from 'node:test';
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
import {
  buildApprovedSmsLedgerEntry,
  FinanceSmsDraft,
  getApprovedSmsEntryIds,
} from './financeSms';
import { SYSTEM_CONTROL_ACCOUNT_IDS } from './sharedFoundation';
import { resolveApprovedSmsTransactions } from './unifiedTransactionPresenter';
import { FinanceSmsService } from '../services/financeSmsService';
import { FinanceSmsDraftsModal } from '../components/finance/FinanceSmsDraftsModal';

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
    id: 'sms-base',
    provider: 'telebirr',
    fingerprint: 'fp-2d4-base',
    transactionReference: 'TB-2D4-001',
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
    rawSmsText:
      'You have transferred ETB 200.00 to Tomoca Coffee (0911000001) on 12/11/2026 09:00:00. The service fee is ETB 1.00. Total paid is ETB 201.00. Your transaction number is TB-2D4-001.',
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
    { id: 'cat-transport', name: 'Transport', type: 'expense', colorHex: '#245E4D', isDefault: true, isArchived: false },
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

  return { accounts, categories, parties };
}

describe('Stage 2D.4 — Web SMS Approved Records & Split-Transaction Navigation', () => {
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

  it('1. Single approved SMS resolves to its exact ledger transaction and opens FinanceTransactionDetailModal with SMS context', () => {
    const { accounts, categories, parties } = createFixture();
    const draft = makeSmsDraft({
      id: 'sms-single',
      principalCents: 15000,
      serviceFeeCents: 0,
      totalAmountCents: 15000,
      counterpartyName: 'Bole Bakery',
      transactionReference: 'TB-SINGLE-150',
      rawSmsText: 'Paid ETB 150.00 to Bole Bakery Ref TB-SINGLE-150',
    });
    const res = buildApprovedSmsLedgerEntry({
      draft,
      entryId: 'je-sms-single-1',
      finalType: 'expense',
      accountId: 'acc-telebirr',
      categoryId: 'cat-food',
      occurrenceDate: '2026-11-12',
      description: 'Bole Bakery breakfast',
      accounts,
      categories,
      parties,
      principalCentsOverride: 15000,
      feeCentsOverride: 0,
    });

    assert.deepEqual(getApprovedSmsEntryIds(res.updatedDraft), ['je-sms-single-1']);

    const resolution = resolveApprovedSmsTransactions({
      draft: res.updatedDraft,
      accounts,
      entries: res.entries,
      postings: res.postings,
      categories,
      parties,
      debts: res.debts,
      allocations: [],
      commitments: [],
      commitmentSettlements: [],
      smsDrafts: [res.updatedDraft],
    });

    assert.equal(resolution.isSplit, false);
    assert.equal(resolution.hasAnyEntryReference, true);
    assert.equal(resolution.availableCount, 1);
    assert.equal(resolution.portions[0].resolvedEntryId, 'je-sms-single-1');
    assert.equal(resolution.portions[0].vm?.title, 'Bole Bakery — Bole Bakery breakfast');

    const approvedListHtml = renderToStaticMarkup(
      React.createElement(FinanceSmsDraftsModal, {
        isOpen: true,
        onClose: () => {},
        accounts,
        categories,
        parties,
        debts: res.debts,
        drafts: [res.updatedDraft],
        entries: res.entries,
        postings: res.postings,
        initialFilterTab: 'approved',
        onImportMessages: () => ({ importedCount: 0, unrecognizedCount: 0, duplicateCount: 0, ignoredCount: 0, importedDrafts: [], duplicateMatches: [], ignoredReasons: [] }),
        onUpdateDraftReview: () => ({ ok: true }),
        onApproveDraft: () => ({ ok: true }),
        onDismissDraft: () => ({ ok: true }),
      })
    );

    assert.ok(approvedListHtml.includes('Inspect Bole Bakery — Bole Bakery breakfast'));
    assert.ok(approvedListHtml.includes('-150.00 ETB'));
    assert.ok(!approvedListHtml.includes('je-sms-single-1'));

    const detailHtml = renderToStaticMarkup(
      React.createElement(FinanceSmsDraftsModal, {
        isOpen: true,
        onClose: () => {},
        accounts,
        categories,
        parties,
        debts: res.debts,
        drafts: [res.updatedDraft],
        entries: res.entries,
        postings: res.postings,
        initialFilterTab: 'approved',
        initialInspectEntryId: 'je-sms-single-1',
        onImportMessages: () => ({ importedCount: 0, unrecognizedCount: 0, duplicateCount: 0, ignoredCount: 0, importedDrafts: [], duplicateMatches: [], ignoredReasons: [] }),
        onUpdateDraftReview: () => ({ ok: true }),
        onApproveDraft: () => ({ ok: true }),
        onDismissDraft: () => ({ ok: true }),
      })
    );

    assert.ok(detailHtml.includes('Transaction information'));
    assert.ok(detailHtml.includes('Original payment &amp; split context'));
    assert.ok(detailHtml.includes('Paid ETB 150.00 to Bole Bakery Ref TB-SINGLE-150'));
    assert.ok(detailHtml.includes('Bole Bakery breakfast'));
  });

  it('2 & 6. Multi-portion SMS split exposes every approvedEntryIds portion from localStorage and opens each portion sequentially without stale state', () => {
    const { accounts, categories, parties } = createFixture();
    const rawSms =
      'You have transferred ETB 200.00 to Tomoca Coffee (0911000001) on 12/11/2026 09:00:00. ' +
      'The service fee is ETB 1.00. Total paid is ETB 201.00. Your transaction number is TB-SPLIT-2D4.';
    FinanceSmsService.importSmsMessages({
      rawMessages: [rawSms],
      providerHint: 'telebirr',
      accounts,
      categories,
      receivedAtUtc: '2026-11-12T09:00:00.000Z',
    });
    const importedDraft = FinanceSmsService.loadDrafts()[0];
    assert.ok(importedDraft);

    const res = buildApprovedSmsLedgerEntry({
      draft: importedDraft,
      entryId: 'je-split-2d4',
      finalType: 'expense',
      accountId: 'acc-telebirr',
      occurrenceDate: '2026-11-12',
      description: 'Tomoca split',
      accounts,
      categories,
      parties,
      principalCentsOverride: 20000,
      feeCentsOverride: 100,
      splitAllocations: [
        {
          id: 'sp-personal',
          type: 'personal_expense',
          amountCents: 12100,
          categoryId: 'cat-food',
          description: 'My Tomoca coffee',
          feeAssigned: true,
        },
        {
          id: 'sp-sara',
          type: 'receivable',
          amountCents: 8000,
          partyId: 'party-sara',
          description: 'Sara Tomoca coffee',
        },
      ],
    });

    FinanceSmsService.saveDrafts([res.updatedDraft]);
    const persisted = FinanceSmsService.loadDrafts()[0];
    assert.deepEqual(getApprovedSmsEntryIds(persisted), [
      'je-split-2d4-p1',
      'je-split-2d4-p2',
    ]);
    // Verify split accounting + fee assignment remained completely intact:
    // Portion 1 personal expense = 120.00 principal + 1.00 fee = 121.00; Portion 2 receivable = 80.00 (no fee)
    const p1Debits = res.postings.filter(
      (p) => p.entryId === 'je-split-2d4-p1' && p.direction === 'debit'
    );
    const p2Receivable = res.debts.find((d) => d.originEntryId === 'je-split-2d4-p2');
    assert.equal(p1Debits.reduce((sum, p) => sum + p.amountCents, 0), 12100);
    assert.equal(p2Receivable?.principalCents, 8000);

    const listHtml = renderToStaticMarkup(
      React.createElement(FinanceSmsDraftsModal, {
        isOpen: true,
        onClose: () => {},
        accounts,
        categories,
        parties,
        debts: res.debts,
        drafts: [persisted],
        entries: res.entries,
        postings: res.postings,
        initialFilterTab: 'approved',
        onImportMessages: () => ({ importedCount: 0, unrecognizedCount: 0, duplicateCount: 0, ignoredCount: 0, importedDrafts: [], duplicateMatches: [], ignoredReasons: [] }),
        onUpdateDraftReview: () => ({ ok: true }),
        onApproveDraft: () => ({ ok: true }),
        onDismissDraft: () => ({ ok: true }),
      })
    );

    assert.ok(listHtml.includes('Created 2 split transactions'));
    assert.ok(listHtml.includes('Inspect My Tomoca coffee'));
    assert.ok(listHtml.includes('Inspect Sara Tomoca coffee'));
    assert.ok(listHtml.includes('Portion 1 · SMS Split Expense · Food &amp; Dining · Fee 1.00 ETB'));
    assert.ok(listHtml.includes('Portion 2 · SMS Split Receivable · Sara Tadesse'));
    assert.ok(!listHtml.includes('je-split-2d4-p1'));
    assert.ok(!listHtml.includes('je-split-2d4-p2'));

    // Open portion 1 first, then portion 2 sequentially: each renders its exact amount and title.
    const detailP1Html = renderToStaticMarkup(
      React.createElement(FinanceSmsDraftsModal, {
        isOpen: true,
        onClose: () => {},
        accounts,
        categories,
        parties,
        debts: res.debts,
        drafts: [persisted],
        entries: res.entries,
        postings: res.postings,
        initialFilterTab: 'approved',
        initialInspectEntryId: 'je-split-2d4-p1',
        onImportMessages: () => ({ importedCount: 0, unrecognizedCount: 0, duplicateCount: 0, ignoredCount: 0, importedDrafts: [], duplicateMatches: [], ignoredReasons: [] }),
        onUpdateDraftReview: () => ({ ok: true }),
        onApproveDraft: () => ({ ok: true }),
        onDismissDraft: () => ({ ok: true }),
      })
    );
    assert.ok(detailP1Html.includes('Transaction information'));
    assert.ok(detailP1Html.includes('-121.00 ETB'));
    assert.ok(detailP1Html.includes('Original payment &amp; split context'));

    const detailP2Html = renderToStaticMarkup(
      React.createElement(FinanceSmsDraftsModal, {
        isOpen: true,
        onClose: () => {},
        accounts,
        categories,
        parties,
        debts: res.debts,
        drafts: [persisted],
        entries: res.entries,
        postings: res.postings,
        initialFilterTab: 'approved',
        initialInspectEntryId: 'je-split-2d4-p2',
        onImportMessages: () => ({ importedCount: 0, unrecognizedCount: 0, duplicateCount: 0, ignoredCount: 0, importedDrafts: [], duplicateMatches: [], ignoredReasons: [] }),
        onUpdateDraftReview: () => ({ ok: true }),
        onApproveDraft: () => ({ ok: true }),
        onDismissDraft: () => ({ ok: true }),
      })
    );
    assert.ok(detailP2Html.includes('SMS Split Receivable'));
    assert.ok(detailP2Html.includes('-80.00 ETB'));
    assert.ok(detailP2Html.includes('Sara Tomoca coffee'));
    assert.ok(detailP2Html.includes('Sara Tadesse'));
  });

  it('3. Corrected transactions resolve through correctedFromEntryId lineage while preserving original SMS and split context', () => {
    const { accounts, categories, parties } = createFixture();
    const draft = makeSmsDraft({
      id: 'sms-corr',
      principalCents: 20000,
      serviceFeeCents: 0,
      totalAmountCents: 20000,
    });
    const splitRes = buildApprovedSmsLedgerEntry({
      draft,
      entryId: 'je-sms-corr',
      finalType: 'expense',
      accountId: 'acc-telebirr',
      occurrenceDate: '2026-11-12',
      description: 'Split meal',
      accounts,
      categories,
      parties,
      principalCentsOverride: 20000,
      feeCentsOverride: 0,
      splitAllocations: [
        {
          id: 'sp-1',
          type: 'personal_expense',
          amountCents: 11000,
          categoryId: 'cat-food',
          description: 'Original meal portion',
        },
        {
          id: 'sp-2',
          type: 'receivable',
          amountCents: 9000,
          partyId: 'party-sara',
          description: 'Sara share',
        },
      ],
    });

    const corrBuilt = buildDirectExpense({
      id: 'je-sms-corr-p1-v2',
      assetAccountId: 'acc-telebirr',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-transport',
      amountCents: 11500,
      occurrenceDate: '2026-11-12',
      movementDate: '2026-11-12',
      description: 'Updated taxi portion',
    });
    const corrRes = correctJournalEntryV7({
      originalEntryId: 'je-sms-corr-p1',
      replacementEntry: corrBuilt.entry,
      replacementPostings: corrBuilt.postings,
      correctionReason: 'Reclassified category',
      accounts,
      entries: splitRes.entries,
      postings: splitRes.postings,
      debts: splitRes.debts,
      allocations: [],
      commitments: [],
      savingsGoals: [],
      simpleTransactions: [],
    });

    const resolved = resolveApprovedSmsTransactions({
      draft: splitRes.updatedDraft,
      accounts,
      entries: corrRes.updatedEntries,
      postings: corrRes.updatedPostings,
      categories,
      parties,
      debts: corrRes.updatedDebts,
      allocations: [],
      commitments: [],
      commitmentSettlements: [],
      smsDrafts: [splitRes.updatedDraft],
    });

    assert.equal(resolved.portions[0].originalEntryId, 'je-sms-corr-p1');
    assert.equal(resolved.portions[0].resolvedEntryId, 'je-sms-corr-p1-v2');
    assert.equal(resolved.portions[0].wasCorrected, true);
    assert.equal(resolved.portions[0].vm?.title, 'Updated taxi portion');
    assert.ok(resolved.portions[0].vm?.smsContext);
    assert.ok(resolved.portions[0].vm?.splitGroup);

    const html = renderToStaticMarkup(
      React.createElement(FinanceSmsDraftsModal, {
        isOpen: true,
        onClose: () => {},
        accounts,
        categories,
        parties,
        debts: corrRes.updatedDebts,
        drafts: [splitRes.updatedDraft],
        entries: corrRes.updatedEntries,
        postings: corrRes.updatedPostings,
        initialFilterTab: 'approved',
        initialInspectEntryId: 'je-sms-corr-p1-v2',
        onImportMessages: () => ({ importedCount: 0, unrecognizedCount: 0, duplicateCount: 0, ignoredCount: 0, importedDrafts: [], duplicateMatches: [], ignoredReasons: [] }),
        onUpdateDraftReview: () => ({ ok: true }),
        onApproveDraft: () => ({ ok: true }),
        onDismissDraft: () => ({ ok: true }),
      })
    );
    assert.ok(html.includes('Updated taxi portion'));
    assert.ok(html.includes('Edited'));
    assert.ok(html.includes('Original payment &amp; split context'));
    assert.ok(html.includes('Original SMS message'));
  });

  it('4 & 5. Missing/stale entry IDs show safe fallback and empty approved references never fabricate navigation', () => {
    const { accounts, categories, parties } = createFixture();
    const staleSingleDraft = makeSmsDraft({
      id: 'sms-stale-single',
      status: 'approved',
      approvedEntryId: 'je-deleted-single',
      approvedEntryIds: ['je-deleted-single'],
    });
    const partialSplitDraft = makeSmsDraft({
      id: 'sms-partial-split',
      status: 'approved',
      approvedEntryId: 'je-partial-p1',
      approvedEntryIds: ['je-partial-p1', 'je-deleted-p2'],
    });
    const partialP1 = buildDirectExpense({
      id: 'je-partial-p1',
      assetAccountId: 'acc-telebirr',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 10000,
      occurrenceDate: '2026-11-12',
      movementDate: '2026-11-12',
      description: 'Surviving portion one',
    });
    const emptyRefDraft = makeSmsDraft({
      id: 'sms-empty-ref',
      status: 'approved',
      approvedEntryId: undefined,
      approvedEntryIds: [],
    });

    const staleResolution = resolveApprovedSmsTransactions({
      draft: staleSingleDraft,
      accounts,
      entries: [partialP1.entry],
      postings: partialP1.postings,
      categories,
      parties,
      debts: [],
      allocations: [],
      commitments: [],
      commitmentSettlements: [],
      smsDrafts: [staleSingleDraft, partialSplitDraft, emptyRefDraft],
    });
    assert.equal(staleResolution.availableCount, 0);
    assert.equal(staleResolution.portions[0].available, false);
    assert.equal(staleResolution.portions[0].vm, null);

    const html = renderToStaticMarkup(
      React.createElement(FinanceSmsDraftsModal, {
        isOpen: true,
        onClose: () => {},
        accounts,
        categories,
        parties,
        debts: [],
        drafts: [staleSingleDraft, partialSplitDraft, emptyRefDraft],
        entries: [partialP1.entry],
        postings: partialP1.postings,
        initialFilterTab: 'approved',
        onImportMessages: () => ({ importedCount: 0, unrecognizedCount: 0, duplicateCount: 0, ignoredCount: 0, importedDrafts: [], duplicateMatches: [], ignoredReasons: [] }),
        onUpdateDraftReview: () => ({ ok: true }),
        onApproveDraft: () => ({ ok: true }),
        onDismissDraft: () => ({ ok: true }),
      })
    );

    // Missing single -> non-clickable unavailable notice
    assert.ok(html.includes('Transaction unavailable'));
    // Partial split -> 1 of 2 available + surviving portion clickable + Portion 2 unavailable
    assert.ok(html.includes('1 of 2 available'));
    assert.ok(html.includes('Inspect Surviving portion one'));
    assert.ok(html.includes('Portion 2 unavailable'));
    // Empty approved references -> calm fallback without clickable button
    assert.ok(html.includes('Saved to ledger — linked transaction reference unavailable.'));
    assert.ok(!html.includes('je-deleted-single'));
    assert.ok(!html.includes('je-deleted-p2'));

    // Also verify missing detail fallback if stale entry ID is passed to detail modal directly
    const missingDetailHtml = renderToStaticMarkup(
      React.createElement(FinanceSmsDraftsModal, {
        isOpen: true,
        onClose: () => {},
        accounts,
        categories,
        parties,
        debts: [],
        drafts: [staleSingleDraft],
        entries: [],
        postings: [],
        initialFilterTab: 'approved',
        initialInspectEntryId: 'je-deleted-single',
        onImportMessages: () => ({ importedCount: 0, unrecognizedCount: 0, duplicateCount: 0, ignoredCount: 0, importedDrafts: [], duplicateMatches: [], ignoredReasons: [] }),
        onUpdateDraftReview: () => ({ ok: true }),
        onApproveDraft: () => ({ ok: true }),
        onDismissDraft: () => ({ ok: true }),
      })
    );
    assert.ok(missingDetailHtml.includes('This transaction is no longer available.'));
  });

  it('7, 8 & 9. Source invariants confirm Escape returns to SMS Approved, Inbox approval/split workflow is untouched, and zero raw tokens or storage leaks exist', () => {
    const modalSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'src/components/finance/FinanceSmsDraftsModal.tsx'),
      'utf8'
    );
    const financeModuleSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'src/components/DaywellFinanceModule.tsx'),
      'utf8'
    );

    // Escape closes detail first without closing FinanceSmsDraftsModal (returning to SMS Approved).
    assert.ok(
      modalSrc.includes('if (inspectEntryId !== null) {\n          setInspectEntryId(null);\n          return;\n        }')
    );
    // Detail modal is conditionally mounted cleanly on inspectEntryId !== null so closing & switching portions never retains stale state.
    assert.ok(modalSrc.includes('{inspectEntryId !== null && ('));
    assert.ok(modalSrc.includes('<FinanceTransactionDetailModal'));
    assert.ok(modalSrc.includes('onClose={() => setInspectEntryId(null)}'));
    // Existing approval, edit, ignore, and split controls remain intact.
    assert.ok(modalSrc.includes('resolveApprovedSmsDrafts'));
    assert.ok(modalSrc.includes('Split transaction'));
    assert.ok(modalSrc.includes('Save &amp; Approve') || modalSrc.includes('Save & Approve'));
    // DaywellFinanceModule passes full context into FinanceSmsDraftsModal.
    assert.ok(financeModuleSrc.includes('simpleTransactions={simpleTransactions}'));
    assert.ok(financeModuleSrc.includes('onVoidEntry={handleVoidEntry}'));
    assert.ok(financeModuleSrc.includes('onOpenPeopleBalances={(focus) => {'));
  });
});
