import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import {
  Account,
  buildBorrowMoney,
  buildDebtSettlement,
  buildDebtWriteOff,
  buildDirectExpense,
  buildDirectIncome,
  buildDirectReceivableWithFee,
  buildLendMoney,
  buildMultiAllocationSplitExpense,
  buildNonCashDebtSettlement,
  buildOpeningDebt,
  buildSplitExpense,
  buildThirdPartyPaidExpense,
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
  recordCommitmentSettlementV7,
  recordExpenseRefundV7,
  reviseAccountOpeningBalanceV7,
} from './financeV7Engine';
import {
  buildApprovedSmsLedgerEntry,
  FinanceSmsDraft,
} from './financeSms';
import {
  SharedCommitment,
  SharedCommitmentSettlement,
  SYSTEM_CONTROL_ACCOUNT_IDS,
} from './sharedFoundation';
import {
  presentUnifiedTransaction,
  presentUnifiedTransactions,
  UnifiedTransactionPresenterInput,
} from './unifiedTransactionPresenter';

function createBaseFixture() {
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
      openingBalanceCents: 1000000,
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
      openingBalanceCents: 500000,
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
      openingBalanceCents: 200000,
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
    { id: 'cat-rent', name: 'Housing & Rent', type: 'expense', colorHex: '#7C3AED', isArchived: false },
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
    rawSmsText: 'Paid 200 ETB + 1 ETB fee',
    createdAt: now,
    updatedAt: now,
    ...overrides,
  };
}

describe('Daywell Finance Stage 2B — Unified Transaction Presenter (Web Domain)', () => {
  it('1. classifies ordinary expense and income with exact direction, amounts, fees, accounts, and categories', () => {
    const f = createBaseFixture();

    const expBuilt = buildDirectExpense({
      id: 'je-exp-1',
      assetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 15000,
      feeCents: 250,
      feeExpenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      feeCategoryId: 'cat-fees',
      occurrenceDate: '2026-11-10',
      movementDate: '2026-11-10',
      description: 'Lunch at Kaldis',
    });

    const incBuilt = buildDirectIncome({
      id: 'je-inc-1',
      assetAccountId: 'acc-cbe',
      incomeAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.income,
      categoryId: 'cat-salary',
      amountCents: 250000,
      occurrenceDate: '2026-11-11',
      movementDate: '2026-11-11',
      description: 'Monthly Salary',
    });

    const input: UnifiedTransactionPresenterInput = {
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries: [expBuilt.entry, incBuilt.entry],
      postings: [...expBuilt.postings, ...incBuilt.postings],
    };

    const expVm = presentUnifiedTransaction({ ...input, entryId: 'je-exp-1' })!;
    assert.equal(expVm.transactionType, 'expense');
    assert.equal(expVm.direction, 'outflow');
    assert.equal(expVm.principalCents, 15000);
    assert.equal(expVm.feeCents, 250);
    assert.equal(expVm.totalOutflowCents, 15250);
    assert.equal(expVm.amountCents, 15250);
    assert.equal(expVm.sourceAccountId, 'acc-cbe');
    assert.equal(expVm.sourceAccountName, 'CBE Main');
    assert.equal(expVm.categoryId, 'cat-food');
    assert.equal(expVm.categoryName, 'Food & Dining');
    assert.equal(expVm.feeCategoryId, 'cat-fees');
    assert.equal(expVm.feeCategoryName, 'Financial Fees');
    assert.equal(expVm.isEtb, true);
    assert.equal(expVm.canEdit, true);
    assert.equal(expVm.canRefund, true);
    assert.equal(expVm.canVoid, true);
    assert.equal(expVm.canOpenInPeopleBalances, false);

    const incVm = presentUnifiedTransaction({ ...input, entryId: 'je-inc-1' })!;
    assert.equal(incVm.transactionType, 'income');
    assert.equal(incVm.direction, 'inflow');
    assert.equal(incVm.principalCents, 250000);
    assert.equal(incVm.feeCents, 0);
    assert.equal(incVm.totalOutflowCents, 0);
    assert.equal(incVm.amountCents, 250000);
    assert.equal(incVm.destinationAccountId, 'acc-cbe');
    assert.equal(incVm.categoryId, 'cat-salary');
    assert.equal(incVm.categoryName, 'Salary');
    assert.equal(incVm.canRefund, false);
    assert.equal(incVm.canVoid, true);
  });

  it('2. presents transfers with internal_transfer direction, endpoints, and non-double-counted fee', () => {
    const f = createBaseFixture();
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

    const vm = presentUnifiedTransaction({
      entryId: 'je-trf-1',
      accounts: f.accounts,
      categories: f.categories,
      entries: [trfBuilt.entry],
      postings: trfBuilt.postings,
    })!;

    assert.equal(vm.transactionType, 'transfer');
    assert.equal(vm.direction, 'internal_transfer');
    assert.equal(vm.principalCents, 100000);
    assert.equal(vm.feeCents, 500);
    assert.equal(vm.totalOutflowCents, 100500);
    assert.equal(vm.amountCents, 100000);
    assert.equal(vm.sourceAccountId, 'acc-cbe');
    assert.equal(vm.destinationAccountId, 'acc-telebirr');
    assert.equal(vm.accountsDisplayLabel, 'CBE Main → Telebirr Wallet');
    assert.equal(vm.feeCategoryId, 'cat-fees');
    assert.equal(vm.canEdit, true);
    assert.equal(vm.canRefund, false);
    assert.equal(vm.canVoid, true);
  });

  it('3. presents lend, borrow, and third-party paid expenses without inflating receivables by fees', () => {
    const f = createBaseFixture();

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
      description: 'Lent Sara 500 ETB',
    });

    const borrowBuilt = buildBorrowMoney({
      entryId: 'je-borrow-1',
      debtId: 'debt-borrow-1',
      partyId: 'party-dawit',
      destAssetAccountId: 'acc-cash',
      payableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.payable,
      amountCents: 80000,
      feeCents: 100,
      feeExpenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      feeCategoryId: 'cat-fees',
      date: '2026-11-10',
      description: 'Borrowed from Dawit',
    });

    // Give third-party expense a cash settlement or keep as currency review test? Let's test both!
    const thirdPartyBuilt = buildThirdPartyPaidExpense({
      entryId: 'je-third-1',
      debtId: 'debt-third-1',
      partyId: 'party-dawit',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      payableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.payable,
      categoryId: 'cat-transport',
      amountCents: 12000,
      occurrenceDate: '2026-11-10',
      description: 'Dawit paid taxi fare',
    });

    const input: UnifiedTransactionPresenterInput = {
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries: [lendBuilt.entry, borrowBuilt.entry, thirdPartyBuilt.entry],
      postings: [...lendBuilt.postings, ...borrowBuilt.postings, ...thirdPartyBuilt.postings],
      debts: [lendBuilt.debt, borrowBuilt.debt, thirdPartyBuilt.debt],
    };

    const lendVm = presentUnifiedTransaction({ ...input, entryId: 'je-lend-1' })!;
    assert.equal(lendVm.transactionType, 'lend');
    assert.equal(lendVm.direction, 'outflow');
    assert.equal(lendVm.principalCents, 50000);
    assert.equal(lendVm.feeCents, 300);
    assert.equal(lendVm.totalOutflowCents, 50300);
    assert.equal(lendVm.amountCents, 50000);
    assert.equal(lendVm.debtPrincipalCents, 50000);
    assert.equal(lendVm.debtOutstandingCents, 50000);
    assert.equal(lendVm.partyId, 'party-sara');
    assert.equal(lendVm.counterpartyName, 'Sara Tadesse');
    assert.equal(lendVm.canOpenInPeopleBalances, true);
    assert.equal(lendVm.canEdit, false); // debt origin cannot be corrected directly

    const borrowVm = presentUnifiedTransaction({ ...input, entryId: 'je-borrow-1' })!;
    assert.equal(borrowVm.transactionType, 'borrow');
    assert.equal(borrowVm.direction, 'inflow');
    assert.equal(borrowVm.principalCents, 80000);
    assert.equal(borrowVm.feeCents, 100);
    assert.equal(borrowVm.totalOutflowCents, 100);
    assert.equal(borrowVm.amountCents, 80000);
    assert.equal(borrowVm.debtType, 'payable');
    assert.equal(borrowVm.counterpartyName, 'Dawit Bekele');
    assert.equal(borrowVm.canOpenInPeopleBalances, true);

    const thirdVm = presentUnifiedTransaction({ ...input, entryId: 'je-third-1' })!;
    assert.equal(thirdVm.transactionType, 'third_party_paid_expense');
    assert.equal(thirdVm.direction, 'outflow');
    assert.equal(thirdVm.principalCents, 12000);
    assert.equal(thirdVm.categoryId, 'cat-transport');
    assert.equal(thirdVm.counterpartyName, 'Dawit Bekele');
    assert.equal(thirdVm.canOpenInPeopleBalances, true);
  });

  it('4. presents cash settlements (with principal, interest, fee) and non-cash settlements + write-offs + opening balances/debts', () => {
    const f = createBaseFixture();

    const lendBuilt = buildLendMoney({
      entryId: 'je-lend-base',
      debtId: 'debt-rec-1',
      partyId: 'party-sara',
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      sourceAssetAccountId: 'acc-cbe',
      amountCents: 100000,
      date: '2026-11-05',
      description: 'Loan to Sara',
    });

    const cashSettleRec = buildDebtSettlement({
      settlementEntryId: 'je-settle-cash-rec',
      debt: lendBuilt.debt,
      settlementAccountId: 'acc-telebirr',
      debtAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      allocatedPrincipalCents: 40000,
      interestCents: 2000,
      interestAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.income,
      feeCents: 150,
      feeAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      feeCategoryId: 'cat-fees',
      settlementDate: '2026-11-10',
      description: 'Sara repaid 400 + 20 interest',
    });

    const nonCashSettleRec = buildNonCashDebtSettlement({
      settlementEntryId: 'je-settle-noncash-rec',
      debt: cashSettleRec.updatedDebt,
      allocatedPrincipalCents: 30000,
      settlementDate: '2026-11-12',
      description: 'Offset against dinner',
    });

    const writeOffRec = buildDebtWriteOff({
      writeOffEntryId: 'je-writeoff-rec',
      debt: nonCashSettleRec.updatedDebt,
      debtAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      writeOffAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      writeOffCents: 30000,
      date: '2026-11-15',
      reason: 'Forgiven remaining 300 ETB',
    });

    const borrowBuilt = buildBorrowMoney({
      entryId: 'je-borrow-base',
      debtId: 'debt-pay-1',
      partyId: 'party-dawit',
      destAssetAccountId: 'acc-cash',
      payableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.payable,
      amountCents: 50000,
      date: '2026-11-05',
      description: 'Loan from Dawit',
    });

    const cashSettlePay = buildDebtSettlement({
      settlementEntryId: 'je-settle-cash-pay',
      debt: borrowBuilt.debt,
      settlementAccountId: 'acc-cbe',
      debtAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.payable,
      allocatedPrincipalCents: 20000,
      interestCents: 1000,
      interestAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      feeCents: 100,
      feeAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      feeCategoryId: 'cat-fees',
      settlementDate: '2026-11-11',
      description: 'Repaid Dawit 200 + 10 interest',
    });

    const openBalRev = reviseAccountOpeningBalanceV7({
      account: f.accounts.find((a) => a.id === 'acc-cbe')!,
      newOpeningBalanceCents: 1000000,
      newOpeningDateIso: '2026-11-01',
      entries: [],
      postings: [],
    });

    const openDebtBuilt = buildOpeningDebt({
      entryId: 'je-open-debt-1',
      debtId: 'debt-open-1',
      debtType: 'receivable',
      partyId: 'party-sara',
      principalCents: 65000,
      occurrenceDate: '2026-11-01',
      description: 'Pre-Daywell Sara balance',
      currencyCode: 'ETB',
    });

    const input: UnifiedTransactionPresenterInput = {
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries: [
        lendBuilt.entry,
        cashSettleRec.entry,
        nonCashSettleRec.entry,
        writeOffRec.entry,
        borrowBuilt.entry,
        cashSettlePay.entry,
        ...openBalRev.updatedEntries,
        openDebtBuilt.entry,
      ],
      postings: [
        ...lendBuilt.postings,
        ...cashSettleRec.postings,
        ...nonCashSettleRec.postings,
        ...writeOffRec.postings,
        ...borrowBuilt.postings,
        ...cashSettlePay.postings,
        ...openBalRev.updatedPostings,
        ...openDebtBuilt.postings,
      ],
      debts: [
        writeOffRec.updatedDebt,
        cashSettlePay.updatedDebt,
        openDebtBuilt.debt,
      ],
      allocations: [
        cashSettleRec.allocation,
        nonCashSettleRec.allocation,
        cashSettlePay.allocation,
      ],
    };

    const cashRecVm = presentUnifiedTransaction({ ...input, entryId: 'je-settle-cash-rec' })!;
    assert.equal(cashRecVm.transactionType, 'cash_settlement');
    assert.equal(cashRecVm.direction, 'inflow');
    assert.equal(cashRecVm.principalCents, 40000);
    assert.equal(cashRecVm.interestCents, 2000);
    assert.equal(cashRecVm.feeCents, 150);
    assert.equal(cashRecVm.amountCents, 42000);
    assert.equal(cashRecVm.totalOutflowCents, 150);
    assert.equal(cashRecVm.settlementAllocationCents, 40000);
    assert.equal(cashRecVm.destinationAccountId, 'acc-telebirr');
    assert.equal(cashRecVm.canVoid, false); // blocked by active write-off on same debt!
    assert.equal(cashRecVm.canOpenInPeopleBalances, true);

    const cashPayVm = presentUnifiedTransaction({ ...input, entryId: 'je-settle-cash-pay' })!;
    assert.equal(cashPayVm.transactionType, 'cash_settlement');
    assert.equal(cashPayVm.direction, 'outflow');
    assert.equal(cashPayVm.principalCents, 20000);
    assert.equal(cashPayVm.interestCents, 1000);
    assert.equal(cashPayVm.feeCents, 100);
    assert.equal(cashPayVm.totalOutflowCents, 21100);
    assert.equal(cashPayVm.amountCents, 21100);
    assert.equal(cashPayVm.sourceAccountId, 'acc-cbe');
    assert.equal(cashPayVm.canVoid, true);

    const nonCashVm = presentUnifiedTransaction({ ...input, entryId: 'je-settle-noncash-rec' })!;
    assert.equal(nonCashVm.transactionType, 'non_cash_settlement');
    assert.equal(nonCashVm.direction, 'non_cash');
    assert.equal(nonCashVm.principalCents, 30000);
    assert.equal(nonCashVm.feeCents, 0);
    assert.equal(nonCashVm.isEtb, true);

    const writeOffVm = presentUnifiedTransaction({ ...input, entryId: 'je-writeoff-rec' })!;
    assert.equal(writeOffVm.transactionType, 'debt_write_off');
    assert.equal(writeOffVm.direction, 'non_cash');
    assert.equal(writeOffVm.principalCents, 30000);
    assert.equal(writeOffVm.debtStatus, 'written_off');
    assert.equal(writeOffVm.canOpenInPeopleBalances, true);

    const openBalVm = presentUnifiedTransaction({ ...input, entryId: openBalRev.revisionEntry!.id })!;
    assert.equal(openBalVm.transactionType, 'opening_balance');
    assert.equal(openBalVm.direction, 'non_cash');
    assert.equal(openBalVm.principalCents, 1000000);
    assert.equal(openBalVm.canVoid, false);
    assert.equal(openBalVm.canEdit, false);

    const openDebtVm = presentUnifiedTransaction({ ...input, entryId: 'je-open-debt-1' })!;
    assert.equal(openDebtVm.transactionType, 'opening_debt');
    assert.equal(openDebtVm.direction, 'non_cash');
    assert.equal(openDebtVm.principalCents, 65000);
    assert.equal(openDebtVm.isEtb, true);
    assert.equal(openDebtVm.canOpenInPeopleBalances, true);
  });

  it('5. classifies expense refunds and tracks partial vs full refund eligibility on original expense', () => {
    const f = createBaseFixture();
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
      description: 'Groceries',
    });

    const refund1 = recordExpenseRefundV7({
      refundEntryId: 'je-ref-1',
      originalEntryId: 'je-exp-ref-orig',
      refundAccountId: 'acc-cbe',
      refundCents: 8000,
      refundDateIso: '2026-11-12',
      note: 'Returned item',
      entries: [expBuilt.entry],
      postings: expBuilt.postings,
      accounts: f.accounts,
    });

    const partialInput: UnifiedTransactionPresenterInput = {
      accounts: f.accounts,
      categories: f.categories,
      entries: [expBuilt.entry, refund1.entry],
      postings: [...expBuilt.postings, ...refund1.postings],
    };

    const origPartialVm = presentUnifiedTransaction({ ...partialInput, entryId: 'je-exp-ref-orig' })!;
    assert.equal(origPartialVm.refundedCents, 8000);
    assert.equal(origPartialVm.remainingRefundableCents, 12000);
    assert.equal(origPartialVm.isPartiallyRefunded, true);
    assert.equal(origPartialVm.isFullyRefunded, false);
    assert.equal(origPartialVm.canRefund, true);
    assert.equal(origPartialVm.canVoid, false); // active refund blocks voiding
    assert.equal(origPartialVm.canEdit, false); // active refund blocks editing

    const refVm = presentUnifiedTransaction({ ...partialInput, entryId: 'je-ref-1' })!;
    assert.equal(refVm.transactionType, 'expense_refund');
    assert.equal(refVm.direction, 'inflow');
    assert.equal(refVm.principalCents, 8000);
    assert.equal(refVm.amountCents, 8000);
    assert.equal(refVm.feeCents, 0);
    assert.equal(refVm.isRefundEntry, true);
    assert.equal(refVm.refundOriginEntryId, 'je-exp-ref-orig');
    assert.equal(refVm.destinationAccountId, 'acc-cbe');
    assert.equal(refVm.categoryId, 'cat-food');
    assert.equal(refVm.canVoid, true);

    const refund2 = recordExpenseRefundV7({
      refundEntryId: 'je-ref-2',
      originalEntryId: 'je-exp-ref-orig',
      refundAccountId: 'acc-cbe',
      refundCents: 12000,
      refundDateIso: '2026-11-13',
      entries: [expBuilt.entry, refund1.entry],
      postings: [...expBuilt.postings, ...refund1.postings],
      accounts: f.accounts,
    });

    const origFullVm = presentUnifiedTransaction({
      ...partialInput,
      entryId: 'je-exp-ref-orig',
      entries: [expBuilt.entry, refund1.entry, refund2.entry],
      postings: [...expBuilt.postings, ...refund1.postings, ...refund2.postings],
    })!;
    assert.equal(origFullVm.refundedCents, 20000);
    assert.equal(origFullVm.remainingRefundableCents, 0);
    assert.equal(origFullVm.isPartiallyRefunded, false);
    assert.equal(origFullVm.isFullyRefunded, true);
    assert.equal(origFullVm.canRefund, false);
  });

  it('6. classifies manual split expenses including multi-allocation + unassigned receivables + separate fee', () => {
    const f = createBaseFixture();
    const simpleSplit = buildSplitExpense({
      entryId: 'je-split-simple',
      debtId: 'debt-split-simple',
      partyId: 'party-sara',
      myExpenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      paidAssetAccountId: 'acc-cbe',
      myShareCents: 40000,
      theirShareCents: 60000,
      categoryId: 'cat-food',
      occurrenceDate: '2026-11-10',
      description: 'Dinner bill split',
    });

    const multiSplit = buildMultiAllocationSplitExpense({
      entryId: 'je-split-multi',
      paidAssetAccountId: 'acc-telebirr',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      expectedTotalPrincipalCents: 20000,
      feeCents: 100,
      feeExpenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      feeCategoryId: 'cat-fees',
      occurrenceDate: '2026-11-11',
      description: 'Shared lunch & coffee',
      allocations: [
        { id: 'a1', type: 'personal_expense', amountCents: 7000, categoryId: 'cat-food', description: 'My meal' },
        { id: 'a2', type: 'receivable', amountCents: 8000, partyId: 'party-sara', description: 'Sara share' },
        { id: 'a3', type: 'receivable', amountCents: 5000, description: 'Mystery friend share' }, // unassigned!
      ],
    });

    const input: UnifiedTransactionPresenterInput = {
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries: [simpleSplit.entry, multiSplit.entry],
      postings: [...simpleSplit.postings, ...multiSplit.postings],
      debts: [simpleSplit.debt, ...multiSplit.debts],
    };

    const simpleVm = presentUnifiedTransaction({ ...input, entryId: 'je-split-simple' })!;
    assert.equal(simpleVm.transactionType, 'manual_split_expense');
    assert.equal(simpleVm.isManualSplit, true);
    assert.equal(simpleVm.personalExpenseCents, 40000);
    assert.equal(simpleVm.receivableCents, 60000);
    assert.equal(simpleVm.principalCents, 100000);
    assert.equal(simpleVm.feeCents, 0);
    assert.equal(simpleVm.totalOutflowCents, 100000);
    assert.equal(simpleVm.partyId, 'party-sara');
    assert.equal(simpleVm.isUnassignedReceivable, false);
    assert.equal(simpleVm.splitGroup?.kind, 'manual_split');
    assert.equal(simpleVm.splitGroup?.portions.length, 2);

    const multiVm = presentUnifiedTransaction({ ...input, entryId: 'je-split-multi' })!;
    assert.equal(multiVm.transactionType, 'manual_split_expense');
    assert.equal(multiVm.direction, 'outflow');
    assert.equal(multiVm.personalExpenseCents, 7000);
    assert.equal(multiVm.receivableCents, 13000);
    assert.equal(multiVm.principalCents, 20000);
    assert.equal(multiVm.feeCents, 100);
    assert.equal(multiVm.totalOutflowCents, 20100);
    assert.equal(multiVm.amountCents, 20100);
    assert.equal(multiVm.isUnassignedReceivable, true);
    assert.equal(multiVm.counterpartyName, 'Sara Tadesse, Unassigned');
    assert.equal(multiVm.linkedDebtIds.length, 2);
    assert.equal(multiVm.splitGroup?.kind, 'manual_split');
    assert.equal(multiVm.splitGroup?.totalPortions, 3);
    assert.equal(multiVm.splitGroup?.portions[2].isUnassignedReceivable, true);
    assert.equal(multiVm.canOpenInPeopleBalances, true);
  });

  it('7. regression: 200 ETB SMS payment + 1 ETB fee split into 80 ETB friend + personal + transfer portions without double counting', () => {
    const f = createBaseFixture();

    // Case A: 200 ETB principal + 1 ETB separate fee = 201 ETB total outflow
    // Personal portion = 120 ETB (+ 1 ETB fee = 121 ETB), Friend receivable = 80 ETB (strictly 8000 cents!)
    const draftA = makeSmsDraft({
      id: 'sms-draft-200-a',
      principalCents: 20000,
      serviceFeeCents: 100,
      totalAmountCents: 20100,
    });

    const builtA = buildApprovedSmsLedgerEntry({
      draft: draftA,
      entryId: 'je-sms-200a',
      finalType: 'expense',
      accountId: 'acc-telebirr',
      occurrenceDate: '2026-11-12',
      description: 'Telebirr Payment',
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      splitAllocations: [
        {
          id: 'sp-1',
          type: 'personal_expense',
          amountCents: 12100,
          categoryId: 'cat-food',
          description: 'My Coffee',
          feeAssigned: true,
        },
        {
          id: 'sp-2',
          type: 'receivable',
          amountCents: 8000,
          partyId: 'party-sara',
          description: 'Friend Coffee',
        },
      ],
    });

    const inputA: UnifiedTransactionPresenterInput = {
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries: builtA.entries,
      postings: builtA.postings,
      debts: builtA.debts,
      smsDrafts: [builtA.updatedDraft],
    };

    const expPortionVm = presentUnifiedTransaction({ ...inputA, entryId: 'je-sms-200a-p1' })!;
    const recPortionVm = presentUnifiedTransaction({ ...inputA, entryId: 'je-sms-200a-p2' })!;

    assert.equal(expPortionVm.transactionType, 'sms_split_expense');
    assert.equal(expPortionVm.direction, 'outflow');
    assert.equal(expPortionVm.principalCents, 12000);
    assert.equal(expPortionVm.feeCents, 100);
    assert.equal(expPortionVm.totalOutflowCents, 12100);
    assert.equal(expPortionVm.amountCents, 12100);
    assert.equal(expPortionVm.isSmsDerived, true);
    assert.equal(expPortionVm.isSplitPortion, true);
    assert.equal(expPortionVm.smsContext?.draftId, 'sms-draft-200-a');
    assert.equal(expPortionVm.splitGroup?.kind, 'sms_split');
    assert.equal(expPortionVm.splitGroup?.portionIndex, 0);
    assert.equal(expPortionVm.splitGroup?.totalPortions, 2);
    assert.equal(expPortionVm.splitGroup?.totalPrincipalCents, 20000);
    assert.equal(expPortionVm.splitGroup?.totalFeeCents, 100);
    assert.equal(expPortionVm.splitGroup?.totalOutflowCents, 20100);

    // Friend receivable strictly 8,000 cents (80 ETB), NEVER inflated by 1 ETB fee!
    assert.equal(recPortionVm.transactionType, 'sms_split_receivable');
    assert.equal(recPortionVm.direction, 'outflow');
    assert.equal(recPortionVm.principalCents, 8000);
    assert.equal(recPortionVm.feeCents, 0);
    assert.equal(recPortionVm.amountCents, 8000);
    assert.equal(recPortionVm.debtPrincipalCents, 8000);
    assert.equal(recPortionVm.debtOutstandingCents, 8000);
    assert.equal(recPortionVm.partyId, 'party-sara');
    assert.equal(recPortionVm.counterpartyName, 'Sara Tadesse');
    assert.equal(recPortionVm.canOpenInPeopleBalances, true);
    assert.equal(recPortionVm.splitGroup?.portionIndex, 1);

    // Case B: Fee-included 200 ETB total deduction (199 ETB principal + 1 ETB fee = 200 ETB),
    // split into 119 ETB personal + 80 ETB friend receivable + 1 ETB fee on the receivable portion!
    // Even if feeAssigned is on the receivable portion, friend's receivable MUST stay 7900 or 8000 (never principal+fee).
    // Here friend's principal is 8000 and personal absorbs fee OR receivable has fee:
    // Let's put 8100 total on receivable with feeAssigned=true => 8000 friend + 100 fee!
    const draftB = makeSmsDraft({
      id: 'sms-draft-200-b',
      principalCents: 19900,
      serviceFeeCents: 100,
      totalAmountCents: 20000,
    });
    const builtB = buildApprovedSmsLedgerEntry({
      draft: draftB,
      entryId: 'je-sms-200b',
      finalType: 'expense',
      accountId: 'acc-telebirr',
      occurrenceDate: '2026-11-12',
      description: 'Telebirr 200 total',
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      splitAllocations: [
        {
          id: 'spb-1',
          type: 'personal_expense',
          amountCents: 7000,
          categoryId: 'cat-food',
          description: 'My Snack',
        },
        {
          id: 'spb-2',
          type: 'receivable',
          amountCents: 8100,
          partyId: 'party-sara',
          description: 'Paid for Sara + fee',
          feeAssigned: true,
        },
        {
          id: 'spb-3',
          type: 'transfer',
          amountCents: 4900,
          destinationAccountId: 'acc-cash',
          description: 'Cash withdrawal portion',
        },
      ],
    });

    const inputB: UnifiedTransactionPresenterInput = {
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries: builtB.entries,
      postings: builtB.postings,
      debts: builtB.debts,
      smsDrafts: [builtB.updatedDraft],
    };

    const p1 = presentUnifiedTransaction({ ...inputB, entryId: 'je-sms-200b-p1' })!;
    const p2 = presentUnifiedTransaction({ ...inputB, entryId: 'je-sms-200b-p2' })!;
    const p3 = presentUnifiedTransaction({ ...inputB, entryId: 'je-sms-200b-p3' })!;

    // Heterogeneous accounting types under one SMS split group!
    assert.equal(p1.transactionType, 'sms_split_expense');
    assert.equal(p2.transactionType, 'sms_split_receivable');
    assert.equal(p3.transactionType, 'sms_split_transfer');

    assert.equal(p2.principalCents, 8000);
    assert.equal(p2.feeCents, 100);
    assert.equal(p2.totalOutflowCents, 8100);
    assert.equal(p2.amountCents, 8000);
    assert.equal(p2.debtPrincipalCents, 8000); // NOT 8100!

    assert.equal(p3.direction, 'internal_transfer');
    assert.equal(p3.principalCents, 4900);
    assert.equal(p3.destinationAccountId, 'acc-cash');
    assert.equal(p3.splitGroup?.totalPortions, 3);
    assert.equal(p3.splitGroup?.totalOutflowCents, 20000);
    assert.equal(p3.splitGroup?.totalFeeCents, 100);
    assert.equal(p3.splitGroup?.totalPrincipalCents, 19900);
  });

  it('8. classifies commitment payment & receipt and resolves correction lineage across SMS split siblings', () => {
    const f = createBaseFixture();

    const cmOut: SharedCommitment = {
      id: 'cm-rent',
      title: 'Apartment Rent',
      amountCents: 120000,
      dueDate: '2026-11-15',
      isPaid: false,
      direction: 'outflow',
      linkedAccountId: 'acc-cbe',
      categoryId: 'cat-rent',
    };
    const cmIn: SharedCommitment = {
      id: 'cm-bonus',
      title: 'Freelance Milestone',
      amountCents: 90000,
      dueDate: '2026-11-18',
      isPaid: false,
      direction: 'inflow',
      linkedAccountId: 'acc-cbe',
      categoryId: 'cat-salary',
    };

    const cmOutSettle = recordCommitmentSettlementV7({
      commitment: cmOut,
      accountId: 'acc-cbe',
      amountCents: 120000,
      settledDateIso: '2026-11-14',
      existingSettlements: [],
      entries: [],
      accounts: f.accounts,
      postings: [],
      debts: [],
      allocations: [],
    });
    const cmInSettle = recordCommitmentSettlementV7({
      commitment: cmIn,
      accountId: 'acc-cbe',
      amountCents: 90000,
      settledDateIso: '2026-11-16',
      existingSettlements: [cmOutSettle.settlement],
      entries: [cmOutSettle.entry],
      accounts: f.accounts,
      postings: cmOutSettle.postings,
      debts: [],
      allocations: [],
    });

    // SMS split where portion 1 is corrected!
    const draft = makeSmsDraft({ id: 'sms-corr-1', principalCents: 10000, serviceFeeCents: 0, totalAmountCents: 10000 });
    const builtSms = buildApprovedSmsLedgerEntry({
      draft,
      entryId: 'je-sms-c',
      finalType: 'expense',
      accountId: 'acc-telebirr',
      occurrenceDate: '2026-11-12',
      description: 'Split bill',
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      splitAllocations: [
        { id: 'c1', type: 'personal_expense', amountCents: 6000, categoryId: 'cat-food', description: 'Snacks' },
        { id: 'c2', type: 'receivable', amountCents: 4000, partyId: 'party-sara', description: 'Sara snack' },
      ],
    });

    const correctedP1 = buildDirectExpense({
      id: 'je-sms-c-p1-v2',
      assetAccountId: 'acc-telebirr',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-transport',
      amountCents: 6000,
      occurrenceDate: '2026-11-12',
      movementDate: '2026-11-12',
      description: 'Updated Snacks -> Transport',
    });

    const corrRes = correctJournalEntryV7({
      originalEntryId: 'je-sms-c-p1',
      replacementEntry: correctedP1.entry,
      replacementPostings: correctedP1.postings,
      correctionReason: 'Wrong category',
      accounts: f.accounts,
      entries: builtSms.entries,
      postings: builtSms.postings,
      debts: builtSms.debts,
      allocations: [],
      commitments: [],
      savingsGoals: [],
      simpleTransactions: [],
    });

    const input: UnifiedTransactionPresenterInput = {
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries: [cmOutSettle.entry, cmInSettle.entry, ...corrRes.updatedEntries],
      postings: [...cmOutSettle.postings, ...cmInSettle.postings, ...corrRes.updatedPostings],
      debts: corrRes.updatedDebts,
      commitments: [cmOutSettle.updatedCommitment, cmInSettle.updatedCommitment],
      commitmentSettlements: [cmOutSettle.settlement, cmInSettle.settlement],
      smsDrafts: [builtSms.updatedDraft],
    };

    const cmOutVm = presentUnifiedTransaction({ ...input, entryId: cmOutSettle.entry.id })!;
    assert.equal(cmOutVm.transactionType, 'commitment_payment');
    assert.equal(cmOutVm.direction, 'outflow');
    assert.equal(cmOutVm.commitmentId, 'cm-rent');
    assert.equal(cmOutVm.commitmentTitle, 'Apartment Rent');
    assert.equal(cmOutVm.commitmentDirection, 'outflow');

    const cmInVm = presentUnifiedTransaction({ ...input, entryId: cmInSettle.entry.id })!;
    assert.equal(cmInVm.transactionType, 'commitment_receipt');
    assert.equal(cmInVm.direction, 'inflow');
    assert.equal(cmInVm.commitmentId, 'cm-bonus');
    assert.equal(cmInVm.commitmentDirection, 'inflow');

    // Original superseded entry
    const origP1Vm = presentUnifiedTransaction({ ...input, entryId: 'je-sms-c-p1' })!;
    assert.equal(origP1Vm.status, 'superseded');
    assert.equal(origP1Vm.isSuperseded, true);
    assert.equal(origP1Vm.supersededByEntryId, 'je-sms-c-p1-v2');
    assert.equal(origP1Vm.canEdit, false);
    assert.equal(origP1Vm.canRefund, false);

    // Replacement entry retains SMS lineage and sibling context!
    const newP1Vm = presentUnifiedTransaction({ ...input, entryId: 'je-sms-c-p1-v2' })!;
    assert.equal(newP1Vm.status, 'active');
    assert.equal(newP1Vm.transactionType, 'sms_split_expense');
    assert.equal(newP1Vm.isCorrected, true);
    assert.equal(newP1Vm.correctedFromEntryId, 'je-sms-c-p1');
    assert.equal(newP1Vm.rootOriginalEntryId, 'je-sms-c-p1');
    assert.deepEqual(newP1Vm.correctionLineageIds, ['je-sms-c-p1', 'je-sms-c-p1-v2']);
    assert.equal(newP1Vm.isSmsDerived, true);
    assert.equal(newP1Vm.categoryId, 'cat-transport');
    assert.equal(newP1Vm.splitGroup?.portionIndex, 0);

    // Sibling portion 2 resolves portion 1 forward to 'je-sms-c-p1-v2'!
    const sibP2Vm = presentUnifiedTransaction({ ...input, entryId: 'je-sms-c-p2' })!;
    assert.equal(sibP2Vm.splitGroup?.portions[0].entryId, 'je-sms-c-p1-v2');
    assert.equal(sibP2Vm.splitGroup?.portions[0].status, 'active');
    assert.equal(sibP2Vm.splitGroup?.portions[0].categoryId, 'cat-transport');
  });

  it('9. handles voided, legacy non-ETB, currency-review, and missing/unresolvable SMS/sibling links safely', () => {
    const f = createBaseFixture();

    const usdExp = buildDirectExpense({
      id: 'je-usd-1',
      assetAccountId: 'acc-usd',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 2500,
      occurrenceDate: '2026-10-01',
      movementDate: '2026-10-01',
      description: 'Legacy USD Lunch',
    });

    const voidedExp = buildDirectExpense({
      id: 'je-voided-1',
      assetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 3000,
      occurrenceDate: '2026-11-10',
      movementDate: '2026-11-10',
      description: 'Voided coffee',
    });
    const voidedEntry: JournalEntry = {
      ...voidedExp.entry,
      isVoided: true,
      voidReason: 'Duplicate entry',
    };

    // Unsettled third-party expense without any cash settlement => needs_currency_review
    const unsettledThirdParty = buildThirdPartyPaidExpense({
      entryId: 'je-review-1',
      debtId: 'debt-review-1',
      partyId: 'party-sara',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      payableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.payable,
      categoryId: 'cat-food',
      amountCents: 4500,
      occurrenceDate: '2026-11-10',
      description: 'Unsettled third-party lunch',
    });

    // SMS split draft where sibling entry 'je-missing-sib' is missing from ledger!
    const brokenSplitDraft = makeSmsDraft({
      id: 'sms-broken-sib',
      status: 'approved',
      approvedEntryId: 'je-sms-present',
      approvedEntryIds: ['je-sms-present', 'je-missing-sib'],
    });
    const presentExp = buildDirectExpense({
      id: 'je-sms-present',
      assetAccountId: 'acc-telebirr',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 10000,
      occurrenceDate: '2026-11-12',
      movementDate: '2026-11-12',
      description: 'Present SMS portion',
    });

    // Standalone expense without SMS link
    const standaloneExp = buildDirectExpense({
      id: 'je-no-sms',
      assetAccountId: 'acc-cash',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 1500,
      occurrenceDate: '2026-11-12',
      movementDate: '2026-11-12',
      description: 'Cash snack',
    });

    const allVms = presentUnifiedTransactions({
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries: [usdExp.entry, voidedEntry, unsettledThirdParty.entry, presentExp.entry, standaloneExp.entry],
      postings: [
        ...usdExp.postings,
        ...voidedExp.postings,
        ...unsettledThirdParty.postings,
        ...presentExp.postings,
        ...standaloneExp.postings,
      ],
      debts: [unsettledThirdParty.debt],
      smsDrafts: [brokenSplitDraft],
    });

    const byId = new Map(allVms.map((v) => [v.entryId, v]));

    const usdVm = byId.get('je-usd-1')!;
    assert.equal(usdVm.status, 'legacy_non_etb');
    assert.equal(usdVm.isEtb, false);
    assert.equal(usdVm.currencyCode, 'USD');
    assert.equal(usdVm.isLegacyReadOnly, true);
    assert.equal(usdVm.canEdit, false);
    assert.equal(usdVm.canRefund, false);
    assert.equal(usdVm.canVoid, false);

    const voidVm = byId.get('je-voided-1')!;
    assert.equal(voidVm.status, 'voided');
    assert.equal(voidVm.isVoided, true);
    assert.equal(voidVm.voidReason, 'Duplicate entry');
    assert.equal(voidVm.isEtb, true);
    assert.equal(voidVm.currencyCode, 'ETB');
    assert.equal(voidVm.canEdit, false);
    assert.equal(voidVm.canRefund, false);
    assert.equal(voidVm.canVoid, false);

    const reviewVm = byId.get('je-review-1')!;
    assert.equal(reviewVm.status, 'needs_currency_review');
    assert.equal(reviewVm.isLegacyReadOnly, true);
    assert.equal(reviewVm.canVoid, false);

    const brokenSmsVm = byId.get('je-sms-present')!;
    assert.equal(brokenSmsVm.splitGroup?.hasUnavailableSiblings, true);
    assert.equal(brokenSmsVm.splitGroup?.portions[0].available, true);
    assert.equal(brokenSmsVm.splitGroup?.portions[1].available, false);
    assert.equal(brokenSmsVm.splitGroup?.portions[1].entryId, 'je-missing-sib');

    const standaloneVm = byId.get('je-no-sms')!;
    assert.equal(standaloneVm.isSmsDerived, false);
    assert.equal(standaloneVm.smsContext, undefined);
    assert.equal(standaloneVm.splitGroup, undefined);
  });

  it('10. synthesizes meaningful titles for generic labels and exposes rawSmsText, canRestore, debt action flags, and accountingLines', () => {
    const f = createBaseFixture();

    const genericLend = buildLendMoney({
      entryId: 'je-gen-lend',
      debtId: 'debt-gen-lend',
      partyId: 'party-sara',
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      sourceAssetAccountId: 'acc-cbe',
      amountCents: 25000,
      date: '2026-11-10',
      description: 'Debt',
    });

    const genericRepayIn = buildDebtSettlement({
      settlementEntryId: 'je-gen-settle-in',
      debt: genericLend.debt,
      settlementAccountId: 'acc-cbe',
      debtAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      allocatedPrincipalCents: 10000,
      settlementDate: '2026-11-11',
      description: 'Settlement',
    });

    const genericBorrow = buildBorrowMoney({
      entryId: 'je-gen-borrow',
      debtId: 'debt-gen-borrow',
      partyId: 'party-dawit',
      destAssetAccountId: 'acc-cash',
      payableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.payable,
      amountCents: 30000,
      date: '2026-11-10',
      description: 'Debt',
    });

    const genericRepayOut = buildDebtSettlement({
      settlementEntryId: 'je-gen-settle-out',
      debt: genericBorrow.debt,
      settlementAccountId: 'acc-cbe',
      debtAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.payable,
      allocatedPrincipalCents: 15000,
      settlementDate: '2026-11-12',
      description: 'Settlement',
    });

    const voidedRestorable = buildDirectExpense({
      id: 'je-voided-restorable',
      assetAccountId: 'acc-cbe',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 5000,
      occurrenceDate: '2026-11-12',
      movementDate: '2026-11-12',
      description: 'Tea',
    });
    const voidedEntry: JournalEntry = {
      ...voidedRestorable.entry,
      isVoided: true,
      voidReason: 'Accidental void',
    };

    const smsDraft = makeSmsDraft({
      id: 'sms-raw-1',
      status: 'approved',
      approvedEntryId: 'je-sms-raw-p1',
      approvedEntryIds: ['je-sms-raw-p1', 'je-sms-raw-p2'],
    });
    const smsExp = buildDirectExpense({
      id: 'je-sms-raw-p1',
      assetAccountId: 'acc-telebirr',
      expenseAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.expense,
      categoryId: 'cat-food',
      amountCents: 12000,
      occurrenceDate: '2026-11-12',
      movementDate: '2026-11-12',
      description: 'SMS Split Expense',
    });
    const smsUnassignedRec = buildLendMoney({
      entryId: 'je-sms-raw-p2',
      debtId: 'debt-sms-raw-p2',
      partyId: '',
      receivableAccountId: SYSTEM_CONTROL_ACCOUNT_IDS.receivable,
      sourceAssetAccountId: 'acc-telebirr',
      amountCents: 8000,
      date: '2026-11-12',
      description: 'SMS Split',
    });
    const unassignedDebt: Debt = {
      ...smsUnassignedRec.debt,
      partyId: undefined,
      sourceType: 'sms_split',
      sourceRef: 'sms-raw-1',
    };

    const vms = presentUnifiedTransactions({
      accounts: f.accounts,
      categories: f.categories,
      parties: f.parties,
      entries: [
        genericLend.entry,
        genericRepayIn.entry,
        genericBorrow.entry,
        genericRepayOut.entry,
        voidedEntry,
        smsExp.entry,
        smsUnassignedRec.entry,
      ],
      postings: [
        ...genericLend.postings,
        ...genericRepayIn.postings,
        ...genericBorrow.postings,
        ...genericRepayOut.postings,
        ...voidedRestorable.postings,
        ...smsExp.postings,
        ...smsUnassignedRec.postings,
      ],
      debts: [genericRepayIn.updatedDebt, genericRepayOut.updatedDebt, unassignedDebt],
      allocations: [genericRepayIn.allocation, genericRepayOut.allocation],
      smsDrafts: [smsDraft],
    });
    const byId = new Map(vms.map((v) => [v.entryId, v]));

    assert.equal(byId.get('je-gen-lend')!.title, 'Lent to Sara Tadesse');
    assert.equal(byId.get('je-gen-lend')!.canSettle, true);
    assert.equal(byId.get('je-gen-lend')!.canEditDebtInfo, true);
    assert.equal(byId.get('je-gen-lend')!.canAssignPerson, false);
    assert.equal(byId.get('je-gen-settle-in')!.title, 'Repayment from Sara Tadesse');
    assert.equal(byId.get('je-gen-settle-in')!.isSettlement, true);
    assert.equal(byId.get('je-gen-borrow')!.title, 'Borrowed from Dawit Bekele');
    assert.equal(byId.get('je-gen-settle-out')!.title, 'Repayment to Dawit Bekele');

    assert.equal(byId.get('je-voided-restorable')!.canRestore, true);
    assert.equal(byId.get('je-voided-restorable')!.accountingLines.length, 2);

    const smsExpVm = byId.get('je-sms-raw-p1')!;
    assert.equal(smsExpVm.title, 'Personal portion (Food & Dining)');
    assert.equal(smsExpVm.smsContext?.rawSmsText, 'Paid 200 ETB + 1 ETB fee');

    const smsRecVm = byId.get('je-sms-raw-p2')!;
    assert.equal(smsRecVm.title, 'Shared payment receivable (Unassigned)');
    assert.equal(smsRecVm.canAssignPerson, true);
    assert.deepEqual(smsRecVm.assignableDebtIds, ['debt-sms-raw-p2']);
  });
});

