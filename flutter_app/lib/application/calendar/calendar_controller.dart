import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/date/shared_date.dart';
import '../../core/interfaces/platform_service_interfaces.dart';
import '../../core/shared_foundation_core.dart';
import '../../domain/calendar/calendar_contracts.dart';
import '../../domain/calendar/calendar_models.dart';
import '../../domain/calendar/calendar_reminder_engine.dart';
import '../../domain/calendar/calendar_view_helpers.dart';
import '../../domain/notifications/notification_contracts.dart';
import '../../domain/notifications/notification_models.dart';
import 'calendar_state.dart';

typedef CalendarReadSettingFn = Future<String?> Function(String key);
typedef CalendarWriteSettingFn = Future<void> Function(
  String key,
  String value,
);

/// Module-scoped application controller for Daywell Calendar events.
class CalendarController extends ChangeNotifier {
  static const Uuid _uuid = Uuid();
  static const String preferencesSettingKey = 'calendar_preferences_v1';
  static const String _primaryCalendarSystemField = 'primaryCalendarSystem';
  static const String _monthDensityModeField = 'monthDensityMode';

  /// Parses persisted `calendar_preferences_v1` JSON safely, validating each
  /// field independently and ignoring unknown fields for forward compatibility.
  static ({
    CalendarSystem primaryCalendarSystem,
    CalendarMonthDensityMode monthDensityMode,
  }) decodePreferencesJson(String? raw) {
    var system = CalendarSystem.gregorian;
    var density = CalendarMonthDensityMode.compact;
    if (raw == null || raw.trim().isEmpty) {
      return (primaryCalendarSystem: system, monthDensityMode: density);
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return (primaryCalendarSystem: system, monthDensityMode: density);
    }
    if (decoded is! Map) {
      return (primaryCalendarSystem: system, monthDensityMode: density);
    }
    final rawSystem = decoded[_primaryCalendarSystemField];
    if (rawSystem is String) {
      switch (rawSystem.trim()) {
        case 'gregorian':
          system = CalendarSystem.gregorian;
        case 'ethiopian':
          system = CalendarSystem.ethiopian;
      }
    }
    final rawDensity = decoded[_monthDensityModeField];
    if (rawDensity is String) {
      switch (rawDensity.trim()) {
        case 'compact':
          density = CalendarMonthDensityMode.compact;
        case 'stacked':
          density = CalendarMonthDensityMode.stacked;
        case 'list':
          density = CalendarMonthDensityMode.list;
      }
    }
    return (primaryCalendarSystem: system, monthDensityMode: density);
  }

  /// Encodes the persisted Stage 1.2 Calendar preferences as JSON.
  static String encodePreferencesJson({
    required CalendarSystem primaryCalendarSystem,
    required CalendarMonthDensityMode monthDensityMode,
  }) {
    return jsonEncode(<String, String>{
      _primaryCalendarSystemField: primaryCalendarSystem.name,
      _monthDensityModeField: monthDensityMode.name,
    });
  }

  final ICalendarRepository _repository;
  final INotificationService? _notificationService;
  final CalendarReadSettingFn? _readAppSetting;
  final CalendarWriteSettingFn? _writeAppSetting;
  final DateTime Function() _nowUtcProvider;
  final Future<void> Function(String eventId)? _onEventDeleted;
  CalendarModuleState _state;
  bool _isDisposed = false;
  bool _notificationServiceReady = false;
  bool _didCleanupPendingOsReminders = false;
  Future<void>? _preferencesWriteQueue;
  int _preferencesLoadGeneration = 0;
  int _preferencesWriteGeneration = 0;
  int _primarySystemMutationEpoch = 0;
  int _monthDensityMutationEpoch = 0;
  String? _lastWriteErrorMessage;
  CalendarEventEntity? _lastCreateConflictEvent;
  final Set<String> _inFlightEventWrites = <String>{};
  final Set<String> _recentlyDeletedEventIds = <String>{};
  final Map<String, CalendarReminderScheduleSignature> _scheduledReminders =
      <String, CalendarReminderScheduleSignature>{};

  static const String _permissionDeniedNotice =
      'Notifications are off on this device. Your reminder preference is '
      'saved — tap Allow to receive alerts.';

  CalendarController({
    required ICalendarRepository repository,
    INotificationService? notificationService,
    CalendarReadSettingFn? readAppSetting,
    CalendarWriteSettingFn? writeAppSetting,
    DateTime Function()? nowUtcProvider,
    CalendarModuleState? initialState,
    Future<void> Function(String eventId)? onEventDeleted,
  })  : _repository = repository,
        _notificationService = notificationService,
        _readAppSetting = readAppSetting,
        _writeAppSetting = writeAppSetting,
        _nowUtcProvider = nowUtcProvider ?? EthiopiaClock.nowUtc,
        _onEventDeleted = onEventDeleted,
        _state = initialState ?? CalendarModuleState();

  CalendarModuleState get state => _state;

  /// Scoped error message from the most recent failed create/update/delete write,
  /// kept separate from [CalendarModuleState.errorMessage] so load failures
  /// and form-level save failures do not replace the loaded Calendar workspace.
  String? get lastWriteErrorMessage => _lastWriteErrorMessage;

  /// Persisted event returned when a retried create hit an existing record
  /// whose persisted fields differ from the user's latest attempted draft.
  CalendarEventEntity? get lastCreateConflictEvent => _lastCreateConflictEvent;

  /// Clears the most recent form-level event write error and conflict state.
  void clearWriteError() {
    if (_lastWriteErrorMessage == null && _lastCreateConflictEvent == null) {
      return;
    }
    _lastWriteErrorMessage = null;
    _lastCreateConflictEvent = null;
    notifyListeners();
  }

  /// Generates a stable event ID suitable for idempotent create retries.
  String generateEventId() {
    final now = _nowUtcProvider().toUtc();
    return 'evt-${now.millisecondsSinceEpoch}-${_uuid.v4().substring(0, 8)}';
  }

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

  @visibleForTesting
  Future<void> flushPreferenceWrites() async {
    while (_preferencesWriteQueue != null) {
      await _preferencesWriteQueue;
    }
  }

  void _enqueuePreferencesWrite({
    required CalendarSystem primaryCalendarSystem,
    required CalendarMonthDensityMode monthDensityMode,
  }) {
    final writeFn = _writeAppSetting;
    if (writeFn == null || _isDisposed) return;
    final writeGeneration = _preferencesWriteGeneration;
    final payload = encodePreferencesJson(
      primaryCalendarSystem: primaryCalendarSystem,
      monthDensityMode: monthDensityMode,
    );
    final previous = _preferencesWriteQueue;
    final done = Completer<void>();
    final turnFuture = done.future;
    _preferencesWriteQueue = turnFuture;

    Future<void> runWrite() async {
      try {
        if (!_isDisposed && writeGeneration == _preferencesWriteGeneration) {
          await writeFn(preferencesSettingKey, payload);
        }
      } catch (_) {
        // Keep responsive in-memory state if local settings storage fails.
      } finally {
        if (!done.isCompleted) done.complete();
        if (identical(_preferencesWriteQueue, turnFuture)) {
          _preferencesWriteQueue = null;
        }
      }
    }

    if (previous == null) {
      unawaited(runWrite());
    } else {
      unawaited(
        previous.then(
          (_) => runWrite(),
          onError: (Object _) => runWrite(),
        ),
      );
    }
  }

  void setMonthDensityMode(CalendarMonthDensityMode mode) {
    if (_state.monthDensityMode == mode) return;
    _monthDensityMutationEpoch++;
    _state = _state.copyWith(monthDensityMode: mode);
    notifyListeners();
    _enqueuePreferencesWrite(
      primaryCalendarSystem: _state.primaryCalendarSystem,
      monthDensityMode: _state.monthDensityMode,
    );
  }

  void setPrimaryCalendarSystem(CalendarSystem system) {
    if (_state.primaryCalendarSystem == system) return;
    _primarySystemMutationEpoch++;
    _state = _state.copyWith(primaryCalendarSystem: system);
    notifyListeners();
    _enqueuePreferencesWrite(
      primaryCalendarSystem: _state.primaryCalendarSystem,
      monthDensityMode: _state.monthDensityMode,
    );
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

  Future<void> loadAll({bool fromRestore = false}) async {
    final loadGeneration = ++_preferencesLoadGeneration;
    if (fromRestore) {
      _preferencesWriteGeneration++;
    }
    final initialPrimaryEpoch = _primarySystemMutationEpoch;
    final initialDensityEpoch = _monthDensityMutationEpoch;
    _state = _state.copyWith(isLoading: true, clearError: true);
    notifyListeners();
    try {
      final loaded = await _repository.getEvents();
      final readFn = _readAppSetting;
      CalendarSystem? restoredPrimarySystem;
      CalendarMonthDensityMode? restoredDensityMode;
      var preferencesReadSucceeded = false;
      if (readFn != null && !_isDisposed) {
        try {
          final rawPrefs = await readFn(preferencesSettingKey);
          final decoded = decodePreferencesJson(rawPrefs);
          restoredPrimarySystem = decoded.primaryCalendarSystem;
          restoredDensityMode = decoded.monthDensityMode;
          preferencesReadSucceeded = true;
        } catch (_) {
          // Keep current in-memory preferences if reading settings fails.
        }
      }
      if (_isDisposed) return;

      final isLatestPrefsLoad = loadGeneration == _preferencesLoadGeneration;
      final shouldApplyPrimary = preferencesReadSucceeded &&
          isLatestPrefsLoad &&
          (fromRestore || _primarySystemMutationEpoch == initialPrimaryEpoch);
      final shouldApplyDensity = preferencesReadSucceeded &&
          isLatestPrefsLoad &&
          (fromRestore || _monthDensityMutationEpoch == initialDensityEpoch);

      if (fromRestore) {
        _recentlyDeletedEventIds.clear();
      }
      final filteredLoaded = _recentlyDeletedEventIds.isEmpty
          ? loaded
          : loaded
              .where((e) => !_recentlyDeletedEventIds.contains(e.id))
              .toList(growable: false);
      _state = _state.copyWith(
        events: List<CalendarEventEntity>.unmodifiable(filteredLoaded),
        primaryCalendarSystem:
            shouldApplyPrimary ? restoredPrimarySystem : null,
        monthDensityMode: shouldApplyDensity ? restoredDensityMode : null,
        isLoading: false,
        clearError: true,
      );
      await _reconcileReminders(filteredLoaded);
    } catch (e) {
      if (_isDisposed) return;
      _state = _state.copyWith(
        isLoading: false,
        errorMessage: e.toString(),
      );
    }
    notifyListeners();
  }

  /// Searches the complete persisted Calendar event repository without any
  /// visible-window restriction.
  ///
  /// Uses [ICalendarRepository.getEvents] as the authoritative source of truth,
  /// excludes any recently deleted IDs pending refresh, and delegates matching,
  /// deduplication, and deterministic sorting to [CalendarViewHelpers.searchEvents].
  Future<List<CalendarEventEntity>> searchEvents(
    String query, {
    String categoryFilter = 'all',
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty || _isDisposed) {
      return const <CalendarEventEntity>[];
    }
    final allEvents = await _repository.getEvents();
    if (_isDisposed) {
      return const <CalendarEventEntity>[];
    }
    final visibleEvents = _recentlyDeletedEventIds.isEmpty
        ? allEvents
        : allEvents
            .where((e) => !_recentlyDeletedEventIds.contains(e.id))
            .toList(growable: false);
    return CalendarViewHelpers.searchEvents(
      visibleEvents,
      trimmed,
      categoryFilter: categoryFilter,
    );
  }

  bool _matchesAttemptedCreatePayload(
    CalendarEventEntity existing,
    CalendarEventEntity attempted,
  ) {
    final existingTitle = existing.title.trim().isEmpty
        ? 'Untitled Event'
        : existing.title.trim();
    final attemptedTitle = attempted.title.trim().isEmpty
        ? 'Untitled Event'
        : attempted.title.trim();
    return existing.id == attempted.id &&
        existingTitle == attemptedTitle &&
        existing.dateIso == attempted.dateIso &&
        existing.endDateIso == attempted.endDateIso &&
        existing.isAllDay == attempted.isAllDay &&
        existing.startTime == attempted.startTime &&
        existing.endTime == attempted.endTime &&
        existing.category == attempted.category &&
        existing.colorHex == attempted.colorHex &&
        existing.hasReminder == attempted.hasReminder &&
        (existing.notes?.trim() ?? '') == (attempted.notes?.trim() ?? '') &&
        (existing.location?.trim() ?? '') ==
            (attempted.location?.trim() ?? '') &&
        existing.recurrence == attempted.recurrence;
  }

  List<CalendarEventEntity> _mergeSavedEventIntoState(
    CalendarEventEntity saved,
  ) {
    final next = _state.events
        .where((e) => !_recentlyDeletedEventIds.contains(e.id))
        .toList();
    if (!_recentlyDeletedEventIds.contains(saved.id)) {
      final idx = next.indexWhere((e) => e.id == saved.id);
      if (idx >= 0) {
        next[idx] = saved;
      } else {
        next.add(saved);
      }
    }
    next.sort((a, b) {
      final dateCmp = a.dateIso.compareTo(b.dateIso);
      if (dateCmp != 0) return dateCmp;
      return (a.startTime ?? '').compareTo(b.startTime ?? '');
    });
    return List<CalendarEventEntity>.unmodifiable(next);
  }

  Future<void> _finalizeSavedEventState({
    required CalendarEventEntity saved,
    required bool cleanupOsOrphans,
  }) async {
    List<CalendarEventEntity> refreshed;
    try {
      final fetched = await _repository.getEvents();
      final filtered = _recentlyDeletedEventIds.isEmpty
          ? fetched
          : fetched
              .where((e) => !_recentlyDeletedEventIds.contains(e.id))
              .toList(growable: false);
      refreshed = List<CalendarEventEntity>.unmodifiable(filtered);
    } catch (_) {
      // The DB write already succeeded; keep memory consistent rather than
      // falsely reporting a failed save that would trigger duplicate retries.
      refreshed = _mergeSavedEventIntoState(saved);
    }
    if (_isDisposed) return;

    _lastWriteErrorMessage = null;
    _lastCreateConflictEvent = null;
    _state = _state.copyWith(events: refreshed);

    try {
      if (saved.hasReminder &&
          _notificationService != null &&
          _state.notificationPermissionStatus ==
              CalendarNotificationPermissionStatus.unknown) {
        await requestNotificationPermission(reconcileAfterGrant: false);
      }
      await _reconcileReminders(
        _state.events,
        cleanupOsOrphans: cleanupOsOrphans,
      );
    } catch (_) {
      // Notification errors must not make a confirmed DB write appear failed.
    }
    notifyListeners();
  }

  Future<CalendarEventEntity?> createEvent({
    String? id,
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
    final suppliedId = id?.trim();
    final hasExplicitId = suppliedId != null && suppliedId.isNotEmpty;
    final resolvedId = hasExplicitId
        ? suppliedId
        : 'evt-${now.millisecondsSinceEpoch}-${_uuid.v4().substring(0, 8)}';
    if (_inFlightEventWrites.contains(resolvedId)) {
      return null;
    }
    _inFlightEventWrites.add(resolvedId);
    _lastCreateConflictEvent = null;
    try {
      final event = CalendarEventEntity(
        id: resolvedId,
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

      final CalendarEventEntity created;
      try {
        created = await _repository.createEvent(event);
      } catch (_) {
        if (hasExplicitId) {
          CalendarEventEntity? alreadySaved;
          try {
            alreadySaved = await _repository.getEventById(resolvedId);
          } catch (_) {
            alreadySaved = null;
          }
          if (alreadySaved != null) {
            if (_matchesAttemptedCreatePayload(alreadySaved, event)) {
              _recentlyDeletedEventIds.remove(resolvedId);
              await _finalizeSavedEventState(
                saved: alreadySaved,
                cleanupOsOrphans: false,
              );
              return alreadySaved;
            }
            if (!_isDisposed) {
              _recentlyDeletedEventIds.remove(resolvedId);
              _lastCreateConflictEvent = alreadySaved;
              _state = _state.copyWith(
                events: _mergeSavedEventIntoState(alreadySaved),
              );
              _lastWriteErrorMessage =
                  'An earlier save already created this event with different details. Your latest draft is still open and was not overwritten.';
              notifyListeners();
            }
            return null;
          }
        }
        if (!_isDisposed) {
          _lastWriteErrorMessage =
              'Could not save this event. Your entered details are still here. Please try again.';
          notifyListeners();
        }
        return null;
      }

      _recentlyDeletedEventIds.remove(resolvedId);
      await _finalizeSavedEventState(
        saved: created,
        cleanupOsOrphans: false,
      );
      return created;
    } catch (_) {
      if (!_isDisposed) {
        _lastWriteErrorMessage =
            'Could not save this event. Your entered details are still here. Please try again.';
        notifyListeners();
      }
      return null;
    } finally {
      _inFlightEventWrites.remove(resolvedId);
    }
  }

  Future<bool> updateEvent(CalendarEventEntity event) async {
    final eventId = event.id.trim();
    if (eventId.isEmpty) {
      if (!_isDisposed) {
        _lastWriteErrorMessage =
            'Could not save changes. Your edits are still here. Please try again.';
        notifyListeners();
      }
      return false;
    }
    if (_inFlightEventWrites.contains(eventId)) {
      return false;
    }
    _inFlightEventWrites.add(eventId);
    _lastCreateConflictEvent = null;
    try {
      final CalendarEventEntity saved;
      try {
        saved = await _repository.updateEvent(event);
      } catch (_) {
        if (!_isDisposed) {
          _lastWriteErrorMessage =
              'Could not save changes. Your edits are still here. Please try again.';
          notifyListeners();
        }
        return false;
      }

      await _finalizeSavedEventState(
        saved: saved,
        cleanupOsOrphans: _notificationService is INotificationCoordinator,
      );
      return true;
    } catch (_) {
      if (!_isDisposed) {
        _lastWriteErrorMessage =
            'Could not save changes. Your edits are still here. Please try again.';
        notifyListeners();
      }
      return false;
    } finally {
      _inFlightEventWrites.remove(eventId);
    }
  }

  Future<bool> deleteEvent(String id) async {
    final eventId = id.trim();
    if (eventId.isEmpty || _inFlightEventWrites.contains(eventId)) {
      return false;
    }
    _inFlightEventWrites.add(eventId);
    _lastCreateConflictEvent = null;
    try {
      try {
        await _repository.deleteEvent(eventId);
      } catch (_) {
        if (!_isDisposed) {
          _lastWriteErrorMessage =
              'Could not delete this event. Please try again.';
          notifyListeners();
        }
        return false;
      }

      _recentlyDeletedEventIds.add(eventId);
      _lastWriteErrorMessage = null;
      final remaining = _state.events
          .where((e) =>
              e.id != eventId && !_recentlyDeletedEventIds.contains(e.id))
          .toList();
      if (!_isDisposed) {
        _state = _state.copyWith(
          events: List<CalendarEventEntity>.unmodifiable(remaining),
        );
      }

      try {
        if (_onEventDeleted != null) {
          await _onEventDeleted(eventId);
        }
        await _cancelNotificationKey(
          CalendarReminderEngine.notificationKey(eventId),
        );
        await _reconcileReminders(
          remaining,
          cleanupOsOrphans: _notificationService is INotificationCoordinator,
        );
      } catch (_) {
        // Post-delete cleanup must not make a confirmed DB delete appear failed.
      }
      notifyListeners();
      return true;
    } finally {
      _inFlightEventWrites.remove(eventId);
    }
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
