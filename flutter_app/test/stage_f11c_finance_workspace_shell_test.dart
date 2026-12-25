import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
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
import 'package:personal_management_app/ui/widgets/finance/finance_workspace_content_host.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_workspace_nav_panel.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

Future<({AppDatabase db, FinanceController controller})> _createFixture(
  WidgetTester tester, {
  bool completeSetup = true,
  bool seedNonEtbAccount = false,
  bool seedPendingSmsDraft = false,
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
          openingBalanceCents: 2000000,
          openingBalanceDate: '2026-11-01',
        ),
      ]);
      if (seedNonEtbAccount) {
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
      if (seedPendingSmsDraft) {
        await controller.importSmsMessages(
          rawMessages: const <String>[
            'Your account 1****5678 was debited with ETB 120.00 for Coffee. Available Balance: ETB 19,880.00. https://cs.bankofabyssinia.com/slip/?trx=FT26330F11CSMS',
          ],
          receivedAtUtc: DateTime.utc(2026, 11, 22, 9, 5, 0),
        );
      }
    } else {
      await controller.loadAll();
    }
  });

  return (db: db, controller: controller);
}

DaywellWorkspaceNavRow _navRowFor(
  WidgetTester tester,
  FinanceDestination destination,
) {
  return tester.widget<DaywellWorkspaceNavRow>(
    find
        .ancestor(
          of: find.byKey(FinanceWorkspaceNavPanel.itemKey(destination)),
          matching: find.byType(DaywellWorkspaceNavRow),
        )
        .first,
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage F11C — FinanceView workspace shell integration', () {
    testWidgets(
      '1, 3, 5 & 10. Wide screen shows sidebar beside FinanceWorkspaceContentHost, maps all 14 clean ETB destinations including People & Balances -> PeopleBalancesWorkspace, keeps + Record separate, and reuses single controller',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(
          tester,
          seedPendingSmsDraft: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceView(
              controller: fixture.controller,
              onOpenQuickCapture: () {},
              onOpenMore: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(TabBar), findsNothing);
        expect(find.byType(IndexedStack), findsNothing);
        expect(find.byType(FinanceWorkspaceNavPanel), findsOneWidget);
        expect(find.byType(FinanceWorkspaceContentHost), findsOneWidget);
        expect(find.byType(FinanceOverviewTab), findsOneWidget);
        expect(find.byKey(FinanceView.recordButtonKey), findsNothing);

        // Clean ETB ledger hides conditional Legacy Archive -> 14 nav rows.
        expect(find.byType(DaywellWorkspaceNavRow), findsNWidgets(14));
        expect(
          find.byKey(
            FinanceWorkspaceNavPanel.itemKey(FinanceDestination.legacyArchive),
          ),
          findsNothing,
        );

        // Live SMS drafts badge count rendered on SMS Drafts row.
        expect(_navRowFor(tester, FinanceDestination.smsDrafts).count, 1);

        // Select People & Balances -> opens Stage P5 PeopleBalancesWorkspace.
        final peopleNav = find.byKey(
          FinanceWorkspaceNavPanel.itemKey(FinanceDestination.debtsParties),
        );
        await tester.ensureVisible(peopleNav);
        await tester.tap(peopleNav);
        await tester.pumpAndSettle();
        expect(find.byType(PeopleBalancesWorkspace), findsOneWidget);
        expect(find.text('People & Balances'), findsWidgets);
        expect(
          _navRowFor(tester, FinanceDestination.debtsParties).isSelected,
          isTrue,
        );
        expect(
          _navRowFor(tester, FinanceDestination.overview).isSelected,
          isFalse,
        );

        // Verify all remaining clean ETB destinations open expected screens.
        Future<void> selectAndVerify(
          FinanceDestination destination,
          Finder finder,
        ) async {
          final item = find.byKey(
            FinanceWorkspaceNavPanel.itemKey(destination),
          );
          await tester.ensureVisible(item);
          await tester.tap(item);
          await tester.pumpAndSettle();
          expect(finder, findsOneWidget);
          expect(_navRowFor(tester, destination).isSelected, isTrue);
          expect(
            tester
                .widget<FinanceWorkspaceContentHost>(
                  find.byType(FinanceWorkspaceContentHost),
                )
                .controller,
            same(fixture.controller),
          );
          expect(tester.takeException(), isNull);
        }

        await selectAndVerify(
          FinanceDestination.allTransactions,
          find.byType(FinanceTransactionsTab),
        );
        await selectAndVerify(
          FinanceDestination.smsDrafts,
          find.byType(FinanceSmsDraftsSheet),
        );
        expect(find.byType(DraggableScrollableSheet), findsNothing);
        await selectAndVerify(
          FinanceDestination.accounts,
          find.byType(FinanceAccountsTab),
        );
        await selectAndVerify(
          FinanceDestination.categories,
          find.byType(FinanceMoreTab),
        );
        await selectAndVerify(
          FinanceDestination.budgets,
          find.byType(FinancePlanTab),
        );
        await selectAndVerify(
          FinanceDestination.billsCommitments,
          find.byType(FinancePlanTab),
        );
        await selectAndVerify(
          FinanceDestination.recurringRules,
          find.byType(FinancePlanTab),
        );
        await selectAndVerify(
          FinanceDestination.savingsGoals,
          find.byType(FinancePlanTab),
        );
        await selectAndVerify(
          FinanceDestination.balanceCheck,
          find.byType(FinanceMoreTab),
        );
        await selectAndVerify(
          FinanceDestination.voidedEntries,
          find.byType(FinanceTransactionsTab),
        );
        await selectAndVerify(
          FinanceDestination.reportsStatements,
          find.byType(FinanceReportsTab),
        );
        await selectAndVerify(
          FinanceDestination.auditExports,
          find.byType(FinanceReportsTab),
        );

        // Wide sidebar collapse & expand toggle works cleanly.
        await tester.tap(find.byKey(FinanceView.navToggleButtonKey));
        await tester.pumpAndSettle();
        expect(find.byType(FinanceWorkspaceNavPanel), findsNothing);

        await tester.tap(find.byKey(FinanceView.navToggleButtonKey));
        await tester.pumpAndSettle();
        expect(find.byType(FinanceWorkspaceNavPanel), findsOneWidget);

        // Floating Record (+) FAB inside Finance Transactions opens picker -> FinanceComposerSheet.
        final txNav = find.byKey(
          FinanceWorkspaceNavPanel.itemKey(FinanceDestination.allTransactions),
        );
        await tester.ensureVisible(txNav);
        await tester.tap(txNav);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(FinanceTransactionsTab.recordFabKey));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('Expense'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(FinanceComposerSheet), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. Phone layout (< 840dp) hides permanent sidebar and Drawer, renders 4 primary sections + More button, and unwinds More/secondary back cleanly',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester);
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
        await tester.pumpAndSettle();

        expect(find.byType(FinanceWorkspaceNavPanel), findsNothing);
        expect(find.byType(Drawer), findsNothing);
        expect(find.byKey(FinanceView.navToggleButtonKey), findsNothing);
        expect(find.byType(FinancePhoneSectionControl), findsOneWidget);
        expect(find.byType(FinanceOverviewTab), findsOneWidget);

        // Open dedicated Finance Tools screen via Stage C7 header overflow menu.
        await tester.tap(find.byKey(FinanceView.phoneMoreMenuButtonKey));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Finance Tools'));
        await tester.pumpAndSettle();
        expect(find.byType(FinancePhoneMoreScreen), findsOneWidget);

        // Select People & Balances -> FinancePhoneMoreScreen closes & PeopleBalancesWorkspace opens.
        final peopleMoreRow = find.byKey(
          FinancePhoneMoreScreen.destinationKey(
            FinanceDestination.debtsParties,
          ),
        );
        await tester.ensureVisible(peopleMoreRow);
        await tester.tap(peopleMoreRow);
        await tester.pumpAndSettle();
        expect(find.byType(FinancePhoneMoreScreen), findsNothing);
        expect(find.byType(PeopleBalancesWorkspace), findsOneWidget);

        // System back from People & Balances returns to More, then back to Overview.
        final outcome = await shellController.handleSystemBack();
        await tester.pumpAndSettle();
        expect(outcome, DaywellShellBackOutcome.handledByModule);
        expect(find.byType(FinancePhoneMoreScreen), findsOneWidget);
        expect(find.byType(PeopleBalancesWorkspace), findsNothing);

        final outcome2 = await shellController.handleSystemBack();
        await tester.pumpAndSettle();
        expect(outcome2, DaywellShellBackOutcome.handledByModule);
        expect(find.byType(FinancePhoneMoreScreen), findsNothing);
        expect(find.byType(FinanceOverviewTab), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '4. Conditional Legacy Archive destination appears only when non-ETB or legacy records exist and opens legacyOnly transactions',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(
          tester,
          seedNonEtbAccount: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceView(controller: fixture.controller),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(DaywellWorkspaceNavRow), findsNWidgets(15));
        final legacyItem = find.byKey(
          FinanceWorkspaceNavPanel.itemKey(FinanceDestination.legacyArchive),
        );
        expect(legacyItem, findsOneWidget);

        await tester.ensureVisible(legacyItem);
        await tester.tap(legacyItem);
        await tester.pumpAndSettle();

        final txTab = tester.widget<FinanceTransactionsTab>(
          find.byType(FinanceTransactionsTab),
        );
        expect(txTab.viewMode, FinanceTransactionsViewMode.legacyOnly);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '8. External entry flags requestedTab, requestedShowVoidedNonce, and requestedSmsDraftsNonce route accurately across updates',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester);
        ({int tabIndex, int nonce})? requestedTab = (tabIndex: 4, nonce: 1);
        int? requestedShowVoidedNonce;
        int? requestedSmsDraftsNonce;
        late StateSetter rebuildParent;

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: StatefulBuilder(
              builder: (context, setState) {
                rebuildParent = setState;
                return FinanceView(
                  controller: fixture.controller,
                  requestedTab: requestedTab,
                  requestedShowVoidedNonce: requestedShowVoidedNonce,
                  requestedSmsDraftsNonce: requestedSmsDraftsNonce,
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tab 4 compatibility -> legacyMore -> FinanceMoreTab(all), 0 rows selected.
        final moreTab = tester.widget<FinanceMoreTab>(
          find.byType(FinanceMoreTab),
        );
        expect(moreTab.viewMode, FinanceMoreViewMode.all);
        for (final spec in kFinanceVisibleDestinations) {
          if (spec.destination != FinanceDestination.legacyArchive) {
            expect(_navRowFor(tester, spec.destination).isSelected, isFalse);
          }
        }

        // Update to Show Voided entry route -> dedicated Voided Entries destination.
        rebuildParent(() {
          requestedTab = (tabIndex: 1, nonce: 2);
          requestedShowVoidedNonce = 1;
        });
        await tester.pumpAndSettle();

        final txTab = tester.widget<FinanceTransactionsTab>(
          find.byType(FinanceTransactionsTab),
        );
        expect(txTab.viewMode, FinanceTransactionsViewMode.voidedOnly);
        expect(
          _navRowFor(tester, FinanceDestination.voidedEntries).isSelected,
          isTrue,
        );

        // Update to SMS Drafts notification route -> embedded SMS Drafts destination.
        rebuildParent(() {
          requestedTab = (tabIndex: 0, nonce: 3);
          requestedSmsDraftsNonce = 1;
        });
        await tester.pumpAndSettle();

        final smsSheet = tester.widget<FinanceSmsDraftsSheet>(
          find.byType(FinanceSmsDraftsSheet),
        );
        expect(
          smsSheet.presentationMode,
          FinanceSmsDraftsPresentationMode.embedded,
        );
        expect(
          _navRowFor(tester, FinanceDestination.smsDrafts).isSelected,
          isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '9. Preserves FinanceSetupWizard when incomplete and displays Finance Action Error banner when errorMessage is present',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester, completeSetup: false);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceView(controller: fixture.controller),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(FinanceSetupWizard), findsOneWidget);
        expect(find.byType(FinanceWorkspaceNavPanel), findsNothing);
        expect(find.byKey(FinanceView.navToggleButtonKey), findsNothing);
        expect(find.byKey(FinanceView.recordButtonKey), findsNothing);

        // Complete setup -> workspace shell unlocks immediately.
        await tester.runAsync(() async {
          await fixture.controller.completeSetup([
            AccountModel(
              id: 'acc-cbe-2',
              name: 'CBE Checking',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              openingBalanceCents: 100000,
              openingBalanceDate: '2026-11-01',
            ),
          ]);
        });
        await tester.pumpAndSettle();
        expect(find.byType(FinanceWorkspaceNavPanel), findsOneWidget);
        expect(find.byType(FinanceOverviewTab), findsOneWidget);

        // Trigger a validation failure -> Finance Action Error banner appears.
        await tester.runAsync(() async {
          await fixture.controller.deleteAccount('missing-account-id');
        });
        await tester.pumpAndSettle();
        expect(find.text('Finance Action Error'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
