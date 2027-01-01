import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/raw_database_recovery_exporter.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_engine.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_models.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_notification_engine.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/domain/finance/finance_notification_engine.dart';
import 'package:personal_management_app/domain/notifications/notification_models.dart';
import 'package:personal_management_app/domain/notifications/notification_policy_engine.dart';
import 'package:personal_management_app/main.dart';
import 'package:personal_management_app/services/notifications/local_notification_service.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/screens/daily_rhythm/daily_rhythm_screen.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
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
      }) async {},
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

DailyRhythmDayEntity _qualifyingDay(String dateIso) {
  return DailyRhythmDayEntity(
    dateIso: dateIso,
    bibleStudyDone: true,
    bibleStudyCompletedAt: '${dateIso}T06:00:00.000Z',
    prayerDone: true,
    prayerCompletedAt: '${dateIso}T06:15:00.000Z',
    taskReviewConfirmed: true,
    taskReviewedAt: '${dateIso}T07:00:00.000Z',
    financeCloseStatus: DailyRhythmFinanceCloseStatuses.closedNoTransactions,
    financeClosedAt: '${dateIso}T17:00:00.000Z',
    updatedAt: '${dateIso}T17:00:00.000Z',
  );
}

void main() {
  configureSqliteForHostTests();

  const enabledDiag = NotificationPermissionDiagnostics(
    sdkInt: 33,
    areNotificationsEnabled: true,
    postNotificationsGranted: true,
    requestedBefore: true,
    shouldShowRationale: false,
  );

  const deniedDiag = NotificationPermissionDiagnostics(
    sdkInt: 33,
    areNotificationsEnabled: false,
    postNotificationsGranted: false,
    requestedBefore: true,
    shouldShowRationale: true,
  );

  group('N4 — DailyRhythmNotificationEngine (Pure Domain)', () {
    test(
        'defaults to 08:00 Africa/Addis_Ababa and respects custom reminder time',
        () {
      const defaults = NotificationPreferences();
      expect(defaults.dailyRhythmReminderTime, '08:00');
      expect(defaults.financeReminderTime, '20:00');
      expect(
        NotificationPreferences.financeReminderTimeZone,
        'Africa/Addis_Ababa',
      );

      // Backward compatibility: legacy JSON without dailyRhythmReminderTime defaults to 08:00.
      final legacy = NotificationPreferences.fromJson(const <String, dynamic>{
        'schemaVersion': 1,
        'financeReminderTime': '19:45',
        'dailyRhythmEnabled': true,
      });
      expect(legacy.dailyRhythmReminderTime, '08:00');
      expect(legacy.financeReminderTime, '19:45');

      // 06:30 EAT (03:30 UTC) -> default 08:00 EAT (05:00 UTC) today is scheduled.
      final morningNowUtc = DateTime.utc(2026, 12, 7, 3, 30);
      final defaultSpec = DailyRhythmNotificationEngine.buildTodayReminderSpec(
        preferences: defaults,
        records: const <DailyRhythmDayEntity>[],
        nowUtc: morningNowUtc,
      );
      expect(defaultSpec, isNotNull);
      expect(defaultSpec!.date.toIsoString(), '2026-12-07');
      expect(defaultSpec.notificationKey, 'daily-rhythm-2026-12-07');
      expect(defaultSpec.triggerUtc, DateTime.utc(2026, 12, 7, 5, 0));
      expect(defaultSpec.payload, 'daily_rhythm');
      expect(defaultSpec.body, 'Your Daily Rhythm needs attention.');
      // Lock-screen safe: must not expose personal checklist item names.
      expect(defaultSpec.body.toLowerCase(), isNot(contains('bible')));
      expect(defaultSpec.body.toLowerCase(), isNot(contains('prayer')));
      expect(defaultSpec.body.toLowerCase(), isNot(contains('finance')));

      // Custom configured time 09:30 EAT (06:30 UTC).
      final customSpec = DailyRhythmNotificationEngine.buildTodayReminderSpec(
        preferences: defaults.copyWith(dailyRhythmReminderTime: '09:30'),
        records: const <DailyRhythmDayEntity>[],
        nowUtc: morningNowUtc,
      );
      expect(customSpec, isNotNull);
      expect(customSpec!.triggerUtc, DateTime.utc(2026, 12, 7, 6, 30));
    });

    test('past or exact reminder time produces zero catch-up notification', () {
      const prefs = NotificationPreferences();
      final exactUtc = DateTime.utc(2026, 12, 7, 5, 0); // 08:00 EAT
      final pastUtc = DateTime.utc(2026, 12, 7, 9, 0); // 12:00 EAT

      expect(
        DailyRhythmNotificationEngine.buildTodayReminderSpec(
          preferences: prefs,
          records: const <DailyRhythmDayEntity>[],
          nowUtc: exactUtc,
        ),
        isNull,
      );
      expect(
        DailyRhythmNotificationEngine.buildTodayReminderSpec(
          preferences: prefs,
          records: const <DailyRhythmDayEntity>[],
          nowUtc: pastUtc,
        ),
        isNull,
      );
    });

    test(
        'partial checklist remains eligible; only full qualifying day suppresses',
        () {
      const prefs = NotificationPreferences();
      final nowUtc = DateTime.utc(2026, 12, 7, 3, 0); // 06:00 EAT

      // Only Faith (1/2) + Tasks confirmed + Finance closed -> still partial!
      const partial = DailyRhythmDayEntity(
        dateIso: '2026-12-07',
        bibleStudyDone: true,
        prayerDone: false,
        taskReviewConfirmed: true,
        financeCloseStatus:
            DailyRhythmFinanceCloseStatuses.closedNoTransactions,
      );
      expect(partial.qualifies, isFalse);
      expect(
        DailyRhythmNotificationEngine.buildTodayReminderSpec(
          preferences: prefs,
          records: [partial],
          nowUtc: nowUtc,
        ),
        isNotNull,
      );

      // Finance reverted to needs_reconfirmation -> still incomplete!
      final needsReconfirm = partial.copyWith(
        prayerDone: true,
        financeCloseStatus: DailyRhythmFinanceCloseStatuses.needsReconfirmation,
      );
      expect(needsReconfirm.qualifies, isFalse);
      expect(
        DailyRhythmNotificationEngine.buildTodayReminderSpec(
          preferences: prefs,
          records: [needsReconfirm],
          nowUtc: nowUtc,
        ),
        isNotNull,
      );

      // All 3 responsibilities complete -> suppressed.
      final complete = _qualifyingDay('2026-12-07');
      expect(complete.qualifies, isTrue);
      expect(
        DailyRhythmNotificationEngine.buildTodayReminderSpec(
          preferences: prefs,
          records: [complete],
          nowUtc: nowUtc,
        ),
        isNull,
      );
    });

    test(
        '15-qualifying-day freeze protection marks frozen past day ineligible while keeping active today eligible',
        () {
      // Build 15 consecutive qualifying days: 2026-11-21 .. 2026-12-05
      final start = CalendarDate(year: 2026, month: 11, day: 21);
      final records = <DailyRhythmDayEntity>[
        for (var i = 0; i < 15; i++)
          _qualifyingDay(start.addDays(i).toIsoString()),
      ];
      // 2026-12-06 missed -> provisionally freeze-protected on 2026-12-07.
      final today = CalendarDate(year: 2026, month: 12, day: 7);
      final summary = DailyRhythmEngine.evaluateTimeline(records, today: today);

      expect(summary.freezesEarnedTotal, 1);
      expect(summary.provisionalFreezeActive, isTrue);
      final frozenDay = summary.byDate['2026-12-06']!;
      expect(frozenDay.status, DailyRhythmDayStatuses.freezeProtected);
      expect(
        DailyRhythmNotificationEngine.evaluateDayEligibility(
          evaluatedDay: frozenDay,
          today: today,
        ),
        DailyRhythmReminderEligibilityReason.freezeProtected,
      );

      // Synthetic freeze_protected status on today itself is also strictly suppressed.
      final syntheticFrozenToday = DailyRhythmEvaluatedDay(
        dateIso: '2026-12-07',
        ethiopianDateIso: today.toEthiopian().toIsoString(),
        record: DailyRhythmDayEntity.empty('2026-12-07'),
        status: DailyRhythmDayStatuses.freezeProtected,
        faithComplete: false,
        tasksComplete: false,
        financeComplete: false,
        completedResponsibilities: 0,
        qualifies: false,
        isToday: true,
        isProvisionalFreeze: false,
        streakAfterDay: 15,
        bestStreakAfterDay: 15,
        totalQualifyingDaysAfterDay: 15,
        availableFreezesAfterDay: 0,
      );
      expect(
        DailyRhythmNotificationEngine.evaluateDayEligibility(
          evaluatedDay: syntheticFrozenToday,
          today: today,
        ),
        DailyRhythmReminderEligibilityReason.freezeProtected,
      );

      // Today (2026-12-07) itself is untouched and must qualify to finalize freeze.
      final todaySpec = DailyRhythmNotificationEngine.buildTodayReminderSpec(
        preferences: const NotificationPreferences(),
        records: records,
        nowUtc: DateTime.utc(2026, 12, 7, 3, 0), // 06:00 EAT
      );
      expect(todaySpec, isNotNull);
      expect(todaySpec!.date.toIsoString(), '2026-12-07');
    });
  });

  group('N4 — Daily Rhythm Lifecycle, Policy & Independence', () {
    test(
        'schedules one reminder for eligible day, deduplicates reconciliation, cancels on completion, handles date rollover, quiet hours, category toggle, permission denial, and stays independent of Tasks & Finance',
        () async {
      var nowUtc = DateTime.utc(2026, 12, 7, 3, 0); // 06:00 EAT Dec 7
      var currentDiag = enabledDiag;
      final osStore = _FakeOsAlarmStore();
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized();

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

      final dec7Key = DailyRhythmNotificationEngine.reminderKeyForDate(
        CalendarDate(year: 2026, month: 12, day: 7),
      );
      final dec8Key = DailyRhythmNotificationEngine.reminderKeyForDate(
        CalendarDate(year: 2026, month: 12, day: 8),
      );
      final dec7Pid =
          LocalNotificationService.deterministicNotificationId(dec7Key);
      final dec8Pid =
          LocalNotificationService.deterministicNotificationId(dec8Key);

      // Bounded 7-day rolling window at 08:00 EAT on channel daily_rhythm_reminders_channel.
      expect(
        osStore.pending.length,
        DailyRhythmNotificationEngine.dailyReminderWindowCount,
      );
      expect(osStore.pending.containsKey(dec7Pid), isTrue);
      expect(osStore.pending.containsKey(dec8Pid), isTrue);
      expect(
        osStore.zonedCalls.first.notificationDetails.android?.channelId,
        NotificationChannelCatalog.dailyRhythmChannelId,
      );
      expect(osStore.zonedCalls.first.scheduledDate.hour, 8);
      expect(osStore.zonedCalls.first.scheduledDate.minute, 0);

      // Repeated reconciliation does not duplicate OS calls.
      final callsBefore = osStore.zonedCalls.length;
      await state.syncDailyRhythmReminder();
      expect(osStore.zonedCalls.length, callsBefore);

      // Configure custom time 09:15 EAT -> rescheduled cleanly across rolling window.
      await state.notificationsController.setDailyRhythmReminderTime('09:15');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(osStore.zonedCalls.last.scheduledDate.hour, 9);
      expect(osStore.zonedCalls.last.scheduledDate.minute, 15);
      expect(
        osStore.pending.length,
        DailyRhythmNotificationEngine.dailyReminderWindowCount,
      );

      // Also enable Finance setup & add a Task reminder to prove independence.
      await state.financeController.completeSetup(<AccountModel>[
        AccountModel(
          id: 'acc-cash-1',
          name: 'Cash',
          type: AccountType.asset,
          subType: AccountSubType.cash,
          currencyCode: 'ETB',
          openingBalanceCents: 10000,
        ),
      ]);
      await state.syncFinanceDailyReminder();
      await state.tasksController.createTask(
        id: 'n4-task-1',
        title: 'Submit report',
      );
      await state.tasksController.setTaskReminder(
        taskId: 'n4-task-1',
        triggerTimeUtc: DateTime.utc(2026, 12, 7, 10, 0),
      );

      final financeKey = FinanceNotificationEngine.dailyReminderKeyForDate(
        CalendarDate(year: 2026, month: 12, day: 7),
      );
      final financePid =
          LocalNotificationService.deterministicNotificationId(financeKey);
      final taskPid = LocalNotificationService.deterministicNotificationId(
          'rem-task-n4-task-1');
      expect(osStore.pending.containsKey(dec7Pid), isTrue);
      expect(osStore.pending.containsKey(financePid), isTrue);
      expect(osStore.pending.containsKey(taskPid), isTrue);

      // Disable Daily Rhythm category -> cancels ONLY Daily Rhythm, leaving Finance & Tasks untouched!
      await state.notificationsController.setCategoryEnabled(
        NotificationCategory.dailyRhythm,
        false,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(osStore.pending.containsKey(dec7Pid), isFalse);
      expect(osStore.pending.containsKey(financePid), isTrue);
      expect(osStore.pending.containsKey(taskPid), isTrue);

      // Re-enable Daily Rhythm -> re-arms Dec 7.
      await state.notificationsController.setCategoryEnabled(
        NotificationCategory.dailyRhythm,
        true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(osStore.pending.containsKey(dec7Pid), isTrue);

      // Quiet hours overlapping 09:15 EAT (08:30-10:00) -> suppressed, no catch-up.
      await state.notificationsController.setQuietHours(
        enabled: true,
        startTime: '08:30',
        endTime: '10:00',
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(osStore.pending.containsKey(dec7Pid), isFalse);
      expect(osStore.pending.containsKey(financePid), isTrue);

      // Turn quiet hours off -> Dec 7 re-arms cleanly.
      await state.notificationsController.setQuietHours(enabled: false);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(osStore.pending.containsKey(dec7Pid), isTrue);

      // Complete partial checklist (Faith + Tasks, NOT Finance) -> reminder stays armed!
      await state.dailyRhythmController.updateFaith(
        dateIso: '2026-12-07',
        bibleStudyDone: true,
        prayerDone: true,
        todayInstant: nowUtc,
      );
      await state.dailyRhythmController.confirmTaskReview(
        dateIso: '2026-12-07',
        tasks: state.tasksController.state.tasks,
        planningEntries: state.tasksController.state.dailyPlanningEntries,
        todayInstant: nowUtc,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(osStore.pending.containsKey(dec7Pid), isTrue);

      // Complete Finance close -> Daily Rhythm today is complete; cancels ONLY Dec 7, keeping Dec 8 armed!
      await state.dailyRhythmController.confirmFinanceClose(
        dateIso: '2026-12-07',
        entries: state.financeController.state.journalEntries,
        todayInstant: nowUtc,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(osStore.pending.containsKey(dec7Pid), isFalse);
      expect(osStore.pending.containsKey(dec8Pid), isTrue);
      expect(osStore.pending.containsKey(financePid), isFalse);

      // Date transition to Dec 8 at 06:00 EAT -> retains Dec 8 without duplicating it and removes Dec 7.
      final callsBeforeRollover = osStore.zonedCalls.length;
      nowUtc = DateTime.utc(2026, 12, 8, 3, 0);
      await state.syncDailyRhythmReminder();
      expect(osStore.pending.containsKey(dec7Pid), isFalse);
      expect(osStore.pending.containsKey(dec8Pid), isTrue);
      // Only 1 new horizon day (Dec 14) should be scheduled — Dec 8..13 were reused idempotently!
      expect(osStore.zonedCalls.length, callsBeforeRollover + 1);

      // Permission revoked -> cancels pending Daily Rhythm reminder safely while preserving preference.
      currentDiag = deniedDiag;
      await state.notificationsController.refreshPermissionStatus();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(osStore.pending.containsKey(dec8Pid), isFalse);
      expect(
        state.notificationsController.preferences.dailyRhythmEnabled,
        isTrue,
      );
      expect(
        state.notificationsController.preferences.dailyRhythmReminderTime,
        '09:15',
      );
    });
  });

  group('N4 — Tap Routing to Today Without Duplicate Routes', () {
    test(
        'payload parser supports bare and dated daily_rhythm payloads and falls back safely',
        () {
      final bare = NotificationPolicyEngine.parseTapPayload('daily_rhythm');
      expect(bare, isNotNull);
      expect(bare!.category, NotificationCategory.dailyRhythm);
      expect(bare.targetType, 'daily_rhythm');

      final dated = NotificationPolicyEngine.parseTapPayload(
        'daily_rhythm:2026-12-07',
      );
      expect(dated, isNotNull);
      expect(dated!.category, NotificationCategory.dailyRhythm);
      expect(dated.targetId, '2026-12-07');

      expect(NotificationPolicyEngine.parseTapPayload('unknown:xyz'), isNull);
    });

    testWidgets(
        'tapping daily_rhythm opens DailyRhythmScreen once on Today and pops cleanly on Back',
        (WidgetTester tester) async {
      final nowUtc = DateTime.utc(2026, 12, 7, 3, 0);
      final osStore = _FakeOsAlarmStore();
      final tempDir = Directory.systemTemp.createTempSync('daywell_n4_');
      final docsDir = Directory(p.join(tempDir.path, 'docs'))..createSync();
      final supportDir = Directory(p.join(tempDir.path, 'support'))
        ..createSync();
      final db = AppDatabase(NativeDatabase.memory());

      final service = osStore.buildService(
        nowUtcProvider: () => nowUtc,
        diagnosticsBuilder: () => enabledDiag,
      );
      final state = AppStateManager(
        db: db,
        recoveryExporter: RawDatabaseRecoveryExporter(
          documentsDirProvider: () async => docsDir,
          supportDirProvider: () async => supportDir,
        ),
        notificationService: service,
        nowUtcProvider: () => nowUtc,
      );
      await tester.runAsync(() async {
        await db.ensureInitialized();
        await state.initialize();
      });
      final shell = DaywellShellController();
      shell.selectTab(DaywellTabId.finance);
      shell.openSecondaryRoute(DaywellSecondaryRoute.backup);
      var shellNotifyCount = 0;
      void countNotifies() => shellNotifyCount += 1;
      shell.addListener(countNotifies);
      addTearDown(() async {
        shell.removeListener(countNotifies);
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
        DaywellApp(
          stateManager: state,
          shellController: shell,
        ),
      );
      await tester.pumpAndSettle();

      expect(shell.currentTab, DaywellTabId.finance);
      expect(
        shell.secondaryRouteStack,
        const <DaywellSecondaryRoute>[DaywellSecondaryRoute.backup],
      );

      // Tap notification -> switches underlying tab to Today and opens one
      // DailyRhythmScreen atomically, replacing any stale secondary route.
      shellNotifyCount = 0;
      state.notificationsController.handleTapPayload('daily_rhythm');
      await tester.pumpAndSettle();
      expect(shellNotifyCount, 1);
      expect(shell.currentTab, DaywellTabId.today);
      expect(
        shell.secondaryRouteStack,
        const <DaywellSecondaryRoute>[DaywellSecondaryRoute.dailyRhythm],
      );
      expect(find.byType(DailyRhythmScreen), findsOneWidget);

      // Repeated tap (including with stale/past date target) is a no-op with
      // zero duplicate routes and zero extra shell notifications.
      shellNotifyCount = 0;
      state.notificationsController.handleTapPayload('daily_rhythm:2025-01-01');
      await tester.pumpAndSettle();
      expect(shellNotifyCount, 0);
      expect(shell.currentTab, DaywellTabId.today);
      expect(
        shell.secondaryRouteStack,
        const <DaywellSecondaryRoute>[DaywellSecondaryRoute.dailyRhythm],
      );
      expect(find.byType(DailyRhythmScreen), findsOneWidget);

      // AppBar Back pops DailyRhythmScreen cleanly back to Today root.
      await tester.tap(
        find.byKey(const ValueKey<String>('daily_rhythm_back_button')),
      );
      await tester.pumpAndSettle();
      expect(shell.currentTab, DaywellTabId.today);
      expect(shell.hasSecondaryRoute, isFalse);
      expect(shell.isAtTodayRoot, isTrue);
      expect(find.byType(DailyRhythmScreen), findsNothing);

      // Re-open via notification and verify Android system back contract.
      state.notificationsController.handleTapPayload('daily_rhythm');
      await tester.pumpAndSettle();
      expect(
        shell.secondaryRouteStack,
        const <DaywellSecondaryRoute>[DaywellSecondaryRoute.dailyRhythm],
      );
      final backOutcome = await shell.handleSystemBack();
      await tester.pumpAndSettle();
      expect(backOutcome, DaywellShellBackOutcome.handledSecondaryRoute);
      expect(shell.currentTab, DaywellTabId.today);
      expect(shell.hasSecondaryRoute, isFalse);
      expect(shell.isAtTodayRoot, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
