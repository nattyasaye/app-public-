import { afterEach, beforeEach, describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import {
  Account,
  buildBorrowMoney,
  buildDebtSettlement,
  buildDebtWriteOff,
  buildLendMoney,
  buildNonCashDebtSettlement,
  buildOpeningDebt,
  buildVoidEntry,
  Debt,
  JournalEntry,
  Party,
  Posting,
  SettlementAllocation,
  TransactionCategory,
} from './doubleEntryFinance';
import {
  correctJournalEntryV7,
  verifyFinanceV7Integrity,
} from './financeV7Engine';
import { buildApprovedSmsLedgerEntry, FinanceSmsDraft } from './financeSms';
import { SYSTEM_CONTROL_ACCOUNT_IDS } from './sharedFoundation';
import {
  resolveDebtHistories,
  resolveDebtHistoryTransactions,
} from './unifiedTransactionPresenter';
import {
  FinancePlanTab,
  resolvePeopleBalancesFocus,
} from '../components/finance/FinancePlanTab';
import { FinanceMoreTab } from '../components/finance/FinanceMoreTab';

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
    {
      id: 'acc-usd',
      name: 'Legacy USD Cash',
      type: 'asset',
      subType: 'cash',
      currencyCode: 'USD',
      openingBalanceCents: 50000,
      openingBalanceDate: '2026-01-01',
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
    {
      id: 'party-dawit',
      name: 'Dawit Bekele',
      partyType: 'person',
      isArchived: false,
      createdAt: now,
    },
  ];

  return { accounts, categories, parties };
}

function makePlanTabProps(overrides: Partial<React.ComponentProps<typeof FinancePlanTab>> = {}): React.ComponentProps<typeof FinancePlanTab> {
  const { accounts, categories, parties } = createFixture();
  return {
    accounts,
    categories,
    parties,
    entries: [],
    postings: [],
    debts: [],
    allocations: [],
    commitments: [],
    commitmentSettlements: [],
    savingsGoals: [],
    budgets: [],
    recurringRules: [],
    smsDrafts: [],
    simpleTransactions: [],
    availableLiquidCashCents: 3300000,
    onAddCommitment: () => ({ ok: true }),
    onRecordCommitmentSettlement: () => ({ ok: true }),
    onVoidCommitmentSettlement: () => ({ ok: true }),
    onMarkLegacyUnpaid: () => {},
    onOpenComposer: () => {},
    onVoidEntry: () => ({ ok: true }),
    onRestoreEntry: () => ({ ok: true }),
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
    ...overrides,
  };
}

describe('Stage 2D.5 — Web People & Balances History Integration', () => {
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

  it('1. Original debt transaction (lend, borrow, opening_debt, and SMS split receivable) resolves exact entry and preserves SMS/split context', () => {
    const { accounts, categories, parties } = createFixture();
    const lend = buildLendMoney({
      entryId: 'je-lend-sara',
      debtId: 'debt-lend-sara',
      partyId: 'party-sara',
      sourceAssetAccountId: 'acc-cbe',
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      amountCents: 50000,
      date: '2026-11-11',
      movementDate: '2026-11-11',
      description: 'Camera lens deposit',
    });
    const borrow = buildBorrowMoney({
      entryId: 'je-borrow-dawit',
      debtId: 'debt-borrow-dawit',
      partyId: 'party-dawit',
      destAssetAccountId: 'acc-telebirr',
      payableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.payable,
      amountCents: 30000,
      date: '2026-11-12',
      movementDate: '2026-11-12',
      description: 'Studio advance',
    });
    const opening = buildOpeningDebt({
      entryId: 'je-open-sara',
      debtId: 'debt-open-sara',
      debtType: 'receivable',
      partyId: 'party-sara',
      principalCents: 15000,
      occurrenceDate: '2026-11-01',
      description: 'Prior taxi split',
    });

    const smsDraft: FinanceSmsDraft = {
      id: 'sms-split-pb',
      provider: 'telebirr',
      fingerprint: 'fp-2d5-split',
      transactionReference: 'TB-2D5-SPLIT',
      suggestedType: 'expense',
      direction: 'outgoing',
      principalCents: 20000,
      serviceFeeCents: 0,
      vatCents: 0,
      otherChargesCents: 0,
      totalAmountCents: 20000,
      hasAmountMismatch: false,
      currencyCode: 'ETB',
      counterpartyName: 'Tomoca Coffee',
      transactionDateIso: '2026-11-13',
      receivedAtUtc: '2026-11-13T10:00:00.000Z',
      confidence: 'high',
      status: 'needs_review',
      isNonLedgerNotice: false,
      suggestedAccountId: 'acc-telebirr',
      rawSmsText: 'Paid ETB 200.00 to Tomoca Coffee Ref TB-2D5-SPLIT',
      createdAt: '2026-11-13T10:00:00.000Z',
      updatedAt: '2026-11-13T10:00:00.000Z',
    };
    const smsSplit = buildApprovedSmsLedgerEntry({
      draft: smsDraft,
      entryId: 'je-sms-pb',
      finalType: 'expense',
      accountId: 'acc-telebirr',
      occurrenceDate: '2026-11-13',
      description: 'Tomoca split',
      accounts,
      categories,
      parties,
      principalCentsOverride: 20000,
      feeCentsOverride: 0,
      splitAllocations: [
        {
          id: 'sp-1',
          type: 'personal_expense',
          amountCents: 12000,
          categoryId: 'cat-food',
          description: 'My coffee',
        },
        {
          id: 'sp-2',
          type: 'receivable',
          amountCents: 8000,
          partyId: 'party-sara',
          description: 'Sara coffee portion',
        },
      ],
    });
    const smsDebt = smsSplit.debts[0];

    const entries = [lend.entry, borrow.entry, opening.entry, ...smsSplit.entries];
    const postings = [...lend.postings, ...borrow.postings, ...opening.postings, ...smsSplit.postings];
    const debts = [lend.debt, borrow.debt, opening.debt, smsDebt];

    const lendRes = resolveDebtHistoryTransactions({
      debt: lend.debt,
      accounts,
      entries,
      postings,
      categories,
      parties,
      debts,
      smsDrafts: [smsSplit.updatedDraft],
    });
    assert.equal(lendRes.origin.available, true);
    assert.equal(lendRes.origin.resolvedEntryId, 'je-lend-sara');
    assert.equal(lendRes.origin.vm?.transactionType, 'lend');
    assert.equal(lendRes.origin.vm?.amountCents, 50000);

    const smsDebtRes = resolveDebtHistoryTransactions({
      debt: smsDebt,
      accounts,
      entries,
      postings,
      categories,
      parties,
      debts,
      smsDrafts: [smsSplit.updatedDraft],
    });
    assert.equal(smsDebtRes.origin.available, true);
    assert.equal(smsDebtRes.origin.resolvedEntryId, smsDebt.originEntryId);
    assert.ok(smsDebtRes.origin.vm?.smsContext);
    assert.equal(smsDebtRes.origin.vm?.splitGroup?.portions.length, 2);

    const planHtml = renderToStaticMarkup(
      React.createElement(
        FinancePlanTab,
        makePlanTabProps({
          accounts,
          categories,
          parties,
          entries,
          postings,
          debts,
          smsDrafts: [smsSplit.updatedDraft],
          initialInspectEntryId: smsDebt.originEntryId,
        })
      )
    );
    assert.ok(planHtml.includes('data-inspect-kind="origin"'));
    assert.ok(planHtml.includes('Camera lens deposit'));
    assert.ok(planHtml.includes('Studio advance'));
    assert.ok(planHtml.includes('Prior taxi split'));
    assert.ok(planHtml.includes('Sara coffee portion'));
    assert.ok(planHtml.includes('Original payment &amp; split context'));
    assert.ok(planHtml.includes('Paid ETB 200.00 to Tomoca Coffee Ref TB-2D5-SPLIT'));
    // Zero raw internal entry IDs displayed in visible debt history cards
    const historySection = planHtml.split('Debts (Receivables')[1] ?? '';
    assert.ok(!historySection.includes('je-lend-sara</span>'));
    assert.ok(!historySection.includes('>je-lend-sara<'));
  });

  it('2, 3, 4 & 8. Repayments, non-cash settlements (incl. voided), and write-offs open distinct entries cleanly and preserve context sequentially', () => {
    const { accounts, categories, parties } = createFixture();
    const lend = buildLendMoney({
      entryId: 'je-lend-1',
      debtId: 'debt-multi-history',
      partyId: 'party-sara',
      sourceAssetAccountId: 'acc-cbe',
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      amountCents: 100000,
      date: '2026-11-01',
      movementDate: '2026-11-01',
      description: 'Equipment advance',
    });

    const repay1 = buildDebtSettlement({
      settlementEntryId: 'je-repay-1',
      debt: lend.debt,
      settlementAccountId: 'acc-cbe',
      debtAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      allocatedPrincipalCents: 30000,
      settlementDate: '2026-11-05',
      description: 'First cash repayment',
    });
    const nonCash = buildNonCashDebtSettlement({
      settlementEntryId: 'je-noncash-1',
      debt: repay1.updatedDebt,
      allocatedPrincipalCents: 20000,
      settlementDate: '2026-11-08',
      description: 'Offset groceries receipt',
    });
    const repay2 = buildDebtSettlement({
      settlementEntryId: 'je-repay-2',
      debt: nonCash.updatedDebt,
      settlementAccountId: 'acc-telebirr',
      debtAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      allocatedPrincipalCents: 10000,
      settlementDate: '2026-11-09',
      description: 'Voided duplicate repayment',
    });
    const voidedRepay2 = buildVoidEntry(
      repay2.entry,
      'Duplicate cash transfer'
    ).updatedEntry;
    const debtAfterVoid: Debt = {
      ...nonCash.updatedDebt,
      outstandingCents: 50000,
    };
    const writeOff = buildDebtWriteOff({
      writeOffEntryId: 'je-writeoff-1',
      debt: debtAfterVoid,
      debtAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      writeOffAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      writeOffCents: 50000,
      date: '2026-11-12',
      reason: 'Agreed partial forgiveness',
    });

    const entries: JournalEntry[] = [
      lend.entry,
      repay1.entry,
      nonCash.entry,
      voidedRepay2,
      writeOff.entry,
    ];
    const postings: Posting[] = [
      ...lend.postings,
      ...repay1.postings,
      ...nonCash.postings,
      ...repay2.postings,
      ...writeOff.postings,
    ];
    const allocations: SettlementAllocation[] = [
      repay1.allocation,
      nonCash.allocation,
      repay2.allocation,
    ];
    const debts: Debt[] = [writeOff.updatedDebt];

    const history = resolveDebtHistoryTransactions({
      debt: writeOff.updatedDebt,
      accounts,
      entries,
      postings,
      categories,
      parties,
      debts,
      allocations,
    });

    assert.equal(history.origin.resolvedEntryId, 'je-lend-1');
    assert.equal(history.settlements.length, 3);
    assert.equal(history.settlements[0].resolvedEntryId, 'je-repay-2');
    assert.equal(history.settlements[0].kind, 'repayment');
    assert.equal(history.settlements[0].isVoided, true);
    assert.equal(history.settlements[1].resolvedEntryId, 'je-noncash-1');
    assert.equal(history.settlements[1].kind, 'non_cash_settlement');
    assert.equal(history.settlements[1].isNonCash, true);
    assert.equal(history.settlements[2].resolvedEntryId, 'je-repay-1');
    assert.equal(history.settlements[2].kind, 'repayment');
    assert.equal(history.writeOff?.resolvedEntryId, 'je-writeoff-1');
    assert.equal(history.writeOff?.kind, 'write_off');

    const listHtml = renderToStaticMarkup(
      React.createElement(
        FinancePlanTab,
        makePlanTabProps({
          accounts,
          categories,
          parties,
          entries,
          postings,
          debts,
          allocations,
        })
      )
    );
    assert.ok(listHtml.includes('Repayment · 2026-11-05'));
    assert.ok(listHtml.includes('Settlement (Non-Cash) · 2026-11-08'));
    assert.ok(listHtml.includes('Repayment · 2026-11-09'));
    assert.ok(listHtml.includes('Voided'));
    assert.ok(listHtml.includes('Write-off · Debt Write-off / Forgiveness: Agreed partial forgiveness'));
    assert.ok(listHtml.includes('data-inspect-kind="repayment"'));
    assert.ok(listHtml.includes('data-inspect-kind="non_cash_settlement"'));
    assert.ok(listHtml.includes('data-inspect-kind="write_off"'));

    // Sequentially inspect Repayment 1 -> Non-cash settlement -> Write-off without stale data
    const repayDetailHtml = renderToStaticMarkup(
      React.createElement(
        FinancePlanTab,
        makePlanTabProps({
          accounts,
          categories,
          parties,
          entries,
          postings,
          debts,
          allocations,
          initialInspectEntryId: 'je-repay-1',
        })
      )
    );
    const repayDialogHtml = repayDetailHtml.slice(repayDetailHtml.lastIndexOf('role="dialog"'));
    assert.ok(repayDialogHtml.includes('First cash repayment'));
    assert.ok(repayDialogHtml.includes('+300.00 ETB'));

    const nonCashDetailHtml = renderToStaticMarkup(
      React.createElement(
        FinancePlanTab,
        makePlanTabProps({
          accounts,
          categories,
          parties,
          entries,
          postings,
          debts,
          allocations,
          initialInspectEntryId: 'je-noncash-1',
        })
      )
    );
    const nonCashDialogHtml = nonCashDetailHtml.slice(nonCashDetailHtml.lastIndexOf('role="dialog"'));
    assert.ok(nonCashDialogHtml.includes('Non-Cash Settlement'));
    assert.ok(nonCashDialogHtml.includes('Offset groceries receipt'));
    assert.ok(!nonCashDialogHtml.includes('First cash repayment'));

    const writeOffDetailHtml = renderToStaticMarkup(
      React.createElement(
        FinancePlanTab,
        makePlanTabProps({
          accounts,
          categories,
          parties,
          entries,
          postings,
          debts,
          allocations,
          initialInspectEntryId: 'je-writeoff-1',
        })
      )
    );
    const writeOffDialogHtml = writeOffDetailHtml.slice(writeOffDetailHtml.lastIndexOf('role="dialog"'));
    assert.ok(writeOffDialogHtml.includes('Debt Write-Off'));
    assert.ok(writeOffDialogHtml.includes('Agreed partial forgiveness'));
    assert.ok(!writeOffDialogHtml.includes('Offset groceries receipt'));
  });

  it('5. Corrected-entry lineage (correctedFromEntryId) resolves active replacement entries for origin, settlement, and write-off', () => {
    const { accounts, categories, parties } = createFixture();
    const origLend = buildLendMoney({
      entryId: 'je-lend-v1',
      debtId: 'debt-corr-lineage',
      partyId: 'party-sara',
      sourceAssetAccountId: 'acc-cbe',
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      amountCents: 60000,
      date: '2026-11-01',
      movementDate: '2026-11-01',
      description: 'Original loan description',
    });
    const replacedLend = buildLendMoney({
      entryId: 'je-lend-v2',
      debtId: 'debt-corr-lineage',
      partyId: 'party-sara',
      sourceAssetAccountId: 'acc-telebirr',
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      amountCents: 65000,
      date: '2026-11-01',
      movementDate: '2026-11-01',
      description: 'Corrected camera loan via Telebirr',
    });
    const origLendSuperseded = buildVoidEntry(
      origLend.entry,
      'Corrected source account and amount'
    ).updatedEntry;
    const replacedLendEntry: JournalEntry = {
      ...replacedLend.entry,
      correctedFromEntryId: 'je-lend-v1',
    };

    const activeDebt = origLend.debt;
    const settleV1 = buildDebtSettlement({
      settlementEntryId: 'je-settle-v1',
      debt: activeDebt,
      settlementAccountId: 'acc-cbe',
      debtAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      allocatedPrincipalCents: 20000,
      settlementDate: '2026-11-04',
      description: 'Repayment v1',
    });
    const settleV2: JournalEntry = {
      ...settleV1.entry,
      id: 'je-settle-v2',
      description: 'Corrected repayment v2',
      correctedFromEntryId: 'je-settle-v1',
    };
    const settleV1Superseded = buildVoidEntry(
      settleV1.entry,
      'Replaced by corrected settlement'
    ).updatedEntry;
    const settleV2Postings = settleV1.postings.map((p) => ({
      ...p,
      id: `${p.id}-v2`,
      entryId: 'je-settle-v2',
    }));

    const writeOffV1 = buildDebtWriteOff({
      writeOffEntryId: 'je-wo-v1',
      debt: settleV1.updatedDebt,
      debtAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      writeOffAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      writeOffCents: settleV1.updatedDebt.outstandingCents,
      date: '2026-11-09',
      reason: 'Initial write-off note',
    });
    const writeOffV2: JournalEntry = {
      ...writeOffV1.entry,
      id: 'je-wo-v2',
      description: 'Debt Write-off / Forgiveness: Clarified settlement terms',
      correctedFromEntryId: 'je-wo-v1',
    };
    const writeOffV1Superseded = buildVoidEntry(
      writeOffV1.entry,
      'Replaced by corrected write-off'
    ).updatedEntry;
    const writeOffV2Postings = writeOffV1.postings.map((p) => ({
      ...p,
      id: `${p.id}-v2`,
      entryId: 'je-wo-v2',
    }));

    // Simulate debt still referencing original IDs while active replacements exist via correctedFromEntryId.
    const debtWithOriginalRefs: Debt = {
      ...writeOffV1.updatedDebt,
      originEntryId: 'je-lend-v1',
      writeOffEntryId: 'je-wo-v1',
    };

    const resolved = resolveDebtHistoryTransactions({
      debt: debtWithOriginalRefs,
      accounts,
      entries: [
        origLendSuperseded,
        replacedLendEntry,
        settleV1Superseded,
        settleV2,
        writeOffV1Superseded,
        writeOffV2,
      ],
      postings: [
        ...origLend.postings,
        ...replacedLend.postings,
        ...settleV1.postings,
        ...settleV2Postings,
        ...writeOffV1.postings,
        ...writeOffV2Postings,
      ],
      categories,
      parties,
      debts: [debtWithOriginalRefs],
      allocations: [settleV1.allocation],
    });

    assert.equal(resolved.origin.resolvedEntryId, 'je-lend-v2');
    assert.equal(resolved.origin.wasCorrected, true);
    assert.equal(resolved.origin.vm?.title, 'Corrected camera loan via Telebirr');

    assert.equal(resolved.settlements[0].resolvedEntryId, 'je-settle-v2');
    assert.equal(resolved.settlements[0].wasCorrected, true);
    assert.equal(resolved.settlements[0].vm?.title, 'Corrected repayment v2');

    assert.equal(resolved.writeOff?.resolvedEntryId, 'je-wo-v2');
    assert.equal(resolved.writeOff?.wasCorrected, true);
    assert.ok(resolved.writeOff?.vm?.title.includes('Clarified settlement terms'));
  });

  it('6 & 7. Missing/stale entry references and debt-only historical records without ledger refs render calm non-clickable notices without fabricating entries', () => {
    const { accounts, categories, parties } = createFixture();
    const debtOnlyRecord: Debt = {
      id: 'debt-only-historical',
      debtType: 'receivable',
      partyId: 'party-sara',
      principalCents: 12000,
      outstandingCents: 12000,
      currencyCode: 'ETB',
      originEntryId: '',
      sourceType: 'opening_balance',
      description: 'Legacy notebook IOU',
      status: 'written_off',
      writeOffEntryId: undefined,
      createdAt: '2026-10-01T08:00:00.000Z',
    };
    const orphanedLedgerDebt: Debt = {
      id: 'debt-orphaned-refs',
      debtType: 'payable',
      partyId: 'party-dawit',
      principalCents: 25000,
      outstandingCents: 10000,
      currencyCode: 'ETB',
      originEntryId: 'je-missing-origin',
      sourceType: 'manual_debt',
      description: 'Orphaned ledger debt',
      status: 'written_off',
      writeOffEntryId: 'je-missing-wo',
      createdAt: '2026-10-02T08:00:00.000Z',
    };
    const missingSettlementAlloc: SettlementAllocation = {
      id: 'alloc-missing-entry',
      debtId: 'debt-orphaned-refs',
      settlementEntryId: 'je-missing-settlement',
      allocatedCents: 15000,
      settlementDate: '2026-10-05',
    };

    const resolutions = resolveDebtHistories({
      accounts,
      entries: [],
      postings: [],
      categories,
      parties,
      debts: [debtOnlyRecord, orphanedLedgerDebt],
      allocations: [missingSettlementAlloc],
    });

    const onlyRes = resolutions.get(debtOnlyRecord.id)!;
    assert.equal(onlyRes.hasAnyInspectableEntry, false);
    assert.equal(onlyRes.origin.available, false);
    assert.equal(onlyRes.origin.originalEntryId, null);
    assert.equal(onlyRes.writeOff?.available, false);
    assert.equal(onlyRes.writeOff?.originalEntryId, null);

    const orphanRes = resolutions.get(orphanedLedgerDebt.id)!;
    assert.equal(orphanRes.hasAnyInspectableEntry, false);
    assert.equal(orphanRes.origin.available, false);
    assert.equal(orphanRes.origin.originalEntryId, 'je-missing-origin');
    assert.equal(orphanRes.settlements[0].available, false);
    assert.equal(orphanRes.writeOff?.available, false);

    const html = renderToStaticMarkup(
      React.createElement(
        FinancePlanTab,
        makePlanTabProps({
          accounts,
          categories,
          parties,
          entries: [],
          postings: [],
          debts: [debtOnlyRecord, orphanedLedgerDebt],
          allocations: [missingSettlementAlloc],
        })
      )
    );
    assert.ok(html.includes('Original transaction: Debt-only historical record'));
    assert.ok(html.includes('Write-off recorded without a linked ledger entry'));
    assert.ok(html.includes('Original transaction: Linked ledger entry unavailable'));
    assert.ok(html.includes('Linked transaction unavailable'));
    assert.ok(html.includes('Write-off: Linked ledger entry unavailable'));
    assert.ok(!html.includes('data-inspect-kind="origin"'));
    assert.ok(!html.includes('data-inspect-kind="repayment"'));
    assert.ok(!html.includes('data-inspect-kind="write_off"'));
    assert.ok(!html.includes('je-missing-origin'));
    assert.ok(!html.includes('je-missing-settlement'));
    assert.ok(!html.includes('je-missing-wo'));

    // Also verify missing entry detail fallback if modal is invoked on stale ID
    const staleDetailHtml = renderToStaticMarkup(
      React.createElement(
        FinancePlanTab,
        makePlanTabProps({
          accounts,
          categories,
          parties,
          entries: [],
          postings: [],
          debts: [orphanedLedgerDebt],
          allocations: [missingSettlementAlloc],
          initialInspectEntryId: 'je-missing-origin',
        })
      )
    );
    assert.ok(staleDetailHtml.includes('This transaction is no longer available.'));
  });

  it('9, 10 & 11. Preserves People & Balances focus, keeps unassigned/settled/written-off/non-ETB records visible, leaves accounting untouched, and wires FinanceMoreTab/DaywellFinanceModule', () => {
    const { accounts, categories, parties } = createFixture();
    const unassigned = buildOpeningDebt({
      entryId: 'je-unassigned',
      debtId: 'debt-unassigned',
      debtType: 'receivable',
      principalCents: 9000,
      occurrenceDate: '2026-11-05',
      description: 'Shared cab unassigned',
    });
    const settled = buildLendMoney({
      entryId: 'je-settled-orig',
      debtId: 'debt-settled',
      partyId: 'party-sara',
      sourceAssetAccountId: 'acc-cbe',
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      amountCents: 40000,
      date: '2026-11-02',
      movementDate: '2026-11-02',
      description: 'Settled loan',
    });
    const fullSettle = buildDebtSettlement({
      settlementEntryId: 'je-settled-pay',
      debt: settled.debt,
      settlementAccountId: 'acc-cbe',
      debtAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      allocatedPrincipalCents: 40000,
      settlementDate: '2026-11-06',
      description: 'Full repayment',
    });
    const nonEtbEntry: JournalEntry = {
      id: 'je-usd-loan',
      entryType: 'debt_issuance',
      description: 'Legacy USD loan',
      occurrenceDate: '2026-01-05',
      isVoided: false,
      createdAt: '2026-01-05T08:00:00.000Z',
    };
    const nonEtbPostings: Posting[] = [
      {
        id: 'p-usd-1',
        entryId: 'je-usd-loan',
        accountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
        amountCents: 5000,
        direction: 'debit',
        accountMovementDate: '2026-01-05',
      },
      {
        id: 'p-usd-2',
        entryId: 'je-usd-loan',
        accountId: 'acc-usd',
        amountCents: 5000,
        direction: 'credit',
        accountMovementDate: '2026-01-05',
      },
    ];
    const nonEtbDebt: Debt = {
      id: 'debt-usd',
      debtType: 'receivable',
      partyId: 'party-dawit',
      principalCents: 5000,
      outstandingCents: 5000,
      currencyCode: 'USD',
      originEntryId: 'je-usd-loan',
      sourceType: 'manual_debt',
      description: 'Legacy USD receivable',
      status: 'active',
      createdAt: '2026-01-05T08:00:00.000Z',
    };

    const entries = [unassigned.entry, settled.entry, fullSettle.entry, nonEtbEntry];
    const postings = [
      ...unassigned.postings,
      ...settled.postings,
      ...fullSettle.postings,
      ...nonEtbPostings,
    ];
    const debts = [unassigned.debt, fullSettle.updatedDebt, nonEtbDebt];
    const allocations = [fullSettle.allocation];

    // Snapshot debt balances before resolving history
    const outstandingSnapshot = debts.map((d) => ({ id: d.id, outstanding: d.outstandingCents, status: d.status }));

    // Focus handling: valid debt focus, repeated identical focus, and stale request
    const focusValid = resolvePeopleBalancesFocus({
      focus: { partyId: 'party-sara', debtId: 'debt-settled', nonce: 1 },
      debts,
      parties,
    });
    assert.equal(focusValid.matchedDebtId, 'debt-settled');
    assert.equal(focusValid.matchedPartyId, 'party-sara');

    const focusStaleDebt = resolvePeopleBalancesFocus({
      focus: { partyId: 'party-sara', debtId: 'debt-deleted', nonce: 2 },
      debts,
      parties,
    });
    assert.equal(focusStaleDebt.matchedPartyId, 'party-sara');
    assert.equal(focusStaleDebt.matchedDebtId, undefined);
    assert.equal(focusStaleDebt.isMissingRecord, false);

    const focusMissingAll = resolvePeopleBalancesFocus({
      focus: { partyId: 'party-deleted', debtId: 'debt-deleted', nonce: 3 },
      debts,
      parties,
    });
    assert.equal(focusMissingAll.isMissingRecord, true);
    assert.ok(
      focusMissingAll.noticeMessage?.includes(
        'The requested person or debt record is no longer available'
      )
    );

    const integrityReport = verifyFinanceV7Integrity({
      accounts,
      entries,
      postings,
      debts,
      commitments: [],
      allocations,
    });

    const moreHtml = renderToStaticMarkup(
      React.createElement(FinanceMoreTab, {
        focusSection: 'planning',
        requestedPeopleFocus: { partyId: 'party-sara', debtId: 'debt-settled', nonce: 3 },
        accounts,
        categories,
        parties,
        entries,
        postings,
        debts,
        allocations,
        commitments: [],
        commitmentSettlements: [],
        savingsGoals: [],
        budgets: [],
        recurringRules: [],
        simpleTransactions: [],
        smsDrafts: [],
        availableLiquidCashCents: 3300000,
        integrityReport,
        reconciliationSummaries: [],
        onAddCommitment: () => ({ ok: true }),
        onRecordCommitmentSettlement: () => ({ ok: true }),
        onVoidCommitmentSettlement: () => ({ ok: true }),
        onMarkLegacyUnpaid: () => {},
        onOpenComposer: () => {},
        onVoidEntry: () => ({ ok: true }),
        onRestoreEntry: () => ({ ok: true }),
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

    assert.ok(moreHtml.includes('Shared cab unassigned'));
    assert.ok(moreHtml.includes('Settled loan'));
    assert.ok(moreHtml.includes('Legacy (USD) · Read-only'));
    assert.ok(moreHtml.includes('data-highlighted="true"'));
    assert.deepEqual(
      debts.map((d) => ({ id: d.id, outstanding: d.outstandingCents, status: d.status })),
      outstandingSnapshot
    );

    // Source-level assertions verifying Escape returns to People & Balances and wiring passes through DaywellFinanceModule -> FinanceMoreTab -> FinancePlanTab
    const planSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'src/components/finance/FinancePlanTab.tsx'),
      'utf8'
    );
    const moreSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'src/components/finance/FinanceMoreTab.tsx'),
      'utf8'
    );
    const moduleSrc = fs.readFileSync(
      path.join(REPO_ROOT, 'src/components/DaywellFinanceModule.tsx'),
      'utf8'
    );
    assert.ok(planSrc.includes('if (inspectEntryId === null) return;'));
    assert.ok(planSrc.includes("if (event.key === 'Escape') {\n        event.stopPropagation();\n        setInspectEntryId(null);"));
    assert.ok(planSrc.includes('onOpenPeopleBalances={undefined}'));
    assert.ok(moreSrc.includes('onVoidEntry={onVoidEntry}'));
    assert.ok(moreSrc.includes('onRestoreEntry={onRestoreEntry}'));
    assert.ok(moreSrc.includes('onRefundExpense={onRefundExpense}'));
    assert.ok(moreSrc.includes('onUpdateDebtMetadata={onUpdateDebtMetadata}'));
    assert.ok(moduleSrc.includes('smsDrafts={smsDrafts}'));
    assert.ok(moduleSrc.includes('onRefundExpense={handleExpenseRefund}'));
  });
});
