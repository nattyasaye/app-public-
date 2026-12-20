import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/date/shared_date.dart';
import '../../core/interfaces/platform_service_interfaces.dart';
import '../../core/shared_foundation_core.dart';
import '../../domain/calendar/calendar_contracts.dart';
import '../../domain/calendar/calendar_models.dart';
import '../../domain/calendar/calendar_reminder_engine.dart';
import '../../domain/notifications/notification_contracts.dart';
import '../../domain/notifications/notification_models.dart';
import 'calendar_state.dart';

/// Module-scoped application controller for Daywell Calendar events.
class CalendarController extends ChangeNotifier {
  static const Uuid _uuid = Uuid();

  final ICalendarRepository _repository;
  final INotificationService? _notificationService;
  final DateTime Function() _nowUtcProvider;
  final Future<void> Function(String eventId)? _onEventDeleted;
  CalendarModuleState _state;
  bool _isDisposed = false;
  bool _notificationServiceReady = false;
  bool _didCleanupPendingOsReminders = false;
  final Map<String, CalendarReminderScheduleSignature> _scheduledReminders =
      <String, CalendarReminderScheduleSignature>{};

  static const String _permissionDeniedNotice =
      'Notifications are off on this device. Your reminder preference is '
      'saved — tap Allow to receive alerts.';

  CalendarController({
    required ICalendarRepository repository,
    INotificationService? notificationService,
    DateTime Function()? nowUtcProvider,
    CalendarModuleState? initialState,
    Future<void> Function(String eventId)? onEventDeleted,
  })  : _repository = repository,
        _notificationService = notificationService,
        _nowUtcProvider = nowUtcProvider ?? EthiopiaClock.nowUtc,
        _onEventDeleted = onEventDeleted,
        _state = initialState ?? CalendarModuleState();

  CalendarModuleState get state => _state;

  int get scheduledReminderCount => _scheduledReminders.length;

  @visibleForTesting
  Map<String, CalendarReminderScheduleSignature> get scheduledReminders =>
      Map<String, CalendarReminderScheduleSignature>.unmodifiable(
        _scheduledReminders,
      );

  void setSelectedCalendarDate(CalendarDate date) {
    _state = _state.copyWith(selectedCalendarDate: date);
    notifyListeners();
  }

  void openDateFromNavigation(CalendarDate date) {
    _state = _state.copyWith(
      selectedCalendarDate: date,
      externalFocusNonce: _state.externalFocusNonce + 1,
    );
    notifyListeners();
  }

  void setSelectedDate(DateTime date) {
    _state = _state.copyWith(selectedDate: date);
    notifyListeners();
  }

  void setViewMode(String mode) {
    _state = _state.copyWith(viewMode: mode);
    notifyListeners();
  }

  void setMonthDensityMode(CalendarMonthDensityMode mode) {
    if (_state.monthDensityMode == mode) return;
    _state = _state.copyWith(monthDensityMode: mode);
    notifyListeners();
  }

  void setPrimaryCalendarSystem(CalendarSystem system) {
    if (_state.primaryCalendarSystem == system) return;
    _state = _state.copyWith(primaryCalendarSystem: system);
    notifyListeners();
  }

  void clearReminderNotice() {
    if (_state.reminderNoticeMessage == null) return;
    _state = _state.copyWith(clearReminderNotice: true);
    notifyListeners();
  }

  Future<bool> _ensureNotificationInitialized() async {
    final service = _notificationService;
    if (service == null) return false;
    if (_notificationServiceReady) return true;
    try {
      await service.initialize();
      _notificationServiceReady = true;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestNotificationPermission({
    bool reconcileAfterGrant = true,
  }) async {
    final service = _notificationService;
    if (service == null) return false;
    try {
      await _ensureNotificationInitialized();
      final bool granted;
      if (service is INotificationCoordinator) {
        final snap = await service.requestPermissionWithSnapshot();
        granted = snap.status.isEnabled;
        final isExplicitlyDenied =
            snap.status == NotificationPermissionStatus.denied ||
                snap.status == NotificationPermissionStatus.permanentlyDenied ||
                snap.status == NotificationPermissionStatus.disabledInSettings;
        _state = _state.copyWith(
          notificationPermissionStatus: granted
              ? CalendarNotificationPermissionStatus.granted
              : isExplicitlyDenied
                  ? CalendarNotificationPermissionStatus.denied
                  : CalendarNotificationPermissionStatus.unknown,
          reminderNoticeMessage:
              isExplicitlyDenied ? _permissionDeniedNotice : null,
          clearReminderNotice: !isExplicitlyDenied,
        );
      } else {
        granted = await service.requestPermissions();
        _state = _state.copyWith(
          notificationPermissionStatus: granted
              ? CalendarNotificationPermissionStatus.granted
              : CalendarNotificationPermissionStatus.denied,
          reminderNoticeMessage: granted ? null : _permissionDeniedNotice,
          clearReminderNotice: granted,
        );
      }
      if (granted && reconcileAfterGrant) {
        await _reconcileReminders(_state.events);
      }
      notifyListeners();
      return granted;
    } catch (_) {
      _state = _state.copyWith(
        notificationPermissionStatus:
            CalendarNotificationPermissionStatus.denied,
        reminderNoticeMessage: _permissionDeniedNotice,
      );
      notifyListeners();
      return false;
    }
  }

  Future<void> _cancelNotificationKey(String key) async {
    _scheduledReminders.remove(key);
    final service = _notificationService;
    if (service == null) return;
    try {
      if (service is INotificationCoordinator) {
        await service.cancelNotificationByKey(key);
      } else {
        await service.cancelReminder(key);
      }
    } catch (_) {
      // Safe no-op in headless/test environments without plugin bindings.
    }
  }

  Future<void> _reconcileReminders(
    List<CalendarEventEntity> events, {
    DateTime? nowUtc,
    bool cleanupOsOrphans = false,
  }) async {
    final service = _notificationService;
    if (service == null || _isDisposed) return;

    final effectiveNow = (nowUtc ?? _nowUtcProvider()).toUtc();
    final isCoordinator = service is INotificationCoordinator;
    var explicitlyDenied = false;

    if (isCoordinator) {
      await _ensureNotificationInitialized();
      try {
        final snap = await service.getPermissionSnapshot();
        if (snap.status == NotificationPermissionStatus.denied ||
            snap.status == NotificationPermissionStatus.permanentlyDenied ||
            snap.status == NotificationPermissionStatus.disabledInSettings) {
          explicitlyDenied = true;
          if (_state.notificationPermissionStatus !=
              CalendarNotificationPermissionStatus.denied) {
            _state = _state.copyWith(
              notificationPermissionStatus:
                  CalendarNotificationPermissionStatus.denied,
              reminderNoticeMessage: _permissionDeniedNotice,
            );
          }
        } else if (snap.status.isEnabled &&
            _state.notificationPermissionStatus !=
                CalendarNotificationPermissionStatus.granted) {
          _state = _state.copyWith(
            notificationPermissionStatus:
                CalendarNotificationPermissionStatus.granted,
            clearReminderNotice: true,
          );
        }
      } catch (_) {}
    }

    final desiredSpecs = <CalendarEventReminderSpec>[];
    final desiredKeys = <String>{};
    final activeFutureEventIds = <String>{};
    for (final event in events) {
      final specs = CalendarReminderEngine.buildScheduleSpecs(
        event,
        nowUtc: effectiveNow,
      );
      if (specs.isNotEmpty) {
        activeFutureEventIds.add(event.id);
        for (final spec in specs) {
          desiredSpecs.add(spec);
          desiredKeys.add(spec.notificationKey);
        }
      }
    }

    final shouldCleanupOsOrphans =
        cleanupOsOrphans || !_didCleanupPendingOsReminders;
    if (shouldCleanupOsOrphans &&
        (isCoordinator || service is ICalendarNotificationService)) {
      await _ensureNotificationInitialized();
      try {
        if (isCoordinator) {
          await service.cancelStaleCalendarReminders(
            activeFutureEventIds,
            activeNotificationKeys: desiredKeys,
          );
        } else {
          await (service as ICalendarNotificationService)
              .cancelStaleCalendarReminders(activeFutureEventIds);
        }
      } catch (_) {
        // Safe no-op in headless/test environments without notification bindings.
      }
      _didCleanupPendingOsReminders = true;
    }

    if (isCoordinator) {
      for (final trackedKey in List<String>.from(_scheduledReminders.keys)) {
        if (!desiredKeys.contains(trackedKey)) {
          await _cancelNotificationKey(trackedKey);
        }
      }

      if (explicitlyDenied ||
          _state.notificationPermissionStatus ==
              CalendarNotificationPermissionStatus.denied) {
        for (final spec in desiredSpecs) {
          await _cancelNotificationKey(spec.notificationKey);
        }
        return;
      }

      for (final spec in desiredSpecs) {
        try {
          final decision = await service.scheduleCategorizedNotification(
            NotificationScheduleRequest(
              notificationKey: spec.notificationKey,
              category: NotificationCategory.calendar,
              title: spec.title,
              body: spec.body,
              scheduledAtUtc: spec.triggerUtc,
              payload: spec.payload,
              quietHoursHandling: QuietHoursHandling.suppressDuringQuietHours,
              requirePermissionGranted: explicitlyDenied,
            ),
          );
          if (decision.shouldSchedule || decision.isDuplicate) {
            _scheduledReminders[spec.notificationKey] = spec.signature;
          } else {
            _scheduledReminders.remove(spec.notificationKey);
          }
        } catch (_) {
          // Safe no-op in headless/test environments without notification bindings.
        }
      }
      return;
    }

    final plan = CalendarReminderEngine.planReconciliation(
      events: events,
      trackedSchedules: _scheduledReminders,
      nowUtc: effectiveNow,
    );

    if (plan.isNoOp) return;

    await _ensureNotificationInitialized();

    for (final key in plan.keysToCancel) {
      await _cancelNotificationKey(key);
    }

    if (_state.notificationPermissionStatus ==
        CalendarNotificationPermissionStatus.denied) {
      return;
    }

    for (final spec in plan.specsToSchedule) {
      try {
        if (service is ICalendarNotificationService) {
          await service.scheduleCalendarEventReminder(
            id: spec.notificationKey,
            title: spec.title,
            body: spec.body,
            scheduledDateUtc: spec.triggerUtc,
            payload: spec.payload,
          );
        } else {
          await service.scheduleReminder(
            id: spec.notificationKey,
            title: spec.title,
            body: spec.body,
            scheduledDateUtc: spec.triggerUtc,
            payload: spec.payload,
          );
        }
        _scheduledReminders[spec.notificationKey] = spec.signature;
      } catch (_) {
        // Safe no-op in headless/test environments without notification bindings.
      }
    }
  }

  /// Reconciles local notifications for all stored Calendar events (for startup,
  /// backup restore, snapshot import, and seed purge).
  Future<void> reconcileReminders({
    bool clearTrackedFirst = false,
    DateTime? nowUtc,
  }) async {
    if (clearTrackedFirst) {
      for (final key in List<String>.from(_scheduledReminders.keys)) {
        await _cancelNotificationKey(key);
      }
    }
    try {
      final loaded = _state.events.isNotEmpty
          ? _state.events
          : await _repository.getEvents();
      await _reconcileReminders(
        loaded,
        nowUtc: nowUtc,
        cleanupOsOrphans: clearTrackedFirst,
      );
    } catch (_) {
      // Preserve loaded state cleanly if notification reconciliation fails.
    }
  }

  Future<void> loadAll() async {
    _state = _state.copyWith(isLoading: true, clearError: true);
    notifyListeners();
    try {
      final loaded = await _repository.getEvents();
      _state = _state.copyWith(
        events: List<CalendarEventEntity>.unmodifiable(loaded),
        isLoading: false,
        clearError: true,
      );
      await _reconcileReminders(loaded);
    } catch (e) {
      _state = _state.copyWith(
        isLoading: false,
        errorMessage: e.toString(),
      );
    }
    notifyListeners();
  }

  Future<CalendarEventEntity?> createEvent({
    required String title,
    required String dateIso,
    String? endDateIso,
    String? startTime,
    String? endTime,
    bool isAllDay = false,
    String category = SharedCalendarContracts.defaultCategory,
    String colorHex = '#1B4D3E',
    bool hasReminder = false,
    String? notes,
    String? location,
    String? recurrence,
  }) async {
    final now = _nowUtcProvider().toUtc();
    try {
      final event = CalendarEventEntity(
        id: 'evt-${now.millisecondsSinceEpoch}-${_uuid.v4().substring(0, 8)}',
        title: title.trim(),
        dateIso: dateIso,
        endDateIso: endDateIso,
        startTime: startTime,
        endTime: endTime,
        isAllDay: isAllDay,
        category: category,
        colorHex: colorHex,
        hasReminder: hasReminder,
        notes: notes?.trim(),
        location: location?.trim(),
        recurrence: recurrence,
        createdAt: now,
        updatedAt: now,
      );

      final created = await _repository.createEvent(event);
      final updated = await _repository.getEvents();
      _state = _state.copyWith(
        events: List<CalendarEventEntity>.unmodifiable(updated),
        clearError: true,
      );

      if (created.hasReminder &&
          _notificationService != null &&
          _state.notificationPermissionStatus ==
              CalendarNotificationPermissionStatus.unknown) {
        await requestNotificationPermission(reconcileAfterGrant: false);
      }
      await _reconcileReminders(_state.events);
      notifyListeners();
      return created;
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
      notifyListeners();
      return null;
    }
  }

  Future<void> updateEvent(CalendarEventEntity event) async {
    try {
      await _repository.updateEvent(event);
      final updated = await _repository.getEvents();
      _state = _state.copyWith(
        events: List<CalendarEventEntity>.unmodifiable(updated),
        clearError: true,
      );

      if (event.hasReminder &&
          _notificationService != null &&
          _state.notificationPermissionStatus ==
              CalendarNotificationPermissionStatus.unknown) {
        await requestNotificationPermission(reconcileAfterGrant: false);
      }
      await _reconcileReminders(
        _state.events,
        cleanupOsOrphans: _notificationService is INotificationCoordinator,
      );
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
    }
    notifyListeners();
  }

  Future<void> deleteEvent(String id) async {
    try {
      await _repository.deleteEvent(id);
      if (_onEventDeleted != null) {
        await _onEventDeleted(id);
      }
      final remaining = _state.events.where((e) => e.id != id).toList();
      _state = _state.copyWith(
        events: List<CalendarEventEntity>.unmodifiable(remaining),
        clearError: true,
      );
      await _cancelNotificationKey(CalendarReminderEngine.notificationKey(id));
      await _reconcileReminders(
        remaining,
        cleanupOsOrphans: _notificationService is INotificationCoordinator,
      );
    } catch (e) {
      _state = _state.copyWith(errorMessage: e.toString());
    }
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (_isDisposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    super.dispose();
  }
}
