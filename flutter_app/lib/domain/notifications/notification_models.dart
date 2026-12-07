import 'dart:convert';
import '../../core/date/shared_date.dart';

/// Top-level notification preference categories exposed to the user.
enum NotificationCategory {
  tasks,
  calendar,
  finance,
  smsDrafts,
  dailyRhythm,
}

extension NotificationCategoryMetadata on NotificationCategory {
  String get id {
    switch (this) {
      case NotificationCategory.tasks:
        return 'tasks';
      case NotificationCategory.calendar:
        return 'calendar';
      case NotificationCategory.finance:
        return 'finance';
      case NotificationCategory.smsDrafts:
        return 'sms_drafts';
      case NotificationCategory.dailyRhythm:
        return 'daily_rhythm';
    }
  }

  String get label {
    switch (this) {
      case NotificationCategory.tasks:
        return 'Tasks';
      case NotificationCategory.calendar:
        return 'Calendar';
      case NotificationCategory.finance:
        return 'Finance';
      case NotificationCategory.smsDrafts:
        return 'SMS drafts';
      case NotificationCategory.dailyRhythm:
        return 'Daily Rhythm';
    }
  }

  String get description {
    switch (this) {
      case NotificationCategory.tasks:
        return 'Task reminders and due check-ins.';
      case NotificationCategory.calendar:
        return 'Upcoming Calendar event alerts.';
      case NotificationCategory.finance:
        return 'Daily Finance review and due commitment reminders.';
      case NotificationCategory.smsDrafts:
        return 'Alerts when new bank SMS drafts need review.';
      case NotificationCategory.dailyRhythm:
        return 'Gentle check-ins for your daily focus rhythm.';
    }
  }

  String get channelId {
    switch (this) {
      case NotificationCategory.tasks:
        return NotificationChannelCatalog.taskChannelId;
      case NotificationCategory.calendar:
        return NotificationChannelCatalog.calendarChannelId;
      case NotificationCategory.finance:
        return NotificationChannelCatalog.financeChannelId;
      case NotificationCategory.smsDrafts:
        return NotificationChannelCatalog.smsDraftsChannelId;
      case NotificationCategory.dailyRhythm:
        return NotificationChannelCatalog.dailyRhythmChannelId;
    }
  }

  NotificationChannelSpec get channelSpec =>
      NotificationChannelCatalog.specForCategory(this);

  static NotificationCategory? tryParse(String? raw) {
    if (raw == null) return null;
    switch (raw.trim().toLowerCase()) {
      case 'tasks':
      case 'task':
        return NotificationCategory.tasks;
      case 'calendar':
        return NotificationCategory.calendar;
      case 'finance':
      case 'commitment':
        return NotificationCategory.finance;
      case 'sms_drafts':
      case 'smsdrafts':
      case 'sms':
        return NotificationCategory.smsDrafts;
      case 'daily_rhythm':
      case 'dailyrhythm':
        return NotificationCategory.dailyRhythm;
      default:
        return null;
    }
  }
}

/// Restrained importance level for Android notification channels.
enum NotificationChannelImportanceLevel {
  low,
  defaultLevel,
}

/// Declarative specification for an Android notification channel.
class NotificationChannelSpec {
  final String id;
  final String name;
  final String description;
  final NotificationChannelImportanceLevel importance;
  final bool playSound;
  final bool enableVibration;
  final NotificationCategory? category;

  const NotificationChannelSpec({
    required this.id,
    required this.name,
    required this.description,
    required this.importance,
    this.playSound = true,
    this.enableVibration = false,
    this.category,
  });
}

/// Canonical Android notification channel catalog preserving existing IDs.
class NotificationChannelCatalog {
  static const String taskChannelId = 'task_reminders_channel';
  static const String calendarChannelId = 'calendar_reminders_channel';
  static const String financeChannelId = 'commitment_reminders_channel';
  static const String smsDraftsChannelId = 'finance_sms_drafts_channel';
  static const String dailyRhythmChannelId = 'daily_rhythm_reminders_channel';
  static const String customChannelId = 'custom_reminders_channel';

  static const NotificationChannelSpec tasksChannel = NotificationChannelSpec(
    id: taskChannelId,
    name: 'Task Reminders',
    description:
        'Local offline alerts for scheduled tasks and upcoming deadlines',
    importance: NotificationChannelImportanceLevel.defaultLevel,
    playSound: true,
    enableVibration: false,
    category: NotificationCategory.tasks,
  );

  static const NotificationChannelSpec calendarChannel =
      NotificationChannelSpec(
    id: calendarChannelId,
    name: 'Calendar Event Reminders',
    description:
        'Local offline alerts for scheduled calendar events and appointments',
    importance: NotificationChannelImportanceLevel.defaultLevel,
    playSound: true,
    enableVibration: false,
    category: NotificationCategory.calendar,
  );

  static const NotificationChannelSpec financeChannel = NotificationChannelSpec(
    id: financeChannelId,
    name: 'Financial Reminders',
    description:
        'Offline reminders for daily Finance check-ins and payment commitments',
    importance: NotificationChannelImportanceLevel.defaultLevel,
    playSound: true,
    enableVibration: false,
    category: NotificationCategory.finance,
  );

  static const NotificationChannelSpec smsDraftsChannel =
      NotificationChannelSpec(
    id: smsDraftsChannelId,
    name: 'Finance SMS Draft Alerts',
    description: 'Restrained alerts when new bank SMS drafts await review',
    importance: NotificationChannelImportanceLevel.low,
    playSound: false,
    enableVibration: false,
    category: NotificationCategory.smsDrafts,
  );

  static const NotificationChannelSpec dailyRhythmChannel =
      NotificationChannelSpec(
    id: dailyRhythmChannelId,
    name: 'Daily Rhythm Reminders',
    description: 'Gentle offline reminders for morning and evening check-ins',
    importance: NotificationChannelImportanceLevel.defaultLevel,
    playSound: true,
    enableVibration: false,
    category: NotificationCategory.dailyRhythm,
  );

  static const NotificationChannelSpec customChannel = NotificationChannelSpec(
    id: customChannelId,
    name: 'General Reminders',
    description: 'Personal custom reminders and offline check-ins',
    importance: NotificationChannelImportanceLevel.defaultLevel,
    playSound: true,
    enableVibration: false,
  );

  static const List<NotificationChannelSpec> allChannels =
      <NotificationChannelSpec>[
    tasksChannel,
    calendarChannel,
    financeChannel,
    smsDraftsChannel,
    dailyRhythmChannel,
    customChannel,
  ];

  static NotificationChannelSpec specForCategory(
    NotificationCategory category,
  ) {
    switch (category) {
      case NotificationCategory.tasks:
        return tasksChannel;
      case NotificationCategory.calendar:
        return calendarChannel;
      case NotificationCategory.finance:
        return financeChannel;
      case NotificationCategory.smsDrafts:
        return smsDraftsChannel;
      case NotificationCategory.dailyRhythm:
        return dailyRhythmChannel;
    }
  }

  static NotificationChannelSpec specById(String channelId) {
    for (final spec in allChannels) {
      if (spec.id == channelId) return spec;
    }
    return customChannel;
  }
}

/// Accurate Android notification permission states.
enum NotificationPermissionStatus {
  enabled,
  notRequested,
  denied,
  permanentlyDenied,
  disabledInSettings,
}

extension NotificationPermissionStatusMeta on NotificationPermissionStatus {
  bool get isEnabled => this == NotificationPermissionStatus.enabled;

  bool get canPromptInApp =>
      this == NotificationPermissionStatus.notRequested ||
      this == NotificationPermissionStatus.denied;

  bool get requiresSettingsRedirect =>
      this == NotificationPermissionStatus.permanentlyDenied ||
      this == NotificationPermissionStatus.disabledInSettings;

  String get titleLabel {
    switch (this) {
      case NotificationPermissionStatus.enabled:
        return 'Notifications enabled';
      case NotificationPermissionStatus.notRequested:
        return 'Permission not requested';
      case NotificationPermissionStatus.denied:
        return 'Permission denied';
      case NotificationPermissionStatus.permanentlyDenied:
        return 'Permission blocked';
      case NotificationPermissionStatus.disabledInSettings:
        return 'Disabled in Android settings';
    }
  }
}

/// Raw platform permission & restriction signals reported by Android.
class NotificationPermissionDiagnostics {
  final int sdkInt;
  final bool areNotificationsEnabled;
  final bool postNotificationsGranted;
  final bool requestedBefore;
  final bool shouldShowRationale;
  final bool isIgnoringBatteryOptimizations;
  final bool isBackgroundRestricted;
  final List<String> blockedChannelIds;

  const NotificationPermissionDiagnostics({
    required this.sdkInt,
    required this.areNotificationsEnabled,
    required this.postNotificationsGranted,
    required this.requestedBefore,
    required this.shouldShowRationale,
    this.isIgnoringBatteryOptimizations = true,
    this.isBackgroundRestricted = false,
    this.blockedChannelIds = const <String>[],
  });

  factory NotificationPermissionDiagnostics.fromMap(
    Map<dynamic, dynamic> map,
  ) {
    final rawChannels = map['blockedChannelIds'];
    final channels = rawChannels is List
        ? rawChannels
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList(growable: false)
        : const <String>[];

    return NotificationPermissionDiagnostics(
      sdkInt: (map['sdkInt'] as num?)?.toInt() ?? 33,
      areNotificationsEnabled: map['areNotificationsEnabled'] as bool? ?? true,
      postNotificationsGranted:
          map['postNotificationsGranted'] as bool? ?? true,
      requestedBefore: map['requestedBefore'] as bool? ?? false,
      shouldShowRationale: map['shouldShowRationale'] as bool? ?? false,
      isIgnoringBatteryOptimizations:
          map['isIgnoringBatteryOptimizations'] as bool? ?? true,
      isBackgroundRestricted: map['isBackgroundRestricted'] as bool? ?? false,
      blockedChannelIds: List<String>.unmodifiable(channels),
    );
  }
}

/// Resolved notification permission + delivery restriction snapshot.
class NotificationPermissionSnapshot {
  final NotificationPermissionStatus status;
  final bool deliveryRestricted;
  final bool isBackgroundRestricted;
  final bool isIgnoringBatteryOptimizations;
  final List<String> blockedChannelIds;
  final DateTime checkedAtUtc;

  const NotificationPermissionSnapshot({
    required this.status,
    this.deliveryRestricted = false,
    this.isBackgroundRestricted = false,
    this.isIgnoringBatteryOptimizations = true,
    this.blockedChannelIds = const <String>[],
    required this.checkedAtUtc,
  });

  factory NotificationPermissionSnapshot.initial() {
    return NotificationPermissionSnapshot(
      status: NotificationPermissionStatus.notRequested,
      checkedAtUtc: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  bool get hasBlockedChannels => blockedChannelIds.isNotEmpty;

  bool get needsDeliveryAttention =>
      status.isEnabled && (deliveryRestricted || blockedChannelIds.isNotEmpty);

  NotificationPermissionSnapshot copyWith({
    NotificationPermissionStatus? status,
    bool? deliveryRestricted,
    bool? isBackgroundRestricted,
    bool? isIgnoringBatteryOptimizations,
    List<String>? blockedChannelIds,
    DateTime? checkedAtUtc,
  }) {
    return NotificationPermissionSnapshot(
      status: status ?? this.status,
      deliveryRestricted: deliveryRestricted ?? this.deliveryRestricted,
      isBackgroundRestricted:
          isBackgroundRestricted ?? this.isBackgroundRestricted,
      isIgnoringBatteryOptimizations:
          isIgnoringBatteryOptimizations ?? this.isIgnoringBatteryOptimizations,
      blockedChannelIds: blockedChannelIds ?? this.blockedChannelIds,
      checkedAtUtc: checkedAtUtc ?? this.checkedAtUtc,
    );
  }
}

/// Quiet-hours schedule evaluated in Ethiopia local civil time (`UTC+3`).
class QuietHoursConfig {
  final bool enabled;
  final String startTime; // HH:mm
  final String endTime; // HH:mm

  const QuietHoursConfig({
    this.enabled = false,
    this.startTime = NotificationPreferences.defaultQuietHoursStart,
    this.endTime = NotificationPreferences.defaultQuietHoursEnd,
  });

  DayTimeOfDay get start =>
      DayTimeOfDay.tryParse(startTime) ?? DayTimeOfDay(hour: 22, minute: 0);

  DayTimeOfDay get end =>
      DayTimeOfDay.tryParse(endTime) ?? DayTimeOfDay(hour: 7, minute: 0);

  bool get crossesMidnight => start.totalMinutes > end.totalMinutes;

  bool get isEffectiveWindow =>
      enabled && start.totalMinutes != end.totalMinutes;
}

/// Persisted notification preferences shared across backup and Web/Android.
class NotificationPreferences {
  static const int currentSchemaVersion = 1;
  static const String settingsKey = 'notification_preferences_v1';
  static const String scheduledMetadataSettingsKey =
      'device_notification_scheduled_metadata_v1';
  static const String permissionRequestedSettingsKey =
      'device_notification_permission_requested_v1';

  static const String defaultQuietHoursStart = '22:00';
  static const String defaultQuietHoursEnd = '07:00';
  static const String defaultFinanceReminderTime = '20:00';
  static const String defaultDailyRhythmReminderTime = '08:00';
  static const String financeReminderTimeZone = 'Africa/Addis_Ababa';

  final int schemaVersion;
  final bool tasksEnabled;
  final bool calendarEnabled;
  final bool financeEnabled;
  final bool smsDraftsEnabled;
  final bool dailyRhythmEnabled;
  final bool quietHoursEnabled;
  final String quietHoursStart;
  final String quietHoursEnd;
  final String financeReminderTime;
  final String dailyRhythmReminderTime;
  final String financeReminderTimeZoneValue;

  const NotificationPreferences({
    this.schemaVersion = currentSchemaVersion,
    this.tasksEnabled = true,
    this.calendarEnabled = true,
    this.financeEnabled = true,
    this.smsDraftsEnabled = true,
    this.dailyRhythmEnabled = true,
    this.quietHoursEnabled = false,
    this.quietHoursStart = defaultQuietHoursStart,
    this.quietHoursEnd = defaultQuietHoursEnd,
    this.financeReminderTime = defaultFinanceReminderTime,
    this.dailyRhythmReminderTime = defaultDailyRhythmReminderTime,
    this.financeReminderTimeZoneValue = financeReminderTimeZone,
  });

  QuietHoursConfig get quietHours => QuietHoursConfig(
        enabled: quietHoursEnabled,
        startTime: normalizeHhMm(quietHoursStart, defaultQuietHoursStart),
        endTime: normalizeHhMm(quietHoursEnd, defaultQuietHoursEnd),
      );

  DayTimeOfDay get financeReminderTimeOfDay =>
      DayTimeOfDay.tryParse(financeReminderTime) ??
      DayTimeOfDay(hour: 20, minute: 0);

  DayTimeOfDay get dailyRhythmReminderTimeOfDay =>
      DayTimeOfDay.tryParse(dailyRhythmReminderTime) ??
      DayTimeOfDay(hour: 8, minute: 0);

  int get enabledCategoryCount {
    var count = 0;
    if (tasksEnabled) count++;
    if (calendarEnabled) count++;
    if (financeEnabled) count++;
    if (smsDraftsEnabled) count++;
    if (dailyRhythmEnabled) count++;
    return count;
  }

  bool isCategoryEnabled(NotificationCategory category) {
    switch (category) {
      case NotificationCategory.tasks:
        return tasksEnabled;
      case NotificationCategory.calendar:
        return calendarEnabled;
      case NotificationCategory.finance:
        return financeEnabled;
      case NotificationCategory.smsDrafts:
        return smsDraftsEnabled;
      case NotificationCategory.dailyRhythm:
        return dailyRhythmEnabled;
    }
  }

  NotificationPreferences withCategoryEnabled(
    NotificationCategory category,
    bool enabled,
  ) {
    switch (category) {
      case NotificationCategory.tasks:
        return copyWith(tasksEnabled: enabled);
      case NotificationCategory.calendar:
        return copyWith(calendarEnabled: enabled);
      case NotificationCategory.finance:
        return copyWith(financeEnabled: enabled);
      case NotificationCategory.smsDrafts:
        return copyWith(smsDraftsEnabled: enabled);
      case NotificationCategory.dailyRhythm:
        return copyWith(dailyRhythmEnabled: enabled);
    }
  }

  NotificationPreferences copyWith({
    int? schemaVersion,
    bool? tasksEnabled,
    bool? calendarEnabled,
    bool? financeEnabled,
    bool? smsDraftsEnabled,
    bool? dailyRhythmEnabled,
    bool? quietHoursEnabled,
    String? quietHoursStart,
    String? quietHoursEnd,
    String? financeReminderTime,
    String? dailyRhythmReminderTime,
    String? financeReminderTimeZoneValue,
  }) {
    return NotificationPreferences(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      tasksEnabled: tasksEnabled ?? this.tasksEnabled,
      calendarEnabled: calendarEnabled ?? this.calendarEnabled,
      financeEnabled: financeEnabled ?? this.financeEnabled,
      smsDraftsEnabled: smsDraftsEnabled ?? this.smsDraftsEnabled,
      dailyRhythmEnabled: dailyRhythmEnabled ?? this.dailyRhythmEnabled,
      quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
      quietHoursStart: quietHoursStart != null
          ? normalizeHhMm(quietHoursStart, this.quietHoursStart)
          : this.quietHoursStart,
      quietHoursEnd: quietHoursEnd != null
          ? normalizeHhMm(quietHoursEnd, this.quietHoursEnd)
          : this.quietHoursEnd,
      financeReminderTime: financeReminderTime != null
          ? normalizeHhMm(financeReminderTime, this.financeReminderTime)
          : this.financeReminderTime,
      dailyRhythmReminderTime: dailyRhythmReminderTime != null
          ? normalizeHhMm(
              dailyRhythmReminderTime,
              this.dailyRhythmReminderTime,
            )
          : this.dailyRhythmReminderTime,
      financeReminderTimeZoneValue:
          financeReminderTimeZoneValue ?? this.financeReminderTimeZoneValue,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'schemaVersion': schemaVersion,
      'tasksEnabled': tasksEnabled,
      'calendarEnabled': calendarEnabled,
      'financeEnabled': financeEnabled,
      'smsDraftsEnabled': smsDraftsEnabled,
      'dailyRhythmEnabled': dailyRhythmEnabled,
      'quietHoursEnabled': quietHoursEnabled,
      'quietHoursStart': normalizeHhMm(quietHoursStart, defaultQuietHoursStart),
      'quietHoursEnd': normalizeHhMm(quietHoursEnd, defaultQuietHoursEnd),
      'financeReminderTime':
          normalizeHhMm(financeReminderTime, defaultFinanceReminderTime),
      'dailyRhythmReminderTime': normalizeHhMm(
        dailyRhythmReminderTime,
        defaultDailyRhythmReminderTime,
      ),
      'financeReminderTimeZone': financeReminderTimeZoneValue,
    };
  }

  String toJsonString() => jsonEncode(toJson());

  factory NotificationPreferences.fromJson(Map<String, dynamic> json) {
    return NotificationPreferences(
      schemaVersion:
          (json['schemaVersion'] as num?)?.toInt() ?? currentSchemaVersion,
      tasksEnabled: json['tasksEnabled'] as bool? ?? true,
      calendarEnabled: json['calendarEnabled'] as bool? ?? true,
      financeEnabled: json['financeEnabled'] as bool? ?? true,
      smsDraftsEnabled: json['smsDraftsEnabled'] as bool? ?? true,
      dailyRhythmEnabled: json['dailyRhythmEnabled'] as bool? ?? true,
      quietHoursEnabled: json['quietHoursEnabled'] as bool? ?? false,
      quietHoursStart: normalizeHhMm(
        json['quietHoursStart']?.toString(),
        defaultQuietHoursStart,
      ),
      quietHoursEnd: normalizeHhMm(
        json['quietHoursEnd']?.toString(),
        defaultQuietHoursEnd,
      ),
      financeReminderTime: normalizeHhMm(
        json['financeReminderTime']?.toString(),
        defaultFinanceReminderTime,
      ),
      dailyRhythmReminderTime: normalizeHhMm(
        json['dailyRhythmReminderTime']?.toString(),
        defaultDailyRhythmReminderTime,
      ),
      financeReminderTimeZoneValue: financeReminderTimeZone,
    );
  }

  static NotificationPreferences fromJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const NotificationPreferences();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return NotificationPreferences.fromJson(decoded);
      }
      if (decoded is Map) {
        return NotificationPreferences.fromJson(
          decoded.map((key, value) => MapEntry(key.toString(), value)),
        );
      }
    } catch (_) {}
    return const NotificationPreferences();
  }

  static String normalizeHhMm(String? raw, String fallback) {
    final parsed = DayTimeOfDay.tryParse(raw);
    if (parsed != null) return parsed.toIsoString();
    final fb = DayTimeOfDay.tryParse(fallback);
    return fb != null ? fb.toIsoString() : defaultFinanceReminderTime;
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is NotificationPreferences &&
            schemaVersion == other.schemaVersion &&
            tasksEnabled == other.tasksEnabled &&
            calendarEnabled == other.calendarEnabled &&
            financeEnabled == other.financeEnabled &&
            smsDraftsEnabled == other.smsDraftsEnabled &&
            dailyRhythmEnabled == other.dailyRhythmEnabled &&
            quietHoursEnabled == other.quietHoursEnabled &&
            quietHoursStart == other.quietHoursStart &&
            quietHoursEnd == other.quietHoursEnd &&
            financeReminderTime == other.financeReminderTime &&
            dailyRhythmReminderTime == other.dailyRhythmReminderTime &&
            financeReminderTimeZoneValue == other.financeReminderTimeZoneValue);
  }

  @override
  int get hashCode => Object.hash(
        schemaVersion,
        tasksEnabled,
        calendarEnabled,
        financeEnabled,
        smsDraftsEnabled,
        dailyRhythmEnabled,
        quietHoursEnabled,
        quietHoursStart,
        quietHoursEnd,
        financeReminderTime,
        dailyRhythmReminderTime,
        financeReminderTimeZoneValue,
      );
}

/// Device-local metadata record tracking active OS-scheduled notifications.
class ScheduledNotificationMetadata {
  final String notificationKey;
  final int platformId;
  final NotificationCategory category;
  final String channelId;
  final String title;
  final String body;
  final DateTime? scheduledAtUtc;
  final String? payload;
  final String signature;
  final DateTime updatedAtUtc;
  final bool deferredByQuietHours;

  const ScheduledNotificationMetadata({
    required this.notificationKey,
    required this.platformId,
    required this.category,
    required this.channelId,
    required this.title,
    required this.body,
    required this.scheduledAtUtc,
    this.payload,
    required this.signature,
    required this.updatedAtUtc,
    this.deferredByQuietHours = false,
  });

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'notificationKey': notificationKey,
      'platformId': platformId,
      'category': category.id,
      'channelId': channelId,
      'title': title,
      'body': body,
      'scheduledAtUtc': scheduledAtUtc?.toUtc().toIso8601String(),
      'payload': payload,
      'signature': signature,
      'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
      'deferredByQuietHours': deferredByQuietHours,
    };
  }

  static ScheduledNotificationMetadata? tryFromJson(Map<String, dynamic> json) {
    final key = json['notificationKey']?.toString().trim() ?? '';
    final platformId = (json['platformId'] as num?)?.toInt();
    final category = NotificationCategoryMetadata.tryParse(
      json['category']?.toString(),
    );
    final channelId = json['channelId']?.toString().trim() ?? '';
    final signature = json['signature']?.toString() ?? '';
    if (key.isEmpty ||
        platformId == null ||
        platformId <= 0 ||
        category == null ||
        channelId.isEmpty ||
        signature.isEmpty) {
      return null;
    }

    final rawScheduled = json['scheduledAtUtc']?.toString().trim();
    final scheduledAtUtc = (rawScheduled != null && rawScheduled.isNotEmpty)
        ? DateTime.tryParse(rawScheduled)?.toUtc()
        : null;
    final rawUpdated = json['updatedAtUtc']?.toString().trim();
    final updatedAtUtc = (rawUpdated != null && rawUpdated.isNotEmpty)
        ? (DateTime.tryParse(rawUpdated)?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true))
        : DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

    return ScheduledNotificationMetadata(
      notificationKey: key,
      platformId: platformId,
      category: category,
      channelId: channelId,
      title: json['title']?.toString() ?? '',
      body: json['body']?.toString() ?? '',
      scheduledAtUtc: scheduledAtUtc,
      payload: json['payload']?.toString(),
      signature: signature,
      updatedAtUtc: updatedAtUtc,
      deferredByQuietHours: json['deferredByQuietHours'] as bool? ?? false,
    );
  }

  static String encodeList(List<ScheduledNotificationMetadata> items) {
    return jsonEncode(items.map((e) => e.toJson()).toList(growable: false));
  }

  static List<ScheduledNotificationMetadata> decodeList(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const <ScheduledNotificationMetadata>[];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <ScheduledNotificationMetadata>[];
      final result = <ScheduledNotificationMetadata>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          final parsed = tryFromJson(item);
          if (parsed != null) result.add(parsed);
        } else if (item is Map) {
          final parsed = tryFromJson(
            item.map((k, v) => MapEntry(k.toString(), v)),
          );
          if (parsed != null) result.add(parsed);
        }
      }
      return List<ScheduledNotificationMetadata>.unmodifiable(result);
    } catch (_) {
      return const <ScheduledNotificationMetadata>[];
    }
  }
}

/// How quiet hours handle alerts falling inside the quiet window.
enum QuietHoursHandling {
  /// Suppress notifications during quiet hours so nothing queues or floods when quiet hours end.
  suppressDuringQuietHours,

  /// Shift an upcoming scheduled trigger cleanly to the end of quiet hours.
  deferFutureTriggerToEnd,
}

enum NotificationScheduleSkipReason {
  categoryDisabled,
  permissionDenied,
  channelBlocked,
  quietHoursSuppressed,
  pastDue,
  duplicateUnchanged,
}

class NotificationScheduleRequest {
  final String notificationKey;
  final NotificationCategory category;
  final String title;
  final String body;
  final DateTime? scheduledAtUtc;
  final String? payload;
  final QuietHoursHandling quietHoursHandling;
  final bool requirePermissionGranted;

  const NotificationScheduleRequest({
    required this.notificationKey,
    required this.category,
    required this.title,
    required this.body,
    this.scheduledAtUtc,
    this.payload,
    this.quietHoursHandling = QuietHoursHandling.suppressDuringQuietHours,
    this.requirePermissionGranted = false,
  });
}

class NotificationScheduleDecision {
  final bool shouldSchedule;
  final bool suppressed;
  final bool deferredByQuietHours;
  final bool isDuplicate;
  final NotificationScheduleSkipReason? skipReason;
  final DateTime? effectiveScheduledAtUtc;
  final int platformId;
  final String channelId;
  final String signature;

  const NotificationScheduleDecision({
    required this.shouldSchedule,
    required this.suppressed,
    required this.deferredByQuietHours,
    required this.isDuplicate,
    required this.skipReason,
    required this.effectiveScheduledAtUtc,
    required this.platformId,
    required this.channelId,
    required this.signature,
  });
}

/// Parsed destination extracted from a tapped notification payload.
class NotificationTapRoute {
  final NotificationCategory category;
  final String targetType;
  final String targetId;
  final String rawPayload;

  const NotificationTapRoute({
    required this.category,
    required this.targetType,
    required this.targetId,
    required this.rawPayload,
  });
}
