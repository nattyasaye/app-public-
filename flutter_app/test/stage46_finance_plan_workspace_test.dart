import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_plan_tab.dart';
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

Widget _wrapPlan(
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

  group('Stage 4.6 — Finance Plan Workspace UI Migration', () {
    testWidgets(
      '1. Uses DaywellSegmentedControl, FinanceThemeScope, grouped surfaces, and zero legacy Material widgets',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1000, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await _createFixture(tester);
        await tester.pumpWidget(
          _wrapPlan(FinancePlanTab(controller: fixture.controller)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(DaywellSegmentedControl<String>), findsOneWidget);
        expect(find.byType(ChoiceChip), findsNothing);
        expect(find.byType(ListTile), findsNothing);
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byType(ElevatedButton), findsNothing);
        // DaywellButton.finance uses FilledButton internally for filled/tinted/
        // gray variants; assert zero standalone FilledButtons outside it.
        final allFilledButtons = find.byType(FilledButton);
        final wrappedFilledButtons = find.descendant(
          of: find.byType(DaywellButton),
          matching: find.byType(FilledButton),
        );
        expect(
          wrappedFilledButtons.evaluate().length,
          allFilledButtons.evaluate().length,
        );
        expect(find.byType(FinanceThemeScope), findsOneWidget);
        expect(find.text('Safe Harbor Planning Horizon'), findsOneWidget);
        expect(find.text('Monthly Category Budgets'), findsOneWidget);
        expect(find.text('Commitments & Upcoming Bills'), findsOneWidget);
        expect(find.text('Recurring Rules & Schedules'), findsOneWidget);
        expect(find.text('Savings Goals & Vaults'), findsOneWidget);
      },
    );

    testWidgets(
      '2. Budgets show remaining, rollover, warning over-limit, exclude transfers, and guard unsaved sheet edits',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1000, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await _createFixture(tester);
        final today = CalendarDate.today();
        final monthIso =
            '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}';

        await tester.runAsync(() async {
          await fixture.controller.completeSetup([
            AccountModel(
              id: 'acc-plan-cbe',
              name: 'CBE Main',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              currencyCode: 'ETB',
              openingBalanceCents: 500000,
              openingBalanceDate: today.toIsoString(),
            ),
            AccountModel(
              id: 'acc-plan-cash',
              name: 'Wallet Cash',
              type: AccountType.asset,
              subType: AccountSubType.cash,
              currencyCode: 'ETB',
              openingBalanceCents: 100000,
              openingBalanceDate: today.toIsoString(),
            ),
          ]);
          final expenseCats = fixture.controller.state.activeCategories
              .where((c) => c.type == 'expense')
              .toList();
          final catA = expenseCats.first;
          final catB =
              expenseCats.length > 1 ? expenseCats[1] : expenseCats.first;

          await fixture.controller.upsertBudget(
            BudgetModel(
              id: 'bud-under',
              categoryId: catA.id,
              monthIso: monthIso,
              limitCents: 50000,
              rolloverEnabled: true,
            ),
          );
          if (catB.id != catA.id) {
            await fixture.controller.upsertBudget(
              BudgetModel(
                id: 'bud-over',
                categoryId: catB.id,
                monthIso: monthIso,
                limitCents: 10000,
              ),
            );
            await fixture.controller.recordDirectExpense(
              amountCents: 12000,
              accountId: 'acc-plan-cbe',
              categoryId: catB.id,
              date: today,
              description: 'Over budget spend',
            );
          }
          await fixture.controller.recordDirectExpense(
            amountCents: 15000,
            accountId: 'acc-plan-cbe',
            categoryId: catA.id,
            date: today,
            description: 'Under budget spend',
          );
          // Internal transfer must not inflate category budget spend.
          await fixture.controller.recordTransfer(
            fromAssetAccountId: 'acc-plan-cbe',
            toAssetAccountId: 'acc-plan-cash',
            amountCents: 20000,
            date: today.toIsoString(),
            description: 'ATM withdrawal',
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

        expect(find.byType(DaywellGroupedSection), findsOneWidget);
        expect(find.text('Rollover'), findsOneWidget);
        expect(find.textContaining('350.00 ETB remaining'), findsOneWidget);
        expect(find.textContaining('over limit'), findsOneWidget);
        final bars = tester
            .widgetList<DaywellProgressBar>(find.byType(DaywellProgressBar))
            .toList();
        expect(bars.any((b) => b.tone == DaywellStatusTone.warning), isTrue);

        // Open Edit budget sheet -> modify -> Close triggers unsaved guard.
        await tester.tap(
          find.byKey(const ValueKey<String>('plan_budget_more_bud-under')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit'));
        await tester.pumpAndSettle();

        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsOneWidget);
        await tester.enterText(find.byType(TextFormField).first, '650.00');
        await tester.pump();
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        expect(find.byType(DaywellUnsavedChangesDialog), findsOneWidget);
        expect(find.text('Discard Budget Changes?'), findsOneWidget);
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsNothing);
      },
    );

    testWidgets(
      '3. Bills & Commitments render Due/Overdue/Paid states, metadata, tabular amounts, and sheet-based Link Account (no AlertDialog)',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1000, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await _createFixture(tester);
        final today = CalendarDate.today();

        await tester.runAsync(() async {
          await fixture.controller.completeSetup([
            AccountModel(
              id: 'acc-bill-cbe',
              name: 'CBE Bills',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              currencyCode: 'ETB',
              openingBalanceCents: 300000,
              openingBalanceDate: today.toIsoString(),
            ),
          ]);
          await fixture.controller.addCommitment(
            CommitmentModel(
              id: 'com-overdue',
              title: 'Internet Bill',
              amountCents: 85000,
              dueDate: today.addDays(-3),
              linkedAccountId: 'acc-bill-cbe',
            ),
          );
          await fixture.controller.addCommitment(
            CommitmentModel(
              id: 'com-upcoming',
              title: 'Water Bill',
              amountCents: 25000,
              dueDate: today.addDays(4),
              linkedAccountId: 'acc-bill-cbe',
            ),
          );
          await fixture.controller.addCommitment(
            CommitmentModel(
              id: 'com-paid',
              title: 'Paid Electricity',
              amountCents: 15000,
              dueDate: today.addDays(-1),
              isPaid: true,
              linkedAccountId: 'acc-bill-cbe',
            ),
          );
          await fixture.controller.addCommitment(
            CommitmentModel(
              id: 'com-unlinked',
              title: 'Unlinked Phone Bill',
              amountCents: 12000,
              dueDate: today.addDays(2),
            ),
          );
        });

        await tester.pumpWidget(
          _wrapPlan(
            FinancePlanTab(
              controller: fixture.controller,
              initialSection: 'commitments',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Overdue'), findsOneWidget);
        expect(find.text('Due'), findsWidgets);
        expect(find.text('Paid'), findsOneWidget);
        expect(find.text('Account Needed'), findsOneWidget);
        expect(find.textContaining('CBE Bills'), findsWidgets);
        expect(find.byType(FinanceAmountText), findsWidgets);

        // Link ETB Account opens showDaywellSheet, NOT AlertDialog.
        await tester.tap(
          find.widgetWithText(DaywellButton, 'Link ETB Account'),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsOneWidget);
        expect(find.text('Link Account'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Mark Paid sheet opens cleanly via showDaywellSheet.
        await tester.tap(find.widgetWithText(DaywellButton, 'Mark Paid').first);
        await tester.pumpAndSettle();
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsOneWidget);
        expect(find.text('Post Payment & Mark Paid'), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      '4. Recurring Rules display cadence, Active/Paused status, associations, and dirty-guarded edit sheet',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1000, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await _createFixture(tester);
        final today = CalendarDate.today();

        await tester.runAsync(() async {
          await fixture.controller.completeSetup([
            AccountModel(
              id: 'acc-rec-bank',
              name: 'Telebirr Main',
              type: AccountType.asset,
              subType: AccountSubType.mobileMoney,
              currencyCode: 'ETB',
              openingBalanceCents: 200000,
              openingBalanceDate: today.toIsoString(),
            ),
          ]);
          final cat = fixture.controller.state.activeCategories
              .firstWhere((c) => c.type == 'expense');
          await fixture.controller.upsertRecurringRule(
            RecurringRuleModel(
              id: 'rec-active',
              title: 'Cloud Storage',
              ruleType: RecurringRuleType.expense,
              amountCents: 35000,
              frequency: RecurrenceFrequency.monthly,
              interval: 2,
              startDate: today,
              nextOccurrenceDate: today.addDays(10),
              accountId: 'acc-rec-bank',
              categoryId: cat.id,
              autoPost: true,
              isActive: true,
            ),
          );
        });

        await tester.pumpWidget(
          _wrapPlan(
            FinancePlanTab(
              controller: fixture.controller,
              initialSection: 'recurring',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Process Due Schedules'), findsOneWidget);
        expect(find.text('Active'), findsOneWidget);
        expect(find.textContaining('Every 2 monthly'), findsOneWidget);
        expect(find.textContaining('Auto-post'), findsOneWidget);
        expect(find.textContaining('Telebirr Main'), findsOneWidget);

        // Toggle Pause -> Paused badge appears after async Drift persistence.
        await tester.tap(find.widgetWithText(DaywellButton, 'Pause'));
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (fixture.controller.state.recurringRules
              .any((r) => r.id == 'rec-active' && !r.isActive)) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        await tester.pumpAndSettle();
        expect(
          find.text('Paused'),
          findsOneWidget,
          reason: 'error=${fixture.controller.state.errorMessage}',
        );
        expect(find.widgetWithText(DaywellButton, 'Resume'), findsOneWidget);

        // Open Edit sheet -> change title -> Close triggers unsaved guard.
        await tester.tap(find.byTooltip('Schedule actions'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit'));
        await tester.pumpAndSettle();
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsOneWidget);
        await tester.enterText(
          find.byType(TextFormField).first,
          'Cloud Storage Plus',
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Discard Rule Changes?'), findsOneWidget);
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      '5. Savings Goals show remaining, Completed badge, Vault vs Virtual Reserve, and segmented Fund/Withdraw sheet',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1000, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await _createFixture(tester);
        final today = CalendarDate.today();

        await tester.runAsync(() async {
          await fixture.controller.completeSetup([
            AccountModel(
              id: 'acc-sav-liquid',
              name: 'Checking ETB',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              currencyCode: 'ETB',
              openingBalanceCents: 400000,
              openingBalanceDate: today.toIsoString(),
            ),
            AccountModel(
              id: 'acc-sav-vault',
              name: 'Emergency Vault',
              type: AccountType.asset,
              subType: AccountSubType.savingsVault,
              currencyCode: 'ETB',
              openingBalanceCents: 100000,
              openingBalanceDate: today.toIsoString(),
            ),
          ]);
          await fixture.controller.addSavingsGoal(
            SavingsGoalModel(
              id: 'sav-virtual',
              title: 'Laptop Reserve',
              targetCents: 200000,
              currentAllocatedCents: 50000,
            ),
          );
          await fixture.controller.addSavingsGoal(
            SavingsGoalModel(
              id: 'sav-vault',
              title: 'Emergency Fund',
              targetCents: 100000,
              linkedAccountId: 'acc-sav-vault',
            ),
          );
        });

        await tester.pumpWidget(
          _wrapPlan(
            FinancePlanTab(
              controller: fixture.controller,
              initialSection: 'savings',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Virtual Reserve'), findsOneWidget);
        expect(find.text('Vault: Emergency Vault'), findsOneWidget);
        expect(find.text('Completed'), findsOneWidget);
        expect(find.text('Goal reached'), findsOneWidget);
        expect(find.textContaining('1,500.00 ETB remaining'), findsOneWidget);

        // Fund / Withdraw opens showDaywellSheet with DaywellSegmentedControl<bool>.
        await tester.tap(
          find.widgetWithText(DaywellButton, 'Fund / Withdraw').first,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsOneWidget);
        expect(find.byType(DaywellSegmentedControl<bool>), findsOneWidget);
        expect(find.byType(ChoiceChip), findsNothing);
        expect(find.text('Fund / Deposit'), findsOneWidget);
        expect(find.text('Withdraw / Release'), findsOneWidget);

        await tester.tap(find.text('Withdraw / Release'));
        await tester.pump();
        expect(find.widgetWithText(DaywellButton, 'Withdraw'), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      '6. Remains overflow-free at 320dp 2.0x text scale, wide 1024dp, Light & Dark modes, and preserves non-Finance theme',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        final today = CalendarDate.today();
        final monthIso =
            '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}';

        await tester.runAsync(() async {
          await fixture.controller.completeSetup([
            AccountModel(
              id: 'acc-resp',
              name: 'Primary Bank',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              currencyCode: 'ETB',
              openingBalanceCents: 250000,
              openingBalanceDate: today.toIsoString(),
            ),
          ]);
          final cat = fixture.controller.state.activeCategories
              .firstWhere((c) => c.type == 'expense');
          await fixture.controller.upsertBudget(
            BudgetModel(
              id: 'bud-resp',
              categoryId: cat.id,
              monthIso: monthIso,
              limitCents: 100000,
            ),
          );
          await fixture.controller.addCommitment(
            CommitmentModel(
              id: 'com-resp',
              title: 'Apartment Rent',
              amountCents: 120000,
              dueDate: today.addDays(5),
              linkedAccountId: 'acc-resp',
            ),
          );
          await fixture.controller.addSavingsGoal(
            SavingsGoalModel(
              id: 'sav-resp',
              title: 'Travel Fund',
              targetCents: 300000,
              currentAllocatedCents: 60000,
            ),
          );
        });

        for (final config in const <(Size, double, Brightness)>[
          (Size(320, 900), 2.0, Brightness.light),
          (Size(320, 900), 2.0, Brightness.dark),
          (Size(1024, 900), 1.0, Brightness.light),
        ]) {
          tester.view.physicalSize = config.$1;
          tester.view.devicePixelRatio = 1.0;
          await tester.pumpWidget(
            _wrapPlan(
              FinancePlanTab(controller: fixture.controller),
              brightness: config.$3,
              textScale: config.$2,
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'Expected zero layout exceptions for $config',
          );
        }

        // Verify tabular figures on rendered FinanceAmountText.
        final amountTextWidget = tester.widget<Text>(
          find.descendant(
            of: find.byType(FinanceAmountText).first,
            matching: find.byType(Text),
          ),
        );
        expect(
          amountTextWidget.style?.fontFeatures
              ?.contains(const FontFeature.tabularFigures()),
          isTrue,
        );

        // Non-Finance sibling theme remains unaffected.
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Builder(
              builder: (context) => Text(
                'Non-Finance',
                key: const ValueKey<String>('non_finance_probe'),
                style: TextStyle(
                  color: DaywellFinanceTheme.isActive(context)
                      ? context.daywellColors.warning
                      : context.daywellColors.textPrimary,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          DaywellFinanceTheme.isActive(
            tester.element(
              find.byKey(const ValueKey<String>('non_finance_probe')),
            ),
          ),
          isFalse,
        );

        tester.view.reset();
      },
    );
  });
}
