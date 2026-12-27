import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/application/finance/finance_overview_snapshot.dart';
import 'package:personal_management_app/application/finance/finance_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_formatters.dart';
import 'package:personal_management_app/ui/screens/finance/finance_overview_tab.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_overview_insight_sheets.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

Future<void> _settle(WidgetTester tester) {
  return tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

Widget _wrapHost(
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    darkTheme: DaywellTheme.dark,
    themeMode: themeMode,
    builder: (BuildContext context, Widget? widget) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(textScaler: TextScaler.linear(textScale)),
        child: widget!,
      );
    },
    home: FinanceThemeScope(
      child: Scaffold(body: SafeArea(child: child)),
    ),
  );
}

String _monthIso(CalendarDate d) => '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}';

Future<AppSetting?> _readSetting(AppDatabase db, String key) async {
  final rows = await db.select(db.appSettings).get();
  for (final row in rows) {
    if (row.key == key) return row;
  }
  return null;
}

class _TrackingFinanceRepository extends DriftFinanceRepository {
  _TrackingFinanceRepository(super.db);

  int _inFlightPeriodWrites = 0;
  Object? lastPeriodWriteError;
  StackTrace? lastPeriodWriteStackTrace;

  bool get hasInFlightPeriodWrites => _inFlightPeriodWrites > 0;

  @override
  Future<void> setOverviewPeriodMode(ReportPeriodMode mode) async {
    _inFlightPeriodWrites += 1;
    lastPeriodWriteError = null;
    lastPeriodWriteStackTrace = null;
    try {
      await super.setOverviewPeriodMode(mode);
    } catch (error, stackTrace) {
      lastPeriodWriteError = error;
      lastPeriodWriteStackTrace = stackTrace;
      rethrow;
    } finally {
      _inFlightPeriodWrites -= 1;
    }
  }
}

Future<AppSetting?> _waitForSettingValue(
  WidgetTester tester,
  AppDatabase db,
  _TrackingFinanceRepository repo,
  String key, {
  required String expectedValue,
  Duration timeout = const Duration(seconds: 5),
}) async {
  final stopwatch = Stopwatch()..start();
  // Drain any in-flight period-mode write before querying SQLite in runAsync
  // so FakeAsync and real-async never contend on the same Drift executor.
  while (repo.hasInFlightPeriodWrites && stopwatch.elapsed < timeout) {
    await tester.pump(const Duration(milliseconds: 10));
    if (!repo.hasInFlightPeriodWrites) break;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  if (repo.hasInFlightPeriodWrites) {
    fail(
      'Timed out waiting for in-flight setOverviewPeriodMode write '
      'for "$expectedValue".',
    );
  }
  if (repo.lastPeriodWriteError != null) {
    fail(
      'setOverviewPeriodMode threw while persisting "$expectedValue": '
      '${repo.lastPeriodWriteError}\n${repo.lastPeriodWriteStackTrace}',
    );
  }
  AppSetting? last;
  while (stopwatch.elapsed < timeout) {
    last = await tester.runAsync<AppSetting?>(
      () => _readSetting(db, key).timeout(const Duration(seconds: 5)),
    );
    if (last?.value == expectedValue) {
      return last;
    }
    await tester.pump(const Duration(milliseconds: 10));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  return last;
}

Future<
    ({
      AppDatabase db,
      _TrackingFinanceRepository repo,
      FinanceController controller,
      CalendarDate today,
      String expenseCategoryId,
      String incomeCategoryId,
    })> _createFixture(
  WidgetTester tester, {
  int checkingCents = 5000000,
  int vaultCents = 1000000,
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  final repo = _TrackingFinanceRepository(db);
  final controller = FinanceController(repository: repo);

  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    controller.dispose();
    var closed = false;
    final closeFuture = db.close().whenComplete(() {
      closed = true;
    });
    final closeWatch = Stopwatch()..start();
    while (!closed && closeWatch.elapsed < const Duration(seconds: 10)) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    if (closed) {
      await closeFuture;
    } else {
      await tester.runAsync(
        () => closeFuture.timeout(const Duration(seconds: 5)),
      );
    }
  });

  final today = CalendarDate.today();
  var expenseCategoryId = '';
  var incomeCategoryId = '';

  await tester.runAsync(() async {
    await db.ensureInitialized();
    final openingDate = today.subtractDays(120).toIsoString();
    await controller.completeSetup(<AccountModel>[
      AccountModel(
        id: 'acc-cbe',
        name: 'CBE Checking 5678',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        openingBalanceCents: checkingCents,
        openingBalanceDate: openingDate,
      ),
      AccountModel(
        id: 'acc-vault',
        name: 'Emergency Vault',
        type: AccountType.asset,
        subType: AccountSubType.savingsVault,
        openingBalanceCents: vaultCents,
        openingBalanceDate: openingDate,
      ),
    ]);
    incomeCategoryId =
        controller.state.categories.firstWhere((c) => c.type == 'income').id;
    expenseCategoryId = controller.state.categories
        .firstWhere((c) => c.type == 'expense' && c.parentId == null)
        .id;
  });

  return (
    db: db,
    repo: repo,
    controller: controller,
    today: today,
    expenseCategoryId: expenseCategoryId,
    incomeCategoryId: incomeCategoryId,
  );
}

void main() {
  configureSqliteForHostTests();

  group('Stage 2C — Budget Summary Domain & Cache Rules', () {
    test(
      'computes remaining/overspend strictly on thisMonth and guards '
      'zero-limit and parent-child double counting',
      () {
        final today = CalendarDate(year: 2026, month: 12, day: 15);
        final foodParent = TransactionCategoryModel(
          id: 'cat-food-parent',
          name: 'Food',
          type: 'expense',
        );
        final groceriesChild = TransactionCategoryModel(
          id: 'cat-groceries-child',
          name: 'Groceries',
          type: 'expense',
          parentId: 'cat-food-parent',
        );
        final zeroCat = TransactionCategoryModel(
          id: 'cat-zero',
          name: 'Misc',
          type: 'expense',
        );
        final bank = AccountModel(
          id: 'acc-bank',
          name: 'Bank',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'ETB',
          openingBalanceCents: 1000000,
          openingBalanceDate: '2026-11-01',
        );
        final expenseCtrl = AccountModel(
          id: SystemControlAccounts.expense,
          name: 'Expense Control',
          type: AccountType.expense,
          subType: AccountSubType.nominalExpense,
          isSystem: true,
        );
        final entry = JournalEntryModel(
          id: 'je-groc',
          entryType: EntryType.standard,
          description: 'Groceries run',
          occurrenceDate: '2026-12-10',
        );
        final zeroEntry = JournalEntryModel(
          id: 'je-zero',
          entryType: EntryType.standard,
          description: 'Misc item',
          occurrenceDate: '2026-12-11',
        );
        final allPostings = <PostingModel>[
          PostingModel(
            id: 'p-1',
            entryId: 'je-groc',
            accountId: SystemControlAccounts.expense,
            amountCents: 150000,
            direction: PostingDirection.debit,
            accountMovementDate: '2026-12-10',
            categoryId: 'cat-groceries-child',
          ),
          PostingModel(
            id: 'p-2',
            entryId: 'je-groc',
            accountId: 'acc-bank',
            amountCents: 150000,
            direction: PostingDirection.credit,
            accountMovementDate: '2026-12-10',
          ),
          PostingModel(
            id: 'p-3',
            entryId: 'je-zero',
            accountId: SystemControlAccounts.expense,
            amountCents: 50000,
            direction: PostingDirection.debit,
            accountMovementDate: '2026-12-11',
            categoryId: 'cat-zero',
          ),
          PostingModel(
            id: 'p-4',
            entryId: 'je-zero',
            accountId: 'acc-bank',
            amountCents: 50000,
            direction: PostingDirection.credit,
            accountMovementDate: '2026-12-11',
          ),
        ];
        final state = FinanceModuleState(
          accounts: <AccountModel>[bank, expenseCtrl],
          categories: <TransactionCategoryModel>[
            foodParent,
            groceriesChild,
            zeroCat,
          ],
          journalEntries: <JournalEntryModel>[entry, zeroEntry],
          postings: allPostings,
          budgets: <BudgetModel>[
            BudgetModel(
              id: 'b-food',
              categoryId: 'cat-food-parent',
              monthIso: '2026-12',
              limitCents: 500000,
            ),
            BudgetModel(
              id: 'b-groc',
              categoryId: 'cat-groceries-child',
              monthIso: '2026-12',
              limitCents: 200000,
            ),
            BudgetModel(
              id: 'b-zero',
              categoryId: 'cat-zero',
              monthIso: '2026-12',
              limitCents: 0,
            ),
          ],
        );

        final cache = FinanceOverviewCache();
        final monthSnap = cache.periodSnapshot(
          state,
          mode: ReportPeriodMode.thisMonth,
          today: today,
        );
        final summary = cache.monthlyBudgetSummary(
          state,
          periodSnapshot: monthSnap,
          today: today,
        );

        // Parent (5000) includes child (1500); child budget excluded from
        // aggregate totals so spend is 1500 / 5000 (30%), NOT 3000 / 7000.
        expect(summary.isApplicablePeriod, isTrue);
        expect(summary.hasPositiveBudget, isTrue);
        expect(summary.totalLimitCents, 500000);
        expect(summary.totalSpentCents, 150000);
        expect(summary.remainingCents, 350000);
        expect(summary.utilizationPercent, 30);
        expect(summary.isOverBudget, isFalse);

        // Child item retains its own budget status.
        final childItem = summary.byCategoryId['cat-groceries-child']!;
        expect(childItem.limitCents, 200000);
        expect(childItem.spentCents, 150000);

        // Zero-limit category never fabricates a percentage.
        final zeroItem = summary.byCategoryId['cat-zero']!;
        expect(zeroItem.hasPositiveLimit, isFalse);
        expect(zeroItem.utilizationPercent, isNull);
        expect(zeroItem.utilizationRatio, isNull);
        expect(summary.zeroLimitCategoryIds, contains('cat-zero'));

        // Cache hit preserves compute count.
        final hitsBefore = cache.budgetSummaryComputeCount;
        cache.monthlyBudgetSummary(
          state,
          periodSnapshot: monthSnap,
          today: today,
        );
        expect(cache.budgetSummaryComputeCount, hitsBefore);

        // Non-thisMonth periods return OverviewBudgetSummary.none.
        for (final mode in const <ReportPeriodMode>[
          ReportPeriodMode.ethiopianMonth,
          ReportPeriodMode.last30Days,
          ReportPeriodMode.thisYear,
        ]) {
          final snap = cache.periodSnapshot(state, mode: mode, today: today);
          final res = cache.monthlyBudgetSummary(
            state,
            periodSnapshot: snap,
            today: today,
          );
          expect(res.isApplicablePeriod, isFalse);
          expect(res.hasPositiveBudget, isFalse);
          expect(res.utilizationPercent, isNull);
        }
      },
    );

    test('computes uncapped over-budget percentage honestly', () {
      final today = CalendarDate(year: 2026, month: 12, day: 15);
      final cat = TransactionCategoryModel(
        id: 'cat-rent',
        name: 'Rent',
        type: 'expense',
      );
      final bank = AccountModel(
        id: 'acc-bank',
        name: 'Bank',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 1000000,
        openingBalanceDate: '2026-11-01',
      );
      final expenseCtrl = AccountModel(
        id: SystemControlAccounts.expense,
        name: 'Expense Control',
        type: AccountType.expense,
        subType: AccountSubType.nominalExpense,
        isSystem: true,
      );
      final entry = JournalEntryModel(
        id: 'je-rent',
        entryType: EntryType.standard,
        description: 'Rent payment',
        occurrenceDate: '2026-12-05',
      );
      final postings = <PostingModel>[
        PostingModel(
          id: 'p-1',
          entryId: 'je-rent',
          accountId: SystemControlAccounts.expense,
          amountCents: 120000,
          direction: PostingDirection.debit,
          accountMovementDate: '2026-12-05',
          categoryId: 'cat-rent',
        ),
        PostingModel(
          id: 'p-2',
          entryId: 'je-rent',
          accountId: 'acc-bank',
          amountCents: 120000,
          direction: PostingDirection.credit,
          accountMovementDate: '2026-12-05',
        ),
      ];
      final state = FinanceModuleState(
        accounts: <AccountModel>[bank, expenseCtrl],
        categories: <TransactionCategoryModel>[cat],
        journalEntries: <JournalEntryModel>[entry],
        postings: postings,
        budgets: <BudgetModel>[
          BudgetModel(
            id: 'b-rent',
            categoryId: 'cat-rent',
            monthIso: '2026-12',
            limitCents: 100000,
          ),
        ],
      );

      final cache = FinanceOverviewCache();
      final snap = cache.periodSnapshot(
        state,
        mode: ReportPeriodMode.thisMonth,
        today: today,
      );
      final summary = cache.monthlyBudgetSummary(
        state,
        periodSnapshot: snap,
        today: today,
      );
      expect(summary.isOverBudget, isTrue);
      expect(summary.utilizationPercent, 120);
      expect(summary.remainingCents, -20000);
    });

    test(
      'enforces ETB isolation, transfer/void exclusion, refund netting, '
      'category ordering, budget-only cache invalidation, and date rollover',
      () {
        final decToday = CalendarDate(year: 2026, month: 12, day: 15);
        final janToday = CalendarDate(year: 2027, month: 1, day: 5);

        final foodCat = TransactionCategoryModel(
          id: 'cat-food-t',
          name: 'Food',
          type: 'expense',
        );
        final rentCat = TransactionCategoryModel(
          id: 'cat-rent-t',
          name: 'Rent',
          type: 'expense',
        );
        final etbBank = AccountModel(
          id: 'acc-etb-bank',
          name: 'ETB Bank',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'ETB',
          openingBalanceCents: 2000000,
          openingBalanceDate: '2026-11-01',
        );
        final etbVault = AccountModel(
          id: 'acc-etb-vault',
          name: 'ETB Vault',
          type: AccountType.asset,
          subType: AccountSubType.savingsVault,
          currencyCode: 'ETB',
          openingBalanceCents: 500000,
          openingBalanceDate: '2026-11-01',
        );
        final usdBank = AccountModel(
          id: 'acc-usd-bank',
          name: 'USD Bank',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'USD',
          openingBalanceCents: 100000,
          openingBalanceDate: '2026-11-01',
        );
        final expenseCtrl = AccountModel(
          id: SystemControlAccounts.expense,
          name: 'Expense Control',
          type: AccountType.expense,
          subType: AccountSubType.nominalExpense,
          isSystem: true,
        );
        final incomeCtrl = AccountModel(
          id: SystemControlAccounts.income,
          name: 'Income Control',
          type: AccountType.income,
          subType: AccountSubType.nominalIncome,
          isSystem: true,
        );

        final entries = <JournalEntryModel>[
          JournalEntryModel(
            id: 'je-rent-etb',
            entryType: EntryType.standard,
            description: 'Rent',
            occurrenceDate: '2026-12-03',
          ),
          JournalEntryModel(
            id: 'je-food-etb',
            entryType: EntryType.standard,
            description: 'Lunch',
            occurrenceDate: '2026-12-04',
          ),
          JournalEntryModel(
            id: 'je-food-refund',
            entryType: EntryType.standard,
            description: 'Lunch refund',
            occurrenceDate: '2026-12-05',
          ),
          JournalEntryModel(
            id: 'je-voided',
            entryType: EntryType.standard,
            description: 'Voided expense',
            occurrenceDate: '2026-12-06',
            isVoided: true,
          ),
          JournalEntryModel(
            id: 'je-transfer',
            entryType: EntryType.transfer,
            description: 'Move to vault',
            occurrenceDate: '2026-12-07',
          ),
          JournalEntryModel(
            id: 'je-usd-exp',
            entryType: EntryType.standard,
            description: 'USD expense',
            occurrenceDate: '2026-12-08',
          ),
          JournalEntryModel(
            id: 'je-salary',
            entryType: EntryType.standard,
            description: 'Salary',
            occurrenceDate: '2026-12-01',
          ),
        ];

        final postings = <PostingModel>[
          // Rent: 3000.00 ETB
          PostingModel(
            id: 'p-rent-dr',
            entryId: 'je-rent-etb',
            accountId: SystemControlAccounts.expense,
            amountCents: 300000,
            direction: PostingDirection.debit,
            accountMovementDate: '2026-12-03',
            categoryId: 'cat-rent-t',
          ),
          PostingModel(
            id: 'p-rent-cr',
            entryId: 'je-rent-etb',
            accountId: 'acc-etb-bank',
            amountCents: 300000,
            direction: PostingDirection.credit,
            accountMovementDate: '2026-12-03',
          ),
          // Food: 1000.00 ETB minus 250.00 ETB refund = 750.00 ETB
          PostingModel(
            id: 'p-food-dr',
            entryId: 'je-food-etb',
            accountId: SystemControlAccounts.expense,
            amountCents: 100000,
            direction: PostingDirection.debit,
            accountMovementDate: '2026-12-04',
            categoryId: 'cat-food-t',
          ),
          PostingModel(
            id: 'p-food-cr',
            entryId: 'je-food-etb',
            accountId: 'acc-etb-bank',
            amountCents: 100000,
            direction: PostingDirection.credit,
            accountMovementDate: '2026-12-04',
          ),
          PostingModel(
            id: 'p-ref-dr',
            entryId: 'je-food-refund',
            accountId: 'acc-etb-bank',
            amountCents: 25000,
            direction: PostingDirection.debit,
            accountMovementDate: '2026-12-05',
          ),
          PostingModel(
            id: 'p-ref-cr',
            entryId: 'je-food-refund',
            accountId: SystemControlAccounts.expense,
            amountCents: 25000,
            direction: PostingDirection.credit,
            accountMovementDate: '2026-12-05',
            categoryId: 'cat-food-t',
          ),
          // Voided: excluded
          PostingModel(
            id: 'p-void-dr',
            entryId: 'je-voided',
            accountId: SystemControlAccounts.expense,
            amountCents: 99900,
            direction: PostingDirection.debit,
            accountMovementDate: '2026-12-06',
            categoryId: 'cat-food-t',
          ),
          PostingModel(
            id: 'p-void-cr',
            entryId: 'je-voided',
            accountId: 'acc-etb-bank',
            amountCents: 99900,
            direction: PostingDirection.credit,
            accountMovementDate: '2026-12-06',
          ),
          // Transfer: excluded
          PostingModel(
            id: 'p-tr-dr',
            entryId: 'je-transfer',
            accountId: 'acc-etb-vault',
            amountCents: 500000,
            direction: PostingDirection.debit,
            accountMovementDate: '2026-12-07',
          ),
          PostingModel(
            id: 'p-tr-cr',
            entryId: 'je-transfer',
            accountId: 'acc-etb-bank',
            amountCents: 500000,
            direction: PostingDirection.credit,
            accountMovementDate: '2026-12-07',
          ),
          // USD expense: excluded by ETB isolation
          PostingModel(
            id: 'p-usd-dr',
            entryId: 'je-usd-exp',
            accountId: SystemControlAccounts.expense,
            amountCents: 50000,
            direction: PostingDirection.debit,
            accountMovementDate: '2026-12-08',
            categoryId: 'cat-food-t',
          ),
          PostingModel(
            id: 'p-usd-cr',
            entryId: 'je-usd-exp',
            accountId: 'acc-usd-bank',
            amountCents: 50000,
            direction: PostingDirection.credit,
            accountMovementDate: '2026-12-08',
          ),
          // Salary: 5000.00 ETB
          PostingModel(
            id: 'p-sal-dr',
            entryId: 'je-salary',
            accountId: 'acc-etb-bank',
            amountCents: 500000,
            direction: PostingDirection.debit,
            accountMovementDate: '2026-12-01',
          ),
          PostingModel(
            id: 'p-sal-cr',
            entryId: 'je-salary',
            accountId: SystemControlAccounts.income,
            amountCents: 500000,
            direction: PostingDirection.credit,
            accountMovementDate: '2026-12-01',
          ),
        ];

        final stateNoBudget = FinanceModuleState(
          accounts: <AccountModel>[
            etbBank,
            etbVault,
            usdBank,
            expenseCtrl,
            incomeCtrl,
          ],
          categories: <TransactionCategoryModel>[foodCat, rentCat],
          journalEntries: entries,
          postings: postings,
        );

        final cache = FinanceOverviewCache();
        final decSnap = cache.periodSnapshot(
          stateNoBudget,
          mode: ReportPeriodMode.thisMonth,
          today: decToday,
        );
        expect(decSnap.period.currentStart, '2026-12-01');
        expect(decSnap.period.currentEnd, '2026-12-31');
        expect(decSnap.comparison.currentOccurrence.incomeCents, 500000);
        expect(decSnap.comparison.currentOccurrence.expenseCents, 375000);
        expect(decSnap.comparison.currentOccurrence.netCashflowCents, 125000);
        expect(decSnap.categorySpend.totalExpenseCents, 375000);
        expect(decSnap.categorySpend.rows.length, 2);
        expect(decSnap.categorySpend.rows[0].categoryId, 'cat-rent-t');
        expect(decSnap.categorySpend.rows[0].rollupCents, 300000);
        expect(decSnap.categorySpend.rows[1].categoryId, 'cat-food-t');
        expect(decSnap.categorySpend.rows[1].rollupCents, 75000);

        // No budget configured for 2026-12.
        final noBudget = cache.monthlyBudgetSummary(
          stateNoBudget,
          periodSnapshot: decSnap,
          today: decToday,
        );
        expect(noBudget.isApplicablePeriod, isTrue);
        expect(noBudget.hasApplicableBudget, isFalse);
        expect(noBudget.hasPositiveBudget, isFalse);
        expect(noBudget.utilizationPercent, isNull);
        expect(noBudget.utilizationRatio, isNull);

        // Replacing only budgets invalidates budgetSummary without touching
        // periodSnapshot, presentation, reconciliation, or 7-day trend caches.
        cache.overviewSnapshot(stateNoBudget, today: decToday);
        final periodCountBefore = cache.periodSnapshotComputeCount;
        final presentCountBefore = cache.presentAllComputeCount;
        final reconCountBefore = cache.reconciliationComputeCount;
        final trendCountBefore = cache.sevenDayTrendComputeCount;
        final budgetCountBefore = cache.budgetSummaryComputeCount;

        final stateWithBudget = stateNoBudget.copyWith(
          budgets: <BudgetModel>[
            BudgetModel(
              id: 'b-dec-rent',
              categoryId: 'cat-rent-t',
              monthIso: '2026-12',
              limitCents: 400000,
            ),
          ],
        );
        final decSnapAfter = cache.periodSnapshot(
          stateWithBudget,
          mode: ReportPeriodMode.thisMonth,
          today: decToday,
        );
        final withBudget = cache.monthlyBudgetSummary(
          stateWithBudget,
          periodSnapshot: decSnapAfter,
          today: decToday,
        );
        expect(cache.budgetSummaryComputeCount, budgetCountBefore + 1);
        expect(cache.periodSnapshotComputeCount, periodCountBefore);
        expect(cache.presentAllComputeCount, presentCountBefore);
        expect(cache.reconciliationComputeCount, reconCountBefore);
        expect(cache.sevenDayTrendComputeCount, trendCountBefore);
        expect(withBudget.hasPositiveBudget, isTrue);
        expect(withBudget.utilizationPercent, 75);

        // Date rollover to January invalidates periodSnapshot and budgetSummary
        // so December's budget never leaks into January.
        final janSnap = cache.periodSnapshot(
          stateWithBudget,
          mode: ReportPeriodMode.thisMonth,
          today: janToday,
        );
        final janBudget = cache.monthlyBudgetSummary(
          stateWithBudget,
          periodSnapshot: janSnap,
          today: janToday,
        );
        expect(janSnap.period.currentStart, '2027-01-01');
        expect(janSnap.period.currentEnd, '2027-01-31');
        expect(janSnap.categorySpend.totalExpenseCents, 0);
        expect(janSnap.categorySpend.rows, isEmpty);
        expect(janBudget.monthIso, '2027-01');
        expect(janBudget.hasApplicableBudget, isFalse);
        expect(janBudget.hasPositiveBudget, isFalse);
        expect(janBudget.utilizationPercent, isNull);
      },
    );
  });

  group('Stage 2C — Overview Widget Behavior & Regressions', () {
    testWidgets(
      'period switcher persists mode, avoids redundant writes, and keeps '
      'Stage 2A/2B sections independent',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.recordDirectIncome(
            accountId: 'acc-cbe',
            categoryId: fixture.incomeCategoryId,
            amountCents: 800000,
            date: fixture.today,
            description: 'Salary',
          );
          await fixture.controller.recordDirectExpense(
            accountId: 'acc-cbe',
            categoryId: fixture.expenseCategoryId,
            amountCents: 150000,
            date: fixture.today,
            description: 'Groceries',
          );
          await fixture.controller.upsertBudget(
            BudgetModel(
              id: 'b-month',
              categoryId: fixture.expenseCategoryId,
              monthIso: _monthIso(fixture.today),
              limitCents: 300000,
            ),
          );
        });

        await tester.pumpWidget(
          _wrapHost(FinanceOverviewTab(controller: fixture.controller)),
        );
        await _settle(tester);

        // Capture Hero & Net Worth baseline text on thisMonth.
        final heroBefore = fixture
            .controller.state.availableToSpendBreakdown.availableToSpendCents;
        final heroFormatted = FinanceUiFormatters.formatEtbCents(heroBefore);
        expect(find.textContaining(heroFormatted), findsWidgets);

        final switcher = find.byKey(FinanceOverviewTab.periodSwitcherKey);
        await tester.ensureVisible(switcher);
        await _settle(tester);
        expect(find.text('This Month'), findsOneWidget);
        expect(
          find.byKey(FinanceOverviewTab.spendingBudgetBarKey),
          findsOneWidget,
        );
        expect(find.text('50%'), findsOneWidget);

        // Switch to 30 Days: updates heading, hides monthly budget bar.
        await tester.tap(
          find.descendant(of: switcher, matching: find.text('30 Days')),
        );
        await _settle(tester);
        expect(
          fixture.controller.state.overviewPeriodMode,
          ReportPeriodMode.last30Days,
        );
        expect(find.text('Last 30 Days'), findsOneWidget);
        expect(
          find.textContaining(
            RegExp(r'\(\d{4}-\d{2}-\d{2} - \d{4}-\d{2}-\d{2}\)'),
          ),
          findsNothing,
        );
        expect(
          find.byKey(FinanceOverviewTab.spendingBudgetBarKey),
          findsNothing,
        );
        expect(
          find.byKey(FinanceOverviewTab.monthlyBudgetPeriodNoteKey),
          findsOneWidget,
        );
        expect(
          find.text('Monthly budgets are shown under This Month.'),
          findsOneWidget,
        );

        // Verify persistence and skipped redundant write.
        final stored = await _waitForSettingValue(
          tester,
          fixture.db,
          fixture.repo,
          DriftFinanceRepository.overviewPeriodModeKey,
          expectedValue: ReportPeriodMode.last30Days.name,
        );
        expect(stored, isNotNull);
        expect(stored!.value, ReportPeriodMode.last30Days.name);
        await tester.runAsync<void>(
          () => fixture.controller
              .setOverviewPeriodMode(ReportPeriodMode.last30Days)
              .timeout(const Duration(seconds: 5)),
        );
        final storedAgain = await tester.runAsync<AppSetting?>(
          () => _readSetting(
            fixture.db,
            DriftFinanceRepository.overviewPeriodModeKey,
          ).timeout(const Duration(seconds: 5)),
        );
        expect(storedAgain, isNotNull);
        expect(storedAgain!.updatedAt, stored.updatedAt);

        // Stage 2A Hero stays completely unchanged.
        expect(
          fixture
              .controller.state.availableToSpendBreakdown.availableToSpendCents,
          heroBefore,
        );

        // Switch to Year and ET Month.
        await tester.tap(
          find.descendant(of: switcher, matching: find.text('Year')),
        );
        await _settle(tester);
        expect(find.text('This Year'), findsOneWidget);
        final yearStored = await _waitForSettingValue(
          tester,
          fixture.db,
          fixture.repo,
          DriftFinanceRepository.overviewPeriodModeKey,
          expectedValue: ReportPeriodMode.thisYear.name,
        );
        expect(yearStored?.value, ReportPeriodMode.thisYear.name);

        await tester.tap(
          find.descendant(of: switcher, matching: find.text('ET Month')),
        );
        await _settle(tester);
        expect(find.text('Ethiopian Month'), findsOneWidget);
        final ethStored = await _waitForSettingValue(
          tester,
          fixture.db,
          fixture.repo,
          DriftFinanceRepository.overviewPeriodModeKey,
          expectedValue: ReportPeriodMode.ethiopianMonth.name,
        );
        expect(ethStored?.value, ReportPeriodMode.ethiopianMonth.name);
      },
    );

    testWidgets(
      'Income tile & card center open Cash Flow; Expenses & category rows '
      'open Spending Breakdown pre-filtered; Reports triggers callback',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        var openedReports = 0;

        await tester.runAsync(() async {
          await fixture.controller.recordDirectIncome(
            accountId: 'acc-cbe',
            categoryId: fixture.incomeCategoryId,
            amountCents: 200000,
            date: fixture.today,
            description: 'Freelance',
          );
          final exp = await fixture.controller.recordDirectExpense(
            accountId: 'acc-cbe',
            categoryId: fixture.expenseCategoryId,
            amountCents: 350000,
            date: fixture.today,
            description: 'Big purchase',
          );
          expect(exp, isNotNull);
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceOverviewTab(
              controller: fixture.controller,
              onOpenReports: () => openedReports += 1,
            ),
          ),
        );
        await _settle(tester);

        // Negative net renders honestly (-1,500.00 ETB, no plus sign).
        await tester.ensureVisible(
          find.byKey(FinanceOverviewTab.cashFlowCardKey),
        );
        await _settle(tester);
        expect(find.text('-1,500.00 ETB'), findsOneWidget);

        // Card center tap preserves FinanceCashFlowSheet compatibility.
        await tester.tap(find.byKey(FinanceOverviewTab.cashFlowCardKey));
        await _settle(tester);
        expect(find.byKey(FinanceCashFlowSheet.sheetKey), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(FinanceCashFlowSheet.sheetKey),
            matching: find.byType(FinanceOverviewTrendChart),
          ),
          findsOneWidget,
        );
        Navigator.of(tester.element(find.byKey(FinanceCashFlowSheet.sheetKey)))
            .pop();
        await _settle(tester);

        // Tapping Income tile opens Cash Flow sheet.
        await tester.tap(find.byKey(FinanceOverviewTab.cashFlowIncomeRowKey));
        await _settle(tester);
        expect(find.byKey(FinanceCashFlowSheet.sheetKey), findsOneWidget);
        Navigator.of(tester.element(find.byKey(FinanceCashFlowSheet.sheetKey)))
            .pop();
        await _settle(tester);

        // Tapping Expenses tile opens Spending Breakdown sheet.
        await tester.tap(find.byKey(FinanceOverviewTab.cashFlowExpensesRowKey));
        await _settle(tester);
        expect(
          find.byKey(FinanceSpendingBreakdownSheet.sheetKey),
          findsOneWidget,
        );
        Navigator.of(
          tester.element(find.byKey(FinanceSpendingBreakdownSheet.sheetKey)),
        ).pop();
        await _settle(tester);

        // Tapping category row opens Spending Breakdown pre-filtered.
        final catRow = find.byKey(
          FinanceOverviewTab.spendingCategoryRowKey(fixture.expenseCategoryId),
        );
        await tester.ensureVisible(catRow);
        await _settle(tester);
        await tester.tap(catRow);
        await _settle(tester);
        expect(
          find.byKey(FinanceSpendingBreakdownSheet.sheetKey),
          findsOneWidget,
        );
        expect(find.text('Tap to clear'), findsOneWidget);
        Navigator.of(
          tester.element(find.byKey(FinanceSpendingBreakdownSheet.sheetKey)),
        ).pop();
        await _settle(tester);

        // Duplicate inline Reports CTA is removed; Full Report is sole inline
        // Reports action while Explore remains present. Scrolling down to
        // catRow can push Full Report past ListView's cacheExtent, so scroll
        // back up before asserting and tapping it.
        final overviewScrollable = find.descendant(
          of: find.byType(FinanceOverviewTab),
          matching: find.byWidgetPredicate(
            (Widget widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        );
        final fullReportFinder = find.text('Full Report');
        await tester.scrollUntilVisible(
          fullReportFinder,
          -200,
          scrollable: overviewScrollable,
        );
        await _settle(tester);
        await tester.ensureVisible(fullReportFinder);
        await _settle(tester);
        expect(find.text('Reports'), findsNothing);
        expect(fullReportFinder, findsOneWidget);
        expect(find.text('Explore'), findsWidgets);
        await tester.tap(fullReportFinder);
        await _settle(tester);
        expect(openedReports, 1);
      },
    );

    test(
      'Stage 3.2 formatReportPeriodLabel handles same-month, cross-month, '
      'cross-year Last 30 Days, and preserves other modes',
      () {
        final sameMonth = DoubleEntryEngine.resolveReportPeriodWithComparison(
          mode: ReportPeriodMode.last30Days,
          todayIso: '2026-03-31',
        );
        expect(
          FinanceUiFormatters.formatReportPeriodLabel(sameMonth),
          'Last 30 Days · Mar 2 – 31',
        );
        expect(
          FinanceUiFormatters.formatReportPeriodLabel(
            sameMonth,
            includeModePrefix: false,
          ),
          'Mar 2 – 31',
        );

        final crossMonth = DoubleEntryEngine.resolveReportPeriodWithComparison(
          mode: ReportPeriodMode.last30Days,
          todayIso: '2026-12-27',
        );
        expect(
          FinanceUiFormatters.formatReportPeriodLabel(crossMonth),
          'Last 30 Days · Nov 28 – Dec 27',
        );
        expect(
          FinanceUiFormatters.formatReportPeriodLabel(
            crossMonth,
            includeModePrefix: false,
          ),
          'Nov 28 – Dec 27',
        );

        final crossYear = DoubleEntryEngine.resolveReportPeriodWithComparison(
          mode: ReportPeriodMode.last30Days,
          todayIso: '2027-01-10',
        );
        expect(
          FinanceUiFormatters.formatReportPeriodLabel(crossYear),
          'Last 30 Days · Dec 12, 2026 – Jan 10, 2027',
        );

        final thisMonth = DoubleEntryEngine.resolveReportPeriodWithComparison(
          mode: ReportPeriodMode.thisMonth,
          todayIso: '2026-12-27',
        );
        expect(
          FinanceUiFormatters.formatReportPeriodLabel(thisMonth),
          thisMonth.label,
        );

        final ethMonth = DoubleEntryEngine.resolveReportPeriodWithComparison(
          mode: ReportPeriodMode.ethiopianMonth,
          todayIso: '2026-12-27',
        );
        expect(
          FinanceUiFormatters.formatReportPeriodLabel(ethMonth),
          ethMonth.label,
        );

        final thisYear = DoubleEntryEngine.resolveReportPeriodWithComparison(
          mode: ReportPeriodMode.thisYear,
          todayIso: '2026-12-27',
        );
        expect(
          FinanceUiFormatters.formatReportPeriodLabel(thisYear),
          thisYear.label,
        );
      },
    );

    testWidgets(
      'Stage 3.2 hides budget note when no monthly budgets exist and places '
      'Activity by Date after Recent Activity',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.setOverviewPeriodMode(
            ReportPeriodMode.last30Days,
          );
          await fixture.controller.recordDirectExpense(
            accountId: 'acc-cbe',
            categoryId: fixture.expenseCategoryId,
            amountCents: 150000,
            date: fixture.today,
            description: 'Coffee',
          );
        });

        await tester.pumpWidget(
          _wrapHost(FinanceOverviewTab(controller: fixture.controller)),
        );
        await _settle(tester);

        expect(
          find.byKey(FinanceOverviewTab.monthlyBudgetPeriodNoteKey),
          findsNothing,
        );
        expect(find.text('Net Movement'), findsNothing);

        final overviewScrollable = find.descendant(
          of: find.byType(FinanceOverviewTab),
          matching: find.byWidgetPredicate(
            (Widget widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        );
        final scrollableState =
            tester.state<ScrollableState>(overviewScrollable);
        final recentFinder =
            find.byKey(FinanceOverviewTab.recentActivitySectionKey);
        await tester.scrollUntilVisible(
          recentFinder,
          200,
          scrollable: overviewScrollable,
        );
        await _settle(tester);
        final recentDocY = tester.getTopLeft(recentFinder).dy +
            scrollableState.position.pixels;

        final calFinder =
            find.byKey(FinanceOverviewTab.calendarExplorerButtonKey);
        await tester.scrollUntilVisible(
          calFinder,
          200,
          scrollable: overviewScrollable,
        );
        await _settle(tester);
        final calDocY =
            tester.getTopLeft(calFinder).dy + scrollableState.position.pixels;
        expect(calDocY, greaterThan(recentDocY));
      },
    );

    testWidgets(
      'excludes transfers, voided entries, and pending SMS drafts; applies '
      'refunds honestly and renders cleanly at 320dp and 2.0x text scale',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          final exp = await fixture.controller.recordDirectExpense(
            accountId: 'acc-cbe',
            categoryId: fixture.expenseCategoryId,
            amountCents: 100000,
            date: fixture.today,
            description: 'Shoes',
          );
          await fixture.controller.recordExpenseRefund(
            originalEntryId: exp!.id,
            refundAccountId: 'acc-cbe',
            refundCents: 40000,
            date: fixture.today,
            note: 'Partial refund',
          );
          final voidTarget = await fixture.controller.recordDirectExpense(
            accountId: 'acc-cbe',
            categoryId: fixture.expenseCategoryId,
            amountCents: 50000,
            date: fixture.today,
            description: 'Mistake',
          );
          await fixture.controller.voidJournalEntry(
            voidTarget!.id,
            'Entered twice',
          );
          await fixture.controller.recordTransfer(
            fromAssetAccountId: 'acc-cbe',
            toAssetAccountId: 'acc-vault',
            amountCents: 200000,
            date: fixture.today.toIsoString(),
            description: 'Vault transfer',
          );
          await fixture.repo.importSmsDrafts(
            rawMessages: const <String>[
              'Dear Customer, your Account 1000****5678 has been debited with '
                  'ETB 999.00. Ref FT261215PENDING.',
            ],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: DateTime.utc(2026, 12, 15, 9, 0),
          );
          await fixture.controller.loadAll();
        });

        // Net expenses: 1000 - 400 = 600.00 ETB (no void, transfer, or SMS).
        final snap = fixture.controller.overviewCache.periodSnapshot(
          fixture.controller.state,
          mode: ReportPeriodMode.thisMonth,
          today: fixture.today,
        );
        expect(snap.comparison.currentOccurrence.expenseCents, 60000);
        expect(snap.comparison.currentOccurrence.incomeCents, 0);
        expect(snap.comparison.currentOccurrence.netCashflowCents, -60000);

        // Verify narrow 320dp + 2.0x text scale in both Light and Dark themes.
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final mode in const <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            KeyedSubtree(
              key: ValueKey<ThemeMode>(mode),
              child: _wrapHost(
                FinanceOverviewTab(
                  controller: fixture.controller,
                  onOpenReports: () {},
                ),
                themeMode: mode,
                textScale: 2.0,
              ),
            ),
          );
          await _settle(tester);
          expect(tester.takeException(), isNull);
          final verticalScrollable = find.descendant(
            of: find.byType(FinanceOverviewTab),
            matching: find.byWidgetPredicate(
              (Widget widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            ),
          );
          final switcherFinder =
              find.byKey(FinanceOverviewTab.periodSwitcherKey);
          await tester.scrollUntilVisible(
            switcherFinder,
            200,
            scrollable: verticalScrollable,
          );
          await _settle(tester);
          expect(tester.takeException(), isNull);
          expect(switcherFinder, findsOneWidget);

          final amountFinder = find.text('600.00 ETB');
          await tester.scrollUntilVisible(
            amountFinder,
            200,
            scrollable: verticalScrollable,
          );
          await _settle(tester);
          expect(tester.takeException(), isNull);
          expect(amountFinder, findsWidgets);
        }
      },
    );

    testWidgets(
      'restores persisted period on reopen, propagates selected period to '
      'drilldowns, collapses empty spending, hides budget bar for zero/no '
      'budget, and keeps Stage 2A/2B widgets unchanged',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);

        // Initially no expenses and no budgets -> Spending section collapses.
        await tester.pumpWidget(
          _wrapHost(FinanceOverviewTab(controller: fixture.controller)),
        );
        await _settle(tester);
        expect(
          find.byKey(FinanceOverviewTab.spendingBreakdownSectionKey),
          findsNothing,
        );

        // Seed expense, zero-limit budget, upcoming commitment, and pending SMS.
        await tester.runAsync(() async {
          await fixture.controller.recordDirectExpense(
            accountId: 'acc-cbe',
            categoryId: fixture.expenseCategoryId,
            amountCents: 120000,
            date: fixture.today,
            description: 'Groceries',
          );
          await fixture.controller.upsertBudget(
            BudgetModel(
              id: 'b-zero-ui',
              categoryId: fixture.expenseCategoryId,
              monthIso: _monthIso(fixture.today),
              limitCents: 0,
            ),
          );
          await fixture.controller.addCommitment(
            CommitmentModel(
              id: 'comm-due-soon',
              title: 'Rent Bill',
              amountCents: 200000,
              dueDate: fixture.today,
              direction: CommitmentDirection.outflow,
              recurringRule: 'none',
              linkedAccountId: 'acc-cbe',
            ),
          );
          await fixture.repo.importSmsDrafts(
            rawMessages: const <String>[
              'Dear Customer, your Account 1000****5678 has been debited with '
                  'ETB 50.00. Ref FT261215KEEP.',
            ],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: DateTime.utc(2026, 12, 15, 9, 0),
          );
          await fixture.controller.setOverviewPeriodMode(
            ReportPeriodMode.last30Days,
          );
          await fixture.controller.loadAll();
        });

        // Fresh controller restores persisted last30Days mode on reopen.
        final restored = FinanceController(repository: fixture.repo);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          restored.dispose();
        });
        await tester.runAsync(() => restored.loadAll());
        expect(
          restored.state.overviewPeriodMode,
          ReportPeriodMode.last30Days,
        );

        await tester.pumpWidget(
          _wrapHost(FinanceOverviewTab(controller: restored)),
        );
        await _settle(tester);

        expect(find.text('Last 30 Days'), findsOneWidget);
        expect(find.text('1 SMS draft(s) ready to review'), findsOneWidget);
        expect(
          find.byKey(FinanceOverviewTab.upcomingSectionKey),
          findsOneWidget,
        );
        expect(find.text('Rent Bill'), findsOneWidget);

        final availableBefore =
            restored.state.availableToSpendBreakdown.availableToSpendCents;
        final netWorthBefore = restored.state.netFinancialPositionCents;
        final vaultBefore =
            restored.state.availableToSpendBreakdown.vaultSavingsCents;

        final verticalScrollable = find.descendant(
          of: find.byType(FinanceOverviewTab),
          matching: find.byWidgetPredicate(
            (Widget widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        );

        // Tapping Income & Expenses while on last30Days preserves period context.
        final incomeTile = find.byKey(FinanceOverviewTab.cashFlowIncomeRowKey);
        await tester.scrollUntilVisible(
          incomeTile,
          200,
          scrollable: verticalScrollable,
        );
        await _settle(tester);
        await tester.tap(incomeTile);
        await _settle(tester);
        final cfSegment =
            tester.widget<DaywellSegmentedControl<ReportPeriodMode>>(
          find.descendant(
            of: find.byKey(FinanceCashFlowSheet.sheetKey),
            matching: find.byType(DaywellSegmentedControl<ReportPeriodMode>),
          ),
        );
        expect(cfSegment.selectedValue, ReportPeriodMode.last30Days);
        Navigator.of(tester.element(find.byKey(FinanceCashFlowSheet.sheetKey)))
            .pop();
        await _settle(tester);

        final expTile = find.byKey(FinanceOverviewTab.cashFlowExpensesRowKey);
        await tester.scrollUntilVisible(
          expTile,
          200,
          scrollable: verticalScrollable,
        );
        await _settle(tester);
        await tester.tap(expTile);
        await _settle(tester);
        final spSegment =
            tester.widget<DaywellSegmentedControl<ReportPeriodMode>>(
          find.descendant(
            of: find.byKey(FinanceSpendingBreakdownSheet.sheetKey),
            matching: find.byType(DaywellSegmentedControl<ReportPeriodMode>),
          ),
        );
        expect(spSegment.selectedValue, ReportPeriodMode.last30Days);
        Navigator.of(
          tester.element(find.byKey(FinanceSpendingBreakdownSheet.sheetKey)),
        ).pop();
        await _settle(tester);

        // Switching to Month with a zero-limit budget shows spending without a
        // misleading budget percentage bar, and leaves Stage 2A/2B unchanged.
        final switcher = find.byKey(FinanceOverviewTab.periodSwitcherKey);
        await tester.scrollUntilVisible(
          switcher,
          -200,
          scrollable: verticalScrollable,
        );
        await _settle(tester);
        await tester.tap(
          find.descendant(of: switcher, matching: find.text('Month')),
        );
        await _settle(tester);
        final monthStored = await _waitForSettingValue(
          tester,
          fixture.db,
          fixture.repo,
          DriftFinanceRepository.overviewPeriodModeKey,
          expectedValue: ReportPeriodMode.thisMonth.name,
        );
        expect(monthStored?.value, ReportPeriodMode.thisMonth.name);

        expect(find.text('This Month'), findsOneWidget);
        final spendingSection =
            find.byKey(FinanceOverviewTab.spendingBreakdownSectionKey);
        await tester.scrollUntilVisible(
          spendingSection,
          200,
          scrollable: verticalScrollable,
        );
        await _settle(tester);
        expect(spendingSection, findsOneWidget);
        expect(find.text('Total Spending'), findsOneWidget);
        expect(
          find.byKey(FinanceOverviewTab.spendingBudgetBarKey),
          findsNothing,
        );
        expect(
          restored.state.availableToSpendBreakdown.availableToSpendCents,
          availableBefore,
        );
        expect(restored.state.netFinancialPositionCents, netWorthBefore);
        expect(
          restored.state.availableToSpendBreakdown.vaultSavingsCents,
          vaultBefore,
        );
        await tester.drag(find.byType(ListView).first, const Offset(0, 800));
        await _settle(tester);
        expect(find.text('1 SMS draft(s) ready to review'), findsOneWidget);
        expect(
          find.byKey(FinanceOverviewTab.upcomingSectionKey),
          findsOneWidget,
        );
        expect(find.text('Rent Bill'), findsOneWidget);
      },
    );
  });
}
