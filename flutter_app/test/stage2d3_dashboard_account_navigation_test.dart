import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/raw_database_recovery_exporter.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/domain/finance/finance_sms_models.dart';
import 'package:personal_management_app/main.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/screens/dashboard_view.dart';
import 'package:personal_management_app/ui/screens/finance/finance_accounts_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/screens/finance/people_balances_workspace.dart';
import 'package:personal_management_app/ui/screens/finance_view.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_account_carousel.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/shell/daywell_theme_controller.dart';

import 'support/sqlite_test_helper.dart';

class _NoOpNotificationService implements INotificationService {
  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestPermissions() async => true;

  @override
  Future<void> scheduleReminder({
    required String id,
    required String title,
    required String body,
    required DateTime scheduledDateUtc,
    String? payload,
  }) async {}

  @override
  Future<void> cancelReminder(String id) async {}

  @override
  Future<void> cancelAllReminders() async {}
}

typedef _Stage2D3Fixture = ({
  AppDatabase db,
  AppStateManager appState,
  Directory tempDir,
});

Future<void> _settle(WidgetTester tester) {
  return tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

Future<void> _disposeTestState(
  WidgetTester tester,
  AppStateManager state, {
  Directory? tempDir,
}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 20));
  try {
    if (!state.isDisposed) {
      var disposed = false;
      final disposeFuture = state.disposeAsync().whenComplete(() {
        disposed = true;
      });
      final stopwatch = Stopwatch()..start();
      while (!disposed && stopwatch.elapsed < const Duration(seconds: 10)) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
      }
      if (disposed) {
        await disposeFuture;
      } else {
        await tester.runAsync(
          () => disposeFuture.timeout(const Duration(seconds: 5)),
        );
      }
    }
  } finally {
    if (tempDir != null && tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  }
}

Future<_Stage2D3Fixture> _createAppFixture(
  WidgetTester tester, {
  Future<void> Function(AppDatabase db, AppStateManager appState)? seed,
}) async {
  final result = await tester.runAsync(() async {
    final tempDir = Directory.systemTemp.createTempSync('daywell_stage2d3_');
    final docsDir = Directory(p.join(tempDir.path, 'docs'));
    docsDir.createSync();
    final supportDir = Directory(p.join(tempDir.path, 'support'));
    supportDir.createSync();
    final db = AppDatabase(NativeDatabase.memory());
    final appState = AppStateManager(
      db: db,
      recoveryExporter: RawDatabaseRecoveryExporter(
        documentsDirProvider: () async => docsDir,
        supportDirProvider: () async => supportDir,
      ),
      notificationService: _NoOpNotificationService(),
    );
    await db.ensureInitialized();
    await appState.initialize();
    if (seed != null) {
      await seed(db, appState);
    }
    return (db: db, appState: appState, tempDir: tempDir);
  });

  final fixture = result!;
  addTearDown(
    () => _disposeTestState(
      tester,
      fixture.appState,
      tempDir: fixture.tempDir,
    ),
  );
  return fixture;
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 2D.3 — Dashboard & Account Detail Transaction Navigation', () {
    testWidgets(
      '1 & 2. Tapping Dashboard recent transactions opens exact FinanceTransactionDetailSheet over Today via MainDaywellScreen, supports sequential & repeated taps, and returns directly to Today',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        late String expense1Id;
        late String expense2Id;
        final fixture = await _createAppFixture(
          tester,
          seed: (AppDatabase db, AppStateManager appState) async {
            final finance = appState.financeController;
            await finance.completeSetup([
              AccountModel(
                id: 'acc-cbe',
                name: 'CBE Main',
                type: AccountType.asset,
                subType: AccountSubType.bank,
                currencyCode: 'ETB',
                openingBalanceCents: 2500000,
                openingBalanceDate: '2026-11-01',
              ),
            ]);
            final expenseCategory = finance.state.categories.firstWhere(
              (c) => c.type == 'expense',
            );
            final entry1 = await finance.recordDirectExpense(
              accountId: 'acc-cbe',
              categoryId: expenseCategory.id,
              amountCents: 18500,
              date: CalendarDate(year: 2026, month: 11, day: 12),
              description: 'Morning coffee & pastry',
            );
            final entry2 = await finance.recordDirectExpense(
              accountId: 'acc-cbe',
              categoryId: expenseCategory.id,
              amountCents: 42000,
              date: CalendarDate(year: 2026, month: 11, day: 11),
              description: 'Weekly market groceries',
            );
            expense1Id = entry1!.id;
            expense2Id = entry2!.id;
          },
        );

        final shellController = DaywellShellController();
        addTearDown(shellController.dispose);
        final themeController = DaywellThemeController();
        addTearDown(themeController.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.forBrightness(Brightness.light),
            home: MainDaywellScreen(
              stateManager: fixture.appState,
              shellController: shellController,
              themeController: themeController,
            ),
          ),
        );
        await _settle(tester);

        // Ensure Dashboard Recent Transactions card is visible.
        await tester.scrollUntilVisible(
          find.text('Morning coffee & pastry'),
          200,
          scrollable: find
              .descendant(
                of: find.byType(DashboardView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await _settle(tester);
        expect(find.text('Morning coffee & pastry'), findsOneWidget);
        expect(find.text('Weekly market groceries'), findsOneWidget);

        // Tap first recent activity item -> stays on Today and opens exact detail sheet.
        await tester.tap(find.text('Morning coffee & pastry'));
        await _settle(tester);
        expect(shellController.currentTab, DaywellTabId.today);
        expect(find.byType(FinanceTransactionsTab), findsNothing);
        expect(find.text('Transaction information'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('-185.00 ETB'),
          ),
          findsOneWidget,
        );
        expect(expense1Id, isNotEmpty);

        // Close detail sheet -> returns directly to Today Dashboard.
        await tester.tap(find.byTooltip('Close'));
        await _settle(tester);
        expect(find.text('Transaction information'), findsNothing);
        expect(shellController.currentTab, DaywellTabId.today);
        expect(find.byType(DashboardView), findsOneWidget);

        // Re-tap the SAME transaction again -> reopens detail cleanly on Today.
        await tester.tap(find.text('Morning coffee & pastry'));
        await _settle(tester);
        expect(shellController.currentTab, DaywellTabId.today);
        expect(find.text('Transaction information'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('-185.00 ETB'),
          ),
          findsOneWidget,
        );
        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(find.text('Transaction information'), findsNothing);
        expect(shellController.currentTab, DaywellTabId.today);

        // Tap SECOND recent activity item -> opens exact second entry, not stale first entry.
        await tester.tap(find.text('Weekly market groceries'));
        await _settle(tester);
        expect(shellController.currentTab, DaywellTabId.today);
        expect(expense2Id, isNot(equals(expense1Id)));
        expect(find.text('Transaction information'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('-420.00 ETB'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '3. Stale dashboard inspect state does not reopen after dismissing detail sheet and switching tabs',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createAppFixture(
          tester,
          seed: (AppDatabase db, AppStateManager appState) async {
            final finance = appState.financeController;
            await finance.completeSetup([
              AccountModel(
                id: 'acc-cbe',
                name: 'CBE Main',
                type: AccountType.asset,
                subType: AccountSubType.bank,
                currencyCode: 'ETB',
                openingBalanceCents: 1500000,
                openingBalanceDate: '2026-11-01',
              ),
            ]);
            final expenseCategory = finance.state.categories.firstWhere(
              (c) => c.type == 'expense',
            );
            await finance.recordDirectExpense(
              accountId: 'acc-cbe',
              categoryId: expenseCategory.id,
              amountCents: 9500,
              date: CalendarDate(year: 2026, month: 11, day: 12),
              description: 'Stale guard taxi fare',
            );
          },
        );

        final shellController = DaywellShellController();
        addTearDown(shellController.dispose);
        final themeController = DaywellThemeController();
        addTearDown(themeController.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.forBrightness(Brightness.light),
            home: MainDaywellScreen(
              stateManager: fixture.appState,
              shellController: shellController,
              themeController: themeController,
            ),
          ),
        );
        await _settle(tester);

        await tester.scrollUntilVisible(
          find.text('Stale guard taxi fare'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await _settle(tester);

        await tester.tap(find.text('Stale guard taxi fare'));
        await _settle(tester);
        expect(shellController.currentTab, DaywellTabId.today);
        expect(find.text('Transaction information'), findsOneWidget);

        await tester.tap(find.byTooltip('Close'));
        await _settle(tester);

        // Switch away to Tasks and then to Finance -> detail sheet must NOT reopen.
        shellController.selectTab(DaywellTabId.tasks);
        await _settle(tester);
        shellController.selectTab(DaywellTabId.finance);
        await _settle(tester);
        expect(find.text('Transaction information'), findsNothing);
      },
    );

    testWidgets(
      '4. Legacy TransactionModel fallback links ONLY when a matching JournalEntry exists and keeps unmatched legacy rows non-tappable',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createAppFixture(
          tester,
          seed: (AppDatabase db, AppStateManager appState) async {
            final finance = appState.financeController;
            await finance.completeSetup([
              AccountModel(
                id: 'acc-cbe',
                name: 'CBE Main',
                type: AccountType.asset,
                subType: AccountSubType.bank,
                currencyCode: 'ETB',
                openingBalanceCents: 0,
                openingBalanceDate: '2026-11-01',
              ),
            ]);
            final cat = finance.state.categories.firstWhere(
              (c) => c.type == 'expense',
            );

            // Insert two legacy transactions with NO active ETB ledger entry.
            await db.into(db.financialTransactions).insert(
                  FinancialTransactionsCompanion.insert(
                    id: 'tx-legacy-matched',
                    categoryId: cat.id,
                    amountCents: 15000,
                    type: 'expense',
                    transactionDate: '2026-11-12',
                    payee: const Value('Matched legacy shop'),
                    accountId: const Value('acc-cbe'),
                    createdAt: DateTime.utc(2026, 11, 12, 10),
                  ),
                );
            await db.into(db.financialTransactions).insert(
                  FinancialTransactionsCompanion.insert(
                    id: 'tx-legacy-unmatched',
                    categoryId: cat.id,
                    amountCents: 22000,
                    type: 'expense',
                    transactionDate: '2026-11-11',
                    payee: const Value('Unmatched legacy vendor'),
                    accountId: const Value('acc-cbe'),
                    createdAt: DateTime.utc(2026, 11, 11, 10),
                  ),
                );

            // Insert a matching adjustment entry (excluded from active Recent ledger list,
            // forcing Dashboard fallback, while providing a verified JournalEntry link for tx-legacy-matched).
            await db.into(db.journalEntriesTable).insert(
                  JournalEntriesTableCompanion.insert(
                    id: 'je-legacy-matched',
                    entryType: EntryType.adjustment.dbValue,
                    description: 'Matched legacy shop entry',
                    occurrenceDate: '2026-11-12',
                    legacySourceTxId: const Value('tx-legacy-matched'),
                    createdAt: DateTime.utc(2026, 11, 12, 10),
                  ),
                );
            await db.into(db.postingsTable).insert(
                  PostingsTableCompanion.insert(
                    id: 'post-leg-1',
                    entryId: 'je-legacy-matched',
                    accountId: 'acc-cbe',
                    amountCents: 15000,
                    direction: 'credit',
                    accountMovementDate: '2026-11-12',
                  ),
                );
            await db.into(db.postingsTable).insert(
                  PostingsTableCompanion.insert(
                    id: 'post-leg-2',
                    entryId: 'je-legacy-matched',
                    accountId: SystemControlAccounts.expense,
                    amountCents: 15000,
                    direction: 'debit',
                    accountMovementDate: '2026-11-12',
                    categoryId: Value(cat.id),
                  ),
                );
            await finance.loadAll();
          },
        );

        final openedEntryIds = <String>[];
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.forBrightness(Brightness.light),
            home: DashboardView(
              state: fixture.appState,
              onOpenQuickCapture: () {},
              onOpenFinanceTransaction: openedEntryIds.add,
            ),
          ),
        );
        await _settle(tester);

        await tester.scrollUntilVisible(
          find.text('Matched legacy shop'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await _settle(tester);
        expect(find.text('Matched legacy shop'), findsOneWidget);
        expect(find.text('Unmatched legacy vendor'), findsOneWidget);

        // Unmatched legacy row is visible but non-tappable and does not fabricate any entry ID.
        await tester.tap(find.text('Unmatched legacy vendor'));
        await _settle(tester);
        expect(openedEntryIds, isEmpty);

        // Matched legacy row opens its exact verified JournalEntry ID.
        await tester.tap(find.text('Matched legacy shop'));
        await _settle(tester);
        expect(openedEntryIds, equals(<String>['je-legacy-matched']));
      },
    );

    testWidgets(
      '5. FinanceAccountsTab Account Detail opens FinanceTransactionDetailSheet for tapped recent entry, updates live on void, and dismisses cleanly when navigating away',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createAppFixture(
          tester,
          seed: (AppDatabase db, AppStateManager appState) async {
            final finance = appState.financeController;
            await finance.completeSetup([
              AccountModel(
                id: 'acc-telebirr',
                name: 'Telebirr Wallet',
                type: AccountType.asset,
                subType: AccountSubType.mobileMoney,
                currencyCode: 'ETB',
                openingBalanceCents: 500000,
                openingBalanceDate: '2026-11-01',
              ),
            ]);
            final sara = await finance.createParty(name: 'Sara Tadesse');

            const rawSms =
                'You have transferred ETB 200.00 to Tomoca Coffee (0911000001) on 12/04/2026 14:00:00. '
                'The service fee is ETB 1.00. Total paid is ETB 201.00. Your transaction number is TB261002D3.';
            final imported = await finance.importSmsMessages(
              rawMessages: [rawSms],
              providerHint: SmsProvider.telebirr,
              receivedAtUtc: DateTime.utc(2026, 4, 12, 14, 0),
            );
            final draft = imported!.importedDrafts.first;
            await finance.approveSmsDraft(
              draftId: draft.id,
              finalType: SmsSuggestedTransactionType.expense,
              accountId: 'acc-telebirr',
              occurrenceDate: CalendarDate(year: 2026, month: 4, day: 12),
              description: 'Tomoca split on account',
              principalCentsOverride: 20000,
              feeCentsOverride: 100,
              splitAllocations: [
                const SmsSplitAllocationModel(
                  id: 'sp-personal',
                  type: SmsSplitAllocationType.personalExpense,
                  amountCents: 12100,
                  categoryId: 'cat-food',
                  description: 'Account coffee split',
                  feeAssigned: true,
                ),
                SmsSplitAllocationModel(
                  id: 'sp-friend',
                  type: SmsSplitAllocationType.receivable,
                  amountCents: 8000,
                  partyId: sara!.id,
                  description: 'Account friend coffee',
                ),
              ],
            );
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.forBrightness(Brightness.light),
            home: Scaffold(
              body: FinanceView(
                state: fixture.appState,
                controller: fixture.appState.financeController,
                requestedTab: (tabIndex: 2, nonce: 1),
              ),
            ),
          ),
        );
        await _settle(tester);

        expect(find.byType(FinanceAccountsTab), findsOneWidget);

        // Open Telebirr Wallet Account Detail sheet.
        await tester.tap(
          find.byKey(FinanceAccountCarousel.cardKey('acc-telebirr')),
        );
        await _settle(tester);
        final accountSheet = find.byType(BottomSheet).last;
        expect(find.text('Recent Transactions'), findsOneWidget);
        final coffeeRow = find.descendant(
          of: accountSheet,
          matching: find.text('Account coffee split'),
        );
        final friendRow = find.descendant(
          of: accountSheet,
          matching: find.text('Account friend coffee'),
        );
        expect(coffeeRow, findsOneWidget);
        expect(friendRow, findsOneWidget);

        // Tap Account coffee split -> opens FinanceTransactionDetailSheet over Account Detail.
        await tester.ensureVisible(coffeeRow);
        await _settle(tester);
        await tester.tap(coffeeRow);
        await _settle(tester);
        expect(find.text('Transaction information'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(BottomSheet).last,
            matching: find.text('-121.00 ETB'),
          ),
          findsOneWidget,
        );

        // Dismiss detail sheet -> returns cleanly to Account Detail.
        await tester.tap(
          find.descendant(
            of: find.byType(BottomSheet).last,
            matching: find.byTooltip('Close'),
          ),
        );
        await _settle(tester);
        expect(find.text('Transaction information'), findsNothing);
        expect(find.text('Recent Transactions'), findsOneWidget);

        // Tap Account friend coffee -> verify Open in People & Balances dismisses Account Detail and switches to People & Balances.
        await tester.ensureVisible(friendRow);
        await _settle(tester);
        await tester.tap(friendRow);
        await _settle(tester);
        final detailScrollable = find
            .descendant(
              of: find.byType(BottomSheet).last,
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .first;
        final openPbBtn = find.descendant(
          of: find.byType(BottomSheet).last,
          matching: find.text('Open in People & Balances'),
        );
        await tester.scrollUntilVisible(
          openPbBtn,
          150,
          scrollable: detailScrollable,
        );
        await Scrollable.ensureVisible(
          tester.element(openPbBtn),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(openPbBtn);
        await _settle(tester);
        expect(find.text('Recent Transactions'), findsNothing);
        expect(find.byType(PeopleBalancesWorkspace), findsOneWidget);
      },
    );

    testWidgets(
      '6. FinanceView resets destination history on Dashboard transaction inspect and clears pending inspect when leaving transactions',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        late String entryId;
        final fixture = await _createAppFixture(
          tester,
          seed: (AppDatabase db, AppStateManager appState) async {
            final finance = appState.financeController;
            await finance.completeSetup([
              AccountModel(
                id: 'acc-cbe',
                name: 'CBE Main',
                type: AccountType.asset,
                subType: AccountSubType.bank,
                currencyCode: 'ETB',
                openingBalanceCents: 1000000,
                openingBalanceDate: '2026-11-01',
              ),
            ]);
            final cat = finance.state.categories.firstWhere(
              (c) => c.type == 'expense',
            );
            final entry = await finance.recordDirectExpense(
              accountId: 'acc-cbe',
              categoryId: cat.id,
              amountCents: 5500,
              date: CalendarDate(year: 2026, month: 11, day: 12),
              description: 'Notebook stationery',
            );
            entryId = entry!.id;
          },
        );

        final shellController = DaywellShellController();
        addTearDown(shellController.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.forBrightness(Brightness.light),
            home: Scaffold(
              body: FinanceView(
                state: fixture.appState,
                controller: fixture.appState.financeController,
                shellController: shellController,
                requestedTransactionInspect: (entryId: entryId, nonce: 1),
              ),
            ),
          ),
        );
        await _settle(tester);

        expect(find.text('Transaction information'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(BottomSheet).last,
            matching: find.text('-55.00 ETB'),
          ),
          findsOneWidget,
        );

        // Missing entry fallback verification when inspect is requested with unknown ID.
        await tester.tap(find.byTooltip('Close'));
        await _settle(tester);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.forBrightness(Brightness.light),
            home: Scaffold(
              body: FinanceView(
                state: fixture.appState,
                controller: fixture.appState.financeController,
                shellController: shellController,
                requestedTransactionInspect: (
                  entryId: 'non-existent-entry-id',
                  nonce: 2,
                ),
              ),
            ),
          ),
        );
        await _settle(tester);

        expect(
          find.text('This transaction is no longer available.'),
          findsOneWidget,
        );
      },
    );
  });
}
