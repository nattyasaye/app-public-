import 'package:drift/drift.dart' show InsertMode, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/unified_transaction_presenter.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';

import 'support/sqlite_test_helper.dart';

Future<
    ({
      AppDatabase db,
      DriftFinanceRepository repo,
      FinanceController controller,
      PartyModel sara,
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
    return (
      db: db,
      repo: repo,
      controller: controller,
      sara: sara!,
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

Future<void> _insertMultiAllocationSplit(
  AppDatabase db, {
  required String entryId,
  required String paidAssetAccountId,
  required List<MultiAllocationSplitItem> allocations,
  required String occurrenceDate,
  required String description,
  int feeCents = 0,
  String? feeCategoryId,
  int? stripCategoryForAmountCents,
}) async {
  final built = DoubleEntryEngine.buildMultiAllocationSplitExpense(
    entryId: entryId,
    expenseAccountId: SystemControlAccounts.expense,
    receivableAccountId: SystemControlAccounts.receivable,
    paidAssetAccountId: paidAssetAccountId,
    allocations: allocations,
    occurrenceDate: occurrenceDate,
    description: description,
    feeCents: feeCents,
    feeCategoryId: feeCategoryId,
  );
  if (feeCategoryId == SystemControlAccounts.feeCategoryId) {
    await db.into(db.financialCategories).insert(
          FinancialCategoriesCompanion.insert(
            id: SystemControlAccounts.feeCategoryId,
            name: 'Financial Fees',
            type: 'expense',
            colorHex: const Value('#64748B'),
            isDefault: const Value(true),
            isArchived: const Value(false),
            sortOrder: const Value(99),
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }
  await db.into(db.journalEntriesTable).insert(
        JournalEntriesTableCompanion.insert(
          id: built.entry.id,
          entryType: built.entry.entryType.dbValue,
          description: built.entry.description,
          occurrenceDate: built.entry.occurrenceDate,
          createdAt: built.entry.createdAt,
        ),
      );
  for (final p in built.postings) {
    final effectiveCategoryId = (stripCategoryForAmountCents != null &&
            p.amountCents == stripCategoryForAmountCents &&
            p.accountId == SystemControlAccounts.expense)
        ? null
        : p.categoryId;
    await db.into(db.postingsTable).insert(
          PostingsTableCompanion.insert(
            id: p.id,
            entryId: p.entryId,
            accountId: p.accountId,
            amountCents: p.amountCents,
            direction: p.direction.name,
            accountMovementDate: p.accountMovementDate,
            categoryId: Value(effectiveCategoryId),
            note: Value(p.note),
          ),
        );
  }
  for (final d in built.debts) {
    await db.into(db.debtsTable).insert(
          DebtsTableCompanion.insert(
            id: d.id,
            originEntryId: d.originEntryId,
            partyId: Value(d.partyId),
            debtType: d.debtType.name,
            principalCents: d.principalCents,
            outstandingCents: d.outstandingCents,
            dueDate: Value(d.dueDate),
            description: Value(d.description),
            sourceType: Value(d.sourceType),
            sourceRef: Value(d.sourceRef),
            notes: Value(d.notes),
            currencyCode: Value(d.currencyCode),
            status: Value(d.status.dbValue),
            createdAt: d.createdAt,
            updatedAt: Value(d.updatedAt ?? d.createdAt),
          ),
        );
  }
}

Widget _wrapTab(Widget child) {
  return MaterialApp(
    theme: DaywellTheme.forBrightness(Brightness.light),
    home: Scaffold(body: child),
  );
}

Finder _inTopSheet(String text) {
  return find.descendant(
    of: find.byType(BottomSheet).last,
    matching: find.text(text),
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 2E.2 — Manual Split Portion Inspection (Flutter)', () {
    testWidgets(
      '1-5 & 8-9. inspects personal expense and receivable portions from manual split detail and returns cleanly via button and system back without ledger mutations',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await _insertMultiAllocationSplit(
            fixture.db,
            entryId: 'je-split-500',
            paidAssetAccountId: 'acc-cbe',
            occurrenceDate: '2026-11-12',
            description: 'Dinner bill with Sara',
            allocations: [
              const MultiAllocationSplitItem(
                treatment: SplitAllocationTreatment.personalExpense,
                amountCents: 30000,
                categoryId: 'cat-food',
                description: 'My dinner plate',
              ),
              MultiAllocationSplitItem(
                treatment: SplitAllocationTreatment.receivable,
                amountCents: 20000,
                partyId: fixture.sara.id,
                description: 'Sara share',
                dueDate: '2026-11-20',
              ),
            ],
          );
          await fixture.controller.loadAll();
        });

        final initialEntryCount =
            fixture.controller.state.journalEntries.length;
        final initialPostingCount = fixture.controller.state.postings.length;

        await tester.pumpWidget(
          _wrapTab(
            FinanceTransactionsTab(
              controller: fixture.controller,
              onOpenPeopleBalances: ({partyId, debtId}) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Stage 3B.3 surfaces portions in FinanceTransactionsTab; tap a portion row,
        // return to the parent sheet via Back to Parent Transaction, then verify parent->portion flow.
        await tester.tap(find.text('My dinner plate').first);
        await tester.pumpAndSettle();
        expect(find.text('Manual Split Allocation'), findsOneWidget);
        final initBackBtn = find.text('Back to Parent Transaction');
        await tester.scrollUntilVisible(
          initBackBtn,
          150,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(initBackBtn);
        await tester.pumpAndSettle();

        expect(find.text('Manual split portions (2)'), findsOneWidget);
        expect(
          find.text('Tap any portion to inspect its allocation details.'),
          findsOneWidget,
        );
        // Manual split portions must not carry SMS-style "Current" badges
        expect(find.text('Current'), findsNothing);

        // Minimum 48dp touch target for portion tiles inside parent detail
        final portion0Size = tester.getSize(
          find.ancestor(
            of: find.text('My dinner plate').last,
            matching: find.byType(InkWell),
          ),
        );
        expect(portion0Size.height, greaterThanOrEqualTo(48));

        // 1) Tap 300 ETB personal expense portion
        await tester.tap(find.text('My dinner plate').last);
        await tester.pumpAndSettle();

        expect(_inTopSheet('Manual Split Allocation'), findsOneWidget);
        expect(_inTopSheet('Personal expense allocation'), findsWidgets);
        expect(
          _inTopSheet('Portion 1 of 2 · Allocation within manual split'),
          findsOneWidget,
        );
        expect(_inTopSheet('300.00 ETB'), findsWidgets);
        expect(
          _inTopSheet('Portion of 500.00 ETB parent transaction'),
          findsOneWidget,
        );
        expect(_inTopSheet('Food'), findsOneWidget);
        final portionScrollable = find.byType(Scrollable).last;
        await tester.scrollUntilVisible(
          _inTopSheet('Dinner bill with Sara'),
          150,
          scrollable: portionScrollable,
        );
        expect(_inTopSheet('Dinner bill with Sara'), findsOneWidget);
        await tester.scrollUntilVisible(
          _inTopSheet('CBE Main'),
          150,
          scrollable: portionScrollable,
        );
        expect(_inTopSheet('CBE Main'), findsOneWidget);
        final backBtn = _inTopSheet('Back to Parent Transaction');
        await tester.scrollUntilVisible(
          backBtn,
          150,
          scrollable: portionScrollable,
        );
        expect(backBtn, findsOneWidget);

        // Return to parent transaction detail via "Back to Parent Transaction"
        await tester.ensureVisible(backBtn);
        await tester.pumpAndSettle();
        await tester.tap(backBtn);
        await tester.pumpAndSettle();

        // Parent detail and its contextual actions remain intact
        expect(find.text('Manual split portions (2)'), findsOneWidget);
        expect(find.text('Open in People & Balances'), findsOneWidget);
        expect(find.text('Settle'), findsOneWidget);
        expect(find.text('Void Transaction'), findsOneWidget);

        // 2) Tap 200 ETB receivable portion
        final saraShareTile = find.text('Sara share').last;
        await tester.ensureVisible(saraShareTile);
        await tester.pumpAndSettle();
        await tester.tap(saraShareTile);
        await tester.pumpAndSettle();

        expect(_inTopSheet('Manual Split Allocation'), findsOneWidget);
        expect(_inTopSheet('Receivable allocation'), findsWidgets);
        expect(
          _inTopSheet('Portion 2 of 2 · Allocation within manual split'),
          findsOneWidget,
        );
        expect(_inTopSheet('200.00 ETB'), findsWidgets);
        expect(_inTopSheet('Sara Tadesse'), findsOneWidget);
        expect(_inTopSheet('Active'), findsOneWidget);
        expect(_inTopSheet('Outstanding balance'), findsOneWidget);
        expect(_inTopSheet('Due date'), findsOneWidget);

        // System Back pops ONLY the portion sheet back to parent detail
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.text('Manual Split Allocation'), findsNothing);
        expect(find.text('Manual split portions (2)'), findsOneWidget);
        expect(find.text('Void Transaction'), findsOneWidget);

        // Zero ledger mutations occurred during inspection
        expect(
            fixture.controller.state.journalEntries.length, initialEntryCount);
        expect(fixture.controller.state.postings.length, initialPostingCount);
      },
    );

    testWidgets(
      '6, 7 & 10. handles incomplete portion fields, parent fee context, non-split entries, and SMS split sibling switching safely',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        String directEntryId = '';
        await tester.runAsync(() async {
          await _insertMultiAllocationSplit(
            fixture.db,
            entryId: 'je-split-incomplete',
            paidAssetAccountId: 'acc-telebirr',
            occurrenceDate: '2026-11-12',
            description: 'Market run',
            feeCents: 100,
            feeCategoryId: 'cat-fees',
            stripCategoryForAmountCents: 5000,
            allocations: const [
              MultiAllocationSplitItem(
                treatment: SplitAllocationTreatment.personalExpense,
                amountCents: 7000,
                categoryId: 'cat-food',
                description: 'Groceries',
              ),
              MultiAllocationSplitItem(
                treatment: SplitAllocationTreatment.personalExpense,
                amountCents: 5000,
                categoryId: 'cat-food',
              ),
              MultiAllocationSplitItem(
                treatment: SplitAllocationTreatment.receivable,
                amountCents: 8000,
              ),
            ],
          );

          final direct = await fixture.controller.recordDirectExpense(
            accountId: 'acc-cbe',
            categoryId: 'cat-food',
            amountCents: 15000,
            date: CalendarDate(year: 2026, month: 11, day: 11),
            description: 'Solo lunch',
          );
          directEntryId = direct!.id;

          const rawSms =
              'You have transferred ETB 200.00 to Tomoca Coffee (0911000001) on 12/04/2026 14:00:00. '
              'The service fee is ETB 0.00. Total paid is ETB 200.00. Your transaction number is TB26100SPLIT2E2.';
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
            description: 'SMS Coffee Split',
            principalCentsOverride: 20000,
            feeCentsOverride: 0,
            splitAllocations: [
              const SmsSplitAllocationModel(
                id: 'sp-1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 12000,
                categoryId: 'cat-food',
                description: 'My Coffee',
              ),
              SmsSplitAllocationModel(
                id: 'sp-2',
                type: SmsSplitAllocationType.receivable,
                amountCents: 8000,
                partyId: fixture.sara.id,
                description: 'Sara Coffee',
              ),
            ],
          );
          await fixture.controller.loadAll();
        });

        final state = fixture.controller.state;
        final directVm = UnifiedTransactionPresenter.presentEntry(
          entryId: directEntryId,
          accounts: state.accounts,
          entries: state.journalEntries,
          postings: state.postings,
          categories: state.categories,
          parties: state.parties,
          debts: state.debts,
          smsDrafts: state.smsDrafts,
        );
        expect(
          UnifiedTransactionPresenter.buildManualSplitPortionInspection(
            directVm,
            0,
          ),
          isNull,
        );

        await tester.pumpWidget(
          _wrapTab(FinanceTransactionsTab(controller: fixture.controller)),
        );
        await tester.pumpAndSettle();

        // Open manual split with incomplete portions + parent fee via surfaced portion -> parent
        await tester.tap(find.text('Groceries').first);
        await tester.pumpAndSettle();
        final marketBackBtn = find.text('Back to Parent Transaction');
        await tester.scrollUntilVisible(
          marketBackBtn,
          150,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(marketBackBtn);
        await tester.pumpAndSettle();

        // Tap expense portion missing category & description ("Personal Expense" fallback title)
        await tester.tap(find.text('Personal Expense').last);
        await tester.pumpAndSettle();
        expect(_inTopSheet('Not specified'), findsOneWidget);
        expect(_inTopSheet('50.00 ETB'), findsWidgets);
        await tester.scrollUntilVisible(
          _inTopSheet('Parent transaction fee'),
          150,
          scrollable: find.byType(Scrollable).last,
        );
        expect(_inTopSheet('Parent transaction fee'), findsOneWidget);
        expect(
          _inTopSheet('1.00 ETB (Financial Fees) · Applied on parent'),
          findsOneWidget,
        );

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        // Tap unassigned receivable portion missing person & description ("Receivable" fallback title)
        await tester.tap(find.text('Receivable').last);
        await tester.pumpAndSettle();
        expect(_inTopSheet('Unassigned (To Identify)'), findsOneWidget);
        expect(_inTopSheet('80.00 ETB'), findsWidgets);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        final closeBtn = find.byTooltip('Close');
        await tester.scrollUntilVisible(
          closeBtn,
          -150,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(closeBtn);
        await tester.pumpAndSettle();
        await tester.tap(closeBtn);
        await tester.pumpAndSettle();

        // SMS split keeps sibling switching & "Current" badge unchanged
        final myCoffee = find.textContaining('My Coffee');
        await tester.scrollUntilVisible(
          myCoffee,
          150,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(myCoffee.first);
        await tester.pumpAndSettle();
        await tester.tap(myCoffee.first);
        await tester.pumpAndSettle();
        final splitHeader = find.text('Split portions (1 of 2)');
        await tester.scrollUntilVisible(
          splitHeader,
          150,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(splitHeader);
        await tester.pumpAndSettle();
        expect(splitHeader, findsOneWidget);
        expect(find.text('Current'), findsOneWidget);
        final saraCoffee = _inTopSheet('Sara Coffee');
        await tester.ensureVisible(saraCoffee);
        await tester.pumpAndSettle();
        await tester.tap(saraCoffee);
        await tester.pumpAndSettle();
        expect(find.text('Split portions (2 of 2)'), findsOneWidget);
        expect(find.text('Manual Split Allocation'), findsNothing);
      },
    );
  });
}
