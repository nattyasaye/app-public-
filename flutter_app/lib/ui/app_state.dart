import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

import '../application/calendar/calendar_controller.dart';
import '../application/daily_rhythm/daily_rhythm_controller.dart';
import '../application/finance/finance_controller.dart';
import '../application/inbox/inbox_controller.dart';
import '../application/notes/notes_controller.dart';
import '../application/notifications/notifications_controller.dart';
import '../application/projects/projects_controller.dart';
import '../application/tasks/tasks_controller.dart';
import '../core/date/shared_date.dart';
import '../core/interfaces/platform_service_interfaces.dart';
import '../data/database/app_database.dart';
import '../data/database/database_persistence_coordinator.dart';
import '../data/database/raw_database_recovery_exporter.dart';
import '../data/repositories/calendar_repository.dart';
import '../data/repositories/daily_rhythm_repository.dart';
import '../data/repositories/finance_repository.dart';
import '../data/repositories/inbox_repository.dart';
import '../data/repositories/notes_repository.dart';
import '../data/repositories/projects_repository.dart';
import '../data/repositories/search_repository.dart';
import '../data/repositories/tasks_repository.dart';
import '../domain/daily_rhythm/daily_rhythm_notification_engine.dart';
import '../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../domain/finance/finance_notification_engine.dart';
import '../domain/notes/note_document_codec.dart';
import '../domain/notifications/notification_contracts.dart';
import '../domain/notifications/notification_models.dart';
import '../services/backup/daywell_backup_service.dart';
import '../services/notifications/local_notification_service.dart';
import '../services/sms/android_sms_inbox_service.dart';

export '../domain/finance/finance_models.dart';

/// Read-only compatibility adapter model for legacy Task consumers.
class TaskModel {
  final String id;
  final String title;
  final String? description;
  final String status;
  final String priority;
  final CalendarDate? dueDate;
  final CalendarDate? scheduledDate;
  final String? projectId;
  final DateTime createdAt;

  TaskModel({
    required this.id,
    required this.title,
    this.description,
    this.status = 'not_started',
    this.priority = 'medium',
    this.dueDate,
    this.scheduledDate,
    this.projectId,
    DateTime? createdAt,
  }) : createdAt = (createdAt ?? EthiopiaClock.nowUtc()).toUtc();

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'status': status,
        'completed': status == 'completed',
        'priority': priority,
        'dueDate': dueDate?.toIsoString(),
        'scheduledDate': scheduledDate?.toIsoString(),
        'projectId': projectId,
        'createdAt': EthiopiaClock.toUtcIsoString(createdAt),
      };

  factory TaskModel.fromJson(Map<String, dynamic> json) => TaskModel(
        id: json['id'],
        title: json['title'],
        description: json['description'],
        status: json['status'] ??
            (json['completed'] == true ? 'completed' : 'not_started'),
        priority: json['priority'] ?? 'medium',
        dueDate: SharedDateFormatter.tryParseFlexibleToCalendarDate(
          json['dueDate']?.toString(),
        ),
        scheduledDate: SharedDateFormatter.tryParseFlexibleToCalendarDate(
          json['scheduledDate']?.toString(),
        ),
        projectId: json['projectId'],
        createdAt:
            EthiopiaClock.tryParseInstantUtc(json['createdAt']?.toString()),
      );
}

/// Read-only compatibility adapter model for legacy Project consumers.
class ProjectModel {
  final String id;
  final String title;
  final String? description;
  final String status;
  final CalendarDate? targetDate;
  final DateTime createdAt;

  ProjectModel({
    required this.id,
    required this.title,
    this.description,
    this.status = 'active',
    this.targetDate,
    DateTime? createdAt,
  }) : createdAt = (createdAt ?? EthiopiaClock.nowUtc()).toUtc();

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'status': status,
        'targetDate': targetDate?.toIsoString(),
        'createdAt': EthiopiaClock.toUtcIsoString(createdAt),
      };

  factory ProjectModel.fromJson(Map<String, dynamic> json) => ProjectModel(
        id: json['id'],
        title: json['title'],
        description: json['description'],
        status: json['status'] ?? 'active',
        targetDate: SharedDateFormatter.tryParseFlexibleToCalendarDate(
          json['targetDate']?.toString(),
        ),
        createdAt:
            EthiopiaClock.tryParseInstantUtc(json['createdAt']?.toString()),
      );
}

/// Read-only compatibility adapter model for legacy Note consumers.
class NoteModel {
  final String id;
  final String title;
  final String content;
  final String category;
  final String? projectId;
  final String? linkedModule;
  final String? linkedId;
  final List<String> tags;
  final bool isPinned;
  final bool isArchived;
  final DateTime createdAt;
  final DateTime updatedAt;

  NoteModel({
    required this.id,
    required this.title,
    required this.content,
    this.category = 'general',
    this.projectId,
    this.linkedModule,
    this.linkedId,
    this.tags = const [],
    this.isPinned = false,
    this.isArchived = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : createdAt = (createdAt ?? EthiopiaClock.nowUtc()).toUtc(),
        updatedAt = (updatedAt ?? EthiopiaClock.nowUtc()).toUtc();

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'content': content,
        'body': content,
        'category': category,
        'folder': category,
        'projectId': projectId,
        'linkedModule': linkedModule,
        'linkedId': linkedId,
        'tags': tags,
        'isPinned': isPinned,
        'isArchived': isArchived,
        'createdAt': EthiopiaClock.toUtcIsoString(createdAt),
        'updatedAt': EthiopiaClock.toUtcIsoString(updatedAt),
      };

  factory NoteModel.fromJson(Map<String, dynamic> json) => NoteModel(
        id: json['id'],
        title: json['title'],
        content: json['content'] ?? json['body'] ?? '',
        category: json['category'] ?? json['folder'] ?? 'general',
        projectId: json['projectId'],
        linkedModule: json['linkedModule']?.toString(),
        linkedId: json['linkedId']?.toString(),
        tags: json['tags'] is List
            ? (json['tags'] as List).map((e) => e.toString()).toList()
            : const [],
        isPinned: json['isPinned'] ?? false,
        isArchived: json['isArchived'] ?? false,
        createdAt:
            EthiopiaClock.tryParseInstantUtc(json['createdAt']?.toString()),
        updatedAt:
            EthiopiaClock.tryParseInstantUtc(json['updatedAt']?.toString()),
      );
}

/// Read-only compatibility adapter model for legacy Inbox consumers.
class InboxItemModel {
  final String id;
  final String rawText;
  final String category;
  final bool isProcessed;
  final DateTime createdAt;

  InboxItemModel({
    required this.id,
    required this.rawText,
    this.category = 'general',
    this.isProcessed = false,
    DateTime? createdAt,
  }) : createdAt = (createdAt ?? EthiopiaClock.nowUtc()).toUtc();

  Map<String, dynamic> toJson() => {
        'id': id,
        'rawText': rawText,
        'category': category,
        'isProcessed': isProcessed,
        'createdAt': EthiopiaClock.toUtcIsoString(createdAt),
      };

  factory InboxItemModel.fromJson(Map<String, dynamic> json) => InboxItemModel(
        id: json['id'],
        rawText: json['rawText'],
        category: json['category'] ?? 'general',
        isProcessed: json['isProcessed'] ?? false,
        createdAt:
            EthiopiaClock.tryParseInstantUtc(json['createdAt']?.toString()),
      );
}

/// Thin composition root orchestrating Daywell's module controllers and
/// authoritative Drift SQLite persistence lifecycle.
///
/// Zero duplicated mutable domain collections live here; every module's state
/// is owned exclusively by its controller and backed by SQLite.
class AppStateManager extends ChangeNotifier {
  static const int localDatabaseSchemaVersion =
      AppDatabase.currentSchemaVersion;

  late AppDatabase _db;
  final AppDatabase Function()? _databaseBuilder;
  final RawDatabaseRecoveryExporter _recoveryExporter;
  final INotificationService _notificationService;
  final ISmsInboxService? _smsInboxService;
  final bool _ownsSmsInboxService;
  final DateTime Function() _nowUtcProvider;
  late DatabasePersistenceCoordinator _persistenceCoordinator;
  final DaywellBackupService _backupService = DaywellBackupService();

  late FinanceController financeController;
  late DailyRhythmController dailyRhythmController;
  late TasksController tasksController;
  late ProjectsController projectsController;
  late NotesController notesController;
  late InboxController inboxController;
  late CalendarController calendarController;
  late NotificationsController notificationsController;
  late DriftSearchRepository searchRepository;

  bool _hasFinanceLedgerBaseline = false;
  bool _lastObservedFinanceSetupCompleted = false;
  List<JournalEntryModel> _lastObservedFinanceEntries = const [];
  List<PostingModel> _lastObservedFinancePostings = const [];
  Map<String, EntryCurrencyClassification> _lastObservedFinanceClassifications =
      const {};

  bool _isInitializing = false;
  bool _isInitialized = false;
  bool _isDisposed = false;
  bool _controllersDisposed = false;
  bool _dbClosed = false;
  bool _notificationServiceReady = false;
  bool _isRestoreInProgress = false;
  String? _initializationError;
  DatabaseStartupFailure? _startupFailure;
  bool _diagnosticFilePersisted = true;
  RawRecoveryExportResult? _lastRecoveryExportResult;
  String? _lastRecoveryExportError;
  BackupRestoreResult? _lastBackupResult;
  Future<void>? _initFuture;
  Future<void>? _disposeFuture;
  int _databaseEpoch = 0;
  Future<bool> Function()? _pendingNotesFlushHandler;
  final Set<String> _scheduledCommitmentReminders = <String>{};
  bool _hasObservedNotificationPolicy = false;
  bool _lastObservedTasksNotifEnabled = true;
  bool _lastObservedCalendarNotifEnabled = true;
  bool _lastObservedFinanceNotifEnabled = true;
  String _lastObservedFinanceReminderTime =
      NotificationPreferences.defaultFinanceReminderTime;
  bool _lastObservedDailyRhythmNotifEnabled = true;
  String _lastObservedDailyRhythmReminderTime =
      NotificationPreferences.defaultDailyRhythmReminderTime;
  bool _lastObservedQuietHoursEnabled = false;
  String _lastObservedQuietHoursStart = '';
  String _lastObservedQuietHoursEnd = '';
  bool _lastObservedNotifPermissionEnabled = false;
  Set<String> _lastObservedBlockedChannelIds = const <String>{};
  bool _hasObservedDailyRhythmClose = false;
  String? _lastObservedTodayFinanceCloseDateIso;
  String? _lastObservedTodayFinanceCloseStatus;
  bool? _lastObservedTodayDailyRhythmQualifies;
  DailyFinanceReviewSnooze? _lastObservedFinanceReviewSnooze;
  bool _isDailyFinanceReviewPopoverVisible = false;
  String? _lastReconfirmNotifiedDateIso;
  bool _isReconfirmDispatchInFlight = false;

  static const String _restoreInProgressMessage =
      'A database restore or import operation is already in progress.';

  @visibleForTesting
  Future<void> Function()? preQuarantineDeleteHookForTesting;

  AppStateManager({
    AppDatabase? db,
    AppDatabase Function()? databaseBuilder,
    RawDatabaseRecoveryExporter? recoveryExporter,
    INotificationService? notificationService,
    ISmsInboxService? smsInboxService,
    DateTime Function()? nowUtcProvider,
  })  : _databaseBuilder =
            databaseBuilder ?? (db == null ? AppDatabase.new : null),
        _recoveryExporter = recoveryExporter ?? RawDatabaseRecoveryExporter(),
        _notificationService =
            notificationService ?? LocalNotificationService(),
        _smsInboxService =
            smsInboxService ?? (kIsWeb ? null : AndroidSmsInboxService()),
        _ownsSmsInboxService = smsInboxService == null,
        _nowUtcProvider = nowUtcProvider ?? EthiopiaClock.nowUtc {
    _db = db ?? _databaseBuilder!();
    _bindControllersForDb(_db);
  }

  bool get _canRebuildDatabase => _databaseBuilder != null;

  void _bindControllersForDb(AppDatabase db) {
    _persistenceCoordinator = DatabasePersistenceCoordinator(db);
    financeController = FinanceController(
      repository: DriftFinanceRepository(db),
      smsInboxService: _smsInboxService,
      nowUtcProvider: _nowUtcProvider,
      onSmsDraftsPersisted: notifyPersistedSmsDrafts,
      onSmsDraftsImported: _handleFinanceSmsDraftsImported,
      onSmsSyncHealthChanged: notifySmsSyncHealth,
    );
    final smsService = _smsInboxService;
    if (smsService is AndroidSmsInboxService) {
      smsService.registerBackgroundScanHandler(() async {
        if (_isDisposed) return false;
        if (!_isInitialized) {
          final activeInit = _initFuture;
          if (activeInit != null) {
            try {
              await activeInit.timeout(const Duration(seconds: 20));
            } catch (_) {
              return false;
            }
          }
        }
        if (_isDisposed || !_isInitialized) return false;
        return financeController.runBackgroundWorkerSmsScan();
      });
      smsService.registerIncomingSmsHandler((event) async {
        if (_isDisposed) return false;
        if (!_isInitialized) {
          final activeInit = _initFuture;
          if (activeInit != null) {
            try {
              await activeInit.timeout(const Duration(seconds: 20));
            } catch (_) {
              return false;
            }
          }
        }
        if (_isDisposed || !_isInitialized) return false;
        final result = await financeController.processIncomingSmsEvent(
          message: event.message,
          fallbackEventReceivedAtUtc: event.eventReceivedAtUtc,
          fallbackToInbox: event.fallbackToInbox,
          acquireNativeLock: false,
        );
        return result.errorMessage == null && !result.skippedBecauseLocked;
      });
    }
    dailyRhythmController = DailyRhythmController(
      repository: DriftDailyRhythmRepository(db),
      readAppSetting: db.readAppSetting,
      writeAppSetting: db.writeAppSetting,
    );
    tasksController = TasksController(
      repository: DriftTasksRepository(db),
      notificationService: _notificationService,
      nowUtcProvider: _nowUtcProvider,
      onTaskDeleted: _handleTaskDeleted,
    );
    projectsController = ProjectsController(
      repository: DriftProjectsRepository(db),
    );
    notesController = NotesController(
      repository: DriftNotesRepository(db),
      loadCustomFolders: () async {
        final raw = await db.readAppSetting(
          NotesController.customFoldersSettingKey,
        );
        if (raw == null || raw.trim().isEmpty) return const <String>[];
        try {
          final decoded = jsonDecode(raw);
          if (decoded is! List) return const <String>[];
          return decoded.map((e) => e.toString()).toList(growable: false);
        } catch (_) {
          return const <String>[];
        }
      },
      saveCustomFolders: (folders) async {
        await db.writeAppSetting(
          NotesController.customFoldersSettingKey,
          jsonEncode(folders),
        );
      },
      loadRecentOpenedIds: () async {
        final raw = await db.readAppSetting(
          NotesController.recentOpenedIdsCacheKey,
        );
        if (raw == null || raw.trim().isEmpty) return const <String>[];
        try {
          final decoded = jsonDecode(raw);
          if (decoded is! List) return const <String>[];
          return decoded
              .whereType<String>()
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList(growable: false);
        } catch (_) {
          return const <String>[];
        }
      },
      saveRecentOpenedIds: (noteIds) async {
        await db.writeAppSetting(
          NotesController.recentOpenedIdsCacheKey,
          jsonEncode(noteIds),
        );
      },
      loadPinnedFolderIds: () async {
        final raw = await db.readAppSetting(
          NotesController.pinnedFolderIdsCacheKey,
        );
        if (raw == null || raw.trim().isEmpty) return const <String>[];
        try {
          final decoded = jsonDecode(raw);
          if (decoded is! List) return const <String>[];
          return decoded
              .whereType<String>()
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList(growable: false);
        } catch (_) {
          return const <String>[];
        }
      },
      savePinnedFolderIds: (folderIds) async {
        await db.writeAppSetting(
          NotesController.pinnedFolderIdsCacheKey,
          jsonEncode(folderIds),
        );
      },
      loadZoomPercent: () async {
        final raw = await db.readAppSetting(
          NotesController.zoomPercentCacheKey,
        );
        return NotesController.tryParseStoredZoomPercent(raw);
      },
      saveZoomPercent: (zoomPercent) async {
        await db.writeAppSetting(
          NotesController.zoomPercentCacheKey,
          NotesController.clampZoomPercent(zoomPercent).toString(),
        );
      },
      nowUtcProvider: _nowUtcProvider,
    );
    inboxController = InboxController(
      repository: DriftInboxRepository(db),
      onTriageCapture: _handleInboxCaptureTriage,
    );
    calendarController = CalendarController(
      repository: DriftCalendarRepository(db),
      notificationService: _notificationService,
      readAppSetting: db.readAppSetting,
      writeAppSetting: db.writeAppSetting,
      nowUtcProvider: _nowUtcProvider,
      onEventDeleted: _handleCalendarEventDeleted,
    );
    notificationsController = NotificationsController(
      notificationService: _notificationService,
      readAppSetting: db.readAppSetting,
      writeAppSetting: db.writeAppSetting,
      nowUtcProvider: _nowUtcProvider,
    );
    searchRepository = DriftSearchRepository(db);

    _hasFinanceLedgerBaseline = false;
    _lastObservedFinanceEntries = const [];
    _lastObservedFinancePostings = const [];
    _lastObservedFinanceClassifications = const {};
    _hasObservedNotificationPolicy = false;
    _hasObservedDailyRhythmClose = false;
    _lastObservedTodayFinanceCloseDateIso = null;
    _lastObservedTodayFinanceCloseStatus = null;
    _lastObservedTodayDailyRhythmQualifies = null;
    _lastObservedFinanceReviewSnooze = null;
    _isDailyFinanceReviewPopoverVisible = false;
    _lastReconfirmNotifiedDateIso = null;
    _isReconfirmDispatchInFlight = false;

    financeController.addListener(_onFinanceStateChanged);
    dailyRhythmController.addListener(_onDailyRhythmStateChanged);
    tasksController.addListener(notifyListeners);
    projectsController.addListener(notifyListeners);
    notesController.addListener(notifyListeners);
    inboxController.addListener(notifyListeners);
    calendarController.addListener(notifyListeners);
    notificationsController.addListener(_onNotificationsStateChanged);
    _controllersDisposed = false;
  }

  void _syncObservedNotificationPolicyBaseline() {
    final prefs = notificationsController.preferences;
    _lastObservedTasksNotifEnabled = prefs.tasksEnabled;
    _lastObservedCalendarNotifEnabled = prefs.calendarEnabled;
    _lastObservedFinanceNotifEnabled = prefs.financeEnabled;
    _lastObservedFinanceReminderTime = prefs.financeReminderTime;
    _lastObservedDailyRhythmNotifEnabled = prefs.dailyRhythmEnabled;
    _lastObservedDailyRhythmReminderTime = prefs.dailyRhythmReminderTime;
    _lastObservedQuietHoursEnabled = prefs.quietHoursEnabled;
    _lastObservedQuietHoursStart = prefs.quietHoursStart;
    _lastObservedQuietHoursEnd = prefs.quietHoursEnd;
    _lastObservedNotifPermissionEnabled =
        notificationsController.permissionSnapshot.status.isEnabled;
    _lastObservedBlockedChannelIds = Set<String>.unmodifiable(
      notificationsController.permissionSnapshot.blockedChannelIds,
    );
    _hasObservedNotificationPolicy = true;
  }

  void _syncObservedDailyRhythmCloseBaseline() {
    final todayIso =
        CalendarDate.fromUtcInstantInEthiopia(_nowUtcProvider().toUtc())
            .toIsoString();
    final drState = dailyRhythmController.state;
    final todayDay = drState.dayFor(todayIso);
    _lastObservedTodayFinanceCloseDateIso = todayIso;
    _lastObservedTodayFinanceCloseStatus = todayDay.financeCloseStatus;
    _lastObservedTodayDailyRhythmQualifies = todayDay.qualifies;
    _lastObservedFinanceReviewSnooze = drState.financeReviewSnooze;
    _hasObservedDailyRhythmClose = true;
  }

  /// Tracks whether the in-app Daily Finance review popover is actively
  /// visible so redundant notifications are suppressed while displayed.
  bool get isDailyFinanceReviewPopoverVisible =>
      _isDailyFinanceReviewPopoverVisible;

  void setDailyFinanceReviewPopoverVisible(bool visible) {
    if (_isDisposed || _isDailyFinanceReviewPopoverVisible == visible) return;
    _isDailyFinanceReviewPopoverVisible = visible;
    if (_isInitialized && !_isRestoreInProgress) {
      unawaited(syncFinanceDailyReminder());
    }
  }

  void _onDailyRhythmStateChanged() {
    if (_isDisposed) return;
    final drState = dailyRhythmController.state;
    if (!drState.isLoading) {
      final todayIso =
          CalendarDate.fromUtcInstantInEthiopia(_nowUtcProvider().toUtc())
              .toIsoString();
      final todayDay = drState.dayFor(todayIso);
      final nextStatus = todayDay.financeCloseStatus;
      final nextQualifies = todayDay.qualifies;
      final nextSnooze = drState.financeReviewSnooze;
      final dateChanged = todayIso != _lastObservedTodayFinanceCloseDateIso;
      final financeCloseChanged = !_hasObservedDailyRhythmClose ||
          dateChanged ||
          nextStatus != _lastObservedTodayFinanceCloseStatus;
      final snoozeChanged = !_hasObservedDailyRhythmClose ||
          nextSnooze != _lastObservedFinanceReviewSnooze;
      final rhythmCompletionChanged = !_hasObservedDailyRhythmClose ||
          dateChanged ||
          nextQualifies != _lastObservedTodayDailyRhythmQualifies;
      _lastObservedTodayFinanceCloseDateIso = todayIso;
      _lastObservedTodayFinanceCloseStatus = nextStatus;
      _lastObservedTodayDailyRhythmQualifies = nextQualifies;
      _lastObservedFinanceReviewSnooze = nextSnooze;
      _hasObservedDailyRhythmClose = true;
      if (_isInitialized && !_isRestoreInProgress) {
        if (financeCloseChanged || snoozeChanged) {
          unawaited(syncFinanceDailyReminder());
        }
        if (rhythmCompletionChanged) {
          unawaited(syncDailyRhythmReminder());
        }
      }
    }
    notifyListeners();
  }

  void _onNotificationsStateChanged() {
    if (_isDisposed) return;
    final nState = notificationsController.state;
    if (!nState.isLoading && _hasObservedNotificationPolicy) {
      final prefs = nState.preferences;
      final permEnabled = nState.permissionSnapshot.status.isEnabled;
      final nextBlockedChannels =
          nState.permissionSnapshot.blockedChannelIds.toSet();
      bool channelBlockChanged(String channelId) =>
          nextBlockedChannels.contains(channelId) !=
          _lastObservedBlockedChannelIds.contains(channelId);
      final quietChanged =
          prefs.quietHoursEnabled != _lastObservedQuietHoursEnabled ||
              prefs.quietHoursStart != _lastObservedQuietHoursStart ||
              prefs.quietHoursEnd != _lastObservedQuietHoursEnd;
      final permBecameEnabled =
          permEnabled && !_lastObservedNotifPermissionEnabled;
      final permRevoked = !permEnabled && _lastObservedNotifPermissionEnabled;
      final tasksPrefChanged =
          prefs.tasksEnabled != _lastObservedTasksNotifEnabled;
      final calendarPrefChanged =
          prefs.calendarEnabled != _lastObservedCalendarNotifEnabled;
      final financePrefChanged =
          prefs.financeEnabled != _lastObservedFinanceNotifEnabled;
      final financeTimeChanged =
          prefs.financeReminderTime != _lastObservedFinanceReminderTime;
      final dailyRhythmPrefChanged =
          prefs.dailyRhythmEnabled != _lastObservedDailyRhythmNotifEnabled;
      final dailyRhythmTimeChanged =
          prefs.dailyRhythmReminderTime != _lastObservedDailyRhythmReminderTime;
      final tasksChannelChanged =
          channelBlockChanged(NotificationChannelCatalog.taskChannelId);
      final calendarChannelChanged =
          channelBlockChanged(NotificationChannelCatalog.calendarChannelId);
      final financeChannelChanged =
          channelBlockChanged(NotificationChannelCatalog.financeChannelId);
      final dailyRhythmChannelChanged =
          channelBlockChanged(NotificationChannelCatalog.dailyRhythmChannelId);

      _lastObservedTasksNotifEnabled = prefs.tasksEnabled;
      _lastObservedCalendarNotifEnabled = prefs.calendarEnabled;
      _lastObservedFinanceNotifEnabled = prefs.financeEnabled;
      _lastObservedFinanceReminderTime = prefs.financeReminderTime;
      _lastObservedDailyRhythmNotifEnabled = prefs.dailyRhythmEnabled;
      _lastObservedDailyRhythmReminderTime = prefs.dailyRhythmReminderTime;
      _lastObservedQuietHoursEnabled = prefs.quietHoursEnabled;
      _lastObservedQuietHoursStart = prefs.quietHoursStart;
      _lastObservedQuietHoursEnd = prefs.quietHoursEnd;
      _lastObservedNotifPermissionEnabled = permEnabled;
      _lastObservedBlockedChannelIds =
          Set<String>.unmodifiable(nextBlockedChannels);

      if (_isInitialized && !_isRestoreInProgress) {
        if (tasksPrefChanged ||
            tasksChannelChanged ||
            quietChanged ||
            permBecameEnabled ||
            permRevoked) {
          unawaited(tasksController.syncTaskReminders());
        }
        if (calendarPrefChanged ||
            calendarChannelChanged ||
            quietChanged ||
            permBecameEnabled ||
            permRevoked) {
          unawaited(calendarController.reconcileReminders());
        }
        if (financePrefChanged ||
            financeTimeChanged ||
            financeChannelChanged ||
            quietChanged ||
            permBecameEnabled ||
            permRevoked) {
          unawaited(syncFinanceDailyReminder());
        }
        if (dailyRhythmPrefChanged ||
            dailyRhythmTimeChanged ||
            dailyRhythmChannelChanged ||
            quietChanged ||
            permBecameEnabled ||
            permRevoked) {
          unawaited(syncDailyRhythmReminder());
        }
      }
    }
    notifyListeners();
  }

  void _syncObservedFinanceLedgerBaseline() {
    _lastObservedFinanceSetupCompleted =
        financeController.state.isSetupCompleted;
    _lastObservedFinanceEntries = List<JournalEntryModel>.unmodifiable(
      financeController.state.journalEntries,
    );
    _lastObservedFinancePostings = List<PostingModel>.unmodifiable(
      financeController.state.postings,
    );
    _lastObservedFinanceClassifications =
        Map<String, EntryCurrencyClassification>.unmodifiable(
      financeController.state.classificationsByEntryId,
    );
    _hasFinanceLedgerBaseline = true;
  }

  /// Re-evaluates Daily Rhythm against the authoritative Africa/Addis_Ababa
  /// clock if midnight has passed while the app remained open.
  bool refreshDailyRhythmForCurrentDate() {
    if (_isDisposed ||
        !_isInitialized ||
        dailyRhythmController.state.isLoading) {
      return false;
    }
    return dailyRhythmController.ensureTodayIsCurrent(
      todayInstant: _nowUtcProvider().toUtc(),
    );
  }

  void _onFinanceStateChanged() {
    if (_isDisposed) return;
    final financeState = financeController.state;
    if (!financeState.isLoading && _hasFinanceLedgerBaseline) {
      final setupChanged =
          financeState.isSetupCompleted != _lastObservedFinanceSetupCompleted;
      _lastObservedFinanceSetupCompleted = financeState.isSetupCompleted;
      final nextEntries = financeState.journalEntries;
      final nextPostings = financeState.postings;
      final nextClassifications = financeState.classificationsByEntryId;
      if (!_isRestoreInProgress && !dailyRhythmController.state.isLoading) {
        unawaited(
          dailyRhythmController.handleFinanceLedgerMutation(
            prevEntries: _lastObservedFinanceEntries,
            prevPostings: _lastObservedFinancePostings,
            nextEntries: nextEntries,
            nextPostings: nextPostings,
            prevClassificationsByEntryId: _lastObservedFinanceClassifications,
            nextClassificationsByEntryId: nextClassifications,
            todayInstant: _nowUtcProvider().toUtc(),
          ),
        );
      }
      if (setupChanged && _isInitialized && !_isRestoreInProgress) {
        unawaited(syncFinanceDailyReminder());
      }
      _lastObservedFinanceEntries =
          List<JournalEntryModel>.unmodifiable(nextEntries);
      _lastObservedFinancePostings =
          List<PostingModel>.unmodifiable(nextPostings);
      _lastObservedFinanceClassifications =
          Map<String, EntryCurrencyClassification>.unmodifiable(
        nextClassifications,
      );
    }
    if (_isInitialized) {
      unawaited(syncFinanceDueReminders());
    }
    notifyListeners();
  }

  Future<void> _handleTaskDeleted(String taskId) async {
    await notesController.clearLinksForTarget(
      module: NoteEntity.taskLinkModule,
      targetId: taskId,
    );
  }

  Future<void> _handleCalendarEventDeleted(String eventId) async {
    await notesController.clearLinksForTarget(
      module: NoteEntity.calendarLinkModule,
      targetId: eventId,
    );
  }

  Future<void> _rebindDatabase(AppDatabase newDb) async {
    try {
      await inboxController.disposeAsync().timeout(const Duration(seconds: 3));
    } catch (_) {}
    _disposeControllersOnly();
    _db = newDb;
    _dbClosed = false;
    _databaseEpoch++;
    _bindControllersForDb(newDb);
  }

  int get databaseEpoch => _databaseEpoch;

  void registerPendingNotesFlushHandler(
    Future<bool> Function()? handler, {
    Future<bool> Function()? expectedCurrentHandler,
  }) {
    if (handler == null &&
        expectedCurrentHandler != null &&
        !identical(_pendingNotesFlushHandler, expectedCurrentHandler)) {
      return;
    }
    _pendingNotesFlushHandler = handler;
  }

  Future<bool> flushPendingNotesEdits() async {
    final handler = _pendingNotesFlushHandler;
    if (handler == null) return true;
    try {
      return await handler();
    } catch (_) {
      return false;
    }
  }

  bool get isInitializing => _isInitializing;
  bool get isInitialized => _isInitialized;
  bool get isDisposed => _isDisposed;
  bool get isRestoreInProgress => _isRestoreInProgress;
  String? get initializationError => _initializationError;
  DatabaseStartupFailure? get startupFailure => _startupFailure;
  bool get diagnosticFilePersisted => _diagnosticFilePersisted;
  RawRecoveryExportResult? get lastRecoveryExportResult =>
      _lastRecoveryExportResult;
  String? get lastRecoveryExportError => _lastRecoveryExportError;
  BackupRestoreResult? get lastBackupResult => _lastBackupResult;
  BackupValidationException? get lastBackupError {
    final res = _lastBackupResult;
    if (res == null || res.success || res.failureKind == null) return null;
    return BackupValidationException(
      res.failureKind!,
      res.message ?? 'Backup or import failed.',
    );
  }

  @override
  void notifyListeners() {
    if (_isDisposed) return;
    super.notifyListeners();
  }

  /// Deterministic, idempotent async startup and module hydration pipeline.
  Future<void> initialize() {
    if (_isDisposed || _isInitialized) return Future.value();
    if (_initFuture != null) return _initFuture!;

    final future = _runInitialize();
    _initFuture = future;
    return future;
  }

  /// Re-attempts startup cleanly using a fresh database connection if the
  /// previous handle was closed during failure inspection.
  Future<void> retryInitialize() async {
    if (_isDisposed || _isInitialized) return;
    if (_startupFailure != null && !_startupFailure!.canRetryUpgrade) {
      return;
    }
    return initialize();
  }

  Future<void> _closeDbSafely([AppDatabase? target]) async {
    final dbToClose = target ?? _db;
    if (identical(dbToClose, _db) && _dbClosed) return;
    try {
      await dbToClose.close().timeout(const Duration(seconds: 3));
    } catch (_) {}
    if (identical(dbToClose, _db)) {
      _dbClosed = true;
    }
  }

  Future<void> _runInitialize() async {
    if (_dbClosed && _canRebuildDatabase) {
      await _rebindDatabase(_databaseBuilder!());
    }
    _isInitializing = true;
    _initializationError = null;
    notifyListeners();

    try {
      if (_canRebuildDatabase) {
        await _verifySqliteHeaderColdIfPresent();
      }
      await _db.ensureInitialized();
      if (_isDisposed) {
        _isInitializing = false;
        _initFuture = null;
        return;
      }

      await _rehydrateAllControllers();
      if (_isDisposed) {
        _isInitializing = false;
        _initFuture = null;
        return;
      }

      await financeController.processDueRecurringRules();
      if (_isDisposed) {
        _isInitializing = false;
        _initFuture = null;
        return;
      }

      inboxController.startWatchingUnprocessed();
      _isInitialized = true;
      _isInitializing = false;
      _startupFailure = null;
      _diagnosticFilePersisted = true;
      await _recoveryExporter.clearFailureDiagnostic();
      _syncObservedDailyRhythmCloseBaseline();
      await syncFinanceDailyReminder();
      await syncDailyRhythmReminder();
      unawaited(syncFinanceDueReminders());
      await financeController.ensureSmsSyncBaseline();
      unawaited(
        financeController.runLifecycleAutoSmsSyncIfNeeded(
          trigger: SmsScanTrigger.appInit,
        ),
      );
      notifyListeners();
    } catch (e) {
      _isInitializing = false;
      _isInitialized = false;
      _initFuture = null;

      if (_canRebuildDatabase && !_dbClosed) {
        await _closeDbSafely();
      }

      final prevAttempts = _startupFailure?.attemptCount ?? 0;
      DatabaseSidecarInventory? inventory;
      try {
        inventory = await _recoveryExporter.inspectDatabaseFilesCold();
      } catch (_) {}

      final classified = RawDatabaseRecoveryExporter.classifyStartupError(
        e,
        previousAttemptCount: prevAttempts,
        fileInventory: inventory,
      );
      final persisted =
          await _recoveryExporter.persistFailureDiagnosticAtomic(classified);

      if (!_isDisposed) {
        _startupFailure = classified;
        _diagnosticFilePersisted = persisted;
        _initializationError = classified.message;
        notifyListeners();
      }
    }
  }

  Future<void> _verifySqliteHeaderColdIfPresent() async {
    File dbFile;
    try {
      dbFile = await _recoveryExporter.resolveDatabaseFile();
    } catch (_) {
      return;
    }
    if (!await dbFile.exists()) return;
    final length = await dbFile.length();
    if (length == 0) return;

    const sqliteMagic = <int>[
      0x53,
      0x51,
      0x4c,
      0x69,
      0x74,
      0x65,
      0x20,
      0x66,
      0x6f,
      0x72,
      0x6d,
      0x61,
      0x74,
      0x20,
      0x33,
      0x00,
    ];
    if (length < sqliteMagic.length) {
      throw const DatabaseCorruptionException(
        'SQLite database file is truncated and missing a valid SQLite header.',
      );
    }
    final raf = await dbFile.open(mode: FileMode.read);
    final header = await raf.read(sqliteMagic.length);
    await raf.close();
    if (header.length < sqliteMagic.length) {
      throw const DatabaseCorruptionException(
        'SQLite database file header could not be read.',
      );
    }
    for (var i = 0; i < sqliteMagic.length; i++) {
      if (header[i] != sqliteMagic[i]) {
        throw const DatabaseCorruptionException(
          'SQLite database header mismatch (file is not a valid SQLite 3 database).',
        );
      }
    }
  }

  Future<void> _rehydrateAllControllers({bool fromRestore = false}) async {
    _hasFinanceLedgerBaseline = false;
    _hasObservedNotificationPolicy = false;
    await notificationsController.loadAll();
    _syncObservedNotificationPolicyBaseline();
    await Future.wait([
      financeController.loadAll(),
      dailyRhythmController.loadAll(todayInstant: _nowUtcProvider().toUtc()),
      tasksController.loadAll(),
      projectsController.loadAll(),
      notesController.loadNotes(fromRestore: fromRestore),
      inboxController.loadItems(includeProcessed: true),
      calendarController.loadAll(fromRestore: fromRestore),
    ]);
    _syncObservedFinanceLedgerBaseline();
    final rawReconfirmDate = await _db.readAppSetting(
      FinanceNotificationEngine.reconfirmNotifiedDateSettingsKey,
    );
    final trimmedReconfirmDate = rawReconfirmDate?.trim() ?? '';
    _lastReconfirmNotifiedDateIso =
        trimmedReconfirmDate.isEmpty ? null : trimmedReconfirmDate;
  }

  Future<void> _rehydrateAllControllersStrict({
    bool fromRestore = false,
  }) async {
    await _rehydrateAllControllers(fromRestore: fromRestore);
    final controllerErrors = <String>[
      if (financeController.state.errorMessage != null &&
          financeController.state.errorMessage!.isNotEmpty)
        'finance: ${financeController.state.errorMessage}',
      if (dailyRhythmController.state.errorMessage != null &&
          dailyRhythmController.state.errorMessage!.isNotEmpty)
        'daily_rhythm: ${dailyRhythmController.state.errorMessage}',
      if (tasksController.state.errorMessage != null &&
          tasksController.state.errorMessage!.isNotEmpty)
        'tasks: ${tasksController.state.errorMessage}',
      if (projectsController.state.errorMessage != null &&
          projectsController.state.errorMessage!.isNotEmpty)
        'projects: ${projectsController.state.errorMessage}',
      if (notesController.state.errorMessage != null &&
          notesController.state.errorMessage!.isNotEmpty)
        'notes: ${notesController.state.errorMessage}',
      if (inboxController.errorMessage != null &&
          inboxController.errorMessage!.isNotEmpty)
        'inbox: ${inboxController.errorMessage}',
      if (calendarController.state.errorMessage != null &&
          calendarController.state.errorMessage!.isNotEmpty)
        'calendar: ${calendarController.state.errorMessage}',
    ];
    if (controllerErrors.isNotEmpty) {
      throw BackupValidationException(
        BackupFailureKind.databaseImportFailure,
        'Controller rehydration failed after restore (${controllerErrors.join('; ')}).',
      );
    }
  }

  Future<void> _processDueRecurringRulesStrict() async {
    await financeController.processDueRecurringRules();
    final err = financeController.state.errorMessage;
    if (err != null && err.isNotEmpty) {
      throw BackupValidationException(
        BackupFailureKind.databaseImportFailure,
        'Recurring rule processing failed after restore: $err',
      );
    }
  }

  /// Application composition triage bridge for Quick Capture items.
  /// Keeps InboxController decoupled from TasksController and NotesController.
  void _handleInboxCaptureTriage(InboxItemEntity captured) {
    if (_isDisposed) return;
    unawaited(_triageAsync(captured));
  }

  Future<void> _triageAsync(InboxItemEntity captured) async {
    if (_isDisposed) return;
    try {
      if (captured.category == 'note') {
        final firstLine = captured.rawText
            .split('\n')
            .map((line) => line.trim())
            .firstWhere((line) => line.isNotEmpty, orElse: () => '');
        final title =
            firstLine.length > 40 ? firstLine.substring(0, 40) : firstLine;
        final created = await notesController.createNote(
          title: title,
          content: captured.rawText,
          category: 'general',
        );
        if (notesController.state.errorMessage == null &&
            notesController.state.findById(created.id) != null) {
          await inboxController.markProcessed(captured.id);
        }
      } else if (captured.category == 'expense') {
        await _triageExpenseCapture(captured);
      }
      // 'task', 'idea', 'problem', 'decision', and 'general' captures remain in
      // InboxItems (isProcessed: false) until the user edits, dismisses, or
      // converts them into Task records.
    } catch (_) {
      // Safe no-op if database closes mid-triage during teardown.
    }
  }

  Future<void> _triageExpenseCapture(InboxItemEntity captured) async {
    final parsed = parseQuickCaptureExpense(captured.rawText);
    if (parsed == null || parsed.amountCents <= 0) return;

    final financeState = financeController.state;
    final candidates = financeState.liquidAssetAccounts.isNotEmpty
        ? financeState.liquidAssetAccounts
        : financeState.activeEtbSpendableAccounts;
    if (candidates.isEmpty) return;

    final expenseCats = financeState.activeCategories
        .where((c) => c.type == 'expense')
        .toList();
    if (expenseCats.isEmpty) return;

    final defaultCat = expenseCats.firstWhere(
      (c) => c.id == 'cat-other-exp',
      orElse: () => expenseCats.first,
    );

    final entry = await financeController.recordDirectExpense(
      accountId: candidates.first.id,
      categoryId: defaultCat.id,
      amountCents: parsed.amountCents,
      date: CalendarDate.fromUtcInstantInEthiopia(captured.createdAt),
      description: parsed.description,
    );
    if (entry != null) {
      await inboxController.markProcessed(captured.id);
    }
  }

  static final RegExp _unsafeForeignCurrencySymbolRegex =
      RegExp(r'(\$|€|£|¥|₹|₦|₩|₽|₺|₴|₫|₱|₪|฿|₵|₮)');
  static final RegExp _unambiguousForeignCurrencyCodeRegex = RegExp(
    r'\b(USD|EUR|GBP|KES|KSH|AED|SAR|JPY|CNY|RMB|CHF|CAD|AUD|ZAR|INR|UGX|TZS|RWF|ERN|DJF|SDG|SOS|EGP|NGN|GHS|USDT|USDC)\b',
    caseSensitive: false,
  );
  static final RegExp _adjacentUpperIsoRegex = RegExp(
    r'(?:(?:\d[\d,]*(?:\.\d{1,2})?\s*([A-Z]{3}))|(?:([A-Z]{3})\s*\d[\d,]*(?:\.\d{1,2})?))\b',
  );

  /// Detects explicit non-ETB currency tokens/symbols so quick-capture expense
  /// triage never silently reinterprets foreign amounts as ETB.
  static String? detectQuickCaptureUnsupportedCurrency(String rawText) {
    final text = rawText.trim();
    if (text.isEmpty) return null;

    final symbolMatch = _unsafeForeignCurrencySymbolRegex.firstMatch(text);
    if (symbolMatch != null) {
      final sym = symbolMatch.group(1)!;
      if (sym == r'$') return r'USD ($)';
      if (sym == '€') return 'EUR (€)';
      if (sym == '£') return 'GBP (£)';
      return sym;
    }

    final fxMatch = _unambiguousForeignCurrencyCodeRegex.firstMatch(text);
    if (fxMatch != null) {
      return fxMatch.group(1)!.toUpperCase();
    }

    for (final adjMatch in _adjacentUpperIsoRegex.allMatches(text)) {
      final code = (adjMatch.group(1) ?? adjMatch.group(2) ?? '').trim();
      if (code.isNotEmpty &&
          code != 'ETB' &&
          DoubleEntryEngine.classifyCurrencyCode(code) ==
              CurrencyValidationTier.verifiedNonEtb) {
        return code;
      }
    }

    return null;
  }

  /// Parses an optional decimal amount (ETB -> integer cents) and description
  /// from quick-capture expense text such as `"Coffee 120"` or `"450.50 Lunch"`.
  /// Returns `null` when foreign currency markers are detected.
  static ({int amountCents, String description})? parseQuickCaptureExpense(
    String rawText,
  ) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return null;
    if (detectQuickCaptureUnsupportedCurrency(trimmed) != null) return null;
    final match = RegExp(r'(?:^|\s)(\d+(?:\.\d{1,2})?)(?=\s|$|etb|ETB)')
        .firstMatch(trimmed);
    if (match == null) return null;
    final numStr = match.group(1)!;
    final parts = numStr.split('.');
    final whole = int.tryParse(parts[0]);
    if (whole == null) return null;
    final frac =
        parts.length > 1 ? int.tryParse(parts[1].padRight(2, '0')) ?? 0 : 0;
    final cents = (whole * 100) + frac;
    if (cents <= 0) return null;
    final cleanedDesc = trimmed
        .replaceFirst(match.group(0)!, ' ')
        .replaceAll(RegExp(r'\b(etb|ETB)\b'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return (
      amountCents: cents,
      description: cleanedDesc.isEmpty ? trimmed : cleanedDesc,
    );
  }

  void _disposeControllersOnly() {
    if (_controllersDisposed) return;
    _controllersDisposed = true;

    financeController.removeListener(_onFinanceStateChanged);
    dailyRhythmController.removeListener(_onDailyRhythmStateChanged);
    tasksController.removeListener(notifyListeners);
    projectsController.removeListener(notifyListeners);
    notesController.removeListener(notifyListeners);
    inboxController.removeListener(notifyListeners);
    calendarController.removeListener(notifyListeners);
    notificationsController.removeListener(_onNotificationsStateChanged);

    financeController.dispose();
    dailyRhythmController.dispose();
    tasksController.dispose();
    projectsController.dispose();
    notesController.dispose();
    inboxController.dispose();
    calendarController.dispose();
    notificationsController.dispose();
  }

  Future<void> _closeDatabaseAfterPendingInit() async {
    final activeInit = _initFuture;
    if (activeInit != null) {
      try {
        await activeInit;
      } catch (_) {}
    }
    try {
      await inboxController.disposeAsync().timeout(const Duration(seconds: 3));
    } catch (_) {}
    if (!_dbClosed) {
      await _closeDbSafely();
    }
  }

  /// Explicit async teardown that awaits any in-flight startup work and
  /// closes the underlying Drift database cleanly. Safe and idempotent.
  Future<void> disposeAsync() {
    if (_disposeFuture != null) return _disposeFuture!;
    final alreadySuperDisposed = _isDisposed;
    _isDisposed = true;
    _disposeControllersOnly();
    final service = _notificationService;
    if (service is LocalNotificationService) {
      service.dispose();
    }
    final smsService = _smsInboxService;
    if (_ownsSmsInboxService && smsService is AndroidSmsInboxService) {
      smsService.dispose();
    }
    if (!alreadySuperDisposed) {
      super.dispose();
    }
    _disposeFuture = _closeDatabaseAfterPendingInit();
    return _disposeFuture!;
  }

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _disposeControllersOnly();
    final service = _notificationService;
    if (service is LocalNotificationService) {
      service.dispose();
    }
    final smsService = _smsInboxService;
    if (_ownsSmsInboxService && smsService is AndroidSmsInboxService) {
      smsService.dispose();
    }
    super.dispose();
    _disposeFuture ??= _closeDatabaseAfterPendingInit();
    unawaited(_disposeFuture!);
  }

  /// Headless entrypoint handler invoked by Android WorkManager when Daywell's
  /// foreground UI engine is not attached.
  static Future<bool> runHeadlessBackgroundSmsScan({
    AppDatabase Function()? databaseBuilder,
    ISmsInboxService? smsInboxService,
    INotificationService? notificationService,
    DateTime Function()? nowUtcProvider,
  }) async {
    final ownsService = smsInboxService == null;
    final service = smsInboxService ?? AndroidSmsInboxService();
    final effectiveNowProvider = nowUtcProvider ?? EthiopiaClock.nowUtc;
    final nowUtc = effectiveNowProvider().toUtc();
    final db = (databaseBuilder ?? AppDatabase.new)();
    var success = false;
    try {
      final permission = await service.getPermissionStatus();
      if (permission != DeviceSmsPermissionStatus.granted) {
        if (permission != DeviceSmsPermissionStatus.unavailable) {
          try {
            await service.cancelDailyScan();
          } catch (_) {}
        }
        success = true;
        return true;
      }

      await db.ensureInitialized();
      final repo = DriftFinanceRepository(db);
      final checkpointBefore = await repo.getSmsScanCheckpointState();
      if (!checkpointBefore.dailyScanEnabled) {
        try {
          await service.cancelDailyScan();
        } catch (_) {}
        success = true;
        return true;
      }

      if (checkpointBefore.syncBaselineUtc == null) {
        await repo.ensureSmsSyncBaseline(nowUtc);
      }
      final checkpoint = checkpointBefore.syncBaselineUtc != null
          ? checkpointBefore
          : await repo.getSmsScanCheckpointState();

      await repo.recordSmsScanAttempt(nowUtc);
      await repo.updateSmsSyncMetadata(
        syncStatus: SmsSyncStatus.syncing,
        scanInProgress: true,
        permissionPreviouslyGranted: true,
      );
      // Match FinanceController: preserve legacy 7-day lookback when no
      // baseline was persisted prior to this scan.
      final windowStart = FinanceSmsInboxScanner.computeInboxReadWindowStartUtc(
        checkpointUtc: checkpointBefore.lastProcessedReceivedAtUtc,
        syncBaselineUtc: checkpointBefore.syncBaselineUtc,
        nowUtc: nowUtc,
      );
      var pageStart = windowStart;
      var hasMoreBacklog = false;
      DateTime? earliestSeenUtc;
      final allImportedDrafts = <FinanceSmsDraftModel>[];
      try {
        for (var batchIdx = 0;
            batchIdx < FinanceSmsInboxScanner.defaultMaxBatchesPerScan;
            batchIdx++) {
          final rawMessages = await service.readInboxMessages(
            sinceUtc: pageStart,
            limit: FinanceSmsInboxScanner.defaultInboxBatchSize,
          );
          final inboxMessages = rawMessages
              .map(
                (m) => SmsInboxMessage(
                  deviceMessageId: m.deviceMessageId,
                  senderAddress: m.senderAddress,
                  body: m.body,
                  receivedAtUtc: m.receivedAtUtc,
                ),
              )
              .toList(growable: false);
          if (inboxMessages.isNotEmpty) {
            final sorted = FinanceSmsInboxScanner.sortMessagesChronologically(
              inboxMessages,
            );
            final firstMsgTime = sorted.first.receivedAtUtc.toUtc();
            if (earliestSeenUtc == null ||
                firstMsgTime.isBefore(earliestSeenUtc)) {
              earliestSeenUtc = firstMsgTime;
            }
          }
          final committed = await repo.importInboxSmsBatchWithCheckpoint(
            messages: inboxMessages,
            completedAtUtc: nowUtc,
          );
          allImportedDrafts.addAll(committed.batch.importedDrafts);
          final hitCap = rawMessages.length >=
              FinanceSmsInboxScanner.defaultInboxBatchSize;
          if (!hitCap) {
            hasMoreBacklog = false;
            break;
          }
          if (batchIdx == FinanceSmsInboxScanner.defaultMaxBatchesPerScan - 1) {
            hasMoreBacklog = true;
            break;
          }
          final nextPageStart = committed.updatedCheckpointUtc;
          if (nextPageStart == null || !nextPageStart.isAfter(pageStart)) {
            hasMoreBacklog = true;
            break;
          }
          pageStart = nextPageStart;
        }
        final olderHistoryLimited = checkpoint.olderHistoryLimited ||
            FinanceSmsInboxScanner.detectOlderHistoryPossiblyMissing(
              syncBaselineUtc: checkpointBefore.syncBaselineUtc,
              priorCheckpointUtc: checkpointBefore.lastProcessedReceivedAtUtc,
              earliestReturnedMessageUtc: earliestSeenUtc,
              nowUtc: nowUtc,
            );
        await repo.updateSmsSyncMetadata(
          syncStatus: hasMoreBacklog ? SmsSyncStatus.behind : SmsSyncStatus.ok,
          scanInProgress: false,
          consecutiveFailureCount: 0,
          clearLastErrorSummary: true,
          olderHistoryLimited: olderHistoryLimited,
          earliestScannedMessageUtc: earliestSeenUtc,
          hasBacklogRemaining: hasMoreBacklog,
          permissionPreviouslyGranted: true,
        );
      } catch (_) {
        await repo.updateSmsSyncMetadata(
          syncStatus: SmsSyncStatus.failed,
          scanInProgress: false,
          consecutiveFailureCount: checkpoint.consecutiveFailureCount + 1,
          lastErrorSummary:
              'Background SMS sync could not complete. Your saved data and checkpoint were preserved.',
        );
        rethrow;
      }

      if (allImportedDrafts.isNotEmpty) {
        await _dispatchHeadlessSmsDraftNotifications(
          db: db,
          persistedDrafts: allImportedDrafts,
          notificationService: notificationService,
          nowUtcProvider: effectiveNowProvider,
        );
      }
      success = true;
      return true;
    } catch (_) {
      success = false;
      return false;
    } finally {
      try {
        await db.close();
      } catch (_) {}
      if (service is AndroidSmsInboxService) {
        await service.completeBackgroundScan(success);
        if (ownsService) {
          service.dispose();
        }
      }
    }
  }

  /// Headless entrypoint handler invoked by Android's `SmsImmediateScanWorker`
  /// when `SMS_RECEIVED` fires while Daywell's UI engine is not running.
  ///
  /// Preserves the full-scan inbox checkpoint (`advanceCheckpoint: false`,
  /// `recordCompletionSuccess: false`), never schedules periodic WorkManager
  /// tasks, and returns `false` when fallback inbox lookup does not yet see the
  /// incoming SMS or on storage errors so WorkManager retries safely.
  static Future<bool> runHeadlessIncomingSmsProcess({
    AppDatabase Function()? databaseBuilder,
    ISmsInboxService? smsInboxService,
    INotificationService? notificationService,
    DateTime Function()? nowUtcProvider,
    RawDeviceSmsMessage? incomingMessage,
    DateTime? fallbackEventReceivedAtUtc,
    bool fallbackToInbox = false,
  }) async {
    final ownsService = smsInboxService == null;
    final service = smsInboxService ?? AndroidSmsInboxService();
    final effectiveNowProvider = nowUtcProvider ?? EthiopiaClock.nowUtc;
    final nowUtc = effectiveNowProvider().toUtc();
    AppDatabase? db;
    var success = false;
    try {
      final receivePermission = await service.getReceivePermissionStatus();
      if (receivePermission != DeviceSmsPermissionStatus.granted) {
        success = true;
        return true;
      }

      RawDeviceSmsMessage? effectiveMessage = incomingMessage;
      var effectiveFallbackToInbox = fallbackToInbox;
      var effectiveEventUtc = fallbackEventReceivedAtUtc?.toUtc() ??
          incomingMessage?.receivedAtUtc.toUtc() ??
          nowUtc;

      if (effectiveMessage == null &&
          !effectiveFallbackToInbox &&
          service is AndroidSmsInboxService) {
        final pending = await service.consumePendingIncomingSms();
        if (pending != null) {
          effectiveMessage = pending.message;
          effectiveFallbackToInbox = pending.fallbackToInbox;
          if (pending.eventReceivedAtUtc != null) {
            effectiveEventUtc = pending.eventReceivedAtUtc!.toUtc();
          }
        } else {
          effectiveFallbackToInbox = true;
        }
      }

      if (!effectiveFallbackToInbox &&
          effectiveMessage != null &&
          effectiveMessage.body.trim().isNotEmpty) {
        db = (databaseBuilder ?? AppDatabase.new)();
        await db.ensureInitialized();
        final repo = DriftFinanceRepository(db);
        final committed = await repo.importInboxSmsBatchWithCheckpoint(
          messages: <SmsInboxMessage>[
            SmsInboxMessage(
              deviceMessageId: effectiveMessage.deviceMessageId,
              senderAddress: effectiveMessage.senderAddress,
              body: effectiveMessage.body,
              receivedAtUtc: effectiveMessage.receivedAtUtc,
            ),
          ],
          completedAtUtc: nowUtc,
          advanceCheckpoint: false,
          recordCompletionSuccess: false,
        );
        if (committed.batch.importedDrafts.isNotEmpty) {
          await _dispatchHeadlessSmsDraftNotifications(
            db: db,
            persistedDrafts: committed.batch.importedDrafts,
            notificationService: notificationService,
            nowUtcProvider: effectiveNowProvider,
          );
        }
        success = true;
        return true;
      }

      final readPermission = await service.getPermissionStatus();
      if (readPermission != DeviceSmsPermissionStatus.granted) {
        success = true;
        return true;
      }

      db = (databaseBuilder ?? AppDatabase.new)();
      await db.ensureInitialized();
      final repo = DriftFinanceRepository(db);
      final checkpoint = await repo.getSmsScanCheckpointState();
      final windowStart =
          FinanceSmsInboxScanner.computeIncomingEventFallbackWindowStartUtc(
        eventReceivedAtUtc: effectiveEventUtc,
        checkpointUtc: checkpoint.lastProcessedReceivedAtUtc,
      );
      final rawMessages = await service.readInboxMessages(
        sinceUtc: windowStart,
      );
      final hasCandidateNearEvent = rawMessages.any(
        (m) => !m.receivedAtUtc.isBefore(
          effectiveEventUtc.subtract(const Duration(minutes: 2)),
        ),
      );
      if (!hasCandidateNearEvent) {
        success = false;
        return false;
      }

      final inboxMessages = rawMessages
          .map(
            (m) => SmsInboxMessage(
              deviceMessageId: m.deviceMessageId,
              senderAddress: m.senderAddress,
              body: m.body,
              receivedAtUtc: m.receivedAtUtc,
            ),
          )
          .toList(growable: false);
      final committed = await repo.importInboxSmsBatchWithCheckpoint(
        messages: inboxMessages,
        completedAtUtc: nowUtc,
        advanceCheckpoint: false,
        recordCompletionSuccess: false,
      );
      if (committed.batch.importedDrafts.isNotEmpty) {
        await _dispatchHeadlessSmsDraftNotifications(
          db: db,
          persistedDrafts: committed.batch.importedDrafts,
          notificationService: notificationService,
          nowUtcProvider: effectiveNowProvider,
        );
      }
      success = true;
      return true;
    } catch (_) {
      success = false;
      return false;
    } finally {
      if (db != null) {
        try {
          await db.close();
        } catch (_) {}
      }
      if (service is AndroidSmsInboxService) {
        await service.completeBackgroundIncomingSms(success);
        if (ownsService) {
          service.dispose();
        }
      }
    }
  }

  /// Cold-copies `.sqlite`, `-wal`, `-shm`, diagnostics, and SHA-256
  /// `manifest.json` using pure `dart:io` without opening SQLite.
  Future<RawRecoveryExportResult> exportRawRecoveryBundle(
    Directory destinationParentDir,
  ) async {
    if (!_dbClosed) {
      await _closeDbSafely();
    }
    try {
      final result = await _recoveryExporter.exportColdBundle(
        destinationParentDir: destinationParentDir,
        failure: _startupFailure,
      );
      _lastRecoveryExportResult = result;
      _lastRecoveryExportError = null;
      notifyListeners();
      return result;
    } catch (e) {
      _lastRecoveryExportError = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  static BackupValidationException _classifyError(Object error) {
    if (error is BackupValidationException) return error;
    if (error is FormatException) {
      return BackupValidationException(
        BackupFailureKind.invalidPayload,
        'Invalid backup or snapshot format: ${error.message}',
      );
    }
    if (error is ArgumentError) {
      return BackupValidationException(
        BackupFailureKind.invalidPayload,
        'Invalid snapshot data: ${error.message ?? error.toString()}',
      );
    }
    return BackupValidationException(
      BackupFailureKind.databaseImportFailure,
      'Database import failed: $error',
    );
  }

  /// Quarantines live DB/WAL/SHM files, opens a fresh SQLite database, imports
  /// an unencrypted `.daywell` backup atomically, verifies reopened SQLite &
  /// ledger invariants + controller rehydration BEFORE removing quarantine,
  /// and executes the full 8-step rollback if any restore-critical step aborts.
  Future<bool> restoreBackupInRecovery({
    required String backupEnvelopeJson,
  }) async {
    if (_isRestoreInProgress) {
      throw const BackupValidationException(
        BackupFailureKind.databaseImportFailure,
        _restoreInProgressMessage,
      );
    }
    _isRestoreInProgress = true;
    try {
      return await _restoreBackupInRecoveryInternal(
        backupEnvelopeJson: backupEnvelopeJson,
      );
    } finally {
      _isRestoreInProgress = false;
    }
  }

  Future<bool> _restoreBackupInRecoveryInternal({
    required String backupEnvelopeJson,
  }) async {
    _lastBackupResult = null;
    final ValidatedBackupEnvelope validatedEnvelope;
    final Map<String, dynamic> decoded;
    final PreparedSnapshotImport prepared;
    try {
      validatedEnvelope = DaywellBackupService.validateAndParseEnvelope(
        backupEnvelopeJson,
      );
      prepared = DatabasePersistenceCoordinator.validateAndPrepareSnapshot(
        validatedEnvelope.snapshot,
        expectedHeaderVersion: validatedEnvelope.schemaVersion,
      );
      decoded = validatedEnvelope.snapshot;
    } catch (e) {
      final classified = _classifyError(e);
      _lastBackupResult = BackupRestoreResult.failure(
        classified.kind,
        classified.message,
      );
      notifyListeners();
      throw classified;
    }

    final wasInitializedBeforeRestore = _isInitialized && !_dbClosed;

    if (wasInitializedBeforeRestore) {
      await flushPendingNotesEdits();
    }

    try {
      await inboxController.disposeAsync().timeout(const Duration(seconds: 3));
    } catch (_) {}

    if (!_dbClosed) {
      await _closeDbSafely();
    }

    final quarantine = await _recoveryExporter.quarantineLiveDatabaseFiles();
    final builder = _databaseBuilder ?? AppDatabase.new;
    AppDatabase? freshDb;
    AppDatabase? verifiedDb;
    final SnapshotImportReport importReport;
    try {
      freshDb = builder();
      await freshDb.ensureInitialized();
      importReport =
          await DatabasePersistenceCoordinator(freshDb).importSnapshotDetailed(
        decoded,
        prepared: prepared,
      );

      if (_canRebuildDatabase) {
        await _closeDbSafely(freshDb);
        freshDb = null;
        verifiedDb = builder();
        await verifiedDb.ensureInitialized();
      } else {
        verifiedDb = freshDb;
        freshDb = null;
      }

      await DatabasePersistenceCoordinator.verifyRestoredDatabaseInvariants(
        verifiedDb,
      );

      try {
        await _notificationService.cancelAllReminders();
      } catch (_) {}

      await _rebindDatabase(verifiedDb);
      verifiedDb = null;
      await _rehydrateAllControllersStrict(fromRestore: true);
      await _processDueRecurringRulesStrict();

      if (preQuarantineDeleteHookForTesting != null) {
        await preQuarantineDeleteHookForTesting!();
      }
    } catch (e) {
      // 1. Cancel active stream watchers
      try {
        await inboxController.disposeAsync();
      } catch (_) {}
      // 2. Detach listeners & dispose controllers bound to failed DB
      _disposeControllersOnly();
      // 3. Close every candidate DB connection & await completion
      if (verifiedDb != null) {
        await _closeDbSafely(verifiedDb);
        verifiedDb = null;
      }
      if (freshDb != null) {
        await _closeDbSafely(freshDb);
        freshDb = null;
      }
      if (!_dbClosed) {
        await _closeDbSafely();
      }
      _dbClosed = true;

      // 4. Preserve quarantine artifacts & 5. Copy-back original DB + WAL/SHM
      await _recoveryExporter.restoreFromQuarantine(quarantine);

      // 6. Restore prior DB/AppState cleanly according to pre-restore health
      if (wasInitializedBeforeRestore) {
        try {
          final restoredOrigDb = builder();
          await restoredOrigDb.ensureInitialized();
          await _rebindDatabase(restoredOrigDb);
          await _rehydrateAllControllersStrict(fromRestore: true);
          inboxController.startWatchingUnprocessed();
        } catch (origErr) {
          DatabaseSidecarInventory? inventory;
          try {
            inventory = await _recoveryExporter.inspectDatabaseFilesCold();
          } catch (_) {}
          final origClassified =
              RawDatabaseRecoveryExporter.classifyStartupError(
            origErr,
            previousAttemptCount: (_startupFailure?.attemptCount ?? 0) + 1,
            fileInventory: inventory,
          );
          final persisted = await _recoveryExporter
              .persistFailureDiagnosticAtomic(origClassified);
          if (!_isDisposed) {
            _startupFailure = origClassified;
            _diagnosticFilePersisted = persisted;
            _initializationError = origClassified.message;
            _isInitialized = false;
            if (!_dbClosed) {
              await _closeDbSafely();
            }
            _dbClosed = true;
          }
        }
      } else {
        _isInitialized = false;
        _dbClosed = true;
      }

      // 7. Preserve recovery & backup diagnostics
      final classified = _classifyError(e);
      _lastBackupResult = BackupRestoreResult.failure(
        classified.kind,
        '${classified.message} Original database was restored from quarantine.',
      );
      // 8. Notify UI cleanly & rethrow classified
      notifyListeners();
      throw classified;
    }

    // State promotion happens strictly once restore-critical swap and
    // verification pass; non-critical cleanup never reverses a committed restore.
    _startupFailure = null;
    _initializationError = null;
    _diagnosticFilePersisted = true;
    _isInitialized = true;
    _isInitializing = false;

    final postCommitWarnings = List<String>.from(importReport.warnings);
    final postCommitDiagnostics = List<SnapshotImportDiagnostic>.from(
      importReport.diagnostics,
    );

    try {
      await _recoveryExporter.deleteQuarantine(quarantine);
    } catch (cleanupErr) {
      final diag = SnapshotImportDiagnostic(
        code: 'QUARANTINE_CLEANUP_WARNING',
        message:
            'Database restore succeeded, but quarantine cleanup failed: $cleanupErr',
        table: 'recovery_quarantine',
        severity: SnapshotDiagnosticSeverity.warning,
      );
      postCommitDiagnostics.add(diag);
      postCommitWarnings.add(diag.toWarningString());
    }

    try {
      await _recoveryExporter.clearFailureDiagnostic();
    } catch (diagErr) {
      final diag = SnapshotImportDiagnostic(
        code: 'FAILURE_DIAGNOSTIC_CLEANUP_WARNING',
        message:
            'Database restore succeeded, but startup diagnostic cleanup failed: $diagErr',
        table: 'startup_diagnostic',
        severity: SnapshotDiagnosticSeverity.warning,
      );
      postCommitDiagnostics.add(diag);
      postCommitWarnings.add(diag.toWarningString());
    }

    _lastBackupResult = BackupRestoreResult.success(
      'Database restored cleanly via quarantine swap and verified!',
      List<String>.unmodifiable(postCommitWarnings),
      List<SnapshotImportDiagnostic>.unmodifiable(postCommitDiagnostics),
    );

    // Best-effort post-commit wiring: never triggers rollback
    try {
      inboxController.startWatchingUnprocessed();
    } catch (_) {}
    try {
      _scheduledCommitmentReminders.clear();
      _syncObservedDailyRhythmCloseBaseline();
      await syncFinanceDailyReminder(clearTrackedFirst: true);
      await syncDailyRhythmReminder(clearTrackedFirst: true);
      await syncFinanceDueReminders();
      await tasksController.syncTaskReminders(clearTrackedFirst: true);
      await calendarController.reconcileReminders(clearTrackedFirst: true);
    } catch (_) {}
    notifyListeners();
    return true;
  }

  /// Non-throwing recovery restore variant returning structured failure details.
  Future<BackupRestoreResult> restoreBackupInRecoveryDetailed({
    required String backupEnvelopeJson,
  }) async {
    if (_isRestoreInProgress) {
      return const BackupRestoreResult.failure(
        BackupFailureKind.databaseImportFailure,
        _restoreInProgressMessage,
      );
    }
    try {
      await restoreBackupInRecovery(
        backupEnvelopeJson: backupEnvelopeJson,
      );
      return _lastBackupResult ??
          const BackupRestoreResult.success(
            'Database restored cleanly via quarantine swap and verified!',
          );
    } catch (e) {
      final classified = _classifyError(e);
      final failure = _lastBackupResult != null && !_lastBackupResult!.success
          ? _lastBackupResult!
          : BackupRestoreResult.failure(
              classified.kind,
              classified.message,
            );
      _lastBackupResult = failure;
      return failure;
    }
  }

  /// Reconciles the Stage N3 daily Finance close reminder rolling window
  /// (`20:00` `Africa/Addis_Ababa` default, user-configurable) via the central
  /// [INotificationCoordinator].
  ///
  /// - Suppresses & immediately cancels any day whose Daily Rhythm Finance
  ///   close status is already complete (`closed_with_transactions`,
  ///   `closed_no_transactions`, or `closed`) so stale reminders never fire.
  /// - Re-arms today if a ledger change moves it back to `needs_reconfirmation`
  ///   before the configured reminder time (no catch-up flood if past).
  /// - Respects category toggle, quiet hours, and explicit permission denial.
  Future<void> syncFinanceDailyReminder({
    bool clearTrackedFirst = false,
    DateTime? nowUtc,
  }) async {
    if (_isDisposed) return;
    final service = _notificationService;
    if (service is! INotificationCoordinator) return;

    try {
      if (!_notificationServiceReady) {
        await service.initialize();
        _notificationServiceReady = true;
      }

      final effectiveNow = (nowUtc ?? _nowUtcProvider()).toUtc();
      final effectiveLocal = LocalDateTime.fromUtcInstant(effectiveNow);
      final todayIso = effectiveLocal.date.toIsoString();
      final prefs = notificationsController.preferences;
      final closeByDate = <String, String>{
        for (final day in dailyRhythmController.state.days)
          day.dateIso: day.financeCloseStatus,
      };
      final todayEval = DailyRhythmWorkflows.evaluateFinanceReviewReminder(
        record: dailyRhythmController.state.dayFor(todayIso),
        todayIso: todayIso,
        snooze: dailyRhythmController.state.financeReviewSnooze,
        nowUtc: effectiveNow,
        nowLocal: effectiveLocal,
      );

      final snap = await service.getPermissionSnapshot();
      final explicitlyDenied =
          snap.status == NotificationPermissionStatus.denied ||
              snap.status == NotificationPermissionStatus.permanentlyDenied ||
              snap.status == NotificationPermissionStatus.disabledInSettings;

      final setupReady = financeController.state.isSetupCompleted;
      if (clearTrackedFirst ||
          !setupReady ||
          !prefs.financeEnabled ||
          explicitlyDenied) {
        await service.cancelStaleFinanceDailyReminders(const <String>{});
        if (!setupReady || !prefs.financeEnabled || explicitlyDenied) {
          return;
        }
      }

      if (_lastReconfirmNotifiedDateIso != null &&
          _lastReconfirmNotifiedDateIso != todayIso) {
        _lastReconfirmNotifiedDateIso = null;
        await _db.writeAppSetting(
          FinanceNotificationEngine.reconfirmNotifiedDateSettingsKey,
          '',
        );
      }

      final specs = FinanceNotificationEngine.buildDailyReminderSpecs(
        preferences: prefs,
        closeStatusByDateIso: closeByDate,
        nowUtc: effectiveNow,
        todaySnoozedUntilUtc:
            todayEval.isSnoozed ? todayEval.snoozedUntilUtc : null,
        suppressTodayWhenPopoverVisible: _isDailyFinanceReviewPopoverVisible,
        notifyTodayIfNeedsReconfirmation: todayEval.needsReconfirmation &&
            !todayEval.isSnoozed &&
            !_isDailyFinanceReviewPopoverVisible &&
            !_isReconfirmDispatchInFlight &&
            _lastReconfirmNotifiedDateIso != todayIso,
      );
      final desiredKeys = specs.map((s) => s.notificationKey).toSet();

      // Immediately cancel any stale, expired, or newly completed day's alarm.
      await service.cancelStaleFinanceDailyReminders(desiredKeys);

      for (final spec in specs) {
        if (spec.isImmediate) {
          if (_isReconfirmDispatchInFlight ||
              _lastReconfirmNotifiedDateIso == todayIso) {
            continue;
          }
          _isReconfirmDispatchInFlight = true;
          try {
            final decision = await service.scheduleCategorizedNotification(
              NotificationScheduleRequest(
                notificationKey: spec.notificationKey,
                category: NotificationCategory.finance,
                title: spec.title,
                body: spec.body,
                scheduledAtUtc: spec.effectiveScheduledAtUtc,
                payload: spec.payload,
                quietHoursHandling: QuietHoursHandling.suppressDuringQuietHours,
                requirePermissionGranted: explicitlyDenied,
              ),
            );
            if (decision.shouldSchedule) {
              _lastReconfirmNotifiedDateIso = todayIso;
              await _db.writeAppSetting(
                FinanceNotificationEngine.reconfirmNotifiedDateSettingsKey,
                todayIso,
              );
            }
          } finally {
            _isReconfirmDispatchInFlight = false;
          }
          continue;
        }
        await service.scheduleCategorizedNotification(
          NotificationScheduleRequest(
            notificationKey: spec.notificationKey,
            category: NotificationCategory.finance,
            title: spec.title,
            body: spec.body,
            scheduledAtUtc: spec.effectiveScheduledAtUtc,
            payload: spec.payload,
            quietHoursHandling: QuietHoursHandling.suppressDuringQuietHours,
            requirePermissionGranted: explicitlyDenied,
          ),
        );
      }
    } catch (_) {
      // Safe no-op in headless/test environments without plugin bindings.
    }
  }

  /// Reconciles the single consolidated Daily Rhythm reminder for the current
  /// eligible Ethiopia civil day (`08:00` `Africa/Addis_Ababa` default).
  ///
  /// - Uses existing [DailyRhythmEngine] completion & 15-qualifying-day freeze
  ///   rules as the single source of truth.
  /// - Suppresses & immediately cancels pending reminders when today is
  ///   complete (`qualifies == true`), frozen/ineligible, past reminder time,
  ///   category disabled, quiet-hours overlapping, or permission denied.
  /// - Cancels any previous-date reminder on civil date rollover.
  /// - Does not touch Tasks, Calendar, Finance, or SMS draft reminders.
  Future<void> syncDailyRhythmReminder({
    bool clearTrackedFirst = false,
    DateTime? nowUtc,
  }) async {
    if (_isDisposed) return;
    final service = _notificationService;
    if (service is! INotificationCoordinator) return;

    try {
      if (!_notificationServiceReady) {
        await service.initialize();
        _notificationServiceReady = true;
      }

      final effectiveNow = (nowUtc ?? _nowUtcProvider()).toUtc();
      final prefs = notificationsController.preferences;
      final snap = await service.getPermissionSnapshot();
      final explicitlyDenied =
          snap.status == NotificationPermissionStatus.denied ||
              snap.status == NotificationPermissionStatus.permanentlyDenied ||
              snap.status == NotificationPermissionStatus.disabledInSettings;

      if (clearTrackedFirst || !prefs.dailyRhythmEnabled || explicitlyDenied) {
        await service.cancelStaleDailyRhythmReminders(const <String>{});
        if (!prefs.dailyRhythmEnabled || explicitlyDenied) {
          return;
        }
      }

      final specs = DailyRhythmNotificationEngine.buildDailyReminderSpecs(
        preferences: prefs,
        records: dailyRhythmController.state.days,
        nowUtc: effectiveNow,
      );
      final desiredKeys = specs.map((s) => s.notificationKey).toSet();

      await service.cancelStaleDailyRhythmReminders(desiredKeys);

      for (final spec in specs) {
        await service.scheduleCategorizedNotification(
          NotificationScheduleRequest(
            notificationKey: spec.notificationKey,
            category: NotificationCategory.dailyRhythm,
            title: spec.title,
            body: spec.body,
            scheduledAtUtc: spec.triggerUtc,
            payload: spec.payload,
            quietHoursHandling: QuietHoursHandling.suppressDuringQuietHours,
            requirePermissionGranted: explicitlyDenied,
          ),
        );
      }
    } catch (_) {
      // Safe no-op in headless/test environments without plugin bindings.
    }
  }

  Future<void> _handleFinanceSmsDraftsImported(
    List<FinanceSmsDraftModel> importedDrafts,
  ) async {
    if (_isDisposed ||
        _isRestoreInProgress ||
        importedDrafts.isEmpty ||
        dailyRhythmController.state.isLoading) {
      return;
    }
    final nowUtc = _nowUtcProvider().toUtc();
    final todayIso =
        CalendarDate.fromUtcInstantInEthiopia(nowUtc).toIsoString();
    final todayRecord = dailyRhythmController.state.dayFor(todayIso);
    final reopensDay =
        DailyRhythmWorkflows.filterSmsDraftsReopeningFinanceReview(
      newlyImportedDrafts: importedDrafts,
      todayRecord: todayRecord,
      todayIso: todayIso,
    ).isNotEmpty;
    if (reopensDay &&
        todayRecord.isFinanceComplete &&
        _lastReconfirmNotifiedDateIso == todayIso) {
      _lastReconfirmNotifiedDateIso = null;
      await _db.writeAppSetting(
        FinanceNotificationEngine.reconfirmNotifiedDateSettingsKey,
        '',
      );
    }
    await dailyRhythmController.handleFinanceSmsDraftsImported(
      newlyImportedDrafts: importedDrafts,
      todayInstant: nowUtc,
    );
  }

  /// Dispatches a single privacy-safe grouped alert for genuinely new,
  /// already-persisted eligible Finance SMS drafts (CBE / Telebirr / BOA).
  Future<bool> notifyPersistedSmsDrafts(
    List<FinanceSmsDraftModel> persistedDrafts,
  ) async {
    if (_isDisposed || persistedDrafts.isEmpty) return false;
    final service = _notificationService;
    if (service is! INotificationCoordinator) return false;
    try {
      if (!_notificationServiceReady) {
        await service.initialize();
        _notificationServiceReady = true;
      }
      return await _dispatchSmsDraftNotificationsWithCoordinator(
        db: _db,
        coordinator: service,
        persistedDrafts: persistedDrafts,
        preferences: notificationsController.preferences,
      );
    } catch (_) {
      return false;
    }
  }

  /// Dispatches a single restrained, privacy-safe alert on the existing quiet
  /// SMS channel when automatic sync enters an unhealthy state (revoked
  /// permission, repeated failures, interruption, or falling behind), and
  /// clears the alert once sync recovers.
  Future<bool> notifySmsSyncHealth(SmsSyncHealthEvaluation health) async {
    if (_isDisposed) return false;
    final service = _notificationService;
    if (service is! INotificationCoordinator) return false;
    try {
      if (!_notificationServiceReady) {
        await service.initialize();
        _notificationServiceReady = true;
      }
      if (!health.shouldNotify) {
        if (health.status == SmsSyncStatus.ok) {
          await service.cancelNotificationByKey(
            FinanceNotificationEngine.smsSyncHealthAlertKey,
          );
          await _db.writeAppSetting(
            FinanceNotificationEngine.lastSyncHealthAlertSettingsKey,
            '',
          );
        }
        return false;
      }
      final nowUtc = _nowUtcProvider().toUtc();
      final lastRaw = await _db.readAppSetting(
        FinanceNotificationEngine.lastSyncHealthAlertSettingsKey,
      );
      final spec = FinanceNotificationEngine.buildSyncHealthAlertSpec(
        health: health,
        nowUtc: nowUtc,
        lastAlertJson: lastRaw,
      );
      if (spec == null) return false;

      final snap = await service.getPermissionSnapshot();
      final explicitlyDenied =
          snap.status == NotificationPermissionStatus.denied ||
              snap.status == NotificationPermissionStatus.permanentlyDenied ||
              snap.status == NotificationPermissionStatus.disabledInSettings;

      final request = NotificationScheduleRequest(
        notificationKey: spec.notificationKey,
        category: NotificationCategory.smsDrafts,
        title: spec.title,
        body: spec.body,
        scheduledAtUtc: null,
        payload: spec.payload,
        quietHoursHandling: QuietHoursHandling.suppressDuringQuietHours,
        requirePermissionGranted: explicitlyDenied,
      );
      var decision = await service.scheduleCategorizedNotification(request);
      if (decision.isDuplicate) {
        await service.cancelNotificationByKey(spec.notificationKey);
        decision = await service.scheduleCategorizedNotification(request);
      }
      if (decision.shouldSchedule) {
        await _db.writeAppSetting(
          FinanceNotificationEngine.lastSyncHealthAlertSettingsKey,
          FinanceNotificationEngine.encodeLastSyncHealthAlert(
            reason: spec.reasonKey,
            sentAtUtc: nowUtc,
          ),
        );
      }
      return decision.shouldSchedule;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _dispatchHeadlessSmsDraftNotifications({
    required AppDatabase db,
    required List<FinanceSmsDraftModel> persistedDrafts,
    INotificationService? notificationService,
    required DateTime Function() nowUtcProvider,
  }) async {
    if (persistedDrafts.isEmpty) return false;
    final ownsCoordinator = notificationService == null;
    final service = notificationService ??
        LocalNotificationService(nowUtcProvider: nowUtcProvider);
    if (service is! INotificationCoordinator) return false;

    try {
      await service.initialize();
      final rawPrefs =
          await db.readAppSetting(NotificationPreferences.settingsKey);
      final prefs = NotificationPreferences.fromJsonString(rawPrefs);
      final rawMeta = await db.readAppSetting(
        NotificationPreferences.scheduledMetadataSettingsKey,
      );
      final trackedMeta = ScheduledNotificationMetadata.decodeList(rawMeta);
      final permissionSnap = await service.getPermissionSnapshot();

      List<ScheduledNotificationMetadata>? updatedMeta;
      service.syncPolicyState(
        preferences: prefs,
        trackedMetadata: trackedMeta,
        permissionSnapshot: permissionSnap,
        onMetadataChanged: (next) {
          updatedMeta = next;
        },
      );

      final alerted = await _dispatchSmsDraftNotificationsWithCoordinator(
        db: db,
        coordinator: service,
        persistedDrafts: persistedDrafts,
        preferences: prefs,
      );

      if (updatedMeta != null) {
        await db.writeAppSetting(
          NotificationPreferences.scheduledMetadataSettingsKey,
          ScheduledNotificationMetadata.encodeList(updatedMeta!),
        );
      }
      return alerted;
    } catch (_) {
      return false;
    } finally {
      if (ownsCoordinator && service is LocalNotificationService) {
        service.dispose();
      }
    }
  }

  static Future<bool> _dispatchSmsDraftNotificationsWithCoordinator({
    required AppDatabase db,
    required INotificationCoordinator coordinator,
    required List<FinanceSmsDraftModel> persistedDrafts,
    required NotificationPreferences preferences,
  }) async {
    final rawMarkers = await db.readAppSetting(
      FinanceNotificationEngine.notifiedDraftMarkersSettingsKey,
    );
    final existingMarkers =
        FinanceNotificationEngine.decodeNotifiedMarkers(rawMarkers);
    final alertSpec = FinanceNotificationEngine.buildSmsDraftAlertSpec(
      persistedDrafts: persistedDrafts,
      alreadyNotifiedMarkers: existingMarkers,
    );
    if (alertSpec == null) return false;

    final snap = await coordinator.getPermissionSnapshot();
    final explicitlyDenied =
        snap.status == NotificationPermissionStatus.denied ||
            snap.status == NotificationPermissionStatus.permanentlyDenied ||
            snap.status == NotificationPermissionStatus.disabledInSettings;

    final request = NotificationScheduleRequest(
      notificationKey: alertSpec.notificationKey,
      category: NotificationCategory.smsDrafts,
      title: alertSpec.title,
      body: alertSpec.body,
      scheduledAtUtc: null,
      payload: alertSpec.payload,
      quietHoursHandling: QuietHoursHandling.suppressDuringQuietHours,
      requirePermissionGranted: explicitlyDenied,
    );

    var decision = await coordinator.scheduleCategorizedNotification(request);

    // A genuinely new draft batch (verified by persisted draft ID + fingerprint
    // markers) can share identical privacy-safe copy with an earlier alert
    // (e.g. two single-draft arrivals hours apart). Replace the single grouped
    // notification cleanly in place instead of falsely dropping the new alert.
    if (decision.isDuplicate) {
      await coordinator.cancelNotificationByKey(alertSpec.notificationKey);
      decision = await coordinator.scheduleCategorizedNotification(request);
    }

    // Record markers when delivered OR intentionally suppressed (category off,
    // quiet hours, permission denied, channel blocked) so suppressed drafts do
    // not accumulate into a backlog flood later.
    final shouldRecordMarkers = decision.shouldSchedule ||
        decision.skipReason ==
            NotificationScheduleSkipReason.categoryDisabled ||
        decision.skipReason ==
            NotificationScheduleSkipReason.quietHoursSuppressed ||
        decision.skipReason ==
            NotificationScheduleSkipReason.permissionDenied ||
        decision.skipReason == NotificationScheduleSkipReason.channelBlocked;

    if (shouldRecordMarkers) {
      final merged = FinanceNotificationEngine.mergeNotifiedMarkers(
        existingMarkers,
        alertSpec.dedupeMarkers,
      );
      await db.writeAppSetting(
        FinanceNotificationEngine.notifiedDraftMarkersSettingsKey,
        FinanceNotificationEngine.encodeNotifiedMarkers(merged),
      );
    }

    return decision.shouldSchedule;
  }

  /// Schedules local notifications for upcoming or due unpaid outflow bills
  /// and expected inflow income commitments (`dueDate <= today + 1 day`).
  Future<void> syncFinanceDueReminders({CalendarDate? asOfDate}) async {
    if (_isDisposed) return;
    final today = asOfDate ?? CalendarDate.today();
    final cutoffJdn = today.jdn + 1;

    final dueCommitments = financeController.state.pendingCommitments
        .where((c) =>
            !c.isPaid && !c.legacyPaidUnverified && c.dueDate.jdn <= cutoffJdn)
        .toList();
    if (dueCommitments.isEmpty) return;

    try {
      if (!_notificationServiceReady) {
        await _notificationService.initialize();
        _notificationServiceReady = true;
      }

      for (final c in dueCommitments) {
        final key =
            '${c.id}:${c.dueDate.toIsoString()}:${c.verifiedSettledCents}:${c.direction.name}';
        if (_scheduledCommitmentReminders.contains(key)) continue;
        _scheduledCommitmentReminders.add(key);

        final isInflow = c.direction == CommitmentDirection.inflow;
        final title = isInflow
            ? 'Expected Income Due: ${c.title}'
            : 'Bill Due: ${c.title}';
        final currencyRes = financeController.state.classifyCommitment(c);
        final displayCurrency = currencyRes.isEligibleEtb
            ? 'ETB'
            : (currencyRes.currencyCode ?? '');
        final formattedAmount = FinancialEngine.formatBirr(
          c.remainingCents,
          currencyCode: displayCurrency,
        );
        final formattedDate =
            SharedDateFormatter.formatDual(c.dueDate, useAmharic: false);
        final body = isInflow
            ? 'Expected $formattedAmount ($formattedDate)'
            : 'Remaining $formattedAmount ($formattedDate)';
        final notifId = 'fin_commitment_${c.id}';
        final payload = 'finance:${c.direction.name}:${c.id}';

        final service = _notificationService;
        if (service is LocalNotificationService) {
          await service.scheduleFinanceDueReminder(
            id: notifId,
            title: title,
            body: body,
            payload: payload,
          );
        } else {
          await service.scheduleReminder(
            id: notifId,
            title: title,
            body: body,
            scheduledDateUtc: EthiopiaClock.nowUtc(),
            payload: payload,
          );
        }
      }
    } catch (_) {
      // Safe no-op on environments without notification plugin bindings.
    }
  }

  Future<bool> requestNotificationPermission() async {
    try {
      if (!_notificationServiceReady) {
        await _notificationService.initialize();
        _notificationServiceReady = true;
      }
      final snapshot = await notificationsController.requestPermission();
      return snapshot.status.isEnabled;
    } catch (_) {
      return false;
    }
  }

  // --- Read-Only Views Backed Exclusively by Authoritative Controllers ---

  int get openingBalanceCents => financeController.state.openingBalanceCents;
  bool get isFinanceSetupCompleted => financeController.state.isSetupCompleted;

  List<AccountModel> get accounts => financeController.state.accounts;
  List<TransactionCategoryModel> get categories =>
      financeController.state.categories;
  List<PartyModel> get parties => financeController.state.parties;
  List<JournalEntryModel> get journalEntries =>
      financeController.state.journalEntries;
  List<PostingModel> get postings => financeController.state.postings;
  List<DebtModel> get debts => financeController.state.debts;
  List<SettlementAllocationModel> get settlementAllocations =>
      financeController.state.settlementAllocations;
  List<TransactionModel> get transactions =>
      financeController.state.transactions;
  List<CommitmentModel> get commitments => financeController.state.commitments;
  List<SavingsGoalModel> get savingsGoals =>
      financeController.state.savingsGoals;

  List<TaskModel> get tasks => tasksController.state.tasks
      .map(
        (t) => TaskModel(
          id: t.id,
          title: t.title,
          description: t.description,
          status: t.status,
          priority: t.priority,
          dueDate: t.dueDate,
          scheduledDate: t.scheduledDate,
          projectId: t.projectId,
          createdAt: t.createdAt,
        ),
      )
      .toList(growable: false);

  List<ProjectModel> get projects => tasksController.state.projects
      .map(
        (p) => ProjectModel(
          id: p.id,
          title: p.title,
          description: p.description,
          status: p.status,
          targetDate: p.targetDate,
          createdAt: p.createdAt,
        ),
      )
      .toList(growable: false);

  List<NoteModel> get notes => notesController.state.notes
      .map(
        (n) => NoteModel(
          id: n.id,
          title: n.title,
          content: n.content,
          category: n.category,
          projectId: n.projectId,
          linkedModule: n.linkedModule,
          linkedId: n.linkedId,
          tags: n.tags,
          isPinned: n.isPinned,
          isArchived: n.isArchived,
          createdAt: n.createdAt,
          updatedAt: n.updatedAt,
        ),
      )
      .toList(growable: false);

  List<InboxItemModel> get inboxItems => inboxController.state.items
      .map(
        (i) => InboxItemModel(
          id: i.id,
          rawText: i.rawText,
          category: i.category,
          isProcessed: i.isProcessed,
          createdAt: i.createdAt,
        ),
      )
      .toList(growable: false);

  List<CalendarEventEntity> get calendarEvents =>
      calendarController.state.events;

  // --- Computed Metrics Delegated to Controllers ---

  FinancialSnapshot get financialSnapshot =>
      financeController.state.financialSnapshot;
  AvailableToSpendBreakdown get availableToSpendBreakdown =>
      financeController.state.availableToSpendBreakdown;
  CalendarDate get planningPeriodEnd =>
      financeController.state.effectivePlanningPeriodEnd;
  int get liquidCashCents => financeController.state.liquidCashCents;
  int get prepaidCardCreditCents =>
      financeController.state.prepaidCardCreditCents;
  int get netFinancialPositionCents =>
      financeController.state.netFinancialPositionCents;
  int get totalReceivablesCents =>
      financeController.state.totalReceivablesCents;
  int get totalPayablesCents => financeController.state.totalPayablesCents;
  int get availableToSpendCents =>
      financeController.state.availableToSpendCents;
  bool get isFinanceShortfall => financeController.state.isShortfall;
  int get nonEtbAccountCount => financeController.state.nonEtbAccountCount;
  int get unverifiedLegacyPaidCount =>
      financeController.state.unverifiedLegacyPaidCount;
  int get combinedBalanceCents => financeController.state.combinedBalanceCents;
  int get totalIncomeCents => financeController.state.totalIncomeCents;
  int get totalExpenseCents => financeController.state.totalExpenseCents;

  int getAccountBalanceCents(AccountModel account) =>
      financeController.state.getAccountBalanceCents(account);

  int getProjectProgress(String projectId) =>
      tasksController.state.getProjectProgress(projectId);

  // --- Canonical Snapshot, Backup, Restore & Seed Purge ---

  Future<Map<String, dynamic>> exportSnapshot() async {
    final flushed = await flushPendingNotesEdits();
    if (!flushed) {
      throw const BackupValidationException(
        BackupFailureKind.databaseImportFailure,
        'Pending note edits could not be saved before snapshot export.',
      );
    }
    return _persistenceCoordinator.exportSnapshot();
  }

  Future<Map<String, dynamic>> exportWebExchangeSnapshot() async {
    final flushed = await flushPendingNotesEdits();
    if (!flushed) {
      throw const BackupValidationException(
        BackupFailureKind.databaseImportFailure,
        'Pending note edits could not be saved before snapshot export.',
      );
    }
    return _persistenceCoordinator.exportWebExchangeSnapshot();
  }

  List<Map<String, dynamic>> exportNotesForWebExchange() =>
      notesController.state.notes
          .map(
            (n) => n
                .copyWith(content: NoteDocumentCodec.toMarkdown(n.content))
                .toJson(),
          )
          .toList(growable: false);

  /// Imports a canonical snapshot and returns structured success/failure details.
  Future<BackupRestoreResult> importCanonicalSnapshotDetailed(
    Map<String, dynamic> snapshot,
  ) async {
    if (_isRestoreInProgress) {
      return const BackupRestoreResult.failure(
        BackupFailureKind.databaseImportFailure,
        _restoreInProgressMessage,
      );
    }
    _isRestoreInProgress = true;
    _lastBackupResult = null;
    try {
      final prepared =
          DatabasePersistenceCoordinator.validateAndPrepareSnapshot(snapshot);
      await flushPendingNotesEdits();
      final report = await _persistenceCoordinator.importSnapshotDetailed(
        snapshot,
        prepared: prepared,
      );
      await _rehydrateAllControllersStrict(fromRestore: true);
      await _processDueRecurringRulesStrict();
      _databaseEpoch++;
      try {
        _scheduledCommitmentReminders.clear();
        _syncObservedDailyRhythmCloseBaseline();
        await syncFinanceDailyReminder(clearTrackedFirst: true);
        await syncDailyRhythmReminder(clearTrackedFirst: true);
        await syncFinanceDueReminders();
        await tasksController.syncTaskReminders(clearTrackedFirst: true);
        await calendarController.reconcileReminders(clearTrackedFirst: true);
      } catch (_) {}
      final ok = BackupRestoreResult.success(
        'Successfully loaded canonical snapshot state!',
        report.warnings,
        report.diagnostics,
      );
      _lastBackupResult = ok;
      notifyListeners();
      return ok;
    } catch (e) {
      final classified = _classifyError(e);
      final failure = BackupRestoreResult.failure(
        classified.kind,
        classified.message,
      );
      _lastBackupResult = failure;
      notifyListeners();
      return failure;
    } finally {
      _isRestoreInProgress = false;
    }
  }

  Future<bool> importCanonicalSnapshot(Map<String, dynamic> snapshot) async {
    final result = await importCanonicalSnapshotDetailed(snapshot);
    return result.success;
  }

  Future<int> purgeKnownSeedData() async {
    await flushPendingNotesEdits();
    final purged = await _persistenceCoordinator.purgeKnownSeedData();
    await _rehydrateAllControllers(fromRestore: true);
    _databaseEpoch++;
    try {
      _syncObservedDailyRhythmCloseBaseline();
      await syncFinanceDailyReminder(clearTrackedFirst: true);
      await syncDailyRhythmReminder(clearTrackedFirst: true);
      await tasksController.syncTaskReminders(clearTrackedFirst: true);
      await calendarController.reconcileReminders(clearTrackedFirst: true);
    } catch (_) {}
    notifyListeners();
    return purged;
  }

  /// Serializes the full SQLite database snapshot directly into an unencrypted
  /// `.daywell` backup envelope with a verified SHA-256 checksum.
  Future<String> exportBackup() async {
    final flushed = await flushPendingNotesEdits();
    if (!flushed) {
      throw const BackupValidationException(
        BackupFailureKind.databaseImportFailure,
        'Pending note edits could not be saved before backup creation.',
      );
    }
    final stateMap = await _persistenceCoordinator.exportSnapshot();
    final rawJson = jsonEncode(stateMap);
    final exchangeSchemaVersion = (stateMap['schemaVersion'] as int?) ??
        DatabasePersistenceCoordinator.canonicalExchangeSchemaVersion;
    return _backupService.createBackupPayload(
      rawDatabaseJson: rawJson,
      schemaVersion: exchangeSchemaVersion,
    );
  }

  /// Validates and restores an unencrypted `.daywell` backup,
  /// returning structured failure diagnostics on rejection.
  Future<BackupRestoreResult> restoreFromBackupDetailed(
    String backupEnvelopeJson,
  ) async {
    if (_isRestoreInProgress) {
      return const BackupRestoreResult.failure(
        BackupFailureKind.databaseImportFailure,
        _restoreInProgressMessage,
      );
    }
    if (_canRebuildDatabase) {
      return await restoreBackupInRecoveryDetailed(
        backupEnvelopeJson: backupEnvelopeJson,
      );
    }
    _isRestoreInProgress = true;
    _lastBackupResult = null;
    try {
      final validatedEnvelope = DaywellBackupService.validateAndParseEnvelope(
        backupEnvelopeJson,
      );
      final decoded = validatedEnvelope.snapshot;
      final prepared =
          DatabasePersistenceCoordinator.validateAndPrepareSnapshot(
        decoded,
        expectedHeaderVersion: validatedEnvelope.schemaVersion,
      );
      await flushPendingNotesEdits();
      final report = await _persistenceCoordinator.importSnapshotDetailed(
        decoded,
        prepared: prepared,
      );
      await _rehydrateAllControllersStrict(fromRestore: true);
      await _processDueRecurringRulesStrict();
      _databaseEpoch++;
      final ok = BackupRestoreResult.success(
        'Database restored cleanly and verified!',
        report.warnings,
        report.diagnostics,
      );
      _lastBackupResult = ok;
      try {
        _scheduledCommitmentReminders.clear();
        _syncObservedDailyRhythmCloseBaseline();
        await syncFinanceDailyReminder(clearTrackedFirst: true);
        await syncDailyRhythmReminder(clearTrackedFirst: true);
        await syncFinanceDueReminders();
        await tasksController.syncTaskReminders(clearTrackedFirst: true);
        await calendarController.reconcileReminders(clearTrackedFirst: true);
      } catch (_) {}
      notifyListeners();
      return ok;
    } catch (e) {
      final classified = _classifyError(e);
      final failure = BackupRestoreResult.failure(
        classified.kind,
        classified.message,
      );
      _lastBackupResult = failure;
      notifyListeners();
      return failure;
    } finally {
      _isRestoreInProgress = false;
    }
  }

  Future<bool> restoreFromBackup(
    String backupEnvelopeJson,
  ) async {
    final result = await restoreFromBackupDetailed(backupEnvelopeJson);
    return result.success;
  }
}
