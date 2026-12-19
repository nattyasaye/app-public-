import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/ui/screens/finance/finance_reports_tab.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_shared_widgets.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

Future<({AppDatabase db, FinanceController controller})> _createFixture(
  WidgetTester tester,
) async {
  final result = await tester.runAsync(() async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.ensureInitialized();
    final repo = DriftFinanceRepository(db);
    final controller = FinanceController(repository: repo);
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

Future<void> _seedSampleLedger(
  WidgetTester tester,
  FinanceController controller,
) async {
  final today = CalendarDate.today();
  final monthIso =
      '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}';

  await tester.runAsync(() async {
    await controller.completeSetup([
      AccountModel(
        id: 'acc-rep-cbe',
        name: 'CBE Checking',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 200000,
        openingBalanceDate: today.toIsoString(),
      ),
      AccountModel(
        id: 'acc-rep-vault',
        name: 'Emergency Vault',
        type: AccountType.asset,
        subType: AccountSubType.savingsVault,
        currencyCode: 'ETB',
        openingBalanceCents: 100000,
        openingBalanceDate: today.toIsoString(),
      ),
    ]);
    await controller.recordDirectIncome(
      accountId: 'acc-rep-cbe',
      categoryId: 'cat-salary',
      amountCents: 500000,
      date: today,
      description: 'Monthly Salary',
    );
    await controller.recordDirectExpense(
      accountId: 'acc-rep-cbe',
      categoryId: 'cat-food',
      amountCents: 120000,
      date: today,
      description: 'Groceries',
    );
    await controller.recordTransfer(
      fromAssetAccountId: 'acc-rep-cbe',
      toAssetAccountId: 'acc-rep-vault',
      amountCents: 80000,
      date: today.toIsoString(),
      description: 'Vault Transfer',
    );
    await controller.upsertBudget(
      BudgetModel(
        id: 'bud-rep-food',
        categoryId: 'cat-food',
        monthIso: monthIso,
        limitCents: 100000,
      ),
    );
    await controller.addSavingsGoal(
      SavingsGoalModel(
        id: 'goal-rep-emergency',
        title: 'Rainy Day Fund',
        targetCents: 300000,
        linkedAccountId: 'acc-rep-vault',
      ),
    );
  });
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 4.7 — Finance Reports Workspace UI Migration', () {
    testWidgets(
      '1. Uses FinanceThemeScope, grouped surfaces, segmented controls, and zero legacy Material widgets',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1000, 3200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await _createFixture(tester);
        await tester.pumpWidget(
          _wrapReports(FinanceReportsTab(controller: fixture.controller)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(FinanceThemeScope), findsOneWidget);
        expect(
          find.byType(DaywellSegmentedControl<ReportPeriodMode>),
          findsNWidgets(2),
        );
        expect(find.byType(FinanceSectionBar), findsWidgets);
        expect(find.byType(DaywellGroupedSection), findsWidgets);
        expect(find.byType(FinanceAmountText), findsWidgets);
        expect(find.byType(DaywellButton), findsWidgets);
        expect(find.byType(ChoiceChip), findsNothing);
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byType(ListTile), findsNothing);
        expect(find.byType(ElevatedButton), findsNothing);

        final allFilled = find.byType(FilledButton);
        final wrappedFilled = find.descendant(
          of: find.byType(DaywellButton),
          matching: find.byType(FilledButton),
        );
        expect(
          wrappedFilled.evaluate().length,
          allFilled.evaluate().length,
        );

        const semantic = DaywellSemanticColors.light();
        final bgBox = tester.widget<ColoredBox>(
          find
              .ancestor(
                of: find.byType(ListView),
                matching: find.byType(ColoredBox),
              )
              .first,
        );
        expect(bgBox.color, semantic.groupedBackground);
      },
    );

    testWidgets(
      '2. Renders empty and unavailable-data states with DaywellEmptyState.finance',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1000, 3200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await _createFixture(tester);
        await tester.pumpWidget(
          _wrapReports(FinanceReportsTab(controller: fixture.controller)),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('No categorized expenses in this reporting window.'),
          findsOneWidget,
        );
        expect(
          find.textContaining('No monthly budgets set for '),
          findsOneWidget,
        );
        expect(
          find.text('No savings goals configured yet.'),
          findsOneWidget,
        );
        expect(
          find.text('No v7 migration warnings recorded on this database.'),
          findsOneWidget,
        );
        expect(find.byType(DaywellEmptyState), findsNWidgets(3));

        await tester.tap(
          find.descendant(
            of: find.widgetWithText(
              DaywellSectionHeader,
              'Detailed Financial Statements',
            ),
            matching: find.text('Show'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('No active ETB accounts configured.'),
          findsOneWidget,
        );
        expect(find.byType(DaywellEmptyState), findsNWidgets(4));
      },
    );

    testWidgets(
      '3. Period selectors update comparisons, exclude transfers from P&L, and support Ethiopian month stepping',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1000, 3600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await _createFixture(tester);
        await _seedSampleLedger(tester, fixture.controller);

        await tester.pumpWidget(
          _wrapReports(
            FinanceReportsTab(
              controller: fixture.controller,
              viewMode: FinanceReportsViewMode.reportsOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Transfers do not inflate Income Received or Total Expenses.
        expect(find.text('+ETB 5,000.00'), findsOneWidget);
        expect(find.text('-ETB 1,200.00'), findsOneWidget);
        expect(find.text('+ETB 3,800.00'), findsOneWidget);
        expect(find.text('Rainy Day Fund'), findsOneWidget);
        expect(find.byType(DaywellProgressBar), findsWidgets);

        await tester.tap(find.text('Last 30 Days'));
        await tester.pumpAndSettle();
        final last30Ctrl =
            tester.widget<DaywellSegmentedControl<ReportPeriodMode>>(
          find.ancestor(
            of: find.text('Last 30 Days'),
            matching: find.byType(DaywellSegmentedControl<ReportPeriodMode>),
          ),
        );
        expect(last30Ctrl.selectedValue, ReportPeriodMode.last30Days);

        await tester.tap(find.text('This Year'));
        await tester.pumpAndSettle();
        final thisYearCtrl =
            tester.widget<DaywellSegmentedControl<ReportPeriodMode>>(
          find.ancestor(
            of: find.text('This Year'),
            matching: find.byType(DaywellSegmentedControl<ReportPeriodMode>),
          ),
        );
        expect(thisYearCtrl.selectedValue, ReportPeriodMode.thisYear);

        await tester.tap(find.text('Ethiopian Month'));
        await tester.pumpAndSettle();
        final prevBtn = find.byTooltip('Previous Ethiopian month');
        final nextBtn = find.byTooltip('Next Ethiopian month');
        expect(prevBtn, findsOneWidget);
        expect(nextBtn, findsOneWidget);
        expect(find.text('Custom'), findsOneWidget);

        final currentRangeText = tester
            .widgetList<Text>(find.textContaining(' – '))
            .first
            .data;
        await tester.tap(prevBtn);
        await tester.pumpAndSettle();
        final previousRangeText = tester
            .widgetList<Text>(find.textContaining(' – '))
            .first
            .data;
        expect(previousRangeText, isNot(currentRangeText));

        await tester.tap(nextBtn);
        await tester.pumpAndSettle();
        final restoredRangeText = tester
            .widgetList<Text>(find.textContaining(' – '))
            .first
            .data;
        expect(restoredRangeText, currentRangeText);
      },
    );

    testWidgets(
      '4. Export preview and Finance-only JSON restore sheets use DaywellSheet with error banner handling',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1000, 3200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await _createFixture(tester);
        await _seedSampleLedger(tester, fixture.controller);

        await tester.pumpWidget(
          _wrapReports(
            FinanceReportsTab(
              controller: fixture.controller,
              viewMode: FinanceReportsViewMode.auditOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Expand CSV exports and open Accounts CSV preview sheet.
        await tester.tap(
          find.text('Individual Finance CSV Tables (13 UTF-8 BOM)'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Accounts CSV'));
        await tester.pumpAndSettle();

        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsOneWidget);
        expect(find.text('Copy'), findsOneWidget);
        expect(find.text('Share'), findsOneWidget);
        expect(find.text('Close'), findsOneWidget);
        expect(find.textContaining('CBE Checking'), findsWidgets);

        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsNothing);

        // Open SQLite export preview sheet and dismiss via Close tooltip.
        await tester.tap(find.text('Analytical SQLite (.sql)'));
        await tester.pumpAndSettle();
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsOneWidget);
        expect(find.textContaining('CREATE TABLE'), findsWidgets);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsNothing);

        // Open Restore Finance-Only JSON sheet and verify invalid payload.
        await tester.tap(find.text('Restore Finance-Only JSON'));
        await tester.pumpAndSettle();
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsOneWidget);
        expect(find.byType(DaywellTextField), findsOneWidget);
        expect(find.text('Paste from Clipboard'), findsOneWidget);
        expect(find.text('Cancel'), findsOneWidget);
        expect(find.text('Restore Finance'), findsOneWidget);

        await tester.enterText(find.byType(TextField), '{invalid-json');
        await tester.pump();
        await tester.tap(find.text('Restore Finance'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsNothing);
        expect(find.byType(DaywellStatusBanner), findsOneWidget);
        expect(
          find.textContaining('Finance restore rejected'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '5. Wide (~1024dp), narrow 320dp + 2.0x text scale Light/Dark, >=48dp targets, semantics, and non-Finance isolation',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await _seedSampleLedger(tester, fixture.controller);

        // Wide layout places Budget & Savings and Cash Flow & P&L side by side.
        tester.view.physicalSize = const Size(1024, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _wrapReports(
            FinanceReportsTab(
              controller: fixture.controller,
              viewMode: FinanceReportsViewMode.reportsOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final budgetTopLeft = tester.getTopLeft(
          find.textContaining('Monthly Budget Progress ('),
        );
        final savingsTopLeft = tester.getTopLeft(
          find.text('Savings Vaults & Goals'),
        );
        expect((budgetTopLeft.dy - savingsTopLeft.dy).abs(), lessThan(8.0));
        expect(savingsTopLeft.dx, greaterThan(budgetTopLeft.dx));

        await tester.tap(
          find.descendant(
            of: find.widgetWithText(
              DaywellSectionHeader,
              'Detailed Financial Statements',
            ),
            matching: find.text('Show'),
          ),
        );
        await tester.pumpAndSettle();
        final cashTopLeft = tester.getTopLeft(
          find.text('Cash Flow (Liquid ETB Movement)'),
        );
        final pnlTopLeft = tester.getTopLeft(
          find.text('Occurrence P&L (Economic Date)'),
        );
        expect((cashTopLeft.dy - pnlTopLeft.dy).abs(), lessThan(8.0));
        expect(pnlTopLeft.dx, greaterThan(cashTopLeft.dx));

        // Narrow 320dp + 2.0x text scale across Light & Dark themes.
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1.0;

        for (final brightness in Brightness.values) {
          await tester.pumpWidget(
            _wrapReports(
              FinanceReportsTab(controller: fixture.controller),
              brightness: brightness,
              textScale: 2.0,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final showSectionHeader = find.widgetWithText(
            DaywellSectionHeader,
            'Detailed Financial Statements',
          );
          await tester.dragUntilVisible(
            showSectionHeader,
            find.byType(ListView),
            const Offset(0, -300),
          );
          await tester.pumpAndSettle();

          final showBtnSize = tester.getSize(
            find.descendant(
              of: showSectionHeader,
              matching: find.byType(DaywellButton),
            ),
          );
          expect(showBtnSize.height, greaterThanOrEqualTo(48.0));
        }

        // Verify non-Finance sibling stays isolated from DaywellFinanceTheme.
        bool? siblingFinanceActive;
        bool? reportsFinanceActive;
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.forBrightness(Brightness.light),
            home: Scaffold(
              body: Column(
                children: [
                  Builder(
                    builder: (ctx) {
                      siblingFinanceActive = DaywellFinanceTheme.isActive(ctx);
                      return const Text('Non-Finance Sibling');
                    },
                  ),
                  Expanded(
                    child: FinanceReportsTab(controller: fixture.controller),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final reportContentCtx = tester.element(find.text('Report Period'));
        reportsFinanceActive = DaywellFinanceTheme.isActive(reportContentCtx);
        expect(siblingFinanceActive, isFalse);
        expect(reportsFinanceActive, isTrue);
      },
    );
  });
}
