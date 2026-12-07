import 'package:drift/native.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/domain/calendar/calendar_models.dart';
import 'package:personal_management_app/domain/calendar/calendar_reminder_engine.dart';
import 'package:personal_management_app/domain/notifications/notification_models.dart';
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
      cancelOverride: (int id) async {
        cancelledIds.add(id);
        pending.remove(id);
      },
      cancelAllOverride: () async {
        pending.clear();
      },
    );
  }

  /// Simulates Android AlarmManager / ScheduledNotificationReceiver delivering
  /// a scheduled one-shot notification while Daywell is closed.
  void simulateOsDeliveryAndRemove(int id) {
    pending.remove(id);
  }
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

  group('N2.1 — Recurring Calendar Reminder Rolling Window Engine', () {
    test(
        'buildScheduleSpecs generates bounded rolling occurrences with distinct stable IDs, occurrence-specific labels, and month-end/leap-day clamping',
        () {
      // 1. Daily rolling window (14 days)
      final dailyNow = DateTime.utc(2026, 12, 1, 6, 0); // 09:00 EAT
      final dailyEvent = CalendarEventEntity(
        id: 'evt-daily-1',
        title: 'Morning Standup',
        dateIso: '2026-12-01',
        startTime: '10:00',
        hasReminder: true,
        recurrence: 'daily',
      );
      final dailySpecs = CalendarReminderEngine.buildScheduleSpecs(
        dailyEvent,
        nowUtc: dailyNow,
      );
      expect(
        dailySpecs.length,
        CalendarReminderEngine.dailyRecurrenceWindowCount,
      );
      expect(
        dailySpecs.map((s) => s.notificationKey).toSet().length,
        CalendarReminderEngine.dailyRecurrenceWindowCount,
      );
      expect(
        dailySpecs
            .map(
              (s) => LocalNotificationService.deterministicNotificationId(
                s.notificationKey,
              ),
            )
            .toSet()
            .length,
        CalendarReminderEngine.dailyRecurrenceWindowCount,
      );
      expect(
          dailySpecs.first.notificationKey, 'cal-evt-evt-daily-1-2026-12-01');
      expect(dailySpecs.last.notificationKey, 'cal-evt-evt-daily-1-2026-12-14');
      expect(dailySpecs.first.body, contains('Dec 01'));
      expect(dailySpecs.last.body, contains('Dec 14'));

      // 2. Weekly rolling window (12 weeks)
      final weeklyEvent = CalendarEventEntity(
        id: 'evt-weekly-1',
        title: 'Weekly Review',
        dateIso: '2026-12-01',
        startTime: '15:00',
        hasReminder: true,
        recurrence: 'weekly',
      );
      final weeklySpecs = CalendarReminderEngine.buildScheduleSpecs(
        weeklyEvent,
        nowUtc: dailyNow,
      );
      expect(
        weeklySpecs.length,
        CalendarReminderEngine.weeklyRecurrenceWindowCount,
      );
      expect(
          weeklySpecs.first.notificationKey, 'cal-evt-evt-weekly-1-2026-12-01');
      expect(weeklySpecs[1].notificationKey, 'cal-evt-evt-weekly-1-2026-12-08');

      // 3. Monthly clamping on 31st restores 31 in 31-day months and clamps in Feb/Apr/Jun
      final monthlyNow = DateTime.utc(2026, 1, 15, 6, 0);
      final monthlyEvent = CalendarEventEntity(
        id: 'evt-monthly-31',
        title: 'Month-end close',
        dateIso: '2026-01-31',
        startTime: '09:00',
        hasReminder: true,
        recurrence: 'monthly',
      );
      final monthlySpecs = CalendarReminderEngine.buildScheduleSpecs(
        monthlyEvent,
        nowUtc: monthlyNow,
      );
      expect(
        monthlySpecs.length,
        CalendarReminderEngine.monthlyRecurrenceWindowCount,
      );
      expect(
        monthlySpecs.map((s) => s.notificationKey).toList(),
        <String>[
          'cal-evt-evt-monthly-31-2026-01-31',
          'cal-evt-evt-monthly-31-2026-02-28',
          'cal-evt-evt-monthly-31-2026-03-31',
          'cal-evt-evt-monthly-31-2026-04-30',
          'cal-evt-evt-monthly-31-2026-05-31',
          'cal-evt-evt-monthly-31-2026-06-30',
        ],
      );

      // 4. Yearly leap-day clamping (Feb 29 -> Feb 28 in non-leap, Feb 29 in leap 2028)
      final leapNow = DateTime.utc(2026, 12, 5, 6, 0);
      final leapEvent = CalendarEventEntity(
        id: 'evt-yearly-leap',
        title: 'Leap Day Milestone',
        dateIso: '2024-02-29',
        isAllDay: true,
        hasReminder: true,
        recurrence: 'yearly',
      );
      final leapSpecs = CalendarReminderEngine.buildScheduleSpecs(
        leapEvent,
        nowUtc: leapNow,
      );
      expect(
        leapSpecs.length,
        CalendarReminderEngine.yearlyRecurrenceWindowCount,
      );
      expect(
        leapSpecs.map((s) => s.notificationKey).toList(),
        <String>[
          'cal-evt-evt-yearly-leap-2027-02-28',
          'cal-evt-evt-yearly-leap-2028-02-29',
          'cal-evt-evt-yearly-leap-2029-02-28',
        ],
      );
      expect(
        leapSpecs.first.triggerUtc,
        LocalDateTime(
          date: CalendarDate(year: 2027, month: 2, day: 28),
          hour: 9,
          minute: 0,
        ).toUtcInstant(),
      );
    });
  });

  group('N2.1 — Closed-App Continuity, Replenishment & Lifecycle Cleanup', () {
    test(
        'Recurring event survives consecutive OS deliveries while Daywell remains closed, replenishes cleanly on reopen without duplicates, and cleans up on edit/delete',
        () async {
      var nowUtc = DateTime.utc(2026, 12, 1, 5, 0); // 08:00 EAT Dec 1
      final osStore = _FakeOsAlarmStore();
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized();
      await db.writeAppSetting(
        NotificationPreferences.settingsKey,
        const NotificationPreferences(dailyRhythmEnabled: false).toJsonString(),
      );

      final service1 = osStore.buildService(
        nowUtcProvider: () => nowUtc,
        diagnosticsBuilder: () => enabledDiag,
      );
      final s1 = AppStateManager(
        db: db,
        notificationService: service1,
        nowUtcProvider: () => nowUtc,
      );
      await s1.initialize();

      // 1. Create a daily recurring event at 10:00 EAT (07:00 UTC)
      final created = await s1.calendarController.createEvent(
        title: 'Daily Prayer',
        dateIso: '2026-12-01',
        startTime: '10:00',
        endTime: '10:30',
        hasReminder: true,
        recurrence: 'daily',
      );
      expect(created, isNotNull);
      expect(
        osStore.pending.length,
        CalendarReminderEngine.dailyRecurrenceWindowCount,
      );
      expect(osStore.zonedCalls.length, 14);
      final day1Id = LocalNotificationService.deterministicNotificationId(
        'cal-evt-${created!.id}-2026-12-01',
      );
      final day2Id = LocalNotificationService.deterministicNotificationId(
        'cal-evt-${created.id}-2026-12-02',
      );
      final day3Id = LocalNotificationService.deterministicNotificationId(
        'cal-evt-${created.id}-2026-12-03',
      );
      final day4Id = LocalNotificationService.deterministicNotificationId(
        'cal-evt-${created.id}-2026-12-04',
      );

      // Repeated reconciliation right now causes ZERO duplicate OS calls
      final callsBeforeIdleReconcile = osStore.zonedCalls.length;
      await s1.calendarController.reconcileReminders();
      expect(osStore.zonedCalls.length, callsBeforeIdleReconcile);

      // 2. Simulate Daywell closed/terminated across Dec 1, Dec 2, and Dec 3 deliveries:
      //    Occurrence 1 fires -> Occurrence 2 & 3 remain armed and also fire without reopening Daywell!
      osStore.simulateOsDeliveryAndRemove(day1Id);
      osStore.simulateOsDeliveryAndRemove(day2Id);
      osStore.simulateOsDeliveryAndRemove(day3Id);
      // Occurrences Dec 4 .. Dec 14 (11 future occurrences) remain armed in OS!
      expect(osStore.pending.length, 11);
      expect(osStore.pending.containsKey(day4Id), isTrue);

      // 3. Reopen/resume on Dec 3 11:00 EAT (08:00 UTC) -> replenishes Dec 15..17 without duplicating Dec 4..14!
      nowUtc = DateTime.utc(2026, 12, 3, 8, 0);
      final callsBeforeReplenish = osStore.zonedCalls.length;
      await s1.calendarController.reconcileReminders();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Only the 3 new tail occurrences (Dec 15, Dec 16, Dec 17) are scheduled!
      expect(osStore.zonedCalls.length - callsBeforeReplenish, 3);
      expect(osStore.pending.length, 14);
      expect(osStore.pending.containsKey(day1Id), isFalse);
      expect(osStore.pending.containsKey(day2Id), isFalse);
      expect(osStore.pending.containsKey(day3Id), isFalse);
      expect(
        osStore.pending.containsKey(
          LocalNotificationService.deterministicNotificationId(
            'cal-evt-${created.id}-2026-12-17',
          ),
        ),
        isTrue,
      );
      // Verify stored event date/recurrence were NOT mutated by scheduling
      final stored = s1.calendarController.state.events
          .firstWhere((e) => e.id == created.id);
      expect(stored.dateIso, '2026-12-01');
      expect(stored.recurrence, 'daily');

      // 4. Edit recurring rule from 'daily' -> 'weekly' -> stale daily alarms cancelled, weekly armed
      await s1.calendarController.updateEvent(
        stored.copyWith(
            recurrence: 'weekly', startTime: '14:00', endTime: '15:00'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        osStore.pending.length,
        CalendarReminderEngine.weeklyRecurrenceWindowCount,
      );
      expect(
        osStore.zonedCalls.last.scheduledDate.hour,
        14,
      );
      // Dec 4 was a daily occurrence not on the weekly schedule -> cancelled from OS!
      expect(osStore.pending.containsKey(day4Id), isFalse);

      // 5. Delete recurring event -> ALL pending occurrence alarms are cancelled!
      await s1.calendarController.deleteEvent(created.id);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(osStore.pending.isEmpty, isTrue);

      await s1.disposeAsync();
    });

    test(
        'Quiet hours, Calendar category disable/re-enable, and Android permission denial/recovery remain safe across rolling recurring schedules',
        () async {
      final nowUtc = DateTime.utc(2026, 12, 1, 5, 0); // 08:00 EAT
      var currentDiag = const NotificationPermissionDiagnostics(
        sdkInt: 34,
        areNotificationsEnabled: false,
        postNotificationsGranted: false,
        requestedBefore: true,
        shouldShowRationale: true,
      );
      final osStore = _FakeOsAlarmStore();
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized();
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

      // 1. Permission denied: recurring event preference saved, zero OS alarms scheduled
      final evt = await state.calendarController.createEvent(
        title: 'Weekly Sync',
        dateIso: '2026-12-01',
        startTime: '22:30',
        endTime: '23:00',
        hasReminder: true,
        recurrence: 'weekly',
      );
      expect(evt, isNotNull);
      expect(evt!.hasReminder, isTrue);
      expect(osStore.pending.isEmpty, isTrue);

      // 2. Enable quiet hours (22:00-07:00 EAT), then grant permission -> still suppressed with 0 catch-up alarms!
      await state.notificationsController.setQuietHours(
        enabled: true,
        startTime: '22:00',
        endTime: '07:00',
      );
      currentDiag = enabledDiag;
      await state.notificationsController.refreshPermissionStatus();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(osStore.pending.isEmpty, isTrue);

      // 3. Disable quiet hours -> full weekly rolling window arms immediately
      await state.notificationsController.setQuietHours(enabled: false);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        osStore.pending.length,
        CalendarReminderEngine.weeklyRecurrenceWindowCount,
      );

      // 4. Disable Calendar category -> ALL 12 weekly occurrence alarms cancelled immediately
      await state.notificationsController.setCategoryEnabled(
        NotificationCategory.calendar,
        false,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(osStore.pending.isEmpty, isTrue);

      // 5. Re-enable Calendar category -> ALL 12 weekly occurrence alarms re-arm cleanly
      await state.notificationsController.setCategoryEnabled(
        NotificationCategory.calendar,
        true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        osStore.pending.length,
        CalendarReminderEngine.weeklyRecurrenceWindowCount,
      );
    });
  });
}
