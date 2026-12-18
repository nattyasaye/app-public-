import 'dart:async' show unawaited;
import 'dart:ui' show FontFeature;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/domain/finance/finance_reconciliation.dart';
import 'package:personal_management_app/ui/screens/finance/finance_accounts_tab.dart';
import 'package:personal_management_app/ui/screens/finance/finance_navigation.dart';
import 'package:personal_management_app/ui/screens/finance_view.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_account_carousel.dart';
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
        await controller.createAccount(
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

        expect(find.text('Account Balances'), findsOneWidget);
        expect(find.text('Available to Spend'), findsOneWidget);
        // 25,000 + 8,000 - 3,000 (card liability) = 30,000.00 ETB (Vault
        // 12,000.00 excluded from Everyday Cash & Available to Spend).
        expect(find.text('30,000.00 ETB'), findsOneWidget);
        expect(find.text('33,000.00 ETB'), findsOneWidget);
        expect(find.text('12,000.00 ETB'), findsWidgets);
        expect(find.text('Protected · excluded'), findsOneWidget);
        expect(find.text('Credit Cards Owed'), findsOneWidget);

        expect(
          find.byKey(FinanceAccountCarousel.pageViewKey),
          findsOneWidget,
        );
        expect(find.text('CBE Checking'), findsOneWidget);
        expect(find.text('1 of 4'), findsOneWidget);

        // Verify tabular numeric styling on prominent amounts.
        final amountText = tester.widget<Text>(find.text('30,000.00 ETB'));
        expect(
          amountText.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );

        // Navigate across all 4 cards via Next button and check Vault & Card.
        await tester.ensureVisible(
          find.byKey(FinanceAccountCarousel.nextButtonKey),
        );
        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        expect(find.text('2 of 4'), findsOneWidget);
        expect(find.text('Selected Account · Telebirr Wallet'), findsOneWidget);

        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        expect(find.text('3 of 4'), findsOneWidget);
        expect(find.text('Vault · Protected'), findsOneWidget);
        expect(
          find.text(
            'Protected Savings Vault · Excluded from Available to Spend',
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        expect(find.text('4 of 4'), findsOneWidget);
        expect(find.text('Owed: 3,000.00 ETB'), findsOneWidget);
        expect(find.text('Liability · Deducted'), findsOneWidget);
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

        // Discrepancy banner & SMS Drafts callback work cleanly.
        expect(
          find.text('1 account(s) differ from latest SMS'),
          findsOneWidget,
        );
        await tester.tap(find.text('SMS Drafts'));
        await _settle(tester);
        expect(smsDraftsTapped, 1);

        // Balance check top button callback preserved.
        const balanceCheckKey = ValueKey<String>(
          'finance_accounts_balance_check_btn',
        );
        await tester.tap(find.byKey(balanceCheckKey));
        await _settle(tester);
        expect(balanceCheckTapped, 1);

        // Horizontal swipe moves to page 2 (Telebirr Wallet with SMS differs).
        await tester.drag(
          find.byKey(FinanceAccountCarousel.pageViewKey),
          const Offset(-320, 0),
        );
        await _settle(tester);
        expect(find.text('2 of 4'), findsOneWidget);
        expect(find.text('Selected Account · Telebirr Wallet'), findsOneWidget);
        expect(find.text('SMS differs'), findsOneWidget);
        expect(find.text('1 SMS pending'), findsOneWidget);

        // Switch button opens DaywellOptionPicker and selects Vault directly.
        await tester.ensureVisible(
          find.byKey(FinanceAccountCarousel.switchAccountButtonKey),
        );
        await tester.tap(
          find.byKey(FinanceAccountCarousel.switchAccountButtonKey),
        );
        await _settle(tester);
        expect(find.text('Switch Account'), findsOneWidget);
        await tester.tap(find.text('Emergency Vault').last);
        await _settle(tester);
        expect(find.text('3 of 4'), findsOneWidget);
        expect(
          find.text('Selected Account · Emergency Vault'),
          findsOneWidget,
        );

        // Tapping active selected card opens Account Detail sheet.
        await tester.ensureVisible(
          find.byKey(FinanceAccountCarousel.cardKey('acc-vault')),
        );
        await tester.tap(
          find.byKey(FinanceAccountCarousel.cardKey('acc-vault')),
        );
        await _settle(tester);
        expect(find.text('Recent Transactions'), findsOneWidget);
        await tester.tap(find.byTooltip('Close').last);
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

        expect(find.text('Prepaid Card Credit'), findsOneWidget);

        // Select Telebirr Wallet (2 of 4).
        await tester.ensureVisible(
          find.byKey(FinanceAccountCarousel.nextButtonKey),
        );
        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        expect(find.text('Selected Account · Telebirr Wallet'), findsOneWidget);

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
        expect(find.text('2 of 4'), findsOneWidget);
        expect(find.text('Selected Account · Telebirr Wallet'), findsOneWidget);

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
        expect(find.text('2 of 4'), findsOneWidget);
        expect(find.text('Selected Account · Telebirr Wallet'), findsOneWidget);

        // Selected account actions: Adjust Starting Balance sheet opens cleanly.
        await tester.ensureVisible(find.text('Adjust Starting Balance'));
        await tester.tap(find.text('Adjust Starting Balance'));
        await _settle(tester);
        expect(find.text('Starting Balance History'), findsOneWidget);
        await tester.tap(find.byTooltip('Close').last);
        await _settle(tester);

        // Archived & Legacy Non-ETB Archive sections preserve functionality.
        await tester.ensureVisible(find.text('Show Archived (1)'));
        await tester.tap(find.text('Show Archived (1)'));
        await _settle(tester);
        expect(find.text('Old Cash Envelope'), findsOneWidget);

        await tester.ensureVisible(
          find.text('Legacy Non-ETB Archive (Read-Only)'),
        );
        await tester.tap(find.text('Legacy Non-ETB Archive (Read-Only)'));
        await _settle(tester);
        expect(find.text('Legacy USD Account'), findsOneWidget);
        expect(find.text('Legacy (USD) · Read-only'), findsOneWidget);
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
              openingBalanceCents: 100000,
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
          find.byKey(FinanceAccountCarousel.switchAccountButtonKey),
          findsNothing,
        );

        // Overflow menu -> Delete opens confirmation dialog and deletes.
        await tester.tap(find.byTooltip('Account actions'));
        await _settle(tester);
        await tester.tap(find.text('Delete'));
        await _settle(tester);
        expect(find.text('Delete Account?'), findsOneWidget);
        await tester.tap(find.widgetWithText(DaywellButton, 'Delete'));
        await _settle(tester);

        // Empty state shown after deleting last active account.
        expect(find.text('No active accounts yet'), findsOneWidget);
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
          final switchSize = tester.getSize(
            find.byKey(FinanceAccountCarousel.switchAccountButtonKey),
          );
          expect(prevSize.width, greaterThanOrEqualTo(48.0));
          expect(prevSize.height, greaterThanOrEqualTo(48.0));
          expect(nextSize.width, greaterThanOrEqualTo(48.0));
          expect(nextSize.height, greaterThanOrEqualTo(48.0));
          expect(switchSize.height, greaterThanOrEqualTo(48.0));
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
  });
}
