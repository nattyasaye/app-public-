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
    await controller.completeSetup([
      AccountModel(
        id: 'acc-cbe',
        name: 'CBE Bank',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 300000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
    await controller.recordDirectExpense(
      accountId: 'acc-cbe',
      categoryId: 'cat-food',
      amountCents: 15000,
      date: CalendarDate(year: 2026, month: 11, day: 10),
      description: 'Report Fixture Expense',
    );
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

void _useTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Widget _wrapTab(Widget child, {double? height}) {
  return MaterialApp(
    theme: DaywellTheme.forBrightness(Brightness.light),
    home: Scaffold(
      body: height == null ? child : SizedBox(height: height, child: child),
    ),
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage F8B — FinanceReportsTab viewMode', () {
    testWidgets(
      '1–4. defaults to all mode with collapsed statements and expanded audit/exports',
      (WidgetTester tester) async {
        _useTallViewport(tester);
        final fixture = await _createFixture(tester);
        final tab = FinanceReportsTab(controller: fixture.controller);
        expect(tab.viewMode, FinanceReportsViewMode.all);

        await tester.pumpWidget(_wrapTab(tab));
        await tester.pumpAndSettle();

        expect(find.text('Report Period'), findsOneWidget);
        expect(find.text('Income vs. Expenses'), findsOneWidget);
        expect(find.text('Category Expense Breakdown'), findsOneWidget);
        expect(
          find.textContaining('Monthly Budget Progress ('),
          findsOneWidget,
        );
        expect(find.text('Savings Vaults & Goals'), findsOneWidget);
        expect(find.text('Detailed Financial Statements'), findsOneWidget);
        // Collapsed by default.
        expect(find.text('Balance Sheet Snapshot (ETB)'), findsNothing);
        expect(find.text('Account Balances (ETB)'), findsNothing);

        // Expanded by default.
        expect(find.text('Diagnostics & Data Exports'), findsOneWidget);
        expect(find.text('Ledger Integrity & v7 Audit'), findsOneWidget);
        expect(find.text('Finance-Only Portability (JSON)'), findsOneWidget);
        expect(find.text('Analytical SQLite (.sql)'), findsOneWidget);
        expect(
          find.text('Individual Finance CSV Tables (13 UTF-8 BOM)'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '5 & 6. reportsOnly displays report sections and excludes audit and exports',
      (WidgetTester tester) async {
        _useTallViewport(tester);
        final fixture = await _createFixture(tester);

        await tester.pumpWidget(
          _wrapTab(
            FinanceReportsTab(
              controller: fixture.controller,
              viewMode: FinanceReportsViewMode.reportsOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Report Period'), findsOneWidget);
        expect(find.text('Income vs. Expenses'), findsOneWidget);
        expect(find.text('Category Expense Breakdown'), findsOneWidget);
        expect(
          find.textContaining('Monthly Budget Progress ('),
          findsOneWidget,
        );
        expect(find.text('Savings Vaults & Goals'), findsOneWidget);
        expect(find.text('Detailed Financial Statements'), findsOneWidget);
        expect(find.text('Balance Sheet Snapshot (ETB)'), findsNothing);

        // Expand statements via existing toggle.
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
        expect(find.text('Balance Sheet Snapshot (ETB)'), findsOneWidget);
        expect(find.text('Account Balances (ETB)'), findsOneWidget);

        // Audit and export controls excluded.
        expect(find.text('Diagnostics & Data Exports'), findsNothing);
        expect(find.text('Ledger Integrity & v7 Audit'), findsNothing);
        expect(find.text('Finance-Only Portability (JSON)'), findsNothing);
        expect(find.text('Analytical SQLite (.sql)'), findsNothing);
        expect(
          find.text('Individual Finance CSV Tables (13 UTF-8 BOM)'),
          findsNothing,
        );
      },
    );

    testWidgets(
      '7–9. auditOnly renders audit and export tools directly, excludes reports, and runs Refresh Audit',
      (WidgetTester tester) async {
        _useTallViewport(tester);
        final fixture = await _createFixture(tester);

        await tester.pumpWidget(
          _wrapTab(
            FinanceReportsTab(
              controller: fixture.controller,
              viewMode: FinanceReportsViewMode.auditOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Direct display without parent Hide/Show header.
        expect(find.text('Diagnostics & Data Exports'), findsNothing);
        expect(find.text('Ledger Integrity & v7 Audit'), findsOneWidget);
        expect(find.text('Refresh Audit'), findsOneWidget);
        expect(find.text('Finance-Only Portability (JSON)'), findsOneWidget);
        expect(find.text('Export Finance-Only JSON'), findsOneWidget);
        expect(find.text('Restore Finance-Only JSON'), findsOneWidget);
        expect(find.text('Analytical SQLite (.sql)'), findsOneWidget);
        expect(
          find.text('Individual Finance CSV Tables (13 UTF-8 BOM)'),
          findsOneWidget,
        );

        // Period-based report sections excluded.
        expect(find.text('Report Period'), findsNothing);
        expect(find.text('Income vs. Expenses'), findsNothing);
        expect(find.text('Category Expense Breakdown'), findsNothing);
        expect(find.textContaining('Monthly Budget Progress ('), findsNothing);
        expect(find.text('Savings Vaults & Goals'), findsNothing);
        expect(find.text('Detailed Financial Statements'), findsNothing);

        // Refresh Audit triggers cleanly.
        await tester.tap(find.text('Refresh Audit'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '10. switching modes on the same instance preserves period and statement expansion state',
      (WidgetTester tester) async {
        _useTallViewport(tester);
        final fixture = await _createFixture(tester);
        const reportsKey = ValueKey<String>('shared_reports_tab');

        await tester.pumpWidget(
          _wrapTab(
            FinanceReportsTab(
              key: reportsKey,
              controller: fixture.controller,
              viewMode: FinanceReportsViewMode.reportsOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: find.byType(DaywellSegmentedControl<ReportPeriodMode>).first,
            matching: find.text('Last 30 Days'),
          ),
        );
        await tester.pumpAndSettle();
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
        expect(find.text('Balance Sheet Snapshot (ETB)'), findsOneWidget);

        // Switch to auditOnly on the same keyed instance.
        await tester.pumpWidget(
          _wrapTab(
            FinanceReportsTab(
              key: reportsKey,
              controller: fixture.controller,
              viewMode: FinanceReportsViewMode.auditOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Ledger Integrity & v7 Audit'), findsOneWidget);

        // Switch back to reportsOnly and verify local state survived.
        await tester.pumpWidget(
          _wrapTab(
            FinanceReportsTab(
              key: reportsKey,
              controller: fixture.controller,
              viewMode: FinanceReportsViewMode.reportsOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final last30Control =
            tester.widget<DaywellSegmentedControl<ReportPeriodMode>>(
          find.ancestor(
            of: find.text('Last 30 Days'),
            matching: find.byType(DaywellSegmentedControl<ReportPeriodMode>),
          ),
        );
        expect(last30Control.selectedValue, ReportPeriodMode.last30Days);
        expect(find.text('Balance Sheet Snapshot (ETB)'), findsOneWidget);
      },
    );

    testWidgets(
      '11. auditOnly remains visible even after collapsing Diagnostics & Data Exports in all mode',
      (WidgetTester tester) async {
        _useTallViewport(tester);
        final fixture = await _createFixture(tester);
        const reportsKey = ValueKey<String>('toggle_audit_reports_tab');

        await tester.pumpWidget(
          _wrapTab(
            FinanceReportsTab(
              key: reportsKey,
              controller: fixture.controller,
              viewMode: FinanceReportsViewMode.all,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: find.widgetWithText(
              DaywellSectionHeader,
              'Diagnostics & Data Exports',
            ),
            matching: find.text('Hide'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Ledger Integrity & v7 Audit'), findsNothing);

        await tester.pumpWidget(
          _wrapTab(
            FinanceReportsTab(
              key: reportsKey,
              controller: fixture.controller,
              viewMode: FinanceReportsViewMode.auditOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Ledger Integrity & v7 Audit'), findsOneWidget);
        expect(find.text('Finance-Only Portability (JSON)'), findsOneWidget);
      },
    );

    testWidgets(
      '12. resets scroll offset via mode-keyed ListView when switching between scoped modes',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        const reportsKey = ValueKey<String>('scroll_reports_tab');

        await tester.pumpWidget(
          _wrapTab(
            FinanceReportsTab(
              key: reportsKey,
              controller: fixture.controller,
              viewMode: FinanceReportsViewMode.reportsOnly,
            ),
            height: 360.0,
          ),
        );
        await tester.pumpAndSettle();

        await tester.drag(find.byType(ListView), const Offset(0, -300));
        await tester.pumpAndSettle();
        final reportsScroll = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        expect(reportsScroll.position.pixels, greaterThan(0.0));

        await tester.pumpWidget(
          _wrapTab(
            FinanceReportsTab(
              key: reportsKey,
              controller: fixture.controller,
              viewMode: FinanceReportsViewMode.auditOnly,
            ),
            height: 360.0,
          ),
        );
        await tester.pumpAndSettle();
        final auditScroll = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        expect(auditScroll.position.pixels, 0.0);
      },
    );
  });
}
