import 'dart:async' show unawaited;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_composer_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/people_balances_workspace.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_shared_widgets.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_transaction_detail_sheet.dart';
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

Widget _wrapHost(Widget child) {
  return MaterialApp(
    theme: DaywellTheme.light,
    darkTheme: DaywellTheme.dark,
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

Future<void> _openDetailSheet(
  WidgetTester tester, {
  required FinanceController controller,
  required String entryId,
}) async {
  await tester.pumpWidget(
    _wrapHost(
      Builder(
        builder: (ctx) => Center(
          child: DaywellButton.finance(
            label: 'Open Detail',
            onPressed: () {
              unawaited(
                FinanceTransactionDetailSheet.show(
                  ctx,
                  controller: controller,
                  initialEntryId: entryId,
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  await tester.tap(find.text('Open Detail'));
  await _settle(tester);
}

Future<void> _openComposer(
  WidgetTester tester, {
  required FinanceController controller,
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
                initialMode: FinanceComposerMode.expense,
              );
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

void main() {
  group('Stage 2C.1 — Targeted P2 fixes', () {
    testWidgets(
      '1. Cash-settlement detail breakdown reconciles principal, interest, '
      'and fee without duplicating interest (inflow & outflow)',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 900));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final f = await _createFixture(tester);
        late String inflowEntryId;
        late String outflowEntryId;
        late String interestOnlyEntryId;

        await tester.runAsync(() async {
          await f.controller.lendMoney(
            partyId: f.abebeId,
            sourceAccountId: 'acc-cbe',
            amountCents: 100000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Loan to Abebe',
          );
          final inflow = (await f.controller.recordMultiDebtSettlement(
            partyId: f.abebeId,
            debtType: DebtType.receivable,
            settlementAssetAccountId: 'acc-cbe',
            repaymentPrincipalCents: 50000,
            interestCents: 5000,
            feeCents: 1000,
            settlementDate: '2026-10-05',
            description: 'Collection with interest and fee',
          ))!;
          inflowEntryId = inflow.entry.id;

          final interestOnly = (await f.controller.recordMultiDebtSettlement(
            partyId: f.abebeId,
            debtType: DebtType.receivable,
            settlementAssetAccountId: 'acc-cbe',
            repaymentPrincipalCents: 20000,
            interestCents: 2500,
            settlementDate: '2026-10-06',
            description: 'Collection with interest only',
          ))!;
          interestOnlyEntryId = interestOnly.entry.id;

          await f.controller.borrowMoney(
            partyId: f.dawitId,
            destinationAccountId: 'acc-cbe',
            amountCents: 80000,
            date: CalendarDate(year: 2026, month: 10, day: 2),
            description: 'Loan from Dawit',
          );
          final outflow = (await f.controller.recordMultiDebtSettlement(
            partyId: f.dawitId,
            debtType: DebtType.payable,
            settlementAssetAccountId: 'acc-cbe',
            repaymentPrincipalCents: 40000,
            interestCents: 3000,
            feeCents: 500,
            settlementDate: '2026-10-07',
            description: 'Repayment with interest and fee',
          ))!;
          outflowEntryId = outflow.entry.id;
        });

        // Inflow with principal 500 + interest 50 - fee 10 = net 540 ETB.
        await _openDetailSheet(
          tester,
          controller: f.controller,
          entryId: inflowEntryId,
        );
        await tester.ensureVisible(
          find.text('Repayment Collection & Bank Fee Breakdown'),
        );
        expect(
          find.text('Repayment Collection & Bank Fee Breakdown'),
          findsOneWidget,
        );
        expect(find.text('Receivable principal collected'), findsOneWidget);
        expect(find.text('500.00 ETB'), findsOneWidget);
        expect(find.text('Interest received'), findsOneWidget);
        expect(find.text('50.00 ETB'), findsOneWidget);
        expect(
          find.text('Your personal bank fee (Financial Fees)'),
          findsOneWidget,
        );
        expect(find.text('10.00 ETB'), findsOneWidget);
        expect(find.text('Net cash impact'), findsOneWidget);
        expect(find.text('540.00 ETB'), findsOneWidget);
        expect(find.text('Interest'), findsNothing);

        // Close sheet and inspect outflow: 400 + 30 + 5 = 435 ETB debited.
        final closeInflow = find.byTooltip('Close');
        await tester.ensureVisible(closeInflow);
        await tester.tap(closeInflow);
        await _settle(tester);

        await _openDetailSheet(
          tester,
          controller: f.controller,
          entryId: outflowEntryId,
        );
        await tester.ensureVisible(
          find.text('Debt Repayment & Bank Fee Breakdown'),
        );
        expect(
          find.text('Debt Repayment & Bank Fee Breakdown'),
          findsOneWidget,
        );
        final debtPrincipalRow = find.ancestor(
          of: find.text('Debt principal repaid'),
          matching: find.byType(FinanceMetricRow),
        );
        expect(debtPrincipalRow, findsOneWidget);
        expect(
          find.descendant(
            of: debtPrincipalRow,
            matching: find.text('400.00 ETB'),
          ),
          findsOneWidget,
        );
        final outstandingRow = find.ancestor(
          of: find.text('Outstanding balance'),
          matching: find.byType(FinanceMetricRow),
        );
        expect(outstandingRow, findsOneWidget);
        expect(
          find.descendant(
            of: outstandingRow,
            matching: find.text('400.00 ETB'),
          ),
          findsOneWidget,
        );
        expect(find.text('Interest paid'), findsOneWidget);
        expect(find.text('30.00 ETB'), findsOneWidget);
        expect(
          find.text('Your personal bank fee (Financial Fees)'),
          findsOneWidget,
        );
        expect(find.text('5.00 ETB'), findsOneWidget);
        expect(find.text('Bank debited'), findsOneWidget);
        expect(find.text('435.00 ETB'), findsWidgets);
        expect(find.text('Interest'), findsNothing);

        // Close sheet and verify interest-only settlement keeps Interest row.
        final closeOutflow = find.byTooltip('Close');
        await tester.ensureVisible(closeOutflow);
        await tester.tap(closeOutflow);
        await _settle(tester);

        await _openDetailSheet(
          tester,
          controller: f.controller,
          entryId: interestOnlyEntryId,
        );
        expect(
          find.text('Repayment Collection & Bank Fee Breakdown'),
          findsNothing,
        );
        expect(find.text('Interest'), findsOneWidget);
        expect(find.text('25.00 ETB'), findsOneWidget);
      },
    );

    testWidgets(
      '2. People & Balances history labels third-party-paid expense payables '
      'as Paid by other (non-cash) while preserving opening balance and '
      'ordinary Borrowed labels',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 900));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final f = await _createFixture(tester);
        late String thirdPartyDebtId;
        late String openingDebtId;
        late String borrowedDebtId;

        await tester.runAsync(() async {
          final tp = (await f.controller.recordThirdPartyPaidExpense(
            partyId: f.abebeId,
            amountCents: 35000,
            occurrenceDate: '2026-10-12',
            description: 'Team lunch paid by Abebe',
            categoryId: 'cat-food',
          ))!;
          thirdPartyDebtId = tp.debt.id;

          final opening = (await f.controller.recordOpeningDebt(
            debtType: DebtType.payable,
            partyId: f.abebeId,
            principalCents: 20000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Prior balance owed',
          ))!;
          openingDebtId = opening.id;

          final borrowed = (await f.controller.borrowMoney(
            partyId: f.abebeId,
            destinationAccountId: 'acc-cbe',
            amountCents: 60000,
            date: CalendarDate(year: 2026, month: 10, day: 5),
            description: 'Cash borrowed for rent',
          ))!;
          borrowedDebtId = borrowed.id;
        });

        await tester.pumpWidget(
          _wrapHost(
            PeopleBalancesWorkspace(
              controller: f.controller,
              requestedFocus: (
                partyId: f.abebeId,
                debtId: null,
                nonce: 1,
              ),
            ),
          ),
        );
        await _settle(tester);

        final historyCard = find.byKey(
          const ValueKey<String>('pb_person_financial_history_card'),
        );
        await tester.ensureVisible(historyCard);
        await tester.tap(historyCard);
        await _settle(tester);

        final tpRow = find.byKey(
          ValueKey<String>('pb_history_event_origin_$thirdPartyDebtId'),
        );
        final openingRow = find.byKey(
          ValueKey<String>('pb_history_event_origin_$openingDebtId'),
        );
        final borrowedRow = find.byKey(
          ValueKey<String>('pb_history_event_origin_$borrowedDebtId'),
        );

        await tester.ensureVisible(tpRow);
        expect(
          find.descendant(
            of: tpRow,
            matching: find.textContaining('Paid by other'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: tpRow,
            matching: find.textContaining('Borrowed'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(of: tpRow, matching: find.text('Non-cash')),
          findsOneWidget,
        );

        await tester.ensureVisible(openingRow);
        expect(
          find.descendant(
            of: openingRow,
            matching: find.textContaining('Opening Balance'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: openingRow, matching: find.text('Non-cash')),
          findsNothing,
        );

        await tester.ensureVisible(borrowedRow);
        expect(
          find.descendant(
            of: borrowedRow,
            matching: find.textContaining('Borrowed'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: borrowedRow, matching: find.text('Non-cash')),
          findsNothing,
        );
      },
    );

    testWidgets(
      '3. Archiving selected party in third-party-paid expense clears '
      'selection without fallback, blocks submit, and allows picking an '
      'active party',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 900));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final f = await _createFixture(tester);
        await _openComposer(tester, controller: f.controller);

        await _selectFundingMethod(tester, 'Paid by another person');
        await tester.enterText(
          find.descendant(
            of: find.widgetWithText(DaywellTextField, 'Amount (ETB) *'),
            matching: find.byType(TextFormField),
          ),
          '250',
        );
        await _settle(tester);

        // Confirm Abebe is initially selected.
        final partyDropdown = find.widgetWithText(
          DaywellDropdownField<String>,
          'Paid By (Person / Party)',
        );
        expect(
          tester.widget<DaywellDropdownField<String>>(partyDropdown).value,
          f.abebeId,
        );

        final entriesBefore = f.controller.state.journalEntries.length;
        final debtsBefore = f.controller.state.debts.length;

        // Archive Abebe while the composer is open.
        await tester.runAsync(() async {
          await f.controller.archiveParty(f.abebeId);
        });
        await _settle(tester);

        // Internal & displayed selection must be cleared (never Dawit).
        expect(
          tester.widget<DaywellDropdownField<String>>(partyDropdown).value,
          isNull,
        );
        expect(find.text('Select person'), findsOneWidget);
        expect(
          find.textContaining(
            'previously selected person is no longer available',
          ),
          findsOneWidget,
        );

        // Attempt to submit before choosing a valid active person.
        await tester.ensureVisible(find.text('Record Paid by Other'));
        await tester.tap(find.text('Record Paid by Other'));
        await _settle(tester);

        expect(f.controller.state.journalEntries.length, entriesBefore);
        expect(f.controller.state.debts.length, debtsBefore);
        expect(
          find.textContaining(
            'previously selected person is no longer available',
          ),
          findsWidgets,
        );

        // Explicitly choose Dawit and submit.
        await tester.ensureVisible(partyDropdown);
        await tester.tap(partyDropdown);
        await _settle(tester);
        await tester.tap(find.text('Dawit').last);
        await _settle(tester);

        expect(
          tester.widget<DaywellDropdownField<String>>(partyDropdown).value,
          f.dawitId,
        );
        expect(
          find.textContaining(
            'previously selected person is no longer available',
          ),
          findsNothing,
        );

        await tester.ensureVisible(find.text('Record Paid by Other'));
        await tester.tap(find.text('Record Paid by Other'));
        await _pumpUntil(
          tester,
          () => find.byType(FinanceComposerSheet).evaluate().isEmpty,
          reason: 'FinanceComposerSheet did not close after submitting.',
        );
        await _settle(tester);

        expect(f.controller.state.journalEntries.length, entriesBefore + 1);
        final createdDebt = f.controller.state.debts.singleWhere(
          (d) => d.sourceType == DoubleEntryEngine.thirdPartyExpenseSourceType,
        );
        expect(createdDebt.partyId, f.dawitId);
        expect(createdDebt.principalCents, 25000);
      },
    );

    testWidgets(
      '4. + New Person workflow works after archiving selected party in '
      'third-party-paid expense mode',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 900));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final f = await _createFixture(tester);
        await _openComposer(tester, controller: f.controller);

        await _selectFundingMethod(tester, 'Paid by another person');
        await tester.enterText(
          find.descendant(
            of: find.widgetWithText(DaywellTextField, 'Amount (ETB) *'),
            matching: find.byType(TextFormField),
          ),
          '120',
        );
        await _settle(tester);

        await tester.runAsync(() async {
          await f.controller.archiveParty(f.abebeId);
        });
        await _settle(tester);

        await tester.ensureVisible(find.text('+ New Person'));
        await tester.tap(find.text('+ New Person'));
        await _settle(tester);

        await tester.enterText(
          find.descendant(
            of: find.widgetWithText(
              DaywellTextField,
              'New Person / Party Name *',
            ),
            matching: find.byType(TextFormField),
          ),
          'Marta',
        );
        await _settle(tester);

        await tester.ensureVisible(find.text('Record Paid by Other'));
        await tester.tap(find.text('Record Paid by Other'));
        await _pumpUntil(
          tester,
          () => find.byType(FinanceComposerSheet).evaluate().isEmpty,
          reason: 'FinanceComposerSheet did not close after submitting.',
        );
        await _settle(tester);

        final marta = f.controller.state.parties.singleWhere(
          (p) => p.name == 'Marta',
        );
        final createdDebt = f.controller.state.debts.singleWhere(
          (d) => d.sourceType == DoubleEntryEngine.thirdPartyExpenseSourceType,
        );
        expect(createdDebt.partyId, marta.id);
        expect(createdDebt.principalCents, 12000);
      },
    );
  });
}
