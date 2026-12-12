import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/services/export/finance_export_service.dart';
import 'package:personal_management_app/ui/screens/finance/people_balances_workspace.dart';
// ignore: depend_on_referenced_packages
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  Future<
      ({
        AppDatabase db,
        DriftFinanceRepository repo,
        AccountModel bank,
        PartyModel party,
      })> createFixture() async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.ensureInitialized();
    final repo = DriftFinanceRepository(db);
    final bank = AccountModel(
      id: 'acc-bank',
      name: 'CBE Bank',
      type: AccountType.asset,
      subType: AccountSubType.bank,
      openingBalanceCents: 1000000,
      openingBalanceDate: '2026-11-01',
    );
    await repo.completeFinanceSetup([bank]);
    final party = PartyModel(id: 'party-abebe', name: 'Abebe');
    await repo.createParty(party);
    return (db: db, repo: repo, bank: bank, party: party);
  }

  Future<DebtModel> insertReceivable(
    DriftFinanceRepository repo, {
    required String entryId,
    required String debtId,
    required String partyId,
    required String sourceAccountId,
    required int amountCents,
    String description = 'Emergency loan',
  }) async {
    final built = DoubleEntryEngine.buildLendMoney(
      entryId: entryId,
      debtId: debtId,
      partyId: partyId,
      receivableAccountId: SystemControlAccounts.receivable,
      sourceAssetAccountId: sourceAccountId,
      amountCents: amountCents,
      date: '2026-11-02',
      description: description,
    );
    return repo.recordDebtWithEntry(
      entry: built['entry'] as JournalEntryModel,
      postings: built['postings'] as List<PostingModel>,
      debt: built['debt'] as DebtModel,
    );
  }

  group('Stage P2.1 — Preserve manual debt descriptions', () {
    test(
      'buildLendMoney copies trimmed description to DebtModel while preserving entry description and posting note',
      () {
        final built = DoubleEntryEngine.buildLendMoney(
          entryId: 'entry-lend-1',
          debtId: 'debt-lend-1',
          partyId: 'party-1',
          receivableAccountId: SystemControlAccounts.receivable,
          sourceAssetAccountId: 'acc-bank',
          amountCents: 50000,
          date: '2026-11-02',
          description: '  Laptop repair advance  ',
          note: '  Via Telebirr  ',
        );
        final entry = built['entry'] as JournalEntryModel;
        final postings = built['postings'] as List<PostingModel>;
        final debt = built['debt'] as DebtModel;

        expect(debt.debtType, DebtType.receivable);
        expect(debt.description, 'Laptop repair advance');
        expect(entry.description, '  Laptop repair advance  ');
        expect(postings.every((p) => p.note == 'Via Telebirr'), isTrue);
      },
    );

    test(
      'buildBorrowMoney copies trimmed description to DebtModel while preserving entry description and posting note',
      () {
        final built = DoubleEntryEngine.buildBorrowMoney(
          entryId: 'entry-borrow-1',
          debtId: 'debt-borrow-1',
          partyId: 'party-1',
          destAssetAccountId: 'acc-bank',
          payableAccountId: SystemControlAccounts.payable,
          amountCents: 75000,
          date: '2026-11-02',
          description: '  Rent bridge loan  ',
          note: '  Repay next Friday  ',
        );
        final entry = built['entry'] as JournalEntryModel;
        final postings = built['postings'] as List<PostingModel>;
        final debt = built['debt'] as DebtModel;

        expect(debt.debtType, DebtType.payable);
        expect(debt.description, 'Rent bridge loan');
        expect(entry.description, '  Rent bridge loan  ');
        expect(postings.every((p) => p.note == 'Repay next Friday'), isTrue);
      },
    );

    test(
      'empty and whitespace-only descriptions normalize to null on DebtModel',
      () {
        final lendEmpty = DoubleEntryEngine.buildLendMoney(
          entryId: 'entry-lend-empty',
          debtId: 'debt-lend-empty',
          partyId: 'party-1',
          receivableAccountId: SystemControlAccounts.receivable,
          sourceAssetAccountId: 'acc-bank',
          amountCents: 10000,
          date: '2026-11-02',
          description: '',
        );
        final borrowBlank = DoubleEntryEngine.buildBorrowMoney(
          entryId: 'entry-borrow-blank',
          debtId: 'debt-borrow-blank',
          partyId: 'party-1',
          destAssetAccountId: 'acc-bank',
          payableAccountId: SystemControlAccounts.payable,
          amountCents: 10000,
          date: '2026-11-02',
          description: '   \t\n  ',
        );

        expect((lendEmpty['debt'] as DebtModel).description, isNull);
        expect((borrowBlank['debt'] as DebtModel).description, isNull);
      },
    );

    test(
      'manual lend and borrow descriptions persist through DriftFinanceRepository',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final lend = DoubleEntryEngine.buildLendMoney(
          entryId: 'entry-lend-persist',
          debtId: 'debt-lend-persist',
          partyId: f.party.id,
          receivableAccountId: SystemControlAccounts.receivable,
          sourceAssetAccountId: f.bank.id,
          amountCents: 30000,
          date: '2026-11-02',
          description: 'Taxi fare loan',
        );
        final borrow = DoubleEntryEngine.buildBorrowMoney(
          entryId: 'entry-borrow-persist',
          debtId: 'debt-borrow-persist',
          partyId: f.party.id,
          destAssetAccountId: f.bank.id,
          payableAccountId: SystemControlAccounts.payable,
          amountCents: 45000,
          date: '2026-11-02',
          description: 'Supplier invoice balance',
        );

        await f.repo.recordDebtWithEntry(
          entry: lend['entry'] as JournalEntryModel,
          postings: lend['postings'] as List<PostingModel>,
          debt: lend['debt'] as DebtModel,
        );
        await f.repo.recordDebtWithEntry(
          entry: borrow['entry'] as JournalEntryModel,
          postings: borrow['postings'] as List<PostingModel>,
          debt: borrow['debt'] as DebtModel,
        );

        final debts = await f.repo.getDebts();
        final savedLend = debts.firstWhere((d) => d.id == 'debt-lend-persist');
        final savedBorrow =
            debts.firstWhere((d) => d.id == 'debt-borrow-persist');

        expect(savedLend.description, 'Taxi fare loan');
        expect(savedBorrow.description, 'Supplier invoice balance');
      },
    );
  });

  group('Stage P2.2 — Harden recordSettlement against stale debt snapshots',
      () {
    test(
      'rejects second settlement from the same stale snapshot that would over-settle and rolls back atomically',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final originalSnapshot = await insertReceivable(
          f.repo,
          entryId: 'entry-origin-1',
          debtId: 'debt-1',
          partyId: f.party.id,
          sourceAccountId: f.bank.id,
          amountCents: 100000,
        );

        // Build two 600 ETB settlements from the same stale 1,000 ETB snapshot.
        final first = DoubleEntryEngine.buildDebtSettlement(
          settlementEntryId: 'entry-settle-1',
          debt: originalSnapshot,
          settlementAssetAccountId: f.bank.id,
          debtAccountId: SystemControlAccounts.receivable,
          allocatedPrincipalCents: 60000,
          settlementDate: '2026-11-03',
          description: 'Settlement 1',
        );
        final secondStale = DoubleEntryEngine.buildDebtSettlement(
          settlementEntryId: 'entry-settle-2',
          debt: originalSnapshot,
          settlementAssetAccountId: f.bank.id,
          debtAccountId: SystemControlAccounts.receivable,
          allocatedPrincipalCents: 60000,
          settlementDate: '2026-11-04',
          description: 'Settlement 2 (stale)',
        );

        await f.repo.recordSettlement(
          allocation: first['allocation'] as SettlementAllocationModel,
          settlementEntry: first['entry'] as JournalEntryModel,
          settlementPostings: first['postings'] as List<PostingModel>,
          updatedDebt: first['updatedDebt'] as DebtModel,
        );

        final entryCountBefore = (await f.repo.getJournalEntries()).length;
        final postingCountBefore = (await f.repo.getPostings()).length;

        await expectLater(
          f.repo.recordSettlement(
            allocation: secondStale['allocation'] as SettlementAllocationModel,
            settlementEntry: secondStale['entry'] as JournalEntryModel,
            settlementPostings: secondStale['postings'] as List<PostingModel>,
            updatedDebt: secondStale['updatedDebt'] as DebtModel,
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        final liveDebt = (await f.repo.getDebts()).single;
        final allocations = await f.repo.getSettlementAllocations();
        expect(liveDebt.outstandingCents, 40000);
        expect(liveDebt.status, DebtStatus.active);
        expect(allocations.length, 1);
        expect((await f.repo.getJournalEntries()).length, entryCountBefore);
        expect((await f.repo.getPostings()).length, postingCountBefore);

        final audit = await f.repo.auditDebtControlBalances();
        expect(audit.isTierABalanced, isTrue);
      },
    );

    test(
      'recomputes remaining balance from live allocations instead of overwriting with stale updatedDebt snapshot',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final originalSnapshot = await insertReceivable(
          f.repo,
          entryId: 'entry-origin-2',
          debtId: 'debt-2',
          partyId: f.party.id,
          sourceAccountId: f.bank.id,
          amountCents: 100000,
        );

        // Both partial settlements carry stale updatedDebt.outstandingCents = 60000.
        final first = DoubleEntryEngine.buildDebtSettlement(
          settlementEntryId: 'entry-settle-2a',
          debt: originalSnapshot,
          settlementAssetAccountId: f.bank.id,
          debtAccountId: SystemControlAccounts.receivable,
          allocatedPrincipalCents: 40000,
          settlementDate: '2026-11-03',
          description: 'Partial 1',
        );
        final second = DoubleEntryEngine.buildDebtSettlement(
          settlementEntryId: 'entry-settle-2b',
          debt: originalSnapshot,
          settlementAssetAccountId: f.bank.id,
          debtAccountId: SystemControlAccounts.receivable,
          allocatedPrincipalCents: 40000,
          settlementDate: '2026-11-04',
          description: 'Partial 2',
        );

        await f.repo.recordSettlement(
          allocation: first['allocation'] as SettlementAllocationModel,
          settlementEntry: first['entry'] as JournalEntryModel,
          settlementPostings: first['postings'] as List<PostingModel>,
          updatedDebt: first['updatedDebt'] as DebtModel,
        );
        await f.repo.recordSettlement(
          allocation: second['allocation'] as SettlementAllocationModel,
          settlementEntry: second['entry'] as JournalEntryModel,
          settlementPostings: second['postings'] as List<PostingModel>,
          updatedDebt: second['updatedDebt'] as DebtModel,
        );

        final liveDebt = (await f.repo.getDebts()).single;
        expect(liveDebt.outstandingCents, 20000);
        expect(liveDebt.status, DebtStatus.active);
        expect((await f.repo.getSettlementAllocations()).length, 2);
        expect(
          (await f.repo.auditDebtControlBalances()).isTierABalanced,
          isTrue,
        );
      },
    );

    test(
      'serializes concurrent stale-snapshot settlement calls so only one can succeed',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final originalSnapshot = await insertReceivable(
          f.repo,
          entryId: 'entry-origin-3',
          debtId: 'debt-3',
          partyId: f.party.id,
          sourceAccountId: f.bank.id,
          amountCents: 100000,
        );

        final attemptA = DoubleEntryEngine.buildDebtSettlement(
          settlementEntryId: 'entry-settle-3a',
          debt: originalSnapshot,
          settlementAssetAccountId: f.bank.id,
          debtAccountId: SystemControlAccounts.receivable,
          allocatedPrincipalCents: 70000,
          settlementDate: '2026-11-03',
          description: 'Concurrent A',
        );
        final attemptB = DoubleEntryEngine.buildDebtSettlement(
          settlementEntryId: 'entry-settle-3b',
          debt: originalSnapshot,
          settlementAssetAccountId: f.bank.id,
          debtAccountId: SystemControlAccounts.receivable,
          allocatedPrincipalCents: 70000,
          settlementDate: '2026-11-03',
          description: 'Concurrent B',
        );

        var successes = 0;
        var failures = 0;
        await Future.wait([
          f.repo
              .recordSettlement(
                allocation: attemptA['allocation'] as SettlementAllocationModel,
                settlementEntry: attemptA['entry'] as JournalEntryModel,
                settlementPostings: attemptA['postings'] as List<PostingModel>,
                updatedDebt: attemptA['updatedDebt'] as DebtModel,
              )
              .then<void>((_) => successes++)
              .catchError((Object _) {
            failures++;
          }),
          f.repo
              .recordSettlement(
                allocation: attemptB['allocation'] as SettlementAllocationModel,
                settlementEntry: attemptB['entry'] as JournalEntryModel,
                settlementPostings: attemptB['postings'] as List<PostingModel>,
                updatedDebt: attemptB['updatedDebt'] as DebtModel,
              )
              .then<void>((_) => successes++)
              .catchError((Object _) {
            failures++;
          }),
        ]);

        expect(successes, 1);
        expect(failures, 1);
        final liveDebt = (await f.repo.getDebts()).single;
        expect(liveDebt.outstandingCents, 30000);
        expect(liveDebt.status, DebtStatus.active);
        expect(
          (await f.repo.auditDebtControlBalances()).isTierABalanced,
          isTrue,
        );
      },
    );

    test(
      'rejects settlement for missing, already-settled, voided, and written-off debts',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        // Missing debt
        final ghostDebt = DebtModel(
          id: 'debt-missing',
          originEntryId: 'entry-missing',
          partyId: f.party.id,
          debtType: DebtType.receivable,
          principalCents: 10000,
          outstandingCents: 10000,
          status: DebtStatus.active,
        );
        final ghostSettle = DoubleEntryEngine.buildDebtSettlement(
          settlementEntryId: 'entry-settle-missing',
          debt: ghostDebt,
          settlementAssetAccountId: f.bank.id,
          debtAccountId: SystemControlAccounts.receivable,
          allocatedPrincipalCents: 5000,
          settlementDate: '2026-11-03',
          description: 'Ghost settlement',
        );
        await expectLater(
          f.repo.recordSettlement(
            allocation: ghostSettle['allocation'] as SettlementAllocationModel,
            settlementEntry: ghostSettle['entry'] as JournalEntryModel,
            settlementPostings: ghostSettle['postings'] as List<PostingModel>,
            updatedDebt: ghostSettle['updatedDebt'] as DebtModel,
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        // Written-off debt settled using pre-write-off snapshot
        final writtenOffSnapshot = await insertReceivable(
          f.repo,
          entryId: 'entry-origin-wo',
          debtId: 'debt-wo',
          partyId: f.party.id,
          sourceAccountId: f.bank.id,
          amountCents: 20000,
        );
        final staleAfterWriteOff = DoubleEntryEngine.buildDebtSettlement(
          settlementEntryId: 'entry-settle-after-wo',
          debt: writtenOffSnapshot,
          settlementAssetAccountId: f.bank.id,
          debtAccountId: SystemControlAccounts.receivable,
          allocatedPrincipalCents: 10000,
          settlementDate: '2026-11-05',
          description: 'Stale after write-off',
        );
        await f.repo.writeOffDebt(
          debtId: writtenOffSnapshot.id,
          reason: 'Uncollectible',
          date: CalendarDate(year: 2026, month: 11, day: 4),
        );
        await expectLater(
          f.repo.recordSettlement(
            allocation:
                staleAfterWriteOff['allocation'] as SettlementAllocationModel,
            settlementEntry: staleAfterWriteOff['entry'] as JournalEntryModel,
            settlementPostings:
                staleAfterWriteOff['postings'] as List<PostingModel>,
            updatedDebt: staleAfterWriteOff['updatedDebt'] as DebtModel,
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        // Voided debt settled using pre-void snapshot
        final voidedSnapshot = await insertReceivable(
          f.repo,
          entryId: 'entry-origin-void',
          debtId: 'debt-void',
          partyId: f.party.id,
          sourceAccountId: f.bank.id,
          amountCents: 20000,
        );
        final staleAfterVoid = DoubleEntryEngine.buildDebtSettlement(
          settlementEntryId: 'entry-settle-after-void',
          debt: voidedSnapshot,
          settlementAssetAccountId: f.bank.id,
          debtAccountId: SystemControlAccounts.receivable,
          allocatedPrincipalCents: 10000,
          settlementDate: '2026-11-05',
          description: 'Stale after void',
        );
        await f.repo.voidDebtOrigin(
          debtId: voidedSnapshot.id,
          reason: 'Entered in error',
        );
        await expectLater(
          f.repo.recordSettlement(
            allocation:
                staleAfterVoid['allocation'] as SettlementAllocationModel,
            settlementEntry: staleAfterVoid['entry'] as JournalEntryModel,
            settlementPostings:
                staleAfterVoid['postings'] as List<PostingModel>,
            updatedDebt: staleAfterVoid['updatedDebt'] as DebtModel,
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );
      },
    );
  });

  group('Stage P2.3 — Analytical SQLite export schema for debts', () {
    test(
      'exports and executes SQLite script with unassigned receivable (partyId == null), description, and write_off_entry_id',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        // Unassigned SMS-style receivable (partyId == null).
        final unassignedBuilt = DoubleEntryEngine.buildDirectReceivableWithFee(
          entryId: 'entry-sms-unassigned',
          debtId: 'debt-sms-unassigned',
          partyId: null,
          receivableAccountId: SystemControlAccounts.receivable,
          sourceAssetAccountId: f.bank.id,
          feeExpenseAccountId: SystemControlAccounts.expense,
          amountCents: 80000,
          feeCents: 1000,
          occurrenceDate: '2026-11-02',
          description: 'Shared taxi transfer',
          note: 'Shared taxi (TBD)',
        );
        await f.repo.recordDebtWithEntry(
          entry: unassignedBuilt.entry,
          postings: unassignedBuilt.postings,
          debt: unassignedBuilt.debt,
        );

        // Assigned written-off receivable with description and writeOffEntryId.
        final assigned = await insertReceivable(
          f.repo,
          entryId: 'entry-assigned-wo',
          debtId: 'debt-assigned-wo',
          partyId: f.party.id,
          sourceAccountId: f.bank.id,
          amountCents: 25000,
          description: 'Old lunch split',
        );
        await f.repo.writeOffDebt(
          debtId: assigned.id,
          reason: 'Forgiven',
          date: CalendarDate(year: 2026, month: 11, day: 4),
        );

        final sql = FinanceExportService.exportSqliteAnalyticalScript(
          accounts: await f.repo.getAccounts(),
          parties: await f.repo.getParties(),
          entries: await f.repo.getJournalEntries(),
          postings: await f.repo.getPostings(),
          debts: await f.repo.getDebts(),
          allocations: await f.repo.getSettlementAllocations(),
        );

        final exportDb = sqlite.sqlite3.openInMemory();
        addTearDown(exportDb.dispose);
        exportDb.execute(sql);

        final unassignedRows = exportDb.select(
          'SELECT id, party_id, debt_type, principal_cents, outstanding_cents, description, status, write_off_entry_id FROM debts WHERE id = ?',
          ['debt-sms-unassigned'],
        );
        expect(unassignedRows.length, 1);
        expect(unassignedRows.single['party_id'], isNull);
        expect(unassignedRows.single['debt_type'], 'receivable');
        expect(unassignedRows.single['principal_cents'], 80000);
        expect(unassignedRows.single['outstanding_cents'], 80000);
        expect(unassignedRows.single['description'], 'Shared taxi (TBD)');
        expect(unassignedRows.single['status'], 'active');
        expect(unassignedRows.single['write_off_entry_id'], isNull);

        final writtenOffRows = exportDb.select(
          'SELECT id, party_id, description, status, write_off_entry_id FROM debts WHERE id = ?',
          ['debt-assigned-wo'],
        );
        expect(writtenOffRows.length, 1);
        expect(writtenOffRows.single['party_id'], f.party.id);
        expect(writtenOffRows.single['description'], 'Old lunch split');
        expect(writtenOffRows.single['status'], 'written_off');
        expect(writtenOffRows.single['write_off_entry_id'], isNotNull);
      },
    );
  });

  group('Stage P2.4 — Settlement sheet fee and note inputs', () {
    testWidgets(
      'passes optional fee separately from principal allocation and preserves note on entry description',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 1920);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final f = (await tester.runAsync(createFixture))!;
        addTearDown(
          () => tester.runAsync(
            () => f.db.close().timeout(const Duration(seconds: 10)),
          ),
        );

        final debt = (await tester.runAsync(
          () => insertReceivable(
            f.repo,
            entryId: 'entry-ui-1',
            debtId: 'debt-ui-1',
            partyId: f.party.id,
            sourceAccountId: f.bank.id,
            amountCents: 100000,
            description: 'Camera lens loan',
          ),
        ))!;

        final controller = FinanceController(repository: f.repo);
        addTearDown(controller.dispose);
        await tester.runAsync(controller.loadAll);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: SizedBox(
                width: 1100,
                height: 860,
                child: PeopleBalancesWorkspace(controller: controller),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('pb_nav_allRecords')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Cash Settle').first);
        await tester.pumpAndSettle();

        expect(find.text('Cash Settlement: Abebe'), findsOneWidget);
        expect(
          find.text(
            "Your expense only — this does not change the person's balance.",
          ),
          findsOneWidget,
        );

        await tester.enterText(
          find.descendant(
            of: find.byKey(
              const ValueKey<String>('pb_cash_settle_principal_field'),
            ),
            matching: find.byType(TextFormField),
          ),
          '400.00',
        );
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey<String>('pb_cash_settle_fee_field')),
            matching: find.byType(TextFormField),
          ),
          '15.00',
        );
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey<String>('pb_cash_settle_note_field')),
            matching: find.byType(TextFormField),
          ),
          'Telebirr ref #42',
        );
        await tester.pumpAndSettle();

        final submitFinder = find.byKey(
          const ValueKey<String>('pb_cash_settle_submit_btn'),
        );
        await tester.ensureVisible(submitFinder);
        await tester.tap(submitFinder);
        final watch = Stopwatch()..start();
        while ((controller.state.settlementAllocations.isEmpty ||
                submitFinder.evaluate().isNotEmpty) &&
            controller.state.errorMessage == null) {
          if (watch.elapsed > const Duration(seconds: 10)) {
            fail('Timed out waiting for cash settlement submission.');
          }
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
        }
        await tester.pumpAndSettle();

        final updatedDebt =
            controller.state.debts.firstWhere((d) => d.id == debt.id);
        expect(updatedDebt.outstandingCents, 60000);
        expect(updatedDebt.status, DebtStatus.active);

        final allocation = controller.state.settlementAllocations.single;
        expect(allocation.allocatedCents, 40000);

        final settleEntry = controller.state.journalEntries.firstWhere(
          (e) => e.id == allocation.settlementEntryId,
        );
        expect(settleEntry.description, 'Settlement: Abebe — Telebirr ref #42');

        final settlePostings = controller.state.postings
            .where((p) => p.entryId == settleEntry.id)
            .toList();
        final feePosting = settlePostings.singleWhere(
          (p) => p.categoryId == SystemControlAccounts.feeCategoryId,
        );
        expect(feePosting.accountId, SystemControlAccounts.expense);
        expect(feePosting.direction, PostingDirection.debit);
        expect(feePosting.amountCents, 1500);

        final audit = await tester.runAsync(f.repo.auditDebtControlBalances);
        expect(audit?.isTierABalanced, isTrue);
      },
    );

    testWidgets(
      'rejects negative settlement fee without persisting an allocation',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 1920);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final f = (await tester.runAsync(createFixture))!;
        addTearDown(
          () => tester.runAsync(
            () => f.db.close().timeout(const Duration(seconds: 10)),
          ),
        );

        await tester.runAsync(
          () => insertReceivable(
            f.repo,
            entryId: 'entry-ui-2',
            debtId: 'debt-ui-2',
            partyId: f.party.id,
            sourceAccountId: f.bank.id,
            amountCents: 100000,
            description: 'Trip advance',
          ),
        );

        final controller = FinanceController(repository: f.repo);
        addTearDown(controller.dispose);
        await tester.runAsync(controller.loadAll);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: SizedBox(
                width: 1080,
                height: 1200,
                child: PeopleBalancesWorkspace(controller: controller),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('pb_nav_allRecords')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Cash Settle').first);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey<String>('pb_cash_settle_fee_field')),
            matching: find.byType(TextFormField),
          ),
          '-5',
        );
        await tester.pumpAndSettle();

        final submitFinder = find.byKey(
          const ValueKey<String>('pb_cash_settle_submit_btn'),
        );
        await tester.ensureVisible(submitFinder);
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        expect(
          find.text('Enter valid non-negative fee.'),
          findsOneWidget,
        );
        expect(controller.state.settlementAllocations, isEmpty);
      },
    );
  });
}
