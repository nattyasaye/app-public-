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
          disableAnimations: disableAnimations,
        ),
        child: widget!,
      );
    },
    home: Scaffold(
      body: SafeArea(
        child: FinanceThemeScope(child: child),
      ),
    ),
  );
}

Future<({AppDatabase db, FinanceController controller})> _createFixture(
  WidgetTester tester, {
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
      amountCents: 100000,
      date: today,
      description: 'Weekly Groceries',
    );
    await controller.recordDirectIncome(
      accountId: 'acc-cbe',
      categoryId: 'cat-salary',
      amountCents: 2500000,
      date: today,
      description: 'Monthly Salary',
    );
    await controller.recordTransfer(
      fromAssetAccountId: 'acc-cbe',
      toAssetAccountId: 'acc-telebirr',
      amountCents: 50000,
      transferFeeCents: 200,
      feeCategoryId: 'cat-fees',
      date: today.toIsoString(),
      description: 'Wallet Top Up',
    );

    final voidTarget = await controller.recordDirectExpense(
      accountId: 'acc-telebirr',
      categoryId: 'cat-food',
      amountCents: 15000,
      date: today,
      description: 'Voided Snack',
    );
    if (voidTarget != null) {
      await controller.voidJournalEntry(voidTarget.id, 'Duplicate charge');
    }

    for (var i = 0; i < extraExpenseCount; i++) {
      await controller.recordDirectExpense(
        accountId: 'acc-cbe',
        categoryId: 'cat-food',
        amountCents: 1000 + i * 100,
        date: CalendarDate(year: 2026, month: 10, day: 1 + (i % 20)),
        description: 'Paginated Expense #$i',
      );
    }
  });

  return (db: db, controller: controller);
}

void main() {
  group('Stage C2 — Transactions Header and Unified Filters', () {
    testWidgets(
      '1. Title row keeps title, Search, and SMS Inbox; collapsible search preserves query on icon toggle and clears on Cancel/Clear',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(393, 852));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester);
        var smsInboxOpened = 0;

        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(
              controller: fixture.controller,
              onOpenSmsDrafts: () => smsInboxOpened += 1,
            ),
            disableAnimations: true,
          ),
        );
        await _settle(tester);

        // Minimal title row: Transactions + Search + SMS Inbox; no + Record pill.
        expect(find.text('Transactions'), findsOneWidget);
        expect(find.text('+ Record'), findsNothing);
        expect(
          find.byKey(FinanceTransactionsTab.searchToggleButtonKey),
          findsOneWidget,
        );
        expect(
          find.byKey(FinanceTransactionsTab.smsInboxButtonKey),
          findsOneWidget,
        );
        expect(find.byType(DaywellSearchField), findsNothing);

        // SMS Inbox callback fires identically.
        await tester.tap(find.byKey(FinanceTransactionsTab.smsInboxButtonKey));
        await _settle(tester);
        expect(smsInboxOpened, 1);

        // Expand search -> DaywellSearchField appears with Cancel control.
        await tester
            .tap(find.byKey(FinanceTransactionsTab.searchToggleButtonKey));
        await _settle(tester);
        expect(
            find.byKey(FinanceTransactionsTab.searchFieldKey), findsOneWidget);
        expect(find.text('Cancel'), findsOneWidget);

        // Type query and confirm filtering.
        await tester.enterText(
          find.descendant(
            of: find.byKey(FinanceTransactionsTab.searchFieldKey),
            matching: find.byType(TextField),
          ),
          'Weekly Groceries',
        );
        await _settle(tester);
        expect(
          find.descendant(
            of: find.byType(DaywellListRow),
            matching: find.text('Weekly Groceries'),
          ),
          findsOneWidget,
        );
        expect(find.text('Monthly Salary'), findsNothing);

        // Clear keeps search open and resets query.
        await tester.tap(find.byTooltip('Clear search'));
        await _settle(tester);
        expect(
            find.byKey(FinanceTransactionsTab.searchFieldKey), findsOneWidget);
        expect(find.text('Monthly Salary'), findsOneWidget);

        // Re-enter query, collapse via header Search toggle -> query retained!
        await tester.enterText(
          find.descendant(
            of: find.byKey(FinanceTransactionsTab.searchFieldKey),
            matching: find.byType(TextField),
          ),
          'Monthly Salary',
        );
        await _settle(tester);
        await tester
            .tap(find.byKey(FinanceTransactionsTab.searchToggleButtonKey));
        await _settle(tester);
        expect(find.byType(DaywellSearchField), findsNothing);
        expect(fixture.controller.state.searchQuery, 'Monthly Salary');
        expect(find.text('Weekly Groceries'), findsNothing);

        // Re-open search -> query still present; Cancel closes AND clears query.
        await tester
            .tap(find.byKey(FinanceTransactionsTab.searchToggleButtonKey));
        await _settle(tester);
        expect(
            find.byKey(FinanceTransactionsTab.searchFieldKey), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await _settle(tester);
        expect(find.byType(DaywellSearchField), findsNothing);
        expect(fixture.controller.state.searchQuery, isEmpty);
        expect(find.text('Weekly Groceries'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. Unified horizontal chip strip follows exact order, shows concise Account/Date labels, and reflects More selections cleanly',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(393, 852));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester);
        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: fixture.controller)),
        );
        await _settle(tester);

        // Exact chip order before any filter is active (no Reset chip).
        final orderedKeys = <Key>[
          FinanceTransactionsTab.filterChipKey('all'),
          FinanceTransactionsTab.filterChipKey('expense'),
          FinanceTransactionsTab.filterChipKey('income'),
          FinanceTransactionsTab.filterChipKey('transfer'),
          FinanceTransactionsTab.filterChipKey('account'),
          FinanceTransactionsTab.filterChipKey('date'),
          FinanceTransactionsTab.moreFiltersButtonKey,
        ];
        double previousLeft = -1;
        for (final key in orderedKeys) {
          final finder = find.byKey(key);
          expect(finder, findsOneWidget);
          final rect = tester.getRect(finder);
          expect(rect.left, greaterThan(previousLeft));
          previousLeft = rect.left;
        }
        expect(
          find.byKey(FinanceTransactionsTab.filterChipKey('reset')),
          findsNothing,
        );
        expect(find.text('All (5)'), findsOneWidget);

        // Account chip updates label concisely when selected.
        final accountChip = find.byKey(
          FinanceTransactionsTab.filterChipKey('account'),
        );
        await tester.ensureVisible(accountChip);
        await _settle(tester);
        await tester.tap(accountChip);
        await _settle(tester);
        await tester.tap(find.text('Telebirr Wallet').last);
        await _settle(tester);
        expect(
          find.descendant(
            of: accountChip,
            matching: find.text('Telebirr Wallet'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(FinanceTransactionsTab.filterChipKey('reset')),
          findsOneWidget,
        );

        // Date chip shows compact '7 Days' label and custom formatted range.
        final dateChip = find.byKey(
          FinanceTransactionsTab.filterChipKey('date'),
        );
        await tester.ensureVisible(dateChip);
        await _settle(tester);
        await tester.tap(dateChip);
        await _settle(tester);
        await tester.tap(find.text('Last 7 Days'));
        await _settle(tester);
        expect(
          find.descendant(of: dateChip, matching: find.text('7 Days')),
          findsOneWidget,
        );

        final customStart = CalendarDate(year: 2026, month: 11, day: 1);
        final customEnd = CalendarDate(year: 2026, month: 11, day: 10);
        fixture.controller.setCustomDateRange(customStart, customEnd);
        await _settle(tester);
        expect(
          find.descendant(
            of: dateChip,
            matching: find.text(
              '${SharedDateFormatter.formatGregorianShort(customStart)} – '
              '${SharedDateFormatter.formatGregorianShort(customEnd)}',
            ),
          ),
          findsOneWidget,
        );

        // More chip opens sheet with Split, Debt, Settlement, Show Voided, Clear Filters.
        final moreChip = find.byKey(
          FinanceTransactionsTab.moreFiltersButtonKey,
        );
        await tester.ensureVisible(moreChip);
        await _settle(tester);
        await tester.tap(moreChip);
        await _settle(tester);
        expect(find.text('Split'), findsOneWidget);
        expect(find.text('Debt'), findsOneWidget);
        expect(find.text('Settlement'), findsOneWidget);
        expect(
          find.byKey(FinanceTransactionsTab.showVoidedSwitchKey),
          findsOneWidget,
        );
        expect(find.text('Clear Filters'), findsOneWidget);

        // Toggle Show Voided -> More chip reads 'More (1)' when no secondary type selected.
        await tester
            .tap(find.byKey(FinanceTransactionsTab.showVoidedSwitchKey));
        await _settle(tester);
        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(
          find.descendant(of: moreChip, matching: find.text('More (1)')),
          findsOneWidget,
        );

        // Select Split inside More sheet -> chip reads 'More: Split (2)'.
        await tester.ensureVisible(moreChip);
        await _settle(tester);
        await tester.tap(moreChip);
        await _settle(tester);
        await tester.tap(find.text('Split'));
        await _settle(tester);
        expect(
          find.descendant(
            of: moreChip,
            matching: find.text('More: Split (2)'),
          ),
          findsOneWidget,
        );

        // Clear Filters inside More sheet resets all filters cleanly.
        await tester.ensureVisible(moreChip);
        await _settle(tester);
        await tester.tap(moreChip);
        await _settle(tester);
        await tester.tap(
          find.descendant(
            of: find.byType(BottomSheet).last,
            matching: find.text('Clear Filters'),
          ),
        );
        await _settle(tester);
        expect(
          find.descendant(of: moreChip, matching: find.text('More')),
          findsOneWidget,
        );
        expect(
          find.byKey(FinanceTransactionsTab.filterChipKey('reset')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. FinanceController clears stale custom dates on preset change and resets pagination limit on filter changes',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester, extraExpenseCount: 30);
        final ctrl = fixture.controller;

        final start = CalendarDate(year: 2026, month: 10, day: 1);
        final end = CalendarDate(year: 2026, month: 10, day: 15);
        ctrl.setCustomDateRange(start, end);
        ctrl.setTxDisplayLimit(50);
        expect(ctrl.state.datePresetFilter, 'custom');
        expect(ctrl.state.customStartDate, start);
        expect(ctrl.state.customEndDate, end);
        expect(ctrl.state.txDisplayLimit, 50);

        // Switching to a non-custom preset clears stale custom bounds and resets limit.
        ctrl.setDatePresetFilter('this_week');
        expect(ctrl.state.datePresetFilter, 'this_week');
        expect(ctrl.state.customStartDate, isNull);
        expect(ctrl.state.customEndDate, isNull);
        expect(ctrl.state.txDisplayLimit, 25);

        // Search, type, account, and custom range changes each reset limit to 25.
        ctrl.setTxDisplayLimit(50);
        ctrl.setSearchQuery('Groceries');
        expect(ctrl.state.txDisplayLimit, 25);

        ctrl.setTxDisplayLimit(50);
        ctrl.setTypeFilter('expense');
        expect(ctrl.state.txDisplayLimit, 25);

        ctrl.setTxDisplayLimit(50);
        ctrl.setAccountFilter('acc-cbe');
        expect(ctrl.state.txDisplayLimit, 25);

        ctrl.setTxDisplayLimit(50);
        ctrl.setCustomDateRange(start, null);
        expect(ctrl.state.customStartDate, start);
        expect(ctrl.state.customEndDate, isNull);
        expect(ctrl.state.txDisplayLimit, 25);

        // Toggling Show Voided resets txDisplayLimit back to 25.
        await tester.binding.setSurfaceSize(const Size(393, 852));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));
        ctrl.setTxDisplayLimit(50);
        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: ctrl)),
        );
        await _settle(tester);
        final moreChip = find.byKey(
          FinanceTransactionsTab.moreFiltersButtonKey,
        );
        await tester.ensureVisible(moreChip);
        await _settle(tester);
        await tester.tap(moreChip);
        await _settle(tester);
        final showVoidedSwitch =
            find.byKey(FinanceTransactionsTab.showVoidedSwitchKey);
        await tester.ensureVisible(showVoidedSwitch);
        await _settle(tester);
        await tester.tap(showVoidedSwitch);
        await _settle(tester);
        expect(ctrl.state.txDisplayLimit, 25);
        await tester.binding.handlePopRoute();
        await _settle(tester);
      },
    );

    testWidgets(
      '4. Responsive header and chip strip avoid overflow at 320dp and 393dp with 1.3x and 1.6x text scale, preserve >=48dp touch targets and semantics',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        final semanticsHandle = tester.ensureSemantics();
        try {
          for (final size in const <Size>[Size(320, 740), Size(393, 852)]) {
            for (final scale in const <double>[1.3, 1.6]) {
              await tester.binding.setSurfaceSize(size);
              await tester.pumpWidget(
                _wrapHost(
                  FinanceTransactionsTab(
                    controller: fixture.controller,
                    onOpenSmsDrafts: () {},
                  ),
                  textScale: scale,
                  disableAnimations: true,
                ),
              );
              await _settle(tester);

              expect(
                tester.takeException(),
                isNull,
                reason: 'Overflow or layout error at $size scale $scale',
              );
              expect(
                tester
                    .getSize(
                      find.byKey(FinanceTransactionsTab.searchToggleButtonKey),
                    )
                    .height,
                greaterThanOrEqualTo(48.0),
              );
              expect(
                tester
                    .getSize(
                      find.byKey(FinanceTransactionsTab.smsInboxButtonKey),
                    )
                    .height,
                greaterThanOrEqualTo(48.0),
              );
              expect(
                tester
                    .getSize(
                      find.byKey(FinanceTransactionsTab.filterChipKey('all')),
                    )
                    .height,
                greaterThanOrEqualTo(48.0),
              );

              // Semantics expose selected state for the active All chip.
              final allChipSemantics = tester.getSemantics(
                find.byKey(FinanceTransactionsTab.filterChipKey('all')),
              );
              expect(allChipSemantics.hasFlag(SemanticsFlag.isButton), isTrue);
              expect(
                  allChipSemantics.hasFlag(SemanticsFlag.isSelected), isTrue);
            }
          }
          await tester.binding.setSurfaceSize(null);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      '5. voidedOnly and legacyOnly modes render scoped titles and hide Show Voided inside More Filters',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(393, 852));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester);

        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(
              controller: fixture.controller,
              viewMode: FinanceTransactionsViewMode.voidedOnly,
            ),
          ),
        );
        await _settle(tester);
        expect(find.text('Voided Entries'), findsOneWidget);
        final moreChip = find.byKey(
          FinanceTransactionsTab.moreFiltersButtonKey,
        );
        await tester.ensureVisible(moreChip);
        await _settle(tester);
        await tester.tap(moreChip);
        await _settle(tester);
        expect(
          find.byKey(FinanceTransactionsTab.showVoidedSwitchKey),
          findsNothing,
        );
        await tester.binding.handlePopRoute();
        await _settle(tester);

        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(
              controller: fixture.controller,
              viewMode: FinanceTransactionsViewMode.legacyOnly,
            ),
          ),
        );
        await _settle(tester);
        expect(find.text('Legacy Archive'), findsOneWidget);
        await tester.ensureVisible(moreChip);
        await _settle(tester);
        await tester.tap(moreChip);
        await _settle(tester);
        expect(
          find.byKey(FinanceTransactionsTab.showVoidedSwitchKey),
          findsNothing,
        );
        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
