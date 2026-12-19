import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_more_tab.dart';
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
        openingBalanceCents: 200000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
    await controller.addCategory(
      TransactionCategoryModel(
        id: 'cat-custom-books',
        name: 'Books Custom',
        type: 'expense',
        colorHex: '#3B82F6',
      ),
    );
    await controller.addCategory(
      TransactionCategoryModel(
        id: 'cat-custom-freelance',
        name: 'Freelance Custom',
        type: 'income',
        colorHex: '#10B981',
      ),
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
  tester.view.physicalSize = const Size(1000, 2200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Widget _wrapTab(Widget child) {
  return MaterialApp(
    theme: DaywellTheme.forBrightness(Brightness.light),
    home: Scaffold(body: child),
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage F9C — FinanceMoreTab categoriesOnly mode', () {
    testWidgets(
      '1 & 2. default combined mode and balanceCheckOnly remain intact',
      (WidgetTester tester) async {
        _useTallViewport(tester);
        final fixture = await _createFixture(tester);

        await tester.pumpWidget(
          _wrapTab(FinanceMoreTab(controller: fixture.controller)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Planning: Budgets, Bills & Goals'), findsOneWidget);
        expect(find.text('Balance Check & Reconciliation'), findsOneWidget);
        expect(find.textContaining('Categories ('), findsOneWidget);
        expect(find.text('Advanced Tools & Setup'), findsOneWidget);
        expect(find.text('Expense Categories'), findsNothing);

        await tester.pumpWidget(
          _wrapTab(
            FinanceMoreTab(
              controller: fixture.controller,
              viewMode: FinanceMoreViewMode.balanceCheckOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Balance Check & Reconciliation'), findsOneWidget);
        expect(find.textContaining('Categories ('), findsNothing);
        expect(find.text('Planning: Budgets, Bills & Goals'), findsNothing);
      },
    );

    testWidgets(
      '3–6 & 14. categoriesOnly displays expanded immediately without collapse chrome, omits other sections, uses mode ListView key, and filters Expense/Income',
      (WidgetTester tester) async {
        _useTallViewport(tester);
        final fixture = await _createFixture(tester);
        const sharedKey = ValueKey<String>('shared_more_tab');

        // Start in combined mode with Categories collapsed.
        await tester.pumpWidget(
          _wrapTab(
            FinanceMoreTab(
              key: sharedKey,
              controller: fixture.controller,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Books Custom'), findsNothing);

        // Switch to categoriesOnly: immediately expanded.
        await tester.pumpWidget(
          _wrapTab(
            FinanceMoreTab(
              key: sharedKey,
              controller: fixture.controller,
              viewMode: FinanceMoreViewMode.categoriesOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(
            const ValueKey<FinanceMoreViewMode>(
              FinanceMoreViewMode.categoriesOnly,
            ),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Categories ('), findsOneWidget);
        expect(find.text('+ Add Category'), findsOneWidget);
        expect(find.text('Expense Categories'), findsOneWidget);
        expect(find.text('Income Categories'), findsOneWidget);
        expect(find.text('Books Custom'), findsOneWidget);
        expect(find.text('Freelance Custom'), findsNothing);

        // No collapse chevron or header InkWell.
        expect(find.byIcon(Icons.expand_more), findsNothing);
        expect(find.byIcon(Icons.expand_less), findsNothing);
        expect(
          find.ancestor(
            of: find.textContaining('Categories ('),
            matching: find.byType(InkWell),
          ),
          findsNothing,
        );

        // Other four More sections are absent.
        expect(
          find.text('Review and import bank or Telebirr SMS alerts safely'),
          findsNothing,
        );
        expect(find.text('Planning: Budgets, Bills & Goals'), findsNothing);
        expect(find.text('Balance Check & Reconciliation'), findsNothing);
        expect(find.text('Advanced Tools & Setup'), findsNothing);

        // Toggle to Income Categories.
        await tester.tap(
          find.descendant(
            of: find.byType(DaywellSegmentedControl<String>),
            matching: find.text('Income Categories'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Freelance Custom'), findsOneWidget);
        expect(find.text('Books Custom'), findsNothing);
      },
    );

    testWidgets(
      '7. preserves _categoryTabType across in-place transition from all to categoriesOnly',
      (WidgetTester tester) async {
        _useTallViewport(tester);
        final fixture = await _createFixture(tester);
        const sharedKey = ValueKey<String>('preserve_type_more_tab');

        await tester.pumpWidget(
          _wrapTab(
            FinanceMoreTab(
              key: sharedKey,
              controller: fixture.controller,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.textContaining('Categories ('));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(DaywellSegmentedControl<String>),
            matching: find.text('Income Categories'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Freelance Custom'), findsOneWidget);

        await tester.pumpWidget(
          _wrapTab(
            FinanceMoreTab(
              key: sharedKey,
              controller: fixture.controller,
              viewMode: FinanceMoreViewMode.categoriesOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final categoryControl =
            tester.widget<DaywellSegmentedControl<String>>(
          find.byType(DaywellSegmentedControl<String>),
        );
        expect(categoryControl.selectedValue, 'income');
        expect(find.text('Freelance Custom'), findsOneWidget);
        expect(find.text('Books Custom'), findsNothing);
      },
    );

    testWidgets(
      '8–12. supports create, edit, archive/restore, default delete protection, and confirmed non-default deletion',
      (WidgetTester tester) async {
        _useTallViewport(tester);
        final fixture = await _createFixture(tester);

        await tester.pumpWidget(
          _wrapTab(
            FinanceMoreTab(
              controller: fixture.controller,
              viewMode: FinanceMoreViewMode.categoriesOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 11. Default category cannot be deleted.
        final defaultExpense = fixture.controller.state.categories
            .firstWhere((c) => c.type == 'expense' && c.isDefault);
        final defaultTile = find.ancestor(
          of: find.text(defaultExpense.name),
          matching: find.byType(DaywellListRow),
        );
        expect(
          find.descendant(
            of: defaultTile,
            matching: find.byTooltip('Delete category'),
          ),
          findsNothing,
        );

        // 8. Create a new category.
        await tester.tap(find.text('+ Add Category'));
        await tester.pumpAndSettle();
        expect(find.text('New Category'), findsOneWidget);
        await tester.enterText(
          find.descendant(
            of: find.byType(DaywellTextField),
            matching: find.byType(TextField),
          ),
          'Gym Pass',
        );
        await tester.tap(find.text('Create Category'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Gym Pass'), findsOneWidget);

        // 9. Edit existing category.
        final booksTile = find.ancestor(
          of: find.text('Books Custom'),
          matching: find.byType(DaywellListRow),
        );
        await tester.tap(
          find.descendant(
            of: booksTile,
            matching: find.byTooltip('Edit category'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Edit Category'), findsOneWidget);
        await tester.enterText(
          find.descendant(
            of: find.byType(DaywellTextField),
            matching: find.byType(TextField),
          ),
          'Books Updated',
        );
        await tester.tap(find.text('Save Changes'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Books Updated'), findsOneWidget);

        // 10. Archive and restore toggle.
        final updatedTile = find.ancestor(
          of: find.text('Books Updated'),
          matching: find.byType(DaywellListRow),
        );
        await tester.tap(
          find.descendant(
            of: updatedTile,
            matching: find.byTooltip('Archive'),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: updatedTile,
            matching: find.byTooltip('Restore'),
          ),
          findsOneWidget,
        );
        await tester.tap(
          find.descendant(
            of: updatedTile,
            matching: find.byTooltip('Restore'),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: updatedTile,
            matching: find.byTooltip('Archive'),
          ),
          findsOneWidget,
        );

        // 12. Deleting a non-default category requires confirmation.
        await tester.tap(
          find.descendant(
            of: updatedTile,
            matching: find.byTooltip('Delete category'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Delete Category?'), findsOneWidget);
        await tester.tap(find.text('Delete'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Books Updated'), findsNothing);
      },
    );

    testWidgets(
      '13. unsaved editor changes still prompt confirmation on dismissal',
      (WidgetTester tester) async {
        _useTallViewport(tester);
        final fixture = await _createFixture(tester);

        await tester.pumpWidget(
          _wrapTab(
            FinanceMoreTab(
              controller: fixture.controller,
              viewMode: FinanceMoreViewMode.categoriesOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('+ Add Category'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(DaywellTextField),
            matching: find.byType(TextField),
          ),
          'Unsaved Draft',
        );
        await tester.pump();

        await Navigator.of(tester.element(find.text('New Category')))
            .maybePop();
        await tester.pumpAndSettle();

        expect(find.text('Discard Category?'), findsOneWidget);
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        expect(find.text('New Category'), findsNothing);
        expect(find.text('Unsaved Draft'), findsNothing);
      },
    );
  });
}
