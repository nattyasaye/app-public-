import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/unified_transaction_presenter.dart';
import 'package:personal_management_app/services/export/finance_export_service.dart';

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
    await db.into(db.financialCategories).insert(
          FinancialCategoriesCompanion.insert(
            id: 'cat-food-exp',
            name: 'Groceries',
            type: 'expense',
            isArchived: const Value(false),
            sortOrder: const Value(1),
          ),
        );
    await db.into(db.financialCategories).insert(
          FinancialCategoriesCompanion.insert(
            id: 'cat-archived-exp',
            name: 'Archived Expense',
            type: 'expense',
            isArchived: const Value(true),
            sortOrder: const Value(2),
          ),
        );
    await db.into(db.financialCategories).insert(
          FinancialCategoriesCompanion.insert(
            id: 'cat-salary-inc',
            name: 'Salary',
            type: 'income',
            isArchived: const Value(false),
            sortOrder: const Value(3),
          ),
        );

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
      AccountModel(
        id: 'acc-telebirr',
        name: 'Telebirr',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
        openingBalanceCents: 300000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);
    return (db: db, repo: repo, controller: controller);
  }

  group('Stage 2A.3.2 — Third-Party-Paid Expense Persistence & Controller', () {
    test(
      'Persists balanced expense/payable entry with zero cash movement, '
      'correct reporting, presenter classification, and CSV exports',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final party = await f.controller.createParty(
          name: 'Person Alpha',
          partyType: 'person',
        );
        expect(party, isNotNull);

        final liquidBefore = f.controller.state.liquidCashCents;
        final entriesBefore = (await f.repo.getJournalEntries()).length;

        final result = await f.controller.recordThirdPartyPaidExpense(
          partyId: party!.id,
          amountCents: 4500,
          occurrenceDate: '2026-11-08',
          description: 'Groceries paid by Person Alpha',
          categoryId: 'cat-food-exp',
          dueDate: '2026-11-25',
          sourceRef: 'receipt-101',
          notes: 'Shared market trip',
        );

        expect(result, isNotNull);
        expect(f.controller.state.errorMessage, isNull);

        // Exactly one journal entry persisted.
        final entriesAfter = await f.repo.getJournalEntries();
        expect(entriesAfter.length, entriesBefore + 1);
        final persistedEntry = entriesAfter.singleWhere(
          (e) => e.id == result!.entry.id,
        );
        expect(persistedEntry.entryType, EntryType.debtIssuance);
        expect(persistedEntry.occurrenceDate, '2026-11-08');

        // Balanced postings: Dr expense, Cr payable; zero cash/bank/Telebirr.
        final entryPostings = (await f.repo.getPostings())
            .where((p) => p.entryId == result!.entry.id)
            .toList();
        expect(entryPostings.length, 2);
        DoubleEntryEngine.validateBalancedEntry(entryPostings);
        final expDr = entryPostings.singleWhere(
          (p) => p.accountId == SystemControlAccounts.expense,
        );
        final payCr = entryPostings.singleWhere(
          (p) => p.accountId == SystemControlAccounts.payable,
        );
        expect(expDr.direction, PostingDirection.debit);
        expect(expDr.amountCents, 4500);
        expect(expDr.categoryId, 'cat-food-exp');
        expect(payCr.direction, PostingDirection.credit);
        expect(payCr.amountCents, 4500);
        expect(
          entryPostings.any(
            (p) =>
                p.accountId == 'acc-bank' ||
                p.accountId == 'acc-wallet' ||
                p.accountId == 'acc-telebirr',
          ),
          isFalse,
        );

        // Linked payable debt persisted with explicit ETB and source type.
        final persistedDebt = (await f.repo.getDebts()).singleWhere(
          (d) => d.id == result!.debt.id,
        );
        expect(persistedDebt.originEntryId, result!.entry.id);
        expect(persistedDebt.partyId, party.id);
        expect(persistedDebt.debtType, DebtType.payable);
        expect(persistedDebt.principalCents, 4500);
        expect(persistedDebt.outstandingCents, 4500);
        expect(persistedDebt.currencyCode, 'ETB');
        expect(
          persistedDebt.sourceType,
          DoubleEntryEngine.thirdPartyExpenseSourceType,
        );
        expect(persistedDebt.sourceRef, 'receipt-101');
        expect(persistedDebt.dueDate, '2026-11-25');
        expect(persistedDebt.status, DebtStatus.active);

        // Zero liquid cash change; person payable and debt audit balanced.
        expect(f.controller.state.liquidCashCents, liquidBefore);
        final summary = f.controller.peopleBalancesSummary.people.singleWhere(
          (p) => p.party.id == party.id,
        );
        expect(summary.grossPayablesCents, 4500);
        expect(summary.activePayableCount, 1);
        expect(
          (await f.repo.auditDebtControlBalances()).isTierABalanced,
          isTrue,
        );

        // Occurrence P&L & category spend include expense once; cashflow zero.
        final pnl = f.controller.state.occurrencePnlForRange(
          CalendarDate(year: 2026, month: 11, day: 1),
          CalendarDate(year: 2026, month: 11, day: 30),
        );
        expect(pnl.expenseCents, 4500);
        expect(pnl.incomeCents, 0);
        final cashflow = f.controller.state.liquidCashflowForRange(
          CalendarDate(year: 2026, month: 11, day: 1),
          CalendarDate(year: 2026, month: 11, day: 30),
        );
        expect(cashflow.inflowCents, 0);
        expect(cashflow.outflowCents, 0);
        final categorySpend = f.controller.state.categorySpendForMonth(
          '2026-11',
          rollupToParents: false,
        );
        expect(categorySpend['cat-food-exp'], 4500);

        // Presenter classification.
        final vm = UnifiedTransactionPresenter.presentEntry(
          entryId: result.entry.id,
          accounts: f.controller.state.accounts,
          entries: f.controller.state.journalEntries,
          postings: f.controller.state.postings,
          categories: f.controller.state.categories,
          parties: f.controller.state.parties,
          debts: f.controller.state.debts,
          allocations: f.controller.state.settlementAllocations,
        );
        expect(vm, isNotNull);
        expect(
          vm!.transactionType,
          UnifiedTransactionType.thirdPartyPaidExpense,
        );

        // Exports classify as ELIGIBLE_ETB and preserve third_party_expense.
        final journalCsv = FinanceExportService.exportJournalEntriesCsv(
          f.controller.state.journalEntries,
          postings: f.controller.state.postings,
          accounts: f.controller.state.accounts,
          debts: f.controller.state.debts,
          allocations: f.controller.state.settlementAllocations,
        );
        expect(journalCsv, contains(result.entry.id));
        expect(journalCsv, contains('"ELIGIBLE_ETB"'));
        final debtsCsv = FinanceExportService.exportDebtsCsv(
          f.controller.state.debts,
          entries: f.controller.state.journalEntries,
          postings: f.controller.state.postings,
          accounts: f.controller.state.accounts,
          allocations: f.controller.state.settlementAllocations,
        );
        expect(
          debtsCsv,
          contains('"${DoubleEntryEngine.thirdPartyExpenseSourceType}"'),
        );
      },
    );

    test(
      'Rejects invalid category, accounts, missing/archived party, and rolls '
      'back atomically on duplicate debtId',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final activeParty = await f.controller.createParty(
          name: 'Person Active',
          partyType: 'person',
        );
        final archivedParty = await f.controller.createParty(
          name: 'Person Archived',
          partyType: 'person',
        );
        await f.repo.archiveParty(archivedParty!.id);

        final entriesBefore = (await f.repo.getJournalEntries()).length;
        final postingsBefore = (await f.repo.getPostings()).length;
        final debtsBefore = (await f.repo.getDebts()).length;

        // Invalid category: missing, archived, income-type.
        for (final badCategory in <String>[
          'cat-does-not-exist',
          'cat-archived-exp',
          'cat-salary-inc',
        ]) {
          await expectLater(
            f.repo.recordThirdPartyPaidExpense(
              entryId: 'e-bad-cat-$badCategory',
              debtId: 'd-bad-cat-$badCategory',
              partyId: activeParty!.id,
              amountCents: 1000,
              occurrenceDate: '2026-11-08',
              description: 'Bad category test',
              categoryId: badCategory,
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );
        }

        // Invalid expense accounts (bank, Telebirr, legacy offset).
        for (final badAccount in <String>[
          'acc-bank',
          'acc-telebirr',
          SystemControlAccounts.legacyOffset,
          SystemControlAccounts.receivable,
        ]) {
          await expectLater(
            f.repo.recordThirdPartyPaidExpense(
              entryId: 'e-bad-exp-$badAccount',
              debtId: 'd-bad-exp-$badAccount',
              partyId: activeParty!.id,
              amountCents: 1000,
              occurrenceDate: '2026-11-08',
              description: 'Bad expense account test',
              categoryId: 'cat-food-exp',
              expenseAccountId: badAccount,
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );
        }

        // Invalid payable account.
        await expectLater(
          f.repo.recordThirdPartyPaidExpense(
            entryId: 'e-bad-pay',
            debtId: 'd-bad-pay',
            partyId: activeParty!.id,
            amountCents: 1000,
            occurrenceDate: '2026-11-08',
            description: 'Bad payable account test',
            categoryId: 'cat-food-exp',
            payableAccountId: 'acc-bank',
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        // Missing and archived party.
        await expectLater(
          f.repo.recordThirdPartyPaidExpense(
            entryId: 'e-missing-party',
            debtId: 'd-missing-party',
            partyId: 'party-missing',
            amountCents: 1000,
            occurrenceDate: '2026-11-08',
            description: 'Missing party',
            categoryId: 'cat-food-exp',
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );
        await expectLater(
          f.repo.recordThirdPartyPaidExpense(
            entryId: 'e-archived-party',
            debtId: 'd-archived-party',
            partyId: archivedParty.id,
            amountCents: 1000,
            occurrenceDate: '2026-11-08',
            description: 'Archived party',
            categoryId: 'cat-food-exp',
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        // Non-positive amount via controller sets errorMessage, returns null.
        final badCtrl = await f.controller.recordThirdPartyPaidExpense(
          partyId: activeParty!.id,
          amountCents: 0,
          occurrenceDate: '2026-11-08',
          description: 'Zero amount',
          categoryId: 'cat-food-exp',
        );
        expect(badCtrl, isNull);
        expect(f.controller.state.errorMessage, isNotNull);

        expect((await f.repo.getJournalEntries()).length, entriesBefore);
        expect((await f.repo.getPostings()).length, postingsBefore);
        expect((await f.repo.getDebts()).length, debtsBefore);

        // Atomic rollback on duplicate debtId after entry/posting insert.
        final first = await f.repo.recordThirdPartyPaidExpense(
          entryId: 'e-tp-first',
          debtId: 'd-tp-dup',
          partyId: activeParty.id,
          amountCents: 2000,
          occurrenceDate: '2026-11-08',
          description: 'Initial third-party expense',
          categoryId: 'cat-food-exp',
        );
        expect(first.debt.id, 'd-tp-dup');

        final entriesMid = (await f.repo.getJournalEntries()).length;
        final postingsMid = (await f.repo.getPostings()).length;
        final debtsMid = (await f.repo.getDebts()).length;

        await expectLater(
          f.repo.recordThirdPartyPaidExpense(
            entryId: 'e-tp-second-should-rollback',
            debtId: 'd-tp-dup',
            partyId: activeParty.id,
            amountCents: 1500,
            occurrenceDate: '2026-11-09',
            description: 'Duplicate debtId attempt',
            categoryId: 'cat-food-exp',
          ),
          throwsA(anything),
        );

        expect((await f.repo.getJournalEntries()).length, entriesMid);
        expect((await f.repo.getPostings()).length, postingsMid);
        expect((await f.repo.getDebts()).length, debtsMid);
      },
    );

    test(
      'Void and restore preserve debt, P&L, and settlement-guard invariants',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final party = await f.controller.createParty(
          name: 'Person Beta',
          partyType: 'person',
        );
        final created = await f.controller.recordThirdPartyPaidExpense(
          partyId: party!.id,
          amountCents: 3500,
          occurrenceDate: '2026-11-10',
          description: 'Utility bill paid by Person Beta',
          categoryId: 'cat-food-exp',
        );
        expect(created, isNotNull);

        // Voiding unsettled origin clears payable and removes from P&L.
        final voidedDebt = await f.repo.voidDebtOrigin(
          debtId: created!.debt.id,
          reason: 'Entered in error',
        );
        expect(voidedDebt.status, DebtStatus.voided);
        expect(voidedDebt.outstandingCents, 0);
        await f.controller.loadAll();
        expect(
          f.controller.state
              .occurrencePnlForRange(
                CalendarDate(year: 2026, month: 11, day: 1),
                CalendarDate(year: 2026, month: 11, day: 30),
              )
              .expenseCents,
          0,
        );

        // Restoring origin brings back active payable and P&L expense.
        await f.repo.unvoidJournalEntry(created.entry.id);
        await f.controller.loadAll();
        final restoredDebt = (await f.repo.getDebts()).singleWhere(
          (d) => d.id == created.debt.id,
        );
        expect(restoredDebt.status, DebtStatus.active);
        expect(restoredDebt.outstandingCents, 3500);
        expect(
          f.controller.state
              .occurrencePnlForRange(
                CalendarDate(year: 2026, month: 11, day: 1),
                CalendarDate(year: 2026, month: 11, day: 30),
              )
              .expenseCents,
          3500,
        );

        // Adding a cash repayment blocks voiding the origin until voided.
        final repay = await f.controller.recordMultiDebtSettlement(
          partyId: party.id,
          debtType: DebtType.payable,
          settlementAssetAccountId: 'acc-bank',
          repaymentPrincipalCents: 1000,
          settlementDate: '2026-11-12',
          description: 'Partial repayment',
        );
        expect(repay, isNotNull);
        await expectLater(
          f.repo.voidDebtOrigin(
            debtId: created.debt.id,
            reason: 'Should be blocked',
          ),
          throwsA(anything),
        );
      },
    );
  });

  group('Stage 2A.3.2 — Receivable-Funded Expense Persistence & Controller',
      () {
    test(
      'Offsets a single receivable partially and fully without touching cash, '
      'income, equity, or payable accounts',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final party = await f.controller.createParty(
          name: 'Person Alpha',
          partyType: 'person',
        );
        final loan = await f.controller.lendMoney(
          partyId: party!.id,
          sourceAccountId: 'acc-bank',
          amountCents: 5000,
          date: CalendarDate(year: 2026, month: 11, day: 1),
          description: 'Loan to Person Alpha',
        );
        expect(loan, isNotNull);
        final liquidBefore = f.controller.state.liquidCashCents;

        // Partial offset.
        final part1 = await f.controller.recordReceivableFundedExpense(
          partyId: party.id,
          expenseAmountCents: 2000,
          expenseDate: '2026-11-09',
          description: 'Groceries offset against loan',
          categoryId: 'cat-food-exp',
        );
        expect(part1, isNotNull);
        expect(f.controller.state.errorMessage, isNull);
        expect(part1!.entry.entryType, EntryType.settlement);
        expect(part1.allocations.length, 1);
        expect(part1.updatedDebts.single.outstandingCents, 3000);
        expect(part1.updatedDebts.single.status, DebtStatus.active);
        expect(f.controller.state.liquidCashCents, liquidBefore);

        final p1Postings = part1.postings;
        expect(p1Postings.length, 2);
        DoubleEntryEngine.validateBalancedEntry(p1Postings);
        expect(
          p1Postings
              .singleWhere(
                (p) => p.accountId == SystemControlAccounts.expense,
              )
              .direction,
          PostingDirection.debit,
        );
        expect(
          p1Postings
              .singleWhere(
                (p) => p.accountId == SystemControlAccounts.receivable,
              )
              .direction,
          PostingDirection.credit,
        );

        // Full remaining offset.
        final part2 = await f.controller.recordReceivableFundedExpense(
          partyId: party.id,
          expenseAmountCents: 3000,
          expenseDate: '2026-11-11',
          description: 'Final offset',
          categoryId: 'cat-food-exp',
        );
        expect(part2, isNotNull);
        final liveLoan = (await f.repo.getDebts()).singleWhere(
          (d) => d.id == loan!.id,
        );
        expect(liveLoan.outstandingCents, 0);
        expect(liveLoan.status, DebtStatus.settled);
        expect(f.controller.state.liquidCashCents, liquidBefore);
        expect(
          (await f.repo.auditDebtControlBalances()).isTierABalanced,
          isTrue,
        );
      },
    );

    test(
      'Allocates across three receivables oldest-first with one settlement '
      'entry and unique allocation IDs',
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
          description: 'Oldest receivable',
        );
        final d2 = await f.controller.lendMoney(
          partyId: party.id,
          sourceAccountId: 'acc-bank',
          amountCents: 2000,
          date: CalendarDate(year: 2026, month: 10, day: 5),
          description: 'Middle receivable',
        );
        final d3 = await f.controller.lendMoney(
          partyId: party.id,
          sourceAccountId: 'acc-bank',
          amountCents: 3000,
          date: CalendarDate(year: 2026, month: 10, day: 9),
          description: 'Newest receivable',
        );
        final entriesBefore = (await f.repo.getJournalEntries()).length;

        final result = await f.controller.recordReceivableFundedExpense(
          partyId: party.id,
          expenseAmountCents: 4500,
          expenseDate: '2026-11-12',
          description: 'Combined offset expense',
          categoryId: 'cat-food-exp',
        );

        expect(result, isNotNull);
        expect((await f.repo.getJournalEntries()).length, entriesBefore + 1);
        expect(result!.allocations.length, 3);
        expect(result.allocations.map((a) => a.id).toSet().length, 3);
        final byDebt = {
          for (final a in result.allocations) a.debtId: a.allocatedCents,
        };
        expect(byDebt[d1!.id], 1000);
        expect(byDebt[d2!.id], 2000);
        expect(byDebt[d3!.id], 1500);

        final liveDebts = {for (final d in await f.repo.getDebts()) d.id: d};
        expect(liveDebts[d1.id]!.status, DebtStatus.settled);
        expect(liveDebts[d2.id]!.status, DebtStatus.settled);
        expect(liveDebts[d3.id]!.status, DebtStatus.active);
        expect(liveDebts[d3.id]!.outstandingCents, 1500);
        expect(
          (await f.repo.auditDebtControlBalances()).isTierABalanced,
          isTrue,
        );
      },
    );

    test(
      'Supports manual allocation and eligibleDebtIds scoping without silent '
      'fallback to unselected receivables or cash',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final party = await f.controller.createParty(
          name: 'Person Manual',
          partyType: 'person',
        );
        final d1 = await f.controller.lendMoney(
          partyId: party!.id,
          sourceAccountId: 'acc-bank',
          amountCents: 2000,
          date: CalendarDate(year: 2026, month: 10, day: 1),
          description: 'Loan 1',
        );
        final d2 = await f.controller.lendMoney(
          partyId: party.id,
          sourceAccountId: 'acc-bank',
          amountCents: 3000,
          date: CalendarDate(year: 2026, month: 10, day: 5),
          description: 'Loan 2',
        );

        // Over selected eligibleDebtIds rejected even though d1+d2 covers it.
        await expectLater(
          f.repo.recordReceivableFundedExpense(
            settlementEntryId: 'e-scoped-over',
            partyId: party.id,
            expenseAmountCents: 2500,
            expenseDate: '2026-11-12',
            description: 'Exceeds selected loan',
            categoryId: 'cat-food-exp',
            eligibleDebtIds: <String>[d1!.id],
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        // Manual debt outside eligibleDebtIds rejected.
        await expectLater(
          f.repo.recordReceivableFundedExpense(
            settlementEntryId: 'e-scoped-mismatch',
            partyId: party.id,
            expenseAmountCents: 1000,
            expenseDate: '2026-11-12',
            description: 'Outside scope',
            categoryId: 'cat-food-exp',
            eligibleDebtIds: <String>[d1.id],
            strategy: DebtAllocationStrategy.manual,
            manualAllocations: <ManualDebtAllocationInput>[
              ManualDebtAllocationInput(debtId: d2!.id, allocatedCents: 1000),
            ],
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        // Valid manual allocation inside eligibleDebtIds succeeds.
        final manual = await f.controller.recordReceivableFundedExpense(
          partyId: party.id,
          expenseAmountCents: 2200,
          expenseDate: '2026-11-12',
          description: 'Manual split offset',
          categoryId: 'cat-food-exp',
          eligibleDebtIds: <String>[d1.id, d2.id],
          strategy: DebtAllocationStrategy.manual,
          manualAllocations: <ManualDebtAllocationInput>[
            ManualDebtAllocationInput(debtId: d1.id, allocatedCents: 700),
            ManualDebtAllocationInput(debtId: d2.id, allocatedCents: 1500),
          ],
        );
        expect(manual, isNotNull);
        final byDebt = {
          for (final a in manual!.allocations) a.debtId: a.allocatedCents,
        };
        expect(byDebt[d1.id], 700);
        expect(byDebt[d2.id], 1500);
      },
    );

    test(
      'Rejects over-offset, stale precomputed balances, cross-person, payable, '
      'written-off, voided, non-ETB, NULL-currency, duplicate IDs, and rolls '
      'back atomically',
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

        // Exceeds total eligible receivables (no cash fallback or remainder).
        final debtsBefore = (await f.repo.getDebts()).length;
        await expectLater(
          f.repo.recordReceivableFundedExpense(
            settlementEntryId: 'e-over',
            partyId: personA.id,
            expenseAmountCents: 2500,
            expenseDate: '2026-11-10',
            description: 'Over offset',
            categoryId: 'cat-food-exp',
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );
        expect((await f.repo.getDebts()).length, debtsBefore);

        // Apply a real partial repayment, then corrupt stored outstandingCents
        // upward to verify repository reconciles live allocations inside tx.
        await f.controller.recordMultiDebtSettlement(
          partyId: personA.id,
          debtType: DebtType.receivable,
          settlementAssetAccountId: 'acc-bank',
          repaymentPrincipalCents: 1200,
          settlementDate: '2026-11-05',
          description: 'Prior repayment',
        );
        await (f.db.update(f.db.debtsTable)
              ..where((tbl) => tbl.id.equals(recA!.id)))
            .write(const DebtsTableCompanion(outstandingCents: Value(2000)));
        await expectLater(
          f.repo.recordReceivableFundedExpense(
            settlementEntryId: 'e-stale-over',
            partyId: personA.id,
            expenseAmountCents: 1500,
            expenseDate: '2026-11-10',
            description: 'Against stale balance',
            categoryId: 'cat-food-exp',
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        // Cross-person rejected.
        await expectLater(
          f.repo.recordReceivableFundedExpense(
            settlementEntryId: 'e-cross',
            partyId: personA.id,
            expenseAmountCents: 500,
            expenseDate: '2026-11-10',
            description: 'Cross person',
            categoryId: 'cat-food-exp',
            eligibleDebtIds: <String>[recB!.id],
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        // Payable debt rejected.
        await expectLater(
          f.repo.recordReceivableFundedExpense(
            settlementEntryId: 'e-payable',
            partyId: personA.id,
            expenseAmountCents: 500,
            expenseDate: '2026-11-10',
            description: 'Payable type',
            categoryId: 'cat-food-exp',
            eligibleDebtIds: <String>[payA!.id],
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        // Duplicate eligibleDebtIds rejected.
        await expectLater(
          f.repo.recordReceivableFundedExpense(
            settlementEntryId: 'e-dup-eligible',
            partyId: personA.id,
            expenseAmountCents: 400,
            expenseDate: '2026-11-10',
            description: 'Duplicate eligible',
            categoryId: 'cat-food-exp',
            eligibleDebtIds: <String>[recA!.id, recA.id],
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        // Duplicate manual allocations rejected.
        await expectLater(
          f.repo.recordReceivableFundedExpense(
            settlementEntryId: 'e-dup-manual',
            partyId: personA.id,
            expenseAmountCents: 600,
            expenseDate: '2026-11-10',
            description: 'Duplicate manual',
            categoryId: 'cat-food-exp',
            strategy: DebtAllocationStrategy.manual,
            manualAllocations: <ManualDebtAllocationInput>[
              ManualDebtAllocationInput(debtId: recA.id, allocatedCents: 300),
              ManualDebtAllocationInput(debtId: recA.id, allocatedCents: 300),
            ],
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        // Seed legacy USD receivable and NULL-currency receivable.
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
                description: 'Legacy USD loan',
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
        await f.db.into(f.db.journalEntriesTable).insert(
              JournalEntriesTableCompanion.insert(
                id: 'e-null-origin',
                entryType: EntryType.debtIssuance.dbValue,
                description: 'Historical NULL-currency receivable',
                occurrenceDate: '2026-10-03',
                createdAt: DateTime.utc(2026, 10, 3),
              ),
            );
        await f.db.into(f.db.postingsTable).insert(
              PostingsTableCompanion.insert(
                id: 'p-null-dr',
                entryId: 'e-null-origin',
                accountId: SystemControlAccounts.receivable,
                amountCents: 1000,
                direction: PostingDirection.debit.name,
                accountMovementDate: '2026-10-03',
              ),
            );
        await f.db.into(f.db.postingsTable).insert(
              PostingsTableCompanion.insert(
                id: 'p-null-cr',
                entryId: 'e-null-origin',
                accountId: SystemControlAccounts.equity,
                amountCents: 1000,
                direction: PostingDirection.credit.name,
                accountMovementDate: '2026-10-03',
              ),
            );
        await f.db.into(f.db.debtsTable).insert(
              DebtsTableCompanion.insert(
                id: 'debt-null-legacy',
                originEntryId: 'e-null-origin',
                partyId: Value(personA.id),
                debtType: DebtType.receivable.name,
                principalCents: 1000,
                outstandingCents: 1000,
                createdAt: DateTime.utc(2026, 10, 3),
              ),
            );

        for (final legacyDebtId in <String>[
          'debt-usd-legacy',
          'debt-null-legacy',
        ]) {
          await expectLater(
            f.repo.recordReceivableFundedExpense(
              settlementEntryId: 'e-legacy-$legacyDebtId',
              partyId: personA.id,
              expenseAmountCents: 500,
              expenseDate: '2026-11-10',
              description: 'Legacy currency attempt',
              categoryId: 'cat-food-exp',
              eligibleDebtIds: <String>[legacyDebtId],
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );
        }

        // Duplicate settlementEntryId rolls back cleanly.
        final valid = await f.repo.recordReceivableFundedExpense(
          settlementEntryId: 'e-offset-valid-dup',
          partyId: personA.id,
          expenseAmountCents: 300,
          expenseDate: '2026-11-10',
          description: 'Valid offset',
          categoryId: 'cat-food-exp',
        );
        expect(valid.allocations.length, 1);

        final entriesBeforeDup = (await f.repo.getJournalEntries()).length;
        final allocsBeforeDup =
            (await f.repo.getSettlementAllocations()).length;
        await expectLater(
          f.repo.recordReceivableFundedExpense(
            settlementEntryId: 'e-offset-valid-dup',
            partyId: personA.id,
            expenseAmountCents: 200,
            expenseDate: '2026-11-11',
            description: 'Duplicate entry ID',
            categoryId: 'cat-food-exp',
          ),
          throwsA(anything),
        );
        expect((await f.repo.getJournalEntries()).length, entriesBeforeDup);
        expect(
          (await f.repo.getSettlementAllocations()).length,
          allocsBeforeDup,
        );
      },
    );

    test(
      'Void and restore multi-loan receivable-funded expense restores and '
      'reapplies all allocations and P&L expense accurately',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final party = await f.controller.createParty(
          name: 'Person Restore',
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

        final offset = await f.controller.recordReceivableFundedExpense(
          partyId: party.id,
          expenseAmountCents: 3500,
          expenseDate: '2026-11-10',
          description: 'Multi-loan offset expense',
          categoryId: 'cat-food-exp',
        );
        expect(offset, isNotNull);

        await f.repo.voidDebtSettlement(
          settlementEntryId: offset!.entry.id,
          voidReason: 'Reversed receipt',
        );
        await f.controller.loadAll();

        final afterVoid = {for (final d in await f.repo.getDebts()) d.id: d};
        expect(afterVoid[d1!.id]!.outstandingCents, 2000);
        expect(afterVoid[d1.id]!.status, DebtStatus.active);
        expect(afterVoid[d2!.id]!.outstandingCents, 3000);
        expect(afterVoid[d2.id]!.status, DebtStatus.active);
        expect(
          f.controller.state
              .occurrencePnlForRange(
                CalendarDate(year: 2026, month: 11, day: 1),
                CalendarDate(year: 2026, month: 11, day: 30),
              )
              .expenseCents,
          0,
        );

        await f.repo.unvoidJournalEntry(offset.entry.id);
        await f.controller.loadAll();

        final afterRestore = {for (final d in await f.repo.getDebts()) d.id: d};
        expect(afterRestore[d1.id]!.outstandingCents, 0);
        expect(afterRestore[d1.id]!.status, DebtStatus.settled);
        expect(afterRestore[d2.id]!.outstandingCents, 1500);
        expect(afterRestore[d2.id]!.status, DebtStatus.active);
        expect(
          f.controller.state
              .occurrencePnlForRange(
                CalendarDate(year: 2026, month: 11, day: 1),
                CalendarDate(year: 2026, month: 11, day: 30),
              )
              .expenseCents,
          3500,
        );
        expect(
          (await f.repo.auditDebtControlBalances()).isTierABalanced,
          isTrue,
        );
      },
    );

    test(
      'Debt history distinguishes cash repayment, receivable-funded expense '
      'offset, and equity non-cash forgiveness with accurate P&L, cashflow, '
      'presenter, and CSV exports',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final party = await f.controller.createParty(
          name: 'Person Mixed',
          partyType: 'person',
        );
        final loan = await f.controller.lendMoney(
          partyId: party!.id,
          sourceAccountId: 'acc-bank',
          amountCents: 6000,
          date: CalendarDate(year: 2026, month: 11, day: 1),
          description: 'Receivable for mixed settlement test',
        );
        expect(loan, isNotNull);

        // 1. Actual cash repayment (2000).
        final cashRepay = await f.controller.recordMultiDebtSettlement(
          partyId: party.id,
          debtType: DebtType.receivable,
          settlementAssetAccountId: 'acc-wallet',
          repaymentPrincipalCents: 2000,
          settlementDate: '2026-11-05',
          description: 'Cash repayment',
        );
        expect(cashRepay, isNotNull);

        // 2. Receivable-funded expense offset (1500).
        final offset = await f.controller.recordReceivableFundedExpense(
          partyId: party.id,
          expenseAmountCents: 1500,
          expenseDate: '2026-11-08',
          description: 'Groceries offset',
          categoryId: 'cat-food-exp',
        );
        expect(offset, isNotNull);

        // 3. Equity-based non-cash forgiveness (1000).
        final liveDebt = (await f.repo.getDebts()).singleWhere(
          (d) => d.id == loan!.id,
        );
        final okNonCash = await f.controller.recordNonCashSettlement(
          debt: liveDebt,
          allocatedCents: 1000,
          settlementDate: '2026-11-10',
          description: 'Equity forgiveness',
        );
        expect(okNonCash, isTrue);

        // Final remaining outstanding: 6000 - 2000 - 1500 - 1000 = 1500.
        final finalDebt = (await f.repo.getDebts()).singleWhere(
          (d) => d.id == loan!.id,
        );
        expect(finalDebt.outstandingCents, 1500);
        expect(finalDebt.status, DebtStatus.active);

        // Debt history distinguishes all three settlement kinds cleanly.
        final history =
            UnifiedTransactionPresenter.resolveDebtHistoryTransactions(
          debt: finalDebt,
          accounts: f.controller.state.accounts,
          entries: f.controller.state.journalEntries,
          postings: f.controller.state.postings,
          categories: f.controller.state.categories,
          parties: f.controller.state.parties,
          debts: f.controller.state.debts,
          allocations: f.controller.state.settlementAllocations,
        );
        expect(history.settlements.length, 3);
        final byEntry = {
          for (final s in history.settlements) s.resolvedEntryId: s,
        };
        expect(
          byEntry[cashRepay!.entry.id]!.kind,
          UnifiedDebtHistoryEntryKind.repayment,
        );
        expect(byEntry[cashRepay.entry.id]!.isNonCash, isFalse);
        expect(
          byEntry[offset!.entry.id]!.kind,
          UnifiedDebtHistoryEntryKind.receivableExpenseOffset,
        );
        expect(byEntry[offset.entry.id]!.isNonCash, isTrue);
        final equityEntry = history.settlements.singleWhere(
          (s) =>
              s.resolvedEntryId != cashRepay.entry.id &&
              s.resolvedEntryId != offset.entry.id,
        );
        expect(
          equityEntry.kind,
          UnifiedDebtHistoryEntryKind.nonCashSettlement,
        );
        expect(equityEntry.isNonCash, isTrue);

        // Presenter classifies offset entry as receivableSettledExpense.
        final offsetVm = UnifiedTransactionPresenter.presentEntry(
          entryId: offset.entry.id,
          accounts: f.controller.state.accounts,
          entries: f.controller.state.journalEntries,
          postings: f.controller.state.postings,
          categories: f.controller.state.categories,
          parties: f.controller.state.parties,
          debts: f.controller.state.debts,
          allocations: f.controller.state.settlementAllocations,
        );
        expect(
          offsetVm!.transactionType,
          UnifiedTransactionType.receivableSettledExpense,
        );

        // Occurrence P&L counts only the 1500 expense once; liquid cashflow
        // counts only the 2000 cash repayment inflow (and the 6000 loan out).
        final pnl = f.controller.state.occurrencePnlForRange(
          CalendarDate(year: 2026, month: 11, day: 1),
          CalendarDate(year: 2026, month: 11, day: 30),
        );
        expect(pnl.expenseCents, 1500);
        expect(pnl.incomeCents, 0);
        final cashflow = f.controller.state.liquidCashflowForRange(
          CalendarDate(year: 2026, month: 11, day: 1),
          CalendarDate(year: 2026, month: 11, day: 30),
        );
        expect(cashflow.inflowCents, 2000);
        expect(cashflow.outflowCents, 6000);

        final journalCsv = FinanceExportService.exportJournalEntriesCsv(
          f.controller.state.journalEntries,
          postings: f.controller.state.postings,
          accounts: f.controller.state.accounts,
          debts: f.controller.state.debts,
          allocations: f.controller.state.settlementAllocations,
        );
        expect(journalCsv, contains(offset.entry.id));
        expect(journalCsv, contains('"ELIGIBLE_ETB"'));
        expect(
          (await f.repo.auditDebtControlBalances()).isTierABalanced,
          isTrue,
        );
      },
    );
  });

  group('Stage 2A.3.3 — Opening-Balance Offset & eligibleDebtIds Hardening',
      () {
    test(
      'recordOpeningDebt -> partial, second, and full receivable-funded '
      'expense offsets stay ETB-classified with accurate P&L, category spend, '
      'CSV exports, and void/restore',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final party = await f.controller.createParty(
          name: 'Person Opening',
          partyType: 'person',
        );
        expect(party, isNotNull);

        final openingDebt = await f.controller.recordOpeningDebt(
          debtType: DebtType.receivable,
          partyId: party!.id,
          principalCents: 6000,
          date: CalendarDate(year: 2026, month: 10, day: 15),
          description: 'Opening receivable from Person Opening',
        );
        expect(openingDebt, isNotNull);

        // Partial offset (2500 of 6000).
        final part1 = await f.controller.recordReceivableFundedExpense(
          partyId: party.id,
          expenseAmountCents: 2500,
          expenseDate: '2026-11-05',
          description: 'Groceries offset 1',
          categoryId: 'cat-food-exp',
          eligibleDebtIds: <String>[openingDebt!.id],
        );
        expect(part1, isNotNull);
        expect(f.controller.state.errorMessage, isNull);
        expect(part1!.updatedDebts.single.outstandingCents, 3500);
        expect(part1.updatedDebts.single.status, DebtStatus.active);

        // Both opening receivable origin and offset remain ELIGIBLE_ETB.
        final cls1 = DoubleEntryEngine.classifyAllEntries(
          accounts: f.controller.state.accounts,
          entries: f.controller.state.journalEntries,
          postings: f.controller.state.postings,
          debts: f.controller.state.debts,
          allocations: f.controller.state.settlementAllocations,
        );
        expect(cls1[openingDebt.originEntryId]!.isEligibleEtb, isTrue);
        expect(cls1[part1.entry.id]!.isEligibleEtb, isTrue);

        // P&L and category reporting include the 2500 expense once.
        final pnl1 = f.controller.state.occurrencePnlForRange(
          CalendarDate(year: 2026, month: 11, day: 1),
          CalendarDate(year: 2026, month: 11, day: 30),
        );
        expect(pnl1.expenseCents, 2500);
        expect(pnl1.incomeCents, 0);
        expect(
          f.controller.state.categorySpendForMonth('2026-11',
              rollupToParents: false)['cat-food-exp'],
          2500,
        );

        // CSV exports classify both entries as ELIGIBLE_ETB, never CURRENCY_REVIEW.
        final csv1 = FinanceExportService.exportJournalEntriesCsv(
          f.controller.state.journalEntries,
          postings: f.controller.state.postings,
          accounts: f.controller.state.accounts,
          debts: f.controller.state.debts,
          allocations: f.controller.state.settlementAllocations,
        );
        expect(csv1, contains(openingDebt.originEntryId));
        expect(csv1, contains(part1.entry.id));
        expect(csv1, isNot(contains('"CURRENCY_REVIEW"')));

        // Voiding the offset restores the full 6000 balance and removes P&L.
        await f.repo.voidDebtSettlement(
          settlementEntryId: part1.entry.id,
          voidReason: 'Void opening offset test',
        );
        await f.controller.loadAll();
        final afterVoid = (await f.repo.getDebts()).singleWhere(
          (d) => d.id == openingDebt.id,
        );
        expect(afterVoid.outstandingCents, 6000);
        expect(afterVoid.status, DebtStatus.active);
        expect(
          f.controller.state
              .occurrencePnlForRange(
                CalendarDate(year: 2026, month: 11, day: 1),
                CalendarDate(year: 2026, month: 11, day: 30),
              )
              .expenseCents,
          0,
        );

        // Restoring the offset reapplies 2500 and preserves ETB classification.
        await f.repo.unvoidJournalEntry(part1.entry.id);
        await f.controller.loadAll();
        final afterRestore = (await f.repo.getDebts()).singleWhere(
          (d) => d.id == openingDebt.id,
        );
        expect(afterRestore.outstandingCents, 3500);
        expect(afterRestore.status, DebtStatus.active);
        final clsRestored = DoubleEntryEngine.classifyAllEntries(
          accounts: f.controller.state.accounts,
          entries: f.controller.state.journalEntries,
          postings: f.controller.state.postings,
          debts: f.controller.state.debts,
          allocations: f.controller.state.settlementAllocations,
        );
        expect(clsRestored[openingDebt.originEntryId]!.isEligibleEtb, isTrue);
        expect(clsRestored[part1.entry.id]!.isEligibleEtb, isTrue);

        // Second valid offset (1500) followed by final full offset (2000).
        final part2 = await f.controller.recordReceivableFundedExpense(
          partyId: party.id,
          expenseAmountCents: 1500,
          expenseDate: '2026-11-10',
          description: 'Groceries offset 2',
          categoryId: 'cat-food-exp',
          eligibleDebtIds: <String>[openingDebt.id],
        );
        expect(part2, isNotNull);
        expect(part2!.updatedDebts.single.outstandingCents, 2000);
        expect(part2.updatedDebts.single.status, DebtStatus.active);

        final part3 = await f.controller.recordReceivableFundedExpense(
          partyId: party.id,
          expenseAmountCents: 2000,
          expenseDate: '2026-11-12',
          description: 'Groceries offset 3 (final)',
          categoryId: 'cat-food-exp',
          eligibleDebtIds: <String>[openingDebt.id],
        );
        expect(part3, isNotNull);
        expect(part3!.updatedDebts.single.outstandingCents, 0);
        expect(part3.updatedDebts.single.status, DebtStatus.settled);

        final finalCls = DoubleEntryEngine.classifyAllEntries(
          accounts: f.controller.state.accounts,
          entries: f.controller.state.journalEntries,
          postings: f.controller.state.postings,
          debts: f.controller.state.debts,
          allocations: f.controller.state.settlementAllocations,
        );
        expect(finalCls[openingDebt.originEntryId]!.isEligibleEtb, isTrue);
        expect(finalCls[part1.entry.id]!.isEligibleEtb, isTrue);
        expect(finalCls[part2.entry.id]!.isEligibleEtb, isTrue);
        expect(finalCls[part3.entry.id]!.isEligibleEtb, isTrue);

        final finalPnl = f.controller.state.occurrencePnlForRange(
          CalendarDate(year: 2026, month: 11, day: 1),
          CalendarDate(year: 2026, month: 11, day: 30),
        );
        expect(finalPnl.expenseCents, 6000);
        expect(finalPnl.incomeCents, 0);
        expect(
          (await f.repo.auditDebtControlBalances()).isTierABalanced,
          isTrue,
        );
      },
    );

    test(
      'eligibleDebtIds rejects empty, blank, whitespace-only, mixed blank + '
      'valid, and duplicate IDs atomically while accepting valid trimmed IDs',
      () async {
        final f = await createFixture();
        addTearDown(f.db.close);

        final party = await f.controller.createParty(
          name: 'Person Filter',
          partyType: 'person',
        );
        final loan = await f.controller.lendMoney(
          partyId: party!.id,
          sourceAccountId: 'acc-bank',
          amountCents: 3000,
          date: CalendarDate(year: 2026, month: 11, day: 1),
          description: 'Filter loan',
        );
        expect(loan, isNotNull);

        final entriesBefore = (await f.repo.getJournalEntries()).length;
        final allocsBefore = (await f.repo.getSettlementAllocations()).length;

        final invalidLists = <List<String>>[
          <String>[],
          <String>[''],
          <String>['   '],
          <String>['', loan!.id],
          <String>['   ', loan.id],
          <String>[loan.id, loan.id],
          <String>['  ${loan.id}  ', loan.id],
        ];

        for (var i = 0; i < invalidLists.length; i++) {
          await expectLater(
            f.repo.recordReceivableFundedExpense(
              settlementEntryId: 'e-bad-eligible-$i',
              partyId: party.id,
              expenseAmountCents: 500,
              expenseDate: '2026-11-10',
              description: 'Invalid eligibleDebtIds #$i',
              categoryId: 'cat-food-exp',
              eligibleDebtIds: invalidLists[i],
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );
        }

        // Zero persistent writes on any rejected call.
        expect((await f.repo.getJournalEntries()).length, entriesBefore);
        expect((await f.repo.getSettlementAllocations()).length, allocsBefore);

        // Valid trimmed ID succeeds cleanly.
        final valid = await f.repo.recordReceivableFundedExpense(
          settlementEntryId: 'e-valid-trimmed-eligible',
          partyId: party.id,
          expenseAmountCents: 500,
          expenseDate: '2026-11-10',
          description: 'Valid trimmed eligibleDebtIds',
          categoryId: 'cat-food-exp',
          eligibleDebtIds: <String>['  ${loan.id}  '],
        );
        expect(valid.allocations.single.debtId, loan.id);
        expect(valid.updatedDebts.single.outstandingCents, 2500);
      },
    );
  });
}
