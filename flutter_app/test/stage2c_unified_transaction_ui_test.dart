import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

Future<
    ({
      AppDatabase db,
      DriftFinanceRepository repo,
      FinanceController controller,
      PartyModel sara,
      PartyModel dawit,
    })> _createFixture(WidgetTester tester) async {
  final result = await tester.runAsync(() async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.ensureInitialized();
    final repo = DriftFinanceRepository(db);
    final controller = FinanceController(repository: repo);
    await controller.completeSetup([
      AccountModel(
        id: 'acc-cbe',
        name: 'CBE Main',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 2500000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: 'acc-telebirr',
        name: 'Telebirr Wallet',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
        openingBalanceCents: 800000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
    final sara = await controller.createParty(name: 'Sara Tadesse');
    final dawit = await controller.createParty(name: 'Dawit Bekele');
    return (
      db: db,
      repo: repo,
      controller: controller,
      sara: sara!,
      dawit: dawit!,
    );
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

Widget _wrapTab(Widget child) {
  return MaterialApp(
    theme: DaywellTheme.forBrightness(Brightness.light),
    home: Scaffold(body: child),
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 2C — Unified Transaction Rows & Detail Experience', () {
    testWidgets(
      '1. renders unified rows and detail Sections A-E across expense, income, transfer, refund, lend/borrow, and settlements',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          final c = fixture.controller;
          await c.recordDirectExpense(
            accountId: 'acc-cbe',
            categoryId: 'cat-food',
            amountCents: 100000,
            feeCents: 1500,
            feeCategoryId: 'cat-fees',
            date: CalendarDate(year: 2026, month: 11, day: 10),
            description: 'Weekly groceries',
          );
          await c.recordDirectIncome(
            accountId: 'acc-cbe',
            categoryId: 'cat-salary',
            amountCents: 2500000,
            date: CalendarDate(year: 2026, month: 11, day: 11),
            description: 'Monthly Salary',
          );
          await c.recordTransfer(
            fromAssetAccountId: 'acc-cbe',
            toAssetAccountId: 'acc-telebirr',
            amountCents: 100000,
            transferFeeCents: 500,
            feeCategoryId: 'cat-fees',
            date: '2026-11-10',
            description: 'Top up wallet',
          );
          final lendDebt = await c.lendMoney(
            partyId: fixture.sara.id,
            sourceAccountId: 'acc-cbe',
            amountCents: 50000,
            feeCents: 300,
            feeCategoryId: 'cat-fees',
            date: CalendarDate(year: 2026, month: 11, day: 12),
            dueDate: CalendarDate(year: 2026, month: 12, day: 12),
            description: 'Debt',
          );
          await c.recordDoubleEntrySettlement(
            debt: lendDebt!,
            settlementAssetAccountId: 'acc-telebirr',
            allocatedCents: 20000,
            settlementDate: '2026-11-13',
            description: 'Settlement',
          );
          final expEntry = c.state.journalEntries
              .firstWhere((e) => e.description == 'Weekly groceries');
          await c.recordExpenseRefund(
            originalEntryId: expEntry.id,
            refundAccountId: 'acc-cbe',
            refundCents: 30000,
            date: CalendarDate(year: 2026, month: 11, day: 14),
          );
        });

        String? openedPartyId;
        String? openedDebtId;
        await tester.pumpWidget(
          _wrapTab(
            FinanceTransactionsTab(
              controller: fixture.controller,
              onOpenPeopleBalances: ({partyId, debtId}) {
                openedPartyId = partyId;
                openedDebtId = debtId;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final txListScrollable = find
            .descendant(
              of: find.byType(ListView).first,
              matching: find.byType(Scrollable),
            )
            .first;
        Finder detailSheetScrollable() => find
            .descendant(
              of: find.byType(BottomSheet).last,
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .first;

        // Top unified rows show meaningful titles and signed amounts.
        await tester.scrollUntilVisible(
          find.textContaining('Repayment from Sara Tadesse'),
          150,
          scrollable: txListScrollable,
        );
        expect(
          find.textContaining('Repayment from Sara Tadesse'),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.textContaining('Lent to Sara Tadesse'),
          150,
          scrollable: txListScrollable,
        );
        expect(find.textContaining('Lent to Sara Tadesse'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.textContaining('Monthly Salary'),
          150,
          scrollable: txListScrollable,
        );
        await tester.ensureVisible(find.textContaining('Monthly Salary'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Monthly Salary'), findsOneWidget);
        expect(find.textContaining('+25,000.00 ETB'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.textContaining('CBE Main → Telebirr Wallet'),
          150,
          scrollable: txListScrollable,
        );
        expect(find.textContaining('CBE Main → Telebirr Wallet'), findsWidgets);

        final groceriesRow = find.text('Weekly groceries');
        await tester.scrollUntilVisible(
          groceriesRow,
          150,
          scrollable: txListScrollable,
        );
        await tester.ensureVisible(groceriesRow);
        await tester.pumpAndSettle();
        expect(groceriesRow, findsOneWidget);
        final groceriesListRow = find.ancestor(
          of: groceriesRow,
          matching: find.byType(DaywellListRow),
        );
        expect(
          find.descendant(
            of: groceriesListRow,
            matching: find.text('1,000.00 ETB'),
          ),
          findsOneWidget,
        );
        expect(find.text('1,000.00 + 15.00 = 1,015.00 ETB'), findsOneWidget);
        expect(find.textContaining('Partial Refund'), findsOneWidget);

        // Open expense detail sheet -> verify Sections A, B, D, E.
        await tester.tap(groceriesRow);
        await tester.pumpAndSettle();

        expect(find.text('Money Out'), findsOneWidget);
        expect(find.text('Transaction information'), findsOneWidget);
        expect(find.text('Expense Fee Breakdown'), findsOneWidget);
        expect(find.text('Fee (Financial Fees)'), findsOneWidget);
        expect(find.text('15.00 ETB'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Refund Expense'),
          150,
          scrollable: detailSheetScrollable(),
        );
        expect(find.text('Refund Expense'), findsOneWidget);
        // Accounting details collapsed by default: Entry ID is hidden until
        // expanded.
        expect(find.textContaining('Entry ID:'), findsNothing);
        await tester.scrollUntilVisible(
          find.text('Accounting details'),
          150,
          scrollable: detailSheetScrollable(),
        );
        expect(find.text('Accounting details'), findsOneWidget);
        await tester.ensureVisible(find.text('Accounting details'));
        await tester.tap(find.text('Accounting details'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Entry ID:'), findsOneWidget);

        // Close expense sheet (scroll back up since Close is in the ListView header).
        final closeBtn = find.byTooltip('Close');
        await tester.scrollUntilVisible(
          closeBtn,
          -150,
          scrollable: detailSheetScrollable(),
        );
        await tester.ensureVisible(closeBtn);
        await tester.pumpAndSettle();
        await tester.tap(closeBtn);
        await tester.pumpAndSettle();

        // Open Lent to Sara detail sheet -> verify debt metadata + People &
        // Balances callback.
        final lentRowFinder = find.textContaining('Lent to Sara Tadesse');
        await tester.scrollUntilVisible(
          lentRowFinder,
          -150,
          scrollable: txListScrollable,
        );
        final lentRow = lentRowFinder.first;
        await tester.ensureVisible(lentRow);
        await tester.pumpAndSettle();
        await tester.tap(lentRow);
        await tester.pumpAndSettle();

        expect(find.text('Debt principal'), findsOneWidget);
        expect(find.text('500.00 ETB'), findsWidgets);
        expect(find.text('Outstanding balance'), findsOneWidget);
        expect(find.text('300.00 ETB'), findsWidgets);
        expect(
          find.text('Your personal bank fee (Financial Fees)'),
          findsOneWidget,
        );

        final openPeopleBtn = find.text('Open in People & Balances');
        await tester.scrollUntilVisible(
          openPeopleBtn,
          150,
          scrollable: detailSheetScrollable(),
        );
        expect(openPeopleBtn, findsOneWidget);
        await tester.ensureVisible(openPeopleBtn);
        await tester.pumpAndSettle();
        await tester.tap(openPeopleBtn);
        await tester.pumpAndSettle();
        expect(openedPartyId, fixture.sara.id);
        expect(openedDebtId, isNotNull);
      },
    );

    testWidgets(
      '2. SMS split 200 ETB + 1 ETB fee -> 80 ETB unassigned friend + 120 ETB personal shows exact amounts, collapsed raw SMS, and clickable sibling navigation',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          const rawSms =
              'You have transferred ETB 200.00 to Tomoca Coffee (0911000001) on 12/04/2026 14:00:00. '
              'The service fee is ETB 1.00. Total paid is ETB 201.00. Your transaction number is TB26100SPLIT.';
          final imported = await fixture.controller.importSmsMessages(
            rawMessages: [rawSms],
            providerHint: SmsProvider.telebirr,
            receivedAtUtc: DateTime.utc(2026, 4, 12, 14, 0),
          );
          final draft = imported!.importedDrafts.first;
          await fixture.controller.approveSmsDraft(
            draftId: draft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: 'acc-telebirr',
            occurrenceDate: CalendarDate(year: 2026, month: 4, day: 12),
            description: 'Tomoca split',
            principalCentsOverride: 20000,
            feeCentsOverride: 100,
            splitAllocations: const [
              SmsSplitAllocationModel(
                id: 'sp-personal',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 12100,
                categoryId: 'cat-food',
                description: 'My coffee & snack',
                feeAssigned: true,
              ),
              SmsSplitAllocationModel(
                id: 'sp-friend',
                type: SmsSplitAllocationType.receivable,
                amountCents: 8000,
                description: 'Friend coffee (TBD)',
              ),
            ],
          );
        });

        await tester.pumpWidget(
          _wrapTab(
            FinanceTransactionsTab(controller: fixture.controller),
          ),
        );
        await tester.pumpAndSettle();

        // List rows clearly present both portions without inflating friend receivable to 81.00 ETB.
        expect(find.textContaining('Friend coffee (TBD)'), findsOneWidget);
        expect(find.textContaining('-80.00 ETB'), findsOneWidget);
        expect(find.textContaining('My coffee & snack'), findsOneWidget);
        expect(find.text('120.00 ETB'), findsOneWidget);
        expect(find.text('120.00 + 1.00 = 121.00 ETB'), findsOneWidget);
        expect(find.textContaining('81.00 ETB'), findsNothing);

        // Open receivable portion detail sheet.
        await tester.tap(find.textContaining('Friend coffee (TBD)').first);
        await tester.pumpAndSettle();

        final detailSheet = find.byType(BottomSheet).last;
        final sheetScrollable = find
            .descendant(
              of: detailSheet,
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .first;

        expect(
          find.descendant(
            of: detailSheet,
            matching: find.text('SMS Split Receivable'),
          ),
          findsOneWidget,
        );
        expect(find.text('Unassigned'), findsWidgets);
        expect(find.text('Original payment & split context'), findsOneWidget);
        expect(find.text('Telebirr'), findsWidgets);
        expect(find.textContaining('201.00 ETB'), findsWidgets);

        // Raw SMS message is collapsed by default.
        await tester.scrollUntilVisible(
          find.text('Original SMS message'),
          150,
          scrollable: sheetScrollable,
        );
        expect(find.text('Original SMS message'), findsOneWidget);
        expect(
          find.textContaining('Your transaction number is TB26100SPLIT.'),
          findsNothing,
        );
        final rawSmsToggle = find.text('Original SMS message');
        await Scrollable.ensureVisible(
          tester.element(rawSmsToggle),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(rawSmsToggle);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Your transaction number is TB26100SPLIT.'),
          findsOneWidget,
        );

        await tester.scrollUntilVisible(
          find.text('Assign Person'),
          150,
          scrollable: sheetScrollable,
        );
        expect(find.text('Assign Person'), findsOneWidget);

        // Tap sibling personal portion inside the same sheet -> updates live!
        final siblingTile = find.descendant(
          of: detailSheet,
          matching: find.text('My coffee & snack'),
        );
        await tester.scrollUntilVisible(
          siblingTile,
          -150,
          scrollable: sheetScrollable,
        );
        await Scrollable.ensureVisible(
          tester.element(siblingTile),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(siblingTile);
        await tester.pumpAndSettle();

        final updatedHeaderBadge = find.descendant(
          of: find.byType(BottomSheet).last,
          matching: find.text('SMS Split Expense'),
        );
        await tester.scrollUntilVisible(
          updatedHeaderBadge,
          -150,
          scrollable: sheetScrollable,
        );
        expect(updatedHeaderBadge, findsOneWidget);
        expect(find.text('-121.00 ETB'), findsWidgets);
        expect(find.text('Expense Fee Breakdown'), findsOneWidget);
        expect(find.text('Fee (Financial Fees)'), findsOneWidget);
        expect(find.text('1.00 ETB'), findsOneWidget);
      },
    );

    testWidgets(
      '3. handles unavailable sibling links, missing SMS text, voided/superseded lineage, legacy read-only, and >=48dp touch targets',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          final c = fixture.controller;
          // Create manual split expense
          await c.recordSplitExpense(
            paidAccountId: 'acc-cbe',
            myCategoryId: 'cat-food',
            myShareCents: 6000,
            theirShareCents: 4000,
            partyId: fixture.sara.id,
            date: CalendarDate(year: 2026, month: 11, day: 10),
            description: 'Team lunch split',
          );

          // Create an SMS split where sibling p2 becomes unavailable and rawSmsText is empty
          const brokenRawSms =
              'You have transferred ETB 200.00 to Cafe (0911000002) on 12/04/2026 15:00:00. '
              'The service fee is ETB 0.00. Total paid is ETB 200.00. Your transaction number is TB26100BROKEN.';
          final brokenImported = await c.importSmsMessages(
            rawMessages: [brokenRawSms],
            providerHint: SmsProvider.telebirr,
            receivedAtUtc: DateTime.utc(2026, 4, 12, 15, 0),
          );
          final brokenDraft = brokenImported!.importedDrafts.first;
          final brokenEntry = await c.approveSmsDraft(
            draftId: brokenDraft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: 'acc-telebirr',
            occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
            description: 'Broken SMS portion',
            principalCentsOverride: 20000,
            feeCentsOverride: 0,
            splitAllocations: const [
              SmsSplitAllocationModel(
                id: 'br-1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 10000,
                categoryId: 'cat-food',
                description: 'Broken SMS portion',
              ),
              SmsSplitAllocationModel(
                id: 'br-2',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 10000,
                categoryId: 'cat-food',
                description: 'Missing sibling portion',
              ),
            ],
          );
          final siblingP2Id = '${brokenEntry!.id.replaceAll('-p1', '')}-p2';
          await (fixture.db.delete(fixture.db.postingsTable)
                ..where((t) => t.entryId.equals(siblingP2Id)))
              .go();
          await (fixture.db.delete(fixture.db.journalEntriesTable)
                ..where((t) => t.id.equals(siblingP2Id)))
              .go();
          await (fixture.db.update(fixture.db.smsDraftsTable)
                ..where((t) => t.id.equals(brokenDraft.id)))
              .write(const SmsDraftsTableCompanion(rawSmsText: Value('')));

          // Correction lineage
          final orig = await c.recordDirectExpense(
            accountId: 'acc-cbe',
            categoryId: 'cat-food',
            amountCents: 5000,
            date: CalendarDate(year: 2026, month: 11, day: 9),
            description: 'Original tea',
          );
          final builtRepl = DoubleEntryEngine.buildDirectExpense(
            entryId: 'je-repl-tea',
            paidAccountId: 'acc-cbe',
            categoryId: 'cat-transport',
            amountCents: 5500,
            date: '2026-11-09',
            description: 'Corrected taxi',
          );
          await c.correctJournalEntry(
            originalEntryId: orig!.id,
            replacementEntry: builtRepl['entry'] as JournalEntryModel,
            replacementPostings: builtRepl['postings'] as List<PostingModel>,
            correctionReason: 'Wrong category',
          );

          // Legacy USD entry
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
                  id: 'je-usd-1',
                  entryType: 'standard',
                  description: 'USD Hotel Stay',
                  occurrenceDate: '2026-10-15',
                  createdAt: legacyDate,
                ),
              );
          await fixture.db.into(fixture.db.postingsTable).insert(
                PostingsTableCompanion.insert(
                  id: 'p-usd-dr',
                  entryId: 'je-usd-1',
                  accountId: SystemControlAccounts.expense,
                  amountCents: 15000,
                  direction: 'debit',
                  accountMovementDate: '2026-10-15',
                  categoryId: const Value('cat-food'),
                ),
              );
          await fixture.db.into(fixture.db.postingsTable).insert(
                PostingsTableCompanion.insert(
                  id: 'p-usd-cr',
                  entryId: 'je-usd-1',
                  accountId: 'acc-usd-legacy',
                  amountCents: 15000,
                  direction: 'credit',
                  accountMovementDate: '2026-10-15',
                ),
              );

          await c.loadAll();
        });

        await tester.pumpWidget(
          _wrapTab(
            FinanceTransactionsTab(controller: fixture.controller),
          ),
        );
        await tester.pumpAndSettle();

        // Check >=48dp minimum touch target on transaction row InkWell/ConstrainedBox
        final rowBox = tester.getSize(
          find.ancestor(
            of: find.textContaining('Broken SMS portion').first,
            matching: find.byType(InkWell),
          ),
        );
        expect(rowBox.height, greaterThanOrEqualTo(48));

        // Open broken SMS detail -> unavailable sibling & missing SMS text handled gracefully
        await tester.tap(find.textContaining('Broken SMS portion').first);
        await tester.pumpAndSettle();
        expect(
          find.text('Original SMS text is unavailable for this entry.'),
          findsOneWidget,
        );
        expect(find.text('Unavailable'), findsOneWidget);
        expect(
          find.text(
              'Some sibling entries in this split could not be resolved.'),
          findsOneWidget,
        );

        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        final txListScrollable = find
            .descendant(
              of: find.byType(ListView).first,
              matching: find.byType(Scrollable),
            )
            .first;

        // Open edited entry -> Edited badge & correction lineage in expanded
        // Accounting details
        final correctedTaxiFinder = find.textContaining('Corrected taxi');
        await tester.scrollUntilVisible(
          correctedTaxiFinder,
          150,
          scrollable: txListScrollable,
        );
        final correctedTaxiRow = correctedTaxiFinder.first;
        await tester.ensureVisible(correctedTaxiRow);
        await tester.pumpAndSettle();
        await tester.tap(correctedTaxiRow);
        await tester.pumpAndSettle();
        expect(find.text('Edited'), findsWidgets);
        final sheetScrollable = find
            .descendant(
              of: find.byType(BottomSheet).last,
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .first;
        await tester.scrollUntilVisible(
          find.text('Accounting details'),
          150,
          scrollable: sheetScrollable,
        );
        await tester.ensureVisible(find.text('Accounting details'));
        await tester.tap(find.text('Accounting details'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Lineage:'), findsOneWidget);

        await tester.ensureVisible(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        // Expand Legacy card -> tap USD Hotel Stay -> read-only banner & no
        // Edit/Void/Refund buttons
        final legacyHeader = find.textContaining('Legacy Non-ETB Entries (1)');
        await tester.scrollUntilVisible(
          legacyHeader,
          200,
          scrollable: txListScrollable,
        );
        await tester.ensureVisible(legacyHeader);
        await tester.pumpAndSettle();
        await tester.tap(legacyHeader);
        await tester.pumpAndSettle();
        final usdHotelFinder = find.textContaining('USD Hotel Stay');
        await tester.scrollUntilVisible(
          usdHotelFinder,
          150,
          scrollable: txListScrollable,
        );
        final usdHotelRow = usdHotelFinder.first;
        await tester.ensureVisible(usdHotelRow);
        await tester.pumpAndSettle();
        await tester.tap(usdHotelRow);
        await tester.pumpAndSettle();

        expect(find.textContaining('Legacy (USD) · Read-Only'), findsWidgets);
        expect(find.text('Edit Transaction'), findsNothing);
        expect(find.text('Void Transaction'), findsNothing);
        expect(find.text('Refund Expense'), findsNothing);
      },
    );
  });
}
