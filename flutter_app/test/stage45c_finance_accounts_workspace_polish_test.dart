import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_account_management_screen.dart';
import 'package:personal_management_app/ui/screens/finance/finance_accounts_tab.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_account_carousel.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_account_transaction_history.dart';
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
  double devicePixelRatio = 2.0,
  bool wrapInFinanceScope = true,
}) {
  Widget body = Scaffold(body: SafeArea(child: child));
  if (wrapInFinanceScope) {
    body = FinanceThemeScope(child: body);
  }
  return MaterialApp(
    theme: DaywellTheme.light,
    darkTheme: DaywellTheme.dark,
    themeMode: themeMode,
    builder: (BuildContext context, Widget? widget) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(
          textScaler: TextScaler.linear(textScale),
          devicePixelRatio: devicePixelRatio,
        ),
        child: widget!,
      );
    },
    home: body,
  );
}

Future<({AppDatabase db, FinanceController controller})> _createPolishFixture(
  WidgetTester tester, {
  bool seedSmsDiscrepancy = false,
  bool seedLegacyEntries = false,
  bool seedArchivedAndLegacyAccount = false,
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  final controller = FinanceController(
    repository: DriftFinanceRepository(db),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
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
      AccountModel(
        id: 'acc-vault',
        name: 'Emergency Vault',
        type: AccountType.asset,
        subType: AccountSubType.savingsVault,
        openingBalanceCents: 1200000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);

    await controller.recordDirectIncome(
      accountId: 'acc-cbe',
      categoryId: 'cat-salary',
      amountCents: 1000000,
      date: today,
      description: 'Monthly Salary Deposit',
    );
    await controller.recordDirectExpense(
      accountId: 'acc-cbe',
      categoryId: 'cat-food',
      amountCents: 12500,
      date: today,
      description: 'Tomoca Coffee',
    );
    await controller.recordDirectExpense(
      accountId: 'acc-telebirr',
      categoryId: 'cat-transport',
      amountCents: 5000,
      date: today,
      description: 'Ride Trip',
    );

    if (seedSmsDiscrepancy) {
      await controller.importSmsMessages(
        rawMessages: const <String>[
          'You have transferred ETB 200.00 to Tomoca Coffee (0911000001) '
              'on 12/04/2026 14:00:00. Your current balance is ETB 6,500.00. '
              'Your transaction number is TB261002D4.',
        ],
        providerHint: SmsProvider.telebirr,
        receivedAtUtc: DateTime.utc(2026, 4, 12, 14, 0),
      );
    }

    if (seedLegacyEntries) {
      final createdAtCbe = DateTime.utc(2026, 9, 15);
      await db.into(db.accountsTable).insert(
            AccountsTableCompanion.insert(
              id: 'acc-usd-wire',
              name: 'Legacy USD Wire',
              type: 'asset',
              subType: const Value('bank'),
              currencyCode: const Value('USD'),
              openingBalanceDate: const Value('2026-09-01'),
              createdAt: createdAtCbe,
            ),
          );
      await db.into(db.journalEntriesTable).insert(
            JournalEntriesTableCompanion.insert(
              id: 'je-legacy-cbe',
              entryType: 'transfer',
              description: 'Legacy USD Wire on CBE',
              occurrenceDate: '2026-09-15',
              createdAt: createdAtCbe,
            ),
          );
      await db.into(db.postingsTable).insert(
            PostingsTableCompanion.insert(
              id: 'p-leg-cbe-dr',
              entryId: 'je-legacy-cbe',
              accountId: 'acc-usd-wire',
              amountCents: 10000,
              direction: 'debit',
              accountMovementDate: '2026-09-15',
            ),
          );
      await db.into(db.postingsTable).insert(
            PostingsTableCompanion.insert(
              id: 'p-leg-cbe-cr',
              entryId: 'je-legacy-cbe',
              accountId: 'acc-cbe',
              amountCents: 10000,
              direction: 'credit',
              accountMovementDate: '2026-09-15',
            ),
          );

      final createdAtTb = DateTime.utc(2026, 9, 16);
      await db.into(db.journalEntriesTable).insert(
            JournalEntriesTableCompanion.insert(
              id: 'je-legacy-tb',
              entryType: 'transfer',
              description: 'Legacy USD Topup on Telebirr',
              occurrenceDate: '2026-09-16',
              createdAt: createdAtTb,
            ),
          );
      await db.into(db.postingsTable).insert(
            PostingsTableCompanion.insert(
              id: 'p-leg-tb-dr',
              entryId: 'je-legacy-tb',
              accountId: 'acc-usd-wire',
              amountCents: 5000,
              direction: 'debit',
              accountMovementDate: '2026-09-16',
            ),
          );
      await db.into(db.postingsTable).insert(
            PostingsTableCompanion.insert(
              id: 'p-leg-tb-cr',
              entryId: 'je-legacy-tb',
              accountId: 'acc-telebirr',
              amountCents: 5000,
              direction: 'credit',
              accountMovementDate: '2026-09-16',
            ),
          );
      await controller.loadAll();
    }

    if (seedArchivedAndLegacyAccount) {
      await controller.addAccount(
        name: 'Old Savings Account',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 100000,
        openingBalanceDate: '2026-08-01',
      );
      final oldAcc = controller.state.accounts
          .firstWhere((a) => a.name == 'Old Savings Account');
      await controller.archiveAccount(oldAcc.id);

      await db.into(db.accountsTable).insert(
            AccountsTableCompanion.insert(
              id: 'acc-usd-legacy',
              name: 'Legacy USD Account',
              type: 'asset',
              subType: const Value('bank'),
              currencyCode: const Value('USD'),
              openingBalanceCents: const Value(50000),
              openingBalanceDate: const Value('2026-08-01'),
              createdAt: DateTime.utc(2026, 8, 1),
            ),
          );
      await controller.loadAll();
    }
  });

  return (db: db, controller: controller);
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 4.5c — Accounts workspace assembly and polish', () {
    testWidgets(
      '1. Verifies tightened collapsed extents, complete workspace hierarchy, '
      'and sticky header action reachability',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(800, 2400);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final fixture = await _createPolishFixture(
          tester,
          seedSmsDiscrepancy: true,
          seedArchivedAndLegacyAccount: true,
        );

        await tester.pumpWidget(
          _wrapHost(
            FinanceAccountsTab(
              controller: fixture.controller,
              onOpenMoreReconciliation: () {},
              onOpenSmsDrafts: () {},
            ),
          ),
        );
        await _settle(tester);

        // Single-row sticky bar applies at >=520dp; compact stacked bar (<520dp)
        // uses 96.0 to preserve >=48dp summary touch target + balance readout.
        final standardExtents = computeFinanceAccountHeaderExtents(
          context: tester.element(find.byType(FinanceAccountsTab)),
          availableWidth: 600.0,
          itemCount: 3,
        );
        final compactExtents = computeFinanceAccountHeaderExtents(
          context: tester.element(find.byType(FinanceAccountsTab)),
          availableWidth: 320.0,
          itemCount: 3,
        );
        expect(standardExtents.minExtent, 66.0);
        expect(compactExtents.minExtent, 96.0);
        expect(standardExtents.cardHeight, greaterThanOrEqualTo(200.0));

        // Everyday Accounts omits separate Account Balances card, Switch button,
        // and inline account-management actions.
        expect(find.text('Account Balances'), findsNothing);
        expect(find.text('Switch'), findsNothing);
        expect(find.text('Selected Account · CBE Checking'), findsNothing);

        // Verify duplicate SMS discrepancy card is removed below the carousel
        // while vertical section ordering stays intact.
        expect(
          find.text('1 account(s) differ from latest SMS'),
          findsNothing,
        );
        final carouselY = tester
            .getTopLeft(find.byKey(FinanceAccountCarousel.pageViewKey))
            .dy;
        final historyY = tester
            .getTopLeft(find.byKey(FinanceAccountTransactionHistory.sectionKey))
            .dy;
        final archivedY = tester.getTopLeft(find.text('Show Archived (1)')).dy;
        final legacyY = tester
            .getTopLeft(find.text('Legacy Non-ETB Archive (Read-Only)'))
            .dy;

        expect(carouselY, lessThan(historyY));
        expect(historyY, lessThan(archivedY));
        expect(archivedY, lessThan(legacyY));
      },
    );

    testWidgets(
      '2. Account Detail sheet uses showDaywellSheet + DaywellListRow (zero '
      'ListTile) and opens FinanceTransactionDetailSheet',
      (WidgetTester tester) async {
        final fixture = await _createPolishFixture(
          tester,
          seedSmsDiscrepancy: true,
        );

        await tester.pumpWidget(
          _wrapHost(FinanceAccountsTab(controller: fixture.controller)),
        );
        await _settle(tester);

        // Tapping the active payment-style card opens the Account Detail sheet.
        await tester.tap(find.byKey(FinanceAccountCarousel.cardKey('acc-cbe')));
        await _settle(tester);

        // Hosted inside DaywellSheet with Finance theme and zero legacy ListTile.
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsOneWidget);
        expect(find.byKey(DaywellSheetKeys.grabberKey), findsOneWidget);
        expect(find.text('SMS Balance Check'), findsOneWidget);
        expect(find.text('Recent Transactions'), findsOneWidget);
        expect(find.byType(ListTile), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(DaywellSheetKeys.surfaceKey),
            matching: find.byType(DaywellListRow),
          ),
          findsWidgets,
        );

        // Tapping a row opens the transaction detail sheet.
        await tester.tap(
          find.descendant(
            of: find.byKey(DaywellSheetKeys.surfaceKey),
            matching: find.text('Tomoca Coffee'),
          ),
        );
        await _settle(tester);
        expect(find.text('Transaction information'), findsOneWidget);

        // Close transaction detail, then close account detail.
        await tester.tap(find.byTooltip('Close').last);
        await _settle(tester);
        await tester.tap(find.byTooltip('Close').last);
        await _settle(tester);
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsNothing);
      },
    );

    testWidgets(
      '3. Starting Balance Revision and Account Editor sheets use '
      'showDaywellSheet with dirty-edit guards and Finance inputs',
      (WidgetTester tester) async {
        final fixture = await _createPolishFixture(tester);

        await tester.pumpWidget(
          _wrapHost(
            FinanceAccountManagementScreen(
              controller: fixture.controller,
              initialSelectedAccountId: 'acc-cbe',
              onOpenBalanceCheck: () {},
            ),
          ),
        );
        await _settle(tester);

        // Verify Account Management hosts selector + 4 relocated actions.
        expect(
          find.byKey(FinanceAccountManagementScreen.accountSelectorKey),
          findsOneWidget,
        );
        expect(
          find.byKey(FinanceAccountManagementScreen.viewDetailsRowKey),
          findsOneWidget,
        );
        expect(
          find.byKey(FinanceAccountManagementScreen.editAccountRowKey),
          findsOneWidget,
        );
        expect(
          find.byKey(FinanceAccountManagementScreen.adjustOpeningRowKey),
          findsOneWidget,
        );
        expect(
          find.byKey(FinanceAccountManagementScreen.balanceCheckRowKey),
          findsOneWidget,
        );

        // Open Starting Balance Revision sheet.
        final adjustBtn = find.byKey(
          FinanceAccountManagementScreen.adjustOpeningRowKey,
        );
        await Scrollable.ensureVisible(
          tester.element(adjustBtn),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(adjustBtn);
        for (var i = 0; i < 40; i++) {
          await _settle(tester);
          if (find.byKey(DaywellSheetKeys.surfaceKey).evaluate().isNotEmpty) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }

        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsOneWidget);
        expect(find.text('Adjustment Preview'), findsOneWidget);
        expect(find.byType(DaywellDatePickerField), findsOneWidget);
        expect(find.byType(ListTile), findsNothing);

        // Dirty reason field -> Close triggers discard confirmation (no silent drop).
        final reasonField = find.byType(TextFormField).last;
        await tester.enterText(reasonField, 'Statement check');
        await _settle(tester);
        await tester.tap(find.byTooltip('Close').last);
        await _settle(tester);
        expect(find.text('Discard Adjustment?'), findsOneWidget);
        await tester.tap(find.text('Discard'));
        await _settle(tester);
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsNothing);

        // Open Account Editor sheet via Settings Add Account row.
        final addAccountBtn = find.byKey(
          FinanceAccountManagementScreen.addAccountRowKey,
        );
        await tester.scrollUntilVisible(
          addAccountBtn,
          -150,
          scrollable: find
              .descendant(
                of: find.byType(FinanceAccountManagementScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await Scrollable.ensureVisible(
          tester.element(addAccountBtn),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(addAccountBtn);
        await _settle(tester);

        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsOneWidget);
        expect(find.text('New Account'), findsOneWidget);
        expect(
          find.byType(DaywellDropdownField<AccountSubType>),
          findsOneWidget,
        );
        expect(find.byType(DaywellDatePickerField), findsOneWidget);

        // Dirty account name -> Close triggers Save / Discard / Cancel guard.
        await tester.enterText(
          find.byType(TextFormField).first,
          'Awash Savings',
        );
        await _settle(tester);
        await tester.tap(find.byTooltip('Close').last);
        await _settle(tester);
        expect(find.text('Discard Account?'), findsOneWidget);
        await tester.tap(find.text('Discard'));
        await _settle(tester);
        expect(find.byKey(DaywellSheetKeys.surfaceKey), findsNothing);
      },
    );

    testWidgets(
      '4. Resets expanded Legacy Entries disclosure when switching accounts '
      'and exposes enriched row TalkBack semantics',
      (WidgetTester tester) async {
        final fixture = await _createPolishFixture(
          tester,
          seedLegacyEntries: true,
        );
        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _wrapHost(FinanceAccountsTab(controller: fixture.controller)),
          );
          await _settle(tester);

          // Enriched semantics include category/account context beyond
          // title+date.
          final salaryRow = find.byKey(
            FinanceAccountTransactionHistory.entryRowKey(
              fixture.controller.state.journalEntries
                  .firstWhere((e) => e.description == 'Monthly Salary Deposit')
                  .id,
            ),
          );
          await tester.dragUntilVisible(
            salaryRow,
            find.byKey(FinanceAccountsTab.scrollViewKey),
            const Offset(0, -200),
          );
          await Scrollable.ensureVisible(
            tester.element(salaryRow),
            alignment: 0.5,
          );
          await _settle(tester);
          final salaryNode = tester.getSemantics(salaryRow);
          expect(salaryNode.label, contains('Monthly Salary Deposit'));
          expect(salaryNode.label, contains('CBE Checking'));
          expect(salaryNode.label, contains('+10,000.00 ETB'));

          // Expand Legacy Entries on CBE Checking.
          final legacyHeader = find.text('Legacy Entries (1) · Read-Only');
          await tester.dragUntilVisible(
            legacyHeader,
            find.byKey(FinanceAccountsTab.scrollViewKey),
            const Offset(0, -200),
          );
          await Scrollable.ensureVisible(
            tester.element(legacyHeader),
            alignment: 0.5,
          );
          await _settle(tester);
          await tester.tap(legacyHeader);
          await _settle(tester);
          expect(find.text('Legacy USD Wire on CBE'), findsOneWidget);

          // Switch to Telebirr Wallet -> Legacy Entries resets to collapsed.
          final scrollView = tester.widget<CustomScrollView>(
            find.byKey(FinanceAccountsTab.scrollViewKey),
          );
          scrollView.controller!.jumpTo(0.0);
          await _settle(tester);
          await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
          await _settle(tester);
          await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
          await _settle(tester);
          expect(find.text('3 of 3'), findsNothing);
          expect(
            tester
                .getSemantics(
                  find.byKey(FinanceAccountCarousel.accountSelectorKey),
                )
                .label,
            contains('Account 3 of 3'),
          );
          expect(find.text('Activity for Telebirr Wallet'), findsNothing);
          expect(
            find.descendant(
              of: find.byKey(FinanceAccountTransactionHistory.sectionKey),
              matching: find.text('Transactions'),
            ),
            findsOneWidget,
          );
          expect(
            tester
                .widget<FinanceAccountTransactionHistory>(
                  find.byType(FinanceAccountTransactionHistory),
                )
                .account
                .name,
            'Telebirr Wallet',
          );
          await tester.dragUntilVisible(
            legacyHeader,
            find.byKey(FinanceAccountsTab.scrollViewKey),
            const Offset(0, -200),
          );
          await _settle(tester);
          expect(find.text('Legacy USD Topup on Telebirr'), findsNothing);
          expect(legacyHeader, findsOneWidget);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      '5. Zero overflow across 320dp + 2.0x text scale, wide layout, Light & '
      'Dark themes, and preserves non-Finance DaywellTheme isolation',
      (WidgetTester tester) async {
        final fixture = await _createPolishFixture(
          tester,
          seedSmsDiscrepancy: true,
        );
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // Verify non-Finance ambient theme remains untouched.
        await tester.pumpWidget(
          _wrapHost(
            Builder(
              builder: (context) => Text(
                DaywellFinanceTheme.isActive(context) ? 'FINANCE' : 'STANDARD',
              ),
            ),
            wrapInFinanceScope: false,
          ),
        );
        expect(find.text('STANDARD'), findsOneWidget);

        final scenarios = <({
          Size size,
          double textScale,
          ThemeMode themeMode,
        })>[
          (
            size: const Size(320, 640),
            textScale: 2.0,
            themeMode: ThemeMode.light,
          ),
          (
            size: const Size(320, 640),
            textScale: 1.0,
            themeMode: ThemeMode.dark,
          ),
          (
            size: const Size(960, 800),
            textScale: 1.0,
            themeMode: ThemeMode.dark,
          ),
        ];

        for (final s in scenarios) {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = s.size;
          await tester.pumpWidget(
            _wrapHost(
              FinanceAccountsTab(
                controller: fixture.controller,
                onOpenMoreReconciliation: () {},
                onOpenSmsDrafts: () {},
              ),
              themeMode: s.themeMode,
              textScale: s.textScale,
              devicePixelRatio: 1.0,
            ),
          );
          await _settle(tester);
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
