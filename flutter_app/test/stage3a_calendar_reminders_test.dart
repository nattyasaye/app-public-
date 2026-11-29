import 'package:drift/native.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/calendar_repository.dart';
import 'package:personal_management_app/domain/calendar/calendar_models.dart';
import 'package:personal_management_app/domain/calendar/calendar_reminder_engine.dart';
import 'package:personal_management_app/services/notifications/local_notification_service.dart';
import 'package:timezone/timezone.dart' as tz;

import 'support/sqlite_test_helper.dart';

class _FakeCalendarNotificationService implements ICalendarNotificationService {
  int initializeCalls = 0;
  int permissionRequests = 0;
  int cancelAllCalls = 0;
  bool permissionResult = true;

  final List<String> callLog = <String>[];
  final List<
      ({
        String id,
        String title,
        String body,
        DateTime scheduledDateUtc,
        String? payload,
      })> calendarScheduledCalls = [];
  final List<
      ({
        String id,
        String title,
        String body,
        DateTime scheduledDateUtc,
        String? payload,
      })> genericScheduledCalls = [];
  final List<String> cancelledIds = <String>[];

  @override
  Future<void> initialize() async {
    initializeCalls += 1;
  }

  @override
  Future<bool> requestPermissions() async {
    permissionRequests += 1;
    return permissionResult;
  }

  @override
  Future<void> scheduleCalendarEventReminder({
    required String id,
    required String title,
    required String body,
    required DateTime scheduledDateUtc,
    String? payload,
  }) async {
    callLog.add('scheduleCalendar:$id');
    calendarScheduledCalls.add((
      id: id,
      title: title,
      body: body,
      scheduledDateUtc: scheduledDateUtc.toUtc(),
      payload: payload,
    ));
  }

  @override
  Future<void> scheduleReminder({
    required String id,
    required String title,
    required String body,
    required DateTime scheduledDateUtc,
    String? payload,
  }) async {
    callLog.add('scheduleGeneric:$id');
    genericScheduledCalls.add((
      id: id,
      title: title,
      body: body,
      scheduledDateUtc: scheduledDateUtc.toUtc(),
      payload: payload,
    ));
  }

  @override
  Future<void> cancelReminder(String id) async {
    callLog.add('cancel:$id');
    cancelledIds.add(id);
  }

  final List<Set<String>> staleCleanupCalls = <Set<String>>[];

  @override
  Future<void> cancelStaleCalendarReminders(Set<String> activeEventIds) async {
    staleCleanupCalls.add(Set<String>.from(activeEventIds));
    callLog.add('cleanupStale:${activeEventIds.length}');
  }

  @override
  Future<void> cancelAllReminders() async {
    cancelAllCalls += 1;
  }
}

class _FakeGenericNotificationService implements INotificationService {
  bool permissionResult = true;
  final List<String> scheduledIds = <String>[];
  final List<String> cancelledIds = <String>[];

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestPermissions() async => permissionResult;

  @override
  Future<void> scheduleReminder({
    required String id,
    required String title,
    required String body,
    required DateTime scheduledDateUtc,
    String? payload,
  }) async {
    scheduledIds.add(id);
  }

  @override
  Future<void> cancelReminder(String id) async {
    cancelledIds.add(id);
  }

  @override
  Future<void> cancelAllReminders() async {}
}

CalendarEventEntity _makeEvent({
  required String id,
  required String title,
  required String dateIso,
  String? endDateIso,
  String? startTime = '10:00',
  String? endTime = '11:00',
  bool isAllDay = false,
  String category = 'personal',
  bool hasReminder = true,
  String? notes,
  String? location,
}) {
  final ts = DateTime.utc(2026, 11, 20, 8, 0);
  return CalendarEventEntity(
    id: id,
    title: title,
    dateIso: dateIso,
    endDateIso: endDateIso,
    startTime: isAllDay ? null : startTime,
    endTime: isAllDay ? null : endTime,
    isAllDay: isAllDay,
    category: category,
    hasReminder: hasReminder,
    notes: notes,
    location: location,
    createdAt: ts,
    updatedAt: ts,
  );
}

void main() {
  configureSqliteForHostTests();

  group('Stage 3A — Calendar Event Reminders (Flutter Domain & Controller)',
      () {
    test(
      '1. CalendarReminderEngine resolves Ethiopia UTC+3 times, 9:00 AM EAT all-day default, single multi-day trigger, and skips past triggers',
      () {
        final nowUtc = DateTime.utc(2026, 11, 28, 7, 0); // 10:00 EAT on Nov 28

        // Timed event on future day in EAT (14:30 EAT == 11:30 UTC)
        final timed = _makeEvent(
          id: 'timed-1',
          title: 'Clinic Visit',
          dateIso: '2026-11-29',
          startTime: '14:30',
          endTime: '15:30',
          location: 'Bole',
        );
        final timedSpec = CalendarReminderEngine.buildScheduleSpec(
          timed,
          nowUtc: nowUtc,
        );
        expect(timedSpec, isNotNull);
        expect(timedSpec!.notificationKey, 'cal-evt-timed-1');
        expect(timedSpec.payload, 'calendar:timed-1');
        expect(timedSpec.usesMorningDefault, isFalse);
        expect(timedSpec.triggerUtc, DateTime.utc(2026, 11, 29, 11, 30));
        expect(timedSpec.body, contains('2:30 PM EAT'));
        expect(timedSpec.body, contains('Bole'));

        // All-day multi-day event uses 9:00 AM EAT (06:00 UTC) anchored on startDate
        final allDayMulti = _makeEvent(
          id: 'multi-1',
          title: 'Annual Summit',
          dateIso: '2026-12-02',
          endDateIso: '2026-12-04',
          isAllDay: true,
        );
        final allDaySpec = CalendarReminderEngine.buildScheduleSpec(
          allDayMulti,
          nowUtc: nowUtc,
        );
        expect(allDaySpec, isNotNull);
        expect(allDaySpec!.usesMorningDefault, isTrue);
        expect(allDaySpec.triggerUtc, DateTime.utc(2026, 12, 2, 6, 0));
        expect(allDaySpec.body, contains('9:00 AM EAT'));

        // Past event (08:00 EAT on Nov 28 == 05:00 UTC < 07:00 UTC) must skip cleanly
        final pastSameDay = _makeEvent(
          id: 'past-1',
          title: 'Morning Coffee',
          dateIso: '2026-11-28',
          startTime: '08:00',
        );
        expect(
          CalendarReminderEngine.buildScheduleSpec(
            pastSameDay,
            nowUtc: nowUtc,
          ),
          isNull,
        );

        // Disabled reminder produces null
        final disabled = _makeEvent(
          id: 'off-1',
          title: 'Silent Note',
          dateIso: '2026-12-05',
          hasReminder: false,
        );
        expect(
          CalendarReminderEngine.buildScheduleSpec(disabled, nowUtc: nowUtc),
          isNull,
        );

        // Plan reconciliation produces only 1 entry for multi-day + isNoOp when unchanged
        final planInitial = CalendarReminderEngine.planReconciliation(
          events: [timed, allDayMulti, pastSameDay, disabled],
          trackedSchedules: const {},
          nowUtc: nowUtc,
        );
        expect(planInitial.keysToCancel, isEmpty);
        expect(planInitial.specsToSchedule.length, 2);

        final tracked = <String, CalendarReminderScheduleSignature>{
          for (final spec in planInitial.specsToSchedule)
            spec.notificationKey: spec.signature,
        };
        final editedUnrelated = _makeEvent(
          id: 'timed-1',
          title: 'Clinic Visit',
          dateIso: '2026-11-29',
          startTime: '14:30',
          endTime: '16:00',
          category: 'health',
          notes: 'Bring folder',
          location: 'Bole',
        );
        final noOpPlan = CalendarReminderEngine.planReconciliation(
          events: [editedUnrelated, allDayMulti],
          trackedSchedules: tracked,
          nowUtc: nowUtc,
        );
        expect(noOpPlan.isNoOp, isTrue);
      },
    );

    test(
      '2. CalendarController create, edit (cancel before replace, no duplicate on unrelated fields), toggle off, and delete lifecycle',
      () async {
        var fakeNowUtc = DateTime.utc(2026, 11, 28, 7, 0);
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final repo = DriftCalendarRepository(db);
        final notif = _FakeCalendarNotificationService();
        final controller = CalendarController(
          repository: repo,
          notificationService: notif,
          nowUtcProvider: () => fakeNowUtc,
        );
        addTearDown(() async {
          controller.dispose();
          await db.close();
        });

        await controller.loadAll();

        // Disabled reminder on create schedules nothing
        final silent = await controller.createEvent(
          title: 'Quiet Milestone',
          dateIso: '2026-12-01',
          startTime: '11:00',
          endTime: '12:00',
          hasReminder: false,
        );
        expect(silent, isNotNull);
        expect(notif.calendarScheduledCalls, isEmpty);
        expect(controller.scheduledReminderCount, 0);

        // Enabled reminder on create schedules exactly 1 notification
        fakeNowUtc = fakeNowUtc.add(const Duration(seconds: 5));
        final meeting = await controller.createEvent(
          title: 'Budget Sync',
          dateIso: '2026-12-02',
          startTime: '15:00',
          endTime: '16:00',
          hasReminder: true,
        );
        expect(meeting, isNotNull);
        expect(notif.calendarScheduledCalls.length, 1);
        expect(controller.scheduledReminderCount, 1);
        final expectedKey = CalendarReminderEngine.notificationKey(meeting!.id);
        expect(notif.calendarScheduledCalls.single.id, expectedKey);

        // Editing unrelated field (notes/category) emits zero extra schedule or cancel calls
        notif.callLog.clear();
        await controller.updateEvent(
          meeting.copyWith(notes: 'Added agenda notes', category: 'work'),
        );
        expect(notif.callLog, isEmpty);
        expect(controller.scheduledReminderCount, 1);

        // Editing startTime cancels prior notification BEFORE rescheduling replacement
        await controller.updateEvent(
          meeting.copyWith(startTime: '16:30', endTime: '17:30'),
        );
        expect(
          notif.callLog,
          ['cancel:$expectedKey', 'scheduleCalendar:$expectedKey'],
        );
        expect(
          notif.calendarScheduledCalls.last.scheduledDateUtc,
          DateTime.utc(2026, 12, 2, 13, 30),
        );

        // Toggling hasReminder off cancels pending notification
        notif.callLog.clear();
        final meetingOff = controller.state.events.firstWhere(
          (e) => e.id == meeting.id,
        );
        await controller.updateEvent(meetingOff.copyWith(hasReminder: false));
        expect(notif.callLog, ['cancel:$expectedKey']);
        expect(controller.scheduledReminderCount, 0);

        // Re-enable and then delete event -> cancels pending notification
        final meetingOn = controller.state.events.firstWhere(
          (e) => e.id == meeting.id,
        );
        await controller.updateEvent(meetingOn.copyWith(hasReminder: true));
        expect(controller.scheduledReminderCount, 1);

        notif.callLog.clear();
        await controller.deleteEvent(meeting.id);
        expect(notif.callLog, contains('cancel:$expectedKey'));
        expect(controller.scheduledReminderCount, 0);
      },
    );

    test(
      '3. Permission denial saves hasReminder cleanly, exposes notice, and reconciles when later granted; startup & restore avoid duplicates',
      () async {
        final fakeNowUtc = DateTime.utc(2026, 11, 28, 7, 0);
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final repo = DriftCalendarRepository(db);
        final notif = _FakeCalendarNotificationService()
          ..permissionResult = false;
        final controller = CalendarController(
          repository: repo,
          notificationService: notif,
          nowUtcProvider: () => fakeNowUtc,
        );
        addTearDown(() async {
          controller.dispose();
          await db.close();
        });

        await controller.loadAll();

        final savedWhileDenied = await controller.createEvent(
          title: 'Pay Rent',
          dateIso: '2026-12-03',
          isAllDay: true,
          hasReminder: true,
        );
        expect(savedWhileDenied, isNotNull);
        expect(savedWhileDenied!.hasReminder, isTrue);
        expect(
          controller.state.notificationPermissionStatus,
          CalendarNotificationPermissionStatus.denied,
        );
        expect(controller.state.reminderNoticeMessage, isNotNull);
        expect(notif.calendarScheduledCalls, isEmpty);
        expect(controller.scheduledReminderCount, 0);

        // Grant permission later -> banner clears and saved future reminder schedules automatically
        notif.permissionResult = true;
        final granted = await controller.requestNotificationPermission();
        expect(granted, isTrue);
        expect(controller.state.reminderNoticeMessage, isNull);
        expect(controller.scheduledReminderCount, 1);
        expect(notif.calendarScheduledCalls.length, 1);

        // Repeating loadAll() without changes must not duplicate schedule calls
        final countBeforeReload = notif.calendarScheduledCalls.length;
        await controller.loadAll();
        expect(notif.calendarScheduledCalls.length, countBeforeReload);

        // Restore/purge reconciliation with clearTrackedFirst cancels & re-arms cleanly
        await controller.reconcileReminders(clearTrackedFirst: true);
        expect(notif.calendarScheduledCalls.length, countBeforeReload + 1);
        expect(controller.scheduledReminderCount, 1);
      },
    );

    test(
      '4. Fallback generic INotificationService and LocalNotificationService channel constant',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final repo = DriftCalendarRepository(db);
        final genericNotif = _FakeGenericNotificationService();
        final controller = CalendarController(
          repository: repo,
          notificationService: genericNotif,
          nowUtcProvider: () => DateTime.utc(2026, 11, 28, 7, 0),
        );
        addTearDown(() async {
          controller.dispose();
          await db.close();
        });

        await controller.loadAll();
        final created = await controller.createEvent(
          title: 'Fallback Service Test',
          dateIso: '2026-12-04',
          isAllDay: true,
          hasReminder: true,
        );
        expect(created, isNotNull);
        expect(
          genericNotif.scheduledIds,
          [CalendarReminderEngine.notificationKey(created!.id)],
        );
        expect(
          LocalNotificationService.calendarChannelId,
          CalendarReminderEngine.calendarReminderChannelId,
        );
      },
    );

    test(
      '5. LocalNotificationService schedules persistent OS Calendar alerts in Africa/Addis_Ababa (inexactAllowWhileIdle), cleans stale OS alarms, and preserves Task timer scheduling',
      () async {
        final fakeNowUtc = DateTime.utc(2026, 11, 28, 7, 0); // 10:00 EAT
        final ops = <String>[];
        final List<
            ({
              int id,
              String title,
              String body,
              tz.TZDateTime scheduledDate,
              NotificationDetails notificationDetails,
              AndroidScheduleMode androidScheduleMode,
              UILocalNotificationDateInterpretation
                  uiLocalNotificationDateInterpretation,
              String? payload,
            })> zonedCalls = [];
        final cancelledIntIds = <int>[];
        var pendingList = <PendingNotificationRequest>[
          const PendingNotificationRequest(
            101,
            'Old Deleted Event',
            'Yesterday',
            'calendar:deleted-evt',
          ),
          const PendingNotificationRequest(
            202,
            'Pay Water Bill',
            'Task',
            'task:task-1',
          ),
        ];

        Future<void> fakeZonedSchedule({
          required int id,
          required String title,
          required String body,
          required tz.TZDateTime scheduledDate,
          required NotificationDetails notificationDetails,
          required AndroidScheduleMode androidScheduleMode,
          required UILocalNotificationDateInterpretation
              uiLocalNotificationDateInterpretation,
          String? payload,
        }) async {
          ops.add('zonedSchedule:$id');
          zonedCalls.add((
            id: id,
            title: title,
            body: body,
            scheduledDate: scheduledDate,
            notificationDetails: notificationDetails,
            androidScheduleMode: androidScheduleMode,
            uiLocalNotificationDateInterpretation:
                uiLocalNotificationDateInterpretation,
            payload: payload,
          ));
        }

        final service = LocalNotificationService(
          nowUtcProvider: () => fakeNowUtc,
          zonedScheduleOverride: fakeZonedSchedule,
          cancelOverride: (int id) async {
            ops.add('cancel:$id');
            cancelledIntIds.add(id);
          },
          pendingRequestsOverride: () async => pendingList,
        );
        addTearDown(service.dispose);

        // Timed event: 2026-11-29 14:30 EAT (11:30 UTC)
        final timedEvent = _makeEvent(
          id: 'evt-timed',
          title: 'Doctor',
          dateIso: '2026-11-29',
          startTime: '14:30',
          endTime: '15:30',
        );
        final rawTimedSpec = CalendarReminderEngine.buildScheduleSpec(
          timedEvent,
          nowUtc: fakeNowUtc,
        );
        final timedSpec = rawTimedSpec!;
        await service.scheduleCalendarEventReminder(
          id: timedSpec.notificationKey,
          title: timedSpec.title,
          body: timedSpec.body,
          scheduledDateUtc: timedSpec.triggerUtc,
          payload: timedSpec.payload,
        );

        final expectedTimedId =
            LocalNotificationService.deterministicNotificationId(
          timedSpec.notificationKey,
        );
        expect(
          ops,
          ['cancel:$expectedTimedId', 'zonedSchedule:$expectedTimedId'],
        );
        expect(service.activeScheduledTimerCount, 0);
        expect(zonedCalls.length, 1);
        final timedCall = zonedCalls.single;
        expect(timedCall.scheduledDate.location.name, 'Africa/Addis_Ababa');
        expect(timedCall.scheduledDate.year, 2026);
        expect(timedCall.scheduledDate.month, 11);
        expect(timedCall.scheduledDate.day, 29);
        expect(timedCall.scheduledDate.hour, 14);
        expect(timedCall.scheduledDate.minute, 30);
        expect(
          timedCall.androidScheduleMode,
          AndroidScheduleMode.inexactAllowWhileIdle,
        );
        expect(
          timedCall.uiLocalNotificationDateInterpretation,
          UILocalNotificationDateInterpretation.absoluteTime,
        );
        expect(
          timedCall.notificationDetails.android?.channelId,
          LocalNotificationService.calendarChannelId,
        );
        expect(timedCall.payload, 'calendar:evt-timed');

        // All-day event defaults to 9:00 AM Africa/Addis_Ababa
        final allDayEvent = _makeEvent(
          id: 'evt-allday',
          title: 'Conference',
          dateIso: '2026-12-01',
          endDateIso: '2026-12-03',
          isAllDay: true,
        );
        final rawAllDaySpec = CalendarReminderEngine.buildScheduleSpec(
          allDayEvent,
          nowUtc: fakeNowUtc,
        );
        final allDaySpec = rawAllDaySpec!;
        await service.scheduleCalendarEventReminder(
          id: allDaySpec.notificationKey,
          title: allDaySpec.title,
          body: allDaySpec.body,
          scheduledDateUtc: allDaySpec.triggerUtc,
          payload: allDaySpec.payload,
        );
        expect(zonedCalls.length, 2);
        expect(
          zonedCalls.last.scheduledDate.location.name,
          'Africa/Addis_Ababa',
        );
        expect(zonedCalls.last.scheduledDate.hour, 9);
        expect(zonedCalls.last.scheduledDate.minute, 0);

        // Past trigger cancels existing OS alarm and never schedules
        ops.clear();
        await service.scheduleCalendarEventReminder(
          id: timedSpec.notificationKey,
          title: timedSpec.title,
          body: timedSpec.body,
          scheduledDateUtc: fakeNowUtc.subtract(const Duration(minutes: 1)),
          payload: timedSpec.payload,
        );
        expect(ops, ['cancel:$expectedTimedId']);
        expect(zonedCalls.length, 2);

        // Stale OS cleanup removes deleted 'calendar:...' requests without touching 'task:...'
        cancelledIntIds.clear();
        pendingList = <PendingNotificationRequest>[
          const PendingNotificationRequest(
            101,
            'Deleted Event',
            'Old',
            'calendar:deleted-evt',
          ),
          PendingNotificationRequest(
            LocalNotificationService.deterministicNotificationId(
              allDaySpec.notificationKey,
            ),
            'Conference',
            allDaySpec.body,
            'calendar:evt-allday',
          ),
          const PendingNotificationRequest(
            202,
            'Pay Water Bill',
            'Task',
            'task:task-1',
          ),
        ];
        await service.cancelStaleCalendarReminders({'evt-allday'});
        expect(cancelledIntIds, [101]);

        // Task reminder scheduling behavior stays untouched (in-session timer, zero zonedSchedule calls)
        await service.scheduleReminder(
          id: 'task-rem-1',
          title: 'Task Reminder',
          body: 'Submit report',
          scheduledDateUtc: fakeNowUtc.add(const Duration(hours: 2)),
          payload: 'task:task-1',
        );
        expect(service.activeScheduledTimerCount, 1);
        expect(zonedCalls.length, 2);
      },
    );

    test(
      '6. Controller startup reconciliation cleans orphaned OS Calendar alarms once without duplicating schedules',
      () async {
        final fakeNowUtc = DateTime.utc(2026, 11, 28, 7, 0);
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final repo = DriftCalendarRepository(db);
        await repo.createEvent(
          _makeEvent(
            id: 'evt-kept',
            title: 'Kept Event',
            dateIso: '2026-12-06',
            startTime: '11:00',
            endTime: '12:00',
          ),
        );

        final notif = _FakeCalendarNotificationService();
        final controller = CalendarController(
          repository: repo,
          notificationService: notif,
          nowUtcProvider: () => fakeNowUtc,
        );
        addTearDown(() async {
          controller.dispose();
          await db.close();
        });

        await controller.loadAll();
        expect(notif.staleCleanupCalls, [{'evt-kept'}]);
        expect(notif.calendarScheduledCalls.length, 1);

        // Reloading unchanged events in-session neither cleans OS orphans nor re-schedules
        await controller.loadAll();
        expect(notif.staleCleanupCalls.length, 1);
        expect(notif.calendarScheduledCalls.length, 1);
      },
    );
  });
}
