import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_composer_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

const String _kCbeId = 'acc-cbe';
const String _kTelebirrId = 'acc-telebirr';
const String _kFoodCatId = 'cat-food';
const String _kSalaryCatId = 'cat-salary';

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
  Size surfaceSize = const Size(393, 852),
  double textScale = 1.0,
  bool disableAnimations = false,
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    darkTheme: DaywellTheme.dark,
    themeMode: themeMode,
    builder: (BuildContext context, Widget? widget) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(
          size: surfaceSize,
          textScaler: TextScaler.linear(textScale),
          disableAnimations: disableAnimations,
        ),
        child: widget!,
      );
    },
    home: Scaffold(
      body: FinanceThemeScope(child: child),
    ),
  );
}

Future<
    ({
      AppDatabase db,
      FinanceController controller,
      PartyModel sara,
    })> _createFixture(WidgetTester tester) async {
  configureSqliteForHostTests();
  final db = AppDatabase(NativeDatabase.memory());
  final controller = FinanceController(
    repository: DriftFinanceRepository(db),
  );
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() async {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    controller.dispose();
    await tester.runAsync(
      () => db.close().timeout(const Duration(seconds: 10)),
    );
  });

  PartyModel? sara;
  await tester.runAsync(() async {
    await db.ensureInitialized();
    await controller.completeSetup([
      AccountModel(
        id: _kCbeId,
        name: 'CBE Main',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 2500000,
        openingBalanceDate: '2026-09-01',
      ),
      AccountModel(
        id: _kTelebirrId,
        name: 'Telebirr Wallet',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
        openingBalanceCents: 800000,
        openingBalanceDate: '2026-09-01',
      ),
    ]);
    sara = await controller.createParty(name: 'Sara Tadesse');
  });

  return (db: db, controller: controller, sara: sara!);
}

Finder _verticalScrollable() {
  return find
      .byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      )
      .first;
}

Future<void> _waitForDbAction(
  WidgetTester tester,
  bool Function() predicate,
) async {
  for (var i = 0; i < 80; i++) {
    await tester.pump(const Duration(milliseconds: 25));
    if (predicate() &&
        find.byType(CircularProgressIndicator).evaluate().isEmpty) {
      break;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
  }
  await _settle(tester);
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage C6 — Finance Transaction Swipe Actions', () {
    testWidgets(
      '1. eligible expense and income rows reveal Edit on swipe right and Void on swipe left',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        late final JournalEntryModel expense;
        late final JournalEntryModel income;
        await tester.runAsync(() async {
          expense = (await fixture.controller.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 25000,
            date: CalendarDate(year: 2026, month: 11, day: 12),
            description: 'Weekly groceries',
          ))!;
          income = (await fixture.controller.recordDirectIncome(
            accountId: _kCbeId,
            categoryId: _kSalaryCatId,
            amountCents: 1500000,
            date: CalendarDate(year: 2026, month: 11, day: 11),
            description: 'Monthly salary',
          ))!;
        });

        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: fixture.controller)),
        );
        await _settle(tester);

        // Actions are hidden until swiped.
        expect(
          find.byKey(FinanceTransactionsTab.swipeEditActionKey(expense.id)),
          findsNothing,
        );
        expect(
          find.byKey(FinanceTransactionsTab.swipeVoidActionKey(expense.id)),
          findsNothing,
        );

        final expSlidableFinder =
            find.byKey(FinanceTransactionsTab.swipeableRowKey(expense.id));
        final incSlidableFinder =
            find.byKey(FinanceTransactionsTab.swipeableRowKey(income.id));
        expect(expSlidableFinder, findsOneWidget);
        expect(incSlidableFinder, findsOneWidget);

        final expSlidable = tester.widget<Slidable>(expSlidableFinder);
        expect(expSlidable.startActionPane, isNotNull);
        expect(expSlidable.endActionPane, isNotNull);
        expect(expSlidable.startActionPane!.dragDismissible, isFalse);
        expect(expSlidable.endActionPane!.dragDismissible, isFalse);
        expect(expSlidable.startActionPane!.dismissible, isNull);
        expect(expSlidable.endActionPane!.dismissible, isNull);

        // Swipe right on expense -> reveals Edit without executing.
        await tester.drag(find.text('Weekly groceries'), const Offset(180, 0));
        await _settle(tester);
        expect(
          find.byKey(FinanceTransactionsTab.swipeEditActionKey(expense.id)),
          findsOneWidget,
        );
        expect(find.byType(FinanceComposerSheet), findsNothing);

        // Swipe left on income -> reveals Void and auto-closes expense pane.
        await tester.drag(find.text('Monthly salary'), const Offset(-180, 0));
        await _settle(tester);
        expect(
          find.byKey(FinanceTransactionsTab.swipeVoidActionKey(income.id)),
          findsOneWidget,
        );
        expect(
          find.byKey(FinanceTransactionsTab.swipeEditActionKey(expense.id)),
          findsNothing,
        );
      },
    );

    testWidgets(
      '2. enforces capability flags across transfer, debt, refund, manual split, third-party, voided, superseded, and legacy entries',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        late final JournalEntryModel transfer;
        late final JournalEntryModel debtEntry;
        late final JournalEntryModel refundedExpense;
        late final JournalEntryModel refundEntry;
        late final JournalEntryModel manualSplit;
        late final JournalEntryModel voidedEntry;
        late final JournalEntryModel supersededEntry;

        await tester.runAsync(() async {
          final c = fixture.controller;
          await c.recordTransfer(
            fromAssetAccountId: _kCbeId,
            toAssetAccountId: _kTelebirrId,
            amountCents: 20000,
            date: '2026-11-16',
            description: 'Wallet transfer',
          );
          transfer = c.state.journalEntries
              .firstWhere((e) => e.description == 'Wallet transfer');

          final debt = (await c.lendMoney(
            partyId: fixture.sara.id,
            sourceAccountId: _kCbeId,
            amountCents: 50000,
            date: CalendarDate(year: 2026, month: 11, day: 15),
            dueDate: CalendarDate(year: 2026, month: 12, day: 15),
            description: 'Loan to Sara',
          ))!;
          debtEntry = c.state.journalEntries
              .firstWhere((e) => e.id == debt.originEntryId);

          refundedExpense = (await c.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 40000,
            date: CalendarDate(year: 2026, month: 11, day: 14),
            description: 'Refunded market',
          ))!;
          refundEntry = (await c.recordExpenseRefund(
            originalEntryId: refundedExpense.id,
            refundAccountId: _kCbeId,
            refundCents: 10000,
            date: CalendarDate(year: 2026, month: 11, day: 14),
          ))!;

          manualSplit = (await c.recordSplitExpense(
            paidAccountId: _kCbeId,
            myCategoryId: _kFoodCatId,
            myShareCents: 15000,
            theirShareCents: 10000,
            partyId: fixture.sara.id,
            date: CalendarDate(year: 2026, month: 11, day: 13),
            description: 'Shared dinner',
          ))!;

          // Third-party-paid expense (debt-origin payable, no cash movement).
          final tpDate = DateTime.utc(2026, 11, 12, 12, 0);
          await fixture.db.into(fixture.db.journalEntriesTable).insert(
                JournalEntriesTableCompanion.insert(
                  id: 'je-tp-expense',
                  entryType: EntryType.debtIssuance.dbValue,
                  description: 'Friend paid taxi',
                  occurrenceDate: '2026-11-12',
                  createdAt: tpDate,
                ),
              );
          await fixture.db.into(fixture.db.postingsTable).insert(
                PostingsTableCompanion.insert(
                  id: 'p-tp-dr',
                  entryId: 'je-tp-expense',
                  accountId: SystemControlAccounts.expense,
                  amountCents: 10000,
                  direction: 'debit',
                  accountMovementDate: '2026-11-12',
                  categoryId: const Value(_kFoodCatId),
                ),
              );
          await fixture.db.into(fixture.db.postingsTable).insert(
                PostingsTableCompanion.insert(
                  id: 'p-tp-cr',
                  entryId: 'je-tp-expense',
                  accountId: SystemControlAccounts.payable,
                  amountCents: 10000,
                  direction: 'credit',
                  accountMovementDate: '2026-11-12',
                ),
              );
          await fixture.db.into(fixture.db.debtsTable).insert(
                DebtsTableCompanion.insert(
                  id: 'debt-tp-expense',
                  originEntryId: 'je-tp-expense',
                  partyId: Value(fixture.sara.id),
                  debtType: 'payable',
                  principalCents: 10000,
                  outstandingCents: 10000,
                  createdAt: tpDate,
                ),
              );

          // Legacy USD archived entry.
          final legacyDate = DateTime.utc(2026, 10, 15);
          await fixture.db.into(fixture.db.accountsTable).insert(
                AccountsTableCompanion.insert(
                  id: 'acc-usd-legacy',
                  name: 'USD Savings',
                  type: 'asset',
                  subType: const Value('bank'),
                  currencyCode: const Value('USD'),
                  openingBalanceCents: const Value(50000),
                  createdAt: legacyDate,
                ),
              );
          await fixture.db.into(fixture.db.journalEntriesTable).insert(
                JournalEntriesTableCompanion.insert(
                  id: 'je-usd-legacy',
                  entryType: 'standard',
                  description: 'Legacy USD stay',
                  occurrenceDate: '2026-10-15',
                  createdAt: legacyDate,
                ),
              );
          await fixture.db.into(fixture.db.postingsTable).insert(
                PostingsTableCompanion.insert(
                  id: 'p-usd-dr',
                  entryId: 'je-usd-legacy',
                  accountId: SystemControlAccounts.expense,
                  amountCents: 15000,
                  direction: 'debit',
                  accountMovementDate: '2026-10-15',
                  categoryId: const Value(_kFoodCatId),
                ),
              );
          await fixture.db.into(fixture.db.postingsTable).insert(
                PostingsTableCompanion.insert(
                  id: 'p-usd-cr',
                  entryId: 'je-usd-legacy',
                  accountId: 'acc-usd-legacy',
                  amountCents: 15000,
                  direction: 'credit',
                  accountMovementDate: '2026-10-15',
                ),
              );
          await c.loadAll();

          voidedEntry = (await c.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 5000,
            date: CalendarDate(year: 2026, month: 11, day: 11),
            description: 'Voided snack',
          ))!;
          await c.voidJournalEntry(voidedEntry.id, 'Duplicate');

          supersededEntry = (await c.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 8000,
            date: CalendarDate(year: 2026, month: 11, day: 10),
            description: 'Superseded lunch',
          ))!;
          final replacement = DoubleEntryEngine.buildDirectExpense(
            entryId: 'je-replacement-lunch',
            paidAccountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 9000,
            date: '2026-11-10',
            description: 'Corrected lunch',
            correctedFromEntryId: supersededEntry.id,
          );
          await c.correctJournalEntry(
            originalEntryId: supersededEntry.id,
            replacementEntry: replacement['entry'] as JournalEntryModel,
            replacementPostings: replacement['postings'] as List<PostingModel>,
            correctionReason: 'Receipt fix',
          );
        });

        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: fixture.controller)),
        );
        await _settle(tester);

        // Show voided & superseded rows to verify they expose zero swipe panes.
        final moreFiltersChip =
            find.byKey(FinanceTransactionsTab.moreFiltersButtonKey);
        await tester.ensureVisible(moreFiltersChip);
        await _settle(tester);
        await tester.tap(moreFiltersChip);
        await _settle(tester);
        await tester.ensureVisible(
          find.byKey(FinanceTransactionsTab.showVoidedSwitchKey),
        );
        await _settle(tester);
        await tester
            .tap(find.byKey(FinanceTransactionsTab.showVoidedSwitchKey));
        await _settle(tester);
        await tester.binding.handlePopRoute();
        await _settle(tester);

        // Transfer: Edit + Void.
        final transferSlidable = tester.widget<Slidable>(
          find.byKey(FinanceTransactionsTab.swipeableRowKey(transfer.id)),
        );
        expect(transferSlidable.startActionPane, isNotNull);
        expect(transferSlidable.endActionPane, isNotNull);

        // Debt-origin (no settlement): Void only (no Edit).
        final debtSlidable = tester.widget<Slidable>(
          find.byKey(FinanceTransactionsTab.swipeableRowKey(debtEntry.id)),
        );
        expect(debtSlidable.startActionPane, isNull);
        expect(debtSlidable.endActionPane, isNotNull);

        // Refund entry: Void only (no Edit).
        await tester.scrollUntilVisible(
          find.byKey(FinanceTransactionsTab.swipeableRowKey(refundEntry.id)),
          200,
          scrollable: _verticalScrollable(),
        );
        final refundSlidable = tester.widget<Slidable>(
          find.byKey(FinanceTransactionsTab.swipeableRowKey(refundEntry.id)),
        );
        expect(refundSlidable.startActionPane, isNull);
        expect(refundSlidable.endActionPane, isNotNull);

        // Expense with active refund: neither Edit nor Void.
        expect(
          find.byKey(
            FinanceTransactionsTab.swipeableRowKey(refundedExpense.id),
          ),
          findsNothing,
        );

        // Manual split portion rows remain tap-only (no Slidable).
        expect(
          find.byKey(FinanceTransactionsTab.swipeableRowKey(manualSplit.id)),
          findsNothing,
        );

        // Unsettled third-party-paid expense: requires Currency Review
        // (read-only per Stage 2.2 ETB isolation / stage2b test), so it sits
        // in the collapsed legacy archive card and exposes no Slidable.
        final legacyCardHeader = find.text(
          'Legacy Non-ETB Entries (2) · Read-Only',
        );
        await tester.scrollUntilVisible(
          legacyCardHeader,
          200,
          scrollable: _verticalScrollable(),
        );
        await tester.tap(legacyCardHeader);
        await _settle(tester);
        await tester.scrollUntilVisible(
          find.text('Friend paid taxi'),
          200,
          scrollable: _verticalScrollable(),
        );
        expect(find.text('Friend paid taxi'), findsOneWidget);
        expect(
          find.byKey(
            FinanceTransactionsTab.swipeableRowKey('je-tp-expense'),
          ),
          findsNothing,
        );

        // Voided, superseded, and legacy entries expose no Slidable.
        expect(
          find.byKey(FinanceTransactionsTab.swipeableRowKey(voidedEntry.id)),
          findsNothing,
        );
        expect(
          find.byKey(
            FinanceTransactionsTab.swipeableRowKey(supersededEntry.id),
          ),
          findsNothing,
        );
        expect(
          find.byKey(FinanceTransactionsTab.swipeableRowKey('je-usd-legacy')),
          findsNothing,
        );
      },
    );

    testWidgets(
      '3. partial swipe snaps closed without executing and tapping Edit opens existing editor',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        late final JournalEntryModel expense;
        await tester.runAsync(() async {
          expense = (await fixture.controller.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 6000,
            feeCents: 61,
            date: CalendarDate(year: 2026, month: 11, day: 10),
            description: 'Evening coffee',
          ))!;
        });

        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: fixture.controller)),
        );
        await _settle(tester);

        // Partial swipe right (< 35% threshold) does not open or execute.
        await tester.drag(find.text('Evening coffee'), const Offset(40, 0));
        await _settle(tester);
        expect(
          find.byKey(FinanceTransactionsTab.swipeEditActionKey(expense.id)),
          findsNothing,
        );
        expect(find.byType(FinanceComposerSheet), findsNothing);

        // Full swipe right reveals Edit; tapping Edit opens editor prefilled.
        await tester.drag(find.text('Evening coffee'), const Offset(180, 0));
        await _settle(tester);
        await tester.tap(
          find.byKey(FinanceTransactionsTab.swipeEditActionKey(expense.id)),
        );
        await _settle(tester);

        expect(find.byType(FinanceComposerSheet), findsOneWidget);
        expect(find.textContaining('Evening coffee'), findsWidgets);
      },
    );

    testWidgets(
      '4. Void requires confirmation, Cancel keeps entry active, and confirming preserves audit postings',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        late final JournalEntryModel expense;
        await tester.runAsync(() async {
          expense = (await fixture.controller.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 12000,
            date: CalendarDate(year: 2026, month: 11, day: 10),
            description: 'Cafe lunch',
          ))!;
        });
        final initialPostingCount = fixture.controller.state.postings
            .where((p) => p.entryId == expense.id)
            .length;

        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: fixture.controller)),
        );
        await _settle(tester);

        // Swipe left -> Void opens confirmation sheet.
        await tester.drag(find.text('Cafe lunch'), const Offset(-180, 0));
        await _settle(tester);
        await tester.tap(
          find.byKey(FinanceTransactionsTab.swipeVoidActionKey(expense.id)),
        );
        await _settle(tester);
        expect(find.text('Void Ledger Entry'), findsOneWidget);

        // Cancel leaves transaction unchanged.
        await tester.tap(find.text('Cancel'));
        await _settle(tester);
        final afterCancel = fixture.controller.state.journalEntries
            .firstWhere((e) => e.id == expense.id);
        expect(afterCancel.isVoided, isFalse);

        // Swipe left -> Void -> enter reason -> confirm Void.
        await tester.drag(find.text('Cafe lunch'), const Offset(-180, 0));
        await _settle(tester);
        await tester.tap(
          find.byKey(FinanceTransactionsTab.swipeVoidActionKey(expense.id)),
        );
        await _settle(tester);
        await tester.enterText(
          find.byType(TextField).last,
          'Charged twice',
        );
        await tester.tap(find.text('Void'));
        await _waitForDbAction(
          tester,
          () => fixture.controller.state.journalEntries
              .firstWhere((e) => e.id == expense.id)
              .isVoided,
        );

        final afterVoid = fixture.controller.state.journalEntries
            .firstWhere((e) => e.id == expense.id);
        expect(afterVoid.isVoided, isTrue);
        expect(afterVoid.voidReason, 'Charged twice');
        expect(
          fixture.controller.state.postings
              .where((p) => p.entryId == expense.id)
              .length,
          initialPostingCount,
        );
      },
    );

    testWidgets(
      '5. preserves tap-to-detail, long-press menu, TalkBack More actions, and closes pane on vertical scroll',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        late final JournalEntryModel firstExpense;
        await tester.runAsync(() async {
          for (var i = 0; i < 12; i++) {
            final entry = (await fixture.controller.recordDirectExpense(
              accountId: _kCbeId,
              categoryId: _kFoodCatId,
              amountCents: 1000 + i,
              date: CalendarDate(year: 2026, month: 11, day: 12),
              description: 'Scroll Item $i',
            ))!;
            if (i == 11) firstExpense = entry;
          }
        });

        await tester.pumpWidget(
          _wrapHost(FinanceTransactionsTab(controller: fixture.controller)),
        );
        await _settle(tester);

        // Open pane then scroll vertically -> pane closes cleanly.
        await tester.drag(find.text('Scroll Item 11'), const Offset(180, 0));
        await _settle(tester);
        expect(
          find.byKey(
            FinanceTransactionsTab.swipeEditActionKey(firstExpense.id),
          ),
          findsOneWidget,
        );
        await tester.drag(_verticalScrollable(), const Offset(0, -180));
        await _settle(tester);
        expect(
          find.byKey(
            FinanceTransactionsTab.swipeEditActionKey(firstExpense.id),
          ),
          findsNothing,
        );

        // Scroll back to top and verify TalkBack More actions.
        await tester.drag(_verticalScrollable(), const Offset(0, 220));
        await _settle(tester);

        final rowFinder = find.ancestor(
          of: find.text('Scroll Item 11'),
          matching: find.byType(DaywellListRow),
        );
        final semantics = tester.getSemantics(rowFinder);
        const moreAction = CustomSemanticsAction(label: 'More actions');
        final actionId = CustomSemanticsAction.getIdentifier(moreAction);
        expect(
          semantics.getSemanticsData().customSemanticsActionIds,
          contains(actionId),
        );
        semantics.owner!.performAction(
          semantics.id,
          SemanticsAction.customAction,
          actionId,
        );
        await _settle(tester);
        expect(find.text('View details'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await _settle(tester);

        // Long-press still opens contextual action sheet.
        await tester.longPress(find.text('Scroll Item 11'));
        await _settle(tester);
        expect(find.text('View details'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await _settle(tester);

        // Tap still opens detail sheet.
        await tester.tap(find.text('Scroll Item 11'));
        await _settle(tester);
        expect(find.text('Transaction information'), findsOneWidget);
      },
    );

    testWidgets(
      '6. uses BehindMotion when reduced motion is enabled and avoids overflow at 320dp and 393dp with large text scale',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        late final JournalEntryModel expense;
        await tester.runAsync(() async {
          expense = (await fixture.controller.recordDirectExpense(
            accountId: _kTelebirrId,
            categoryId: _kFoodCatId,
            amountCents: 6000,
            feeCents: 61,
            date: CalendarDate(year: 2026, month: 11, day: 10),
            description: 'Morning macchiato',
          ))!;
        });

        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final configs = <(Size, double, bool, ThemeMode)>[
          (const Size(320, 740), 1.3, false, ThemeMode.light),
          (const Size(320, 740), 1.6, true, ThemeMode.dark),
          (const Size(393, 852), 1.6, true, ThemeMode.light),
        ];

        for (final cfg in configs) {
          tester.view.physicalSize = cfg.$1;
          tester.view.devicePixelRatio = 1.0;
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          await tester.pumpWidget(
            _wrapHost(
              FinanceTransactionsTab(controller: fixture.controller),
              surfaceSize: cfg.$1,
              textScale: cfg.$2,
              disableAnimations: cfg.$3,
              themeMode: cfg.$4,
            ),
          );
          await _settle(tester);

          final slidable = tester.widget<Slidable>(
            find.byKey(FinanceTransactionsTab.swipeableRowKey(expense.id)),
          );
          if (cfg.$3) {
            expect(slidable.startActionPane!.motion, isA<BehindMotion>());
            expect(slidable.endActionPane!.motion, isA<BehindMotion>());
          } else {
            expect(slidable.startActionPane!.motion, isA<DrawerMotion>());
            expect(slidable.endActionPane!.motion, isA<DrawerMotion>());
          }

          await tester.drag(
            find.text('Morning macchiato'),
            const Offset(160, 0),
          );
          await _settle(tester);
          expect(tester.takeException(), isNull);
          expect(
            tester
                .getRect(find.byKey(
                  FinanceTransactionsTab.swipeEditActionKey(expense.id),
                ))
                .height,
            greaterThanOrEqualTo(48),
          );

          await tester.drag(
            find.text('Morning macchiato'),
            const Offset(-280, 0),
          );
          await _settle(tester);
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
