import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

Future<({AppDatabase db, FinanceController controller})> _createFixture(
  WidgetTester tester, {
  bool seedEntries = true,
}) async {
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
        openingBalanceCents: 250000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);

    if (seedEntries) {
      await controller.recordDirectExpense(
        accountId: 'acc-cbe',
        categoryId: 'cat-food',
        amountCents: 12000,
        date: CalendarDate(year: 2026, month: 11, day: 11),
        description: 'Active ETB Coffee',
      );
      await controller.recordDirectExpense(
        accountId: 'acc-cbe',
        categoryId: 'cat-food',
        amountCents: 25000,
        date: CalendarDate(year: 2026, month: 11, day: 12),
        description: 'Voided ETB Lunch',
      );
      final voidTarget = controller.state.journalEntries
          .firstWhere((e) => e.description == 'Voided ETB Lunch');
      await controller.voidJournalEntry(voidTarget.id, 'Duplicate entry');

      final legacyDate = DateTime.utc(2026, 10, 15);
      await db.into(db.accountsTable).insert(
            AccountsTableCompanion.insert(
              id: 'acc-usd-legacy',
              name: 'Dollar Cash',
              type: 'asset',
              subType: const Value('cash'),
              currencyCode: const Value('USD'),
              openingBalanceCents: const Value(100000),
              createdAt: legacyDate,
            ),
          );

      // Active legacy USD entry.
      await db.into(db.journalEntriesTable).insert(
            JournalEntriesTableCompanion.insert(
              id: 'je-usd-active',
              entryType: 'standard',
              description: 'Active USD Hotel',
              occurrenceDate: '2026-10-15',
              createdAt: legacyDate,
            ),
          );
      await db.into(db.postingsTable).insert(
            PostingsTableCompanion.insert(
              id: 'post-usd-active-dr',
              entryId: 'je-usd-active',
              accountId: SystemControlAccounts.expense,
              amountCents: 15000,
              direction: 'debit',
              accountMovementDate: '2026-10-15',
              categoryId: const Value('cat-food'),
            ),
          );
      await db.into(db.postingsTable).insert(
            PostingsTableCompanion.insert(
              id: 'post-usd-active-cr',
              entryId: 'je-usd-active',
              accountId: 'acc-usd-legacy',
              amountCents: 15000,
              direction: 'credit',
              accountMovementDate: '2026-10-15',
            ),
          );

      // Voided legacy USD entry.
      final voidedLegacyDate = DateTime.utc(2026, 10, 16);
      await db.into(db.journalEntriesTable).insert(
            JournalEntriesTableCompanion.insert(
              id: 'je-usd-voided',
              entryType: 'standard',
              description: 'Voided USD Taxi',
              occurrenceDate: '2026-10-16',
              isVoided: const Value(true),
              voidReason: const Value('Legacy reversal'),
              createdAt: voidedLegacyDate,
            ),
          );
      await db.into(db.postingsTable).insert(
            PostingsTableCompanion.insert(
              id: 'post-usd-voided-dr',
              entryId: 'je-usd-voided',
              accountId: SystemControlAccounts.expense,
              amountCents: 5000,
              direction: 'debit',
              accountMovementDate: '2026-10-16',
              categoryId: const Value('cat-food'),
            ),
          );
      await db.into(db.postingsTable).insert(
            PostingsTableCompanion.insert(
              id: 'post-usd-voided-cr',
              entryId: 'je-usd-voided',
              accountId: 'acc-usd-legacy',
              amountCents: 5000,
              direction: 'credit',
              accountMovementDate: '2026-10-16',
            ),
          );

      await controller.loadAll();
    }

    return (db: db, controller: controller);
  });

  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1.0;
  final fixture = result!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    fixture.controller.dispose();
    final closeFuture = fixture.db.close();
    await tester.runAsync(
      () => closeFuture.timeout(const Duration(seconds: 10)),
    );
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  return fixture;
}

Widget _wrapTab(Widget child) {
  return MaterialApp(
    theme: DaywellTheme.forBrightness(Brightness.light),
    home: Scaffold(body: child),
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage F7B — FinanceTransactionsTab viewMode', () {
    testWidgets(
      '1 & 2. defaults to all mode with collapsed legacy card and Show Voided toggle',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        final tab = FinanceTransactionsTab(controller: fixture.controller);
        expect(tab.viewMode, FinanceTransactionsViewMode.all);

        await tester.pumpWidget(_wrapTab(tab));
        await tester.pumpAndSettle();

        expect(find.textContaining('Active ETB Coffee'), findsOneWidget);
        expect(find.textContaining('Voided ETB Lunch'), findsNothing);
        expect(
          find.textContaining('Legacy Non-ETB Entries (1) · Read-Only'),
          findsOneWidget,
        );
        expect(find.textContaining('Active USD Hotel'), findsNothing);

        final moreFiltersBtn =
            find.byKey(FinanceTransactionsTab.moreFiltersButtonKey);
        await tester.ensureVisible(moreFiltersBtn);
        await tester.pumpAndSettle();
        await tester.tap(moreFiltersBtn);
        await tester.pumpAndSettle();
        final showVoidedSwitch =
            find.byKey(FinanceTransactionsTab.showVoidedSwitchKey);
        await tester.ensureVisible(showVoidedSwitch);
        await tester.pumpAndSettle();
        await tester.tap(showVoidedSwitch);
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        final txListScrollable = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        );
        final activeCoffeeFinder = find.textContaining('Active ETB Coffee');
        final voidedLunchFinder = find.textContaining('Voided ETB Lunch');
        await tester.scrollUntilVisible(
          voidedLunchFinder,
          200,
          scrollable: txListScrollable,
        );
        await tester.pumpAndSettle();
        expect(voidedLunchFinder, findsOneWidget);
        await tester.scrollUntilVisible(
          activeCoffeeFinder,
          200,
          scrollable: txListScrollable,
        );
        await tester.pumpAndSettle();
        expect(activeCoffeeFinder, findsOneWidget);
        final legacyTwoFinder = find.textContaining(
          'Legacy Non-ETB Entries (2) · Read-Only',
        );
        await tester.scrollUntilVisible(
          legacyTwoFinder,
          200,
          scrollable: txListScrollable,
        );
        await tester.pumpAndSettle();
        expect(legacyTwoFinder, findsOneWidget);
      },
    );

    testWidgets(
      '3 & 4. voidedOnly shows voided ETB entries only, separates voided legacy entries, and hides Show Voided chip',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);

        await tester.pumpWidget(
          _wrapTab(
            FinanceTransactionsTab(
              controller: fixture.controller,
              viewMode: FinanceTransactionsViewMode.voidedOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Voided ETB Lunch'), findsOneWidget);
        expect(find.textContaining('Active ETB Coffee'), findsNothing);
        expect(find.textContaining('Active USD Hotel'), findsNothing);
        // Voided legacy entry stays collapsed and excluded from ETB count.
        expect(find.textContaining('Voided USD Taxi'), findsNothing);
        expect(
          find.textContaining('Legacy Non-ETB Entries (1) · Read-Only'),
          findsOneWidget,
        );

        final moreChip = find.byKey(
          FinanceTransactionsTab.moreFiltersButtonKey,
        );
        await tester.ensureVisible(moreChip);
        await tester.pumpAndSettle();
        await tester.tap(moreChip);
        await tester.pumpAndSettle();
        expect(
          find.byKey(FinanceTransactionsTab.showVoidedSwitchKey),
          findsNothing,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        // Expanding the collapsed legacy card reveals only the voided legacy entry.
        final txListScrollable = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        );
        final legacyOneFinder = find.textContaining(
          'Legacy Non-ETB Entries (1) · Read-Only',
        );
        await tester.scrollUntilVisible(
          legacyOneFinder,
          200,
          scrollable: txListScrollable,
        );
        await tester.ensureVisible(legacyOneFinder);
        await tester.pumpAndSettle();
        await tester.tap(legacyOneFinder);
        await tester.pumpAndSettle();
        expect(find.textContaining('Voided USD Taxi'), findsOneWidget);
        expect(find.textContaining('Active USD Hotel'), findsNothing);
      },
    );

    testWidgets(
      '5, 6 & 7. legacyOnly displays active and voided legacy entries directly, excludes ETB entries, and keeps detail actions read-only',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);

        await tester.pumpWidget(
          _wrapTab(
            FinanceTransactionsTab(
              controller: fixture.controller,
              viewMode: FinanceTransactionsViewMode.legacyOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Active USD Hotel'), findsOneWidget);
        expect(find.textContaining('Voided USD Taxi'), findsOneWidget);
        expect(find.textContaining('Active ETB Coffee'), findsNothing);
        expect(find.textContaining('Voided ETB Lunch'), findsNothing);
        expect(find.textContaining('Legacy Non-ETB Entries ('), findsNothing);

        // Active legacy entry must not expose Void Entry or Restore Entry.
        await tester.tap(find.textContaining('Active USD Hotel'));
        await tester.pumpAndSettle();
        expect(find.text('Void Transaction'), findsNothing);
        expect(find.text('Restore Entry'), findsNothing);
        Navigator.of(tester.element(find.byType(FinanceTransactionsTab))).pop();
        await tester.pumpAndSettle();

        // Voided legacy entry must not expose Void Entry or Restore Entry.
        await tester.tap(find.textContaining('Voided USD Taxi'));
        await tester.pumpAndSettle();
        expect(find.text('Void Transaction'), findsNothing);
        expect(find.text('Restore Entry'), findsNothing);
      },
    );

    testWidgets(
      '8 & 9. switching viewMode in-place preserves shared filters and Clear Filters preserves mode',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        const tabKey = ValueKey<String>('shared_tx_tab');

        fixture.controller.setSearchQuery('USD');

        await tester.pumpWidget(
          _wrapTab(
            FinanceTransactionsTab(
              key: tabKey,
              controller: fixture.controller,
              viewMode: FinanceTransactionsViewMode.all,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(fixture.controller.state.searchQuery, 'USD');

        // Switch in-place to legacyOnly: shared search query remains intact.
        await tester.pumpWidget(
          _wrapTab(
            FinanceTransactionsTab(
              key: tabKey,
              controller: fixture.controller,
              viewMode: FinanceTransactionsViewMode.legacyOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(fixture.controller.state.searchQuery, 'USD');
        expect(find.textContaining('Active USD Hotel'), findsOneWidget);
        expect(find.textContaining('Voided USD Taxi'), findsOneWidget);
        expect(
          find.byKey(FinanceTransactionsTab.filterChipKey('reset')),
          findsOneWidget,
        );

        // Narrow query to non-matching term so legacy-specific empty state shows.
        fixture.controller.setSearchQuery('NoSuchEntry');
        await tester.pumpWidget(
          _wrapTab(
            FinanceTransactionsTab(
              key: tabKey,
              controller: fixture.controller,
              viewMode: FinanceTransactionsViewMode.legacyOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('No legacy non-ETB entries match these filters'),
          findsOneWidget,
        );
        expect(find.textContaining('ETB ledger entries'), findsNothing);

        // Clearing filters resets query without leaving legacyOnly mode.
        await tester.tap(find.text('Clear Filters').last);
        await tester.pumpAndSettle();
        await tester.pumpWidget(
          _wrapTab(
            FinanceTransactionsTab(
              key: tabKey,
              controller: fixture.controller,
              viewMode: FinanceTransactionsViewMode.legacyOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(fixture.controller.state.searchQuery, isEmpty);
        expect(find.textContaining('Active USD Hotel'), findsOneWidget);
        expect(find.textContaining('Active ETB Coffee'), findsNothing);
      },
    );

    testWidgets(
      '10. requestedShowVoidedNonce activates Show Voided in all mode and does not override scoped modes',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);

        // Scoped legacyOnly ignores requestedShowVoidedNonce.
        await tester.pumpWidget(
          _wrapTab(
            FinanceTransactionsTab(
              key: const ValueKey<String>('legacy_nonce'),
              controller: fixture.controller,
              viewMode: FinanceTransactionsViewMode.legacyOnly,
              requestedShowVoidedNonce: 1,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Active USD Hotel'), findsOneWidget);
        expect(find.textContaining('Active ETB Coffee'), findsNothing);
        expect(find.textContaining('Voided ETB Lunch'), findsNothing);

        // Scoped voidedOnly ignores requestedShowVoidedNonce.
        await tester.pumpWidget(
          _wrapTab(
            FinanceTransactionsTab(
              key: const ValueKey<String>('voided_nonce'),
              controller: fixture.controller,
              viewMode: FinanceTransactionsViewMode.voidedOnly,
              requestedShowVoidedNonce: 2,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Voided ETB Lunch'), findsOneWidget);
        expect(find.textContaining('Active ETB Coffee'), findsNothing);

        // Default all mode turns on Show Voided when nonce changes.
        const allKey = ValueKey<String>('all_nonce');
        await tester.pumpWidget(
          _wrapTab(
            FinanceTransactionsTab(
              key: allKey,
              controller: fixture.controller,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Voided ETB Lunch'), findsNothing);

        await tester.pumpWidget(
          _wrapTab(
            FinanceTransactionsTab(
              key: allKey,
              controller: fixture.controller,
              requestedShowVoidedNonce: 3,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final moreChip = find.byKey(
          FinanceTransactionsTab.moreFiltersButtonKey,
        );
        await tester.ensureVisible(moreChip);
        await tester.pumpAndSettle();
        await tester.tap(moreChip);
        await tester.pumpAndSettle();
        final switchTile = tester.widget<DaywellSwitchTile>(
          find.byKey(FinanceTransactionsTab.showVoidedSwitchKey),
        );
        expect(switchTile.value, isTrue);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        final txListScrollable = find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        );
        final voidedLunchFinder = find.textContaining('Voided ETB Lunch');
        await tester.scrollUntilVisible(
          voidedLunchFinder,
          200,
          scrollable: txListScrollable,
        );
        await tester.pumpAndSettle();
        expect(voidedLunchFinder, findsOneWidget);
      },
    );

    testWidgets(
      '11. shows mode-specific empty states when no voided or legacy entries exist',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester, seedEntries: false);

        await tester.pumpWidget(
          _wrapTab(
            FinanceTransactionsTab(
              controller: fixture.controller,
              viewMode: FinanceTransactionsViewMode.voidedOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('No voided entries recorded'), findsOneWidget);

        await tester.pumpWidget(
          _wrapTab(
            FinanceTransactionsTab(
              controller: fixture.controller,
              viewMode: FinanceTransactionsViewMode.legacyOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('No legacy non-ETB entries archived'), findsOneWidget);
        expect(find.textContaining('No ledger entries'), findsNothing);
      },
    );
  });
}
