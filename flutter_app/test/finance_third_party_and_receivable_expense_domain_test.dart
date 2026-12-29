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
  });
}
