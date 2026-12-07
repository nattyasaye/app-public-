import '../../core/date/shared_date.dart';
import '../notifications/notification_models.dart';
import '../notifications/notification_policy_engine.dart';
import 'daily_rhythm_engine.dart';
import 'daily_rhythm_models.dart';

/// Explicit reason why a Daily Rhythm civil date is eligible or ineligible for
/// the consolidated daily reminder.
enum DailyRhythmReminderEligibilityReason {
  eligible,
  completed,
  freezeProtected,
  pastDay,
  futureDay,
  missed,
}

/// Immutable notification schedule spec for the single consolidated Daily
/// Rhythm reminder on the current eligible civil day in `Africa/Addis_Ababa`.
class DailyRhythmReminderSpec {
  final CalendarDate date;
  final String notificationKey;
  final DateTime triggerUtc;
  final String title;
  final String body;
  final String payload;

  DailyRhythmReminderSpec({
    required this.date,
    required this.notificationKey,
    required DateTime triggerUtc,
    required this.title,
    required this.body,
    required this.payload,
  }) : triggerUtc = triggerUtc.toUtc();
}

/// Pure-domain notification planner for Stage N4: Daily Rhythm Notification
/// Integration.
///
/// Invariants:
/// - Zero Flutter widget, Drift SQLite, or plugin imports.
/// - Consumes existing [DailyRhythmEngine] / [DailyRhythmDayStatuses] completion
///   and 15-qualifying-day freeze evaluation rules as the single source of truth.
/// - Never infers completion from a partially completed checklist (`partial` and
///   `untouched` remain eligible; only `qualifies == true` / `complete` suppresses).
/// - Never schedules more than one consolidated reminder per eligible day.
/// - Never generates catch-up notifications for past reminder times.
/// - Uses short, general, lock-screen-safe copy without exposing checklist items
///   or duplicating individual Tasks or 20:00 Finance close reminders.
class DailyRhythmNotificationEngine {
  const DailyRhythmNotificationEngine._();

  static const String reminderKeyPrefix = 'daily-rhythm-';
  static const String legacyReminderKey = 'daily-rhythm';
  static const String reminderPayload = 'daily_rhythm';

  /// Bounded rolling window of upcoming Daily Rhythm reminders (today + up to
  /// 6 future civil days in `Africa/Addis_Ababa`) so tomorrow's reminder stays
  /// armed across midnight while Daywell remains closed without mutating or
  /// claiming completion status for unstarted future days.
  static const int dailyReminderWindowCount = 7;

  static const String defaultTitle = 'Daily Rhythm';
  static const String defaultBody = 'Your Daily Rhythm needs attention.';

  static String reminderKeyForDate(CalendarDate date) =>
      NotificationPolicyEngine.stableNotificationKey(
        NotificationCategory.dailyRhythm,
        date.toIsoString(),
      );

  static bool isReminderKey(String key) =>
      key == legacyReminderKey || key.startsWith(reminderKeyPrefix);

  static bool isReminderPayload(String? payload) {
    if (payload == null) return false;
    final trimmed = payload.trim().toLowerCase();
    return trimmed == reminderPayload ||
        trimmed.startsWith('$reminderPayload:');
  }

  /// Resolves the configured `(hour, minute)` in `Africa/Addis_Ababa`, falling
  /// back to the canonical `08:00` default when invalid.
  static DayTimeOfDay resolveReminderTime(
    NotificationPreferences preferences,
  ) {
    final normalized = NotificationPreferences.normalizeHhMm(
      preferences.dailyRhythmReminderTime,
      NotificationPreferences.defaultDailyRhythmReminderTime,
    );
    return DayTimeOfDay.tryParse(normalized) ??
        const DayTimeOfDay(hour: 8, minute: 0);
  }

  /// Evaluates whether [evaluatedDay] is eligible for a Daily Rhythm reminder
  /// relative to Ethiopia civil [today], strictly using existing Daily Rhythm
  /// statuses and completion rules.
  ///
  /// - Past days (`date < today`) are locked/ineligible (`freezeProtected`,
  ///   `completed`, `missed`, or `pastDay`).
  /// - Future days (`date > today`) are ineligible (`futureDay`).
  /// - Today with status `freeze_protected` is ineligible (`freezeProtected`).
  /// - Today with `qualifies == true` or status `complete` (all 3 responsibilities
  ///   complete: Faith [Bible study + Prayer], Tasks review confirmed, Finance
  ///   closed) is ineligible (`completed`).
  /// - Today with status `untouched` or `partial` (including when yesterday holds
  ///   a provisional streak freeze that today must finalize) is `eligible`.
  static DailyRhythmReminderEligibilityReason evaluateDayEligibility({
    required DailyRhythmEvaluatedDay evaluatedDay,
    required CalendarDate today,
  }) {
    final dayDate = CalendarDate.tryParse(evaluatedDay.dateIso);
    if (dayDate == null) {
      return DailyRhythmReminderEligibilityReason.pastDay;
    }
    if (dayDate.isBefore(today)) {
      if (evaluatedDay.status == DailyRhythmDayStatuses.freezeProtected) {
        return DailyRhythmReminderEligibilityReason.freezeProtected;
      }
      if (evaluatedDay.qualifies ||
          evaluatedDay.status == DailyRhythmDayStatuses.complete) {
        return DailyRhythmReminderEligibilityReason.completed;
      }
      if (evaluatedDay.status == DailyRhythmDayStatuses.missed) {
        return DailyRhythmReminderEligibilityReason.missed;
      }
      return DailyRhythmReminderEligibilityReason.pastDay;
    }
    if (dayDate.isAfter(today)) {
      return DailyRhythmReminderEligibilityReason.futureDay;
    }
    if (evaluatedDay.status == DailyRhythmDayStatuses.freezeProtected) {
      return DailyRhythmReminderEligibilityReason.freezeProtected;
    }
    if (evaluatedDay.qualifies ||
        evaluatedDay.status == DailyRhythmDayStatuses.complete) {
      return DailyRhythmReminderEligibilityReason.completed;
    }
    if (evaluatedDay.status == DailyRhythmDayStatuses.missed) {
      return DailyRhythmReminderEligibilityReason.missed;
    }
    return DailyRhythmReminderEligibilityReason.eligible;
  }

  /// Builds the single consolidated reminder spec for the current eligible
  /// Ethiopia civil day (`today`), or returns `null` when today is complete,
  /// frozen/ineligible, or the configured reminder time has already passed.
  static DailyRhythmReminderSpec? buildTodayReminderSpec({
    required NotificationPreferences preferences,
    required Iterable<DailyRhythmDayEntity> records,
    required DateTime nowUtc,
  }) {
    final effectiveNow = nowUtc.toUtc();
    final today = CalendarDate.fromUtcInstantInEthiopia(effectiveNow);
    final summary = DailyRhythmEngine.evaluateTimeline(
      records,
      today: today,
    );
    return buildTodayReminderSpecFromSummary(
      preferences: preferences,
      timelineSummary: summary,
      nowUtc: effectiveNow,
    );
  }

  /// Variant accepting a pre-evaluated [DailyRhythmTimelineSummary]. If the
  /// summary was evaluated for a different civil day than `nowUtc`, re-evaluates
  /// cleanly for the current Ethiopia civil date so date transitions are exact.
  static DailyRhythmReminderSpec? buildTodayReminderSpecFromSummary({
    required NotificationPreferences preferences,
    required DailyRhythmTimelineSummary timelineSummary,
    required DateTime nowUtc,
  }) {
    final effectiveNow = nowUtc.toUtc();
    final today = CalendarDate.fromUtcInstantInEthiopia(effectiveNow);
    final todayIso = today.toIsoString();

    final effectiveSummary = timelineSummary.todayIso == todayIso
        ? timelineSummary
        : DailyRhythmEngine.evaluateTimeline(
            timelineSummary.days.map((d) => d.record),
            today: today,
          );

    final evaluatedToday = effectiveSummary.byDate[todayIso];
    if (evaluatedToday == null) return null;

    final eligibility = evaluateDayEligibility(
      evaluatedDay: evaluatedToday,
      today: today,
    );
    if (eligibility != DailyRhythmReminderEligibilityReason.eligible) {
      return null;
    }

    final tod = resolveReminderTime(preferences);
    final triggerUtc = LocalDateTime(
      date: today,
      hour: tod.hour,
      minute: tod.minute,
    ).toUtcInstant();

    // Never schedule catch-up alerts for reminder times at or before now.
    if (!triggerUtc.isAfter(effectiveNow)) {
      return null;
    }

    return DailyRhythmReminderSpec(
      date: today,
      notificationKey: reminderKeyForDate(today),
      triggerUtc: triggerUtc,
      title: defaultTitle,
      body: defaultBody,
      payload: reminderPayload,
    );
  }

  /// Builds up to [windowDays] strictly future Daily Rhythm reminder specs
  /// starting from Ethiopia civil `today`:
  ///
  /// - `offset == 0` (**today**): strictly gated by [evaluateDayEligibility]
  ///   from [DailyRhythmEngine.evaluateTimeline]. Only `untouched` and
  ///   `partial` qualify; `complete`, `freeze_protected`, and `missed` are
  ///   skipped so completing today cancels today's alarm immediately.
  /// - `offset >= 1` (**future days**): because Daily Rhythm completion is
  ///   strictly current-day-only, upcoming dates are pre-armed at the user's
  ///   configured time (`08:00` default, `Africa/Addis_Ababa`) without writing
  ///   records or claiming future completion status.
  /// - Any trigger `<= nowUtc` is skipped (never produces catch-up floods).
  static List<DailyRhythmReminderSpec> buildDailyReminderSpecs({
    required NotificationPreferences preferences,
    required Iterable<DailyRhythmDayEntity> records,
    required DateTime nowUtc,
    int windowDays = dailyReminderWindowCount,
  }) {
    final effectiveNow = nowUtc.toUtc();
    final today = CalendarDate.fromUtcInstantInEthiopia(effectiveNow);
    final summary = DailyRhythmEngine.evaluateTimeline(
      records,
      today: today,
    );
    return buildDailyReminderSpecsFromSummary(
      preferences: preferences,
      timelineSummary: summary,
      nowUtc: effectiveNow,
      windowDays: windowDays,
    );
  }

  /// Pre-evaluated summary variant of [buildDailyReminderSpecs]. Re-evaluates
  /// cleanly if [timelineSummary] was built for a different civil date.
  static List<DailyRhythmReminderSpec> buildDailyReminderSpecsFromSummary({
    required NotificationPreferences preferences,
    required DailyRhythmTimelineSummary timelineSummary,
    required DateTime nowUtc,
    int windowDays = dailyReminderWindowCount,
  }) {
    final effectiveNow = nowUtc.toUtc();
    final today = CalendarDate.fromUtcInstantInEthiopia(effectiveNow);
    final todayIso = today.toIsoString();
    final clampedWindow = windowDays.clamp(1, 30);
    final tod = resolveReminderTime(preferences);

    final effectiveSummary = timelineSummary.todayIso == todayIso
        ? timelineSummary
        : DailyRhythmEngine.evaluateTimeline(
            timelineSummary.days.map((d) => d.record),
            today: today,
          );

    final specs = <DailyRhythmReminderSpec>[];
    for (var offset = 0; offset < clampedWindow; offset++) {
      final date = today.addDays(offset);
      if (offset == 0) {
        final evaluatedToday = effectiveSummary.byDate[todayIso];
        if (evaluatedToday == null) continue;
        final eligibility = evaluateDayEligibility(
          evaluatedDay: evaluatedToday,
          today: today,
        );
        if (eligibility != DailyRhythmReminderEligibilityReason.eligible) {
          continue;
        }
      }
      final triggerUtc = LocalDateTime(
        date: date,
        hour: tod.hour,
        minute: tod.minute,
      ).toUtcInstant();
      if (!triggerUtc.isAfter(effectiveNow)) {
        continue;
      }
      specs.add(
        DailyRhythmReminderSpec(
          date: date,
          notificationKey: reminderKeyForDate(date),
          triggerUtc: triggerUtc,
          title: defaultTitle,
          body: defaultBody,
          payload: reminderPayload,
        ),
      );
    }
    return List<DailyRhythmReminderSpec>.unmodifiable(specs);
  }
}
