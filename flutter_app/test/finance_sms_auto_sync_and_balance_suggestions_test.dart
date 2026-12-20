import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_management_app/application/finance/finance_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/finance_repository.dart';
import 'package:personal_management_app/domain/finance/finance_notification_engine.dart';
import 'package:personal_management_app/domain/finance/finance_reconciliation.dart';
import 'package:personal_management_app/ui/widgets/finance/finance_account_sheets.dart';

class _SyntheticSmsInboxService implements ISmsInboxService {
  DeviceSmsPermissionStatus permissionStatus;
  DeviceSmsPermissionStatus receivePermissionStatus =
      DeviceSmsPermissionStatus.denied;
  List<RawDeviceSmsMessage> messages;
  Object? readError;
  bool lockAcquired = true;
  int readCalls = 0;
  int requestPermissionCalls = 0;
  final List<DateTime?> requestedSinceUtc = <DateTime?>[];
  bool dailyScheduled = false;

  _SyntheticSmsInboxService({
    this.permissionStatus = DeviceSmsPermissionStatus.granted,
    List<RawDeviceSmsMessage>? messages,
  }) : messages = messages ?? <RawDeviceSmsMessage>[];

  @override
  Future<DeviceSmsPermissionStatus> getPermissionStatus() async =>
      permissionStatus;

  @override
  Future<DeviceSmsPermissionStatus> requestPermission() async {
    requestPermissionCalls++;
    return permissionStatus;
  }

  @override
  Future<DeviceSmsPermissionStatus> getReceivePermissionStatus() async =>
      receivePermissionStatus;

  @override
  Future<DeviceSmsPermissionStatus> requestReceivePermission() async =>
      receivePermissionStatus;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<List<RawDeviceSmsMessage>> readInboxMessages({
    DateTime? sinceUtc,
    int limit = 500,
  }) async {
    readCalls++;
    requestedSinceUtc.add(sinceUtc?.toUtc());
    if (readError != null) {
      throw readError!;
    }
    final filtered = sinceUtc == null
        ? List<RawDeviceSmsMessage>.from(messages)
        : messages
            .where((m) => !m.receivedAtUtc.isBefore(sinceUtc.toUtc()))
            .toList();
    filtered.sort((a, b) {
      final cmp = a.receivedAtUtc.compareTo(b.receivedAtUtc);
      return cmp != 0 ? cmp : a.deviceMessageId.compareTo(b.deviceMessageId);
    });
    if (filtered.length > limit) {
      return filtered.sublist(0, limit);
    }
    return filtered;
  }

  @override
  Future<void> scheduleDailyScan() async => dailyScheduled = true;

  @override
  Future<void> cancelDailyScan() async => dailyScheduled = false;

  @override
  Future<bool> isDailyScanScheduled() async => dailyScheduled;

  @override
  Future<bool> tryAcquireScanLock() async => lockAcquired;

  @override
  Future<void> releaseScanLock() async {}
}

String _cbeDebitSms({
  required String account,
  required String amount,
  required String fee,
  required String vat,
  required String total,
  required String balance,
  required String ref,
}) {
  return 'Dear Customer, your account $account has been debited with '
      'ETB $amount including service charge ETB $fee and VAT ETB $vat, '
      'total debited ETB $total. Your current balance is ETB $balance. '
      'https://apps.cbe.com.et:100/?id=$ref';
}

String _boaCreditSms({
  required String account,
  required String amount,
  required String sender,
  required String balance,
  required String ref,
}) {
  return 'Bank of Abyssinia: Your account $account was credited with '
      'ETB $amount by $sender. Your available balance is ETB $balance. '
      'https://cs.bankofabyssinia.com/slip/?trx=$ref';
}

String _telebirrReceivedSms({
  required String amount,
  required String from,
  required String dateTimeEat,
  required String ref,
  required String balance,
}) {
  return 'You have received ETB $amount from $from on $dateTimeEat. '
      'Your transaction number is $ref. '
      'Your current E-Money Account balance is ETB $balance.';
}

String _telebirrPaidSms({
  required String amount,
  required String to,
  required String dateTimeEat,
  required String fee,
  required String vat,
  required String total,
  required String ref,
  required String balance,
}) {
  return 'You have paid ETB $amount to $to on $dateTimeEat. '
      'Service fee: ETB $fee. VAT: ETB $vat. Total paid: ETB $total. '
      'Your transaction number is $ref. '
      'Your current E-Money Account balance is ETB $balance.';
}

void main() {
  group('Part A — Automatic SMS synchronization', () {
    late AppDatabase db;
    late DriftFinanceRepository repo;
    late DateTime nowUtc;
    late _SyntheticSmsInboxService smsService;
    late List<SmsSyncHealthEvaluation> healthEvents;
    late FinanceController controller;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized();
      repo = DriftFinanceRepository(db);
      nowUtc = DateTime.utc(2026, 12, 10, 8, 0, 0);
      smsService = _SyntheticSmsInboxService(
        permissionStatus: DeviceSmsPermissionStatus.granted,
      );
      healthEvents = <SmsSyncHealthEvaluation>[];
      controller = FinanceController(
        repository: repo,
        smsInboxService: smsService,
        nowUtcProvider: () => nowUtc,
        onSmsSyncHealthChanged: (health) async {
          healthEvents.add(health);
        },
      );
      await controller.loadAll();
    });

    tearDown(() async {
      controller.dispose();
      await db.close();
    });

    test(
      '1-3. Baseline is persisted on first init, survives reload, and never shifts forward on delayed permission grant',
      () async {
        smsService.permissionStatus = DeviceSmsPermissionStatus.notRequested;
        final initialBaseline = await controller.ensureSmsSyncBaseline();
        expect(initialBaseline, nowUtc);

        // Simulate app restart 14 days later before granting SMS permission
        nowUtc = nowUtc.add(const Duration(days: 14));
        final reloadedBaseline = await controller.ensureSmsSyncBaseline();
        expect(reloadedBaseline, initialBaseline);

        // Delayed grant on day 14 still reads from original day-0 baseline
        smsService.permissionStatus = DeviceSmsPermissionStatus.granted;
        smsService.messages.addAll([
          RawDeviceSmsMessage(
            deviceMessageId: 's1',
            senderAddress: 'CBE',
            body: _cbeDebitSms(
              account: '1****1111',
              amount: '100.00',
              fee: '1.00',
              vat: '0.15',
              total: '101.15',
              balance: '900.00',
              ref: 'FT001SYNTH01',
            ),
            receivedAtUtc: initialBaseline.add(const Duration(days: 2)),
          ),
          RawDeviceSmsMessage(
            deviceMessageId: 's2',
            senderAddress: 'CBE',
            body: _cbeDebitSms(
              account: '1****1111',
              amount: '50.00',
              fee: '0.50',
              vat: '0.08',
              total: '50.58',
              balance: '849.42',
              ref: 'FT001SYNTH02',
            ),
            receivedAtUtc: initialBaseline.add(const Duration(days: 13)),
          ),
        ]);

        final result = await controller.requestSmsPermissionAndScan();
        expect(result.executed, isTrue);
        expect(result.syncBaselineUtc, initialBaseline);
        expect(smsService.requestedSinceUtc.last, initialBaseline);
        expect(result.importedCount, 2);
        // Older message starts 2 days after baseline -> older history flagged
        expect(result.olderHistoryLimited, isTrue);
        // Never auto-posts transactions
        expect(
          controller.state.journalEntries
              .where((e) => e.entryType == EntryType.standard),
          isEmpty,
        );
      },
    );

    test(
      '4-6. Init/resume auto-sync runs incrementally with overlap, prevents concurrent scans, and deduplicates cleanly',
      () async {
        await controller.ensureSmsSyncBaseline();
        final t0 = nowUtc;
        smsService.messages.add(
          RawDeviceSmsMessage(
            deviceMessageId: 'm1',
            senderAddress: 'Telebirr',
            body: _telebirrReceivedSms(
              amount: '500.00',
              from: 'Synthetic Sender',
              dateTimeEat: '10/12/2026 11:00:00',
              ref: 'TB001SYNTH01',
              balance: '1,500.00',
            ),
            receivedAtUtc: t0,
          ),
        );

        final initRes = await controller.runLifecycleAutoSmsSyncIfNeeded(
          trigger: SmsScanTrigger.appInit,
        );
        expect(initRes.executed, isTrue);
        expect(initRes.importedCount, 1);

        // Rapid resume within cooldown skips scanning (no storm)
        nowUtc = t0.add(const Duration(seconds: 20));
        final rapidResume = await controller.runLifecycleAutoSmsSyncIfNeeded(
          trigger: SmsScanTrigger.appResume,
        );
        expect(rapidResume.skippedBecauseFresh, isTrue);

        // Resume after cooldown reads with 20m overlap, deduplicates m1, imports m2
        nowUtc = t0.add(const Duration(minutes: 5));
        smsService.messages.add(
          RawDeviceSmsMessage(
            deviceMessageId: 'm2',
            senderAddress: 'Telebirr',
            body: _telebirrPaidSms(
              amount: '200.00',
              to: 'Synthetic Shop',
              dateTimeEat: '10/12/2026 11:04:00',
              fee: '1.00',
              vat: '0.15',
              total: '201.15',
              ref: 'TB001SYNTH02',
              balance: '1,298.85',
            ),
            receivedAtUtc: nowUtc,
          ),
        );

        final resumeRes = await controller.runLifecycleAutoSmsSyncIfNeeded(
          trigger: SmsScanTrigger.appResume,
        );
        expect(resumeRes.executed, isTrue);
        expect(resumeRes.importedCount, 1);
        expect(resumeRes.duplicateCount, 1);
        expect(
          smsService.requestedSinceUtc.last,
          t0.subtract(FinanceSmsInboxScanner.defaultCheckpointOverlap),
        );

        // Native lock contention prevents concurrent scan
        smsService.lockAcquired = false;
        final lockedRes = await controller.scanSmsInboxNow();
        expect(lockedRes.skippedBecauseLocked, isTrue);
      },
    );

    test(
      '7-9. Denied permission does not prompt repeatedly; revoked permission is flagged and alerts once within cooldown',
      () async {
        smsService.permissionStatus = DeviceSmsPermissionStatus.denied;
        await controller.ensureSmsSyncBaseline();
        await repo.setSmsPermissionAsked(true);

        final denyRes = await controller.runLifecycleAutoSmsSyncIfNeeded(
          trigger: SmsScanTrigger.appInit,
        );
        expect(denyRes.skippedBecausePermission, isTrue);
        expect(denyRes.syncStatus, SmsSyncStatus.permissionDenied);
        expect(smsService.requestPermissionCalls, 0);

        // Grant once so permissionPreviouslyGranted = true
        smsService.permissionStatus = DeviceSmsPermissionStatus.granted;
        final grantedRes = await controller.runLifecycleAutoSmsSyncIfNeeded(
          trigger: SmsScanTrigger.appResume,
        );
        expect(grantedRes.executed, isTrue);

        // Revoke permission later
        nowUtc = nowUtc.add(const Duration(minutes: 10));
        smsService.permissionStatus = DeviceSmsPermissionStatus.denied;
        final revokedRes = await controller.runLifecycleAutoSmsSyncIfNeeded(
          trigger: SmsScanTrigger.appResume,
        );
        expect(revokedRes.skippedBecausePermission, isTrue);
        expect(revokedRes.syncStatus, SmsSyncStatus.permissionRevoked);
        expect(healthEvents.last.isPermissionRevoked, isTrue);
        expect(healthEvents.last.shouldNotify, isTrue);

        // Notification cooldown suppresses repeat alert within 24h
        final firstAlert = FinanceNotificationEngine.buildSyncHealthAlertSpec(
          health: healthEvents.last,
          nowUtc: nowUtc,
        );
        expect(firstAlert, isNotNull);
        final encoded = FinanceNotificationEngine.encodeLastSyncHealthAlert(
          reason: firstAlert!.reasonKey,
          sentAtUtc: nowUtc,
        );
        final secondAlert = FinanceNotificationEngine.buildSyncHealthAlertSpec(
          health: healthEvents.last,
          nowUtc: nowUtc.add(const Duration(hours: 2)),
          lastAlertJson: encoded,
        );
        expect(secondAlert, isNull);
      },
    );

    test(
      '10-12. Read failures never advance checkpoint; repeated failures alert; interrupted sync recovers cleanly',
      () async {
        final baseline = await controller.ensureSmsSyncBaseline();
        final priorCheckpoint = baseline.add(const Duration(minutes: 5));
        smsService.messages.add(
          RawDeviceSmsMessage(
            deviceMessageId: 'p1',
            senderAddress: 'BoA',
            body: _boaCreditSms(
              account: '2****2222',
              amount: '300.00',
              sender: 'Synthetic Employer',
              balance: '1,300.00',
              ref: 'BOA001SYNTH01',
            ),
            receivedAtUtc: priorCheckpoint,
          ),
        );
        final firstOk = await controller.scanSmsInboxNow();
        expect(firstOk.executed, isTrue);
        expect(firstOk.checkpointAfterUtc, priorCheckpoint);

        // Fail twice -> checkpoint & lastSuccess stay untouched, alert triggers on 2nd failure
        smsService.readError = StateError('synthetic read error');
        nowUtc = nowUtc.add(const Duration(minutes: 5));
        final fail1 = await controller.scanSmsInboxNow();
        expect(fail1.executed, isFalse);
        expect(fail1.checkpointAfterUtc, priorCheckpoint);

        nowUtc = nowUtc.add(const Duration(minutes: 5));
        final fail2 = await controller.scanSmsInboxNow();
        expect(fail2.executed, isFalse);
        expect(fail2.checkpointAfterUtc, priorCheckpoint);
        expect(healthEvents.last.shouldNotify, isTrue);
        expect(healthEvents.last.notificationReason, 'repeated_failure');

        // Simulate crash mid-scan -> recovery runs automatically ignoring cooldown
        smsService.readError = null;
        await repo.updateSmsSyncMetadata(
          scanInProgress: true,
          syncStatus: SmsSyncStatus.syncing,
        );
        nowUtc = nowUtc.add(const Duration(seconds: 5));
        final recovery = await controller.runLifecycleAutoSmsSyncIfNeeded(
          trigger: SmsScanTrigger.appInit,
        );
        expect(recovery.executed, isTrue);
        expect(recovery.recoveredFromInterruption, isTrue);
        expect(recovery.syncStatus, SmsSyncStatus.ok);
      },
    );

    test(
      '13-16. Pagination catches up >500 messages safely, preserves CBE-to-Telebirr matching, ignores non-financial noise, and handles stale checkpoint health',
      () async {
        final baseline = await controller.ensureSmsSyncBaseline();
        // 502 synthetic non-financial/CBE messages to trigger multi-batch pagination
        final bulk = List<RawDeviceSmsMessage>.generate(502, (i) {
          final ts = baseline.add(Duration(seconds: i + 1));
          if (i == 500) {
            return RawDeviceSmsMessage(
              deviceMessageId: 'cbe-xfer',
              senderAddress: 'CBE',
              body:
                  'You have successfully transferred ETB 1,000.00 from account 1****1111 to account 251900000001 (Telebirr). Service charge ETB 5.00. VAT ETB 0.75. Total debited ETB 1,005.75. Your current balance is ETB 4,000.00. https://apps.cbe.com.et:100/?id=FTXFER01',
              receivedAtUtc: ts,
            );
          }
          if (i == 501) {
            return RawDeviceSmsMessage(
              deviceMessageId: 'tb-xfer',
              senderAddress: 'Telebirr',
              body: _telebirrReceivedSms(
                amount: '1,000.00',
                from: 'Commercial Bank of Ethiopia',
                dateTimeEat: '10/12/2026 11:08:22',
                ref: 'TBXFER01',
                balance: '2,500.00',
              ),
              receivedAtUtc: ts,
            );
          }
          return RawDeviceSmsMessage(
            deviceMessageId: 'noise-$i',
            senderAddress: '+251911000000',
            body: 'Hello synthetic message $i',
            receivedAtUtc: ts,
          );
        });
        smsService.messages.addAll(bulk);

        final res = await controller.scanSmsInboxNow();
        expect(res.executed, isTrue);
        expect(res.scannedMessageCount, greaterThanOrEqualTo(502));
        expect(res.importedCount, 2);
        expect(res.hasMoreBacklog, isFalse);

        // Two-SMS CBE -> Telebirr transfer matching still works cleanly
        final cbeDraft = controller.state.smsDrafts
            .firstWhere((d) => d.provider == SmsProvider.cbe);
        final tbDraft = controller.state.smsDrafts
            .firstWhere((d) => d.provider == SmsProvider.telebirr);
        final pairResult =
            FinanceReconciliationHelper.buildMatchedPendingTransferPairs(
          drafts: controller.state.smsDrafts,
          accounts: <AccountModel>[
            AccountModel(
              id: 'acc-cbe',
              name: 'CBE 1111',
              type: AccountType.asset,
              subType: AccountSubType.bank,
              currencyCode: 'ETB',
            ),
            AccountModel(
              id: 'acc-tb',
              name: 'Telebirr',
              type: AccountType.asset,
              subType: AccountSubType.mobileMoney,
              currencyCode: 'ETB',
            ),
          ],
          editOverrides: <String, SmsDraftEditOverride>{
            cbeDraft.id: (
              finalType: SmsSuggestedTransactionType.transfer,
              accountId: 'acc-cbe',
              destinationAccountId: 'acc-tb',
            ),
            tbDraft.id: (
              finalType: SmsSuggestedTransactionType.transfer,
              accountId: 'acc-tb',
              destinationAccountId: null,
            ),
          },
        );
        expect(pairResult.pairs.length, 1);

        // Stale checkpoint (>48h) flags behind health status
        final staleEval = FinanceSmsInboxScanner.evaluateSyncHealth(
          isPermissionGranted: true,
          isPermissionUnavailable: false,
          checkpoint: SmsScanCheckpointState(
            lastSuccessUtc: nowUtc.subtract(const Duration(hours: 50)),
          ),
          nowUtc: nowUtc,
        );
        expect(staleEval.status, SmsSyncStatus.behind);
        expect(staleEval.shouldNotify, isTrue);
        expect(staleEval.notificationReason, 'stale_checkpoint');
      },
    );
  });

  group('Part B — Smart opening balance suggestions', () {
    final nowUtc = DateTime.utc(2026, 12, 18, 12, 0, 0);

    test(
      '1-6. Strict balance extraction rejects principal, fees, total debited, previous balance, limits, and missing balances',
      () {
        expect(
          FinanceSmsBalanceSuggester.extractReliableBalanceCents(
            _cbeDebitSms(
              account: '1****1234',
              amount: '500.00',
              fee: '5.00',
              vat: '0.75',
              total: '505.75',
              balance: '3,450.25',
              ref: 'FTBAL01',
            ),
          ),
          345025,
        );
        expect(
          FinanceSmsBalanceSuggester.extractReliableBalanceCents(
            _telebirrReceivedSms(
              amount: '1,200.00',
              from: 'Synthetic Sender',
              dateTimeEat: '18/12/2026 10:00:00',
              ref: 'TBBAL01',
              balance: '6,800.50',
            ),
          ),
          680050,
        );
        // Rejects previous balance & daily limit
        expect(
          FinanceSmsBalanceSuggester.extractReliableBalanceCents(
            'Previous balance was ETB 9,999.00. Daily limit is ETB 50,000.00.',
          ),
          isNull,
        );
        // Accepts explicit remaining/after-transaction balance while ignoring previous balance
        expect(
          FinanceSmsBalanceSuggester.extractReliableBalanceCents(
            'Previous balance: ETB 5,000.00. Total debited ETB 400.00. '
            'Balance after transaction is ETB 4,600.00.',
          ),
          460000,
        );
        // Never substitutes transaction amount when balance phrase is missing
        expect(
          FinanceSmsBalanceSuggester.extractReliableBalanceCents(
            'Your account 1****1234 was credited with ETB 750.00 by Synthetic.',
          ),
          isNull,
        );
        // Ambiguous conflicting balances inside one SMS -> null
        expect(
          FinanceSmsBalanceSuggester.extractReliableBalanceCents(
            'Current balance is ETB 1,000.00. Available balance is ETB 900.00.',
          ),
          isNull,
        );
      },
    );

    test(
      '7-12. Cash exclusion, unsupported bank exclusion, latest SMS selection, staleness, multi-account ambiguity, and digit matching',
      () {
        final rawMessages = <SmsInboxMessage>[
          SmsInboxMessage(
            deviceMessageId: 'cbe-old',
            senderAddress: 'CBE',
            body: _cbeDebitSms(
              account: '1****1111',
              amount: '100.00',
              fee: '1.00',
              vat: '0.15',
              total: '101.15',
              balance: '1,200.00',
              ref: 'FTCBEOLD',
            ),
            receivedAtUtc: DateTime.utc(2026, 11, 20, 8, 0, 0),
          ),
          SmsInboxMessage(
            deviceMessageId: 'cbe-new-1111',
            senderAddress: 'CBE',
            body: _cbeDebitSms(
              account: '1****1111',
              amount: '50.00',
              fee: '0.50',
              vat: '0.08',
              total: '50.58',
              balance: '2,400.00',
              ref: 'FTCBENEW1',
            ),
            receivedAtUtc: DateTime.utc(2026, 12, 17, 8, 0, 0),
          ),
          SmsInboxMessage(
            deviceMessageId: 'cbe-new-2222',
            senderAddress: 'CBE',
            body: _cbeDebitSms(
              account: '1****2222',
              amount: '25.00',
              fee: '0.25',
              vat: '0.04',
              total: '25.29',
              balance: '7,800.00',
              ref: 'FTCBENEW2',
            ),
            receivedAtUtc: DateTime.utc(2026, 12, 18, 8, 0, 0),
          ),
          SmsInboxMessage(
            deviceMessageId: 'boa-stale',
            senderAddress: 'BoA',
            body: _boaCreditSms(
              account: '3****3333',
              amount: '500.00',
              sender: 'Synthetic',
              balance: '1,900.00',
              ref: 'BOASTALE1',
            ),
            receivedAtUtc: DateTime.utc(2026, 11, 1, 8, 0, 0),
          ),
        ];

        // Cash MUST remain strictly manual
        final cashRes = FinanceSmsBalanceSuggester.suggestForNewAccount(
          accountName: 'Cash Wallet',
          accountSubType: AccountSubType.cash,
          existingAccounts: const <AccountModel>[],
          smsDrafts: const <FinanceSmsDraftModel>[],
          rawInboxMessages: rawMessages,
          nowUtc: nowUtc,
        );
        expect(cashRes.status, SmsOpeningBalanceSuggestionStatus.unavailable);
        expect(
          cashRes.reason,
          SmsBalanceSuggestionUnavailableReason.cashAccountManualOnly,
        );

        // Unsupported bank returns unavailable
        final otherBankRes = FinanceSmsBalanceSuggester.suggestForNewAccount(
          accountName: 'Other Bank',
          accountSubType: AccountSubType.bank,
          existingAccounts: const <AccountModel>[],
          smsDrafts: const <FinanceSmsDraftModel>[],
          rawInboxMessages: rawMessages,
          nowUtc: nowUtc,
        );
        expect(
          otherBankRes.reason,
          SmsBalanceSuggestionUnavailableReason.unsupportedProvider,
        );

        // Multiple CBE accounts without digits -> ambiguous (never combines or guesses)
        final ambigRes = FinanceSmsBalanceSuggester.suggestForNewAccount(
          accountName: 'CBE',
          accountSubType: AccountSubType.bank,
          existingAccounts: const <AccountModel>[],
          smsDrafts: const <FinanceSmsDraftModel>[],
          rawInboxMessages: rawMessages,
          nowUtc: nowUtc,
        );
        expect(ambigRes.status, SmsOpeningBalanceSuggestionStatus.ambiguous);
        expect(ambigRes.suggestion, isNull);

        // Digits select exact account and latest balance
        final matchedRes = FinanceSmsBalanceSuggester.suggestForNewAccount(
          accountName: 'CBE 1111',
          accountSubType: AccountSubType.bank,
          existingAccounts: const <AccountModel>[],
          smsDrafts: const <FinanceSmsDraftModel>[],
          rawInboxMessages: rawMessages,
          nowUtc: nowUtc,
        );
        expect(matchedRes.status, SmsOpeningBalanceSuggestionStatus.suggested);
        expect(matchedRes.suggestion!.suggestedBalanceCents, 240000);
        expect(matchedRes.suggestion!.associationConfirmed, isTrue);
        expect(matchedRes.suggestion!.isStale, isFalse);

        // Mismatched digits never fall back to another account
        final mismatchRes = FinanceSmsBalanceSuggester.suggestForNewAccount(
          accountName: 'CBE 9999',
          accountSubType: AccountSubType.bank,
          existingAccounts: const <AccountModel>[],
          smsDrafts: const <FinanceSmsDraftModel>[],
          rawInboxMessages: rawMessages,
          nowUtc: nowUtc,
        );
        expect(
          mismatchRes.reason,
          SmsBalanceSuggestionUnavailableReason.accountDigitsMismatch,
        );

        // Old BoA balance is flagged stale
        final staleBoa = FinanceSmsBalanceSuggester.suggestForNewAccount(
          accountName: 'Bank of Abyssinia',
          accountSubType: AccountSubType.bank,
          existingAccounts: const <AccountModel>[],
          smsDrafts: const <FinanceSmsDraftModel>[],
          rawInboxMessages: rawMessages,
          nowUtc: nowUtc,
        );
        expect(staleBoa.status, SmsOpeningBalanceSuggestionStatus.suggested);
        expect(staleBoa.suggestion!.isStale, isTrue);
      },
    );

    test(
      '13-15. Double-counting cut-off warning detects earlier drafts and existing-account ownership prevents net-worth double-count',
      () {
        final draftEarlier = FinanceSmsDraftModel(
          id: 'd-earlier',
          provider: SmsProvider.telebirr,
          fingerprint: 'fp-1',
          suggestedType: SmsSuggestedTransactionType.expense,
          direction: SmsDirection.outgoing,
          principalCents: 10000,
          receivedAtUtc: DateTime.utc(2026, 12, 16, 10, 0, 0),
          confidence: SmsParseConfidence.high,
          status: SmsDraftStatus.needsReview,
          rawSmsText: _telebirrPaidSms(
            amount: '100.00',
            to: 'Synthetic Shop',
            dateTimeEat: '16/12/2026 13:00:00',
            fee: '1.00',
            vat: '0.15',
            total: '101.15',
            ref: 'TBDC01',
            balance: '5,000.00',
          ),
        );
        final draftLatest = FinanceSmsDraftModel(
          id: 'd-latest',
          provider: SmsProvider.telebirr,
          fingerprint: 'fp-2',
          suggestedType: SmsSuggestedTransactionType.income,
          direction: SmsDirection.incoming,
          principalCents: 50000,
          receivedAtUtc: DateTime.utc(2026, 12, 18, 9, 0, 0),
          confidence: SmsParseConfidence.high,
          status: SmsDraftStatus.needsReview,
          rawSmsText: _telebirrReceivedSms(
            amount: '500.00',
            from: 'Synthetic Sender',
            dateTimeEat: '18/12/2026 12:00:00',
            ref: 'TBDC02',
            balance: '5,500.00',
          ),
        );

        final res = FinanceSmsBalanceSuggester.suggestForNewAccount(
          accountName: 'Telebirr',
          accountSubType: AccountSubType.mobileMoney,
          existingAccounts: const <AccountModel>[],
          smsDrafts: <FinanceSmsDraftModel>[draftEarlier, draftLatest],
          nowUtc: nowUtc,
        );
        expect(res.status, SmsOpeningBalanceSuggestionStatus.suggested);
        expect(res.suggestion!.suggestedBalanceCents, 550000);
        expect(
          res.suggestion!.doubleCountingRisk,
          SmsOpeningBalanceDoubleCountingRisk.earlierSmsDraftsExist,
        );
        expect(res.suggestion!.earlierDraftCount, 2);

        // Existing account with digits excludes already-tracked balance
        final cbeExisting = AccountModel(
          id: 'acc-cbe-1111',
          name: 'CBE 1111',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'ETB',
          openingBalanceCents: 100000,
        );
        final blockedRes = FinanceSmsBalanceSuggester.suggestForNewAccount(
          accountName: 'CBE Savings',
          accountSubType: AccountSubType.bank,
          existingAccounts: <AccountModel>[cbeExisting],
          smsDrafts: const <FinanceSmsDraftModel>[],
          rawInboxMessages: <SmsInboxMessage>[
            SmsInboxMessage(
              deviceMessageId: 'cbe-1111',
              senderAddress: 'CBE',
              body: _cbeDebitSms(
                account: '1****1111',
                amount: '50.00',
                fee: '0.50',
                vat: '0.08',
                total: '50.58',
                balance: '900.00',
                ref: 'FTCBECLAIM1',
              ),
              receivedAtUtc: nowUtc.subtract(const Duration(hours: 2)),
            ),
          ],
          nowUtc: nowUtc,
        );
        expect(
          blockedRes.reason,
          SmsBalanceSuggestionUnavailableReason.alreadyTrackedByExistingAccount,
        );
      },
    );

    testWidgets(
      '16. FinanceSmsBalanceSuggestionCard renders source details, applies only on tap, and allows manual dismissal',
      (WidgetTester tester) async {
        SmsOpeningBalanceSuggestion? applied;
        var dismissed = false;

        final result = SmsOpeningBalanceSuggestionResult.suggested(
          SmsOpeningBalanceSuggestion(
            suggestedBalanceCents: 345025,
            provider: SmsProvider.cbe,
            balanceTimestampUtc: DateTime.utc(2026, 12, 18, 9, 0, 0),
            suggestedOpeningDate: CalendarDate(year: 2026, month: 12, day: 18),
            maskedAccountHint: '1****1234',
            associationConfirmed: true,
            isStale: false,
            doubleCountingRisk: SmsOpeningBalanceDoubleCountingRisk.none,
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: FinanceThemeScope(
              child: Scaffold(
                body: FinanceSmsBalanceSuggestionCard(
                  result: result,
                  onUseSuggestion: (s) => applied = s,
                  onDismiss: () => dismissed = true,
                ),
              ),
            ),
          ),
        );

        expect(find.text('Suggested from CBE SMS'), findsOneWidget);
        expect(find.textContaining('3,450.25'), findsOneWidget);
        expect(applied, isNull);

        await tester.tap(find.byKey(const Key('finance_use_sms_balance_btn')));
        expect(applied?.suggestedBalanceCents, 345025);

        await tester.tap(
          find.byKey(const Key('finance_dismiss_sms_balance_btn')),
        );
        expect(dismissed, isTrue);
      },
    );
  });
}
