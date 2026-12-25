import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/finance_reconciliation.dart';
import 'package:personal_management_app/domain/finance/unified_transaction_presenter.dart';
import 'package:personal_management_app/ui/screens/finance/finance_sms_drafts_sheet.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';

import 'support/sqlite_test_helper.dart';

class _Stage3b4bFixture {
  final AppDatabase db;
  final DriftFinanceRepository repo;
  final FinanceController controller;
  final PartyModel abebe;
  final PartyModel sara;
  final DebtModel abebePayable;
  final DebtModel saraReceivable;
  final DebtModel unassignedReceivable;

  const _Stage3b4bFixture({
    required this.db,
    required this.repo,
    required this.controller,
    required this.abebe,
    required this.sara,
    required this.abebePayable,
    required this.saraReceivable,
    required this.unassignedReceivable,
  });
}

Future<_Stage3b4bFixture> _createFixture({WidgetTester? tester}) async {
  Future<_Stage3b4bFixture> build() async {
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
      AccountModel(
        id: 'acc-vault',
        name: 'Emergency Vault',
        type: AccountType.asset,
        subType: AccountSubType.savingsVault,
        currencyCode: 'ETB',
        openingBalanceCents: 500000,
        openingBalanceDate: '2026-11-01',
      ),
    ]);

    final abebe = await controller.createParty(
      name: 'Abebe Kebede',
      phone: '0911000088',
    );
    final sara = await controller.createParty(
      name: 'Sara Tadesse',
      phone: '0911000099',
    );

    final abebePayable = await controller.borrowMoney(
      partyId: abebe!.id,
      destinationAccountId: 'acc-cbe',
      amountCents: 200000, // 2,000.00 ETB payable
      date: CalendarDate(year: 2026, month: 11, day: 5),
      description: 'Borrowed rent bridge from Abebe',
    );
    final saraReceivable = await controller.lendMoney(
      partyId: sara!.id,
      sourceAccountId: 'acc-telebirr',
      amountCents: 150000, // 1,500.00 ETB receivable
      date: CalendarDate(year: 2026, month: 11, day: 6),
      description: 'Lent travel float to Sara',
    );
    final unassignedReceivable = await controller.lendMoney(
      partyId: null,
      sourceAccountId: 'acc-telebirr',
      amountCents: 50000, // 500.00 ETB unassigned receivable
      date: CalendarDate(year: 2026, month: 11, day: 7),
      description: 'Group lunch receivable',
    );

    return _Stage3b4bFixture(
      db: db,
      repo: repo,
      controller: controller,
      abebe: abebe,
      sara: sara,
      abebePayable: abebePayable!,
      saraReceivable: saraReceivable!,
      unassignedReceivable: unassignedReceivable!,
    );
  }

  if (tester != null) {
    final fixture = (await tester.runAsync(
      () => build().timeout(const Duration(seconds: 15)),
    ))!;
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

  final fixture = await build();
  addTearDown(() async {
    fixture.controller.dispose();
    await fixture.db.close();
  });
  return fixture;
}

Future<void> _settle(WidgetTester tester, String step) async {
  debugPrint('stage3b4b: settle $step');
  await tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

Future<void> _pumpUntilAsyncDone(
  WidgetTester tester, {
  required bool Function() isDone,
  String step = 'async action',
}) async {
  debugPrint('stage3b4b: wait $step');
  final watch = Stopwatch()..start();
  while (!isDone()) {
    if (watch.elapsed > const Duration(seconds: 10)) {
      fail('Timed out waiting for async UI action to finish.');
    }
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  await _settle(tester, 'after $step');
}

void _assertBalancedEntries(
  List<JournalEntryModel> entries,
  List<PostingModel> postings,
) {
  for (final entry in entries) {
    final rows = postings.where((p) => p.entryId == entry.id).toList();
    expect(rows.length, greaterThanOrEqualTo(2));
    var debits = 0;
    var credits = 0;
    for (final row in rows) {
      expect(row.amountCents, greaterThan(0));
      if (row.direction == PostingDirection.debit) {
        debits += row.amountCents;
      } else {
        credits += row.amountCents;
      }
    }
    expect(debits, credits, reason: 'Entry ${entry.id} must stay balanced');
  }
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3B.4B — SMS Debt Repayment & Collection (Dart & Flutter)', () {
    test(
      '1. Direction scoping, classification predicates, and non-auto-inference / non-auto-debt-selection invariants',
      () {
        expect(
          SmsApprovalClassification.allowedForDirection(SmsDirection.outgoing),
          const [
            SmsApprovalClassification.expense,
            SmsApprovalClassification.transfer,
            SmsApprovalClassification.lend,
            SmsApprovalClassification.repayDebt,
          ],
        );
        expect(
          SmsApprovalClassification.allowedForDirection(SmsDirection.incoming),
          const [
            SmsApprovalClassification.income,
            SmsApprovalClassification.transfer,
            SmsApprovalClassification.borrow,
            SmsApprovalClassification.collectRepayment,
          ],
        );
        expect(
          SmsApprovalClassification.allowedForDirection(SmsDirection.uncertain),
          const [
            SmsApprovalClassification.expense,
            SmsApprovalClassification.income,
            SmsApprovalClassification.transfer,
            SmsApprovalClassification.lend,
            SmsApprovalClassification.borrow,
            SmsApprovalClassification.repayDebt,
            SmsApprovalClassification.collectRepayment,
          ],
        );

        expect(SmsApprovalClassification.repayDebt.isSettlementClassification,
            isTrue);
        expect(SmsApprovalClassification.repayDebt.isNewDebtClassification,
            isFalse);
        expect(
            SmsApprovalClassification.repayDebt.isDebtClassification, isTrue);
        expect(
          SmsApprovalClassification.collectRepayment.isSettlementClassification,
          isTrue,
        );
        expect(
          SmsApprovalClassification.collectRepayment.isNewDebtClassification,
          isFalse,
        );
        expect(
          SmsApprovalClassification.repayDebt.isAllowedForDirection(
            SmsDirection.incoming,
          ),
          isFalse,
        );
        expect(
          SmsApprovalClassification.collectRepayment.isAllowedForDirection(
            SmsDirection.outgoing,
          ),
          isFalse,
        );

        // Repayment/collection wording NEVER auto-selects repayment or a debt ID.
        final parsedRepay = FinanceSmsParsers.parseFinancialSmsMessage(
          'You have transferred ETB 800.00 to Abebe Kebede (0911000088) debt repayment on 12/11/2026 09:00:00. '
          'Service fee ETB 5.00. Your transaction number is TB3B4BREPAY01.',
          providerHint: SmsProvider.telebirr,
          receivedAtUtc: DateTime.utc(2026, 11, 12, 9, 0),
        );
        expect(parsedRepay.isIgnoredNonTransactional, isFalse);
        expect(
          parsedRepay.draft!.effectiveClassification,
          SmsApprovalClassification.expense,
        );
        expect(parsedRepay.draft!.reviewedClassification, isNull);
        expect(parsedRepay.draft!.reviewedDebtId, isNull);
        expect(parsedRepay.draft!.status, SmsDraftStatus.needsReview);

        final parsedCollect = FinanceSmsParsers.parseFinancialSmsMessage(
          'Dear Customer, your Account 1****4321 has been credited with ETB 750.00 '
          'from Sara Tadesse loan repayment on 12/11/2026 10:30:00 Ref:FT3B4BCOL01.',
          providerHint: SmsProvider.cbe,
          receivedAtUtc: DateTime.utc(2026, 11, 12, 10, 30),
        );
        expect(parsedCollect.isIgnoredNonTransactional, isFalse);
        expect(
          parsedCollect.draft!.effectiveClassification,
          SmsApprovalClassification.income,
        );
        expect(parsedCollect.draft!.reviewedClassification, isNull);
        expect(parsedCollect.draft!.reviewedDebtId, isNull);
      },
    );

    test(
      '2. Outgoing SMS debt repayment: partial then full settlement, fee responsibility, zero new debts, and schemaVersion 18 preservation',
      () async {
        final fixture = await _createFixture();
        expect(fixture.db.schemaVersion, 18);
        final initialDebtCount = fixture.controller.state.debts.length;

        final imported = await fixture.controller.importSmsMessages(
          rawMessages: const [
            'You have transferred ETB 800.00 to Abebe Kebede (0911000088) on 12/11/2026 11:00:00. '
                'Service fee ETB 10.00. Your transaction number is TB3B4BPART01.',
            'You have transferred ETB 1,200.00 to Abebe Kebede (0911000088) on 14/11/2026 11:00:00. '
                'Service fee ETB 15.00. Your transaction number is TB3B4BFULL01.',
          ],
          providerHint: SmsProvider.telebirr,
          receivedAtUtc: DateTime.utc(2026, 11, 14, 11, 0),
        );
        expect(imported!.importedCount, 2);

        final partialDraft = fixture.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'TB3B4BPART01');
        final fullDraft = fixture.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'TB3B4BFULL01');

        // Saving draft review locally persists reviewedDebtId without posting ledger rows.
        final savedReview = await fixture.controller.updateSmsDraftReview(
          draftId: partialDraft.id,
          reviewedClassification: SmsApprovalClassification.repayDebt,
          suggestedAccountId: 'acc-telebirr',
          reviewedDebtId: fixture.abebePayable.id,
          reviewedDescription: 'Partial repayment to Abebe',
        );
        expect(savedReview!.reviewedDebtId, fixture.abebePayable.id);
        expect(fixture.controller.state.settlementAllocations, isEmpty);

        // Partial repayment: 800.00 ETB principal + 10.00 ETB personal bank fee
        final partialEntry = await fixture.controller.approveSmsDraft(
          draftId: partialDraft.id,
          finalType: SmsSuggestedTransactionType.expense,
          finalClassification: SmsApprovalClassification.repayDebt,
          accountId: 'acc-telebirr',
          debtId: fixture.abebePayable.id,
          feeCategoryId: SystemControlAccounts.feeCategoryId,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
          description: 'Partial repayment to Abebe',
        );
        expect(partialEntry, isNotNull);
        expect(partialEntry!.entryType, EntryType.settlement);
        expect(fixture.controller.state.debts.length, initialDebtCount);

        final afterPartialDebt = fixture.controller.state.debts
            .firstWhere((d) => d.id == fixture.abebePayable.id);
        expect(afterPartialDebt.debtType, DebtType.payable);
        expect(afterPartialDebt.status, DebtStatus.active);
        expect(afterPartialDebt.outstandingCents, 120000); // 2000 - 800

        final partialAlloc = fixture.controller.state.settlementAllocations
            .firstWhere((a) => a.settlementEntryId == partialEntry.id);
        expect(partialAlloc.debtId, fixture.abebePayable.id);
        expect(partialAlloc.allocatedCents, 80000);

        final partialPostings = fixture.controller.state.postings
            .where((p) => p.entryId == partialEntry.id)
            .toList();
        expect(
          partialPostings
              .firstWhere(
                (p) =>
                    p.accountId == SystemControlAccounts.payable &&
                    p.direction == PostingDirection.debit,
              )
              .amountCents,
          80000,
        );
        expect(
          partialPostings
              .firstWhere(
                (p) =>
                    p.accountId == SystemControlAccounts.expense &&
                    p.direction == PostingDirection.debit,
              )
              .amountCents,
          1000,
        );
        expect(
          partialPostings
              .firstWhere(
                (p) =>
                    p.accountId == 'acc-telebirr' &&
                    p.direction == PostingDirection.credit,
              )
              .amountCents,
          81000,
        );

        // Full repayment of remaining 1,200.00 ETB + 15.00 ETB fee
        final fullEntry = await fixture.controller.approveSmsDraft(
          draftId: fullDraft.id,
          finalType: SmsSuggestedTransactionType.expense,
          finalClassification: SmsApprovalClassification.repayDebt,
          accountId: 'acc-telebirr',
          debtId: fixture.abebePayable.id,
          feeCategoryId: SystemControlAccounts.feeCategoryId,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 14),
          description: 'Final repayment to Abebe',
        );
        expect(fullEntry, isNotNull);
        expect(fixture.controller.state.debts.length, initialDebtCount);

        final settledDebt = fixture.controller.state.debts
            .firstWhere((d) => d.id == fixture.abebePayable.id);
        expect(settledDebt.status, DebtStatus.settled);
        expect(settledDebt.outstandingCents, 0);

        final people = fixture.controller.peopleBalancesSummary;
        expect(people.grossPayablesCents, 0);

        _assertBalancedEntries(
          fixture.controller.state.journalEntries,
          fixture.controller.state.postings,
        );
      },
    );

    test(
      '3. Incoming SMS collection: settles assigned and unassigned receivables with optional personal fee outside collected principal',
      () async {
        final fixture = await _createFixture();
        final initialDebtCount = fixture.controller.state.debts.length;

        await fixture.controller.importSmsMessages(
          rawMessages: const [
            'Dear Customer, your Account 1****4321 has been credited with ETB 1,000.00 '
                'from Sara Tadesse on 12/11/2026 14:00:00 Ref:FT3B4BCOL10.',
            'Dear Customer, your Account 1****4321 has been credited with ETB 500.00 '
                'from Group Lunch on 13/11/2026 15:00:00 Ref:FT3B4BCOL11.',
          ],
          providerHint: SmsProvider.cbe,
          receivedAtUtc: DateTime.utc(2026, 11, 13, 15, 0),
        );

        final saraDraft = fixture.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'FT3B4BCOL10');
        final unassignedDraft = fixture.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'FT3B4BCOL11');

        // Collect 1,000.00 ETB of Sara's 1,500.00 ETB receivable + 5.00 ETB personal fee
        final saraEntry = await fixture.controller.approveSmsDraft(
          draftId: saraDraft.id,
          finalType: SmsSuggestedTransactionType.income,
          finalClassification: SmsApprovalClassification.collectRepayment,
          accountId: 'acc-cbe',
          debtId: fixture.saraReceivable.id,
          feeCategoryId: SystemControlAccounts.feeCategoryId,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
          description: 'Collected from Sara via SMS',
          feeCentsOverride: 500,
        );
        expect(saraEntry, isNotNull);
        expect(saraEntry!.entryType, EntryType.settlement);
        expect(fixture.controller.state.debts.length, initialDebtCount);

        final updatedSara = fixture.controller.state.debts
            .firstWhere((d) => d.id == fixture.saraReceivable.id);
        expect(updatedSara.debtType, DebtType.receivable);
        expect(updatedSara.status, DebtStatus.active);
        expect(updatedSara.outstandingCents, 50000); // 1500 - 1000

        // Fee stays user's personal expense and does not affect receivable reduction.
        final pSara = fixture.controller.state.postings
            .where((p) => p.entryId == saraEntry.id)
            .toList();
        expect(
          pSara
              .firstWhere(
                (p) =>
                    p.accountId == SystemControlAccounts.receivable &&
                    p.direction == PostingDirection.credit,
              )
              .amountCents,
          100000,
        );
        expect(
          pSara
              .firstWhere(
                (p) =>
                    p.accountId == SystemControlAccounts.expense &&
                    p.direction == PostingDirection.debit,
              )
              .amountCents,
          500,
        );
        final cbeDr = pSara
            .where(
              (p) =>
                  p.accountId == 'acc-cbe' &&
                  p.direction == PostingDirection.debit,
            )
            .fold<int>(0, (sum, p) => sum + p.amountCents);
        final cbeCr = pSara
            .where(
              (p) =>
                  p.accountId == 'acc-cbe' &&
                  p.direction == PostingDirection.credit,
            )
            .fold<int>(0, (sum, p) => sum + p.amountCents);
        expect(cbeDr, 100000);
        expect(cbeCr, 500);
        expect(cbeDr - cbeCr, 99500);

        // Settle unassigned receivable cleanly
        final unassignedEntry = await fixture.controller.approveSmsDraft(
          draftId: unassignedDraft.id,
          finalType: SmsSuggestedTransactionType.income,
          finalClassification: SmsApprovalClassification.collectRepayment,
          accountId: 'acc-cbe',
          debtId: fixture.unassignedReceivable.id,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 13),
          description: 'Collected unassigned lunch receivable',
        );
        expect(unassignedEntry, isNotNull);

        final settledUnassigned = fixture.controller.state.debts
            .firstWhere((d) => d.id == fixture.unassignedReceivable.id);
        expect(settledUnassigned.status, DebtStatus.settled);
        expect(settledUnassigned.outstandingCents, 0);

        final people = fixture.controller.peopleBalancesSummary;
        expect(people.grossReceivablesCents, 50000);
        expect(people.unassignedReceivableCents, 0);

        _assertBalancedEntries(
          fixture.controller.state.journalEntries,
          fixture.controller.state.postings,
        );
      },
    );

    test(
      '4. Overpayment prevention, fee-included reconciliation, missing/unavailable/wrong-type/non-ETB debt guards, and failure/retry safety',
      () async {
        final fixture = await _createFixture();

        await fixture.controller.importSmsMessages(
          rawMessages: const [
            // Headline 2,010.00 ETB with 10.00 ETB fee -> exceeds 2,000.00 payable unless feeIncluded reconciled
            'You have transferred ETB 2,010.00 to Abebe Kebede (0911000088) on 12/11/2026 16:00:00. '
                'Service fee ETB 10.00. Total paid ETB 2,010.00. Your transaction number is TB3B4BOVER01.',
            // Incoming 2,000.00 ETB exceeds Sara's 1,500.00 ETB receivable
            'Dear Customer, your Account 1****4321 has been credited with ETB 2,000.00 '
                'from Sara Tadesse on 12/11/2026 16:05:00 Ref:FT3B4BOVER02.',
          ],
          receivedAtUtc: DateTime.utc(2026, 11, 12, 16, 5),
        );

        final outOverDraft = fixture.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'TB3B4BOVER01');
        final inOverDraft = fixture.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'FT3B4BOVER02');

        // Without fee-included reconciliation, 2,010.00 > 2,000.00 is blocked.
        final overpayIssues = FinanceReconciliationHelper.classifyDraftIssues(
          draft: outOverDraft,
          allDrafts: fixture.controller.state.smsDrafts,
          selectedClassification: SmsApprovalClassification.repayDebt,
          selectedAccountId: 'acc-telebirr',
          selectedDebtId: fixture.abebePayable.id,
          selectedPrincipalCentsOverride: 201000,
          accounts: fixture.controller.state.accounts,
          parties: fixture.controller.state.parties,
          debts: fixture.controller.state.debts,
          entries: fixture.controller.state.journalEntries,
          postings: fixture.controller.state.postings,
        );
        expect(overpayIssues.debtOverpayment, isTrue);
        expect(overpayIssues.canQuickApprove, isFalse);

        // Missing debt is blocked.
        final missingDebtIssues =
            FinanceReconciliationHelper.classifyDraftIssues(
          draft: outOverDraft,
          allDrafts: fixture.controller.state.smsDrafts,
          selectedClassification: SmsApprovalClassification.repayDebt,
          selectedAccountId: 'acc-telebirr',
          selectedDebtId: null,
          accounts: fixture.controller.state.accounts,
          parties: fixture.controller.state.parties,
          debts: fixture.controller.state.debts,
          entries: fixture.controller.state.journalEntries,
          postings: fixture.controller.state.postings,
        );
        expect(missingDebtIssues.missingDebt, isTrue);

        // Non-ETB debt guard in validateDraftApproval
        final usdDebt = DebtModel(
          id: 'debt-usd',
          originEntryId: 'je-usd',
          debtType: DebtType.payable,
          principalCents: 10000,
          outstandingCents: 10000,
          currencyCode: 'USD',
        );
        expect(
          FinanceSmsParsers.validateDraftApproval(
            draft: outOverDraft,
            finalType: SmsSuggestedTransactionType.expense,
            finalClassification: SmsApprovalClassification.repayDebt,
            accountId: 'acc-telebirr',
            debtId: usdDebt.id,
            debts: [...fixture.controller.state.debts, usdDebt],
            accounts: fixture.controller.state.accounts,
            entries: fixture.controller.state.journalEntries,
            postings: fixture.controller.state.postings,
          ),
          contains('ETB'),
        );

        // Wrong-type debt (trying to collect payable, or repay receivable) fails cleanly without posting.
        final wrongTypeRes = await fixture.controller.approveSmsDraft(
          draftId: inOverDraft.id,
          finalType: SmsSuggestedTransactionType.income,
          finalClassification: SmsApprovalClassification.collectRepayment,
          accountId: 'acc-cbe',
          debtId: fixture.abebePayable.id,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
          description: 'Invalid collect payable',
        );
        expect(wrongTypeRes, isNull);
        expect(fixture.controller.state.errorMessage, contains('receivable'));
        expect(fixture.controller.state.settlementAllocations, isEmpty);

        // Overpayment on Sara's receivable fails cleanly; retry with wrong debt or vault also leaves zero allocations.
        final overpayCollectRes = await fixture.controller.approveSmsDraft(
          draftId: inOverDraft.id,
          finalType: SmsSuggestedTransactionType.income,
          finalClassification: SmsApprovalClassification.collectRepayment,
          accountId: 'acc-cbe',
          debtId: fixture.saraReceivable.id,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
          description: 'Overpay collect',
        );
        expect(overpayCollectRes, isNull);
        expect(fixture.controller.state.errorMessage, contains('exceeds'));
        expect(fixture.controller.state.settlementAllocations, isEmpty);

        // Vault account fails cleanly; retrying with feeIncluded reconciliation succeeds with 1 allocation.
        final reconciled = FinanceSmsParsers.resolveReviewedFeeAndPrincipal(
          draft: outOverDraft,
          reviewedFeeCents: 1000,
          feeIncludedInSmsAmount: true,
        );
        expect(reconciled.valid, isTrue);
        expect(reconciled.principalCents, 200000);
        expect(reconciled.feeCents, 1000);

        final vaultAttempt = await fixture.controller.approveSmsDraft(
          draftId: outOverDraft.id,
          finalType: SmsSuggestedTransactionType.expense,
          finalClassification: SmsApprovalClassification.repayDebt,
          accountId: 'acc-vault',
          debtId: fixture.abebePayable.id,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
          description: 'Repay from vault',
          principalCentsOverride: reconciled.principalCents,
          feeCentsOverride: reconciled.feeCents,
        );
        expect(vaultAttempt, isNull);
        expect(fixture.controller.state.settlementAllocations, isEmpty);

        final retrySuccess = await fixture.controller.approveSmsDraft(
          draftId: outOverDraft.id,
          finalType: SmsSuggestedTransactionType.expense,
          finalClassification: SmsApprovalClassification.repayDebt,
          accountId: 'acc-telebirr',
          debtId: fixture.abebePayable.id,
          feeCategoryId: SystemControlAccounts.feeCategoryId,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
          description: 'Reconciled full repayment to Abebe',
          principalCentsOverride: reconciled.principalCents,
          feeCentsOverride: reconciled.feeCents,
        );
        expect(retrySuccess, isNotNull);
        expect(fixture.controller.state.settlementAllocations.length, 1);
        expect(
          fixture.controller.state.debts
              .firstWhere((d) => d.id == fixture.abebePayable.id)
              .status,
          DebtStatus.settled,
        );

        // Retrying an already-approved draft cannot create duplicate settlement postings.
        final duplicateRetry = await fixture.controller.approveSmsDraft(
          draftId: outOverDraft.id,
          finalType: SmsSuggestedTransactionType.expense,
          finalClassification: SmsApprovalClassification.repayDebt,
          accountId: 'acc-telebirr',
          debtId: fixture.abebePayable.id,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
          description: 'Duplicate retry',
          principalCentsOverride: reconciled.principalCents,
          feeCentsOverride: reconciled.feeCents,
        );
        expect(duplicateRetry, isNull);
        expect(fixture.controller.state.settlementAllocations.length, 1);

        _assertBalancedEntries(
          fixture.controller.state.journalEntries,
          fixture.controller.state.postings,
        );
      },
    );

    test(
      '5. Unified Transaction Presenter, People & Balances history, void/restore safety, and ordinary SMS preservation',
      () async {
        final fixture = await _createFixture();

        await fixture.controller.importSmsMessages(
          rawMessages: const [
            'You have transferred ETB 1,000.00 to Abebe Kebede (0911000088) on 12/11/2026 12:00:00. '
                'Service fee ETB 5.00. Your transaction number is TB3B4BPRES01.',
            'Dear Customer, your Account 1****4321 has been credited with ETB 750.00 '
                'from Sara Tadesse on 12/11/2026 13:00:00 Ref:FT3B4BPRES02.',
            'You have transferred ETB 150.00 to Tomoca Coffee (0911000055) on 12/11/2026 14:00:00. '
                'Service fee ETB 2.00. Your transaction number is TB3B4BORD01.',
          ],
          receivedAtUtc: DateTime.utc(2026, 11, 12, 14, 0),
        );

        final dRepay = fixture.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'TB3B4BPRES01');
        final dCollect = fixture.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'FT3B4BPRES02');
        final dExpense = fixture.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'TB3B4BORD01');

        final repayEntry = await fixture.controller.approveSmsDraft(
          draftId: dRepay.id,
          finalType: SmsSuggestedTransactionType.expense,
          finalClassification: SmsApprovalClassification.repayDebt,
          accountId: 'acc-telebirr',
          debtId: fixture.abebePayable.id,
          feeCategoryId: SystemControlAccounts.feeCategoryId,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
          description: 'Repaid Abebe via SMS',
        );
        final collectEntry = await fixture.controller.approveSmsDraft(
          draftId: dCollect.id,
          finalType: SmsSuggestedTransactionType.income,
          finalClassification: SmsApprovalClassification.collectRepayment,
          accountId: 'acc-cbe',
          debtId: fixture.saraReceivable.id,
          feeCategoryId: SystemControlAccounts.feeCategoryId,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
          description: 'Collected from Sara via SMS',
          feeCentsOverride: 300,
        );
        final expenseEntry = await fixture.controller.approveSmsDraft(
          draftId: dExpense.id,
          finalType: SmsSuggestedTransactionType.expense,
          finalClassification: SmsApprovalClassification.expense,
          accountId: 'acc-telebirr',
          categoryId: 'cat-food',
          feeCategoryId: SystemControlAccounts.feeCategoryId,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
          description: 'Tomoca Coffee',
        );
        expect(repayEntry, isNotNull);
        expect(collectEntry, isNotNull);
        expect(expenseEntry, isNotNull);

        final st = fixture.controller.state;
        final repayVm = UnifiedTransactionPresenter.presentEntry(
          entryId: repayEntry!.id,
          accounts: st.accounts,
          entries: st.journalEntries,
          postings: st.postings,
          categories: st.categories,
          parties: st.parties,
          debts: st.debts,
          allocations: st.settlementAllocations,
          commitments: st.commitments,
          commitmentSettlements: st.commitmentSettlements,
          smsDrafts: st.smsDrafts,
        )!;
        expect(repayVm.transactionType, UnifiedTransactionType.cashSettlement);
        expect(repayVm.direction, UnifiedFinancialDirection.outflow);
        expect(repayVm.principalCents, 100000);
        expect(repayVm.feeCents, 500);
        expect(repayVm.totalOutflowCents, 100500);
        expect(repayVm.partyId, fixture.abebe.id);
        expect(repayVm.debtId, fixture.abebePayable.id);
        expect(repayVm.canOpenInPeopleBalances, isTrue);
        expect(repayVm.smsContext?.draftId, dRepay.id);

        final collectVm = UnifiedTransactionPresenter.presentEntry(
          entryId: collectEntry!.id,
          accounts: st.accounts,
          entries: st.journalEntries,
          postings: st.postings,
          categories: st.categories,
          parties: st.parties,
          debts: st.debts,
          allocations: st.settlementAllocations,
          commitments: st.commitments,
          commitmentSettlements: st.commitmentSettlements,
          smsDrafts: st.smsDrafts,
        )!;
        expect(
            collectVm.transactionType, UnifiedTransactionType.cashSettlement);
        expect(collectVm.direction, UnifiedFinancialDirection.inflow);
        expect(collectVm.principalCents, 75000);
        expect(collectVm.feeCents, 300);
        expect(collectVm.partyId, fixture.sara.id);
        expect(collectVm.debtId, fixture.saraReceivable.id);
        expect(collectVm.canOpenInPeopleBalances, isTrue);
        expect(collectVm.smsContext?.draftId, dCollect.id);

        // People & Balances debt history includes the SMS repayment with SMS provenance.
        final abebeHistory =
            UnifiedTransactionPresenter.resolveDebtHistoryTransactions(
          debt: st.debts.firstWhere((d) => d.id == fixture.abebePayable.id),
          accounts: st.accounts,
          entries: st.journalEntries,
          postings: st.postings,
          categories: st.categories,
          parties: st.parties,
          debts: st.debts,
          allocations: st.settlementAllocations,
          commitments: st.commitments,
          commitmentSettlements: st.commitmentSettlements,
          smsDrafts: st.smsDrafts,
        );
        expect(abebeHistory.settlements.length, 1);
        expect(abebeHistory.settlements.single.resolvedEntryId, repayEntry.id);
        expect(abebeHistory.settlements.single.allocatedCents, 100000);
        expect(
            abebeHistory.settlements.single.vm?.smsContext?.draftId, dRepay.id);

        // Voiding the SMS settlement safely restores Abebe's outstanding balance to 2,000.00 ETB.
        final voided = await fixture.controller.voidDebtSettlement(
          settlementEntryId: repayEntry.id,
          voidReason: 'Test void SMS settlement',
        );
        expect(voided, isTrue);
        final restoredDebt = fixture.controller.state.debts
            .firstWhere((d) => d.id == fixture.abebePayable.id);
        expect(restoredDebt.outstandingCents, 200000);
        expect(restoredDebt.status, DebtStatus.active);
      },
    );

    testWidgets(
      '6. FinanceSmsDraftsSheet: Pay back debt & Collect repayment chips, debt dropdown selection, and overpayment guard',
      (WidgetTester tester) async {
        debugPrint('stage3b4b: start createFixture');
        final fixture = await _createFixture(tester: tester);
        debugPrint('stage3b4b: done createFixture');

        await tester.runAsync(() async {
          debugPrint('stage3b4b: start importSmsMessages');
          await fixture.controller.importSmsMessages(
            rawMessages: const [
              // Outgoing 2,500 ETB (> 2,000 ETB Abebe payable -> overpayment guard)
              'You have transferred ETB 2,500.00 to Abebe Kebede (0911000088) on 16/11/2026 09:00:00. '
                  'Service fee ETB 5.00. Your transaction number is TB3B4BUI01.',
              // Incoming 500 ETB -> fits Sara's 1,500 ETB receivable cleanly
              'Dear Customer, your Account 1****4321 has been credited with ETB 500.00 '
                  'from Sara Tadesse on 16/11/2026 10:00:00 Ref:FT3B4BUI02.',
            ],
            receivedAtUtc: DateTime.utc(2026, 11, 16, 10, 0),
          ).timeout(const Duration(seconds: 15));
          debugPrint('stage3b4b: done importSmsMessages');
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: FinanceSmsDraftsSheet(
                controller: fixture.controller,
                presentationMode: FinanceSmsDraftsPresentationMode.embedded,
              ),
            ),
          ),
        );
        await _settle(tester, 'initial inbox');

        final abebeDraftId = fixture.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'TB3B4BUI01')
            .id;
        final saraDraftId = fixture.controller.state.smsDrafts
            .firstWhere((d) => d.transactionReference == 'FT3B4BUI02')
            .id;

        // Open outgoing draft in canonical Stage 2C review screen.
        final abebeRow =
            find.byKey(ValueKey<String>('sms_inbox_row_$abebeDraftId'));
        await tester.ensureVisible(abebeRow);
        await _settle(tester, 'ensureVisible abebeRow');
        await tester.tap(abebeRow);
        await _settle(tester, 'open abebe review');

        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_type_trigger')),
        );
        await _settle(tester, 'open abebe type picker');

        expect(find.text('Pay back debt'), findsOneWidget);
        expect(find.text('Collect repayment'), findsNothing);

        await tester.ensureVisible(find.text('Pay back debt'));
        await _settle(tester, 'ensureVisible pay back debt');
        await tester.tap(find.text('Pay back debt'));
        await _settle(tester, 'select pay back debt');

        expect(find.text('Payable debt'), findsOneWidget);
        final payableRow =
            find.byKey(const ValueKey<String>('sms_review_debt_row'));
        await tester.ensureVisible(payableRow);
        await _settle(tester, 'ensureVisible payableRow');
        await tester.tap(payableRow);
        await _settle(tester, 'open payable debt picker');
        await tester.tap(
          find.byKey(
              ValueKey<String>('sms_debt_option_${fixture.abebePayable.id}')),
        );
        await _settle(tester, 'select abebe payable');

        expect(find.text('Exceeds remaining by'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_back_btn')),
        );
        await _settle(tester, 'tap back from abebe');
        await tester.tap(find.text('Discard'));
        debugPrint('stage3b4b: after tap Discard');
        final prevRebuildHook = debugOnRebuildDirtyWidget;
        addTearDown(() => debugOnRebuildDirtyWidget = prevRebuildHook);
        var rebuildCount = 0;
        debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
          rebuildCount++;
          if (rebuildCount <= 8 || rebuildCount == 200) {
            debugPrint(
              'stage3b4b rebuild #$rebuildCount: ${e.widget.runtimeType}',
            );
          }
          if (rebuildCount >= 200) {
            debugOnRebuildDirtyWidget = prevRebuildHook;
            throw StateError(
              'Excessive rebuilds at ${e.widget.runtimeType} ($rebuildCount)',
            );
          }
        };
        const phases = <EnginePhase>[
          EnginePhase.build,
          EnginePhase.layout,
          EnginePhase.compositingBits,
          EnginePhase.paint,
        ];
        for (final phase in phases) {
          debugPrint('stage3b4b: 0ms ${phase.name}');
          await tester.pump(Duration.zero, phase);
        }
        debugOnRebuildDirtyWidget = prevRebuildHook;
        for (final phase in phases) {
          debugPrint('stage3b4b: 100ms ${phase.name}');
          await tester.pump(const Duration(milliseconds: 100), phase);
        }
        for (var i = 1; i < 4; i++) {
          debugPrint('stage3b4b: discard pump $i');
          await tester.pump(const Duration(milliseconds: 100));
        }

        // Now open the incoming draft and collect 500 ETB toward Sara's receivable.
        final saraRow =
            find.byKey(ValueKey<String>('sms_inbox_row_$saraDraftId'));
        debugPrint('stage3b4b: saraRow matches=${saraRow.evaluate().length}');
        await tester.ensureVisible(saraRow);
        debugPrint('stage3b4b: ensured visible saraRow');
        await _settle(tester, 'ensureVisible saraRow');
        await tester.tap(saraRow);
        await _settle(tester, 'open sara review');

        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_type_trigger')),
        );
        await _settle(tester, 'open sara type picker');

        expect(find.text('Collect repayment'), findsOneWidget);
        expect(find.text('Pay back debt'), findsNothing);

        await tester.ensureVisible(find.text('Collect repayment'));
        await _settle(tester, 'ensureVisible collect repayment');
        await tester.tap(find.text('Collect repayment'));
        await _settle(tester, 'select collect repayment');

        expect(find.text('Receivable debt'), findsOneWidget);
        final receivableRow =
            find.byKey(const ValueKey<String>('sms_review_debt_row'));
        await tester.ensureVisible(receivableRow);
        await _settle(tester, 'ensureVisible receivableRow');
        await tester.tap(receivableRow);
        await _settle(tester, 'open receivable debt picker');
        await tester.tap(
          find.byKey(
            ValueKey<String>('sms_debt_option_${fixture.saraReceivable.id}'),
          ),
        );
        await _settle(tester, 'select sara receivable');

        expect(find.text('Remaining after'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_approve_btn')),
        );
        await _pumpUntilAsyncDone(
          tester,
          isDone: () =>
              fixture.controller.state.settlementAllocations.isNotEmpty,
          step: 'approve sara collection',
        );

        expect(fixture.controller.state.settlementAllocations.length, 1);
        final updatedSara = fixture.controller.state.debts
            .firstWhere((d) => d.id == fixture.saraReceivable.id);
        expect(updatedSara.outstandingCents, 100000);
        debugPrint('stage3b4b: finished body');
      },
      timeout: const Timeout(Duration(seconds: 45)),
    );

    testWidgets(
      '7. FinanceTransactionsTab & FinanceTransactionDetailSheet: Debt Repayment breakdown, Your personal bank fee, People & Balances & SMS draft links',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester: tester);
        String? openedPeoplePartyId;
        String? openedPeopleDebtId;
        String? inspectedDraftId;

        late String draftId;
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [
              'You have transferred ETB 900.00 to Abebe Kebede (0911000088) on 17/11/2026 12:00:00. '
                  'Service fee ETB 8.00. Your transaction number is TB3B4BUI03.',
            ],
            providerHint: SmsProvider.telebirr,
            receivedAtUtc: DateTime.utc(2026, 11, 17, 12, 0),
          );
          draftId = fixture.controller.state.smsDrafts.single.id;
          await fixture.controller.approveSmsDraft(
            draftId: draftId,
            finalType: SmsSuggestedTransactionType.expense,
            finalClassification: SmsApprovalClassification.repayDebt,
            accountId: 'acc-telebirr',
            debtId: fixture.abebePayable.id,
            feeCategoryId: SystemControlAccounts.feeCategoryId,
            occurrenceDate: CalendarDate(year: 2026, month: 11, day: 17),
            description: 'Repaid Abebe phone bill help',
          );
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Column(
                children: [
                  Expanded(
                    child: FinanceTransactionsTab(
                      controller: fixture.controller,
                      onInspectSmsDraft: (dId) {
                        inspectedDraftId = dId;
                      },
                      onOpenPeopleBalances: ({partyId, debtId}) {
                        openedPeoplePartyId = partyId;
                        openedPeopleDebtId = debtId;
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Repaid Abebe phone bill help'), findsOneWidget);
        await tester.tap(find.text('Repaid Abebe phone bill help'));
        await tester.pumpAndSettle();

        final detailScrollable = find.byType(Scrollable).last;
        expect(find.text('Debt Settlement'), findsWidgets);
        expect(find.text('Your personal bank fee'), findsOneWidget);
        expect(
            find.text('Debt Repayment & Bank Fee Breakdown'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Original payment & split context'),
          150,
          scrollable: detailScrollable,
        );
        expect(find.text('Original payment & split context'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Open in People & Balances'),
          150,
          scrollable: detailScrollable,
        );
        await tester.ensureVisible(find.text('Open in People & Balances'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open in People & Balances'));
        await tester.pumpAndSettle();

        expect(openedPeoplePartyId, fixture.abebe.id);
        expect(openedPeopleDebtId, fixture.abebePayable.id);

        await tester.tap(find.text('Repaid Abebe phone bill help'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Open SMS Draft'),
          150,
          scrollable: detailScrollable,
        );
        await tester.ensureVisible(find.text('Open SMS Draft'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open SMS Draft'));
        await tester.pumpAndSettle();

        expect(inspectedDraftId, draftId);
      },
    );
  });
}
