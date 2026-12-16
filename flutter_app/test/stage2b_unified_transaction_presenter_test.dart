import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/domain/finance/finance_models.dart';
import 'package:personal_management_app/domain/finance/finance_sms_models.dart';
import 'package:personal_management_app/domain/finance/unified_transaction_presenter.dart';

void main() {
  ({
    List<AccountModel> accounts,
    List<TransactionCategoryModel> categories,
    List<PartyModel> parties,
  }) createBaseFixture() {
    final accounts = <AccountModel>[
      AccountModel(
        id: SystemControlAccounts.equity,
        name: 'Opening Balance Equity',
        type: AccountType.equity,
        subType: AccountSubType.openingEquity,
        isSystem: true,
      ),
      AccountModel(
        id: SystemControlAccounts.expense,
        name: 'System Expense',
        type: AccountType.expense,
        subType: AccountSubType.nominalExpense,
        isSystem: true,
      ),
      AccountModel(
        id: SystemControlAccounts.income,
        name: 'System Income',
        type: AccountType.income,
        subType: AccountSubType.nominalIncome,
        isSystem: true,
      ),
      AccountModel(
        id: SystemControlAccounts.receivable,
        name: 'Accounts Receivable',
        type: AccountType.asset,
        subType: AccountSubType.receivable,
        isSystem: true,
      ),
      AccountModel(
        id: SystemControlAccounts.payable,
        name: 'Accounts Payable',
        type: AccountType.liability,
        subType: AccountSubType.payable,
        isSystem: true,
      ),
      AccountModel(
        id: SystemControlAccounts.legacyOffset,
        name: 'Legacy Clearing',
        type: AccountType.equity,
        subType: AccountSubType.legacyClearing,
        isSystem: true,
      ),
      AccountModel(
        id: 'acc-cbe',
        name: 'CBE Main',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 1000000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: 'acc-telebirr',
        name: 'Telebirr Wallet',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
        openingBalanceCents: 500000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: 'acc-cash',
        name: 'Cash Pocket',
        type: AccountType.asset,
        subType: AccountSubType.cash,
        currencyCode: 'ETB',
        openingBalanceCents: 200000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: 'acc-usd',
        name: 'USD Savings',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'USD',
        openingBalanceCents: 50000,
        openingBalanceDate: '2026-11-01',
      ),
    ];

    final categories = <TransactionCategoryModel>[
      TransactionCategoryModel(
          id: 'cat-food', name: 'Food & Dining', type: 'expense'),
      TransactionCategoryModel(
          id: 'cat-transport', name: 'Transport', type: 'expense'),
      TransactionCategoryModel(
          id: 'cat-fees', name: 'Financial Fees', type: 'expense'),
      TransactionCategoryModel(
          id: 'cat-salary', name: 'Salary', type: 'income'),
      TransactionCategoryModel(
          id: 'cat-rent', name: 'Housing & Rent', type: 'expense'),
    ];

    final parties = <PartyModel>[
      PartyModel(
          id: 'party-sara', name: 'Sara Tadesse', phone: '+251911223344'),
      PartyModel(
          id: 'party-dawit', name: 'Dawit Bekele', phone: '+251922334455'),
    ];

    return (accounts: accounts, categories: categories, parties: parties);
  }

  FinanceSmsDraftModel makeSmsDraft({
    String id = 'sms-draft-1',
    int principalCents = 20000,
    int serviceFeeCents = 100,
    int? totalAmountCents = 20100,
    SmsDraftStatus status = SmsDraftStatus.approved,
    String? approvedEntryId,
    List<String>? approvedEntryIds,
    List<SmsSplitAllocationModel>? reviewedSplitAllocations,
  }) {
    return FinanceSmsDraftModel(
      id: id,
      provider: SmsProvider.telebirr,
      fingerprint: 'fp-$id',
      transactionReference: 'TB-REF-200',
      receiptUrl: 'https://telebirr.example/receipt/TB-REF-200',
      suggestedType: SmsSuggestedTransactionType.expense,
      direction: SmsDirection.outgoing,
      principalCents: principalCents,
      serviceFeeCents: serviceFeeCents,
      totalAmountCents: totalAmountCents,
      accountHint: '****0011',
      counterpartyName: 'Tomoca Coffee',
      transactionDateIso: '2026-11-12',
      receivedAtUtc: DateTime.utc(2026, 11, 12, 9),
      confidence: SmsParseConfidence.high,
      status: status,
      suggestedAccountId: 'acc-telebirr',
      suggestedCategoryId: 'cat-food',
      reviewedSplitAllocations: reviewedSplitAllocations,
      approvedEntryId: approvedEntryId,
      approvedEntryIds: approvedEntryIds,
      rawSmsText: 'Paid 200 ETB + 1 ETB fee',
    );
  }

  group('Daywell Finance Stage 2B — UnifiedTransactionPresenter', () {
    test(
        '1. classifies ordinary expense and income with direction, amounts, fees, and categories',
        () {
      final f = createBaseFixture();

      final expBuilt = DoubleEntryEngine.buildDirectExpense(
        entryId: 'je-exp-1',
        paidAccountId: 'acc-cbe',
        categoryId: 'cat-food',
        amountCents: 15000,
        feeCents: 250,
        feeCategoryId: 'cat-fees',
        date: '2026-11-10',
        description: 'Lunch at Kaldis',
      );
      final incBuilt = DoubleEntryEngine.buildDirectIncome(
        entryId: 'je-inc-1',
        destAccountId: 'acc-cbe',
        categoryId: 'cat-salary',
        amountCents: 250000,
        date: '2026-11-11',
        description: 'Monthly Salary',
      );

      final entries = [
        expBuilt['entry'] as JournalEntryModel,
        incBuilt['entry'] as JournalEntryModel,
      ];
      final postings = [
        ...(expBuilt['postings'] as List<PostingModel>),
        ...(incBuilt['postings'] as List<PostingModel>),
      ];

      final expVm = UnifiedTransactionPresenter.presentEntry(
        entryId: 'je-exp-1',
        accounts: f.accounts,
        categories: f.categories,
        parties: f.parties,
        entries: entries,
        postings: postings,
      )!;
      expect(expVm.transactionType, UnifiedTransactionType.expense);
      expect(expVm.direction, UnifiedFinancialDirection.outflow);
      expect(expVm.principalCents, 15000);
      expect(expVm.feeCents, 250);
      expect(expVm.totalOutflowCents, 15250);
      expect(expVm.amountCents, 15250);
      expect(expVm.sourceAccountId, 'acc-cbe');
      expect(expVm.sourceAccountName, 'CBE Main');
      expect(expVm.categoryId, 'cat-food');
      expect(expVm.categoryName, 'Food & Dining');
      expect(expVm.feeCategoryId, 'cat-fees');
      expect(expVm.feeCategoryName, 'Financial Fees');
      expect(expVm.isEtb, isTrue);
      expect(expVm.canEdit, isTrue);
      expect(expVm.canRefund, isTrue);
      expect(expVm.canVoid, isTrue);
      expect(expVm.canOpenInPeopleBalances, isFalse);

      final incVm = UnifiedTransactionPresenter.presentEntry(
        entryId: 'je-inc-1',
        accounts: f.accounts,
        categories: f.categories,
        parties: f.parties,
        entries: entries,
        postings: postings,
      )!;
      expect(incVm.transactionType, UnifiedTransactionType.income);
      expect(incVm.direction, UnifiedFinancialDirection.inflow);
      expect(incVm.principalCents, 250000);
      expect(incVm.feeCents, 0);
      expect(incVm.totalOutflowCents, 0);
      expect(incVm.amountCents, 250000);
      expect(incVm.destinationAccountId, 'acc-cbe');
      expect(incVm.categoryId, 'cat-salary');
      expect(incVm.categoryName, 'Salary');
      expect(incVm.canRefund, isFalse);
      expect(incVm.canVoid, isTrue);
    });

    test(
        '2. presents transfers with internalTransfer direction, endpoints, and non-double-counted fee',
        () {
      final f = createBaseFixture();
      final trfBuilt = DoubleEntryEngine.buildTransfer(
        entryId: 'je-trf-1',
        fromAssetAccountId: 'acc-cbe',
        toAssetAccountId: 'acc-telebirr',
        amountCents: 100000,
        date: '2026-11-10',
        description: 'Top up Telebirr',
        transferFeeCents: 500,
        feeExpenseAccountId: SystemControlAccounts.expense,
        feeCategoryId: 'cat-fees',
      );

      final vm = UnifiedTransactionPresenter.presentEntry(
        entryId: 'je-trf-1',
        accounts: f.accounts,
        categories: f.categories,
        entries: [trfBuilt['entry'] as JournalEntryModel],
        postings: trfBuilt['postings'] as List<PostingModel>,
      )!;

      expect(vm.transactionType, UnifiedTransactionType.transfer);
      expect(vm.direction, UnifiedFinancialDirection.internalTransfer);
      expect(vm.principalCents, 100000);
      expect(vm.feeCents, 500);
      expect(vm.totalOutflowCents, 100500);
      expect(vm.amountCents, 100000);
      expect(vm.sourceAccountId, 'acc-cbe');
      expect(vm.destinationAccountId, 'acc-telebirr');
      expect(vm.accountsDisplayLabel, 'CBE Main → Telebirr Wallet');
      expect(vm.feeCategoryId, 'cat-fees');
      expect(vm.canEdit, isTrue);
      expect(vm.canRefund, isFalse);
      expect(vm.canVoid, isTrue);
    });

    test(
        '3. presents lend, borrow, and third-party paid expenses without inflating receivables by fees',
        () {
      final f = createBaseFixture();

      final lendBuilt = DoubleEntryEngine.buildLendMoney(
        entryId: 'je-lend-1',
        debtId: 'debt-lend-1',
        partyId: 'party-sara',
        receivableAccountId: SystemControlAccounts.receivable,
        sourceAssetAccountId: 'acc-cbe',
        amountCents: 50000,
        feeCents: 300,
        feeExpenseAccountId: SystemControlAccounts.expense,
        feeCategoryId: 'cat-fees',
        date: '2026-11-10',
        dueDate: '2026-12-10',
        description: 'Lent Sara 500 ETB',
      );
      final borrowBuilt = DoubleEntryEngine.buildBorrowMoney(
        entryId: 'je-borrow-1',
        debtId: 'debt-borrow-1',
        partyId: 'party-dawit',
        destAssetAccountId: 'acc-cash',
        payableAccountId: SystemControlAccounts.payable,
        amountCents: 80000,
        feeCents: 100,
        feeExpenseAccountId: SystemControlAccounts.expense,
        feeCategoryId: 'cat-fees',
        date: '2026-11-10',
        description: 'Borrowed from Dawit',
      );
      final thirdPartyBuilt = DoubleEntryEngine.buildThirdPartyPaidExpense(
        entryId: 'je-third-1',
        debtId: 'debt-third-1',
        partyId: 'party-dawit',
        expenseAccountId: SystemControlAccounts.expense,
        payableAccountId: SystemControlAccounts.payable,
        categoryId: 'cat-transport',
        amountCents: 12000,
        occurrenceDate: '2026-11-10',
        description: 'Dawit paid taxi fare',
      );

      final entries = [
        lendBuilt['entry'] as JournalEntryModel,
        borrowBuilt['entry'] as JournalEntryModel,
        thirdPartyBuilt['entry'] as JournalEntryModel,
      ];
      final postings = [
        ...(lendBuilt['postings'] as List<PostingModel>),
        ...(borrowBuilt['postings'] as List<PostingModel>),
        ...(thirdPartyBuilt['postings'] as List<PostingModel>),
      ];
      final debts = [
        lendBuilt['debt'] as DebtModel,
        borrowBuilt['debt'] as DebtModel,
        thirdPartyBuilt['debt'] as DebtModel,
      ];

      final lendVm = UnifiedTransactionPresenter.presentEntry(
        entryId: 'je-lend-1',
        accounts: f.accounts,
        categories: f.categories,
        parties: f.parties,
        entries: entries,
        postings: postings,
        debts: debts,
      )!;
      expect(lendVm.transactionType, UnifiedTransactionType.lend);
      expect(lendVm.direction, UnifiedFinancialDirection.outflow);
      expect(lendVm.principalCents, 50000);
      expect(lendVm.feeCents, 300);
      expect(lendVm.totalOutflowCents, 50300);
      expect(lendVm.amountCents, 50000);
      expect(lendVm.debtPrincipalCents, 50000);
      expect(lendVm.debtOutstandingCents, 50000);
      expect(lendVm.partyId, 'party-sara');
      expect(lendVm.counterpartyName, 'Sara Tadesse');
      expect(lendVm.canOpenInPeopleBalances, isTrue);
      expect(lendVm.canEdit, isFalse);

      final borrowVm = UnifiedTransactionPresenter.presentEntry(
        entryId: 'je-borrow-1',
        accounts: f.accounts,
        categories: f.categories,
        parties: f.parties,
        entries: entries,
        postings: postings,
        debts: debts,
      )!;
      expect(borrowVm.transactionType, UnifiedTransactionType.borrow);
      expect(borrowVm.direction, UnifiedFinancialDirection.inflow);
      expect(borrowVm.principalCents, 80000);
      expect(borrowVm.feeCents, 100);
      expect(borrowVm.totalOutflowCents, 100);
      expect(borrowVm.amountCents, 80000);
      expect(borrowVm.debtType, DebtType.payable);
      expect(borrowVm.counterpartyName, 'Dawit Bekele');
      expect(borrowVm.canOpenInPeopleBalances, isTrue);

      final thirdVm = UnifiedTransactionPresenter.presentEntry(
        entryId: 'je-third-1',
        accounts: f.accounts,
        categories: f.categories,
        parties: f.parties,
        entries: entries,
        postings: postings,
        debts: debts,
      )!;
      expect(thirdVm.transactionType,
          UnifiedTransactionType.thirdPartyPaidExpense);
      expect(thirdVm.direction, UnifiedFinancialDirection.outflow);
      expect(thirdVm.principalCents, 12000);
      expect(thirdVm.categoryId, 'cat-transport');
      expect(thirdVm.counterpartyName, 'Dawit Bekele');
      expect(thirdVm.canOpenInPeopleBalances, isTrue);
    });

    test(
        '4. presents cash settlements, non-cash settlements, write-offs, opening balances, and opening debts',
        () {
      final f = createBaseFixture();

      final lendBuilt = DoubleEntryEngine.buildLendMoney(
        entryId: 'je-lend-base',
        debtId: 'debt-rec-1',
        partyId: 'party-sara',
        receivableAccountId: SystemControlAccounts.receivable,
        sourceAssetAccountId: 'acc-cbe',
        amountCents: 100000,
        date: '2026-11-05',
        description: 'Loan to Sara',
      );
      final cashSettleRec = DoubleEntryEngine.buildDebtSettlement(
        settlementEntryId: 'je-settle-cash-rec',
        debt: lendBuilt['debt'] as DebtModel,
        settlementAssetAccountId: 'acc-telebirr',
        debtAccountId: SystemControlAccounts.receivable,
        allocatedPrincipalCents: 40000,
        interestCents: 2000,
        interestAccountId: SystemControlAccounts.income,
        feeCents: 150,
        feeAccountId: SystemControlAccounts.expense,
        feeCategoryId: 'cat-fees',
        settlementDate: '2026-11-10',
        description: 'Sara repaid 400 + 20 interest',
      );
      final nonCashSettleRec = DoubleEntryEngine.buildNonCashDebtSettlement(
        settlementEntryId: 'je-settle-noncash-rec',
        debt: cashSettleRec['updatedDebt'] as DebtModel,
        allocatedPrincipalCents: 30000,
        settlementDate: '2026-11-12',
        description: 'Offset against dinner',
      );

      final writeOffEntry = JournalEntryModel(
        id: 'je-writeoff-rec',
        entryType: EntryType.writeOff,
        description: 'Debt Write-Off: Forgiven remaining 300 ETB',
        occurrenceDate: '2026-11-15',
      );
      final writeOffPostings = <PostingModel>[
        PostingModel(
          id: 'je-writeoff-rec-dr-exp',
          entryId: 'je-writeoff-rec',
          accountId: SystemControlAccounts.expense,
          amountCents: 30000,
          direction: PostingDirection.debit,
          accountMovementDate: '2026-11-15',
        ),
        PostingModel(
          id: 'je-writeoff-rec-cr-rec',
          entryId: 'je-writeoff-rec',
          accountId: SystemControlAccounts.receivable,
          amountCents: 30000,
          direction: PostingDirection.credit,
          accountMovementDate: '2026-11-15',
        ),
      ];
      final writtenOffDebt = nonCashSettleRec.updatedDebt.copyWith(
        outstandingCents: 0,
        status: DebtStatus.writtenOff,
        writeOffEntryId: writeOffEntry.id,
      );

      final borrowBuilt = DoubleEntryEngine.buildBorrowMoney(
        entryId: 'je-borrow-base',
        debtId: 'debt-pay-1',
        partyId: 'party-dawit',
        destAssetAccountId: 'acc-cash',
        payableAccountId: SystemControlAccounts.payable,
        amountCents: 50000,
        date: '2026-11-05',
        description: 'Loan from Dawit',
      );
      final cashSettlePay = DoubleEntryEngine.buildDebtSettlement(
        settlementEntryId: 'je-settle-cash-pay',
        debt: borrowBuilt['debt'] as DebtModel,
        settlementAssetAccountId: 'acc-cbe',
        debtAccountId: SystemControlAccounts.payable,
        allocatedPrincipalCents: 20000,
        interestCents: 1000,
        interestAccountId: SystemControlAccounts.expense,
        feeCents: 100,
        feeAccountId: SystemControlAccounts.expense,
        feeCategoryId: 'cat-fees',
        settlementDate: '2026-11-11',
        description: 'Repaid Dawit 200 + 10 interest',
      );

      final openBalBuilt = DoubleEntryEngine.buildOpeningBalance(
        entryId: 'je-open-cbe',
        account: f.accounts.firstWhere((a) => a.id == 'acc-cbe'),
      );
      final openDebtBuilt = DoubleEntryEngine.buildOpeningDebt(
        entryId: 'je-open-debt-1',
        debtId: 'debt-open-1',
        debtType: DebtType.receivable,
        partyId: 'party-sara',
        principalCents: 65000,
        occurrenceDate: '2026-11-01',
        description: 'Pre-Daywell Sara balance',
        currencyCode: 'ETB',
      );

      final vms = UnifiedTransactionPresenter.presentAll(
        accounts: f.accounts,
        categories: f.categories,
        parties: f.parties,
        entries: [
          lendBuilt['entry'] as JournalEntryModel,
          cashSettleRec['entry'] as JournalEntryModel,
          nonCashSettleRec.entry,
          writeOffEntry,
          borrowBuilt['entry'] as JournalEntryModel,
          cashSettlePay['entry'] as JournalEntryModel,
          openBalBuilt['entry'] as JournalEntryModel,
          openDebtBuilt.entry,
        ],
        postings: [
          ...(lendBuilt['postings'] as List<PostingModel>),
          ...(cashSettleRec['postings'] as List<PostingModel>),
          ...nonCashSettleRec.postings,
          ...writeOffPostings,
          ...(borrowBuilt['postings'] as List<PostingModel>),
          ...(cashSettlePay['postings'] as List<PostingModel>),
          ...(openBalBuilt['postings'] as List<PostingModel>),
          ...openDebtBuilt.postings,
        ],
        debts: [
          writtenOffDebt,
          cashSettlePay['updatedDebt'] as DebtModel,
          openDebtBuilt.debt,
        ],
        allocations: [
          cashSettleRec['allocation'] as SettlementAllocationModel,
          nonCashSettleRec.allocation,
          cashSettlePay['allocation'] as SettlementAllocationModel,
        ],
      );
      final byId = {for (final vm in vms) vm.entryId: vm};

      final cashRecVm = byId['je-settle-cash-rec']!;
      expect(cashRecVm.transactionType, UnifiedTransactionType.cashSettlement);
      expect(cashRecVm.direction, UnifiedFinancialDirection.inflow);
      expect(cashRecVm.principalCents, 40000);
      expect(cashRecVm.interestCents, 2000);
      expect(cashRecVm.feeCents, 150);
      expect(cashRecVm.amountCents, 42000);
      expect(cashRecVm.totalOutflowCents, 150);
      expect(cashRecVm.settlementAllocationCents, 40000);
      expect(cashRecVm.destinationAccountId, 'acc-telebirr');
      expect(cashRecVm.canVoid, isFalse);
      expect(cashRecVm.canOpenInPeopleBalances, isTrue);

      final cashPayVm = byId['je-settle-cash-pay']!;
      expect(cashPayVm.transactionType, UnifiedTransactionType.cashSettlement);
      expect(cashPayVm.direction, UnifiedFinancialDirection.outflow);
      expect(cashPayVm.principalCents, 20000);
      expect(cashPayVm.interestCents, 1000);
      expect(cashPayVm.feeCents, 100);
      expect(cashPayVm.totalOutflowCents, 21100);
      expect(cashPayVm.amountCents, 21100);
      expect(cashPayVm.sourceAccountId, 'acc-cbe');
      expect(cashPayVm.canVoid, isTrue);

      final nonCashVm = byId['je-settle-noncash-rec']!;
      expect(
          nonCashVm.transactionType, UnifiedTransactionType.nonCashSettlement);
      expect(nonCashVm.direction, UnifiedFinancialDirection.nonCash);
      expect(nonCashVm.principalCents, 30000);
      expect(nonCashVm.feeCents, 0);
      expect(nonCashVm.isEtb, isTrue);

      final woVm = byId['je-writeoff-rec']!;
      expect(woVm.transactionType, UnifiedTransactionType.debtWriteOff);
      expect(woVm.direction, UnifiedFinancialDirection.nonCash);
      expect(woVm.principalCents, 30000);
      expect(woVm.debtStatus, DebtStatus.writtenOff);
      expect(woVm.canOpenInPeopleBalances, isTrue);

      final openBalVm = byId['je-open-cbe']!;
      expect(openBalVm.transactionType, UnifiedTransactionType.openingBalance);
      expect(openBalVm.direction, UnifiedFinancialDirection.nonCash);
      expect(openBalVm.principalCents, 1000000);
      expect(openBalVm.canVoid, isFalse);
      expect(openBalVm.canEdit, isFalse);

      final openDebtVm = byId['je-open-debt-1']!;
      expect(openDebtVm.transactionType, UnifiedTransactionType.openingDebt);
      expect(openDebtVm.direction, UnifiedFinancialDirection.nonCash);
      expect(openDebtVm.principalCents, 65000);
      expect(openDebtVm.isEtb, isTrue);
      expect(openDebtVm.canOpenInPeopleBalances, isTrue);
    });

    test(
        '5. classifies expense refunds and tracks partial vs full refund eligibility',
        () {
      final f = createBaseFixture();
      final expBuilt = DoubleEntryEngine.buildDirectExpense(
        entryId: 'je-exp-ref-orig',
        paidAccountId: 'acc-cbe',
        categoryId: 'cat-food',
        amountCents: 20000,
        feeCents: 100,
        feeCategoryId: 'cat-fees',
        date: '2026-11-10',
        description: 'Groceries',
      );
      final expEntry = expBuilt['entry'] as JournalEntryModel;
      final expPostings = expBuilt['postings'] as List<PostingModel>;

      final refund1 = DoubleEntryEngine.buildExpenseRefund(
        refundEntryId: 'je-ref-1',
        originalEntryId: 'je-exp-ref-orig',
        refundAccountId: 'acc-cbe',
        refundCents: 8000,
        refundDateIso: '2026-11-12',
        note: 'Returned item',
        entries: [expEntry],
        postings: expPostings,
        accounts: f.accounts,
      );
      final ref1Entry = refund1['entry'] as JournalEntryModel;
      final ref1Postings = refund1['postings'] as List<PostingModel>;

      final origPartialVm = UnifiedTransactionPresenter.presentEntry(
        entryId: 'je-exp-ref-orig',
        accounts: f.accounts,
        categories: f.categories,
        entries: [expEntry, ref1Entry],
        postings: [...expPostings, ...ref1Postings],
      )!;
      expect(origPartialVm.refundedCents, 8000);
      expect(origPartialVm.remainingRefundableCents, 12000);
      expect(origPartialVm.isPartiallyRefunded, isTrue);
      expect(origPartialVm.isFullyRefunded, isFalse);
      expect(origPartialVm.canRefund, isTrue);
      expect(origPartialVm.canVoid, isFalse);
      expect(origPartialVm.canEdit, isFalse);

      final refVm = UnifiedTransactionPresenter.presentEntry(
        entryId: 'je-ref-1',
        accounts: f.accounts,
        categories: f.categories,
        entries: [expEntry, ref1Entry],
        postings: [...expPostings, ...ref1Postings],
      )!;
      expect(refVm.transactionType, UnifiedTransactionType.expenseRefund);
      expect(refVm.direction, UnifiedFinancialDirection.inflow);
      expect(refVm.principalCents, 8000);
      expect(refVm.amountCents, 8000);
      expect(refVm.feeCents, 0);
      expect(refVm.isRefundEntry, isTrue);
      expect(refVm.refundOriginEntryId, 'je-exp-ref-orig');
      expect(refVm.destinationAccountId, 'acc-cbe');
      expect(refVm.categoryId, 'cat-food');
      expect(refVm.canVoid, isTrue);

      final refund2 = DoubleEntryEngine.buildExpenseRefund(
        refundEntryId: 'je-ref-2',
        originalEntryId: 'je-exp-ref-orig',
        refundAccountId: 'acc-cbe',
        refundCents: 12000,
        refundDateIso: '2026-11-13',
        entries: [expEntry, ref1Entry],
        postings: [...expPostings, ...ref1Postings],
        accounts: f.accounts,
      );
      final ref2Entry = refund2['entry'] as JournalEntryModel;
      final ref2Postings = refund2['postings'] as List<PostingModel>;

      final origFullVm = UnifiedTransactionPresenter.presentEntry(
        entryId: 'je-exp-ref-orig',
        accounts: f.accounts,
        categories: f.categories,
        entries: [expEntry, ref1Entry, ref2Entry],
        postings: [...expPostings, ...ref1Postings, ...ref2Postings],
      )!;
      expect(origFullVm.refundedCents, 20000);
      expect(origFullVm.remainingRefundableCents, 0);
      expect(origFullVm.isPartiallyRefunded, isFalse);
      expect(origFullVm.isFullyRefunded, isTrue);
      expect(origFullVm.canRefund, isFalse);
    });

    test(
        '6. classifies manual split expenses including multi-allocation, unassigned receivables, and fee',
        () {
      final f = createBaseFixture();

      final simpleSplit = DoubleEntryEngine.buildSplitExpense(
        entryId: 'je-split-simple',
        debtId: 'debt-split-simple',
        partyId: 'party-sara',
        myExpenseAccountId: SystemControlAccounts.expense,
        receivableAccountId: SystemControlAccounts.receivable,
        paidAssetAccountId: 'acc-cbe',
        myShareCents: 40000,
        theirShareCents: 60000,
        categoryId: 'cat-food',
        occurrenceDate: '2026-11-10',
        description: 'Dinner bill split',
      );

      final multiSplit = DoubleEntryEngine.buildMultiAllocationSplitExpense(
        entryId: 'je-split-multi',
        expenseAccountId: SystemControlAccounts.expense,
        receivableAccountId: SystemControlAccounts.receivable,
        paidAssetAccountId: 'acc-telebirr',
        occurrenceDate: '2026-11-11',
        description: 'Shared lunch & coffee',
        feeCents: 100,
        feeCategoryId: 'cat-fees',
        allocations: const [
          MultiAllocationSplitItem(
            treatment: SplitAllocationTreatment.personalExpense,
            amountCents: 7000,
            categoryId: 'cat-food',
            description: 'My meal',
          ),
          MultiAllocationSplitItem(
            treatment: SplitAllocationTreatment.receivable,
            amountCents: 8000,
            partyId: 'party-sara',
            description: 'Sara share',
          ),
          MultiAllocationSplitItem(
            treatment: SplitAllocationTreatment.receivable,
            amountCents: 5000,
            description: 'Mystery friend share',
          ),
        ],
      );

      final entries = [
        simpleSplit['entry'] as JournalEntryModel,
        multiSplit.entry,
      ];
      final postings = [
        ...(simpleSplit['postings'] as List<PostingModel>),
        ...multiSplit.postings,
      ];
      final debts = [
        simpleSplit['debt'] as DebtModel,
        ...multiSplit.debts,
      ];

      final simpleVm = UnifiedTransactionPresenter.presentEntry(
        entryId: 'je-split-simple',
        accounts: f.accounts,
        categories: f.categories,
        parties: f.parties,
        entries: entries,
        postings: postings,
        debts: debts,
      )!;
      expect(
          simpleVm.transactionType, UnifiedTransactionType.manualSplitExpense);
      expect(simpleVm.isManualSplit, isTrue);
      expect(simpleVm.personalExpenseCents, 40000);
      expect(simpleVm.receivableCents, 60000);
      expect(simpleVm.principalCents, 100000);
      expect(simpleVm.feeCents, 0);
      expect(simpleVm.totalOutflowCents, 100000);
      expect(simpleVm.partyId, 'party-sara');
      expect(simpleVm.isUnassignedReceivable, isFalse);
      expect(simpleVm.splitGroup?.kind, UnifiedSplitGroupKind.manualSplit);
      expect(simpleVm.splitGroup?.portions.length, 2);

      final multiVm = UnifiedTransactionPresenter.presentEntry(
        entryId: 'je-split-multi',
        accounts: f.accounts,
        categories: f.categories,
        parties: f.parties,
        entries: entries,
        postings: postings,
        debts: debts,
      )!;
      expect(
          multiVm.transactionType, UnifiedTransactionType.manualSplitExpense);
      expect(multiVm.direction, UnifiedFinancialDirection.outflow);
      expect(multiVm.personalExpenseCents, 7000);
      expect(multiVm.receivableCents, 13000);
      expect(multiVm.principalCents, 20000);
      expect(multiVm.feeCents, 100);
      expect(multiVm.totalOutflowCents, 20100);
      expect(multiVm.amountCents, 20100);
      expect(multiVm.isUnassignedReceivable, isTrue);
      expect(multiVm.counterpartyName, 'Sara Tadesse, Unassigned');
      expect(multiVm.linkedDebtIds.length, 2);
      expect(multiVm.splitGroup?.kind, UnifiedSplitGroupKind.manualSplit);
      expect(multiVm.splitGroup?.totalPortions, 3);
      expect(multiVm.splitGroup?.portions[2].isUnassignedReceivable, isTrue);
      expect(multiVm.canOpenInPeopleBalances, isTrue);
    });

    test(
        '7. regression: 200 ETB SMS + 1 ETB fee split into 80 ETB friend + personal + transfer without double counting',
        () {
      final f = createBaseFixture();

      // Case A: 200 ETB principal + 1 ETB fee => 120 personal (+ 1 fee = 121) + 80 friend = 201 outflow
      final p1Built = DoubleEntryEngine.buildDirectExpense(
        entryId: 'je-sms-200a-p1',
        paidAccountId: 'acc-telebirr',
        categoryId: 'cat-food',
        amountCents: 12000,
        feeCents: 100,
        feeCategoryId: 'cat-fees',
        date: '2026-11-12',
        description: 'My Coffee',
      );
      final p1Entry = (p1Built['entry'] as JournalEntryModel)
          .copyWith(legacySourceTxId: 'tx-je-sms-200a-p1');
      final p2Built = DoubleEntryEngine.buildDirectReceivableWithFee(
        entryId: 'je-sms-200a-p2',
        debtId: 'debt-je-sms-200a-p2',
        partyId: 'party-sara',
        receivableAccountId: SystemControlAccounts.receivable,
        sourceAssetAccountId: 'acc-telebirr',
        amountCents: 8000,
        feeCents: 0,
        occurrenceDate: '2026-11-12',
        description: 'Friend Coffee',
        sourceType: 'sms_split',
        sourceRef: 'sms-draft-200-a',
        currencyCode: 'ETB',
      );
      final draftA = makeSmsDraft(
        id: 'sms-draft-200-a',
        principalCents: 20000,
        serviceFeeCents: 100,
        totalAmountCents: 20100,
        approvedEntryId: p1Entry.id,
        approvedEntryIds: [p1Entry.id, p2Built.entry.id],
        reviewedSplitAllocations: const [
          SmsSplitAllocationModel(
            id: 'sp-1',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 12100,
            categoryId: 'cat-food',
            description: 'My Coffee',
            feeAssigned: true,
          ),
          SmsSplitAllocationModel(
            id: 'sp-2',
            type: SmsSplitAllocationType.receivable,
            amountCents: 8000,
            partyId: 'party-sara',
            description: 'Friend Coffee',
          ),
        ],
      );

      final vmsA = UnifiedTransactionPresenter.presentAll(
        accounts: f.accounts,
        categories: f.categories,
        parties: f.parties,
        entries: [p1Entry, p2Built.entry],
        postings: [
          ...(p1Built['postings'] as List<PostingModel>),
          ...p2Built.postings,
        ],
        debts: [p2Built.debt],
        smsDrafts: [draftA],
      );
      final byIdA = {for (final v in vmsA) v.entryId: v};

      final expVm = byIdA['je-sms-200a-p1']!;
      final recVm = byIdA['je-sms-200a-p2']!;

      expect(expVm.transactionType, UnifiedTransactionType.smsSplitExpense);
      expect(expVm.direction, UnifiedFinancialDirection.outflow);
      expect(expVm.principalCents, 12000);
      expect(expVm.feeCents, 100);
      expect(expVm.totalOutflowCents, 12100);
      expect(expVm.amountCents, 12100);
      expect(expVm.isSmsDerived, isTrue);
      expect(expVm.isSplitPortion, isTrue);
      expect(expVm.splitGroup?.kind, UnifiedSplitGroupKind.smsSplit);
      expect(expVm.splitGroup?.portionIndex, 0);
      expect(expVm.splitGroup?.totalPortions, 2);
      expect(expVm.splitGroup?.totalPrincipalCents, 20000);
      expect(expVm.splitGroup?.totalFeeCents, 100);
      expect(expVm.splitGroup?.totalOutflowCents, 20100);

      expect(recVm.transactionType, UnifiedTransactionType.smsSplitReceivable);
      expect(recVm.direction, UnifiedFinancialDirection.outflow);
      expect(recVm.principalCents, 8000);
      expect(recVm.feeCents, 0);
      expect(recVm.amountCents, 8000);
      expect(recVm.debtPrincipalCents, 8000);
      expect(recVm.debtOutstandingCents, 8000);
      expect(recVm.partyId, 'party-sara');
      expect(recVm.counterpartyName, 'Sara Tadesse');
      expect(recVm.canOpenInPeopleBalances, isTrue);
      expect(recVm.splitGroup?.portionIndex, 1);

      // Case B: Heterogeneous portions (personal + receivable with 1 ETB fee + transfer) summing to 200 ETB
      final b1 = DoubleEntryEngine.buildDirectExpense(
        entryId: 'je-sms-200b-p1',
        paidAccountId: 'acc-telebirr',
        categoryId: 'cat-food',
        amountCents: 7000,
        date: '2026-11-12',
        description: 'My Snack',
      );
      final b2 = DoubleEntryEngine.buildDirectReceivableWithFee(
        entryId: 'je-sms-200b-p2',
        debtId: 'debt-je-sms-200b-p2',
        partyId: 'party-sara',
        receivableAccountId: SystemControlAccounts.receivable,
        sourceAssetAccountId: 'acc-telebirr',
        amountCents: 8000,
        feeCents: 100,
        feeExpenseAccountId: SystemControlAccounts.expense,
        feeCategoryId: 'cat-fees',
        occurrenceDate: '2026-11-12',
        description: 'Paid for Sara + fee',
        sourceType: 'sms_split',
        sourceRef: 'sms-draft-200-b',
        currencyCode: 'ETB',
      );
      final b3 = DoubleEntryEngine.buildTransfer(
        entryId: 'je-sms-200b-p3',
        fromAssetAccountId: 'acc-telebirr',
        toAssetAccountId: 'acc-cash',
        amountCents: 4900,
        date: '2026-11-12',
        description: 'Cash withdrawal portion',
      );
      final draftB = makeSmsDraft(
        id: 'sms-draft-200-b',
        principalCents: 19900,
        serviceFeeCents: 100,
        totalAmountCents: 20000,
        approvedEntryId: 'je-sms-200b-p1',
        approvedEntryIds: const [
          'je-sms-200b-p1',
          'je-sms-200b-p2',
          'je-sms-200b-p3'
        ],
      );

      final vmsB = UnifiedTransactionPresenter.presentAll(
        accounts: f.accounts,
        categories: f.categories,
        parties: f.parties,
        entries: [
          b1['entry'] as JournalEntryModel,
          b2.entry,
          b3['entry'] as JournalEntryModel,
        ],
        postings: [
          ...(b1['postings'] as List<PostingModel>),
          ...b2.postings,
          ...(b3['postings'] as List<PostingModel>),
        ],
        debts: [b2.debt],
        smsDrafts: [draftB],
      );
      final byIdB = {for (final v in vmsB) v.entryId: v};

      expect(byIdB['je-sms-200b-p1']!.transactionType,
          UnifiedTransactionType.smsSplitExpense);
      expect(byIdB['je-sms-200b-p2']!.transactionType,
          UnifiedTransactionType.smsSplitReceivable);
      expect(byIdB['je-sms-200b-p3']!.transactionType,
          UnifiedTransactionType.smsSplitTransfer);

      final b2Vm = byIdB['je-sms-200b-p2']!;
      expect(b2Vm.principalCents, 8000);
      expect(b2Vm.feeCents, 100);
      expect(b2Vm.totalOutflowCents, 8100);
      expect(b2Vm.amountCents, 8000);
      expect(b2Vm.debtPrincipalCents, 8000);

      final b3Vm = byIdB['je-sms-200b-p3']!;
      expect(b3Vm.direction, UnifiedFinancialDirection.internalTransfer);
      expect(b3Vm.principalCents, 4900);
      expect(b3Vm.destinationAccountId, 'acc-cash');
      expect(b3Vm.splitGroup?.totalPortions, 3);
      expect(b3Vm.splitGroup?.totalOutflowCents, 20000);
      expect(b3Vm.splitGroup?.totalFeeCents, 100);
      expect(b3Vm.splitGroup?.totalPrincipalCents, 19900);
    });

    test(
        '8. classifies commitment payment/receipt and preserves correction lineage across SMS split siblings',
        () {
      final f = createBaseFixture();

      final cmOut = CommitmentModel(
        id: 'cm-rent',
        title: 'Apartment Rent',
        amountCents: 120000,
        dueDate: CalendarDate(year: 2026, month: 11, day: 15),
        direction: CommitmentDirection.outflow,
        linkedAccountId: 'acc-cbe',
        categoryId: 'cat-rent',
      );
      final cmIn = CommitmentModel(
        id: 'cm-bonus',
        title: 'Freelance Milestone',
        amountCents: 90000,
        dueDate: CalendarDate(year: 2026, month: 11, day: 18),
        direction: CommitmentDirection.inflow,
        linkedAccountId: 'acc-cbe',
        categoryId: 'cat-salary',
      );
      final cmOutBuilt = DoubleEntryEngine.buildCommitmentPayment(
        entryId: 'je-cm-out',
        paidAccountId: 'acc-cbe',
        categoryId: 'cat-rent',
        amountCents: 120000,
        date: '2026-11-14',
        commitmentTitle: cmOut.title,
      );
      final cmInBuilt = DoubleEntryEngine.buildCommitmentReceipt(
        entryId: 'je-cm-in',
        destAccountId: 'acc-cbe',
        categoryId: 'cat-salary',
        amountCents: 90000,
        date: '2026-11-16',
        commitmentTitle: cmIn.title,
      );
      final cmSettlements = [
        CommitmentSettlementModel(
          id: 'cms-out',
          commitmentId: cmOut.id,
          entryId: 'je-cm-out',
          amountCents: 120000,
          settledDate: CalendarDate(year: 2026, month: 11, day: 14),
        ),
        CommitmentSettlementModel(
          id: 'cms-in',
          commitmentId: cmIn.id,
          entryId: 'je-cm-in',
          amountCents: 90000,
          settledDate: CalendarDate(year: 2026, month: 11, day: 16),
        ),
      ];

      final origP1Built = DoubleEntryEngine.buildDirectExpense(
        entryId: 'je-sms-c-p1',
        paidAccountId: 'acc-telebirr',
        categoryId: 'cat-food',
        amountCents: 6000,
        date: '2026-11-12',
        description: 'Snacks',
      );
      final origP1Entry = (origP1Built['entry'] as JournalEntryModel).copyWith(
        isVoided: true,
        voidReason: 'Replaced by je-sms-c-p1-v2',
      );
      final v2P1Built = DoubleEntryEngine.buildDirectExpense(
        entryId: 'je-sms-c-p1-v2',
        paidAccountId: 'acc-telebirr',
        categoryId: 'cat-transport',
        amountCents: 6000,
        date: '2026-11-12',
        description: 'Updated Snacks -> Transport',
        correctedFromEntryId: 'je-sms-c-p1',
      );
      final p2Built = DoubleEntryEngine.buildDirectReceivableWithFee(
        entryId: 'je-sms-c-p2',
        debtId: 'debt-sms-c-p2',
        partyId: 'party-sara',
        receivableAccountId: SystemControlAccounts.receivable,
        sourceAssetAccountId: 'acc-telebirr',
        amountCents: 4000,
        occurrenceDate: '2026-11-12',
        description: 'Sara snack',
        sourceType: 'sms_split',
        sourceRef: 'sms-corr-1',
        currencyCode: 'ETB',
      );
      final smsDraft = makeSmsDraft(
        id: 'sms-corr-1',
        principalCents: 10000,
        serviceFeeCents: 0,
        totalAmountCents: 10000,
        approvedEntryId: 'je-sms-c-p1',
        approvedEntryIds: const ['je-sms-c-p1', 'je-sms-c-p2'],
      );

      final vms = UnifiedTransactionPresenter.presentAll(
        accounts: f.accounts,
        categories: f.categories,
        parties: f.parties,
        entries: [
          cmOutBuilt['entry'] as JournalEntryModel,
          cmInBuilt['entry'] as JournalEntryModel,
          origP1Entry,
          v2P1Built['entry'] as JournalEntryModel,
          p2Built.entry,
        ],
        postings: [
          ...(cmOutBuilt['postings'] as List<PostingModel>),
          ...(cmInBuilt['postings'] as List<PostingModel>),
          ...(origP1Built['postings'] as List<PostingModel>),
          ...(v2P1Built['postings'] as List<PostingModel>),
          ...p2Built.postings,
        ],
        debts: [p2Built.debt],
        commitments: [cmOut, cmIn],
        commitmentSettlements: cmSettlements,
        smsDrafts: [smsDraft],
      );
      final byId = {for (final v in vms) v.entryId: v};

      final cmOutVm = byId['je-cm-out']!;
      expect(cmOutVm.transactionType, UnifiedTransactionType.commitmentPayment);
      expect(cmOutVm.direction, UnifiedFinancialDirection.outflow);
      expect(cmOutVm.commitmentId, 'cm-rent');
      expect(cmOutVm.commitmentDirection, CommitmentDirection.outflow);

      final cmInVm = byId['je-cm-in']!;
      expect(cmInVm.transactionType, UnifiedTransactionType.commitmentReceipt);
      expect(cmInVm.direction, UnifiedFinancialDirection.inflow);
      expect(cmInVm.commitmentId, 'cm-bonus');
      expect(cmInVm.commitmentDirection, CommitmentDirection.inflow);

      final origVm = byId['je-sms-c-p1']!;
      expect(origVm.status, UnifiedTransactionStatus.superseded);
      expect(origVm.isSuperseded, isTrue);
      expect(origVm.supersededByEntryId, 'je-sms-c-p1-v2');
      expect(origVm.canEdit, isFalse);
      expect(origVm.canRefund, isFalse);

      final v2Vm = byId['je-sms-c-p1-v2']!;
      expect(v2Vm.status, UnifiedTransactionStatus.active);
      expect(v2Vm.transactionType, UnifiedTransactionType.smsSplitExpense);
      expect(v2Vm.isCorrected, isTrue);
      expect(v2Vm.correctedFromEntryId, 'je-sms-c-p1');
      expect(v2Vm.rootOriginalEntryId, 'je-sms-c-p1');
      expect(v2Vm.correctionLineageIds, ['je-sms-c-p1', 'je-sms-c-p1-v2']);
      expect(v2Vm.isSmsDerived, isTrue);
      expect(v2Vm.categoryId, 'cat-transport');
      expect(v2Vm.splitGroup?.portionIndex, 0);

      final sibVm = byId['je-sms-c-p2']!;
      expect(sibVm.splitGroup?.portions[0].entryId, 'je-sms-c-p1-v2');
      expect(sibVm.splitGroup?.portions[0].status,
          UnifiedTransactionStatus.active);
      expect(sibVm.splitGroup?.portions[0].categoryId, 'cat-transport');
    });

    test(
        '9. handles voided, legacy non-ETB, currency-review, and missing SMS/sibling links safely',
        () {
      final f = createBaseFixture();

      final usdExp = DoubleEntryEngine.buildDirectExpense(
        entryId: 'je-usd-1',
        paidAccountId: 'acc-usd',
        categoryId: 'cat-food',
        amountCents: 2500,
        date: '2026-10-01',
        description: 'Legacy USD Lunch',
      );
      final voidedExp = DoubleEntryEngine.buildDirectExpense(
        entryId: 'je-voided-1',
        paidAccountId: 'acc-cbe',
        categoryId: 'cat-food',
        amountCents: 3000,
        date: '2026-11-10',
        description: 'Voided coffee',
      );
      final voidedEntry = (voidedExp['entry'] as JournalEntryModel).copyWith(
        isVoided: true,
        voidReason: 'Duplicate entry',
      );
      final unsettledThird = DoubleEntryEngine.buildThirdPartyPaidExpense(
        entryId: 'je-review-1',
        debtId: 'debt-review-1',
        partyId: 'party-sara',
        expenseAccountId: SystemControlAccounts.expense,
        payableAccountId: SystemControlAccounts.payable,
        categoryId: 'cat-food',
        amountCents: 4500,
        occurrenceDate: '2026-11-10',
        description: 'Unsettled third-party lunch',
      );
      final presentSms = DoubleEntryEngine.buildDirectExpense(
        entryId: 'je-sms-present',
        paidAccountId: 'acc-telebirr',
        categoryId: 'cat-food',
        amountCents: 10000,
        date: '2026-11-12',
        description: 'Present SMS portion',
      );
      final brokenDraft = makeSmsDraft(
        id: 'sms-broken-sib',
        approvedEntryId: 'je-sms-present',
        approvedEntryIds: const ['je-sms-present', 'je-missing-sib'],
      );
      final standalone = DoubleEntryEngine.buildDirectExpense(
        entryId: 'je-no-sms',
        paidAccountId: 'acc-cash',
        categoryId: 'cat-food',
        amountCents: 1500,
        date: '2026-11-12',
        description: 'Cash snack',
      );

      final vms = UnifiedTransactionPresenter.presentAll(
        accounts: f.accounts,
        categories: f.categories,
        parties: f.parties,
        entries: [
          usdExp['entry'] as JournalEntryModel,
          voidedEntry,
          unsettledThird['entry'] as JournalEntryModel,
          presentSms['entry'] as JournalEntryModel,
          standalone['entry'] as JournalEntryModel,
        ],
        postings: [
          ...(usdExp['postings'] as List<PostingModel>),
          ...(voidedExp['postings'] as List<PostingModel>),
          ...(unsettledThird['postings'] as List<PostingModel>),
          ...(presentSms['postings'] as List<PostingModel>),
          ...(standalone['postings'] as List<PostingModel>),
        ],
        debts: [unsettledThird['debt'] as DebtModel],
        smsDrafts: [brokenDraft],
      );
      final byId = {for (final v in vms) v.entryId: v};

      final usdVm = byId['je-usd-1']!;
      expect(usdVm.status, UnifiedTransactionStatus.legacyNonEtb);
      expect(usdVm.isEtb, isFalse);
      expect(usdVm.currencyCode, 'USD');
      expect(usdVm.isLegacyReadOnly, isTrue);
      expect(usdVm.canEdit, isFalse);
      expect(usdVm.canRefund, isFalse);
      expect(usdVm.canVoid, isFalse);

      final voidVm = byId['je-voided-1']!;
      expect(voidVm.status, UnifiedTransactionStatus.voided);
      expect(voidVm.isVoided, isTrue);
      expect(voidVm.voidReason, 'Duplicate entry');
      expect(voidVm.isEtb, isTrue);
      expect(voidVm.currencyCode, 'ETB');
      expect(voidVm.canEdit, isFalse);
      expect(voidVm.canRefund, isFalse);
      expect(voidVm.canVoid, isFalse);

      final reviewVm = byId['je-review-1']!;
      expect(reviewVm.status, UnifiedTransactionStatus.needsCurrencyReview);
      expect(reviewVm.isLegacyReadOnly, isTrue);
      expect(reviewVm.canVoid, isFalse);

      final brokenVm = byId['je-sms-present']!;
      expect(brokenVm.splitGroup?.hasUnavailableSiblings, isTrue);
      expect(brokenVm.splitGroup?.portions[0].available, isTrue);
      expect(brokenVm.splitGroup?.portions[1].available, isFalse);
      expect(brokenVm.splitGroup?.portions[1].entryId, 'je-missing-sib');

      final standaloneVm = byId['je-no-sms']!;
      expect(standaloneVm.isSmsDerived, isFalse);
      expect(standaloneVm.smsContext, isNull);
      expect(standaloneVm.splitGroup, isNull);
    });

    test(
        '10. synthesizes meaningful titles and exposes rawSmsText, canRestore, debt action flags, and accountingLines',
        () {
      final f = createBaseFixture();

      final genericLend = DoubleEntryEngine.buildLendMoney(
        entryId: 'je-gen-lend',
        debtId: 'debt-gen-lend',
        partyId: 'party-sara',
        receivableAccountId: SystemControlAccounts.receivable,
        sourceAssetAccountId: 'acc-cbe',
        amountCents: 25000,
        date: '2026-11-10',
        description: 'Debt',
      );
      final genericRepayIn = DoubleEntryEngine.buildDebtSettlement(
        settlementEntryId: 'je-gen-settle-in',
        debt: genericLend['debt'] as DebtModel,
        settlementAssetAccountId: 'acc-cbe',
        debtAccountId: SystemControlAccounts.receivable,
        allocatedPrincipalCents: 10000,
        settlementDate: '2026-11-11',
        description: 'Settlement',
      );
      final genericBorrow = DoubleEntryEngine.buildBorrowMoney(
        entryId: 'je-gen-borrow',
        debtId: 'debt-gen-borrow',
        partyId: 'party-dawit',
        destAssetAccountId: 'acc-cash',
        payableAccountId: SystemControlAccounts.payable,
        amountCents: 30000,
        date: '2026-11-10',
        description: 'Debt',
      );
      final genericRepayOut = DoubleEntryEngine.buildDebtSettlement(
        settlementEntryId: 'je-gen-settle-out',
        debt: genericBorrow['debt'] as DebtModel,
        settlementAssetAccountId: 'acc-cbe',
        debtAccountId: SystemControlAccounts.payable,
        allocatedPrincipalCents: 15000,
        settlementDate: '2026-11-12',
        description: 'Settlement',
      );

      final voidedRestorable = DoubleEntryEngine.buildDirectExpense(
        entryId: 'je-voided-restorable',
        paidAccountId: 'acc-cbe',
        categoryId: 'cat-food',
        amountCents: 5000,
        date: '2026-11-12',
        description: 'Tea',
      );
      final voidedEntry = (voidedRestorable['entry'] as JournalEntryModel)
          .copyWith(isVoided: true, voidReason: 'Accidental void');

      final smsDraft = makeSmsDraft(
        id: 'sms-raw-1',
        status: SmsDraftStatus.approved,
        approvedEntryId: 'je-sms-raw-p1',
        approvedEntryIds: const ['je-sms-raw-p1', 'je-sms-raw-p2'],
      );
      final smsExp = DoubleEntryEngine.buildDirectExpense(
        entryId: 'je-sms-raw-p1',
        paidAccountId: 'acc-telebirr',
        categoryId: 'cat-food',
        amountCents: 12000,
        date: '2026-11-12',
        description: 'SMS Split Expense',
      );
      final smsRec = DoubleEntryEngine.buildDirectReceivableWithFee(
        entryId: 'je-sms-raw-p2',
        debtId: 'debt-sms-raw-p2',
        partyId: null,
        receivableAccountId: SystemControlAccounts.receivable,
        sourceAssetAccountId: 'acc-telebirr',
        amountCents: 8000,
        occurrenceDate: '2026-11-12',
        description: 'SMS Split',
        sourceType: 'sms_split',
        sourceRef: 'sms-raw-1',
        currencyCode: 'ETB',
      );

      final vms = UnifiedTransactionPresenter.presentAll(
        accounts: f.accounts,
        categories: f.categories,
        parties: f.parties,
        entries: [
          genericLend['entry'] as JournalEntryModel,
          genericRepayIn['entry'] as JournalEntryModel,
          genericBorrow['entry'] as JournalEntryModel,
          genericRepayOut['entry'] as JournalEntryModel,
          voidedEntry,
          smsExp['entry'] as JournalEntryModel,
          smsRec.entry,
        ],
        postings: [
          ...(genericLend['postings'] as List<PostingModel>),
          ...(genericRepayIn['postings'] as List<PostingModel>),
          ...(genericBorrow['postings'] as List<PostingModel>),
          ...(genericRepayOut['postings'] as List<PostingModel>),
          ...(voidedRestorable['postings'] as List<PostingModel>),
          ...(smsExp['postings'] as List<PostingModel>),
          ...smsRec.postings,
        ],
        debts: [
          genericRepayIn['updatedDebt'] as DebtModel,
          genericRepayOut['updatedDebt'] as DebtModel,
          smsRec.debt,
        ],
        allocations: [
          genericRepayIn['allocation'] as SettlementAllocationModel,
          genericRepayOut['allocation'] as SettlementAllocationModel,
        ],
        smsDrafts: [smsDraft],
      );
      final byId = {for (final v in vms) v.entryId: v};

      expect(byId['je-gen-lend']!.title, 'Lent to Sara Tadesse');
      expect(byId['je-gen-lend']!.canSettle, isTrue);
      expect(byId['je-gen-lend']!.canEditDebtInfo, isTrue);
      expect(byId['je-gen-lend']!.canAssignPerson, isFalse);
      expect(byId['je-gen-settle-in']!.title, 'Repayment from Sara Tadesse');
      expect(byId['je-gen-settle-in']!.isSettlement, isTrue);
      expect(byId['je-gen-borrow']!.title, 'Borrowed from Dawit Bekele');
      expect(byId['je-gen-settle-out']!.title, 'Repayment to Dawit Bekele');

      expect(byId['je-voided-restorable']!.canRestore, isTrue);
      expect(byId['je-voided-restorable']!.accountingLines.length, 2);

      final smsExpVm = byId['je-sms-raw-p1']!;
      expect(smsExpVm.title, 'Personal portion (Food & Dining)');
      expect(smsExpVm.smsContext?.rawSmsText, 'Paid 200 ETB + 1 ETB fee');

      final smsRecVm = byId['je-sms-raw-p2']!;
      expect(smsRecVm.title, 'Shared payment receivable (Unassigned)');
      expect(smsRecVm.canAssignPerson, isTrue);
      expect(smsRecVm.assignableDebtIds, const ['debt-sms-raw-p2']);
    });
  });
}
