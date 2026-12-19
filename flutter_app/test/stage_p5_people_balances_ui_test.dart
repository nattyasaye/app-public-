import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/people_balances_sheets.dart';
import 'package:personal_management_app/ui/screens/finance/people_balances_workspace.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

typedef _P5Fixture = ({
  AppDatabase db,
  DriftFinanceRepository repo,
  FinanceController controller,
});

Future<_P5Fixture> _createFixture(WidgetTester tester) async {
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
        openingBalanceCents: 1000000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: 'acc-cash',
        name: 'Cash Wallet',
        type: AccountType.asset,
        subType: AccountSubType.cash,
        currencyCode: 'ETB',
        openingBalanceCents: 500000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
  });

  return (db: db, repo: repo, controller: controller);
}

Widget _wrapWorkspace(
  WidgetTester tester,
  FinanceController controller, {
  required Size size,
}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  return MaterialApp(
    theme: DaywellTheme.light,
    home: Scaffold(
      body: SizedBox(
        width: size.width,
        height: size.height,
        child: PeopleBalancesWorkspace(controller: controller),
      ),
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

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage P5 — People & Balances Complete UI & Finance Integration', () {
    testWidgets(
      '1. Overview displays independent gross Owed to Me, gross I Owe, display-only Net Position, overdue counts, and Unassigned card',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        await tester.runAsync(() async {
          final hanna = await f.controller.createParty(
            name: 'Hanna Bekele',
            phone: '+251911223344',
          );
          await f.controller.lendMoney(
            partyId: hanna!.id,
            sourceAccountId: 'acc-cbe',
            amountCents: 80000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            dueDate: CalendarDate(year: 2026, month: 10, day: 15),
            description: 'Camera deposit',
          );
          await f.controller.borrowMoney(
            partyId: hanna.id,
            destinationAccountId: 'acc-cash',
            amountCents: 30000,
            date: CalendarDate(year: 2026, month: 11, day: 1),
            description: 'Shared studio rent',
          );
          await f.controller.recordOpeningDebt(
            debtType: DebtType.receivable,
            partyId: null,
            principalCents: 15000,
            date: CalendarDate(year: 2026, month: 10, day: 20),
            description: 'Unassigned cab split',
          );
        });

        await tester.pumpWidget(
          _wrapWorkspace(tester, f.controller, size: const Size(1024, 820)),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('pb_wide_layout')),
          findsOneWidget,
        );
        expect(find.byType(IndexedStack), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('pb_overview_owed_to_me_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('pb_overview_i_owe_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('pb_overview_net_position_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('pb_overview_unassigned_card')),
          findsOneWidget,
        );
        expect(find.text('Display only'), findsOneWidget);
        expect(find.textContaining('950.00'), findsWidgets); // 800 + 150 ETB
        expect(find.textContaining('300.00'), findsWidgets); // 300 ETB payable
        // net display only
        expect(find.textContaining('+650.00'), findsWidgets);
        expect(find.textContaining('overdue'), findsWidgets);
        expect(
          find.textContaining('Unassigned Receivables (1)'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '2. Responsive behavior: phone (<840dp) uses single-pane list-to-detail with Back navigation; wide (>=840dp) splits nav & detail',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late final String abebeId;
        await tester.runAsync(() async {
          final abebe = await f.controller.createParty(name: 'Abebe Tadesse');
          abebeId = abebe!.id;
          await f.controller.lendMoney(
            partyId: abebeId,
            sourceAccountId: 'acc-cbe',
            amountCents: 25000,
            date: CalendarDate(year: 2026, month: 11, day: 1),
            description: 'Phone test loan',
          );
        });

        // Phone layout (390x844)
        await tester.pumpWidget(
          _wrapWorkspace(tester, f.controller, size: const Size(390, 844)),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('pb_phone_layout')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('pb_wide_layout')),
          findsNothing,
        );
        expect(
          find.byKey(ValueKey<String>('pb_person_detail_$abebeId')),
          findsNothing,
        );

        final phoneScrollable = find
            .descendant(
              of: find.byKey(const ValueKey<String>('pb_phone_layout')),
              matching: find.byType(Scrollable),
            )
            .first;
        final abebeTileFinder = find.byKey(
          ValueKey<String>('pb_person_tile_$abebeId'),
        );
        if (abebeTileFinder.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            abebeTileFinder,
            150.0,
            scrollable: phoneScrollable,
          );
        }
        await tester.ensureVisible(abebeTileFinder.first);
        await tester.pumpAndSettle();
        await tester.tap(abebeTileFinder.first);
        await tester.pumpAndSettle();

        expect(
          find.byKey(ValueKey<String>('pb_person_detail_$abebeId')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('pb_person_back_btn')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('pb_person_back_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey<String>('pb_person_detail_$abebeId')),
          findsNothing,
        );

        // Wide layout (1000x800)
        await tester.pumpWidget(
          _wrapWorkspace(tester, f.controller, size: const Size(1000, 800)),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('pb_wide_layout')),
          findsOneWidget,
        );

        final sidebarScrollable = find
            .descendant(
              of: find.byKey(const ValueKey<String>('pb_wide_sidebar_list')),
              matching: find.byType(Scrollable),
            )
            .first;
        if (abebeTileFinder.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            abebeTileFinder,
            150.0,
            scrollable: sidebarScrollable,
          );
        }
        await tester.ensureVisible(abebeTileFinder.first);
        await tester.pumpAndSettle();
        await tester.tap(abebeTileFinder.first);
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey<String>('pb_person_detail_$abebeId')),
          findsOneWidget,
        );
        // Sidebar still remains mounted beside person detail on wide layout
        expect(
          find.byKey(const ValueKey<String>('pb_nav_people')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '3. People search matches name & contact info, duplicate-name shows non-blocking warning, and Archive/Unarchive guards open balances',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late final String openId;
        late final String settledId;
        await tester.runAsync(() async {
          final openParty = await f.controller.createParty(
            name: 'Meron Alemu',
            phone: '+251911998877',
            notes: 'Addis coffee supplier',
          );
          final clearParty = await f.controller.createParty(
            name: 'Dawit Bekele',
            phone: '+251922334455',
          );
          openId = openParty!.id;
          settledId = clearParty!.id;
          await f.controller.lendMoney(
            partyId: openId,
            sourceAccountId: 'acc-cbe',
            amountCents: 10000,
            date: CalendarDate(year: 2026, month: 11, day: 2),
            description: 'Active loan',
          );
        });

        await tester.pumpWidget(
          _wrapWorkspace(tester, f.controller, size: const Size(1024, 820)),
        );
        await tester.pumpAndSettle();

        // Navigate to People directory
        await tester.tap(find.byKey(const ValueKey<String>('pb_nav_people')));
        await tester.pumpAndSettle();

        // Search by phone number matches Meron Alemu only
        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_search_field')),
          '998877',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey<String>('pb_person_tile_$openId')),
          findsWidgets,
        );
        expect(
          find.byKey(ValueKey<String>('pb_person_tile_$settledId')),
          findsNothing,
        );

        // Clear search
        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_search_field')),
          '',
        );
        await tester.pumpAndSettle();

        // New Person sheet with duplicate name shows non-blocking warning and still saves
        await tester.tap(
          find.byKey(const ValueKey<String>('pb_sidebar_new_person_btn')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_party_name_field')),
          'Meron Alemu',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('pb_duplicate_party_warning')),
          findsOneWidget,
        );
        await _tapAndSettleAsyncAction(
          tester,
          find.byKey(const ValueKey<String>('pb_party_save_btn')),
          isDone: () =>
              f.controller.state.parties
                      .where((p) => p.name == 'Meron Alemu')
                      .length ==
                  2 ||
              f.controller.state.errorMessage != null,
        );
        expect(
          f.controller.state.parties
              .where((p) => p.name == 'Meron Alemu')
              .length,
          2,
        );

        // Open settled party and Archive -> moves to Archived People, then Unarchive restores
        final sidebarScrollable = find
            .descendant(
              of: find.byKey(const ValueKey<String>('pb_wide_sidebar_list')),
              matching: find.byType(Scrollable),
            )
            .first;
        final settledTileFinder = find.byKey(
          ValueKey<String>('pb_person_tile_$settledId'),
        );
        if (settledTileFinder.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            settledTileFinder,
            150.0,
            scrollable: sidebarScrollable,
          );
        }
        await tester.ensureVisible(settledTileFinder.first);
        await tester.tap(settledTileFinder.first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Archive'));
        await tester.pumpAndSettle();
        await _tapAndSettleAsyncAction(
          tester,
          find.widgetWithText(FilledButton, 'Archive'),
          isDone: () =>
              f.controller.state.parties
                  .firstWhere((p) => p.id == settledId)
                  .isArchived ||
              f.controller.state.errorMessage != null,
        );

        expect(
          f.controller.state.parties
              .firstWhere((p) => p.id == settledId)
              .isArchived,
          isTrue,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('pb_nav_archivedPeople')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Dawit Bekele'), findsOneWidget);

        await _tapAndSettleAsyncAction(
          tester,
          find.byTooltip('Unarchive person'),
          isDone: () =>
              !f.controller.state.parties
                  .firstWhere((p) => p.id == settledId)
                  .isArchived ||
              f.controller.state.errorMessage != null,
        );
        expect(
          f.controller.state.parties
              .firstWhere((p) => p.id == settledId)
              .isArchived,
          isFalse,
        );

        // Attempting to archive openId shows informational guard dialog with OK-only dismissal and no error banner
        final openTileFinder = find.byKey(
          ValueKey<String>('pb_person_tile_$openId'),
        );
        if (openTileFinder.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            openTileFinder,
            -150.0,
            scrollable: sidebarScrollable,
          );
        }
        await tester.ensureVisible(openTileFinder.first);
        await tester.tap(openTileFinder.first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Archive'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Cannot Archive'),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Archive'),
          ),
          findsNothing,
        );
        await tester.tap(find.widgetWithText(TextButton, 'OK'));
        await tester.pumpAndSettle();
        expect(
          f.controller.state.parties
              .firstWhere((p) => p.id == openId)
              .isArchived,
          isFalse,
        );
        expect(
          find.byKey(const ValueKey<String>('pb_error_banner')),
          findsNothing,
        );
      },
    );

    testWidgets(
      '4. Add Balance Sheet Mode A (Money moved now) with optional user fee keeps fee out of person balance, and Mode B (Existing balance before) posts zero cash movement',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        await tester.runAsync(() async {
          await f.controller.createParty(name: 'Sara Kebede');
        });

        await tester.pumpWidget(
          _wrapWorkspace(tester, f.controller, size: const Size(1024, 820)),
        );
        await tester.pumpAndSettle();

        // Mode A: Someone owes me 500 ETB + 15 ETB user transfer fee
        await tester.tap(
          find.byKey(const ValueKey<String>('pb_add_balance_btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(PeopleBalancesSheets.feeHelperText),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('pb_notes_field')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('pb_description_field')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_principal_field')),
          '500',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_cash_fee_field')),
          '15',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_description_field')),
          'Mode A lend with fee',
        );
        await _tapAndSettleAsyncAction(
          tester,
          find.byKey(const ValueKey<String>('pb_add_balance_submit_btn')),
          isDone: () =>
              f.controller.state.debts
                  .any((d) => d.description == 'Mode A lend with fee') ||
              f.controller.state.errorMessage != null,
        );

        final modeADebt = f.controller.state.debts
            .firstWhere((d) => d.description == 'Mode A lend with fee');
        expect(modeADebt.principalCents, 50000);
        // Fee does NOT inflate balance
        expect(modeADebt.outstandingCents, 50000);
        expect(f.controller.state.totalExpenseCents, 1500);
        final cashBeforeOpening = f.controller.state.liquidCashCents;

        // Mode B: I owe someone existing balance from before (300 ETB), zero cash movement
        await tester.tap(
          find.byKey(const ValueKey<String>('pb_sidebar_add_balance_btn')),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('pb_dir_payable_chip')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('pb_mode_opening_chip')),
        );
        await tester.pumpAndSettle();

        // Unassigned switch must not exist for Payables, and account selector hidden in Opening mode
        expect(
          find.byKey(const ValueKey<String>('pb_unassigned_toggle')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('pb_cash_account_field')),
          findsNothing,
        );
        expect(
          find.text('Currency: ETB (Opening Balance)'),
          findsNothing,
        );

        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_principal_field')),
          '300',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_description_field')),
          'Prior credit owed',
        );
        await _tapAndSettleAsyncAction(
          tester,
          find.byKey(const ValueKey<String>('pb_add_balance_submit_btn')),
          isDone: () =>
              f.controller.state.debts
                  .any((d) => d.description == 'Prior credit owed') ||
              f.controller.state.errorMessage != null,
        );

        final modeBDebt = f.controller.state.debts
            .firstWhere((d) => d.description == 'Prior credit owed');
        expect(modeBDebt.sourceType, 'opening_balance');
        expect(modeBDebt.principalCents, 30000);
        expect(modeBDebt.debtType, DebtType.payable);
        expect(f.controller.state.liquidCashCents, cashBeforeOpening);
      },
    );

    testWidgets(
      '5. Cash Settlement, Non-Cash Settlement, Edit Debt Info, Void Settlement, and Write-Off work end-to-end inside Person Detail & History',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late final String yonasId;
        late final String debtId;
        await tester.runAsync(() async {
          final yonas = await f.controller.createParty(name: 'Yonas Girma');
          yonasId = yonas!.id;
          final d = await f.controller.lendMoney(
            partyId: yonasId,
            sourceAccountId: 'acc-cbe',
            amountCents: 100000,
            date: CalendarDate(year: 2026, month: 11, day: 1),
            description: 'Business advance',
          );
          debtId = d!.id;
        });

        await tester.pumpWidget(
          _wrapWorkspace(tester, f.controller, size: const Size(1100, 860)),
        );
        await tester.pumpAndSettle();

        // Select Yonas to open Person Detail
        await tester.tap(
          find.byKey(ValueKey<String>('pb_person_tile_$yonasId')).first,
        );
        await tester.pumpAndSettle();

        // A. Cash Settlement: 400 principal + 25 interest + 10 fee
        await tester.tap(find.text('Cash Settle'));
        await tester.pumpAndSettle();
        expect(
          find.text(PeopleBalancesSheets.feeHelperText),
          findsOneWidget,
        );
        expect(find.text('Description (optional)'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_cash_settle_principal_field')),
          '400',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_cash_settle_interest_field')),
          '25',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_cash_settle_fee_field')),
          '10',
        );
        await _tapAndSettleAsyncAction(
          tester,
          find.byKey(const ValueKey<String>('pb_cash_settle_submit_btn')),
          isDone: () =>
              f.controller.state.debts
                      .firstWhere((d) => d.id == debtId)
                      .outstandingCents ==
                  60000 ||
              f.controller.state.errorMessage != null,
        );

        var debtNow =
            f.controller.state.debts.firstWhere((d) => d.id == debtId);
        expect(debtNow.outstandingCents, 60000); // 1000 - 400 ETB

        // B. Non-Cash Settlement: 200 ETB (no account or fee inputs)
        await tester.tap(find.byKey(ValueKey<String>('pb_debt_more_$debtId')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Non-Cash Settle'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('pb_non_cash_explanation_banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('pb_cash_settle_account_field')),
          findsNothing,
        );
        expect(find.text('Description (optional)'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_non_cash_principal_field')),
          '200',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_non_cash_note_field')),
          'Offset in goods',
        );
        await _tapAndSettleAsyncAction(
          tester,
          find.byKey(const ValueKey<String>('pb_non_cash_submit_btn')),
          isDone: () =>
              f.controller.state.debts
                      .firstWhere((d) => d.id == debtId)
                      .outstandingCents ==
                  40000 ||
              f.controller.state.errorMessage != null,
        );

        debtNow = f.controller.state.debts.firstWhere((d) => d.id == debtId);
        expect(debtNow.outstandingCents, 40000);

        // C. Edit Debt Metadata
        await tester.tap(find.byKey(ValueKey<String>('pb_debt_more_$debtId')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit Info'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('pb_edit_debt_notes_field')),
          findsNothing,
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_edit_debt_desc_field')),
          'Renamed Business Advance',
        );
        await _tapAndSettleAsyncAction(
          tester,
          find.byKey(const ValueKey<String>('pb_edit_debt_save_btn')),
          isDone: () =>
              f.controller.state.debts
                      .firstWhere((d) => d.id == debtId)
                      .description ==
                  'Renamed Business Advance' ||
              f.controller.state.errorMessage != null,
        );

        debtNow = f.controller.state.debts.firstWhere((d) => d.id == debtId);
        expect(debtNow.notes, isNull);
        expect(find.text('Renamed Business Advance'), findsOneWidget);

        // D. Open History & Void the Non-Cash Settlement -> outstanding returns to 60000
        await tester.tap(find.byKey(ValueKey<String>('pb_debt_more_$debtId')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('History & Details'));
        await tester.pumpAndSettle();
        expect(find.text('Non-Cash'), findsOneWidget);
        expect(find.text('Cash'), findsOneWidget);

        final ncAlloc = f.controller.state.settlementAllocations.firstWhere(
          (a) => a.debtId == debtId && a.allocatedCents == 20000,
        );
        await tester.ensureVisible(
          find.byKey(ValueKey<String>('pb_void_settlement_btn_${ncAlloc.id}')),
        );
        await tester.tap(
          find.byKey(ValueKey<String>('pb_void_settlement_btn_${ncAlloc.id}')),
        );
        await tester.pumpAndSettle();
        await _tapAndSettleAsyncAction(
          tester,
          find.byKey(const ValueKey<String>('pb_void_settlement_confirm_btn')),
          isDone: () =>
              f.controller.state.debts
                      .firstWhere((d) => d.id == debtId)
                      .outstandingCents ==
                  60000 ||
              f.controller.state.errorMessage != null,
        );

        debtNow = f.controller.state.debts.firstWhere((d) => d.id == debtId);
        expect(debtNow.outstandingCents, 60000);
        expect(find.text('Voided'), findsWidgets);

        // Close History sheet
        await tester.tap(find.byTooltip('Close details'));
        await tester.pumpAndSettle();

        // E. Explicit Write-Off moves remaining 600 ETB to Closed records
        await tester.tap(find.byKey(ValueKey<String>('pb_debt_more_$debtId')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Write Off'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_write_off_reason_field')),
          'Forgiven remainder',
        );
        await _tapAndSettleAsyncAction(
          tester,
          find.byKey(const ValueKey<String>('pb_write_off_confirm_btn')),
          isDone: () =>
              f.controller.state.debts
                      .firstWhere((d) => d.id == debtId)
                      .status ==
                  DebtStatus.writtenOff ||
              f.controller.state.errorMessage != null,
        );

        debtNow = f.controller.state.debts.firstWhere((d) => d.id == debtId);
        expect(debtNow.status, DebtStatus.writtenOff);
        expect(debtNow.outstandingCents, 0);
        expect(find.text('Written Off'), findsOneWidget);
        expect(find.textContaining('Closed records'), findsOneWidget);
      },
    );

    testWidgets(
      '6. Unassigned Receivables assigns person cleanly without duplicating accounting entries, and Historical NULL/Foreign records stay Read-only and excluded',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late final String unassignedId;
        await tester.runAsync(() async {
          final u = await f.controller.lendMoney(
            partyId: null,
            sourceAccountId: 'acc-cash',
            amountCents: 20000,
            date: CalendarDate(year: 2026, month: 11, day: 5),
            description: 'Unassigned coffee split',
          );
          unassignedId = u!.id;

          // Seed a historical NULL-currency debt directly via DB
          await f.db.into(f.db.journalEntriesTable).insert(
                JournalEntriesTableCompanion.insert(
                  id: 'je-hist-null-p5',
                  entryType: EntryType.debtIssuance.dbValue,
                  description: 'Legacy pre-currency loan',
                  occurrenceDate: '2025-12-01',
                  createdAt: DateTime.utc(2025, 12, 1),
                ),
              );
          await f.db.into(f.db.postingsTable).insert(
                PostingsTableCompanion.insert(
                  id: 'p-hnp5-1',
                  entryId: 'je-hist-null-p5',
                  accountId: SystemControlAccounts.receivable,
                  amountCents: 75000,
                  direction: 'debit',
                  accountMovementDate: '2025-12-01',
                ),
              );
          await f.db.into(f.db.postingsTable).insert(
                PostingsTableCompanion.insert(
                  id: 'p-hnp5-2',
                  entryId: 'je-hist-null-p5',
                  accountId: SystemControlAccounts.equity,
                  amountCents: 75000,
                  direction: 'credit',
                  accountMovementDate: '2025-12-01',
                ),
              );
          await f.db.into(f.db.debtsTable).insert(
                DebtsTableCompanion.insert(
                  id: 'debt-hist-null-p5',
                  originEntryId: 'je-hist-null-p5',
                  partyId: const Value(null),
                  debtType: 'receivable',
                  principalCents: 75000,
                  outstandingCents: 75000,
                  description: const Value('Legacy USD/Unknown Loan'),
                  sourceType: const Value('opening_balance'),
                  createdAt: DateTime.utc(2025, 12, 1),
                ),
              );
          await f.controller.loadAll();
        });

        final debtCountBefore = f.controller.state.debts.length;
        final entryCountBefore = f.controller.state.journalEntries.length;
        final postingCountBefore = f.controller.state.postings.length;
        final allocCountBefore =
            f.controller.state.settlementAllocations.length;

        await tester.pumpWidget(
          _wrapWorkspace(tester, f.controller, size: const Size(1024, 820)),
        );
        await tester.pumpAndSettle();

        // Check Historical & Non-ETB section is strictly read-only & excluded from ETB 200.00
        expect(
          f.controller.peopleBalancesSummary.grossReceivablesCents,
          20000,
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('pb_nav_historical')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('pb_nav_historical')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Legacy USD/Unknown Loan'), findsOneWidget);
        expect(find.text('Cash Settle'), findsNothing);
        expect(find.text('Non-Cash Settle'), findsNothing);
        expect(find.text('Write Off'), findsNothing);

        // Assign unassigned receivable by creating a new person inline
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('pb_nav_unassigned')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('pb_nav_unassigned')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Unassigned coffee split'), findsOneWidget);

        await tester.tap(find.text('Assign Person'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_assign_new_name_field')),
          'Bereket Tesfaye',
        );
        await _tapAndSettleAsyncAction(
          tester,
          find.byKey(const ValueKey<String>('pb_assign_submit_btn')),
          isDone: () =>
              f.controller.state.debts
                      .firstWhere((d) => d.id == unassignedId)
                      .partyId !=
                  null ||
              f.controller.state.errorMessage != null,
        );

        final assigned =
            f.controller.state.debts.firstWhere((d) => d.id == unassignedId);
        expect(assigned.partyId, isNotNull);
        expect(f.controller.state.debts.length, debtCountBefore);
        expect(f.controller.state.journalEntries.length, entryCountBefore);
        expect(f.controller.state.postings.length, postingCountBefore);
        expect(
          f.controller.state.settlementAllocations.length,
          allocCountBefore,
        );
        expect(find.text('No unassigned receivables'), findsOneWidget);
      },
    );

    testWidgets(
      '7. Stage 1B: Debt UI omits historical debt.notes, searches by description, clears notes on edit, keeps party.notes, and uses calm overdue tone',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late final String partyId;
        late final String debtId;
        await tester.runAsync(() async {
          final marta = await f.controller.createParty(
            name: 'Marta Tadesse',
            notes: 'Trusted supplier contact',
          );
          partyId = marta!.id;
          final d = await f.controller.lendMoney(
            partyId: partyId,
            sourceAccountId: 'acc-cbe',
            amountCents: 45000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            dueDate: CalendarDate(year: 2026, month: 10, day: 10),
            description: 'Printshop equipment deposit',
            notes: 'Historical secret note only',
          );
          debtId = d!.id;
        });

        await tester.pumpWidget(
          _wrapWorkspace(tester, f.controller, size: const Size(1100, 860)),
        );
        await tester.pumpAndSettle();

        // Calm Finance: overdue indicator badges use warning tone, not error.
        final overdueBadges = tester.widgetList<DaywellStatusBadge>(
          find.byWidgetPredicate(
            (w) => w is DaywellStatusBadge && w.label.contains('overdue'),
          ),
        );
        expect(overdueBadges, isNotEmpty);
        for (final badge in overdueBadges) {
          expect(badge.tone, DaywellStatusTone.warning);
        }

        // Open Person Detail: party.notes remains visible, debt.notes does not.
        await tester.tap(
          find.byKey(ValueKey<String>('pb_person_tile_$partyId')).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Trusted supplier contact'), findsOneWidget);
        expect(find.text('Printshop equipment deposit'), findsOneWidget);
        expect(find.text('Historical secret note only'), findsNothing);

        // History & Details also omits debt.notes and redundant ETB Currency row.
        await tester.tap(find.byKey(ValueKey<String>('pb_debt_more_$debtId')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('History & Details'));
        await tester.pumpAndSettle();
        expect(
            find.textContaining('Historical secret note only'), findsNothing);
        expect(find.text('Currency'), findsNothing);
        await tester.tap(find.byTooltip('Close details'));
        await tester.pumpAndSettle();

        // All Records searches by description and does not match debt.notes.
        await tester.tap(
          find.byKey(const ValueKey<String>('pb_nav_allRecords')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_records_search_field')),
          'Historical secret note',
        );
        await tester.pumpAndSettle();
        expect(find.text('Printshop equipment deposit'), findsNothing);

        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_records_search_field')),
          'Printshop equipment',
        );
        await tester.pumpAndSettle();
        expect(find.text('Printshop equipment deposit'), findsOneWidget);

        // Edit Info preserves description and discards historical debt.notes.
        await tester.tap(find.byKey(ValueKey<String>('pb_debt_more_$debtId')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit Info'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('pb_edit_debt_notes_field')),
          findsNothing,
        );
        await _tapAndSettleAsyncAction(
          tester,
          find.byKey(const ValueKey<String>('pb_edit_debt_save_btn')),
          isDone: () =>
              f.controller.state.debts
                      .firstWhere((d) => d.id == debtId)
                      .notes ==
                  null ||
              f.controller.state.errorMessage != null,
        );
        final edited =
            f.controller.state.debts.firstWhere((d) => d.id == debtId);
        expect(edited.description, 'Printshop equipment deposit');
        expect(edited.notes, isNull);
      },
    );

    testWidgets(
      '9. Stage 4.9: Shows plain-language net relationship alongside gross obligations, Settled badge, non-duplicated phone list, and collapsible Financial History opening transaction detail',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late String dawitId;
        late String settledId;
        late String lentDebtId;
        late String repayAllocId;

        await tester.runAsync(() async {
          final dawit = await f.controller.createParty(name: 'Dawit Girma');
          dawitId = dawit!.id;
          final settled = await f.controller.createParty(name: 'Selam Tekle');
          settledId = settled!.id;

          final lent = (await f.controller.lendMoney(
            partyId: dawitId,
            sourceAccountId: 'acc-cbe',
            amountCents: 60000,
            date: CalendarDate(year: 2026, month: 11, day: 2),
            description: 'Camera rental share',
          ))!;
          lentDebtId = lent.id;

          await f.controller.recordDoubleEntrySettlement(
            debt: lent,
            settlementAssetAccountId: 'acc-cbe',
            allocatedCents: 10000,
            settlementDate: '2026-11-05',
            description: 'Partial cash payback',
          );
          repayAllocId = f.controller.state.settlementAllocations
              .firstWhere((a) => a.debtId == lentDebtId)
              .id;

          await f.controller.borrowMoney(
            partyId: dawitId,
            destinationAccountId: 'acc-cash',
            amountCents: 20000,
            date: CalendarDate(year: 2026, month: 11, day: 6),
            description: 'Taxi advance',
          );
        });

        // Wide layout: inspect Dawit (500 owed to me, 200 I owe => Owes you 300.00 ETB)
        await tester.pumpWidget(
          _wrapWorkspace(tester, f.controller, size: const Size(1024, 860)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Owes you 300.00 ETB'), findsWidgets);
        expect(find.text('Settled'), findsWidgets);

        final sidebarScrollable = find
            .descendant(
              of: find.byKey(const ValueKey<String>('pb_wide_sidebar_list')),
              matching: find.byType(Scrollable),
            )
            .first;
        final dawitTileFinder = find.byKey(
          ValueKey<String>('pb_person_tile_$dawitId'),
        );
        if (dawitTileFinder.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            dawitTileFinder,
            150.0,
            scrollable: sidebarScrollable,
          );
        }
        await tester.ensureVisible(dawitTileFinder.first);
        await tester.pumpAndSettle();
        await tester.tap(dawitTileFinder.first);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('pb_person_net_status_badge')),
          findsOneWidget,
        );
        expect(find.text('Owes you 300.00 ETB'), findsWidgets);
        expect(find.text('500.00 ETB'), findsWidgets);
        expect(find.text('200.00 ETB'), findsWidgets);

        // Expand unified Financial History (lent, repayment, borrowed = 3 events)
        final historyCard = find.byKey(
          const ValueKey<String>('pb_person_financial_history_card'),
        );
        await tester.ensureVisible(historyCard);
        await tester.tap(find.text('Financial History (3)'));
        await tester.pumpAndSettle();

        final repayRow = find.byKey(
          ValueKey<String>('pb_history_event_settlement_$repayAllocId'),
        );
        expect(repayRow, findsOneWidget);
        await tester.ensureVisible(repayRow);
        await tester.tap(repayRow);
        await tester.pumpAndSettle();

        // Opens existing FinanceTransactionDetailSheet and returns cleanly to Dawit
        expect(find.text('Transaction information'), findsOneWidget);
        expect(find.text('Accounting details'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey<String>('pb_person_detail_$dawitId')),
          findsOneWidget,
        );

        // Settled person shows Settled status cleanly
        final settledTileFinder = find.byKey(
          ValueKey<String>('pb_person_tile_$settledId'),
        );
        if (settledTileFinder.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            settledTileFinder,
            150.0,
            scrollable: sidebarScrollable,
          );
        }
        await tester.ensureVisible(settledTileFinder.first);
        await tester.pumpAndSettle();
        await tester.tap(settledTileFinder.first);
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey<String>('pb_person_detail_$settledId')),
          findsOneWidget,
        );
        expect(find.text('Settled'), findsWidgets);

        // Return to workspace root before verifying phone root layout
        final backBtn = find.byKey(
          const ValueKey<String>('pb_person_back_btn'),
        );
        await tester.ensureVisible(backBtn);
        await tester.pumpAndSettle();
        await tester.tap(backBtn);
        await tester.pumpAndSettle();

        // Phone layout avoids duplicating Active Balances + Search & Filter lists
        await tester.pumpWidget(
          _wrapWorkspace(tester, f.controller, size: const Size(390, 844)),
        );
        await tester.pumpAndSettle();
        final searchFilterHeader = find.text('Search & Filter People');
        if (searchFilterHeader.evaluate().isEmpty) {
          final phoneScrollable = find
              .descendant(
                of: find.byKey(const ValueKey<String>('pb_phone_layout')),
                matching: find.byType(Scrollable),
              )
              .first;
          await tester.scrollUntilVisible(
            searchFilterHeader,
            150.0,
            scrollable: phoneScrollable,
          );
        }
        expect(find.text('Active Balances by Person'), findsNothing);
        expect(searchFilterHeader, findsOneWidget);
      },
    );

    testWidgets(
      '10. Stage 4.10: Removes duplicate Net (Display) and wide Overview list, distinguishes Cash Repayment vs Non-Cash Settlement, collapses Closed records when active debts exist, shows Add Balance live preview, directional settlement CTA, and handles 320dp at 2.0x text scale',
      (WidgetTester tester) async {
        final f = await _createFixture(tester);
        late String personId;
        late DebtModel activeDebt;
        late String nonCashAllocId;

        await tester.runAsync(() async {
          final p = await f.controller.createParty(name: 'Lidya Assefa');
          personId = p!.id;

          activeDebt = (await f.controller.lendMoney(
            partyId: personId,
            sourceAccountId: 'acc-cbe',
            amountCents: 100000,
            date: CalendarDate(year: 2026, month: 11, day: 1),
            description: 'Active camera lens',
          ))!;
          await f.controller.recordNonCashSettlement(
            debt: activeDebt,
            allocatedCents: 20000,
            settlementDate: '2026-11-04',
            description: 'Offset printing bill',
          );
          nonCashAllocId = f.controller.state.settlementAllocations
              .firstWhere((a) => a.debtId == activeDebt.id)
              .id;

          // A second already-settled debt so Closed records exists alongside active debt
          final closedDebt = (await f.controller.borrowMoney(
            partyId: personId,
            destinationAccountId: 'acc-cash',
            amountCents: 30000,
            date: CalendarDate(year: 2026, month: 10, day: 1),
            description: 'Old taxi loan',
          ))!;
          await f.controller.recordDoubleEntrySettlement(
            debt: closedDebt,
            settlementAssetAccountId: 'acc-cash',
            allocatedCents: 30000,
            settlementDate: '2026-10-10',
            description: 'Repaid taxi loan',
          );
        });

        await tester.pumpWidget(
          _wrapWorkspace(tester, f.controller, size: const Size(1100, 860)),
        );
        await tester.pumpAndSettle();

        // Wide Overview avoids duplicating sidebar PEOPLE DIRECTORY
        expect(find.text('Active Balances by Person'), findsNothing);
        // Compact PersonSummaryTile drops redundant Net (Display) column
        expect(find.text('Net (Display)'), findsNothing);
        expect(find.text('Owes you 800.00 ETB'), findsOneWidget);

        // Live preview in Add Balance sheet reflects direction & user fee
        await tester.tap(
          find.byKey(const ValueKey<String>('pb_add_balance_btn')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_principal_field')),
          '250',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_cash_fee_field')),
          '5',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('pb_add_balance_preview_text')),
          findsOneWidget,
        );
        expect(
          find.text('Lidya Assefa owes you 250.00 ETB · +5.00 ETB your fee'),
          findsOneWidget,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        // Select Lidya: Closed records starts collapsed while active debt exists
        await tester.tap(
          find.byKey(ValueKey<String>('pb_person_tile_$personId')).first,
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('pb_person_closed_records_card')),
          findsOneWidget,
        );
        expect(find.text('Old taxi loan'), findsNothing);

        // Expand Financial History and verify distinct Non-Cash Settlement & Cash Repayment labels
        final historyCard = find.byKey(
          const ValueKey<String>('pb_person_financial_history_card'),
        );
        await tester.ensureVisible(historyCard);
        await tester.tap(find.text('Financial History (4)'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Non-Cash Settlement'), findsOneWidget);
        expect(find.textContaining('Cash Repayment'), findsOneWidget);
        expect(
          find.byKey(
            ValueKey<String>('pb_history_event_settlement_$nonCashAllocId'),
          ),
          findsOneWidget,
        );

        // Cash settlement button states exact direction for receivable
        await tester.ensureVisible(find.text('Cash Settle'));
        await tester.tap(find.text('Cash Settle'));
        await tester.pumpAndSettle();
        expect(find.text('Record Repayment Received'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        // Non-cash settlement sheet shows direction copy and 50% shortcut
        await tester.tap(
          find.byKey(ValueKey<String>('pb_debt_more_${activeDebt.id}')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Non-Cash Settle'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
              'Reduces what Lidya Assefa owes you without moving cash.'),
          findsOneWidget,
        );
        expect(find.text('50%'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        // Narrow 320dp + 2.0x text scale renders cleanly without overflow errors
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1.0;
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 740),
                textScaler: TextScaler.linear(2.0),
              ),
              child: Scaffold(
                body: PeopleBalancesWorkspace(controller: f.controller),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
