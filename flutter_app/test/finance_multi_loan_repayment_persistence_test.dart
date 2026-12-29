import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';

import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  Future<
      ({
        AppDatabase db,
        DriftFinanceRepository repo,
        FinanceController controller,
      })> createFixture() async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.ensureInitialized();
    final repo = DriftFinanceRepository(db);
    final controller = FinanceController(repository: repo);
    await controller.loadAll();
    await controller.completeSetup(<AccountModel>[
      AccountModel(
        id: 'acc-bank',
        name: 'Primary Bank',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 1000000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: 'acc-wallet',
        name: 'Mobile Wallet',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
        openingBalanceCents: 500000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
    return (db: db, repo: repo, controller: controller);
  }

  group('Stage 2A.2 — Multi-Loan Repository & Controller Persistence', () {
    test(
      '1, 4-7 & 14. Persists one repayment across two receivables with one '
      'journal entry, unique allocation IDs, balanced postings, and updated '
      'person balances',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final party = await f.controller.createParty(
          name: 'Person A',
          partyType: 'person',
        );
        expect(party, isNotNull);

        final loan1 = await f.controller.lendMoney(
          partyId: party!.id,
          sourceAccountId: 'acc-bank',
          amountCents: 2000,
          date: CalendarDate(year: 2026, month: 11, day: 1),
          description: 'Loan 1',
        );
        final loan2 = await f.controller.lendMoney(
          partyId: party.id,
          sourceAccountId: 'acc-bank',
          amountCents: 3000,
          date: CalendarDate(year: 2026, month: 11, day: 4),
          description: 'Loan 2',
        );
        expect(loan1, isNotNull);
        expect(loan2, isNotNull);

        final entriesBefore = (await f.repo.getJournalEntries()).length;
        final result = await f.controller.recordMultiDebtSettlement(
          partyId: party.id,
          debtType: DebtType.receivable,
          settlementAssetAccountId: 'acc-wallet',
          repaymentPrincipalCents: 2500,
          settlementDate: '2026-11-10',
          description: 'Repayment from Person A',
        );

        expect(result, isNotNull);
        expect(f.controller.state.errorMessage, isNull);

        // Exactly one journal entry added for the combined repayment.
        final entriesAfter = await f.repo.getJournalEntries();
        expect(entriesAfter.length, entriesBefore + 1);
        final settlementEntry = entriesAfter.singleWhere(
          (e) => e.id == result!.entry.id,
        );
        expect(settlementEntry.entryType, EntryType.settlement);

        // Two allocation rows, unique IDs, referencing the same entry.
        final allocs = (await f.repo.getSettlementAllocations())
            .where((a) => a.settlementEntryId == result!.entry.id)
            .toList();
        expect(allocs.length, 2);
        expect(allocs.map((a) => a.id).toSet().length, 2);

        final byDebt = {for (final a in allocs) a.debtId: a.allocatedCents};
        expect(byDebt[loan1!.id], 2000);
        expect(byDebt[loan2!.id], 500);

        // Postings balance and follow receivable collection direction.
        final postings = (await f.repo.getPostings())
            .where((p) => p.entryId == result!.entry.id)
            .toList();
        DoubleEntryEngine.validateBalancedEntry(postings);
        final walletDr = postings.singleWhere(
          (p) => p.accountId == 'acc-wallet',
        );
        final recCr = postings.singleWhere(
          (p) => p.accountId == SystemControlAccounts.receivable,
        );
        expect(walletDr.direction, PostingDirection.debit);
        expect(walletDr.amountCents, 2500);
        expect(recCr.direction, PostingDirection.credit);
        expect(recCr.amountCents, 2500);

        // Controller state & person-level balances refreshed.
        final summary = f.controller.peopleBalancesSummary.people.singleWhere(
          (p) => p.party.id == party.id,
        );
        expect(summary.grossReceivablesCents, 2500);
        expect(summary.activeReceivableCount, 1);
        expect(
          (await f.repo.auditDebtControlBalances()).isTierABalanced,
          isTrue,
        );
      },
    );

    test(
      '2. Persists one repayment allocated across three debts oldest-first',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final party = await f.controller.createParty(
          name: 'Person Three',
          partyType: 'person',
        );
        final d1 = await f.controller.lendMoney(
          partyId: party!.id,
          sourceAccountId: 'acc-bank',
          amountCents: 1000,
          date: CalendarDate(year: 2026, month: 10, day: 1),
          description: 'Oldest loan',
        );
        final d2 = await f.controller.lendMoney(
          partyId: party.id,
          sourceAccountId: 'acc-bank',
          amountCents: 2000,
          date: CalendarDate(year: 2026, month: 10, day: 5),
          description: 'Middle loan',
        );
        final d3 = await f.controller.lendMoney(
          partyId: party.id,
          sourceAccountId: 'acc-bank',
          amountCents: 3000,
          date: CalendarDate(year: 2026, month: 10, day: 9),
          description: 'Newest loan',
        );

        final result = await f.controller.recordMultiDebtSettlement(
          partyId: party.id,
          debtType: DebtType.receivable,
          settlementAssetAccountId: 'acc-bank',
          repaymentPrincipalCents: 4500,
          settlementDate: '2026-11-10',
          description: 'Three-loan repayment',
        );

        expect(result, isNotNull);
        expect(result!.allocations.length, 3);
        final byDebt = {
          for (final a in result.allocations) a.debtId: a.allocatedCents,
        };
        expect(byDebt[d1!.id], 1000);
        expect(byDebt[d2!.id], 2000);
        expect(byDebt[d3!.id], 1500);

        final liveDebts = {for (final d in await f.repo.getDebts()) d.id: d};
        expect(liveDebts[d1.id]!.status, DebtStatus.settled);
        expect(liveDebts[d2.id]!.status, DebtStatus.settled);
        expect(liveDebts[d3.id]!.outstandingCents, 1500);
        expect(
          (await f.repo.auditDebtControlBalances()).isTierABalanced,
          isTrue,
        );
      },
    );

    test(
      '3 & 15. Persists manual payable allocation across multiple debts with '
      'separate fee and updates payable balances',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final party = await f.controller.createParty(
          name: 'Person B',
          partyType: 'person',
        );
        final p1 = await f.controller.borrowMoney(
          partyId: party!.id,
          destinationAccountId: 'acc-bank',
          amountCents: 2000,
          date: CalendarDate(year: 2026, month: 11, day: 1),
          description: 'Payable 1',
        );
        final p2 = await f.controller.borrowMoney(
          partyId: party.id,
          destinationAccountId: 'acc-bank',
          amountCents: 3000,
          date: CalendarDate(year: 2026, month: 11, day: 2),
          description: 'Payable 2',
        );

        final result = await f.controller.recordMultiDebtSettlement(
          partyId: party.id,
          debtType: DebtType.payable,
          settlementAssetAccountId: 'acc-wallet',
          repaymentPrincipalCents: 2500,
          strategy: DebtAllocationStrategy.manual,
          manualAllocations: <ManualDebtAllocationInput>[
            ManualDebtAllocationInput(debtId: p1!.id, allocatedCents: 1000),
            ManualDebtAllocationInput(debtId: p2!.id, allocatedCents: 1500),
          ],
          feeCents: 150,
          settlementDate: '2026-11-10',
          description: 'Manual repayment to Person B',
        );

        expect(result, isNotNull);
        expect(result!.allocations.length, 2);
        final postings = result.postings;
        DoubleEntryEngine.validateBalancedEntry(postings);
        final payableDr = postings.singleWhere(
          (p) => p.accountId == SystemControlAccounts.payable,
        );
        final walletCr = postings.singleWhere(
          (p) => p.accountId == 'acc-wallet',
        );
        expect(payableDr.direction, PostingDirection.debit);
        expect(payableDr.amountCents, 2500);
        expect(walletCr.direction, PostingDirection.credit);
        expect(walletCr.amountCents, 2650);

        final summary = f.controller.peopleBalancesSummary.people.singleWhere(
          (p) => p.party.id == party.id,
        );
        expect(summary.grossPayablesCents, 2500);
        expect(summary.activePayableCount, 2);
        expect(
          (await f.repo.auditDebtControlBalances()).isTierABalanced,
          isTrue,
        );
      },
    );

    test(
      '8-10. Rejects stale over-allocation and debts voided or written off '
      'before persistence with no partial writes',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final party = await f.controller.createParty(
          name: 'Person Stale',
          partyType: 'person',
        );
        final d1 = await f.controller.lendMoney(
          partyId: party!.id,
          sourceAccountId: 'acc-bank',
          amountCents: 2000,
          date: CalendarDate(year: 2026, month: 11, day: 1),
          description: 'Debt 1',
        );
        final d2 = await f.controller.lendMoney(
          partyId: party.id,
          sourceAccountId: 'acc-bank',
          amountCents: 2000,
          date: CalendarDate(year: 2026, month: 11, day: 2),
          description: 'Debt 2',
        );

        // Settle part of d1 so live remaining is 800, not stale 2000.
        await f.controller.recordDoubleEntrySettlement(
          debt: d1!,
          settlementAssetAccountId: 'acc-bank',
          allocatedCents: 1200,
          settlementDate: '2026-11-05',
          description: 'Earlier partial',
        );

        final entryCountBefore = (await f.repo.getJournalEntries()).length;
        final allocCountBefore =
            (await f.repo.getSettlementAllocations()).length;

        // Manual allocation exceeding reconciled balance (1500 > 800) fails.
        await expectLater(
          f.repo.recordMultiDebtSettlement(
            settlementEntryId: 'e-stale-fail',
            partyId: party.id,
            debtType: DebtType.receivable,
            settlementAssetAccountId: 'acc-bank',
            repaymentPrincipalCents: 2500,
            strategy: DebtAllocationStrategy.manual,
            manualAllocations: <ManualDebtAllocationInput>[
              ManualDebtAllocationInput(debtId: d1.id, allocatedCents: 1500),
              ManualDebtAllocationInput(debtId: d2!.id, allocatedCents: 1000),
            ],
            settlementDate: '2026-11-10',
            description: 'Stale over-allocation',
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        // Write off d2 and verify it cannot be settled afterwards.
        await f.repo.writeOffDebt(
          debtId: d2.id,
          reason: 'Uncollectible',
          date: CalendarDate(year: 2026, month: 11, day: 6),
        );
        final afterWriteOffEntries = (await f.repo.getJournalEntries()).length;

        await expectLater(
          f.repo.recordMultiDebtSettlement(
            settlementEntryId: 'e-wo-fail',
            partyId: party.id,
            debtType: DebtType.receivable,
            settlementAssetAccountId: 'acc-bank',
            repaymentPrincipalCents: 1000,
            strategy: DebtAllocationStrategy.manual,
            manualAllocations: <ManualDebtAllocationInput>[
              ManualDebtAllocationInput(debtId: d1.id, allocatedCents: 500),
              ManualDebtAllocationInput(debtId: d2.id, allocatedCents: 500),
            ],
            settlementDate: '2026-11-10',
            description: 'Written-off debt included',
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        // Void a fresh debt's origin and confirm rejection.
        final d3 = await f.controller.lendMoney(
          partyId: party.id,
          sourceAccountId: 'acc-bank',
          amountCents: 1000,
          date: CalendarDate(year: 2026, month: 11, day: 7),
          description: 'Debt 3',
        );
        await f.repo.voidDebtOrigin(debtId: d3!.id, reason: 'Entered in error');
        final afterVoidEntries = (await f.repo.getJournalEntries()).length;

        await expectLater(
          f.repo.recordMultiDebtSettlement(
            settlementEntryId: 'e-void-fail',
            partyId: party.id,
            debtType: DebtType.receivable,
            settlementAssetAccountId: 'acc-bank',
            repaymentPrincipalCents: 1000,
            strategy: DebtAllocationStrategy.manual,
            manualAllocations: <ManualDebtAllocationInput>[
              ManualDebtAllocationInput(debtId: d3.id, allocatedCents: 1000),
            ],
            settlementDate: '2026-11-10',
            description: 'Voided debt included',
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        expect(
          (await f.repo.getSettlementAllocations()).length,
          allocCountBefore,
        );
        expect(afterWriteOffEntries, entryCountBefore + 1);
        expect(afterVoidEntries, afterWriteOffEntries + 1);
        expect((await f.repo.getJournalEntries()).length, afterVoidEntries);
      },
    );

    test(
      '11-12. Rejects cross-person, incompatible debt types, non-ETB, and '
      'historical NULL-currency debts',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final personA = await f.controller.createParty(
          name: 'Person Alpha',
          partyType: 'person',
        );
        final personB = await f.controller.createParty(
          name: 'Person Beta',
          partyType: 'person',
        );
        final recA = await f.controller.lendMoney(
          partyId: personA!.id,
          sourceAccountId: 'acc-bank',
          amountCents: 2000,
          date: CalendarDate(year: 2026, month: 11, day: 1),
          description: 'Rec A',
        );
        final recB = await f.controller.lendMoney(
          partyId: personB!.id,
          sourceAccountId: 'acc-bank',
          amountCents: 2000,
          date: CalendarDate(year: 2026, month: 11, day: 1),
          description: 'Rec B',
        );
        final payA = await f.controller.borrowMoney(
          partyId: personA.id,
          destinationAccountId: 'acc-bank',
          amountCents: 2000,
          date: CalendarDate(year: 2026, month: 11, day: 2),
          description: 'Pay A',
        );

        // Cross-person rejected.
        await expectLater(
          f.repo.recordMultiDebtSettlement(
            settlementEntryId: 'e-cross-person',
            partyId: personA.id,
            debtType: DebtType.receivable,
            settlementAssetAccountId: 'acc-bank',
            repaymentPrincipalCents: 2000,
            strategy: DebtAllocationStrategy.manual,
            manualAllocations: <ManualDebtAllocationInput>[
              ManualDebtAllocationInput(debtId: recA!.id, allocatedCents: 1000),
              ManualDebtAllocationInput(debtId: recB!.id, allocatedCents: 1000),
            ],
            settlementDate: '2026-11-10',
            description: 'Cross person',
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        // Incompatible receivable + payable rejected.
        await expectLater(
          f.repo.recordMultiDebtSettlement(
            settlementEntryId: 'e-mixed-type',
            partyId: personA.id,
            debtType: DebtType.receivable,
            settlementAssetAccountId: 'acc-bank',
            repaymentPrincipalCents: 2000,
            strategy: DebtAllocationStrategy.manual,
            manualAllocations: <ManualDebtAllocationInput>[
              ManualDebtAllocationInput(debtId: recA.id, allocatedCents: 1000),
              ManualDebtAllocationInput(debtId: payA!.id, allocatedCents: 1000),
            ],
            settlementDate: '2026-11-10',
            description: 'Mixed types',
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        // Seed legacy USD account + USD debt and NULL-currency debt directly.
        await f.db.into(f.db.accountsTable).insert(
              AccountsTableCompanion.insert(
                id: 'acc-usd-legacy',
                name: 'Legacy USD',
                type: AccountType.asset.name,
                subType: Value(AccountSubType.bank.dbValue),
                currencyCode: const Value('USD'),
                createdAt: DateTime.utc(2026, 10, 1),
              ),
            );
        await f.db.into(f.db.journalEntriesTable).insert(
              JournalEntriesTableCompanion.insert(
                id: 'e-usd-origin',
                entryType: EntryType.debtIssuance.dbValue,
                description: 'USD Loan',
                occurrenceDate: '2026-10-02',
                createdAt: DateTime.utc(2026, 10, 2),
              ),
            );
        await f.db.into(f.db.postingsTable).insert(
              PostingsTableCompanion.insert(
                id: 'p-usd-dr',
                entryId: 'e-usd-origin',
                accountId: SystemControlAccounts.receivable,
                amountCents: 1500,
                direction: PostingDirection.debit.name,
                accountMovementDate: '2026-10-02',
              ),
            );
        await f.db.into(f.db.postingsTable).insert(
              PostingsTableCompanion.insert(
                id: 'p-usd-cr',
                entryId: 'e-usd-origin',
                accountId: 'acc-usd-legacy',
                amountCents: 1500,
                direction: PostingDirection.credit.name,
                accountMovementDate: '2026-10-02',
              ),
            );
        await f.db.into(f.db.debtsTable).insert(
              DebtsTableCompanion.insert(
                id: 'debt-usd-legacy',
                originEntryId: 'e-usd-origin',
                partyId: Value(personA.id),
                debtType: DebtType.receivable.name,
                principalCents: 1500,
                outstandingCents: 1500,
                currencyCode: const Value('USD'),
                createdAt: DateTime.utc(2026, 10, 2),
              ),
            );

        // Historical NULL-currency system-only third-party payable.
        await f.db.into(f.db.journalEntriesTable).insert(
              JournalEntriesTableCompanion.insert(
                id: 'e-null-origin',
                entryType: EntryType.debtIssuance.dbValue,
                description: 'Legacy third-party expense',
                occurrenceDate: '2026-10-03',
                createdAt: DateTime.utc(2026, 10, 3),
              ),
            );
        await f.db.into(f.db.postingsTable).insert(
              PostingsTableCompanion.insert(
                id: 'p-null-dr',
                entryId: 'e-null-origin',
                accountId: SystemControlAccounts.expense,
                amountCents: 1500,
                direction: PostingDirection.debit.name,
                accountMovementDate: '2026-10-03',
              ),
            );
        await f.db.into(f.db.postingsTable).insert(
              PostingsTableCompanion.insert(
                id: 'p-null-cr',
                entryId: 'e-null-origin',
                accountId: SystemControlAccounts.payable,
                amountCents: 1500,
                direction: PostingDirection.credit.name,
                accountMovementDate: '2026-10-03',
              ),
            );
        await f.db.into(f.db.debtsTable).insert(
              DebtsTableCompanion.insert(
                id: 'debt-null-legacy',
                originEntryId: 'e-null-origin',
                partyId: Value(personA.id),
                debtType: DebtType.payable.name,
                principalCents: 1500,
                outstandingCents: 1500,
                createdAt: DateTime.utc(2026, 10, 3),
              ),
            );

        await expectLater(
          f.repo.recordMultiDebtSettlement(
            settlementEntryId: 'e-usd-settle',
            partyId: personA.id,
            debtType: DebtType.receivable,
            settlementAssetAccountId: 'acc-bank',
            repaymentPrincipalCents: 1000,
            strategy: DebtAllocationStrategy.manual,
            manualAllocations: const <ManualDebtAllocationInput>[
              ManualDebtAllocationInput(
                debtId: 'debt-usd-legacy',
                allocatedCents: 1000,
              ),
            ],
            settlementDate: '2026-11-10',
            description: 'USD rejected',
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        await expectLater(
          f.repo.recordMultiDebtSettlement(
            settlementEntryId: 'e-null-settle',
            partyId: personA.id,
            debtType: DebtType.payable,
            settlementAssetAccountId: 'acc-bank',
            repaymentPrincipalCents: 1000,
            strategy: DebtAllocationStrategy.manual,
            manualAllocations: const <ManualDebtAllocationInput>[
              ManualDebtAllocationInput(
                debtId: 'debt-null-legacy',
                allocatedCents: 1000,
              ),
            ],
            settlementDate: '2026-11-10',
            description: 'Historical NULL rejected',
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );
      },
    );

    test(
      '13. Rolls back entry, postings, and allocations atomically on '
      'duplicate allocation insertion failure',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final party = await f.controller.createParty(
          name: 'Person Atomic',
          partyType: 'person',
        );
        final d1 = await f.controller.lendMoney(
          partyId: party!.id,
          sourceAccountId: 'acc-bank',
          amountCents: 2000,
          date: CalendarDate(year: 2026, month: 11, day: 1),
          description: 'Loan 1',
        );
        final d2 = await f.controller.lendMoney(
          partyId: party.id,
          sourceAccountId: 'acc-bank',
          amountCents: 2000,
          date: CalendarDate(year: 2026, month: 11, day: 2),
          description: 'Loan 2',
        );

        // Pre-insert a valid settlement entry + conflicting PK matching the
        // second generated allocation ID so entry, postings, and allocation #1
        // insert before the unique constraint failure triggers rollback.
        await f.db.into(f.db.journalEntriesTable).insert(
              JournalEntriesTableCompanion.insert(
                id: 'e-other-existing',
                entryType: EntryType.settlement.dbValue,
                description: 'Existing settlement',
                occurrenceDate: '2026-11-03',
                createdAt: DateTime.utc(2026, 11, 3),
              ),
            );
        final collidingId = DoubleEntryEngine.buildMultiDebtAllocationId(
          settlementEntryId: 'e-rollback-test',
          debtId: d2!.id,
        );
        await f.db.into(f.db.settlementAllocationsTable).insert(
              SettlementAllocationsTableCompanion.insert(
                id: collidingId,
                settlementEntryId: 'e-other-existing',
                debtId: d2.id,
                allocatedCents: 100,
                settlementDate: '2026-11-03',
              ),
            );

        final entriesBefore = (await f.repo.getJournalEntries()).length;
        final postingsBefore = (await f.repo.getPostings()).length;
        final allocsBefore = (await f.repo.getSettlementAllocations()).length;

        await expectLater(
          f.repo.recordMultiDebtSettlement(
            settlementEntryId: 'e-rollback-test',
            partyId: party.id,
            debtType: DebtType.receivable,
            settlementAssetAccountId: 'acc-bank',
            repaymentPrincipalCents: 2500,
            strategy: DebtAllocationStrategy.manual,
            manualAllocations: <ManualDebtAllocationInput>[
              ManualDebtAllocationInput(debtId: d1!.id, allocatedCents: 1500),
              ManualDebtAllocationInput(debtId: d2.id, allocatedCents: 1000),
            ],
            settlementDate: '2026-11-10',
            description: 'Must roll back completely',
          ),
          throwsA(anything),
        );

        expect((await f.repo.getJournalEntries()).length, entriesBefore);
        expect((await f.repo.getPostings()).length, postingsBefore);
        expect((await f.repo.getSettlementAllocations()).length, allocsBefore);
      },
    );

    test(
      '16-17. Voiding and restoring a combined multi-loan settlement updates '
      'every affected debt consistently',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final party = await f.controller.createParty(
          name: 'Person Lifecycle',
          partyType: 'person',
        );
        final d1 = await f.controller.lendMoney(
          partyId: party!.id,
          sourceAccountId: 'acc-bank',
          amountCents: 2000,
          date: CalendarDate(year: 2026, month: 11, day: 1),
          description: 'Loan 1',
        );
        final d2 = await f.controller.lendMoney(
          partyId: party.id,
          sourceAccountId: 'acc-bank',
          amountCents: 3000,
          date: CalendarDate(year: 2026, month: 11, day: 2),
          description: 'Loan 2',
        );

        final result = await f.controller.recordMultiDebtSettlement(
          partyId: party.id,
          debtType: DebtType.receivable,
          settlementAssetAccountId: 'acc-wallet',
          repaymentPrincipalCents: 3500,
          settlementDate: '2026-11-10',
          description: 'Combined repayment',
        );
        expect(result, isNotNull);

        // Void combined settlement once -> both debts restored.
        final voided = await f.controller.voidDebtSettlement(
          settlementEntryId: result!.entry.id,
          voidReason: 'Mistake',
        );
        expect(voided, isTrue);

        var liveDebts = {for (final d in await f.repo.getDebts()) d.id: d};
        expect(liveDebts[d1!.id]!.outstandingCents, 2000);
        expect(liveDebts[d1.id]!.status, DebtStatus.active);
        expect(liveDebts[d2!.id]!.outstandingCents, 3000);
        expect(liveDebts[d2.id]!.status, DebtStatus.active);

        // Restore combined settlement once -> both allocations reapplied.
        await f.controller.unvoidJournalEntry(result.entry.id);
        liveDebts = {for (final d in await f.repo.getDebts()) d.id: d};
        expect(liveDebts[d1.id]!.outstandingCents, 0);
        expect(liveDebts[d1.id]!.status, DebtStatus.settled);
        expect(liveDebts[d2.id]!.outstandingCents, 1500);
        expect(liveDebts[d2.id]!.status, DebtStatus.active);
        expect(
          (await f.repo.auditDebtControlBalances()).isTierABalanced,
          isTrue,
        );
      },
    );

    test(
      '18. Existing single-loan recordSettlement behavior remains unchanged',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final party = await f.controller.createParty(
          name: 'Person Single',
          partyType: 'person',
        );
        final loan = await f.controller.lendMoney(
          partyId: party!.id,
          sourceAccountId: 'acc-bank',
          amountCents: 4000,
          date: CalendarDate(year: 2026, month: 11, day: 1),
          description: 'Single loan',
        );

        final built = DoubleEntryEngine.buildDebtSettlement(
          settlementEntryId: 'e-single-compat',
          debt: loan!,
          settlementAssetAccountId: 'acc-wallet',
          debtAccountId: SystemControlAccounts.receivable,
          allocatedPrincipalCents: 1500,
          settlementDate: '2026-11-10',
          description: 'Single partial repayment',
        );

        final savedAlloc = await f.repo.recordSettlement(
          allocation: built['allocation'] as SettlementAllocationModel,
          settlementEntry: built['entry'] as JournalEntryModel,
          settlementPostings: built['postings'] as List<PostingModel>,
          updatedDebt: built['updatedDebt'] as DebtModel,
        );
        expect(savedAlloc.id, 'alloc-e-single-compat');

        final liveDebt = (await f.repo.getDebts()).single;
        expect(liveDebt.outstandingCents, 2500);
        expect(liveDebt.status, DebtStatus.active);
        expect(
          (await f.repo.auditDebtControlBalances()).isTierABalanced,
          isTrue,
        );
      },
    );
  });
}
