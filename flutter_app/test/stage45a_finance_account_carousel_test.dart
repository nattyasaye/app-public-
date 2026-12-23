import 'dart:async' show unawaited;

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
import 'package:personal_management_app/ui/screens/finance/finance_navigation.dart';
import 'package:personal_management_app/ui/screens/finance_view.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_account_carousel.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_account_transaction_history.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_phone_navigation.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_workspace_nav_panel.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

Future<void> _settle(WidgetTester tester) {
  return tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

void _expectSelectedHistoryAccount(WidgetTester tester, String accountName) {
  expect(find.text('Activity for $accountName'), findsNothing);
  expect(
    find.descendant(
      of: find.byKey(FinanceAccountTransactionHistory.sectionKey),
      matching: find.text('Transactions'),
    ),
    findsOneWidget,
  );
  final history = tester.widget<FinanceAccountTransactionHistory>(
    find.byType(FinanceAccountTransactionHistory),
  );
  expect(history.account.name, accountName);
}

void _expectAccountSelectorPosition(
  WidgetTester tester,
  int position,
  int total,
) {
  expect(find.text('$position of $total'), findsNothing);
  final handle = tester.ensureSemantics();
  try {
    final selector = find.byKey(FinanceAccountCarousel.accountSelectorKey);
    expect(
      tester.getSemantics(selector).label,
      contains('Account $position of $total'),
    );
  } finally {
    handle.dispose();
  }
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

Future<({AppDatabase db, FinanceController controller})> _createAccountsFixture(
  WidgetTester tester, {
  bool seedStandardSet = true,
  bool seedArchived = false,
  bool seedLegacyNonEtb = false,
  bool seedSmsDiscrepancy = false,
  bool prepaidCreditCard = false,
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
    if (seedStandardSet) {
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
        AccountModel(
          id: 'acc-card',
          name: 'Dashen Credit Card',
          type: AccountType.liability,
          subType: AccountSubType.creditCard,
          openingBalanceCents: 300000,
          openingBalanceDate: '2026-11-01',
        ),
      ]);

      if (prepaidCreditCard) {
        await controller.recordTransfer(
          fromAssetAccountId: 'acc-cbe',
          toAssetAccountId: 'acc-card',
          amountCents: 500000,
          date: CalendarDate.today().toIsoString(),
          description: 'Overpay credit card',
        );
      }

      if (seedArchived) {
        await controller.addAccount(
          name: 'Old Cash Envelope',
          type: AccountType.asset,
          subType: AccountSubType.cash,
          openingBalanceCents: 45000,
          openingBalanceDate: '2026-10-01',
        );
        final created = controller.state.accounts
            .firstWhere((a) => a.name == 'Old Cash Envelope');
        await controller.archiveAccount(created.id);
      }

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

      if (seedLegacyNonEtb) {
        final createdAt = DateTime.utc(2026, 10, 1);
        await db.into(db.accountsTable).insert(
              AccountsTableCompanion.insert(
                id: 'acc-usd-legacy',
                name: 'Legacy USD Account',
                type: 'asset',
                subType: const Value('bank'),
                currencyCode: const Value('USD'),
                openingBalanceCents: const Value(50000),
                openingBalanceDate: const Value('2026-10-01'),
                createdAt: createdAt,
              ),
            );
        await controller.loadAll();
      }
    }
  });

  return (db: db, controller: controller);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  configureSqliteForHostTests();

  group('Stage 4.5a Finance Account Carousel & Cards', () {
    testWidgets(
      '1. Renders FinanceAccountCarousel with tabular figures, Vault '
      'protection, liability rules, and Available to Spend breakdown',
      (WidgetTester tester) async {
        final fixture = await _createAccountsFixture(tester);

        await tester.pumpWidget(
          _wrapHost(
            FinanceAccountsTab(
              controller: fixture.controller,
              onOpenMoreReconciliation: () {},
            ),
            wrapInFinanceScope: false,
          ),
        );
        await _settle(tester);

        // Auto-wraps in FinanceThemeScope when hosted standalone.
        expect(
          DaywellFinanceTheme.isActive(
            tester.element(find.byType(FinanceAccountCarousel)),
          ),
          isTrue,
        );

        // Separate Account Balances card, Switch button, and inline management
        // actions are removed from the everyday Accounts screen.
        expect(find.text('Account Balances'), findsNothing);
        expect(find.text('Available to Spend'), findsNothing);
        expect(find.text('Switch'), findsNothing);
        expect(find.text('Add Account'), findsNothing);
        expect(find.text('Selected Account · CBE Checking'), findsNothing);

        expect(
          find.byKey(FinanceAccountCarousel.pageViewKey),
          findsOneWidget,
        );
        expect(find.text('DAYWELL'), findsWidgets);
        expect(find.text('ETB'), findsWidgets);
        expect(
          find.descendant(
            of: find.byKey(FinanceAccountCarousel.cardKey('acc-cbe')),
            matching: find.text('CBE Checking'),
          ),
          findsOneWidget,
        );
        _expectAccountSelectorPosition(tester, 1, 4);

        // Verify tabular numeric styling on the prominent account card balance.
        final amountText = tester.widget<Text>(
          find.descendant(
            of: find.byKey(FinanceAccountCarousel.cardKey('acc-cbe')),
            matching: find.text('25,000.00 ETB'),
          ),
        );
        expect(
          amountText.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );

        // Navigate across all 4 cards via circular Next button (alphabetical DB
        // order: CBE Checking, Dashen Credit Card, Emergency Vault, Telebirr).
        final scrollView = tester.widget<CustomScrollView>(
          find.byKey(FinanceAccountsTab.scrollViewKey),
        );
        scrollView.controller!.jumpTo(0.0);
        await _settle(tester);
        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 2, 4);
        expect(
          find.descendant(
            of: find.byKey(FinanceAccountCarousel.cardKey('acc-card')),
            matching: find.text('Owed: 3,000.00 ETB'),
          ),
          findsOneWidget,
        );
        expect(find.text('Liability'), findsOneWidget);

        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 3, 4);
        expect(find.text('Vault · Protected'), findsOneWidget);
        expect(find.text('Protected Vault Balance'), findsOneWidget);

        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 4, 4);
        _expectSelectedHistoryAccount(tester, 'Telebirr Wallet');

        // Pressing Next on 4 of 4 wraps circularly back to 1 of 4.
        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 1, 4);
        _expectSelectedHistoryAccount(tester, 'CBE Checking');
      },
    );

    testWidgets(
      '2. Supports horizontal PageView swipe, Switch picker, and card-tap '
      'selection vs active-card detail opening',
      (WidgetTester tester) async {
        final fixture = await _createAccountsFixture(
          tester,
          seedSmsDiscrepancy: true,
        );
        var balanceCheckTapped = 0;
        var smsDraftsTapped = 0;

        await tester.pumpWidget(
          _wrapHost(
            FinanceAccountsTab(
              controller: fixture.controller,
              onOpenMoreReconciliation: () => balanceCheckTapped++,
              onOpenSmsDrafts: () => smsDraftsTapped++,
            ),
          ),
        );
        await _settle(tester);

        // Duplicate SMS discrepancy card below the account card is removed;
        // subtle indicator remains on the card itself.
        expect(
          find.text('1 account(s) differ from latest SMS'),
          findsNothing,
        );
        expect(smsDraftsTapped, 0);

        // Top everyday Balance Check button is moved into Settings.
        expect(
          find.byKey(
            const ValueKey<String>('finance_accounts_balance_check_btn'),
          ),
          findsNothing,
        );
        expect(balanceCheckTapped, 0);

        // Scroll back to carousel before horizontal swipe (alphabetical DB order:
        // page 2 is Dashen Credit Card, page 4 is Telebirr Wallet).
        final scrollView = tester.widget<CustomScrollView>(
          find.byKey(FinanceAccountsTab.scrollViewKey),
        );
        scrollView.controller!.jumpTo(0.0);
        await _settle(tester);

        // Horizontal swipe moves to page 2 (Dashen Credit Card).
        await tester.drag(
          find.byKey(FinanceAccountCarousel.pageViewKey),
          const Offset(-320, 0),
        );
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 2, 4);
        _expectSelectedHistoryAccount(tester, 'Dashen Credit Card');

        // Accessible account selector opens DaywellOptionPicker and selects
        // Telebirr Wallet (4 of 4, which has the seeded SMS discrepancy).
        scrollView.controller!.jumpTo(0.0);
        await _settle(tester);
        await tester.tap(
          find.byKey(FinanceAccountCarousel.accountSelectorKey),
        );
        await _settle(tester);
        expect(find.text('Select Account'), findsOneWidget);
        await tester.tap(find.text('Telebirr Wallet').last);
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 4, 4);
        _expectSelectedHistoryAccount(tester, 'Telebirr Wallet');
        expect(find.text('SMS differs'), findsOneWidget);
        expect(find.textContaining('1 SMS pending'), findsOneWidget);

        // Picker selects Vault directly.
        scrollView.controller!.jumpTo(0.0);
        await _settle(tester);
        await tester.tap(
          find.byKey(FinanceAccountCarousel.accountSelectorKey),
        );
        await _settle(tester);
        expect(find.text('Select Account'), findsOneWidget);
        await tester.tap(find.text('Emergency Vault').last);
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 3, 4);
        _expectSelectedHistoryAccount(tester, 'Emergency Vault');

        // Tapping active selected card opens Account Detail sheet.
        scrollView.controller!.jumpTo(0.0);
        await _settle(tester);
        await tester.tap(
          find.byKey(FinanceAccountCarousel.cardKey('acc-vault')),
        );
        await _settle(tester);
        final detailSheet = find.byKey(DaywellSheetKeys.surfaceKey);
        expect(
          detailSheet,
          findsOneWidget,
          reason: 'Expected active card tap to open Account Detail sheet.',
        );
        final recentHeader = find.descendant(
          of: detailSheet,
          matching: find.text('Recent Transactions'),
        );
        if (recentHeader.evaluate().isEmpty) {
          final sheetScrollable = find
              .descendant(
                of: detailSheet,
                matching: find.byType(Scrollable),
              )
              .first;
          await tester.scrollUntilVisible(
            recentHeader,
            120,
            scrollable: sheetScrollable,
          );
          await _settle(tester);
        }
        expect(recentHeader, findsOneWidget);
        final closeBtn = find.descendant(
          of: detailSheet,
          matching: find.byTooltip('Close'),
        );
        if (closeBtn.evaluate().isEmpty) {
          final sheetListView = tester.widget<ListView>(
            find
                .descendant(
                  of: detailSheet,
                  matching: find.byType(ListView),
                )
                .first,
          );
          sheetListView.controller?.jumpTo(0.0);
          await _settle(tester);
        }
        await tester.tap(closeBtn);
        await _settle(tester);
      },
    );

    testWidgets(
      '3. Preserves selected account across tab navigation in FinanceView '
      '(compact & wide) and preserves Prepaid Credit & Edit/Adjust/Archive',
      (WidgetTester tester) async {
        final fixture = await _createAccountsFixture(
          tester,
          prepaidCreditCard: true,
          seedArchived: true,
          seedLegacyNonEtb: true,
        );

        // Compact (<840dp) FinanceView preserves selection across tabs.
        await tester.binding.setSurfaceSize(const Size(400, 820));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            darkTheme: DaywellTheme.dark,
            home: Scaffold(
              body: FinanceView(
                controller: fixture.controller,
                requestedTab: (tabIndex: 2, nonce: 1),
              ),
            ),
          ),
        );
        await _settle(tester);

        // Select Dashen Credit Card (2 of 4 in alphabetical DB order).
        final scrollView = tester.widget<CustomScrollView>(
          find.byKey(FinanceAccountsTab.scrollViewKey),
        );
        scrollView.controller!.jumpTo(0.0);
        await _settle(tester);
        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        expect(find.text('Prepaid Card Credit'), findsWidgets);
        _expectSelectedHistoryAccount(tester, 'Dashen Credit Card');

        // Switch away to Transactions, then return to Accounts.
        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.transactions,
            ),
          ),
        );
        await _settle(tester);
        expect(find.byType(FinanceAccountsTab), findsNothing);

        await tester.tap(
          find.byKey(
            FinancePhoneSectionControl.segmentKey(
              FinancePrimarySection.accounts,
            ),
          ),
        );
        await _settle(tester);
        expect(find.byType(FinanceAccountsTab), findsOneWidget);
        _expectAccountSelectorPosition(tester, 2, 4);
        _expectSelectedHistoryAccount(tester, 'Dashen Credit Card');

        // Wide (>=840dp) FinanceView preserves selection too.
        await tester.binding.setSurfaceSize(const Size(1024, 820));
        await _settle(tester);
        await tester.tap(
          find.byKey(
            FinanceWorkspaceNavPanel.itemKey(
              FinanceDestination.allTransactions,
            ),
          ),
        );
        await _settle(tester);
        await tester.tap(
          find.byKey(
            FinanceWorkspaceNavPanel.itemKey(FinanceDestination.accounts),
          ),
        );
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 2, 4);
        _expectSelectedHistoryAccount(tester, 'Dashen Credit Card');

        // Archived & Legacy Non-ETB Archive sections preserve functionality.
        final accountsScrollView = find.byKey(
          FinanceAccountsTab.scrollViewKey,
        );
        final showArchivedBtn = find.text('Show Archived (1)');
        await tester.dragUntilVisible(
          showArchivedBtn,
          accountsScrollView,
          const Offset(0, -250),
        );
        await Scrollable.ensureVisible(
          tester.element(showArchivedBtn),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(showArchivedBtn);
        await _settle(tester);
        expect(find.text('Old Cash Envelope'), findsOneWidget);

        final legacyArchiveBtn = find.text(
          'Legacy Non-ETB Archive (Read-Only)',
        );
        await tester.dragUntilVisible(
          legacyArchiveBtn,
          accountsScrollView,
          const Offset(0, -250),
        );
        await Scrollable.ensureVisible(
          tester.element(legacyArchiveBtn),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(legacyArchiveBtn);
        await _settle(tester);
        expect(find.text('Legacy USD Account'), findsOneWidget);
        expect(find.text('Legacy (USD) · Read-only'), findsOneWidget);

        // Open Settings -> Account Management from wide app bar -> Adjust
        // Starting Balance sheet opens cleanly for the selected account.
        await tester.tap(find.byKey(FinanceView.accountManagementButtonKey));
        await _settle(tester);
        expect(find.byType(FinanceAccountManagementScreen), findsOneWidget);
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
        expect(find.text('Adjustment Preview'), findsOneWidget);
        await tester.tap(find.byTooltip('Close').last);
        await _settle(tester);
      },
    );

    testWidgets(
      '4. Preserves Delete confirmation dialog, single-account clean layout, '
      'and empty state Add Account action',
      (WidgetTester tester) async {
        final emptyFixture = await _createAccountsFixture(
          tester,
          seedStandardSet: false,
        );
        await tester.runAsync(() async {
          await emptyFixture.controller.completeSetup([
            AccountModel(
              id: 'acc-solo',
              name: 'Solo Wallet',
              type: AccountType.asset,
              subType: AccountSubType.cash,
              openingBalanceCents: 0,
              openingBalanceDate: '2026-11-01',
            ),
          ]);
        });

        await tester.pumpWidget(
          _wrapHost(FinanceAccountsTab(controller: emptyFixture.controller)),
        );
        await _settle(tester);

        // Single account omits multi-account pager strip cleanly.
        expect(find.text('Solo Wallet'), findsOneWidget);
        expect(
          find.byKey(FinanceAccountCarousel.previousButtonKey),
          findsNothing,
        );
        expect(
          find.byKey(FinanceAccountCarousel.nextButtonKey),
          findsNothing,
        );
        expect(
          find.byKey(FinanceAccountCarousel.accountSelectorKey),
          findsNothing,
        );
        // Active everyday card has no overflow actions menu.
        expect(find.byTooltip('Account actions'), findsNothing);

        // Delete via Settings Account Management -> opens confirmation dialog.
        await tester.pumpWidget(
          _wrapHost(
            FinanceAccountManagementScreen(
              controller: emptyFixture.controller,
              initialSelectedAccountId: 'acc-solo',
            ),
          ),
        );
        await _settle(tester);
        final deleteRow = find.byKey(
          FinanceAccountManagementScreen.deleteAccountRowKey,
        );
        await Scrollable.ensureVisible(
          tester.element(deleteRow),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(deleteRow);
        await _settle(tester);
        expect(find.text('Delete Account?'), findsOneWidget);
        await tester.tap(find.widgetWithText(DaywellButton, 'Delete'));
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (emptyFixture.controller.state.activeEtbUserAccounts.isEmpty) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        await _settle(tester);

        // Return to everyday Accounts -> empty state with Add Account fallback.
        await tester.pumpWidget(
          _wrapHost(FinanceAccountsTab(controller: emptyFixture.controller)),
        );
        await _settle(tester);
        expect(
          find.text('No active accounts yet'),
          findsOneWidget,
          reason: 'error=${emptyFixture.controller.state.errorMessage}',
        );
        await tester.tap(find.text('Add Account'));
        await _settle(tester);
        expect(find.text('New Account'), findsOneWidget);
      },
    );

    testWidgets(
      '5. Survives 320dp + 2.0x text scale, Light & Dark modes, >=48dp touch '
      'targets, TalkBack semantics, and non-Finance DaywellTheme isolation',
      (WidgetTester tester) async {
        final fixture = await _createAccountsFixture(
          tester,
          seedSmsDiscrepancy: true,
        );

        await tester.binding.setSurfaceSize(const Size(320, 740));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            _wrapHost(
              FinanceAccountsTab(
                controller: fixture.controller,
                onOpenMoreReconciliation: () {},
                onOpenSmsDrafts: () {},
              ),
              themeMode: mode,
              textScale: 2.0,
            ),
          );
          await _settle(tester);
          expect(tester.takeException(), isNull);

          final prevSize = tester.getSize(
            find.byKey(FinanceAccountCarousel.previousButtonKey),
          );
          final nextSize = tester.getSize(
            find.byKey(FinanceAccountCarousel.nextButtonKey),
          );
          final selectorSize = tester.getSize(
            find.byKey(FinanceAccountCarousel.accountSelectorKey),
          );
          expect(prevSize.width, greaterThanOrEqualTo(48.0));
          expect(prevSize.height, greaterThanOrEqualTo(48.0));
          expect(nextSize.width, greaterThanOrEqualTo(48.0));
          expect(nextSize.height, greaterThanOrEqualTo(48.0));
          expect(selectorSize.height, greaterThanOrEqualTo(48.0));
        }

        // Verify TalkBack semantics label on active account card.
        final cardNode = tester.getSemantics(
          find.byKey(FinanceAccountCarousel.cardKey('acc-cbe')),
        );
        expect(
          cardNode.label,
          contains('Selected account. Double tap to view details'),
        );

        // Non-Finance sibling isolation check.
        late BuildContext nonFinanceCtx;
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Column(
                children: [
                  Builder(
                    builder: (BuildContext context) {
                      nonFinanceCtx = context;
                      return const DaywellCard(child: Text('Non-Finance'));
                    },
                  ),
                  Expanded(
                    child: FinanceAccountsTab(controller: fixture.controller),
                  ),
                ],
              ),
            ),
          ),
        );
        await _settle(tester);
        expect(DaywellFinanceTheme.isActive(nonFinanceCtx), isFalse);
        expect(
          DaywellFinanceTheme.isActive(
            tester.element(find.byType(FinanceAccountCarousel)),
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      '6. Handles dynamic account count transitions (1->2, 3->2, 2->1) and '
      'safe selection fallback when archiving or deleting the active account',
      (WidgetTester tester) async {
        final fixture = await _createAccountsFixture(
          tester,
          seedStandardSet: false,
        );
        await tester.runAsync(() async {
          await fixture.controller.completeSetup([
            AccountModel(
              id: 'acc-solo-1',
              name: 'Solo Checking',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              openingBalanceCents: 100000,
              openingBalanceDate: '2026-11-01',
            ),
          ]).timeout(const Duration(seconds: 10));
        });

        await tester.pumpWidget(
          _wrapHost(FinanceAccountsTab(controller: fixture.controller)),
        );
        await _settle(tester);

        expect(
          find.descendant(
            of: find.byKey(FinanceAccountCarousel.cardKey('acc-solo-1')),
            matching: find.text('Solo Checking'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(FinanceAccountCarousel.nextButtonKey),
          findsNothing,
        );

        // 1 -> 2 accounts: viewportFraction switches 1.0 -> 0.90 safely.
        await tester.runAsync(() async {
          await fixture.controller
              .addAccount(
                name: 'Second Wallet',
                type: AccountType.asset,
                subType: AccountSubType.cash,
                openingBalanceCents: 50000,
                openingBalanceDate: '2026-11-01',
              )
              .timeout(const Duration(seconds: 10));
        });
        await _settle(tester);
        expect(tester.takeException(), isNull);
        _expectAccountSelectorPosition(tester, 1, 2);
        // Alphabetical DB order places Second Wallet ahead of Solo Checking.
        _expectSelectedHistoryAccount(tester, 'Second Wallet');

        // 2 -> 3 accounts and move selection to Third Vault (3 of 3).
        await tester.runAsync(() async {
          await fixture.controller
              .addAccount(
                name: 'Third Vault',
                type: AccountType.asset,
                subType: AccountSubType.savingsVault,
                openingBalanceCents: 0,
                openingBalanceDate: '2026-11-01',
              )
              .timeout(const Duration(seconds: 10));
        });
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 1, 3);

        final scrollView = find.byKey(FinanceAccountsTab.scrollViewKey);
        tester.widget<CustomScrollView>(scrollView).controller!.jumpTo(0.0);
        await _settle(tester);
        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        tester.widget<CustomScrollView>(scrollView).controller!.jumpTo(0.0);
        await _settle(tester);
        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 3, 3);
        _expectSelectedHistoryAccount(tester, 'Third Vault');

        // 3 -> 2 accounts while 3rd account selected: keeps Third Vault.
        final secondWallet = fixture.controller.state.accounts
            .firstWhere((a) => a.name == 'Second Wallet');
        await tester.runAsync(
          () => fixture.controller
              .archiveAccount(secondWallet.id)
              .timeout(const Duration(seconds: 10)),
        );
        await _settle(tester);
        expect(tester.takeException(), isNull);
        _expectAccountSelectorPosition(tester, 2, 2);
        _expectSelectedHistoryAccount(tester, 'Third Vault');

        // 2 -> 1 by archiving currently selected non-first account via
        // Settings Account Management.
        final thirdVault = fixture.controller.state.accounts
            .firstWhere((a) => a.name == 'Third Vault');
        await tester.pumpWidget(
          _wrapHost(
            FinanceAccountManagementScreen(
              controller: fixture.controller,
              initialSelectedAccountId: thirdVault.id,
            ),
          ),
        );
        await _settle(tester);
        final archiveRow = find.byKey(
          FinanceAccountManagementScreen.archiveAccountRowKey,
        );
        await Scrollable.ensureVisible(
          tester.element(archiveRow),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(archiveRow);
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (!fixture.controller.state.activeEtbUserAccounts
              .any((a) => a.id == thirdVault.id)) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        await _settle(tester);
        expect(
          fixture.controller.state.activeEtbUserAccounts
              .any((a) => a.id == thirdVault.id),
          isFalse,
          reason: 'Archive did not complete; '
              'error=${fixture.controller.state.errorMessage}',
        );

        await tester.pumpWidget(
          _wrapHost(FinanceAccountsTab(controller: fixture.controller)),
        );
        await _settle(tester);
        expect(tester.takeException(), isNull);
        _expectSelectedHistoryAccount(tester, 'Solo Checking');
        expect(find.text('Activity for Third Vault'), findsNothing);
        expect(
          find.byKey(FinanceAccountCarousel.nextButtonKey),
          findsNothing,
        );

        // Delete currently selected non-first account (zero opening balance so
        // no opening-balance posting blocks deletion) via Account Management.
        var addedTempWallet = false;
        unawaited(
          fixture.controller
              .addAccount(
                name: 'Temp Wallet',
                type: AccountType.asset,
                subType: AccountSubType.cash,
                openingBalanceCents: 0,
                openingBalanceDate: '2026-11-01',
              )
              .whenComplete(() => addedTempWallet = true),
        );
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (addedTempWallet) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        await _settle(tester);
        expect(
          addedTempWallet,
          isTrue,
          reason: 'addAccount did not complete; '
              'error=${fixture.controller.state.errorMessage}',
        );
        _expectAccountSelectorPosition(tester, 1, 2);

        tester.widget<CustomScrollView>(scrollView).controller!.jumpTo(0.0);
        await _settle(tester);
        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 2, 2);
        _expectSelectedHistoryAccount(tester, 'Temp Wallet');

        final tempWallet = fixture.controller.state.accounts
            .firstWhere((a) => a.name == 'Temp Wallet');
        await tester.pumpWidget(
          _wrapHost(
            FinanceAccountManagementScreen(
              controller: fixture.controller,
              initialSelectedAccountId: tempWallet.id,
            ),
          ),
        );
        await _settle(tester);
        final deleteRow = find.byKey(
          FinanceAccountManagementScreen.deleteAccountRowKey,
        );
        await Scrollable.ensureVisible(
          tester.element(deleteRow),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(deleteRow);
        await _settle(tester);
        expect(find.text('Delete Account?'), findsOneWidget);
        await tester.tap(find.widgetWithText(DaywellButton, 'Delete'));
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (!fixture.controller.state.activeEtbUserAccounts
              .any((a) => a.id == tempWallet.id)) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        await _settle(tester);

        await tester.pumpWidget(
          _wrapHost(FinanceAccountsTab(controller: fixture.controller)),
        );
        await _settle(tester);
        expect(tester.takeException(), isNull);
        _expectSelectedHistoryAccount(tester, 'Solo Checking');
        expect(find.text('Temp Wallet'), findsNothing);
        expect(
          find.byKey(FinanceAccountCarousel.nextButtonKey),
          findsNothing,
        );
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );

    testWidgets(
      '7. Safely replaces PageController across the 680dp responsive '
      'breakpoint while preserving selected account and navigation usability',
      (WidgetTester tester) async {
        final fixture = await _createAccountsFixture(tester);

        await tester.binding.setSurfaceSize(const Size(400, 820));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        await tester.pumpWidget(
          _wrapHost(FinanceAccountsTab(controller: fixture.controller)),
        );
        await _settle(tester);

        // Select Emergency Vault (3 of 4).
        tester
            .widget<CustomScrollView>(
              find.byKey(FinanceAccountsTab.scrollViewKey),
            )
            .controller!
            .jumpTo(0.0);
        await _settle(tester);
        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 3, 4);
        _expectSelectedHistoryAccount(tester, 'Emergency Vault');

        // Cross above 680dp and verify selection & navigation controls hold.
        await tester.binding.setSurfaceSize(const Size(760, 820));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        _expectAccountSelectorPosition(tester, 3, 4);
        _expectSelectedHistoryAccount(tester, 'Emergency Vault');

        tester
            .widget<CustomScrollView>(
              find.byKey(FinanceAccountsTab.scrollViewKey),
            )
            .controller!
            .jumpTo(0.0);
        await _settle(tester);
        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 4, 4);
        _expectSelectedHistoryAccount(tester, 'Telebirr Wallet');

        await tester.tap(find.byKey(FinanceAccountCarousel.previousButtonKey));
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 3, 4);
        _expectSelectedHistoryAccount(tester, 'Emergency Vault');

        // Cross cleanly across 670 -> 690 -> 400 near the 680dp threshold.
        await tester.binding.setSurfaceSize(const Size(670, 820));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        _expectAccountSelectorPosition(tester, 3, 4);

        await tester.binding.setSurfaceSize(const Size(690, 820));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        _expectAccountSelectorPosition(tester, 3, 4);

        await tester.binding.setSurfaceSize(const Size(400, 820));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        _expectAccountSelectorPosition(tester, 3, 4);
        _expectSelectedHistoryAccount(tester, 'Emergency Vault');

        tester
            .widget<CustomScrollView>(
              find.byKey(FinanceAccountsTab.scrollViewKey),
            )
            .controller!
            .jumpTo(0.0);
        await _settle(tester);
        await tester.tap(find.byKey(FinanceAccountCarousel.previousButtonKey));
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 2, 4);
        _expectSelectedHistoryAccount(tester, 'Dashen Credit Card');
      },
    );

    testWidgets(
      '8. Covers SMS matched badge, Settings Account Management action rows, '
      'and Archive/Restore workflows without everyday Account Balances card',
      (WidgetTester tester) async {
        // Part A: Everyday Accounts omits Shortfall/Account Balances summary.
        final shortfallFixture = await _createAccountsFixture(
          tester,
          seedStandardSet: false,
        );
        await tester.runAsync(() async {
          await shortfallFixture.controller.completeSetup([
            AccountModel(
              id: 'acc-low-cash',
              name: 'Low Cash',
              type: AccountType.asset,
              subType: AccountSubType.cash,
              openingBalanceCents: 100000,
              openingBalanceDate: '2026-11-01',
            ),
            AccountModel(
              id: 'acc-high-card',
              name: 'High Liability Card',
              type: AccountType.liability,
              subType: AccountSubType.creditCard,
              openingBalanceCents: 500000,
              openingBalanceDate: '2026-11-01',
            ),
          ]);
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceAccountsTab(controller: shortfallFixture.controller),
          ),
        );
        await _settle(tester);
        expect(find.text('Account Balances'), findsNothing);
        expect(find.text('Shortfall'), findsNothing);
        expect(find.text('1,000.00 ETB'), findsOneWidget);

        // Part B: SMS matched badge, Settings Account Management rows, and Archive/Restore.
        final fixture = await _createAccountsFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const <String>[
              'You have transferred ETB 200.00 to Tomoca Coffee (0911000001) '
                  'on 12/04/2026 14:00:00. Your current balance is ETB 8,000.00. '
                  'Your transaction number is TB261002MATCH.',
            ],
            providerHint: SmsProvider.telebirr,
            receivedAtUtc: DateTime.utc(2026, 4, 12, 14, 0),
          );
        });

        var balanceCheckCalls = 0;
        await tester.pumpWidget(
          _wrapHost(
            FinanceAccountManagementScreen(
              controller: fixture.controller,
              initialSelectedAccountId: 'acc-telebirr',
              onOpenBalanceCheck: () => balanceCheckCalls++,
            ),
          ),
        );
        await _settle(tester);

        expect(
          find.text('1 SMS draft(s) awaiting review'),
          findsOneWidget,
        );

        // View Details & Balance Check action row opens detail sheet.
        final viewDetailsBtn = find.byKey(
          FinanceAccountManagementScreen.viewDetailsRowKey,
        );
        await Scrollable.ensureVisible(
          tester.element(viewDetailsBtn),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(viewDetailsBtn);
        await _settle(tester);
        final detailSheet = find.byKey(DaywellSheetKeys.surfaceKey);
        final recentHeader = find.descendant(
          of: detailSheet,
          matching: find.text('Recent Transactions'),
        );
        if (recentHeader.evaluate().isEmpty) {
          final sheetScrollable = find
              .descendant(
                of: detailSheet,
                matching: find.byType(Scrollable),
              )
              .first;
          await tester.scrollUntilVisible(
            recentHeader,
            120,
            scrollable: sheetScrollable,
          );
          await _settle(tester);
        }
        expect(recentHeader, findsOneWidget);
        final closeBtn = find.descendant(
          of: detailSheet,
          matching: find.byTooltip('Close'),
        );
        if (closeBtn.evaluate().isEmpty) {
          final sheetListView = tester.widget<ListView>(
            find
                .descendant(
                  of: detailSheet,
                  matching: find.byType(ListView),
                )
                .first,
          );
          sheetListView.controller?.jumpTo(0.0);
          await _settle(tester);
        }
        await tester.tap(closeBtn);
        await _settle(tester);

        // Edit / Starting Balance action row opens Edit Account & saves rename.
        final editBtn = find.byKey(
          FinanceAccountManagementScreen.editAccountRowKey,
        );
        await Scrollable.ensureVisible(
          tester.element(editBtn),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(editBtn);
        await _settle(tester);
        expect(find.text('Edit Account'), findsOneWidget);
        await tester.enterText(
          find.byType(TextFormField).first,
          'Telebirr Main',
        );
        final saveAccountBtn = find.widgetWithText(
          DaywellButton,
          'Save Account',
        );
        await Scrollable.ensureVisible(
          tester.element(saveAccountBtn),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(saveAccountBtn);
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (fixture.controller.state.accounts.any(
            (a) => a.id == 'acc-telebirr' && a.name == 'Telebirr Main',
          )) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        await _settle(tester);
        expect(find.text('Telebirr Main'), findsOneWidget);

        // Open Balance Check Workspace row invokes onOpenBalanceCheck.
        final balanceCheckBtn = find.byKey(
          FinanceAccountManagementScreen.balanceCheckRowKey,
        );
        await Scrollable.ensureVisible(
          tester.element(balanceCheckBtn),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(balanceCheckBtn);
        await _settle(tester);
        expect(balanceCheckCalls, 1);

        // Archive via Account Management -> moves to archived list, then Restore.
        final archiveBtn = find.byKey(
          FinanceAccountManagementScreen.archiveAccountRowKey,
        );
        await Scrollable.ensureVisible(
          tester.element(archiveBtn),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(archiveBtn);
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (!fixture.controller.state.activeEtbUserAccounts
              .any((a) => a.id == 'acc-telebirr')) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        await _settle(tester);

        // Switch back to everyday Accounts to verify SMS matched & Restore flow.
        final showArchivedBtn = find.text('Show Archived (1)');
        await Scrollable.ensureVisible(
          tester.element(showArchivedBtn),
          alignment: 0.5,
        );
        await _settle(tester);
        expect(showArchivedBtn, findsOneWidget);
        await tester.tap(showArchivedBtn);
        await _settle(tester);

        final archivedCard = find.widgetWithText(
          FinanceAccountCard,
          'Telebirr Main',
        );
        expect(archivedCard, findsOneWidget);
        final archivedMenu = find.descendant(
          of: archivedCard,
          matching: find.byTooltip('Account actions'),
        );
        await Scrollable.ensureVisible(
          tester.element(archivedMenu),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(archivedMenu);
        await _settle(tester);
        await tester.tap(find.text('Restore'));
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (fixture.controller.state.activeEtbUserAccounts
              .any((a) => a.id == 'acc-telebirr')) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        await _settle(tester);

        expect(find.text('Show Archived (1)'), findsNothing);

        // Confirm SMS matched badge appears on the restored Telebirr Main card.
        await tester.pumpWidget(
          _wrapHost(FinanceAccountsTab(controller: fixture.controller)),
        );
        await _settle(tester);
        await tester.tap(
          find.byKey(FinanceAccountCarousel.accountSelectorKey),
        );
        await _settle(tester);
        await tester.tap(find.text('Telebirr Main').last);
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 4, 4);
        expect(find.text('SMS matched'), findsOneWidget);
      },
    );

    testWidgets(
      '9. Restores selected account via standalone PageStorage fallback '
      'when hosted without FinanceView parent state',
      (WidgetTester tester) async {
        final fixture = await _createAccountsFixture(tester);
        final bucket = PageStorageBucket();

        await tester.pumpWidget(
          _wrapHost(
            PageStorage(
              bucket: bucket,
              child: FinanceAccountsTab(controller: fixture.controller),
            ),
          ),
        );
        await _settle(tester);

        final scrollView = tester.widget<CustomScrollView>(
          find.byKey(FinanceAccountsTab.scrollViewKey),
        );
        scrollView.controller!.jumpTo(0.0);
        await _settle(tester);
        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 2, 4);
        _expectSelectedHistoryAccount(tester, 'Dashen Credit Card');

        // Unmount FinanceAccountsTab while keeping the PageStorageBucket alive.
        await tester.pumpWidget(
          _wrapHost(
            PageStorage(
              bucket: bucket,
              child: const SizedBox(key: ValueKey<String>('other-surface')),
            ),
          ),
        );
        await _settle(tester);
        expect(find.byType(FinanceAccountsTab), findsNothing);

        // Remount standalone FinanceAccountsTab under the same bucket.
        await tester.pumpWidget(
          _wrapHost(
            PageStorage(
              bucket: bucket,
              child: FinanceAccountsTab(controller: fixture.controller),
            ),
          ),
        );
        await _settle(tester);
        expect(tester.takeException(), isNull);
        _expectAccountSelectorPosition(tester, 2, 4);
        _expectSelectedHistoryAccount(tester, 'Dashen Credit Card');
      },
    );
  });
}
