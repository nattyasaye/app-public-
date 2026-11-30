import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../../core/date/shared_date.dart';
import '../../core/interfaces/platform_service_interfaces.dart';

/// Test-friendly signature matching [FlutterLocalNotificationsPlugin.zonedSchedule].
typedef ZonedScheduleCallback = Future<void> Function({
  required int id,
  required String title,
  required String body,
  required tz.TZDateTime scheduledDate,
  required NotificationDetails notificationDetails,
  required AndroidScheduleMode androidScheduleMode,
  required UILocalNotificationDateInterpretation
      uiLocalNotificationDateInterpretation,
  String? payload,
});

/// Offline-first implementation of [INotificationService] for local reminders.
///
/// Features:
/// - 100% offline operation: no cloud push servers or internet dependency
/// - Android 13+ (API 33) notification permission handling
/// - Deterministic notification IDs across app restarts
/// - Persistent OS-scheduled Calendar notifications via `zonedSchedule` in
///   `Africa/Addis_Ababa` (`AndroidScheduleMode.inexactAllowWhileIdle`),
///   surviving app exit, Android process termination, and device reboot
/// - Preserved in-session timed delivery via `scheduleReminder` for Tasks
class LocalNotificationService implements ICalendarNotificationService {
  final FlutterLocalNotificationsPlugin _notificationsPlugin;
  final DateTime Function() _nowUtcProvider;
  final ZonedScheduleCallback? _zonedScheduleOverride;
  final Future<void> Function(int id)? _cancelOverride;
  final Future<List<PendingNotificationRequest>> Function()?
      _pendingRequestsOverride;
  final Map<String, Timer> _scheduledTimers = <String, Timer>{};
  bool _isInitialized = false;
  static bool _timeZonesInitialized = false;

  LocalNotificationService({
    FlutterLocalNotificationsPlugin? notificationsPlugin,
    DateTime Function()? nowUtcProvider,
    @visibleForTesting ZonedScheduleCallback? zonedScheduleOverride,
    @visibleForTesting Future<void> Function(int id)? cancelOverride,
    @visibleForTesting
    Future<List<PendingNotificationRequest>> Function()?
        pendingRequestsOverride,
  })  : _notificationsPlugin =
            notificationsPlugin ?? FlutterLocalNotificationsPlugin(),
        _nowUtcProvider = nowUtcProvider ?? EthiopiaClock.nowUtc,
        _zonedScheduleOverride = zonedScheduleOverride,
        _cancelOverride = cancelOverride,
        _pendingRequestsOverride = pendingRequestsOverride;

  static const String addisAbabaTimeZoneId = 'Africa/Addis_Ababa';
  static const String taskChannelId = 'task_reminders_channel';
  static const String calendarChannelId = 'calendar_reminders_channel';
  static const String calendarChannelName = 'Calendar Event Reminders';
  static const String calendarChannelDescription =
      'Local offline alerts for scheduled calendar events and appointments';
  static const String commitmentChannelId = 'commitment_reminders_channel';
  static const String customChannelId = 'custom_reminders_channel';

  /// Idempotently initializes the IANA timezone database and configures
  /// `Africa/Addis_Ababa` as the local zone for persistent Calendar schedules.
  static tz.Location ensureAddisAbabaTimeZoneInitialized() {
    if (!_timeZonesInitialized) {
      tz_data.initializeTimeZones();
      _timeZonesInitialized = true;
    }
    final location = tz.getLocation(addisAbabaTimeZoneId);
    tz.setLocalLocation(location);
    return location;
  }

  /// Safe positive 32-bit FNV-1a integer ID deterministic across Dart VM runs.
  static int deterministicNotificationId(String id) {
    var hash = 0x811c9dc5;
    for (final unit in id.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    final positive = hash & 0x7FFFFFFF;
    return positive == 0 ? 1 : positive;
  }

  @visibleForTesting
  int get activeScheduledTimerCount => _scheduledTimers.length;

  @override
  Future<void> initialize() async {
    if (_isInitialized) return;

    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _notificationsPlugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (response) {
        // Handle in-app navigation when notification is tapped
      },
    );

    ensureAddisAbabaTimeZoneInitialized();
    await _createNotificationChannels();
    _isInitialized = true;
  }

  Future<void> _createNotificationChannels() async {
    final androidPlugin =
        _notificationsPlugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    if (androidPlugin != null) {
      await androidPlugin.createNotificationChannel(
        const AndroidNotificationChannel(
          taskChannelId,
          'Task Reminders',
          description:
              'Local offline alerts for scheduled tasks and upcoming deadlines',
          importance: Importance.high,
          playSound: true,
        ),
      );

      await androidPlugin.createNotificationChannel(
        const AndroidNotificationChannel(
          calendarChannelId,
          calendarChannelName,
          description: calendarChannelDescription,
          importance: Importance.high,
          playSound: true,
        ),
      );

      await androidPlugin.createNotificationChannel(
        const AndroidNotificationChannel(
          commitmentChannelId,
          'Financial Commitment Alerts',
          description:
              'Offline reminders for rent, bills, and payment due dates',
          importance: Importance.high,
          playSound: true,
        ),
      );

      await androidPlugin.createNotificationChannel(
        const AndroidNotificationChannel(
          customChannelId,
          'General Reminders',
          description: 'Personal custom reminders and daily check-ins',
          importance: Importance.defaultImportance,
        ),
      );
    }
  }

  @override
  Future<bool> requestPermissions() async {
    final androidPlugin =
        _notificationsPlugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    if (androidPlugin != null) {
      final granted = await androidPlugin.requestNotificationsPermission();
      return granted ?? false;
    }

    final iosPlugin =
        _notificationsPlugin.resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();

    if (iosPlugin != null) {
      final granted = await iosPlugin.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      return granted ?? false;
    }

    return true;
  }

  Future<void> _showNotification({
    required int notificationId,
    required String title,
    required String body,
    String channelId = taskChannelId,
    String channelName = 'Task Reminders',
    String? payload,
  }) async {
    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      importance: Importance.high,
      priority: Priority.high,
      icon: '@mipmap/ic_launcher',
    );

    const iosDetails = DarwinNotificationDetails();

    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _notificationsPlugin.show(
      notificationId,
      title,
      body,
      details,
      payload: payload,
    );
  }

  void _armTimerStep({
    required String id,
    required int notificationId,
    required String title,
    required String body,
    required DateTime targetUtc,
    String channelId = taskChannelId,
    String channelName = 'Task Reminders',
    String? payload,
  }) {
    final remaining = targetUtc.difference(_nowUtcProvider().toUtc());
    if (remaining <= Duration.zero) {
      _scheduledTimers.remove(id);
      unawaited(
        _showNotification(
          notificationId: notificationId,
          title: title,
          body: body,
          channelId: channelId,
          channelName: channelName,
          payload: payload,
        ),
      );
      return;
    }

    // Clamp single Timer delay to 20 days to avoid 32-bit timer overflow.
    const maxStep = Duration(days: 20);
    final stepDelay = remaining > maxStep ? maxStep : remaining;
    _scheduledTimers[id] = Timer(stepDelay, () {
      _scheduledTimers.remove(id);
      if (remaining > maxStep) {
        _armTimerStep(
          id: id,
          notificationId: notificationId,
          title: title,
          body: body,
          targetUtc: targetUtc,
          channelId: channelId,
          channelName: channelName,
          payload: payload,
        );
      } else {
        unawaited(
          _showNotification(
            notificationId: notificationId,
            title: title,
            body: body,
            channelId: channelId,
            channelName: channelName,
            payload: payload,
          ),
        );
      }
    });
  }

  @override
  Future<void> scheduleReminder({
    required String id,
    required String title,
    required String body,
    required DateTime scheduledDateUtc,
    String? payload,
  }) async {
    _scheduledTimers.remove(id)?.cancel();
    final notificationId = deterministicNotificationId(id);
    final targetUtc = scheduledDateUtc.toUtc();
    final delay = targetUtc.difference(_nowUtcProvider().toUtc());

    if (delay <= Duration.zero) {
      await _showNotification(
        notificationId: notificationId,
        title: title,
        body: body,
        channelId: taskChannelId,
        channelName: 'Task Reminders',
        payload: payload,
      );
      return;
    }

    _armTimerStep(
      id: id,
      notificationId: notificationId,
      title: title,
      body: body,
      targetUtc: targetUtc,
      channelId: taskChannelId,
      channelName: 'Task Reminders',
      payload: payload,
    );
  }

  Future<void> _cancelByIntId(int notificationId) async {
    if (_cancelOverride != null) {
      await _cancelOverride(notificationId);
      return;
    }
    await _notificationsPlugin.cancel(notificationId);
  }

  @override
  Future<void> scheduleCalendarEventReminder({
    required String id,
    required String title,
    required String body,
    required DateTime scheduledDateUtc,
    String? payload,
  }) async {
    _scheduledTimers.remove(id)?.cancel();
    final notificationId = deterministicNotificationId(id);
    final targetUtc = scheduledDateUtc.toUtc();
    final nowUtc = _nowUtcProvider().toUtc();
    if (!targetUtc.isAfter(nowUtc)) {
      // Never emit an immediate unexpected notification for a past event trigger.
      await _cancelByIntId(notificationId);
      return;
    }

    final location = ensureAddisAbabaTimeZoneInitialized();
    final scheduledTz = tz.TZDateTime.from(targetUtc, location);

    const androidDetails = AndroidNotificationDetails(
      calendarChannelId,
      calendarChannelName,
      channelDescription: calendarChannelDescription,
      importance: Importance.high,
      priority: Priority.high,
      icon: '@mipmap/ic_launcher',
    );
    const iosDetails = DarwinNotificationDetails();
    const details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    // Ensure any previous OS-scheduled notification for this event ID is cancelled before replacing.
    await _cancelByIntId(notificationId);

    if (_zonedScheduleOverride != null) {
      await _zonedScheduleOverride(
        id: notificationId,
        title: title,
        body: body,
        scheduledDate: scheduledTz,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        payload: payload,
      );
      return;
    }

    await _notificationsPlugin.zonedSchedule(
      notificationId,
      title,
      body,
      scheduledTz,
      details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload: payload,
    );
  }

  @override
  Future<void> cancelStaleCalendarReminders(Set<String> activeEventIds) async {
    final pending = _pendingRequestsOverride != null
        ? await _pendingRequestsOverride()
        : await _notificationsPlugin.pendingNotificationRequests();
    for (final request in pending) {
      final payload = request.payload;
      if (payload == null || !payload.startsWith('calendar:')) continue;
      final eventId = payload.substring('calendar:'.length);
      if (!activeEventIds.contains(eventId)) {
        await _cancelByIntId(request.id);
      }
    }
  }

  Future<void> scheduleFinanceDueReminder({
    required String id,
    required String title,
    required String body,
    String? payload,
  }) async {
    final int notificationId = deterministicNotificationId(id);
    const androidDetails = AndroidNotificationDetails(
      commitmentChannelId,
      'Financial Commitment Alerts',
      importance: Importance.high,
      priority: Priority.high,
      icon: '@mipmap/ic_launcher',
    );
    const iosDetails = DarwinNotificationDetails();
    const details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );
    await _notificationsPlugin.show(
      notificationId,
      title,
      body,
      details,
      payload: payload ?? 'finance',
    );
  }

  @override
  Future<void> cancelReminder(String id) async {
    _scheduledTimers.remove(id)?.cancel();
    await _cancelByIntId(deterministicNotificationId(id));
  }

  @override
  Future<void> cancelAllReminders() async {
    for (final timer in _scheduledTimers.values) {
      timer.cancel();
    }
    _scheduledTimers.clear();
    await _notificationsPlugin.cancelAll();
  }

  void dispose() {
    for (final timer in _scheduledTimers.values) {
      timer.cancel();
    }
    _scheduledTimers.clear();
  }
}
