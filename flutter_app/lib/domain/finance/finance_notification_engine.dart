import 'dart:convert';

import '../../core/date/shared_date.dart';
import '../notifications/notification_models.dart';
import 'finance_sms_models.dart';

/// Immutable notification schedule spec for one future daily Finance close
/// reminder occurrence in `Africa/Addis_Ababa` (`UTC+3`).
class FinanceDailyReminderSpec {
  final CalendarDate date;
  final String notificationKey;
  final DateTime triggerUtc;
  final String title;
  final String body;
  final String payload;
  final bool isImmediate;

  FinanceDailyReminderSpec({
    required this.date,
    required this.notificationKey,
    required DateTime triggerUtc,
    required this.title,
    required this.body,
    required this.payload,
    this.isImmediate = false,
  }) : triggerUtc = triggerUtc.toUtc();

  /// Effective schedule timestamp passed to the notification coordinator.
  /// Returns `null` for immediate post-threshold reconfirmation alerts.
  DateTime? get effectiveScheduledAtUtc => isImmediate ? null : triggerUtc;
}

/// Immutable, privacy-safe grouped notification spec for newly persisted
/// eligible Finance SMS drafts.
class FinanceSmsDraftAlertSpec {
  final String notificationKey;
  final int newDraftCount;
  final String title;
  final String body;
  final String payload;
  final List<String> dedupeMarkers;

  const FinanceSmsDraftAlertSpec({
    required this.notificationKey,
    required this.newDraftCount,
    required this.title,
    required this.body,
    required this.payload,
    required this.dedupeMarkers,
  });
}

/// Immutable, low-noise, privacy-safe notification spec for SMS sync health
/// problems (revoked permission, repeated read failures, interrupted sync, or
/// falling behind).
class SmsSyncHealthAlertSpec {
  final String notificationKey;
  final String reasonKey;
  final String title;
  final String body;
  final String payload;

  const SmsSyncHealthAlertSpec({
    required this.notificationKey,
    required this.reasonKey,
    required this.title,
    required this.body,
    required this.payload,
  });
}

/// Pure-domain notification planner for Stage N3:
/// 1. Configurable daily Finance close reminder (`20:00` `Africa/Addis_Ababa`
///    default, bounded 7-day rolling window, completion suppression for
///    `closed_with_transactions` / `closed_no_transactions` / `closed`).
/// 2. Privacy-safe, low-noise grouped alerts for newly persisted eligible
///    CBE / Telebirr / BOA SMS drafts with persistent deduplication markers.
///
/// Invariants:
/// - Zero Flutter widget, Drift SQLite, or plugin imports.
/// - Never approves drafts, posts transactions, or mutates ledger state.
/// - Never includes raw SMS text, account numbers, descriptions, personal
///   names, or monetary amounts in SMS draft alert copy.
class FinanceNotificationEngine {
  const FinanceNotificationEngine._();

  static const String dailyReminderKeyPrefix = 'fin-daily-close-';
  static const String legacyDailyReminderKey = 'fin-daily-close';
  static const String dailyReminderPayload = 'finance:daily_close';
  static const String dailyReminderTitle = 'Daily Finance Review';
  static const String dailyReminderBody = 'Your daily finance review is ready.';

  /// Bounded rolling window of upcoming daily Finance close reminders so alerts
  /// continue firing across successive days while Daywell remains closed
  /// without exhausting Android `AlarmManager` quotas.
  static const int dailyReminderWindowCount = 7;

  /// Device-local `app_settings` key (excluded from `.daywell` backups and
  /// canonical snapshots by the `device_` prefix policy) storing the last
  /// Ethiopia civil date for which an immediate `needs_reconfirmation` alert
  /// was already dispatched, preventing duplicates across popover open/close,
  /// tab switches, Undo, and app restarts.
  static const String reconfirmNotifiedDateSettingsKey =
      'device_daily_finance_review_reconfirm_notified_date_v1';

  /// Single stable key for grouped SMS draft review alerts so bursts of new
  /// messages update one low-noise notification instead of spamming per SMS.
  static const String smsDraftAlertKey = 'sms-draft-review-summary';
  static const String smsDraftAlertPayload = 'sms_drafts';

  /// Device-local `app_settings` key (excluded from `.daywell` backups and
  /// canonical snapshots by the `device_` prefix policy) storing previously
  /// alerted/seen SMS draft IDs and fingerprints.
  static const String notifiedDraftMarkersSettingsKey =
      'device_sms_notified_draft_ids_v1';

  /// Bounded ring buffer size for persisted SMS notification deduplication
  /// markers so device-local settings stay compact.
  static const int maxPersistedNotifiedMarkers = 500;

  /// Single stable key for low-noise SMS sync health alerts, reusing the
  /// existing quiet `smsDrafts` notification channel.
  static const String smsSyncHealthAlertKey = 'sms-sync-health-alert';
  static const String smsSyncHealthAlertPayload = 'sms_drafts';
  static const String lastSyncHealthAlertSettingsKey =
      'device_sms_last_sync_health_alert_v1';
  static const Duration syncHealthAlertCooldown = Duration(hours: 24);

  static String dailyReminderKeyForDate(CalendarDate date) =>
      '$dailyReminderKeyPrefix${date.toIsoString()}';

  static bool isDailyReminderKey(String key) =>
      key == legacyDailyReminderKey || key.startsWith(dailyReminderKeyPrefix);

  static bool isDailyReminderPayload(String? payload) {
    if (payload == null) return false;
    final trimmed = payload.trim().toLowerCase();
    return trimmed == dailyReminderPayload ||
        trimmed.startsWith('$dailyReminderPayload:');
  }

  /// Treats canonical completed Finance close statuses
  /// (`closed_with_transactions`, `closed_no_transactions`) and legacy/alias
  /// `'closed'` as complete. `'open'` and `'needs_reconfirmation'` remain
  /// incomplete and eligible for the daily reminder.
  static bool isFinanceCloseComplete(String? status) {
    final normalized = status?.trim().toLowerCase() ?? '';
    return normalized == 'closed_with_transactions' ||
        normalized == 'closed_no_transactions' ||
        normalized == 'closed';
  }

  /// Resolves the configured `(hour, minute)` in `Africa/Addis_Ababa`, falling
  /// back to the canonical `20:00` default when invalid.
  static DayTimeOfDay resolveDailyReminderTime(
    NotificationPreferences preferences,
  ) {
    final normalized = NotificationPreferences.normalizeHhMm(
      preferences.financeReminderTime,
      NotificationPreferences.defaultFinanceReminderTime,
    );
    return DayTimeOfDay.tryParse(normalized) ??
        DayTimeOfDay(hour: 20, minute: 0);
  }

  /// Builds up to [windowDays] strictly future daily Finance close reminder
  /// specs starting from Ethiopia civil `today`.
  ///
  /// - Skips any trigger `<= nowUtc` (never generates catch-up floods) unless
  ///   [notifyTodayIfNeedsReconfirmation] explicitly requests a single
  ///   deduplicated alert for today's `needs_reconfirmation` state.
  /// - When [suppressTodayWhenPopoverVisible] is `true`, skips today so no
  ///   redundant notification fires while the review popover is on screen.
  /// - When [todaySnoozedUntilUtc] is active (strictly after [nowUtc]),
  ///   replaces today's trigger with [todaySnoozedUntilUtc] only when it falls
  ///   on the same Ethiopia civil day; cross-midnight snoozes skip today so
  ///   yesterday's reminder never appears before tomorrow's threshold.
  /// - Skips any date whose close status in [closeStatusByDateIso] is already
  ///   complete (`closed_with_transactions`, `closed_no_transactions`, `closed`),
  ///   so reconciling after closing cancels today's stale OS alarm immediately
  ///   while keeping tomorrow and subsequent open days armed.
  static List<FinanceDailyReminderSpec> buildDailyReminderSpecs({
    required NotificationPreferences preferences,
    required Map<String, String> closeStatusByDateIso,
    required DateTime nowUtc,
    int windowDays = dailyReminderWindowCount,
    DateTime? todaySnoozedUntilUtc,
    bool suppressTodayWhenPopoverVisible = false,
    bool notifyTodayIfNeedsReconfirmation = false,
  }) {
    final effectiveNow = nowUtc.toUtc();
    final tod = resolveDailyReminderTime(preferences);
    final today = CalendarDate.fromUtcInstantInEthiopia(effectiveNow);
    final clampedWindow = windowDays.clamp(1, 30);

    final specs = <FinanceDailyReminderSpec>[];
    for (var offset = 0; offset < clampedWindow; offset++) {
      final date = today.addDays(offset);
      final dateIso = date.toIsoString();
      final status = closeStatusByDateIso[dateIso];
      if (isFinanceCloseComplete(status)) {
        continue;
      }

      if (offset == 0) {
        if (suppressTodayWhenPopoverVisible) {
          continue;
        }
        if (todaySnoozedUntilUtc != null) {
          final snoozeEnd = todaySnoozedUntilUtc.toUtc();
          if (snoozeEnd.isAfter(effectiveNow)) {
            final snoozeEndDate =
                CalendarDate.fromUtcInstantInEthiopia(snoozeEnd);
            if (snoozeEndDate == today) {
              specs.add(
                FinanceDailyReminderSpec(
                  date: date,
                  notificationKey: dailyReminderKeyForDate(date),
                  triggerUtc: snoozeEnd,
                  title: dailyReminderTitle,
                  body: dailyReminderBody,
                  payload: dailyReminderPayload,
                ),
              );
            }
            continue;
          }
        }
      }

      final triggerUtc = LocalDateTime(
        date: date,
        hour: tod.hour,
        minute: tod.minute,
      ).toUtcInstant();
      if (!triggerUtc.isAfter(effectiveNow)) {
        final normalizedStatus = status?.trim().toLowerCase() ?? '';
        if (offset == 0 &&
            notifyTodayIfNeedsReconfirmation &&
            normalizedStatus == 'needs_reconfirmation') {
          specs.add(
            FinanceDailyReminderSpec(
              date: date,
              notificationKey: dailyReminderKeyForDate(date),
              triggerUtc: effectiveNow,
              title: dailyReminderTitle,
              body: dailyReminderBody,
              payload: dailyReminderPayload,
              isImmediate: true,
            ),
          );
        }
        continue;
      }
      specs.add(
        FinanceDailyReminderSpec(
          date: date,
          notificationKey: dailyReminderKeyForDate(date),
          triggerUtc: triggerUtc,
          title: dailyReminderTitle,
          body: dailyReminderBody,
          payload: dailyReminderPayload,
        ),
      );
    }
    return List<FinanceDailyReminderSpec>.unmodifiable(specs);
  }

  /// Returns `true` only when [draft] is an eligible, review-ready draft from a
  /// supported Ethiopian bank/mobile-money provider (`CBE`, `Telebirr`, `BOA`).
  ///
  /// Excludes parsing failures (`unrecognized`), ignored/non-ledger notices,
  /// unsupported providers (`unknown`), and already-approved/dismissed drafts.
  static bool isEligibleForNewDraftAlert(FinanceSmsDraftModel draft) {
    if (draft.status != SmsDraftStatus.needsReview) return false;
    if (draft.isNonLedgerNotice) return false;
    return draft.provider == SmsProvider.cbe ||
        draft.provider == SmsProvider.telebirr ||
        draft.provider == SmsProvider.boa;
  }

  /// Returns stable deduplication markers (`id:...` and `fp:...`) for [draft]
  /// so overlapping `SMS_RECEIVED` and `WorkManager` runs cannot alert twice.
  static List<String> dedupeMarkersForDraft(FinanceSmsDraftModel draft) {
    final markers = <String>[];
    final cleanId = draft.id.trim();
    if (cleanId.isNotEmpty) {
      markers.add('id:$cleanId');
    }
    final cleanFp = draft.fingerprint.trim();
    if (cleanFp.isNotEmpty) {
      markers.add('fp:$cleanFp');
    }
    return markers;
  }

  /// Decodes the device-local deduplication marker list safely.
  static List<String> decodeNotifiedMarkers(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) return const <String>[];
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! List) return const <String>[];
      final result = <String>[];
      final seen = <String>{};
      for (final item in decoded) {
        final s = item?.toString().trim() ?? '';
        if (s.isNotEmpty && seen.add(s)) {
          result.add(s);
        }
      }
      if (result.length > maxPersistedNotifiedMarkers) {
        return List<String>.unmodifiable(
          result.sublist(result.length - maxPersistedNotifiedMarkers),
        );
      }
      return List<String>.unmodifiable(result);
    } catch (_) {
      return const <String>[];
    }
  }

  static String encodeNotifiedMarkers(Iterable<String> markers) {
    final list = <String>[];
    final seen = <String>{};
    for (final raw in markers) {
      final s = raw.trim();
      if (s.isNotEmpty && seen.add(s)) {
        list.add(s);
      }
    }
    final trimmed = list.length > maxPersistedNotifiedMarkers
        ? list.sublist(list.length - maxPersistedNotifiedMarkers)
        : list;
    return jsonEncode(trimmed);
  }

  /// Merges [newMarkers] into [existingMarkers] preserving chronological order
  /// and capping at [maxPersistedNotifiedMarkers].
  static List<String> mergeNotifiedMarkers(
    List<String> existingMarkers,
    Iterable<String> newMarkers,
  ) {
    final combined = <String>[];
    final seen = <String>{};
    for (final m in existingMarkers) {
      final s = m.trim();
      if (s.isNotEmpty && seen.add(s)) {
        combined.add(s);
      }
    }
    for (final m in newMarkers) {
      final s = m.trim();
      if (s.isNotEmpty && seen.add(s)) {
        combined.add(s);
      }
    }
    if (combined.length > maxPersistedNotifiedMarkers) {
      return List<String>.unmodifiable(
        combined.sublist(combined.length - maxPersistedNotifiedMarkers),
      );
    }
    return List<String>.unmodifiable(combined);
  }

  /// Filters newly persisted [persistedDrafts] to eligible drafts whose ID and
  /// fingerprint have not already been recorded in [alreadyNotifiedMarkers],
  /// also deduplicating within the batch itself.
  static List<FinanceSmsDraftModel> selectUnnotifiedEligibleDrafts({
    required Iterable<FinanceSmsDraftModel> persistedDrafts,
    required Iterable<String> alreadyNotifiedMarkers,
  }) {
    final seen = alreadyNotifiedMarkers
        .map((m) => m.trim())
        .where((m) => m.isNotEmpty)
        .toSet();
    final eligible = <FinanceSmsDraftModel>[];
    for (final draft in persistedDrafts) {
      if (!isEligibleForNewDraftAlert(draft)) continue;
      final markers = dedupeMarkersForDraft(draft);
      if (markers.isEmpty) continue;
      final alreadySeen = markers.any(seen.contains);
      if (alreadySeen) continue;
      seen.addAll(markers);
      eligible.add(draft);
    }
    return List<FinanceSmsDraftModel>.unmodifiable(eligible);
  }

  /// Builds a single grouped, lock-screen-safe alert spec for newly persisted
  /// eligible drafts, or `null` when none are eligible/unnotified.
  ///
  /// Privacy guarantee: copy contains **zero** raw SMS text, account numbers,
  /// descriptions, counterparty names, provider references, or amounts.
  static FinanceSmsDraftAlertSpec? buildSmsDraftAlertSpec({
    required Iterable<FinanceSmsDraftModel> persistedDrafts,
    required Iterable<String> alreadyNotifiedMarkers,
  }) {
    final unnotified = selectUnnotifiedEligibleDrafts(
      persistedDrafts: persistedDrafts,
      alreadyNotifiedMarkers: alreadyNotifiedMarkers,
    );
    if (unnotified.isEmpty) return null;

    final markers = <String>[];
    for (final draft in unnotified) {
      markers.addAll(dedupeMarkersForDraft(draft));
    }
    final count = unnotified.length;
    final title =
        count == 1 ? 'New Finance SMS draft' : 'New Finance SMS drafts';
    final body = count == 1
        ? 'A new Finance SMS draft is ready for review.'
        : '$count new Finance SMS drafts are ready for review.';

    return FinanceSmsDraftAlertSpec(
      notificationKey: smsDraftAlertKey,
      newDraftCount: count,
      title: title,
      body: body,
      payload: smsDraftAlertPayload,
      dedupeMarkers: List<String>.unmodifiable(markers),
    );
  }

  /// Decodes the device-local cooldown marker (`{"reason":"...","sentAtUtc":"..."}`).
  static ({String reason, DateTime sentAtUtc})? decodeLastSyncHealthAlert(
    String? rawJson,
  ) {
    if (rawJson == null || rawJson.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return null;
      final reason = decoded['reason']?.toString().trim() ?? '';
      final sentRaw = decoded['sentAtUtc']?.toString().trim() ?? '';
      final sentAt = DateTime.tryParse(sentRaw)?.toUtc();
      if (reason.isEmpty || sentAt == null) return null;
      return (reason: reason, sentAtUtc: sentAt);
    } catch (_) {
      return null;
    }
  }

  static String encodeLastSyncHealthAlert({
    required String reason,
    required DateTime sentAtUtc,
  }) {
    return jsonEncode(<String, String>{
      'reason': reason.trim(),
      'sentAtUtc': sentAtUtc.toUtc().toIso8601String(),
    });
  }

  /// Builds a restrained, lock-screen-safe alert for unhealthy SMS sync states
  /// respecting [syncHealthAlertCooldown] per reason key so users are never
  /// spammed on repeated resumes.
  static SmsSyncHealthAlertSpec? buildSyncHealthAlertSpec({
    required SmsSyncHealthEvaluation health,
    required DateTime nowUtc,
    String? lastAlertJson,
    Duration cooldown = syncHealthAlertCooldown,
  }) {
    final reason = health.notificationReason?.trim();
    if (!health.shouldNotify || reason == null || reason.isEmpty) {
      return null;
    }

    final last = decodeLastSyncHealthAlert(lastAlertJson);
    if (last != null && last.reason == reason) {
      final elapsed = nowUtc.toUtc().difference(last.sentAtUtc);
      if (!elapsed.isNegative && elapsed < cooldown) {
        return null;
      }
    }

    final (String title, String body) = switch (reason) {
      'permission_revoked' => (
          'SMS sync paused',
          'SMS inbox permission was turned off. Open Finance to restore automatic sync or paste SMS manually.',
        ),
      'interrupted' => (
          'SMS sync interrupted',
          'A previous SMS sync stopped early. Open Finance to resume safely from the last saved checkpoint.',
        ),
      'repeated_failure' => (
          'SMS sync needs attention',
          'Automatic SMS sync failed repeatedly. Open Finance to check sync status.',
        ),
      'backlog_remaining' => (
          'SMS sync catching up',
          'Additional financial SMS messages are waiting to sync. Open Finance to continue safely.',
        ),
      'stale_checkpoint' => (
          'SMS sync is behind',
          'Daywell has not completed an SMS sync recently. Open Finance to catch up.',
        ),
      _ => (
          'SMS sync needs attention',
          'Open Finance to review your automatic SMS sync status.',
        ),
    };

    return SmsSyncHealthAlertSpec(
      notificationKey: smsSyncHealthAlertKey,
      reasonKey: reason,
      title: title,
      body: body,
      payload: smsSyncHealthAlertPayload,
    );
  }
}
