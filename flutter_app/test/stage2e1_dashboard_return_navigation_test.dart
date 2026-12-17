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
import 'package:personal_management_app/main.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/screens/dashboard_view.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/shell/daywell_theme_controller.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_transaction_detail_sheet.dart';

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

typedef _Stage2E1Fixture = ({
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

Future<_Stage2E1Fixture> _createAppFixture(
  WidgetTester tester, {
  Future<void> Function(AppDatabase db, AppStateManager appState)? seed,
}) async {
  final result = await tester.runAsync(() async {
    final tempDir = Directory.systemTemp.createTempSync('daywell_stage2e1_');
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

  group('Stage 2E.1 — Flutter Today Dashboard Return Navigation', () {
    testWidgets(
      '1, 2, 3, 4 & 5. Opens detail over Today while keeping Today active and preserving state, dismisses on Close and system Back without leaving Today, and opens sequential entries cleanly',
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
                openingBalanceCents: 2500000,
                openingBalanceDate: '2026-11-01',
              ),
            ]);
            final expenseCategory = finance.state.categories.firstWhere(
              (c) => c.type == 'expense',
            );
            await finance.recordDirectExpense(
              accountId: 'acc-cbe',
              categoryId: expenseCategory.id,
              amountCents: 18500,
              date: CalendarDate(year: 2026, month: 11, day: 12),
              description: 'Morning espresso',
            );
            await finance.recordDirectExpense(
              accountId: 'acc-cbe',
              categoryId: expenseCategory.id,
              amountCents: 42000,
              date: CalendarDate(year: 2026, month: 11, day: 11),
              description: 'Fresh fruit basket',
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

        // Expand Today's Safe Harbor breakdown to verify Dashboard UI state stays intact.
        final dashboardScrollable = find
            .descendant(
              of: find.byType(DashboardView),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.text('Details'),
          200,
          scrollable: dashboardScrollable,
        );
        await tester.ensureVisible(find.text('Details'));
        await _settle(tester);
        await tester.tap(find.text('Details'));
        await _settle(tester);
        expect(find.text('Hide breakdown'), findsOneWidget);
        expect(find.text('Liquid Cash'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Morning espresso'),
          200,
          scrollable: dashboardScrollable,
        );
        await tester.ensureVisible(find.text('Morning espresso'));
        await _settle(tester);

        // 1 & 2. Tap first transaction -> detail sheet opens over Today; tab stays Today.
        await tester.tap(find.text('Morning espresso'));
        await _settle(tester);
        expect(shellController.currentTab, DaywellTabId.today);
        expect(shellController.tabHistory, <DaywellTabId>[DaywellTabId.today]);
        expect(find.byType(FinanceTransactionsTab), findsNothing);
        expect(find.text('Transaction information'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('-185.00 ETB'),
          ),
          findsOneWidget,
        );

        // 3. Tap Close -> returns directly to Today with breakdown state preserved.
        await tester.tap(find.byTooltip('Close'));
        await _settle(tester);
        expect(find.text('Transaction information'), findsNothing);
        expect(shellController.currentTab, DaywellTabId.today);
        expect(find.byType(DashboardView), findsOneWidget);
        expect(find.text('Hide breakdown'), findsOneWidget);
        expect(find.text('Liquid Cash'), findsOneWidget);

        // 4 & 5. Tap second transaction -> opens exact second entry; system Back dismisses only detail.
        await tester.ensureVisible(find.text('Fresh fruit basket'));
        await _settle(tester);
        await tester.tap(find.text('Fresh fruit basket'));
        await _settle(tester);
        expect(shellController.currentTab, DaywellTabId.today);
        expect(find.text('Transaction information'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('-420.00 ETB'),
          ),
          findsOneWidget,
        );

        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(find.text('Transaction information'), findsNothing);
        expect(shellController.currentTab, DaywellTabId.today);
        expect(find.byType(DashboardView), findsOneWidget);
        expect(find.text('Press back again to exit'), findsNothing);

        // 5b. Re-open first transaction after Back dismissal -> shows first entry cleanly.
        await tester.ensureVisible(find.text('Morning espresso'));
        await _settle(tester);
        await tester.tap(find.text('Morning espresso'));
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
      },
    );

    testWidgets(
      '6. Missing or stale entry references show safe fallback over Today and dismiss back to Today',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createAppFixture(
          tester,
          seed: (AppDatabase db, AppStateManager appState) async {
            await appState.financeController.completeSetup([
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
          },
        );

        final shellController = DaywellShellController();
        addTearDown(shellController.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.forBrightness(Brightness.light),
            home: Builder(
              builder: (BuildContext context) {
                return DashboardView(
                  state: fixture.appState,
                  onOpenQuickCapture: () {},
                  onSelectTab: shellController.selectTab,
                  onOpenFinanceTransaction: (String entryId) {
                    unawaited(
                      FinanceTransactionDetailSheet.show(
                        context,
                        controller: fixture.appState.financeController,
                        initialEntryId: entryId,
                      ),
                    );
                  },
                );
              },
            ),
          ),
        );
        await _settle(tester);

        final dashContext = tester.element(find.byType(DashboardView));
        unawaited(
          FinanceTransactionDetailSheet.show(
            dashContext,
            controller: fixture.appState.financeController,
            initialEntryId: 'stale-missing-entry-id',
          ),
        );
        await _settle(tester);

        expect(shellController.currentTab, DaywellTabId.today);
        expect(
          find.text('This transaction is no longer available.'),
          findsOneWidget,
        );

        await tester.tap(find.text('Close'));
        await _settle(tester);
        expect(
          find.text('This transaction is no longer available.'),
          findsNothing,
        );
        expect(shellController.currentTab, DaywellTabId.today);
        expect(find.byType(DashboardView), findsOneWidget);
      },
    );

    testWidgets(
      '7 & 8. Verified legacy-entry navigation opens FinanceTransactionDetailSheet over Today and unmatched legacy records remain non-navigable',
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

            await db.into(db.financialTransactions).insert(
                  FinancialTransactionsCompanion.insert(
                    id: 'tx-legacy-matched',
                    categoryId: cat.id,
                    amountCents: 15000,
                    type: 'expense',
                    transactionDate: '2026-11-12',
                    payee: const Value('Verified Legacy Shop'),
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
                    payee: const Value('Unmatched Legacy Vendor'),
                    accountId: const Value('acc-cbe'),
                    createdAt: DateTime.utc(2026, 11, 11, 10),
                  ),
                );

            await db.into(db.journalEntriesTable).insert(
                  JournalEntriesTableCompanion.insert(
                    id: 'je-legacy-verified',
                    entryType: EntryType.adjustment.dbValue,
                    description: 'Verified Legacy Shop Entry',
                    occurrenceDate: '2026-11-12',
                    legacySourceTxId: const Value('tx-legacy-matched'),
                    createdAt: DateTime.utc(2026, 11, 12, 10),
                  ),
                );
            await db.into(db.postingsTable).insert(
                  PostingsTableCompanion.insert(
                    id: 'post-leg-1',
                    entryId: 'je-legacy-verified',
                    accountId: 'acc-cbe',
                    amountCents: 15000,
                    direction: 'credit',
                    accountMovementDate: '2026-11-12',
                  ),
                );
            await db.into(db.postingsTable).insert(
                  PostingsTableCompanion.insert(
                    id: 'post-leg-2',
                    entryId: 'je-legacy-verified',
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
          find.text('Verified Legacy Shop'),
          200,
          scrollable: find
              .descendant(
                of: find.byType(DashboardView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await _settle(tester);

        // Unmatched legacy row remains visible and non-navigable.
        await tester.ensureVisible(find.text('Unmatched Legacy Vendor'));
        await _settle(tester);
        await tester.tap(find.text('Unmatched Legacy Vendor'));
        await _settle(tester);
        expect(find.text('Transaction information'), findsNothing);
        expect(shellController.currentTab, DaywellTabId.today);

        // Verified legacy row opens detail sheet over Today without switching tabs.
        await tester.ensureVisible(find.text('Verified Legacy Shop'));
        await _settle(tester);
        await tester.tap(find.text('Verified Legacy Shop'));
        await _settle(tester);
        expect(shellController.currentTab, DaywellTabId.today);
        expect(find.text('Transaction information'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('Verified Legacy Shop Entry'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byTooltip('Close'));
        await _settle(tester);
        expect(find.text('Transaction information'), findsNothing);
        expect(shellController.currentTab, DaywellTabId.today);
      },
    );

    testWidgets(
      '9. Existing Dashboard filtering (excludes voided and adjustment) and 2-item limit remain unchanged while non-income inflows show accurate + sign',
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
                openingBalanceCents: 2500000,
                openingBalanceDate: '2026-11-01',
              ),
            ]);
            final cat = finance.state.categories.firstWhere(
              (c) => c.type == 'expense',
            );

            // 1. Third-oldest valid expense (must be pushed past the 2-item limit).
            await finance.recordDirectExpense(
              accountId: 'acc-cbe',
              categoryId: cat.id,
              amountCents: 5000,
              date: CalendarDate(year: 2026, month: 11, day: 10),
              description: 'Older third expense',
            );
            // 2. Second-newest valid expense.
            final second = await finance.recordDirectExpense(
              accountId: 'acc-cbe',
              categoryId: cat.id,
              amountCents: 30000,
              date: CalendarDate(year: 2026, month: 11, day: 11),
              description: 'Recent refund target',
            );
            // 3. Newest non-income inflow (expense refund) -> must show +120.00 ETB.
            await finance.recordExpenseRefund(
              originalEntryId: second!.id,
              refundAccountId: 'acc-cbe',
              refundCents: 12000,
              date: CalendarDate(year: 2026, month: 11, day: 12),
            );
            // 4. Voided entry (newest date, must still be excluded).
            final voided = await finance.recordDirectExpense(
              accountId: 'acc-cbe',
              categoryId: cat.id,
              amountCents: 99900,
              date: CalendarDate(year: 2026, month: 11, day: 14),
              description: 'Voided hidden entry',
            );
            await finance.voidJournalEntry(voided!.id, 'Duplicate');

            // 5. Adjustment entry (newest date, must still be excluded).
            await db.into(db.journalEntriesTable).insert(
                  JournalEntriesTableCompanion.insert(
                    id: 'je-adj-hidden',
                    entryType: EntryType.adjustment.dbValue,
                    description: 'Adjustment hidden entry',
                    occurrenceDate: '2026-11-15',
                    createdAt: DateTime.utc(2026, 11, 15, 10),
                  ),
                );
            await db.into(db.postingsTable).insert(
                  PostingsTableCompanion.insert(
                    id: 'post-adj-1',
                    entryId: 'je-adj-hidden',
                    accountId: 'acc-cbe',
                    amountCents: 10000,
                    direction: 'debit',
                    accountMovementDate: '2026-11-15',
                  ),
                );
            await db.into(db.postingsTable).insert(
                  PostingsTableCompanion.insert(
                    id: 'post-adj-2',
                    entryId: 'je-adj-hidden',
                    accountId: SystemControlAccounts.equity,
                    amountCents: 10000,
                    direction: 'credit',
                    accountMovementDate: '2026-11-15',
                  ),
                );
            await finance.loadAll();
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.forBrightness(Brightness.light),
            home: DashboardView(
              state: fixture.appState,
              onOpenQuickCapture: () {},
            ),
          ),
        );
        await _settle(tester);

        await tester.scrollUntilVisible(
          find.text('Recent Transactions'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await _settle(tester);

        // Voided and adjustment entries remain excluded.
        expect(find.text('Voided hidden entry'), findsNothing);
        expect(find.text('Adjustment hidden entry'), findsNothing);

        // Top 2 entries visible, third entry hidden behind '+ 1 more transactions'.
        expect(find.text('Recent refund target'), findsOneWidget);
        expect(find.text('Older third expense'), findsNothing);
        expect(find.text('+ 1 more transactions'), findsOneWidget);

        // Non-income inflow (refund) displays +120.00 ETB instead of misleading -120.00 ETB.
        expect(find.text('+120.00 ETB'), findsOneWidget);
        expect(find.text('-120.00 ETB'), findsNothing);
      },
    );
  });
}
