import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';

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
        id: 'acc-telebirr',
        name: 'Telebirr',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
        openingBalanceCents: 500000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
    return (db: db, repo: repo, controller: controller);
  }

  group('Stage P4: People & Balances Engine, Repository & Controller', () {
    test(
      '1. Opening debt accounting (receivable & payable) pairs debt control and opening equity with zero cash/P&L movement',
      () async {
        final f = await createFixture();
        try {
          final abebe = await f.controller.createParty(
            name: 'Abebe Bikila',
            partyType: 'person',
            phone: '+251911000001',
            notes: 'Running club',
          );
          expect(abebe, isNotNull);

          // Opening receivable with party
          final rec = await f.controller.recordOpeningDebt(
            debtType: DebtType.receivable,
            partyId: abebe!.id,
            principalCents: 45000,
            date: CalendarDate(year: 2026, month: 11, day: 1),
            dueDate: CalendarDate(year: 2026, month: 12, day: 1),
            description: 'Pre-Daywell loan',
            notes: 'From October',
          );
          expect(rec, isNotNull);
          expect(rec!.debtType, DebtType.receivable);
          expect(rec.principalCents, 45000);
          expect(rec.outstandingCents, 45000);
          expect(rec.currencyCode, 'ETB');
          expect(rec.sourceType, 'opening_balance');
          expect(rec.notes, 'From October');

          // Unassigned opening receivable is allowed
          final unassigned = await f.controller.recordOpeningDebt(
            debtType: DebtType.receivable,
            partyId: null,
            principalCents: 15000,
            date: CalendarDate(year: 2026, month: 11, day: 2),
            description: 'Group split before Daywell',
          );
          expect(unassigned, isNotNull);
          expect(unassigned!.partyId, isNull);
          expect(unassigned.currencyCode, 'ETB');

          // Opening payable with party
          final pay = await f.controller.recordOpeningDebt(
            debtType: DebtType.payable,
            partyId: abebe.id,
            principalCents: 20000,
            date: CalendarDate(year: 2026, month: 11, day: 3),
            description: 'Pre-Daywell credit',
          );
          expect(pay, isNotNull);
          expect(pay!.debtType, DebtType.payable);
          expect(pay.currencyCode, 'ETB');

          // Payable without party is rejected by domain engine
          expect(
            () => DoubleEntryEngine.buildOpeningDebt(
              entryId: 'e-bad-pay',
              debtId: 'd-bad-pay',
              debtType: DebtType.payable,
              partyId: null,
              principalCents: 5000,
              occurrenceDate: '2026-11-03',
              description: 'Missing person',
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );

          // Non-positive principal or blank currency rejected
          expect(
            () => DoubleEntryEngine.buildOpeningDebt(
              entryId: 'e-zero',
              debtId: 'd-zero',
              debtType: DebtType.receivable,
              principalCents: 0,
              occurrenceDate: '2026-11-03',
              description: 'Zero principal',
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );
          expect(
            () => DoubleEntryEngine.buildOpeningDebt(
              entryId: 'e-bad-ccy',
              debtId: 'd-bad-ccy',
              debtType: DebtType.receivable,
              principalCents: 1000,
              occurrenceDate: '2026-11-03',
              description: 'Bad currency',
              currencyCode: '',
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );

          // Cash balances and P&L are untouched by opening debts
          expect(f.controller.state.liquidCashCents, 1500000);
          expect(f.controller.state.totalIncomeCents, 0);
          expect(f.controller.state.totalExpenseCents, 0);

          // Verify double-entry postings for opening receivable & payable
          final postings = f.controller.state.postings;
          final recPostings = postings
              .where((p) => p.entryId == rec.originEntryId)
              .toList(growable: false);
          expect(recPostings.length, 2);
          expect(
            recPostings.any(
              (p) =>
                  p.accountId == SystemControlAccounts.receivable &&
                  p.direction == PostingDirection.debit &&
                  p.amountCents == 45000,
            ),
            isTrue,
          );
          expect(
            recPostings.any(
              (p) =>
                  p.accountId == SystemControlAccounts.equity &&
                  p.direction == PostingDirection.credit &&
                  p.amountCents == 45000,
            ),
            isTrue,
          );

          final payPostings = postings
              .where((p) => p.entryId == pay.originEntryId)
              .toList(growable: false);
          expect(payPostings.length, 2);
          expect(
            payPostings.any(
              (p) =>
                  p.accountId == SystemControlAccounts.equity &&
                  p.direction == PostingDirection.debit &&
                  p.amountCents == 20000,
            ),
            isTrue,
          );
          expect(
            payPostings.any(
              (p) =>
                  p.accountId == SystemControlAccounts.payable &&
                  p.direction == PostingDirection.credit &&
                  p.amountCents == 20000,
            ),
            isTrue,
          );
        } finally {
          f.controller.dispose();
          await f.db.close();
        }
      },
    );

    test(
      '2. Non-cash debt settlements (partial & full, receivable & payable), void restore, and rejection of cash/fee/over-settlement',
      () async {
        final f = await createFixture();
        try {
          final sara = await f.controller.createParty(name: 'Sara Tadesse');
          final rec = await f.controller.recordOpeningDebt(
            debtType: DebtType.receivable,
            partyId: sara!.id,
            principalCents: 30000,
            date: CalendarDate(year: 2026, month: 11, day: 1),
            description: 'Old camera lens loan',
          );
          final pay = await f.controller.recordOpeningDebt(
            debtType: DebtType.payable,
            partyId: sara.id,
            principalCents: 25000,
            date: CalendarDate(year: 2026, month: 11, day: 2),
            description: 'Old print shop credit',
          );

          // Partial non-cash receivable settlement: Dr Opening Equity, Cr AR
          final okPartial = await f.controller.recordNonCashSettlement(
            debt: rec!,
            allocatedCents: 10000,
            settlementDate: '2026-11-10',
            description: 'Settled offline outside Daywell',
            note: 'Handed cash before install',
          );
          expect(okPartial, isTrue);

          var updatedRec =
              f.controller.state.debts.firstWhere((d) => d.id == rec.id);
          expect(updatedRec.outstandingCents, 20000);
          expect(updatedRec.status, DebtStatus.active);

          // Full non-cash payable settlement: Dr AP, Cr Opening Equity
          final okFullPay = await f.controller.recordNonCashSettlement(
            debt: pay!,
            allocatedCents: 25000,
            settlementDate: '2026-11-12',
            description: 'Forgiven / offset offline',
          );
          expect(okFullPay, isTrue);

          var updatedPay =
              f.controller.state.debts.firstWhere((d) => d.id == pay.id);
          expect(updatedPay.outstandingCents, 0);
          expect(updatedPay.status, DebtStatus.settled);

          // Over-settlement is rejected even if caller passes stale snapshot
          final staleOk = await f.controller.recordNonCashSettlement(
            debt: rec, // stale snapshot with 30000 outstanding, live is 20000
            allocatedCents: 25000,
            settlementDate: '2026-11-13',
            description: 'Over-settle attempt',
          );
          expect(staleOk, isFalse);
          expect(f.controller.state.errorMessage, isNotNull);

          // Liquid cash and P&L remain unchanged after non-cash settlements
          expect(f.controller.state.liquidCashCents, 1500000);
          expect(f.controller.state.totalIncomeCents, 0);
          expect(f.controller.state.totalExpenseCents, 0);

          // Voiding full payable non-cash settlement restores balance & status = active
          final payAlloc = f.controller.state.settlementAllocations
              .firstWhere((a) => a.debtId == pay.id);
          final voidOk = await f.controller.voidDebtSettlement(
            settlementEntryId: payAlloc.settlementEntryId,
            voidReason: 'Entered on wrong debt',
          );
          expect(voidOk, isTrue);
          updatedPay =
              f.controller.state.debts.firstWhere((d) => d.id == pay.id);
          expect(updatedPay.outstandingCents, 25000);
          expect(updatedPay.status, DebtStatus.active);

          // Repository rejects cash account posting disguised as non-cash settlement
          expect(
            () => f.repo.recordNonCashSettlement(
              allocation: SettlementAllocationModel(
                id: 'alloc-bad-nc',
                settlementEntryId: 'entry-bad-nc',
                debtId: rec.id,
                allocatedCents: 5000,
                settlementDate: '2026-11-14',
              ),
              settlementEntry: JournalEntryModel(
                id: 'entry-bad-nc',
                entryType: EntryType.settlement,
                description: 'Bad cash leg',
                occurrenceDate: '2026-11-14',
              ),
              settlementPostings: [
                PostingModel(
                  id: 'p-bad-1',
                  entryId: 'entry-bad-nc',
                  accountId: 'acc-cbe',
                  amountCents: 5000,
                  direction: PostingDirection.debit,
                  accountMovementDate: '2026-11-14',
                ),
                PostingModel(
                  id: 'p-bad-2',
                  entryId: 'entry-bad-nc',
                  accountId: SystemControlAccounts.receivable,
                  amountCents: 5000,
                  direction: PostingDirection.credit,
                  accountMovementDate: '2026-11-14',
                ),
              ],
              updatedDebt: updatedRec.copyWith(outstandingCents: 15000),
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );
        } finally {
          f.controller.dispose();
          await f.db.close();
        }
      },
    );

    test(
      '3. ETB currency classification: ETB opening debts eligible, non-cash inherits origin, NULL historical fails closed, system-only stays ambiguous',
      () {
        final accounts = [
          AccountModel(
            id: SystemControlAccounts.receivable,
            name: 'Accounts Receivable',
            type: AccountType.asset,
            subType: AccountSubType.receivable,
            isSystem: true,
          ),
          AccountModel(
            id: SystemControlAccounts.payable,
            name: 'Accounts Payable',
            type: AccountType.liability,
            subType: AccountSubType.payable,
            isSystem: true,
          ),
          AccountModel(
            id: SystemControlAccounts.equity,
            name: 'Opening Equity',
            type: AccountType.equity,
            subType: AccountSubType.openingEquity,
            isSystem: true,
          ),
          AccountModel(
            id: SystemControlAccounts.expense,
            name: 'Expenses',
            type: AccountType.expense,
            isSystem: true,
          ),
          AccountModel(
            id: 'acc-usd',
            name: 'USD Cash',
            type: AccountType.asset,
            subType: AccountSubType.cash,
            currencyCode: 'USD',
          ),
        ];

        final etbOpen = DoubleEntryEngine.buildOpeningDebt(
          entryId: 'je-open-etb',
          debtId: 'd-open-etb',
          debtType: DebtType.receivable,
          partyId: 'p1',
          principalCents: 12000,
          occurrenceDate: '2026-11-01',
          description: 'ETB opening debt',
          currencyCode: 'ETB',
        );
        final etbNonCash = DoubleEntryEngine.buildNonCashDebtSettlement(
          settlementEntryId: 'je-nc-etb',
          debt: etbOpen.debt,
          allocatedPrincipalCents: 4000,
          settlementDate: '2026-11-05',
          description: 'Partial non-cash ETB settlement',
          currencyCode: 'ETB',
        );

        final usdOpen = DoubleEntryEngine.buildOpeningDebt(
          entryId: 'je-open-usd',
          debtId: 'd-open-usd',
          debtType: DebtType.payable,
          partyId: 'p1',
          principalCents: 5000,
          occurrenceDate: '2026-11-01',
          description: 'USD opening debt',
          currencyCode: 'USD',
        );
        final usdNonCash = DoubleEntryEngine.buildNonCashDebtSettlement(
          settlementEntryId: 'je-nc-usd',
          debt: usdOpen.debt,
          allocatedPrincipalCents: 2000,
          settlementDate: '2026-11-06',
          description: 'Partial non-cash USD settlement',
          currencyCode: 'USD',
        );

        // Historical debt with NULL currencyCode (must fail closed)
        final histNullEntry = JournalEntryModel(
          id: 'je-hist-null',
          entryType: EntryType.debtIssuance,
          description: 'Historical opening',
          occurrenceDate: '2025-10-01',
        );
        final histNullDebt = DebtModel(
          id: 'd-hist-null',
          originEntryId: 'je-hist-null',
          partyId: 'p1',
          debtType: DebtType.receivable,
          principalCents: 9000,
          outstandingCents: 9000,
          sourceType: 'opening_balance',
          currencyCode: null,
          status: DebtStatus.active,
        );
        final histNullPostings = [
          PostingModel(
            id: 'p-hn-1',
            entryId: 'je-hist-null',
            accountId: SystemControlAccounts.receivable,
            amountCents: 9000,
            direction: PostingDirection.debit,
            accountMovementDate: '2025-10-01',
          ),
          PostingModel(
            id: 'p-hn-2',
            entryId: 'je-hist-null',
            accountId: SystemControlAccounts.equity,
            amountCents: 9000,
            direction: PostingDirection.credit,
            accountMovementDate: '2025-10-01',
          ),
        ];

        // Broad unlinked system-only entry must NOT be promoted to ETB
        final unlinkedSysEntry = JournalEntryModel(
          id: 'je-sys-only',
          entryType: EntryType.standard,
          description: 'Unlinked system adjustment',
          occurrenceDate: '2026-11-02',
        );
        final unlinkedSysPostings = [
          PostingModel(
            id: 'p-so-1',
            entryId: 'je-sys-only',
            accountId: SystemControlAccounts.expense,
            amountCents: 1000,
            direction: PostingDirection.debit,
            accountMovementDate: '2026-11-02',
          ),
          PostingModel(
            id: 'p-so-2',
            entryId: 'je-sys-only',
            accountId: SystemControlAccounts.equity,
            amountCents: 1000,
            direction: PostingDirection.credit,
            accountMovementDate: '2026-11-02',
          ),
        ];

        final classifications = DoubleEntryEngine.classifyAllEntries(
          accounts: accounts,
          entries: [
            etbOpen.entry,
            etbNonCash.entry,
            usdOpen.entry,
            usdNonCash.entry,
            histNullEntry,
            unlinkedSysEntry,
          ],
          postings: [
            ...etbOpen.postings,
            ...etbNonCash.postings,
            ...usdOpen.postings,
            ...usdNonCash.postings,
            ...histNullPostings,
            ...unlinkedSysPostings,
          ],
          debts: [etbOpen.debt, usdOpen.debt, histNullDebt],
          allocations: [etbNonCash.allocation, usdNonCash.allocation],
        );

        expect(
          classifications['je-open-etb']?.status,
          EntryCurrencyStatus.eligibleEtb,
        );
        expect(
          classifications['je-nc-etb']?.status,
          EntryCurrencyStatus.eligibleEtb,
        );
        expect(
          classifications['je-open-usd']?.status,
          EntryCurrencyStatus.excludedNonEtb,
        );
        expect(
          classifications['je-nc-usd']?.status,
          EntryCurrencyStatus.excludedNonEtb,
        );
        expect(
          classifications['je-hist-null']?.status,
          EntryCurrencyStatus.mixedOrAmbiguous,
        );
        expect(
          classifications['je-sys-only']?.status,
          EntryCurrencyStatus.mixedOrAmbiguous,
        );
      },
    );

    test(
      '4. Repository & Controller integrity: party metadata/archival guard, debt metadata edit immutability, and commitment excess rejection',
      () async {
        final f = await createFixture();
        try {
          final person = await f.controller.createParty(
            name: 'Dawit',
            partyType: 'colleague',
            notes: 'Work team',
          );
          expect(person, isNotNull);

          await f.controller.updateParty(
            person!.copyWith(
              name: 'Dawit Bekele',
              partyType: 'friend',
              phone: '+251922334455',
              notes: 'Updated notes',
            ),
          );
          final updatedPerson =
              f.controller.state.parties.firstWhere((p) => p.id == person.id);
          expect(updatedPerson.name, 'Dawit Bekele');
          expect(updatedPerson.partyType, 'friend');
          expect(updatedPerson.createdAt, person.createdAt);

          final debt = await f.controller.lendMoney(
            partyId: person.id,
            sourceAccountId: 'acc-cbe',
            amountCents: 40000,
            date: CalendarDate(year: 2026, month: 11, day: 5),
            dueDate: CalendarDate(year: 2026, month: 11, day: 20),
            description: 'Original loan description',
            notes: 'Initial note',
          );
          expect(debt, isNotNull);

          // Archiving person while active debt exists fails closed
          await f.controller.archiveParty(person.id);
          expect(f.controller.state.errorMessage, isNotNull);
          final archivedBlocked = f.controller.state.parties
              .firstWhere((p) => p.id == person.id)
              .isArchived;
          expect(archivedBlocked, isFalse);

          // Edit debt metadata only (amounts, currency, originEntryId, status stay unchanged)
          final editedDebt = await f.controller.updateDebtMetadata(
            debtId: debt!.id,
            description: 'Updated loan title',
            dueDate: '2026-12-15',
            notes: 'New reminder note',
          );
          expect(editedDebt, isNotNull);
          expect(editedDebt!.description, 'Updated loan title');
          expect(editedDebt.dueDate, '2026-12-15');
          expect(editedDebt.notes, 'New reminder note');
          expect(editedDebt.principalCents, 40000);
          expect(editedDebt.outstandingCents, 40000);
          expect(editedDebt.originEntryId, debt.originEntryId);
          expect(editedDebt.currencyCode, 'ETB');
          expect(editedDebt.status, DebtStatus.active);

          // Blank description update is rejected
          final blankEdit = await f.controller.updateDebtMetadata(
            debtId: debt.id,
            description: '   ',
          );
          expect(blankEdit, isNull);
          expect(f.controller.state.errorMessage, isNotNull);

          // Linked commitment settlement exceeding live debt principal MUST throw (never convert excess to interest)
          await f.controller.recordDoubleEntrySettlement(
            debt: editedDebt,
            settlementAssetAccountId: 'acc-cbe',
            allocatedCents: 15000,
            settlementDate: '2026-11-10',
            description: 'First partial repayment',
          );
          await f.repo.addCommitment(
            CommitmentModel(
              id: 'comm-debt-link',
              title: 'Remaining Dawit collection',
              amountCents: 40000,
              dueDate: CalendarDate(year: 2026, month: 12, day: 15),
              direction: CommitmentDirection.inflow,
              linkedAccountId: 'acc-cbe',
              linkedDebtId: debt.id,
            ),
          );
          // Live remaining debt is 25,000 cents; trying to settle 30,000 via commitment must fail
          await expectLater(
            () => f.repo.recordCommitmentSettlement(
              commitmentId: 'comm-debt-link',
              accountId: 'acc-cbe',
              amountCents: 30000,
              settledDate: CalendarDate(year: 2026, month: 11, day: 12),
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );

          // Settle remaining 25,000 cents properly -> archive -> unarchive succeeds
          final liveDebt =
              f.controller.state.debts.firstWhere((d) => d.id == debt.id);
          await f.controller.recordDoubleEntrySettlement(
            debt: liveDebt,
            settlementAssetAccountId: 'acc-cbe',
            allocatedCents: 25000,
            settlementDate: '2026-11-15',
            description: 'Final cash repayment',
          );
          await f.controller.archiveParty(person.id);
          final archivedAfterSettle = f.controller.state.parties
              .firstWhere((p) => p.id == person.id)
              .isArchived;
          expect(archivedAfterSettle, isTrue);
          await f.controller.unarchiveParty(person.id);
          final archivedAfterUnarchive = f.controller.state.parties
              .firstWhere((p) => p.id == person.id)
              .isArchived;
          expect(archivedAfterUnarchive, isFalse);
        } finally {
          f.controller.dispose();
          await f.db.close();
        }
      },
    );

    test(
      '5. Projections keep gross receivables & payables separate, track unassigned receivables & overdue items, and isolate historical NULL / non-ETB debts',
      () async {
        final f = await createFixture();
        try {
          final hanna = await f.controller.createParty(name: 'Hanna');
          final bini = await f.controller.createParty(name: 'Bini');

          // Hanna owes us 50,000 (overdue) AND we owe Hanna 20,000 (not overdue)
          await f.controller.lendMoney(
            partyId: hanna!.id,
            sourceAccountId: 'acc-cbe',
            amountCents: 50000,
            date: CalendarDate(year: 2026, month: 11, day: 1),
            dueDate: CalendarDate(year: 2026, month: 11, day: 10),
            description: 'Overdue loan to Hanna',
          );
          await f.controller.borrowMoney(
            partyId: hanna.id,
            destinationAccountId: 'acc-cbe',
            amountCents: 20000,
            date: CalendarDate(year: 2026, month: 11, day: 5),
            dueDate: CalendarDate(year: 2026, month: 12, day: 5),
            description: 'Payable to Hanna',
          );

          // Unassigned receivable
          await f.controller.lendMoney(
            partyId: null,
            sourceAccountId: 'acc-telebirr',
            amountCents: 12000,
            date: CalendarDate(year: 2026, month: 11, day: 6),
            description: 'Shared cab unassigned',
          );

          // Insert a historical NULL-currency debt directly via DB to test isolation
          await f.db.into(f.db.journalEntriesTable).insert(
                JournalEntriesTableCompanion.insert(
                  id: 'je-hist-legacy',
                  entryType: EntryType.debtIssuance.dbValue,
                  description: 'Legacy v16 unassigned loan',
                  occurrenceDate: '2026-01-15',
                  createdAt: DateTime.utc(2026, 1, 15),
                ),
              );
          await f.db.into(f.db.postingsTable).insert(
                PostingsTableCompanion.insert(
                  id: 'p-hl-1',
                  entryId: 'je-hist-legacy',
                  accountId: SystemControlAccounts.receivable,
                  amountCents: 99000,
                  direction: 'debit',
                  accountMovementDate: '2026-01-15',
                ),
              );
          await f.db.into(f.db.postingsTable).insert(
                PostingsTableCompanion.insert(
                  id: 'p-hl-2',
                  entryId: 'je-hist-legacy',
                  accountId: SystemControlAccounts.equity,
                  amountCents: 99000,
                  direction: 'credit',
                  accountMovementDate: '2026-01-15',
                ),
              );
          await f.db.into(f.db.debtsTable).insert(
                DebtsTableCompanion.insert(
                  id: 'debt-hist-legacy',
                  originEntryId: 'je-hist-legacy',
                  partyId: const Value(null),
                  debtType: 'receivable',
                  principalCents: 99000,
                  outstandingCents: 99000,
                  description: const Value('Legacy null currency debt'),
                  sourceType: const Value('opening_balance'),
                  createdAt: DateTime.utc(2026, 1, 15),
                ),
              );

          await f.controller.loadAll();

          final summary = f.controller.getPeopleBalancesSummary(
            asOfDateIso: '2026-11-15',
          );
          // Gross totals: 50,000 + 12,000 = 62,000 ETB receivables; 20,000 ETB payables
          expect(summary.grossReceivablesCents, 62000);
          expect(summary.grossPayablesCents, 20000);
          expect(summary.netPositionCents, 42000);
          expect(summary.overdueReceivableCount, 1);
          expect(summary.overdueReceivableCents, 50000);
          expect(summary.unassignedReceivableCount, 1);
          expect(summary.unassignedReceivableCents, 12000);
          expect(summary.excludedHistoricalOrNonEtbCount, 1);

          final hannaSummary =
              summary.people.firstWhere((p) => p.party.id == hanna.id);
          expect(hannaSummary.grossReceivablesCents, 50000);
          expect(hannaSummary.grossPayablesCents, 20000);
          expect(hannaSummary.netPositionCents, 30000);
          expect(hannaSummary.activeReceivableCount, 1);
          expect(hannaSummary.activePayableCount, 1);

          final biniSummary =
              summary.people.firstWhere((p) => p.party.id == bini!.id);
          expect(biniSummary.hasOpenEtbBalances, isFalse);

          final hannaTimeline = f.controller.getPersonDebtTimeline(
            hanna.id,
            asOfDateIso: '2026-11-15',
          );
          expect(hannaTimeline.length, 2);
        } finally {
          f.controller.dispose();
          await f.db.close();
        }
      },
    );

    test(
      '6. User-owned fees on lending, borrowing, and cash settlement never inflate debt, and SMS split receivables store sms_split provenance & ETB currency',
      () async {
        final f = await createFixture();
        try {
          final marta = await f.controller.createParty(name: 'Marta');

          // Lend 50,000 with 1,500 transfer fee
          final lent = await f.controller.lendMoney(
            partyId: marta!.id,
            sourceAccountId: 'acc-cbe',
            amountCents: 50000,
            feeCents: 1500,
            feeNote: 'CBE P2P fee',
            date: CalendarDate(year: 2026, month: 11, day: 1),
            description: 'Lent to Marta',
          );
          expect(lent, isNotNull);
          expect(lent!.principalCents, 50000);
          expect(lent.outstandingCents, 50000);

          // Borrow 30,000 with 500 fee paid by user
          final borrowed = await f.controller.borrowMoney(
            partyId: marta.id,
            destinationAccountId: 'acc-telebirr',
            amountCents: 30000,
            feeCents: 500,
            feeNote: 'Cash-in fee',
            date: CalendarDate(year: 2026, month: 11, day: 2),
            description: 'Borrowed from Marta',
          );
          expect(borrowed, isNotNull);
          expect(borrowed!.principalCents, 30000);
          expect(borrowed.outstandingCents, 30000);

          // Settle 20,000 of lent receivable with 300 user fee
          await f.controller.recordDoubleEntrySettlement(
            debt: lent,
            settlementAssetAccountId: 'acc-cbe',
            allocatedCents: 20000,
            feeCents: 300,
            feeNote: 'Settlement bank fee',
            settlementDate: '2026-11-05',
            description: 'Marta partial repayment',
          );
          final updatedLent =
              f.controller.state.debts.firstWhere((d) => d.id == lent.id);
          expect(updatedLent.outstandingCents, 30000);
          expect(f.controller.state.totalExpenseCents, 2300);

          // SMS split receivable stores sourceType='sms_split', sourceRef=draft.id, currencyCode='ETB'
          const rawSms =
              'Dear Customer, your Account 1000****4567 has been debited with ETB 2,000.00. '
              'Service charge of ETB 10.00. Ref FT26111SPLITP4.';
          final imported = await f.repo.importSmsDrafts(
            rawMessages: [rawSms],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: DateTime.utc(2026, 11, 10, 9, 0),
          );
          final draft = imported.importedDrafts.single;

          final approved = await f.repo.approveSmsDraft(
            draftId: draft.id,
            finalType: SmsSuggestedTransactionType.expense,
            accountId: 'acc-cbe',
            occurrenceDate: CalendarDate(year: 2026, month: 11, day: 10),
            description: 'Team lunch split',
            splitAllocations: [
              const SmsSplitAllocationModel(
                id: 'sp-1',
                type: SmsSplitAllocationType.personalExpense,
                amountCents: 101000,
                categoryId: 'cat-food',
                description: 'My lunch + fee',
                feeAssigned: true,
              ),
              SmsSplitAllocationModel(
                id: 'sp-2',
                type: SmsSplitAllocationType.receivable,
                amountCents: 100000,
                partyId: marta.id,
                description: 'Marta lunch share',
              ),
            ],
          );
          expect(approved.draft.status, SmsDraftStatus.approved);

          final smsDebt = (await f.repo.getDebts()).firstWhere(
            (d) => d.sourceRef == draft.id,
          );
          expect(smsDebt.sourceType, 'sms_split');
          expect(smsDebt.sourceRef, draft.id);
          expect(smsDebt.currencyCode, 'ETB');
          expect(smsDebt.principalCents, 100000);
          expect(smsDebt.outstandingCents, 100000);
        } finally {
          f.controller.dispose();
          await f.db.close();
        }
      },
    );
  });
}
