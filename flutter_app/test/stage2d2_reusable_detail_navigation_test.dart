import 'dart:async' show unawaited;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/ui/screens/finance/finance_navigation.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/screens/finance/people_balances_workspace.dart';
import 'package:personal_management_app/ui/screens/finance_view.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_transaction_detail_sheet.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_workspace_nav_panel.dart';

import 'support/sqlite_test_helper.dart';

Future<
    ({
      AppDatabase db,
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
    await tester.runAsync(
      () => fixture.db.close().timeout(const Duration(seconds: 10)),
    );
  });
  return fixture;
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group(
      'Stage 2D.2 — Reusable Transaction Detail & Bidirectional People Navigation',
      () {
    testWidgets(
      '1 & 2. FinanceTransactionDetailSheet.show renders directly outside FinanceTransactionsTab, supports live sibling switching, callbacks, and missing entry ID fallback',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester);
        late String personalEntryId;
        late String receivableEntryId;

        await tester.runAsync(() async {
          const rawSms =
              'You have transferred ETB 200.00 to Tomoca Coffee (0911000001) on 12/04/2026 14:00:00. '
              'The service fee is ETB 1.00. Total paid is ETB 201.00. Your transaction number is TB261002D2.';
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
                description: 'Friend coffee (unassigned)',
              ),
            ],
          );
          final approved = fixture.controller.state.smsDrafts
              .firstWhere((d) => d.id == draft.id);
          personalEntryId = approved.allApprovedEntryIds.first;
          receivableEntryId = approved.allApprovedEntryIds.last;
        });

        var smsDraftsTapped = 0;
        String? peoplePartyId;
        String? peopleDebtId;

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.forBrightness(Brightness.light),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ElevatedButton(
                        onPressed: () {
                          unawaited(
                            FinanceTransactionDetailSheet.show(
                              context,
                              controller: fixture.controller,
                              initialEntryId: receivableEntryId,
                              onOpenSmsDrafts: () => smsDraftsTapped += 1,
                              onOpenPeopleBalances: ({partyId, debtId}) {
                                peoplePartyId = partyId;
                                peopleDebtId = debtId;
                              },
                            ),
                          );
                        },
                        child: const Text('Open Valid Detail'),
                      ),
                      ElevatedButton(
                        onPressed: () {
                          unawaited(
                            FinanceTransactionDetailSheet.show(
                              context,
                              controller: fixture.controller,
                              initialEntryId: 'missing-entry-id',
                            ),
                          );
                        },
                        child: const Text('Open Missing Detail'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        // Open missing entry first -> safe fallback banner + Close.
        await tester.tap(find.text('Open Missing Detail'));
        await tester.pumpAndSettle();
        expect(find.text('This transaction is no longer available.'),
            findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        expect(find.text('This transaction is no longer available.'),
            findsNothing);

        // Open valid receivable portion -> check 5 sections + SMS Drafts + sibling switch.
        await tester.tap(find.text('Open Valid Detail'));
        await tester.pumpAndSettle();
        final detailScrollable = find
            .descendant(
              of: find.byType(BottomSheet).last,
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .first;
        expect(find.text('Transaction information'), findsOneWidget);
        expect(find.text('Original payment & split context'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Open in People & Balances'),
          150,
          scrollable: detailScrollable,
        );
        expect(find.text('Open in People & Balances'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Accounting details'),
          150,
          scrollable: detailScrollable,
        );
        expect(find.text('Accounting details'), findsOneWidget);

        // Switch live to personal sibling portion.
        await tester.scrollUntilVisible(
          find.text('My coffee & snack'),
          -150,
          scrollable: detailScrollable,
        );
        await tester.ensureVisible(find.text('My coffee & snack'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('My coffee & snack'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('-121.00 ETB'),
          -150,
          scrollable: detailScrollable,
        );
        expect(find.text('-121.00 ETB'), findsOneWidget);

        // Switch back to receivable portion -> tap Open in People & Balances.
        await tester.scrollUntilVisible(
          find.text('Friend coffee (unassigned)'),
          150,
          scrollable: detailScrollable,
        );
        await tester.ensureVisible(find.text('Friend coffee (unassigned)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Friend coffee (unassigned)'));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Open in People & Balances'),
          150,
          scrollable: detailScrollable,
        );
        await tester.ensureVisible(find.text('Open in People & Balances'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open in People & Balances'));
        await tester.pumpAndSettle();
        expect(peoplePartyId, isNull);
        expect(peopleDebtId, isNotNull);

        // Re-open detail and verify SMS Drafts callback.
        expect(personalEntryId, isNotEmpty);
        await tester.tap(find.text('Open Valid Detail'));
        await tester.pumpAndSettle();
        final reopenedDetailScrollable = find
            .descendant(
              of: find.byType(BottomSheet).last,
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            )
            .first;
        await tester.scrollUntilVisible(
          find.text('SMS Drafts'),
          150,
          scrollable: reopenedDetailScrollable,
        );
        await tester.ensureVisible(find.text('SMS Drafts'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('SMS Drafts'));
        await tester.pumpAndSettle();
        expect(smsDraftsTapped, 1);
      },
    );

    testWidgets(
      '3, 4, 5, 6 & 7. Bidirectional People & Balances navigation opens party + debt sheet, handles unassigned & missing IDs, repeats with nonce, and preserves back navigation',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 860));
        addTearDown(() => unawaited(tester.binding.setSurfaceSize(null)));

        final fixture = await _createFixture(tester);
        await tester.runAsync(() async {
          await fixture.controller.lendMoney(
            partyId: fixture.sara.id,
            sourceAccountId: 'acc-cbe',
            amountCents: 50000,
            date: CalendarDate(year: 2026, month: 11, day: 10),
            description: 'Sara camera loan',
          );
          const rawSms =
              'You have transferred ETB 200.00 to Cafe (0911000002) on 12/04/2026 14:00:00. '
              'The service fee is ETB 1.00. Total paid is ETB 201.00. Your transaction number is TB26100UNASS.';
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
            description: 'Cafe split',
            principalCentsOverride: 20000,
            feeCentsOverride: 100,
            splitAllocations: const [
              SmsSplitAllocationModel(
                id: 'sp-me',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 12100,
                categoryId: 'cat-food',
                description: 'My meal',
                feeAssigned: true,
              ),
              SmsSplitAllocationModel(
                id: 'sp-unass',
                type: SmsSplitAllocationType.receivable,
                amountCents: 8000,
                description: 'Unassigned buddy share',
              ),
            ],
          );
        });

        final shellController = DaywellShellController(
          initialTab: DaywellTabId.finance,
        );
        addTearDown(shellController.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceView(
              controller: fixture.controller,
              shellController: shellController,
              onOpenQuickCapture: () {},
              onOpenMore: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Navigate to All Transactions.
        final txNav = find.byKey(
          FinanceWorkspaceNavPanel.itemKey(FinanceDestination.allTransactions),
        );
        await tester.ensureVisible(txNav);
        await tester.tap(txNav);
        await tester.pumpAndSettle();
        expect(find.byType(FinanceTransactionsTab), findsOneWidget);

        // Tap Sara loan -> Open in People & Balances -> opens Sara + Debt detail sheet.
        await tester.tap(find.textContaining('Sara camera loan').first);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Open in People & Balances'),
          150,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(find.text('Open in People & Balances'));
        await tester.pumpAndSettle();

        expect(find.byType(PeopleBalancesWorkspace), findsOneWidget);
        expect(find.text('Sara camera loan'), findsWidgets);
        expect(find.text('Owed to Me'), findsWidgets);
        expect(find.byTooltip('Close details'), findsOneWidget);

        // Close debt detail sheet -> Sara stays selected in PeopleBalancesWorkspace.
        await tester.tap(find.byTooltip('Close details'));
        await tester.pumpAndSettle();
        expect(find.text('Sara Tadesse'), findsWidgets);

        // Back 1: unwind internal person selection back to directory.
        final back1 = await shellController.handleSystemBack();
        await tester.pumpAndSettle();
        expect(back1, DaywellShellBackOutcome.handledByModule);
        expect(find.byType(PeopleBalancesWorkspace), findsOneWidget);

        // Back 2: pop FinanceDestinationHistory back to All Transactions.
        final back2 = await shellController.handleSystemBack();
        await tester.pumpAndSettle();
        expect(back2, DaywellShellBackOutcome.handledByModule);
        expect(find.byType(FinanceTransactionsTab), findsOneWidget);

        // Repeated identical navigation request for Sara re-opens Sara + debt detail sheet!
        await tester.tap(find.textContaining('Sara camera loan').first);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Open in People & Balances'),
          150,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(find.text('Open in People & Balances'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Close details'), findsOneWidget);
        await tester.tap(find.byTooltip('Close details'));
        await tester.pumpAndSettle();

        // Navigate back to All Transactions, then tap Unassigned receivable -> opens Unassigned + sheet without selecting Sara/Dawit.
        await shellController.handleSystemBack();
        await tester.pumpAndSettle();
        await shellController.handleSystemBack();
        await tester.pumpAndSettle();
        expect(find.byType(FinanceTransactionsTab), findsOneWidget);

        await tester.tap(find.textContaining('Unassigned buddy share').first);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Open in People & Balances'),
          150,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(find.text('Open in People & Balances'));
        await tester.pumpAndSettle();
        expect(find.byType(PeopleBalancesWorkspace), findsOneWidget);
        expect(find.text('Unassigned buddy share'), findsWidgets);
        expect(find.byTooltip('Close details'), findsOneWidget);
        await tester.tap(find.byTooltip('Close details'));
        await tester.pumpAndSettle();

        // Missing/deleted partyId & debtId in PeopleBalancesWorkspace does not crash or select unrelated person.
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: PeopleBalancesWorkspace(
                controller: fixture.controller,
                requestedFocus: (
                  partyId: 'deleted-party',
                  debtId: 'deleted-debt',
                  nonce: 99,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(PeopleBalancesWorkspace), findsOneWidget);
        expect(find.byTooltip('Close details'), findsNothing);
      },
    );
  });
}
