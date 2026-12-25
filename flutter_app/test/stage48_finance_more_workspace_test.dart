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
import 'package:personal_management_app/ui/screens/finance/finance_more_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_navigation.dart';
import 'package:personal_management_app/ui/screens/finance/finance_reports_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_setup_wizard.dart';
import 'package:personal_management_app/ui/screens/finance_view.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_account_carousel.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_phone_navigation.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_shared_widgets.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_workspace_nav_panel.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

Future<({AppDatabase db, FinanceController controller})> _createFixture(
  WidgetTester tester, {
  bool seedSecondAccount = false,
  bool seedPendingSms = false,
  bool seedNonEtbAccount = false,
}) async {
  final result = await tester.runAsync(() async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.ensureInitialized();
    final repo = DriftFinanceRepository(db);
    final controller = FinanceController(repository: repo);
    await controller.completeSetup([
      AccountModel(
        id: 'acc-cbe',
        name: 'CBE Checking 1111',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 200000,
        openingBalanceDate: '2026-11-01',
      ),
      if (seedSecondAccount)
        AccountModel(
          id: 'acc-boa',
          name: 'BOA Savings 4321',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'ETB',
          openingBalanceCents: 800000,
          openingBalanceDate: '2026-11-01',
        ),
    ]);
    await controller.addCategory(
      TransactionCategoryModel(
        id: 'cat-custom-study',
        name: 'Study Books',
        type: 'expense',
        colorHex: '#3B82F6',
      ),
    );
    if (seedPendingSms) {
      await controller.importSmsMessages(
        rawMessages: const <String>[
          'Your account 1****4321 was debited with ETB 250.00 for Grocery. Available Balance: ETB 7,750.00. https://cs.bankofabyssinia.com/slip/?trx=FT26330S48SMS',
        ],
        receivedAtUtc: DateTime.utc(2026, 11, 22, 9, 0),
      );
    }
    if (seedNonEtbAccount) {
      await db.into(db.accountsTable).insert(
            AccountsTableCompanion.insert(
              id: 'acc-legacy-usd',
              name: 'Legacy USD Vault',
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

Widget _wrapMore(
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

  group('Stage 4.8 — Finance More Workspace UI Migration', () {
    testWidgets(
      '1. Uses FinanceThemeScope, grouped surfaces, and zero legacy Material widgets across all FinanceMoreViewMode modes',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1000, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await _createFixture(
          tester,
          seedSecondAccount: true,
          seedPendingSms: true,
        );

        for (final mode in FinanceMoreViewMode.values) {
          await tester.pumpWidget(
            _wrapMore(
              FinanceMoreTab(
                controller: fixture.controller,
                viewMode: mode,
                onOpenAccounts: () {},
                onOpenReports: () {},
                onOpenSmsDrafts: () {},
                onOpenPlan: () {},
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(FinanceThemeScope), findsOneWidget);
          expect(find.byType(DaywellGroupedSection), findsWidgets);
          expect(find.byType(DaywellListRow), findsWidgets);
          expect(find.byType(ListTile), findsNothing);
          expect(find.byType(ChoiceChip), findsNothing);
          expect(find.byType(AlertDialog), findsNothing);
          expect(find.byType(ElevatedButton), findsNothing);

          final allFilled = find.byType(FilledButton);
          final wrappedFilled = find.descendant(
            of: find.byType(DaywellButton),
            matching: find.byType(FilledButton),
          );
          expect(
            wrappedFilled.evaluate().length,
            allFilled.evaluate().length,
          );

          const semantic = DaywellSemanticColors.light();
          final bgBox = tester.widget<ColoredBox>(
            find
                .ancestor(
                  of: find.byType(ListView),
                  matching: find.byType(ColoredBox),
                )
                .first,
          );
          expect(bgBox.color, semantic.groupedBackground);
        }
      },
    );

    testWidgets(
      '2. Preserves all combined More sections, callbacks, and conditional controls',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1000, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await _createFixture(tester, seedSecondAccount: true);
        var openedAccounts = 0;
        var openedReports = 0;
        var openedSms = 0;
        var openedPlan = 0;

        await tester.pumpWidget(
          _wrapMore(
            FinanceMoreTab(
              controller: fixture.controller,
              onOpenAccounts: () => openedAccounts += 1,
              onOpenReports: () => openedReports += 1,
              onOpenSmsDrafts: () => openedSms += 1,
              onOpenPlan: () => openedPlan += 1,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('SMS Inbox'), findsOneWidget);
        expect(find.text('Planning: Budgets, Bills & Goals'), findsOneWidget);
        expect(find.text('Balance Check & Reconciliation'), findsOneWidget);
        expect(find.textContaining('Categories ('), findsOneWidget);
        expect(find.text('Advanced Tools & Setup'), findsOneWidget);
        expect(find.text('Reports, Audit & Exports'), findsOneWidget);
        expect(find.text('Re-open Account Setup'), findsOneWidget);
        expect(find.byType(FinanceCollapsibleCard), findsNWidgets(2));

        await tester.tap(find.text('SMS Inbox'));
        await tester.pump();
        expect(openedSms, 1);

        await tester.tap(find.text('Open Planning'));
        await tester.pump();
        expect(openedPlan, 1);

        await tester.tap(find.text('Reports, Audit & Exports'));
        await tester.pump();
        expect(openedReports, 1);

        await tester.tap(find.text('Balance Check & Reconciliation'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open Accounts'));
        await tester.pump();
        expect(openedAccounts, 1);

        // Without onOpenReports, the conditional row is omitted.
        await tester.pumpWidget(
          _wrapMore(
            FinanceMoreTab(controller: fixture.controller),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Reports, Audit & Exports'), findsNothing);
      },
    );

    testWidgets(
      '3. Category editor sheet uses showDaywellSheet with Finance theme, validation banner, color swatch, and dirty confirmation',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(900, 1800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fixture = await _createFixture(tester);
        await tester.pumpWidget(
          _wrapMore(
            FinanceMoreTab(
              controller: fixture.controller,
              viewMode: FinanceMoreViewMode.categoriesOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('+ Add Category'));
        await tester.pumpAndSettle();

        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsOneWidget);
        expect(find.text('New Category'), findsOneWidget);
        expect(find.byType(ChoiceChip), findsNothing);
        expect(
          find.byType(DaywellSegmentedControl<String>),
          findsNWidgets(2),
        );

        // Empty submit shows inline Finance error banner and keeps sheet open.
        await tester.tap(find.text('Create Category'));
        await tester.pumpAndSettle();
        expect(find.byType(DaywellStatusBanner), findsOneWidget);
        expect(find.text('Enter a category name.'), findsOneWidget);
        expect(find.text('New Category'), findsOneWidget);

        // Select a swatch and type draft text -> Close prompts discard dialog.
        await tester.tap(find.bySemanticsLabel('Teal color (#0D9488)'));
        await tester.pump();
        await tester.enterText(
          find.descendant(
            of: find.byType(DaywellTextField),
            matching: find.byType(TextField),
          ),
          'Transit Pass',
        );
        await tester.pump();

        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Discard Category?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('New Category'), findsOneWidget);

        await tester.tap(find.text('Create Category'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(find.text('New Category'), findsNothing);
        expect(find.text('Transit Pass'), findsOneWidget);
      },
    );

    testWidgets(
      '4. FinancePhoneMoreScreen keeps all secondary destinations, conditional Legacy Archive, Audit & Exports, back navigation, and selected-account context',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 915));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(
          tester,
          seedSecondAccount: true,
          seedPendingSms: true,
          seedNonEtbAccount: true,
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
              onOpenMore: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to Accounts and select the second account.
        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.accounts,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(FinanceAccountsTab), findsOneWidget);

        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await tester.pumpAndSettle();
        final selectedBeforeMore = tester
            .widget<FinanceAccountCarousel>(
              find.byType(FinanceAccountCarousel),
            )
            .selectedAccountId;
        // DriftFinanceRepository.getAccounts orders alphabetically by name,
        // so BOA Savings 4321 is first and CBE Checking 1111 is second.
        expect(selectedBeforeMore, 'acc-cbe');

        // Enter Finance Tools via Stage C7 overflow menu and verify all 8 secondary destinations + setup row.
        await tester.tap(find.byKey(FinanceView.phoneMoreMenuButtonKey));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Finance Tools'));
        await tester.pumpAndSettle();
        expect(find.byType(FinancePhoneMoreScreen), findsOneWidget);

        for (final dest in const [
          FinanceDestination.debtsParties,
          FinanceDestination.reportsStatements,
          FinanceDestination.categories,
          FinanceDestination.balanceCheck,
          FinanceDestination.voidedEntries,
          FinanceDestination.legacyArchive,
          FinanceDestination.auditExports,
          FinanceDestination.smsDrafts,
        ]) {
          final row = find.byKey(FinancePhoneMoreScreen.destinationKey(dest));
          await tester.scrollUntilVisible(
            row,
            120,
            scrollable: find
                .descendant(
                  of: find.byType(FinancePhoneMoreScreen),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          expect(row, findsOneWidget);
        }

        // Open Audit & Exports (backup/restore + SQLite/CSV exports).
        final auditRow = find.byKey(
          FinancePhoneMoreScreen.destinationKey(
            FinanceDestination.auditExports,
          ),
        );
        await tester.scrollUntilVisible(
          auditRow,
          -120,
          scrollable: find
              .descendant(
                of: find.byType(FinancePhoneMoreScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(auditRow);
        await tester.pumpAndSettle();
        await tester.tap(auditRow);
        await tester.pumpAndSettle();
        final reportsTab = tester.widget<FinanceReportsTab>(
          find.byType(FinanceReportsTab),
        );
        expect(reportsTab.viewMode, FinanceReportsViewMode.auditOnly);

        // System back returns to More, then opens Balance Check, then back unwinds.
        expect(
          await shellController.handleSystemBack(),
          DaywellShellBackOutcome.handledByModule,
        );
        await tester.pumpAndSettle();
        expect(find.byType(FinancePhoneMoreScreen), findsOneWidget);

        final balanceCheckRow = find.byKey(
          FinancePhoneMoreScreen.destinationKey(
            FinanceDestination.balanceCheck,
          ),
        );
        await tester.scrollUntilVisible(
          balanceCheckRow,
          120,
          scrollable: find
              .descendant(
                of: find.byType(FinancePhoneMoreScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(balanceCheckRow);
        await tester.pumpAndSettle();
        await tester.tap(balanceCheckRow);
        await tester.pumpAndSettle();
        final moreTab = tester.widget<FinanceMoreTab>(
          find.byType(FinanceMoreTab),
        );
        expect(moreTab.viewMode, FinanceMoreViewMode.balanceCheckOnly);

        expect(
          await shellController.handleSystemBack(),
          DaywellShellBackOutcome.handledByModule,
        );
        await tester.pumpAndSettle();
        expect(find.byType(FinancePhoneMoreScreen), findsOneWidget);

        // Leaving More returns to Accounts with selected account preserved.
        expect(
          await shellController.handleSystemBack(),
          DaywellShellBackOutcome.handledByModule,
        );
        await tester.pumpAndSettle();
        expect(find.byType(FinanceAccountsTab), findsOneWidget);
        final selectedAfterMore = tester
            .widget<FinanceAccountCarousel>(
              find.byType(FinanceAccountCarousel),
            )
            .selectedAccountId;
        expect(selectedAfterMore, 'acc-cbe');

        // Re-open Account Setup keeps accounts safe and presents setup wizard.
        await tester.tap(find.byKey(FinanceView.phoneMoreMenuButtonKey));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Finance Tools'));
        await tester.pumpAndSettle();
        final setupRow = find.byKey(FinancePhoneMoreScreen.reopenSetupKey);
        await tester.scrollUntilVisible(
          setupRow,
          120,
          scrollable: find
              .descendant(
                of: find.byType(FinancePhoneMoreScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(setupRow);
        await tester.pumpAndSettle();
        await tester.tap(setupRow);
        await tester.pumpAndSettle();
        expect(find.text('Re-open Account Setup?'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Open Setup'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(find.byType(FinanceSetupWizard), findsOneWidget);
        expect(fixture.controller.state.accounts.length, 3);
      },
    );

    testWidgets(
      '5. Renders cleanly at 320dp + 200% text scale (light/dark), wide 1024dp layout, >=48dp touch targets, and preserves non-Finance theme isolation',
      (WidgetTester tester) async {
        final fixture = await _createFixture(
          tester,
          seedSecondAccount: true,
          seedPendingSms: true,
        );

        // 320dp narrow phone with 200% text scaling in both light and dark themes.
        await tester.binding.setSurfaceSize(const Size(320, 900));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        for (final brightness in Brightness.values) {
          for (final mode in FinanceMoreViewMode.values) {
            await tester.pumpWidget(
              _wrapMore(
                FinanceMoreTab(
                  controller: fixture.controller,
                  viewMode: mode,
                  onOpenAccounts: () {},
                  onOpenReports: () {},
                  onOpenSmsDrafts: () {},
                  onOpenPlan: () {},
                ),
                brightness: brightness,
                textScale: 2.0,
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
        }

        // Verify >=48dp touch targets on category icon actions.
        await tester.binding.setSurfaceSize(const Size(412, 1200));
        await tester.pumpWidget(
          _wrapMore(
            FinanceMoreTab(
              controller: fixture.controller,
              viewMode: FinanceMoreViewMode.categoriesOnly,
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (final tooltip in const [
          'Edit category',
          'Archive',
          'Delete category',
        ]) {
          final btn = find.byTooltip(tooltip).first;
          final size = tester.getSize(btn);
          expect(size.width, greaterThanOrEqualTo(48.0));
          expect(size.height, greaterThanOrEqualTo(48.0));
        }

        // Wide 1024dp layout keeps FinanceWorkspaceNavPanel intact without Legacy Archive on clean ETB ledger.
        await tester.binding.setSurfaceSize(const Size(1024, 860));
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceView(
              controller: fixture.controller,
              onOpenMore: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(FinanceWorkspaceNavPanel), findsOneWidget);
        expect(find.byType(DaywellWorkspaceNavRow), findsNWidgets(14));
        expect(tester.takeException(), isNull);

        // Non-Finance subtree outside FinanceMoreTab stays isolated from DaywellFinanceTheme.
        var ambientIsFinance = true;
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Column(
                children: [
                  Expanded(
                    child: FinanceMoreTab(controller: fixture.controller),
                  ),
                  Builder(
                    builder: (BuildContext context) {
                      ambientIsFinance = DaywellFinanceTheme.isActive(context);
                      return const Text('Non-Finance Sibling');
                    },
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(ambientIsFinance, isFalse);
        expect(find.text('Non-Finance Sibling'), findsOneWidget);
      },
    );
  });
}
