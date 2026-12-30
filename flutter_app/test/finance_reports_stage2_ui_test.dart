import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/application/finance/finance_reports_cache.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/finance_reports_engine.dart';
import 'package:personal_management_app/ui/screens/finance/finance_reports_tab.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_reports_sections.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_reports_sheets.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

Future<({AppDatabase db, FinanceController controller})> _createFixture(
  WidgetTester tester, {
  bool seeded = true,
}) async {
  final result = await tester.runAsync(() async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.ensureInitialized();
    final repo = DriftFinanceRepository(db);
    final controller = FinanceController(repository: repo);
    if (seeded) {
      final today = CalendarDate.today();
      await controller.completeSetup([
        AccountModel(
          id: 'acc-s2-bank',
          name: 'CBE Main',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'ETB',
          openingBalanceCents: 1000000,
          openingBalanceDate: today.subtractDays(10).toIsoString(),
        ),
        AccountModel(
          id: 'acc-s2-vault',
          name: 'Rainy Day Vault',
          type: AccountType.asset,
          subType: AccountSubType.savingsVault,
          currencyCode: 'ETB',
          openingBalanceCents: 200000,
          openingBalanceDate: today.subtractDays(10).toIsoString(),
        ),
      ]);
      await controller.recordDirectIncome(
        accountId: 'acc-s2-bank',
        categoryId: 'cat-salary',
        amountCents: 900000,
        date: today,
        description: 'Monthly Salary',
      );
      await controller.recordDirectExpense(
        accountId: 'acc-s2-bank',
        categoryId: 'cat-food',
        amountCents: 180000,
        date: today,
        description: 'Market Groceries',
      );
      await controller.recordDirectExpense(
        accountId: 'acc-s2-bank',
        categoryId: 'cat-transport',
        amountCents: 45000,
        date: today,
        description: 'Taxi Ride',
      );
    }
    return (db: db, controller: controller);
  });

  final fixture = result!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    fixture.controller.dispose();
    final closeFuture = fixture.db.close();
    await tester.runAsync(
      () => closeFuture.timeout(const Duration(seconds: 10)),
    );
  });
  return fixture;
}

Widget _wrapReports(
  Widget child, {
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: DaywellTheme.forBrightness(brightness),
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 2 Finance Reports UI — Quiet Ledger Experience', () {
    testWidgets(
      'defaults to Month in current Ethiopian month with zero legacy Material widgets',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 2800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await _createFixture(tester);
        final ethToday = EthiopianDate.today();

        await tester.pumpWidget(
          _wrapReports(
            FinanceReportsTab(
              controller: fixture.controller,
              viewMode: FinanceReportsViewMode.reportsOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final seg =
            tester.widget<DaywellSegmentedControl<FinanceReportsTabMode>>(
          find.byKey(const ValueKey<String>('reports_mode_segmented')),
        );
        expect(seg.selectedValue, FinanceReportsTabMode.month);

        final monthSelector = tester.widget<DaywellCalendarMonthSelector>(
          find.byType(DaywellCalendarMonthSelector),
        );
        expect(monthSelector.system, CalendarSystem.ethiopian);
        expect(monthSelector.year, ethToday.year);
        expect(monthSelector.month, ethToday.month);

        expect(find.text('Money Earned'), findsOneWidget);
        expect(find.text('Money Spent'), findsOneWidget);
        expect(find.text('Left Over'), findsOneWidget);
        expect(find.text('Where Your Money Went'), findsOneWidget);
        expect(find.text('Budget Check'), findsOneWidget);
        expect(find.text('Planning Outlook'), findsOneWidget);

        // Zero forbidden legacy Material widgets.
        expect(find.byType(ChoiceChip), findsNothing);
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byType(ListTile), findsNothing);
        expect(find.byType(ElevatedButton), findsNothing);
      },
    );

    testWidgets(
      'switches cleanly across Today, Week, and Month and jumps Week -> Day -> Week',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 3200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await _createFixture(tester);
        await tester.pumpWidget(
          _wrapReports(
            FinanceReportsTab(
              controller: fixture.controller,
              viewMode: FinanceReportsViewMode.reportsOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to Today.
        await tester.tap(find.text('Today'));
        await tester.pumpAndSettle();
        expect(find.text("Day's Activity"), findsOneWidget);
        expect(find.text('Market Groceries'), findsOneWidget);

        // Switch to Week and tap today's weekday bar (index = weekday - 1).
        await tester.tap(find.text('Week'));
        await tester.pumpAndSettle();
        expect(find.text('7-Day Rhythm'), findsOneWidget);
        expect(find.text('Largest Transactions'), findsOneWidget);

        final todayBarIdx = CalendarDate.today().weekday - 1;
        await tester.tap(
          find.byKey(ValueKey<String>('reports_chart_bar_$todayBarIdx')),
        );
        await tester.pumpAndSettle();
        expect(find.text('View day'), findsOneWidget);

        // Jump to that day and return to Week.
        await tester.tap(find.text('View day'));
        await tester.pumpAndSettle();
        expect(find.text('Back to week'), findsOneWidget);

        await tester.tap(find.text('Back to week'));
        await tester.pumpAndSettle();
        expect(find.text('7-Day Rhythm'), findsOneWidget);
      },
    );

    testWidgets(
      'opens category detail sheet and Ethiopian-first Custom Range sheet',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 3200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await _createFixture(tester);
        await tester.pumpWidget(
          _wrapReports(
            FinanceReportsTab(
              controller: fixture.controller,
              viewMode: FinanceReportsViewMode.reportsOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap a category row to open its detail sheet.
        await tester.tap(find.text('Food'));
        await tester.pumpAndSettle();
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsOneWidget);
        expect(find.text('Market Groceries'), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        // Open More Ranges -> Custom Date Range (Ethiopian-first sheet).
        await tester.tap(
          find.byKey(const ValueKey<String>('reports_more_ranges_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Custom Date Range'));
        await tester.pumpAndSettle();
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsOneWidget);
        expect(find.text('Apply Range'), findsOneWidget);
        await tester.tap(find.text('Apply Range'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Return to Month'), findsOneWidget);
      },
    );

    testWidgets(
      'renders calm empty state on Today with View Yesterday action',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await _createFixture(tester, seeded: false);
        await tester.pumpWidget(
          _wrapReports(
            FinanceReportsTab(
              controller: fixture.controller,
              viewMode: FinanceReportsViewMode.reportsOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Today'));
        await tester.pumpAndSettle();
        expect(find.text('View Yesterday'), findsOneWidget);
      },
    );

    testWidgets(
      'zero overflow at 320dp and 2.0x text scale across Light and Dark themes',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await _createFixture(tester);
        for (final brightness in Brightness.values) {
          await tester.pumpWidget(
            _wrapReports(
              FinanceReportsTab(
                controller: fixture.controller,
                viewMode: FinanceReportsViewMode.reportsOnly,
              ),
              brightness: brightness,
              textScale: 2.0,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.tap(find.text('Week'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.tap(find.text('Today'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });

  group('Stage 4 Targeted Corrections — UI Regressions', () {
    testWidgets(
      'P2-2: ReportsCashMovementStatement displays Refunds received row separately',
      (WidgetTester tester) async {
        const movement = FinanceCashMovementSummary(
          ordinaryInflowCents: 0,
          ordinaryOutflowCents: 30000,
          refundsReceivedCents: 100000,
          internalTransferCents: 0,
          vaultTransferToVaultCents: 0,
          vaultTransferFromVaultCents: 0,
          moneyLentCents: 0,
          moneyBorrowedCents: 0,
          repaymentsCollectedCents: 0,
          repaymentsPaidCents: 0,
          feesPaidCents: 0,
          interestReceivedCents: 0,
          interestPaidCents: 0,
          netLiquidChangeCents: 70000,
          hasDateMismatch: false,
        );

        await tester.pumpWidget(
          _wrapReports(
            const SingleChildScrollView(
              child: ReportsCashMovementStatement(movement: movement),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Refunds received'), findsOneWidget);
        expect(find.text('+1,000.00 ETB'), findsOneWidget);
        expect(find.text('+700.00 ETB'), findsOneWidget);
      },
    );

    testWidgets(
      'P2-3: ReportsPlanningOutlookSection reveals individual rows with safe destination handling',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 1800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final today = CalendarDate.fromEthiopian(2019, 4, 15);
        var planTapped = 0;
        String? tappedPartyId;
        String? tappedDebtId;

        final outlook = FinancePlanningOutlook(
          today: today,
          horizonEnd: today.addDays(7),
          actualLiquidCashCents: 500000,
          actualVaultSavingsCents: 100000,
          scheduledOutflowTotalCents: 100000,
          overdueOutflowTotalCents: 0,
          expectedInflowTotalCents: 200000,
          totalReceivablesCents: 80000,
          totalPayablesCents: 40000,
          projectedAfterScheduledCents: 400000,
          hasGregorianRecurringRules: false,
          overdueItems: const <FinancePlanningItem>[],
          dueTodayItems: const <FinancePlanningItem>[],
          scheduledOutflows: <FinancePlanningItem>[
            FinancePlanningItem(
              id: 'sch-1',
              title: 'Power Bill',
              amountCents: 100000,
              dueDate: today.addDays(2),
              bucket: FinancePlanningBucket.scheduled,
              isOverdue: false,
              isDueToday: false,
              commitmentId: 'com-power',
            ),
          ],
          expectedInflows: <FinancePlanningItem>[
            FinancePlanningItem(
              id: 'exp-1',
              title: 'Consulting Retainer',
              amountCents: 200000,
              dueDate: today.addDays(3),
              bucket: FinancePlanningBucket.expected,
              isOverdue: false,
              isDueToday: false,
              commitmentId: 'com-inc',
            ),
          ],
          receivables: <FinancePlanningItem>[
            FinancePlanningItem(
              id: 'rec-1',
              title: 'Loan to Abebe',
              amountCents: 80000,
              dueDate: today.addDays(5),
              bucket: FinancePlanningBucket.receivable,
              isOverdue: false,
              isDueToday: false,
              debtId: 'debt-rec-1',
              partyId: 'party-abebe',
            ),
          ],
          payables: <FinancePlanningItem>[
            const FinancePlanningItem(
              id: 'pay-1',
              title: 'Owed to Kebede',
              amountCents: 40000,
              dueDate: null,
              bucket: FinancePlanningBucket.payable,
              isOverdue: false,
              isDueToday: false,
              debtId: 'debt-pay-1',
              partyId: 'party-kebede',
            ),
          ],
          uncertainItems: <FinancePlanningItem>[
            const FinancePlanningItem(
              id: 'unc-orphan',
              title: 'Unlinked Legacy Item',
              amountCents: 15000,
              dueDate: null,
              bucket: FinancePlanningBucket.uncertain,
              isOverdue: false,
              isDueToday: false,
              uncertaintyReason: 'Currency needs verification',
            ),
          ],
        );

        await tester.pumpWidget(
          _wrapReports(
            SingleChildScrollView(
              child: ReportsPlanningOutlookSection(
                outlook: outlook,
                onOpenPlan: () => planTapped += 1,
                onOpenPeopleBalances: ({partyId, debtId}) {
                  tappedPartyId = partyId;
                  tappedDebtId = debtId;
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Projected cash excludes expected inflows and receivables.
        expect(find.text('If scheduled bills are paid'), findsOneWidget);
        expect(find.text('4,000.00 ETB'), findsOneWidget);

        // Expand and tap Expected income.
        await tester.tap(
          find.byKey(
            const ValueKey<String>('planning_group_expected_inflows'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Consulting Retainer'), findsOneWidget);
        await tester.tap(find.text('Consulting Retainer'));
        await tester.pumpAndSettle();
        expect(planTapped, 1);

        // Expand and tap Receivables.
        await tester.tap(
          find.byKey(const ValueKey<String>('planning_group_receivables')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Loan to Abebe'), findsOneWidget);
        await tester.tap(find.text('Loan to Abebe'));
        await tester.pumpAndSettle();
        expect(tappedPartyId, 'party-abebe');
        expect(tappedDebtId, 'debt-rec-1');

        // Expand and tap Payables (missing due date displayed honestly).
        await tester.tap(
          find.byKey(const ValueKey<String>('planning_group_payables')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Owed to Kebede'), findsOneWidget);
        expect(find.textContaining('No due date'), findsOneWidget);
        await tester.tap(find.text('Owed to Kebede'));
        await tester.pumpAndSettle();
        expect(tappedPartyId, 'party-kebede');
        expect(tappedDebtId, 'debt-pay-1');

        // Expand Needs review: orphan item displays reason and is not tappable.
        await tester.tap(
          find.byKey(const ValueKey<String>('planning_group_uncertain')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Unlinked Legacy Item'), findsOneWidget);
        expect(
          find.textContaining('Currency needs verification'),
          findsOneWidget,
        );
        expect(
          find.ancestor(
            of: find.text('Unlinked Legacy Item'),
            matching: find.byType(InkWell),
          ),
          findsNothing,
        );
      },
    );

    testWidgets(
      'P2-4: custom Ethiopian range picker enforces 48dp targets at 320dp/2.0x, disables future dates, and transitions months',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final today = CalendarDate.fromEthiopian(2019, 4, 15);
        final yesterday = today.subtractDays(1);
        final tomorrow = today.addDays(1);
        ({CalendarDate start, CalendarDate end})? picked;

        await tester.pumpWidget(
          _wrapReports(
            Builder(
              builder: (ctx) => DaywellButton.finance(
                label: 'Open Range',
                onPressed: () async {
                  picked = await showReportsCustomRangeSheet(
                    ctx,
                    initialStart: today.subtractDays(5),
                    initialEnd: today,
                    today: today,
                  );
                },
              ),
            ),
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open Range'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Day cells meet >=48dp minimum touch target on 320dp width.
        final todayCell = find.byKey(
          ValueKey<String>('custom_range_day_${today.toIsoString()}'),
        );
        final todaySize = tester.getSize(todayCell);
        expect(todaySize.width, greaterThanOrEqualTo(48.0));
        expect(todaySize.height, greaterThanOrEqualTo(48.0));

        // Future day is disabled and tapping it does not change selection.
        final futureCell = find.byKey(
          ValueKey<String>('custom_range_day_${tomorrow.toIsoString()}'),
        );
        final futureInkWell = tester.widget<InkWell>(
          find.descendant(of: futureCell, matching: find.byType(InkWell)),
        );
        expect(futureInkWell.onTap, isNull);

        // Previous month navigation works; stepping past current month clamps.
        await tester.tap(find.byTooltip('Previous month'));
        await tester.pumpAndSettle();
        final prevMonthSelector = tester.widget<DaywellCalendarMonthSelector>(
          find.byType(DaywellCalendarMonthSelector),
        );
        expect(prevMonthSelector.month, 3);

        await tester.tap(find.byTooltip('Next month'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Next month'));
        await tester.pumpAndSettle();
        final clampedSelector = tester.widget<DaywellCalendarMonthSelector>(
          find.byType(DaywellCalendarMonthSelector),
        );
        expect(clampedSelector.year, 2019);
        expect(clampedSelector.month, 4);

        // Select yesterday -> today and apply.
        await tester.ensureVisible(
          find.byKey(
            ValueKey<String>('custom_range_day_${yesterday.toIsoString()}'),
          ),
        );
        await tester.tap(
          find.byKey(
            ValueKey<String>('custom_range_day_${yesterday.toIsoString()}'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(todayCell);
        await tester.tap(todayCell);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Apply Range'));
        await tester.pumpAndSettle();

        expect(picked, isNotNull);
        expect(picked!.start.jdn, yesterday.jdn);
        expect(picked!.end.jdn, today.jdn);
      },
    );
  });

  group('Stage 4.1 — Partial-Period Category Drilldown Parity', () {
    Future<({AppDatabase db, FinanceController controller})>
        createSubcategoryFixture(WidgetTester tester) async {
      final fixture = await _createFixture(tester, seeded: false);
      await tester.runAsync(() async {
        await fixture.controller.completeSetup([
          AccountModel(
            id: 'acc-s41-bank',
            name: 'CBE Main',
            type: AccountType.asset,
            subType: AccountSubType.bank,
            currencyCode: 'ETB',
            openingBalanceCents: 1000000,
            openingBalanceDate:
                CalendarDate.fromEthiopian(2019, 4, 1).toIsoString(),
          ),
        ]);
        await fixture.controller.addCategory(
          TransactionCategoryModel(
            id: 'cat-food-groceries',
            name: 'Groceries',
            type: 'expense',
            parentId: 'cat-food',
          ),
        );
        await fixture.controller.recordDirectExpense(
          accountId: 'acc-s41-bank',
          categoryId: 'cat-food-groceries',
          amountCents: 120000,
          date: CalendarDate.fromEthiopian(2019, 4, 5),
          description: 'In-window Groceries',
        );
        await fixture.controller.recordDirectExpense(
          accountId: 'acc-s41-bank',
          categoryId: 'cat-food-groceries',
          amountCents: 500000,
          date: CalendarDate.fromEthiopian(2019, 4, 25),
          description: 'Future Groceries',
        );
      });
      return fixture;
    }

    testWidgets(
      'partial Ethiopian month category and subcategory drilldowns match effectiveComparisonEndIso and exclude future entries',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await createSubcategoryFixture(tester);
        final partialToday = CalendarDate.fromEthiopian(2019, 4, 10);
        final cache = FinanceReportsCache();
        final snapshot = cache.periodSnapshot(
          fixture.controller.state,
          tabMode: FinanceReportsTabMode.month,
          ethYear: 2019,
          ethMonth: 4,
          today: partialToday,
        );
        final presented = cache.presentedTransactions(fixture.controller.state);
        final allVms = presented.activeEtbSorted;
        final foodRow = snapshot.categories.report.rows.firstWhere(
          (r) => r.categoryId == 'cat-food',
        );

        expect(snapshot.period.isPartialPeriod, isTrue);
        expect(
          snapshot.period.effectiveComparisonEndIso,
          partialToday.toIsoString(),
        );
        expect(foodRow.rollupCents, 120000);
        expect(foodRow.sharePercent, 100);
        expect(foodRow.children.single.rollupCents, 120000);

        await tester.pumpWidget(
          _wrapReports(
            Builder(
              builder: (ctx) => DaywellButton.finance(
                label: 'Open Food',
                onPressed: () => showReportsCategoryDetailSheet(
                  ctx,
                  row: foodRow,
                  period: snapshot.period,
                  allTransactions: allVms,
                  controller: fixture.controller,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open Food'));
        await tester.pumpAndSettle();

        final parentSheet = find.byKey(DaywellSheetKeys.surfaceKey).last;
        expect(
          find.descendant(
            of: parentSheet,
            matching: find.textContaining('1,200.00 ETB (100% of spending)'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: parentSheet,
            matching: find.text('Entries (1)'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: parentSheet,
            matching: find.text('In-window Groceries'),
          ),
          findsOneWidget,
        );
        expect(find.text('Future Groceries'), findsNothing);

        // Open subcategory detail sheet and verify effective boundary persists.
        await tester.tap(find.text('Groceries'));
        await tester.pumpAndSettle();

        final subSheet = find.byKey(DaywellSheetKeys.surfaceKey).last;
        expect(
          find.descendant(
            of: subSheet,
            matching: find.textContaining('1,200.00 ETB (100% of spending)'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: subSheet,
            matching: find.text('Entries (1)'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: subSheet,
            matching: find.text('In-window Groceries'),
          ),
          findsOneWidget,
        );
        expect(find.text('Future Groceries'), findsNothing);
      },
    );

    testWidgets(
      'completed Ethiopian month category and subcategory drilldowns retain all period entries',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await createSubcategoryFixture(tester);
        final completedToday = CalendarDate.fromEthiopian(2019, 5, 10);
        final cache = FinanceReportsCache();
        final snapshot = cache.periodSnapshot(
          fixture.controller.state,
          tabMode: FinanceReportsTabMode.month,
          ethYear: 2019,
          ethMonth: 4,
          today: completedToday,
        );
        final presented = cache.presentedTransactions(fixture.controller.state);
        final allVms = presented.activeEtbSorted;
        final foodRow = snapshot.categories.report.rows.firstWhere(
          (r) => r.categoryId == 'cat-food',
        );

        expect(snapshot.period.isPartialPeriod, isFalse);
        expect(
          snapshot.period.effectiveComparisonEndIso,
          snapshot.period.endIso,
        );
        expect(foodRow.rollupCents, 620000);
        expect(foodRow.sharePercent, 100);

        await tester.pumpWidget(
          _wrapReports(
            Builder(
              builder: (ctx) => DaywellButton.finance(
                label: 'Open Food',
                onPressed: () => showReportsCategoryDetailSheet(
                  ctx,
                  row: foodRow,
                  period: snapshot.period,
                  allTransactions: allVms,
                  controller: fixture.controller,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open Food'));
        await tester.pumpAndSettle();

        final parentSheet = find.byKey(DaywellSheetKeys.surfaceKey).last;
        expect(
          find.descendant(
            of: parentSheet,
            matching: find.textContaining('6,200.00 ETB (100% of spending)'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: parentSheet,
            matching: find.text('Entries (2)'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: parentSheet,
            matching: find.text('In-window Groceries'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: parentSheet,
            matching: find.text('Future Groceries'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('Groceries'));
        await tester.pumpAndSettle();

        final subSheet = find.byKey(DaywellSheetKeys.surfaceKey).last;
        expect(
          find.descendant(
            of: subSheet,
            matching: find.textContaining('6,200.00 ETB (100% of spending)'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: subSheet,
            matching: find.text('Entries (2)'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: subSheet,
            matching: find.text('In-window Groceries'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: subSheet,
            matching: find.text('Future Groceries'),
          ),
          findsOneWidget,
        );
      },
    );
  });
}
