import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/domain/finance/finance_models.dart';
import 'package:personal_management_app/domain/finance/unified_transaction_presenter.dart';

void main() {
  group('Stage 2A.3.1 — Third-Party-Paid & Receivable-Funded Expense', () {
    late AccountModel bankEtb;
    late AccountModel telebirrEtb;
    late AccountModel cashEtb;
    late AccountModel usdBank;
    late AccountModel usdExpense;
    late AccountModel sysEquity;
    late AccountModel sysIncome;
    late AccountModel sysExpense;
    late AccountModel sysReceivable;
    late AccountModel sysPayable;
    late AccountModel sysLegacyOffset;
    late List<AccountModel> accounts;
    late List<TransactionCategoryModel> categories;
    late PartyModel personA;
    late PartyModel personB;

    setUp(() {
      bankEtb = AccountModel(
        id: 'acc-bank-etb',
        name: 'Primary Bank',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
      );
      telebirrEtb = AccountModel(
        id: 'acc-telebirr-etb',
        name: 'Telebirr Wallet',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
      );
      cashEtb = AccountModel(
        id: 'acc-cash-etb',
        name: 'Cash',
        type: AccountType.asset,
        subType: AccountSubType.cash,
        currencyCode: 'ETB',
      );
      usdBank = AccountModel(
        id: 'acc-usd-bank',
        name: 'USD Bank',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'USD',
      );
      usdExpense = AccountModel(
        id: 'acc-usd-exp',
        name: 'USD Expense',
        type: AccountType.expense,
        subType: AccountSubType.nominalExpense,
        currencyCode: 'USD',
      );
      sysEquity = AccountModel(
        id: SystemControlAccounts.equity,
        name: 'Opening Equity',
        type: AccountType.equity,
        subType: AccountSubType.openingEquity,
        isSystem: true,
      );
      sysIncome = AccountModel(
        id: SystemControlAccounts.income,
        name: 'Income Control',
        type: AccountType.income,
        subType: AccountSubType.nominalIncome,
        isSystem: true,
      );
      sysExpense = AccountModel(
        id: SystemControlAccounts.expense,
        name: 'Expense Control',
        type: AccountType.expense,
        subType: AccountSubType.nominalExpense,
        isSystem: true,
      );
      sysReceivable = AccountModel(
        id: SystemControlAccounts.receivable,
        name: 'Receivable Control',
        type: AccountType.asset,
        subType: AccountSubType.receivable,
        isSystem: true,
      );
      sysPayable = AccountModel(
        id: SystemControlAccounts.payable,
        name: 'Payable Control',
        type: AccountType.liability,
        subType: AccountSubType.payable,
        isSystem: true,
      );
      sysLegacyOffset = AccountModel(
        id: SystemControlAccounts.legacyOffset,
        name: 'Legacy Clearing Offset',
        type: AccountType.equity,
        subType: AccountSubType.legacyClearing,
        isSystem: true,
      );
      accounts = <AccountModel>[
        bankEtb,
        telebirrEtb,
        cashEtb,
        usdBank,
        usdExpense,
        sysEquity,
        sysIncome,
        sysExpense,
        sysReceivable,
        sysPayable,
        sysLegacyOffset,
      ];
      categories = <TransactionCategoryModel>[
        TransactionCategoryModel(
          id: 'cat-food',
          name: 'Food',
          type: 'expense',
        ),
        TransactionCategoryModel(
          id: 'cat-transport',
          name: 'Transport',
          type: 'expense',
        ),
        TransactionCategoryModel(
          id: 'cat-other-exp',
          name: 'Other',
          type: 'expense',
        ),
        TransactionCategoryModel(
          id: 'cat-archived-exp',
          name: 'Old Expense',
          type: 'expense',
          isArchived: true,
        ),
        TransactionCategoryModel(
          id: 'cat-salary',
          name: 'Salary',
          type: 'income',
        ),
      ];
      personA = PartyModel(id: 'party-a', name: 'Person A');
      personB = PartyModel(id: 'party-b', name: 'Person B');
    });

    ({
      JournalEntryModel entry,
      List<PostingModel> postings,
      DebtModel debt,
    }) buildReceivable({
      required String entryId,
      required String debtId,
      required String partyId,
      required int amountCents,
      required String occurrenceDate,
      required DateTime createdAtUtc,
      String? sourceAccountId,
      String currencyCode = 'ETB',
      String description = 'Loan issued',
      DebtStatus status = DebtStatus.active,
      String? writeOffEntryId,
    }) {
      final entry = JournalEntryModel(
        id: entryId,
        entryType: EntryType.debtIssuance,
        description: description,
        occurrenceDate: occurrenceDate,
        createdAt: createdAtUtc,
      );
      final postings = <PostingModel>[
        PostingModel(
          id: '$entryId-dr-rec',
          entryId: entryId,
          accountId: SystemControlAccounts.receivable,
          amountCents: amountCents,
          direction: PostingDirection.debit,
          accountMovementDate: occurrenceDate,
        ),
        PostingModel(
          id: '$entryId-cr-cash',
          entryId: entryId,
          accountId: sourceAccountId ?? bankEtb.id,
          amountCents: amountCents,
          direction: PostingDirection.credit,
          accountMovementDate: occurrenceDate,
        ),
      ];
      final debt = DebtModel(
        id: debtId,
        originEntryId: entryId,
        partyId: partyId,
        debtType: DebtType.receivable,
        principalCents: amountCents,
        outstandingCents: amountCents,
        description: description,
        currencyCode: currencyCode,
        status: status,
        writeOffEntryId: writeOffEntryId,
        createdAt: createdAtUtc,
        updatedAt: createdAtUtc,
      );
      return (entry: entry, postings: postings, debt: debt);
    }

    ({
      JournalEntryModel entry,
      List<PostingModel> postings,
      DebtModel debt,
    }) buildPayable({
      required String entryId,
      required String debtId,
      required String partyId,
      required int amountCents,
      required String occurrenceDate,
      required DateTime createdAtUtc,
    }) {
      final entry = JournalEntryModel(
        id: entryId,
        entryType: EntryType.debtIssuance,
        description: 'Borrowed from person',
        occurrenceDate: occurrenceDate,
        createdAt: createdAtUtc,
      );
      final postings = <PostingModel>[
        PostingModel(
          id: '$entryId-dr-cash',
          entryId: entryId,
          accountId: bankEtb.id,
          amountCents: amountCents,
          direction: PostingDirection.debit,
          accountMovementDate: occurrenceDate,
        ),
        PostingModel(
          id: '$entryId-cr-payable',
          entryId: entryId,
          accountId: SystemControlAccounts.payable,
          amountCents: amountCents,
          direction: PostingDirection.credit,
          accountMovementDate: occurrenceDate,
        ),
      ];
      final debt = DebtModel(
        id: debtId,
        originEntryId: entryId,
        partyId: partyId,
        debtType: DebtType.payable,
        principalCents: amountCents,
        outstandingCents: amountCents,
        description: 'Borrowed from person',
        currencyCode: 'ETB',
        status: DebtStatus.active,
        createdAt: createdAtUtc,
        updatedAt: createdAtUtc,
      );
      return (entry: entry, postings: postings, debt: debt);
    }

    group('Scenario A — Third-Party-Paid Expense', () {
      test(
        '1–5. Creates balanced ETB 100 expense debit, payable credit, '
        'origin-linked payable debt, metadata, and no cash/bank/income leg',
        () {
          final created = DateTime.utc(2026, 12, 10, 8, 30);
          final res = DoubleEntryEngine.buildValidatedThirdPartyPaidExpense(
            entryId: 'je-tp-100',
            debtId: 'debt-tp-100',
            partyId: personB.id,
            amountCents: 10000,
            occurrenceDate: '2026-12-08',
            dueDate: '2026-12-20',
            description: 'Groceries paid by Person B',
            categoryId: 'cat-food',
            accounts: accounts,
            categories: categories,
            sourceRef: 'receipt-42',
            notes: 'Will repay after payday',
            createdAt: created,
          );

          expect(res.entry.id, 'je-tp-100');
          expect(res.entry.entryType, EntryType.debtIssuance);
          expect(res.entry.occurrenceDate, '2026-12-08');
          expect(res.entry.description, 'Groceries paid by Person B');
          expect(res.entry.createdAt, created);

          expect(res.postings.length, 2);
          DoubleEntryEngine.validateBalancedEntry(res.postings);

          final debit = res.postings.firstWhere(
            (p) => p.direction == PostingDirection.debit,
          );
          final credit = res.postings.firstWhere(
            (p) => p.direction == PostingDirection.credit,
          );
          expect(debit.accountId, SystemControlAccounts.expense);
          expect(debit.amountCents, 10000);
          expect(debit.categoryId, 'cat-food');
          expect(debit.accountMovementDate, '2026-12-08');
          expect(debit.note, 'Will repay after payday');
          expect(credit.accountId, SystemControlAccounts.payable);
          expect(credit.amountCents, 10000);
          expect(credit.accountMovementDate, '2026-12-08');

          // No cash, bank, Telebirr, or income posting.
          final forbiddenIds = <String>{
            bankEtb.id,
            telebirrEtb.id,
            cashEtb.id,
            SystemControlAccounts.income,
            SystemControlAccounts.equity,
            SystemControlAccounts.receivable,
          };
          for (final p in res.postings) {
            expect(forbiddenIds.contains(p.accountId), isFalse);
          }

          expect(res.debt.id, 'debt-tp-100');
          expect(res.debt.originEntryId, 'je-tp-100');
          expect(res.debt.partyId, personB.id);
          expect(res.debt.debtType, DebtType.payable);
          expect(res.debt.principalCents, 10000);
          expect(res.debt.outstandingCents, 10000);
          expect(res.debt.dueDate, '2026-12-20');
          expect(res.debt.description, 'Groceries paid by Person B');
          expect(
            res.debt.sourceType,
            DoubleEntryEngine.thirdPartyExpenseSourceType,
          );
          expect(res.debt.sourceType, 'third_party_expense');
          expect(res.debt.sourceRef, 'receipt-42');
          expect(res.debt.notes, 'Will repay after payday');
          expect(res.debt.currencyCode, 'ETB');
          expect(res.debt.status, DebtStatus.active);
          expect(res.debt.createdAt, created);
          expect(res.debt.updatedAt, created);

          final classifications = DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: <JournalEntryModel>[res.entry],
            postings: res.postings,
            debts: <DebtModel>[res.debt],
          );
          expect(
            classifications[res.entry.id]?.status,
            EntryCurrencyStatus.eligibleEtb,
          );

          final vms = UnifiedTransactionPresenter.presentAll(
            accounts: accounts,
            categories: categories,
            parties: <PartyModel>[personB],
            entries: <JournalEntryModel>[res.entry],
            postings: res.postings,
            debts: <DebtModel>[res.debt],
          );
          expect(vms.single.transactionType,
              UnifiedTransactionType.thirdPartyPaidExpense);
          expect(vms.single.status, UnifiedTransactionStatus.active);
          expect(vms.single.categoryId, 'cat-food');
          expect(vms.single.principalCents, 10000);
        },
      );

      test(
        '6. Rejects invalid amounts, dates, IDs, descriptions, accounts, '
        'and categories',
        () {
          void expectInvalid({
            String entryId = 'je-1',
            String debtId = 'debt-1',
            String partyId = 'party-b',
            int amountCents = 5000,
            String occurrenceDate = '2026-12-08',
            String? dueDate,
            String description = 'Shop purchase',
            String categoryId = 'cat-food',
            String expenseAccountId = SystemControlAccounts.expense,
            String payableAccountId = SystemControlAccounts.payable,
            String currencyCode = 'ETB',
          }) {
            expect(
              () => DoubleEntryEngine.buildValidatedThirdPartyPaidExpense(
                entryId: entryId,
                debtId: debtId,
                partyId: partyId,
                amountCents: amountCents,
                occurrenceDate: occurrenceDate,
                dueDate: dueDate,
                description: description,
                categoryId: categoryId,
                expenseAccountId: expenseAccountId,
                payableAccountId: payableAccountId,
                accounts: accounts,
                categories: categories,
                currencyCode: currencyCode,
              ),
              throwsA(isA<DoubleEntryValidationError>()),
            );
          }

          expectInvalid(amountCents: 0);
          expectInvalid(amountCents: -100);
          expectInvalid(entryId: '   ');
          expectInvalid(debtId: '');
          expectInvalid(partyId: '  ');
          expectInvalid(description: '');
          expectInvalid(occurrenceDate: 'not-a-date');
          expectInvalid(dueDate: '2026-99-01');
          expectInvalid(categoryId: '');
          expectInvalid(categoryId: 'cat-missing');
          expectInvalid(categoryId: 'cat-archived-exp');
          expectInvalid(categoryId: 'cat-salary');
          expectInvalid(expenseAccountId: bankEtb.id);
          expectInvalid(expenseAccountId: usdExpense.id);
          expectInvalid(expenseAccountId: SystemControlAccounts.legacyOffset);
          expectInvalid(expenseAccountId: SystemControlAccounts.income);
          expectInvalid(payableAccountId: SystemControlAccounts.receivable);
          expectInvalid(payableAccountId: bankEtb.id);
          expectInvalid(currencyCode: 'USD');
          expectInvalid(currencyCode: '');
          expectInvalid(currencyCode: 'XYZ');
        },
      );

      test(
        '7. Preserves legacy NULL-currency third-party expense safeguards '
        'and isolates explicit non-ETB third-party expenses',
        () {
          final legacy = DoubleEntryEngine.buildThirdPartyPaidExpense(
            entryId: 'je-legacy-tp',
            debtId: 'debt-legacy-tp',
            partyId: personB.id,
            expenseAccountId: SystemControlAccounts.expense,
            payableAccountId: SystemControlAccounts.payable,
            amountCents: 4000,
            occurrenceDate: '2026-10-01',
            description: 'Legacy dinner',
            categoryId: 'cat-food',
          );
          final legacyEntry = legacy['entry'] as JournalEntryModel;
          final legacyPostings = legacy['postings'] as List<PostingModel>;
          final legacyDebt = legacy['debt'] as DebtModel;

          expect(legacyDebt.currencyCode, isNull);
          expect(legacyDebt.sourceType, isNull);

          final legacyClass = DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: <JournalEntryModel>[legacyEntry],
            postings: legacyPostings,
            debts: <DebtModel>[legacyDebt],
          );
          expect(
            legacyClass[legacyEntry.id]?.status,
            EntryCurrencyStatus.mixedOrAmbiguous,
          );

          // Even an explicitly tagged USD third-party debt is excludedNonEtb.
          final usdEntry = JournalEntryModel(
            id: 'je-usd-tp',
            entryType: EntryType.debtIssuance,
            description: 'USD third-party item',
            occurrenceDate: '2026-10-02',
          );
          final usdPostings = <PostingModel>[
            PostingModel(
              id: 'je-usd-tp-dr-exp',
              entryId: 'je-usd-tp',
              accountId: SystemControlAccounts.expense,
              amountCents: 1000,
              direction: PostingDirection.debit,
              accountMovementDate: '2026-10-02',
              categoryId: 'cat-food',
            ),
            PostingModel(
              id: 'je-usd-tp-cr-payable',
              entryId: 'je-usd-tp',
              accountId: SystemControlAccounts.payable,
              amountCents: 1000,
              direction: PostingDirection.credit,
              accountMovementDate: '2026-10-02',
            ),
          ];
          final usdDebt = DebtModel(
            id: 'debt-usd-tp',
            originEntryId: 'je-usd-tp',
            partyId: personB.id,
            debtType: DebtType.payable,
            principalCents: 1000,
            outstandingCents: 1000,
            sourceType: DoubleEntryEngine.thirdPartyExpenseSourceType,
            currencyCode: 'USD',
          );
          final usdClass = DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: <JournalEntryModel>[usdEntry],
            postings: usdPostings,
            debts: <DebtModel>[usdDebt],
          );
          expect(
            usdClass[usdEntry.id]?.status,
            EntryCurrencyStatus.excludedNonEtb,
          );
        },
      );
    });

    group('Scenario B — Receivable-Funded Expense', () {
      test(
        '8. ETB 100 expense reduces a single ETB 200 receivable to ETB 100 '
        'with no cash/bank/income posting and distinct presenter identity',
        () {
          final loan = buildReceivable(
            entryId: 'je-loan-a1',
            debtId: 'debt-a1',
            partyId: personA.id,
            amountCents: 20000,
            occurrenceDate: '2026-11-01',
            createdAtUtc: DateTime.utc(2026, 11, 1, 9),
            description: 'Loan for rent',
          );

          final res = DoubleEntryEngine.buildReceivableFundedExpense(
            settlementEntryId: 'je-offset-1',
            partyId: personA.id,
            expenseAmountCents: 10000,
            expenseDate: '2026-12-09',
            description: 'Supplies paid from Person A receivable',
            categoryId: 'cat-food',
            debts: <DebtModel>[loan.debt],
            entries: <JournalEntryModel>[loan.entry],
            postings: loan.postings,
            accounts: accounts,
            categories: categories,
            note: 'Agreed offset',
            createdAt: DateTime.utc(2026, 12, 9, 10),
          );

          expect(res.entry.id, 'je-offset-1');
          expect(res.entry.entryType, EntryType.settlement);
          expect(res.entry.occurrenceDate, '2026-12-09');
          expect(res.postings.length, 2);
          DoubleEntryEngine.validateBalancedEntry(res.postings);

          final debit = res.postings.firstWhere(
            (p) => p.direction == PostingDirection.debit,
          );
          final credit = res.postings.firstWhere(
            (p) => p.direction == PostingDirection.credit,
          );
          expect(debit.accountId, SystemControlAccounts.expense);
          expect(debit.amountCents, 10000);
          expect(debit.categoryId, 'cat-food');
          expect(credit.accountId, SystemControlAccounts.receivable);
          expect(credit.amountCents, 10000);

          final forbiddenIds = <String>{
            bankEtb.id,
            telebirrEtb.id,
            cashEtb.id,
            SystemControlAccounts.income,
            SystemControlAccounts.equity,
            SystemControlAccounts.payable,
          };
          for (final p in res.postings) {
            expect(forbiddenIds.contains(p.accountId), isFalse);
          }

          expect(res.allocations.length, 1);
          expect(res.allocations.single.debtId, loan.debt.id);
          expect(res.allocations.single.settlementEntryId, 'je-offset-1');
          expect(res.allocations.single.allocatedCents, 10000);
          expect(res.allocations.single.settlementDate, '2026-12-09');

          // Input debt was never mutated.
          expect(loan.debt.outstandingCents, 20000);
          expect(loan.debt.status, DebtStatus.active);

          expect(res.updatedDebts.single.outstandingCents, 10000);
          expect(res.updatedDebts.single.status, DebtStatus.active);
          expect(res.updatedDebts.single.description, 'Loan for rent');

          final allEntries = <JournalEntryModel>[loan.entry, res.entry];
          final allPostings = <PostingModel>[...loan.postings, ...res.postings];
          final allDebts = <DebtModel>[res.updatedDebts.single];
          final allAllocs = res.allocations;

          final classes = DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: allEntries,
            postings: allPostings,
            debts: allDebts,
            allocations: allAllocs,
          );
          expect(
            classes[res.entry.id]?.status,
            EntryCurrencyStatus.eligibleEtb,
          );

          final people = DoubleEntryEngine.computePeopleBalances(
            parties: <PartyModel>[personA],
            debts: allDebts,
            entries: allEntries,
            postings: allPostings,
            allocations: allAllocs,
            accounts: accounts,
            asOfDateIso: '2026-12-10',
          );
          expect(
            people.people.single.activeEtbDebts.single.settlements.single
                .isNonCash,
            isTrue,
          );

          final vms = UnifiedTransactionPresenter.presentAll(
            accounts: accounts,
            categories: categories,
            parties: <PartyModel>[personA],
            entries: allEntries,
            postings: allPostings,
            debts: allDebts,
            allocations: allAllocs,
          );
          final offsetVm = vms.firstWhere((v) => v.entryId == 'je-offset-1');
          expect(
            offsetVm.transactionType,
            UnifiedTransactionType.receivableSettledExpense,
          );
          expect(offsetVm.direction, UnifiedFinancialDirection.nonCash);
          expect(offsetVm.status, UnifiedTransactionStatus.active);
          expect(offsetVm.isSettlement, isTrue);
          expect(offsetVm.categoryId, 'cat-food');
          expect(offsetVm.principalCents, 10000);
          expect(offsetVm.settlementAllocationCents, 10000);
          expect(offsetVm.amountCents, 10000);
          expect(offsetVm.totalOutflowCents, 0);
          expect(offsetVm.feeCents, 0);
        },
      );

      test(
        '9 & 10. One expense offset across two receivables creates one '
        'settlement entry and two oldest-first allocations',
        () {
          final older = buildReceivable(
            entryId: 'je-a-old',
            debtId: 'debt-a-old',
            partyId: personA.id,
            amountCents: 6000,
            occurrenceDate: '2026-10-01',
            createdAtUtc: DateTime.utc(2026, 10, 1, 9),
            description: 'Loan 1',
          );
          final newer = buildReceivable(
            entryId: 'je-a-new',
            debtId: 'debt-a-new',
            partyId: personA.id,
            amountCents: 8000,
            occurrenceDate: '2026-11-01',
            createdAtUtc: DateTime.utc(2026, 11, 1, 9),
            description: 'Loan 2',
          );

          final res = DoubleEntryEngine.buildReceivableFundedExpense(
            settlementEntryId: 'je-offset-multi',
            partyId: personA.id,
            expenseAmountCents: 10000,
            expenseDate: '2026-12-09',
            description: 'Transport offset across 2 loans',
            categoryId: 'cat-transport',
            debts: <DebtModel>[newer.debt, older.debt],
            entries: <JournalEntryModel>[newer.entry, older.entry],
            postings: <PostingModel>[...newer.postings, ...older.postings],
            accounts: accounts,
            categories: categories,
          );

          expect(res.entry.entryType, EntryType.settlement);
          expect(res.allocations.length, 2);
          expect(res.allocations[0].debtId, 'debt-a-old');
          expect(res.allocations[0].allocatedCents, 6000);
          expect(res.allocations[1].debtId, 'debt-a-new');
          expect(res.allocations[1].allocatedCents, 4000);
          expect(
            res.allocations.map((a) => a.settlementEntryId).toSet(),
            <String>{'je-offset-multi'},
          );
          expect(
            res.allocations.map((a) => a.id).toSet().length,
            2,
          );

          expect(res.updatedDebts[0].status, DebtStatus.settled);
          expect(res.updatedDebts[0].outstandingCents, 0);
          expect(res.updatedDebts[1].status, DebtStatus.active);
          expect(res.updatedDebts[1].outstandingCents, 4000);
          DoubleEntryEngine.validateBalancedEntry(res.postings);
        },
      );

      test(
        '11–13. Manual allocation splits expense across chosen receivables '
        'with balanced expense debit / receivable credit and zero cash legs',
        () {
          final first = buildReceivable(
            entryId: 'je-m1',
            debtId: 'debt-m1',
            partyId: personA.id,
            amountCents: 10000,
            occurrenceDate: '2026-10-01',
            createdAtUtc: DateTime.utc(2026, 10, 1, 9),
          );
          final second = buildReceivable(
            entryId: 'je-m2',
            debtId: 'debt-m2',
            partyId: personA.id,
            amountCents: 10000,
            occurrenceDate: '2026-11-01',
            createdAtUtc: DateTime.utc(2026, 11, 1, 9),
          );

          final res = DoubleEntryEngine.buildReceivableFundedExpense(
            settlementEntryId: 'je-offset-manual',
            partyId: personA.id,
            expenseAmountCents: 9000,
            expenseDate: '2026-12-09',
            description: 'Manual split offset',
            categoryId: 'cat-food',
            debts: <DebtModel>[first.debt, second.debt],
            entries: <JournalEntryModel>[first.entry, second.entry],
            postings: <PostingModel>[...first.postings, ...second.postings],
            accounts: accounts,
            categories: categories,
            strategy: DebtAllocationStrategy.manual,
            manualAllocations: const <ManualDebtAllocationInput>[
              ManualDebtAllocationInput(
                debtId: 'debt-m2',
                allocatedCents: 6000,
              ),
              ManualDebtAllocationInput(
                debtId: 'debt-m1',
                allocatedCents: 3000,
              ),
            ],
          );

          DoubleEntryEngine.validateBalancedEntry(res.postings);
          expect(res.postings.length, 2);
          expect(
            res.postings.any((p) => p.accountId == bankEtb.id),
            isFalse,
          );
          expect(res.allocations[0].debtId, 'debt-m2');
          expect(res.allocations[0].allocatedCents, 6000);
          expect(res.allocations[1].debtId, 'debt-m1');
          expect(res.allocations[1].allocatedCents, 3000);
          expect(res.updatedDebts[0].outstandingCents, 4000);
          expect(res.updatedDebts[1].outstandingCents, 7000);
        },
      );

      test(
        '14 & 15. Rejects manual allocation sum mismatch and expense exceeding '
        'total eligible receivable (no silent cash fallback)',
        () {
          final loan = buildReceivable(
            entryId: 'je-cap-1',
            debtId: 'debt-cap-1',
            partyId: personA.id,
            amountCents: 8000,
            occurrenceDate: '2026-11-01',
            createdAtUtc: DateTime.utc(2026, 11, 1, 9),
          );

          // Sum mismatch (manual 5000 != expense 7000)
          expect(
            () => DoubleEntryEngine.buildReceivableFundedExpense(
              settlementEntryId: 'je-bad-sum',
              partyId: personA.id,
              expenseAmountCents: 7000,
              expenseDate: '2026-12-09',
              description: 'Bad sum',
              categoryId: 'cat-food',
              debts: <DebtModel>[loan.debt],
              entries: <JournalEntryModel>[loan.entry],
              postings: loan.postings,
              accounts: accounts,
              categories: categories,
              strategy: DebtAllocationStrategy.manual,
              manualAllocations: const <ManualDebtAllocationInput>[
                ManualDebtAllocationInput(
                  debtId: 'debt-cap-1',
                  allocatedCents: 5000,
                ),
              ],
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );

          // Expense exceeds total eligible receivable (10000 > 8000)
          expect(
            () => DoubleEntryEngine.buildReceivableFundedExpense(
              settlementEntryId: 'je-over-cap',
              partyId: personA.id,
              expenseAmountCents: 10000,
              expenseDate: '2026-12-09',
              description: 'Exceeds receivable',
              categoryId: 'cat-food',
              debts: <DebtModel>[loan.debt],
              entries: <JournalEntryModel>[loan.entry],
              postings: loan.postings,
              accounts: accounts,
              categories: categories,
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );
        },
      );

      test(
        '16. Rejects cross-person, payable, inactive, voided, written-off, '
        'non-ETB, and ambiguous-currency debts',
        () {
          final otherPersonLoan = buildReceivable(
            entryId: 'je-other',
            debtId: 'debt-other',
            partyId: personB.id,
            amountCents: 5000,
            occurrenceDate: '2026-11-01',
            createdAtUtc: DateTime.utc(2026, 11, 1, 9),
          );
          final payable = buildPayable(
            entryId: 'je-pay',
            debtId: 'debt-pay',
            partyId: personA.id,
            amountCents: 5000,
            occurrenceDate: '2026-11-01',
            createdAtUtc: DateTime.utc(2026, 11, 1, 9),
          );
          final settledLoan = buildReceivable(
            entryId: 'je-settled',
            debtId: 'debt-settled',
            partyId: personA.id,
            amountCents: 5000,
            occurrenceDate: '2026-11-01',
            createdAtUtc: DateTime.utc(2026, 11, 1, 9),
            status: DebtStatus.settled,
          );
          final voidedOriginBase = buildReceivable(
            entryId: 'je-voided',
            debtId: 'debt-voided',
            partyId: personA.id,
            amountCents: 5000,
            occurrenceDate: '2026-11-01',
            createdAtUtc: DateTime.utc(2026, 11, 1, 9),
          );
          final voidedEntry = voidedOriginBase.entry.copyWith(isVoided: true);
          final writeOffEntry = JournalEntryModel(
            id: 'je-wo',
            entryType: EntryType.writeOff,
            description: 'Written off',
            occurrenceDate: '2026-11-15',
          );
          final writtenOffLoan = buildReceivable(
            entryId: 'je-wo-orig',
            debtId: 'debt-wo',
            partyId: personA.id,
            amountCents: 5000,
            occurrenceDate: '2026-11-01',
            createdAtUtc: DateTime.utc(2026, 11, 1, 9),
            status: DebtStatus.writtenOff,
            writeOffEntryId: writeOffEntry.id,
          );
          final usdLoan = buildReceivable(
            entryId: 'je-usd-loan',
            debtId: 'debt-usd-loan',
            partyId: personA.id,
            amountCents: 5000,
            occurrenceDate: '2026-11-01',
            createdAtUtc: DateTime.utc(2026, 11, 1, 9),
            sourceAccountId: usdBank.id,
            currencyCode: 'USD',
          );
          final ambiguousEntry = JournalEntryModel(
            id: 'je-ambig',
            entryType: EntryType.debtIssuance,
            description: 'Legacy ambiguous debt',
            occurrenceDate: '2026-10-01',
          );
          final ambiguousPostings = <PostingModel>[
            PostingModel(
              id: 'je-ambig-dr-rec',
              entryId: 'je-ambig',
              accountId: SystemControlAccounts.receivable,
              amountCents: 5000,
              direction: PostingDirection.debit,
              accountMovementDate: '2026-10-01',
            ),
            PostingModel(
              id: 'je-ambig-cr-eq',
              entryId: 'je-ambig',
              accountId: SystemControlAccounts.equity,
              amountCents: 5000,
              direction: PostingDirection.credit,
              accountMovementDate: '2026-10-01',
            ),
          ];
          final ambiguousDebt = DebtModel(
            id: 'debt-ambig',
            originEntryId: 'je-ambig',
            partyId: personA.id,
            debtType: DebtType.receivable,
            principalCents: 5000,
            outstandingCents: 5000,
            currencyCode: null,
          );

          final allDebts = <DebtModel>[
            otherPersonLoan.debt,
            payable.debt,
            settledLoan.debt,
            voidedOriginBase.debt,
            writtenOffLoan.debt,
            usdLoan.debt,
            ambiguousDebt,
          ];
          final allEntries = <JournalEntryModel>[
            otherPersonLoan.entry,
            payable.entry,
            settledLoan.entry,
            voidedEntry,
            writeOffEntry,
            writtenOffLoan.entry,
            usdLoan.entry,
            ambiguousEntry,
          ];
          final allPostings = <PostingModel>[
            ...otherPersonLoan.postings,
            ...payable.postings,
            ...settledLoan.postings,
            ...voidedOriginBase.postings,
            ...writtenOffLoan.postings,
            ...usdLoan.postings,
            ...ambiguousPostings,
          ];

          for (final badDebtId in <String>[
            'debt-other',
            'debt-pay',
            'debt-settled',
            'debt-voided',
            'debt-wo',
            'debt-usd-loan',
            'debt-ambig',
          ]) {
            expect(
              () => DoubleEntryEngine.buildReceivableFundedExpense(
                settlementEntryId: 'je-reject-$badDebtId',
                partyId: personA.id,
                expenseAmountCents: 1000,
                expenseDate: '2026-12-09',
                description: 'Should reject $badDebtId',
                categoryId: 'cat-food',
                debts: allDebts,
                entries: allEntries,
                postings: allPostings,
                accounts: accounts,
                categories: categories,
                strategy: DebtAllocationStrategy.manual,
                manualAllocations: <ManualDebtAllocationInput>[
                  ManualDebtAllocationInput(
                    debtId: badDebtId,
                    allocatedCents: 1000,
                  ),
                ],
              ),
              throwsA(isA<DoubleEntryValidationError>()),
              reason: 'Expected rejection for $badDebtId',
            );
          }

          // Automatic oldest-first also finds zero eligible debts.
          expect(
            () => DoubleEntryEngine.buildReceivableFundedExpense(
              settlementEntryId: 'je-reject-auto',
              partyId: personA.id,
              expenseAmountCents: 1000,
              expenseDate: '2026-12-09',
              description: 'No eligible receivable',
              categoryId: 'cat-food',
              debts: allDebts,
              entries: allEntries,
              postings: allPostings,
              accounts: accounts,
              categories: categories,
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );
        },
      );

      test(
        '17. Rejects duplicate, zero, negative, and excessive manual '
        'allocations as well as invalid categories and accounts',
        () {
          final loan = buildReceivable(
            entryId: 'je-dup-1',
            debtId: 'debt-dup-1',
            partyId: personA.id,
            amountCents: 5000,
            occurrenceDate: '2026-11-01',
            createdAtUtc: DateTime.utc(2026, 11, 1, 9),
          );

          void expectRejected(List<ManualDebtAllocationInput> inputs) {
            expect(
              () => DoubleEntryEngine.buildReceivableFundedExpense(
                settlementEntryId: 'je-bad-alloc',
                partyId: personA.id,
                expenseAmountCents: 4000,
                expenseDate: '2026-12-09',
                description: 'Bad allocation',
                categoryId: 'cat-food',
                debts: <DebtModel>[loan.debt],
                entries: <JournalEntryModel>[loan.entry],
                postings: loan.postings,
                accounts: accounts,
                categories: categories,
                strategy: DebtAllocationStrategy.manual,
                manualAllocations: inputs,
              ),
              throwsA(isA<DoubleEntryValidationError>()),
            );
          }

          // Duplicate debt ID
          expectRejected(const <ManualDebtAllocationInput>[
            ManualDebtAllocationInput(
              debtId: 'debt-dup-1',
              allocatedCents: 2000,
            ),
            ManualDebtAllocationInput(
              debtId: 'debt-dup-1',
              allocatedCents: 2000,
            ),
          ]);
          // Zero allocation
          expectRejected(const <ManualDebtAllocationInput>[
            ManualDebtAllocationInput(debtId: 'debt-dup-1', allocatedCents: 0),
          ]);
          // Negative allocation
          expectRejected(const <ManualDebtAllocationInput>[
            ManualDebtAllocationInput(
              debtId: 'debt-dup-1',
              allocatedCents: -100,
            ),
          ]);
          // Excessive single allocation (6000 > 5000)
          expect(
            () => DoubleEntryEngine.buildReceivableFundedExpense(
              settlementEntryId: 'je-excess-alloc',
              partyId: personA.id,
              expenseAmountCents: 6000,
              expenseDate: '2026-12-09',
              description: 'Excessive allocation',
              categoryId: 'cat-food',
              debts: <DebtModel>[loan.debt],
              entries: <JournalEntryModel>[loan.entry],
              postings: loan.postings,
              accounts: accounts,
              categories: categories,
              strategy: DebtAllocationStrategy.manual,
              manualAllocations: const <ManualDebtAllocationInput>[
                ManualDebtAllocationInput(
                  debtId: 'debt-dup-1',
                  allocatedCents: 6000,
                ),
              ],
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );

          // Invalid category / cash account
          expect(
            () => DoubleEntryEngine.buildReceivableFundedExpense(
              settlementEntryId: 'je-bad-cat',
              partyId: personA.id,
              expenseAmountCents: 1000,
              expenseDate: '2026-12-09',
              description: 'Income category rejected',
              categoryId: 'cat-salary',
              debts: <DebtModel>[loan.debt],
              entries: <JournalEntryModel>[loan.entry],
              postings: loan.postings,
              accounts: accounts,
              categories: categories,
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );
          expect(
            () => DoubleEntryEngine.buildReceivableFundedExpense(
              settlementEntryId: 'je-bad-exp-acc',
              partyId: personA.id,
              expenseAmountCents: 1000,
              expenseDate: '2026-12-09',
              description: 'Bank account rejected',
              categoryId: 'cat-food',
              expenseAccountId: bankEtb.id,
              debts: <DebtModel>[loan.debt],
              entries: <JournalEntryModel>[loan.entry],
              postings: loan.postings,
              accounts: accounts,
              categories: categories,
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );
        },
      );

      test(
        '18. Existing equity-based non-cash settlement behavior remains '
        'unchanged and distinct from receivableSettledExpense',
        () {
          final loan = buildReceivable(
            entryId: 'je-eq-loan',
            debtId: 'debt-eq-loan',
            partyId: personA.id,
            amountCents: 10000,
            occurrenceDate: '2026-11-01',
            createdAtUtc: DateTime.utc(2026, 11, 1, 9),
          );

          final nonCash = DoubleEntryEngine.buildNonCashDebtSettlement(
            settlementEntryId: 'je-noncash-eq',
            debt: loan.debt,
            allocatedPrincipalCents: 4000,
            settlementDate: '2026-12-05',
            description: 'Non-cash forgiveness',
          );
          expect(nonCash.entry.entryType, EntryType.settlement);
          expect(
            nonCash.postings.any(
              (p) =>
                  p.accountId == SystemControlAccounts.equity &&
                  p.direction == PostingDirection.debit,
            ),
            isTrue,
          );
          expect(nonCash.updatedDebt.outstandingCents, 6000);

          final offset = DoubleEntryEngine.buildReceivableFundedExpense(
            settlementEntryId: 'je-offset-eq-cmp',
            partyId: personA.id,
            expenseAmountCents: 3000,
            expenseDate: '2026-12-06',
            description: 'Coffee offset',
            categoryId: 'cat-food',
            debts: <DebtModel>[loan.debt],
            entries: <JournalEntryModel>[loan.entry, nonCash.entry],
            postings: <PostingModel>[...loan.postings, ...nonCash.postings],
            accounts: accounts,
            categories: categories,
            existingAllocations: <SettlementAllocationModel>[
              nonCash.allocation,
            ],
          );
          expect(offset.updatedDebts.single.outstandingCents, 3000);

          final allEntries = <JournalEntryModel>[
            loan.entry,
            nonCash.entry,
            offset.entry,
          ];
          final allPostings = <PostingModel>[
            ...loan.postings,
            ...nonCash.postings,
            ...offset.postings,
          ];
          final allAllocs = <SettlementAllocationModel>[
            nonCash.allocation,
            ...offset.allocations,
          ];
          final vms = UnifiedTransactionPresenter.presentAll(
            accounts: accounts,
            categories: categories,
            parties: <PartyModel>[personA],
            entries: allEntries,
            postings: allPostings,
            debts: <DebtModel>[offset.updatedDebts.single],
            allocations: allAllocs,
          );
          final eqVm = vms.firstWhere((v) => v.entryId == 'je-noncash-eq');
          final offVm = vms.firstWhere((v) => v.entryId == 'je-offset-eq-cmp');
          expect(
            eqVm.transactionType,
            UnifiedTransactionType.nonCashSettlement,
          );
          expect(
            offVm.transactionType,
            UnifiedTransactionType.receivableSettledExpense,
          );
          expect(eqVm.transactionType, isNot(offVm.transactionType));
        },
      );
    });

    group('Stage 2A.3.1.1 — Classification & Presenter Hardening', () {
      test(
        '1. Third-party-paid expense rejects non-system cash/bank expense '
        'account when account list is empty/unavailable',
        () {
          expect(
            () => DoubleEntryEngine.buildValidatedThirdPartyPaidExpense(
              entryId: 'je-tp-no-acc',
              debtId: 'debt-tp-no-acc',
              partyId: personB.id,
              amountCents: 2500,
              occurrenceDate: '2026-12-08',
              description: 'Shop item',
              categoryId: 'cat-food',
              expenseAccountId: bankEtb.id,
              accounts: const <AccountModel>[],
              categories: categories,
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );

          expect(
            () => DoubleEntryEngine.buildValidatedThirdPartyPaidExpense(
              entryId: 'je-tp-cash-no-acc',
              debtId: 'debt-tp-cash-no-acc',
              partyId: personB.id,
              amountCents: 2500,
              occurrenceDate: '2026-12-08',
              description: 'Cash item',
              categoryId: 'cat-food',
              expenseAccountId: cashEtb.id,
              accounts: const <AccountModel>[],
              categories: categories,
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );

          expect(
            () => DoubleEntryEngine.buildValidatedThirdPartyPaidExpense(
              entryId: 'je-tp-telebirr-no-acc',
              debtId: 'debt-tp-telebirr-no-acc',
              partyId: personB.id,
              amountCents: 2500,
              occurrenceDate: '2026-12-08',
              description: 'Telebirr item',
              categoryId: 'cat-food',
              expenseAccountId: telebirrEtb.id,
              accounts: const <AccountModel>[],
              categories: categories,
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );

          final mismatchedTypeExpense = AccountModel(
            id: 'acc-bad-type-exp',
            name: 'Corrupted Expense',
            type: AccountType.asset,
            subType: AccountSubType.nominalExpense,
            currencyCode: 'ETB',
          );
          final archivedSysExpense = sysExpense.copyWith(isArchived: true);

          expect(
            () => DoubleEntryEngine.buildValidatedThirdPartyPaidExpense(
              entryId: 'je-tp-bad-type',
              debtId: 'debt-tp-bad-type',
              partyId: personB.id,
              amountCents: 2500,
              occurrenceDate: '2026-12-08',
              description: 'Mismatched account type',
              categoryId: 'cat-food',
              expenseAccountId: mismatchedTypeExpense.id,
              accounts: <AccountModel>[...accounts, mismatchedTypeExpense],
              categories: categories,
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );

          expect(
            () => DoubleEntryEngine.buildValidatedThirdPartyPaidExpense(
              entryId: 'je-tp-archived-sys-exp',
              debtId: 'debt-tp-archived-sys-exp',
              partyId: personB.id,
              amountCents: 2500,
              occurrenceDate: '2026-12-08',
              description: 'Archived system expense',
              categoryId: 'cat-food',
              expenseAccountId: SystemControlAccounts.expense,
              accounts: <AccountModel>[
                for (final a in accounts)
                  a.id == SystemControlAccounts.expense
                      ? archivedSysExpense
                      : a,
              ],
              categories: categories,
            ),
            throwsA(isA<DoubleEntryValidationError>()),
          );
        },
      );

      test(
        '2. Receivable-funded settlement linked to a payable debt is rejected '
        'by currency classification',
        () {
          final payable = buildPayable(
            entryId: 'je-h-pay',
            debtId: 'debt-h-pay',
            partyId: personA.id,
            amountCents: 5000,
            occurrenceDate: '2026-11-01',
            createdAtUtc: DateTime.utc(2026, 11, 1, 9),
          );
          final tamperedEntry = JournalEntryModel(
            id: 'je-tampered-pay-offset',
            entryType: EntryType.settlement,
            description: 'Tampered offset against payable',
            occurrenceDate: '2026-12-08',
          );
          final tamperedPostings = <PostingModel>[
            PostingModel(
              id: 'je-tampered-pay-offset-dr-exp',
              entryId: 'je-tampered-pay-offset',
              accountId: SystemControlAccounts.expense,
              amountCents: 3000,
              direction: PostingDirection.debit,
              accountMovementDate: '2026-12-08',
              categoryId: 'cat-food',
            ),
            PostingModel(
              id: 'je-tampered-pay-offset-cr-rec',
              entryId: 'je-tampered-pay-offset',
              accountId: SystemControlAccounts.receivable,
              amountCents: 3000,
              direction: PostingDirection.credit,
              accountMovementDate: '2026-12-08',
            ),
          ];
          final tamperedAlloc = SettlementAllocationModel(
            id: 'alloc-tampered-pay-offset',
            settlementEntryId: 'je-tampered-pay-offset',
            debtId: payable.debt.id,
            allocatedCents: 3000,
            settlementDate: '2026-12-08',
          );

          final classes = DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: <JournalEntryModel>[payable.entry, tamperedEntry],
            postings: <PostingModel>[...payable.postings, ...tamperedPostings],
            debts: <DebtModel>[payable.debt],
            allocations: <SettlementAllocationModel>[tamperedAlloc],
          );
          expect(
            classes[tamperedEntry.id]?.status,
            EntryCurrencyStatus.mixedOrAmbiguous,
          );
        },
      );

      test(
        '3. Explicitly tagged third-party expense linked to a receivable debt '
        'is rejected by currency classification',
        () {
          final entry = JournalEntryModel(
            id: 'je-tp-wrong-type',
            entryType: EntryType.debtIssuance,
            description: 'Corrupted third-party debt type',
            occurrenceDate: '2026-12-08',
          );
          final postings = <PostingModel>[
            PostingModel(
              id: 'je-tp-wrong-type-dr-exp',
              entryId: 'je-tp-wrong-type',
              accountId: SystemControlAccounts.expense,
              amountCents: 3000,
              direction: PostingDirection.debit,
              accountMovementDate: '2026-12-08',
              categoryId: 'cat-food',
            ),
            PostingModel(
              id: 'je-tp-wrong-type-cr-payable',
              entryId: 'je-tp-wrong-type',
              accountId: SystemControlAccounts.payable,
              amountCents: 3000,
              direction: PostingDirection.credit,
              accountMovementDate: '2026-12-08',
            ),
          ];
          final corruptedDebt = DebtModel(
            id: 'debt-tp-wrong-type',
            originEntryId: 'je-tp-wrong-type',
            partyId: personB.id,
            debtType: DebtType.receivable,
            principalCents: 3000,
            outstandingCents: 3000,
            sourceType: DoubleEntryEngine.thirdPartyExpenseSourceType,
            currencyCode: 'ETB',
          );

          final classes = DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: <JournalEntryModel>[entry],
            postings: postings,
            debts: <DebtModel>[corruptedDebt],
          );
          expect(
            classes[entry.id]?.status,
            EntryCurrencyStatus.mixedOrAmbiguous,
          );
        },
      );

      test(
        '4 & 5. Mixed ETB+USD and ETB+NULL allocations on a receivable-funded '
        'settlement are rejected by currency classification',
        () {
          final etbLoan = buildReceivable(
            entryId: 'je-mix-etb',
            debtId: 'debt-mix-etb',
            partyId: personA.id,
            amountCents: 5000,
            occurrenceDate: '2026-11-01',
            createdAtUtc: DateTime.utc(2026, 11, 1, 9),
          );
          final usdLoan = buildReceivable(
            entryId: 'je-mix-usd',
            debtId: 'debt-mix-usd',
            partyId: personA.id,
            amountCents: 5000,
            occurrenceDate: '2026-11-02',
            createdAtUtc: DateTime.utc(2026, 11, 2, 9),
            sourceAccountId: usdBank.id,
            currencyCode: 'USD',
          );
          final nullEntry = JournalEntryModel(
            id: 'je-mix-null',
            entryType: EntryType.debtIssuance,
            description: 'Ambiguous legacy receivable',
            occurrenceDate: '2026-10-01',
          );
          final nullPostings = <PostingModel>[
            PostingModel(
              id: 'je-mix-null-dr-rec',
              entryId: 'je-mix-null',
              accountId: SystemControlAccounts.receivable,
              amountCents: 5000,
              direction: PostingDirection.debit,
              accountMovementDate: '2026-10-01',
            ),
            PostingModel(
              id: 'je-mix-null-cr-eq',
              entryId: 'je-mix-null',
              accountId: SystemControlAccounts.equity,
              amountCents: 5000,
              direction: PostingDirection.credit,
              accountMovementDate: '2026-10-01',
            ),
          ];
          final nullDebt = DebtModel(
            id: 'debt-mix-null',
            originEntryId: 'je-mix-null',
            partyId: personA.id,
            debtType: DebtType.receivable,
            principalCents: 5000,
            outstandingCents: 5000,
            currencyCode: null,
          );

          final settleUsdEntry = JournalEntryModel(
            id: 'je-settle-etb-usd',
            entryType: EntryType.settlement,
            description: 'Mixed ETB and USD offset',
            occurrenceDate: '2026-12-08',
          );
          final settleUsdPostings = <PostingModel>[
            PostingModel(
              id: 'je-settle-etb-usd-dr-exp',
              entryId: 'je-settle-etb-usd',
              accountId: SystemControlAccounts.expense,
              amountCents: 4000,
              direction: PostingDirection.debit,
              accountMovementDate: '2026-12-08',
              categoryId: 'cat-food',
            ),
            PostingModel(
              id: 'je-settle-etb-usd-cr-rec',
              entryId: 'je-settle-etb-usd',
              accountId: SystemControlAccounts.receivable,
              amountCents: 4000,
              direction: PostingDirection.credit,
              accountMovementDate: '2026-12-08',
            ),
          ];
          final usdAllocs = <SettlementAllocationModel>[
            SettlementAllocationModel(
              id: 'alloc-mix-1',
              settlementEntryId: 'je-settle-etb-usd',
              debtId: etbLoan.debt.id,
              allocatedCents: 2000,
              settlementDate: '2026-12-08',
            ),
            SettlementAllocationModel(
              id: 'alloc-mix-2',
              settlementEntryId: 'je-settle-etb-usd',
              debtId: usdLoan.debt.id,
              allocatedCents: 2000,
              settlementDate: '2026-12-08',
            ),
          ];
          final usdMixClasses = DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: <JournalEntryModel>[
              etbLoan.entry,
              usdLoan.entry,
              settleUsdEntry,
            ],
            postings: <PostingModel>[
              ...etbLoan.postings,
              ...usdLoan.postings,
              ...settleUsdPostings,
            ],
            debts: <DebtModel>[etbLoan.debt, usdLoan.debt],
            allocations: usdAllocs,
          );
          expect(
            usdMixClasses[settleUsdEntry.id]?.status,
            EntryCurrencyStatus.mixedOrAmbiguous,
          );

          final settleNullEntry = JournalEntryModel(
            id: 'je-settle-etb-null',
            entryType: EntryType.settlement,
            description: 'Mixed ETB and NULL offset',
            occurrenceDate: '2026-12-08',
          );
          final settleNullPostings = <PostingModel>[
            PostingModel(
              id: 'je-settle-etb-null-dr-exp',
              entryId: 'je-settle-etb-null',
              accountId: SystemControlAccounts.expense,
              amountCents: 4000,
              direction: PostingDirection.debit,
              accountMovementDate: '2026-12-08',
              categoryId: 'cat-food',
            ),
            PostingModel(
              id: 'je-settle-etb-null-cr-rec',
              entryId: 'je-settle-etb-null',
              accountId: SystemControlAccounts.receivable,
              amountCents: 4000,
              direction: PostingDirection.credit,
              accountMovementDate: '2026-12-08',
            ),
          ];
          final nullAllocs = <SettlementAllocationModel>[
            SettlementAllocationModel(
              id: 'alloc-mix-n1',
              settlementEntryId: 'je-settle-etb-null',
              debtId: etbLoan.debt.id,
              allocatedCents: 2000,
              settlementDate: '2026-12-08',
            ),
            SettlementAllocationModel(
              id: 'alloc-mix-n2',
              settlementEntryId: 'je-settle-etb-null',
              debtId: nullDebt.id,
              allocatedCents: 2000,
              settlementDate: '2026-12-08',
            ),
          ];
          final nullMixClasses = DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: <JournalEntryModel>[
              etbLoan.entry,
              nullEntry,
              settleNullEntry,
            ],
            postings: <PostingModel>[
              ...etbLoan.postings,
              ...nullPostings,
              ...settleNullPostings,
            ],
            debts: <DebtModel>[etbLoan.debt, nullDebt],
            allocations: nullAllocs,
          );
          expect(
            nullMixClasses[settleNullEntry.id]?.status,
            EntryCurrencyStatus.mixedOrAmbiguous,
          );
        },
      );

      test(
        '6 & 7. Malformed receivable direction and extra income/payable/'
        'equity/legacy-clearing legs are not classified as '
        'receivableSettledExpense',
        () {
          final loan = buildReceivable(
            entryId: 'je-p-loan',
            debtId: 'debt-p-loan',
            partyId: personA.id,
            amountCents: 10000,
            occurrenceDate: '2026-11-01',
            createdAtUtc: DateTime.utc(2026, 11, 1, 9),
          );

          UnifiedTransactionType presentCustom(
            String entryId,
            List<PostingModel> entryPostings, {
            int allocCents = 2000,
          }) {
            final entry = JournalEntryModel(
              id: entryId,
              entryType: EntryType.settlement,
              description: 'Malformed settlement $entryId',
              occurrenceDate: '2026-12-08',
            );
            final alloc = SettlementAllocationModel(
              id: 'alloc-$entryId',
              settlementEntryId: entryId,
              debtId: loan.debt.id,
              allocatedCents: allocCents,
              settlementDate: '2026-12-08',
            );
            final vms = UnifiedTransactionPresenter.presentAll(
              accounts: accounts,
              categories: categories,
              parties: <PartyModel>[personA],
              entries: <JournalEntryModel>[loan.entry, entry],
              postings: <PostingModel>[...loan.postings, ...entryPostings],
              debts: <DebtModel>[loan.debt],
              allocations: <SettlementAllocationModel>[alloc],
            );
            return vms.firstWhere((v) => v.entryId == entryId).transactionType;
          }

          // 6. Malformed receivable direction (Dr receivable instead of Cr)
          final reversedType = presentCustom(
            'je-mal-dir',
            <PostingModel>[
              PostingModel(
                id: 'je-mal-dir-dr-rec',
                entryId: 'je-mal-dir',
                accountId: SystemControlAccounts.receivable,
                amountCents: 2000,
                direction: PostingDirection.debit,
                accountMovementDate: '2026-12-08',
              ),
              PostingModel(
                id: 'je-mal-dir-dr-exp',
                entryId: 'je-mal-dir',
                accountId: SystemControlAccounts.expense,
                amountCents: 2000,
                direction: PostingDirection.debit,
                accountMovementDate: '2026-12-08',
                categoryId: 'cat-food',
              ),
            ],
          );
          expect(
            reversedType,
            isNot(UnifiedTransactionType.receivableSettledExpense),
          );

          // 7. Extra forbidden legs (income, payable, equity, legacy clearing)
          for (final badAccountId in <String>[
            SystemControlAccounts.income,
            SystemControlAccounts.payable,
            SystemControlAccounts.equity,
            SystemControlAccounts.legacyOffset,
          ]) {
            final eid = 'je-mal-$badAccountId';
            final badType = presentCustom(
              eid,
              <PostingModel>[
                PostingModel(
                  id: '$eid-dr-exp',
                  entryId: eid,
                  accountId: SystemControlAccounts.expense,
                  amountCents: 2000,
                  direction: PostingDirection.debit,
                  accountMovementDate: '2026-12-08',
                  categoryId: 'cat-food',
                ),
                PostingModel(
                  id: '$eid-cr-rec',
                  entryId: eid,
                  accountId: SystemControlAccounts.receivable,
                  amountCents: 1500,
                  direction: PostingDirection.credit,
                  accountMovementDate: '2026-12-08',
                ),
                PostingModel(
                  id: '$eid-cr-bad',
                  entryId: eid,
                  accountId: badAccountId,
                  amountCents: 500,
                  direction: PostingDirection.credit,
                  accountMovementDate: '2026-12-08',
                ),
              ],
              allocCents: 1500,
            );
            expect(
              badType,
              isNot(UnifiedTransactionType.receivableSettledExpense),
              reason: 'Forbidden leg $badAccountId should prevent match.',
            );
          }

          // Duplicate, cross-party, non-positive, and sum-mismatched allocations
          // must fail both currency classification and presenter matching.
          final otherPartyLoan = buildReceivable(
            entryId: 'je-p-other-loan',
            debtId: 'debt-p-other-loan',
            partyId: personB.id,
            amountCents: 5000,
            occurrenceDate: '2026-11-02',
            createdAtUtc: DateTime.utc(2026, 11, 2, 9),
          );
          final malformedCases = <({
            String entryId,
            List<SettlementAllocationModel> allocs,
          })>[
            (
              entryId: 'je-mal-dup-alloc',
              allocs: <SettlementAllocationModel>[
                SettlementAllocationModel(
                  id: 'alloc-dup-1',
                  settlementEntryId: 'je-mal-dup-alloc',
                  debtId: loan.debt.id,
                  allocatedCents: 1000,
                  settlementDate: '2026-12-08',
                ),
                SettlementAllocationModel(
                  id: 'alloc-dup-2',
                  settlementEntryId: 'je-mal-dup-alloc',
                  debtId: loan.debt.id,
                  allocatedCents: 1000,
                  settlementDate: '2026-12-08',
                ),
              ],
            ),
            (
              entryId: 'je-mal-cross-party',
              allocs: <SettlementAllocationModel>[
                SettlementAllocationModel(
                  id: 'alloc-xp-1',
                  settlementEntryId: 'je-mal-cross-party',
                  debtId: loan.debt.id,
                  allocatedCents: 1000,
                  settlementDate: '2026-12-08',
                ),
                SettlementAllocationModel(
                  id: 'alloc-xp-2',
                  settlementEntryId: 'je-mal-cross-party',
                  debtId: otherPartyLoan.debt.id,
                  allocatedCents: 1000,
                  settlementDate: '2026-12-08',
                ),
              ],
            ),
            (
              entryId: 'je-mal-sum-mismatch',
              allocs: <SettlementAllocationModel>[
                SettlementAllocationModel(
                  id: 'alloc-sum-1',
                  settlementEntryId: 'je-mal-sum-mismatch',
                  debtId: loan.debt.id,
                  allocatedCents: 1500,
                  settlementDate: '2026-12-08',
                ),
              ],
            ),
          ];

          for (final testCase in malformedCases) {
            final entry = JournalEntryModel(
              id: testCase.entryId,
              entryType: EntryType.settlement,
              description: 'Malformed ${testCase.entryId}',
              occurrenceDate: '2026-12-08',
            );
            final entryPostings = <PostingModel>[
              PostingModel(
                id: '${testCase.entryId}-dr-exp',
                entryId: testCase.entryId,
                accountId: SystemControlAccounts.expense,
                amountCents: 2000,
                direction: PostingDirection.debit,
                accountMovementDate: '2026-12-08',
                categoryId: 'cat-food',
              ),
              PostingModel(
                id: '${testCase.entryId}-cr-rec',
                entryId: testCase.entryId,
                accountId: SystemControlAccounts.receivable,
                amountCents: 2000,
                direction: PostingDirection.credit,
                accountMovementDate: '2026-12-08',
              ),
            ];
            final allEntries = <JournalEntryModel>[
              loan.entry,
              otherPartyLoan.entry,
              entry,
            ];
            final allPostings = <PostingModel>[
              ...loan.postings,
              ...otherPartyLoan.postings,
              ...entryPostings,
            ];
            final allDebts = <DebtModel>[loan.debt, otherPartyLoan.debt];

            final classes = DoubleEntryEngine.classifyAllEntries(
              accounts: accounts,
              entries: allEntries,
              postings: allPostings,
              debts: allDebts,
              allocations: testCase.allocs,
            );
            expect(
              classes[testCase.entryId]?.status,
              EntryCurrencyStatus.mixedOrAmbiguous,
              reason:
                  'Currency classification should reject ${testCase.entryId}.',
            );

            final vms = UnifiedTransactionPresenter.presentAll(
              accounts: accounts,
              categories: categories,
              parties: <PartyModel>[personA, personB],
              entries: allEntries,
              postings: allPostings,
              debts: allDebts,
              allocations: testCase.allocs,
            );
            expect(
              vms
                  .firstWhere((v) => v.entryId == testCase.entryId)
                  .transactionType,
              isNot(UnifiedTransactionType.receivableSettledExpense),
              reason: 'Presenter should reject ${testCase.entryId}.',
            );
          }
        },
      );

      test(
        '8 & 9. Voiding a receivable-funded settlement restores outstanding '
        'balance and restoring it reapplies allocations accurately',
        () {
          final loan = buildReceivable(
            entryId: 'je-vr-loan',
            debtId: 'debt-vr-loan',
            partyId: personA.id,
            amountCents: 10000,
            occurrenceDate: '2026-11-01',
            createdAtUtc: DateTime.utc(2026, 11, 1, 9),
          );
          final offset = DoubleEntryEngine.buildReceivableFundedExpense(
            settlementEntryId: 'je-vr-offset',
            partyId: personA.id,
            expenseAmountCents: 6000,
            expenseDate: '2026-12-08',
            description: 'Offset lunch',
            categoryId: 'cat-food',
            debts: <DebtModel>[loan.debt],
            entries: <JournalEntryModel>[loan.entry],
            postings: loan.postings,
            accounts: accounts,
            categories: categories,
          );

          // Active offset leaves 4000 outstanding.
          final afterOffsetPlan =
              DoubleEntryEngine.planDebtSettlementAllocations(
            partyId: personA.id,
            debtType: DebtType.receivable,
            repaymentPrincipalCents: 4000,
            debts: <DebtModel>[offset.updatedDebts.single],
            entries: <JournalEntryModel>[loan.entry, offset.entry],
            postings: <PostingModel>[...loan.postings, ...offset.postings],
            accounts: accounts,
            existingAllocations: offset.allocations,
          );
          expect(afterOffsetPlan.totalEligibleOutstandingCents, 4000);

          // 8. Voiding the offset entry restores the full 10000 receivable.
          final voidedOffsetEntry = offset.entry.copyWith(
            isVoided: true,
            voidReason: 'Entered wrong',
          );
          final afterVoidPlan = DoubleEntryEngine.planDebtSettlementAllocations(
            partyId: personA.id,
            debtType: DebtType.receivable,
            repaymentPrincipalCents: 10000,
            debts: <DebtModel>[offset.updatedDebts.single],
            entries: <JournalEntryModel>[loan.entry, voidedOffsetEntry],
            postings: <PostingModel>[...loan.postings, ...offset.postings],
            accounts: accounts,
            existingAllocations: offset.allocations,
          );
          expect(afterVoidPlan.totalEligibleOutstandingCents, 10000);

          // 9. Restoring the offset entry reapplies the 6000 allocation.
          final restoredEntry = voidedOffsetEntry.copyWith(isVoided: false);
          final afterRestorePlan =
              DoubleEntryEngine.planDebtSettlementAllocations(
            partyId: personA.id,
            debtType: DebtType.receivable,
            repaymentPrincipalCents: 4000,
            debts: <DebtModel>[offset.updatedDebts.single],
            entries: <JournalEntryModel>[loan.entry, restoredEntry],
            postings: <PostingModel>[...loan.postings, ...offset.postings],
            accounts: accounts,
            existingAllocations: offset.allocations,
          );
          expect(afterRestorePlan.totalEligibleOutstandingCents, 4000);
        },
      );

      test(
        '10 & 11. Debt history distinguishes repayment, equity non-cash, and '
        'receivable expense offset while Stage 2A.1 & single-loan stay intact',
        () {
          final loan = buildReceivable(
            entryId: 'je-hist-loan',
            debtId: 'debt-hist-loan',
            partyId: personA.id,
            amountCents: 15000,
            occurrenceDate: '2026-10-01',
            createdAtUtc: DateTime.utc(2026, 10, 1, 9),
          );
          final loan2 = buildReceivable(
            entryId: 'je-hist-loan-2',
            debtId: 'debt-hist-loan-2',
            partyId: personA.id,
            amountCents: 5000,
            occurrenceDate: '2026-10-05',
            createdAtUtc: DateTime.utc(2026, 10, 5, 9),
          );

          final cashRepay = DoubleEntryEngine.buildDebtSettlement(
            settlementEntryId: 'je-hist-cash',
            debt: loan.debt,
            settlementAssetAccountId: bankEtb.id,
            debtAccountId: SystemControlAccounts.receivable,
            allocatedPrincipalCents: 3000,
            settlementDate: '2026-11-01',
            description: 'Cash repayment',
          );
          final cashEntry = cashRepay['entry'] as JournalEntryModel;
          final cashPostings = cashRepay['postings'] as List<PostingModel>;
          final cashAlloc =
              cashRepay['allocation'] as SettlementAllocationModel;

          final equityForgive = DoubleEntryEngine.buildNonCashDebtSettlement(
            settlementEntryId: 'je-hist-eq',
            debt: loan.debt,
            allocatedPrincipalCents: 2000,
            settlementDate: '2026-11-05',
            description: 'Partial forgiveness',
          );

          final offset = DoubleEntryEngine.buildReceivableFundedExpense(
            settlementEntryId: 'je-hist-off',
            partyId: personA.id,
            expenseAmountCents: 4000,
            expenseDate: '2026-11-10',
            description: 'Shared supplies offset',
            categoryId: 'cat-food',
            debts: <DebtModel>[loan.debt],
            entries: <JournalEntryModel>[
              loan.entry,
              cashEntry,
              equityForgive.entry,
            ],
            postings: <PostingModel>[
              ...loan.postings,
              ...cashPostings,
              ...equityForgive.postings,
            ],
            accounts: accounts,
            categories: categories,
            existingAllocations: <SettlementAllocationModel>[
              cashAlloc,
              equityForgive.allocation,
            ],
          );

          final history =
              UnifiedTransactionPresenter.resolveDebtHistoryTransactions(
            debt: offset.updatedDebts.single,
            accounts: accounts,
            categories: categories,
            parties: <PartyModel>[personA],
            entries: <JournalEntryModel>[
              loan.entry,
              cashEntry,
              equityForgive.entry,
              offset.entry,
            ],
            postings: <PostingModel>[
              ...loan.postings,
              ...cashPostings,
              ...equityForgive.postings,
              ...offset.postings,
            ],
            debts: <DebtModel>[offset.updatedDebts.single],
            allocations: <SettlementAllocationModel>[
              cashAlloc,
              equityForgive.allocation,
              ...offset.allocations,
            ],
          );

          final cashRes = history.settlements.firstWhere(
            (s) => s.resolvedEntryId == 'je-hist-cash',
          );
          final eqRes = history.settlements.firstWhere(
            (s) => s.resolvedEntryId == 'je-hist-eq',
          );
          final offRes = history.settlements.firstWhere(
            (s) => s.resolvedEntryId == 'je-hist-off',
          );

          expect(cashRes.kind, UnifiedDebtHistoryEntryKind.repayment);
          expect(cashRes.isNonCash, isFalse);
          expect(eqRes.kind, UnifiedDebtHistoryEntryKind.nonCashSettlement);
          expect(eqRes.isNonCash, isTrue);
          expect(
            offRes.kind,
            UnifiedDebtHistoryEntryKind.receivableExpenseOffset,
          );
          expect(offRes.isNonCash, isTrue);

          // Stage 2A.1 multi-loan cash repayment still settles oldest-first.
          final multiCash = DoubleEntryEngine.buildMultiDebtSettlement(
            settlementEntryId: 'je-hist-multi-cash',
            partyId: personA.id,
            debtType: DebtType.receivable,
            settlementAssetAccountId: bankEtb.id,
            repaymentPrincipalCents: 7000,
            debts: <DebtModel>[loan.debt, loan2.debt],
            entries: <JournalEntryModel>[
              loan.entry,
              loan2.entry,
              cashEntry,
              equityForgive.entry,
              offset.entry,
            ],
            postings: <PostingModel>[
              ...loan.postings,
              ...loan2.postings,
              ...cashPostings,
              ...equityForgive.postings,
              ...offset.postings,
            ],
            accounts: accounts,
            existingAllocations: <SettlementAllocationModel>[
              cashAlloc,
              equityForgive.allocation,
              ...offset.allocations,
            ],
            settlementDate: '2026-11-20',
            description: 'Multi-loan cash repayment',
          );
          expect(multiCash.allocations.length, 2);
          expect(multiCash.allocations[0].debtId, 'debt-hist-loan');
          expect(multiCash.allocations[0].allocatedCents, 6000);
          expect(multiCash.allocations[1].debtId, 'debt-hist-loan-2');
          expect(multiCash.allocations[1].allocatedCents, 1000);

          // Single-loan cash repayment remains unchanged.
          final singleCash = DoubleEntryEngine.buildDebtSettlement(
            settlementEntryId: 'je-hist-single-cash',
            debt: loan2.debt,
            settlementAssetAccountId: bankEtb.id,
            debtAccountId: SystemControlAccounts.receivable,
            allocatedPrincipalCents: 2000,
            settlementDate: '2026-11-21',
            description: 'Single-loan cash repayment',
          );
          final singleAlloc =
              singleCash['allocation'] as SettlementAllocationModel;
          expect(singleAlloc.debtId, loan2.debt.id);
          expect(singleAlloc.allocatedCents, 2000);
        },
      );
    });

    group('Stage 2A.3.3 — Opening-Balance Receivable Classification', () {
      test(
        'Opening-balance ETB receivable stays ETB after partial and full '
        'receivable-funded expense offsets',
        () {
          final openBuilt = DoubleEntryEngine.buildOpeningDebt(
            entryId: 'je-open-rec-1',
            debtId: 'debt-open-rec-1',
            debtType: DebtType.receivable,
            partyId: personA.id,
            principalCents: 6000,
            occurrenceDate: '2026-10-01',
            description: 'Opening receivable from Person A',
            currencyCode: 'ETB',
            createdAt: DateTime.utc(2026, 10, 1, 9),
          );

          // Partial offset (2500 of 6000).
          final part1 = DoubleEntryEngine.buildReceivableFundedExpense(
            settlementEntryId: 'je-open-offset-1',
            partyId: personA.id,
            expenseAmountCents: 2500,
            expenseDate: '2026-11-05',
            description: 'Groceries offset 1',
            categoryId: 'cat-food',
            debts: <DebtModel>[openBuilt.debt],
            entries: <JournalEntryModel>[openBuilt.entry],
            postings: openBuilt.postings,
            accounts: accounts,
            categories: categories,
            createdAt: DateTime.utc(2026, 11, 5, 10),
          );
          expect(part1.updatedDebts.single.outstandingCents, 3500);
          expect(part1.updatedDebts.single.status, DebtStatus.active);

          final clsAfterPart1 = DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: <JournalEntryModel>[openBuilt.entry, part1.entry],
            postings: <PostingModel>[...openBuilt.postings, ...part1.postings],
            debts: <DebtModel>[openBuilt.debt],
            allocations: part1.allocations,
          );
          expect(clsAfterPart1[openBuilt.entry.id]!.isEligibleEtb, isTrue);
          expect(clsAfterPart1[part1.entry.id]!.isEligibleEtb, isTrue);

          // Full remaining offset (3500 of 3500).
          final part2 = DoubleEntryEngine.buildReceivableFundedExpense(
            settlementEntryId: 'je-open-offset-2',
            partyId: personA.id,
            expenseAmountCents: 3500,
            expenseDate: '2026-11-08',
            description: 'Transport offset 2',
            categoryId: 'cat-transport',
            debts: <DebtModel>[openBuilt.debt],
            entries: <JournalEntryModel>[openBuilt.entry, part1.entry],
            postings: <PostingModel>[...openBuilt.postings, ...part1.postings],
            accounts: accounts,
            existingAllocations: part1.allocations,
            categories: categories,
            createdAt: DateTime.utc(2026, 11, 8, 10),
          );
          expect(part2.updatedDebts.single.outstandingCents, 0);
          expect(part2.updatedDebts.single.status, DebtStatus.settled);

          final clsAfterPart2 = DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: <JournalEntryModel>[
              openBuilt.entry,
              part1.entry,
              part2.entry,
            ],
            postings: <PostingModel>[
              ...openBuilt.postings,
              ...part1.postings,
              ...part2.postings,
            ],
            debts: <DebtModel>[openBuilt.debt],
            allocations: <SettlementAllocationModel>[
              ...part1.allocations,
              ...part2.allocations,
            ],
          );
          expect(clsAfterPart2[openBuilt.entry.id]!.isEligibleEtb, isTrue);
          expect(clsAfterPart2[part1.entry.id]!.isEligibleEtb, isTrue);
          expect(clsAfterPart2[part2.entry.id]!.isEligibleEtb, isTrue);
        },
      );

      test(
        'Rejects malformed zero-leg settlements and payable-linked offsets '
        'while preserving NULL-currency isolation, equity forgiveness, and '
        'cash-funded receivable classification',
        () {
          final openRec = DoubleEntryEngine.buildOpeningDebt(
            entryId: 'je-open-guard-rec',
            debtId: 'debt-open-guard-rec',
            debtType: DebtType.receivable,
            partyId: personA.id,
            principalCents: 5000,
            occurrenceDate: '2026-10-01',
            description: 'Opening receivable',
            currencyCode: 'ETB',
          );

          // 1. Reversed posting direction (Dr Receivable, Cr Expense).
          final reversedEntry = JournalEntryModel(
            id: 'je-bad-rev',
            entryType: EntryType.settlement,
            description: 'Reversed direction',
            occurrenceDate: '2026-11-05',
          );
          final reversedPostings = <PostingModel>[
            PostingModel(
              id: 'p-bad-rev-1',
              entryId: reversedEntry.id,
              accountId: SystemControlAccounts.receivable,
              amountCents: 2000,
              direction: PostingDirection.debit,
              accountMovementDate: '2026-11-05',
            ),
            PostingModel(
              id: 'p-bad-rev-2',
              entryId: reversedEntry.id,
              accountId: SystemControlAccounts.expense,
              amountCents: 2000,
              direction: PostingDirection.credit,
              accountMovementDate: '2026-11-05',
              categoryId: 'cat-food',
            ),
          ];
          final reversedAlloc = SettlementAllocationModel(
            id: 'alloc-bad-rev',
            settlementEntryId: reversedEntry.id,
            debtId: openRec.debt.id,
            allocatedCents: 2000,
            settlementDate: '2026-11-05',
          );
          final revCls = DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: <JournalEntryModel>[openRec.entry, reversedEntry],
            postings: <PostingModel>[...openRec.postings, ...reversedPostings],
            debts: <DebtModel>[openRec.debt],
            allocations: <SettlementAllocationModel>[reversedAlloc],
          );
          expect(
            revCls[openRec.entry.id]!.status,
            EntryCurrencyStatus.mixedOrAmbiguous,
          );
          expect(
            revCls[reversedEntry.id]!.status,
            EntryCurrencyStatus.mixedOrAmbiguous,
          );

          // 2. Allocation sum mismatch against receivable credit total.
          final mismatchEntry = JournalEntryModel(
            id: 'je-bad-mismatch',
            entryType: EntryType.settlement,
            description: 'Allocation sum mismatch',
            occurrenceDate: '2026-11-06',
          );
          final mismatchPostings = <PostingModel>[
            PostingModel(
              id: 'p-bad-mm-1',
              entryId: mismatchEntry.id,
              accountId: SystemControlAccounts.expense,
              amountCents: 2000,
              direction: PostingDirection.debit,
              accountMovementDate: '2026-11-06',
              categoryId: 'cat-food',
            ),
            PostingModel(
              id: 'p-bad-mm-2',
              entryId: mismatchEntry.id,
              accountId: SystemControlAccounts.receivable,
              amountCents: 2000,
              direction: PostingDirection.credit,
              accountMovementDate: '2026-11-06',
            ),
          ];
          final mismatchAlloc = SettlementAllocationModel(
            id: 'alloc-bad-mm',
            settlementEntryId: mismatchEntry.id,
            debtId: openRec.debt.id,
            allocatedCents: 1500,
            settlementDate: '2026-11-06',
          );
          final mmCls = DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: <JournalEntryModel>[openRec.entry, mismatchEntry],
            postings: <PostingModel>[...openRec.postings, ...mismatchPostings],
            debts: <DebtModel>[openRec.debt],
            allocations: <SettlementAllocationModel>[mismatchAlloc],
          );
          expect(
            mmCls[openRec.entry.id]!.status,
            EntryCurrencyStatus.mixedOrAmbiguous,
          );
          expect(
            mmCls[mismatchEntry.id]!.status,
            EntryCurrencyStatus.mixedOrAmbiguous,
          );

          // 3. Opening payable linked to receivable-funded expense structure.
          final openPay = DoubleEntryEngine.buildOpeningDebt(
            entryId: 'je-open-guard-pay',
            debtId: 'debt-open-guard-pay',
            debtType: DebtType.payable,
            partyId: personA.id,
            principalCents: 4000,
            occurrenceDate: '2026-10-01',
            description: 'Opening payable',
            currencyCode: 'ETB',
          );
          final payOffsetEntry = JournalEntryModel(
            id: 'je-bad-pay-offset',
            entryType: EntryType.settlement,
            description: 'Tampered payable offset',
            occurrenceDate: '2026-11-06',
          );
          final payOffsetPostings = <PostingModel>[
            PostingModel(
              id: 'p-bad-po-1',
              entryId: payOffsetEntry.id,
              accountId: SystemControlAccounts.expense,
              amountCents: 2000,
              direction: PostingDirection.debit,
              accountMovementDate: '2026-11-06',
              categoryId: 'cat-food',
            ),
            PostingModel(
              id: 'p-bad-po-2',
              entryId: payOffsetEntry.id,
              accountId: SystemControlAccounts.receivable,
              amountCents: 2000,
              direction: PostingDirection.credit,
              accountMovementDate: '2026-11-06',
            ),
          ];
          final payOffsetAlloc = SettlementAllocationModel(
            id: 'alloc-bad-po',
            settlementEntryId: payOffsetEntry.id,
            debtId: openPay.debt.id,
            allocatedCents: 2000,
            settlementDate: '2026-11-06',
          );
          final payCls = DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: <JournalEntryModel>[openPay.entry, payOffsetEntry],
            postings: <PostingModel>[...openPay.postings, ...payOffsetPostings],
            debts: <DebtModel>[openPay.debt],
            allocations: <SettlementAllocationModel>[payOffsetAlloc],
          );
          expect(
            payCls[openPay.entry.id]!.status,
            EntryCurrencyStatus.mixedOrAmbiguous,
          );
          expect(
            payCls[payOffsetEntry.id]!.status,
            EntryCurrencyStatus.mixedOrAmbiguous,
          );

          // 4. Historical NULL-currency opening receivable remains ambiguous.
          final nullEntry = JournalEntryModel(
            id: 'je-open-null',
            entryType: EntryType.debtIssuance,
            description: 'Historical NULL-currency opening receivable',
            occurrenceDate: '2026-10-01',
          );
          final nullDebt = DebtModel(
            id: 'debt-open-null',
            originEntryId: nullEntry.id,
            partyId: personA.id,
            debtType: DebtType.receivable,
            principalCents: 5000,
            outstandingCents: 5000,
            sourceType: 'opening_balance',
            currencyCode: null,
            status: DebtStatus.active,
          );
          final nullPostings = openRec.postings
              .map(
                (p) => PostingModel(
                  id: '${p.id}-null',
                  entryId: nullEntry.id,
                  accountId: p.accountId,
                  amountCents: p.amountCents,
                  direction: p.direction,
                  accountMovementDate: p.accountMovementDate,
                  categoryId: p.categoryId,
                ),
              )
              .toList();
          final nullOffsetEntry = JournalEntryModel(
            id: 'je-open-null-offset',
            entryType: EntryType.settlement,
            description: 'Offset against NULL opening receivable',
            occurrenceDate: '2026-11-07',
          );
          final nullOffsetPostings = <PostingModel>[
            PostingModel(
              id: 'p-null-off-1',
              entryId: nullOffsetEntry.id,
              accountId: SystemControlAccounts.expense,
              amountCents: 1000,
              direction: PostingDirection.debit,
              accountMovementDate: '2026-11-07',
              categoryId: 'cat-food',
            ),
            PostingModel(
              id: 'p-null-off-2',
              entryId: nullOffsetEntry.id,
              accountId: SystemControlAccounts.receivable,
              amountCents: 1000,
              direction: PostingDirection.credit,
              accountMovementDate: '2026-11-07',
            ),
          ];
          final nullOffsetAlloc = SettlementAllocationModel(
            id: 'alloc-null-off',
            settlementEntryId: nullOffsetEntry.id,
            debtId: nullDebt.id,
            allocatedCents: 1000,
            settlementDate: '2026-11-07',
          );
          final nullCls = DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: <JournalEntryModel>[nullEntry, nullOffsetEntry],
            postings: <PostingModel>[...nullPostings, ...nullOffsetPostings],
            debts: <DebtModel>[nullDebt],
            allocations: <SettlementAllocationModel>[nullOffsetAlloc],
          );
          expect(
            nullCls[nullEntry.id]!.status,
            EntryCurrencyStatus.mixedOrAmbiguous,
          );
          expect(
            nullCls[nullOffsetEntry.id]!.status,
            EntryCurrencyStatus.mixedOrAmbiguous,
          );

          // 5. Equity-based non-cash forgiveness and cash-funded receivable
          //    classification remain unchanged.
          final eqForgive = DoubleEntryEngine.buildNonCashDebtSettlement(
            settlementEntryId: 'je-open-eq-forgive',
            debt: openRec.debt,
            allocatedPrincipalCents: 1500,
            settlementDate: '2026-11-08',
            description: 'Equity forgiveness',
            currencyCode: 'ETB',
          );
          final eqCls = DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: <JournalEntryModel>[openRec.entry, eqForgive.entry],
            postings: <PostingModel>[
              ...openRec.postings,
              ...eqForgive.postings
            ],
            debts: <DebtModel>[openRec.debt],
            allocations: <SettlementAllocationModel>[eqForgive.allocation],
          );
          expect(eqCls[openRec.entry.id]!.isEligibleEtb, isTrue);
          expect(eqCls[eqForgive.entry.id]!.isEligibleEtb, isTrue);

          final cashLoan = buildReceivable(
            entryId: 'je-cash-origin-2a33',
            debtId: 'debt-cash-origin-2a33',
            partyId: personA.id,
            amountCents: 3000,
            occurrenceDate: '2026-11-01',
            createdAtUtc: DateTime.utc(2026, 11, 1, 9),
          );
          final cashOffset = DoubleEntryEngine.buildReceivableFundedExpense(
            settlementEntryId: 'je-cash-offset-2a33',
            partyId: personA.id,
            expenseAmountCents: 1000,
            expenseDate: '2026-11-09',
            description: 'Offset cash-funded loan',
            categoryId: 'cat-food',
            debts: <DebtModel>[cashLoan.debt],
            entries: <JournalEntryModel>[cashLoan.entry],
            postings: cashLoan.postings,
            accounts: accounts,
            categories: categories,
          );
          final cashCls = DoubleEntryEngine.classifyAllEntries(
            accounts: accounts,
            entries: <JournalEntryModel>[cashLoan.entry, cashOffset.entry],
            postings: <PostingModel>[
              ...cashLoan.postings,
              ...cashOffset.postings,
            ],
            debts: <DebtModel>[cashLoan.debt],
            allocations: cashOffset.allocations,
          );
          expect(cashCls[cashLoan.entry.id]!.isEligibleEtb, isTrue);
          expect(cashCls[cashOffset.entry.id]!.isEligibleEtb, isTrue);
        },
      );
    });
  });
}
