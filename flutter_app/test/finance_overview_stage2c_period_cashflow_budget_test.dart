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
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/domain/finance/finance_models.dart';
import 'package:personal_management_app/domain/finance/finance_sms_models.dart';
import 'package:personal_management_app/ui/screens/finance/finance_formatters.dart';
import 'package:personal_management_app/ui/screens/finance/finance_overview_tab.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_overview_insight_sheets.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_shared_widgets.dart';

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

String _monthIso(CalendarDate d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}';

Future<AppSetting?> _readSetting(AppDatabase db, String key) async {
  final rows = await db.select(db.appSettings).get();
  for (final row in rows) {
    if (row.key == key) return row;
  }
  return null;
}

Future<
    ({
      AppDatabase db,
      DriftFinanceRepository repo,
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
  final repo = DriftFinanceRepository(db);
  final controller = FinanceController(repository: repo);

  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    controller.dispose();
    await tester.runAsync(
      () => db.close().timeout(const Duration(seconds: 10)),
    );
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
          entryType: EntryType.expense,
          description: 'Groceries run',
          occurrenceDate: '2026-12-10',
        );
        final zeroEntry = JournalEntryModel(
          id: 'je-zero',
          entryType: EntryType.expense,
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
        entryType: EntryType.expense,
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
        final heroBefore = fixture.controller.state.availableToSpendBreakdown
            .availableToSpendCents;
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
          find.byKey(FinanceOverviewTab.spendingBudgetBarKey),
          findsNothing,
        );

        // Verify persistence and skipped redundant write.
        final stored = await tester.runAsync(
          () => _readSetting(
            fixture.db,
            DriftFinanceRepository.overviewPeriodModeKey,
          ),
        );
        expect(stored!.value, ReportPeriodMode.last30Days.name);
        await tester.runAsync(
          () => fixture.controller
              .setOverviewPeriodMode(ReportPeriodMode.last30Days),
        );
        final storedAgain = await tester.runAsync(
          () => _readSetting(
            fixture.db,
            DriftFinanceRepository.overviewPeriodModeKey,
          ),
        );
        expect(storedAgain!.updatedAt, stored.updatedAt);

        // Stage 2A Hero stays completely unchanged.
        expect(
          fixture.controller.state.availableToSpendBreakdown
              .availableToSpendCents,
          heroBefore,
        );

        // Switch to Year and ET Month.
        await tester.tap(
          find.descendant(of: switcher, matching: find.text('Year')),
        );
        await _settle(tester);
        expect(find.text('This Year'), findsOneWidget);

        await tester.tap(
          find.descendant(of: switcher, matching: find.text('ET Month')),
        );
        await _settle(tester);
        expect(find.text('Ethiopian Month'), findsOneWidget);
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

        // Inline Reports button invokes onOpenReports directly.
        await tester.tap(find.text('Reports'));
        await _settle(tester);
        expect(openedReports, 1);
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
            _wrapHost(
              FinanceOverviewTab(
                controller: fixture.controller,
                onOpenReports: () {},
              ),
              themeMode: mode,
              textScale: 2.0,
            ),
          );
          await _settle(tester);
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(FinanceOverviewTab.periodSwitcherKey),
            findsOneWidget,
          );
          expect(find.text('600.00 ETB'), findsWidgets);
        }
      },
    );
  });
}
