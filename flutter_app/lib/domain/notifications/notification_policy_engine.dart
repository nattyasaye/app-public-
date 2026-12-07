import '../../core/date/shared_date.dart';
import 'notification_models.dart';

/// Pure notification policy engine (0 Flutter / 0 Drift dependencies).
///
/// Owns deterministic IDs, permission state resolution, Ethiopia UTC+3 quiet-hours
/// evaluation without catch-up floods, duplicate-schedule suppression, and
/// tap payload routing contracts.
class NotificationPolicyEngine {
  const NotificationPolicyEngine._();

  /// Deterministic positive 31-bit FNV-1a notification ID matching Android/Web.
  static int deterministicNotificationId(String key) {
    var hash = 0x811c9dc5;
    for (final unit in key.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    final positive = hash & 0x7FFFFFFF;
    return positive == 0 ? 1 : positive;
  }

  /// Builds canonical, collision-free notification keys while preserving existing
  /// Task (`rem-task-...`) and Calendar (`cal-evt-...`) stable identifiers.
  static String stableNotificationKey(
    NotificationCategory category,
    String entityId,
  ) {
    final trimmed = entityId.trim();
    switch (category) {
      case NotificationCategory.tasks:
        return trimmed.startsWith('rem-task-') ? trimmed : 'rem-task-$trimmed';
      case NotificationCategory.calendar:
        return trimmed.startsWith('cal-evt-') ? trimmed : 'cal-evt-$trimmed';
      case NotificationCategory.finance:
        if (trimmed.startsWith('fin-') || trimmed.startsWith('commitment-')) {
          return trimmed;
        }
        return 'fin-rem-$trimmed';
      case NotificationCategory.smsDrafts:
        return trimmed.startsWith('sms-draft-')
            ? trimmed
            : 'sms-draft-$trimmed';
      case NotificationCategory.dailyRhythm:
        return trimmed.startsWith('daily-rhythm-')
            ? trimmed
            : 'daily-rhythm-$trimmed';
    }
  }

  static String buildTapPayload(
    NotificationCategory category,
    String targetId, {
    String? subtype,
  }) {
    final cleanTarget = targetId.trim();
    switch (category) {
      case NotificationCategory.tasks:
        return 'task:$cleanTarget';
      case NotificationCategory.calendar:
        return 'calendar:$cleanTarget';
      case NotificationCategory.finance:
        if (subtype != null && subtype.trim().isNotEmpty) {
          return 'finance:${subtype.trim()}:$cleanTarget';
        }
        return cleanTarget.isEmpty ? 'finance' : 'finance:$cleanTarget';
      case NotificationCategory.smsDrafts:
        return cleanTarget.isEmpty
            ? 'sms_drafts'
            : 'sms_drafts:$cleanTarget';
      case NotificationCategory.dailyRhythm:
        return cleanTarget.isEmpty
            ? 'daily_rhythm'
            : 'daily_rhythm:$cleanTarget';
    }
  }

  static NotificationTapRoute? parseTapPayload(String? rawPayload) {
    if (rawPayload == null) return null;
    final trimmed = rawPayload.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed == 'finance') {
      return const NotificationTapRoute(
        category: NotificationCategory.finance,
        targetType: 'finance',
        targetId: '',
        rawPayload: 'finance',
      );
    }
    if (trimmed == 'sms_drafts') {
      return const NotificationTapRoute(
        category: NotificationCategory.smsDrafts,
        targetType: 'sms_drafts',
        targetId: '',
        rawPayload: 'sms_drafts',
      );
    }
    if (trimmed == 'daily_rhythm') {
      return const NotificationTapRoute(
        category: NotificationCategory.dailyRhythm,
        targetType: 'daily_rhythm',
        targetId: '',
        rawPayload: 'daily_rhythm',
      );
    }

    final colonIdx = trimmed.indexOf(':');
    if (colonIdx <= 0) return null;
    final prefix = trimmed.substring(0, colonIdx).toLowerCase();
    final rest = trimmed.substring(colonIdx + 1).trim();

    switch (prefix) {
      case 'task':
        return NotificationTapRoute(
          category: NotificationCategory.tasks,
          targetType: 'task',
          targetId: rest,
          rawPayload: trimmed,
        );
      case 'calendar':
        return NotificationTapRoute(
          category: NotificationCategory.calendar,
          targetType: 'calendar_event',
          targetId: rest,
          rawPayload: trimmed,
        );
      case 'finance':
        final subIdx = rest.indexOf(':');
        if (subIdx > 0) {
          return NotificationTapRoute(
            category: NotificationCategory.finance,
            targetType: rest.substring(0, subIdx).trim(),
            targetId: rest.substring(subIdx + 1).trim(),
            rawPayload: trimmed,
          );
        }
        return NotificationTapRoute(
          category: NotificationCategory.finance,
          targetType: 'finance',
          targetId: rest,
          rawPayload: trimmed,
        );
      case 'sms_drafts':
        return NotificationTapRoute(
          category: NotificationCategory.smsDrafts,
          targetType: 'sms_drafts',
          targetId: rest,
          rawPayload: trimmed,
        );
      case 'daily_rhythm':
        return NotificationTapRoute(
          category: NotificationCategory.dailyRhythm,
          targetType: 'daily_rhythm',
          targetId: rest,
          rawPayload: trimmed,
        );
      default:
        return null;
    }
  }

  /// Resolves Android notification permission state accurately across API < 33
  /// (notification toggle only) and API 33+ (runtime `POST_NOTIFICATIONS` +
  /// app-level notification toggle).
  static NotificationPermissionSnapshot resolvePermissionSnapshot(
    NotificationPermissionDiagnostics diag, {
    required DateTime checkedAtUtc,
  }) {
    final NotificationPermissionStatus status;
    if (diag.sdkInt >= 33) {
      if (diag.postNotificationsGranted) {
        status = diag.areNotificationsEnabled
            ? NotificationPermissionStatus.enabled
            : NotificationPermissionStatus.disabledInSettings;
      } else if (!diag.requestedBefore) {
        status = NotificationPermissionStatus.notRequested;
      } else if (diag.shouldShowRationale) {
        status = NotificationPermissionStatus.denied;
      } else {
        status = NotificationPermissionStatus.permanentlyDenied;
      }
    } else {
      status = diag.areNotificationsEnabled
          ? NotificationPermissionStatus.enabled
          : NotificationPermissionStatus.disabledInSettings;
    }

    final deliveryRestricted =
        diag.isBackgroundRestricted || !diag.isIgnoringBatteryOptimizations;

    return NotificationPermissionSnapshot(
      status: status,
      deliveryRestricted: deliveryRestricted,
      isBackgroundRestricted: diag.isBackgroundRestricted,
      isIgnoringBatteryOptimizations: diag.isIgnoringBatteryOptimizations,
      blockedChannelIds: List<String>.unmodifiable(diag.blockedChannelIds),
      checkedAtUtc: checkedAtUtc.toUtc(),
    );
  }

  /// Returns `true` when [minuteOfDay] (`0..1439`) falls inside `[start, end)`.
  static bool isMinuteInQuietHours(int minuteOfDay, QuietHoursConfig config) {
    if (!config.isEffectiveWindow) return false;
    final startMin = config.start.totalMinutes;
    final endMin = config.end.totalMinutes;
    if (startMin == endMin) return false;
    if (startMin < endMin) {
      return minuteOfDay >= startMin && minuteOfDay < endMin;
    }
    // Crosses midnight, e.g. 22:00 (1320) -> 07:00 (420)
    return minuteOfDay >= startMin || minuteOfDay < endMin;
  }

  /// Evaluates quiet hours in Ethiopia civil time (`UTC+3`, no DST).
  static bool isUtcInstantInQuietHours(
    DateTime utcInstant,
    QuietHoursConfig config,
  ) {
    if (!config.isEffectiveWindow) return false;
    final local = LocalDateTime.fromUtcInstant(utcInstant.toUtc());
    return isMinuteInQuietHours(local.hour * 60 + local.minute, config);
  }

  /// Computes the next allowed UTC instant at the exact boundary when quiet
  /// hours end if [utcInstant] falls inside quiet hours; returns [utcInstant]
  /// unchanged when outside quiet hours or quiet hours are disabled.
  static DateTime nextAllowedUtcAfterQuietHours(
    DateTime utcInstant,
    QuietHoursConfig config,
  ) {
    final normalizedUtc = utcInstant.toUtc();
    if (!isUtcInstantInQuietHours(normalizedUtc, config)) {
      return normalizedUtc;
    }

    final local = LocalDateTime.fromUtcInstant(normalizedUtc);
    final end = config.end;
    final currentMinute = local.hour * 60 + local.minute;
    final targetDate = currentMinute < end.totalMinutes
        ? local.date
        : local.date.addDays(1);

    return LocalDateTime(
      date: targetDate,
      hour: end.hour,
      minute: end.minute,
      second: 0,
    ).toUtcInstant();
  }

  static String buildScheduleSignature({
    required String notificationKey,
    required String channelId,
    required String title,
    required String body,
    required DateTime? effectiveScheduledAtUtc,
    String? payload,
  }) {
    final timePart = effectiveScheduledAtUtc?.toUtc().toIso8601String() ?? 'now';
    final payloadPart = payload ?? '';
    return '$notificationKey|$channelId|$title|$body|$timePart|$payloadPart';
  }

  /// Central schedule gate enforcing category toggles, permission/channel
  /// blocks, quiet hours (without catch-up flooding), and duplicate suppression.
  static NotificationScheduleDecision evaluateSchedule({
    required NotificationScheduleRequest request,
    required NotificationPreferences preferences,
    NotificationPermissionSnapshot? permissionSnapshot,
    Map<String, ScheduledNotificationMetadata> trackedByKey =
        const <String, ScheduledNotificationMetadata>{},
    Set<int>? activeOsNotificationIds,
    required DateTime nowUtc,
  }) {
    final platformId = deterministicNotificationId(request.notificationKey);
    final channelId = request.category.channelId;

    if (!preferences.isCategoryEnabled(request.category)) {
      return NotificationScheduleDecision(
        shouldSchedule: false,
        suppressed: true,
        deferredByQuietHours: false,
        isDuplicate: false,
        skipReason: NotificationScheduleSkipReason.categoryDisabled,
        effectiveScheduledAtUtc: request.scheduledAtUtc?.toUtc(),
        platformId: platformId,
        channelId: channelId,
        signature: '',
      );
    }

    if (permissionSnapshot != null) {
      if (request.requirePermissionGranted &&
          !permissionSnapshot.status.isEnabled) {
        return NotificationScheduleDecision(
          shouldSchedule: false,
          suppressed: true,
          deferredByQuietHours: false,
          isDuplicate: false,
          skipReason: NotificationScheduleSkipReason.permissionDenied,
          effectiveScheduledAtUtc: request.scheduledAtUtc?.toUtc(),
          platformId: platformId,
          channelId: channelId,
          signature: '',
        );
      }
      if (permissionSnapshot.blockedChannelIds.contains(channelId)) {
        return NotificationScheduleDecision(
          shouldSchedule: false,
          suppressed: true,
          deferredByQuietHours: false,
          isDuplicate: false,
          skipReason: NotificationScheduleSkipReason.channelBlocked,
          effectiveScheduledAtUtc: request.scheduledAtUtc?.toUtc(),
          platformId: platformId,
          channelId: channelId,
          signature: '',
        );
      }
    }

    final normalizedNow = nowUtc.toUtc();
    DateTime? effectiveTime = request.scheduledAtUtc?.toUtc();
    var deferredByQuietHours = false;

    if (effectiveTime == null) {
      // Immediate/foreground alert: suppress cleanly during quiet hours so it
      // never accumulates into a burst when quiet hours end.
      if (isUtcInstantInQuietHours(normalizedNow, preferences.quietHours)) {
        return NotificationScheduleDecision(
          shouldSchedule: false,
          suppressed: true,
          deferredByQuietHours: false,
          isDuplicate: false,
          skipReason: NotificationScheduleSkipReason.quietHoursSuppressed,
          effectiveScheduledAtUtc: null,
          platformId: platformId,
          channelId: channelId,
          signature: '',
        );
      }
    } else {
      if (!effectiveTime.isAfter(normalizedNow)) {
        return NotificationScheduleDecision(
          shouldSchedule: false,
          suppressed: true,
          deferredByQuietHours: false,
          isDuplicate: false,
          skipReason: NotificationScheduleSkipReason.pastDue,
          effectiveScheduledAtUtc: effectiveTime,
          platformId: platformId,
          channelId: channelId,
          signature: '',
        );
      }

      if (isUtcInstantInQuietHours(effectiveTime, preferences.quietHours)) {
        if (request.quietHoursHandling ==
            QuietHoursHandling.suppressDuringQuietHours) {
          return NotificationScheduleDecision(
            shouldSchedule: false,
            suppressed: true,
            deferredByQuietHours: false,
            isDuplicate: false,
            skipReason: NotificationScheduleSkipReason.quietHoursSuppressed,
            effectiveScheduledAtUtc: effectiveTime,
            platformId: platformId,
            channelId: channelId,
            signature: '',
          );
        }
        effectiveTime = nextAllowedUtcAfterQuietHours(
          effectiveTime,
          preferences.quietHours,
        );
        deferredByQuietHours = true;
      }
    }

    final signature = buildScheduleSignature(
      notificationKey: request.notificationKey,
      channelId: channelId,
      title: request.title,
      body: request.body,
      effectiveScheduledAtUtc: effectiveTime,
      payload: request.payload,
    );

    final existing = trackedByKey[request.notificationKey];
    if (existing != null && existing.signature == signature) {
      final stillInOs = activeOsNotificationIds == null ||
          effectiveTime == null ||
          activeOsNotificationIds.contains(platformId);
      if (stillInOs) {
        return NotificationScheduleDecision(
          shouldSchedule: false,
          suppressed: false,
          deferredByQuietHours: deferredByQuietHours,
          isDuplicate: true,
          skipReason: NotificationScheduleSkipReason.duplicateUnchanged,
          effectiveScheduledAtUtc: effectiveTime,
          platformId: platformId,
          channelId: channelId,
          signature: signature,
        );
      }
    }

    return NotificationScheduleDecision(
      shouldSchedule: true,
      suppressed: false,
      deferredByQuietHours: deferredByQuietHours,
      isDuplicate: false,
      skipReason: null,
      effectiveScheduledAtUtc: effectiveTime,
      platformId: platformId,
      channelId: channelId,
      signature: signature,
    );
  }
}
