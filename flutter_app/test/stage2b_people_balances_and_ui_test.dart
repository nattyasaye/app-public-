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
import 'package:personal_management_app/ui/screens/finance/people_balances_workspace.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_overview_insight_sheets.dart';

import 'support/sqlite_test_helper.dart';

typedef _Stage2BFixture = ({
  AppDatabase db,
  DriftFinanceRepository repo,
  FinanceController controller,
});

Future<_Stage2BFixture> _createFixture(WidgetTester tester) async {
  final db = AppDatabase(NativeDatabase.memory());
  final repo = DriftFinanceRepository(db);
  final controller = FinanceController(repository: repo);
  addTearDown(() async {
    tester.view.reset();
    controller.dispose();
    await tester.runAsync(
      () => db.close().timeout(const Duration(seconds: 10)),
    );
  });

  await tester.runAsync(() async {
    await db.ensureInitialized();
    await controller.completeSetup([
      AccountModel(
        id: 'acc-cbe',
        name: 'CBE Main',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 2000000,
        openingBalanceDate: '2026-10-01',
      ),
      AccountModel(
        id: 'acc-cash',
        name: 'Cash Wallet',
        type: AccountType.asset,
        subType: AccountSubType.cash,
        currencyCode: 'ETB',
        openingBalanceCents: 1000000,
        openingBalanceDate: '2026-10-01',
      ),
    ]);
  });

  return (db: db, repo: repo, controller: controller);
}

Widget _wrapChild(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(1100, 860),
  double textScale = 1.0,
}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  return MaterialApp(
    theme: DaywellTheme.light,
    home: MediaQuery(
      data: MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(body: child),
    ),
  );
}

Future<void> _tapAndSettleAsyncAction(
  WidgetTester tester,
  Finder finder, {
  required bool Function() isDone,
}) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  final watch = Stopwatch()..start();
  while (!isDone()) {
    if (watch.elapsed > const Duration(seconds: 10)) {
      fail('Timed out waiting for async UI action to finish.');
    }
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  await tester.pumpAndSettle();
}

String _firstExpenseCategoryId(FinanceController controller) {
  return controller.state.categories
      .firstWhere((c) => c.type == 'expense' && !c.isArchived)
      .id;
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 2B — People & Balances Multi-Loan & Expense UI Integration', () {
    testWidgets(
      '1. Consolidated person balances keep receivables & payables separate, preserve loan reasons, and show Partially Settled badge',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late final String abelId;
        late final DebtModel rec1;

        await tester.runAsync(() async {
          final abel = await f.controller.createParty(name: 'Abel Kebede');
          abelId = abel!.id;

          rec1 = (await f.controller.lendMoney(
            partyId: abelId,
            sourceAccountId: 'acc-cbe',
            amountCents: 60000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Camera rental loan',
          ))!;
          await f.controller.lendMoney(
            partyId: abelId,
            sourceAccountId: 'acc-cash',
            amountCents: 40000,
            date: CalendarDate(year: 2026, month: 10, day: 10),
            description: 'Trip hotel share',
          );
          await f.controller.recordDoubleEntrySettlement(
            debt: rec1,
            settlementAssetAccountId: 'acc-cbe',
            allocatedCents: 20000,
            settlementDate: '2026-10-12',
            description: 'First partial payback',
          );

          await f.controller.borrowMoney(
            partyId: abelId,
            destinationAccountId: 'acc-cash',
            amountCents: 30000,
            date: CalendarDate(year: 2026, month: 10, day: 15),
            description: 'Studio electricity share',
          );
          await f.controller.borrowMoney(
            partyId: abelId,
            destinationAccountId: 'acc-cbe',
            amountCents: 25000,
            date: CalendarDate(year: 2026, month: 10, day: 20),
            description: 'Grocery advance',
          );
        });

        await tester.pumpWidget(
          _wrapChild(
            tester,
            PeopleBalancesWorkspace(controller: f.controller),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(ValueKey<String>('pb_person_tile_$abelId')).first,
        );
        await tester.pumpAndSettle();

        // Separate gross totals (never netted into one balance)
        expect(find.text('Owed to Me (2)'), findsOneWidget);
        expect(find.text('I Owe (2)'), findsOneWidget);
        expect(find.text('800.00 ETB'), findsWidgets); // 400 + 400
        expect(find.text('550.00 ETB'), findsWidgets); // 300 + 250
        expect(find.text('Partially Settled'), findsOneWidget);

        // Individual loan reasons preserved
        expect(find.text('Camera rental loan'), findsOneWidget);
        expect(find.text('Trip hotel share'), findsOneWidget);
        expect(find.text('Studio electricity share'), findsOneWidget);
        expect(find.text('Grocery advance'), findsOneWidget);

        // Both directional multi-loan actions visible
        expect(
          find.byKey(const ValueKey<String>('pb_collect_repayment_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('pb_pay_back_debt_btn')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '2. Automatic oldest-first repayment previews deterministically and spans multiple receivables sequentially',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late final String saraId;
        late final String olderId;
        late final String newerId;

        await tester.runAsync(() async {
          final sara = await f.controller.createParty(name: 'Sara Tesfaye');
          saraId = sara!.id;

          final older = (await f.controller.lendMoney(
            partyId: saraId,
            sourceAccountId: 'acc-cbe',
            amountCents: 30000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Older Oct 1 loan',
          ))!;
          final newer = (await f.controller.lendMoney(
            partyId: saraId,
            sourceAccountId: 'acc-cash',
            amountCents: 50000,
            date: CalendarDate(year: 2026, month: 10, day: 15),
            description: 'Newer Oct 15 loan',
          ))!;
          olderId = older.id;
          newerId = newer.id;
        });

        await tester.pumpWidget(
          _wrapChild(
            tester,
            PeopleBalancesWorkspace(controller: f.controller),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(ValueKey<String>('pb_person_tile_$saraId')).first,
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('pb_collect_repayment_btn')),
        );
        await tester.pumpAndSettle();

        // Enter 450 ETB: should preview 300 ETB to older (Settled) + 150 ETB to newer (Partial)
        final amountField = find.byKey(
          const ValueKey<String>('pb_multi_settle_amount_field'),
        );
        await tester.ensureVisible(amountField);
        await tester.enterText(amountField, '450');
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('pb_multi_oldest_preview_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('pb_multi_preview_row_$olderId')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('pb_multi_preview_row_$newerId')),
          findsOneWidget,
        );
        expect(find.text('350.00 ETB'), findsWidgets); // Remaining total after

        await _tapAndSettleAsyncAction(
          tester,
          find.byKey(const ValueKey<String>('pb_multi_settle_submit_btn')),
          isDone: () =>
              f.controller.state.debts
                  .firstWhere((d) => d.id == olderId)
                  .outstandingCents ==
              0,
        );

        final olderAfter =
            f.controller.state.debts.firstWhere((d) => d.id == olderId);
        final newerAfter =
            f.controller.state.debts.firstWhere((d) => d.id == newerId);
        expect(olderAfter.status, DebtStatus.settled);
        expect(olderAfter.outstandingCents, 0);
        expect(newerAfter.status, DebtStatus.active);
        expect(newerAfter.outstandingCents, 35000);
      },
    );

    testWidgets(
      '3. Manual allocation blocks mismatches and over-allocation, then records exact manual payable split',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late final String dawitId;
        late final String firstPayableId;
        late final String secondPayableId;

        await tester.runAsync(() async {
          final dawit = await f.controller.createParty(name: 'Dawit Bekele');
          dawitId = dawit!.id;

          firstPayableId = (await f.controller.borrowMoney(
            partyId: dawitId,
            destinationAccountId: 'acc-cbe',
            amountCents: 40000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Payable One',
          ))!
              .id;
          secondPayableId = (await f.controller.borrowMoney(
            partyId: dawitId,
            destinationAccountId: 'acc-cash',
            amountCents: 60000,
            date: CalendarDate(year: 2026, month: 10, day: 12),
            description: 'Payable Two',
          ))!
              .id;
        });

        await tester.pumpWidget(
          _wrapChild(
            tester,
            PeopleBalancesWorkspace(controller: f.controller),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(ValueKey<String>('pb_person_tile_$dawitId')).first,
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('pb_pay_back_debt_btn')),
        );
        await tester.pumpAndSettle();

        final amountField = find.byKey(
          const ValueKey<String>('pb_multi_settle_amount_field'),
        );
        await tester.ensureVisible(amountField);
        await tester.enterText(amountField, '500');
        await tester.pumpAndSettle();

        final manualChip = find.byKey(
          const ValueKey<String>('pb_multi_strategy_manual_chip'),
        );
        await tester.ensureVisible(manualChip);
        await tester.tap(manualChip);
        await tester.pumpAndSettle();

        // Mismatch warning before allocating
        expect(
          find.byKey(
            const ValueKey<String>('pb_multi_manual_mismatch_banner'),
          ),
          findsOneWidget,
        );

        // Over-allocate Payable One beyond 400 ETB
        final firstField = find.byKey(
          ValueKey<String>('pb_manual_alloc_field_$firstPayableId'),
        );
        await tester.ensureVisible(firstField);
        await tester.enterText(firstField, '450');
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Exceeds 400.00 ETB remaining'),
          findsOneWidget,
        );

        // Valid manual split: 100 on Payable One + 400 on Payable Two = 500
        await tester.enterText(firstField, '100');
        final secondField = find.byKey(
          ValueKey<String>('pb_manual_alloc_field_$secondPayableId'),
        );
        await tester.ensureVisible(secondField);
        await tester.enterText(secondField, '400');
        await tester.pumpAndSettle();
        expect(
          find.byKey(
            const ValueKey<String>('pb_multi_manual_mismatch_banner'),
          ),
          findsNothing,
        );

        await _tapAndSettleAsyncAction(
          tester,
          find.byKey(const ValueKey<String>('pb_multi_settle_submit_btn')),
          isDone: () =>
              f.controller.state.debts
                  .firstWhere((d) => d.id == secondPayableId)
                  .outstandingCents ==
              20000,
        );

        expect(
          f.controller.state.debts
              .firstWhere((d) => d.id == firstPayableId)
              .outstandingCents,
          30000,
        );
        expect(
          f.controller.state.debts
              .firstWhere((d) => d.id == secondPayableId)
              .outstandingCents,
          20000,
        );
      },
    );

    testWidgets(
      '4. Debt history distinguishes cash repayment, receivable-funded expense offset, and equity non-cash settlement without duplicates',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late final String hannaId;
        late final String recId;

        await tester.runAsync(() async {
          final hanna = await f.controller.createParty(name: 'Hanna Girma');
          hannaId = hanna!.id;
          final expenseCatId = _firstExpenseCategoryId(f.controller);

          final rec = (await f.controller.lendMoney(
            partyId: hannaId,
            sourceAccountId: 'acc-cbe',
            amountCents: 100000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Shared studio deposit',
          ))!;
          recId = rec.id;

          await f.controller.recordDoubleEntrySettlement(
            debt: rec,
            settlementAssetAccountId: 'acc-cbe',
            allocatedCents: 30000,
            settlementDate: '2026-10-03',
            description: 'Bank transfer payback',
          );

          await f.controller.recordReceivableFundedExpense(
            partyId: hannaId,
            expenseAmountCents: 25000,
            expenseDate: '2026-10-05',
            description: 'Lunch paid from receivable',
            categoryId: expenseCatId,
            eligibleDebtIds: [recId],
          );

          await f.controller.recordNonCashSettlement(
            debt: f.controller.state.debts.firstWhere((d) => d.id == recId),
            allocatedCents: 20000,
            settlementDate: '2026-10-07',
            description: 'Agreed barter offset',
          );
        });

        await tester.pumpWidget(
          _wrapChild(
            tester,
            PeopleBalancesWorkspace(controller: f.controller),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(ValueKey<String>('pb_person_tile_$hannaId')).first,
        );
        await tester.pumpAndSettle();

        // Check Person Financial History distinguishes all 3 settlement kinds
        final historyCard = find.byKey(
          const ValueKey<String>('pb_person_financial_history_card'),
        );
        await tester.ensureVisible(historyCard);
        await tester.tap(find.text('Financial History (4)'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Cash Repayment'), findsOneWidget);
        expect(
          find.textContaining('Expense Offset (Non-Cash)'),
          findsOneWidget,
        );
        expect(find.textContaining('Non-Cash Settlement'), findsOneWidget);

        // Open Debt Detail History sheet and verify exact 3-way badges/copy
        await tester.ensureVisible(
          find.byKey(ValueKey<String>('pb_debt_more_$recId')),
        );
        await tester.tap(find.byKey(ValueKey<String>('pb_debt_more_$recId')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('History & Details'));
        await tester.pumpAndSettle();

        expect(find.text('Repayment received'), findsOneWidget);
        expect(find.text('Receivable-funded expense offset'), findsOneWidget);
        expect(find.text('Non-cash settlement'), findsOneWidget);
        expect(find.text('Cash'), findsOneWidget);
        expect(find.text('Expense Offset'), findsOneWidget);
        expect(find.text('Non-Cash'), findsOneWidget);
        expect(
          find.text('Offset against an expense · No cash received'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '5. Transactions Expense filter & overview drill-down include third-party and receivable-funded expenses with distinct labels and no double-counting',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        await tester.runAsync(() async {
          final friend = await f.controller.createParty(name: 'Mekdes Alemu');
          final expenseCatId = _firstExpenseCategoryId(f.controller);

          final rec = (await f.controller.lendMoney(
            partyId: friend!.id,
            sourceAccountId: 'acc-cbe',
            amountCents: 50000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Advance for supplies',
          ))!;

          await f.controller.recordThirdPartyPaidExpense(
            partyId: friend.id,
            amountCents: 18000,
            occurrenceDate: '2026-10-06',
            description: 'Dinner paid by Mekdes',
            categoryId: expenseCatId,
          );

          await f.controller.recordReceivableFundedExpense(
            partyId: friend.id,
            expenseAmountCents: 12000,
            expenseDate: '2026-10-08',
            description: 'Taxi offset against advance',
            categoryId: expenseCatId,
            eligibleDebtIds: [rec.id],
          );
        });

        // Verify Overview expensesOnly drill-down includes both expense entries
        // and excludes the original lending entry.
        final state = f.controller.state;
        final vms = UnifiedTransactionPresenter.presentAll(
          accounts: state.accounts,
          entries: state.journalEntries,
          postings: state.postings,
          categories: state.categories,
          parties: state.parties,
          debts: state.debts,
          allocations: state.settlementAllocations,
          commitments: state.commitments,
          commitmentSettlements: state.commitmentSettlements,
          smsDrafts: state.smsDrafts,
        );
        final expensesOnly = filterOverviewTransactions(
          viewModels: vms,
          startIso: '2026-10-01',
          endIso: '2026-10-31',
          expensesOnly: true,
        );
        expect(
          expensesOnly.map((e) => e.transactionType).toSet(),
          containsAll(<UnifiedTransactionType>[
            UnifiedTransactionType.thirdPartyPaidExpense,
            UnifiedTransactionType.receivableSettledExpense,
          ]),
        );
        expect(
          expensesOnly
              .any((e) => e.transactionType == UnifiedTransactionType.lend),
          isFalse,
        );

        // Verify FinanceTransactionsTab Expense filter and metadata text
        await tester.pumpWidget(
          _wrapChild(
            tester,
            FinanceTransactionsTab(controller: f.controller),
          ),
        );
        await tester.pumpAndSettle();

        final expenseChip = find.byKey(
          FinanceTransactionsTab.filterChipKey('expense'),
        );
        await tester.ensureVisible(expenseChip);
        await tester.tap(expenseChip);
        await tester.pumpAndSettle();

        expect(find.text('Dinner paid by Mekdes'), findsOneWidget);
        expect(find.text('Taxi offset against advance'), findsOneWidget);
        expect(find.textContaining('Paid by other'), findsOneWidget);
        expect(find.textContaining('Offset from receivable'), findsOneWidget);
        expect(find.text('Advance for supplies'), findsNothing);
      },
    );

    testWidgets(
      '6. PersonDetailContent with multi-loan actions renders cleanly at 320dp and 2.0x text scale',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late final String personId;
        await tester.runAsync(() async {
          final p = await f.controller.createParty(name: 'Yohannes Tadesse');
          personId = p!.id;
          await f.controller.lendMoney(
            partyId: personId,
            sourceAccountId: 'acc-cbe',
            amountCents: 25000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Small loan A',
          );
          await f.controller.borrowMoney(
            partyId: personId,
            destinationAccountId: 'acc-cash',
            amountCents: 15000,
            date: CalendarDate(year: 2026, month: 10, day: 2),
            description: 'Small payable B',
          );
        });

        await tester.pumpWidget(
          _wrapChild(
            tester,
            PeopleBalancesWorkspace(controller: f.controller),
            size: const Size(320, 740),
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();
        final tileFinder = find.byKey(
          ValueKey<String>('pb_person_tile_$personId'),
        );
        if (tileFinder.evaluate().isEmpty) {
          final phoneScrollable = find
              .descendant(
                of: find.byKey(const ValueKey<String>('pb_phone_layout')),
                matching: find.byType(Scrollable),
              )
              .first;
          await tester.scrollUntilVisible(
            tileFinder,
            150.0,
            scrollable: phoneScrollable,
          );
        }
        await Scrollable.ensureVisible(
          tester.element(tileFinder.first),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(tileFinder.first);
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey<String>('pb_person_detail_$personId')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
