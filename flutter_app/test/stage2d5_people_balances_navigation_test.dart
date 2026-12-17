import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/unified_transaction_presenter.dart';
import 'package:personal_management_app/ui/screens/finance/people_balances_workspace.dart';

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
    tester.view.reset();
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

  group('Stage 2D.5 — Flutter People & Balances History Integration', () {
    testWidgets(
      '1, 2, 3, 4, 8 & 9. Debt detail history opens origin (incl. SMS split), multiple repayments sequentially, non-cash settlement, and write-off via FinanceTransactionDetailSheet, preserving person & history position on Back',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1100, 860);
        tester.view.devicePixelRatio = 1.0;

        final fixture = await _createFixture(tester);
        late DebtModel multiDebt;
        late DebtModel smsDebt;
        late String smsSplitEntryId;
        late String repay1AllocId;
        late String repay2AllocId;
        late String nonCashAllocId;

        await tester.runAsync(() async {
          multiDebt = (await fixture.controller.lendMoney(
            partyId: fixture.sara.id,
            sourceAccountId: 'acc-cbe',
            amountCents: 100000,
            date: CalendarDate(year: 2026, month: 11, day: 1),
            description: 'Camera kit loan',
          ))!;

          await fixture.controller.recordDoubleEntrySettlement(
            debt: multiDebt,
            settlementAssetAccountId: 'acc-cbe',
            allocatedCents: 30000,
            settlementDate: '2026-11-04',
            description: 'First cash repayment',
          );
          final afterRepay1 = fixture.controller.state.debts
              .firstWhere((d) => d.id == multiDebt.id);

          await fixture.controller.recordNonCashSettlement(
            debt: afterRepay1,
            allocatedCents: 20000,
            settlementDate: '2026-11-06',
            description: 'Offset groceries receipt',
          );
          final afterNonCash = fixture.controller.state.debts
              .firstWhere((d) => d.id == multiDebt.id);

          await fixture.controller.recordDoubleEntrySettlement(
            debt: afterNonCash,
            settlementAssetAccountId: 'acc-telebirr',
            allocatedCents: 10000,
            settlementDate: '2026-11-08',
            description: 'Second cash repayment',
          );

          await fixture.controller.writeOffDebt(
            debtId: multiDebt.id,
            reason: 'Agreed partial forgiveness',
            date: CalendarDate(year: 2026, month: 11, day: 10),
          );

          final allocs = fixture.controller.state.settlementAllocations
              .where((a) => a.debtId == multiDebt.id)
              .toList();
          repay1AllocId =
              allocs.firstWhere((a) => a.settlementDate == '2026-11-04').id;
          nonCashAllocId =
              allocs.firstWhere((a) => a.settlementDate == '2026-11-06').id;
          repay2AllocId =
              allocs.firstWhere((a) => a.settlementDate == '2026-11-08').id;

          // Also create an SMS split receivable for Dawit to test SMS/split preservation
          const splitSms =
              'You have transferred ETB 200.00 to Tomoca Coffee (0911000001) on 12/11/2026 14:00:00. '
              'Your transaction number is TB2D5SPLIT.';
          final imported = await fixture.controller.importSmsMessages(
            rawMessages: [splitSms],
            providerHint: SmsProvider.telebirr,
            receivedAtUtc: DateTime.utc(2026, 11, 12, 14, 0),
          );
          final draft = imported!.importedDrafts.first;
          await fixture.controller.approveSmsDraft(
            draftId: draft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: 'acc-telebirr',
            occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
            description: 'Tomoca split',
            principalCentsOverride: 20000,
            feeCentsOverride: 0,
            splitAllocations: [
              const SmsSplitAllocationModel(
                id: 'sp-1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 12000,
                categoryId: 'cat-food',
                description: 'My coffee',
              ),
              SmsSplitAllocationModel(
                id: 'sp-2',
                type: SmsSplitAllocationType.receivable,
                amountCents: 8000,
                partyId: fixture.dawit.id,
                description: 'Dawit coffee share',
              ),
            ],
          );
          smsDebt = fixture.controller.state.debts.firstWhere(
            (d) => d.partyId == fixture.dawit.id && d.sourceType == 'sms_split',
          );
          smsSplitEntryId = smsDebt.originEntryId;
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.forBrightness(Brightness.light),
            home: Scaffold(
              body: PeopleBalancesWorkspace(controller: fixture.controller),
            ),
          ),
        );
        await tester.pumpAndSettle();

        Future<void> tapSidebarPerson(String partyId) async {
          final sidebarScrollable = find
              .descendant(
                of: find.byKey(const ValueKey<String>('pb_wide_sidebar_list')),
                matching: find.byType(Scrollable),
              )
              .first;
          final tileFinder = find.byKey(
            ValueKey<String>('pb_person_tile_$partyId'),
          );
          if (tileFinder.evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              tileFinder,
              150.0,
              scrollable: sidebarScrollable,
            );
          }
          await tester.ensureVisible(tileFinder.first);
          await tester.pumpAndSettle();
          await tester.tap(tileFinder.first);
          await tester.pumpAndSettle();
        }

        // Select Sara in People & Balances and open Camera kit loan history sheet
        await tapSidebarPerson(fixture.sara.id);
        expect(
          find.byKey(ValueKey<String>('pb_person_detail_${fixture.sara.id}')),
          findsOneWidget,
        );

        await tester.ensureVisible(find.text('Camera kit loan'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Camera kit loan'));
        await tester.pumpAndSettle();

        final originFinder =
            find.byKey(ValueKey<String>('pb_origin_entry_${multiDebt.id}'));
        final writeOffFinder =
            find.byKey(ValueKey<String>('pb_writeoff_entry_${multiDebt.id}'));
        expect(originFinder, findsOneWidget);
        expect(writeOffFinder, findsOneWidget);
        // Zero raw internal entry IDs exposed in the debt history sheet
        expect(find.textContaining(multiDebt.originEntryId), findsNothing);

        // 1. Inspect Original transaction -> verify detail, Close -> still in Sara's debt history sheet
        await tester.ensureVisible(originFinder);
        await tester.pumpAndSettle();
        await tester.tap(originFinder);
        await tester.pumpAndSettle();
        expect(find.text('Transaction information'), findsOneWidget);
        expect(find.text('-1,000.00 ETB'), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Settlement & Repayment History'), findsOneWidget);

        // 4. Inspect Write-off -> verify distinct write-off transaction, Close -> returns to history sheet
        await tester.ensureVisible(writeOffFinder);
        await tester.pumpAndSettle();
        await tester.tap(writeOffFinder);
        await tester.pumpAndSettle();
        expect(find.text('Debt Write-Off'), findsWidgets);
        expect(find.textContaining('Agreed partial forgiveness'), findsWidgets);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Settlement & Repayment History'), findsOneWidget);

        // 2 & 8. Sequentially inspect Second cash repayment, Non-Cash settlement, and First cash repayment
        final repay2Btn = find.byKey(
          ValueKey<String>('pb_inspect_settlement_btn_$repay2AllocId'),
        );
        await tester.scrollUntilVisible(
          repay2Btn,
          150,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(repay2Btn);
        await tester.pumpAndSettle();
        expect(find.text('Second cash repayment'), findsWidgets);
        expect(find.text('+100.00 ETB'), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        final nonCashBtn = find.byKey(
          ValueKey<String>('pb_inspect_settlement_btn_$nonCashAllocId'),
        );
        await tester.scrollUntilVisible(
          nonCashBtn,
          150,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(nonCashBtn);
        await tester.pumpAndSettle();
        expect(find.text('Non-Cash Settlement'), findsWidgets);
        expect(find.text('Offset groceries receipt'), findsWidgets);
        expect(
          find.descendant(
            of: find.byType(BottomSheet).last,
            matching: find.text('200.00 ETB'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        final repay1Btn = find.byKey(
          ValueKey<String>('pb_inspect_settlement_btn_$repay1AllocId'),
        );
        await tester.scrollUntilVisible(
          repay1Btn,
          150,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(repay1Btn);
        await tester.pumpAndSettle();
        expect(find.text('First cash repayment'), findsWidgets);
        expect(find.text('+300.00 ETB'), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        // Dismiss debt history sheet -> Sara remains selected inside People & Balances
        await tester.tap(find.byTooltip('Close details'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey<String>('pb_person_detail_${fixture.sara.id}')),
          findsOneWidget,
        );

        // Now select Dawit and verify SMS split debt preserves Original SMS & sibling portion context
        await tapSidebarPerson(fixture.dawit.id);
        await tester.ensureVisible(find.text('Dawit coffee share'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dawit coffee share'));
        await tester.pumpAndSettle();
        final dawitOriginFinder =
            find.byKey(ValueKey<String>('pb_origin_entry_${smsDebt.id}'));
        await tester.ensureVisible(dawitOriginFinder);
        await tester.pumpAndSettle();
        await tester.tap(dawitOriginFinder);
        await tester.pumpAndSettle();
        expect(find.text('Original payment & split context'), findsOneWidget);
        expect(find.text('My coffee'), findsWidgets);
        expect(find.textContaining(smsSplitEntryId), findsNothing);
      },
    );

    testWidgets(
      '5, 6, 7, 9, 10 & 11. Corrected-entry lineage, missing/debt-only fallbacks, repeated/stale PeopleBalancesFocusRequest, and unassigned/historical visibility preserve accounting unchanged',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1100, 860);
        tester.view.devicePixelRatio = 1.0;

        final fixture = await _createFixture(tester);
        late DebtModel debtOnly;
        late DebtModel orphanedDebt;
        late DebtModel unassignedDebt;
        late DebtModel usdHistoricalDebt;
        late String missingAllocId;

        await tester.runAsync(() async {
          unassignedDebt = (await fixture.controller.recordOpeningDebt(
            debtType: DebtType.receivable,
            partyId: null,
            principalCents: 15000,
            date: CalendarDate(year: 2026, month: 11, day: 2),
            description: 'Unassigned cab advance',
          ))!;

          // Insert a debt-only historical record with empty originEntryId and a non-ETB USD record
          await fixture.db.into(fixture.db.journalEntriesTable).insert(
                JournalEntriesTableCompanion.insert(
                  id: 'je-usd-2d5',
                  entryType: EntryType.debtIssuance.dbValue,
                  description: 'Legacy USD loan',
                  occurrenceDate: '2026-01-10',
                  createdAt: DateTime.utc(2026, 1, 10, 8),
                ),
              );
          await fixture.db.into(fixture.db.accountsTable).insert(
                AccountsTableCompanion.insert(
                  id: 'acc-usd-2d5',
                  name: 'Legacy USD Cash',
                  type: 'asset',
                  subType: const Value('cash'),
                  currencyCode: const Value('USD'),
                  openingBalanceCents: const Value(50000),
                  createdAt: DateTime.utc(2026, 1, 1, 8),
                ),
              );
          await fixture.db.into(fixture.db.postingsTable).insert(
                PostingsTableCompanion.insert(
                  id: 'p-usd-1',
                  entryId: 'je-usd-2d5',
                  accountId: SystemControlAccounts.receivable,
                  amountCents: 10000,
                  direction: 'debit',
                  accountMovementDate: '2026-01-10',
                ),
              );
          await fixture.db.into(fixture.db.postingsTable).insert(
                PostingsTableCompanion.insert(
                  id: 'p-usd-2',
                  entryId: 'je-usd-2d5',
                  accountId: 'acc-usd-2d5',
                  amountCents: 10000,
                  direction: 'credit',
                  accountMovementDate: '2026-01-10',
                ),
              );
          await fixture.db.into(fixture.db.debtsTable).insert(
                DebtsTableCompanion.insert(
                  id: 'debt-usd-2d5',
                  originEntryId: 'je-usd-2d5',
                  partyId: Value(fixture.dawit.id),
                  debtType: DebtType.receivable.name,
                  principalCents: 10000,
                  outstandingCents: 10000,
                  currencyCode: const Value('USD'),
                  description: const Value('Legacy USD balance'),
                  sourceType: const Value('manual'),
                  createdAt: DateTime.utc(2026, 1, 10, 8),
                ),
              );

          // Insert a debt-only record (empty originEntryId) & an orphaned-ref debt
          await fixture.db.customStatement('PRAGMA foreign_keys = OFF;');
          try {
            await fixture.db.into(fixture.db.debtsTable).insert(
                  DebtsTableCompanion.insert(
                    id: 'debt-only-2d5',
                    originEntryId: '',
                    partyId: Value(fixture.sara.id),
                    debtType: DebtType.receivable.name,
                    principalCents: 9000,
                    outstandingCents: 0,
                    currencyCode: const Value('ETB'),
                    description: const Value('Notebook debt-only'),
                    sourceType: const Value('opening_balance'),
                    status: Value(DebtStatus.writtenOff.name),
                    createdAt: DateTime.utc(2026, 10, 1, 8),
                  ),
                );

            await fixture.db.into(fixture.db.debtsTable).insert(
                  DebtsTableCompanion.insert(
                    id: 'debt-orphan-2d5',
                    originEntryId: 'je-missing-origin-2d5',
                    partyId: Value(fixture.sara.id),
                    debtType: DebtType.payable.name,
                    principalCents: 25000,
                    outstandingCents: 10000,
                    currencyCode: const Value('ETB'),
                    description: const Value('Orphaned debt record'),
                    sourceType: const Value('manual'),
                    status: Value(DebtStatus.writtenOff.name),
                    writeOffEntryId: const Value('je-missing-wo-2d5'),
                    createdAt: DateTime.utc(2026, 10, 2, 8),
                  ),
                );
            missingAllocId = 'alloc-missing-2d5';
            await fixture.db.into(fixture.db.settlementAllocationsTable).insert(
                  SettlementAllocationsTableCompanion.insert(
                    id: missingAllocId,
                    settlementEntryId: 'je-missing-settle-2d5',
                    debtId: 'debt-orphan-2d5',
                    allocatedCents: 15000,
                    settlementDate: '2026-10-05',
                  ),
                );
          } finally {
            await fixture.db.customStatement('PRAGMA foreign_keys = ON;');
          }

          await fixture.controller.loadAll();
          debtOnly = fixture.controller.state.debts
              .firstWhere((d) => d.id == 'debt-only-2d5');
          orphanedDebt = fixture.controller.state.debts
              .firstWhere((d) => d.id == 'debt-orphan-2d5');
          usdHistoricalDebt = fixture.controller.state.debts
              .firstWhere((d) => d.id == 'debt-usd-2d5');
        });

        // 5. Domain lineage resolution check across origin, settlement, and write-off
        final origBuilt = DoubleEntryEngine.buildLendMoney(
          entryId: 'je-lin-orig-v1',
          debtId: 'debt-lin',
          partyId: fixture.sara.id,
          receivableAccountId: SystemControlAccounts.receivable,
          sourceAssetAccountId: 'acc-cbe',
          amountCents: 50000,
          date: '2026-11-01',
          description: 'Original loan',
        );
        final origEntry = origBuilt['entry'] as JournalEntryModel;
        final origPostings = origBuilt['postings'] as List<PostingModel>;
        final linDebt = origBuilt['debt'] as DebtModel;

        final origEntryVoided = JournalEntryModel(
          id: origEntry.id,
          entryType: origEntry.entryType,
          description: origEntry.description,
          occurrenceDate: origEntry.occurrenceDate,
          isVoided: true,
          voidReason: 'Replaced',
        );
        final origReplacement = JournalEntryModel(
          id: 'je-lin-orig-v2',
          entryType: origEntry.entryType,
          description: 'Corrected camera loan',
          occurrenceDate: origEntry.occurrenceDate,
          correctedFromEntryId: origEntry.id,
        );
        final origReplacementPostings = origPostings
            .map(
              (p) => p.copyWith(
                id: '${p.id}-v2',
                entryId: origReplacement.id,
              ),
            )
            .toList();

        final settleV1 = JournalEntryModel(
          id: 'je-lin-settle-v1',
          entryType: EntryType.settlement,
          description: 'Repayment v1',
          occurrenceDate: '2026-11-05',
          isVoided: true,
          voidReason: 'Corrected',
        );
        final settleV2 = JournalEntryModel(
          id: 'je-lin-settle-v2',
          entryType: EntryType.settlement,
          description: 'Corrected repayment v2',
          occurrenceDate: '2026-11-05',
          correctedFromEntryId: 'je-lin-settle-v1',
        );
        final settlePostings = [
          PostingModel(
            id: 'p-s-1',
            entryId: 'je-lin-settle-v2',
            accountId: 'acc-cbe',
            amountCents: 20000,
            direction: PostingDirection.debit,
            accountMovementDate: '2026-11-05',
          ),
          PostingModel(
            id: 'p-s-2',
            entryId: 'je-lin-settle-v2',
            accountId: SystemControlAccounts.receivable,
            amountCents: 20000,
            direction: PostingDirection.credit,
            accountMovementDate: '2026-11-05',
          ),
        ];

        final woV1 = JournalEntryModel(
          id: 'je-lin-wo-v1',
          entryType: EntryType.writeOff,
          description: 'Write-off v1',
          occurrenceDate: '2026-11-08',
          isVoided: true,
          voidReason: 'Clarified',
        );
        final woV2 = JournalEntryModel(
          id: 'je-lin-wo-v2',
          entryType: EntryType.writeOff,
          description: 'Clarified write-off v2',
          occurrenceDate: '2026-11-08',
          correctedFromEntryId: 'je-lin-wo-v1',
        );
        final woPostings = [
          PostingModel(
            id: 'p-w-1',
            entryId: 'je-lin-wo-v2',
            accountId: SystemControlAccounts.expense,
            amountCents: 30000,
            direction: PostingDirection.debit,
            accountMovementDate: '2026-11-08',
          ),
          PostingModel(
            id: 'p-w-2',
            entryId: 'je-lin-wo-v2',
            accountId: SystemControlAccounts.receivable,
            amountCents: 30000,
            direction: PostingDirection.credit,
            accountMovementDate: '2026-11-08',
          ),
        ];

        final linDebtWithRefs = DebtModel(
          id: linDebt.id,
          originEntryId: origEntry.id,
          partyId: linDebt.partyId,
          debtType: linDebt.debtType,
          principalCents: linDebt.principalCents,
          outstandingCents: 0,
          currencyCode: 'ETB',
          status: DebtStatus.writtenOff,
          writeOffEntryId: 'je-lin-wo-v1',
        );
        final linAlloc = SettlementAllocationModel(
          id: 'alloc-lin-1',
          settlementEntryId: 'je-lin-settle-v1',
          debtId: linDebt.id,
          allocatedCents: 20000,
          settlementDate: '2026-11-05',
        );

        final lineageRes =
            UnifiedTransactionPresenter.resolveDebtHistoryTransactions(
          debt: linDebtWithRefs,
          accounts: fixture.controller.state.accounts,
          entries: [
            origEntryVoided,
            origReplacement,
            settleV1,
            settleV2,
            woV1,
            woV2,
          ],
          postings: [
            ...origPostings,
            ...origReplacementPostings,
            ...settlePostings,
            ...woPostings,
          ],
          categories: fixture.controller.state.categories,
          parties: fixture.controller.state.parties,
          debts: [linDebtWithRefs],
          allocations: [linAlloc],
        );

        expect(lineageRes.origin.resolvedEntryId, 'je-lin-orig-v2');
        expect(lineageRes.origin.wasCorrected, isTrue);
        expect(
            lineageRes.settlements.first.resolvedEntryId, 'je-lin-settle-v2');
        expect(lineageRes.settlements.first.wasCorrected, isTrue);
        expect(lineageRes.writeOff?.resolvedEntryId, 'je-lin-wo-v2');
        expect(lineageRes.writeOff?.wasCorrected, isTrue);

        final outstandingBefore = {
          for (final d in fixture.controller.state.debts)
            d.id: d.outstandingCents,
        };

        // Focus request targeting Sara + debt-only record opens sheet cleanly
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.forBrightness(Brightness.light),
            home: Scaffold(
              body: PeopleBalancesWorkspace(
                controller: fixture.controller,
                requestedFocus: (
                  partyId: fixture.sara.id,
                  debtId: debtOnly.id,
                  nonce: 1,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Debt-only record — no linked ledger transaction.'),
          findsOneWidget,
        );
        expect(
          find.text('Write-off recorded without a linked ledger transaction.'),
          findsOneWidget,
        );
        expect(find.text('Inspect transaction'), findsNothing);
        await tester.tap(find.byTooltip('Close details'));
        await tester.pumpAndSettle();

        // Repeated identical PeopleBalancesFocusRequest with new nonce re-opens orphaned debt safely;
        // missing refs render calm unavailable messages with no Inspect button.
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.forBrightness(Brightness.light),
            home: Scaffold(
              body: PeopleBalancesWorkspace(
                controller: fixture.controller,
                requestedFocus: (
                  partyId: fixture.sara.id,
                  debtId: orphanedDebt.id,
                  nonce: 2,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Original ledger transaction is unavailable.'),
          findsOneWidget,
        );
        expect(
          find.text('Write-off ledger transaction is unavailable.'),
          findsOneWidget,
        );
        expect(
          find.byKey(
              ValueKey<String>('pb_settlement_unavailable_$missingAllocId')),
          findsOneWidget,
        );
        expect(find.text('Inspect transaction'), findsNothing);
        await tester.tap(find.byTooltip('Close details'));
        await tester.pumpAndSettle();

        // Stale focus request falls back safely without crashing or opening wrong sheet
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.forBrightness(Brightness.light),
            home: Scaffold(
              body: PeopleBalancesWorkspace(
                controller: fixture.controller,
                requestedFocus: (
                  partyId: 'party-deleted',
                  debtId: 'debt-deleted',
                  nonce: 3,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Settlement & Repayment History'), findsNothing);

        // Unassigned & Historical non-ETB records remain visible and inspectable
        final unassignedNav =
            find.byKey(const ValueKey<String>('pb_nav_unassigned'));
        await tester.ensureVisible(unassignedNav);
        await tester.pumpAndSettle();
        await tester.tap(unassignedNav);
        await tester.pumpAndSettle();
        expect(find.text(unassignedDebt.description!), findsOneWidget);

        final historicalNav =
            find.byKey(const ValueKey<String>('pb_nav_historical'));
        await tester.ensureVisible(historicalNav);
        await tester.pumpAndSettle();
        await tester.tap(historicalNav);
        await tester.pumpAndSettle();
        expect(find.text(usdHistoricalDebt.description!), findsOneWidget);

        // Debt balances remain completely unchanged by inspecting history
        for (final d in fixture.controller.state.debts) {
          expect(d.outstandingCents, outstandingBefore[d.id]);
        }
      },
    );
  });
}
