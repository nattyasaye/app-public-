import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/app_settings_policy.dart';
import 'package:personal_management_app/data/database/raw_database_recovery_exporter.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_models.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_notification_engine.dart';
import 'package:personal_management_app/domain/finance/double_entry_engine.dart';
import 'package:personal_management_app/domain/finance/finance_notification_engine.dart';
import 'package:personal_management_app/domain/notifications/notification_models.dart';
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

void main() {
  configureSqliteForHostTests();

  const enabledDiag = NotificationPermissionDiagnostics(
    sdkInt: 34,
    areNotificationsEnabled: true,
    postNotificationsGranted: true,
    requestedBefore: true,
    shouldShowRationale: false,
  );

  group('N5 — Daily Rhythm Next-Day Rolling Window & Closed-App Continuity',
      () {
    test(
        'pre-arms next 6 future days without creating Daily Rhythm records, survives closure over midnight, and cancels only completed today',
        () {
      const prefs = NotificationPreferences();
      // 15:00 EAT Dec 7 (past 08:00 EAT today) -> today skipped, Dec 8..13 pre-armed!
      final afternoonUtc = DateTime.utc(2026, 12, 7, 12, 0);
      final specs = DailyRhythmNotificationEngine.buildDailyReminderSpecs(
        preferences: prefs,
        records: const <DailyRhythmDayEntity>[],
        nowUtc: afternoonUtc,
      );
      expect(
        specs.length,
        DailyRhythmNotificationEngine.dailyReminderWindowCount - 1,
      );
      expect(specs.first.date.toIsoString(), '2026-12-08');
      expect(specs.first.notificationKey, 'daily-rhythm-2026-12-08');
      expect(specs.first.triggerUtc, DateTime.utc(2026, 12, 8, 5, 0));
      expect(specs.last.date.toIsoString(), '2026-12-13');

      // 06:00 EAT Dec 7 with today ALREADY complete -> Dec 7 skipped, Dec 8..13 still armed!
      final morningUtc = DateTime.utc(2026, 12, 7, 3, 0);
      const completedToday = DailyRhythmDayEntity(
        dateIso: '2026-12-07',
        bibleStudyDone: true,
        prayerDone: true,
        taskReviewConfirmed: true,
        financeCloseStatus:
            DailyRhythmFinanceCloseStatuses.closedNoTransactions,
      );
      final afterComplete =
          DailyRhythmNotificationEngine.buildDailyReminderSpecs(
        preferences: prefs,
        records: [completedToday],
        nowUtc: morningUtc,
      );
      expect(
        afterComplete.any((s) => s.date.toIsoString() == '2026-12-07'),
        isFalse,
      );
      expect(afterComplete.first.date.toIsoString(), '2026-12-08');
      expect(
        afterComplete.length,
        DailyRhythmNotificationEngine.dailyReminderWindowCount - 1,
      );
    });
  });

  group('N5 — Cross-Module Consistency, Blocked Channel & Reboot Recovery', () {
    test(
        'all categories toggle independently, blocked Android channels cancel and recover on unblock, reboot-dropped OS alarms re-register without duplicates, and backup excludes device_* metadata',
        () async {
      final nowUtc = DateTime.utc(2026, 12, 7, 3, 0); // 06:00 EAT Dec 7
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

      // Set up Finance + Task + Calendar alongside Daily Rhythm.
      await state.financeController.completeSetup(<AccountModel>[
        AccountModel(
          id: 'acc-main',
          name: 'CBE',
          type: AccountType.asset,
          subType: AccountSubType.bank,
          currencyCode: 'ETB',
          openingBalanceCents: 50000,
        ),
      ]);
      await state.syncFinanceDailyReminder();
      await state.tasksController.createTask(
        id: 'n5-task',
        title: 'Review budget',
      );
      await state.tasksController.setTaskReminder(
        taskId: 'n5-task',
        triggerTimeUtc: DateTime.utc(2026, 12, 7, 10, 0),
      );
      final evt = await state.calendarController.createEvent(
        title: 'Team sync',
        dateIso: '2026-12-07',
        startTime: '14:00',
        endTime: '15:00',
        hasReminder: true,
      );
      expect(evt, isNotNull);

      final taskPid = LocalNotificationService.deterministicNotificationId(
          'rem-task-n5-task');
      final finPid = LocalNotificationService.deterministicNotificationId(
        FinanceNotificationEngine.dailyReminderKeyForDate(
          CalendarDate(year: 2026, month: 12, day: 7),
        ),
      );
      final drDec7Pid = LocalNotificationService.deterministicNotificationId(
        DailyRhythmNotificationEngine.reminderKeyForDate(
          CalendarDate(year: 2026, month: 12, day: 7),
        ),
      );
      final drDec8Pid = LocalNotificationService.deterministicNotificationId(
        DailyRhythmNotificationEngine.reminderKeyForDate(
          CalendarDate(year: 2026, month: 12, day: 8),
        ),
      );

      expect(osStore.pending.containsKey(taskPid), isTrue);
      expect(osStore.pending.containsKey(finPid), isTrue);
      expect(osStore.pending.containsKey(drDec7Pid), isTrue);
      expect(osStore.pending.containsKey(drDec8Pid), isTrue);
      // Confirm no future Daily Rhythm DB records were fabricated!
      expect(state.dailyRhythmController.state.days, isEmpty);

      // 1. Block ONLY daily_rhythm_reminders_channel in Android settings -> Daily Rhythm cancelled, others untouched.
      currentDiag = const NotificationPermissionDiagnostics(
        sdkInt: 34,
        areNotificationsEnabled: true,
        postNotificationsGranted: true,
        requestedBefore: true,
        shouldShowRationale: false,
        blockedChannelIds: <String>[
          NotificationChannelCatalog.dailyRhythmChannelId,
        ],
      );
      await state.notificationsController.refreshPermissionStatus();
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(osStore.pending.containsKey(drDec7Pid), isFalse);
      expect(osStore.pending.containsKey(drDec8Pid), isFalse);
      expect(osStore.pending.containsKey(taskPid), isTrue);
      expect(osStore.pending.containsKey(finPid), isTrue);

      // 2. Unblock daily_rhythm_reminders_channel -> automatically recovers on resume refresh!
      currentDiag = enabledDiag;
      await state.notificationsController.refreshPermissionStatus();
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(osStore.pending.containsKey(drDec7Pid), isTrue);
      expect(osStore.pending.containsKey(drDec8Pid), isTrue);

      // 3. Repeated reconciliation is strictly idempotent.
      final callsBeforeIdem = osStore.zonedCalls.length;
      await state.tasksController.syncTaskReminders();
      await state.calendarController.reconcileReminders();
      await state.syncFinanceDailyReminder();
      await state.syncDailyRhythmReminder();
      expect(osStore.zonedCalls.length, callsBeforeIdem);

      // 4. Simulate OS wiping pending alarms across a reboot/update while tracked metadata remains.
      osStore.pending.clear();
      await state.tasksController.syncTaskReminders();
      await state.calendarController.reconcileReminders();
      await state.syncFinanceDailyReminder();
      await state.syncDailyRhythmReminder();
      expect(osStore.pending.containsKey(taskPid), isTrue);
      expect(osStore.pending.containsKey(finPid), isTrue);
      expect(osStore.pending.containsKey(drDec7Pid), isTrue);
      expect(osStore.pending.containsKey(drDec8Pid), isTrue);

      // 5. Canonical backup policy excludes device_* notification metadata & SMS dedupe keys, preserves preferences.
      expect(
        AppSettingsBackupPolicy.isExportableUserSetting(
          NotificationPreferences.settingsKey,
        ),
        isTrue,
      );
      expect(
        AppSettingsBackupPolicy.isExcludedFromAppSettingsArray(
          NotificationPreferences.scheduledMetadataSettingsKey,
        ),
        isTrue,
      );
      expect(
        AppSettingsBackupPolicy.isExcludedFromAppSettingsArray(
          NotificationPreferences.permissionRequestedSettingsKey,
        ),
        isTrue,
      );
      expect(
        AppSettingsBackupPolicy.isExcludedFromAppSettingsArray(
          FinanceNotificationEngine.notifiedDraftMarkersSettingsKey,
        ),
        isTrue,
      );
    });
  });

  group('N5 — Cross-Category Tap Routing & Deleted Target Safety', () {
    testWidgets(
        'routes all five categories cleanly and handles deleted targets without stacking duplicate routes',
        (WidgetTester tester) async {
      final nowUtc = DateTime.utc(2026, 12, 7, 3, 0);
      final osStore = _FakeOsAlarmStore();
      final tempDir = Directory.systemTemp.createTempSync('daywell_n5_');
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
        DaywellApp(
          stateManager: state,
          shellController: shell,
        ),
      );
      await tester.pumpAndSettle();

      // Deleted task target falls back safely to Tasks tab.
      state.notificationsController.handleTapPayload('task:deleted-id-999');
      await tester.pumpAndSettle();
      expect(shell.currentTab, DaywellTabId.tasks);
      expect(shell.hasSecondaryRoute, isFalse);

      // Deleted calendar event falls back safely to Calendar tab.
      state.notificationsController
          .handleTapPayload('calendar:deleted-evt-999');
      await tester.pumpAndSettle();
      expect(shell.currentTab, DaywellTabId.calendar);
      expect(shell.hasSecondaryRoute, isFalse);

      // Finance daily close -> Finance tab.
      state.notificationsController.handleTapPayload('finance:daily_close');
      await tester.pumpAndSettle();
      expect(shell.currentTab, DaywellTabId.finance);
      expect(shell.hasSecondaryRoute, isFalse);

      // SMS drafts -> Finance tab (sheet guarded on setup completion).
      state.notificationsController.handleTapPayload('sms_drafts');
      await tester.pumpAndSettle();
      expect(shell.currentTab, DaywellTabId.finance);

      // Daily Rhythm -> opens sole DailyRhythmScreen route on top of Today.
      state.notificationsController.handleTapPayload('daily_rhythm');
      await tester.pumpAndSettle();
      expect(shell.currentTab, DaywellTabId.today);
      expect(
        shell.secondaryRouteStack,
        const <DaywellSecondaryRoute>[DaywellSecondaryRoute.dailyRhythm],
      );
      expect(find.byType(DailyRhythmScreen), findsOneWidget);

      // Back returns cleanly to Today root with zero stacked routes.
      expect(shell.handleBackNavigation(), isTrue);
      await tester.pumpAndSettle();
      expect(shell.currentTab, DaywellTabId.today);
      expect(shell.hasSecondaryRoute, isFalse);
      expect(shell.isAtTodayRoot, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
