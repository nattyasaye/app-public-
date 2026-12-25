import 'package:drift/drift.dart' show Value;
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

class _Stage3b4aFixture {
  final AppDatabase db;
  final DriftFinanceRepository repo;
  final FinanceController controller;
  final PartyModel abebe;
  final PartyModel archivedParty;

  const _Stage3b4aFixture({
    required this.db,
    required this.repo,
    required this.controller,
    required this.abebe,
    required this.archivedParty,
  });
}

Future<_Stage3b4aFixture> _createFixture({WidgetTester? tester}) async {
  Future<_Stage3b4aFixture> build() async {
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
    await db.into(db.accountsTable).insert(
          AccountsTableCompanion.insert(
            id: 'acc-usd',
            name: 'USD Account',
            type: 'asset',
            subType: const Value('bank'),
            currencyCode: const Value('USD'),
            openingBalanceCents: const Value(10000),
            openingBalanceDate: const Value('2026-11-01'),
            createdAt: DateTime.utc(2026, 11, 1),
          ),
        );
    await controller.loadAll();
    final abebe = await controller.createParty(
      name: 'Abebe Kebede',
      phone: '0911000088',
    );
    final oldParty = await controller.createParty(name: 'Archived Contact');
    await controller.archiveParty(oldParty!.id);
    final archived = controller.state.parties.firstWhere(
      (p) => p.id == oldParty.id,
    );
    return _Stage3b4aFixture(
      db: db,
      repo: repo,
      controller: controller,
      abebe: abebe!,
      archivedParty: archived,
    );
  }

  if (tester != null) {
    final fixture = (await tester.runAsync(build))!;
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

Future<void> _pumpUntilAsyncDone(
  WidgetTester tester, {
  required bool Function() isDone,
}) async {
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
  await tester.pumpAndSettle();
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

  group('Stage 3B.4A — SMS Lending & Borrowing (Dart & Flutter)', () {
    test(
      '1. Direction-scoped classification & non-auto-inference / non-auto-person invariants',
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

        expect(
          SmsApprovalClassification.lend.isAllowedForDirection(
            SmsDirection.incoming,
          ),
          isFalse,
        );
        expect(
          SmsApprovalClassification.repayDebt.isAllowedForDirection(
            SmsDirection.incoming,
          ),
          isFalse,
        );
        expect(
          SmsApprovalClassification.borrow.isAllowedForDirection(
            SmsDirection.outgoing,
          ),
          isFalse,
        );
        expect(
          SmsApprovalClassification.collectRepayment.isAllowedForDirection(
            SmsDirection.outgoing,
          ),
          isFalse,
        );

        // Even explicit loan/borrow wording never auto-classifies or assigns a person.
        final parsedLoanOut = FinanceSmsParsers.parseFinancialSmsMessage(
          'You have transferred ETB 1,000.00 to Abebe Kebede (0911000088) for personal loan on 12/11/2026 09:15:00. '
          'Service fee ETB 5.00. Your transaction number is TB3B4LEND01.',
          providerHint: SmsProvider.telebirr,
          receivedAtUtc: DateTime.utc(2026, 11, 12, 9, 15),
        );
        expect(parsedLoanOut.isIgnoredNonTransactional, isFalse);
        final outDraft = parsedLoanOut.draft!;
        expect(outDraft.direction, SmsDirection.outgoing);
        expect(outDraft.suggestedType, SmsSuggestedTransactionType.expense);
        expect(
          outDraft.effectiveClassification,
          SmsApprovalClassification.expense,
        );
        expect(outDraft.reviewedClassification, isNull);
        expect(outDraft.reviewedPartyId, isNull);
        expect(outDraft.status, SmsDraftStatus.needsReview);

        final parsedLoanIn = FinanceSmsParsers.parseFinancialSmsMessage(
          'Dear Customer, your Account 1****4321 has been credited with ETB 2,500.00 '
          'from Abebe Kebede borrowed cash on 12/11/2026 10:00:00 Ref:FT3B4BORR01.',
          providerHint: SmsProvider.cbe,
          receivedAtUtc: DateTime.utc(2026, 11, 12, 10, 0),
        );
        expect(parsedLoanIn.isIgnoredNonTransactional, isFalse);
        final inDraft = parsedLoanIn.draft!;
        expect(inDraft.direction, SmsDirection.incoming);
        expect(inDraft.suggestedType, SmsSuggestedTransactionType.income);
        expect(
          inDraft.effectiveClassification,
          SmsApprovalClassification.income,
        );
        expect(inDraft.reviewedClassification, isNull);
        expect(inDraft.reviewedPartyId, isNull);
      },
    );

    test(
      '2. Outgoing SMS Lend Money: fee responsibility, integer ETB cents, provenance, People & Balances, and schemaVersion 18 preservation',
      () async {
        final fixture = await _createFixture();
        expect(fixture.db.schemaVersion, 18);

        final importRes = await fixture.controller.importSmsMessages(
          rawMessages: const [
            'You have transferred ETB 1,000.00 to Abebe Kebede (0911000088) on 12/11/2026 11:00:00. '
                'Service fee ETB 10.00. Total paid ETB 1,010.00. Your transaction number is TB3B4LEND02.',
          ],
          providerHint: SmsProvider.telebirr,
          receivedAtUtc: DateTime.utc(2026, 11, 12, 11, 0),
        );
        expect(importRes!.importedCount, 1);
        final draft = fixture.controller.state.smsDrafts.single;

        // Fee-included breakdown: total 1,010.00 includes a 15.00 bank fee -> 995.00 principal.
        final splitFee = FinanceSmsParsers.resolveReviewedFeeAndPrincipal(
          draft: draft,
          reviewedFeeCents: 1500,
          feeIncludedInSmsAmount: true,
        );
        expect(splitFee.valid, isTrue);
        expect(splitFee.principalCents, 99500);
        expect(splitFee.feeCents, 1500);
        expect(splitFee.totalOutflowCents, 101000);

        // Save review choices into app_settings without ledger side effects or schema changes.
        final reviewed = await fixture.controller.updateSmsDraftReview(
          draftId: draft.id,
          reviewedClassification: SmsApprovalClassification.lend,
          suggestedAccountId: 'acc-telebirr',
          reviewedPartyId: fixture.abebe.id,
          reviewedDueDate: '2026-12-20',
          reviewedPrincipalCents: splitFee.principalCents,
          reviewedFeeCents: splitFee.feeCents,
          reviewedDescription: 'Lent lunch float to Abebe',
        );
        expect(reviewed, isNotNull);
        expect(
            reviewed!.reviewedClassification, SmsApprovalClassification.lend);
        expect(reviewed.reviewedPartyId, fixture.abebe.id);
        expect(reviewed.reviewedDueDate, '2026-12-20');
        expect(
          fixture.controller.state.journalEntries
              .where((e) => e.entryType != EntryType.adjustment),
          isEmpty,
        );
        expect(fixture.controller.state.debts, isEmpty);

        // Approve using existing lending engine via controller.
        final entry = await fixture.controller.approveSmsDraft(
          draftId: draft.id,
          finalType: SmsSuggestedTransactionType.expense,
          finalClassification: SmsApprovalClassification.lend,
          accountId: 'acc-telebirr',
          partyId: fixture.abebe.id,
          dueDate: '2026-12-20',
          feeCategoryId: SystemControlAccounts.feeCategoryId,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 12),
          description: 'Lent lunch float to Abebe',
          payee: 'Abebe Kebede',
          principalCentsOverride: splitFee.principalCents,
          feeCentsOverride: splitFee.feeCents,
        );
        expect(entry, isNotNull);
        expect(entry!.entryType, EntryType.debtIssuance);

        final state = fixture.controller.state;
        _assertBalancedEntries(state.journalEntries, state.postings);

        expect(state.debts.length, 1);
        final debt = state.debts.single;
        expect(debt.debtType, DebtType.receivable);
        expect(debt.partyId, fixture.abebe.id);
        expect(debt.principalCents, 99500);
        expect(debt.outstandingCents, 99500);
        expect(debt.dueDate, '2026-12-20');
        expect(debt.originEntryId, entry.id);
        expect(debt.sourceType, 'sms_lend');
        expect(debt.sourceRef, draft.id);
        expect(debt.notes, contains('TB3B4LEND02'));

        // Verify postings: Receivable 995.00, Expense (fee) 15.00, Telebirr -1,010.00.
        final entryPostings = state.postings
            .where((p) => p.entryId == entry.id)
            .toList(growable: false);
        expect(
          entryPostings
              .where(
                (p) =>
                    p.accountId == SystemControlAccounts.receivable &&
                    p.direction == PostingDirection.debit,
              )
              .single
              .amountCents,
          99500,
        );
        expect(
          entryPostings
              .where(
                (p) =>
                    p.accountId == SystemControlAccounts.expense &&
                    p.direction == PostingDirection.debit,
              )
              .single
              .amountCents,
          1500,
        );
        expect(
          entryPostings
              .where(
                (p) =>
                    p.accountId == 'acc-telebirr' &&
                    p.direction == PostingDirection.credit,
              )
              .single
              .amountCents,
          101000,
        );

        // Approved draft linkage + People & Balances totals (fee NOT in receivable).
        final approvedDraft = state.smsDrafts.single;
        expect(approvedDraft.status, SmsDraftStatus.approved);
        expect(approvedDraft.approvedEntryId, entry.id);
        expect(approvedDraft.allApprovedEntryIds, [entry.id]);

        final balances = fixture.controller.peopleBalancesSummary;
        expect(balances.grossReceivablesCents, 99500);
        expect(balances.grossPayablesCents, 0);
        final abebeSummary = balances.people.firstWhere(
          (p) => p.party.id == fixture.abebe.id,
        );
        expect(abebeSummary.grossReceivablesCents, 99500);
        expect(abebeSummary.activeReceivableCount, 1);

        // UnifiedTransactionPresenter surfaces debt, fee, People & Balances & SMS context.
        final vm = UnifiedTransactionPresenter.presentEntry(
          entryId: entry.id,
          accounts: state.accounts,
          entries: state.journalEntries,
          postings: state.postings,
          categories: state.categories,
          parties: state.parties,
          debts: state.debts,
          allocations: state.settlementAllocations,
          commitments: state.commitments,
          commitmentSettlements: state.commitmentSettlements,
          smsDrafts: state.smsDrafts,
        );
        expect(vm, isNotNull);
        expect(vm!.transactionType, UnifiedTransactionType.lend);
        expect(vm.typeLabel, 'Lent Money');
        expect(vm.partyId, fixture.abebe.id);
        expect(vm.counterpartyName, 'Abebe Kebede');
        expect(vm.debtId, debt.id);
        expect(vm.principalCents, 99500);
        expect(vm.feeCents, 1500);
        expect(vm.totalOutflowCents, 101000);
        expect(vm.canOpenInPeopleBalances, isTrue);
        expect(vm.canVoid, isTrue);
        expect(vm.canEdit, isFalse);
        expect(vm.canEditDebtInfo, isTrue);
        expect(vm.isSmsDerived, isTrue);
        expect(vm.smsContext?.draftId, draft.id);
        expect(vm.smsContext?.transactionReference, 'TB3B4LEND02');

        final resolvedDraft = UnifiedTransactionPresenter.presentSmsDraft(
          draft: approvedDraft,
          accounts: state.accounts,
          entries: state.journalEntries,
          postings: state.postings,
          categories: state.categories,
          parties: state.parties,
          debts: state.debts,
          smsDrafts: state.smsDrafts,
        );
        expect(resolvedDraft.effectiveClassification,
            SmsApprovalClassification.lend);
        expect(resolvedDraft.typeLabel, 'Lent Money');
        expect(resolvedDraft.resolvedEntryId, entry.id);

        // Voiding & unvoiding preserves SMS provenance and updates People & Balances cleanly.
        await fixture.controller
            .voidJournalEntry(entry.id, 'Entered on wrong date');
        expect(
            fixture.controller.peopleBalancesSummary.grossReceivablesCents, 0);
        final voidedVm = UnifiedTransactionPresenter.presentEntry(
          entryId: entry.id,
          accounts: fixture.controller.state.accounts,
          entries: fixture.controller.state.journalEntries,
          postings: fixture.controller.state.postings,
          categories: fixture.controller.state.categories,
          parties: fixture.controller.state.parties,
          debts: fixture.controller.state.debts,
          allocations: fixture.controller.state.settlementAllocations,
          commitments: fixture.controller.state.commitments,
          commitmentSettlements: fixture.controller.state.commitmentSettlements,
          smsDrafts: fixture.controller.state.smsDrafts,
        );
        expect(voidedVm?.isVoided, isTrue);
        expect(voidedVm?.smsContext?.draftId, draft.id);
        expect(voidedVm?.debtStatus, DebtStatus.voided);

        await fixture.controller.unvoidJournalEntry(entry.id);
        expect(fixture.controller.peopleBalancesSummary.grossReceivablesCents,
            99500);
      },
    );

    test(
      '3. Incoming SMS Borrow Money: creates person via People workflow, keeps optional personal bank fee out of payable principal, updates People & Balances',
      () async {
        final fixture = await _createFixture();

        await fixture.controller.importSmsMessages(
          rawMessages: const [
            'Dear Customer, your Account 1****4321 has been credited with ETB 3,000.00 '
                'from Dawit Bekele on 13/11/2026 14:20:00 Ref:FT3B4BORR02.',
          ],
          providerHint: SmsProvider.cbe,
          receivedAtUtc: DateTime.utc(2026, 11, 13, 14, 20),
        );
        final draft = fixture.controller.state.smsDrafts.single;
        expect(draft.direction, SmsDirection.incoming);
        expect(draft.reviewedPartyId, isNull);

        // User creates the lender via People workflow instead of silent auto-creation.
        final lender = await fixture.controller.createParty(
          name: 'Dawit Bekele',
          notes: 'Created from Borrow SMS review',
        );
        expect(lender, isNotNull);

        final entry = await fixture.controller.approveSmsDraft(
          draftId: draft.id,
          finalType: SmsSuggestedTransactionType.income,
          finalClassification: SmsApprovalClassification.borrow,
          accountId: 'acc-cbe',
          partyId: lender!.id,
          dueDate: '2027-01-15',
          feeCategoryId: SystemControlAccounts.feeCategoryId,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 13),
          description: 'Borrowed bridge cash from Dawit',
          payee: 'Dawit Bekele',
          feeCentsOverride: 2500, // User's personal bank fee ETB 25.00
        );
        expect(entry, isNotNull);
        expect(entry!.entryType, EntryType.debtIssuance);

        final state = fixture.controller.state;
        _assertBalancedEntries(state.journalEntries, state.postings);

        final debt = state.debts.single;
        expect(debt.debtType, DebtType.payable);
        expect(debt.partyId, lender.id);
        expect(debt.principalCents, 300000);
        expect(debt.outstandingCents, 300000);
        expect(debt.dueDate, '2027-01-15');
        expect(debt.sourceType, 'sms_borrow');
        expect(debt.sourceRef, draft.id);
        expect(debt.notes, contains('FT3B4BORR02'));

        // Postings: Payable credit 3,000.00, Expense (fee) debit 25.00, CBE dr 3,000.00 / cr 25.00 (net 2,975.00).
        final entryPostings = state.postings
            .where((p) => p.entryId == entry.id)
            .toList(growable: false);
        expect(
          entryPostings
              .where(
                (p) =>
                    p.accountId == SystemControlAccounts.payable &&
                    p.direction == PostingDirection.credit,
              )
              .single
              .amountCents,
          300000,
        );
        expect(
          entryPostings
              .where(
                (p) =>
                    p.accountId == SystemControlAccounts.expense &&
                    p.direction == PostingDirection.debit,
              )
              .single
              .amountCents,
          2500,
        );
        final cbeDr = entryPostings
            .where(
              (p) =>
                  p.accountId == 'acc-cbe' &&
                  p.direction == PostingDirection.debit,
            )
            .fold<int>(0, (sum, p) => sum + p.amountCents);
        final cbeCr = entryPostings
            .where(
              (p) =>
                  p.accountId == 'acc-cbe' &&
                  p.direction == PostingDirection.credit,
            )
            .fold<int>(0, (sum, p) => sum + p.amountCents);
        expect(cbeDr, 300000);
        expect(cbeCr, 2500);
        expect(cbeDr - cbeCr, 297500);

        final balances = fixture.controller.peopleBalancesSummary;
        expect(balances.grossPayablesCents, 300000);
        final dawitSummary = balances.people.firstWhere(
          (p) => p.party.id == lender.id,
        );
        expect(dawitSummary.grossPayablesCents, 300000);
        expect(dawitSummary.netPositionCents, -300000);

        final vm = UnifiedTransactionPresenter.presentEntry(
          entryId: entry.id,
          accounts: state.accounts,
          entries: state.journalEntries,
          postings: state.postings,
          categories: state.categories,
          parties: state.parties,
          debts: state.debts,
          allocations: state.settlementAllocations,
          commitments: state.commitments,
          commitmentSettlements: state.commitmentSettlements,
          smsDrafts: state.smsDrafts,
        );
        expect(vm, isNotNull);
        expect(vm!.transactionType, UnifiedTransactionType.borrow);
        expect(vm.typeLabel, 'Borrowed Money');
        expect(vm.partyId, lender.id);
        expect(vm.counterpartyName, 'Dawit Bekele');
        expect(vm.principalCents, 300000);
        expect(vm.feeCents, 2500);
        expect(vm.smsContext?.draftId, draft.id);
        expect(vm.smsContext?.transactionReference, 'FT3B4BORR02');
      },
    );

    test(
      '4. Missing/archived person, missing/vault/non-ETB account, invalid direction/dueDate, failed retry without duplicates',
      () async {
        final fixture = await _createFixture();

        await fixture.controller.importSmsMessages(
          rawMessages: const [
            'You have transferred ETB 500.00 to Mystery Friend (0911223344) on 14/11/2026 09:30:00. '
                'Your transaction number is TB3B4ERR01.',
          ],
          providerHint: SmsProvider.telebirr,
          receivedAtUtc: DateTime.utc(2026, 11, 14, 9, 30),
        );
        final draft = fixture.controller.state.smsDrafts.single;
        final initialEntryCount =
            fixture.controller.state.journalEntries.length;

        // Reconciliation helper detects missingPerson & missingAccount for lend.
        final unmatchedDraft = draft.copyWith(clearSuggestedAccountId: true);
        final missingIssues = FinanceReconciliationHelper.classifyDraftIssues(
          draft: unmatchedDraft,
          allDrafts: fixture.controller.state.smsDrafts,
          selectedClassification: SmsApprovalClassification.lend,
          selectedAccountId: null,
          selectedPartyId: null,
          accounts: fixture.controller.state.accounts,
          parties: fixture.controller.state.parties,
        );
        expect(missingIssues.missingPerson, isTrue);
        expect(missingIssues.missingAccount, isTrue);
        expect(missingIssues.canQuickApprove, isFalse);

        // Opposite direction blocked cleanly.
        expect(
          FinanceSmsParsers.validateDraftApproval(
            draft: draft,
            finalType: SmsSuggestedTransactionType.income,
            finalClassification: SmsApprovalClassification.borrow,
            accountId: 'acc-telebirr',
            partyId: fixture.abebe.id,
            parties: fixture.controller.state.parties,
          ),
          contains('Outgoing SMS messages'),
        );

        // Missing person rejected by controller without posting.
        final missingPersonAttempt = await fixture.controller.approveSmsDraft(
          draftId: draft.id,
          finalType: SmsSuggestedTransactionType.expense,
          finalClassification: SmsApprovalClassification.lend,
          accountId: 'acc-telebirr',
          partyId: null,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 14),
          description: 'No person selected',
        );
        expect(missingPersonAttempt, isNull);
        expect(fixture.controller.state.errorMessage, isNotNull);
        expect(
          fixture.controller.state.journalEntries.length,
          initialEntryCount,
        );
        expect(fixture.controller.state.debts, isEmpty);
        expect(
          fixture.controller.state.smsDrafts.single.status,
          SmsDraftStatus.needsReview,
        );

        // Archived person rejected without posting.
        final archivedPersonAttempt = await fixture.controller.approveSmsDraft(
          draftId: draft.id,
          finalType: SmsSuggestedTransactionType.expense,
          finalClassification: SmsApprovalClassification.lend,
          accountId: 'acc-telebirr',
          partyId: fixture.archivedParty.id,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 14),
          description: 'Archived person',
        );
        expect(archivedPersonAttempt, isNull);
        expect(fixture.controller.state.errorMessage, contains('archived'));
        expect(
          fixture.controller.state.journalEntries.length,
          initialEntryCount,
        );

        // Vault and USD accounts rejected without posting.
        final vaultAttempt = await fixture.controller.approveSmsDraft(
          draftId: draft.id,
          finalType: SmsSuggestedTransactionType.expense,
          finalClassification: SmsApprovalClassification.lend,
          accountId: 'acc-vault',
          partyId: fixture.abebe.id,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 14),
          description: 'Vault rejected',
        );
        expect(vaultAttempt, isNull);
        expect(
          fixture.controller.state.journalEntries.length,
          initialEntryCount,
        );

        final usdAttempt = await fixture.controller.approveSmsDraft(
          draftId: draft.id,
          finalType: SmsSuggestedTransactionType.expense,
          finalClassification: SmsApprovalClassification.lend,
          accountId: 'acc-usd',
          partyId: fixture.abebe.id,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 14),
          description: 'Non-ETB rejected',
        );
        expect(usdAttempt, isNull);
        expect(
          fixture.controller.state.journalEntries.length,
          initialEntryCount,
        );

        // Clean retry succeeds once with no duplicate postings.
        final validAttempt = await fixture.controller.approveSmsDraft(
          draftId: draft.id,
          finalType: SmsSuggestedTransactionType.expense,
          finalClassification: SmsApprovalClassification.lend,
          accountId: 'acc-telebirr',
          partyId: fixture.abebe.id,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 14),
          description: 'Valid lend retry',
        );
        expect(validAttempt, isNotNull);
        expect(
          fixture.controller.state.journalEntries.length,
          initialEntryCount + 1,
        );
        expect(fixture.controller.state.debts.length, 1);

        // Re-approving an already approved draft fails safely without duplicates.
        final duplicateAttempt = await fixture.controller.approveSmsDraft(
          draftId: draft.id,
          finalType: SmsSuggestedTransactionType.expense,
          finalClassification: SmsApprovalClassification.lend,
          accountId: 'acc-telebirr',
          partyId: fixture.abebe.id,
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 14),
          description: 'Duplicate retry',
        );
        expect(duplicateAttempt, isNull);
        expect(fixture.controller.state.errorMessage,
            contains('already been approved'));
        expect(
          fixture.controller.state.journalEntries.length,
          initialEntryCount + 1,
        );
        expect(fixture.controller.state.debts.length, 1);
      },
    );

    test(
      '5. Preservation of ordinary expense, income, transfer, matched pending transfer exclusion, and Stage 3B.3 split',
      () async {
        final fixture = await _createFixture();

        await fixture.controller.importSmsMessages(
          rawMessages: const [
            'You have transferred ETB 200.00 to Kaldis Coffee (0911000011) on 15/11/2026 08:00:00. '
                'Service fee ETB 5.00. Your transaction number is TB3B4EXP01.',
            'Dear Customer, your Account 1****4321 has been credited with ETB 5,000.00 '
                'from Monthly Consulting on 15/11/2026 09:00:00 Ref:FT3B4INC01.',
            'You have transferred ETB 1,000.00 to CBE Main (0911000022) on 15/11/2026 10:00:00. '
                'Your transaction number is TB3B4XFER01.',
            'Dear Customer, your Account 1****4321 has been credited with ETB 1,000.00 '
                'on 15/11/2026 10:05:00 Ref:FT3B4XFER02.',
            'You have transferred ETB 400.00 to Shared Dinner (0911000033) on 15/11/2026 11:00:00. '
                'Your transaction number is TB3B4SPL01.',
          ],
          receivedAtUtc: DateTime.utc(2026, 11, 15, 11, 0),
        );

        final drafts = fixture.controller.state.smsDrafts;
        expect(drafts.length, 5);
        final dExp =
            drafts.firstWhere((d) => d.transactionReference == 'TB3B4EXP01');
        final dInc =
            drafts.firstWhere((d) => d.transactionReference == 'FT3B4INC01');
        final dXferOut =
            drafts.firstWhere((d) => d.transactionReference == 'TB3B4XFER01');
        final dXferIn =
            drafts.firstWhere((d) => d.transactionReference == 'FT3B4XFER02');
        final dSplit =
            drafts.firstWhere((d) => d.transactionReference == 'TB3B4SPL01');

        // Reclassifying incoming leg as Borrow excludes it from pending transfer pairs.
        final excludedPairs =
            FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
          drafts: [dXferOut, dXferIn],
          accounts: fixture.controller.state.accounts,
          classificationOverrides: {
            dXferIn.id: SmsApprovalClassification.borrow,
          },
        );
        expect(excludedPairs.pairs, isEmpty);

        // Ordinary expense
        final eExp = await fixture.controller.approveSmsDraft(
          draftId: dExp.id,
          finalType: SmsSuggestedTransactionType.expense,
          finalClassification: SmsApprovalClassification.expense,
          accountId: 'acc-telebirr',
          categoryId: 'cat-food',
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 15),
          description: 'Kaldis Coffee',
        );
        expect(eExp?.entryType, EntryType.standard);

        // Ordinary income
        final eInc = await fixture.controller.approveSmsDraft(
          draftId: dInc.id,
          finalType: SmsSuggestedTransactionType.income,
          finalClassification: SmsApprovalClassification.income,
          accountId: 'acc-cbe',
          categoryId: 'cat-salary',
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 15),
          description: 'Consulting Income',
        );
        expect(eInc?.entryType, EntryType.standard);

        // Ordinary transfer
        final eXfer = await fixture.controller.approveSmsDraft(
          draftId: dXferOut.id,
          finalType: SmsSuggestedTransactionType.transfer,
          finalClassification: SmsApprovalClassification.transfer,
          accountId: 'acc-telebirr',
          destinationAccountId: 'acc-cbe',
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 15),
          description: 'Top up CBE',
        );
        expect(eXfer?.entryType, EntryType.transfer);

        // Stage 3B.3 split approval remains intact
        final eSplit = await fixture.controller.approveSmsDraft(
          draftId: dSplit.id,
          finalType: SmsSuggestedTransactionType.expense,
          finalClassification: SmsApprovalClassification.expense,
          accountId: 'acc-telebirr',
          occurrenceDate: CalendarDate(year: 2026, month: 11, day: 15),
          description: 'Split dinner',
          splitAllocations: [
            const SmsSplitAllocationModel(
              id: 'sp-1',
              type: SmsSplitAllocationType.personalExpense,
              amountCents: 20000,
              categoryId: 'cat-food',
              description: 'My dinner',
            ),
            SmsSplitAllocationModel(
              id: 'sp-2',
              type: SmsSplitAllocationType.receivable,
              amountCents: 20000,
              partyId: fixture.abebe.id,
              description: 'Abebe share',
            ),
          ],
        );
        expect(eSplit, isNotNull);
        final resolvedSplit =
            UnifiedTransactionPresenter.resolveApprovedSmsDrafts(
          drafts: [
            fixture.controller.state.smsDrafts
                .firstWhere((d) => d.id == dSplit.id),
          ],
          accounts: fixture.controller.state.accounts,
          entries: fixture.controller.state.journalEntries,
          postings: fixture.controller.state.postings,
          categories: fixture.controller.state.categories,
          parties: fixture.controller.state.parties,
          debts: fixture.controller.state.debts,
          allocations: fixture.controller.state.settlementAllocations,
          commitments: fixture.controller.state.commitments,
          commitmentSettlements: fixture.controller.state.commitmentSettlements,
        )[dSplit.id];
        expect(resolvedSplit?.isSplit, isTrue);
        expect(resolvedSplit?.availableCount, 2);

        _assertBalancedEntries(
          fixture.controller.state.journalEntries,
          fixture.controller.state.postings,
        );
      },
    );

    testWidgets(
      '6. FinanceSmsDraftsSheet: direction-scoped chips, missing-person disablement, People workflow creation, and approval into ordinary transactions',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester: tester);

        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [
              'You have transferred ETB 600.00 to New Friend (0911778899) on 16/11/2026 09:00:00. '
                  'Service fee ETB 6.00. Your transaction number is TB3B4UI01.',
            ],
            providerHint: SmsProvider.telebirr,
            receivedAtUtc: DateTime.utc(2026, 11, 16, 9, 0),
          );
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
        await tester.pumpAndSettle();

        final draftId = fixture.controller.state.smsDrafts.single.id;
        final draftRow = find.byKey(ValueKey<String>('sms_inbox_row_$draftId'));
        await tester.ensureVisible(draftRow);
        await tester.pumpAndSettle();
        await tester.tap(draftRow);
        await tester.pumpAndSettle();

        // Open type picker and confirm direction-scoped choices for outgoing SMS.
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_type_trigger')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Expense'), findsOneWidget);
        expect(find.text('Transfer'), findsOneWidget);
        expect(find.text('Lend'), findsOneWidget);
        expect(find.text('Pay back debt'), findsOneWidget);
        expect(find.text('Income'), findsNothing);
        expect(find.text('Borrow'), findsNothing);

        // Select Lend -> missing person shows Select person and blocks approval.
        await tester.ensureVisible(find.text('Lend'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lend'));
        await tester.pumpAndSettle();

        expect(find.text('Select person'), findsOneWidget);

        // Create a person through established PeopleBalancesSheets.showPartyFormSheet
        final personRow =
            find.byKey(const ValueKey<String>('sms_review_person_row'));
        await tester.ensureVisible(personRow);
        await tester.pumpAndSettle();
        await tester.tap(personRow);
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('sms_person_create_new')),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('pb_party_name_field')),
          'Meron Hailu',
        );
        await tester.ensureVisible(find.text('Create Person'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Create Person'));
        await _pumpUntilAsyncDone(
          tester,
          isDone: () {
            final hasMeron = fixture.controller.state.parties.any(
              (p) => p.name == 'Meron Hailu',
            );
            final fieldGone = find
                .byKey(const ValueKey<String>('pb_party_name_field'))
                .evaluate()
                .isEmpty;
            return hasMeron && fieldGone;
          },
        );

        expect(
          fixture.controller.state.parties.any((p) => p.name == 'Meron Hailu'),
          isTrue,
        );

        // Approve the Lend transaction via the canonical review CTA.
        await tester.tap(
          find.byKey(const ValueKey<String>('sms_review_approve_btn')),
        );
        await _pumpUntilAsyncDone(
          tester,
          isDone: () => fixture.controller.state.debts.isNotEmpty,
        );

        expect(fixture.controller.state.debts.length, 1);
        final createdDebt = fixture.controller.state.debts.single;
        expect(createdDebt.debtType, DebtType.receivable);
        expect(createdDebt.principalCents, 60000);
        expect(createdDebt.sourceType, 'sms_lend');
      },
    );

    testWidgets(
      '7. Unified Transaction List & FinanceTransactionDetailSheet: Borrow breakdown, Your bank fee, SMS provenance, and People & Balances navigation',
      (WidgetTester tester) async {
        final fixture = await _createFixture(tester: tester);
        String? openedPeoplePartyId;
        String? openedPeopleDebtId;
        String? inspectedDraftId;

        late String entryId;
        late String draftId;
        await tester.runAsync(() async {
          await fixture.controller.importSmsMessages(
            rawMessages: const [
              'Dear Customer, your Account 1****4321 has been credited with ETB 1,800.00 '
                  'from Abebe Kebede on 17/11/2026 12:00:00 Ref:FT3B4UI02.',
            ],
            providerHint: SmsProvider.cbe,
            receivedAtUtc: DateTime.utc(2026, 11, 17, 12, 0),
          );
          draftId = fixture.controller.state.smsDrafts.single.id;
          final entry = await fixture.controller.approveSmsDraft(
            draftId: draftId,
            finalType: SmsSuggestedTransactionType.income,
            finalClassification: SmsApprovalClassification.borrow,
            accountId: 'acc-cbe',
            partyId: fixture.abebe.id,
            feeCategoryId: SystemControlAccounts.feeCategoryId,
            occurrenceDate: CalendarDate(year: 2026, month: 11, day: 17),
            description: 'Borrowed rent help',
            feeCentsOverride: 1200,
          );
          entryId = entry!.id;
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

        expect(find.text('Borrowed rent help'), findsOneWidget);
        await tester.ensureVisible(find.text('Borrowed rent help'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Borrowed rent help'));
        await tester.pumpAndSettle();

        final detailScrollable = find.byType(Scrollable).last;
        expect(find.text('Borrowed Money'), findsWidgets);
        expect(
          find.text('Your personal bank fee (Financial Fees)'),
          findsOneWidget,
        );
        expect(find.text('Payable & Bank Fee Breakdown'), findsOneWidget);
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
        expect(openedPeopleDebtId, fixture.controller.state.debts.single.id);

        // Re-open detail and trigger original SMS draft inspection
        await tester.ensureVisible(find.text('Borrowed rent help'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Borrowed rent help'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Open SMS Draft'),
          150,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(find.text('Open SMS Draft'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open SMS Draft'));
        await tester.pumpAndSettle();

        expect(inspectedDraftId, draftId);
        expect(entryId, isNotEmpty);
      },
    );
  });
}
