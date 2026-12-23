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
import 'package:personal_management_app/ui/widgets/finance/finance_shared_widgets.dart';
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

        // Selected: CBE Checking (1 of 5, exposed via Semantics only).
        _expectAccountSelectorPosition(tester, 1, 5);
        final scrollView = find.byKey(FinanceAccountsTab.scrollViewKey);
        await tester.dragUntilVisible(
          find.byKey(FinanceAccountTransactionHistory.sectionKey),
          scrollView,
          const Offset(0, -200),
        );
        _expectSelectedHistoryAccount(tester, 'CBE Checking');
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
        _expectAccountSelectorPosition(tester, 2, 5);
        await tester.dragUntilVisible(
          find.byKey(FinanceAccountTransactionHistory.sectionKey),
          scrollView,
          const Offset(0, -200),
        );
        _expectSelectedHistoryAccount(tester, 'Dashen Credit Card');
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
        _expectAccountSelectorPosition(tester, 5, 5);
        await tester.dragUntilVisible(
          find.byKey(FinanceAccountTransactionHistory.sectionKey),
          scrollView,
          const Offset(0, -200),
        );
        _expectSelectedHistoryAccount(tester, 'Telebirr Wallet');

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
        _expectAccountSelectorPosition(tester, 4, 5);
        await tester.dragUntilVisible(
          find.text('No transactions for Quiet Cash Pocket yet'),
          scrollView,
          const Offset(0, -200),
        );
        expect(
          find.text('No transactions for Quiet Cash Pocket yet'),
          findsOneWidget,
        );
        expect(
          find.byKey(
            FinanceAccountTransactionHistory.transactionCountFooterKey,
          ),
          findsNothing,
        );
        // Record shortcut is intentionally removed from Accounts.
        expect(find.text('+ Record'), findsNothing);
        expect(find.text('Record Transaction'), findsNothing);

        // Circular forward swipe from last account (5 of 5) wraps to 1 of 5.
        jumpToTop();
        await _settle(tester);
        await tester.tap(find.byKey(FinanceAccountCarousel.accountSelectorKey));
        await _settle(tester);
        await tester.tap(find.text('Telebirr Wallet').last);
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 5, 5);
        await tester.drag(
          find.byKey(FinanceAccountCarousel.pageViewKey),
          const Offset(-340, 0),
        );
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 1, 5);
        _expectSelectedHistoryAccount(tester, 'CBE Checking');

        // Circular backward swipe from first account (1 of 5) wraps to 5 of 5.
        await tester.drag(
          find.byKey(FinanceAccountCarousel.pageViewKey),
          const Offset(340, 0),
        );
        await _settle(tester);
        _expectAccountSelectorPosition(tester, 5, 5);
        _expectSelectedHistoryAccount(tester, 'Telebirr Wallet');
      },
    );

    testWidgets(
      '2. Scrolls full account card completely away with no compact sticky '
      'summary bar and reveals it again when scrolling back to the top',
      (WidgetTester tester) async {
        final fixture = await _createWorkspaceFixture(
          tester,
          extraCbeExpenses: 22,
        );

        await tester.binding.setSurfaceSize(const Size(420, 820));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        await tester.pumpWidget(
          _wrapHost(FinanceAccountsTab(controller: fixture.controller)),
        );
        await _settle(tester);

        // Full account card visible at top; no compact sticky summary bar.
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

        // Full card scrolls away completely and is NOT replaced by sticky bar.
        expect(
          find.byKey(FinanceAccountStickySummaryBar.barKey),
          findsNothing,
        );
        expect(
          find.byKey(FinanceAccountCarousel.pageViewKey),
          findsNothing,
        );

        // Scroll back to the top -> full account card reveals naturally.
        await tester.drag(scrollView, const Offset(0, 720));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(FinanceAccountStickySummaryBar.barKey),
          findsNothing,
        );
        expect(
          find.byKey(FinanceAccountCarousel.pageViewKey),
          findsOneWidget,
        );
        _expectAccountSelectorPosition(tester, 1, 5);
        _expectSelectedHistoryAccount(tester, 'CBE Checking');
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
          find.byKey(FinanceAccountTransactionHistory.sectionKey),
          phoneScrollView,
          const Offset(0, -200),
        );
        _expectSelectedHistoryAccount(tester, 'Dashen Credit Card');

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
        _expectAccountSelectorPosition(tester, 2, 5);
        await tester.dragUntilVisible(
          find.byKey(FinanceAccountTransactionHistory.sectionKey),
          find.byKey(FinanceAccountsTab.scrollViewKey),
          const Offset(0, -200),
        );
        _expectSelectedHistoryAccount(tester, 'Dashen Credit Card');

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
          find.byKey(FinanceAccountTransactionHistory.sectionKey),
          find.byKey(FinanceAccountsTab.scrollViewKey),
          const Offset(0, -200),
        );
        _expectSelectedHistoryAccount(tester, 'Dashen Credit Card');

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
          find.byKey(FinanceAccountTransactionHistory.sectionKey),
          find.byKey(FinanceAccountsTab.scrollViewKey),
          const Offset(0, -200),
        );
        _expectSelectedHistoryAccount(tester, 'Dashen Credit Card');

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
        _expectAccountSelectorPosition(tester, 2, 5);
        await tester.dragUntilVisible(
          find.byKey(FinanceAccountTransactionHistory.sectionKey),
          find.byKey(FinanceAccountsTab.scrollViewKey),
          const Offset(0, -200),
        );
        _expectSelectedHistoryAccount(tester, 'Dashen Credit Card');
      },
    );

    testWidgets(
      '4. Handles 320dp + 2.0x text scale across Light & Dark modes, no '
      'compact sticky bar on scroll, pagination, and '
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

          // Scroll deeply down at 320dp + 2.0x scale: no sticky bar shown.
          final scrollView = find.byKey(FinanceAccountsTab.scrollViewKey);
          tester.widget<CustomScrollView>(scrollView).controller!.jumpTo(640.0);
          await _settle(tester);
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(FinanceAccountStickySummaryBar.barKey),
            findsNothing,
          );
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
        final footerFinder = find.byKey(
          FinanceAccountTransactionHistory.transactionCountFooterKey,
        );
        expect(footerFinder, findsOneWidget);
        expect(
          tester.widget<Text>(footerFinder).data,
          startsWith('Showing 30 of '),
        );
        await tester.tap(loadMoreBtn);
        await _settle(tester);
        expect(
          find.byKey(FinanceAccountTransactionHistory.loadMoreButtonKey),
          findsNothing,
        );
        expect(footerFinder, findsOneWidget);
        expect(
          tester.widget<Text>(footerFinder).data,
          isNot(startsWith('Showing ')),
        );
        expect(
          tester.widget<Text>(footerFinder).data,
          contains('active transactions (2 hidden)'),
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

    testWidgets(
      '6. Accounts transaction section uses plain Transactions heading, '
      'subtle bottom count footer, singular/plural/filtered counts, '
      'empty-account omission, and detail navigation',
      (WidgetTester tester) async {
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
        final today = CalendarDate.today();

        await tester.runAsync(() async {
          await db.ensureInitialized();
          // Alphabetical order: Busy Wallet -> Empty Wallet -> Solo Wallet.
          await controller.completeSetup([
            AccountModel(
              id: 'acc-busy',
              name: 'Busy Wallet',
              type: AccountType.asset,
              subType: AccountSubType.cash,
              openingBalanceCents: 0,
              openingBalanceDate: today.toIsoString(),
            ),
            AccountModel(
              id: 'acc-empty-clean',
              name: 'Empty Wallet',
              type: AccountType.asset,
              subType: AccountSubType.cash,
              openingBalanceCents: 0,
              openingBalanceDate: today.toIsoString(),
            ),
            AccountModel(
              id: 'acc-solo-clean',
              name: 'Solo Wallet',
              type: AccountType.asset,
              subType: AccountSubType.cash,
              openingBalanceCents: 0,
              openingBalanceDate: today.toIsoString(),
            ),
          ]);

          await controller.recordDirectExpense(
            accountId: 'acc-busy',
            categoryId: 'cat-food',
            amountCents: 12000,
            date: today,
            description: 'Busy Lunch',
          );
          await controller.recordDirectIncome(
            accountId: 'acc-busy',
            categoryId: 'cat-salary',
            amountCents: 50000,
            date: today,
            description: 'Busy Stipend',
          );
          final voidedEntry = await controller.recordDirectExpense(
            accountId: 'acc-busy',
            categoryId: 'cat-food',
            amountCents: 4000,
            date: today,
            description: 'Busy Voided Item',
          );
          await controller.voidJournalEntry(voidedEntry!.id, 'Duplicate entry');
          await controller.recordDirectExpense(
            accountId: 'acc-solo-clean',
            categoryId: 'cat-food',
            amountCents: 8000,
            date: today,
            description: 'Solo Coffee',
          );
        });

        await tester.binding.setSurfaceSize(const Size(420, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        await tester.pumpWidget(
          _wrapHost(FinanceAccountsTab(controller: controller)),
        );
        await _settle(tester);

        // Account name remains visible on the account card above.
        expect(
          find.descendant(
            of: find.byKey(FinanceAccountCarousel.cardKey('acc-busy')),
            matching: find.text('Busy Wallet'),
          ),
          findsOneWidget,
        );

        // Heading is plain "Transactions" without account subtitle or count.
        final scrollView = find.byKey(FinanceAccountsTab.scrollViewKey);
        final sectionFinder = find.byKey(
          FinanceAccountTransactionHistory.sectionKey,
        );
        await tester.dragUntilVisible(
          sectionFinder,
          scrollView,
          const Offset(0, -200),
        );
        await _settle(tester);
        final sectionBar = tester.widget<FinanceSectionBar>(
          find.descendant(
            of: sectionFinder,
            matching: find.byType(FinanceSectionBar),
          ),
        );
        expect(sectionBar.title, 'Transactions');
        expect(sectionBar.subtitle, isNull);
        expect(sectionBar.count, isNull);
        expect(find.text('Activity for Busy Wallet'), findsNothing);
        expect(find.text('Account Transactions'), findsNothing);

        // Footer shows filtered count subtly below the populated list.
        final footerFinder = find.byKey(
          FinanceAccountTransactionHistory.transactionCountFooterKey,
        );
        expect(footerFinder, findsOneWidget);
        expect(
          tester.widget<Text>(footerFinder).data,
          '2 active transactions (1 hidden)',
        );
        final headingBottom = tester.getBottomLeft(
          find.descendant(
            of: sectionFinder,
            matching: find.text('Transactions'),
          ),
        );
        final footerTop = tester.getTopLeft(footerFinder);
        expect(footerTop.dy, greaterThan(headingBottom.dy));

        // Toggling Show Voided & Superseded reveals all 3 transactions.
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
        expect(tester.widget<Text>(footerFinder).data, '3 transactions');

        // Tapping a row still opens transaction detail sheet.
        final busyLunch = find.text('Busy Lunch');
        await Scrollable.ensureVisible(
          tester.element(busyLunch),
          alignment: 0.5,
        );
        await _settle(tester);
        await tester.tap(busyLunch);
        await _settle(tester);
        final detailSheet = find.byKey(DaywellSheetKeys.surfaceKey);
        expect(detailSheet, findsOneWidget);
        expect(
          find.descendant(
            of: detailSheet,
            matching: find.text('Busy Lunch'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip('Close').last);
        await _settle(tester);
        expect(detailSheet, findsNothing);

        // Switch to Empty Wallet -> no zero-count footer.
        tester.widget<CustomScrollView>(scrollView).controller!.jumpTo(0.0);
        await _settle(tester);
        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        _expectSelectedHistoryAccount(tester, 'Empty Wallet');
        expect(
          find.text('No transactions for Empty Wallet yet'),
          findsOneWidget,
        );
        expect(footerFinder, findsNothing);

        // Switch to Solo Wallet -> singular count wording.
        await tester.tap(find.byKey(FinanceAccountCarousel.nextButtonKey));
        await _settle(tester);
        _expectSelectedHistoryAccount(tester, 'Solo Wallet');
        expect(find.text('Solo Coffee'), findsOneWidget);
        expect(footerFinder, findsOneWidget);
        expect(tester.widget<Text>(footerFinder).data, '1 transaction');
        expect(tester.takeException(), isNull);
      },
    );

    test(
      '7. formatCountFooter handles singular, plural, pagination, and '
      'hidden-voided filter wording accurately',
      () {
        expect(
          FinanceAccountTransactionHistory.formatCountFooter(
            visibleCount: 1,
            totalCount: 1,
            hiddenVoidedCount: 0,
            showVoided: false,
          ),
          '1 transaction',
        );
        expect(
          FinanceAccountTransactionHistory.formatCountFooter(
            visibleCount: 24,
            totalCount: 24,
            hiddenVoidedCount: 0,
            showVoided: false,
          ),
          '24 transactions',
        );
        expect(
          FinanceAccountTransactionHistory.formatCountFooter(
            visibleCount: 30,
            totalCount: 35,
            hiddenVoidedCount: 0,
            showVoided: false,
          ),
          'Showing 30 of 35 transactions',
        );
        expect(
          FinanceAccountTransactionHistory.formatCountFooter(
            visibleCount: 1,
            totalCount: 1,
            hiddenVoidedCount: 1,
            showVoided: false,
          ),
          '1 active transaction (1 hidden)',
        );
        expect(
          FinanceAccountTransactionHistory.formatCountFooter(
            visibleCount: 30,
            totalCount: 35,
            hiddenVoidedCount: 2,
            showVoided: false,
          ),
          'Showing 30 of 35 active transactions (2 hidden)',
        );
        expect(
          FinanceAccountTransactionHistory.formatCountFooter(
            visibleCount: 6,
            totalCount: 6,
            hiddenVoidedCount: 2,
            showVoided: true,
          ),
          '6 transactions',
        );
      },
    );
  });
}
