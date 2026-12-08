import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_management_app/application/notifications/notifications_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/app_settings_policy.dart';
import 'package:personal_management_app/data/database/database_persistence_coordinator.dart';
import 'package:personal_management_app/data/database/raw_database_recovery_exporter.dart';
import 'package:personal_management_app/domain/notifications/notification_models.dart';
import 'package:personal_management_app/domain/notifications/notification_policy_engine.dart';
import 'package:personal_management_app/main.dart';
import 'package:personal_management_app/services/notifications/local_notification_service.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/screens/more_view.dart';
import 'package:personal_management_app/ui/screens/notifications_settings_screen.dart';
import 'package:personal_management_app/ui/screens/tasks_view.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:timezone/timezone.dart' as tz;

import 'support/sqlite_test_helper.dart';

typedef _DateInterp = UILocalNotificationDateInterpretation;

typedef _ScheduledZonedCall = ({
  int id,
  String title,
  String body,
  tz.TZDateTime scheduledDate,
  NotificationDetails notificationDetails,
  String? payload,
});

typedef _ShownCall = ({
  int id,
  String title,
  String body,
  NotificationDetails notificationDetails,
  String? payload,
});

void main() {
  configureSqliteForHostTests();

  group('N1 Unified Android Notification Foundation — Pure Domain & Policy',
      () {
    test(
        'channel catalog preserves legacy IDs and covers all 5 categories calmly',
        () {
      expect(NotificationChannelCatalog.allChannels.length, 6);
      expect(
        NotificationChannelCatalog.tasksChannel.id,
        'task_reminders_channel',
      );
      expect(
        NotificationChannelCatalog.calendarChannel.id,
        'calendar_reminders_channel',
      );
      expect(
        NotificationChannelCatalog.financeChannel.id,
        'commitment_reminders_channel',
      );
      expect(
        NotificationChannelCatalog.smsDraftsChannel.id,
        'finance_sms_drafts_channel',
      );
      expect(
        NotificationChannelCatalog.dailyRhythmChannel.id,
        'daily_rhythm_reminders_channel',
      );
      expect(
        NotificationChannelCatalog.customChannel.id,
        'custom_reminders_channel',
      );
      for (final spec in NotificationChannelCatalog.allChannels) {
        expect(spec.enableVibration, isFalse);
      }
      expect(
        NotificationChannelCatalog.smsDraftsChannel.importance,
        NotificationChannelImportanceLevel.low,
      );
      expect(NotificationChannelCatalog.smsDraftsChannel.playSound, isFalse);
    });

    test(
        'permission resolution accurately maps all 5 Android permission states',
        () {
      final now = DateTime.utc(2026, 12, 1, 10, 0);

      final notRequested = NotificationPolicyEngine.resolvePermissionSnapshot(
        const NotificationPermissionDiagnostics(
          sdkInt: 34,
          areNotificationsEnabled: false,
          postNotificationsGranted: false,
          requestedBefore: false,
          shouldShowRationale: false,
        ),
        checkedAtUtc: now,
      );
      expect(notRequested.status, NotificationPermissionStatus.notRequested);
      expect(notRequested.status.canPromptInApp, isTrue);

      final denied = NotificationPolicyEngine.resolvePermissionSnapshot(
        const NotificationPermissionDiagnostics(
          sdkInt: 34,
          areNotificationsEnabled: false,
          postNotificationsGranted: false,
          requestedBefore: true,
          shouldShowRationale: true,
        ),
        checkedAtUtc: now,
      );
      expect(denied.status, NotificationPermissionStatus.denied);
      expect(denied.status.canPromptInApp, isTrue);

      final permanentlyDenied =
          NotificationPolicyEngine.resolvePermissionSnapshot(
        const NotificationPermissionDiagnostics(
          sdkInt: 34,
          areNotificationsEnabled: false,
          postNotificationsGranted: false,
          requestedBefore: true,
          shouldShowRationale: false,
        ),
        checkedAtUtc: now,
      );
      expect(
        permanentlyDenied.status,
        NotificationPermissionStatus.permanentlyDenied,
      );
      expect(permanentlyDenied.status.canPromptInApp, isFalse);
      expect(permanentlyDenied.status.requiresSettingsRedirect, isTrue);

      final disabledInSettings =
          NotificationPolicyEngine.resolvePermissionSnapshot(
        const NotificationPermissionDiagnostics(
          sdkInt: 34,
          areNotificationsEnabled: false,
          postNotificationsGranted: true,
          requestedBefore: true,
          shouldShowRationale: false,
        ),
        checkedAtUtc: now,
      );
      expect(
        disabledInSettings.status,
        NotificationPermissionStatus.disabledInSettings,
      );
      expect(disabledInSettings.status.requiresSettingsRedirect, isTrue);

      final enabledRestricted =
          NotificationPolicyEngine.resolvePermissionSnapshot(
        const NotificationPermissionDiagnostics(
          sdkInt: 34,
          areNotificationsEnabled: true,
          postNotificationsGranted: true,
          requestedBefore: true,
          shouldShowRationale: false,
          isIgnoringBatteryOptimizations: false,
          isBackgroundRestricted: true,
          blockedChannelIds: <String>['finance_sms_drafts_channel'],
        ),
        checkedAtUtc: now,
      );
      expect(enabledRestricted.status, NotificationPermissionStatus.enabled);
      expect(enabledRestricted.deliveryRestricted, isTrue);
      expect(enabledRestricted.hasBlockedChannels, isTrue);
      expect(enabledRestricted.needsDeliveryAttention, isTrue);

      final legacyApiDisabled =
          NotificationPolicyEngine.resolvePermissionSnapshot(
        const NotificationPermissionDiagnostics(
          sdkInt: 31,
          areNotificationsEnabled: false,
          postNotificationsGranted: true,
          requestedBefore: false,
          shouldShowRationale: false,
        ),
        checkedAtUtc: now,
      );
      expect(
        legacyApiDisabled.status,
        NotificationPermissionStatus.disabledInSettings,
      );
    });

    test(
        'quiet hours respect Ethiopia UTC+3 midnight boundaries without catch-up flood',
        () {
      const prefs = NotificationPreferences(
        quietHoursEnabled: true,
        quietHoursStart: '22:00',
        quietHoursEnd: '07:00',
      );
      // 23:30 EAT == 20:30 UTC
      final quietNowUtc = DateTime.utc(2026, 12, 1, 20, 30);
      expect(
        NotificationPolicyEngine.isUtcInstantInQuietHours(
          quietNowUtc,
          prefs.quietHours,
        ),
        isTrue,
      );

      // Immediate notification inside quiet hours is suppressed cleanly (no queue/flood).
      final immediateDecision = NotificationPolicyEngine.evaluateSchedule(
        request: const NotificationScheduleRequest(
          notificationKey: 'sms-draft-1',
          category: NotificationCategory.smsDrafts,
          title: 'New SMS draft',
          body: 'CBE payment ready for review',
        ),
        preferences: prefs,
        nowUtc: quietNowUtc,
      );
      expect(immediateDecision.shouldSchedule, isFalse);
      expect(
        immediateDecision.skipReason,
        NotificationScheduleSkipReason.quietHoursSuppressed,
      );

      // Deferred scheduled alert moves cleanly to 07:00 EAT (04:00 UTC next day).
      final deferredDecision = NotificationPolicyEngine.evaluateSchedule(
        request: NotificationScheduleRequest(
          notificationKey: 'daily-rhythm-2026-12-01',
          category: NotificationCategory.dailyRhythm,
          title: 'Daily Rhythm',
          body: 'Evening check-in',
          scheduledAtUtc: DateTime.utc(2026, 12, 1, 21, 0), // 00:00 EAT Dec 2
          quietHoursHandling: QuietHoursHandling.deferFutureTriggerToEnd,
        ),
        preferences: prefs,
        nowUtc: quietNowUtc,
      );
      expect(deferredDecision.shouldSchedule, isTrue);
      expect(deferredDecision.deferredByQuietHours, isTrue);
      expect(
        deferredDecision.effectiveScheduledAtUtc,
        DateTime.utc(2026, 12, 2, 4, 0),
      );

      // Exact boundary 07:00 EAT (04:00 UTC) is outside quiet hours.
      expect(
        NotificationPolicyEngine.isUtcInstantInQuietHours(
          DateTime.utc(2026, 12, 2, 4, 0),
          prefs.quietHours,
        ),
        isFalse,
      );
    });

    test(
        'deterministic IDs, stable key prefixes, and tap payload routing contracts stay consistent',
        () {
      final firstId = NotificationPolicyEngine.deterministicNotificationId(
        NotificationPolicyEngine.stableNotificationKey(
          NotificationCategory.calendar,
          'evt-10',
        ),
      );
      final secondId = NotificationPolicyEngine.deterministicNotificationId(
        'cal-evt-evt-10',
      );
      expect(firstId, secondId);
      expect(firstId, greaterThan(0));

      expect(
        NotificationPolicyEngine.stableNotificationKey(
          NotificationCategory.tasks,
          'task-1',
        ),
        'rem-task-task-1',
      );
      expect(
        NotificationPolicyEngine.stableNotificationKey(
          NotificationCategory.tasks,
          'rem-task-task-1',
        ),
        'rem-task-task-1',
      );

      final taskRoute = NotificationPolicyEngine.parseTapPayload('task:abc');
      expect(taskRoute?.category, NotificationCategory.tasks);
      expect(taskRoute?.targetId, 'abc');

      final calRoute =
          NotificationPolicyEngine.parseTapPayload('calendar:evt-9');
      expect(calRoute?.category, NotificationCategory.calendar);
      expect(calRoute?.targetId, 'evt-9');

      final smsRoute =
          NotificationPolicyEngine.parseTapPayload('sms_drafts:d-3');
      expect(smsRoute?.category, NotificationCategory.smsDrafts);
      expect(smsRoute?.targetId, 'd-3');

      final rhythmRoute =
          NotificationPolicyEngine.parseTapPayload('daily_rhythm');
      expect(rhythmRoute?.category, NotificationCategory.dailyRhythm);

      expect(NotificationPolicyEngine.parseTapPayload('bogus:123'), isNull);
    });
  });

  group('N1 Service, Controller, Drift Persistence & Backup Policy', () {
    test(
        'controller persists preferences across DB reload, preserves Finance 20:00 EAT default, and enforces backup policy',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized();
      addTearDown(db.close);

      var diagnostics = const NotificationPermissionDiagnostics(
        sdkInt: 34,
        areNotificationsEnabled: false,
        postNotificationsGranted: false,
        requestedBefore: false,
        shouldShowRationale: false,
      );
      var requestCalls = 0;

      final service = LocalNotificationService(
        nowUtcProvider: () => DateTime.utc(2026, 12, 1, 10, 0),
        diagnosticsOverride: () async => diagnostics,
        requestPermissionOverride: () async {
          requestCalls += 1;
          diagnostics = const NotificationPermissionDiagnostics(
            sdkInt: 34,
            areNotificationsEnabled: false,
            postNotificationsGranted: false,
            requestedBefore: true,
            shouldShowRationale: false,
          );
          return diagnostics;
        },
      );
      addTearDown(service.dispose);

      final controller = NotificationsController(
        notificationService: service,
        readAppSetting: db.readAppSetting,
        writeAppSetting: db.writeAppSetting,
        nowUtcProvider: () => DateTime.utc(2026, 12, 1, 10, 0),
      );
      addTearDown(controller.dispose);

      await controller.loadAll();
      expect(controller.preferences.financeReminderTime, '20:00');
      expect(
        controller.preferences.financeReminderTimeZoneValue,
        'Africa/Addis_Ababa',
      );
      expect(
        controller.permissionSnapshot.status,
        NotificationPermissionStatus.notRequested,
      );

      // First request returns permanentlyDenied; second request must NOT spam OS prompt.
      final afterFirst = await controller.requestPermission();
      expect(afterFirst.status, NotificationPermissionStatus.permanentlyDenied);
      expect(requestCalls, 1);

      final afterSecond = await controller.requestPermission();
      expect(
        afterSecond.status,
        NotificationPermissionStatus.permanentlyDenied,
      );
      expect(requestCalls, 1);

      // Update categories, quiet hours, and Finance reminder time.
      await controller.setCategoryEnabled(
          NotificationCategory.smsDrafts, false);
      await controller.setQuietHours(
        enabled: true,
        startTime: '21:15',
        endTime: '06:45',
      );
      await controller.setFinanceReminderTime('19:30');

      // Verify backup policy includes notification_preferences_v1 and excludes device_* metadata.
      expect(
        AppSettingsBackupPolicy.isExportableUserSetting(
          NotificationPreferences.settingsKey,
        ),
        isTrue,
      );
      expect(
        AppSettingsBackupPolicy.isExportableUserSetting(
          NotificationPreferences.scheduledMetadataSettingsKey,
        ),
        isFalse,
      );

      // Export & restore into a fresh in-memory DB verifying preferences round-trip cleanly.
      await db.writeAppSetting(
        NotificationPreferences.scheduledMetadataSettingsKey,
        ScheduledNotificationMetadata
            .encodeList(<ScheduledNotificationMetadata>[
          ScheduledNotificationMetadata(
            notificationKey: 'rem-task-t1',
            platformId: 101,
            category: NotificationCategory.tasks,
            channelId: NotificationChannelCatalog.taskChannelId,
            title: 'Task',
            body: 'Body',
            scheduledAtUtc: DateTime.utc(2026, 12, 2, 8, 0),
            signature: 'sig',
            updatedAtUtc: DateTime.utc(2026, 12, 1, 10, 0),
          ),
        ]),
      );

      final coordinator = DatabasePersistenceCoordinator(db);
      final snapshot = await coordinator.exportSnapshot();
      final exportedSettings = (snapshot['appSettings'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(
        exportedSettings.any(
          (e) => e['key'] == NotificationPreferences.settingsKey,
        ),
        isTrue,
      );
      expect(
        exportedSettings.any(
          (e) =>
              e['key'] == NotificationPreferences.scheduledMetadataSettingsKey,
        ),
        isFalse,
      );

      final freshDb = AppDatabase(NativeDatabase.memory());
      await freshDb.ensureInitialized();
      addTearDown(freshDb.close);
      await DatabasePersistenceCoordinator(freshDb).importSnapshotDetailed(
        snapshot,
        clearExisting: true,
      );

      final reloadedController = NotificationsController(
        notificationService: service,
        readAppSetting: freshDb.readAppSetting,
        writeAppSetting: freshDb.writeAppSetting,
      );
      addTearDown(reloadedController.dispose);
      await reloadedController.loadAll();

      expect(reloadedController.preferences.smsDraftsEnabled, isFalse);
      expect(reloadedController.preferences.quietHoursEnabled, isTrue);
      expect(reloadedController.preferences.quietHoursStart, '21:15');
      expect(reloadedController.preferences.quietHoursEnd, '06:45');
      expect(reloadedController.preferences.financeReminderTime, '19:30');
    });

    test(
        'central manager prevents duplicate scheduling, cancels disabled category notifications, and updates cleanly',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      await db.ensureInitialized();
      addTearDown(db.close);

      final zonedCalls = <_ScheduledZonedCall>[];
      final shownCalls = <_ShownCall>[];
      final cancelledIds = <int>[];
      final pending = <PendingNotificationRequest>[];

      final service = LocalNotificationService(
        nowUtcProvider: () => DateTime.utc(2026, 12, 1, 10, 0),
        diagnosticsOverride: () async =>
            const NotificationPermissionDiagnostics(
          sdkInt: 34,
          areNotificationsEnabled: true,
          postNotificationsGranted: true,
          requestedBefore: true,
          shouldShowRationale: false,
        ),
        pendingRequestsOverride: () async => pending,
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
          pending.removeWhere((p) => p.id == id);
          pending.add(PendingNotificationRequest(id, title, body, payload));
        },
        showOverride: ({
          required int id,
          required String title,
          required String body,
          required NotificationDetails notificationDetails,
          String? payload,
        }) async {
          shownCalls.add((
            id: id,
            title: title,
            body: body,
            notificationDetails: notificationDetails,
            payload: payload,
          ));
        },
        cancelOverride: (int id) async {
          cancelledIds.add(id);
          pending.removeWhere((p) => p.id == id);
        },
      );
      addTearDown(service.dispose);

      final controller = NotificationsController(
        notificationService: service,
        readAppSetting: db.readAppSetting,
        writeAppSetting: db.writeAppSetting,
        nowUtcProvider: () => DateTime.utc(2026, 12, 1, 10, 0),
      );
      addTearDown(controller.dispose);
      await controller.loadAll();

      final request = NotificationScheduleRequest(
        notificationKey: 'cal-evt-meeting-1',
        category: NotificationCategory.calendar,
        title: 'Standup',
        body: 'In 15 minutes',
        scheduledAtUtc: DateTime.utc(2026, 12, 1, 12, 0),
        payload: 'calendar:meeting-1',
      );

      final d1 = await controller.scheduleNotification(request);
      expect(d1.shouldSchedule, isTrue);
      expect(zonedCalls.length, 1);

      // Identical duplicate schedule is suppressed cleanly.
      final d2 = await controller.scheduleNotification(request);
      expect(d2.shouldSchedule, isFalse);
      expect(d2.isDuplicate, isTrue);
      expect(zonedCalls.length, 1);

      // Changed body/time updates cleanly.
      final d3 = await controller.scheduleNotification(
        NotificationScheduleRequest(
          notificationKey: 'cal-evt-meeting-1',
          category: NotificationCategory.calendar,
          title: 'Standup (Moved)',
          body: 'In 15 minutes',
          scheduledAtUtc: DateTime.utc(2026, 12, 1, 12, 30),
          payload: 'calendar:meeting-1',
        ),
      );
      expect(d3.shouldSchedule, isTrue);
      expect(zonedCalls.length, 2);

      // Disabling Calendar category cancels active tracked calendar alerts.
      await controller.setCategoryEnabled(NotificationCategory.calendar, false);
      expect(cancelledIds, contains(d1.platformId));
      expect(
        controller.scheduledMetadata
            .where((m) => m.category == NotificationCategory.calendar),
        isEmpty,
      );

      // Subsequent schedule attempts while Calendar disabled are skipped.
      final d4 = await controller.scheduleNotification(request);
      expect(d4.shouldSchedule, isFalse);
      expect(d4.skipReason, NotificationScheduleSkipReason.categoryDisabled);
      expect(shownCalls, isEmpty);
    });
  });

  group('N1 Settings UI, More Integration, Lifecycle Resume & Tap Routing', () {
    Future<void> disposeTestState(
      WidgetTester tester,
      AppStateManager state, {
      Directory? tempDir,
    }) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      try {
        if (!state.isDisposed) {
          await tester.runAsync(
            () => state.disposeAsync().timeout(const Duration(seconds: 10)),
          );
        }
      } finally {
        if (tempDir != null && tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      }
    }

    Future<
        ({
          AppStateManager state,
          LocalNotificationService service,
          Directory tempDir,
        })> createIsolatedApp(
      WidgetTester tester, {
      required NotificationPermissionDiagnostics Function() diagnosticsBuilder,
      NotificationPermissionDiagnostics Function()? onRequest,
      Future<bool> Function(String? channelId)? onOpenSettings,
    }) async {
      final created = await tester.runAsync(() async {
        final tempDir = Directory.systemTemp.createTempSync('daywell_n1_');
        final docsDir = Directory(p.join(tempDir.path, 'docs'))..createSync();
        final supportDir = Directory(p.join(tempDir.path, 'support'))
          ..createSync();
        final db = AppDatabase(NativeDatabase.memory());
        final service = LocalNotificationService(
          nowUtcProvider: () => DateTime.utc(2026, 12, 1, 10, 0),
          diagnosticsOverride: () async => diagnosticsBuilder(),
          requestPermissionOverride: onRequest != null
              ? () async => onRequest()
              : () async => diagnosticsBuilder(),
          openSettingsOverride: onOpenSettings,
        );
        final state = AppStateManager(
          db: db,
          recoveryExporter: RawDatabaseRecoveryExporter(
            documentsDirProvider: () async => docsDir,
            supportDirProvider: () async => supportDir,
          ),
          notificationService: service,
        );
        await db.ensureInitialized();
        await state.initialize();
        return (state: state, service: service, tempDir: tempDir);
      });
      final res = created!;
      addTearDown(() async {
        res.service.dispose();
        await disposeTestState(tester, res.state, tempDir: res.tempDir);
      });
      return res;
    }

    Future<void> settle(WidgetTester tester) {
      return tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 10),
      );
    }

    testWidgets(
      'NotificationsSettingsScreen displays permission states, settings controls, and invokes OS settings redirect when permanently denied',
      (WidgetTester tester) async {
        var currentDiag = const NotificationPermissionDiagnostics(
          sdkInt: 34,
          areNotificationsEnabled: false,
          postNotificationsGranted: false,
          requestedBefore: false,
          shouldShowRationale: false,
        );
        String? openedSettingsChannel;

        final db = AppDatabase(NativeDatabase.memory());
        final service = LocalNotificationService(
          diagnosticsOverride: () async => currentDiag,
          requestPermissionOverride: () async {
            currentDiag = const NotificationPermissionDiagnostics(
              sdkInt: 34,
              areNotificationsEnabled: false,
              postNotificationsGranted: false,
              requestedBefore: true,
              shouldShowRationale: false,
            );
            return currentDiag;
          },
          openSettingsOverride: (String? channelId) async {
            openedSettingsChannel = channelId ?? 'app';
            return true;
          },
        );
        final controller = NotificationsController(
          notificationService: service,
          readAppSetting: db.readAppSetting,
          writeAppSetting: db.writeAppSetting,
        );
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          controller.dispose();
          service.dispose();
          await tester.runAsync(
            () => db.close().timeout(const Duration(seconds: 10)),
          );
        });
        await tester.runAsync(() async {
          await db.ensureInitialized();
          await controller.loadAll();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: NotificationsSettingsScreen(
              controller: controller,
              onBack: () {},
              onOpenTaskReminders: () {},
            ),
          ),
        );
        await settle(tester);

        expect(find.text('Notifications & reminders'), findsOneWidget);
        expect(find.text('Permission not requested'), findsOneWidget);
        expect(find.text('Request permission'), findsOneWidget);
        expect(find.text('Open Task Reminders'), findsOneWidget);
        final settingsScrollable = find
            .descendant(
              of: find.byType(NotificationsSettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first;
        final financeReminderDesc = find.text(
          '20:00 (08:00 PM) · Africa/Addis_Ababa (UTC+3). Used for daily Finance check-ins once enabled.',
        );
        await tester.scrollUntilVisible(
          financeReminderDesc,
          200,
          scrollable: settingsScrollable,
        );
        await tester.ensureVisible(financeReminderDesc);
        await settle(tester);
        expect(financeReminderDesc, findsOneWidget);

        // Scroll back to top so the permission actions are visible and tappable.
        await tester.scrollUntilVisible(
          find.text('Request permission'),
          -200,
          scrollable: settingsScrollable,
        );
        await tester.ensureVisible(find.text('Request permission'));
        await settle(tester);

        // Request permission -> transitions to permanentlyDenied -> shows Open Android settings.
        await tester.tap(find.text('Request permission'));
        await settle(tester);

        expect(find.text('Permission blocked'), findsOneWidget);
        expect(find.text('Request permission'), findsNothing);
        expect(find.text('Open Android settings'), findsOneWidget);

        await tester.tap(find.text('Open Android settings'));
        await settle(tester);
        expect(openedSettingsChannel, 'app');

        // Simulate user enabling notifications in Android settings and refreshing.
        currentDiag = const NotificationPermissionDiagnostics(
          sdkInt: 34,
          areNotificationsEnabled: true,
          postNotificationsGranted: true,
          requestedBefore: true,
          shouldShowRationale: false,
          isIgnoringBatteryOptimizations: false,
          blockedChannelIds: <String>['finance_sms_drafts_channel'],
        );
        await tester.tap(find.byTooltip('Refresh permission status'));
        await settle(tester);

        expect(
          find.text('Some notification channels are turned off'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'MoreView -> Notifications & reminders -> NotificationsSettingsScreen, lifecycle resume re-check, and tap routing work end-to-end',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(420, 880);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var currentDiag = const NotificationPermissionDiagnostics(
          sdkInt: 34,
          areNotificationsEnabled: false,
          postNotificationsGranted: false,
          requestedBefore: false,
          shouldShowRationale: false,
        );

        final isolated = await createIsolatedApp(
          tester,
          diagnosticsBuilder: () => currentDiag,
        );
        final shellController = DaywellShellController();
        addTearDown(shellController.dispose);

        await tester.pumpWidget(
          DaywellApp(
            stateManager: isolated.state,
            shellController: shellController,
          ),
        );
        await settle(tester);

        // Open More -> Notifications & reminders (pushed as DaywellSecondaryRoute.notifications).
        shellController.openSecondaryRoute(DaywellSecondaryRoute.more);
        await settle(tester);
        expect(find.byType(MoreView), findsOneWidget);

        final moreScrollable = find
            .descendant(
              of: find.byType(MoreView),
              matching: find.byType(Scrollable),
            )
            .first;
        final notificationsEntry = find.text('Notifications & reminders');
        await tester.scrollUntilVisible(
          notificationsEntry,
          200,
          scrollable: moreScrollable,
        );
        await tester.ensureVisible(notificationsEntry);
        await settle(tester);
        await tester.tap(notificationsEntry);
        await settle(tester);

        expect(find.byType(NotificationsSettingsScreen), findsOneWidget);
        expect(find.text('Permission not requested'), findsOneWidget);

        // Simulate returning from Android Settings (AppLifecycleState.resumed) with permission enabled.
        currentDiag = const NotificationPermissionDiagnostics(
          sdkInt: 34,
          areNotificationsEnabled: true,
          postNotificationsGranted: true,
          requestedBefore: true,
          shouldShowRationale: false,
        );
        tester.binding
            .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await settle(tester);
        expect(find.text('Notifications enabled'), findsOneWidget);

        // Open Task Reminders button navigates into TasksView cleanly.
        await tester.tap(find.text('Open Task Reminders'));
        await settle(tester);
        expect(find.byType(TasksView), findsOneWidget);

        // Simulate tapping notifications for Calendar, Finance, Daily Rhythm, and Tasks.
        isolated.service.simulateNotificationTapForTesting('calendar:evt-1');
        await settle(tester);
        expect(shellController.currentTab, DaywellTabId.calendar);

        isolated.service.simulateNotificationTapForTesting('sms_drafts:d-1');
        await settle(tester);
        expect(shellController.currentTab, DaywellTabId.finance);

        isolated.service.simulateNotificationTapForTesting('daily_rhythm');
        await settle(tester);
        expect(shellController.currentTab, DaywellTabId.today);

        isolated.service.simulateNotificationTapForTesting('task:task-99');
        await settle(tester);
        expect(shellController.currentTab, DaywellTabId.tasks);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
