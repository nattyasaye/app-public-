import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/app_settings_policy.dart';
import 'package:personal_management_app/data/database/raw_database_recovery_exporter.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_models.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_workflows.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/domain/finance/finance_notification_engine.dart';
import 'package:personal_management_app/domain/finance/finance_sms_models.dart';
import 'package:personal_management_app/domain/notifications/notification_models.dart';
import 'package:personal_management_app/main.dart';
import 'package:personal_management_app/services/notifications/local_notification_service.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/screens/finance/finance_transactions_tab.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/widgets/finance/daily_finance_review_reminder.dart';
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

class _NoopSmsInboxService implements ISmsInboxService {
  @override
  Future<DeviceSmsPermissionStatus> getPermissionStatus() async =>
      DeviceSmsPermissionStatus.denied;

  @override
  Future<DeviceSmsPermissionStatus> requestPermission() async =>
      DeviceSmsPermissionStatus.denied;

  @override
  Future<DeviceSmsPermissionStatus> getReceivePermissionStatus() async =>
      DeviceSmsPermissionStatus.denied;

  @override
  Future<DeviceSmsPermissionStatus> requestReceivePermission() async =>
      DeviceSmsPermissionStatus.denied;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<List<RawDeviceSmsMessage>> readInboxMessages({
    DateTime? sinceUtc,
    int limit = 500,
  }) async =>
      const <RawDeviceSmsMessage>[];

  @override
  Future<void> scheduleDailyScan() async {}

  @override
  Future<void> cancelDailyScan() async {}

  @override
  Future<bool> isDailyScanScheduled() async => false;

  @override
  Future<bool> tryAcquireScanLock() async => true;

  @override
  Future<void> releaseScanLock() async {}
}

const _enabledDiag = NotificationPermissionDiagnostics(
  sdkInt: 34,
  areNotificationsEnabled: true,
  postNotificationsGranted: true,
  requestedBefore: true,
  shouldShowRationale: false,
);

const _deniedDiag = NotificationPermissionDiagnostics(
  sdkInt: 34,
  areNotificationsEnabled: false,
  postNotificationsGranted: false,
  requestedBefore: true,
  shouldShowRationale: true,
);

Future<void> _completeFinanceSetup(AppStateManager state) async {
  await state.financeController.completeSetup(<AccountModel>[
    AccountModel(
      id: 'acc-cbe-c82',
      name: 'CBE Main',
      type: AccountType.asset,
      subType: AccountSubType.bank,
      currencyCode: 'ETB',
      openingBalanceCents: 1500000,
      openingBalanceDate: '2026-12-01',
    ),
  ]);
}

Future<AppStateManager> _createState({
  required AppDatabase db,
  required _FakeOsAlarmStore osStore,
  required DateTime Function() nowUtcProvider,
  NotificationPermissionDiagnostics Function()? diagnosticsBuilder,
  RawDatabaseRecoveryExporter? recoveryExporter,
}) async {
  await db.ensureInitialized();
  await db.writeAppSetting(
    NotificationPreferences.settingsKey,
    const NotificationPreferences(dailyRhythmEnabled: false).toJsonString(),
  );
  final service = osStore.buildService(
    nowUtcProvider: nowUtcProvider,
    diagnosticsBuilder: diagnosticsBuilder ?? () => _enabledDiag,
  );
  final state = AppStateManager(
    db: db,
    recoveryExporter: recoveryExporter,
    notificationService: service,
    smsInboxService: _NoopSmsInboxService(),
    nowUtcProvider: nowUtcProvider,
  );
  await state.initialize();
  return state;
}

void main() {
  configureSqliteForHostTests();

  group('Stage C8.2 — Pure domain notification planning', () {
    test('uses private copy and schedules at 20:00 EAT threshold', () {
      // 15:00 EAT (12:00 UTC) -> arms today at 20:00 EAT (17:00 UTC).
      final specs = FinanceNotificationEngine.buildDailyReminderSpecs(
        preferences: const NotificationPreferences(),
        closeStatusByDateIso: const <String, String>{},
        nowUtc: DateTime.utc(2026, 12, 7, 12, 0),
      );
      expect(specs.first.date.toIsoString(), '2026-12-07');
      expect(specs.first.triggerUtc, DateTime.utc(2026, 12, 7, 17, 0));
      expect(specs.first.isImmediate, isFalse);
      expect(specs.first.title, 'Daily Finance Review');
      expect(specs.first.body, 'Your daily finance review is ready.');
      expect(specs.first.payload, 'finance:daily_close');
      expect(specs.first.body.contains('ETB'), isFalse);
      expect(specs.first.body.contains('SMS'), isFalse);
    });

    test('skips past threshold without catch-up when not reconfirming', () {
      // 20:15 EAT (17:15 UTC) -> skips today, arms tomorrow 20:00 EAT.
      final specs = FinanceNotificationEngine.buildDailyReminderSpecs(
        preferences: const NotificationPreferences(),
        closeStatusByDateIso: const <String, String>{},
        nowUtc: DateTime.utc(2026, 12, 7, 17, 15),
      );
      expect(specs.first.date.toIsoString(), '2026-12-08');
      expect(specs.first.triggerUtc, DateTime.utc(2026, 12, 8, 17, 0));
    });

    test('snooze defers today within same day and skips cross-midnight', () {
      final nowUtc = DateTime.utc(2026, 12, 7, 17, 10); // 20:10 EAT
      final sameDaySnoozeEnd = DateTime.utc(2026, 12, 7, 19, 10); // 22:10 EAT
      final sameDaySpecs = FinanceNotificationEngine.buildDailyReminderSpecs(
        preferences: const NotificationPreferences(),
        closeStatusByDateIso: const <String, String>{},
        nowUtc: nowUtc,
        todaySnoozedUntilUtc: sameDaySnoozeEnd,
      );
      expect(sameDaySpecs.first.date.toIsoString(), '2026-12-07');
      expect(sameDaySpecs.first.triggerUtc, sameDaySnoozeEnd);
      expect(sameDaySpecs.first.isImmediate, isFalse);

      // Cross-midnight snooze (22:30 EAT -> 00:30 EAT Dec 8) skips Dec 7.
      final lateNowUtc = DateTime.utc(2026, 12, 7, 19, 30);
      final crossMidnightEnd = DateTime.utc(2026, 12, 7, 21, 30);
      final rolloverSpecs = FinanceNotificationEngine.buildDailyReminderSpecs(
        preferences: const NotificationPreferences(),
        closeStatusByDateIso: const <String, String>{},
        nowUtc: lateNowUtc,
        todaySnoozedUntilUtc: crossMidnightEnd,
      );
      expect(rolloverSpecs.first.date.toIsoString(), '2026-12-08');
      expect(rolloverSpecs.first.triggerUtc, DateTime.utc(2026, 12, 8, 17, 0));
    });

    test('suppresses today while active review popover is visible', () {
      final specs = FinanceNotificationEngine.buildDailyReminderSpecs(
        preferences: const NotificationPreferences(),
        closeStatusByDateIso: const <String, String>{
          '2026-12-07': DailyRhythmFinanceCloseStatuses.needsReconfirmation,
        },
        nowUtc: DateTime.utc(2026, 12, 7, 17, 20),
        suppressTodayWhenPopoverVisible: true,
        notifyTodayIfNeedsReconfirmation: true,
      );
      expect(specs.any((s) => s.date.toIsoString() == '2026-12-07'), isFalse);
      expect(specs.first.date.toIsoString(), '2026-12-08');
    });

    test('emits single immediate alert for post-threshold reconfirmation', () {
      final specs = FinanceNotificationEngine.buildDailyReminderSpecs(
        preferences: const NotificationPreferences(),
        closeStatusByDateIso: const <String, String>{
          '2026-12-07': DailyRhythmFinanceCloseStatuses.needsReconfirmation,
        },
        nowUtc: DateTime.utc(2026, 12, 7, 17, 20),
        notifyTodayIfNeedsReconfirmation: true,
      );
      expect(specs.first.date.toIsoString(), '2026-12-07');
      expect(specs.first.isImmediate, isTrue);
      expect(specs.first.effectiveScheduledAtUtc, isNull);
    });
  });

  group('Stage C8.2 — AppState lifecycle, snooze, SMS & side-effect safety',
      () {
    test(
        'zero-tx eligibility, confirm cancels, Undo re-arms, and no duplicates',
        () async {
      var nowUtc = DateTime.utc(2026, 12, 7, 12, 0); // 15:00 EAT
      final osStore = _FakeOsAlarmStore();
      final db = AppDatabase(NativeDatabase.memory());
      final state = await _createState(
        db: db,
        osStore: osStore,
        nowUtcProvider: () => nowUtc,
      );
      addTearDown(() async => state.disposeAsync());

      await _completeFinanceSetup(state);
      await state.syncFinanceDailyReminder();

      final todayKey = FinanceNotificationEngine.dailyReminderKeyForDate(
        CalendarDate(year: 2026, month: 12, day: 7),
      );
      final todayPid =
          LocalNotificationService.deterministicNotificationId(todayKey);
      expect(osStore.pending.containsKey(todayPid), isTrue);
      expect(osStore.zonedCalls.first.scheduledDate.hour, 20);
      expect(osStore.zonedCalls.first.scheduledDate.minute, 0);
      expect(osStore.showCalls, isEmpty);

      // Repeated syncs do not create duplicate notifications for the same date.
      final callsBefore = osStore.zonedCalls.length;
      await state.syncFinanceDailyReminder();
      expect(osStore.zonedCalls.length, callsBefore);

      // Zero-transaction confirmation cancels today's pending alarm.
      final closeRes = await state.dailyRhythmController.confirmFinanceClose(
        dateIso: '2026-12-07',
        entries: const <JournalEntryModel>[],
        todayInstant: nowUtc,
      );
      expect(closeRes.applied, isTrue);
      expect(
        closeRes.record.financeCloseStatus,
        DailyRhythmFinanceCloseStatuses.closedNoTransactions,
      );
      await state.syncFinanceDailyReminder();
      expect(osStore.pending.containsKey(todayPid), isFalse);

      // Undo reopens today and makes the reminder eligible/scheduled again.
      final reopenRes = await state.dailyRhythmController.reopenFinanceDay(
        dateIso: '2026-12-07',
        targetStatus: DailyRhythmFinanceCloseStatuses.open,
        todayInstant: nowUtc,
      );
      expect(reopenRes.applied, isTrue);
      await state.syncFinanceDailyReminder();
      expect(osStore.pending.containsKey(todayPid), isTrue);
    });

    test(
        '2-hour snooze suppresses immediate delivery and schedules post-expiry',
        () async {
      var nowUtc = DateTime.utc(2026, 12, 7, 17, 10); // 20:10 EAT
      final osStore = _FakeOsAlarmStore();
      final db = AppDatabase(NativeDatabase.memory());
      final state = await _createState(
        db: db,
        osStore: osStore,
        nowUtcProvider: () => nowUtc,
      );
      addTearDown(() async => state.disposeAsync());

      await _completeFinanceSetup(state);
      await state.syncFinanceDailyReminder();

      final todayKey = FinanceNotificationEngine.dailyReminderKeyForDate(
        CalendarDate(year: 2026, month: 12, day: 7),
      );
      final todayPid =
          LocalNotificationService.deterministicNotificationId(todayKey);

      final snooze = await state.dailyRhythmController
          .snoozeFinanceReviewReminder(todayIso: '2026-12-07', nowUtc: nowUtc);
      expect(snooze, isNotNull);
      await state.syncFinanceDailyReminder();

      // Scheduled strictly for 2 hours later (22:10 EAT), not immediately.
      expect(osStore.showCalls, isEmpty);
      expect(osStore.pending.containsKey(todayPid), isTrue);
      final snoozedCall = osStore.zonedCalls.lastWhere((c) => c.id == todayPid);
      expect(
        snoozedCall.scheduledDate.toUtc(),
        snooze!.snoozedUntilUtc.toUtc(),
      );

      // While popover is visible, today's notification is suppressed.
      state.setDailyFinanceReviewPopoverVisible(true);
      await state.syncFinanceDailyReminder();
      expect(osStore.pending.containsKey(todayPid), isFalse);

      // Closing popover before snooze expiry restores the post-snooze alarm.
      state.setDailyFinanceReviewPopoverVisible(false);
      await state.syncFinanceDailyReminder();
      expect(osStore.pending.containsKey(todayPid), isTrue);

      // Advance past snooze expiry and confirm still eligible in-app.
      nowUtc = DateTime.utc(2026, 12, 7, 19, 15); // 22:15 EAT
      final eval = DailyRhythmWorkflows.evaluateFinanceReviewReminder(
        record: state.dailyRhythmController.state.dayFor('2026-12-07'),
        todayIso: '2026-12-07',
        snooze: state.dailyRhythmController.state.financeReviewSnooze,
        nowUtc: nowUtc,
      );
      expect(eval.phase, DailyFinanceReviewReminderPhase.active);
      expect(eval.shouldClearStaleSnooze, isTrue);
    });

    test('date rollover cancels stale yesterday alarm and never fires early',
        () async {
      var nowUtc = DateTime.utc(2026, 12, 7, 19, 30); // 22:30 EAT Dec 7
      final osStore = _FakeOsAlarmStore();
      final db = AppDatabase(NativeDatabase.memory());
      final state = await _createState(
        db: db,
        osStore: osStore,
        nowUtcProvider: () => nowUtc,
      );
      addTearDown(() async => state.disposeAsync());

      await _completeFinanceSetup(state);
      final dec7Key = FinanceNotificationEngine.dailyReminderKeyForDate(
        CalendarDate(year: 2026, month: 12, day: 7),
      );
      final dec7Pid =
          LocalNotificationService.deterministicNotificationId(dec7Key);
      final dec8Key = FinanceNotificationEngine.dailyReminderKeyForDate(
        CalendarDate(year: 2026, month: 12, day: 8),
      );
      final dec8Pid =
          LocalNotificationService.deterministicNotificationId(dec8Key);

      // Cross-midnight snooze (22:30 EAT -> 00:30 EAT Dec 8) cancels Dec 7.
      await state.dailyRhythmController
          .snoozeFinanceReviewReminder(todayIso: '2026-12-07', nowUtc: nowUtc);
      await state.syncFinanceDailyReminder();
      expect(osStore.pending.containsKey(dec7Pid), isFalse);
      expect(osStore.pending.containsKey(dec8Pid), isTrue);

      // Advance to 09:00 EAT Dec 8 -> Dec 7 stays gone, Dec 8 set to 20:00 EAT.
      nowUtc = DateTime.utc(2026, 12, 8, 6, 0);
      await state.syncFinanceDailyReminder();
      expect(osStore.pending.containsKey(dec7Pid), isFalse);
      final dec8Call = osStore.zonedCalls.lastWhere((c) => c.id == dec8Pid);
      expect(dec8Call.scheduledDate.toUtc(), DateTime.utc(2026, 12, 8, 17, 0));
    });

    test('SMS-driven needs_reconfirmation notifies once without posting ledger',
        () async {
      final nowUtc = DateTime.utc(2026, 12, 7, 17, 20); // 20:20 EAT
      final osStore = _FakeOsAlarmStore();
      final db = AppDatabase(NativeDatabase.memory());
      final state = await _createState(
        db: db,
        osStore: osStore,
        nowUtcProvider: () => nowUtc,
      );
      addTearDown(() async => state.disposeAsync());

      await _completeFinanceSetup(state);
      final entriesBefore = state.financeController.state.journalEntries.length;

      // Confirm day first at 20:10 EAT.
      await state.dailyRhythmController.confirmFinanceClose(
        dateIso: '2026-12-07',
        entries: const <JournalEntryModel>[],
        nowIso: '2026-12-07T17:10:00.000Z',
        todayInstant: nowUtc,
      );
      await state.syncFinanceDailyReminder();
      expect(osStore.showCalls, isEmpty);

      // Incoming SMS draft arrives after confirmation (needs_review only).
      final smsDraft = FinanceSmsDraftModel(
        id: 'sms-c82-1',
        provider: SmsProvider.cbe,
        rawSmsText: 'CBE debit ETB 250.00',
        fingerprint: 'fp-c82-1',
        suggestedType: SmsSuggestedTransactionType.expense,
        direction: SmsDirection.outgoing,
        principalCents: 25000,
        transactionDateIso: '2026-12-07',
        receivedAtUtc: DateTime.utc(2026, 12, 7, 17, 18),
        confidence: SmsParseConfidence.high,
        status: SmsDraftStatus.needsReview,
      );
      await state.dailyRhythmController.handleFinanceSmsDraftsImported(
        newlyImportedDrafts: <FinanceSmsDraftModel>[smsDraft],
        todayInstant: nowUtc,
      );
      await state.syncFinanceDailyReminder();

      expect(
        state.dailyRhythmController.state
            .dayFor('2026-12-07')
            .financeCloseStatus,
        DailyRhythmFinanceCloseStatuses.needsReconfirmation,
      );
      expect(osStore.showCalls.length, 1);
      expect(osStore.showCalls.single.title, 'Daily Finance Review');
      expect(
        osStore.showCalls.single.body,
        'Your daily finance review is ready.',
      );
      expect(osStore.showCalls.single.body.contains('250'), isFalse);

      // Repeated syncs do not duplicate the reconfirmation notification.
      await state.syncFinanceDailyReminder();
      expect(osStore.showCalls.length, 1);

      // Opening and closing the popover does not re-emit the alert.
      state.setDailyFinanceReviewPopoverVisible(true);
      await state.syncFinanceDailyReminder();
      state.setDailyFinanceReviewPopoverVisible(false);
      await state.syncFinanceDailyReminder();
      expect(osStore.showCalls.length, 1);

      // Re-confirming and tapping Undo does not spam a duplicate alert.
      await state.dailyRhythmController.confirmFinanceClose(
        dateIso: '2026-12-07',
        entries: const <JournalEntryModel>[],
        nowIso: '2026-12-07T17:21:00.000Z',
        todayInstant: nowUtc,
      );
      await state.syncFinanceDailyReminder();
      await state.dailyRhythmController.reopenFinanceDay(
        dateIso: '2026-12-07',
        targetStatus: DailyRhythmFinanceCloseStatuses.needsReconfirmation,
        todayInstant: nowUtc,
      );
      await state.syncFinanceDailyReminder();
      expect(osStore.showCalls.length, 1);

      // Persisted marker is device-local and excluded from backups.
      expect(
        await db.readAppSetting(
          FinanceNotificationEngine.reconfirmNotifiedDateSettingsKey,
        ),
        '2026-12-07',
      );
      expect(
        AppSettingsBackupPolicy.isSecretOrDeviceKey(
          FinanceNotificationEngine.reconfirmNotifiedDateSettingsKey,
        ),
        isTrue,
      );
      expect(
        AppSettingsBackupPolicy.isExportableUserSetting(
          FinanceNotificationEngine.reconfirmNotifiedDateSettingsKey,
        ),
        isFalse,
      );

      // Pending SMS draft is never treated as a posted transaction or posted.
      final summary = DailyRhythmWorkflows.inspectFinanceDay(
        entries: state.financeController.state.journalEntries,
        targetDateIso: '2026-12-07',
        todayInstant: nowUtc,
      );
      expect(summary.transactionCount, 0);
      expect(
        state.financeController.state.journalEntries.length,
        entriesBefore,
      );
    });

    test('app restart does not re-emit already-sent reconfirmation alert',
        () async {
      final nowUtc = DateTime.utc(2026, 12, 7, 17, 25); // 20:25 EAT
      final osStore1 = _FakeOsAlarmStore();
      final tempDir = Directory.systemTemp.createTempSync('daywell_c82_rc_');
      final dbFile = File(p.join(tempDir.path, 'c82_rc.sqlite'));
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final db1 = AppDatabase(NativeDatabase(dbFile));
      final state1 = await _createState(
        db: db1,
        osStore: osStore1,
        nowUtcProvider: () => nowUtc,
      );
      await _completeFinanceSetup(state1);
      await state1.dailyRhythmController.confirmFinanceClose(
        dateIso: '2026-12-07',
        entries: const <JournalEntryModel>[],
        nowIso: '2026-12-07T17:10:00.000Z',
        todayInstant: nowUtc,
      );
      final smsDraft = FinanceSmsDraftModel(
        id: 'sms-c82-restart-1',
        provider: SmsProvider.cbe,
        rawSmsText: 'CBE debit ETB 100.00',
        fingerprint: 'fp-c82-restart-1',
        suggestedType: SmsSuggestedTransactionType.expense,
        direction: SmsDirection.outgoing,
        principalCents: 10000,
        transactionDateIso: '2026-12-07',
        receivedAtUtc: DateTime.utc(2026, 12, 7, 17, 20),
        confidence: SmsParseConfidence.high,
        status: SmsDraftStatus.needsReview,
      );
      await state1.dailyRhythmController.handleFinanceSmsDraftsImported(
        newlyImportedDrafts: <FinanceSmsDraftModel>[smsDraft],
        todayInstant: nowUtc,
      );
      await state1.syncFinanceDailyReminder();
      expect(osStore1.showCalls.length, 1);
      await state1.disposeAsync();

      final osStore2 = _FakeOsAlarmStore();
      final db2 = AppDatabase(NativeDatabase(dbFile));
      final state2 = await _createState(
        db: db2,
        osStore: osStore2,
        nowUtcProvider: () => nowUtc,
      );
      addTearDown(() async => state2.disposeAsync());

      await state2.syncFinanceDailyReminder();
      expect(osStore2.showCalls, isEmpty);
    });

    test('permission denial cancels OS alarms while keeping review eligible',
        () async {
      final nowUtc = DateTime.utc(2026, 12, 7, 17, 10); // 20:10 EAT
      final osStore = _FakeOsAlarmStore();
      final db = AppDatabase(NativeDatabase.memory());
      final state = await _createState(
        db: db,
        osStore: osStore,
        nowUtcProvider: () => nowUtc,
        diagnosticsBuilder: () => _deniedDiag,
      );
      addTearDown(() async => state.disposeAsync());

      await _completeFinanceSetup(state);
      await state.syncFinanceDailyReminder();
      expect(osStore.pending, isEmpty);
      expect(osStore.showCalls, isEmpty);

      final eval = DailyRhythmWorkflows.evaluateFinanceReviewReminder(
        record: state.dailyRhythmController.state.dayFor('2026-12-07'),
        todayIso: '2026-12-07',
        snooze: state.dailyRhythmController.state.financeReviewSnooze,
        nowUtc: nowUtc,
      );
      expect(eval.isVisible, isTrue);
      expect(eval.shouldAutoPresent, isTrue);
    });

    test('app restart restores persisted snooze and reconciles cleanly',
        () async {
      final nowUtc = DateTime.utc(2026, 12, 7, 17, 10); // 20:10 EAT
      final osStore1 = _FakeOsAlarmStore();
      final tempDir = Directory.systemTemp.createTempSync('daywell_c82_db_');
      final dbFile = File(p.join(tempDir.path, 'c82.sqlite'));
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final db1 = AppDatabase(NativeDatabase(dbFile));
      final state1 = await _createState(
        db: db1,
        osStore: osStore1,
        nowUtcProvider: () => nowUtc,
      );
      await _completeFinanceSetup(state1);
      final snooze = await state1.dailyRhythmController
          .snoozeFinanceReviewReminder(todayIso: '2026-12-07', nowUtc: nowUtc);
      expect(snooze, isNotNull);
      await state1.syncFinanceDailyReminder();
      await state1.disposeAsync();

      // Restart with fresh AppStateManager and empty OS alarm store.
      final osStore2 = _FakeOsAlarmStore();
      final db2 = AppDatabase(NativeDatabase(dbFile));
      final state2 = await _createState(
        db: db2,
        osStore: osStore2,
        nowUtcProvider: () => nowUtc,
      );
      addTearDown(() async => state2.disposeAsync());

      expect(state2.dailyRhythmController.state.financeReviewSnooze, snooze);
      final todayKey = FinanceNotificationEngine.dailyReminderKeyForDate(
        CalendarDate(year: 2026, month: 12, day: 7),
      );
      final todayPid =
          LocalNotificationService.deterministicNotificationId(todayKey);
      expect(osStore2.pending.containsKey(todayPid), isTrue);
      final restored = osStore2.zonedCalls.lastWhere((c) => c.id == todayPid);
      expect(restored.scheduledDate.toUtc(), snooze!.snoozedUntilUtc.toUtc());
    });
  });

  group('Stage C8.2 — Notification tap navigation & zero side effects', () {
    testWidgets('DaywellApp routes daily_close tap to Finance with no mutation',
        (WidgetTester tester) async {
      final nowUtc = DateTime.utc(2026, 12, 7, 17, 10); // 20:10 EAT
      final osStore = _FakeOsAlarmStore();
      final tempDir = Directory.systemTemp.createTempSync('daywell_c82_ui_');
      final docsDir = Directory(p.join(tempDir.path, 'docs'))..createSync();
      final supportDir = Directory(p.join(tempDir.path, 'support'))
        ..createSync();
      final db = AppDatabase(NativeDatabase.memory());

      final service = osStore.buildService(
        nowUtcProvider: () => nowUtc,
        diagnosticsBuilder: () => _enabledDiag,
      );
      final state = AppStateManager(
        db: db,
        recoveryExporter: RawDatabaseRecoveryExporter(
          documentsDirProvider: () async => docsDir,
          supportDirProvider: () async => supportDir,
        ),
        notificationService: service,
        smsInboxService: _NoopSmsInboxService(),
        nowUtcProvider: () => nowUtc,
      );
      await tester.runAsync(() async {
        await db.ensureInitialized();
        await state.initialize();
        await _completeFinanceSetup(state);
      });
      final entriesBefore = state.financeController.state.journalEntries.length;
      final shell = DaywellShellController();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        service.dispose();
        shell.dispose();
        try {
          if (!state.isDisposed) {
            await tester.runAsync(
              () => state.disposeAsync().timeout(const Duration(seconds: 10)),
            );
          }
        } finally {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        }
      });

      await tester.pumpWidget(
        DaywellApp(stateManager: state, shellController: shell),
      );
      await tester.pumpAndSettle();

      // Simulate tapping the Daily Finance Review notification.
      service.simulateNotificationTapForTesting('finance:daily_close');
      await tester.pumpAndSettle();

      expect(shell.currentTab, DaywellTabId.finance);
      expect(shell.hasSecondaryRoute, isFalse);

      // Tap never closes the review or posts/modifies ledger entries.
      expect(
        state.dailyRhythmController.state
            .dayFor('2026-12-07')
            .isFinanceComplete,
        isFalse,
      );
      expect(
        state.financeController.state.journalEntries.length,
        entriesBefore,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'requestedDailyReviewNonce opens snoozed popover & tracks visibility',
        (WidgetTester tester) async {
      final nowUtc = DateTime.utc(2026, 12, 7, 17, 10); // 20:10 EAT
      final osStore = _FakeOsAlarmStore();
      final db = AppDatabase(NativeDatabase.memory());
      late AppStateManager state;
      await tester.runAsync(() async {
        state = await _createState(
          db: db,
          osStore: osStore,
          nowUtcProvider: () => nowUtc,
        );
        await _completeFinanceSetup(state);
        await state.dailyRhythmController.snoozeFinanceReviewReminder(
          todayIso: '2026-12-07',
          nowUtc: nowUtc,
        );
      });
      final entriesBefore = state.financeController.state.journalEntries.length;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        if (!state.isDisposed) {
          await tester.runAsync(() => state.disposeAsync());
        }
      });

      // Initially snoozed: popover stays closed until tap nonce arrives.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FinanceTransactionsTab(
              controller: state.financeController,
              dailyRhythmController: state.dailyRhythmController,
              nowUtcProvider: () => nowUtc,
              onDailyReviewPopoverVisibilityChanged:
                  state.setDailyFinanceReviewPopoverVisible,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(DailyFinanceReviewPopover.popoverKey),
        findsNothing,
      );
      expect(state.isDailyFinanceReviewPopoverVisible, isFalse);

      // Notification tap increments requestedDailyReviewNonce -> opens popover.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FinanceTransactionsTab(
              controller: state.financeController,
              dailyRhythmController: state.dailyRhythmController,
              requestedDailyReviewNonce: 1,
              nowUtcProvider: () => nowUtc,
              onDailyReviewPopoverVisibilityChanged:
                  state.setDailyFinanceReviewPopoverVisible,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(DailyFinanceReviewPopover.popoverKey),
        findsOneWidget,
      );
      expect(state.isDailyFinanceReviewPopoverVisible, isTrue);

      // Closing popover clears visibility flag without closing review/ledger.
      await tester.tap(find.byKey(DailyFinanceReviewPopover.closeButtonKey));
      await tester.pumpAndSettle();
      expect(state.isDailyFinanceReviewPopoverVisible, isFalse);
      expect(
        state.dailyRhythmController.state
            .dayFor('2026-12-07')
            .isFinanceComplete,
        isFalse,
      );
      expect(
        state.financeController.state.journalEntries.length,
        entriesBefore,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
