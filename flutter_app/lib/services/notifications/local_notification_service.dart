import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../../core/date/shared_date.dart';
import '../../core/interfaces/platform_service_interfaces.dart';
import '../../domain/notifications/notification_contracts.dart';
import '../../domain/notifications/notification_models.dart';
import '../../domain/notifications/notification_policy_engine.dart';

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

/// Test-friendly signature matching [FlutterLocalNotificationsPlugin.show].
typedef ShowNotificationCallback = Future<void> Function({
  required int id,
  required String title,
  required String body,
  required NotificationDetails notificationDetails,
  String? payload,
});

/// Centralized offline-first notification coordinator for Daywell on Android/iOS.
///
/// Owns:
/// - Plugin initialization, IANA `Africa/Addis_Ababa` timezone setup, and restrained
///   Android notification channel registration across all 5 categories
/// - Accurate Android permission diagnostics (`POST_NOTIFICATIONS` + app-level
///   settings toggle + channel/battery delivery restrictions)
/// - Centralized schedule/update/cancel gates honoring category switches,
///   quiet hours (without catch-up flood), and duplicate suppression
/// - Tap routing stream + cold-start launch payload retrieval
/// - Backward compatibility with [INotificationService] and
///   [ICalendarNotificationService] callers
class LocalNotificationService
    implements ICalendarNotificationService, INotificationCoordinator {
  static const MethodChannel _platformChannel =
      MethodChannel('com.example.personalmanagement/notifications');

  final FlutterLocalNotificationsPlugin _notificationsPlugin;
  final DateTime Function() _nowUtcProvider;
  final ZonedScheduleCallback? _zonedScheduleOverride;
  final ShowNotificationCallback? _showOverride;
  final Future<void> Function(int id)? _cancelOverride;
  final Future<void> Function()? _cancelAllOverride;
  final Future<List<PendingNotificationRequest>> Function()?
      _pendingRequestsOverride;
  final Future<NotificationPermissionDiagnostics?> Function()?
      _diagnosticsOverride;
  final Future<NotificationPermissionDiagnostics?> Function()?
      _requestPermissionOverride;
  final Future<bool> Function(String? channelId)? _openSettingsOverride;

  final Map<String, Timer> _scheduledTimers = <String, Timer>{};
  final Map<String, ScheduledNotificationMetadata> _trackedMetadata =
      <String, ScheduledNotificationMetadata>{};
  final StreamController<String> _tapPayloadController =
      StreamController<String>.broadcast();

  NotificationPreferences _preferences = const NotificationPreferences();
  NotificationPermissionSnapshot? _lastPermissionSnapshot;
  void Function(List<ScheduledNotificationMetadata> updated)?
      _onMetadataChanged;
  String? _pendingInitialTapPayload;
  bool _isInitialized = false;
  static bool _timeZonesInitialized = false;

  LocalNotificationService({
    FlutterLocalNotificationsPlugin? notificationsPlugin,
    DateTime Function()? nowUtcProvider,
    @visibleForTesting ZonedScheduleCallback? zonedScheduleOverride,
    @visibleForTesting ShowNotificationCallback? showOverride,
    @visibleForTesting Future<void> Function(int id)? cancelOverride,
    @visibleForTesting Future<void> Function()? cancelAllOverride,
    @visibleForTesting
    Future<List<PendingNotificationRequest>> Function()?
        pendingRequestsOverride,
    @visibleForTesting
    Future<NotificationPermissionDiagnostics?> Function()?
        diagnosticsOverride,
    @visibleForTesting
    Future<NotificationPermissionDiagnostics?> Function()?
        requestPermissionOverride,
    @visibleForTesting Future<bool> Function(String? channelId)?
        openSettingsOverride,
  })  : _notificationsPlugin =
            notificationsPlugin ?? FlutterLocalNotificationsPlugin(),
        _nowUtcProvider = nowUtcProvider ?? EthiopiaClock.nowUtc,
        _zonedScheduleOverride = zonedScheduleOverride,
        _showOverride = showOverride,
        _cancelOverride = cancelOverride,
        _cancelAllOverride = cancelAllOverride,
        _pendingRequestsOverride = pendingRequestsOverride,
        _diagnosticsOverride = diagnosticsOverride,
        _requestPermissionOverride = requestPermissionOverride,
        _openSettingsOverride = openSettingsOverride;

  static const String addisAbabaTimeZoneId = 'Africa/Addis_Ababa';
  static const String taskChannelId = NotificationChannelCatalog.taskChannelId;
  static const String calendarChannelId =
      NotificationChannelCatalog.calendarChannelId;
  static const String calendarChannelName = 'Calendar Event Reminders';
  static const String calendarChannelDescription =
      'Local offline alerts for scheduled calendar events and appointments';
  static const String commitmentChannelId =
      NotificationChannelCatalog.financeChannelId;
  static const String smsDraftsChannelId =
      NotificationChannelCatalog.smsDraftsChannelId;
  static const String dailyRhythmChannelId =
      NotificationChannelCatalog.dailyRhythmChannelId;
  static const String customChannelId =
      NotificationChannelCatalog.customChannelId;

  /// Idempotently initializes the IANA timezone database and configures
  /// `Africa/Addis_Ababa` as the local zone for persistent schedules.
  static tz.Location ensureAddisAbabaTimeZoneInitialized() {
    if (!_timeZonesInitialized) {
      tz_data.initializeTimeZones();
      _timeZonesInitialized = true;
    }
    final location = tz.getLocation(addisAbabaTimeZoneId);
    tz.setLocalLocation(location);
    return location;
  }

  /// Safe positive 31-bit FNV-1a integer ID deterministic across Dart VM runs.
  static int deterministicNotificationId(String id) =>
      NotificationPolicyEngine.deterministicNotificationId(id);

  @visibleForTesting
  int get activeScheduledTimerCount => _scheduledTimers.length;

  @override
  Stream<String> get tapPayloadStream => _tapPayloadController.stream;

  @override
  List<ScheduledNotificationMetadata> get trackedMetadata =>
      List<ScheduledNotificationMetadata>.unmodifiable(_trackedMetadata.values);

  @override
  void syncPolicyState({
    required NotificationPreferences preferences,
    required List<ScheduledNotificationMetadata> trackedMetadata,
    NotificationPermissionSnapshot? permissionSnapshot,
    void Function(List<ScheduledNotificationMetadata> updated)?
        onMetadataChanged,
  }) {
    _preferences = preferences;
    if (permissionSnapshot != null) {
      _lastPermissionSnapshot = permissionSnapshot;
    }
    if (onMetadataChanged != null) {
      _onMetadataChanged = onMetadataChanged;
    }
    _trackedMetadata
      ..clear()
      ..addEntries(
        trackedMetadata.map((item) => MapEntry(item.notificationKey, item)),
      );
  }

  void _emitMetadataChanged() {
    _onMetadataChanged?.call(trackedMetadata);
  }

  void _handleTapPayload(String? payload) {
    if (payload == null) return;
    final trimmed = payload.trim();
    if (trimmed.isEmpty) return;
    if (!_tapPayloadController.isClosed) {
      _tapPayloadController.add(trimmed);
    }
  }

  @visibleForTesting
  void simulateNotificationTapForTesting(String payload) {
    _handleTapPayload(payload);
  }

  @override
  Future<String?> consumeInitialTapPayload() async {
    final pending = _pendingInitialTapPayload;
    _pendingInitialTapPayload = null;
    if (pending != null && pending.trim().isNotEmpty) {
      return pending.trim();
    }
    try {
      final details =
          await _notificationsPlugin.getNotificationAppLaunchDetails();
      if (details != null &&
          details.didNotificationLaunchApp &&
          details.notificationResponse?.payload != null) {
        final raw = details.notificationResponse!.payload!.trim();
        if (raw.isNotEmpty) return raw;
      }
    } catch (_) {}
    return null;
  }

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

    try {
      await _notificationsPlugin.initialize(
        initSettings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          _handleTapPayload(response.payload);
        },
      );
    } catch (_) {
      // Safe fallback on host VMs / environments without platform bindings.
    }

    try {
      final launchDetails =
          await _notificationsPlugin.getNotificationAppLaunchDetails();
      final launchPayload = launchDetails?.notificationResponse?.payload;
      if (launchDetails?.didNotificationLaunchApp == true &&
          launchPayload != null &&
          launchPayload.trim().isNotEmpty) {
        _pendingInitialTapPayload = launchPayload.trim();
      }
    } catch (_) {}

    ensureAddisAbabaTimeZoneInitialized();
    await _createNotificationChannels();
    _isInitialized = true;
  }

  Importance _toAndroidImportance(NotificationChannelImportanceLevel level) {
    switch (level) {
      case NotificationChannelImportanceLevel.low:
        return Importance.low;
      case NotificationChannelImportanceLevel.defaultLevel:
        return Importance.defaultImportance;
    }
  }

  Priority _toAndroidPriority(NotificationChannelImportanceLevel level) {
    switch (level) {
      case NotificationChannelImportanceLevel.low:
        return Priority.low;
      case NotificationChannelImportanceLevel.defaultLevel:
        return Priority.defaultPriority;
    }
  }

  Future<void> _createNotificationChannels() async {
    try {
      final androidPlugin =
          _notificationsPlugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin == null) return;

      for (final spec in NotificationChannelCatalog.allChannels) {
        await androidPlugin.createNotificationChannel(
          AndroidNotificationChannel(
            spec.id,
            spec.name,
            description: spec.description,
            importance: _toAndroidImportance(spec.importance),
            playSound: spec.playSound,
            enableVibration: spec.enableVibration,
          ),
        );
      }
    } catch (_) {
      // Safe fallback when plugin channel is unavailable in tests.
    }
  }

  Future<NotificationPermissionDiagnostics?> _readPlatformDiagnostics() async {
    if (_diagnosticsOverride != null) {
      return _diagnosticsOverride();
    }
    try {
      final raw = await _platformChannel.invokeMapMethod<dynamic, dynamic>(
        'getPermissionDiagnostics',
      );
      if (raw != null) {
        return NotificationPermissionDiagnostics.fromMap(raw);
      }
    } catch (_) {}

    try {
      final androidPlugin =
          _notificationsPlugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      final areEnabled = await androidPlugin?.areNotificationsEnabled();
      if (areEnabled != null) {
        return NotificationPermissionDiagnostics(
          sdkInt: 33,
          areNotificationsEnabled: areEnabled,
          postNotificationsGranted: areEnabled,
          requestedBefore: areEnabled,
          shouldShowRationale: false,
        );
      }
    } catch (_) {}
    return null;
  }

  @override
  Future<NotificationPermissionSnapshot> getPermissionSnapshot() async {
    final nowUtc = _nowUtcProvider().toUtc();
    final diag = await _readPlatformDiagnostics();
    if (diag != null) {
      final resolved = NotificationPolicyEngine.resolvePermissionSnapshot(
        diag,
        checkedAtUtc: nowUtc,
      );
      _lastPermissionSnapshot = resolved;
      return resolved;
    }

    if (kIsWeb) {
      return NotificationPermissionSnapshot(
        status: NotificationPermissionStatus.disabledInSettings,
        checkedAtUtc: nowUtc,
      );
    }

    return NotificationPermissionSnapshot(
      status: NotificationPermissionStatus.notRequested,
      checkedAtUtc: nowUtc,
    );
  }

  @override
  Future<NotificationPermissionSnapshot> requestPermissionWithSnapshot() async {
    final nowUtc = _nowUtcProvider().toUtc();
    if (_requestPermissionOverride != null) {
      final diag = await _requestPermissionOverride();
      if (diag != null) {
        final resolved = NotificationPolicyEngine.resolvePermissionSnapshot(
          diag,
          checkedAtUtc: nowUtc,
        );
        _lastPermissionSnapshot = resolved;
        return resolved;
      }
    }

    try {
      final raw = await _platformChannel.invokeMapMethod<dynamic, dynamic>(
        'requestNotificationPermission',
      );
      if (raw != null) {
        final resolved = NotificationPolicyEngine.resolvePermissionSnapshot(
          NotificationPermissionDiagnostics.fromMap(raw),
          checkedAtUtc: nowUtc,
        );
        _lastPermissionSnapshot = resolved;
        return resolved;
      }
    } catch (_) {}

    // Fallback to flutter_local_notifications / iOS plugin if platform bridge
    // is unavailable. Never assume granted without checking post-request status.
    try {
      final androidPlugin =
          _notificationsPlugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        final granted = await androidPlugin.requestNotificationsPermission();
        final resolved = NotificationPermissionSnapshot(
          status: (granted ?? false)
              ? NotificationPermissionStatus.enabled
              : NotificationPermissionStatus.denied,
          checkedAtUtc: nowUtc,
        );
        _lastPermissionSnapshot = resolved;
        return resolved;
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
        final resolved = NotificationPermissionSnapshot(
          status: (granted ?? false)
              ? NotificationPermissionStatus.enabled
              : NotificationPermissionStatus.denied,
          checkedAtUtc: nowUtc,
        );
        _lastPermissionSnapshot = resolved;
        return resolved;
      }
    } catch (_) {}

    return getPermissionSnapshot();
  }

  @override
  Future<bool> requestPermissions() async {
    final snapshot = await requestPermissionWithSnapshot();
    return snapshot.status.isEnabled;
  }

  @override
  Future<bool> openNotificationSettings({String? channelId}) async {
    if (_openSettingsOverride != null) {
      return _openSettingsOverride(channelId);
    }
    try {
      final opened = await _platformChannel.invokeMethod<bool>(
        'openNotificationSettings',
        channelId != null ? <String, dynamic>{'channelId': channelId} : null,
      );
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }

  NotificationDetails _buildDetailsForSpec(NotificationChannelSpec spec) {
    final androidDetails = AndroidNotificationDetails(
      spec.id,
      spec.name,
      channelDescription: spec.description,
      importance: _toAndroidImportance(spec.importance),
      priority: _toAndroidPriority(spec.importance),
      playSound: spec.playSound,
      enableVibration: spec.enableVibration,
      icon: '@mipmap/ic_launcher',
    );
    const iosDetails = DarwinNotificationDetails();
    return NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );
  }

  Future<void> _showNotificationWithDetails({
    required int notificationId,
    required String title,
    required String body,
    required NotificationDetails details,
    String? payload,
  }) async {
    if (_showOverride != null) {
      await _showOverride(
        id: notificationId,
        title: title,
        body: body,
        notificationDetails: details,
        payload: payload,
      );
      return;
    }
    await _notificationsPlugin.show(
      notificationId,
      title,
      body,
      details,
      payload: payload,
    );
  }

  Future<void> _zonedScheduleWithDetails({
    required int notificationId,
    required String title,
    required String body,
    required tz.TZDateTime scheduledTz,
    required NotificationDetails details,
    String? payload,
  }) async {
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

  Future<List<PendingNotificationRequest>> _getPendingRequestsSafe() async {
    if (_pendingRequestsOverride != null) {
      return _pendingRequestsOverride();
    }
    try {
      return await _notificationsPlugin.pendingNotificationRequests();
    } catch (_) {
      return const <PendingNotificationRequest>[];
    }
  }

  Future<void> _cancelByIntId(int notificationId) async {
    if (_cancelOverride != null) {
      await _cancelOverride(notificationId);
      return;
    }
    try {
      await _notificationsPlugin.cancel(notificationId);
    } catch (_) {}
  }

  @override
  Future<NotificationScheduleDecision> scheduleCategorizedNotification(
    NotificationScheduleRequest request,
  ) async {
    final nowUtc = _nowUtcProvider().toUtc();
    final pendingRequests = await _getPendingRequestsSafe();
    final activeOsIds = pendingRequests.map((r) => r.id).toSet();

    final decision = NotificationPolicyEngine.evaluateSchedule(
      request: request,
      preferences: _preferences,
      permissionSnapshot: _lastPermissionSnapshot,
      trackedByKey: _trackedMetadata,
      activeOsNotificationIds: activeOsIds,
      nowUtc: nowUtc,
    );

    if (decision.isDuplicate) {
      return decision;
    }

    if (!decision.shouldSchedule) {
      if (decision.skipReason ==
              NotificationScheduleSkipReason.categoryDisabled ||
          decision.skipReason == NotificationScheduleSkipReason.pastDue ||
          decision.skipReason ==
              NotificationScheduleSkipReason.channelBlocked ||
          decision.skipReason ==
              NotificationScheduleSkipReason.quietHoursSuppressed ||
          decision.skipReason ==
              NotificationScheduleSkipReason.permissionDenied) {
        _scheduledTimers.remove(request.notificationKey)?.cancel();
        if (_trackedMetadata.remove(request.notificationKey) != null) {
          _emitMetadataChanged();
        }
        await _cancelByIntId(decision.platformId);
      }
      return decision;
    }

    final spec = NotificationChannelCatalog.specForCategory(request.category);
    final details = _buildDetailsForSpec(spec);
    final effectiveTrigger = decision.effectiveScheduledAtUtc;

    _scheduledTimers.remove(request.notificationKey)?.cancel();
    await _cancelByIntId(decision.platformId);

    if (effectiveTrigger == null) {
      await _showNotificationWithDetails(
        notificationId: decision.platformId,
        title: request.title,
        body: request.body,
        details: details,
        payload: request.payload,
      );
    } else {
      final location = ensureAddisAbabaTimeZoneInitialized();
      final scheduledTz = tz.TZDateTime.from(effectiveTrigger, location);
      await _zonedScheduleWithDetails(
        notificationId: decision.platformId,
        title: request.title,
        body: request.body,
        scheduledTz: scheduledTz,
        details: details,
        payload: request.payload,
      );
    }

    _trackedMetadata[request.notificationKey] = ScheduledNotificationMetadata(
      notificationKey: request.notificationKey,
      platformId: decision.platformId,
      category: request.category,
      channelId: decision.channelId,
      title: request.title,
      body: request.body,
      scheduledAtUtc: effectiveTrigger,
      payload: request.payload,
      signature: decision.signature,
      updatedAtUtc: nowUtc,
      deferredByQuietHours: decision.deferredByQuietHours,
    );
    _emitMetadataChanged();
    return decision;
  }

  @override
  Future<void> scheduleReminder({
    required String id,
    required String title,
    required String body,
    required DateTime scheduledDateUtc,
    String? payload,
  }) async {
    await scheduleCategorizedNotification(
      NotificationScheduleRequest(
        notificationKey: id,
        category: NotificationCategory.tasks,
        title: title,
        body: body,
        scheduledAtUtc: scheduledDateUtc.toUtc(),
        payload: payload,
        quietHoursHandling: QuietHoursHandling.suppressDuringQuietHours,
      ),
    );
  }

  @override
  Future<void> scheduleCalendarEventReminder({
    required String id,
    required String title,
    required String body,
    required DateTime scheduledDateUtc,
    String? payload,
  }) async {
    await scheduleCategorizedNotification(
      NotificationScheduleRequest(
        notificationKey: id,
        category: NotificationCategory.calendar,
        title: title,
        body: body,
        scheduledAtUtc: scheduledDateUtc.toUtc(),
        payload: payload,
        quietHoursHandling: QuietHoursHandling.suppressDuringQuietHours,
      ),
    );
  }

  @override
  Future<void> cancelStaleTaskReminders(Set<String> activeTaskIds) async {
    final pending = await _getPendingRequestsSafe();
    var metadataChanged = false;
    final cancelledIds = <int>{};

    for (final request in pending) {
      final payload = request.payload;
      if (payload == null || !payload.startsWith('task:')) continue;
      final taskId = payload.substring('task:'.length).trim();
      if (!activeTaskIds.contains(taskId)) {
        await _cancelByIntId(request.id);
        cancelledIds.add(request.id);
        final canonicalKey =
            NotificationPolicyEngine.stableNotificationKey(
          NotificationCategory.tasks,
          taskId,
        );
        if (_trackedMetadata.remove(canonicalKey) != null) {
          metadataChanged = true;
        }
      }
    }

    final staleMetaKeys = <String>[];
    for (final entry in _trackedMetadata.entries) {
      if (entry.value.category != NotificationCategory.tasks) continue;
      final payload = entry.value.payload;
      String? taskId;
      if (payload != null && payload.startsWith('task:')) {
        taskId = payload.substring('task:'.length).trim();
      } else if (entry.key.startsWith('rem-task-')) {
        taskId = entry.key.substring('rem-task-'.length).trim();
      }
      if (taskId == null || !activeTaskIds.contains(taskId)) {
        staleMetaKeys.add(entry.key);
      }
    }
    for (final key in staleMetaKeys) {
      final removed = _trackedMetadata.remove(key);
      if (removed != null) {
        metadataChanged = true;
        if (!cancelledIds.contains(removed.platformId)) {
          await _cancelByIntId(removed.platformId);
        }
      }
    }

    if (metadataChanged) {
      _emitMetadataChanged();
    }
  }

  @override
  Future<void> cancelStaleCalendarReminders(
    Set<String> activeEventIds, {
    Set<String>? activeNotificationKeys,
  }) async {
    final pending = await _getPendingRequestsSafe();
    final activePlatformIds = activeNotificationKeys
        ?.map(deterministicNotificationId)
        .toSet();
    var metadataChanged = false;
    final cancelledIds = <int>{};

    for (final request in pending) {
      final payload = request.payload;
      if (payload == null || !payload.startsWith('calendar:')) continue;
      final eventId = payload.substring('calendar:'.length).trim();
      final isStaleEvent = !activeEventIds.contains(eventId);
      final isStaleOccurrence =
          activePlatformIds != null && !activePlatformIds.contains(request.id);
      if (isStaleEvent || isStaleOccurrence) {
        await _cancelByIntId(request.id);
        cancelledIds.add(request.id);
        final canonicalKey =
            NotificationPolicyEngine.stableNotificationKey(
          NotificationCategory.calendar,
          eventId,
        );
        if (_trackedMetadata.remove(canonicalKey) != null) {
          metadataChanged = true;
        }
      }
    }

    final staleMetaKeys = <String>[];
    for (final entry in _trackedMetadata.entries) {
      if (entry.value.category != NotificationCategory.calendar) continue;
      final payload = entry.value.payload;
      String? eventId;
      if (payload != null && payload.startsWith('calendar:')) {
        eventId = payload.substring('calendar:'.length).trim();
      } else if (entry.key.startsWith('cal-evt-')) {
        eventId = entry.key.substring('cal-evt-'.length).trim();
      }
      final isStaleEvent = eventId == null || !activeEventIds.contains(eventId);
      final isStaleOccurrence = activeNotificationKeys != null &&
          !activeNotificationKeys.contains(entry.key);
      if (isStaleEvent || isStaleOccurrence) {
        staleMetaKeys.add(entry.key);
      }
    }
    for (final key in staleMetaKeys) {
      final removed = _trackedMetadata.remove(key);
      if (removed != null) {
        metadataChanged = true;
        if (!cancelledIds.contains(removed.platformId)) {
          await _cancelByIntId(removed.platformId);
        }
      }
    }

    if (metadataChanged) {
      _emitMetadataChanged();
    }
  }

  @override
  Future<void> cancelStaleFinanceDailyReminders(
    Set<String> activeNotificationKeys,
  ) async {
    final pending = await _getPendingRequestsSafe();
    final activePlatformIds =
        activeNotificationKeys.map(deterministicNotificationId).toSet();
    var metadataChanged = false;
    final cancelledIds = <int>{};

    for (final request in pending) {
      final payload = request.payload?.trim().toLowerCase();
      if (payload == null ||
          (payload != 'finance:daily_close' &&
              !payload.startsWith('finance:daily_close:'))) {
        continue;
      }
      if (!activePlatformIds.contains(request.id)) {
        await _cancelByIntId(request.id);
        cancelledIds.add(request.id);
      }
    }

    final staleMetaKeys = <String>[];
    for (final entry in _trackedMetadata.entries) {
      if (entry.value.category != NotificationCategory.finance) continue;
      final key = entry.key;
      final isDailyKey =
          key == 'fin-daily-close' || key.startsWith('fin-daily-close-');
      final payload = entry.value.payload?.trim().toLowerCase();
      final isDailyPayload = payload == 'finance:daily_close' ||
          (payload != null && payload.startsWith('finance:daily_close:'));
      if (!isDailyKey && !isDailyPayload) continue;
      if (!activeNotificationKeys.contains(key)) {
        staleMetaKeys.add(key);
      }
    }
    for (final key in staleMetaKeys) {
      final removed = _trackedMetadata.remove(key);
      if (removed != null) {
        metadataChanged = true;
        if (!cancelledIds.contains(removed.platformId)) {
          await _cancelByIntId(removed.platformId);
        }
      }
    }

    if (metadataChanged) {
      _emitMetadataChanged();
    }
  }

  @override
  Future<void> cancelStaleDailyRhythmReminders(
    Set<String> activeNotificationKeys,
  ) async {
    final pending = await _getPendingRequestsSafe();
    final activePlatformIds =
        activeNotificationKeys.map(deterministicNotificationId).toSet();
    var metadataChanged = false;
    final cancelledIds = <int>{};

    for (final request in pending) {
      final payload = request.payload?.trim().toLowerCase();
      if (payload == null ||
          (payload != 'daily_rhythm' && !payload.startsWith('daily_rhythm:'))) {
        continue;
      }
      if (!activePlatformIds.contains(request.id)) {
        await _cancelByIntId(request.id);
        cancelledIds.add(request.id);
      }
    }

    final staleMetaKeys = <String>[];
    for (final entry in _trackedMetadata.entries) {
      if (entry.value.category != NotificationCategory.dailyRhythm) continue;
      final key = entry.key;
      final isDailyRhythmKey =
          key == 'daily-rhythm' || key.startsWith('daily-rhythm-');
      final payload = entry.value.payload?.trim().toLowerCase();
      final isDailyRhythmPayload = payload == 'daily_rhythm' ||
          (payload != null && payload.startsWith('daily_rhythm:'));
      if (!isDailyRhythmKey && !isDailyRhythmPayload) continue;
      if (!activeNotificationKeys.contains(key)) {
        staleMetaKeys.add(key);
      }
    }
    for (final key in staleMetaKeys) {
      final removed = _trackedMetadata.remove(key);
      if (removed != null) {
        metadataChanged = true;
        if (!cancelledIds.contains(removed.platformId)) {
          await _cancelByIntId(removed.platformId);
        }
      }
    }

    if (metadataChanged) {
      _emitMetadataChanged();
    }
  }

  Future<void> scheduleFinanceDueReminder({
    required String id,
    required String title,
    required String body,
    String? payload,
  }) async {
    await scheduleCategorizedNotification(
      NotificationScheduleRequest(
        notificationKey: id,
        category: NotificationCategory.finance,
        title: title,
        body: body,
        payload: payload ?? 'finance',
      ),
    );
  }

  @override
  Future<void> cancelNotificationByKey(String notificationKey) async {
    await cancelReminder(notificationKey);
  }

  static bool _payloadMatchesCategory(
    String? payload,
    NotificationCategory category,
  ) {
    if (payload == null || payload.trim().isEmpty) return false;
    final route = NotificationPolicyEngine.parseTapPayload(payload);
    return route?.category == category;
  }

  @override
  Future<void> cancelCategoryNotifications(
    NotificationCategory category,
  ) async {
    final cancelledIds = <int>{};
    var metadataChanged = false;
    final keysToRemove = _trackedMetadata.values
        .where((entry) => entry.category == category)
        .map((entry) => entry.notificationKey)
        .toList(growable: false);
    for (final key in keysToRemove) {
      _scheduledTimers.remove(key)?.cancel();
      final meta = _trackedMetadata.remove(key);
      if (meta != null) {
        metadataChanged = true;
        cancelledIds.add(meta.platformId);
        await _cancelByIntId(meta.platformId);
      } else {
        final pid = deterministicNotificationId(key);
        cancelledIds.add(pid);
        await _cancelByIntId(pid);
      }
    }

    final pending = await _getPendingRequestsSafe();
    for (final request in pending) {
      if (_payloadMatchesCategory(request.payload, category) &&
          !cancelledIds.contains(request.id)) {
        cancelledIds.add(request.id);
        await _cancelByIntId(request.id);
      }
    }

    if (metadataChanged) {
      _emitMetadataChanged();
    }
  }

  @override
  Future<void> cancelAllCategorizedNotifications() async {
    await cancelAllReminders();
  }

  @override
  Future<void> cancelReminder(String id) async {
    _scheduledTimers.remove(id)?.cancel();
    if (_trackedMetadata.remove(id) != null) {
      _emitMetadataChanged();
    }
    await _cancelByIntId(deterministicNotificationId(id));
  }

  @override
  Future<void> cancelAllReminders() async {
    for (final timer in _scheduledTimers.values) {
      timer.cancel();
    }
    _scheduledTimers.clear();
    if (_trackedMetadata.isNotEmpty) {
      _trackedMetadata.clear();
      _emitMetadataChanged();
    }
    if (_cancelAllOverride != null) {
      await _cancelAllOverride();
      return;
    }
    try {
      await _notificationsPlugin.cancelAll();
    } catch (_) {}
  }

  void dispose() {
    for (final timer in _scheduledTimers.values) {
      timer.cancel();
    }
    _scheduledTimers.clear();
    unawaited(_tapPayloadController.close());
  }
}
