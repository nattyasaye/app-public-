import 'dart:async' show unawaited;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/application/finance/finance_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/unified_transaction_presenter.dart';
import 'package:personal_management_app/ui/screens/finance/finance_composer_sheet.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

Future<void> _settle(WidgetTester tester) {
  return tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() predicate, {
  String reason = 'Condition did not become true in time.',
}) async {
  final watch = Stopwatch()..start();
  while (!predicate()) {
    if (watch.elapsed > const Duration(seconds: 12)) {
      throw StateError(reason);
    }
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
}

Widget _wrapHost(
  Widget child, {
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    darkTheme: DaywellTheme.dark,
    builder: (BuildContext context, Widget? widget) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(textScaler: TextScaler.linear(textScale)),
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
      String abebeId,
      String dawitId,
    })> _createFixture(WidgetTester tester) async {
  configureSqliteForHostTests();
  final db = AppDatabase(NativeDatabase.memory());
  final controller = FinanceController(
    repository: DriftFinanceRepository(db),
  );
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
  });

  late String abebeId;
  late String dawitId;
  await tester.runAsync(() async {
    await db.ensureInitialized();
    await controller.completeSetup([
      AccountModel(
        id: 'acc-cbe',
        name: 'CBE Checking',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        openingBalanceCents: 5000000,
        openingBalanceDate: '2026-10-01',
      ),
      AccountModel(
        id: 'acc-telebirr',
        name: 'Telebirr Wallet',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        openingBalanceCents: 1000000,
        openingBalanceDate: '2026-10-01',
      ),
    ]);
    abebeId = await controller.ensurePartyId('Abebe');
    dawitId = await controller.ensurePartyId('Dawit');
  });

  return (
    db: db,
    controller: controller,
    abebeId: abebeId,
    dawitId: dawitId,
  );
}

Finder _composerField(String label) => find.descendant(
      of: find.widgetWithText(DaywellTextField, label),
      matching: find.byType(TextFormField),
    );

Finder _modeSegment(String label) => find.descendant(
      of: find.byType(DaywellSegmentedControl<FinanceComposerMode>),
      matching: find.text(label),
    );

Finder _strategySegment(String label) => find.descendant(
      of: find.byType(DaywellSegmentedControl<DebtAllocationStrategy>),
      matching: find.text(label),
    );

Future<void> _openComposer(
  WidgetTester tester, {
  required FinanceController controller,
  FinanceComposerMode initialMode = FinanceComposerMode.expense,
  VoidCallback? onClosed,
}) async {
  await tester.pumpWidget(
    _wrapHost(
      Builder(
        builder: (ctx) => Center(
          child: DaywellButton.finance(
            label: 'Open Composer',
            onPressed: () async {
              await FinanceComposerSheet.show(
                ctx,
                controller: controller,
                initialMode: initialMode,
              );
              onClosed?.call();
            },
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  await tester.tap(find.text('Open Composer'));
  await _settle(tester);
}

Future<void> _selectFundingMethod(
  WidgetTester tester,
  String optionLabel,
) async {
  final dropdown = find.byType(DaywellDropdownField<ExpenseFundingMethod>);
  await tester.ensureVisible(dropdown);
  await tester.tap(dropdown);
  await _settle(tester);
  await tester.tap(find.text(optionLabel).last);
  await _settle(tester);
}

int _totalExpenseControlDebitCents(FinanceModuleState state) {
  return state.postings.where((p) {
    final entry =
        state.journalEntries.where((e) => e.id == p.entryId).firstOrNull;
    return entry != null &&
        !entry.isVoided &&
        p.accountId == SystemControlAccounts.expense &&
        p.direction == PostingDirection.debit;
  }).fold<int>(0, (sum, p) => sum + p.amountCents);
}

int _totalIncomeControlCreditCents(FinanceModuleState state) {
  return state.postings.where((p) {
    final entry =
        state.journalEntries.where((e) => e.id == p.entryId).firstOrNull;
    return entry != null &&
        !entry.isVoided &&
        p.accountId == SystemControlAccounts.income &&
        p.direction == PostingDirection.credit;
  }).fold<int>(0, (sum, p) => sum + p.amountCents);
}

void main() {
  group('Stage 2C — General + Record Workflow Integration', () {
    testWidgets(
      '1. Collect Repayment supports multi-loan oldest-first with interest & fee (fee stays user expense)',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester);
        late DebtModel loan1;
        late DebtModel loan2;
        await tester.runAsync(() async {
          loan1 = (await fixture.controller.lendMoney(
            partyId: fixture.abebeId,
            sourceAccountId: 'acc-cbe',
            amountCents: 60000,
            date: CalendarDate(year: 2026, month: 10, day: 5),
            description: 'Older loan',
          ))!;
          loan2 = (await fixture.controller.lendMoney(
            partyId: fixture.abebeId,
            sourceAccountId: 'acc-cbe',
            amountCents: 80000,
            date: CalendarDate(year: 2026, month: 10, day: 20),
            description: 'Newer loan',
          ))!;
        });
        final cbeBefore = fixture.controller.state.getAccountBalanceCents(
          fixture.controller.state.accounts
              .firstWhere((a) => a.id == 'acc-cbe'),
        );

        await _openComposer(
          tester,
          controller: fixture.controller,
          initialMode: FinanceComposerMode.collectRepayment,
        );

        await tester.enterText(
          _composerField('Principal Collected (ETB) *'),
          '1000',
        );
        await tester.ensureVisible(
          _composerField('Interest Received (ETB, optional)'),
        );
        await tester.enterText(
          _composerField('Interest Received (ETB, optional)'),
          '50',
        );
        await tester.enterText(
          _composerField('Bank / Service Fee (ETB, optional)'),
          '15',
        );
        await _settle(tester);

        expect(find.textContaining('Net cash received'), findsOneWidget);
        expect(find.text('1,035.00 ETB'), findsOneWidget);

        await tester.ensureVisible(find.text('Confirm Collection'));
        await tester.tap(find.text('Confirm Collection'));
        await _pumpUntil(
          tester,
          () => find.byType(FinanceComposerSheet).evaluate().isEmpty,
        );
        await _settle(tester);

        final state = fixture.controller.state;
        final updated1 = state.debts.firstWhere((d) => d.id == loan1.id);
        final updated2 = state.debts.firstWhere((d) => d.id == loan2.id);
        expect(updated1.outstandingCents, 0);
        expect(updated1.status, DebtStatus.settled);
        expect(updated2.outstandingCents, 40000);
        expect(updated2.status, DebtStatus.active);

        final cbeAfter = state.getAccountBalanceCents(
          state.accounts.firstWhere((a) => a.id == 'acc-cbe'),
        );
        expect(cbeAfter - cbeBefore, 103500);
        expect(_totalIncomeControlCreditCents(state), 5000);
        expect(_totalExpenseControlDebitCents(state), 1500);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. Pay Back Debt supports manual multi-loan allocation without creating extra expense',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester);
        late DebtModel payable1;
        late DebtModel payable2;
        await tester.runAsync(() async {
          payable1 = (await fixture.controller.borrowMoney(
            partyId: fixture.dawitId,
            destinationAccountId: 'acc-cbe',
            amountCents: 50000,
            date: CalendarDate(year: 2026, month: 10, day: 2),
            description: 'Loan A',
          ))!;
          payable2 = (await fixture.controller.borrowMoney(
            partyId: fixture.dawitId,
            destinationAccountId: 'acc-cbe',
            amountCents: 70000,
            date: CalendarDate(year: 2026, month: 10, day: 18),
            description: 'Loan B',
          ))!;
        });
        final cbeBefore = fixture.controller.state.getAccountBalanceCents(
          fixture.controller.state.accounts
              .firstWhere((a) => a.id == 'acc-cbe'),
        );

        await _openComposer(
          tester,
          controller: fixture.controller,
          initialMode: FinanceComposerMode.payBackDebt,
        );

        await tester.enterText(
          _composerField('Principal Repaid (ETB) *'),
          '600',
        );
        await tester.ensureVisible(_strategySegment('Manual'));
        await tester.tap(_strategySegment('Manual'));
        await _settle(tester);

        // Over-allocation on Loan A must be rejected cleanly.
        await tester.enterText(
          _composerField('2026-10-02 · Loan A'),
          '600',
        );
        await _settle(tester);
        await tester.ensureVisible(find.text('Confirm Repayment'));
        await tester.tap(find.text('Confirm Repayment'));
        await _settle(tester);
        expect(find.byType(FinanceComposerSheet), findsOneWidget);
        expect(find.textContaining('exceeds'), findsWidgets);

        // Valid manual split: 200 to Loan A, 400 to Loan B.
        await tester.enterText(
          _composerField('2026-10-02 · Loan A'),
          '200',
        );
        await tester.enterText(
          _composerField('2026-10-18 · Loan B'),
          '400',
        );
        await _settle(tester);
        expect(find.textContaining('exact match'), findsOneWidget);

        await tester.ensureVisible(find.text('Confirm Repayment'));
        await tester.tap(find.text('Confirm Repayment'));
        await _pumpUntil(
          tester,
          () => find.byType(FinanceComposerSheet).evaluate().isEmpty,
        );
        await _settle(tester);

        final state = fixture.controller.state;
        expect(
          state.debts.firstWhere((d) => d.id == payable1.id).outstandingCents,
          30000,
        );
        expect(
          state.debts.firstWhere((d) => d.id == payable2.id).outstandingCents,
          30000,
        );
        final cbeAfter = state.getAccountBalanceCents(
          state.accounts.firstWhere((a) => a.id == 'acc-cbe'),
        );
        expect(cbeBefore - cbeAfter, 60000);
        // Principal repayment creates zero expense.
        expect(_totalExpenseControlDebitCents(state), 0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. Receivable-funded expense reduces receivable with zero cash movement and preserves expense reporting',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester);
        late DebtModel receivable;
        await tester.runAsync(() async {
          receivable = (await fixture.controller.lendMoney(
            partyId: fixture.abebeId,
            sourceAccountId: 'acc-cbe',
            amountCents: 100000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Receivable for groceries',
          ))!;
        });
        final cbeBefore = fixture.controller.state.getAccountBalanceCents(
          fixture.controller.state.accounts
              .firstWhere((a) => a.id == 'acc-cbe'),
        );

        await _openComposer(
          tester,
          controller: fixture.controller,
          initialMode: FinanceComposerMode.expense,
        );
        await _selectFundingMethod(tester, "Funded from someone's receivable");

        // Account selector hidden, non-cash notice shown.
        expect(find.text('Paid From Account'), findsNothing);
        expect(
          find.textContaining('No cash moves from any account.'),
          findsOneWidget,
        );

        await tester.enterText(_composerField('Amount (ETB) *'), '350');
        await tester.enterText(
          _composerField('Description'),
          'Dinner offset against Abebe',
        );
        await _settle(tester);

        await tester.ensureVisible(find.text('Record Receivable Expense'));
        await tester.tap(find.text('Record Receivable Expense'));
        await _pumpUntil(
          tester,
          () => find.byType(FinanceComposerSheet).evaluate().isEmpty,
        );
        await _settle(tester);

        final state = fixture.controller.state;
        final cbeAfter = state.getAccountBalanceCents(
          state.accounts.firstWhere((a) => a.id == 'acc-cbe'),
        );
        expect(cbeAfter, cbeBefore);
        expect(
          state.debts.firstWhere((d) => d.id == receivable.id).outstandingCents,
          65000,
        );
        expect(_totalExpenseControlDebitCents(state), 35000);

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
        final offsetVm = vms.firstWhere(
          (v) =>
              v.transactionType ==
              UnifiedTransactionType.receivableSettledExpense,
        );
        expect(offsetVm.affectsLiquidCash, isFalse);
        expect(offsetVm.displayDirection, UnifiedFinancialDirection.nonCash);
        expect(offsetVm.principalCents, 35000);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '4. Third-party-paid expense creates payable without cash movement; paying back later creates zero extra expense',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester);
        final cbeBefore = fixture.controller.state.getAccountBalanceCents(
          fixture.controller.state.accounts
              .firstWhere((a) => a.id == 'acc-cbe'),
        );

        await _openComposer(
          tester,
          controller: fixture.controller,
          initialMode: FinanceComposerMode.expense,
        );
        await _selectFundingMethod(tester, 'Paid by another person');

        expect(find.text('Paid From Account'), findsNothing);
        expect(
          find.textContaining('No cash moves from any account.'),
          findsOneWidget,
        );

        await tester.enterText(_composerField('Amount (ETB) *'), '450');
        await tester.enterText(
          _composerField('Description'),
          'Lunch covered by friend',
        );
        await _settle(tester);

        await tester.ensureVisible(find.text('Record Paid by Other'));
        await tester.tap(find.text('Record Paid by Other'));
        await _pumpUntil(
          tester,
          () => find.byType(FinanceComposerSheet).evaluate().isEmpty,
        );
        await _settle(tester);

        var state = fixture.controller.state;
        expect(
          state.getAccountBalanceCents(
            state.accounts.firstWhere((a) => a.id == 'acc-cbe'),
          ),
          cbeBefore,
        );
        expect(_totalExpenseControlDebitCents(state), 45000);
        expect(state.debts.length, 1);
        final tpDebt = state.debts.single;
        expect(tpDebt.debtType, DebtType.payable);
        expect(tpDebt.outstandingCents, 45000);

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
        final tpVm = vms.firstWhere(
          (v) =>
              v.transactionType == UnifiedTransactionType.thirdPartyPaidExpense,
        );
        expect(tpVm.affectsLiquidCash, isFalse);
        expect(tpVm.displayDirection, UnifiedFinancialDirection.nonCash);
        expect(tpVm.canEdit, isFalse);

        // Pay back that payable via composer — must NOT create a second expense.
        await _openComposer(
          tester,
          controller: fixture.controller,
          initialMode: FinanceComposerMode.payBackDebt,
        );
        await tester.ensureVisible(find.text('Use Full Balance'));
        await tester.tap(find.text('Use Full Balance'));
        await _settle(tester);
        await tester.ensureVisible(find.text('Confirm Repayment'));
        await tester.tap(find.text('Confirm Repayment'));
        await _pumpUntil(
          tester,
          () => find.byType(FinanceComposerSheet).evaluate().isEmpty,
        );
        await _settle(tester);

        state = fixture.controller.state;
        expect(
          state.debts.firstWhere((d) => d.id == tpDebt.id).outstandingCents,
          0,
        );
        expect(
          state.getAccountBalanceCents(
            state.accounts.firstWhere((a) => a.id == 'acc-cbe'),
          ),
          cbeBefore - 45000,
        );
        expect(_totalExpenseControlDebitCents(state), 45000);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '5. Mid-session loan settlement warns and blocks stale submission; archived account invalidates cleanly',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.lendMoney(
            partyId: fixture.abebeId,
            sourceAccountId: 'acc-cbe',
            amountCents: 50000,
            date: CalendarDate(year: 2026, month: 10, day: 10),
            description: 'Active receivable',
          );
        });

        await _openComposer(
          tester,
          controller: fixture.controller,
          initialMode: FinanceComposerMode.collectRepayment,
        );
        await tester.enterText(
          _composerField('Principal Collected (ETB) *'),
          '500',
        );
        await _settle(tester);

        // Archive the selected account mid-session.
        await tester.runAsync(() async {
          await fixture.controller.archiveAccount('acc-cbe');
        });
        await _settle(tester);
        expect(
          find.textContaining(
              'previously selected account is no longer available'),
          findsOneWidget,
        );

        // Settle the loan externally while sheet is open.
        await tester.runAsync(() async {
          await fixture.controller.recordMultiDebtSettlement(
            partyId: fixture.abebeId,
            debtType: DebtType.receivable,
            settlementAssetAccountId: 'acc-telebirr',
            repaymentPrincipalCents: 50000,
            settlementDate: '2026-10-15',
            description: 'External settlement',
          );
        });
        await _settle(tester);
        expect(
          find.textContaining('Eligible loan balances changed'),
          findsOneWidget,
        );
        expect(
          find.textContaining('No eligible outstanding receivables remain'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '6. Void and restore preserve balances across repayment and non-cash workflows, and narrow screens render without overflow',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);

        // Verify void + restore on repayment and receivable-funded expense.
        await tester.runAsync(() async {
          final rec = (await fixture.controller.lendMoney(
            partyId: fixture.abebeId,
            sourceAccountId: 'acc-cbe',
            amountCents: 100000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Receivable',
          ))!;
          final offset =
              (await fixture.controller.recordReceivableFundedExpense(
            partyId: fixture.abebeId,
            expenseAmountCents: 40000,
            expenseDate: '2026-10-05',
            description: 'Offset lunch',
            categoryId: 'cat-food',
          ))!;
          expect(
            fixture.controller.state.debts
                .firstWhere((d) => d.id == rec.id)
                .outstandingCents,
            60000,
          );
          await fixture.controller.voidDebtSettlement(
            settlementEntryId: offset.entry.id,
            voidReason: 'Test void',
          );
          expect(
            fixture.controller.state.debts
                .firstWhere((d) => d.id == rec.id)
                .outstandingCents,
            100000,
          );
          await fixture.controller.unvoidJournalEntry(offset.entry.id);
          expect(
            fixture.controller.state.debts
                .firstWhere((d) => d.id == rec.id)
                .outstandingCents,
            60000,
          );
        });

        // Verify existing Expense, Income, Transfer regression + narrow layout.
        await tester.binding.setSurfaceSize(const Size(360, 800));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        await _openComposer(
          tester,
          controller: fixture.controller,
          initialMode: FinanceComposerMode.expense,
        );
        for (final label in const ['Expense', 'Income', 'Transfer']) {
          await tester.ensureVisible(_modeSegment(label));
          await tester.tap(_modeSegment(label));
          await _settle(tester);
          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow in mode $label on 360x800',
          );
        }
        for (final label in const ['Collect Repayment', 'Pay Back Debt']) {
          final moreBtn = find.byKey(FinanceComposerSheet.moreTypesButtonKey);
          await tester.ensureVisible(moreBtn);
          await tester.tap(moreBtn);
          await _settle(tester);
          await tester.tap(
            find.descendant(
              of: find.byType(DaywellActionSheet<FinanceComposerMode>),
              matching: find.text(label),
            ),
          );
          await _settle(tester);
          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow in mode $label on 360x800',
          );
        }
      },
    );
  });
}
