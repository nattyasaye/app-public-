import 'dart:async';
import 'package:flutter/foundation.dart';

import '../../core/date/shared_date.dart';
import '../../core/interfaces/platform_service_interfaces.dart';
import '../../domain/notifications/notification_contracts.dart';
import '../../domain/notifications/notification_models.dart';
import '../../domain/notifications/notification_policy_engine.dart';
import 'notifications_state.dart';

typedef ReadAppSettingFn = Future<String?> Function(String key);
typedef WriteAppSettingFn = Future<void> Function(String key, String value);

/// Application-layer coordinator for Daywell's unified notification system.
///
/// Owns persisted notification preferences (`notification_preferences_v1`),
/// device-local scheduling metadata (`device_notification_scheduled_metadata_v1`),
/// Android runtime permission state, tap routing state, and centralized schedule
/// & cancellation APIs.
class NotificationsController extends ChangeNotifier {
  final INotificationService _notificationService;
  final ReadAppSettingFn _readAppSetting;
  final WriteAppSettingFn _writeAppSetting;
  final DateTime Function() _nowUtcProvider;

  NotificationsState _state = NotificationsState();
  StreamSubscription<String>? _tapSubscription;
  bool _isDisposed = false;

  NotificationsController({
    required INotificationService notificationService,
    required ReadAppSettingFn readAppSetting,
    required WriteAppSettingFn writeAppSetting,
    DateTime Function()? nowUtcProvider,
  })  : _notificationService = notificationService,
        _readAppSetting = readAppSetting,
        _writeAppSetting = writeAppSetting,
        _nowUtcProvider = nowUtcProvider ?? EthiopiaClock.nowUtc {
    final coordinator = _coordinator;
    if (coordinator != null) {
      _tapSubscription = coordinator.tapPayloadStream.listen(handleTapPayload);
    }
  }

  NotificationsState get state => _state;
  NotificationPreferences get preferences => _state.preferences;
  NotificationPermissionSnapshot get permissionSnapshot =>
      _state.permissionSnapshot;
  List<ScheduledNotificationMetadata> get scheduledMetadata =>
      _state.scheduledMetadata;
  NotificationTapRoute? get pendingTapRoute => _state.pendingTapRoute;

  INotificationCoordinator? get _coordinator {
    final svc = _notificationService;
    return svc is INotificationCoordinator ? svc : null;
  }

  void _setState(NotificationsState next) {
    if (_isDisposed) return;
    _state = next;
    notifyListeners();
  }

  void _syncPolicyToService() {
    _coordinator?.syncPolicyState(
      preferences: _state.preferences,
      trackedMetadata: _state.scheduledMetadata,
      permissionSnapshot: _state.permissionSnapshot,
      onMetadataChanged: _onServiceMetadataChanged,
    );
  }

  void _onServiceMetadataChanged(List<ScheduledNotificationMetadata> updated) {
    if (_isDisposed) return;
    _setState(
      _state.copyWith(
        scheduledMetadata: List<ScheduledNotificationMetadata>.unmodifiable(
          updated,
        ),
      ),
    );
    unawaited(_persistMetadata(updated));
  }

  Future<void> _persistPreferences(NotificationPreferences prefs) async {
    await _writeAppSetting(
      NotificationPreferences.settingsKey,
      prefs.toJsonString(),
    );
  }

  Future<void> _persistMetadata(
    List<ScheduledNotificationMetadata> items,
  ) async {
    await _writeAppSetting(
      NotificationPreferences.scheduledMetadataSettingsKey,
      ScheduledNotificationMetadata.encodeList(items),
    );
  }

  Future<void> loadAll() async {
    _setState(_state.copyWith(isLoading: true, clearError: true));
    try {
      await _notificationService.initialize();
      final rawPrefs = await _readAppSetting(
        NotificationPreferences.settingsKey,
      );
      final prefs = NotificationPreferences.fromJsonString(rawPrefs);

      final rawMeta = await _readAppSetting(
        NotificationPreferences.scheduledMetadataSettingsKey,
      );
      final metadata = ScheduledNotificationMetadata.decodeList(rawMeta);

      final snapshot = await _resolveCurrentPermissionSnapshot();
      _setState(
        _state.copyWith(
          isLoading: false,
          preferences: prefs,
          scheduledMetadata: metadata,
          permissionSnapshot: snapshot,
        ),
      );
      _syncPolicyToService();

      final initialTap = await _coordinator?.consumeInitialTapPayload();
      if (initialTap != null) {
        handleTapPayload(initialTap);
      }
    } catch (e) {
      _setState(
        _state.copyWith(
          isLoading: false,
          errorMessage: 'Unable to load notification preferences: $e',
        ),
      );
    }
  }

  Future<NotificationPermissionSnapshot>
      _resolveCurrentPermissionSnapshot() async {
    final coordinator = _coordinator;
    if (coordinator != null) {
      return coordinator.getPermissionSnapshot();
    }
    return NotificationPermissionSnapshot(
      status: NotificationPermissionStatus.notRequested,
      checkedAtUtc: _nowUtcProvider().toUtc(),
    );
  }

  /// Re-evaluates live Android permission & restriction diagnostics (e.g. on
  /// `AppLifecycleState.resumed` after returning from OS settings).
  Future<NotificationPermissionSnapshot> refreshPermissionStatus() async {
    final snapshot = await _resolveCurrentPermissionSnapshot();
    _setState(_state.copyWith(permissionSnapshot: snapshot));
    _syncPolicyToService();
    return snapshot;
  }

  /// Requests Android notification permission when allowed, or returns the
  /// current `permanentlyDenied` / `disabledInSettings` status without
  /// spamming OS dialogs.
  Future<NotificationPermissionSnapshot> requestPermission() async {
    final current = await refreshPermissionStatus();
    if (current.status.isEnabled || current.status.requiresSettingsRedirect) {
      return current;
    }

    _setState(_state.copyWith(isRequestingPermission: true, clearError: true));
    try {
      final coordinator = _coordinator;
      final NotificationPermissionSnapshot resolved;
      if (coordinator != null) {
        resolved = await coordinator.requestPermissionWithSnapshot();
      } else {
        final granted = await _notificationService.requestPermissions();
        resolved = NotificationPermissionSnapshot(
          status: granted
              ? NotificationPermissionStatus.enabled
              : NotificationPermissionStatus.denied,
          checkedAtUtc: _nowUtcProvider().toUtc(),
        );
      }

      _setState(
        _state.copyWith(
          isRequestingPermission: false,
          permissionSnapshot: resolved,
        ),
      );
      _syncPolicyToService();
      return resolved;
    } catch (e) {
      final fallback = await _resolveCurrentPermissionSnapshot();
      _setState(
        _state.copyWith(
          isRequestingPermission: false,
          permissionSnapshot: fallback,
          errorMessage: 'Unable to check notification permission: $e',
        ),
      );
      return fallback;
    }
  }

  Future<bool> openAndroidNotificationSettings({String? channelId}) async {
    final coordinator = _coordinator;
    if (coordinator == null) return false;
    return coordinator.openNotificationSettings(channelId: channelId);
  }

  Future<void> setCategoryEnabled(
    NotificationCategory category,
    bool enabled,
  ) async {
    final nextPrefs = _state.preferences.withCategoryEnabled(category, enabled);
    if (nextPrefs == _state.preferences) return;
    _setState(_state.copyWith(preferences: nextPrefs, clearError: true));
    _syncPolicyToService();
    await _persistPreferences(nextPrefs);

    if (!enabled) {
      await cancelCategoryNotifications(category);
    }
  }

  Future<void> setQuietHours({
    bool? enabled,
    String? startTime,
    String? endTime,
  }) async {
    final nextPrefs = _state.preferences.copyWith(
      quietHoursEnabled: enabled,
      quietHoursStart: startTime,
      quietHoursEnd: endTime,
    );
    if (nextPrefs == _state.preferences) return;
    _setState(_state.copyWith(preferences: nextPrefs, clearError: true));
    _syncPolicyToService();
    await _persistPreferences(nextPrefs);
  }

  Future<void> setFinanceReminderTime(String hhMm) async {
    final nextPrefs = _state.preferences.copyWith(
      financeReminderTime: hhMm,
      financeReminderTimeZoneValue:
          NotificationPreferences.financeReminderTimeZone,
    );
    if (nextPrefs == _state.preferences) return;
    _setState(_state.copyWith(preferences: nextPrefs, clearError: true));
    _syncPolicyToService();
    await _persistPreferences(nextPrefs);
  }

  Future<void> setDailyRhythmReminderTime(String hhMm) async {
    final nextPrefs = _state.preferences.copyWith(
      dailyRhythmReminderTime: hhMm,
    );
    if (nextPrefs == _state.preferences) return;
    _setState(_state.copyWith(preferences: nextPrefs, clearError: true));
    _syncPolicyToService();
    await _persistPreferences(nextPrefs);
  }

  Future<void> updatePreferences(NotificationPreferences nextPrefs) async {
    _setState(_state.copyWith(preferences: nextPrefs, clearError: true));
    _syncPolicyToService();
    await _persistPreferences(nextPrefs);
  }

  Future<NotificationScheduleDecision> scheduleNotification(
    NotificationScheduleRequest request,
  ) async {
    final coordinator = _coordinator;
    if (coordinator != null) {
      _syncPolicyToService();
      return coordinator.scheduleCategorizedNotification(request);
    }

    final decision = NotificationPolicyEngine.evaluateSchedule(
      request: request,
      preferences: _state.preferences,
      permissionSnapshot: _state.permissionSnapshot,
      nowUtc: _nowUtcProvider().toUtc(),
    );
    if (decision.shouldSchedule) {
      await _notificationService.scheduleReminder(
        id: request.notificationKey,
        title: request.title,
        body: request.body,
        scheduledDateUtc:
            decision.effectiveScheduledAtUtc ?? _nowUtcProvider().toUtc(),
        payload: request.payload,
      );
    }
    return decision;
  }

  Future<void> cancelNotification(String notificationKey) async {
    final coordinator = _coordinator;
    if (coordinator != null) {
      await coordinator.cancelNotificationByKey(notificationKey);
      return;
    }
    await _notificationService.cancelReminder(notificationKey);
  }

  Future<void> cancelCategoryNotifications(
    NotificationCategory category,
  ) async {
    final coordinator = _coordinator;
    if (coordinator != null) {
      await coordinator.cancelCategoryNotifications(category);
      return;
    }
    final remaining = _state.scheduledMetadata
        .where((item) => item.category != category)
        .toList(growable: false);
    final toCancel = _state.scheduledMetadata
        .where((item) => item.category == category)
        .toList(growable: false);
    for (final entry in toCancel) {
      await _notificationService.cancelReminder(entry.notificationKey);
    }
    if (toCancel.isNotEmpty) {
      _setState(_state.copyWith(scheduledMetadata: remaining));
      await _persistMetadata(remaining);
    }
  }

  Future<void> cancelAllNotifications() async {
    final coordinator = _coordinator;
    if (coordinator != null) {
      await coordinator.cancelAllCategorizedNotifications();
      return;
    }
    await _notificationService.cancelAllReminders();
    _setState(
      _state.copyWith(
        scheduledMetadata: const <ScheduledNotificationMetadata>[],
      ),
    );
    await _persistMetadata(const <ScheduledNotificationMetadata>[]);
  }

  void handleTapPayload(String rawPayload) {
    final route = NotificationPolicyEngine.parseTapPayload(rawPayload);
    if (route == null) return;
    _setState(_state.copyWith(pendingTapRoute: route));
  }

  NotificationTapRoute? consumePendingTapRoute() {
    final route = _state.pendingTapRoute;
    if (route == null) return null;
    _setState(_state.copyWith(clearPendingTapRoute: true));
    return route;
  }

  @override
  void dispose() {
    _isDisposed = true;
    unawaited(_tapSubscription?.cancel());
    _tapSubscription = null;
    super.dispose();
  }
}
