import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';

void main() {
  group('Stage 2A.1 — Shared Multi-Loan Repayment Engine', () {
    late AccountModel bankEtb;
    late AccountModel telebirrEtb;
    late AccountModel usdAccount;
    late AccountModel sysEquity;
    late AccountModel sysIncome;
    late AccountModel sysExpense;
    late AccountModel sysReceivable;
    late AccountModel sysPayable;
    late List<AccountModel> accounts;

    setUp(() {
      bankEtb = AccountModel(
        id: 'acc-bank-etb',
        name: 'Primary Bank',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
      );
      telebirrEtb = AccountModel(
        id: 'acc-mobile-etb',
        name: 'Mobile Wallet',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
      );
      usdAccount = AccountModel(
        id: 'acc-usd-bank',
        name: 'Foreign Account',
        type: AccountType.asset,
        subType: AccountSubType.bank,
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
      accounts = <AccountModel>[
        bankEtb,
        telebirrEtb,
        usdAccount,
        sysEquity,
        sysIncome,
        sysExpense,
        sysReceivable,
        sysPayable,
      ];
    });

    ({JournalEntryModel entry, List<PostingModel> postings, DebtModel debt})
        makeReceivable({
      required String entryId,
      required String debtId,
      required String partyId,
      required int amountCents,
      required String occurrenceDate,
      required DateTime createdAtUtc,
      String? sourceAccountId,
      String? currencyCode = 'ETB',
      DebtStatus status = DebtStatus.active,
      String? writeOffEntryId,
      String? description,
    }) {
      final built = DoubleEntryEngine.buildLendMoney(
        entryId: entryId,
        debtId: debtId,
        partyId: partyId,
        receivableAccountId: SystemControlAccounts.receivable,
        sourceAssetAccountId: sourceAccountId ?? bankEtb.id,
        amountCents: amountCents,
        date: occurrenceDate,
        description: description ?? 'Loan $debtId',
        currencyCode: currencyCode,
      );
      final rawDebt = built['debt'] as DebtModel;
      final debt = DebtModel(
        id: rawDebt.id,
        originEntryId: rawDebt.originEntryId,
        partyId: rawDebt.partyId,
        debtType: rawDebt.debtType,
        principalCents: rawDebt.principalCents,
        outstandingCents: rawDebt.outstandingCents,
        description: rawDebt.description,
        currencyCode: currencyCode,
        status: status,
        writeOffEntryId: writeOffEntryId,
        createdAt: createdAtUtc.toUtc(),
      );
      return (
        entry: built['entry'] as JournalEntryModel,
        postings: built['postings'] as List<PostingModel>,
        debt: debt,
      );
    }

    ({JournalEntryModel entry, List<PostingModel> postings, DebtModel debt})
        makePayable({
      required String entryId,
      required String debtId,
      required String partyId,
      required int amountCents,
      required String occurrenceDate,
      required DateTime createdAtUtc,
      String? destAccountId,
      String? currencyCode = 'ETB',
      String? description,
    }) {
      final built = DoubleEntryEngine.buildBorrowMoney(
        entryId: entryId,
        debtId: debtId,
        partyId: partyId,
        destAssetAccountId: destAccountId ?? bankEtb.id,
        payableAccountId: SystemControlAccounts.payable,
        amountCents: amountCents,
        date: occurrenceDate,
        description: description ?? 'Borrowed $debtId',
        currencyCode: currencyCode,
      );
      final rawDebt = built['debt'] as DebtModel;
      final debt = DebtModel(
        id: rawDebt.id,
        originEntryId: rawDebt.originEntryId,
        partyId: rawDebt.partyId,
        debtType: rawDebt.debtType,
        principalCents: rawDebt.principalCents,
        outstandingCents: rawDebt.outstandingCents,
        description: rawDebt.description,
        currencyCode: currencyCode,
        status: DebtStatus.active,
        createdAt: createdAtUtc.toUtc(),
      );
      return (
        entry: built['entry'] as JournalEntryModel,
        postings: built['postings'] as List<PostingModel>,
        debt: debt,
      );
    }

    test(
      '1 & 3. Automatic oldest-first allocation across two loans with '
      'partial next loan',
      () {
      final loanA = makeReceivable(
        entryId: 'e-loan-a',
        debtId: 'debt-a',
        partyId: 'party-x',
        amountCents: 2000,
        occurrenceDate: '2026-11-01',
        createdAtUtc: DateTime.utc(2026, 11, 1, 9),
      );
      final loanB = makeReceivable(
        entryId: 'e-loan-b',
        debtId: 'debt-b',
        partyId: 'party-x',
        amountCents: 3000,
        occurrenceDate: '2026-11-05',
        createdAtUtc: DateTime.utc(2026, 11, 5, 9),
      );

      // Provide newest-first order to prove comparator is oldest-first.
      final result = DoubleEntryEngine.buildMultiDebtSettlement(
        settlementEntryId: 'e-settle-1',
        partyId: 'party-x',
        debtType: DebtType.receivable,
        settlementAssetAccountId: telebirrEtb.id,
        repaymentPrincipalCents: 2500,
        debts: <DebtModel>[loanB.debt, loanA.debt],
        entries: <JournalEntryModel>[loanB.entry, loanA.entry],
        postings: <PostingModel>[...loanB.postings, ...loanA.postings],
        accounts: accounts,
        settlementDate: '2026-11-10',
        description: 'Repayment from Person X',
      );

      expect(result.entry.entryType, EntryType.settlement);
      expect(result.allocations.length, 2);
      expect(result.allocations[0].debtId, 'debt-a');
      expect(result.allocations[0].allocatedCents, 2000);
      expect(result.allocations[1].debtId, 'debt-b');
      expect(result.allocations[1].allocatedCents, 500);

      expect(result.updatedDebts[0].id, 'debt-a');
      expect(result.updatedDebts[0].outstandingCents, 0);
      expect(result.updatedDebts[0].status, DebtStatus.settled);
      expect(result.updatedDebts[1].id, 'debt-b');
      expect(result.updatedDebts[1].outstandingCents, 2500);
      expect(result.updatedDebts[1].status, DebtStatus.active);
      expect(result.plan.totalEligibleOutstandingCents, 5000);
      expect(result.plan.remainingPersonOutstandingCents, 2500);

      // Principal represented exactly once in balanced journal entry postings.
      DoubleEntryEngine.validateBalancedEntry(result.postings);
      expect(result.postings.length, 2);
      final assetDebit = result.postings.singleWhere(
        (p) => p.accountId == telebirrEtb.id,
      );
      final recCredit = result.postings.singleWhere(
        (p) => p.accountId == SystemControlAccounts.receivable,
      );
      expect(assetDebit.direction, PostingDirection.debit);
      expect(assetDebit.amountCents, 2500);
      expect(recCredit.direction, PostingDirection.credit);
      expect(recCredit.amountCents, 2500);
    });

    test(
      '2. Automatic allocation across three loans in chronological order',
      () {
      final loan1 = makeReceivable(
        entryId: 'e-1',
        debtId: 'debt-1',
        partyId: 'party-x',
        amountCents: 1500,
        occurrenceDate: '2026-10-01',
        createdAtUtc: DateTime.utc(2026, 10, 1, 8),
      );
      final loan2 = makeReceivable(
        entryId: 'e-2',
        debtId: 'debt-2',
        partyId: 'party-x',
        amountCents: 2000,
        occurrenceDate: '2026-10-10',
        createdAtUtc: DateTime.utc(2026, 10, 10, 8),
      );
      final loan3 = makeReceivable(
        entryId: 'e-3',
        debtId: 'debt-3',
        partyId: 'party-x',
        amountCents: 3000,
        occurrenceDate: '2026-10-20',
        createdAtUtc: DateTime.utc(2026, 10, 20, 8),
      );

      final plan = DoubleEntryEngine.planDebtSettlementAllocations(
        partyId: 'party-x',
        debtType: DebtType.receivable,
        repaymentPrincipalCents: 4500,
        debts: <DebtModel>[loan3.debt, loan1.debt, loan2.debt],
        entries: <JournalEntryModel>[loan3.entry, loan1.entry, loan2.entry],
        postings: <PostingModel>[
          ...loan3.postings,
          ...loan1.postings,
          ...loan2.postings,
        ],
        accounts: accounts,
      );

      expect(plan.allocations.map((a) => a.debt.id).toList(), <String>[
        'debt-1',
        'debt-2',
        'debt-3',
      ]);
      expect(plan.allocations.map((a) => a.allocatedCents).toList(), <int>[
        1500,
        2000,
        1000,
      ]);
      expect(
        plan.allocations.map((a) => a.remainingOutstandingAfterCents).toList(),
        <int>[0, 0, 2000],
      );
      expect(plan.remainingPersonOutstandingCents, 2000);
    });

    test(
      '4 & 5. Manual allocation across multiple loans preserves '
      'unallocated balances',
      () {
      final loanA = makeReceivable(
        entryId: 'e-ma',
        debtId: 'debt-a',
        partyId: 'party-x',
        amountCents: 2000,
        occurrenceDate: '2026-11-01',
        createdAtUtc: DateTime.utc(2026, 11, 1, 9),
      );
      final loanB = makeReceivable(
        entryId: 'e-mb',
        debtId: 'debt-b',
        partyId: 'party-x',
        amountCents: 3000,
        occurrenceDate: '2026-11-02',
        createdAtUtc: DateTime.utc(2026, 11, 2, 9),
      );
      final loanC = makeReceivable(
        entryId: 'e-mc',
        debtId: 'debt-c',
        partyId: 'party-x',
        amountCents: 4000,
        occurrenceDate: '2026-11-03',
        createdAtUtc: DateTime.utc(2026, 11, 3, 9),
      );

      final result = DoubleEntryEngine.buildMultiDebtSettlement(
        settlementEntryId: 'e-settle-manual',
        partyId: 'party-x',
        debtType: DebtType.receivable,
        settlementAssetAccountId: bankEtb.id,
        repaymentPrincipalCents: 2500,
        debts: <DebtModel>[loanA.debt, loanB.debt, loanC.debt],
        entries: <JournalEntryModel>[loanA.entry, loanB.entry, loanC.entry],
        postings: <PostingModel>[
          ...loanA.postings,
          ...loanB.postings,
          ...loanC.postings,
        ],
        accounts: accounts,
        strategy: DebtAllocationStrategy.manual,
        manualAllocations: const <ManualDebtAllocationInput>[
          ManualDebtAllocationInput(debtId: 'debt-a', allocatedCents: 1000),
          ManualDebtAllocationInput(debtId: 'debt-b', allocatedCents: 1500),
        ],
        settlementDate: '2026-11-10',
        description: 'Manual split repayment',
      );

      expect(result.allocations.length, 2);
      expect(result.updatedDebts[0].id, 'debt-a');
      expect(result.updatedDebts[0].outstandingCents, 1000);
      expect(result.updatedDebts[0].status, DebtStatus.active);
      expect(result.updatedDebts[1].id, 'debt-b');
      expect(result.updatedDebts[1].outstandingCents, 1500);
      expect(result.updatedDebts[1].status, DebtStatus.active);
      // Loan C untouched, total remaining person balance reflects all three.
      expect(result.plan.totalEligibleOutstandingCents, 9000);
      expect(result.plan.remainingPersonOutstandingCents, 6500);
      DoubleEntryEngine.validateBalancedEntry(result.postings);
    });

    test(
      '6. Deterministic ordering uses createdAt UTC then debt ID '
      'ascending when dates tie',
      () {
      final sameTime = DateTime.utc(2026, 11, 1, 10, 0);
      final laterTime = DateTime.utc(2026, 11, 1, 12, 0);

      final debtZ = makeReceivable(
        entryId: 'e-z',
        debtId: 'debt-z',
        partyId: 'party-x',
        amountCents: 1000,
        occurrenceDate: '2026-11-01',
        createdAtUtc: sameTime,
      );
      final debtA = makeReceivable(
        entryId: 'e-a',
        debtId: 'debt-a',
        partyId: 'party-x',
        amountCents: 1000,
        occurrenceDate: '2026-11-01',
        createdAtUtc: sameTime,
      );
      final debtLater = makeReceivable(
        entryId: 'e-later',
        debtId: 'debt-0',
        partyId: 'party-x',
        amountCents: 1000,
        occurrenceDate: '2026-11-01',
        createdAtUtc: laterTime,
      );

      final plan = DoubleEntryEngine.planDebtSettlementAllocations(
        partyId: 'party-x',
        debtType: DebtType.receivable,
        repaymentPrincipalCents: 2500,
        debts: <DebtModel>[debtLater.debt, debtZ.debt, debtA.debt],
        entries: <JournalEntryModel>[
          debtLater.entry,
          debtZ.entry,
          debtA.entry,
        ],
        postings: <PostingModel>[
          ...debtLater.postings,
          ...debtZ.postings,
          ...debtA.postings,
        ],
        accounts: accounts,
      );

      expect(plan.allocations.map((a) => a.debt.id).toList(), <String>[
        'debt-a',
        'debt-z',
        'debt-0',
      ]);
      expect(plan.allocations.map((a) => a.allocatedCents).toList(), <int>[
        1000,
        1000,
        500,
      ]);
    });

    test('7. Rejects automatic repayment exceeding total eligible outstanding',
        () {
      final loanA = makeReceivable(
        entryId: 'e-oa',
        debtId: 'debt-a',
        partyId: 'party-x',
        amountCents: 2000,
        occurrenceDate: '2026-11-01',
        createdAtUtc: DateTime.utc(2026, 11, 1, 9),
      );
      final loanB = makeReceivable(
        entryId: 'e-ob',
        debtId: 'debt-b',
        partyId: 'party-x',
        amountCents: 3000,
        occurrenceDate: '2026-11-02',
        createdAtUtc: DateTime.utc(2026, 11, 2, 9),
      );

      expect(
        () => DoubleEntryEngine.planDebtSettlementAllocations(
          partyId: 'party-x',
          debtType: DebtType.receivable,
          repaymentPrincipalCents: 5001,
          debts: <DebtModel>[loanA.debt, loanB.debt],
          entries: <JournalEntryModel>[loanA.entry, loanB.entry],
          postings: <PostingModel>[...loanA.postings, ...loanB.postings],
          accounts: accounts,
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );
    });

    test(
      '8. Rejects manual allocation totals below or above repayment principal',
      () {
      final loanA = makeReceivable(
        entryId: 'e-sa',
        debtId: 'debt-a',
        partyId: 'party-x',
        amountCents: 2000,
        occurrenceDate: '2026-11-01',
        createdAtUtc: DateTime.utc(2026, 11, 1, 9),
      );
      final loanB = makeReceivable(
        entryId: 'e-sb',
        debtId: 'debt-b',
        partyId: 'party-x',
        amountCents: 3000,
        occurrenceDate: '2026-11-02',
        createdAtUtc: DateTime.utc(2026, 11, 2, 9),
      );

      expect(
        () => DoubleEntryEngine.planDebtSettlementAllocations(
          partyId: 'party-x',
          debtType: DebtType.receivable,
          repaymentPrincipalCents: 2500,
          debts: <DebtModel>[loanA.debt, loanB.debt],
          entries: <JournalEntryModel>[loanA.entry, loanB.entry],
          postings: <PostingModel>[...loanA.postings, ...loanB.postings],
          accounts: accounts,
          strategy: DebtAllocationStrategy.manual,
          manualAllocations: const <ManualDebtAllocationInput>[
            ManualDebtAllocationInput(debtId: 'debt-a', allocatedCents: 1000),
            ManualDebtAllocationInput(debtId: 'debt-b', allocatedCents: 1499),
          ],
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );

      expect(
        () => DoubleEntryEngine.planDebtSettlementAllocations(
          partyId: 'party-x',
          debtType: DebtType.receivable,
          repaymentPrincipalCents: 2500,
          debts: <DebtModel>[loanA.debt, loanB.debt],
          entries: <JournalEntryModel>[loanA.entry, loanB.entry],
          postings: <PostingModel>[...loanA.postings, ...loanB.postings],
          accounts: accounts,
          strategy: DebtAllocationStrategy.manual,
          manualAllocations: const <ManualDebtAllocationInput>[
            ManualDebtAllocationInput(debtId: 'debt-a', allocatedCents: 1000),
            ManualDebtAllocationInput(debtId: 'debt-b', allocatedCents: 1501),
          ],
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );
    });

    test('9. Rejects duplicate debt IDs in manual allocations', () {
      final loanA = makeReceivable(
        entryId: 'e-da',
        debtId: 'debt-a',
        partyId: 'party-x',
        amountCents: 3000,
        occurrenceDate: '2026-11-01',
        createdAtUtc: DateTime.utc(2026, 11, 1, 9),
      );

      expect(
        () => DoubleEntryEngine.planDebtSettlementAllocations(
          partyId: 'party-x',
          debtType: DebtType.receivable,
          repaymentPrincipalCents: 2000,
          debts: <DebtModel>[loanA.debt],
          entries: <JournalEntryModel>[loanA.entry],
          postings: loanA.postings,
          accounts: accounts,
          strategy: DebtAllocationStrategy.manual,
          manualAllocations: const <ManualDebtAllocationInput>[
            ManualDebtAllocationInput(debtId: 'debt-a', allocatedCents: 1000),
            ManualDebtAllocationInput(debtId: 'debt-a', allocatedCents: 1000),
          ],
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );
    });

    test('10. Rejects cross-person allocations', () {
      final loanX = makeReceivable(
        entryId: 'e-px',
        debtId: 'debt-x',
        partyId: 'party-x',
        amountCents: 2000,
        occurrenceDate: '2026-11-01',
        createdAtUtc: DateTime.utc(2026, 11, 1, 9),
      );
      final loanY = makeReceivable(
        entryId: 'e-py',
        debtId: 'debt-y',
        partyId: 'party-y',
        amountCents: 2000,
        occurrenceDate: '2026-11-01',
        createdAtUtc: DateTime.utc(2026, 11, 1, 9),
      );

      expect(
        () => DoubleEntryEngine.planDebtSettlementAllocations(
          partyId: 'party-x',
          debtType: DebtType.receivable,
          repaymentPrincipalCents: 2000,
          debts: <DebtModel>[loanX.debt, loanY.debt],
          entries: <JournalEntryModel>[loanX.entry, loanY.entry],
          postings: <PostingModel>[...loanX.postings, ...loanY.postings],
          accounts: accounts,
          strategy: DebtAllocationStrategy.manual,
          manualAllocations: const <ManualDebtAllocationInput>[
            ManualDebtAllocationInput(debtId: 'debt-x', allocatedCents: 1000),
            ManualDebtAllocationInput(debtId: 'debt-y', allocatedCents: 1000),
          ],
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );
    });

    test('11. Rejects incompatible receivable/payable debt types', () {
      final rec = makeReceivable(
        entryId: 'e-rec',
        debtId: 'debt-rec',
        partyId: 'party-x',
        amountCents: 2000,
        occurrenceDate: '2026-11-01',
        createdAtUtc: DateTime.utc(2026, 11, 1, 9),
      );
      final pay = makePayable(
        entryId: 'e-pay',
        debtId: 'debt-pay',
        partyId: 'party-x',
        amountCents: 2000,
        occurrenceDate: '2026-11-01',
        createdAtUtc: DateTime.utc(2026, 11, 1, 9),
      );

      expect(
        () => DoubleEntryEngine.planDebtSettlementAllocations(
          partyId: 'party-x',
          debtType: DebtType.receivable,
          repaymentPrincipalCents: 2000,
          debts: <DebtModel>[rec.debt, pay.debt],
          entries: <JournalEntryModel>[rec.entry, pay.entry],
          postings: <PostingModel>[...rec.postings, ...pay.postings],
          accounts: accounts,
          strategy: DebtAllocationStrategy.manual,
          manualAllocations: const <ManualDebtAllocationInput>[
            ManualDebtAllocationInput(debtId: 'debt-rec', allocatedCents: 1000),
            ManualDebtAllocationInput(debtId: 'debt-pay', allocatedCents: 1000),
          ],
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );
    });

    test('12. Rejects zero, negative, and over-limit allocations', () {
      final loanA = makeReceivable(
        entryId: 'e-va',
        debtId: 'debt-a',
        partyId: 'party-x',
        amountCents: 2000,
        occurrenceDate: '2026-11-01',
        createdAtUtc: DateTime.utc(2026, 11, 1, 9),
      );

      expect(
        () => DoubleEntryEngine.planDebtSettlementAllocations(
          partyId: 'party-x',
          debtType: DebtType.receivable,
          repaymentPrincipalCents: 0,
          debts: <DebtModel>[loanA.debt],
          entries: <JournalEntryModel>[loanA.entry],
          postings: loanA.postings,
          accounts: accounts,
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );

      expect(
        () => DoubleEntryEngine.planDebtSettlementAllocations(
          partyId: 'party-x',
          debtType: DebtType.receivable,
          repaymentPrincipalCents: 1000,
          debts: <DebtModel>[loanA.debt],
          entries: <JournalEntryModel>[loanA.entry],
          postings: loanA.postings,
          accounts: accounts,
          strategy: DebtAllocationStrategy.manual,
          manualAllocations: const <ManualDebtAllocationInput>[
            ManualDebtAllocationInput(debtId: 'debt-a', allocatedCents: 0),
          ],
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );

      expect(
        () => DoubleEntryEngine.planDebtSettlementAllocations(
          partyId: 'party-x',
          debtType: DebtType.receivable,
          repaymentPrincipalCents: 1000,
          debts: <DebtModel>[loanA.debt],
          entries: <JournalEntryModel>[loanA.entry],
          postings: loanA.postings,
          accounts: accounts,
          strategy: DebtAllocationStrategy.manual,
          manualAllocations: const <ManualDebtAllocationInput>[
            ManualDebtAllocationInput(debtId: 'debt-a', allocatedCents: -500),
          ],
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );

      expect(
        () => DoubleEntryEngine.planDebtSettlementAllocations(
          partyId: 'party-x',
          debtType: DebtType.receivable,
          repaymentPrincipalCents: 2500,
          debts: <DebtModel>[loanA.debt],
          entries: <JournalEntryModel>[loanA.entry],
          postings: loanA.postings,
          accounts: accounts,
          strategy: DebtAllocationStrategy.manual,
          manualAllocations: const <ManualDebtAllocationInput>[
            ManualDebtAllocationInput(debtId: 'debt-a', allocatedCents: 2500),
          ],
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );

      // Reconciled balance from active allocations beats stale high value.
      final priorSettle = JournalEntryModel(
        id: 'e-prior-settle',
        entryType: EntryType.settlement,
        description: 'Prior partial',
        occurrenceDate: '2026-11-03',
      );
      final priorAlloc = SettlementAllocationModel(
        id: 'alloc-prior',
        settlementEntryId: priorSettle.id,
        debtId: 'debt-a',
        allocatedCents: 1200,
        settlementDate: '2026-11-03',
      );
      expect(
        () => DoubleEntryEngine.planDebtSettlementAllocations(
          partyId: 'party-x',
          debtType: DebtType.receivable,
          repaymentPrincipalCents: 900,
          debts: <DebtModel>[loanA.debt], // stale outstandingCents == 2000
          entries: <JournalEntryModel>[loanA.entry, priorSettle],
          postings: loanA.postings,
          accounts: accounts,
          existingAllocations: <SettlementAllocationModel>[priorAlloc],
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );

      // Voided prior allocation restores reconciled outstanding balance.
      final voidedSettle = priorSettle.copyWith(isVoided: true);
      final restoredPlan = DoubleEntryEngine.planDebtSettlementAllocations(
        partyId: 'party-x',
        debtType: DebtType.receivable,
        repaymentPrincipalCents: 2000,
        debts: <DebtModel>[loanA.debt.copyWith(outstandingCents: 800)],
        entries: <JournalEntryModel>[loanA.entry, voidedSettle],
        postings: loanA.postings,
        accounts: accounts,
        existingAllocations: <SettlementAllocationModel>[priorAlloc],
      );
      expect(restoredPlan.allocations.single.allocatedCents, 2000);
      expect(
        restoredPlan.allocations.single.resultingStatus,
        DebtStatus.settled,
      );
    });

    test(
      '13. Rejects non-ETB and historical NULL-currency third-party debts',
      () {
      final usdLoan = makeReceivable(
        entryId: 'e-usd',
        debtId: 'debt-usd',
        partyId: 'party-x',
        amountCents: 2000,
        occurrenceDate: '2026-11-01',
        createdAtUtc: DateTime.utc(2026, 11, 1, 9),
        sourceAccountId: usdAccount.id,
        currencyCode: 'USD',
      );
      final legacyThirdParty = DoubleEntryEngine.buildThirdPartyPaidExpense(
        entryId: 'e-legacy-tp',
        debtId: 'debt-legacy-tp',
        partyId: 'party-x',
        expenseAccountId: SystemControlAccounts.expense,
        payableAccountId: SystemControlAccounts.payable,
        amountCents: 2000,
        occurrenceDate: '2026-11-01',
        description: 'Historical third-party expense',
      );
      final legacyEntry = legacyThirdParty['entry'] as JournalEntryModel;
      final legacyPostings = legacyThirdParty['postings'] as List<PostingModel>;
      final legacyDebt = legacyThirdParty['debt'] as DebtModel;
      expect(legacyDebt.currencyCode, isNull);

      // Automatic excludes USD loan and fails instead of allocating it.
      expect(
        () => DoubleEntryEngine.planDebtSettlementAllocations(
          partyId: 'party-x',
          debtType: DebtType.receivable,
          repaymentPrincipalCents: 1000,
          debts: <DebtModel>[usdLoan.debt],
          entries: <JournalEntryModel>[usdLoan.entry],
          postings: usdLoan.postings,
          accounts: accounts,
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );

      // Manual rejects USD loan explicitly.
      expect(
        () => DoubleEntryEngine.planDebtSettlementAllocations(
          partyId: 'party-x',
          debtType: DebtType.receivable,
          repaymentPrincipalCents: 1000,
          debts: <DebtModel>[usdLoan.debt],
          entries: <JournalEntryModel>[usdLoan.entry],
          postings: usdLoan.postings,
          accounts: accounts,
          strategy: DebtAllocationStrategy.manual,
          manualAllocations: const <ManualDebtAllocationInput>[
            ManualDebtAllocationInput(debtId: 'debt-usd', allocatedCents: 1000),
          ],
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );

      // Historical NULL-currency debt is excluded in auto & rejected in manual.
      expect(
        () => DoubleEntryEngine.planDebtSettlementAllocations(
          partyId: 'party-x',
          debtType: DebtType.payable,
          repaymentPrincipalCents: 1000,
          debts: <DebtModel>[legacyDebt],
          entries: <JournalEntryModel>[legacyEntry],
          postings: legacyPostings,
          accounts: accounts,
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );

      expect(
        () => DoubleEntryEngine.planDebtSettlementAllocations(
          partyId: 'party-x',
          debtType: DebtType.payable,
          repaymentPrincipalCents: 1000,
          debts: <DebtModel>[legacyDebt],
          entries: <JournalEntryModel>[legacyEntry],
          postings: legacyPostings,
          accounts: accounts,
          strategy: DebtAllocationStrategy.manual,
          manualAllocations: const <ManualDebtAllocationInput>[
            ManualDebtAllocationInput(
              debtId: 'debt-legacy-tp',
              allocatedCents: 1000,
            ),
          ],
        ),
        throwsA(isA<DoubleEntryValidationError>()),
      );
    });

    test(
      '14. Generates unique, collision-free allocation IDs for every loan '
      'in one settlement',
      () {
      final loan1 = makePayable(
        entryId: 'e-p1',
        debtId: 'debt-1',
        partyId: 'party-b',
        amountCents: 1000,
        occurrenceDate: '2026-11-01',
        createdAtUtc: DateTime.utc(2026, 11, 1, 9),
      );
      final loan2 = makePayable(
        entryId: 'e-p2',
        debtId: 'debt-2',
        partyId: 'party-b',
        amountCents: 2000,
        occurrenceDate: '2026-11-02',
        createdAtUtc: DateTime.utc(2026, 11, 2, 9),
      );
      final loan3 = makePayable(
        entryId: 'e-p3',
        debtId: 'debt-3',
        partyId: 'party-b',
        amountCents: 3000,
        occurrenceDate: '2026-11-03',
        createdAtUtc: DateTime.utc(2026, 11, 3, 9),
      );

      final result = DoubleEntryEngine.buildMultiDebtSettlement(
        settlementEntryId: 'e-settle-pay',
        partyId: 'party-b',
        debtType: DebtType.payable,
        settlementAssetAccountId: telebirrEtb.id,
        repaymentPrincipalCents: 4500,
        debts: <DebtModel>[loan1.debt, loan2.debt, loan3.debt],
        entries: <JournalEntryModel>[loan1.entry, loan2.entry, loan3.entry],
        postings: <PostingModel>[
          ...loan1.postings,
          ...loan2.postings,
          ...loan3.postings,
        ],
        accounts: accounts,
        feeCents: 200,
        feeAccountId: SystemControlAccounts.expense,
        settlementDate: '2026-11-10',
        description: 'Pay back Person B',
      );

      final ids = result.allocations.map((a) => a.id).toSet();
      expect(ids.length, 3);
      for (final alloc in result.allocations) {
        expect(alloc.settlementEntryId, 'e-settle-pay');
      }

      // Payable accounting direction preserved: Dr Payable, Dr Fee, Cr Asset.
      DoubleEntryEngine.validateBalancedEntry(result.postings);
      final payableDr = result.postings.singleWhere(
        (p) => p.accountId == SystemControlAccounts.payable,
      );
      final assetCr = result.postings.singleWhere(
        (p) => p.accountId == telebirrEtb.id,
      );
      expect(payableDr.direction, PostingDirection.debit);
      expect(payableDr.amountCents, 4500);
      expect(assetCr.direction, PostingDirection.credit);
      expect(assetCr.amountCents, 4700);

      // Delimiter collision check.
      final idA = DoubleEntryEngine.buildMultiDebtAllocationId(
        settlementEntryId: 'e-1',
        debtId: 'a-b',
      );
      final idB = DoubleEntryEngine.buildMultiDebtAllocationId(
        settlementEntryId: 'e-1-a',
        debtId: 'b',
      );
      expect(idA, isNot(equals(idB)));
    });

    test('15. Single-loan buildDebtSettlement remains backward compatible', () {
      final loan = makeReceivable(
        entryId: 'e-single-orig',
        debtId: 'debt-single',
        partyId: 'party-x',
        amountCents: 5000,
        occurrenceDate: '2026-11-01',
        createdAtUtc: DateTime.utc(2026, 11, 1, 9),
      );

      final single = DoubleEntryEngine.buildDebtSettlement(
        settlementEntryId: 'e-single-settle',
        debt: loan.debt,
        settlementAssetAccountId: telebirrEtb.id,
        debtAccountId: SystemControlAccounts.receivable,
        allocatedPrincipalCents: 2000,
        settlementDate: '2026-11-10',
        description: 'Single loan partial repayment',
      );

      final alloc = single['allocation'] as SettlementAllocationModel;
      final updated = single['updatedDebt'] as DebtModel;
      final postings = single['postings'] as List<PostingModel>;

      expect(alloc.id, 'alloc-e-single-settle');
      expect(alloc.debtId, 'debt-single');
      expect(alloc.allocatedCents, 2000);
      expect(updated.outstandingCents, 3000);
      expect(updated.status, DebtStatus.active);
      DoubleEntryEngine.validateBalancedEntry(postings);
    });

    test(
      '16. Reconciles multiple active partial settlements against the same '
      'debt and rejects over-allocation',
      () {
        final loan = makeReceivable(
          entryId: 'e-mp-orig',
          debtId: 'debt-mp',
          partyId: 'party-x',
          amountCents: 3000,
          occurrenceDate: '2026-11-01',
          createdAtUtc: DateTime.utc(2026, 11, 1, 9),
        );
        final settle1 = JournalEntryModel(
          id: 'e-mp-settle-1',
          entryType: EntryType.settlement,
          description: 'First partial repayment',
          occurrenceDate: '2026-11-03',
        );
        final settle2 = JournalEntryModel(
          id: 'e-mp-settle-2',
          entryType: EntryType.settlement,
          description: 'Second partial repayment',
          occurrenceDate: '2026-11-05',
        );
        final alloc1 = SettlementAllocationModel(
          id: 'alloc-mp-1',
          settlementEntryId: settle1.id,
          debtId: 'debt-mp',
          allocatedCents: 800,
          settlementDate: '2026-11-03',
        );
        final alloc2 = SettlementAllocationModel(
          id: 'alloc-mp-2',
          settlementEntryId: settle2.id,
          debtId: 'debt-mp',
          allocatedCents: 1200,
          settlementDate: '2026-11-05',
        );

        // Passing stale high outstandingCents (3000) proves reconciliation sums
        // both active allocations (800 + 1200 = 2000), leaving 1000.
        final plan = DoubleEntryEngine.planDebtSettlementAllocations(
          partyId: 'party-x',
          debtType: DebtType.receivable,
          repaymentPrincipalCents: 600,
          debts: <DebtModel>[loan.debt],
          entries: <JournalEntryModel>[loan.entry, settle1, settle2],
          postings: loan.postings,
          accounts: accounts,
          existingAllocations: <SettlementAllocationModel>[alloc1, alloc2],
        );

        expect(plan.totalEligibleOutstandingCents, 1000);
        expect(plan.allocations.single.reconciledOutstandingBeforeCents, 1000);
        expect(plan.allocations.single.allocatedCents, 600);
        expect(plan.allocations.single.remainingOutstandingAfterCents, 400);
        expect(plan.allocations.single.resultingStatus, DebtStatus.active);
        expect(plan.remainingPersonOutstandingCents, 400);

        // A subsequent allocation of 1001 exceeds reconciled balance (1000).
        expect(
          () => DoubleEntryEngine.planDebtSettlementAllocations(
            partyId: 'party-x',
            debtType: DebtType.receivable,
            repaymentPrincipalCents: 1001,
            debts: <DebtModel>[loan.debt],
            entries: <JournalEntryModel>[loan.entry, settle1, settle2],
            postings: loan.postings,
            accounts: accounts,
            existingAllocations: <SettlementAllocationModel>[alloc1, alloc2],
            strategy: DebtAllocationStrategy.manual,
            manualAllocations: const <ManualDebtAllocationInput>[
              ManualDebtAllocationInput(
                debtId: 'debt-mp',
                allocatedCents: 1001,
              ),
            ],
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );
      },
    );

    test(
      '17. Happy-path payoff of a partially settled debt settles exact '
      'remaining balance',
      () {
        final loan = makeReceivable(
          entryId: 'e-pp-orig',
          debtId: 'debt-pp',
          partyId: 'party-x',
          amountCents: 2500,
          occurrenceDate: '2026-11-01',
          createdAtUtc: DateTime.utc(2026, 11, 1, 9),
        );
        final priorSettle = JournalEntryModel(
          id: 'e-pp-prior',
          entryType: EntryType.settlement,
          description: 'Prior partial',
          occurrenceDate: '2026-11-04',
        );
        final priorAlloc = SettlementAllocationModel(
          id: 'alloc-pp-prior',
          settlementEntryId: priorSettle.id,
          debtId: 'debt-pp',
          allocatedCents: 900,
          settlementDate: '2026-11-04',
        );

        final result = DoubleEntryEngine.buildMultiDebtSettlement(
          settlementEntryId: 'e-pp-final',
          partyId: 'party-x',
          debtType: DebtType.receivable,
          settlementAssetAccountId: telebirrEtb.id,
          repaymentPrincipalCents: 1600,
          debts: <DebtModel>[loan.debt],
          entries: <JournalEntryModel>[loan.entry, priorSettle],
          postings: loan.postings,
          accounts: accounts,
          existingAllocations: <SettlementAllocationModel>[priorAlloc],
          settlementDate: '2026-11-10',
          description: 'Final payoff of partially settled loan',
        );

        expect(result.allocations.length, 1);
        expect(result.allocations.single.debtId, 'debt-pp');
        expect(result.allocations.single.allocatedCents, 1600);
        expect(result.updatedDebts.single.outstandingCents, 0);
        expect(result.updatedDebts.single.status, DebtStatus.settled);
        expect(result.plan.totalEligibleOutstandingCents, 1600);
        expect(result.plan.remainingPersonOutstandingCents, 0);
        DoubleEntryEngine.validateBalancedEntry(result.postings);
      },
    );

    test(
      '18. Multi-loan repayment equal to total eligible outstanding settles '
      'every loan to zero',
      () {
        final loanA = makeReceivable(
          entryId: 'e-full-a',
          debtId: 'debt-full-a',
          partyId: 'party-x',
          amountCents: 2000,
          occurrenceDate: '2026-11-01',
          createdAtUtc: DateTime.utc(2026, 11, 1, 9),
        );
        final loanB = makeReceivable(
          entryId: 'e-full-b',
          debtId: 'debt-full-b',
          partyId: 'party-x',
          amountCents: 3000,
          occurrenceDate: '2026-11-03',
          createdAtUtc: DateTime.utc(2026, 11, 3, 9),
        );

        final result = DoubleEntryEngine.buildMultiDebtSettlement(
          settlementEntryId: 'e-full-settle',
          partyId: 'party-x',
          debtType: DebtType.receivable,
          settlementAssetAccountId: bankEtb.id,
          repaymentPrincipalCents: 5000,
          debts: <DebtModel>[loanB.debt, loanA.debt],
          entries: <JournalEntryModel>[loanB.entry, loanA.entry],
          postings: <PostingModel>[...loanB.postings, ...loanA.postings],
          accounts: accounts,
          settlementDate: '2026-11-10',
          description: 'Full payoff of all loans for Person X',
        );

        expect(result.allocations.length, 2);
        expect(
          result.allocations.map((a) => a.id).toSet().length,
          2,
        );
        expect(result.allocations[0].debtId, 'debt-full-a');
        expect(result.allocations[0].allocatedCents, 2000);
        expect(result.allocations[1].debtId, 'debt-full-b');
        expect(result.allocations[1].allocatedCents, 3000);
        expect(result.updatedDebts[0].outstandingCents, 0);
        expect(result.updatedDebts[0].status, DebtStatus.settled);
        expect(result.updatedDebts[1].outstandingCents, 0);
        expect(result.updatedDebts[1].status, DebtStatus.settled);
        expect(result.plan.totalEligibleOutstandingCents, 5000);
        expect(result.plan.remainingPersonOutstandingCents, 0);
        DoubleEntryEngine.validateBalancedEntry(result.postings);
      },
    );
  });
}
