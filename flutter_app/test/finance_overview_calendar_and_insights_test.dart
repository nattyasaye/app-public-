import 'dart:async' show unawaited;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/unified_transaction_presenter.dart';
import 'package:personal_management_app/ui/screens/finance/finance_overview_tab.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_overview_calendar_sheet.dart';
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

Future<
    ({
      AppDatabase db,
      FinanceController controller,
      CalendarDate today,
      List<String> expenseCategoryIds,
    })> _createRichFixture(WidgetTester tester) async {
  final db = AppDatabase(NativeDatabase.memory());
  final controller = FinanceController(
    repository: DriftFinanceRepository(db),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    controller.dispose();
    await tester.runAsync(
      () => db.close().timeout(const Duration(seconds: 10)),
    );
  });

  final today = CalendarDate.today();
  final expenseCategoryIds = <String>[];

  await tester.runAsync(() async {
    await db.ensureInitialized();
    final openingDate = today.subtractDays(90).toIsoString();

    await controller.completeSetup(
      <AccountModel>[
        AccountModel(
          id: 'acc-cbe',
          name: 'CBE Checking',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          openingBalanceCents: 5000000,
          openingBalanceDate: openingDate,
        ),
        AccountModel(
          id: 'acc-telebirr',
          name: 'Telebirr Wallet',
          type: AccountType.asset,
          subType: AccountSubType.mobileMoney,
          openingBalanceCents: 1500000,
          openingBalanceDate: openingDate,
        ),
        AccountModel(
          id: 'acc-empty',
          name: 'Unused Reserve',
          type: AccountType.asset,
          subType: AccountSubType.savingsVault,
          openingBalanceCents: 100000,
          openingBalanceDate: openingDate,
        ),
      ],
    );

    final incCat =
        controller.state.categories.firstWhere((c) => c.type == 'income');
    final existingExpCats = controller.state.categories
        .where((c) => c.type == 'expense' && c.parentId == null)
        .toList(growable: true);

    while (existingExpCats.length < 5) {
      final idx = existingExpCats.length + 1;
      final created = await controller.addCategory(
        TransactionCategoryModel(
          id: 'cat-extra-$idx',
          name: 'Custom Category $idx',
          type: 'expense',
          colorHex: existingExpCats.first.colorHex,
          sortOrder: 100 + idx,
          isDefault: false,
        ),
      );
      if (created != null) {
        existingExpCats.add(created);
      }
    }

    for (final cat in existingExpCats.take(5)) {
      expenseCategoryIds.add(cat.id);
    }

    // Current-day mixed activity across accounts: income, expense, transfer, lend.
    await controller.recordDirectIncome(
      accountId: 'acc-cbe',
      categoryId: incCat.id,
      amountCents: 800000,
      date: today,
      description: 'Monthly Salary',
    );
    await controller.recordDirectExpense(
      accountId: 'acc-cbe',
      categoryId: expenseCategoryIds[0],
      amountCents: 150000,
      date: today,
      description: 'Groceries Market',
    );
    await controller.recordTransfer(
      fromAssetAccountId: 'acc-cbe',
      toAssetAccountId: 'acc-telebirr',
      amountCents: 200000,
      date: today.toIsoString(),
      description: 'Top up Telebirr',
    );
    await controller.recordDirectExpense(
      accountId: 'acc-telebirr',
      categoryId: expenseCategoryIds[1],
      amountCents: 45000,
      date: today,
      description: 'City Ride',
    );
    final party = await controller.createParty(name: 'Abebe');
    if (party != null) {
      await controller.lendMoney(
        partyId: party.id,
        sourceAccountId: 'acc-cbe',
        amountCents: 60000,
        date: today,
        description: 'Lunch loan',
      );
    }

    // Additional distinct expense categories for "Other" remainder check.
    // Avoid colliding with `today` when the test runs on the 1st of a month.
    final otherDayInMonth =
        today.day == 1 ? today.addDays(1) : today.startOfGregorianMonth;
    await controller.recordDirectExpense(
      accountId: 'acc-cbe',
      categoryId: expenseCategoryIds[2],
      amountCents: 30000,
      date: otherDayInMonth,
      description: 'Power Bill',
    );
    await controller.recordDirectExpense(
      accountId: 'acc-telebirr',
      categoryId: expenseCategoryIds[3],
      amountCents: 20000,
      date: otherDayInMonth,
      description: 'Internet Fee',
    );
    await controller.recordDirectExpense(
      accountId: 'acc-cbe',
      categoryId: expenseCategoryIds[4],
      amountCents: 10000,
      date: otherDayInMonth,
      description: 'Bookstore',
    );

    // Previous-period data so comparison summaries have real baseline data.
    final prevMonthDate = today.previousGregorianMonth();
    await controller.recordDirectIncome(
      accountId: 'acc-cbe',
      categoryId: incCat.id,
      amountCents: 600000,
      date: prevMonthDate,
      description: 'Prior Month Salary',
    );
    await controller.recordDirectExpense(
      accountId: 'acc-cbe',
      categoryId: expenseCategoryIds[0],
      amountCents: 100000,
      date: prevMonthDate,
      description: 'Prior Month Groceries',
    );
  });

  return (
    db: db,
    controller: controller,
    today: today,
    expenseCategoryIds: expenseCategoryIds,
  );
}

List<UnifiedTransactionViewModel> _presentAll(FinanceController controller) {
  final state = controller.state;
  return UnifiedTransactionPresenter.presentAll(
    accounts: state.accounts,
    entries: state.journalEntries,
    postings: state.postings,
    categories: state.categories,
    parties: state.parties,
    debts: state.debts,
    allocations: state.settlementAllocations,
    commitments: state.commitments,
    commitmentSettlements: state.commitmentSettlements,
    smsDrafts: state.smsDrafts,
  );
}

void main() {
  configureSqliteForHostTests();

  group('Finance Overview Calendar & Interactive Insights', () {
    testWidgets(
      'Groups transactions by account without empty sections or transfer '
      'double-counting, and computes accurate month activity markers',
      (WidgetTester tester) async {
        final fixture = await _createRichFixture(tester);
        final vms = _presentAll(fixture.controller);
        final todayIso = fixture.today.toIsoString();

        final grouped = FinanceOverviewCalendarSheet.groupEntriesForDate(
          dateIso: todayIso,
          viewModels: vms,
          accounts: fixture.controller.state.accounts,
        );

        // Only CBE Checking & Telebirr Wallet have entries today; Unused Reserve omitted.
        final groupIds = grouped.accountGroups.map((g) => g.accountId).toList();
        expect(groupIds, equals(<String>['acc-cbe', 'acc-telebirr']));

        // 5 distinct transactions today (salary, groceries, transfer, ride, lend).
        // Transfer appears under BOTH accounts without double-counting totals.
        expect(grouped.transactionCount, 5);
        expect(grouped.transferCount, 1);
        expect(grouped.inflowCents, 800000);
        expect(grouped.outflowCents, 150000 + 45000 + 60000);

        final cbeTransfer = grouped.accountGroups
            .firstWhere((g) => g.accountId == 'acc-cbe')
            .items
            .firstWhere(
              (item) =>
                  item.viewModel.transactionType ==
                  UnifiedTransactionType.transfer,
            );
        final telebirrTransfer = grouped.accountGroups
            .firstWhere((g) => g.accountId == 'acc-telebirr')
            .items
            .firstWhere(
              (item) =>
                  item.viewModel.transactionType ==
                  UnifiedTransactionType.transfer,
            );
        expect(cbeTransfer.transferDirectionLabel, 'To Telebirr Wallet');
        expect(cbeTransfer.amountText.startsWith('-'), isTrue);
        expect(telebirrTransfer.transferDirectionLabel, 'From CBE Checking');
        expect(telebirrTransfer.amountText.startsWith('+'), isTrue);

        // Activity markers reflect real today activity.
        final markers = FinanceOverviewCalendarSheet.activityDatesForMonth(
          monthAnchor: fixture.today,
          viewModels: vms,
        );
        final todayMarker = markers[todayIso];
        expect(todayMarker, isNotNull);
        expect(todayMarker!.hasInflow, isTrue);
        expect(todayMarker.hasOutflow, isTrue);
        expect(todayMarker.hasTransfer, isTrue);
        expect(todayMarker.count, 5);
      },
    );

    testWidgets(
      'Calendar Activity Explorer opens from Overview, supports month nav, '
      'Today shortcut, empty day state, vertical account grouping (no tabs), '
      'and returns to selected date after transaction detail sheet closes',
      (WidgetTester tester) async {
        final fixture = await _createRichFixture(tester);
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        await tester.pumpWidget(
          _wrapHost(FinanceOverviewTab(controller: fixture.controller)),
        );
        await _settle(tester);

        // Compact entry point sits below Recent Activity; calendar is NOT permanently expanded on Overview.
        expect(
          find.byKey(FinanceOverviewCalendarSheet.sheetKey),
          findsNothing,
        );

        // Scroll to and open Calendar Activity Explorer bottom sheet.
        final calBtn = find.byKey(FinanceOverviewTab.calendarExplorerButtonKey);
        await tester.scrollUntilVisible(
          calBtn,
          200,
          scrollable: find
              .descendant(
                of: find.byType(FinanceOverviewTab),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(calBtn, findsOneWidget);
        await tester.ensureVisible(calBtn);
        await _settle(tester);
        await tester.tap(calBtn);
        await _settle(tester);
        expect(
          find.byKey(FinanceOverviewCalendarSheet.sheetKey),
          findsOneWidget,
        );
        // Zero account tabs inside explorer.
        expect(find.byType(TabBar), findsNothing);
        // Only active accounts shown (Unused Reserve is empty -> hidden).
        final calendarScrollable = find.descendant(
          of: find.byKey(FinanceOverviewCalendarSheet.sheetKey),
          matching: find.byType(Scrollable),
        );
        expect(
          find.byKey(FinanceOverviewCalendarSheet.accountGroupKey('acc-cbe')),
          findsOneWidget,
        );
        final telebirrGroup = find.byKey(
          FinanceOverviewCalendarSheet.accountGroupKey('acc-telebirr'),
        );
        await tester.scrollUntilVisible(
          telebirrGroup,
          200,
          scrollable: calendarScrollable,
        );
        expect(telebirrGroup, findsOneWidget);
        expect(
          find.byKey(FinanceOverviewCalendarSheet.accountGroupKey('acc-empty')),
          findsNothing,
        );

        // Pick a date with no entries (15th or 2nd if 15th is today/month start).
        final candidateDay = fixture.today.day == 15 ? 16 : 15;
        final emptyDate = CalendarDate(
          year: fixture.today.year,
          month: fixture.today.month,
          day: candidateDay,
        );
        final emptyDayCell = find.byKey(
          FinanceOverviewCalendarSheet.dayCellKey(emptyDate.toIsoString()),
        );
        await tester.scrollUntilVisible(
          emptyDayCell,
          -200,
          scrollable: calendarScrollable,
        );
        await tester.ensureVisible(emptyDayCell);
        await _settle(tester);
        await tester.tap(emptyDayCell);
        await _settle(tester);
        expect(find.text('No activity on this date'), findsOneWidget);

        // Month navigation changes displayed month, Today shortcut restores today.
        final prevMonth = fixture.today.previousGregorianMonth();
        await tester.tap(
          find.byKey(FinanceOverviewCalendarSheet.prevMonthButtonKey),
        );
        await _settle(tester);
        final calendarSheet = find.byKey(FinanceOverviewCalendarSheet.sheetKey);
        expect(
          find.descendant(
            of: calendarSheet,
            matching: find.text(
              '${prevMonth.gregorianFullMonthName} ${prevMonth.year}',
            ),
          ),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(FinanceOverviewCalendarSheet.todayButtonKey),
        );
        await _settle(tester);
        expect(
          find.descendant(
            of: calendarSheet,
            matching: find.text(
              '${fixture.today.gregorianFullMonthName} ${fixture.today.year}',
            ),
          ),
          findsOneWidget,
        );

        // Tapping a transaction opens FinanceTransactionDetailSheet and returns to selected date.
        final groceriesRow = find.descendant(
          of: calendarSheet,
          matching: find.text('Groceries Market'),
        );
        await tester.scrollUntilVisible(
          groceriesRow,
          200,
          scrollable: calendarScrollable,
        );
        await tester.ensureVisible(groceriesRow);
        await _settle(tester);
        await tester.tap(groceriesRow);
        await _settle(tester);
        // Stacked FinanceTransactionDetailSheet sits above the Calendar sheet.
        expect(find.byKey(DaywellSheetKeys.grabberKey), findsNWidgets(2));
        // Close top detail sheet via back route pop.
        await tester.binding.handlePopRoute();
        await _settle(tester);
        // Returned to Calendar Activity Explorer on today with entries visible.
        expect(find.byKey(DaywellSheetKeys.grabberKey), findsOneWidget);
        expect(
          find.byKey(FinanceOverviewCalendarSheet.sheetKey),
          findsOneWidget,
        );
        expect(groceriesRow, findsOneWidget);

        final closeButton = find.byKey(
          FinanceOverviewCalendarSheet.closeButtonKey,
        );
        await tester.scrollUntilVisible(
          closeButton,
          -200,
          scrollable: calendarScrollable,
        );
        await tester.ensureVisible(closeButton);
        await _settle(tester);
        await tester.tap(closeButton);
        await _settle(tester);
        expect(
          find.byKey(FinanceOverviewCalendarSheet.sheetKey),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Overview insight sheets (Cash Flow, Spending Breakdown with Other & '
      'category filter, Financial Trend with bar tap) work end-to-end and '
      'route cleanly to Reports',
      (WidgetTester tester) async {
        final fixture = await _createRichFixture(tester);
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        var openedReports = 0;

        // Pure helper sanity: Other remainder & transfer exclusion.
        final state = fixture.controller.state;
        final monthPeriod = DoubleEntryEngine.resolveReportPeriodWithComparison(
          mode: ReportPeriodMode.thisMonth,
          todayIso: fixture.today.toIsoString(),
        );
        final catReport = DoubleEntryEngine.calculateCanonicalCategorySpend(
          entries: state.journalEntries,
          postings: state.postings,
          accounts: state.accounts,
          categories: state.categories,
          debts: state.debts,
          allocations: state.settlementAllocations,
          startDateIso: monthPeriod.currentStart,
          endDateIso: monthPeriod.currentEnd,
        );
        final displayRows = buildOverviewSpendingDisplayRows(
          report: catReport,
          maxTopCategories: 4,
        );
        expect(displayRows.length, 5);
        expect(displayRows.last.isOther, isTrue);
        expect(displayRows.last.label, 'Other');
        final sumCents =
            displayRows.fold<int>(0, (sum, row) => sum + row.amountCents);
        expect(sumCents, catReport.totalExpenseCents);

        final expenseOnly = filterOverviewTransactions(
          viewModels: _presentAll(fixture.controller),
          startIso: monthPeriod.currentStart,
          endIso: monthPeriod.currentEnd,
          expensesOnly: true,
        );
        expect(
          expenseOnly.any(
            (vm) => vm.transactionType == UnifiedTransactionType.transfer,
          ),
          isFalse,
        );

        await tester.pumpWidget(
          _wrapHost(
            FinanceOverviewTab(
              controller: fixture.controller,
              onOpenReports: () => openedReports += 1,
            ),
          ),
        );
        await _settle(tester);

        final overviewScrollable = find
            .descendant(
              of: find.byType(FinanceOverviewTab),
              matching: find.byType(Scrollable),
            )
            .first;

        // 1. Cash Flow card -> Cash Flow sheet -> switch period -> Open Full Reports.
        final cashFlowCard = find.byKey(FinanceOverviewTab.cashFlowCardKey);
        await tester.scrollUntilVisible(
          cashFlowCard,
          200,
          scrollable: overviewScrollable,
        );
        await tester.ensureVisible(cashFlowCard);
        await _settle(tester);
        await tester.tap(cashFlowCard);
        await _settle(tester);
        expect(find.byKey(FinanceCashFlowSheet.sheetKey), findsOneWidget);
        expect(find.text('Net Cash Flow'), findsOneWidget);
        await tester.tap(find.text('Year'));
        await _settle(tester);
        final cfScrollable = find.descendant(
          of: find.byKey(FinanceCashFlowSheet.sheetKey),
          matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        );
        final cfReportsBtn =
            find.byKey(FinanceCashFlowSheet.openReportsButtonKey);
        await tester.scrollUntilVisible(
          cfReportsBtn,
          200,
          scrollable: cfScrollable,
        );
        await tester.ensureVisible(cfReportsBtn);
        await _settle(tester);
        await tester.tap(cfReportsBtn);
        await _settle(tester);
        expect(openedReports, 1);

        // 2. Spending Breakdown card shows "Other" -> sheet -> filter category -> Reports.
        final spendingCard =
            find.byKey(FinanceOverviewTab.spendingBreakdownCardKey);
        await tester.scrollUntilVisible(
          spendingCard,
          200,
          scrollable: overviewScrollable,
        );
        await tester.ensureVisible(spendingCard);
        await _settle(tester);
        expect(find.text('Other'), findsWidgets);
        await tester.tap(spendingCard);
        await _settle(tester);
        expect(
          find.byKey(FinanceSpendingBreakdownSheet.sheetKey),
          findsOneWidget,
        );
        final spScrollable = find.descendant(
          of: find.byKey(FinanceSpendingBreakdownSheet.sheetKey),
          matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        );
        final firstCatId = catReport.rows.first.categoryId;
        final overviewCatKey =
            FinanceOverviewTab.spendingCategoryRowKey(firstCatId);
        final firstCatKey =
            FinanceSpendingBreakdownSheet.categoryRowKey(firstCatId);
        expect(firstCatKey, isNot(equals(overviewCatKey)));
        final firstCatRow = find.descendant(
          of: find.byKey(FinanceSpendingBreakdownSheet.sheetKey),
          matching: find.byKey(firstCatKey),
        );
        await tester.scrollUntilVisible(
          firstCatRow,
          200,
          scrollable: spScrollable,
        );
        expect(find.byKey(firstCatKey), findsOneWidget);
        await tester.ensureVisible(firstCatRow);
        await _settle(tester);
        await tester.tap(firstCatRow);
        await _settle(tester);
        expect(find.text('Tap to clear'), findsOneWidget);
        // Clear selection
        await tester.tap(firstCatRow);
        await _settle(tester);
        expect(find.text('Tap to filter'), findsOneWidget);
        final spReportsBtn =
            find.byKey(FinanceSpendingBreakdownSheet.openReportsButtonKey);
        await tester.scrollUntilVisible(
          spReportsBtn,
          200,
          scrollable: spScrollable,
        );
        await tester.ensureVisible(spReportsBtn);
        await _settle(tester);
        await tester.tap(spReportsBtn);
        await _settle(tester);
        expect(openedReports, 2);

        // 3. Trend card -> Trend sheet -> tap bar -> Reports.
        final trendCard = find.byKey(FinanceOverviewTab.trendChartCardKey);
        await tester.scrollUntilVisible(
          trendCard,
          200,
          scrollable: overviewScrollable,
        );
        await tester.ensureVisible(trendCard);
        await _settle(tester);
        await tester.tap(trendCard);
        await _settle(tester);
        expect(find.byKey(FinanceTrendSheet.sheetKey), findsOneWidget);
        final trScrollable = find.descendant(
          of: find.byKey(FinanceTrendSheet.sheetKey),
          matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        );
        final firstBar = find.byKey(FinanceTrendSheet.barKey(0));
        await tester.scrollUntilVisible(
          firstBar,
          200,
          scrollable: trScrollable,
        );
        await tester.ensureVisible(firstBar);
        await _settle(tester);
        await tester.tap(firstBar);
        await _settle(tester);
        expect(find.textContaining('Tap again for all.'), findsOneWidget);
        final trReportsBtn = find.byKey(FinanceTrendSheet.openReportsButtonKey);
        await tester.scrollUntilVisible(
          trReportsBtn,
          200,
          scrollable: trScrollable,
        );
        await tester.ensureVisible(trReportsBtn);
        await _settle(tester);
        await tester.tap(trReportsBtn);
        await _settle(tester);
        expect(openedReports, 3);
      },
    );

    testWidgets(
      'Calendar Explorer and insight sheets survive 320dp, 2.0x text scale, '
      'and short screen (360x560) in light and dark modes with zero overflow',
      (WidgetTester tester) async {
        final fixture = await _createRichFixture(tester);
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        for (final size in const <Size>[Size(320, 720), Size(360, 560)]) {
          await tester.binding.setSurfaceSize(size);
          for (final mode in const <ThemeMode>[
            ThemeMode.light,
            ThemeMode.dark,
          ]) {
            await tester.pumpWidget(
              _wrapHost(
                FinanceOverviewTab(
                  key: ValueKey<String>('${size.width}_${size.height}_$mode'),
                  controller: fixture.controller,
                  onOpenReports: () {},
                ),
                themeMode: mode,
                textScale: size.width == 320 ? 2.0 : 1.3,
              ),
            );
            await _settle(tester);

            final overviewScrollable = find
                .descendant(
                  of: find.byType(FinanceOverviewTab),
                  matching: find.byType(Scrollable),
                )
                .first;

            // Open & dismiss Cash Flow sheet
            final cfCard = find.byKey(FinanceOverviewTab.cashFlowCardKey);
            await tester.scrollUntilVisible(
              cfCard,
              200,
              scrollable: overviewScrollable,
            );
            await tester.ensureVisible(cfCard);
            await _settle(tester);
            await tester.tap(cfCard);
            await _settle(tester);
            await tester.binding.handlePopRoute();
            await _settle(tester);

            // Open & dismiss Spending Breakdown sheet
            final spCard =
                find.byKey(FinanceOverviewTab.spendingBreakdownCardKey);
            await tester.scrollUntilVisible(
              spCard,
              200,
              scrollable: overviewScrollable,
            );
            await tester.ensureVisible(spCard);
            await _settle(tester);
            await tester.tap(spCard);
            await _settle(tester);
            await tester.binding.handlePopRoute();
            await _settle(tester);

            // Open & dismiss Trend sheet
            final trCard = find.byKey(FinanceOverviewTab.trendChartCardKey);
            await tester.scrollUntilVisible(
              trCard,
              200,
              scrollable: overviewScrollable,
            );
            await tester.ensureVisible(trCard);
            await _settle(tester);
            await tester.tap(trCard);
            await _settle(tester);
            await tester.binding.handlePopRoute();
            await _settle(tester);

            // Open & scroll Calendar Activity Explorer (below Recent Activity)
            final calBtn =
                find.byKey(FinanceOverviewTab.calendarExplorerButtonKey);
            await tester.scrollUntilVisible(
              calBtn,
              200,
              scrollable: overviewScrollable,
            );
            await tester.ensureVisible(calBtn);
            await _settle(tester);
            await tester.tap(calBtn);
            await _settle(tester);
            await tester.drag(
              find.byKey(FinanceOverviewCalendarSheet.sheetKey),
              const Offset(0, -300),
            );
            await _settle(tester);
            await tester.binding.handlePopRoute();
            await _settle(tester);

            expect(tester.takeException(), isNull);
          }
        }
      },
    );
  });
}
