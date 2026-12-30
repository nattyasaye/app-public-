import 'package:flutter_test/flutter_test.dart';

import 'package:personal_management_app/application/finance/finance_reports_cache.dart';
import 'package:personal_management_app/application/finance/finance_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/domain/finance/finance_models.dart';
import 'package:personal_management_app/domain/finance/finance_reports_engine.dart';
import 'package:personal_management_app/domain/finance/finance_sms_models.dart';

AccountModel _bankAccount({String id = 'acc-bank', String name = 'CBE'}) =>
    AccountModel(
      id: id,
      name: name,
      type: AccountType.asset,
      subType: AccountSubType.bank,
      currencyCode: 'ETB',
      openingBalanceCents: 0,
      openingBalanceDate: '2026-01-01',
    );

AccountModel _vaultAccount({String id = 'acc-vault', String name = 'Vault'}) =>
    AccountModel(
      id: id,
      name: name,
      type: AccountType.asset,
      subType: AccountSubType.savingsVault,
      currencyCode: 'ETB',
      openingBalanceCents: 0,
      openingBalanceDate: '2026-01-01',
    );

AccountModel _usdAccount(
        {String id = 'acc-usd', String name = 'USD Account'}) =>
    AccountModel(
      id: id,
      name: name,
      type: AccountType.asset,
      subType: AccountSubType.bank,
      currencyCode: 'USD',
      openingBalanceCents: 0,
      openingBalanceDate: '2026-01-01',
    );

List<TransactionCategoryModel> _baseCategories() => <TransactionCategoryModel>[
      TransactionCategoryModel(
        id: 'cat-food',
        name: 'Food',
        type: 'expense',
      ),
      TransactionCategoryModel(
        id: 'cat-groceries',
        name: 'Groceries',
        type: 'expense',
        parentId: 'cat-food',
      ),
      TransactionCategoryModel(
        id: 'cat-transport',
        name: 'Transport',
        type: 'expense',
      ),
      TransactionCategoryModel(
        id: 'cat-salary',
        name: 'Salary',
        type: 'income',
      ),
      TransactionCategoryModel(
        id: 'cat-fees',
        name: 'Fees',
        type: 'expense',
      ),
      TransactionCategoryModel(
        id: 'cat-interest-exp',
        name: 'Interest Paid',
        type: 'expense',
      ),
      TransactionCategoryModel(
        id: 'cat-interest-inc',
        name: 'Interest Earned',
        type: 'income',
      ),
    ];

AvailableToSpendBreakdown _zeroBreakdown(String periodEndIso) =>
    AvailableToSpendBreakdown(
      liquidCashCents: 500000,
      shortTermCreditOwedCents: 0,
      duePayablesCents: 0,
      dueNonDebtCommitmentsCents: 0,
      virtualSavingsReservedCents: 0,
      vaultSavingsCents: 100000,
      receivablesCents: 0,
      availableToSpendCents: 500000,
      periodEndIso: periodEndIso,
    );

({JournalEntryModel entry, List<PostingModel> postings}) _balancedEntry({
  required String id,
  required EntryType type,
  required String description,
  required String occDate,
  String? movDate,
  required String debitAccount,
  required String creditAccount,
  required int cents,
  String? debitCategory,
  String? creditCategory,
  bool isVoided = false,
  String? correctedFromEntryId,
}) {
  final effectiveMov = movDate ?? occDate;
  return (
    entry: JournalEntryModel(
      id: id,
      entryType: type,
      description: description,
      occurrenceDate: occDate,
      isVoided: isVoided,
      correctedFromEntryId: correctedFromEntryId,
    ),
    postings: <PostingModel>[
      PostingModel(
        id: '${id}_d',
        entryId: id,
        accountId: debitAccount,
        amountCents: cents,
        direction: PostingDirection.debit,
        accountMovementDate: effectiveMov,
        categoryId: debitCategory,
      ),
      PostingModel(
        id: '${id}_c',
        entryId: id,
        accountId: creditAccount,
        amountCents: cents,
        direction: PostingDirection.credit,
        accountMovementDate: effectiveMov,
        categoryId: creditCategory,
      ),
    ],
  );
}

void main() {
  group('Stage 2 Reports Engine — A. Ethiopian Calendar, Pagume & Weeks', () {
    test(
        'handles Pagume 6 (leap year 2015 E.C.) vs Pagume 5 (non-leap 2016 E.C.)',
        () {
      // Ethiopian year 2015 is a leap year (2015 % 4 == 3) -> Pagume has 6 days.
      final leapEnd =
          EthiopianDate(year: 2015, month: 13, day: 6).toCalendarDate();
      final leapPeriod = FinanceReportsEngine.resolveReportPeriod(
        tabMode: FinanceReportsTabMode.month,
        ethYear: 2015,
        ethMonth: 13,
        today: leapEnd.addDays(30),
      );
      expect(leapPeriod.isPagume, isTrue);
      expect(leapPeriod.daysInCurrent, 6);
      expect(leapPeriod.daysInPrevious, 30);
      expect(leapPeriod.lengthMismatch, isTrue);
      expect(leapPeriod.isFairTotalComparison, isFalse);

      // Ethiopian year 2016 is non-leap -> Pagume has 5 days.
      final nonLeapEnd =
          EthiopianDate(year: 2016, month: 13, day: 5).toCalendarDate();
      final nonLeapPeriod = FinanceReportsEngine.resolveReportPeriod(
        tabMode: FinanceReportsTabMode.month,
        ethYear: 2016,
        ethMonth: 13,
        today: nonLeapEnd.addDays(30),
      );
      expect(nonLeapPeriod.isPagume, isTrue);
      expect(nonLeapPeriod.daysInCurrent, 5);
      expect(nonLeapPeriod.lengthMismatch, isTrue);
    });

    test('week mode uses ISO Monday–Sunday boundaries', () {
      final wed = CalendarDate(year: 2026, month: 12, day: 30);
      final weekPeriod = FinanceReportsEngine.resolveReportPeriod(
        tabMode: FinanceReportsTabMode.week,
        weekAnchor: wed,
        today: wed,
      );
      expect(weekPeriod.start.weekday, DateTime.monday);
      expect(weekPeriod.end.weekday, DateTime.sunday);
      expect(weekPeriod.daysInCurrent, 7);
      expect(weekPeriod.isPartialPeriod, isTrue);
      expect(weekPeriod.elapsedDays, 3); // Mon, Tue, Wed
    });

    test('Ethiopian Year spans Meskerem 1 through Pagume 5/6', () {
      final today = CalendarDate(year: 2026, month: 12, day: 30);
      final ethToday = today.toEthiopian();
      final etYear = FinanceReportsEngine.resolveReportPeriod(
        tabMode: FinanceReportsTabMode.month,
        extendedMode: FinanceExtendedRangeMode.ethiopianYear,
        ethYear: ethToday.year,
        today: today,
      );
      expect(etYear.start.toEthiopian().month, 1);
      expect(etYear.start.toEthiopian().day, 1);
      expect(etYear.end.toEthiopian().month, 13);
      expect(etYear.isPartialPeriod, isTrue);
      expect(etYear.canStepNext, isFalse);

      final prevEtYear = FinanceReportsEngine.resolveReportPeriod(
        tabMode: FinanceReportsTabMode.month,
        extendedMode: FinanceExtendedRangeMode.ethiopianYear,
        ethYear: ethToday.year - 1,
        today: today,
      );
      expect(prevEtYear.isPartialPeriod, isFalse);
      expect(prevEtYear.canStepNext, isTrue);
    });

    test('Gregorian Year baseline label uses previous year (y - 1)', () {
      final today = CalendarDate(year: 2026, month: 6, day: 15);
      final gYear = FinanceReportsEngine.resolveReportPeriod(
        tabMode: FinanceReportsTabMode.month,
        extendedMode: FinanceExtendedRangeMode.gregorianYear,
        gregYear: 2026,
        today: today,
      );
      expect(gYear.isPartialPeriod, isTrue);
      expect(gYear.baselineLabel, contains('2025'));
      expect(gYear.baselineLabel, isNot('Same days in 2026'));
    });

    test('prevents stepping into future periods', () {
      final today = CalendarDate(year: 2026, month: 12, day: 30);
      final todayView = FinanceReportsEngine.resolveReportPeriod(
        tabMode: FinanceReportsTabMode.today,
        dayAnchor: today,
        today: today,
      );
      expect(todayView.canStepNext, isFalse);

      final yesterdayView = FinanceReportsEngine.resolveReportPeriod(
        tabMode: FinanceReportsTabMode.today,
        dayAnchor: today.subtractDays(1),
        today: today,
      );
      expect(yesterdayView.canStepNext, isTrue);
    });
  });

  group('Stage 2 Reports Engine — B. Accounting, Transfers, Refunds & ETB', () {
    test(
        'separates income, expense, fees, interest, refunds, transfers, loans, voids, and non-ETB',
        () {
      final accounts = <AccountModel>[
        _bankAccount(),
        _bankAccount(id: 'acc-bank2', name: 'Awash'),
        _vaultAccount(),
        _usdAccount(),
      ];
      final entries = <JournalEntryModel>[];
      final postings = <PostingModel>[];
      void add(({JournalEntryModel entry, List<PostingModel> postings}) e) {
        entries.add(e.entry);
        postings.addAll(e.postings);
      }

      // 1. Income: +10,000 ETB
      add(_balancedEntry(
        id: 'e-inc',
        type: EntryType.standard,
        description: 'Salary',
        occDate: '2026-12-01',
        debitAccount: 'acc-bank',
        creditAccount: SystemControlAccounts.income,
        cents: 1000000,
        creditCategory: 'cat-salary',
      ));
      // 2. Expense: -2,000 ETB (occurred Dec 05, moved Dec 06)
      add(_balancedEntry(
        id: 'e-exp',
        type: EntryType.standard,
        description: 'Groceries',
        occDate: '2026-12-05',
        movDate: '2026-12-06',
        debitAccount: SystemControlAccounts.expense,
        creditAccount: 'acc-bank',
        cents: 200000,
        debitCategory: 'cat-groceries',
      ));
      // 3. Refund: +500 ETB against expense control account
      add(_balancedEntry(
        id: 'e-ref',
        type: EntryType.standard,
        description: 'Grocery refund',
        occDate: '2026-12-07',
        debitAccount: 'acc-bank',
        creditAccount: SystemControlAccounts.expense,
        cents: 50000,
        creditCategory: 'cat-groceries',
      ));
      // 4. Transfer between two liquid accounts: 3,000 ETB (one-way, zero P&L)
      add(_balancedEntry(
        id: 'e-trf',
        type: EntryType.transfer,
        description: 'Move to Awash',
        occDate: '2026-12-08',
        debitAccount: 'acc-bank2',
        creditAccount: 'acc-bank',
        cents: 300000,
      ));
      // 5. Vault transfer: 1,500 ETB
      add(_balancedEntry(
        id: 'e-vault',
        type: EntryType.transfer,
        description: 'To Emergency Vault',
        occDate: '2026-12-09',
        debitAccount: 'acc-vault',
        creditAccount: 'acc-bank',
        cents: 150000,
      ));
      // 6. Bank fee: 150 ETB
      add(_balancedEntry(
        id: 'e-fee',
        type: EntryType.standard,
        description: 'Transfer fee',
        occDate: '2026-12-10',
        debitAccount: SystemControlAccounts.expense,
        creditAccount: 'acc-bank',
        cents: 15000,
        debitCategory: SystemControlAccounts.feeCategoryId,
      ));
      // 7. Interest earned: 100 ETB
      add(_balancedEntry(
        id: 'e-int-inc',
        type: EntryType.standard,
        description: 'Bank interest',
        occDate: '2026-12-11',
        debitAccount: 'acc-bank',
        creditAccount: SystemControlAccounts.income,
        cents: 10000,
        creditCategory: SystemControlAccounts.interestIncomeCategoryId,
      ));
      // 8. Lending out: 800 ETB (receivable, not expense)
      add(_balancedEntry(
        id: 'e-lend',
        type: EntryType.debtIssuance,
        description: 'Lent to friend',
        occDate: '2026-12-12',
        debitAccount: SystemControlAccounts.receivable,
        creditAccount: 'acc-bank',
        cents: 80000,
      ));
      // 9. Borrowing: 1,200 ETB (payable, not income)
      add(_balancedEntry(
        id: 'e-borrow',
        type: EntryType.debtIssuance,
        description: 'Borrowed cash',
        occDate: '2026-12-13',
        debitAccount: 'acc-bank',
        creditAccount: SystemControlAccounts.payable,
        cents: 120000,
      ));
      // 10. Voided expense: ignored completely
      add(_balancedEntry(
        id: 'e-void',
        type: EntryType.standard,
        description: 'Voided duplicate',
        occDate: '2026-12-14',
        debitAccount: SystemControlAccounts.expense,
        creditAccount: 'acc-bank',
        cents: 999900,
        debitCategory: 'cat-food',
        isVoided: true,
      ));
      // 11. Opening balance adjustment: ignored from income/expense
      add(_balancedEntry(
        id: 'e-open',
        type: EntryType.adjustment,
        description: 'Opening balance',
        occDate: '2026-12-01',
        debitAccount: 'acc-bank',
        creditAccount: SystemControlAccounts.equity,
        cents: 5000000,
      ));
      // 12. Non-ETB (USD) entry: isolated from ETB totals
      add(_balancedEntry(
        id: 'e-usd',
        type: EntryType.standard,
        description: 'USD SaaS',
        occDate: '2026-12-15',
        debitAccount: SystemControlAccounts.expense,
        creditAccount: 'acc-usd',
        cents: 4500,
        debitCategory: 'cat-transport',
      ));

      final cls = DoubleEntryEngine.classifyAllEntries(
        accounts: accounts,
        entries: entries,
        postings: postings,
      );

      final occ = FinanceReportsEngine.calculateOccurrenceSummary(
        accounts: accounts,
        entries: entries,
        postings: postings,
        classifications: cls,
        startDateIso: '2026-12-01',
        endDateIso: '2026-12-31',
      );
      // Income = 10,000 + 100 interest = 10,100 ETB (1,010,000 cents).
      expect(occ.incomeCents, 1010000);
      // Expense = 2,000 - 500 refund + 150 fee = 1,650 ETB (165,000 cents).
      expect(occ.expenseCents, 165000);
      expect(occ.refundCents, 50000);
      expect(occ.feeCents, 15000);
      expect(occ.feeCount, 1);
      expect(occ.interestIncomeCents, 10000);
      expect(occ.hasMovementOccurrenceDateDiff, isTrue);

      final cash = FinanceReportsEngine.calculateCashMovementSummary(
        accounts: accounts,
        entries: entries,
        postings: postings,
        classifications: cls,
        startDateIso: '2026-12-01',
        endDateIso: '2026-12-31',
      );
      // One-way liquid transfer is 3,000 ETB (not 6,000).
      expect(cash.internalTransferCents, 300000);
      expect(cash.vaultTransferToVaultCents, 150000);
      expect(cash.moneyLentCents, 80000);
      expect(cash.moneyBorrowedCents, 120000);
      expect(cash.hasDateMismatch, isTrue);
    });
  });

  group('Stage 2 Reports Engine — C. Fair Comparisons & Budgets', () {
    test('zero baseline produces null percentageChange (no Infinity or NaN)',
        () {
      final metric = FinanceReportsEngine.buildFairMetric(
        currentCents: 150000,
        previousCents: 0,
        currentDays: 30,
        previousDays: 30,
        isFairTotalComparison: true,
        higherIsBetter: false,
      );
      expect(metric.isZeroBaseline, isTrue);
      expect(metric.percentageChange, isNull);
      expect(metric.percentageDisplay, isNull);
    });

    test(
        'over-budget rows report uncapped rawPercentUsed while clamping barFraction to 1.0',
        () {
      final accounts = <AccountModel>[_bankAccount()];
      final categories = _baseCategories();
      final e = _balancedEntry(
        id: 'e-over',
        type: EntryType.standard,
        description: 'Big dinner',
        occDate: '2026-12-10',
        debitAccount: SystemControlAccounts.expense,
        creditAccount: 'acc-bank',
        cents: 132000,
        debitCategory: 'cat-food',
      );
      final budgets = <BudgetModel>[
        BudgetModel(
          id: 'b-food',
          categoryId: 'cat-food',
          monthIso: '2026-12',
          limitCents: 100000,
        ),
      ];
      final period = FinanceReportsEngine.resolveReportPeriod(
        tabMode: FinanceReportsTabMode.month,
        ethYear: 2019,
        ethMonth: 4, // Tahsas 2019 overlaps Dec 2026 / Jan 2027
        today: CalendarDate(year: 2026, month: 12, day: 30),
      );
      final groups = FinanceReportsEngine.buildOverlappingBudgetGroups(
        period: period,
        budgets: budgets,
        categories: categories,
        entries: <JournalEntryModel>[e.entry],
        postings: e.postings,
        accounts: accounts,
      );
      expect(groups, isNotEmpty);
      final item = groups.first.items.single;
      expect(item.rawPercentUsed, 132);
      expect(item.barFraction, 1.0);
      expect(item.isOverBudget, isTrue);
    });
  });

  group('Stage 2 Reports Engine — D. Insights & Cold Start', () {
    test('returns empty insights when history is completely empty', () {
      final today = CalendarDate(year: 2026, month: 12, day: 30);
      final period = FinanceReportsEngine.resolveReportPeriod(
        tabMode: FinanceReportsTabMode.month,
        today: today,
      );
      final accounts = <AccountModel>[_bankAccount()];
      final cls = DoubleEntryEngine.classifyAllEntries(
        accounts: accounts,
        entries: const <JournalEntryModel>[],
        postings: const <PostingModel>[],
      );
      final comparison = FinanceReportsEngine.buildFairComparison(
        period: period,
        accounts: accounts,
        entries: const <JournalEntryModel>[],
        postings: const <PostingModel>[],
        classifications: cls,
      );
      final categories = FinanceReportsEngine.buildCategoryReportBundle(
        period: period,
        entries: const <JournalEntryModel>[],
        postings: const <PostingModel>[],
        accounts: accounts,
        categories: _baseCategories(),
      );
      final outlook = FinanceReportsEngine.buildPlanningOutlook(
        accounts: accounts,
        entries: const <JournalEntryModel>[],
        postings: const <PostingModel>[],
        debts: const <DebtModel>[],
        allocations: const <SettlementAllocationModel>[],
        commitments: const <CommitmentModel>[],
        commitmentSettlements: const <CommitmentSettlementModel>[],
        recurringRules: const <RecurringRuleModel>[],
        parties: const <PartyModel>[],
        classifications: cls,
        breakdown: _zeroBreakdown(today.addDays(7).toIsoString()),
        today: today,
        horizonEnd: today.addDays(7),
      );
      final insights = FinanceReportsEngine.buildInsights(
        period: period,
        comparison: comparison,
        categories: categories,
        outlook: outlook,
        pendingSmsDraftCount: 0,
        accounts: accounts,
        entries: const <JournalEntryModel>[],
        postings: const <PostingModel>[],
        classifications: cls,
      );
      expect(insights, isEmpty);
    });

    test('caps insights at max 2 and prioritizes pending SMS drafts', () {
      final today = CalendarDate(year: 2026, month: 12, day: 30);
      final period = FinanceReportsEngine.resolveReportPeriod(
        tabMode: FinanceReportsTabMode.month,
        today: today,
      );
      final accounts = <AccountModel>[_bankAccount()];
      final e1 = _balancedEntry(
        id: 'e-fee-1',
        type: EntryType.standard,
        description: 'Fee 1',
        occDate: today.toIsoString(),
        debitAccount: SystemControlAccounts.expense,
        creditAccount: 'acc-bank',
        cents: 60000,
        debitCategory: SystemControlAccounts.feeCategoryId,
      );
      final e2 = _balancedEntry(
        id: 'e-fee-2',
        type: EntryType.standard,
        description: 'Fee 2',
        occDate: today.toIsoString(),
        debitAccount: SystemControlAccounts.expense,
        creditAccount: 'acc-bank',
        cents: 60000,
        debitCategory: SystemControlAccounts.feeCategoryId,
      );
      final entries = <JournalEntryModel>[e1.entry, e2.entry];
      final postings = <PostingModel>[...e1.postings, ...e2.postings];
      final cls = DoubleEntryEngine.classifyAllEntries(
        accounts: accounts,
        entries: entries,
        postings: postings,
      );
      final comparison = FinanceReportsEngine.buildFairComparison(
        period: period,
        accounts: accounts,
        entries: entries,
        postings: postings,
        classifications: cls,
      );
      final categories = FinanceReportsEngine.buildCategoryReportBundle(
        period: period,
        entries: entries,
        postings: postings,
        accounts: accounts,
        categories: _baseCategories(),
      );
      final outlook = FinanceReportsEngine.buildPlanningOutlook(
        accounts: accounts,
        entries: entries,
        postings: postings,
        debts: const <DebtModel>[],
        allocations: const <SettlementAllocationModel>[],
        commitments: <CommitmentModel>[
          CommitmentModel(
            id: 'c-rent',
            title: 'House Rent',
            amountCents: 400000,
            dueDate: today.addDays(2),
          ),
        ],
        commitmentSettlements: const <CommitmentSettlementModel>[],
        recurringRules: const <RecurringRuleModel>[],
        parties: const <PartyModel>[],
        classifications: cls,
        breakdown: _zeroBreakdown(today.addDays(7).toIsoString()),
        today: today,
        horizonEnd: today.addDays(7),
      );
      final insights = FinanceReportsEngine.buildInsights(
        period: period,
        comparison: comparison,
        categories: categories,
        outlook: outlook,
        pendingSmsDraftCount: 3,
        accounts: accounts,
        entries: entries,
        postings: postings,
        classifications: cls,
      );
      expect(insights.length, lessThanOrEqualTo(2));
      expect(insights.first.kind, FinanceInsightKind.pendingSmsDrafts);
      expect(insights.first.action, FinanceInsightAction.smsDrafts);
    });
  });

  group('Stage 2 Reports Engine — E. Planning Outlook & Gregorian Disclosure',
      () {
    test(
        'separates overdue, due today, scheduled, and discloses Gregorian recurring rules',
        () {
      final today = CalendarDate(year: 2026, month: 12, day: 30);
      final accounts = <AccountModel>[_bankAccount()];
      final cls = DoubleEntryEngine.classifyAllEntries(
        accounts: accounts,
        entries: const <JournalEntryModel>[],
        postings: const <PostingModel>[],
      );
      final outlook = FinanceReportsEngine.buildPlanningOutlook(
        accounts: accounts,
        entries: const <JournalEntryModel>[],
        postings: const <PostingModel>[],
        debts: const <DebtModel>[],
        allocations: const <SettlementAllocationModel>[],
        commitments: <CommitmentModel>[
          CommitmentModel(
            id: 'c-overdue',
            title: 'Internet',
            amountCents: 100000,
            dueDate: today.subtractDays(2),
            linkedAccountId: 'acc-bank',
          ),
          CommitmentModel(
            id: 'c-today',
            title: 'Power',
            amountCents: 50000,
            dueDate: today,
            linkedAccountId: 'acc-bank',
          ),
          CommitmentModel(
            id: 'c-soon',
            title: 'Water',
            amountCents: 30000,
            dueDate: today.addDays(4),
            linkedAccountId: 'acc-bank',
          ),
        ],
        commitmentSettlements: const <CommitmentSettlementModel>[],
        recurringRules: <RecurringRuleModel>[
          RecurringRuleModel(
            id: 'r-salary',
            title: 'Monthly Salary',
            ruleType: RecurringRuleType.income,
            amountCents: 2000000,
            frequency: RecurrenceFrequency.monthly,
            startDate: CalendarDate(year: 2026, month: 1, day: 1),
            nextOccurrenceDate: today.addDays(3),
            accountId: 'acc-bank',
          ),
        ],
        parties: const <PartyModel>[],
        classifications: cls,
        breakdown: _zeroBreakdown(today.addDays(7).toIsoString()),
        today: today,
        horizonEnd: today.addDays(7),
      );
      expect(outlook.overdueItems.length, 1);
      expect(outlook.dueTodayItems.length, 1);
      expect(outlook.hasGregorianRecurringRules, isTrue);
      expect(outlook.expectedInflows, isNotEmpty);
    });
  });

  group('Stage 2 Reports Engine — F. Cache Memoization & Invalidation', () {
    test(
        'reuses classifications on repeated reads and invalidates when entries change',
        () {
      final cache = FinanceReportsCache();
      final today = CalendarDate(year: 2026, month: 12, day: 30);
      final accounts = <AccountModel>[_bankAccount()];
      final baseState = FinanceModuleState(
        accounts: accounts,
        categories: _baseCategories(),
      );

      cache.periodSnapshot(
        baseState,
        tabMode: FinanceReportsTabMode.month,
        today: today,
      );
      expect(cache.classifyComputeCount, 1);
      expect(cache.periodComputeCount, 1);

      // Repeated read for same period hits cache.
      cache.periodSnapshot(
        baseState,
        tabMode: FinanceReportsTabMode.month,
        today: today,
      );
      expect(cache.classifyComputeCount, 1);
      expect(cache.periodComputeCount, 1);

      // Switching to Week reuses ledger classifications.
      cache.periodSnapshot(
        baseState,
        tabMode: FinanceReportsTabMode.week,
        today: today,
      );
      expect(cache.classifyComputeCount, 1);
      expect(cache.periodComputeCount, 2);

      // Mutating entries invalidates classification cache cleanly.
      final e = _balancedEntry(
        id: 'e-new',
        type: EntryType.standard,
        description: 'Coffee',
        occDate: today.toIsoString(),
        debitAccount: SystemControlAccounts.expense,
        creditAccount: 'acc-bank',
        cents: 8000,
        debitCategory: 'cat-food',
      );
      final updatedState = baseState.copyWith(
        journalEntries: <JournalEntryModel>[e.entry],
        postings: e.postings,
      );
      cache.periodSnapshot(
        updatedState,
        tabMode: FinanceReportsTabMode.month,
        today: today,
      );
      expect(cache.classifyComputeCount, 2);
      expect(cache.periodComputeCount, 3);
    });

    test(
        'P3-2: standalone pendingSmsDraftCount invalidates on smsDrafts-only change without reclassifying',
        () {
      final cache = FinanceReportsCache();
      final accounts = <AccountModel>[_bankAccount()];
      final baseState = FinanceModuleState(
        accounts: accounts,
        categories: _baseCategories(),
      );

      expect(cache.pendingSmsDraftCount(baseState), 0);
      expect(cache.classifyComputeCount, 0);

      final pendingDraft = FinanceSmsDraftModel(
        id: 'sms-pending-1',
        provider: SmsProvider.cbe,
        fingerprint: 'fp-1',
        suggestedType: SmsSuggestedTransactionType.expense,
        direction: SmsDirection.outgoing,
        principalCents: 25000,
        receivedAtUtc: DateTime.utc(2026, 12, 20, 10),
        confidence: SmsParseConfidence.high,
        status: SmsDraftStatus.needsReview,
        rawSmsText: 'Debited ETB 250.00',
      );
      final withDraft = baseState.copyWith(
        smsDrafts: <FinanceSmsDraftModel>[pendingDraft],
      );

      expect(cache.pendingSmsDraftCount(withDraft), 1);
      expect(cache.classifyComputeCount, 0);

      final dismissed = withDraft.copyWith(
        smsDrafts: <FinanceSmsDraftModel>[
          pendingDraft.copyWith(status: SmsDraftStatus.dismissed),
        ],
      );
      expect(cache.pendingSmsDraftCount(dismissed), 0);
      expect(cache.classifyComputeCount, 0);
    });
  });

  group('Stage 4 Targeted Corrections — P2-1, P2-2, P3-1', () {
    test(
        'P2-1: partial-period category bundle aligns with effectiveComparisonEndIso and excludes future entries',
        () {
      final accounts = <AccountModel>[_bankAccount()];
      final categories = _baseCategories();
      // Tahsas 2019: starts 2026-12-10, ends 2027-01-08 (30 days).
      final partialToday = CalendarDate.fromEthiopian(2019, 4, 10);
      final inWindow = _balancedEntry(
        id: 'e-in',
        type: EntryType.standard,
        description: 'In-window groceries',
        occDate: CalendarDate.fromEthiopian(2019, 4, 5).toIsoString(),
        debitAccount: SystemControlAccounts.expense,
        creditAccount: 'acc-bank',
        cents: 120000,
        debitCategory: 'cat-food',
      );
      final futureInMonth = _balancedEntry(
        id: 'e-future',
        type: EntryType.standard,
        description: 'Future dated rent',
        occDate: CalendarDate.fromEthiopian(2019, 4, 25).toIsoString(),
        debitAccount: SystemControlAccounts.expense,
        creditAccount: 'acc-bank',
        cents: 500000,
        debitCategory: 'cat-transport',
      );
      final prevMonthEntry = _balancedEntry(
        id: 'e-prev',
        type: EntryType.standard,
        description: 'Prev month groceries',
        occDate: CalendarDate.fromEthiopian(2019, 3, 5).toIsoString(),
        debitAccount: SystemControlAccounts.expense,
        creditAccount: 'acc-bank',
        cents: 100000,
        debitCategory: 'cat-food',
      );
      final entries = <JournalEntryModel>[
        inWindow.entry,
        futureInMonth.entry,
        prevMonthEntry.entry,
      ];
      final postings = <PostingModel>[
        ...inWindow.postings,
        ...futureInMonth.postings,
        ...prevMonthEntry.postings,
      ];
      final cls = DoubleEntryEngine.classifyAllEntries(
        accounts: accounts,
        entries: entries,
        postings: postings,
      );

      final partialPeriod = FinanceReportsEngine.resolveReportPeriod(
        tabMode: FinanceReportsTabMode.month,
        ethYear: 2019,
        ethMonth: 4,
        today: partialToday,
      );
      final partialComparison = FinanceReportsEngine.buildFairComparison(
        period: partialPeriod,
        accounts: accounts,
        entries: entries,
        postings: postings,
        classifications: cls,
      );
      final partialCategories = FinanceReportsEngine.buildCategoryReportBundle(
        period: partialPeriod,
        entries: entries,
        postings: postings,
        accounts: accounts,
        categories: categories,
      );

      expect(
        partialCategories.report.endDate,
        partialPeriod.effectiveComparisonEndIso,
      );
      expect(
        partialCategories.report.totalExpenseCents,
        partialComparison.current.expenseCents,
      );
      expect(partialCategories.report.totalExpenseCents, 120000);
      expect(partialCategories.comparisonRows.length, 1);
      expect(
          partialCategories.comparisonRows.single.row.categoryId, 'cat-food');
      expect(
        partialCategories.comparisonRows.single.previousRollupCents,
        100000,
      );
      expect(
        partialCategories.comparisonRows.single.delta?.percentageDisplay,
        '+20%',
      );

      // Completed period includes all entries in the month.
      final fullPeriod = FinanceReportsEngine.resolveReportPeriod(
        tabMode: FinanceReportsTabMode.month,
        ethYear: 2019,
        ethMonth: 4,
        today: CalendarDate.fromEthiopian(2019, 5, 10),
      );
      final fullCategories = FinanceReportsEngine.buildCategoryReportBundle(
        period: fullPeriod,
        entries: entries,
        postings: postings,
        accounts: accounts,
        categories: categories,
      );
      expect(fullCategories.report.totalExpenseCents, 620000);
      expect(fullCategories.comparisonRows.length, 2);
    });

    test('P2-2: cash movement reconciles exactly across all refund scenarios',
        () {
      final accounts = <AccountModel>[
        _bankAccount(),
        _bankAccount(id: 'acc-cash', name: 'Cash'),
        _vaultAccount(),
      ];

      FinanceCashMovementSummary runCase(
        List<({JournalEntryModel entry, List<PostingModel> postings})> items,
      ) {
        final entries = items.map((i) => i.entry).toList();
        final postings = items.expand((i) => i.postings).toList();
        final cls = DoubleEntryEngine.classifyAllEntries(
          accounts: accounts,
          entries: entries,
          postings: postings,
        );
        final summary = FinanceReportsEngine.calculateCashMovementSummary(
          accounts: accounts,
          entries: entries,
          postings: postings,
          classifications: cls,
          startDateIso: '2026-12-01',
          endDateIso: '2026-12-31',
        );
        expect(
          summary.reconciledNetLiquidChangeCents,
          summary.netLiquidChangeCents,
        );
        return summary;
      }

      // 1. Refund smaller than expenses (expense 1,000, refund 300 => -700).
      final smaller = runCase([
        _balancedEntry(
          id: 'c1-exp',
          type: EntryType.standard,
          description: 'Groceries',
          occDate: '2026-12-05',
          debitAccount: SystemControlAccounts.expense,
          creditAccount: 'acc-bank',
          cents: 100000,
          debitCategory: 'cat-food',
        ),
        _balancedEntry(
          id: 'c1-ref',
          type: EntryType.standard,
          description: 'Partial refund',
          occDate: '2026-12-06',
          debitAccount: 'acc-bank',
          creditAccount: SystemControlAccounts.expense,
          cents: 30000,
          creditCategory: 'cat-food',
        ),
      ]);
      expect(smaller.ordinaryInflowCents, 0);
      expect(smaller.ordinaryOutflowCents, 100000);
      expect(smaller.refundsReceivedCents, 30000);
      expect(smaller.netLiquidChangeCents, -70000);

      // 2. Refund equal to expenses (expense 500, refund 500 => 0).
      final equal = runCase([
        _balancedEntry(
          id: 'c2-exp',
          type: EntryType.standard,
          description: 'Order',
          occDate: '2026-12-05',
          debitAccount: SystemControlAccounts.expense,
          creditAccount: 'acc-bank',
          cents: 50000,
          debitCategory: 'cat-food',
        ),
        _balancedEntry(
          id: 'c2-ref',
          type: EntryType.standard,
          description: 'Full refund',
          occDate: '2026-12-07',
          debitAccount: 'acc-bank',
          creditAccount: SystemControlAccounts.expense,
          cents: 50000,
          creditCategory: 'cat-food',
        ),
      ]);
      expect(equal.ordinaryInflowCents, 0);
      expect(equal.ordinaryOutflowCents, 50000);
      expect(equal.refundsReceivedCents, 50000);
      expect(equal.netLiquidChangeCents, 0);

      // 3. Refund greater than expenses (expense 300, refund 1,000 => +700).
      final greater = runCase([
        _balancedEntry(
          id: 'c3-exp',
          type: EntryType.standard,
          description: 'Small spend',
          occDate: '2026-12-05',
          debitAccount: SystemControlAccounts.expense,
          creditAccount: 'acc-bank',
          cents: 30000,
          debitCategory: 'cat-food',
        ),
        _balancedEntry(
          id: 'c3-ref',
          type: EntryType.standard,
          description: 'Prior-month return',
          occDate: '2026-12-08',
          debitAccount: 'acc-bank',
          creditAccount: SystemControlAccounts.expense,
          cents: 100000,
          creditCategory: 'cat-food',
        ),
      ]);
      expect(greater.ordinaryInflowCents, 0);
      expect(greater.ordinaryOutflowCents, 30000);
      expect(greater.refundsReceivedCents, 100000);
      expect(greater.netLiquidChangeCents, 70000);

      // 4. Refund-only period (refund 800 => +800).
      final refundOnly = runCase([
        _balancedEntry(
          id: 'c4-ref',
          type: EntryType.standard,
          description: 'Returned ticket',
          occDate: '2026-12-10',
          debitAccount: 'acc-bank',
          creditAccount: SystemControlAccounts.expense,
          cents: 80000,
          creditCategory: 'cat-transport',
        ),
      ]);
      expect(refundOnly.ordinaryInflowCents, 0);
      expect(refundOnly.ordinaryOutflowCents, 0);
      expect(refundOnly.refundsReceivedCents, 80000);
      expect(refundOnly.netLiquidChangeCents, 80000);

      // 5. Mixed income, expense, transfer, vault, and refund period.
      final mixed = runCase([
        _balancedEntry(
          id: 'c5-inc',
          type: EntryType.standard,
          description: 'Salary',
          occDate: '2026-12-02',
          debitAccount: 'acc-bank',
          creditAccount: SystemControlAccounts.income,
          cents: 1000000,
          creditCategory: 'cat-salary',
        ),
        _balancedEntry(
          id: 'c5-exp',
          type: EntryType.standard,
          description: 'Groceries',
          occDate: '2026-12-05',
          debitAccount: SystemControlAccounts.expense,
          creditAccount: 'acc-bank',
          cents: 200000,
          debitCategory: 'cat-food',
        ),
        _balancedEntry(
          id: 'c5-xfer',
          type: EntryType.transfer,
          description: 'ATM',
          occDate: '2026-12-06',
          debitAccount: 'acc-cash',
          creditAccount: 'acc-bank',
          cents: 300000,
        ),
        _balancedEntry(
          id: 'c5-vault',
          type: EntryType.transfer,
          description: 'To savings vault',
          occDate: '2026-12-07',
          debitAccount: 'acc-vault',
          creditAccount: 'acc-bank',
          cents: 150000,
        ),
        _balancedEntry(
          id: 'c5-ref',
          type: EntryType.standard,
          description: 'Store refund',
          occDate: '2026-12-09',
          debitAccount: 'acc-bank',
          creditAccount: SystemControlAccounts.expense,
          cents: 60000,
          creditCategory: 'cat-food',
        ),
      ]);
      expect(mixed.ordinaryInflowCents, 1000000);
      expect(mixed.ordinaryOutflowCents, 200000);
      expect(mixed.refundsReceivedCents, 60000);
      expect(mixed.internalTransferCents, 300000);
      expect(mixed.vaultTransferToVaultCents, 150000);
      expect(mixed.netLiquidChangeCents, 710000);
    });

    test(
        'P3-1: spendingPace insight copy describes same elapsed days and uses effectiveComparisonEndIso',
        () {
      final accounts = <AccountModel>[_bankAccount()];
      final today = CalendarDate.fromEthiopian(2019, 4, 10);
      final period = FinanceReportsEngine.resolveReportPeriod(
        tabMode: FinanceReportsTabMode.month,
        ethYear: 2019,
        ethMonth: 4,
        today: today,
      );
      // Current partial month (days 1..10): 2,000 ETB.
      final cur = _balancedEntry(
        id: 'p-cur',
        type: EntryType.standard,
        description: 'Current spend',
        occDate: CalendarDate.fromEthiopian(2019, 4, 5).toIsoString(),
        debitAccount: SystemControlAccounts.expense,
        creditAccount: 'acc-bank',
        cents: 200000,
        debitCategory: 'cat-food',
      );
      // Prior 2 non-Pagume months (Hidar 2019 & Tikimt 2019), days 1..10: 1,000 ETB each.
      final prev1 = _balancedEntry(
        id: 'p-prev1',
        type: EntryType.standard,
        description: 'Hidar spend',
        occDate: CalendarDate.fromEthiopian(2019, 3, 4).toIsoString(),
        debitAccount: SystemControlAccounts.expense,
        creditAccount: 'acc-bank',
        cents: 100000,
        debitCategory: 'cat-food',
      );
      final prev2 = _balancedEntry(
        id: 'p-prev2',
        type: EntryType.standard,
        description: 'Tikimt spend',
        occDate: CalendarDate.fromEthiopian(2019, 2, 6).toIsoString(),
        debitAccount: SystemControlAccounts.expense,
        creditAccount: 'acc-bank',
        cents: 100000,
        debitCategory: 'cat-food',
      );
      final entries = <JournalEntryModel>[cur.entry, prev1.entry, prev2.entry];
      final postings = <PostingModel>[
        ...cur.postings,
        ...prev1.postings,
        ...prev2.postings,
      ];
      final cls = DoubleEntryEngine.classifyAllEntries(
        accounts: accounts,
        entries: entries,
        postings: postings,
      );
      final comparison = FinanceReportsEngine.buildFairComparison(
        period: period,
        accounts: accounts,
        entries: entries,
        postings: postings,
        classifications: cls,
      );
      final categories = FinanceReportsEngine.buildCategoryReportBundle(
        period: period,
        entries: entries,
        postings: postings,
        accounts: accounts,
        categories: _baseCategories(),
      );
      final outlook = FinanceReportsEngine.buildPlanningOutlook(
        accounts: accounts,
        entries: entries,
        postings: postings,
        debts: const <DebtModel>[],
        allocations: const <SettlementAllocationModel>[],
        commitments: const <CommitmentModel>[],
        commitmentSettlements: const <CommitmentSettlementModel>[],
        recurringRules: const <RecurringRuleModel>[],
        parties: const <PartyModel>[],
        classifications: cls,
        breakdown: _zeroBreakdown(today.addDays(7).toIsoString()),
        today: today,
        horizonEnd: today.addDays(7),
      );
      final insights = FinanceReportsEngine.buildInsights(
        period: period,
        comparison: comparison,
        categories: categories,
        outlook: outlook,
        pendingSmsDraftCount: 0,
        accounts: accounts,
        entries: entries,
        postings: postings,
        classifications: cls,
        maxInsights: 2,
      );

      final pace = insights.firstWhere(
        (i) => i.kind == FinanceInsightKind.spendingPace,
      );
      expect(pace.body, contains('same days across the last 2 months'));
      expect(pace.body, isNot(contains('full months')));
      expect(pace.drilldownStartIso, period.startIso);
      expect(pace.drilldownEndIso, period.effectiveComparisonEndIso);
    });
  });
}
