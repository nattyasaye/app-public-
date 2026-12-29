import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/raw_database_recovery_exporter.dart';
import 'package:personal_management_app/domain/calendar/calendar_models.dart';
import 'package:personal_management_app/domain/calendar/calendar_reminder_engine.dart';
import 'package:personal_management_app/domain/notifications/notification_models.dart';
import 'package:personal_management_app/domain/tasks/task_models.dart';
import 'package:personal_management_app/domain/tasks/task_reminder_engine.dart';
import 'package:personal_management_app/main.dart';
import 'package:personal_management_app/services/notifications/local_notification_service.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/screens/calendar_view.dart';
import 'package:personal_management_app/ui/screens/tasks_view.dart';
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
  int cancelAllCalls = 0;

  LocalNotificationService buildService({
    required DateTime Function() nowUtcProvider,
    required NotificationPermissionDiagnostics Function() diagnosticsBuilder,
    NotificationPermissionDiagnostics Function()? onRequest,
  }) {
    return LocalNotificationService(
      nowUtcProvider: nowUtcProvider,
      diagnosticsOverride: () async => diagnosticsBuilder(),
      requestPermissionOverride: onRequest != null
          ? () async => onRequest()
          : () async => diagnosticsBuilder(),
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
        cancelAllCalls += 1;
        pending.clear();
      },
    );
  }
}

void main() {
  configureSqliteForHostTests();

  group('N2 — Pure Domain Contracts (Tasks & Calendar Content / Recurrence)',
      () {
    test(
        'TaskReminderEngine.buildNotificationContent stays lock-screen safe and concise',
        () {
      final task = TaskEntity(
        id: 'task-safe-1',
        title: 'Submit VAT return',
        description: 'CONFIDENTIAL account PIN 998877 and private notes',
        scheduledDate: CalendarDate(year: 2026, month: 12, day: 10),
        scheduledTime: '14:30',
        dueDate: CalendarDate(year: 2026, month: 12, day: 12),
      );
      final triggerUtc = LocalDateTime(
              date: CalendarDate(year: 2026, month: 12, day: 10),
              hour: 13,
              minute: 30)
          .toUtcInstant();
      final reminder = TaskReminderEngine.buildReminder(
        task: task,
        triggerTimeUtc: triggerUtc,
        nowUtc: DateTime.utc(2026, 12, 1, 6, 0),
      );

      final content = TaskReminderEngine.buildNotificationContent(
        task: task,
        reminder: reminder,
      );
      expect(content.title, 'Submit VAT return');
      expect(content.body, contains('Scheduled'));
      expect(content.body, contains('EAT'));
      expect(content.body, isNot(contains('CONFIDENTIAL')));
      expect(content.body, isNot(contains('998877')));
    });

    test(
        'CalendarReminderEngine resolves single next future occurrence for daily/weekly/monthly/yearly events',
        () {
      final nowUtc = DateTime.utc(2026, 12, 5, 8, 0); // 11:00 EAT Dec 5

      final daily = CalendarEventEntity(
        id: 'evt-daily',
        title: 'Daily Standup',
        dateIso: '2026-12-01',
        startTime:
            '10:00', // 10:00 EAT -> Dec 5 already passed (11:00 EAT), next is Dec 6
        hasReminder: true,
        recurrence: 'daily',
      );
      final dailySpec = CalendarReminderEngine.buildScheduleSpec(
        daily,
        nowUtc: nowUtc,
      );
      expect(dailySpec, isNotNull);
      expect(
        dailySpec!.triggerUtc,
        LocalDateTime(
                date: CalendarDate(year: 2026, month: 12, day: 6),
                hour: 10,
                minute: 0)
            .toUtcInstant(),
      );

      final weekly = CalendarEventEntity(
        id: 'evt-weekly',
        title: 'Weekly Review',
        dateIso: '2026-11-20', // Friday
        startTime: '15:00',
        hasReminder: true,
        recurrence: 'weekly',
      );
      final weeklySpec = CalendarReminderEngine.buildScheduleSpec(
        weekly,
        nowUtc: nowUtc,
      );
      expect(weeklySpec, isNotNull);
      // Nov 20 -> Nov 27 -> Dec 4 (passed) -> Dec 11
      expect(
        weeklySpec!.triggerUtc,
        LocalDateTime(
                date: CalendarDate(year: 2026, month: 12, day: 11),
                hour: 15,
                minute: 0)
            .toUtcInstant(),
      );

      final monthly = CalendarEventEntity(
        id: 'evt-monthly',
        title: 'Rent Check',
        dateIso: '2026-01-31',
        startTime: '09:00',
        hasReminder: true,
        recurrence: 'monthly',
      );
      final monthlySpec = CalendarReminderEngine.buildScheduleSpec(
        monthly,
        nowUtc: nowUtc,
      );
      expect(monthlySpec, isNotNull);
      expect(
        monthlySpec!.triggerUtc,
        LocalDateTime(
                date: CalendarDate(year: 2026, month: 12, day: 31),
                hour: 9,
                minute: 0)
            .toUtcInstant(),
      );

      final yearly = CalendarEventEntity(
        id: 'evt-yearly',
        title: 'Annual Audit',
        dateIso: '2024-02-29',
        isAllDay: true,
        hasReminder: true,
        recurrence: 'yearly',
      );
      final yearlySpec = CalendarReminderEngine.buildScheduleSpec(
        yearly,
        nowUtc: nowUtc,
      );
      expect(yearlySpec, isNotNull);
      // 2026-02-28 passed -> 2027-02-28 at 09:00 EAT
      expect(
        yearlySpec!.triggerUtc,
        LocalDateTime(
                date: CalendarDate(year: 2027, month: 2, day: 28),
                hour: 9,
                minute: 0)
            .toUtcInstant(),
      );
    });
  });

  group('N2 — AppStateManager + OS Scheduling Integration (Tasks & Calendar)',
      () {
    Future<
        ({
          AppDatabase db,
          AppStateManager state,
          LocalNotificationService service,
          _FakeOsAlarmStore osStore,
        })> createMemoryManager({
      required DateTime Function() nowUtcProvider,
      required NotificationPermissionDiagnostics Function() diagnosticsBuilder,
      NotificationPermissionDiagnostics Function()? onRequest,
      AppDatabase? existingDb,
      _FakeOsAlarmStore? existingOsStore,
    }) async {
      final db = existingDb ?? AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized();
      if (existingDb == null) {
        await db.writeAppSetting(
          NotificationPreferences.settingsKey,
          const NotificationPreferences(dailyRhythmEnabled: false)
              .toJsonString(),
        );
      }
      final osStore = existingOsStore ?? _FakeOsAlarmStore();
      final service = osStore.buildService(
        nowUtcProvider: nowUtcProvider,
        diagnosticsBuilder: diagnosticsBuilder,
        onRequest: onRequest,
      );
      final state = AppStateManager(
        db: db,
        notificationService: service,
        nowUtcProvider: nowUtcProvider,
      );
      await state.initialize();
      return (db: db, state: state, service: service, osStore: osStore);
    }

    test(
        'Tasks reminders use persistent OS zonedSchedule, lock-screen safe copy, cancel on complete/archive/delete, and carry over recurring tasks',
        () async {
      final nowUtc = DateTime.utc(2026, 12, 1, 7, 0); // 10:00 EAT
      const enabledDiag = NotificationPermissionDiagnostics(
        sdkInt: 34,
        areNotificationsEnabled: true,
        postNotificationsGranted: true,
        requestedBefore: true,
        shouldShowRationale: false,
      );

      final h = await createMemoryManager(
        nowUtcProvider: () => nowUtc,
        diagnosticsBuilder: () => enabledDiag,
      );
      addTearDown(() async {
        await h.state.disposeAsync();
      });

      final triggerA = DateTime.utc(2026, 12, 2, 11, 0); // Dec 2 14:00 EAT
      final task = await h.state.tasksController.createTask(
        id: 'n2-task-1',
        title: 'File tax declaration',
        description: 'Sensitive private note 12345',
        scheduledDate: CalendarDate(year: 2026, month: 12, day: 2),
        scheduledTime: '14:30',
        dueDate: CalendarDate(year: 2026, month: 12, day: 2),
        recurrenceRule: 'weekly',
        recurrenceConfig: const TaskRecurrenceConfig(
          frequency: 'weekly',
          interval: 1,
          repeatFrom: 'due_date',
        ),
        reminderTriggerUtc: triggerA,
      );
      expect(task, isNotNull);
      expect(h.service.activeScheduledTimerCount, 0);
      expect(h.osStore.zonedCalls.length, 1);
      final firstCall = h.osStore.zonedCalls.single;
      expect(firstCall.notificationDetails.android?.channelId,
          'task_reminders_channel');
      expect(firstCall.title, 'File tax declaration');
      expect(firstCall.body, isNot(contains('Sensitive private note')));
      expect(firstCall.payload, 'task:n2-task-1');
      expect(h.osStore.pending.containsKey(firstCall.id), isTrue);

      // Reschedule reminder time -> updates OS schedule cleanly
      final triggerB = DateTime.utc(2026, 12, 3, 8, 0); // Dec 3 11:00 EAT
      await h.state.tasksController.setTaskReminder(
        taskId: 'n2-task-1',
        triggerTimeUtc: triggerB,
      );
      expect(h.osStore.zonedCalls.length, 2);
      expect(h.osStore.pending.length, 1);
      expect(h.osStore.zonedCalls.last.scheduledDate.toUtc(), triggerB);

      // Complete recurring task -> cancels parent OS alarm and schedules next week's occurrence
      final recResult =
          await h.state.tasksController.toggleTaskWithRecurrence('n2-task-1');
      expect(recResult.generatedNextTask, isNotNull);
      final nextTaskId = recResult.generatedNextTask!.id;
      final nextPid = LocalNotificationService.deterministicNotificationId(
          'rem-task-$nextTaskId');
      expect(h.osStore.pending.containsKey(firstCall.id), isFalse);
      expect(h.osStore.pending.containsKey(nextPid), isTrue);

      // Undo completion -> cancels spawned alarm and restores parent alarm without duplicates
      await h.state.tasksController.undoGeneratedRecurrenceCompletion(
        previousTask:
            h.state.tasksController.state.findTaskById('n2-task-1')!.copyWith(
                  status: 'not_started',
                  clearCompletedAt: true,
                ),
        generatedNextTaskId: nextTaskId,
        previousReminder: TaskReminderEngine.buildReminder(
          task: task!,
          triggerTimeUtc: triggerB,
          nowUtc: nowUtc,
        ),
      );
      expect(h.osStore.pending.containsKey(nextPid), isFalse);
      expect(h.osStore.pending.containsKey(firstCall.id), isTrue);

      // Archive -> cancels OS alarm; Restore -> re-arms OS alarm
      await h.state.tasksController.archiveTask('n2-task-1');
      expect(h.osStore.pending.isEmpty, isTrue);
      await h.state.tasksController.restoreTask('n2-task-1');
      expect(h.osStore.pending.containsKey(firstCall.id), isTrue);

      // Remove reminder -> cancels OS alarm cleanly
      await h.state.tasksController.removeTaskReminder('n2-task-1');
      expect(h.osStore.pending.isEmpty, isTrue);
    });

    test(
        'Quiet hours (22:00-07:00 EAT) suppresses Tasks & Calendar alarms inside window without catch-up flood, and turning quiet hours off re-arms future items',
        () async {
      final nowUtc = DateTime.utc(2026, 12, 1, 7, 0); // 10:00 EAT
      const enabledDiag = NotificationPermissionDiagnostics(
        sdkInt: 34,
        areNotificationsEnabled: true,
        postNotificationsGranted: true,
        requestedBefore: true,
        shouldShowRationale: false,
      );

      final h = await createMemoryManager(
        nowUtcProvider: () => nowUtc,
        diagnosticsBuilder: () => enabledDiag,
      );
      addTearDown(() async {
        await h.state.disposeAsync();
      });

      // Enable quiet hours 22:00-07:00 EAT BEFORE creating events/tasks
      await h.state.notificationsController.setQuietHours(
        enabled: true,
        startTime: '22:00',
        endTime: '07:00',
      );
      await Future<void>.delayed(Duration.zero);

      // Task at 23:00 EAT (20:00 UTC) -> inside quiet hours -> suppressed
      await h.state.tasksController.createTask(
        id: 't-quiet',
        title: 'Night task',
        dueDate: CalendarDate(year: 2026, month: 12, day: 1),
        reminderTriggerUtc: DateTime.utc(2026, 12, 1, 20, 0),
      );
      // Task at 14:00 EAT (11:00 UTC) -> outside quiet hours -> scheduled
      await h.state.tasksController.createTask(
        id: 't-day',
        title: 'Day task',
        dueDate: CalendarDate(year: 2026, month: 12, day: 2),
        reminderTriggerUtc: DateTime.utc(2026, 12, 2, 11, 0),
      );

      // Calendar event at 23:30 EAT (20:30 UTC) -> inside quiet hours -> suppressed
      await h.state.calendarController.createEvent(
        title: 'Late night call',
        dateIso: '2026-12-01',
        startTime: '23:30',
        endTime: '23:59',
        hasReminder: true,
      );
      // Calendar event at 10:00 EAT (07:00 UTC) -> outside quiet hours -> scheduled
      await h.state.calendarController.createEvent(
        title: 'Morning meeting',
        dateIso: '2026-12-02',
        startTime: '10:00',
        endTime: '11:00',
        hasReminder: true,
      );

      expect(h.osStore.pending.length, 2);
      expect(
        h.osStore.pending.values.map((e) => e.title),
        containsAll(<String>['Day task', 'Morning meeting']),
      );

      // Turn quiet hours OFF while items are still in the future -> quiet items re-arm immediately!
      await h.state.notificationsController.setQuietHours(enabled: false);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(h.osStore.pending.length, 4);

      // Turn quiet hours back ON -> quiet items are cancelled from OS immediately!
      await h.state.notificationsController.setQuietHours(enabled: true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(h.osStore.pending.length, 2);
      expect(
        h.osStore.pending.values.map((e) => e.title),
        containsAll(<String>['Day task', 'Morning meeting']),
      );
    });

    test(
        'Category toggles cancel OS notifications when disabled and re-arm active future items when re-enabled',
        () async {
      final nowUtc = DateTime.utc(2026, 12, 1, 7, 0);
      const enabledDiag = NotificationPermissionDiagnostics(
        sdkInt: 34,
        areNotificationsEnabled: true,
        postNotificationsGranted: true,
        requestedBefore: true,
        shouldShowRationale: false,
      );

      final h = await createMemoryManager(
        nowUtcProvider: () => nowUtc,
        diagnosticsBuilder: () => enabledDiag,
      );
      addTearDown(() async {
        await h.state.disposeAsync();
      });

      await h.state.tasksController.createTask(
        id: 't-cat',
        title: 'Task toggle test',
        dueDate: CalendarDate(year: 2026, month: 12, day: 2),
        reminderTriggerUtc: DateTime.utc(2026, 12, 2, 11, 0),
      );
      await h.state.calendarController.createEvent(
        title: 'Calendar toggle test',
        dateIso: '2026-12-02',
        startTime: '12:00',
        endTime: '13:00',
        hasReminder: true,
      );
      expect(h.osStore.pending.length, 2);

      // Disable Tasks -> Task OS alarm removed, Calendar OS alarm stays untouched
      await h.state.notificationsController.setCategoryEnabled(
        NotificationCategory.tasks,
        false,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(h.osStore.pending.length, 1);
      expect(h.osStore.pending.values.single.title, 'Calendar toggle test');

      // Disable Calendar -> all OS alarms removed
      await h.state.notificationsController.setCategoryEnabled(
        NotificationCategory.calendar,
        false,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(h.osStore.pending.isEmpty, isTrue);

      // Re-enable Tasks & Calendar -> both re-arm cleanly
      await h.state.notificationsController.setCategoryEnabled(
        NotificationCategory.tasks,
        true,
      );
      await h.state.notificationsController.setCategoryEnabled(
        NotificationCategory.calendar,
        true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(h.osStore.pending.length, 2);
    });

    test(
        'Permission denial preserves Tasks & Calendar records safely without scheduling OS alarms, and granting later reconciles them',
        () async {
      final nowUtc = DateTime.utc(2026, 12, 1, 7, 0);
      var currentDiag = const NotificationPermissionDiagnostics(
        sdkInt: 34,
        areNotificationsEnabled: false,
        postNotificationsGranted: false,
        requestedBefore: true,
        shouldShowRationale: true,
      );

      final h = await createMemoryManager(
        nowUtcProvider: () => nowUtc,
        diagnosticsBuilder: () => currentDiag,
      );
      addTearDown(() async {
        await h.state.disposeAsync();
      });

      final task = await h.state.tasksController.createTask(
        id: 't-perm',
        title: 'Task under denied permission',
        dueDate: CalendarDate(year: 2026, month: 12, day: 3),
        reminderTriggerUtc: DateTime.utc(2026, 12, 3, 10, 0),
      );
      final evt = await h.state.calendarController.createEvent(
        title: 'Event under denied permission',
        dateIso: '2026-12-03',
        startTime: '14:00',
        endTime: '15:00',
        hasReminder: true,
      );

      // Preferences and DB records saved cleanly, zero OS alarms armed
      expect(task, isNotNull);
      expect(evt, isNotNull);
      expect(evt!.hasReminder, isTrue);
      expect(h.state.tasksController.state.activeReminderCount, 1);
      expect(h.osStore.pending.isEmpty, isTrue);

      // User grants permission -> refreshing status reconciles both Tasks & Calendar!
      currentDiag = const NotificationPermissionDiagnostics(
        sdkInt: 34,
        areNotificationsEnabled: true,
        postNotificationsGranted: true,
        requestedBefore: true,
        shouldShowRationale: false,
      );
      await h.state.notificationsController.refreshPermissionStatus();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(h.osStore.pending.length, 2);
      expect(
        h.osStore.pending.values.map((e) => e.title),
        containsAll(<String>[
          'Task under denied permission',
          'Event under denied permission',
        ]),
      );
    });

    test(
        'Simulated cold restart deduplicates active OS alarms via persisted metadata and prunes stale OS alarms',
        () async {
      final nowUtc = DateTime.utc(2026, 12, 1, 7, 0);
      const enabledDiag = NotificationPermissionDiagnostics(
        sdkInt: 34,
        areNotificationsEnabled: true,
        postNotificationsGranted: true,
        requestedBefore: true,
        shouldShowRationale: false,
      );

      final osStore = _FakeOsAlarmStore();
      // Pre-seed two stale OS alarms that do not exist in DB
      osStore.pending[9991] = const PendingNotificationRequest(
        9991,
        'Deleted Task',
        'Old',
        'task:ghost-task',
      );
      osStore.pending[9992] = const PendingNotificationRequest(
        9992,
        'Deleted Event',
        'Old',
        'calendar:ghost-evt',
      );

      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized();
      await db.writeAppSetting(
        NotificationPreferences.settingsKey,
        const NotificationPreferences(dailyRhythmEnabled: false).toJsonString(),
      );

      // Session 1: Create 1 task reminder & 1 calendar reminder
      final s1Service = osStore.buildService(
        nowUtcProvider: () => nowUtc,
        diagnosticsBuilder: () => enabledDiag,
      );
      final s1 = AppStateManager(
        db: db,
        notificationService: s1Service,
        nowUtcProvider: () => nowUtc,
      );
      await s1.initialize();
      await s1.tasksController.createTask(
        id: 't-persist',
        title: 'Persisted Task',
        dueDate: CalendarDate(year: 2026, month: 12, day: 2),
        reminderTriggerUtc: DateTime.utc(2026, 12, 2, 11, 0),
      );
      await s1.calendarController.createEvent(
        title: 'Persisted Event',
        dateIso: '2026-12-02',
        startTime: '15:00',
        endTime: '16:00',
        hasReminder: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Stale OS alarms cleaned up, 2 active alarms armed, metadata persisted
      expect(osStore.cancelledIds, containsAll(<int>[9991, 9992]));
      expect(osStore.pending.length, 2);
      final zonedCountBeforeRestart = osStore.zonedCalls.length;
      expect(zonedCountBeforeRestart, 2);

      // Reopen a fresh AppStateManager + LocalNotificationService against a copied DB state or same in-memory DB?
      // Wait: s1.disposeAsync closes db if we call disposeAsync on s1. Instead detach controllers by testing persistence via snapshot restore or checking metadata + a second service on a fresh memory DB populated with exported snapshot!
      final exportedSnapshot = await s1.exportSnapshot();
      await s1.disposeAsync();

      // Session 2: Fresh DB + fresh LocalNotificationService restoring snapshot (with OS alarms already pending!)
      final db2 = AppDatabase(NativeDatabase.memory());
      await db2.ensureInitialized();
      await db2.writeAppSetting(
        NotificationPreferences.settingsKey,
        const NotificationPreferences(dailyRhythmEnabled: false).toJsonString(),
      );
      final osCountBeforeS2 = osStore.zonedCalls.length;
      final s2Service = osStore.buildService(
        nowUtcProvider: () => nowUtc,
        diagnosticsBuilder: () => enabledDiag,
      );
      final s2 = AppStateManager(
        db: db2,
        notificationService: s2Service,
        nowUtcProvider: () => nowUtc,
      );
      await s2.initialize();
      await s2.importCanonicalSnapshotDetailed(exportedSnapshot);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // After import, 2 alarms exist in OS and metadata persisted in DB2
      expect(osStore.pending.length, 2);
      expect(s2.notificationsController.scheduledMetadata.length, 2);
      final afterImportZonedCount = osStore.zonedCalls.length;
      expect(afterImportZonedCount, greaterThanOrEqualTo(osCountBeforeS2));

      // Calling loadAll / reconcile again with unchanged state + live OS pending alarms causes ZERO extra zonedSchedule calls!
      await s2.tasksController.syncTaskReminders();
      await s2.calendarController.reconcileReminders();
      expect(osStore.zonedCalls.length, afterImportZonedCount);

      await s2.disposeAsync();
    });
  });

  group(
      'N2 — Tap Routing Integration Tests (Tasks & Calendar + Deleted Fallback)',
      () {
    Future<void> disposeTestState(
      WidgetTester tester,
      AppStateManager state, {
      Directory? tempDir,
    }) async {
      await tester.runAsync(() async {
        await state.disposeAsync();
      });
      await tester.pump();
      if (tempDir != null && tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    }

    Future<void> settle(WidgetTester tester) {
      return tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 10),
      );
    }

    testWidgets(
      'Notification tap routes Calendar payloads to exact event sheet, Task payloads to exact task detail, and falls back safely when target was deleted',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(420, 880);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fakeNowUtc = DateTime.utc(2026, 12, 1, 7, 0);
        const enabledDiag = NotificationPermissionDiagnostics(
          sdkInt: 34,
          areNotificationsEnabled: true,
          postNotificationsGranted: true,
          requestedBefore: true,
          shouldShowRationale: false,
        );
        final osStore = _FakeOsAlarmStore();
        final tempDir = Directory.systemTemp.createTempSync('daywell_n2_');
        final docsDir = Directory(p.join(tempDir.path, 'docs'))..createSync();
        final supportDir = Directory(p.join(tempDir.path, 'support'))
          ..createSync();
        final db = AppDatabase(NativeDatabase.memory());
        final service = osStore.buildService(
          nowUtcProvider: () => fakeNowUtc,
          diagnosticsBuilder: () => enabledDiag,
        );
        final state = AppStateManager(
          db: db,
          recoveryExporter: RawDatabaseRecoveryExporter(
            documentsDirProvider: () async => docsDir,
            supportDirProvider: () async => supportDir,
          ),
          notificationService: service,
          nowUtcProvider: () => fakeNowUtc,
        );
        await tester.runAsync(() async {
          await db.ensureInitialized();
          await state.initialize();
        });
        addTearDown(() async {
          service.dispose();
          await disposeTestState(tester, state, tempDir: tempDir);
        });

        final task = await tester.runAsync(
          () => state.tasksController.createTask(
            id: 'tap-task-1',
            title: 'Tap Target Task',
            dueDate: CalendarDate(year: 2026, month: 12, day: 2),
            reminderTriggerUtc: DateTime.utc(2026, 12, 2, 10, 0),
          ),
        );
        final event = await tester.runAsync(
          () => state.calendarController.createEvent(
            title: 'Tap Target Event',
            dateIso: '2026-12-03',
            startTime: '14:00',
            endTime: '15:00',
            hasReminder: true,
          ),
        );
        expect(task, isNotNull);
        expect(event, isNotNull);

        final shellController = DaywellShellController();
        addTearDown(shellController.dispose);

        await tester.pumpWidget(
          DaywellApp(
            stateManager: state,
            shellController: shellController,
          ),
        );
        await settle(tester);

        // 1. Tap Calendar event notification -> selects Calendar tab, jumps to date, opens Edit Event sheet
        service.simulateNotificationTapForTesting('calendar:${event!.id}');
        await settle(tester);
        expect(shellController.currentTab, DaywellTabId.calendar);
        expect(find.byType(CalendarView), findsOneWidget);
        expect(find.text('Edit Event'), findsOneWidget);
        expect(find.text('Tap Target Event'), findsWidgets);

        // Close Edit Event sheet
        final cancelButton = find.text('Cancel');
        await tester.ensureVisible(cancelButton);
        await settle(tester);
        await tester.tap(cancelButton);
        await settle(tester);
        expect(find.text('Edit Event'), findsNothing);

        // 2. Tap deleted Calendar event notification -> lands cleanly on Calendar tab with zero crash
        service.simulateNotificationTapForTesting('calendar:deleted-evt-999');
        await settle(tester);
        expect(shellController.currentTab, DaywellTabId.calendar);
        expect(find.text('Edit Event'), findsNothing);

        // 3. Tap Task notification -> selects Tasks tab and opens task details
        service.simulateNotificationTapForTesting('task:${task!.id}');
        await settle(tester);
        expect(shellController.currentTab, DaywellTabId.tasks);
        expect(find.byType(TasksView), findsOneWidget);
        expect(find.text('Tap Target Task'), findsWidgets);

        // Dismiss task sheet/dialog if open and test deleted task tap fallback
        await Navigator.of(tester.element(find.byType(TasksView))).maybePop();
        await settle(tester);

        service.simulateNotificationTapForTesting('task:deleted-task-999');
        await settle(tester);
        expect(shellController.currentTab, DaywellTabId.tasks);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
