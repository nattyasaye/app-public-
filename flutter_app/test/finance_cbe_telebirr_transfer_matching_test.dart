import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/finance_reconciliation.dart';
import 'package:personal_management_app/domain/finance/finance_sms_inbox_scanner.dart';
import 'package:personal_management_app/domain/finance/unified_transaction_presenter.dart';

import 'support/sqlite_test_helper.dart';

/// All SMS bodies, masked numbers, balances, timestamps, and references in this
/// suite are strictly synthetic and anonymized.
const _syntheticCbeDebitPrincipalHeadline =
    'Dear Customer, your account 1****2345 has been debited with ETB 1,000.00. '
    'Service charge of ETB 10.00, VAT(15%) of ETB 1.50 and '
    'Disaster Recovery(5%) of ETB 0.50 with total of ETB 1,012.00. '
    'Your current balance is ETB 4,988.00.';

const _syntheticCbeDebitFeeInclusiveHeadline =
    'Dear Customer, your account 1****2345 was debited with ETB 1,012.00 '
    'including service charge of ETB 10.00, VAT(15%) of ETB 1.50 and '
    'Disaster Recovery Fee of ETB 0.50. '
    'Your current balance is 4,988.00 ETB.';

const _syntheticCbeDebitMissingBreakdown =
    'Dear Customer, your account 1****2345 has been debited with ETB 1,000.00. '
    'Service charge of ETB 10.00. Total debited ETB 1,012.00. '
    'Your current balance is ETB 4,988.00.';

const _syntheticTelebirrCreditFromCbe =
    'You have received ETB 1,000.00 from Commercial Bank of Ethiopia '
    'on 2026-05-10 11:15:30. Your transaction number is SYN0TB1234. '
    'Your current balance is ETB 1,500.25.';

List<AccountModel> _buildAccounts() {
  return <AccountModel>[
    AccountModel(
      id: 'acc-cbe',
      name: 'CBE Main 2345',
      type: AccountType.asset,
      subType: AccountSubType.bank,
      currencyCode: 'ETB',
      openingBalanceCents: 600000,
      openingBalanceDate: '2026-05-01',
    ),
    AccountModel(
      id: 'acc-telebirr',
      name: 'Telebirr Wallet',
      type: AccountType.asset,
      subType: AccountSubType.mobileMoney,
      currencyCode: 'ETB',
      openingBalanceCents: 50025,
      openingBalanceDate: '2026-05-01',
    ),
  ];
}

Future<
    ({
      AppDatabase db,
      DriftFinanceRepository repo,
      FinanceController controller
    })> _createDbFixture({File? dbFile}) async {
  final db = dbFile != null
      ? AppDatabase(NativeDatabase(dbFile))
      : AppDatabase(NativeDatabase.memory());
  await db.ensureInitialized();
  final repo = DriftFinanceRepository(db);
  final controller = FinanceController(repository: repo);
  await controller.loadAll();
  if (controller.state.accounts
      .where((a) => !a.isSystem && !a.isArchived)
      .isEmpty) {
    await controller.completeSetup(_buildAccounts());
    await controller.loadAll();
  }
  return (db: db, repo: repo, controller: controller);
}

FinanceSmsDraftModel _makeDraft({
  required String id,
  required SmsProvider provider,
  required SmsDirection direction,
  required int principalCents,
  required DateTime receivedAtUtc,
  DateTime? transactionTimestampUtc,
  String? transactionReference,
  String? suggestedAccountId,
  String? counterpartyName,
  String? counterpartyHint,
  int serviceFeeCents = 0,
  int vatCents = 0,
  int otherChargesCents = 0,
  bool isDateEstimated = false,
  SmsSuggestedTransactionType suggestedType =
      SmsSuggestedTransactionType.expense,
}) {
  return FinanceSmsDraftModel(
    id: id,
    provider: provider,
    fingerprint: 'fp-$id',
    transactionReference: transactionReference,
    suggestedType: suggestedType,
    direction: direction,
    principalCents: principalCents,
    serviceFeeCents: serviceFeeCents,
    vatCents: vatCents,
    otherChargesCents: otherChargesCents,
    totalAmountCents:
        principalCents + serviceFeeCents + vatCents + otherChargesCents,
    accountHint: provider == SmsProvider.cbe ? '****2345' : 'Telebirr',
    counterpartyName: counterpartyName,
    counterpartyHint: counterpartyHint,
    transactionTimestampUtc: transactionTimestampUtc,
    transactionDateIso: transactionTimestampUtc
        ?.toUtc()
        .add(const Duration(hours: 3))
        .toIso8601String()
        .substring(0, 10),
    receivedAtUtc: receivedAtUtc,
    isDateEstimated: isDateEstimated,
    confidence: SmsParseConfidence.high,
    status: SmsDraftStatus.needsReview,
    suggestedAccountId: suggestedAccountId,
    rawSmsText: 'Synthetic $id',
    createdAt: receivedAtUtc,
    updatedAt: receivedAtUtc,
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('CBE to Own Telebirr two-SMS transfer recognition', () {
    test(
        '1-4. Parser extraction: CBE debit, Telebirr ISO UTC+3, principal vs total, exact fees',
        () {
      final accounts = _buildAccounts();
      final recvUtc = DateTime.utc(2026, 5, 10, 8, 16, 0);

      // (1) CBE outgoing debit with no timestamp/ref ID
      final cbeOutcome = FinanceSmsParsers.parseFinancialSmsMessage(
        _syntheticCbeDebitPrincipalHeadline,
        receivedAtUtc: recvUtc,
        accounts: accounts,
      );
      expect(cbeOutcome.isIgnoredNonTransactional, isFalse);
      final cbe = cbeOutcome.draft!;
      expect(cbe.provider, SmsProvider.cbe);
      expect(cbe.direction, SmsDirection.outgoing);
      expect(cbe.suggestedType, SmsSuggestedTransactionType.expense);
      expect(cbe.status, SmsDraftStatus.needsReview);
      expect(cbe.principalCents, 100000);
      expect(cbe.serviceFeeCents, 1000);
      expect(cbe.vatCents, 150);
      expect(cbe.otherChargesCents, 50);
      expect(cbe.totalFeesCents, 1200);
      expect(cbe.totalAmountCents, 101200);
      expect(cbe.hasAmountMismatch, isFalse);
      expect(cbe.reportedBalanceCents, 498800);
      expect(cbe.transactionTimestampUtc, isNull);
      expect(cbe.transactionReference, isNull);
      expect(cbe.suggestedAccountId, 'acc-cbe');

      // (2) Telebirr incoming credit with YYYY-MM-DD HH:MM:SS (UTC+3 -> UTC)
      final tbOutcome = FinanceSmsParsers.parseFinancialSmsMessage(
        _syntheticTelebirrCreditFromCbe,
        receivedAtUtc: recvUtc,
        accounts: accounts,
      );
      expect(tbOutcome.isIgnoredNonTransactional, isFalse);
      final tb = tbOutcome.draft!;
      expect(tb.provider, SmsProvider.telebirr);
      expect(tb.direction, SmsDirection.incoming);
      expect(tb.suggestedType, SmsSuggestedTransactionType.income);
      expect(tb.status, SmsDraftStatus.needsReview);
      expect(tb.principalCents, 100000);
      expect(tb.counterpartyName, 'Commercial Bank of Ethiopia');
      expect(tb.transactionReference, 'SYN0TB1234');
      expect(tb.transactionTimestampUtc, DateTime.utc(2026, 5, 10, 8, 15, 30));
      expect(tb.transactionDateIso, '2026-05-10');
      expect(tb.reportedBalanceCents, 150025);
      expect(tb.suggestedAccountId, 'acc-telebirr');

      // (3) Fee-inclusive headline vs principal headline
      final inclusive = FinanceSmsParsers.parseFinancialSmsMessage(
        _syntheticCbeDebitFeeInclusiveHeadline,
        receivedAtUtc: recvUtc,
        accounts: accounts,
      ).draft!;
      expect(inclusive.principalCents, 100000);
      expect(inclusive.serviceFeeCents, 1000);
      expect(inclusive.vatCents, 150);
      expect(inclusive.otherChargesCents, 50);
      expect(inclusive.totalAmountCents, 101200);
      expect(inclusive.reportedBalanceCents, 498800);
      expect(inclusive.hasAmountMismatch, isFalse);

      // (4) Does not invent missing VAT / disaster recovery components
      final missing = FinanceSmsParsers.parseFinancialSmsMessage(
        _syntheticCbeDebitMissingBreakdown,
        receivedAtUtc: recvUtc,
        accounts: accounts,
      ).draft!;
      expect(missing.serviceFeeCents, 1000);
      expect(missing.vatCents, 0);
      expect(missing.otherChargesCents, 0);
      expect(missing.totalAmountCents, 101200);
      expect(missing.hasAmountMismatch, isTrue);
    });

    test(
        '5-8. Matches both arrival orders without shared ref or CBE event timestamp',
        () {
      final accounts = _buildAccounts();
      final cbe = FinanceSmsParsers.parseFinancialSmsMessage(
        _syntheticCbeDebitPrincipalHeadline,
        receivedAtUtc: DateTime.utc(2026, 5, 10, 8, 16, 0),
        accounts: accounts,
      ).draft!;
      final tb = FinanceSmsParsers.parseFinancialSmsMessage(
        _syntheticTelebirrCreditFromCbe,
        receivedAtUtc: DateTime.utc(2026, 5, 10, 8, 17, 0),
        accounts: accounts,
      ).draft!;

      // CBE first, Telebirr second
      final forward =
          FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
        drafts: [cbe, tb],
        accounts: accounts,
      );
      expect(forward.pairs.length, 1);
      final pair = forward.pairs.single;
      expect(pair.primaryDraft.id, cbe.id);
      expect(pair.counterpartDraft.id, tb.id);
      expect(pair.sourceAccountId, 'acc-cbe');
      expect(pair.destinationAccountId, 'acc-telebirr');
      expect(pair.hasSharedTransactionReference, isFalse);
      expect(pair.usedReceiptTimestampFallback, isTrue);
      expect(pair.matchWindow, const Duration(minutes: 15));
      expect(pair.matchExplanation, contains('15 min'));

      // Telebirr first, CBE second
      final reversed =
          FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
        drafts: [tb, cbe],
        accounts: accounts,
      );
      expect(reversed.pairs.length, 1);
      expect(reversed.pairs.single.primaryDraft.id, cbe.id);
      expect(reversed.pairs.single.counterpartDraft.id, tb.id);
    });

    test('9. Window boundaries: 14m59s and 15m00s match, 15m01s does not', () {
      final accounts = _buildAccounts();
      final t0 = DateTime.utc(2026, 5, 10, 8, 0, 0);

      for (final (delta, shouldMatch) in [
        (const Duration(minutes: 14, seconds: 59), true),
        (const Duration(minutes: 15), true),
        (const Duration(minutes: 15, seconds: 1), false),
      ]) {
        final cbe = _makeDraft(
          id: 'cbe-${delta.inSeconds}',
          provider: SmsProvider.cbe,
          direction: SmsDirection.outgoing,
          principalCents: 100000,
          receivedAtUtc: t0.add(delta),
          suggestedAccountId: 'acc-cbe',
        );
        final tb = _makeDraft(
          id: 'tb-${delta.inSeconds}',
          provider: SmsProvider.telebirr,
          direction: SmsDirection.incoming,
          principalCents: 100000,
          transactionTimestampUtc: t0,
          // Keep receipt time equal to t0 so the 15m00s/15m01s boundary is not
          // shifted by the mixed receipt-to-receipt fallback window.
          receivedAtUtc: t0,
          counterpartyName: 'Commercial Bank of Ethiopia',
          suggestedAccountId: 'acc-telebirr',
          suggestedType: SmsSuggestedTransactionType.income,
        );
        final res =
            FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
          drafts: [cbe, tb],
          accounts: accounts,
        );
        expect(res.pairs.length, shouldMatch ? 1 : 0);
      }
    });

    test(
        '10. App restart mid-window preserves pending match state without auto-posting',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('daywell_cbe_tb_');
      final dbFile = File('${tempDir.path}/finance_test.sqlite');
      try {
        final first = await _createDbFixture(dbFile: dbFile);
        final baselineEntryCount = first.controller.state.journalEntries.length;

        // First SMS arrives (CBE outgoing)
        await first.controller.importSmsMessages(
          rawMessages: const [_syntheticCbeDebitPrincipalHeadline],
          receivedAtUtc: DateTime.utc(2026, 5, 10, 8, 16, 0),
        );
        expect(first.controller.state.smsDrafts.length, 1);
        expect(
            first.controller.state.journalEntries.length, baselineEntryCount);
        await first.db.close();

        // App restarts; second SMS arrives within window
        final second = await _createDbFixture(dbFile: dbFile);
        await second.controller.importSmsMessages(
          rawMessages: const [_syntheticTelebirrCreditFromCbe],
          receivedAtUtc: DateTime.utc(2026, 5, 10, 8, 19, 0),
        );
        expect(second.controller.state.smsDrafts.length, 2);
        expect(
          second.controller.state.journalEntries.length,
          baselineEntryCount,
        );

        final pairs =
            FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
          drafts: second.controller.state.smsDrafts,
          accounts: second.controller.state.accounts,
        );
        expect(pairs.pairs.length, 1);
        await second.db.close();
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test(
        '11. Unmatched CBE debit stays awaiting counterpart during window and needsReview after',
        () {
      final accounts = _buildAccounts();
      final recvUtc = DateTime.utc(2026, 5, 10, 8, 16, 0);
      final cbe = FinanceSmsParsers.parseFinancialSmsMessage(
        _syntheticCbeDebitPrincipalHeadline,
        receivedAtUtc: recvUtc,
        accounts: accounts,
      ).draft!;

      final insideWindow = FinanceReconciliationHelper.classifyDraftIssues(
        draft: cbe,
        allDrafts: [cbe],
        accounts: accounts,
        nowUtc: recvUtc.add(const Duration(minutes: 5)),
      );
      expect(insideWindow.awaitingCounterpartMatch, isTrue);
      expect(insideWindow.severity, SmsDraftReviewSeverity.info);
      expect(cbe.status, SmsDraftStatus.needsReview);

      final afterWindow = FinanceReconciliationHelper.classifyDraftIssues(
        draft: cbe,
        allDrafts: [cbe],
        accounts: accounts,
        nowUtc: recvUtc.add(const Duration(minutes: 25)),
      );
      expect(afterWindow.awaitingCounterpartMatch, isFalse);
      expect(cbe.status, SmsDraftStatus.needsReview);
    });

    test(
        '12-16. Rejects amount mismatch, ambiguous multiples, duplicates, unconfirmed ownership, and estimated/inconsistent timestamps',
        () {
      final accounts = _buildAccounts();
      final t0 = DateTime.utc(2026, 5, 10, 8, 0, 0);

      // (12) Amount mismatch
      final cbe1000 = _makeDraft(
        id: 'cbe-1000',
        provider: SmsProvider.cbe,
        direction: SmsDirection.outgoing,
        principalCents: 100000,
        receivedAtUtc: t0,
        suggestedAccountId: 'acc-cbe',
      );
      final tb900 = _makeDraft(
        id: 'tb-900',
        provider: SmsProvider.telebirr,
        direction: SmsDirection.incoming,
        principalCents: 90000,
        transactionTimestampUtc: t0.add(const Duration(minutes: 1)),
        receivedAtUtc: t0.add(const Duration(minutes: 1)),
        counterpartyName: 'Commercial Bank of Ethiopia',
        suggestedAccountId: 'acc-telebirr',
        suggestedType: SmsSuggestedTransactionType.income,
      );
      expect(
        FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
          drafts: [cbe1000, tb900],
          accounts: accounts,
        ).pairs,
        isEmpty,
      );
      expect(
        FinanceReconciliationHelper.classifyDraftIssues(
          draft: cbe1000,
          allDrafts: [cbe1000, tb900],
          accounts: accounts,
        ).hasUncertainTransferCandidate,
        isTrue,
      );

      // (13) Multiple possible matches -> neither force-paired
      final tbA = _makeDraft(
        id: 'tb-a',
        provider: SmsProvider.telebirr,
        direction: SmsDirection.incoming,
        principalCents: 100000,
        transactionTimestampUtc: t0.add(const Duration(minutes: 2)),
        receivedAtUtc: t0.add(const Duration(minutes: 2)),
        counterpartyName: 'Commercial Bank of Ethiopia',
        suggestedAccountId: 'acc-telebirr',
        suggestedType: SmsSuggestedTransactionType.income,
      );
      final tbB = _makeDraft(
        id: 'tb-b',
        provider: SmsProvider.telebirr,
        direction: SmsDirection.incoming,
        principalCents: 100000,
        transactionTimestampUtc: t0.add(const Duration(minutes: 3)),
        receivedAtUtc: t0.add(const Duration(minutes: 3)),
        counterpartyName: 'Commercial Bank of Ethiopia',
        suggestedAccountId: 'acc-telebirr',
        suggestedType: SmsSuggestedTransactionType.income,
      );
      expect(
        FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
          drafts: [cbe1000, tbA, tbB],
          accounts: accounts,
        ).pairs,
        isEmpty,
      );
      expect(
        FinanceReconciliationHelper.classifyDraftIssues(
          draft: cbe1000,
          allDrafts: [cbe1000, tbA, tbB],
          accounts: accounts,
        ).hasUncertainTransferCandidate,
        isTrue,
      );

      // (14) Duplicate outgoing SMS -> stays ambiguous, no duplicate pair
      final cbeDup = _makeDraft(
        id: 'cbe-dup',
        provider: SmsProvider.cbe,
        direction: SmsDirection.outgoing,
        principalCents: 100000,
        receivedAtUtc: t0.add(const Duration(seconds: 5)),
        suggestedAccountId: 'acc-cbe',
      );
      expect(
        FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
          drafts: [cbe1000, cbeDup, tbA],
          accounts: accounts,
        ).pairs,
        isEmpty,
      );

      // (15) Unconfirmed account ownership (Telebirr mentions CBE, no linked account)
      final tbNoAccount = _makeDraft(
        id: 'tb-no-acc',
        provider: SmsProvider.telebirr,
        direction: SmsDirection.incoming,
        principalCents: 100000,
        transactionTimestampUtc: t0.add(const Duration(minutes: 1)),
        receivedAtUtc: t0.add(const Duration(minutes: 1)),
        counterpartyName: 'Commercial Bank of Ethiopia',
        suggestedAccountId: null,
        suggestedType: SmsSuggestedTransactionType.income,
      );
      expect(
        FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
          drafts: [cbe1000, tbNoAccount],
          accounts: accounts,
        ).pairs,
        isEmpty,
      );
      expect(
        FinanceReconciliationHelper.classifyDraftIssues(
          draft: cbe1000,
          allDrafts: [cbe1000, tbNoAccount],
          accounts: accounts,
        ).hasUncertainTransferCandidate,
        isTrue,
      );

      // (16) Historical / estimated-time import & inconsistent event/receipt lag
      final cbeEstimated = _makeDraft(
        id: 'cbe-est',
        provider: SmsProvider.cbe,
        direction: SmsDirection.outgoing,
        principalCents: 100000,
        receivedAtUtc: t0.add(const Duration(minutes: 1)),
        isDateEstimated: true,
        suggestedAccountId: 'acc-cbe',
      );
      expect(
        FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
          drafts: [cbeEstimated, tbA],
          accounts: accounts,
        ).pairs,
        isEmpty,
      );

      final tbLateReceipt = _makeDraft(
        id: 'tb-late',
        provider: SmsProvider.telebirr,
        direction: SmsDirection.incoming,
        principalCents: 100000,
        transactionTimestampUtc: t0.subtract(const Duration(hours: 2)),
        receivedAtUtc: t0.add(const Duration(minutes: 1)),
        counterpartyName: 'Commercial Bank of Ethiopia',
        suggestedAccountId: 'acc-telebirr',
        suggestedType: SmsSuggestedTransactionType.income,
      );
      expect(
        FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
          drafts: [cbe1000, tbLateReceipt],
          accounts: accounts,
        ).pairs,
        isEmpty,
      );
    });

    test(
        '17-20. Balanced double-entry accounting, no double count, no auto-approval, unified detail & provenance',
        () async {
      final fixture = await _createDbFixture();
      try {
        final baselineIds =
            fixture.controller.state.journalEntries.map((e) => e.id).toSet();

        // (19) Importing never auto-approves or posts
        await fixture.controller.importSmsMessages(
          rawMessages: const [
            _syntheticCbeDebitPrincipalHeadline,
            _syntheticTelebirrCreditFromCbe,
          ],
          receivedAtUtc: DateTime.utc(2026, 5, 10, 8, 16, 0),
        );
        expect(
          fixture.controller.state.journalEntries
              .where((e) => !baselineIds.contains(e.id)),
          isEmpty,
        );
        final cbe = fixture.controller.state.smsDrafts
            .firstWhere((d) => d.provider == SmsProvider.cbe);
        final tb = fixture.controller.state.smsDrafts
            .firstWhere((d) => d.provider == SmsProvider.telebirr);
        expect(cbe.status, SmsDraftStatus.needsReview);
        expect(tb.status, SmsDraftStatus.needsReview);

        // User explicitly approves matched transfer pair once
        final entry = await fixture.controller.approveSmsDraft(
          draftId: cbe.id,
          finalType: SmsSuggestedTransactionType.transfer,
          finalClassification: SmsApprovalClassification.transfer,
          accountId: 'acc-cbe',
          destinationAccountId: 'acc-telebirr',
          feeCategoryId: 'cat-fees',
          occurrenceDate: CalendarDate(year: 2026, month: 5, day: 10),
          description: 'CBE to Telebirr transfer',
        );
        expect(entry, isNotNull);
        expect(entry!.entryType, EntryType.transfer);

        // (17) Double-entry balances: CBE -1,012.00, Telebirr +1,000.00, Fee Expense +12.00, zero debt/party
        final entries = fixture.controller.state.journalEntries;
        final postings = fixture.controller.state.postings;
        final accounts = fixture.controller.state.accounts;
        final cbeAcc = accounts.firstWhere((a) => a.id == 'acc-cbe');
        final tbAcc = accounts.firstWhere((a) => a.id == 'acc-telebirr');
        expect(
          DoubleEntryEngine.calculateAccountBalance(
            account: cbeAcc,
            postings: postings,
            entries: entries,
          ),
          600000 - 101200,
        );
        expect(
          DoubleEntryEngine.calculateAccountBalance(
            account: tbAcc,
            postings: postings,
            entries: entries,
          ),
          50025 + 100000,
        );
        final entryPostings =
            postings.where((p) => p.entryId == entry.id).toList();
        final drSum = entryPostings
            .where((p) => p.direction == PostingDirection.debit)
            .fold<int>(0, (s, p) => s + p.amountCents);
        final crSum = entryPostings
            .where((p) => p.direction == PostingDirection.credit)
            .fold<int>(0, (s, p) => s + p.amountCents);
        expect(drSum, 101200);
        expect(crSum, 101200);
        expect(
          entryPostings
              .where((p) => p.accountId == SystemControlAccounts.expense)
              .single
              .amountCents,
          1200,
        );
        expect(fixture.controller.state.debts, isEmpty);

        // (18) No double counting; counterpart blocked from duplicate income/transfer posting
        final newEntries =
            entries.where((e) => !baselineIds.contains(e.id)).toList();
        expect(newEntries.length, 1);
        final refreshedTb =
            fixture.controller.state.smsDrafts.firstWhere((d) => d.id == tb.id);
        final dupGuard =
            FinanceReconciliationHelper.findMatchedApprovedTransferCounterpart(
          draft: refreshedTb,
          allDrafts: fixture.controller.state.smsDrafts,
          accounts: accounts,
          entries: entries,
          postings: postings,
        );
        expect(dupGuard, isNotNull);
        expect(dupGuard!.approvedEntryId, entry.id);

        await expectLater(
          () => fixture.repo.approveSmsDraft(
            draftId: tb.id,
            finalType: SmsSuggestedTransactionType.income,
            accountId: 'acc-telebirr',
            categoryId: 'cat-salary',
            occurrenceDate: CalendarDate(year: 2026, month: 5, day: 10),
            description: 'Duplicate income attempt',
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        // (20) Unified transaction detail & both raw SMS records preserved
        final refreshedCbe = fixture.controller.state.smsDrafts
            .firstWhere((d) => d.id == cbe.id);
        expect(refreshedCbe.rawSmsText, _syntheticCbeDebitPrincipalHeadline);
        expect(refreshedTb.rawSmsText, _syntheticTelebirrCreditFromCbe);
        final vm = UnifiedTransactionPresenter.presentEntry(
          entryId: entry.id,
          accounts: accounts,
          entries: entries,
          postings: postings,
          categories: fixture.controller.state.categories,
          smsDrafts: fixture.controller.state.smsDrafts,
        );
        expect(vm, isNotNull);
        expect(vm!.isSmsDerived, isTrue);
        expect(vm.feeCents, 1200);
        expect(vm.smsContext?.rawSmsText, _syntheticCbeDebitPrincipalHeadline);
      } finally {
        await fixture.db.close();
      }
    });
  });

  group('CBE debit-occurred & Telebirr ref-date-first transfer regression', () {
    const htmlEncodedCbeDebitOccurred =
        'Dear Sample User A debit transaction of ETB 500.00 has occurred on your account '
        '&#x31;********4321. Service charge of ETB 10.00 and VAT(15%) of ETB 1.50 and '
        'Disaster Recovery(5%) of 0.50 with total of ETB 512.00. '
        'Your current balance is ETB 6,567.52. Thanks for Banking with CBE.';

    const plainCbeDebitOccurred =
        'Dear Sample User A debit transaction of ETB 500.00 has occurred on your account '
        '1********4321. Service charge of ETB 10.00 and VAT(15%) of ETB 1.50 and '
        'Disaster Recovery(5%) of 0.50 with total of ETB 512.00. '
        'Your current balance is ETB 6,567.52. Thanks for Banking with CBE.';

    const multilineTelebirrRefDateFirst = 'Dear Sample,\n'
        'You have received ETB 500.00 by transaction number SYN4F394A8\n'
        'on 2026-12-31 14:16:54 from Commercial Bank of Ethiopia to your\n'
        'telebirr Account 251900000160 - Sample User.\n'
        'Your current balance is ETB 502.64.\n'
        'Thank you for using telebirr.\n'
        'Ethio telecom.';

    List<AccountModel> buildRegressionAccounts({
      String tbName = 'Telebirr 0160',
      bool includeSecondTb = false,
      String secondTbName = 'Telebirr 8888',
    }) {
      return <AccountModel>[
        AccountModel(
          id: 'acc-cbe-4321',
          name: 'CBE Savings 4321',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'ETB',
          openingBalanceCents: 707952,
          openingBalanceDate: '2026-12-01',
        ),
        AccountModel(
          id: 'acc-tb-0160',
          name: tbName,
          type: AccountType.asset,
          subType: AccountSubType.mobileMoney,
          currencyCode: 'ETB',
          openingBalanceCents: 264,
          openingBalanceDate: '2026-12-01',
        ),
        if (includeSecondTb)
          AccountModel(
            id: 'acc-tb-8888',
            name: secondTbName,
            type: AccountType.asset,
            subType: AccountSubType.mobileMoney,
            currencyCode: 'ETB',
            openingBalanceCents: 10000,
            openingBalanceDate: '2026-12-01',
          ),
      ];
    }

    test(
        'Parses HTML-encoded & plain CBE debit-occurred, fees, headline/fee basis, and awaiting window',
        () {
      final accounts = buildRegressionAccounts();
      final recvUtc = DateTime.utc(2026, 12, 31, 11, 16, 40);

      for (final raw in [htmlEncodedCbeDebitOccurred, plainCbeDebitOccurred]) {
        final outcome = FinanceSmsParsers.parseFinancialSmsMessage(
          raw,
          receivedAtUtc: recvUtc,
          accounts: accounts,
        );
        expect(outcome.isIgnoredNonTransactional, isFalse);
        final cbe = outcome.draft!;
        expect(cbe.provider, SmsProvider.cbe);
        expect(cbe.direction, SmsDirection.outgoing);
        expect(cbe.status, SmsDraftStatus.needsReview);
        expect(cbe.isNonLedgerNotice, isFalse);
        expect(cbe.principalCents, 50000);
        expect(cbe.serviceFeeCents, 1000);
        expect(cbe.vatCents, 150);
        expect(cbe.otherChargesCents, 50);
        expect(cbe.totalFeesCents, 1200);
        expect(cbe.totalAmountCents, 51200);
        expect(cbe.reportedBalanceCents, 656752);
        expect(cbe.hasAmountMismatch, isFalse);
        expect(cbe.accountHint, '****4321');
        expect(cbe.suggestedAccountId, 'acc-cbe-4321');
        expect(cbe.rawSmsText, raw);
        expect(
          FinanceSmsParsers.extractOutgoingSmsHeadlineCents(raw),
          50000,
        );
        expect(
          FinanceSmsParsers.classifySourceSmsFeeBasis(cbe),
          SmsFeeBasis.chargedOnTop,
        );

        final inside = FinanceReconciliationHelper.classifyDraftIssues(
          draft: cbe,
          allDrafts: [cbe],
          accounts: accounts,
          nowUtc: recvUtc.add(const Duration(minutes: 5)),
        );
        expect(inside.awaitingCounterpartMatch, isTrue);

        final outside = FinanceReconciliationHelper.classifyDraftIssues(
          draft: cbe,
          allDrafts: [cbe],
          accounts: accounts,
          nowUtc: recvUtc.add(const Duration(minutes: 20)),
        );
        expect(outside.awaitingCounterpartMatch, isFalse);
      }

      // Missing Disaster Recovery / VAT stay 0 and are never fabricated
      const missingComponents =
          'Dear Other User A debit transaction of 750.00 ETB occurred on your account '
          '1 **** 4321. Service charge of ETB 5.00. '
          'Your current balance is ETB 1,245.00. Thanks for Banking with CBE.';
      final partialDraft = FinanceSmsParsers.parseFinancialSmsMessage(
        missingComponents,
        receivedAtUtc: recvUtc,
        accounts: accounts,
      ).draft!;
      expect(partialDraft.status, SmsDraftStatus.needsReview);
      expect(partialDraft.principalCents, 75000);
      expect(partialDraft.serviceFeeCents, 500);
      expect(partialDraft.vatCents, 0);
      expect(partialDraft.otherChargesCents, 0);
      expect(partialDraft.accountHint, '****4321');
      expect(partialDraft.suggestedAccountId, 'acc-cbe-4321');
    });

    test(
        'Parses multiline Telebirr ref-date-first credit, extracts account hint, and waits for CBE counterpart',
        () {
      final accounts = buildRegressionAccounts();
      final recvUtc = DateTime.utc(2026, 12, 31, 11, 17, 0);

      final outcome = FinanceSmsParsers.parseFinancialSmsMessage(
        multilineTelebirrRefDateFirst,
        receivedAtUtc: recvUtc,
        accounts: accounts,
      );
      expect(outcome.isIgnoredNonTransactional, isFalse);
      final tb = outcome.draft!;
      expect(tb.provider, SmsProvider.telebirr);
      expect(tb.direction, SmsDirection.incoming);
      expect(tb.status, SmsDraftStatus.needsReview);
      expect(tb.isNonLedgerNotice, isFalse);
      expect(tb.principalCents, 50000);
      expect(tb.transactionReference, 'SYN4F394A8');
      expect(tb.transactionTimestampUtc, DateTime.utc(2026, 12, 31, 11, 16, 54));
      expect(tb.transactionDateIso, '2026-12-31');
      expect(tb.counterpartyName, 'Commercial Bank of Ethiopia');
      expect(tb.accountHint, '****0160');
      expect(tb.reportedBalanceCents, 50264);
      expect(tb.suggestedAccountId, 'acc-tb-0160');
      expect(tb.rawSmsText, multilineTelebirrRefDateFirst);

      final inside = FinanceReconciliationHelper.classifyDraftIssues(
        draft: tb,
        allDrafts: [tb],
        accounts: accounts,
        nowUtc: recvUtc.add(const Duration(minutes: 5)),
      );
      expect(inside.awaitingCounterpartMatch, isTrue);

      final outside = FinanceReconciliationHelper.classifyDraftIssues(
        draft: tb,
        allDrafts: [tb],
        accounts: accounts,
        nowUtc: recvUtc.add(const Duration(minutes: 20)),
      );
      expect(outside.awaitingCounterpartMatch, isFalse);
    });

    test(
        'Inbox scanner accepts both real-world structures with canonical, brand-fallback, and body-only senders',
        () {
      final accounts = buildRegressionAccounts();
      final recvUtc = DateTime.utc(2026, 12, 31, 11, 17, 0);

      for (final sender in ['CBE', 'BANKALERT', '']) {
        final outcome = FinanceSmsInboxScanner.evaluateInboxMessage(
          SmsInboxMessage(
            deviceMessageId: 'cbe-$sender',
            senderAddress: sender,
            body: htmlEncodedCbeDebitOccurred,
            receivedAtUtc: recvUtc,
          ),
          accounts: accounts,
        );
        expect(outcome.draft?.provider, SmsProvider.cbe);
        expect(outcome.draft?.status, SmsDraftStatus.needsReview);
        expect(outcome.draft?.isNonLedgerNotice, isFalse);
        expect(outcome.draft?.principalCents, 50000);
      }

      for (final sender in ['127', 'telebirr', 'WALLETINFO', '']) {
        final outcome = FinanceSmsInboxScanner.evaluateInboxMessage(
          SmsInboxMessage(
            deviceMessageId: 'tb-$sender',
            senderAddress: sender,
            body: multilineTelebirrRefDateFirst,
            receivedAtUtc: recvUtc,
          ),
          accounts: accounts,
        );
        expect(outcome.draft?.provider, SmsProvider.telebirr);
        expect(outcome.draft?.status, SmsDraftStatus.needsReview);
        expect(outcome.draft?.isNonLedgerNotice, isFalse);
        expect(outcome.draft?.principalCents, 50000);
      }
    });

    test(
        'Pairs both arrival orders, supports different synthetic identities, and enforces 15m window',
        () {
      final accounts = buildRegressionAccounts();
      final cbeRecv = DateTime.utc(2026, 12, 31, 11, 16, 40);
      final tbRecv = DateTime.utc(2026, 12, 31, 11, 17, 10);

      final cbe = FinanceSmsParsers.parseFinancialSmsMessage(
        htmlEncodedCbeDebitOccurred,
        receivedAtUtc: cbeRecv,
        accounts: accounts,
      ).draft!;
      final tb = FinanceSmsParsers.parseFinancialSmsMessage(
        multilineTelebirrRefDateFirst,
        receivedAtUtc: tbRecv,
        accounts: accounts,
      ).draft!;

      // CBE first, Telebirr second
      final forwardPartition =
          FinanceReconciliationHelper.partitionPendingSmsReviewItems(
        drafts: [cbe, tb],
        accounts: accounts,
      );
      expect(forwardPartition.matchedPairs.pairs.length, 1);
      expect(forwardPartition.needsReviewCount, 1);
      expect(forwardPartition.matchedPairs.pairs.single.primaryDraft.id, cbe.id);
      expect(
        forwardPartition.matchedPairs.pairs.single.counterpartDraft.id,
        tb.id,
      );

      // Telebirr first, CBE second
      final reversePartition =
          FinanceReconciliationHelper.partitionPendingSmsReviewItems(
        drafts: [tb, cbe],
        accounts: accounts,
      );
      expect(reversePartition.matchedPairs.pairs.length, 1);
      expect(reversePartition.needsReviewCount, 1);
      expect(reversePartition.matchedPairs.pairs.single.primaryDraft.id, cbe.id);
      expect(
        reversePartition.matchedPairs.pairs.single.counterpartDraft.id,
        tb.id,
      );

      // Completely different user, masked format, HTML entities, amounts, refs
      final altAccounts = <AccountModel>[
        AccountModel(
          id: 'alt-cbe',
          name: 'CBE Account 7766',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'ETB',
          openingBalanceCents: 300000,
          openingBalanceDate: '2026-12-01',
        ),
        AccountModel(
          id: 'alt-tb',
          name: 'Telebirr Personal 3344',
          type: AccountType.asset,
          subType: AccountSubType.mobileMoney,
          currencyCode: 'ETB',
          openingBalanceCents: 5000,
          openingBalanceDate: '2026-12-01',
        ),
      ];
      final altCbe = FinanceSmsParsers.parseFinancialSmsMessage(
        'Dear Alt Person A debit transaction of ETB 1,250.00&nbsp;has occurred on your account '
        '&#49;&#42;&#42;&#42;&#42;7766. Service charge of ETB 15.00 and VAT(15%) of ETB 2.25 '
        'with total of ETB 1,267.25. Your current balance is ETB 1,732.75. Thanks for Banking with CBE.',
        receivedAtUtc: DateTime.utc(2026, 12, 20, 6, 0, 0),
        accounts: altAccounts,
      ).draft!;
      final altTb = FinanceSmsParsers.parseFinancialSmsMessage(
        'Dear Alt,\nYou have received ETB 1,250.00 by transaction number ALT99XYZ12\n'
        'on 2026-12-20 09:01:00 from Commercial Bank of Ethiopia to your\n'
        'telebirr Account 251911223344 - Alt Person.\n'
        'Your current balance is ETB 1,300.00.\nThank you for using telebirr.',
        receivedAtUtc: DateTime.utc(2026, 12, 20, 6, 1, 5),
        accounts: altAccounts,
      ).draft!;
      final altPairs =
          FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
        drafts: [altTb, altCbe],
        accounts: altAccounts,
      );
      expect(altPairs.pairs.length, 1);
      expect(altPairs.pairs.single.sourceAccountId, 'alt-cbe');
      expect(altPairs.pairs.single.destinationAccountId, 'alt-tb');

      // Window boundaries (14m59s & 15m00s match; 15m01s does not)
      final t0 = DateTime.utc(2026, 12, 31, 11, 16, 54);
      for (final (delta, expectedMatch) in [
        (const Duration(minutes: 14, seconds: 59), true),
        (const Duration(minutes: 15), true),
        (const Duration(minutes: 15, seconds: 1), false),
      ]) {
        final wCbe = FinanceSmsParsers.parseFinancialSmsMessage(
          plainCbeDebitOccurred,
          receivedAtUtc: t0.add(delta),
          accounts: accounts,
        ).draft!;
        final wTb = FinanceSmsParsers.parseFinancialSmsMessage(
          multilineTelebirrRefDateFirst,
          receivedAtUtc: t0,
          accounts: accounts,
        ).draft!;
        final res =
            FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
          drafts: [wCbe, wTb],
          accounts: accounts,
        );
        expect(res.pairs.length, expectedMatch ? 1 : 0);
      }
    });

    test(
        'Enforces dynamic ownership verification: rejects conflicting digits, disambiguates multiple accounts, never force-pairs unverified/unrelated alerts',
        () {
      final recvUtc = DateTime.utc(2026, 12, 31, 11, 17, 0);
      final singleTbAccounts = buildRegressionAccounts(tbName: 'Telebirr 0160');
      const otherPersonTbSms = 'Dear Other,\n'
          'You have received ETB 500.00 by transaction number OTH4F394A8\n'
          'on 2026-12-31 14:16:54 from Commercial Bank of Ethiopia to your\n'
          'telebirr Account 251900009999 - Someone Else.\n'
          'Your current balance is ETB 502.64.\n'
          'Thank you for using telebirr.';

      // Conflicting destination digits against named Telebirr account
      final conflictNamed = FinanceSmsParsers.parseFinancialSmsMessage(
        otherPersonTbSms,
        receivedAtUtc: recvUtc,
        accounts: singleTbAccounts,
      ).draft!;
      expect(conflictNamed.suggestedAccountId, isNull);

      final cbe = FinanceSmsParsers.parseFinancialSmsMessage(
        htmlEncodedCbeDebitOccurred,
        receivedAtUtc: recvUtc,
        accounts: singleTbAccounts,
      ).draft!;
      expect(
        FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
          drafts: [cbe, conflictNamed],
          accounts: singleTbAccounts,
        ).pairs,
        isEmpty,
      );

      // Conflicting destination digits against single unnamed mobileMoney wallet
      final unnamedWalletAccounts =
          buildRegressionAccounts(tbName: 'My Wallet 0160');
      final conflictWallet = FinanceSmsParsers.parseFinancialSmsMessage(
        otherPersonTbSms,
        receivedAtUtc: recvUtc,
        accounts: unnamedWalletAccounts,
      ).draft!;
      expect(conflictWallet.suggestedAccountId, isNull);

      // Disambiguates multiple Telebirr accounts by extracted trailing digits
      final twoTbAccounts = buildRegressionAccounts(
        tbName: 'Telebirr 0160',
        includeSecondTb: true,
        secondTbName: 'Telebirr 8888',
      );
      final disambiguated = FinanceSmsParsers.parseFinancialSmsMessage(
        multilineTelebirrRefDateFirst,
        receivedAtUtc: recvUtc,
        accounts: twoTbAccounts,
      ).draft!;
      expect(disambiguated.suggestedAccountId, 'acc-tb-0160');

      // Two ambiguous Telebirr accounts with no digits -> null & no forced pair
      final ambiguousTbAccounts = buildRegressionAccounts(
        tbName: 'Telebirr Personal',
        includeSecondTb: true,
        secondTbName: 'Telebirr Business',
      );
      final ambiguousTb = FinanceSmsParsers.parseFinancialSmsMessage(
        multilineTelebirrRefDateFirst,
        receivedAtUtc: recvUtc,
        accounts: ambiguousTbAccounts,
      ).draft!;
      expect(ambiguousTb.suggestedAccountId, isNull);
      expect(
        FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
          drafts: [cbe, ambiguousTb],
          accounts: ambiguousTbAccounts,
        ).pairs,
        isEmpty,
      );
    });

    test(
        'Auto-upgrades stuck unrecognized rows across reopen, avoids duplicates, posts one balanced transfer with fee breakdown note, and blocks duplicate approval',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('daywell_repair_');
      final dbFile = File('${tempDir.path}/repair_test.sqlite');
      final cbeRecv = DateTime.utc(2026, 12, 31, 11, 16, 40);
      final tbRecv = DateTime.utc(2026, 12, 31, 11, 17, 10);

      try {
        final db1 = AppDatabase(NativeDatabase(dbFile));
        await db1.ensureInitialized();
        final repo1 = DriftFinanceRepository(db1);
        final ctrl1 = FinanceController(repository: repo1);
        await ctrl1.loadAll();
        await ctrl1.completeSetup(buildRegressionAccounts());
        await ctrl1.loadAll();

        // Seed previously-stuck unrecognized rows (simulating pre-repair state)
        await db1.into(db1.smsDraftsTable).insert(
              SmsDraftsTableCompanion.insert(
                id: 'stuck-cbe',
                provider: 'cbe',
                fingerprint: FinanceSmsParsers.computeSmsFingerprint(
                  htmlEncodedCbeDebitOccurred,
                ),
                status: const Value('unrecognized'),
                isNonLedgerNotice: const Value(true),
                principalCents: const Value(0),
                receivedAtUtc: cbeRecv,
                rawSmsText: htmlEncodedCbeDebitOccurred,
                createdAt: cbeRecv,
                updatedAt: cbeRecv,
              ),
            );
        await db1.into(db1.smsDraftsTable).insert(
              SmsDraftsTableCompanion.insert(
                id: 'stuck-tb',
                provider: 'telebirr',
                fingerprint: FinanceSmsParsers.computeSmsFingerprint(
                  multilineTelebirrRefDateFirst,
                ),
                status: const Value('unrecognized'),
                isNonLedgerNotice: const Value(true),
                principalCents: const Value(0),
                receivedAtUtc: tbRecv,
                rawSmsText: multilineTelebirrRefDateFirst,
                createdAt: tbRecv,
                updatedAt: tbRecv,
              ),
            );
        await db1.close();

        // Reopen DB: getSmsDrafts repairs both stuck rows without auto-posting
        final db2 = AppDatabase(NativeDatabase(dbFile));
        await db2.ensureInitialized();
        final repo2 = DriftFinanceRepository(db2);
        final ctrl2 = FinanceController(repository: repo2);
        await ctrl2.loadAll();
        final baselineIds =
            ctrl2.state.journalEntries.map((e) => e.id).toSet();

        expect(ctrl2.state.smsDrafts.length, 2);
        final repairedCbe =
            ctrl2.state.smsDrafts.firstWhere((d) => d.id == 'stuck-cbe');
        final repairedTb =
            ctrl2.state.smsDrafts.firstWhere((d) => d.id == 'stuck-tb');
        expect(repairedCbe.status, SmsDraftStatus.needsReview);
        expect(repairedCbe.isNonLedgerNotice, isFalse);
        expect(repairedCbe.principalCents, 50000);
        expect(repairedCbe.totalAmountCents, 51200);
        expect(repairedCbe.rawSmsText, htmlEncodedCbeDebitOccurred);
        expect(repairedTb.status, SmsDraftStatus.needsReview);
        expect(repairedTb.isNonLedgerNotice, isFalse);
        expect(repairedTb.principalCents, 50000);
        expect(repairedTb.transactionReference, 'SYN4F394A8');
        expect(repairedTb.suggestedAccountId, 'acc-tb-0160');
        expect(repairedTb.rawSmsText, multilineTelebirrRefDateFirst);

        // Re-importing identical SMS produces zero duplicates
        await ctrl2.importSmsMessages(
          rawMessages: const [
            htmlEncodedCbeDebitOccurred,
            multilineTelebirrRefDateFirst,
          ],
          receivedAtUtc: tbRecv,
        );
        expect(ctrl2.state.smsDrafts.length, 2);

        // Matched pair requires explicit approval (zero entries posted so far)
        expect(
          ctrl2.state.journalEntries.where((e) => !baselineIds.contains(e.id)),
          isEmpty,
        );
        final partition = ctrl2.state.pendingSmsReviewPartition;
        expect(partition.matchedPairs.pairs.length, 1);
        expect(partition.needsReviewCount, 1);

        // Explicitly approve unified transfer once
        final entry = await ctrl2.approveSmsDraft(
          draftId: repairedCbe.id,
          finalType: SmsSuggestedTransactionType.transfer,
          finalClassification: SmsApprovalClassification.transfer,
          accountId: 'acc-cbe-4321',
          destinationAccountId: 'acc-tb-0160',
          feeCategoryId: 'cat-fees',
          occurrenceDate: CalendarDate(year: 2026, month: 12, day: 31),
          description: 'CBE to Telebirr transfer',
        );
        expect(entry, isNotNull);
        expect(entry!.entryType, EntryType.transfer);

        final entryPostings = ctrl2.state.postings
            .where((p) => p.entryId == entry.id)
            .toList();
        final feePosting = entryPostings
            .where((p) => p.accountId == SystemControlAccounts.expense)
            .single;
        expect(feePosting.amountCents, 1200);
        expect(
          feePosting.note,
          contains(
            'Service fee: ETB 10.00, VAT: ETB 1.50, Disaster Recovery / Other: ETB 0.50',
          ),
        );
        expect(ctrl2.state.debts, isEmpty);

        // Post-approval duplicate guard blocks approving Telebirr leg as income
        await expectLater(
          () => repo2.approveSmsDraft(
            draftId: repairedTb.id,
            finalType: SmsSuggestedTransactionType.income,
            accountId: 'acc-tb-0160',
            categoryId: 'cat-salary',
            occurrenceDate: CalendarDate(year: 2026, month: 12, day: 31),
            description: 'Duplicate income attempt',
          ),
          throwsA(isA<DoubleEntryValidationError>()),
        );

        await db2.close();
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });
}
