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
import 'package:personal_management_app/domain/finance/unified_transaction_presenter.dart';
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

Future<({AppDatabase db, FinanceController controller})>
    _createWorkspaceFixture(
  WidgetTester tester, {
  bool seedRichLedger = true,
  bool seedLegacyForCbe = false,
  int extraCbeExpenses = 0,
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
    final yesterday = today.addDays(-1);
    final todayIso = today.toIsoString();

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
      AccountModel(
        id: 'acc-empty',
        name: 'Quiet Cash Pocket',
        type: AccountType.asset,
        subType: AccountSubType.cash,
        openingBalanceCents: 0,
        openingBalanceDate: '2026-11-01',
      ),
    ]);

    if (seedRichLedger) {
      final sara = await controller.createParty(name: 'Sara Tesfaye');

      // 1. Income on CBE only.
      await controller.recordDirectIncome(
        accountId: 'acc-cbe',
        categoryId: 'cat-salary',
        amountCents: 1200000,
        date: today,
        description: 'CBE Monthly Bonus',
      );

      // 2. Manual split expense paid from CBE (personal share + Sara loan).
      await controller.recordSplitExpense(
        paidAccountId: 'acc-cbe',
        myCategoryId: 'cat-food',
        myShareCents: 30000,
        theirShareCents: 20000,
        partyId: sara!.id,
        date: today,
        description: 'CBE Group Dinner',
      );

      // 3. Transfer CBE -> Telebirr with bank fee.
      await controller.recordTransfer(
        fromAssetAccountId: 'acc-cbe',
        toAssetAccountId: 'acc-telebirr',
        amountCents: 200000,
        transferFeeCents: 1500,
        feeCategoryId: 'cat-fees',
        date: todayIso,
        description: 'Top Up Telebirr',
      );

      // 4. Expense + Refund on Telebirr.
      final coffeeExp = await controller.recordDirectExpense(
        accountId: 'acc-telebirr',
        categoryId: 'cat-food',
        amountCents: 40000,
        feeCents: 1000,
        feeCategoryId: 'cat-fees',
        date: today,
        description: 'Telebirr Coffee Shop',
      );
      if (coffeeExp != null) {
        await controller.recordExpenseRefund(
          originalEntryId: coffeeExp.id,
          refundAccountId: 'acc-telebirr',
          refundCents: 10000,
          date: today,
          note: 'Returned pastry',
        );
      }

      // 5. Lend & Cash Settlement on CBE.
      final loan = await controller.lendMoney(
        partyId: sara.id,
        sourceAccountId: 'acc-cbe',
        amountCents: 50000,
        date: yesterday,
        description: 'CBE Loan to Sara',
      );
      if (loan != null) {
        await controller.recordDoubleEntrySettlement(
          debt: loan,
          settlementAssetAccountId: 'acc-cbe',
          allocatedCents: 20000,
          settlementDate: todayIso,
          description: 'Sara Repayment',
        );
      }

      // 6. Borrow on Telebirr.
      await controller.borrowMoney(
        partyId: sara.id,
        destinationAccountId: 'acc-telebirr',
        amountCents: 25000,
        date: yesterday,
        description: 'Telebirr Borrowed Cash',
      );

      // 7. Credit Card purchase & repayment transfer.
      await controller.recordDirectExpense(
        accountId: 'acc-card',
        categoryId: 'cat-food',
        amountCents: 50000,
        date: today,
        description: 'Card Supermarket',
      );
      await controller.recordTransfer(
        fromAssetAccountId: 'acc-cbe',
        toAssetAccountId: 'acc-card',
        amountCents: 150000,
        date: todayIso,
        description: 'Pay Credit Card',
      );

      // 8. SMS split sibling entries on Telebirr.
      final smsRes = await controller.importSmsMessages(
        rawMessages: const <String>[
          'You have transferred ETB 300.00 to Tomoca Coffee (0911000001) '
              'on 12/04/2026 14:00:00. Your current balance is ETB 8,000.00. '
              'Your transaction number is TB261002S45B.',
        ],
        providerHint: SmsProvider.telebirr,
        receivedAtUtc: DateTime.utc(2026, 4, 12, 14, 0),
      );
      final draft = smsRes!.importedDrafts.first;
      await controller.approveSmsDraft(
        draftId: draft.id,
        finalType: SmsSuggestedTransactionType.expense,
        accountId: 'acc-telebirr',
        occurrenceDate: yesterday,
        description: 'Telebirr SMS Split',
        principalCentsOverride: 30000,
        feeCentsOverride: 0,
        splitAllocations: <SmsSplitAllocationModel>[
          const SmsSplitAllocationModel(
            id: 'sp45b-1',
            type: SmsSplitAllocationType.personalExpense,
            amountCents: 18000,
            categoryId: 'cat-food',
            description: 'My Telebirr Coffee',
          ),
          SmsSplitAllocationModel(
            id: 'sp45b-2',
            type: SmsSplitAllocationType.receivable,
            amountCents: 12000,
            partyId: sara.id,
            description: 'Sara Telebirr Coffee',
          ),
        ],
      );

      // 9. Voided entry + Corrected (Superseded + Replacement) entry on CBE.
      final toVoid = await controller.recordDirectExpense(
        accountId: 'acc-cbe',
        categoryId: 'cat-food',
        amountCents: 15000,
        date: today,
        description: 'CBE Voided Mistake',
      );
      if (toVoid != null) {
        await controller.voidJournalEntry(toVoid.id, 'Entered twice');
      }

      final originalEditTarget = await controller.recordDirectExpense(
        accountId: 'acc-cbe',
        categoryId: 'cat-food',
        amountCents: 22000,
        date: today,
        description: 'CBE Original Receipt',
      );
      if (originalEditTarget != null) {
        final replacementPayload = DoubleEntryEngine.buildDirectExpense(
          entryId: 'je-cbe-corrected',
          paidAccountId: 'acc-cbe',
          categoryId: 'cat-food',
          amountCents: 24000,
          date: todayIso,
          description: 'CBE Corrected Receipt',
          correctedFromEntryId: originalEditTarget.id,
        );
        await controller.correctJournalEntry(
          originalEntryId: originalEditTarget.id,
          replacementEntry: replacementPayload['entry'] as JournalEntryModel,
          replacementPostings:
              replacementPayload['postings'] as List<PostingModel>,
          correctionReason: 'Updated bill total',
        );
      }
    }

    for (var i = 0; i < extraCbeExpenses; i++) {
      await controller.recordDirectExpense(
        accountId: 'acc-cbe',
        categoryId: 'cat-food',
        amountCents: 1000 + i * 100,
        date: CalendarDate(year: 2026, month: 10, day: 1 + (i % 25)),
        description: 'CBE Scroll Entry #$i',
      );
    }

    if (seedLegacyForCbe) {
      final createdAt = DateTime.utc(2026, 9, 15);
      await db.into(db.accountsTable).insert(
            AccountsTableCompanion.insert(
              id: 'acc-usd-wire',
              name: 'Legacy USD Wire',
              type: 'asset',
              subType: const Value('bank'),
              currencyCode: const Value('USD'),
              openingBalanceDate: const Value('2026-09-01'),
              createdAt: createdAt,
            ),
          );
      await db.into(db.journalEntriesTable).insert(
            JournalEntriesTableCompanion.insert(
              id: 'je-legacy-cbe',
              entryType: 'transfer',
              description: 'Legacy USD Wire on CBE',
              occurrenceDate: '2026-09-15',
              createdAt: createdAt,
            ),
          );
      await db.into(db.postingsTable).insert(
            PostingsTableCompanion.insert(
              id: 'p-leg-dr',
              entryId: 'je-legacy-cbe',
              accountId: 'acc-usd-wire',
              amountCents: 10000,
              direction: 'debit',
              accountMovementDate: '2026-09-15',
            ),
          );
      await db.into(db.postingsTable).insert(
            PostingsTableCompanion.insert(
              id: 'p-leg-cr',
              entryId: 'je-legacy-cbe',
              accountId: 'acc-cbe',
              amountCents: 10000,
              direction: 'credit',
              accountMovementDate: '2026-09-15',
            ),
          );
      await controller.loadAll();
    }
  });

  return (db: db, controller: controller);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  configureSqliteForHostTests();

  group('Stage 4.5b Swipeable Account Workspace & History', () {
    testWidgets(
      '1. Switching accounts via circular swipe, Next/Previous, and account '
      'picker updates both card and account-specific history across all entry types',
      (WidgetTester tester) async {
        final fixture = await _createWorkspaceFixture(
          tester,
          seedLegacyForCbe: true,
        );

        await tester.binding.setSurfaceSize(const Size(420, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        await tester.pumpWidget(
          _wrapHost(FinanceAccountsTab(controller: fixture.controller)),
        );
        await _settle(tester);

        // Selected: CBE Checking (1 of 5).
        expect(find.text('1 of 5'), findsOneWidget);
        final scrollView = find.byKey(FinanceAccountsTab.scrollViewKey);
        await tester.dragUntilVisible(
          find.text('Activity for CBE Checking'),
          scrollView,
          const Offset(0, -200),
        );
        expect(find.text('Activity for CBE Checking'), findsOneWidget);
        expect(find.text('CBE Monthly Bonus'), findsOneWidget);
        expect(find.text('+12,000.00 ETB'), findsOneWidget);

        // Manual split expense renders individual portions, not parent total.
        expect(
          find.text('Split 1/2 · From "CBE Group Dinner"'),
          findsOneWidget,
        );
        expect(
          find.text('Split 2/2 · From "CBE Group Dinner"'),
          findsOneWidget,
        );

        // Outgoing transfer shows To Telebirr Wallet + fee-inclusive debit.
        expect(find.text('Top Up Telebirr (Fee: 15.00 ETB)'), findsOneWidget);
        expect(find.text('-2,015.00 ETB'), findsOneWidget);
        expect(
          find.text('Transfer 2,000.00 ETB · Includes 15.00 ETB fee'),
          findsOneWidget,
        );
        expect(find.textContaining('To Telebirr Wallet'), findsWidgets);

        // Lend + Settlement + Edited replacement shown; voided hidden.
        expect(find.text('CBE Loan to Sara'), findsOneWidget);
        expect(find.text('Sara Repayment'), findsOneWidget);
        expect(find.text('CBE Corrected Receipt'), findsOneWidget);
        expect(find.text('CBE Voided Mistake'), findsNothing);
        expect(find.text('CBE Original Receipt'), findsNothing);

        // Telebirr-only transactions do NOT appear under CBE Checking.
        expect(find.text('Telebirr Coffee Shop'), findsNothing);
        expect(find.text('Telebirr Borrowed Cash'), findsNothing);
        expect(find.text('Card Supermarket'), findsNothing);

        // Legacy non-ETB entry touching CBE shows under Legacy collapsible.
        final legacyHeader = find.text('Legacy Entries (1) · Read-Only');
        await Scrollable.ensureVisible(
          tester.element(legacyHeader),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(legacyHeader);
        await _settle(tester);
        expect(find.text('Legacy USD Wire on CBE'), findsOneWidget);

        // Toggle Show Voided & Superseded ON -> reveals both cleanly.
        final showVoidedSwitch = find.byKey(
          FinanceAccountTransactionHistory.showVoidedSwitchKey,
        );
        await Scrollable.ensureVisible(
          tester.element(showVoidedSwitch),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(showVoidedSwitch);
        await _settle(tester);
        expect(find.text('CBE Voided Mistake'), findsOneWidget);
        expect(find.text('CBE Original Receipt'), findsOneWidget);
        expect(find.text('Voided'), findsOneWidget);
        expect(find.text('Superseded'), findsOneWidget);

        // Tap a manual split portion row -> Detail sheet opens with the
        // portion highlighted cleanly.
        final cbePortionFinder = find.text(
          'Split 1/2 · From "CBE Group Dinner"',
        );
        await Scrollable.ensureVisible(
          tester.element(cbePortionFinder),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(cbePortionFinder);
        await _settle(tester);
        expect(find.text('Manual Split Allocation'), findsOneWidget);
        await tester.tap(find.byTooltip('Close portion detail').last);
        await _settle(tester);

        // Scroll back to top so the pinned header expands before swiping.
        void jumpToTop() {
          tester.widget<CustomScrollView>(scrollView).controller!.jumpTo(0.0);
        }

        // Horizontal swipe to Dashen Credit Card (2 of 5, alphabetical order).
        jumpToTop();
        await _settle(tester);
        await tester.drag(
          find.byKey(FinanceAccountCarousel.pageViewKey),
          const Offset(-340, 0),
        );
        await _settle(tester);
        expect(find.text('2 of 5'), findsOneWidget);
        await tester.dragUntilVisible(
          find.text('Activity for Dashen Credit Card'),
          scrollView,
          const Offset(0, -200),
        );
        expect(find.text('Activity for Dashen Credit Card'), findsOneWidget);
        expect(find.text('Card Supermarket'), findsOneWidget);
        expect(find.text('-500.00 ETB'), findsOneWidget);
        expect(find.text('Pay Credit Card'), findsOneWidget);
        expect(find.text('+1,500.00 ETB'), findsOneWidget);
        expect(find.text('Owed: 3,000.00 ETB'), findsWidgets);

        // Account counter picker directly to Telebirr Wallet (5 of 5).
        jumpToTop();
        await _settle(tester);
        await tester.tap(
          find.byKey(FinanceAccountCarousel.accountSelectorKey),
        );
        await _settle(tester);
        expect(find.text('Select Account'), findsOneWidget);
        await tester.tap(find.text('Telebirr Wallet').last);
        await _settle(tester);
        expect(find.text('5 of 5'), findsOneWidget);
        await tester.dragUntilVisible(
          find.text('Activity for Telebirr Wallet'),
          scrollView,
          const Offset(0, -200),
        );
        expect(find.text('Activity for Telebirr Wallet'), findsOneWidget);

        // CBE-only items disappear; Telebirr expense/refund/borrow/splits &
        // incoming transfer (+2,000.00 ETB From CBE Checking) appear.
        expect(find.text('CBE Monthly Bonus'), findsNothing);
        expect(find.text('Telebirr Coffee Shop'), findsOneWidget);
        expect(find.text('Partial Refund'), findsOneWidget);
        expect(find.text('Telebirr Borrowed Cash'), findsOneWidget);
        expect(find.text('My Telebirr Coffee'), findsOneWidget);
        expect(find.text('Sara Telebirr Coffee'), findsOneWidget);
        expect(find.text('Top Up Telebirr (Fee: 15.00 ETB)'), findsOneWidget);
        expect(find.text('+2,000.00 ETB'), findsOneWidget);
        expect(find.textContaining('From CBE Checking'), findsWidgets);

        // Previous button moves to Quiet Cash Pocket (4 of 5) with empty state.
        jumpToTop();
        await _settle(tester);
        await tester.tap(find.byKey(FinanceAccountCarousel.previousButtonKey));
        await _settle(tester);
        expect(find.text('4 of 5'), findsOneWidget);
        await tester.dragUntilVisible(
          find.text('No transactions for Quiet Cash Pocket yet'),
          scrollView,
          const Offset(0, -200),
        );
        expect(
          find.text('No transactions for Quiet Cash Pocket yet'),
          findsOneWidget,
        );
        final recordTransactionButton = find.text('Record Transaction');
        await Scrollable.ensureVisible(
          tester.element(recordTransactionButton),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(recordTransactionButton);
        await _settle(tester);
        expect(find.text('Record Transaction'), findsWidgets);
        await tester.tap(find.byTooltip('Close').last);
        await _settle(tester);

        // Circular forward swipe from last account (5 of 5) wraps to 1 of 5.
        jumpToTop();
        await _settle(tester);
        await tester.tap(find.byKey(FinanceAccountCarousel.accountSelectorKey));
        await _settle(tester);
        await tester.tap(find.text('Telebirr Wallet').last);
        await _settle(tester);
        expect(find.text('5 of 5'), findsOneWidget);
        await tester.drag(
          find.byKey(FinanceAccountCarousel.pageViewKey),
          const Offset(-340, 0),
        );
        await _settle(tester);
        expect(find.text('1 of 5'), findsOneWidget);
        expect(find.text('Activity for CBE Checking'), findsOneWidget);

        // Circular backward swipe from first account (1 of 5) wraps to 5 of 5.
        await tester.drag(
          find.byKey(FinanceAccountCarousel.pageViewKey),
          const Offset(340, 0),
        );
        await _settle(tester);
        expect(find.text('5 of 5'), findsOneWidget);
        expect(find.text('Activity for Telebirr Wallet'), findsOneWidget);
      },
    );

    testWidgets(
      '2. Collapses expanded Daywell card into pinned sticky summary on '
      'scroll down, supports switching while collapsed, and restores on scroll '
      'back up',
      (WidgetTester tester) async {
        final fixture = await _createWorkspaceFixture(
          tester,
          extraCbeExpenses: 22,
        );
        // Seed enough Emergency Vault rows via transfers (Savings Vaults reject
        // direct income) so switching to it while scrolled keeps scroll extent
        // past the collapse threshold and keeps the sticky bar pinned.
        await tester.runAsync(() async {
          for (var i = 0; i < 12; i++) {
            final day = (1 + i).toString().padLeft(2, '0');
            await fixture.controller.recordTransfer(
              fromAssetAccountId: 'acc-cbe',
              toAssetAccountId: 'acc-vault',
              amountCents: 10000 + i * 500,
              date: '2026-10-$day',
              description: 'Vault Scroll Transfer #$i',
            );
          }
        });

        await tester.binding.setSurfaceSize(const Size(420, 820));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        await tester.pumpWidget(
          _wrapHost(FinanceAccountsTab(controller: fixture.controller)),
        );
        await _settle(tester);

        // Expanded card visible at top; sticky summary bar hidden.
        expect(find.text('DAYWELL'), findsWidgets);
        expect(
          find.byKey(FinanceAccountStickySummaryBar.barKey),
          findsNothing,
        );

        // Scroll deeply into CBE Checking transaction history.
        final scrollView = find.byKey(FinanceAccountsTab.scrollViewKey);
        await tester.drag(scrollView, const Offset(0, -560));
        await _settle(tester);
        expect(tester.takeException(), isNull);

        // Sticky summary bar is pinned showing selected account & amount
        // without prominent Switch or management action buttons.
        final stickyBar = find.byKey(FinanceAccountStickySummaryBar.barKey);
        expect(stickyBar, findsOneWidget);
        expect(
          find.descendant(
            of: stickyBar,
            matching: find.text('CBE Checking'),
          ),
          findsOneWidget,
        );
        expect(find.text('Switch'), findsNothing);
        expect(find.byTooltip('Selected account actions'), findsNothing);

        // Circular backward swipe on sticky bar from 1st account wraps to last
        // account (Telebirr Wallet, 5 of 5) and updates history.
        await tester.fling(stickyBar, const Offset(320, 0), 800);
        await _settle(tester);
        expect(tester.takeException(), isNull);
        expect(
          find.descendant(
            of: stickyBar,
            matching: find.text('Telebirr Wallet'),
          ),
          findsOneWidget,
        );
        expect(find.text('Activity for Telebirr Wallet'), findsOneWidget);
        expect(find.text('Telebirr Coffee Shop'), findsOneWidget);

        // Circular forward swipe from last account wraps back to CBE Checking
        // (1 of 5), then forward again to Dashen Credit Card (2 of 5).
        await tester.fling(stickyBar, const Offset(-320, 0), 800);
        await _settle(tester);
        expect(
          find.descendant(
            of: stickyBar,
            matching: find.text('CBE Checking'),
          ),
          findsOneWidget,
        );
        await tester.fling(stickyBar, const Offset(-320, 0), 800);
        await _settle(tester);
        expect(
          find.descendant(
            of: stickyBar,
            matching: find.text('Dashen Credit Card'),
          ),
          findsOneWidget,
        );
        expect(find.text('Activity for Dashen Credit Card'), findsOneWidget);
        expect(find.text('Card Supermarket'), findsOneWidget);

        // Swipe forward once more to Emergency Vault (3 of 5).
        await tester.fling(stickyBar, const Offset(-320, 0), 800);
        await _settle(tester);
        expect(
          find.descendant(
            of: stickyBar,
            matching: find.text('Emergency Vault'),
          ),
          findsOneWidget,
        );
        expect(find.text('Activity for Emergency Vault'), findsOneWidget);

        // Scroll back to the top -> restores expanded card synced on Emergency
        // Vault (3 of 5).
        await tester.drag(scrollView, const Offset(0, 720));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(FinanceAccountStickySummaryBar.barKey),
          findsNothing,
        );
        expect(find.text('3 of 5'), findsOneWidget);
        expect(find.text('Emergency Vault'), findsWidgets);
        expect(find.text('Activity for Emergency Vault'), findsOneWidget);
      },
    );

    testWidgets(
      '3. Preserves selected account and transaction history across '
      'FinanceView tab navigation (phone & wide) and standalone PageStorage',
      (WidgetTester tester) async {
        final fixture = await _createWorkspaceFixture(tester);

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

        final phoneScrollView = find.byKey(FinanceAccountsTab.scrollViewKey);
        tester
            .widget<CustomScrollView>(phoneScrollView)
            .controller!
            .jumpTo(0.0);
        await _settle(tester);
        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        await tester.dragUntilVisible(
          find.text('Activity for Dashen Credit Card'),
          phoneScrollView,
          const Offset(0, -200),
        );
        expect(find.text('Activity for Dashen Credit Card'), findsOneWidget);

        // Switch away to Transactions and back to Accounts -> preserves
        // Dashen Credit Card + its transactions.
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
              FinancePrimarySection.accounts,
            ),
          ),
        );
        await _settle(tester);
        expect(find.text('2 of 5'), findsOneWidget);
        await tester.dragUntilVisible(
          find.text('Activity for Dashen Credit Card'),
          find.byKey(FinanceAccountsTab.scrollViewKey),
          const Offset(0, -200),
        );
        expect(find.text('Activity for Dashen Credit Card'), findsOneWidget);

        // Wide layout preservation check.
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
        await tester.dragUntilVisible(
          find.text('Activity for Dashen Credit Card'),
          find.byKey(FinanceAccountsTab.scrollViewKey),
          const Offset(0, -200),
        );
        expect(find.text('Activity for Dashen Credit Card'), findsOneWidget);

        // Standalone PageStorage preservation.
        final bucket = PageStorageBucket();
        await tester.binding.setSurfaceSize(const Size(420, 820));
        await tester.pumpWidget(
          _wrapHost(
            PageStorage(
              bucket: bucket,
              child: FinanceAccountsTab(controller: fixture.controller),
            ),
          ),
        );
        await _settle(tester);
        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        await tester.dragUntilVisible(
          find.text('Activity for Dashen Credit Card'),
          find.byKey(FinanceAccountsTab.scrollViewKey),
          const Offset(0, -200),
        );
        expect(find.text('Activity for Dashen Credit Card'), findsOneWidget);

        await tester.pumpWidget(
          _wrapHost(
            PageStorage(
              bucket: bucket,
              child: const SizedBox.shrink(),
            ),
          ),
        );
        await _settle(tester);
        await tester.pumpWidget(
          _wrapHost(
            PageStorage(
              bucket: bucket,
              child: FinanceAccountsTab(controller: fixture.controller),
            ),
          ),
        );
        await _settle(tester);
        expect(find.text('2 of 5'), findsOneWidget);
        await tester.dragUntilVisible(
          find.text('Activity for Dashen Credit Card'),
          find.byKey(FinanceAccountsTab.scrollViewKey),
          const Offset(0, -200),
        );
        expect(find.text('Activity for Dashen Credit Card'), findsOneWidget);
      },
    );

    testWidgets(
      '4. Handles 320dp + 2.0x text scale across Light & Dark modes, sticky '
      'bar >=48dp touch targets, TalkBack semantics, pagination, and '
      'non-Finance DaywellTheme isolation',
      (WidgetTester tester) async {
        final fixture = await _createWorkspaceFixture(
          tester,
          extraCbeExpenses: 32,
        );

        await tester.binding.setSurfaceSize(const Size(320, 740));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            _wrapHost(
              FinanceAccountsTab(controller: fixture.controller),
              themeMode: mode,
              textScale: 2.0,
            ),
          );
          await _settle(tester);
          expect(tester.takeException(), isNull);

          // Scroll down to activate sticky bar at 320dp + 2.0x scale.
          final scrollView = find.byKey(FinanceAccountsTab.scrollViewKey);
          tester.widget<CustomScrollView>(scrollView).controller!.jumpTo(640.0);
          await _settle(tester);
          expect(tester.takeException(), isNull);

          final stickyBar = find.byKey(FinanceAccountStickySummaryBar.barKey);
          expect(stickyBar, findsOneWidget);

          final summaryTrigger = find.descendant(
            of: stickyBar,
            matching: find.byType(InkWell),
          );
          expect(
            tester.getSize(summaryTrigger.first).height,
            greaterThanOrEqualTo(48.0),
          );

          final summarySemantics = find.descendant(
            of: stickyBar,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Semantics &&
                  (w.properties.label?.startsWith('CBE Checking,') ?? false) &&
                  (w.properties.label?.contains('Swipe left or right') ??
                      false),
            ),
          );
          expect(summarySemantics, findsOneWidget);
        }

        // Load More pagination in Light mode at standard scale.
        await tester.binding.setSurfaceSize(const Size(420, 820));
        await tester.pumpWidget(
          _wrapHost(
            FinanceAccountsTab(controller: fixture.controller),
            themeMode: ThemeMode.light,
            textScale: 1.0,
          ),
        );
        await _settle(tester);
        final loadMoreBtn = find.byKey(
          FinanceAccountTransactionHistory.loadMoreButtonKey,
        );
        await Scrollable.ensureVisible(
          tester.element(loadMoreBtn),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(loadMoreBtn);
        await _settle(tester);
        expect(
          find.byKey(FinanceAccountTransactionHistory.loadMoreButtonKey),
          findsNothing,
        );

        // Non-Finance sibling DaywellTheme isolation check.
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
        final historyFinder = find.byType(FinanceAccountTransactionHistory);
        await tester.dragUntilVisible(
          historyFinder,
          find.byKey(FinanceAccountsTab.scrollViewKey),
          const Offset(0, -250),
        );
        await _settle(tester);
        expect(
          DaywellFinanceTheme.isActive(tester.element(historyFinder)),
          isTrue,
        );
      },
    );

    test(
        '5. FinanceAccountHistoryBuilder excludes non-matching accounts and '
        'handles zero-net postings deterministically', () {
      final account = AccountModel(
        id: 'acc-solo',
        name: 'Solo Bank',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        openingBalanceCents: 100000,
        openingBalanceDate: '2026-11-01',
      );
      final otherAccount = AccountModel(
        id: 'acc-other',
        name: 'Other Cash',
        type: AccountType.asset,
        subType: AccountSubType.cash,
        openingBalanceCents: 50000,
        openingBalanceDate: '2026-11-01',
      );
      final now = DateTime.utc(2026, 11, 5, 10, 0);
      final entrySolo = JournalEntryModel(
        id: 'je-solo',
        entryType: EntryType.standard,
        description: 'Direct Coffee',
        occurrenceDate: '2026-11-05',
        createdAt: now,
      );
      final entryOther = JournalEntryModel(
        id: 'je-other',
        entryType: EntryType.standard,
        description: 'Other Grocery',
        occurrenceDate: '2026-11-05',
        createdAt: now,
      );
      final postings = <PostingModel>[
        PostingModel(
          id: 'p1',
          entryId: 'je-solo',
          accountId: SystemControlAccounts.expense,
          amountCents: 15000,
          direction: PostingDirection.debit,
          accountMovementDate: '2026-11-05',
          categoryId: 'cat-food',
        ),
        PostingModel(
          id: 'p2',
          entryId: 'je-solo',
          accountId: 'acc-solo',
          amountCents: 15000,
          direction: PostingDirection.credit,
          accountMovementDate: '2026-11-05',
        ),
        PostingModel(
          id: 'p3',
          entryId: 'je-other',
          accountId: SystemControlAccounts.expense,
          amountCents: 25000,
          direction: PostingDirection.debit,
          accountMovementDate: '2026-11-05',
          categoryId: 'cat-food',
        ),
        PostingModel(
          id: 'p4',
          entryId: 'je-other',
          accountId: 'acc-other',
          amountCents: 25000,
          direction: PostingDirection.credit,
          accountMovementDate: '2026-11-05',
        ),
      ];

      final allVms = UnifiedTransactionPresenter.presentAll(
        accounts: [account, otherAccount],
        entries: [entrySolo, entryOther],
        postings: postings,
        categories: const [],
        parties: const [],
        debts: const [],
        allocations: const [],
        commitments: const [],
        commitmentSettlements: const [],
        smsDrafts: const [],
      );
      final postingsByEntry = <String, List<PostingModel>>{};
      for (final p in postings) {
        postingsByEntry.putIfAbsent(p.entryId, () => []).add(p);
      }

      final soloHistory = FinanceAccountHistoryBuilder.buildForAccount(
        account: account,
        allViewModels: allVms,
        postingsByEntry: postingsByEntry,
        includeVoided: false,
      );
      expect(soloHistory.etbEntries, hasLength(1));
      expect(soloHistory.etbEntries.single.vm?.entryId, 'je-solo');
      expect(soloHistory.etbEntries.single.accountNetCents, -15000);
      expect(soloHistory.etbEntries.single.signedAmountText, '-150.00 ETB');
    });
  });
}
