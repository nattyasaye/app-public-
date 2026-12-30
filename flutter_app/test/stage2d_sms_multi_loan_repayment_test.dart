import 'dart:async' show unawaited;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/application/finance/finance_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/finance_reconciliation.dart';
import 'package:personal_management_app/ui/screens/finance/finance_formatters.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/sms_transaction_review_screen.dart';
import 'package:personal_management_app/ui/widgets/finance/sms_debt_allocation_section.dart';

import 'support/sqlite_test_helper.dart';

class _Stage2dFixture {
  final AppDatabase db;
  final DriftFinanceRepository repo;
  final FinanceController controller;
  final PartyModel abebe;
  final PartyModel sara;
  final PartyModel emptyParty;
  final DebtModel abebeOldReceivable;
  final DebtModel abebeNewReceivable;
  final DebtModel abebeOldPayable;
  final DebtModel abebeNewPayable;
  final DebtModel saraReceivable;

  const _Stage2dFixture({
    required this.db,
    required this.repo,
    required this.controller,
    required this.abebe,
    required this.sara,
    required this.emptyParty,
    required this.abebeOldReceivable,
    required this.abebeNewReceivable,
    required this.abebeOldPayable,
    required this.abebeNewPayable,
    required this.saraReceivable,
  });
}

Future<_Stage2dFixture> _createFixture({WidgetTester? tester}) async {
  Future<_Stage2dFixture> build() async {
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
        openingBalanceCents: 2000000,
        openingBalanceDate: '2026-11-01',
      ),
      AccountModel(
        id: 'acc-telebirr',
        name: 'Telebirr Wallet',
        type: AccountType.asset,
        subType: AccountSubType.mobileMoney,
        currencyCode: 'ETB',
        openingBalanceCents: 1000000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);

    final abebe = await controller.createParty(
      name: 'Abebe Kebede',
      phone: '0911000011',
    );
    final sara = await controller.createParty(
      name: 'Sara Tadesse',
      phone: '0911000022',
    );
    final emptyParty = await controller.createParty(
      name: 'Hanna Bekele',
      phone: '0911000033',
    );

    final abebeOldRec = await controller.lendMoney(
      partyId: abebe!.id,
      sourceAccountId: 'acc-cbe',
      amountCents: 100000,
      date: CalendarDate(year: 2026, month: 11, day: 2),
      description: 'Groceries float',
    );
    final abebeNewRec = await controller.lendMoney(
      partyId: abebe.id,
      sourceAccountId: 'acc-cbe',
      amountCents: 200000,
      date: CalendarDate(year: 2026, month: 11, day: 10),
      description: 'Laptop repair advance',
    );
    final abebeOldPay = await controller.borrowMoney(
      partyId: abebe.id,
      destinationAccountId: 'acc-telebirr',
      amountCents: 80000,
      date: CalendarDate(year: 2026, month: 11, day: 3),
      description: 'Electricity split',
    );
    final abebeNewPay = await controller.borrowMoney(
      partyId: abebe.id,
      destinationAccountId: 'acc-telebirr',
      amountCents: 120000,
      date: CalendarDate(year: 2026, month: 11, day: 12),
      description: 'Internet share',
    );
    final saraRec = await controller.lendMoney(
      partyId: sara!.id,
      sourceAccountId: 'acc-telebirr',
      amountCents: 50000,
      date: CalendarDate(year: 2026, month: 11, day: 4),
      description: 'Coffee tabs',
    );

    return _Stage2dFixture(
      db: db,
      repo: repo,
      controller: controller,
      abebe: abebe,
      sara: sara,
      emptyParty: emptyParty!,
      abebeOldReceivable: abebeOldRec!,
      abebeNewReceivable: abebeNewRec!,
      abebeOldPayable: abebeOldPay!,
      abebeNewPayable: abebeNewPay!,
      saraReceivable: saraRec!,
    );
  }

  if (tester != null) {
    final fixture = (await tester.runAsync(
      () => build().timeout(const Duration(seconds: 15)),
    ))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      fixture.controller.dispose();
      await tester.runAsync(
        () => fixture.db.close().timeout(const Duration(seconds: 10)),
      );
    });
    return fixture;
  }

  final fixture = await build();
  addTearDown(() async {
    fixture.controller.dispose();
    await fixture.db.close();
  });
  return fixture;
}

int _accountBalanceCents(FinanceModuleState state, String accountId) {
  return DoubleEntryEngine.calculateAccountBalance(
    account: state.accounts.firstWhere((a) => a.id == accountId),
    postings: state.postings,
    entries: state.journalEntries,
  );
}

Future<void> _waitForDbAction(
  WidgetTester tester,
  bool Function() predicate, {
  String step = 'async DB action',
}) async {
  final watch = Stopwatch()..start();
  var pumps = 0;
  while (true) {
    await tester.pump(const Duration(milliseconds: 25));
    pumps++;
    if (predicate() &&
        find.byType(CircularProgressIndicator).evaluate().isEmpty) {
      break;
    }
    if (watch.elapsed > const Duration(seconds: 10)) {
      fail('Timed out waiting for $step.');
    }
    if (pumps >= 4) {
      await tester.runAsync(
        () => _withDbTimeout(
          Future<void>.delayed(const Duration(milliseconds: 25)),
        ),
      );
    }
  }
  await tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

Future<T> _withDbTimeout<T>(Future<T> future) {
  return future.timeout(const Duration(seconds: 15));
}

Future<void> _flushPostFrameAsync(WidgetTester tester) async {
  await tester.pumpAndSettle();
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 25));
  }
  await tester.pumpAndSettle();
}

Future<void> _runControllerActionWhileMounted(
  WidgetTester tester,
  Future<void> Function() action, {
  required String step,
}) async {
  var done = false;
  Object? error;
  StackTrace? stackTrace;
  unawaited(
    action().then(
      (_) => done = true,
      onError: (Object e, StackTrace st) {
        error = e;
        stackTrace = st;
        done = true;
      },
    ),
  );
  final watch = Stopwatch()..start();
  var pumps = 0;
  while (!done) {
    if (watch.elapsed > const Duration(seconds: 15)) {
      fail('Timed out waiting for $step.');
    }
    await tester.pump(const Duration(milliseconds: 25));
    pumps++;
    if (!done && pumps >= 4) {
      await tester.runAsync(
        () => _withDbTimeout(
          Future<void>.delayed(const Duration(milliseconds: 5)),
        ),
      );
    }
  }
  if (error != null) {
    Error.throwWithStackTrace(error!, stackTrace ?? StackTrace.current);
  }
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 2D — SMS multi-loan repayment domain & persistence', () {
    test(
        'no balance change before approval and oldest-first splits across '
        'multiple receivables with preserved history & raw SMS', () async {
      final f = await _createFixture();
      expect(f.db.schemaVersion, 18);
      final cbeBefore = _accountBalanceCents(f.controller.state, 'acc-cbe');
      final entriesBefore = f.controller.state.journalEntries.length;
      final allocsBefore = f.controller.state.settlementAllocations.length;

      const rawSms =
          'Dear Customer, your Account 1****4321 has been credited with '
          'ETB 1,500.00 from Abebe Kebede on 20/11/2026 10:00:00 '
          'Ref:FT2DMULTI01.';
      final imported = await f.controller.importSmsMessages(
        rawMessages: const [rawSms],
        providerHint: SmsProvider.cbe,
        receivedAtUtc: DateTime.utc(2026, 11, 20, 10, 0),
      );
      expect(imported!.importedCount, 1);
      final draft = f.controller.state.smsDrafts
          .firstWhere((d) => d.transactionReference == 'FT2DMULTI01');

      // Persisting draft & saving review edits MUST NOT affect balances.
      final saved = await f.controller.updateSmsDraftReview(
        draftId: draft.id,
        reviewedClassification: SmsApprovalClassification.collectRepayment,
        reviewedPartyId: f.abebe.id,
        clearReviewedDebtId: true,
        reviewedDebtAllocationStrategy: 'oldest_first',
      );
      expect(saved, isNotNull);
      expect(saved!.reviewedPartyId, f.abebe.id);
      expect(saved.reviewedDebtAllocationStrategy, 'oldest_first');
      expect(_accountBalanceCents(f.controller.state, 'acc-cbe'), cbeBefore);
      expect(f.controller.state.journalEntries.length, entriesBefore);
      expect(f.controller.state.settlementAllocations.length, allocsBefore);

      // Approve multi-loan oldest-first: 1000 -> old, 500 -> new.
      final entry = await f.controller.approveSmsDraft(
        draftId: draft.id,
        finalType: SmsSuggestedTransactionType.income,
        finalClassification: SmsApprovalClassification.collectRepayment,
        accountId: 'acc-cbe',
        partyId: f.abebe.id,
        debtAllocationStrategy: DebtAllocationStrategy.oldestFirst,
        occurrenceDate: CalendarDate(year: 2026, month: 11, day: 20),
        description: 'Abebe repaid via CBE',
        feeCentsOverride: 500,
        feeCategoryId: SystemControlAccounts.feeCategoryId,
      );
      expect(entry, isNotNull);

      final afterState = f.controller.state;
      expect(afterState.journalEntries.length, entriesBefore + 1);
      final newAllocs = afterState.settlementAllocations
          .where((a) => a.settlementEntryId == entry!.id)
          .toList();
      expect(newAllocs.length, 2);

      final oldAlloc =
          newAllocs.firstWhere((a) => a.debtId == f.abebeOldReceivable.id);
      final newAlloc =
          newAllocs.firstWhere((a) => a.debtId == f.abebeNewReceivable.id);
      expect(oldAlloc.allocatedCents, 100000);
      expect(newAlloc.allocatedCents, 50000);

      // Original loan reasons & balances updated accurately.
      final oldDebt =
          afterState.debts.firstWhere((d) => d.id == f.abebeOldReceivable.id);
      final newDebt =
          afterState.debts.firstWhere((d) => d.id == f.abebeNewReceivable.id);
      expect(oldDebt.description, 'Groceries float');
      expect(oldDebt.outstandingCents, 0);
      expect(oldDebt.status, DebtStatus.settled);
      expect(newDebt.description, 'Laptop repair advance');
      expect(newDebt.outstandingCents, 150000);
      expect(newDebt.status, DebtStatus.active);

      // Net cash increased by 1500.00 - 5.00 bank fee = 1495.00 ETB.
      expect(
        _accountBalanceCents(afterState, 'acc-cbe'),
        cbeBefore + 149500,
      );

      // Draft preserves raw SMS text and links to approved settlement entry.
      final updatedDraft =
          afterState.smsDrafts.firstWhere((d) => d.id == draft.id);
      expect(updatedDraft.status, SmsDraftStatus.approved);
      expect(updatedDraft.approvedEntryId, entry!.id);
      expect(updatedDraft.rawSmsText, rawSms);
      expect(updatedDraft.reviewedPartyId, f.abebe.id);
      expect(updatedDraft.reviewedDebtId, isNull);

      // Duplicate approval attempt is rejected cleanly.
      final dup = await f.controller.approveSmsDraft(
        draftId: draft.id,
        finalType: SmsSuggestedTransactionType.income,
        finalClassification: SmsApprovalClassification.collectRepayment,
        accountId: 'acc-cbe',
        partyId: f.abebe.id,
        debtAllocationStrategy: DebtAllocationStrategy.oldestFirst,
        occurrenceDate: CalendarDate(year: 2026, month: 11, day: 20),
        description: 'Duplicate try',
      );
      expect(dup, isNull);
      expect(f.controller.state.journalEntries.length, entriesBefore + 1);
    });

    test(
        'manual override allocation splits payables with exact match and '
        'rejects mismatch, over-allocation, cross-person, empty & unresolved',
        () async {
      final f = await _createFixture();
      final teleBefore = _accountBalanceCents(
        f.controller.state,
        'acc-telebirr',
      );
      const rawSms =
          'You have transferred ETB 1,500.00 to Abebe Kebede (0911000011) '
          'on 20/11/2026 11:00:00. Service fee ETB 0.00. '
          'Your transaction number is TB2DMANUAL01.';
      await f.controller.importSmsMessages(
        rawMessages: const [rawSms],
        providerHint: SmsProvider.telebirr,
        receivedAtUtc: DateTime.utc(2026, 11, 20, 11, 0),
      );
      final draft = f.controller.state.smsDrafts
          .firstWhere((d) => d.transactionReference == 'TB2DMANUAL01');

      // Unresolved person (no partyId, no debtId) rejected.
      final unresolved = await f.controller.approveSmsDraft(
        draftId: draft.id,
        finalType: SmsSuggestedTransactionType.expense,
        finalClassification: SmsApprovalClassification.repayDebt,
        accountId: 'acc-telebirr',
        occurrenceDate: CalendarDate(year: 2026, month: 11, day: 20),
        description: 'Missing person',
      );
      expect(unresolved, isNull);

      // Person with no eligible payables rejected.
      final noLoans = await f.controller.approveSmsDraft(
        draftId: draft.id,
        finalType: SmsSuggestedTransactionType.expense,
        finalClassification: SmsApprovalClassification.repayDebt,
        accountId: 'acc-telebirr',
        partyId: f.emptyParty.id,
        debtAllocationStrategy: DebtAllocationStrategy.oldestFirst,
        occurrenceDate: CalendarDate(year: 2026, month: 11, day: 20),
        description: 'No loans',
      );
      expect(noLoans, isNull);

      // Manual sum mismatch rejected (rolls back leaving draft needsReview).
      final mismatch = await f.controller.approveSmsDraft(
        draftId: draft.id,
        finalType: SmsSuggestedTransactionType.expense,
        finalClassification: SmsApprovalClassification.repayDebt,
        accountId: 'acc-telebirr',
        partyId: f.abebe.id,
        debtAllocationStrategy: DebtAllocationStrategy.manual,
        manualDebtAllocations: [
          ManualDebtAllocationInput(
            debtId: f.abebeOldPayable.id,
            allocatedCents: 40000,
          ),
          ManualDebtAllocationInput(
            debtId: f.abebeNewPayable.id,
            allocatedCents: 50000,
          ),
        ],
        occurrenceDate: CalendarDate(year: 2026, month: 11, day: 20),
        description: 'Mismatch manual',
      );
      expect(mismatch, isNull);

      // Cross-person loan in manual allocations rejected.
      final crossPerson = await f.controller.approveSmsDraft(
        draftId: draft.id,
        finalType: SmsSuggestedTransactionType.expense,
        finalClassification: SmsApprovalClassification.repayDebt,
        accountId: 'acc-telebirr',
        partyId: f.abebe.id,
        debtAllocationStrategy: DebtAllocationStrategy.manual,
        manualDebtAllocations: [
          ManualDebtAllocationInput(
            debtId: f.abebeOldPayable.id,
            allocatedCents: 50000,
          ),
          ManualDebtAllocationInput(
            debtId: f.saraReceivable.id,
            allocatedCents: 100000,
          ),
        ],
        occurrenceDate: CalendarDate(year: 2026, month: 11, day: 20),
        description: 'Cross person',
      );
      expect(crossPerson, isNull);

      // Over-allocation on a single loan rejected.
      final overLoan = await f.controller.approveSmsDraft(
        draftId: draft.id,
        finalType: SmsSuggestedTransactionType.expense,
        finalClassification: SmsApprovalClassification.repayDebt,
        accountId: 'acc-telebirr',
        partyId: f.abebe.id,
        debtAllocationStrategy: DebtAllocationStrategy.manual,
        manualDebtAllocations: [
          ManualDebtAllocationInput(
            debtId: f.abebeOldPayable.id,
            allocatedCents: 90000,
          ),
          ManualDebtAllocationInput(
            debtId: f.abebeNewPayable.id,
            allocatedCents: 60000,
          ),
        ],
        occurrenceDate: CalendarDate(year: 2026, month: 11, day: 20),
        description: 'Over loan balance',
      );
      expect(overLoan, isNull);

      // Draft remains reviewable and balance untouched after failures.
      await f.controller.refreshSmsInboxStatus();
      final stillPending =
          f.controller.state.smsDrafts.firstWhere((d) => d.id == draft.id);
      expect(stillPending.status, SmsDraftStatus.needsReview);
      expect(
        _accountBalanceCents(f.controller.state, 'acc-telebirr'),
        teleBefore,
      );

      // Exact valid manual override succeeds: 300 -> old, 1200 -> new.
      final ok = await f.controller.approveSmsDraft(
        draftId: draft.id,
        finalType: SmsSuggestedTransactionType.expense,
        finalClassification: SmsApprovalClassification.repayDebt,
        accountId: 'acc-telebirr',
        partyId: f.abebe.id,
        debtAllocationStrategy: DebtAllocationStrategy.manual,
        manualDebtAllocations: [
          ManualDebtAllocationInput(
            debtId: f.abebeOldPayable.id,
            allocatedCents: 30000,
          ),
          ManualDebtAllocationInput(
            debtId: f.abebeNewPayable.id,
            allocatedCents: 120000,
          ),
        ],
        occurrenceDate: CalendarDate(year: 2026, month: 11, day: 20),
        description: 'Manual payable split',
      );
      expect(ok, isNotNull);
      final after = f.controller.state;
      final oldPay =
          after.debts.firstWhere((d) => d.id == f.abebeOldPayable.id);
      final newPay =
          after.debts.firstWhere((d) => d.id == f.abebeNewPayable.id);
      expect(oldPay.outstandingCents, 50000);
      expect(newPay.outstandingCents, 0);
      expect(newPay.status, DebtStatus.settled);
      expect(_accountBalanceCents(after, 'acc-telebirr'), teleBefore - 150000);
    });

    test(
        'mid-review debt changes detected, manual preserved, and approval '
        'revalidated live', () async {
      final f = await _createFixture();
      final baselineRows = resolveSmsEligibleDebtsForParty(
        f.controller.state,
        partyId: f.abebe.id,
        debtType: DebtType.receivable,
      );
      final baseline = smsEligibleDebtSnapshot(baselineRows);
      expect(baselineRows.length, 2);

      // Settle old receivable mid-review.
      await f.controller.recordDoubleEntrySettlement(
        debt: f.abebeOldReceivable,
        settlementAssetAccountId: 'acc-cbe',
        allocatedCents: 100000,
        settlementDate: '2026-11-18',
        description: 'Paid in cash',
      );

      final manualInputs = <String, String>{
        f.abebeOldReceivable.id: '500',
        f.abebeNewReceivable.id: '1000',
      };
      final evalAfterSettle = evaluateSmsMultiLoanSelection(
        state: f.controller.state,
        partyId: f.abebe.id,
        debtType: DebtType.receivable,
        principalCents: 150000,
        strategy: DebtAllocationStrategy.manual,
        manualInputsByDebtId: manualInputs,
        baselineSnapshot: baseline,
      );
      expect(evalAfterSettle.hasLoansChanged, isTrue);
      // Never silently switches manual to oldest-first.
      expect(evalAfterSettle.strategy, DebtAllocationStrategy.manual);
      expect(evalAfterSettle.canApprove, isFalse);

      // Add a newly eligible loan mid-review.
      await f.controller.lendMoney(
        partyId: f.abebe.id,
        sourceAccountId: 'acc-cbe',
        amountCents: 70000,
        date: CalendarDate(year: 2026, month: 11, day: 19),
        description: 'Extra taxi float',
      );
      final evalAfterNewLoan = evaluateSmsMultiLoanSelection(
        state: f.controller.state,
        partyId: f.abebe.id,
        debtType: DebtType.receivable,
        principalCents: 150000,
        strategy: DebtAllocationStrategy.oldestFirst,
        manualInputsByDebtId: const {},
        baselineSnapshot: baseline,
      );
      expect(evalAfterNewLoan.hasLoansChanged, isTrue);
      expect(evalAfterNewLoan.eligibleRows.length, 2);
      expect(evalAfterNewLoan.canApprove, isTrue);
    });

    test(
        'single-loan SMS, unrelated expense SMS, and transfer counterpart '
        'detection regressions remain green', () async {
      final f = await _createFixture();

      await f.controller.importSmsMessages(
        rawMessages: const [
          'Dear Customer, your Account 1****4321 has been credited with '
              'ETB 500.00 from Sara Tadesse on 20/11/2026 10:00:00 '
              'Ref:FT2DSINGLE01.',
          'You have transferred ETB 250.00 to Tomoca Coffee (0911000055) '
              'on 20/11/2026 12:00:00. Service fee ETB 0.00. '
              'Your transaction number is TB2DEXP01.',
          'Dear Customer, your Account 1****4321 has been debited with '
              'ETB 400.00 on 20/11/2026 13:00:00 Ref:FT2DTR01.',
          'You have received ETB 400.00 from CBE on 20/11/2026 13:01:00. '
              'Your transaction number is TB2DTR02.',
        ],
        receivedAtUtc: DateTime.utc(2026, 11, 20, 13, 5),
      );
      final drafts = f.controller.state.smsDrafts;
      final singleDraft =
          drafts.firstWhere((d) => d.transactionReference == 'FT2DSINGLE01');
      final expenseDraft =
          drafts.firstWhere((d) => d.transactionReference == 'TB2DEXP01');
      final cbeTransfer =
          drafts.firstWhere((d) => d.transactionReference == 'FT2DTR01');
      final tbTransfer =
          drafts.firstWhere((d) => d.transactionReference == 'TB2DTR02');

      final singleEntry = await f.controller.approveSmsDraft(
        draftId: singleDraft.id,
        finalType: SmsSuggestedTransactionType.income,
        finalClassification: SmsApprovalClassification.collectRepayment,
        accountId: 'acc-telebirr',
        debtId: f.saraReceivable.id,
        occurrenceDate: CalendarDate(year: 2026, month: 11, day: 20),
        description: 'Sara repaid',
      );
      expect(singleEntry, isNotNull);
      final saraAfter = f.controller.state.debts
          .firstWhere((d) => d.id == f.saraReceivable.id);
      expect(saraAfter.outstandingCents, 0);

      final expEntry = await f.controller.approveSmsDraft(
        draftId: expenseDraft.id,
        finalType: SmsSuggestedTransactionType.expense,
        finalClassification: SmsApprovalClassification.expense,
        accountId: 'acc-cbe',
        categoryId: 'cat-food',
        occurrenceDate: CalendarDate(year: 2026, month: 11, day: 20),
        description: 'Lunch',
      );
      expect(expEntry, isNotNull);

      final trEntry = await f.controller.approveSmsDraft(
        draftId: cbeTransfer.id,
        finalType: SmsSuggestedTransactionType.transfer,
        finalClassification: SmsApprovalClassification.transfer,
        accountId: 'acc-cbe',
        destinationAccountId: 'acc-telebirr',
        occurrenceDate: CalendarDate(year: 2026, month: 11, day: 20),
        description: 'Top up Telebirr',
      );
      expect(trEntry, isNotNull);

      final matched =
          FinanceReconciliationHelper.findMatchedApprovedTransferCounterpart(
        draft: tbTransfer,
        allDrafts: f.controller.state.smsDrafts,
        accounts: f.controller.state.accounts,
        entries: f.controller.state.journalEntries,
        postings: f.controller.state.postings,
        selectedAccountId: 'acc-telebirr',
      );
      expect(matched, isNotNull);
      expect(matched!.approvedEntryId, trEntry!.id);
    });
  });

  group('Stage 2D — SMS multi-loan UI widgets', () {
    testWidgets(
        'SmsTransactionReviewScreen supports person selection, '
        'oldest-first/manual toggle, and approved allocations card',
        (tester) async {
      final f = await _createFixture(tester: tester);
      const rawSms =
          'Dear Customer, your Account 1****4321 has been credited with '
          'ETB 1,500.00 from Abebe Kebede on 20/11/2026 10:00:00 '
          'Ref:FT2DUIMULTI01.';
      final draft = (await tester.runAsync(() async {
        await f.controller.importSmsMessages(
          rawMessages: const [rawSms],
          providerHint: SmsProvider.cbe,
          receivedAtUtc: DateTime.utc(2026, 11, 20, 10, 0),
        );
        return f.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'FT2DUIMULTI01');
      }))!;

      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.light,
          home: Scaffold(
            body: SmsTransactionReviewScreen(
              controller: f.controller,
              draftId: draft.id,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('sms_review_type_trigger')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Collect repayment'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('sms_review_debt_row')),
      );
      await tester.pumpAndSettle();

      final abebePersonRow = find.byKey(
        ValueKey<String>('sms_settlement_party_option_${f.abebe.id}'),
      );
      expect(abebePersonRow, findsOneWidget);
      await tester.tap(abebePersonRow);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('sms_multi_loan_allocation_card')),
        findsOneWidget,
      );
      expect(find.text('Groceries float'), findsOneWidget);
      expect(find.text('Laptop repair advance'), findsOneWidget);

      await tester.tap(find.text('Manual'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(
          ValueKey<String>('sms_manual_alloc_${f.abebeOldReceivable.id}'),
        ),
        findsOneWidget,
      );

      // Verify approved allocations card displays loan reasons & amounts.
      final entry = await tester.runAsync(
        () => f.controller.approveSmsDraft(
          draftId: draft.id,
          finalType: SmsSuggestedTransactionType.income,
          finalClassification: SmsApprovalClassification.collectRepayment,
          accountId: 'acc-cbe',
          partyId: f.abebe.id,
          debtAllocationStrategy: DebtAllocationStrategy.oldestFirst,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 20),
          description: 'Abebe UI repayment',
        ),
      );
      expect(entry, isNotNull);
      final savedAllocs = f.controller.state.settlementAllocations
          .where((a) => a.settlementEntryId == entry!.id)
          .toList();

      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.light,
          home: Scaffold(
            body: SmsApprovedLoanAllocationsCard(
              allocations: savedAllocs,
              debts: f.controller.state.debts,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(
          const ValueKey<String>('sms_approved_loan_allocations_card'),
        ),
        findsOneWidget,
      );
      expect(find.text('Allocated across 2 loans'), findsOneWidget);
      expect(find.text('Groceries float'), findsOneWidget);
      expect(find.text('Laptop repair advance'), findsOneWidget);
    });

    testWidgets(
        'Fill oldest-first immediately syncs mounted fields and preserves '
        'manual editing before approval', (tester) async {
      final f = await _createFixture(tester: tester);
      const rawSms =
          'Dear Customer, your Account 1****4321 has been credited with '
          'ETB 1,500.00 from Abebe Kebede on 20/11/2026 10:00:00 '
          'Ref:FT2DFILL01.';
      final draft = (await tester.runAsync(() async {
        await f.controller.importSmsMessages(
          rawMessages: const [rawSms],
          providerHint: SmsProvider.cbe,
          receivedAtUtc: DateTime.utc(2026, 11, 20, 10, 0),
        );
        return f.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'FT2DFILL01');
      }))!;

      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.light,
          home: Scaffold(
            body: SmsTransactionReviewScreen(
              controller: f.controller,
              draftId: draft.id,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('sms_review_type_trigger')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Collect repayment'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('sms_review_account_row')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('sms_account_option_acc-cbe')),
      );
      await tester.pumpAndSettle();

      final debtRow = find.byKey(const ValueKey<String>('sms_review_debt_row'));
      await tester.ensureVisible(debtRow);
      await tester.pumpAndSettle();
      await tester.tap(debtRow);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          ValueKey<String>('sms_settlement_party_option_${f.abebe.id}'),
        ),
      );
      await tester.pumpAndSettle();

      final manualSegment = find.text('Manual');
      await tester.ensureVisible(manualSegment);
      await tester.pumpAndSettle();
      await tester.tap(manualSegment);
      await tester.pumpAndSettle();

      final oldField = find.byKey(
        ValueKey<String>('sms_manual_alloc_${f.abebeOldReceivable.id}'),
      );
      final newField = find.byKey(
        ValueKey<String>('sms_manual_alloc_${f.abebeNewReceivable.id}'),
      );
      EditableText editableFor(Finder parent) => tester.widget<EditableText>(
            find.descendant(of: parent, matching: find.byType(EditableText)),
          );

      // Type a stale manual value first so fields are already mounted.
      await tester.ensureVisible(oldField);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: oldField, matching: find.byType(EditableText)),
        '200',
      );
      await tester.pumpAndSettle();
      expect(editableFor(oldField).controller.text, '200');
      expect(editableFor(newField).controller.text, '');

      // Tapping Fill oldest-first must immediately update both mounted fields.
      final fillBtn = find.text('Fill oldest-first');
      await tester.ensureVisible(fillBtn);
      await tester.pumpAndSettle();
      await tester.tap(fillBtn);
      await tester.pumpAndSettle();

      expect(editableFor(oldField).controller.text, '1000.00');
      expect(editableFor(newField).controller.text, '500.00');
      expect(
        find.byKey(const ValueKey<String>('sms_multi_loan_error_banner')),
        findsNothing,
      );

      // Ordinary manual editing still works after filling.
      await tester.ensureVisible(oldField);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: oldField, matching: find.byType(EditableText)),
        '800.00',
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(newField);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: newField, matching: find.byType(EditableText)),
        '700.00',
      );
      await tester.pumpAndSettle();

      expect(editableFor(oldField).controller.text, '800.00');
      expect(editableFor(newField).controller.text, '700.00');
      expect(
        find.byKey(const ValueKey<String>('sms_multi_loan_error_banner')),
        findsNothing,
      );

      final allocsBefore = f.controller.state.settlementAllocations.length;
      final approveBtn = find.byKey(
        const ValueKey<String>('sms_review_approve_btn'),
      );
      await tester.ensureVisible(approveBtn);
      await tester.pumpAndSettle();
      await tester.tap(approveBtn);
      await _waitForDbAction(
        tester,
        () =>
            f.controller.state.settlementAllocations.length >=
                allocsBefore + 2 &&
            f.controller.state.smsDrafts
                    .firstWhere((d) => d.id == draft.id)
                    .status ==
                SmsDraftStatus.approved,
        step: 'manual multi-loan SMS approval',
      );

      final savedAllocs = f.controller.state.settlementAllocations;
      final oldAlloc = savedAllocs.firstWhere(
        (a) => a.debtId == f.abebeOldReceivable.id,
      );
      final newAlloc = savedAllocs.firstWhere(
        (a) => a.debtId == f.abebeNewReceivable.id,
      );
      expect(oldAlloc.allocatedCents, 80000);
      expect(newAlloc.allocatedCents, 70000);
    });

    testWidgets(
        'inline drafts editor keeps person selector accessible when eligible '
        'loans drop from two to one or zero and allows clearing or changing',
        (tester) async {
      final f = await _createFixture(tester: tester);
      const rawSms =
          'Dear Customer, your Account 1****4321 has been credited with '
          'ETB 1,500.00 from Abebe Kebede on 20/11/2026 10:00:00 '
          'Ref:FT2DINLINE01.';
      final draft = (await tester.runAsync(() async {
        await f.controller.importSmsMessages(
          rawMessages: const [rawSms],
          providerHint: SmsProvider.cbe,
          receivedAtUtc: DateTime.utc(2026, 11, 20, 10, 0),
        ).timeout(const Duration(seconds: 15));
        final imported = f.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'FT2DINLINE01');
        await f.controller
            .updateSmsDraftReview(
              draftId: imported.id,
              reviewedClassification:
                  SmsApprovalClassification.collectRepayment,
              reviewedPartyId: f.abebe.id,
              clearReviewedDebtId: true,
              reviewedDebtAllocationStrategy: 'oldest_first',
              suggestedAccountId: 'acc-cbe',
            )
            .timeout(const Duration(seconds: 15));
        // Drop Abebe from 2 eligible receivables to 1 (no multi-loan parties).
        await f.controller
            .recordDoubleEntrySettlement(
              debt: f.abebeOldReceivable,
              settlementAssetAccountId: 'acc-cbe',
              allocatedCents: 100000,
              settlementDate: '2026-11-18',
              description: 'Settled earlier',
            )
            .timeout(const Duration(seconds: 15));
        return imported;
      }))!;

      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.light,
          home: Scaffold(
            body: FinanceSmsDraftsSheet(
              controller: f.controller,
              initialInspectDraftId: draft.id,
            ),
          ),
        ),
      );
      await _flushPostFrameAsync(tester);

      final editBtn = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Edit'),
      );
      expect(editBtn, findsOneWidget);
      await tester.ensureVisible(editBtn);
      await tester.pumpAndSettle();
      await tester.tap(editBtn);
      await tester.pumpAndSettle();

      final partyDropdown = find.byKey(
        const ValueKey<String>('sms_inline_settlement_party_dropdown'),
      );
      final clearBtn = find.byKey(
        const ValueKey<String>('sms_inline_settlement_party_clear'),
      );
      expect(partyDropdown, findsOneWidget);
      expect(clearBtn, findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('sms_single_loan_summary_card')),
        findsOneWidget,
      );

      // Drop Abebe from 1 eligible receivable to 0.
      await _runControllerActionWhileMounted(
        tester,
        () => f.controller.recordDoubleEntrySettlement(
          debt: f.abebeNewReceivable,
          settlementAssetAccountId: 'acc-cbe',
          allocatedCents: 200000,
          settlementDate: '2026-11-19',
          description: 'Settled second loan',
        ),
        step: 'settling second loan mid-review',
      );

      expect(partyDropdown, findsOneWidget);
      expect(clearBtn, findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('sms_multi_loan_empty_banner')),
        findsOneWidget,
      );

      // User can change to another eligible person (Sara).
      await tester.ensureVisible(partyDropdown);
      await tester.pumpAndSettle();
      await tester.tap(partyDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Sara Tadesse').last);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('sms_single_loan_summary_card')),
        findsOneWidget,
      );
      expect(find.text('Coffee tabs'), findsOneWidget);

      // User can clear the selected person and fall back to single-loan mode.
      await tester.ensureVisible(clearBtn);
      await tester.pumpAndSettle();
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();

      expect(clearBtn, findsNothing);
      expect(find.text('Receivable debt to collect'), findsOneWidget);
    }, timeout: const Timeout(Duration(seconds: 60)));

    testWidgets(
        'full-screen approved SMS review shows multi-loan allocations and '
        'keeps single-loan approved review unchanged', (tester) async {
      final f = await _createFixture(tester: tester);
      const multiSms =
          'Dear Customer, your Account 1****4321 has been credited with '
          'ETB 1,500.00 from Abebe Kebede on 20/11/2026 10:00:00 '
          'Ref:FT2DREVHIST01.';
      const singleSms =
          'Dear Customer, your Account 1****4321 has been credited with '
          'ETB 500.00 from Sara Tadesse on 20/11/2026 10:05:00 '
          'Ref:FT2DREVHIST02.';

      final drafts = (await tester.runAsync(() async {
        await f.controller.importSmsMessages(
          rawMessages: const [multiSms, singleSms],
          providerHint: SmsProvider.cbe,
          receivedAtUtc: DateTime.utc(2026, 11, 20, 10, 10),
        );
        final multiDraft = f.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'FT2DREVHIST01');
        final singleDraft = f.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'FT2DREVHIST02');

        await f.controller.approveSmsDraft(
          draftId: multiDraft.id,
          finalType: SmsSuggestedTransactionType.income,
          finalClassification: SmsApprovalClassification.collectRepayment,
          accountId: 'acc-cbe',
          partyId: f.abebe.id,
          debtAllocationStrategy: DebtAllocationStrategy.oldestFirst,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 20),
          description: 'Abebe multi-loan approved',
        );
        await f.controller.approveSmsDraft(
          draftId: singleDraft.id,
          finalType: SmsSuggestedTransactionType.income,
          finalClassification: SmsApprovalClassification.collectRepayment,
          accountId: 'acc-telebirr',
          debtId: f.saraReceivable.id,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 20),
          description: 'Sara single-loan approved',
        );
        return (multiId: multiDraft.id, singleId: singleDraft.id);
      }))!;

      // Multi-loan approved draft shows SmsApprovedLoanAllocationsCard.
      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.light,
          home: Scaffold(
            body: SmsTransactionReviewScreen(
              key: const ValueKey<String>('review_approved_multi'),
              controller: f.controller,
              draftId: drafts.multiId,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(
          const ValueKey<String>('sms_approved_loan_allocations_card'),
        ),
        findsOneWidget,
      );
      expect(find.text('Allocated across 2 loans'), findsOneWidget);
      expect(find.text('Groceries float'), findsOneWidget);
      expect(find.text('Laptop repair advance'), findsOneWidget);
      expect(
        find.text(FinanceUiFormatters.formatEtbCents(100000)),
        findsOneWidget,
      );
      expect(
        find.text(FinanceUiFormatters.formatEtbCents(50000)),
        findsOneWidget,
      );

      // Single-loan approved draft does NOT render SmsApprovedLoanAllocationsCard.
      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.light,
          home: Scaffold(
            body: SmsTransactionReviewScreen(
              key: const ValueKey<String>('review_approved_single'),
              controller: f.controller,
              draftId: drafts.singleId,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(
          const ValueKey<String>('sms_approved_loan_allocations_card'),
        ),
        findsNothing,
      );
      expect(find.text('Ledger transaction'), findsOneWidget);
    });

    testWidgets(
        'inline Save & Approve supports valid multi-loan settlement and blocks '
        'invalid or stale manual allocations', (tester) async {
      final f = await _createFixture(tester: tester);
      const rawSms =
          'Dear Customer, your Account 1****4321 has been credited with '
          'ETB 1,500.00 from Abebe Kebede on 20/11/2026 10:00:00 '
          'Ref:FT2DINLINESAVE01.';
      final draft = (await tester.runAsync(() async {
        await _withDbTimeout(
          f.controller.importSmsMessages(
            rawMessages: const [rawSms],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: DateTime.utc(2026, 11, 20, 10, 0),
          ),
        );
        final imported = f.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'FT2DINLINESAVE01');
        await _withDbTimeout(
          f.controller.updateSmsDraftReview(
            draftId: imported.id,
            reviewedClassification: SmsApprovalClassification.collectRepayment,
            reviewedPartyId: f.abebe.id,
            clearReviewedDebtId: true,
            reviewedDebtAllocationStrategy: 'oldest_first',
            suggestedAccountId: 'acc-cbe',
          ),
        );
        return imported;
      }))!;

      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.light,
          home: Scaffold(
            body: FinanceSmsDraftsSheet(
              controller: f.controller,
              initialInspectDraftId: draft.id,
            ),
          ),
        ),
      );
      await _flushPostFrameAsync(tester);

      final editBtn = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Edit'),
      );
      expect(editBtn, findsOneWidget);
      await tester.ensureVisible(editBtn);
      await tester.pumpAndSettle();
      await tester.tap(editBtn);
      await tester.pumpAndSettle();

      FilledButton saveAndApproveButton() => tester.widget<FilledButton>(
            find.ancestor(
              of: find.text('Save & Approve'),
              matching: find.byType(FilledButton),
            ),
          );

      // Valid oldest-first multi-loan selection enables Save & Approve.
      expect(saveAndApproveButton().onPressed, isNotNull);

      // Switching to manual without valid amounts disables Save & Approve.
      final manualSegment = find.text('Manual');
      await tester.ensureVisible(manualSegment);
      await tester.pumpAndSettle();
      await tester.tap(manualSegment);
      await tester.pumpAndSettle();
      expect(saveAndApproveButton().onPressed, isNull);

      // Invalid partial manual amount keeps Save & Approve disabled.
      final oldField = find.byKey(
        ValueKey<String>('sms_manual_alloc_${f.abebeOldReceivable.id}'),
      );
      await tester.ensureVisible(oldField);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: oldField, matching: find.byType(EditableText)),
        '400.00',
      );
      await tester.pumpAndSettle();
      expect(saveAndApproveButton().onPressed, isNull);

      // Matching manual allocation enables Save & Approve.
      final newField = find.byKey(
        ValueKey<String>('sms_manual_alloc_${f.abebeNewReceivable.id}'),
      );
      await tester.ensureVisible(newField);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: newField, matching: find.byType(EditableText)),
        '1100.00',
      );
      await tester.pumpAndSettle();
      expect(saveAndApproveButton().onPressed, isNotNull);

      // Settling a targeted loan mid-review makes the manual entry stale and
      // disables Save & Approve immediately.
      await _runControllerActionWhileMounted(
        tester,
        () => f.controller.recordDoubleEntrySettlement(
          debt: f.abebeOldReceivable,
          settlementAssetAccountId: 'acc-cbe',
          allocatedCents: 100000,
          settlementDate: '2026-11-18',
          description: 'Settled mid-review',
        ),
        step: 'settling old receivable mid-review',
      );
      expect(saveAndApproveButton().onPressed, isNull);
      expect(
        find.byKey(const ValueKey<String>('sms_multi_loan_error_banner')),
        findsOneWidget,
      );

      // Verify fresh valid multi-loan oldest-first Save & Approve persists.
      await _runControllerActionWhileMounted(
        tester,
        () => f.controller.lendMoney(
          partyId: f.abebe.id,
          sourceAccountId: 'acc-cbe',
          amountCents: 100000,
          date: CalendarDate(year: 2026, month: 11, day: 19),
          description: 'Follow-up float',
        ),
        step: 'recording follow-up loan mid-review',
      );
      final oldestSegment = find.text('Oldest First');
      await tester.ensureVisible(oldestSegment);
      await tester.pumpAndSettle();
      await tester.tap(oldestSegment);
      await tester.pumpAndSettle();
      expect(saveAndApproveButton().onPressed, isNotNull);

      final allocsBefore = f.controller.state.settlementAllocations.length;
      final approveFinder = find.text('Save & Approve');
      await tester.ensureVisible(approveFinder);
      await tester.pumpAndSettle();
      await tester.tap(approveFinder);
      await _waitForDbAction(
        tester,
        () =>
            f.controller.state.settlementAllocations.length >=
                allocsBefore + 1 &&
            f.controller.state.smsDrafts
                    .firstWhere((d) => d.id == draft.id)
                    .status ==
                SmsDraftStatus.approved,
        step: 'inline multi-loan Save & Approve',
      );

      final approvedDraft =
          f.controller.state.smsDrafts.firstWhere((d) => d.id == draft.id);
      expect(approvedDraft.status, SmsDraftStatus.approved);
      expect(approvedDraft.approvedEntryId, isNotNull);
      final entryAllocs = f.controller.state.settlementAllocations
          .where((a) => a.settlementEntryId == approvedDraft.approvedEntryId)
          .toList();
      expect(entryAllocs.single.debtId, f.abebeNewReceivable.id);
      expect(entryAllocs.single.allocatedCents, 150000);
    }, timeout: const Timeout(Duration(seconds: 60)));

    testWidgets(
        'inline Save & Approve approves a valid two-loan oldest-first '
        'settlement and preserves single-loan Save & Approve', (tester) async {
      final f = await _createFixture(tester: tester);
      const multiSms =
          'Dear Customer, your Account 1****4321 has been credited with '
          'ETB 1,500.00 from Abebe Kebede on 20/11/2026 10:00:00 '
          'Ref:FT2DINLINEMULTI02.';
      const singleSms =
          'Dear Customer, your Account 1****4321 has been credited with '
          'ETB 500.00 from Sara Tadesse on 20/11/2026 10:05:00 '
          'Ref:FT2DINLINESINGLE02.';
      final drafts = (await tester.runAsync(() async {
        await _withDbTimeout(
          f.controller.importSmsMessages(
            rawMessages: const [multiSms, singleSms],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: DateTime.utc(2026, 11, 20, 10, 10),
          ),
        );
        final multiDraft = f.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'FT2DINLINEMULTI02');
        final singleDraft = f.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'FT2DINLINESINGLE02');
        await _withDbTimeout(
          f.controller.updateSmsDraftReview(
            draftId: multiDraft.id,
            reviewedClassification: SmsApprovalClassification.collectRepayment,
            reviewedPartyId: f.abebe.id,
            clearReviewedDebtId: true,
            reviewedDebtAllocationStrategy: 'oldest_first',
            suggestedAccountId: 'acc-cbe',
          ),
        );
        await _withDbTimeout(
          f.controller.updateSmsDraftReview(
            draftId: singleDraft.id,
            reviewedClassification: SmsApprovalClassification.collectRepayment,
            reviewedDebtId: f.saraReceivable.id,
            clearReviewedPartyId: true,
            suggestedAccountId: 'acc-telebirr',
          ),
        );
        return (multiId: multiDraft.id, singleId: singleDraft.id);
      }))!;

      FilledButton saveAndApproveButton() => tester.widget<FilledButton>(
            find.ancestor(
              of: find.text('Save & Approve'),
              matching: find.byType(FilledButton),
            ),
          );

      // Multi-loan Save & Approve splits 1000.00 + 500.00 oldest-first.
      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.light,
          home: Scaffold(
            body: FinanceSmsDraftsSheet(
              key: const ValueKey<String>('inline_multi_approve'),
              controller: f.controller,
              initialInspectDraftId: drafts.multiId,
            ),
          ),
        ),
      );
      await _flushPostFrameAsync(tester);

      final multiEditBtn = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Edit'),
      );
      expect(multiEditBtn, findsOneWidget);
      await tester.ensureVisible(multiEditBtn);
      await tester.pumpAndSettle();
      await tester.tap(multiEditBtn);
      await tester.pumpAndSettle();

      expect(saveAndApproveButton().onPressed, isNotNull);
      final multiAllocsBefore = f.controller.state.settlementAllocations.length;
      final multiApproveBtn = find.text('Save & Approve');
      await tester.ensureVisible(multiApproveBtn);
      await tester.pumpAndSettle();
      await tester.tap(multiApproveBtn);
      await _waitForDbAction(
        tester,
        () =>
            f.controller.state.settlementAllocations.length >=
                multiAllocsBefore + 2 &&
            f.controller.state.smsDrafts
                    .firstWhere((d) => d.id == drafts.multiId)
                    .status ==
                SmsDraftStatus.approved,
        step: 'inline two-loan oldest-first Save & Approve',
      );

      final multiApproved = f.controller.state.smsDrafts
          .firstWhere((d) => d.id == drafts.multiId);
      final multiAllocs = f.controller.state.settlementAllocations
          .where((a) => a.settlementEntryId == multiApproved.approvedEntryId)
          .toList();
      expect(multiAllocs.length, 2);
      expect(
        multiAllocs
            .firstWhere((a) => a.debtId == f.abebeOldReceivable.id)
            .allocatedCents,
        100000,
      );
      expect(
        multiAllocs
            .firstWhere((a) => a.debtId == f.abebeNewReceivable.id)
            .allocatedCents,
        50000,
      );

      // Single-loan Save & Approve continues to work normally.
      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.light,
          home: Scaffold(
            body: FinanceSmsDraftsSheet(
              key: const ValueKey<String>('inline_single_approve'),
              controller: f.controller,
              initialInspectDraftId: drafts.singleId,
            ),
          ),
        ),
      );
      await _flushPostFrameAsync(tester);

      final singleEditBtn = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Edit'),
      );
      expect(singleEditBtn, findsOneWidget);
      await tester.ensureVisible(singleEditBtn);
      await tester.pumpAndSettle();
      await tester.tap(singleEditBtn);
      await tester.pumpAndSettle();

      expect(saveAndApproveButton().onPressed, isNotNull);
      final singleAllocsBefore =
          f.controller.state.settlementAllocations.length;
      final singleApproveBtn = find.text('Save & Approve');
      await tester.ensureVisible(singleApproveBtn);
      await tester.pumpAndSettle();
      await tester.tap(singleApproveBtn);
      await _waitForDbAction(
        tester,
        () =>
            f.controller.state.settlementAllocations.length >=
                singleAllocsBefore + 1 &&
            f.controller.state.smsDrafts
                    .firstWhere((d) => d.id == drafts.singleId)
                    .status ==
                SmsDraftStatus.approved,
        step: 'inline single-loan Save & Approve',
      );

      final saraAfter = f.controller.state.debts
          .firstWhere((d) => d.id == f.saraReceivable.id);
      expect(saraAfter.outstandingCents, 0);
      expect(saraAfter.status, DebtStatus.settled);
    }, timeout: const Timeout(Duration(seconds: 60)));
  });
}
