import 'dart:async' show unawaited;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_composer_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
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
  double bottomPadding = 0.0,
  bool disableAnimations = false,
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    darkTheme: DaywellTheme.dark,
    themeMode: themeMode,
    builder: (BuildContext context, Widget? widget) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(
          textScaler: TextScaler.linear(textScale),
          padding: data.padding.copyWith(bottom: bottomPadding),
          viewPadding: data.viewPadding.copyWith(bottom: bottomPadding),
          disableAnimations: disableAnimations,
        ),
        child: widget!,
      );
    },
    home: Scaffold(
      body: FinanceThemeScope(child: child),
    ),
  );
}

Future<({AppDatabase db, FinanceController controller})> _createFixture(
  WidgetTester tester, {
  bool seedEntries = true,
  int extraExpenseCount = 0,
}) async {
  configureSqliteForHostTests();
  final db = AppDatabase(NativeDatabase.memory());
  final controller = FinanceController(
    repository: DriftFinanceRepository(db),
  );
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

  await tester.runAsync(() async {
    await db.ensureInitialized();
    if (!seedEntries) return;

    final today = CalendarDate.today();
    await controller.completeSetup([
      AccountModel(
        id: 'acc-cbe',
        name: 'CBE Checking',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        openingBalanceCents: 2500000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: 'acc-telebirr',
        name: 'Telebirr Wallet',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        openingBalanceCents: 800000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);

    await controller.recordDirectExpense(
      accountId: 'acc-cbe',
      categoryId: 'cat-food',
      amountCents: 50000,
      date: today,
      description: 'Lunch',
    );

    for (var i = 0; i < extraExpenseCount; i++) {
      await controller.recordDirectExpense(
        accountId: 'acc-cbe',
        categoryId: 'cat-food',
        amountCents: 1000 + i * 100,
        date: CalendarDate(year: 2026, month: 10, day: 1 + (i % 20)),
        description: 'Ledger Item #$i',
      );
    }
  });

  return (db: db, controller: controller);
}

void main() {
  group('Stage C3 — Single Record FAB and Transaction-Type Picker', () {
    testWidgets(
      '1. Single Record FAB renders only in all mode with >=48dp target, semantic label, no quick-record grid, and no duplicate empty-state Record button',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(393, 852));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final semanticsHandle = tester.ensureSemantics();
        try {
          final emptyFixture = await _createFixture(tester, seedEntries: false);
          await tester.pumpWidget(
            _wrapHost(
                FinanceTransactionsTab(controller: emptyFixture.controller)),
          );
          await _settle(tester);

          final fab = find.byKey(FinanceTransactionsTab.recordFabKey);
          expect(fab, findsOneWidget);
          expect(find.byType(FloatingActionButton), findsOneWidget);
          expect(find.text('+ Record'), findsNothing);
          expect(find.text('Record Entry'), findsNothing);
          expect(find.text('Split Expense'), findsNothing);
          expect(tester.getSize(fab).width, greaterThanOrEqualTo(48.0));
          expect(tester.getSize(fab).height, greaterThanOrEqualTo(48.0));

          expect(find.byTooltip('Record transaction'), findsOneWidget);
          bool anyFabSemantics(
            SemanticsNode root,
            bool Function(SemanticsNode node) test,
          ) {
            if (test(root)) return true;
            var found = false;
            root.visitChildren((SemanticsNode child) {
              if (anyFabSemantics(child, test)) {
                found = true;
                return false;
              }
              return true;
            });
            return found;
          }

          final fabSemantics = tester.getSemantics(fab);
          expect(
            anyFabSemantics(
              fabSemantics,
              (n) => n.getSemanticsData().hasFlag(SemanticsFlag.isButton),
            ),
            isTrue,
          );
          expect(
            anyFabSemantics(
              fabSemantics,
              (n) => n.getSemanticsData().hasAction(SemanticsAction.tap),
            ),
            isTrue,
          );
          expect(
            anyFabSemantics(
              fabSemantics,
              (n) =>
                  n.tooltip == 'Record transaction' ||
                  n.label.contains('Record transaction'),
            ),
            isTrue,
          );

          // Scoped voidedOnly and legacyOnly modes hide the Record FAB.
          await tester.pumpWidget(
            _wrapHost(
              FinanceTransactionsTab(
                controller: emptyFixture.controller,
                viewMode: FinanceTransactionsViewMode.voidedOnly,
              ),
            ),
          );
          await _settle(tester);
          expect(fab, findsNothing);

          await tester.pumpWidget(
            _wrapHost(
              FinanceTransactionsTab(
                controller: emptyFixture.controller,
                viewMode: FinanceTransactionsViewMode.legacyOnly,
              ),
            ),
          );
          await _settle(tester);
          expect(fab, findsNothing);
          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      '2. Tapping + opens FinanceComposerSheet directly with Expense selected and dismisses via Cancel, barrier tap, and Android Back',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(393, 852));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester);
        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: fixture.controller)),
        );
        await _settle(tester);

        final fab = find.byKey(FinanceTransactionsTab.recordFabKey);

        // Open directly into composer with Expense selected by default.
        await tester.tap(fab);
        await _settle(tester);
        final composerFinder = find.byType(FinanceComposerSheet);
        expect(composerFinder, findsOneWidget);
        expect(
          tester.widget<FinanceComposerSheet>(composerFinder).initialMode,
          FinanceComposerMode.expense,
        );
        expect(find.text('Record Transaction'), findsOneWidget);
        expect(find.text('Everyday'), findsNothing);
        expect(find.text('Shared & Loans'), findsNothing);
        expect(find.text('Repayments'), findsNothing);
        expect(
          find.byKey(FinanceComposerSheet.amountBalanceSubtitleKey),
          findsOneWidget,
        );
        expect(find.textContaining('Available:'), findsOneWidget);

        // Verify >=48dp touch targets for Cancel and More disclosure.
        final cancelBtn = find.byKey(FinanceComposerSheet.cancelButtonKey);
        final moreBtn = find.byKey(FinanceComposerSheet.moreTypesButtonKey);
        expect(tester.getSize(cancelBtn).height, greaterThanOrEqualTo(48.0));
        expect(tester.getSize(moreBtn).height, greaterThanOrEqualTo(48.0));

        // Dismiss via Cancel button.
        await tester.tap(cancelBtn);
        await _settle(tester);
        expect(composerFinder, findsNothing);

        // Dismiss via barrier tap (outside sheet).
        await tester.tap(fab);
        await _settle(tester);
        expect(composerFinder, findsOneWidget);
        await tester.tapAt(const Offset(24, 24));
        await _settle(tester);
        expect(composerFinder, findsNothing);

        // Dismiss via Android Back.
        await tester.tap(fab);
        await _settle(tester);
        expect(composerFinder, findsOneWidget);
        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(composerFinder, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. Consolidated type switcher exposes all 8 modes, reflects active secondary type in disclosure, and preserves compatible drafts',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(393, 852));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester);
        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: fixture.controller)),
        );
        await _settle(tester);

        await tester.tap(find.byKey(FinanceTransactionsTab.recordFabKey));
        await _settle(tester);

        final segmented = find.byType(
          DaywellSegmentedControl<FinanceComposerMode>,
        );
        for (final label in const <String>['Expense', 'Income', 'Transfer']) {
          expect(
            find.descendant(of: segmented, matching: find.text(label)),
            findsOneWidget,
          );
        }

        final moreBtn = find.byKey(FinanceComposerSheet.moreTypesButtonKey);
        expect(
          find.descendant(of: moreBtn, matching: find.text('More')),
          findsOneWidget,
        );

        // Enter draft values before switching modes.
        final amountField = find.descendant(
          of: find.widgetWithText(DaywellTextField, 'Amount (ETB) *'),
          matching: find.byType(TextFormField),
        );
        await tester.enterText(amountField, '275.50');
        final descField = find.descendant(
          of: find.widgetWithText(DaywellTextField, 'Description'),
          matching: find.byType(TextFormField),
        );
        await tester.enterText(descField, 'Coffee meeting');
        await _settle(tester);

        // Switch primary modes -> More stays "More" and draft persists.
        await tester.ensureVisible(segmented);
        await _settle(tester);
        await tester.tap(
          find.descendant(of: segmented, matching: find.text('Transfer')),
        );
        await _settle(tester);
        expect(
          find.descendant(of: moreBtn, matching: find.text('More')),
          findsOneWidget,
        );
        expect(find.textContaining('From CBE Checking:'), findsOneWidget);
        expect(find.text('275.50'), findsOneWidget);
        expect(find.text('Coffee meeting'), findsOneWidget);

        // Secondary modes via More disclosure.
        const secondaryLabels = <String>[
          'Split Expense',
          'Lend',
          'Borrow',
          'Collect Repayment',
          'Pay Back Debt',
        ];
        for (final label in secondaryLabels) {
          await tester.ensureVisible(moreBtn);
          await tester.tap(moreBtn);
          await _settle(tester);

          final menuSheet =
              find.byType(DaywellActionSheet<FinanceComposerMode>);
          expect(menuSheet, findsOneWidget);
          expect(find.text('More Transaction Types'), findsOneWidget);
          final option = find.descendant(
            of: menuSheet,
            matching: find.text(label),
          );
          expect(option, findsOneWidget);
          await tester.tap(option);
          await _settle(tester);

          expect(
            find.descendant(of: moreBtn, matching: find.text(label)),
            findsOneWidget,
            reason: 'Expected disclosure chip to reflect active mode $label',
          );
          expect(find.text('Coffee meeting'), findsOneWidget);
        }

        // Returning to Expense resets disclosure chip to "More".
        await tester.ensureVisible(segmented);
        await tester.tap(
          find.descendant(of: segmented, matching: find.text('Expense')),
        );
        await _settle(tester);
        expect(
          find.descendant(of: moreBtn, matching: find.text('More')),
          findsOneWidget,
        );

        // Verify funding-method balance subtitle accuracy.
        final fundingField = find.widgetWithText(
          DaywellDropdownField<ExpenseFundingMethod>,
          'How was this expense funded?',
        );
        await tester.ensureVisible(fundingField);
        await tester.tap(fundingField);
        await _settle(tester);
        await tester.tap(find.text('Paid by another person').last);
        await _settle(tester);
        expect(
          find.textContaining('No cash account deducted'),
          findsOneWidget,
        );

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '4. Narrow viewport (320dp) and large text (1.3x / 1.6x) render FAB, composer sheet, and More action sheet cleanly without overflow',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);

        for (final scale in const <double>[1.3, 1.6]) {
          await tester.binding.setSurfaceSize(const Size(320, 740));
          await tester.pumpWidget(
            _wrapHost(
              FinanceTransactionsTab(controller: fixture.controller),
              textScale: scale,
              disableAnimations: true,
            ),
          );
          await _settle(tester);

          final fab = find.byKey(FinanceTransactionsTab.recordFabKey);
          expect(fab, findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.tap(fab);
          await _settle(tester);
          expect(find.byType(FinanceComposerSheet), findsOneWidget);
          expect(
            tester.takeException(),
            isNull,
            reason: 'Composer overflow at 320dp scale $scale',
          );

          final moreBtn = find.byKey(FinanceComposerSheet.moreTypesButtonKey);
          await tester.ensureVisible(moreBtn);
          await tester.tap(moreBtn);
          await _settle(tester);
          expect(
            find.byType(DaywellActionSheet<FinanceComposerMode>),
            findsOneWidget,
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'More types sheet overflow at 320dp scale $scale',
          );

          await tester.binding.handlePopRoute();
          await _settle(tester);
          await tester.binding.handlePopRoute();
          await _settle(tester);
        }
        await tester.binding.setSurfaceSize(null);
      },
    );

    testWidgets(
      '5. FAB respects bottom safe area, stays visible during long scrolling, and leaves Load More clear of overlap',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(393, 760));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester, extraExpenseCount: 30);
        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(controller: fixture.controller),
            bottomPadding: 34.0,
          ),
        );
        await _settle(tester);

        final fab = find.byKey(FinanceTransactionsTab.recordFabKey);
        final fabRectBefore = tester.getRect(fab);
        expect(fabRectBefore.bottom, lessThanOrEqualTo(760.0 - 34.0));

        // Scroll to the bottom to reach Load More.
        final txScrollable = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        );
        final loadMoreBtn = find.textContaining('Load More (');
        await tester.scrollUntilVisible(
          loadMoreBtn,
          250,
          scrollable: txScrollable,
        );
        await tester.drag(txScrollable, const Offset(0, -300));
        await _settle(tester);

        // FAB remains visible in the same safe position after scrolling.
        final fabRectAfter = tester.getRect(fab);
        expect(fabRectAfter, fabRectBefore);

        final loadMoreRect = tester.getRect(loadMoreBtn);
        expect(
          loadMoreRect.bottom,
          lessThanOrEqualTo(fabRectAfter.top),
          reason: 'Load More button should scroll cleanly above the Record FAB',
        );

        // Tapping Load More works cleanly without being intercepted by the FAB.
        await tester.tap(loadMoreBtn);
        await _settle(tester);
        expect(fixture.controller.state.txDisplayLimit, 50);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
