import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_shared_widgets.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

const String _kCbeId = 'acc-cbe';
const String _kTelebirrId = 'acc-telebirr';
const String _kFoodCatId = 'cat-food';
const String _kSalaryCatId = 'cat-salary';
const String _kFeeCatId = SystemControlAccounts.feeCategoryId;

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
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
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

Future<void> _setRawOccurrenceDate(
  AppDatabase db, {
  required String entryId,
  required String rawDate,
}) {
  return (db.update(db.journalEntriesTable)..where((t) => t.id.equals(entryId)))
      .write(JournalEntriesTableCompanion(occurrenceDate: Value(rawDate)));
}

Finder _verticalScrollable() {
  return find
      .byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      )
      .first;
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage C5 — Compact Ledger Rows & Exact Principal/Fee Formula', () {
    testWidgets(
      '1. displays exact principal 60.00 ETB above prominent 60.00 + 0.61 = 60.61 ETB formula on quiet two-line row',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.recordDirectExpense(
            accountId: _kTelebirrId,
            categoryId: _kFoodCatId,
            amountCents: 6000,
            feeCents: 61,
            feeCategoryId: _kFeeCatId,
            date: CalendarDate(year: 2026, month: 11, day: 10),
            description: 'Evening coffee',
          );
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(controller: fixture.controller),
          ),
        );
        await _settle(tester);

        final rowFinder = find.ancestor(
          of: find.text('Evening coffee'),
          matching: find.byType(DaywellListRow),
        );
        expect(rowFinder, findsOneWidget);

        final rowWidget = tester.widget<DaywellListRow>(rowFinder);
        expect(rowWidget.showChevron, isFalse);

        final principalFinder = find.descendant(
          of: rowFinder,
          matching: find.text('60.00 ETB'),
        );
        final formulaFinder = find.descendant(
          of: rowFinder,
          matching: find.text('60.00 + 0.61 = 60.61 ETB'),
        );
        expect(principalFinder, findsOneWidget);
        expect(formulaFinder, findsOneWidget);

        final principalText = tester.widget<Text>(principalFinder);
        final formulaAmountFinder = find.ancestor(
          of: formulaFinder,
          matching: find.byType(FinanceAmountText),
        );
        final formulaWidget =
            tester.widget<FinanceAmountText>(formulaAmountFinder);
        final principalSize = principalText.style?.fontSize ?? 0;
        expect(principalSize, greaterThan(0));
        expect(formulaWidget.isProminent, isTrue);
        // Principal top line uses footnote (13sp) < prominent headline (17sp).
        expect(principalSize, lessThan(17));

        // Vertical hierarchy: principal appears above formula on the row.
        final principalRect = tester.getRect(principalFinder);
        final formulaRect = tester.getRect(formulaFinder);
        expect(principalRect.top, lessThan(formulaRect.top));

        // Row keeps concise context without repeating title.
        expect(
          find.descendant(
            of: rowFinder,
            matching: find.textContaining('Telebirr Wallet'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '2. no-fee income, expense, and transfer rows retain simple signed amounts without additive formulas',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.recordDirectIncome(
            accountId: _kCbeId,
            categoryId: _kSalaryCatId,
            amountCents: 1500000,
            date: CalendarDate(year: 2026, month: 11, day: 12),
            description: 'Monthly Salary',
          );
          await fixture.controller.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 25000,
            feeCents: 0,
            date: CalendarDate(year: 2026, month: 11, day: 11),
            description: 'Bakery loaf',
          );
          await fixture.controller.recordTransfer(
            fromAssetAccountId: _kCbeId,
            toAssetAccountId: _kTelebirrId,
            amountCents: 50000,
            transferFeeCents: 0,
            date: '2026-11-10',
            description: 'Wallet refill',
          );
          await fixture.controller.recordTransfer(
            fromAssetAccountId: _kCbeId,
            toAssetAccountId: _kTelebirrId,
            amountCents: 20000,
            transferFeeCents: 500,
            feeCategoryId: _kFeeCatId,
            date: '2026-11-09',
            description: 'Urgent transfer',
          );
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(controller: fixture.controller),
          ),
        );
        await _settle(tester);

        expect(find.text('+15,000.00 ETB'), findsOneWidget);
        expect(find.text('-250.00 ETB'), findsOneWidget);
        expect(find.text('500.00 ETB'), findsOneWidget);
        expect(find.text('-500.00 ETB'), findsNothing);

        // Transfer with fee shows additive formula cleanly.
        expect(find.text('200.00 ETB'), findsOneWidget);
        expect(find.text('200.00 + 5.00 = 205.00 ETB'), findsOneWidget);
        // Only the fee transfer produces a formula.
        expect(find.textContaining(' = '), findsOneWidget);
      },
    );

    testWidgets(
      '3. debt, refund, split, third-party paid expense, voided, and superseded rows preserve required context',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          final c = fixture.controller;
          // Lend with bank fee: must say "Your bank fee" and never charge fee to Sara.
          await c.lendMoney(
            partyId: fixture.sara.id,
            sourceAccountId: _kCbeId,
            amountCents: 50000,
            feeCents: 300,
            feeCategoryId: _kFeeCatId,
            date: CalendarDate(year: 2026, month: 11, day: 15),
            dueDate: CalendarDate(year: 2026, month: 12, day: 15),
            description: 'Lunch advance',
          );
          await c.borrowMoney(
            partyId: fixture.sara.id,
            destinationAccountId: _kTelebirrId,
            amountCents: 30000,
            date: CalendarDate(year: 2026, month: 11, day: 14),
            dueDate: CalendarDate(year: 2026, month: 12, day: 14),
            description: 'Borrowed cab fare',
          );
          // Expense + partial refund.
          final refunded = await c.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 40000,
            date: CalendarDate(year: 2026, month: 11, day: 13),
            description: 'Market basket',
          );
          await c.recordExpenseRefund(
            originalEntryId: refunded!.id,
            refundAccountId: _kCbeId,
            refundCents: 10000,
            date: CalendarDate(year: 2026, month: 11, day: 13),
          );
          // Manual split expense.
          await c.recordSplitExpense(
            paidAccountId: _kCbeId,
            myCategoryId: _kFoodCatId,
            myShareCents: 15000,
            theirShareCents: 10000,
            partyId: fixture.sara.id,
            date: CalendarDate(year: 2026, month: 11, day: 12),
            description: 'Shared dinner',
          );
          // Third-party paid expense with a fee posting: must NOT render additive deduction formula.
          final tpDate = DateTime.utc(2026, 11, 11, 12, 0);
          await fixture.db.into(fixture.db.journalEntriesTable).insert(
                JournalEntriesTableCompanion.insert(
                  id: 'je-tp-fee',
                  entryType: EntryType.debtIssuance.dbValue,
                  description: 'Friend paid taxi',
                  occurrenceDate: '2026-11-11',
                  createdAt: tpDate,
                ),
              );
          await fixture.db.into(fixture.db.postingsTable).insert(
                PostingsTableCompanion.insert(
                  id: 'p-tp-exp',
                  entryId: 'je-tp-fee',
                  accountId: SystemControlAccounts.expense,
                  amountCents: 10000,
                  direction: 'debit',
                  accountMovementDate: '2026-11-11',
                  categoryId: const Value(_kFoodCatId),
                ),
              );
          await fixture.db.into(fixture.db.postingsTable).insert(
                PostingsTableCompanion.insert(
                  id: 'p-tp-fee',
                  entryId: 'je-tp-fee',
                  accountId: SystemControlAccounts.expense,
                  amountCents: 200,
                  direction: 'debit',
                  accountMovementDate: '2026-11-11',
                  categoryId: const Value(_kFeeCatId),
                ),
              );
          await fixture.db.into(fixture.db.postingsTable).insert(
                PostingsTableCompanion.insert(
                  id: 'p-tp-pay',
                  entryId: 'je-tp-fee',
                  accountId: SystemControlAccounts.payable,
                  amountCents: 10200,
                  direction: 'credit',
                  accountMovementDate: '2026-11-11',
                ),
              );
          await fixture.db.into(fixture.db.debtsTable).insert(
                DebtsTableCompanion.insert(
                  id: 'debt-tp-fee',
                  originEntryId: 'je-tp-fee',
                  partyId: Value(fixture.sara.id),
                  debtType: 'payable',
                  principalCents: 10000,
                  outstandingCents: 10000,
                  createdAt: tpDate,
                ),
              );
          await c.loadAll();

          // Voided entry.
          final voided = await c.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 5000,
            date: CalendarDate(year: 2026, month: 11, day: 10),
            description: 'Duplicate snack',
          );
          await c.voidJournalEntry(voided!.id, 'Entered twice');

          // Superseded entry via correction chain.
          final orig = await c.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 8000,
            date: CalendarDate(year: 2026, month: 11, day: 9),
            description: 'Wrong lunch price',
          );
          final replacement = DoubleEntryEngine.buildDirectExpense(
            entryId: 'je-fixed-lunch',
            paidAccountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 9000,
            date: '2026-11-09',
            description: 'Corrected lunch price',
            correctedFromEntryId: orig!.id,
          );
          await c.correctJournalEntry(
            originalEntryId: orig.id,
            replacementEntry: replacement['entry'] as JournalEntryModel,
            replacementPostings: replacement['postings'] as List<PostingModel>,
            correctionReason: 'Updated receipt total',
          );
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(controller: fixture.controller),
          ),
        );
        await _settle(tester);

        // Reveal voided and superseded rows through More Filters -> Show Voided.
        final moreFiltersChip =
            find.byKey(FinanceTransactionsTab.moreFiltersButtonKey);
        await tester.ensureVisible(moreFiltersChip);
        await _settle(tester);
        await tester.tap(moreFiltersChip);
        await _settle(tester);
        final showVoidedSwitch =
            find.byKey(FinanceTransactionsTab.showVoidedSwitchKey);
        await tester.ensureVisible(showVoidedSwitch);
        await _settle(tester);
        await tester.tap(showVoidedSwitch);
        await _settle(tester);
        await tester.binding.handlePopRoute();
        await _settle(tester);

        // Lend row: formula + "Your bank fee" + "Lent".
        expect(find.text('500.00 ETB'), findsOneWidget);
        expect(find.text('500.00 + 3.00 = 503.00 ETB'), findsOneWidget);
        expect(find.textContaining('Your bank fee'), findsOneWidget);
        expect(find.textContaining('Lent'), findsOneWidget);

        // Borrow row.
        await tester.scrollUntilVisible(
          find.text('Borrowed cab fare'),
          200,
          scrollable: _verticalScrollable(),
        );
        expect(find.textContaining('Borrowed'), findsWidgets);

        // Refund + Partial Refund context.
        await tester.scrollUntilVisible(
          find.text('Market basket'),
          200,
          scrollable: _verticalScrollable(),
        );
        expect(find.textContaining('Partial Refund'), findsOneWidget);
        expect(find.textContaining('Refund'), findsWidgets);

        // Manual split portion rows.
        await tester.scrollUntilVisible(
          find.textContaining('Shared dinner'),
          200,
          scrollable: _verticalScrollable(),
        );
        expect(find.textContaining('Split 1/2'), findsOneWidget);

        // Voided row.
        await tester.scrollUntilVisible(
          find.text('Duplicate snack'),
          200,
          scrollable: _verticalScrollable(),
        );
        expect(find.textContaining('Voided'), findsWidgets);

        // Superseded row.
        await tester.scrollUntilVisible(
          find.text('Wrong lunch price'),
          200,
          scrollable: _verticalScrollable(),
        );
        expect(find.textContaining('Superseded'), findsOneWidget);

        // Unsettled third-party paid expense sits inside the collapsed Legacy
        // card per Stage 2.2 ETB isolation; expanding must show "Paid by other"
        // and NOT an additive deduction formula.
        final legacyCardHeader = find.text(
          'Legacy Non-ETB Entries (1) · Read-Only',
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
        expect(find.textContaining('Paid by other'), findsOneWidget);
        expect(find.textContaining('100.00 + 2.00 = 102.00 ETB'), findsNothing);
      },
    );
  });

  group('Stage C5 — Reliable Ethiopian/Gregorian Date Grouping', () {
    testWidgets(
      '4. groups Gregorian, spaced/unspaced Ethiopian ISO, named English/Amharic Ethiopian, and Pagume equivalents into one section per day',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          final c = fixture.controller;
          final rawDates = <(String, String)>[
            ('Gregorian canonical', '2026-11-10'),
            ('Ethiopian EC spaced', '2019-03-01 EC'),
            ('Ethiopian EC compact', '2019-03-01EC'),
            ('Ethiopian English named', 'Hidar 1, 2019'),
            ('Ethiopian Amharic named', 'ኅዳር 1, 2019 ዓ.ም.'),
            ('Pagume Gregorian', '2026-09-10'),
            ('Pagume Ethiopian ISO', '2018-13-05'),
          ];
          for (final item in rawDates) {
            final created = await c.recordDirectExpense(
              accountId: _kCbeId,
              categoryId: _kFoodCatId,
              amountCents: 1000,
              date: CalendarDate(year: 2026, month: 11, day: 10),
              description: item.$1,
            );
            await _setRawOccurrenceDate(
              fixture.db,
              entryId: created!.id,
              rawDate: item.$2,
            );
          }
          await c.loadAll();
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(controller: fixture.controller),
          ),
        );
        await _settle(tester);

        // 3 calendar-day groups: Nov 10 / Hidar 1 (5 entries), Sep 10 / Pagume 5
        // (2 entries), and Sep 1 / Nehase 26 (2 seeded opening balances).
        expect(find.byType(DaywellGroupedSection), findsNWidgets(3));

        final nov10Header = SharedDateFormatter.formatDual(
          CalendarDate(year: 2026, month: 11, day: 10),
          useAmharic: false,
        );
        final sep10Header = SharedDateFormatter.formatDual(
          CalendarDate(year: 2026, month: 9, day: 10),
          useAmharic: false,
        );
        expect(find.text(nov10Header), findsOneWidget);
        expect(find.text(sep10Header), findsOneWidget);
      },
    );

    testWidgets(
      '5. normalizes legacy ISO timestamps to Africa/Addis_Ababa (UTC+3) and falls back lexically on unparseable dates',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          final c = fixture.controller;
          final rows = <(String, String)>[
            // 20:59:59Z == 23:59:59 EAT (Nov 10)
            ('Late EAT Nov 10', '2026-11-10T20:59:59Z'),
            // 21:00:00Z == 00:00:00 EAT (Nov 11)
            ('Midnight EAT Nov 11', '2026-11-10T21:00:00Z'),
            // Explicit +03:00 offset (Nov 11)
            ('Offset +03 Nov 11', '2026-11-11T00:30:00+03:00'),
            // Explicit -05:00 offset: 2026-11-10T16:30:00-05:00 == 2026-11-10T21:30:00Z == Nov 11 EAT
            ('Offset -05 Nov 11', '2026-11-10T16:30:00-05:00'),
            // Bare legacy timestamp treated as local Nov 10
            ('Bare Nov 10', '2026-11-10T10:15:00'),
            // Unparseable dates stay grouped lexically and sort after parsed dates.
            ('Unparseable Alpha', 'legacy-note-date'),
            ('Unparseable Beta', 'legacy-note-date'),
          ];
          for (final item in rows) {
            final created = await c.recordDirectExpense(
              accountId: _kCbeId,
              categoryId: _kFoodCatId,
              amountCents: 1200,
              date: CalendarDate(year: 2026, month: 11, day: 10),
              description: item.$1,
            );
            await _setRawOccurrenceDate(
              fixture.db,
              entryId: created!.id,
              rawDate: item.$2,
            );
          }
          await c.loadAll();
        });

        // Use a taller phone-width surface so all 4 date sections fit onstage
        // simultaneously for the count and vertical-order assertions.
        const tallPhone = Size(393, 1400);
        tester.view.physicalSize = tallPhone;
        tester.view.devicePixelRatio = 1.0;
        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(controller: fixture.controller),
            surfaceSize: tallPhone,
          ),
        );
        await _settle(tester);

        // 4 sections: Nov 11, Nov 10, Sep 1 (2 seeded opening balances), and legacy-note-date.
        expect(find.byType(DaywellGroupedSection), findsNWidgets(4));

        final nov11Header = SharedDateFormatter.formatDual(
          CalendarDate(year: 2026, month: 11, day: 11),
          useAmharic: false,
        );
        final nov10Header = SharedDateFormatter.formatDual(
          CalendarDate(year: 2026, month: 11, day: 10),
          useAmharic: false,
        );
        expect(find.text(nov11Header), findsOneWidget);
        expect(find.text(nov10Header), findsOneWidget);
        expect(find.text('legacy-note-date'), findsOneWidget);

        // Order: Nov 11 above Nov 10 above unparseable lexical fallback.
        expect(
          tester.getRect(find.text(nov11Header)).top,
          lessThan(tester.getRect(find.text(nov10Header)).top),
        );
        expect(
          tester.getRect(find.text(nov10Header)).top,
          lessThan(tester.getRect(find.text('legacy-note-date')).top),
        );
      },
    );
  });

  group('Stage C5 — Pagination Integrity, Search/Filter Reset & Accessibility',
      () {
    testWidgets(
      '6. keeps a >50-entry same-day group intact and advances Load More via visibleCount + 25 without stalling',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          final c = fixture.controller;
          // 55 entries on Nov 10 (exceeds 25 and 50) + 3 older entries on Nov 9.
          for (var i = 0; i < 55; i++) {
            await c.recordDirectExpense(
              accountId: _kCbeId,
              categoryId: _kFoodCatId,
              amountCents: 100 + i,
              date: CalendarDate(year: 2026, month: 11, day: 10),
              description: 'SameDay Item $i',
            );
          }
          for (var i = 0; i < 3; i++) {
            await c.recordDirectExpense(
              accountId: _kCbeId,
              categoryId: _kFoodCatId,
              amountCents: 200 + i,
              date: CalendarDate(year: 2026, month: 11, day: 9),
              description: 'PrevDay Item $i',
            );
          }
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(controller: fixture.controller),
          ),
        );
        await _settle(tester);

        // Nov 10 is NOT split at 25: 3 Nov 9 entries + 2 opening balances remain.
        final loadMoreBtn = find.text('Load More (5 remaining)');
        await tester.scrollUntilVisible(
          loadMoreBtn,
          500,
          scrollable: _verticalScrollable(),
        );
        expect(loadMoreBtn, findsOneWidget);
        expect(find.text('PrevDay Item 0'), findsNothing);

        // Tapping Load More must advance past visibleCount (55 -> 80) and reveal Nov 9.
        await tester.ensureVisible(loadMoreBtn);
        await tester.tap(loadMoreBtn);
        await _settle(tester);

        expect(find.text('Load More (5 remaining)'), findsNothing);
        await tester.scrollUntilVisible(
          find.text('PrevDay Item 0'),
          300,
          scrollable: _verticalScrollable(),
        );
        expect(find.text('PrevDay Item 0'), findsOneWidget);
      },
    );

    testWidgets(
      '7. search and clear filter remove stale date groups cleanly',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 1500,
            date: CalendarDate(year: 2026, month: 11, day: 12),
            description: 'Unique Espresso',
          );
          await fixture.controller.recordDirectExpense(
            accountId: _kCbeId,
            categoryId: _kFoodCatId,
            amountCents: 2500,
            date: CalendarDate(year: 2026, month: 11, day: 10),
            description: 'Bakery Croissant',
          );
        });

        await tester.pumpWidget(
          _wrapHost(
            FinanceTransactionsTab(controller: fixture.controller),
          ),
        );
        await _settle(tester);

        // Nov 12, Nov 10, and Sep 1 (2 seeded opening balances).
        expect(find.byType(DaywellGroupedSection), findsNWidgets(3));

        await tester
            .tap(find.byKey(FinanceTransactionsTab.searchToggleButtonKey));
        await _settle(tester);
        await tester.enterText(
          find.byKey(FinanceTransactionsTab.searchFieldKey),
          'Espresso',
        );
        await _settle(tester);

        expect(find.byType(DaywellGroupedSection), findsOneWidget);
        expect(find.text('Unique Espresso'), findsOneWidget);
        expect(find.text('Bakery Croissant'), findsNothing);

        await tester.enterText(
          find.byKey(FinanceTransactionsTab.searchFieldKey),
          '',
        );
        await _settle(tester);

        expect(find.byType(DaywellGroupedSection), findsNWidgets(3));
        expect(find.text('Bakery Croissant'), findsOneWidget);
      },
    );

    testWidgets(
      '8. exposes accessible row semantics, >=48dp height, and renders without overflow at 320dp and 393dp with large text scale',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.recordDirectExpense(
            accountId: _kTelebirrId,
            categoryId: _kFoodCatId,
            amountCents: 6000,
            feeCents: 61,
            feeCategoryId: _kFeeCatId,
            date: CalendarDate(year: 2026, month: 11, day: 10),
            description: 'Morning macchiato with colleagues',
          );
        });

        final configs = <(Size, double, ThemeMode)>[
          (const Size(320, 740), 1.3, ThemeMode.light),
          (const Size(320, 740), 1.6, ThemeMode.dark),
          (const Size(393, 852), 1.6, ThemeMode.light),
        ];

        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final cfg in configs) {
          tester.view.physicalSize = cfg.$1;
          tester.view.devicePixelRatio = 1.0;
          await tester.pumpWidget(
            _wrapHost(
              FinanceTransactionsTab(controller: fixture.controller),
              surfaceSize: cfg.$1,
              textScale: cfg.$2,
              themeMode: cfg.$3,
            ),
          );
          await _settle(tester);
          expect(tester.takeException(), isNull);

          final rowFinder = find.byType(DaywellListRow).first;
          final rowRect = tester.getRect(rowFinder);
          expect(rowRect.height, greaterThanOrEqualTo(48));

          final semantics = tester.getSemantics(rowFinder);
          final data = semantics.getSemanticsData();
          expect(data.label, contains('60.00 ETB'));
          expect(data.label, contains('0.61 ETB'));
          expect(data.label, contains('60.61 ETB'));
          const action = CustomSemanticsAction(label: 'More actions');
          expect(
            data.customSemanticsActionIds,
            contains(CustomSemanticsAction.getIdentifier(action)),
          );
        }
      },
    );
  });
}
