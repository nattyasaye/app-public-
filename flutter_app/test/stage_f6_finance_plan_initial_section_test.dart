import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_plan_tab.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

const Map<String, String> _kChipLabels = <String, String>{
  'all': 'All',
  'budgets': 'Budgets',
  'commitments': 'Bills',
  'recurring': 'Recurring',
  'savings': 'Savings',
};

const Map<String, String> _kSectionHeaders = <String, String>{
  'budgets': 'Monthly Category Budgets',
  'commitments': 'Commitments & Upcoming Bills',
  'recurring': 'Recurring Rules & Schedules',
  'savings': 'Savings Goals & Vaults',
};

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

void _useTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Widget _wrapPlan(Widget child) {
  return MaterialApp(
    theme: DaywellTheme.forBrightness(Brightness.light),
    home: Scaffold(body: child),
  );
}

void _expectSelectedSection(WidgetTester tester, String expectedId) {
  final control = tester.widget<DaywellSegmentedControl<String>>(
    find.byType(DaywellSegmentedControl<String>),
  );
  expect(
    control.selectedValue,
    expectedId,
    reason: 'Expected Plan segmented control selectedValue=$expectedId',
  );

  for (final entry in _kChipLabels.entries) {
    final segmentFinder = find.byKey(
      FinancePlanTab.sectionSegmentKey(entry.key),
    );
    expect(
      segmentFinder,
      findsOneWidget,
      reason: 'Expected segment "${entry.value}" (${entry.key}) present',
    );
    expect(
      find.descendant(of: segmentFinder, matching: find.text(entry.value)),
      findsOneWidget,
      reason: 'Expected segment label "${entry.value}"',
    );
  }

  for (final entry in _kSectionHeaders.entries) {
    final shouldShow = expectedId == 'all' || entry.key == expectedId;
    expect(
      find.text(entry.value),
      shouldShow ? findsOneWidget : findsNothing,
      reason: 'Expected section "${entry.value}" visible=$shouldShow',
    );
  }
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage F6 — FinancePlanTab initialSection', () {
    testWidgets('1. defaults to all when initialSection is omitted', (
      WidgetTester tester,
    ) async {
      _useTallViewport(tester);
      final fixture = await _createFixture(tester);

      await tester.pumpWidget(
        _wrapPlan(FinancePlanTab(controller: fixture.controller)),
      );

      _expectSelectedSection(tester, 'all');
    });

    testWidgets('2. selects the matching section for every valid value', (
      WidgetTester tester,
    ) async {
      _useTallViewport(tester);
      final fixture = await _createFixture(tester);

      for (final section in _kChipLabels.keys) {
        await tester.pumpWidget(
          _wrapPlan(
            FinancePlanTab(
              key: ValueKey<String>('plan_$section'),
              controller: fixture.controller,
              initialSection: section,
            ),
          ),
        );
        _expectSelectedSection(tester, section);
      }
    });

    testWidgets('3. safely falls back to all for unsupported values', (
      WidgetTester tester,
    ) async {
      _useTallViewport(tester);
      final fixture = await _createFixture(tester);

      for (final invalid in const <String>[
        'unknown',
        '',
        '   ',
        'plan',
        'debts',
      ]) {
        await tester.pumpWidget(
          _wrapPlan(
            FinancePlanTab(
              key: ValueKey<String>('plan_invalid_$invalid'),
              controller: fixture.controller,
              initialSection: invalid,
            ),
          ),
        );
        _expectSelectedSection(tester, 'all');
      }

      expect(FinancePlanTab.normalizeSection('  Budgets '), 'budgets');
      expect(FinancePlanTab.normalizeSection('DEBTS'), 'all');
    });

    testWidgets(
      '4. updates selected section on didUpdateWidget without resetting budget month',
      (WidgetTester tester) async {
        _useTallViewport(tester);
        final fixture = await _createFixture(tester);
        const planKey = ValueKey<String>('shared_plan_instance');

        await tester.pumpWidget(
          _wrapPlan(
            FinancePlanTab(
              key: planKey,
              controller: fixture.controller,
              initialSection: 'budgets',
            ),
          ),
        );
        _expectSelectedSection(tester, 'budgets');

        // Advance the local budget month by 1 to confirm unrelated state survives.
        final today = CalendarDate.today();
        final nextYear = today.month == 12 ? today.year + 1 : today.year;
        final nextMonth = today.month == 12 ? 1 : today.month + 1;
        final expectedMonthIso =
            '${nextYear.toString().padLeft(4, '0')}-${nextMonth.toString().padLeft(2, '0')}';

        await tester.tap(find.byTooltip('Next month'));
        await tester.pump();
        expect(find.text(expectedMonthIso), findsOneWidget);

        // Switch subsection in-place via updated initialSection.
        await tester.pumpWidget(
          _wrapPlan(
            FinancePlanTab(
              key: planKey,
              controller: fixture.controller,
              initialSection: 'savings',
            ),
          ),
        );
        _expectSelectedSection(tester, 'savings');

        // Switch back to budgets and confirm shifted month is preserved.
        await tester.pumpWidget(
          _wrapPlan(
            FinancePlanTab(
              key: planKey,
              controller: fixture.controller,
              initialSection: 'budgets',
            ),
          ),
        );
        _expectSelectedSection(tester, 'budgets');
        expect(find.text(expectedMonthIso), findsOneWidget);

        // Updating to an invalid section resets safely to all.
        await tester.pumpWidget(
          _wrapPlan(
            FinancePlanTab(
              key: planKey,
              controller: fixture.controller,
              initialSection: 'not_a_section',
            ),
          ),
        );
        _expectSelectedSection(tester, 'all');
      },
    );

    testWidgets(
      '5. filter chips still switch sections and survive unrelated rebuilds',
      (WidgetTester tester) async {
        _useTallViewport(tester);
        final fixture = await _createFixture(tester);
        const planKey = ValueKey<String>('interactive_plan');

        await tester.pumpWidget(
          _wrapPlan(
            FinancePlanTab(
              key: planKey,
              controller: fixture.controller,
              initialSection: 'budgets',
            ),
          ),
        );
        _expectSelectedSection(tester, 'budgets');

        await tester.tap(
          find.byKey(FinancePlanTab.sectionSegmentKey('recurring')),
        );
        await tester.pump();
        _expectSelectedSection(tester, 'recurring');

        // Rebuilding with the same initialSection keeps the user's chip choice.
        await tester.pumpWidget(
          _wrapPlan(
            FinancePlanTab(
              key: planKey,
              controller: fixture.controller,
              initialSection: 'budgets',
            ),
          ),
        );
        _expectSelectedSection(tester, 'recurring');
      },
    );

    testWidgets(
      '6. preserves compatibility for callers omitting initialSection',
      (WidgetTester tester) async {
        _useTallViewport(tester);
        final fixture = await _createFixture(tester);
        final widget = FinancePlanTab(controller: fixture.controller);

        expect(widget.initialSection, FinancePlanTab.defaultSection);
        await tester.pumpWidget(_wrapPlan(widget));
        _expectSelectedSection(tester, 'all');
      },
    );

    testWidgets(
      '7. Monthly Category Budgets use standardized overflow Edit/Delete menu and calm over-limit status',
      (WidgetTester tester) async {
        _useTallViewport(tester);
        final fixture = await _createFixture(tester);
        final today = CalendarDate.today();
        final monthIso =
            '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}';

        await tester.runAsync(() async {
          await fixture.controller.completeSetup([
            AccountModel(
              id: 'acc-plan-cash',
              name: 'Cash',
              type: AccountType.asset,
              subType: AccountSubType.cash,
              currencyCode: 'ETB',
              openingBalanceCents: 200000,
              openingBalanceDate: today.toIsoString(),
            ),
          ]);
          final expenseCat = fixture.controller.state.activeCategories
              .firstWhere((c) => c.type == 'expense');
          await fixture.controller.upsertBudget(
            BudgetModel(
              id: 'budget-stage1b',
              categoryId: expenseCat.id,
              monthIso: monthIso,
              limitCents: 10000,
            ),
          );
          await fixture.controller.recordDirectExpense(
            amountCents: 12500,
            accountId: 'acc-plan-cash',
            categoryId: expenseCat.id,
            date: today,
            description: 'Over-limit sample expense',
          );
        });

        await tester.pumpWidget(
          _wrapPlan(
            FinancePlanTab(
              controller: fixture.controller,
              initialSection: 'budgets',
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Calm Finance: exceeded budget uses warning tone, not error tone.
        final progressBar = tester.widget<DaywellProgressBar>(
          find.byType(DaywellProgressBar).first,
        );
        expect(progressBar.tone, DaywellStatusTone.warning);
        expect(find.textContaining('over limit'), findsOneWidget);

        // Standardized overflow menu replaces raw Edit/Delete icon buttons.
        expect(find.byTooltip('Edit budget'), findsNothing);
        expect(find.byTooltip('Delete budget'), findsNothing);
        final overflowBtn = find.byKey(
          const ValueKey<String>('plan_budget_more_budget-stage1b'),
        );
        expect(overflowBtn, findsOneWidget);

        // Edit via overflow menu opens Save Budget sheet.
        await tester.tap(overflowBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit'));
        await tester.pumpAndSettle();
        expect(find.text('Save Budget'), findsOneWidget);
        Navigator.of(tester.element(find.text('Save Budget'))).pop();
        await tester.pumpAndSettle();

        // Delete via overflow menu opens confirmation dialog and deletes on confirm.
        await tester.tap(overflowBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        expect(find.text('Delete Budget?'), findsOneWidget);

        final confirmDeleteBtn = find.descendant(
          of: find.byType(DaywellConfirmationDialog),
          matching: find.widgetWithText(DaywellButton, 'Delete'),
        );
        await tester.ensureVisible(confirmDeleteBtn);
        await tester.tap(confirmDeleteBtn);
        final watch = Stopwatch()..start();
        while (fixture.controller.state.budgets.isNotEmpty) {
          if (watch.elapsed > const Duration(seconds: 10)) {
            fail('Timed out waiting for budget deletion to complete.');
          }
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
        }
        await tester.pumpAndSettle();
        expect(fixture.controller.state.budgets, isEmpty);
      },
    );
  });
}
