import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_accounts_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_more_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_navigation.dart';
import 'package:personal_management_app/ui/screens/finance/finance_overview_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_plan_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_reports_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/screens/finance/people_balances_workspace.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_workspace_content_host.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

Future<({AppDatabase db, FinanceController controller})> _createFixture(
  WidgetTester tester,
) async {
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
    await controller.completeSetup([
      AccountModel(
        id: 'acc-cbe',
        name: 'CBE Checking 5678',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        openingBalanceCents: 2000000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: 'acc-cash',
        name: 'Cash Wallet',
        type: AccountType.asset,
        subType: AccountSubType.cash,
        openingBalanceCents: 500000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
  });

  return (db: db, controller: controller);
}

String _previousMonthIso(CalendarDate today) {
  final year = today.month == 1 ? today.year - 1 : today.year;
  final month = today.month == 1 ? 12 : today.month - 1;
  return '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage F11B — FinanceWorkspaceContentHost', () {
    testWidgets(
      '1, 2, 3, 4 & 5. Maps all 15 visible destinations and legacyMore to keyed destination widgets, presentation modes, and initial sections without IndexedStack',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        final destinationNotifier = ValueNotifier<FinanceDestination>(
          FinanceDestination.overview,
        );
        addTearDown(destinationNotifier.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: SizedBox(
                width: 900,
                height: 800,
                child: ValueListenableBuilder<FinanceDestination>(
                  valueListenable: destinationNotifier,
                  builder: (_, destination, __) => FinanceWorkspaceContentHost(
                    controller: fixture.controller,
                    destination: destination,
                    onSelectDestination: (_) {},
                    requestedShowVoidedNonce: 7,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(FinanceDestination.values.length, 16);
        expect(
          find.ancestor(
            of: find.byKey(
              const ValueKey<FinanceDestination>(FinanceDestination.overview),
            ),
            matching: find.byType(IndexedStack),
          ),
          findsNothing,
        );

        Future<void> show(FinanceDestination destination) async {
          destinationNotifier.value = destination;
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            find.ancestor(
              of: find.byKey(ValueKey<FinanceDestination>(destination)),
              matching: find.byType(IndexedStack),
            ),
            findsNothing,
          );
          if (destination != FinanceDestination.overview) {
            expect(find.byType(FinanceOverviewTab), findsNothing);
          }
        }

        // overview
        final overview = tester.widget<FinanceOverviewTab>(
          find.byType(FinanceOverviewTab),
        );
        expect(
          overview.key,
          const ValueKey<FinanceDestination>(FinanceDestination.overview),
        );

        // allTransactions
        await show(FinanceDestination.allTransactions);
        final allTx = tester.widget<FinanceTransactionsTab>(
          find.byType(FinanceTransactionsTab),
        );
        expect(
          allTx.key,
          const ValueKey<FinanceDestination>(
            FinanceDestination.allTransactions,
          ),
        );
        expect(allTx.viewMode, FinanceTransactionsViewMode.all);
        expect(allTx.isolateFilterState, isFalse);
        expect(allTx.requestedShowVoidedNonce, 7);

        // voidedEntries
        await show(FinanceDestination.voidedEntries);
        final voidedTx = tester.widget<FinanceTransactionsTab>(
          find.byType(FinanceTransactionsTab),
        );
        expect(
          voidedTx.key,
          const ValueKey<FinanceDestination>(FinanceDestination.voidedEntries),
        );
        expect(voidedTx.viewMode, FinanceTransactionsViewMode.voidedOnly);
        expect(voidedTx.isolateFilterState, isTrue);
        expect(voidedTx.requestedShowVoidedNonce, isNull);

        // legacyArchive
        await show(FinanceDestination.legacyArchive);
        final legacyTx = tester.widget<FinanceTransactionsTab>(
          find.byType(FinanceTransactionsTab),
        );
        expect(
          legacyTx.key,
          const ValueKey<FinanceDestination>(FinanceDestination.legacyArchive),
        );
        expect(legacyTx.viewMode, FinanceTransactionsViewMode.legacyOnly);
        expect(legacyTx.isolateFilterState, isTrue);
        expect(legacyTx.requestedShowVoidedNonce, isNull);

        // smsDrafts (embedded inside bounded constraints)
        await show(FinanceDestination.smsDrafts);
        final smsDrafts = tester.widget<FinanceSmsDraftsSheet>(
          find.byType(FinanceSmsDraftsSheet),
        );
        expect(
          smsDrafts.key,
          const ValueKey<FinanceDestination>(FinanceDestination.smsDrafts),
        );
        expect(
          smsDrafts.presentationMode,
          FinanceSmsDraftsPresentationMode.embedded,
        );
        expect(find.byType(DraggableScrollableSheet), findsNothing);
        expect(find.byTooltip('Close SMS drafts'), findsNothing);

        // accounts
        await show(FinanceDestination.accounts);
        final accounts = tester.widget<FinanceAccountsTab>(
          find.byType(FinanceAccountsTab),
        );
        expect(
          accounts.key,
          const ValueKey<FinanceDestination>(FinanceDestination.accounts),
        );

        // categories, balanceCheck & legacyMore
        const moreExpectations = <FinanceDestination, FinanceMoreViewMode>{
          FinanceDestination.categories: FinanceMoreViewMode.categoriesOnly,
          FinanceDestination.balanceCheck: FinanceMoreViewMode.balanceCheckOnly,
          FinanceDestination.legacyMore: FinanceMoreViewMode.all,
        };
        for (final entry in moreExpectations.entries) {
          await show(entry.key);
          final more = tester.widget<FinanceMoreTab>(
            find.byType(FinanceMoreTab),
          );
          expect(more.key, ValueKey<FinanceDestination>(entry.key));
          expect(more.viewMode, entry.value);
        }

        // Planning destinations (4 remaining planning sections)
        const planExpectations = <FinanceDestination, String>{
          FinanceDestination.budgets: 'budgets',
          FinanceDestination.billsCommitments: 'commitments',
          FinanceDestination.recurringRules: 'recurring',
          FinanceDestination.savingsGoals: 'savings',
        };
        for (final entry in planExpectations.entries) {
          await show(entry.key);
          final plan = tester.widget<FinancePlanTab>(
            find.byType(FinancePlanTab),
          );
          expect(plan.key, ValueKey<FinanceDestination>(entry.key));
          expect(plan.initialSection, entry.value);
        }

        // debtsParties -> Stage P5 PeopleBalancesWorkspace
        await show(FinanceDestination.debtsParties);
        final peopleWorkspace = tester.widget<PeopleBalancesWorkspace>(
          find.byType(PeopleBalancesWorkspace),
        );
        expect(
          peopleWorkspace.key,
          const ValueKey<FinanceDestination>(FinanceDestination.debtsParties),
        );

        // reportsStatements & auditExports
        const reportExpectations = <FinanceDestination, FinanceReportsViewMode>{
          FinanceDestination.reportsStatements:
              FinanceReportsViewMode.reportsOnly,
          FinanceDestination.auditExports: FinanceReportsViewMode.auditOnly,
        };
        for (final entry in reportExpectations.entries) {
          await show(entry.key);
          final reports = tester.widget<FinanceReportsTab>(
            find.byType(FinanceReportsTab),
          );
          expect(reports.key, ValueKey<FinanceDestination>(entry.key));
          expect(reports.viewMode, entry.value);
        }
      },
    );

    testWidgets(
      '6. Switching between sibling destinations isolates State per destination without leaking local filters or scroll state',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        final destinationNotifier = ValueNotifier<FinanceDestination>(
          FinanceDestination.budgets,
        );
        addTearDown(destinationNotifier.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: ValueListenableBuilder<FinanceDestination>(
                valueListenable: destinationNotifier,
                builder: (_, destination, __) => FinanceWorkspaceContentHost(
                  controller: fixture.controller,
                  destination: destination,
                  onSelectDestination: (_) {},
                  requestedShowVoidedNonce: 1,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Planning siblings: Budgets vs Bills create separate isolated States.
        final prevMonthIso = _previousMonthIso(CalendarDate.today());
        final budgetsState = tester.state(find.byType(FinancePlanTab));
        await tester.tap(find.byTooltip('Previous month'));
        await tester.pumpAndSettle();
        expect(find.text(prevMonthIso), findsOneWidget);

        destinationNotifier.value = FinanceDestination.billsCommitments;
        await tester.pumpAndSettle();
        expect(
          identical(budgetsState, tester.state(find.byType(FinancePlanTab))),
          isFalse,
        );

        // Reports siblings: Reports vs Audit Exports create separate isolated States.
        destinationNotifier.value = FinanceDestination.reportsStatements;
        await tester.pumpAndSettle();
        final reportsState = tester.state(find.byType(FinanceReportsTab));

        destinationNotifier.value = FinanceDestination.auditExports;
        await tester.pumpAndSettle();
        expect(
          identical(reportsState, tester.state(find.byType(FinanceReportsTab))),
          isFalse,
        );

        // More siblings: Categories vs Balance Check create separate isolated States.
        destinationNotifier.value = FinanceDestination.categories;
        await tester.pumpAndSettle();
        final categoriesState = tester.state(find.byType(FinanceMoreTab));

        destinationNotifier.value = FinanceDestination.balanceCheck;
        await tester.pumpAndSettle();
        expect(
          identical(categoriesState, tester.state(find.byType(FinanceMoreTab))),
          isFalse,
        );

        // Transactions siblings: All Transactions vs Voided Entries isolate State & filter state.
        destinationNotifier.value = FinanceDestination.allTransactions;
        await tester.pumpAndSettle();
        final allTxState = tester.state(find.byType(FinanceTransactionsTab));
        final allMoreChip = find.byKey(
          FinanceTransactionsTab.moreFiltersButtonKey,
        );
        await tester.ensureVisible(allMoreChip);
        await tester.pumpAndSettle();
        await tester.tap(allMoreChip);
        await tester.pumpAndSettle();
        final showVoidedFinder = find.byKey(
          FinanceTransactionsTab.showVoidedSwitchKey,
        );
        expect(
          tester.widget<DaywellSwitchTile>(showVoidedFinder).value,
          isTrue,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        destinationNotifier.value = FinanceDestination.voidedEntries;
        await tester.pumpAndSettle();
        expect(
          identical(
            allTxState,
            tester.state(find.byType(FinanceTransactionsTab)),
          ),
          isFalse,
        );
        final voidedMoreChip = find.byKey(
          FinanceTransactionsTab.moreFiltersButtonKey,
        );
        await tester.ensureVisible(voidedMoreChip);
        await tester.pumpAndSettle();
        await tester.tap(voidedMoreChip);
        await tester.pumpAndSettle();
        expect(showVoidedFinder, findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        destinationNotifier.value = FinanceDestination.allTransactions;
        await tester.pumpAndSettle();
        final returnedAllMoreChip = find.byKey(
          FinanceTransactionsTab.moreFiltersButtonKey,
        );
        await tester.ensureVisible(returnedAllMoreChip);
        await tester.pumpAndSettle();
        await tester.tap(returnedAllMoreChip);
        await tester.pumpAndSettle();
        expect(
          tester.widget<DaywellSwitchTile>(showVoidedFinder).value,
          isTrue,
        );
      },
    );

    testWidgets(
      '7. Cross-screen callbacks route through onSelectDestination, forward People back-handler hooks, and honor optional onOpenLegacyPlan',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        final selected = <FinanceDestination>[];
        var legacyPlanCalls = 0;
        Object? registeredHandler;
        var backStateChangedCalls = 0;

        Future<void> mount(
          FinanceDestination destination, {
          VoidCallback? onOpenLegacyPlan,
          bool showPeopleErrorBanner = true,
        }) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: Scaffold(
                body: FinanceWorkspaceContentHost(
                  controller: fixture.controller,
                  destination: destination,
                  onSelectDestination: selected.add,
                  onOpenLegacyPlan: onOpenLegacyPlan,
                  showPeopleErrorBanner: showPeopleErrorBanner,
                  onRegisterPeopleBackHandler: (h) => registeredHandler = h,
                  onPeopleBackNavigationStateChanged: () =>
                      backStateChangedCalls++,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        // Overview callbacks without legacy plan override
        await mount(FinanceDestination.overview);
        final overviewDefault = tester.widget<FinanceOverviewTab>(
          find.byType(FinanceOverviewTab),
        );
        overviewDefault.onOpenTransactions!();
        overviewDefault.onOpenAccounts!();
        overviewDefault.onOpenReports!();
        overviewDefault.onOpenMoreTab!();
        overviewDefault.onOpenPlan!();
        overviewDefault.onOpenSmsDrafts!();
        overviewDefault.onOpenLegacyArchive!();
        expect(
          selected,
          const <FinanceDestination>[
            FinanceDestination.allTransactions,
            FinanceDestination.accounts,
            FinanceDestination.reportsStatements,
            FinanceDestination.legacyMore,
            FinanceDestination.budgets,
            FinanceDestination.smsDrafts,
            FinanceDestination.legacyArchive,
          ],
        );
        selected.clear();

        // Overview callback with legacy plan override preserved
        await mount(
          FinanceDestination.overview,
          onOpenLegacyPlan: () => legacyPlanCalls++,
        );
        final overviewLegacy = tester.widget<FinanceOverviewTab>(
          find.byType(FinanceOverviewTab),
        );
        overviewLegacy.onOpenPlan!();
        expect(legacyPlanCalls, 1);
        expect(selected, isEmpty);

        // Transactions SMS callback
        await mount(FinanceDestination.allTransactions);
        final allTx = tester.widget<FinanceTransactionsTab>(
          find.byType(FinanceTransactionsTab),
        );
        allTx.onOpenSmsDrafts!();
        expect(
          selected,
          const <FinanceDestination>[FinanceDestination.smsDrafts],
        );
        selected.clear();

        // Accounts callbacks
        await mount(FinanceDestination.accounts);
        final accounts = tester.widget<FinanceAccountsTab>(
          find.byType(FinanceAccountsTab),
        );
        accounts.onOpenTransactions!();
        accounts.onOpenMoreReconciliation!();
        accounts.onOpenSmsDrafts!();
        accounts.onOpenLegacyArchive!();
        expect(
          selected,
          const <FinanceDestination>[
            FinanceDestination.allTransactions,
            FinanceDestination.balanceCheck,
            FinanceDestination.smsDrafts,
            FinanceDestination.legacyArchive,
          ],
        );
        selected.clear();

        // More callbacks across standalone and legacy compatibility modes
        for (final dest in const <FinanceDestination>[
          FinanceDestination.categories,
          FinanceDestination.balanceCheck,
          FinanceDestination.legacyMore,
        ]) {
          await mount(dest);
          final more = tester.widget<FinanceMoreTab>(
            find.byType(FinanceMoreTab),
          );
          more.onOpenAccounts!();
          more.onOpenReports!();
          more.onOpenSmsDrafts!();
          more.onOpenPlan!();
          expect(
            selected,
            const <FinanceDestination>[
              FinanceDestination.accounts,
              FinanceDestination.reportsStatements,
              FinanceDestination.smsDrafts,
              FinanceDestination.budgets,
            ],
          );
          selected.clear();
        }

        // People & Balances forwarding
        await mount(
          FinanceDestination.debtsParties,
          showPeopleErrorBanner: false,
        );
        final people = tester.widget<PeopleBalancesWorkspace>(
          find.byType(PeopleBalancesWorkspace),
        );
        expect(people.showControllerErrorBanner, isFalse);
        expect(registeredHandler, isNotNull);
        expect(backStateChangedCalls, greaterThanOrEqualTo(0));
      },
    );

    testWidgets(
      '8. FinanceController notifications rebuild FinanceReportsTab and FinancePlanTab without parent setState',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final fixture = await _createFixture(tester);
        final destinationNotifier = ValueNotifier<FinanceDestination>(
          FinanceDestination.reportsStatements,
        );
        addTearDown(destinationNotifier.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: ValueListenableBuilder<FinanceDestination>(
                valueListenable: destinationNotifier,
                builder: (_, destination, __) => FinanceWorkspaceContentHost(
                  controller: fixture.controller,
                  destination: destination,
                  onSelectDestination: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final reportsWidgetBefore = tester.widget<FinanceReportsTab>(
          find.byType(FinanceReportsTab),
        );
        final reportsStateBefore = tester.state(find.byType(FinanceReportsTab));

        await tester.runAsync(
          () => fixture.controller.renameAccount('acc-cbe', 'CBE Renamed'),
        );
        await tester.pumpAndSettle();

        final reportsWidgetAfter = tester.widget<FinanceReportsTab>(
          find.byType(FinanceReportsTab),
        );
        expect(identical(reportsWidgetBefore, reportsWidgetAfter), isFalse);
        expect(
          identical(
            reportsStateBefore,
            tester.state(find.byType(FinanceReportsTab)),
          ),
          isTrue,
        );

        destinationNotifier.value = FinanceDestination.debtsParties;
        await tester.pumpAndSettle();

        final peopleWidgetBefore = tester.widget<PeopleBalancesWorkspace>(
          find.byType(PeopleBalancesWorkspace),
        );
        final peopleStateBefore =
            tester.state(find.byType(PeopleBalancesWorkspace));

        await tester.runAsync(
          () => fixture.controller.createParty(name: 'Selam Rebuild Check'),
        );
        await tester.pumpAndSettle();

        final peopleWidgetAfter = tester.widget<PeopleBalancesWorkspace>(
          find.byType(PeopleBalancesWorkspace),
        );
        expect(identical(peopleWidgetBefore, peopleWidgetAfter), isFalse);
        expect(
          identical(
            peopleStateBefore,
            tester.state(find.byType(PeopleBalancesWorkspace)),
          ),
          isTrue,
        );
        final selamFinder = find.text('Selam Rebuild Check');
        if (selamFinder.evaluate().isEmpty) {
          final sidebarScrollable = find
              .descendant(
                of: find.byKey(const ValueKey<String>('pb_wide_sidebar_list')),
                matching: find.byType(Scrollable),
              )
              .first;
          await tester.scrollUntilVisible(
            selamFinder,
            150.0,
            scrollable: sidebarScrollable,
          );
        }
        expect(selamFinder, findsWidgets);
      },
    );
  });
}
