import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/domain/finance/unified_transaction_presenter.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/screens/finance/people_balances_sheets.dart';
import 'package:personal_management_app/ui/screens/finance/people_balances_workspace.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_overview_calendar_sheet.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_transaction_detail_sheet.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

typedef _Stage2B1Fixture = ({
  AppDatabase db,
  DriftFinanceRepository repo,
  FinanceController controller,
});

class _FailingVoidController extends FinanceController {
  final bool shouldThrow;
  int voidAttempts = 0;

  _FailingVoidController({
    required super.repository,
    this.shouldThrow = false,
  });

  @override
  Future<bool> voidDebtSettlement({
    required String settlementEntryId,
    required String voidReason,
  }) async {
    voidAttempts += 1;
    if (shouldThrow) {
      throw StateError('Simulated void failure');
    }
    return false;
  }
}

Future<_Stage2B1Fixture> _createFixture(
  WidgetTester tester, {
  FinanceController Function(DriftFinanceRepository repo)? controllerFactory,
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  final repo = DriftFinanceRepository(db);
  final controller = controllerFactory != null
      ? controllerFactory(repo)
      : FinanceController(repository: repo);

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
}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  return MaterialApp(
    theme: DaywellTheme.light,
    home: Scaffold(body: child),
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

List<UnifiedTransactionViewModel> _presentAll(FinanceController controller) {
  final state = controller.state;
  return UnifiedTransactionPresenter.presentAll(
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
}

Future<void> _openPersonAndMultiSettleSheet(
  WidgetTester tester, {
  required FinanceController controller,
  required String partyId,
  required bool isReceivable,
}) async {
  await tester.pumpWidget(
    _wrapChild(tester, PeopleBalancesWorkspace(controller: controller)),
  );
  await tester.pumpAndSettle();

  await tester.tap(
    find.byKey(ValueKey<String>('pb_person_tile_$partyId')).first,
  );
  await tester.pumpAndSettle();

  await tester.tap(
    find.byKey(
      ValueKey<String>(
        isReceivable ? 'pb_collect_repayment_btn' : 'pb_pay_back_debt_btn',
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 2B.1 — Third-party-paid expense presentation', () {
    testWidgets(
      'preserves outflow accounting direction while rendering neutral non-cash UI across detail sheet, calendar, and transactions',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late final String ordinaryId;
        late final String thirdPartyId;
        late final String offsetId;

        await tester.runAsync(() async {
          final friend = await f.controller.createParty(name: 'Mekdes Alemu');
          final expenseCatId = _firstExpenseCategoryId(f.controller);

          final ordinary = await f.controller.recordDirectExpense(
            accountId: 'acc-cash',
            categoryId: expenseCatId,
            amountCents: 9000,
            date: CalendarDate(year: 2026, month: 10, day: 5),
            description: 'Coffee cash expense',
          );
          ordinaryId = ordinary!.id;

          final rec = (await f.controller.lendMoney(
            partyId: friend!.id,
            sourceAccountId: 'acc-cbe',
            amountCents: 50000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Advance for supplies',
          ))!;

          final thirdBuilt = await f.controller.recordThirdPartyPaidExpense(
            partyId: friend.id,
            amountCents: 18000,
            occurrenceDate: '2026-10-06',
            description: 'Dinner paid by Mekdes',
            categoryId: expenseCatId,
          );
          thirdPartyId = thirdBuilt!.entry.id;

          final offsetBuilt = await f.controller.recordReceivableFundedExpense(
            partyId: friend.id,
            expenseAmountCents: 12000,
            expenseDate: '2026-10-08',
            description: 'Taxi offset against advance',
            categoryId: expenseCatId,
            eligibleDebtIds: [rec.id],
          );
          offsetId = offsetBuilt!.entry.id;
        });

        final vms = _presentAll(f.controller);
        final ordinaryVm = vms.firstWhere((v) => v.entryId == ordinaryId);
        final thirdVm = vms.firstWhere((v) => v.entryId == thirdPartyId);
        final offsetVm = vms.firstWhere((v) => v.entryId == offsetId);

        // Domain/presenter compatibility preserved
        expect(thirdVm.direction, UnifiedFinancialDirection.outflow);
        expect(thirdVm.affectsLiquidCash, isFalse);
        expect(thirdVm.displayDirection, UnifiedFinancialDirection.nonCash);
        expect(ordinaryVm.affectsLiquidCash, isTrue);
        expect(ordinaryVm.displayDirection, UnifiedFinancialDirection.outflow);
        expect(offsetVm.affectsLiquidCash, isFalse);
        expect(offsetVm.displayDirection, UnifiedFinancialDirection.nonCash);

        // Static formatting & semantic color helpers
        const semantic = DaywellSemanticColors.light();
        expect(
          FinanceTransactionDetailSheet.formatVmSignedAmount(ordinaryVm),
          '-90.00 ETB',
        );
        expect(
          FinanceTransactionDetailSheet.amountColor(semantic, ordinaryVm),
          semantic.expense,
        );
        expect(
          FinanceTransactionDetailSheet.formatVmSignedAmount(thirdVm),
          '180.00 ETB',
        );
        expect(
          FinanceTransactionDetailSheet.amountColor(semantic, thirdVm),
          semantic.labelPrimary,
        );
        expect(
          FinanceTransactionDetailSheet.formatVmSignedAmount(offsetVm),
          '120.00 ETB',
        );
        expect(
          FinanceTransactionDetailSheet.amountColor(semantic, offsetVm),
          semantic.labelPrimary,
        );

        // Calendar markers & grouped daily totals
        final markers = FinanceOverviewCalendarSheet.activityDatesForMonth(
          monthAnchor: CalendarDate(year: 2026, month: 10, day: 1),
          viewModels: vms,
        );
        final thirdMarker = markers['2026-10-06']!;
        expect(thirdMarker.count, 1);
        expect(thirdMarker.hasOutflow, isFalse);
        expect(thirdMarker.hasInflow, isFalse);
        expect(thirdMarker.hasTransfer, isFalse);

        final thirdDay = FinanceOverviewCalendarSheet.groupEntriesForDate(
          dateIso: '2026-10-06',
          viewModels: vms,
          accounts: f.controller.state.accounts,
        );
        expect(thirdDay.outflowCents, 0);
        final thirdRow = thirdDay.accountGroups.single.items.single;
        expect(thirdRow.tone, FinanceCalendarRowTone.neutral);
        expect(thirdRow.amountText, '180.00 ETB');

        final ordinaryDay = FinanceOverviewCalendarSheet.groupEntriesForDate(
          dateIso: '2026-10-05',
          viewModels: vms,
          accounts: f.controller.state.accounts,
        );
        expect(ordinaryDay.outflowCents, 9000);
        final ordinaryRow = ordinaryDay.accountGroups.single.items.single;
        expect(ordinaryRow.tone, FinanceCalendarRowTone.outflow);
        expect(ordinaryRow.amountText, '-90.00 ETB');

        // Expense filter retains all three with distinct labels
        await tester.pumpWidget(
          _wrapChild(tester, FinanceTransactionsTab(controller: f.controller)),
        );
        await tester.pumpAndSettle();

        final expenseChip = find.byKey(
          FinanceTransactionsTab.filterChipKey('expense'),
        );
        await tester.ensureVisible(expenseChip);
        await tester.tap(expenseChip);
        await tester.pumpAndSettle();

        expect(find.text('Coffee cash expense'), findsOneWidget);
        expect(find.text('Dinner paid by Mekdes'), findsOneWidget);
        expect(find.text('Taxi offset against advance'), findsOneWidget);
        expect(find.textContaining('Paid by other'), findsOneWidget);
        expect(find.textContaining('Offset from receivable'), findsOneWidget);

        // Detail sheet direction labels distinguish all three types
        await tester.tap(find.text('Dinner paid by Mekdes'));
        await tester.pumpAndSettle();
        expect(find.text('Non-Cash · Paid by Other'), findsOneWidget);
        expect(find.text('180.00 ETB'), findsWidgets);
        expect(find.text('-180.00 ETB'), findsNothing);
        Navigator.of(tester.element(find.text('Non-Cash · Paid by Other')))
            .pop();
        await tester.pumpAndSettle();

        await tester.tap(find.text('Taxi offset against advance'));
        await tester.pumpAndSettle();
        expect(find.text('Non-Cash · Receivable Offset'), findsOneWidget);
        Navigator.of(tester.element(find.text('Non-Cash · Receivable Offset')))
            .pop();
        await tester.pumpAndSettle();

        await tester.tap(find.text('Coffee cash expense'));
        await tester.pumpAndSettle();
        expect(find.text('Money Out'), findsOneWidget);
        expect(find.text('-90.00 ETB'), findsWidgets);
      },
    );
  });

  group('Stage 2B.1 — Void settlement dialog safety', () {
    testWidgets(
      'single-loan void keeps concise dialog while multi-loan void requires explicit acknowledgment and reverses all affected loans',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late final String saraId;
        late final String singleDebtId;
        late final String multiLoan1Id;
        late final String multiLoan2Id;
        late final String singleAllocId;
        late final String multiAlloc1Id;

        await tester.runAsync(() async {
          final sara = await f.controller.createParty(name: 'Sara Tesfaye');
          saraId = sara!.id;

          final singleDebt = (await f.controller.lendMoney(
            partyId: saraId,
            sourceAccountId: 'acc-cbe',
            amountCents: 20000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Single coffee loan',
          ))!;
          singleDebtId = singleDebt.id;
          await f.controller.recordDoubleEntrySettlement(
            debt: singleDebt,
            settlementAssetAccountId: 'acc-cbe',
            allocatedCents: 10000,
            settlementDate: '2026-10-02',
            description: 'Single repayment',
          );
          singleAllocId = f.controller.state.settlementAllocations
              .firstWhere((a) => a.debtId == singleDebtId)
              .id;

          final loan1 = (await f.controller.lendMoney(
            partyId: saraId,
            sourceAccountId: 'acc-cbe',
            amountCents: 30000,
            date: CalendarDate(year: 2026, month: 10, day: 3),
            description: 'Laptop repair loan',
          ))!;
          final loan2 = (await f.controller.lendMoney(
            partyId: saraId,
            sourceAccountId: 'acc-cash',
            amountCents: 40000,
            date: CalendarDate(year: 2026, month: 10, day: 4),
            description: 'Rent bridge loan',
          ))!;
          multiLoan1Id = loan1.id;
          multiLoan2Id = loan2.id;

          await f.controller.recordMultiDebtSettlement(
            partyId: saraId,
            debtType: DebtType.receivable,
            settlementAssetAccountId: 'acc-cbe',
            repaymentPrincipalCents: 45000,
            strategy: DebtAllocationStrategy.manual,
            manualAllocations: [
              ManualDebtAllocationInput(
                  debtId: loan1.id, allocatedCents: 20000),
              ManualDebtAllocationInput(
                  debtId: loan2.id, allocatedCents: 25000),
            ],
            settlementDate: '2026-10-06',
            description: 'Combined repayment',
          );
          multiAlloc1Id = f.controller.state.settlementAllocations
              .firstWhere((a) => a.debtId == multiLoan1Id)
              .id;
        });

        await tester.pumpWidget(
          _wrapChild(tester, PeopleBalancesWorkspace(controller: f.controller)),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(ValueKey<String>('pb_person_tile_$saraId')).first,
        );
        await tester.pumpAndSettle();

        // Single-loan void dialog stays concise
        await tester.ensureVisible(
          find.byKey(ValueKey<String>('pb_debt_more_$singleDebtId')),
        );
        await tester.tap(
          find.byKey(ValueKey<String>('pb_debt_more_$singleDebtId')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('History & Details'));
        await tester.pumpAndSettle();
        final singleVoidBtn = find.byKey(
          ValueKey<String>('pb_void_settlement_btn_$singleAllocId'),
        );
        await tester.ensureVisible(singleVoidBtn);
        await tester.tap(singleVoidBtn);
        await tester.pumpAndSettle();

        expect(find.text('Void Settlement?'), findsOneWidget);
        expect(
          find.byKey(
              const ValueKey<String>('pb_void_multi_loan_warning_banner')),
          findsNothing,
        );
        expect(
          find.byKey(
            const ValueKey<String>('pb_void_multi_loan_confirm_checkbox'),
          ),
          findsNothing,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        Navigator.of(tester.element(find.text('Single coffee loan').last))
            .pop();
        await tester.pumpAndSettle();

        // Multi-loan void dialog warns and gates confirm button on checkbox
        await tester.ensureVisible(
          find.byKey(ValueKey<String>('pb_debt_more_$multiLoan1Id')),
        );
        await tester.tap(
          find.byKey(ValueKey<String>('pb_debt_more_$multiLoan1Id')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('History & Details'));
        await tester.pumpAndSettle();
        final multiVoidBtn = find.byKey(
          ValueKey<String>('pb_void_settlement_btn_$multiAlloc1Id'),
        );
        await tester.ensureVisible(multiVoidBtn);
        await tester.tap(multiVoidBtn);
        await tester.pumpAndSettle();

        expect(find.text('Void Entire Settlement?'), findsOneWidget);
        expect(
          find.byKey(
              const ValueKey<String>('pb_void_multi_loan_warning_banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('pb_void_multi_loan_list')),
          findsOneWidget,
        );
        expect(find.text('Laptop repair loan'), findsWidgets);
        expect(find.text('Rent bridge loan'), findsWidgets);
        expect(find.text('200.00 ETB'), findsWidgets);
        expect(find.text('250.00 ETB'), findsWidgets);
        expect(find.text('450.00 ETB'), findsWidgets);

        final confirmBtnFinder = find.byKey(
          const ValueKey<String>('pb_void_settlement_confirm_btn'),
        );
        expect(
          tester.widget<DaywellButton>(confirmBtnFinder).onPressed,
          isNull,
        );

        await tester.tap(
          find.byKey(
            const ValueKey<String>('pb_void_multi_loan_confirm_checkbox'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<DaywellButton>(confirmBtnFinder).onPressed,
          isNotNull,
        );

        await _tapAndSettleAsyncAction(
          tester,
          confirmBtnFinder,
          isDone: () =>
              f.controller.state.debts
                  .firstWhere((d) => d.id == multiLoan1Id)
                  .outstandingCents ==
              30000,
        );

        expect(
          f.controller.state.debts
              .firstWhere((d) => d.id == multiLoan1Id)
              .outstandingCents,
          30000,
        );
        expect(
          f.controller.state.debts
              .firstWhere((d) => d.id == multiLoan2Id)
              .outstandingCents,
          40000,
        );
      },
    );

    testWidgets(
      'keeps void dialog open with inline error when void fails (false or thrown exception)',
      (WidgetTester tester) async {
        final f = await _createFixture(
          tester,
          controllerFactory: (repo) => _FailingVoidController(
            repository: repo,
            shouldThrow: true,
          ),
        );
        final ctrl = f.controller as _FailingVoidController;
        late final DebtTimelineSettlementRecord record;

        await tester.runAsync(() async {
          final p = await f.controller.createParty(name: 'Nardos');
          final d = (await f.controller.lendMoney(
            partyId: p!.id,
            sourceAccountId: 'acc-cbe',
            amountCents: 15000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Book loan',
          ))!;
          await f.controller.recordDoubleEntrySettlement(
            debt: d,
            settlementAssetAccountId: 'acc-cbe',
            allocatedCents: 5000,
            settlementDate: '2026-10-02',
            description: 'Partial',
          );
          final alloc = f.controller.state.settlementAllocations.single;
          record = DebtTimelineSettlementRecord(
            allocation: alloc,
            isVoided: false,
            isNonCash: false,
          );
        });

        await tester.pumpWidget(
          _wrapChild(
            tester,
            Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => PeopleBalancesSheets.showVoidSettlementDialog(
                  ctx,
                  controller: ctrl,
                  record: record,
                ),
                child: const Text('Open Void'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open Void'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('pb_void_settlement_confirm_btn')),
        );
        await tester.pumpAndSettle();

        expect(ctrl.voidAttempts, 1);
        expect(find.text('Void Settlement?'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('pb_void_settlement_error_banner')),
          findsOneWidget,
        );
        expect(find.textContaining('Simulated void failure'), findsOneWidget);
      },
    );
  });

  group(
      'Stage 2B.1 — Manual Fill, strategy switching, live state, account fallback & fees',
      () {
    testWidgets(
      'Fill caps to remaining target/loan, disables when target exhausted, flags invalid manual input, and preserves manual edits across strategy switches',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late final String dawitId;
        late final String loanAId;
        late final String loanBId;

        await tester.runAsync(() async {
          final dawit = await f.controller.createParty(name: 'Dawit Bekele');
          dawitId = dawit!.id;

          loanAId = (await f.controller.borrowMoney(
            partyId: dawitId,
            destinationAccountId: 'acc-cbe',
            amountCents: 40000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Loan A',
          ))!
              .id;
          loanBId = (await f.controller.borrowMoney(
            partyId: dawitId,
            destinationAccountId: 'acc-cash',
            amountCents: 60000,
            date: CalendarDate(year: 2026, month: 10, day: 10),
            description: 'Loan B',
          ))!
              .id;
        });

        await _openPersonAndMultiSettleSheet(
          tester,
          controller: f.controller,
          partyId: dawitId,
          isReceivable: false,
        );

        final amountField = find.byKey(
          const ValueKey<String>('pb_multi_settle_amount_field'),
        );
        await tester.ensureVisible(amountField);
        await tester.enterText(amountField, '250');
        await tester.pumpAndSettle();

        final manualChip = find.byKey(
          const ValueKey<String>('pb_multi_strategy_manual_chip'),
        );
        await tester.ensureVisible(manualChip);
        await tester.tap(manualChip);
        await tester.pumpAndSettle();

        // Target (250) < Loan A outstanding (400): Fill caps to 250.00
        final fillA =
            find.byKey(ValueKey<String>('pb_manual_fill_btn_$loanAId'));
        final fillB =
            find.byKey(ValueKey<String>('pb_manual_fill_btn_$loanBId'));
        await tester.ensureVisible(fillA);
        await tester.tap(fillA);
        await tester.pumpAndSettle();

        final fieldA = find.byKey(
          ValueKey<String>('pb_manual_alloc_field_$loanAId'),
        );
        expect(
          tester
              .widget<TextField>(
                find.descendant(of: fieldA, matching: find.byType(TextField)),
              )
              .controller!
              .text,
          '250.00',
        );
        // Remaining target is now 0 -> both Fill buttons disabled
        expect(tester.widget<DaywellButton>(fillA).onPressed, isNull);
        expect(tester.widget<DaywellButton>(fillB).onPressed, isNull);

        // Invalid manual input blocks submit
        await tester.enterText(fieldA, 'abc');
        await tester.pumpAndSettle();
        expect(find.text('Enter a valid amount.'), findsOneWidget);
        expect(
          tester
              .widget<DaywellButton>(
                find.byKey(
                    const ValueKey<String>('pb_multi_settle_submit_btn')),
              )
              .onPressed,
          isNull,
        );

        // Set manual split 100 on A, switch to Oldest first and back: manual text preserved
        await tester.enterText(fieldA, '100');
        await tester.pumpAndSettle();
        final oldestChip = find.byKey(
          const ValueKey<String>('pb_multi_strategy_oldest_chip'),
        );
        await tester.ensureVisible(oldestChip);
        await tester.tap(oldestChip);
        await tester.pumpAndSettle();
        await tester.ensureVisible(manualChip);
        await tester.tap(manualChip);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(
                find.descendant(of: fieldA, matching: find.byType(TextField)),
              )
              .controller!
              .text,
          '100',
        );

        // Switch back to Oldest first and submit: must allocate oldest-first (250 to Loan A), not manual 100
        await tester.ensureVisible(oldestChip);
        await tester.tap(oldestChip);
        await tester.pumpAndSettle();

        await _tapAndSettleAsyncAction(
          tester,
          find.byKey(const ValueKey<String>('pb_multi_settle_submit_btn')),
          isDone: () =>
              f.controller.state.debts
                  .firstWhere((d) => d.id == loanAId)
                  .outstandingCents ==
              15000,
        );
        expect(
          f.controller.state.debts
              .firstWhere((d) => d.id == loanAId)
              .outstandingCents,
          15000,
        );
        expect(
          f.controller.state.debts
              .firstWhere((d) => d.id == loanBId)
              .outstandingCents,
          60000,
        );
      },
    );

    testWidgets(
      'live controller updates refresh eligible loans, flag removed edited loans, and force explicit account re-selection when selected account is archived',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late final String abelId;
        late final DebtModel loan1;

        await tester.runAsync(() async {
          final abel = await f.controller.createParty(name: 'Abel Kebede');
          abelId = abel!.id;

          loan1 = (await f.controller.lendMoney(
            partyId: abelId,
            sourceAccountId: 'acc-cbe',
            amountCents: 30000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Live Loan 1',
          ))!;
          await f.controller.lendMoney(
            partyId: abelId,
            sourceAccountId: 'acc-cash',
            amountCents: 20000,
            date: CalendarDate(year: 2026, month: 10, day: 5),
            description: 'Live Loan 2',
          );
        });

        await _openPersonAndMultiSettleSheet(
          tester,
          controller: f.controller,
          partyId: abelId,
          isReceivable: true,
        );

        // Switch to Manual and enter an allocation on Loan 1
        final manualChip = find.byKey(
          const ValueKey<String>('pb_multi_strategy_manual_chip'),
        );
        await tester.ensureVisible(manualChip);
        await tester.tap(manualChip);
        await tester.pumpAndSettle();

        final field1 = find.byKey(
          ValueKey<String>('pb_manual_alloc_field_${loan1.id}'),
        );
        await tester.ensureVisible(field1);
        await tester.enterText(field1, '200');
        await tester.pumpAndSettle();

        // Settle Loan 1 partially while sheet is open -> balance drops below 200 and live banner appears
        await tester.runAsync(() async {
          await f.controller.recordDoubleEntrySettlement(
            debt: loan1,
            settlementAssetAccountId: 'acc-cbe',
            allocatedCents: 15000,
            settlementDate: '2026-10-08',
            description: 'External partial payback',
          );
        });
        await tester.pumpAndSettle();
        expect(
          find.byKey(
              const ValueKey<String>('pb_multi_live_state_warning_banner')),
          findsOneWidget,
        );
        expect(find.textContaining('Exceeds 150.00 ETB remaining'),
            findsOneWidget);

        // Archive the initially selected account (acc-cbe) while sheet is open
        await tester.runAsync(() async {
          await f.controller.archiveAccount('acc-cbe');
        });
        await tester.pumpAndSettle();
        expect(
          find.byKey(
            const ValueKey<String>('pb_multi_account_unavailable_banner'),
          ),
          findsOneWidget,
        );
        expect(find.text('Select an available account.'), findsOneWidget);
        expect(
          tester
              .widget<DaywellButton>(
                find.byKey(
                    const ValueKey<String>('pb_multi_settle_submit_btn')),
              )
              .onPressed,
          isNull,
        );

        // Fully settle Loan 1 while open -> Loan 1 disappears and removed-loan warning appears
        await tester.runAsync(() async {
          final currentLoan1 =
              f.controller.state.debts.firstWhere((d) => d.id == loan1.id);
          await f.controller.recordDoubleEntrySettlement(
            debt: currentLoan1,
            settlementAssetAccountId: 'acc-cash',
            allocatedCents: currentLoan1.outstandingCents,
            settlementDate: '2026-10-09',
            description: 'External full payback',
          );
        });
        await tester.pumpAndSettle();
        expect(find.textContaining('settled, voided, or became ineligible'),
            findsOneWidget);
        expect(
            find.byKey(ValueKey<String>('pb_manual_alloc_field_${loan1.id}')),
            findsNothing);
      },
    );

    testWidgets(
      'invalid interest and fee never coerce to zero in breakdown and block submit consistently',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late final String hannaId;
        late final String debtId;

        await tester.runAsync(() async {
          final hanna = await f.controller.createParty(name: 'Hanna Girma');
          hannaId = hanna!.id;
          debtId = (await f.controller.lendMoney(
            partyId: hannaId,
            sourceAccountId: 'acc-cbe',
            amountCents: 30000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Fee breakdown loan',
          ))!
              .id;
        });

        await _openPersonAndMultiSettleSheet(
          tester,
          controller: f.controller,
          partyId: hannaId,
          isReceivable: true,
        );

        final interestField = find.byKey(
          const ValueKey<String>('pb_multi_settle_interest_field'),
        );
        final feeField = find.byKey(
          const ValueKey<String>('pb_multi_settle_fee_field'),
        );
        final submitBtn = find.byKey(
          const ValueKey<String>('pb_multi_settle_submit_btn'),
        );

        // Invalid interest
        await tester.ensureVisible(interestField);
        await tester.enterText(interestField, '-5');
        await tester.pumpAndSettle();
        expect(find.text('Enter valid non-negative interest.'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('pb_multi_breakdown_card')),
            matching: find.text('Invalid amount'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('pb_multi_breakdown_card')),
            matching: find.text('—'),
          ),
          findsOneWidget,
        );
        expect(tester.widget<DaywellButton>(submitBtn).onPressed, isNull);

        // Valid interest, invalid fee
        await tester.enterText(interestField, '25');
        await tester.ensureVisible(feeField);
        await tester.enterText(feeField, 'bad');
        await tester.pumpAndSettle();
        expect(find.text('Enter valid non-negative fee.'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('pb_multi_breakdown_card')),
            matching: find.text('Invalid amount'),
          ),
          findsOneWidget,
        );
        expect(tester.widget<DaywellButton>(submitBtn).onPressed, isNull);

        // Valid principal (300) + interest (25) - fee (10) = 315.00 net cash received
        await tester.enterText(feeField, '10');
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('pb_multi_breakdown_card')),
            matching: find.text('315.00 ETB'),
          ),
          findsOneWidget,
        );
        expect(tester.widget<DaywellButton>(submitBtn).onPressed, isNotNull);

        await _tapAndSettleAsyncAction(
          tester,
          submitBtn,
          isDone: () =>
              f.controller.state.debts
                  .firstWhere((d) => d.id == debtId)
                  .outstandingCents ==
              0,
        );
        // Fee does not alter person balance reduction (full 300 settled)
        expect(
          f.controller.state.debts
              .firstWhere((d) => d.id == debtId)
              .outstandingCents,
          0,
        );
      },
    );
  });
}
