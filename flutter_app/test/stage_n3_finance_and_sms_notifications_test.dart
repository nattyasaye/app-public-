import 'package:drift/native.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/app_settings_policy.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_models.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/domain/finance/finance_notification_engine.dart';
import 'package:personal_management_app/domain/finance/finance_sms_models.dart';
import 'package:personal_management_app/domain/notifications/notification_models.dart';
import 'package:personal_management_app/domain/notifications/notification_policy_engine.dart';
import 'package:personal_management_app/services/notifications/local_notification_service.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:timezone/timezone.dart' as tz;

import 'support/sqlite_test_helper.dart';

typedef _DateInterp = UILocalNotificationDateInterpretation;

class _FakeOsAlarmStore {
  final Map<int, PendingNotificationRequest> pending =
      <int, PendingNotificationRequest>{};
  final List<
      ({
        int id,
        String title,
        String body,
        tz.TZDateTime scheduledDate,
        NotificationDetails notificationDetails,
        String? payload,
      })> zonedCalls = [];
  final List<
      ({
        int id,
        String title,
        String body,
        NotificationDetails notificationDetails,
        String? payload,
      })> showCalls = [];
  final List<int> cancelledIds = <int>[];

  LocalNotificationService buildService({
    required DateTime Function() nowUtcProvider,
    required NotificationPermissionDiagnostics Function() diagnosticsBuilder,
  }) {
    return LocalNotificationService(
      nowUtcProvider: nowUtcProvider,
      diagnosticsOverride: () async => diagnosticsBuilder(),
      requestPermissionOverride: () async => diagnosticsBuilder(),
      pendingRequestsOverride: () async =>
          pending.values.toList(growable: false),
      zonedScheduleOverride: ({
        required int id,
        required String title,
        required String body,
        required tz.TZDateTime scheduledDate,
        required NotificationDetails notificationDetails,
        required AndroidScheduleMode androidScheduleMode,
        required _DateInterp uiLocalNotificationDateInterpretation,
        String? payload,
      }) async {
        zonedCalls.add((
          id: id,
          title: title,
          body: body,
          scheduledDate: scheduledDate,
          notificationDetails: notificationDetails,
          payload: payload,
        ));
        pending[id] = PendingNotificationRequest(id, title, body, payload);
      },
      showOverride: ({
        required int id,
        required String title,
        required String body,
        required NotificationDetails notificationDetails,
        String? payload,
      }) async {
        showCalls.add((
          id: id,
          title: title,
          body: body,
          notificationDetails: notificationDetails,
          payload: payload,
        ));
      },
      cancelOverride: (int id) async {
        cancelledIds.add(id);
        pending.remove(id);
      },
      cancelAllOverride: () async {
        pending.clear();
      },
    );
  }
}

class _FakeSmsInboxService implements ISmsInboxService {
  DeviceSmsPermissionStatus readPermission = DeviceSmsPermissionStatus.granted;
  DeviceSmsPermissionStatus receivePermission =
      DeviceSmsPermissionStatus.granted;
  List<RawDeviceSmsMessage> inboxMessages = const <RawDeviceSmsMessage>[];
  bool throwOnRead = false;

  @override
  Future<DeviceSmsPermissionStatus> getPermissionStatus() async =>
      readPermission;

  @override
  Future<DeviceSmsPermissionStatus> requestPermission() async => readPermission;

  @override
  Future<DeviceSmsPermissionStatus> getReceivePermissionStatus() async =>
      receivePermission;

  @override
  Future<DeviceSmsPermissionStatus> requestReceivePermission() async =>
      receivePermission;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<List<RawDeviceSmsMessage>> readInboxMessages({
    DateTime? sinceUtc,
    int limit = 500,
  }) async {
    if (throwOnRead) {
      throw StateError('Simulated inbox read failure');
    }
    return inboxMessages;
  }

  @override
  Future<void> scheduleDailyScan() async {}

  @override
  Future<void> cancelDailyScan() async {}

  @override
  Future<bool> isDailyScanScheduled() async => true;

  @override
  Future<bool> tryAcquireScanLock() async => true;

  @override
  Future<void> releaseScanLock() async {}
}

void main() {
  configureSqliteForHostTests();

  const enabledDiag = NotificationPermissionDiagnostics(
    sdkInt: 34,
    areNotificationsEnabled: true,
    postNotificationsGranted: true,
    requestedBefore: true,
    shouldShowRationale: false,
  );

  const deniedDiag = NotificationPermissionDiagnostics(
    sdkInt: 34,
    areNotificationsEnabled: false,
    postNotificationsGranted: false,
    requestedBefore: true,
    shouldShowRationale: true,
  );

  final sampleCbeSms1 = RawDeviceSmsMessage(
    deviceMessageId: '101',
    senderAddress: 'CBE',
    body:
        'Your account 100012345678 was debited with ETB 150.00. Current balance is ETB 19,850.00. https://apps.cbe.com.et:100/?id=FT26341A1',
    receivedAtUtc: DateTime.utc(2026, 12, 7, 7, 0),
  );

  final sampleCbeSms2 = RawDeviceSmsMessage(
    deviceMessageId: '102',
    senderAddress: 'CBE',
    body:
        'Your account 100012345678 was credited with ETB 750.00 by Hanna Tesfaye. Available Balance: ETB 20,750.00. https://apps.cbe.com.et:100/?id=FT26341A2',
    receivedAtUtc: DateTime.utc(2026, 12, 7, 7, 5),
  );

  final sampleTelebirrSms = RawDeviceSmsMessage(
    deviceMessageId: '103',
    senderAddress: 'Telebirr',
    body:
        'You have paid ETB 200.00 to Cafe Kaldi (251911223344) on 07/12/2026 10:10:00. Your transaction number is TB26341T3. Your current E-Money Account balance is ETB 800.00.',
    receivedAtUtc: DateTime.utc(2026, 12, 7, 7, 10),
  );

  final sampleOtpNotice = RawDeviceSmsMessage(
    deviceMessageId: '104',
    senderAddress: 'Telebirr',
    body:
        'Telebirr: Your One Time Password OTP is 654321. Do not share your OTP.',
    receivedAtUtc: DateTime.utc(2026, 12, 7, 7, 12),
  );

  final sampleUnrecognizedSms = RawDeviceSmsMessage(
    deviceMessageId: '105',
    senderAddress: 'BOA',
    body: 'BOA maintenance notice tonight from 11pm to 2am.',
    receivedAtUtc: DateTime.utc(2026, 12, 7, 7, 14),
  );

  Future<void> completeBasicFinanceSetup(AppStateManager state) async {
    await state.financeController.completeSetup(<AccountModel>[
      AccountModel(
        id: 'acc-cbe-1',
        name: 'CBE Checking 5678',
        type: AccountType.asset,
        subType: AccountSubType.bank,
        currencyCode: 'ETB',
        openingBalanceCents: 2000000,
        openingBalanceDate: '2026-12-01',
      ),
    ]);
  }

  group('N3 — Pure Domain FinanceNotificationEngine', () {
    test('defaults to 20:00 Africa/Addis_Ababa and respects custom user times',
        () {
      const defaultPrefs = NotificationPreferences();
      expect(defaultPrefs.financeReminderTime, '20:00');
      expect(
        NotificationPreferences.financeReminderTimeZone,
        'Africa/Addis_Ababa',
      );

      final morningNowUtc = DateTime.utc(2026, 12, 7, 6, 0); // 09:00 EAT
      final specs = FinanceNotificationEngine.buildDailyReminderSpecs(
        preferences: defaultPrefs,
        closeStatusByDateIso: const <String, String>{},
        nowUtc: morningNowUtc,
      );
      expect(specs.length, FinanceNotificationEngine.dailyReminderWindowCount);
      expect(specs.first.notificationKey, 'fin-daily-close-2026-12-07');
      // 20:00 EAT == 17:00 UTC
      expect(specs.first.triggerUtc, DateTime.utc(2026, 12, 7, 17, 0));
      expect(specs.first.payload, 'finance:daily_close');

      final customPrefs = defaultPrefs.copyWith(financeReminderTime: '18:30');
      final customSpecs = FinanceNotificationEngine.buildDailyReminderSpecs(
        preferences: customPrefs,
        closeStatusByDateIso: const <String, String>{},
        nowUtc: morningNowUtc,
      );
      // 18:30 EAT == 15:30 UTC
      expect(customSpecs.first.triggerUtc, DateTime.utc(2026, 12, 7, 15, 30));
    });

    test(
        'suppresses closed_with_transactions, closed_no_transactions, and closed while allowing open and needs_reconfirmation',
        () {
      final nowUtc = DateTime.utc(2026, 12, 7, 12, 0); // 15:00 EAT
      const prefs = NotificationPreferences();

      for (final completedStatus in const <String>[
        DailyRhythmFinanceCloseStatuses.closedWithTransactions,
        DailyRhythmFinanceCloseStatuses.closedNoTransactions,
        'closed',
      ]) {
        final specs = FinanceNotificationEngine.buildDailyReminderSpecs(
          preferences: prefs,
          closeStatusByDateIso: <String, String>{'2026-12-07': completedStatus},
          nowUtc: nowUtc,
        );
        expect(
          specs.any((s) => s.date.toIsoString() == '2026-12-07'),
          isFalse,
          reason: '$completedStatus must suppress today reminder',
        );
        expect(specs.first.date.toIsoString(), '2026-12-08');
      }

      for (final incompleteStatus in const <String>[
        DailyRhythmFinanceCloseStatuses.open,
        DailyRhythmFinanceCloseStatuses.needsReconfirmation,
      ]) {
        final specs = FinanceNotificationEngine.buildDailyReminderSpecs(
          preferences: prefs,
          closeStatusByDateIso: <String, String>{
            '2026-12-07': incompleteStatus,
          },
          nowUtc: nowUtc,
        );
        expect(
          specs.first.date.toIsoString(),
          '2026-12-07',
          reason: '$incompleteStatus must permit today reminder',
        );
      }
    });

    test('skips past reminder times and schedules next day with zero catch-up',
        () {
      // 20:15 EAT on Dec 7 (17:15 UTC) — after 20:00 EAT default
      final lateNowUtc = DateTime.utc(2026, 12, 7, 17, 15);
      final specs = FinanceNotificationEngine.buildDailyReminderSpecs(
        preferences: const NotificationPreferences(),
        closeStatusByDateIso: const <String, String>{},
        nowUtc: lateNowUtc,
      );
      expect(specs.first.date.toIsoString(), '2026-12-08');
      expect(specs.every((s) => s.triggerUtc.isAfter(lateNowUtc)), isTrue);
    });

    test('device_sms_notified_draft_ids_v1 is excluded from canonical backups',
        () {
      expect(
        AppSettingsBackupPolicy.isExcludedFromAppSettingsArray(
          FinanceNotificationEngine.notifiedDraftMarkersSettingsKey,
        ),
        isTrue,
      );
    });

    test(
        'tap payloads parse cleanly to Finance daily_close and SMS drafts routes',
        () {
      final financeRoute = NotificationPolicyEngine.parseTapPayload(
        FinanceNotificationEngine.dailyReminderPayload,
      );
      expect(financeRoute, isNotNull);
      expect(financeRoute!.category, NotificationCategory.finance);
      expect(financeRoute.targetId, 'daily_close');

      final smsRoute = NotificationPolicyEngine.parseTapPayload(
        FinanceNotificationEngine.smsDraftAlertPayload,
      );
      expect(smsRoute, isNotNull);
      expect(smsRoute!.category, NotificationCategory.smsDrafts);
    });
  });

  group('N3 — Daily Finance Reminder Lifecycle & Stale Cancellation', () {
    test(
        'arms rolling window after setup, cancels today immediately when closed (closed_no_transactions / closed_with_transactions), honors custom time, quiet hours, permission denial, and category disable',
        () async {
      final nowUtc = DateTime.utc(2026, 12, 7, 12, 0); // 15:00 EAT
      var currentDiag = enabledDiag;
      final osStore = _FakeOsAlarmStore();
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized();
      // Isolate Finance daily reminder OS count from N5 rolling Daily Rhythm window.
      await db.writeAppSetting(
        NotificationPreferences.settingsKey,
        const NotificationPreferences(dailyRhythmEnabled: false).toJsonString(),
      );

      final service = osStore.buildService(
        nowUtcProvider: () => nowUtc,
        diagnosticsBuilder: () => currentDiag,
      );
      final state = AppStateManager(
        db: db,
        notificationService: service,
        nowUtcProvider: () => nowUtc,
      );
      await state.initialize();
      addTearDown(() async {
        await state.disposeAsync();
      });

      // Before Finance setup is completed, no daily close reminders nag the user.
      expect(osStore.pending.isEmpty, isTrue);

      // Complete Finance setup -> 7-day rolling window arms at 20:00 EAT.
      await completeBasicFinanceSetup(state);
      await state.syncFinanceDailyReminder();
      expect(
        osStore.pending.length,
        FinanceNotificationEngine.dailyReminderWindowCount,
      );
      final todayKey = FinanceNotificationEngine.dailyReminderKeyForDate(
        CalendarDate(year: 2026, month: 12, day: 7),
      );
      final tomorrowKey = FinanceNotificationEngine.dailyReminderKeyForDate(
        CalendarDate(year: 2026, month: 12, day: 8),
      );
      final todayPid =
          LocalNotificationService.deterministicNotificationId(todayKey);
      final tomorrowPid =
          LocalNotificationService.deterministicNotificationId(tomorrowKey);
      expect(osStore.pending.containsKey(todayPid), isTrue);
      expect(osStore.pending.containsKey(tomorrowPid), isTrue);
      expect(
        osStore.zonedCalls.first.notificationDetails.android?.channelId,
        NotificationChannelCatalog.financeChannelId,
      );
      expect(osStore.zonedCalls.first.scheduledDate.hour, 20);
      expect(osStore.zonedCalls.first.scheduledDate.minute, 0);

      // Repeated reconciliation does not duplicate OS calls.
      final callsBefore = osStore.zonedCalls.length;
      await state.syncFinanceDailyReminder();
      expect(osStore.zonedCalls.length, callsBefore);

      // Update configured reminder time -> 19:15 EAT respected.
      await state.notificationsController.setFinanceReminderTime('19:15');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(osStore.zonedCalls.last.scheduledDate.hour, 19);
      expect(osStore.zonedCalls.last.scheduledDate.minute, 15);

      // Complete today's daily close (closed_no_transactions) BEFORE 19:15 EAT ->
      // today's pending OS alarm is cancelled immediately to prevent stale delivery!
      final closeRes = await state.dailyRhythmController.confirmFinanceClose(
        dateIso: '2026-12-07',
        entries: state.financeController.state.journalEntries,
        todayInstant: nowUtc,
      );
      expect(closeRes.applied, isTrue);
      expect(
        closeRes.record.financeCloseStatus,
        DailyRhythmFinanceCloseStatuses.closedNoTransactions,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(osStore.pending.containsKey(todayPid), isFalse);
      expect(osStore.pending.containsKey(tomorrowPid), isTrue);
      expect(
        osStore.pending.length,
        FinanceNotificationEngine.dailyReminderWindowCount - 1,
      );

      // Enable quiet hours overlapping 19:15 EAT (19:00-07:00) -> suppressed, zero catch-up!
      await state.notificationsController.setQuietHours(
        enabled: true,
        startTime: '19:00',
        endTime: '07:00',
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(osStore.pending.isEmpty, isTrue);

      // Disable quiet hours -> remaining 6 open days re-arm cleanly (today stays closed!).
      await state.notificationsController.setQuietHours(enabled: false);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(osStore.pending.containsKey(todayPid), isFalse);
      expect(
        osStore.pending.length,
        FinanceNotificationEngine.dailyReminderWindowCount - 1,
      );

      // Disable Finance category -> all pending reminders cancelled immediately.
      await state.notificationsController.setCategoryEnabled(
        NotificationCategory.finance,
        false,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(osStore.pending.isEmpty, isTrue);

      // Re-enable Finance category -> re-arms remaining 6 open days.
      await state.notificationsController.setCategoryEnabled(
        NotificationCategory.finance,
        true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        osStore.pending.length,
        FinanceNotificationEngine.dailyReminderWindowCount - 1,
      );

      // Revoke Android permission -> pending alarms cancelled safely, preference kept.
      currentDiag = deniedDiag;
      await state.notificationsController.refreshPermissionStatus();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(osStore.pending.isEmpty, isTrue);
      expect(state.notificationsController.preferences.financeEnabled, isTrue);
      expect(
        state.notificationsController.preferences.financeReminderTime,
        '19:15',
      );
    });
  });

  group('N3 — SMS Draft Notifications (Privacy, Grouping, Dedup & Safety)', () {
    test(
        'notifies once for single draft with privacy-safe copy, groups multiple drafts, ignores OTP/unrecognized/duplicates/edits, never auto-posts, and honors SMS_RECEIVED + WorkManager dedup',
        () async {
      final nowUtc = DateTime.utc(2026, 12, 7, 8, 0); // 11:00 EAT
      final osStore = _FakeOsAlarmStore();
      final smsService = _FakeSmsInboxService();
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized();

      final notifService = osStore.buildService(
        nowUtcProvider: () => nowUtc,
        diagnosticsBuilder: () => enabledDiag,
      );
      final state = AppStateManager(
        db: db,
        notificationService: notifService,
        smsInboxService: smsService,
        nowUtcProvider: () => nowUtc,
      );
      await state.initialize();
      addTearDown(() async {
        await state.disposeAsync();
      });
      await completeBasicFinanceSetup(state);
      final initialEntryCount =
          state.financeController.state.journalEntries.length;

      // 1. Incoming SMS_RECEIVED for 1 eligible CBE draft -> 1 privacy-safe alert.
      final res1 = await state.financeController.processIncomingSmsEvent(
        message: sampleCbeSms1,
      );
      expect(res1.executed, isTrue);
      expect(res1.importedCount, 1);
      expect(osStore.showCalls.length, 1);
      final alert1 = osStore.showCalls.single;
      expect(alert1.title, 'New Finance SMS draft');
      expect(alert1.body, 'A new Finance SMS draft is ready for review.');
      expect(alert1.payload, 'sms_drafts');
      expect(
        alert1.notificationDetails.android?.channelId,
        NotificationChannelCatalog.smsDraftsChannelId,
      );
      // Privacy assertions: zero raw text, account number, ref, or amount!
      final combined1 = '${alert1.title} ${alert1.body}';
      expect(combined1.contains('100012345678'), isFalse);
      expect(combined1.contains('150.00'), isFalse);
      expect(combined1.contains('19,850'), isFalse);
      expect(combined1.contains('FT26341A1'), isFalse);
      expect(combined1.contains('ETB'), isFalse);

      // 2. WorkManager / inbox scan sees the SAME SMS -> duplicate, ZERO new alert!
      smsService.inboxMessages = <RawDeviceSmsMessage>[sampleCbeSms1];
      final resDup = await state.financeController.scanSmsInboxNow();
      expect(resDup.duplicateCount, greaterThanOrEqualTo(1));
      expect(osStore.showCalls.length, 1);

      // 3. OTP ignored notice + unrecognized notice -> ZERO new alert!
      smsService.inboxMessages = <RawDeviceSmsMessage>[
        sampleOtpNotice,
        sampleUnrecognizedSms,
      ];
      await state.financeController.scanSmsInboxNow();
      expect(osStore.showCalls.length, 1);

      // 4. Editing/reopening an existing draft -> ZERO new alert!
      final existingDraft = state.financeController.state.smsDrafts
          .firstWhere((d) => d.status == SmsDraftStatus.needsReview);
      await state.financeController.updateSmsDraftReview(
        draftId: existingDraft.id,
        reviewedDescription: 'Lunch at office',
      );
      expect(osStore.showCalls.length, 1);

      // 5. Batch of 2 brand-new eligible drafts (CBE + Telebirr) -> 1 grouped alert!
      smsService.inboxMessages = <RawDeviceSmsMessage>[
        sampleCbeSms2,
        sampleTelebirrSms,
      ];
      final resBatch = await state.financeController.scanSmsInboxNow();
      expect(resBatch.importedCount, 2);
      expect(osStore.showCalls.length, 2);
      final alert2 = osStore.showCalls.last;
      expect(alert2.id, alert1.id); // Same grouped notification ID!
      expect(alert2.body, '2 new Finance SMS drafts are ready for review.');
      expect(alert2.body.contains('Hanna'), isFalse);
      expect(alert2.body.contains('Cafe Kaldi'), isFalse);
      expect(alert2.body.contains('750'), isFalse);
      expect(alert2.body.contains('200'), isFalse);

      // 6. Later scan containing already-existing drafts -> ZERO new alert!
      await state.financeController.scanSmsInboxNow();
      expect(osStore.showCalls.length, 2);

      // 7. Persistence/read failure -> ZERO new alert!
      smsService.throwOnRead = true;
      final resFail = await state.financeController.scanSmsInboxNow();
      expect(resFail.executed, isFalse);
      expect(osStore.showCalls.length, 2);
      smsService.throwOnRead = false;

      // 8. Notification dispatch & tap NEVER approve or post any transaction!
      notifService.simulateNotificationTapForTesting('sms_drafts');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        state.notificationsController.pendingTapRoute?.category,
        NotificationCategory.smsDrafts,
      );
      expect(
        state.financeController.state.journalEntries.length,
        initialEntryCount,
      );
      expect(
        state.financeController.state.smsDrafts
            .where((d) => d.status == SmsDraftStatus.needsReview)
            .length,
        3,
      );
    });

    test(
        'disabling SMS draft category or quiet hours suppresses alerts without creating a backlog, and subsequent distinct single draft replaces cleanly',
        () async {
      final nowUtc = DateTime.utc(2026, 12, 7, 19, 30); // 22:30 EAT (quiet)
      final osStore = _FakeOsAlarmStore();
      final smsService = _FakeSmsInboxService();
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized();

      final notifService = osStore.buildService(
        nowUtcProvider: () => nowUtc,
        diagnosticsBuilder: () => enabledDiag,
      );
      final state = AppStateManager(
        db: db,
        notificationService: notifService,
        smsInboxService: smsService,
        nowUtcProvider: () => nowUtc,
      );
      await state.initialize();
      addTearDown(() async {
        await state.disposeAsync();
      });
      await completeBasicFinanceSetup(state);

      // Quiet hours active (22:00-07:00 EAT): SMS 1 suppressed, no backlog!
      await state.notificationsController.setQuietHours(
        enabled: true,
        startTime: '22:00',
        endTime: '07:00',
      );
      await state.financeController.processIncomingSmsEvent(
        message: sampleCbeSms1,
      );
      expect(osStore.showCalls, isEmpty);

      // Turn off quiet hours: SMS 1 must NOT flood retroactively!
      await state.notificationsController.setQuietHours(enabled: false);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(osStore.showCalls, isEmpty);

      // Disable smsDrafts category: SMS 2 suppressed!
      await state.notificationsController.setCategoryEnabled(
        NotificationCategory.smsDrafts,
        false,
      );
      await state.financeController.processIncomingSmsEvent(
        message: sampleCbeSms2,
      );
      expect(osStore.showCalls, isEmpty);

      // Re-enable smsDrafts category: no backlog for SMS 2, new Telebirr SMS alerts!
      await state.notificationsController.setCategoryEnabled(
        NotificationCategory.smsDrafts,
        true,
      );
      await state.financeController.processIncomingSmsEvent(
        message: sampleTelebirrSms,
      );
      expect(osStore.showCalls.length, 1);

      // Another distinct single draft later -> replaces grouped alert (not falsely deduped)!
      final fourthSms = RawDeviceSmsMessage(
        deviceMessageId: '109',
        senderAddress: 'CBE',
        body:
            'Your account 100012345678 was debited with ETB 95.00. Current balance is ETB 19,755.00. https://apps.cbe.com.et:100/?id=FT26341A9',
        receivedAtUtc: DateTime.utc(2026, 12, 7, 19, 45),
      );
      await state.financeController.processIncomingSmsEvent(message: fourthSms);
      expect(osStore.showCalls.length, 2);
      expect(osStore.showCalls.first.id, osStore.showCalls.last.id);
    });
  });
}
