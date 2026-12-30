import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/raw_database_recovery_exporter.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/main.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/screens/finance/finance_account_management_screen.dart';
import 'package:personal_management_app/ui/screens/finance/finance_accounts_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_composer_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_more_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_navigation.dart';
import 'package:personal_management_app/ui/screens/finance/finance_overview_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_plan_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_reports_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_setup_wizard.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/screens/finance/people_balances_workspace.dart';
import 'package:personal_management_app/ui/screens/finance_view.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_phone_navigation.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_workspace_nav_panel.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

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

Future<void> _settle(WidgetTester tester) {
  return tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

Future<({AppDatabase db, FinanceController controller})> _createFinanceFixture(
  WidgetTester tester, {
  bool completeSetup = true,
  bool seedPendingSms = false,
  bool seedNonEtb = false,
  bool seedParty = false,
  bool seedReceivable = false,
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  final controller = FinanceController(
    repository: DriftFinanceRepository(db),
  );
  addTearDown(() async {
    controller.dispose();
    await tester.runAsync(
      () => db.close().timeout(const Duration(seconds: 10)),
    );
  });

  await tester.runAsync(() async {
    await db.ensureInitialized();
    if (completeSetup) {
      await controller.completeSetup([
        AccountModel(
          id: 'acc-cbe',
          name: 'CBE Checking 5678',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          openingBalanceCents: 2500000,
          openingBalanceDate: '2026-11-01',
        ),
      ]);
      if (seedPendingSms) {
        await controller.importSmsMessages(
          rawMessages: const <String>[
            'Your account 1****5678 was debited with ETB 120.00 for Coffee. Available Balance: ETB 24,880.00. https://cs.bankofabyssinia.com/slip/?trx=FT26330S23SMS',
          ],
          receivedAtUtc: DateTime.utc(2026, 11, 22, 9, 5, 0),
        );
      }
      if (seedNonEtb) {
        await db.into(db.accountsTable).insert(
              AccountsTableCompanion.insert(
                id: 'acc-usd',
                name: 'Legacy USD Account',
                type: 'asset',
                subType: const Value('bank'),
                currencyCode: const Value('USD'),
                openingBalanceCents: const Value(50000),
                openingBalanceDate: const Value('2026-10-01'),
                createdAt: DateTime.utc(2026, 10, 1),
              ),
            );
        await controller.loadAll();
      }
      if (seedParty) {
        await controller.createParty(name: 'Mekdes Tadesse');
      }
      if (seedReceivable) {
        final party = await controller.createParty(name: 'Selam Bekele');
        if (party != null) {
          await controller.lendMoney(
            partyId: party.id,
            sourceAccountId: 'acc-cbe',
            amountCents: 50000,
            date: CalendarDate.today(),
            description: 'Short loan',
          );
        }
      }
    } else {
      await controller.loadAll();
    }
  });

  return (db: db, controller: controller);
}

Future<({AppStateManager state, Directory tempDir})> _createShellFixture(
  WidgetTester tester, {
  bool completeSetup = true,
}) async {
  final result = await tester.runAsync(() async {
    final tempDir = Directory.systemTemp.createTempSync('daywell_stage23_');
    final docsDir = Directory(p.join(tempDir.path, 'docs'))..createSync();
    final supportDir = Directory(p.join(tempDir.path, 'support'))..createSync();
    final db = AppDatabase(NativeDatabase.memory());
    final state = AppStateManager(
      db: db,
      recoveryExporter: RawDatabaseRecoveryExporter(
        documentsDirProvider: () async => docsDir,
        supportDirProvider: () async => supportDir,
      ),
      notificationService: _NoOpNotificationService(),
    );
    await db.ensureInitialized().timeout(const Duration(seconds: 20));
    await state.initialize().timeout(const Duration(seconds: 20));
    if (completeSetup) {
      await state.financeController.completeSetup([
        AccountModel(
          id: 'acc-cbe',
          name: 'CBE Main',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          openingBalanceCents: 1500000,
          openingBalanceDate: '2026-11-01',
        ),
      ]);
    }
    return (state: state, tempDir: tempDir);
  });

  final created = result!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    if (!created.state.isDisposed) {
      await tester.runAsync(
        () => created.state.disposeAsync().timeout(const Duration(seconds: 10)),
      );
    }
    if (created.tempDir.existsSync()) {
      created.tempDir.deleteSync(recursive: true);
    }
  });
  return created;
}

class _ObserverNavigatorSpy extends NavigatorObserver {
  int pushCount = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) {
      pushCount += 1;
    }
    super.didPush(route, previousRoute);
  }
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 2.3 — Finance Phone Navigation (< 840dp)', () {
    testWidgets(
      '1, 2 & 10. Four primary sections map cleanly, keep 5 global bottom destinations visible, do not push Navigator routes, and do not loop on Android Back',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final created = await _createShellFixture(tester);
        final shell = DaywellShellController();
        addTearDown(shell.dispose);
        final spy = _ObserverNavigatorSpy();

        await tester.pumpWidget(
          DaywellApp(
            stateManager: created.state,
            shellController: shell,
          ),
        );
        await _settle(tester);

        // Attach spy to the MaterialApp Navigator cleanly by wrapping or checking initial state.
        // Switch from Today -> Finance using global 5-tab NavigationBar.
        final navBarFinder = find.byType(NavigationBar);
        expect(navBarFinder, findsOneWidget);
        for (final label in const [
          'Today',
          'Tasks',
          'Calendar',
          'Notes',
          'Finance',
        ]) {
          expect(
            find.descendant(of: navBarFinder, matching: find.text(label)),
            findsOneWidget,
          );
        }

        await tester.tap(
          find.descendant(of: navBarFinder, matching: find.text('Finance')),
        );
        await _settle(tester);

        expect(find.byType(FinanceView), findsOneWidget);
        expect(find.byType(FinanceOverviewTab), findsOneWidget);
        expect(find.byType(FinancePhoneSectionControl), findsOneWidget);
        expect(find.byType(Drawer), findsNothing);
        expect(find.byKey(FinanceView.navToggleButtonKey), findsNothing);

        // Verify global 5-tab bottom NavigationBar stays visible inside Finance
        // and Navigator has no pushed detail routes on top of primary sections.
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(
          Navigator.of(tester.element(find.byType(FinanceView))).canPop(),
          isFalse,
        );

        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.accounts,
            ),
          ),
        );
        await _settle(tester);
        expect(find.byType(FinanceAccountsTab), findsOneWidget);

        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.transactions,
            ),
          ),
        );
        await _settle(tester);
        expect(find.byType(FinanceTransactionsTab), findsOneWidget);

        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.plan,
            ),
          ),
        );
        await _settle(tester);
        expect(find.byType(FinancePlanTab), findsOneWidget);
        expect(find.text('Safe Harbor Planning Horizon'), findsOneWidget);
        for (final subLabel in const [
          'All',
          'Budgets',
          'Bills',
          'Recurring',
          'Savings',
        ]) {
          expect(find.text(subLabel), findsOneWidget);
        }

        // Switching primary sections does not push Navigator detail routes.
        expect(
          Navigator.of(tester.element(find.byType(FinanceView))).canPop(),
          isFalse,
        );

        // Pressing Android Back from Plan must NOT cycle through Transactions -> Accounts -> Overview;
        // it exits Finance cleanly back to the global shell history (Today).
        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(shell.currentTab, DaywellTabId.today);
        expect(tester.takeException(), isNull);

        // Also verify explicitly with a NavigatorObserver on standalone FinanceView.
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            navigatorObservers: <NavigatorObserver>[spy],
            home: FinanceView(controller: created.state.financeController),
          ),
        );
        await _settle(tester);
        final initialPushes = spy.pushCount;
        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.accounts,
            ),
          ),
        );
        await _settle(tester);
        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.transactions,
            ),
          ),
        );
        await _settle(tester);
        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.plan,
            ),
          ),
        );
        await _settle(tester);
        expect(spy.pushCount, initialPushes);
      },
    );

    testWidgets(
      '3 & 7. Dedicated More screen exposes all secondary destinations, conditional Legacy Archive, Audit & Exports portability, Re-open Account Setup confirmation, and predictable Back unwinding',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFinanceFixture(
          tester,
          seedPendingSms: true,
          seedNonEtb: true,
        );
        final shellController = DaywellShellController(
          initialTab: DaywellTabId.finance,
        );
        addTearDown(shellController.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceView(
              controller: fixture.controller,
              shellController: shellController,
            ),
          ),
        );
        await _settle(tester);

        // Switch primary section to Accounts, then open More.
        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.accounts,
            ),
          ),
        );
        await _settle(tester);
        expect(find.byType(FinanceAccountsTab), findsOneWidget);

        await tester.tap(find.byKey(FinanceView.phoneMoreMenuButtonKey));
        await _settle(tester);
        await tester.tap(find.text('Finance Tools'));
        await _settle(tester);
        expect(find.byType(FinancePhoneMoreScreen), findsOneWidget);

        // Verify all 8 secondary destinations + Re-open Account Setup are exposed.
        for (final dest in const [
          FinanceDestination.debtsParties,
          FinanceDestination.reportsStatements,
          FinanceDestination.smsDrafts,
          FinanceDestination.categories,
          FinanceDestination.balanceCheck,
          FinanceDestination.voidedEntries,
          FinanceDestination.legacyArchive,
          FinanceDestination.auditExports,
        ]) {
          final row = find.byKey(FinancePhoneMoreScreen.destinationKey(dest));
          await tester.scrollUntilVisible(
            row,
            150,
            scrollable: find
                .descendant(
                  of: find.byType(FinancePhoneMoreScreen),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.ensureVisible(row);
          await _settle(tester);
          expect(row, findsOneWidget);
          if (dest == FinanceDestination.auditExports) {
            // Audit & Exports mentions Finance-only JSON backup & restore.
            expect(
              find.textContaining('Finance-only JSON backup & restore'),
              findsOneWidget,
            );
          }
        }

        // Tap Balance Check from More -> opens Balance Check screen.
        final balanceCheckRow = find.byKey(
          FinancePhoneMoreScreen.destinationKey(
            FinanceDestination.balanceCheck,
          ),
        );
        await tester.scrollUntilVisible(
          balanceCheckRow,
          -150,
          scrollable: find
              .descendant(
                of: find.byType(FinancePhoneMoreScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(balanceCheckRow);
        await _settle(tester);
        await tester.tap(balanceCheckRow);
        await _settle(tester);
        expect(
          tester.widget<FinanceMoreTab>(find.byType(FinanceMoreTab)).viewMode,
          FinanceMoreViewMode.balanceCheckOnly,
        );

        // System Back unwinds Balance Check -> More -> originating Accounts primary section.
        expect(
          await shellController.handleSystemBack(),
          DaywellShellBackOutcome.handledByModule,
        );
        await _settle(tester);
        expect(find.byType(FinancePhoneMoreScreen), findsOneWidget);

        expect(
          await shellController.handleSystemBack(),
          DaywellShellBackOutcome.handledByModule,
        );
        await _settle(tester);
        expect(find.byType(FinancePhoneMoreScreen), findsNothing);
        expect(find.byType(FinanceAccountsTab), findsOneWidget);

        // Verify Re-open Account Setup confirmation resets setup while keeping accounts intact.
        await tester.tap(find.byKey(FinanceView.phoneMoreMenuButtonKey));
        await _settle(tester);
        await tester.tap(find.text('Finance Tools'));
        await _settle(tester);
        final setupRow = find.byKey(FinancePhoneMoreScreen.reopenSetupKey);
        await tester.scrollUntilVisible(
          setupRow,
          150,
          scrollable: find
              .descendant(
                of: find.byType(FinancePhoneMoreScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(setupRow);
        await _settle(tester);
        await tester.tap(setupRow);
        await _settle(tester);
        expect(find.text('Re-open Account Setup?'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, 'Open Setup'));
        final resetWatch = Stopwatch()..start();
        while (fixture.controller.state.isSetupCompleted &&
            resetWatch.elapsed < const Duration(seconds: 10)) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
        }
        await _settle(tester);
        expect(find.byType(FinanceSetupWizard), findsOneWidget);
        expect(fixture.controller.state.accounts, isNotEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '4. Direct person assignment remains accessible during transaction entry (+ Record -> Split / Lend / Borrow)',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFinanceFixture(tester, seedParty: true);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceView(controller: fixture.controller),
          ),
        );
        await _settle(tester);

        expect(find.byKey(FinanceView.recordButtonKey), findsNothing);
        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.transactions,
            ),
          ),
        );
        await _settle(tester);
        await tester.tap(find.byKey(FinanceTransactionsTab.recordFabKey));
        await _settle(tester);
        expect(find.byType(FinanceComposerSheet), findsOneWidget);

        // Switch composer mode to Split Expense via More -> person/party selector + New Person button appear.
        final moreBtn = find.byKey(FinanceComposerSheet.moreTypesButtonKey);
        await tester.tap(moreBtn);
        await _settle(tester);
        await tester.tap(
          find.descendant(
            of: find.byType(DaywellActionSheet<FinanceComposerMode>),
            matching: find.text('Split Expense'),
          ),
        );
        await _settle(tester);
        expect(
          find.descendant(of: moreBtn, matching: find.text('Split Expense')),
          findsOneWidget,
        );
        expect(find.text('Split With (Person / Party)'), findsOneWidget);
        expect(find.text('Mekdes Tadesse'), findsWidgets);
        expect(find.text('+ New Person'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '5 & 6. Contextual shortcuts from Overview (Owed to You, Full Report), Transactions (SMS Drafts), and Accounts (Balance Check) navigate and unwind cleanly',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFinanceFixture(
          tester,
          seedPendingSms: true,
          seedReceivable: true,
        );
        final shellController = DaywellShellController(
          initialTab: DaywellTabId.finance,
        );
        addTearDown(shellController.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceView(
              controller: fixture.controller,
              shellController: shellController,
            ),
          ),
        );
        await _settle(tester);

        // Overview -> Owed to You -> single receivable focuses Selam & opens
        // its debt detail sheet -> close sheet -> Back (People list) -> Back
        // (Overview).
        final owedBtn = find.byKey(
          const ValueKey<String>('finance_overview_owed_to_you_btn'),
        );
        expect(owedBtn, findsOneWidget);
        await tester.tap(owedBtn);
        await _settle(tester);
        expect(find.byType(PeopleBalancesWorkspace), findsOneWidget);

        await tester.tap(find.byTooltip('Close details'));
        await _settle(tester);
        await tester.tap(find.byKey(FinanceView.phoneBackButtonKey));
        await _settle(tester);
        expect(find.byType(PeopleBalancesWorkspace), findsOneWidget);

        await tester.tap(find.byKey(FinanceView.phoneBackButtonKey));
        await _settle(tester);
        expect(find.byType(FinanceOverviewTab), findsOneWidget);

        // Overview -> Full Report -> Reports & Statements -> Back -> Overview
        final fullReportBtn = find.text('Full Report');
        await tester.scrollUntilVisible(
          fullReportBtn,
          150,
          scrollable: find
              .descendant(
                of: find.byType(FinanceOverviewTab),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await _settle(tester);
        await tester.ensureVisible(fullReportBtn);
        await _settle(tester);
        await tester.tap(fullReportBtn);
        await _settle(tester);
        expect(find.byType(FinanceReportsTab), findsOneWidget);

        expect(
          await shellController.handleSystemBack(),
          DaywellShellBackOutcome.handledByModule,
        );
        await _settle(tester);
        expect(find.byType(FinanceOverviewTab), findsOneWidget);

        // Transactions -> Needs Review / SMS Import -> Back -> Transactions
        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.transactions,
            ),
          ),
        );
        await _settle(tester);
        expect(find.byType(FinanceTransactionsTab), findsOneWidget);
        expect(find.text('Needs Review (1)'), findsNothing);
        expect(
          find.byKey(FinanceTransactionsTab.pendingSmsBannerKey),
          findsNothing,
        );
        expect(find.byKey(FinanceView.phoneSmsInboxBadgeKey), findsOneWidget);
        expect(find.byTooltip('SMS Inbox (1)'), findsOneWidget);
        await tester.tap(find.byKey(FinanceView.phoneSmsInboxButtonKey));
        await _settle(tester);
        expect(find.byType(FinanceSmsDraftsSheet), findsOneWidget);

        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(find.byType(FinanceTransactionsTab), findsOneWidget);

        // Accounts -> Finance More -> Account Management -> Balance Check -> Back
        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.accounts,
            ),
          ),
        );
        await _settle(tester);
        expect(find.byType(FinanceAccountsTab), findsOneWidget);
        expect(
          find.byKey(
            const ValueKey<String>('finance_accounts_balance_check_btn'),
          ),
          findsNothing,
        );

        await tester.tap(find.byKey(FinanceView.phoneMoreMenuButtonKey));
        await _settle(tester);
        await tester.tap(find.text('Finance Tools'));
        await _settle(tester);
        await tester.tap(
          find.byKey(FinancePhoneMoreScreen.accountManagementKey),
        );
        await _settle(tester);
        final accountMgmtBalanceCheckRow = find.byKey(
          FinanceAccountManagementScreen.balanceCheckRowKey,
        );
        await Scrollable.ensureVisible(
          tester.element(accountMgmtBalanceCheckRow),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(accountMgmtBalanceCheckRow);
        await _settle(tester);
        expect(
          tester.widget<FinanceMoreTab>(find.byType(FinanceMoreTab)).viewMode,
          FinanceMoreViewMode.balanceCheckOnly,
        );

        expect(
          await shellController.handleSystemBack(),
          DaywellShellBackOutcome.handledByModule,
        );
        await _settle(tester);
        expect(find.byType(FinanceAccountsTab), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '8, 9 & 10. Wide breakpoints (>= 600dp NavigationRail and >= 840dp FinanceWorkspaceNavPanel sidebar) remain unchanged',
      (WidgetTester tester) async {
        // 600dp-839dp: global NavigationRail + Finance compact <840dp phone nav
        await tester.binding.setSurfaceSize(const Size(700, 900));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final created = await _createShellFixture(tester);
        final shell = DaywellShellController(initialTab: DaywellTabId.finance);
        addTearDown(shell.dispose);

        await tester.pumpWidget(
          DaywellApp(
            stateManager: created.state,
            shellController: shell,
          ),
        );
        await _settle(tester);

        expect(find.byType(NavigationRail), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);
        expect(find.byType(FinanceWorkspaceNavPanel), findsNothing);
        expect(find.byType(FinancePhoneSectionControl), findsOneWidget);

        // >= 840dp: global NavigationRail + FinanceWorkspaceNavPanel sidebar
        await tester.binding.setSurfaceSize(const Size(1100, 860));
        await _settle(tester);
        expect(find.byType(NavigationRail), findsOneWidget);
        expect(find.byType(FinanceWorkspaceNavPanel), findsOneWidget);
        expect(find.byType(FinancePhoneSectionControl), findsNothing);
        expect(find.byKey(FinanceView.navToggleButtonKey), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '11. Large text scaling (1.8x) and narrow viewport (320dp) activate accessible picker fallback without overflow while preserving >=48dp touch targets',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 740));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFinanceFixture(tester);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            builder: (BuildContext context, Widget? child) {
              final data = MediaQuery.of(context);
              return MediaQuery(
                data: data.copyWith(textScaler: const TextScaler.linear(1.8)),
                child: child!,
              );
            },
            home: FinanceView(controller: fixture.controller),
          ),
        );
        await _settle(tester);

        final pickerFinder =
            find.byKey(FinancePhoneSectionControl.pickerButtonKey);
        expect(pickerFinder, findsOneWidget);
        expect(
          tester.getSize(pickerFinder).height,
          greaterThanOrEqualTo(48.0),
        );
        expect(
          tester.getSize(find.byKey(FinanceView.phoneSmsInboxButtonKey)).height,
          greaterThanOrEqualTo(48.0),
        );
        expect(
          tester.getSize(find.byKey(FinanceView.phoneMoreMenuButtonKey)).height,
          greaterThanOrEqualTo(48.0),
        );

        await tester.tap(pickerFinder);
        await _settle(tester);
        await tester.tap(find.text('Accounts').last);
        await _settle(tester);
        expect(find.byType(FinanceAccountsTab), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '12. Non-Finance screens remain visually untouched and outside DaywellFinanceTheme scope',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final created = await _createShellFixture(tester);
        final shell = DaywellShellController();
        addTearDown(shell.dispose);

        await tester.pumpWidget(
          DaywellApp(
            stateManager: created.state,
            shellController: shell,
          ),
        );
        await _settle(tester);

        // Today / Tasks / Calendar / Notes do not inherit DaywellFinanceThemeMarker.
        final todayContext = tester.element(find.text('Today').first);
        expect(DaywellFinanceTheme.isActive(todayContext), isFalse);

        // Enter Finance -> DaywellFinanceThemeMarker active inside FinanceView.
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Finance'),
          ),
        );
        await _settle(tester);
        final financeContext = tester.element(find.byType(FinanceOverviewTab));
        expect(DaywellFinanceTheme.isActive(financeContext), isTrue);

        // Switch to Tasks -> non-Finance remains cleanly outside DaywellFinanceTheme.
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Tasks'),
          ),
        );
        await _settle(tester);
        final tasksContext = tester.element(find.text('Tasks').first);
        expect(DaywellFinanceTheme.isActive(tasksContext), isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
