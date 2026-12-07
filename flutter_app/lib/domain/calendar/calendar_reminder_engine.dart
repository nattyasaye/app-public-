import '../../core/date/shared_date.dart';
import 'calendar_models.dart';

/// Permission state surfaced for Calendar event notification scheduling.
enum CalendarNotificationPermissionStatus {
  unknown,
  granted,
  denied,
}

/// Immutable schedule signature used to detect whether an already-armed
/// Calendar notification needs cancelling and rescheduling.
class CalendarReminderScheduleSignature {
  final DateTime triggerUtc;
  final String title;
  final String body;
  final String payload;

  CalendarReminderScheduleSignature({
    required DateTime triggerUtc,
    required this.title,
    required this.body,
    required this.payload,
  }) : triggerUtc = triggerUtc.toUtc();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CalendarReminderScheduleSignature &&
          triggerUtc == other.triggerUtc &&
          title == other.title &&
          body == other.body &&
          payload == other.payload);

  @override
  int get hashCode => Object.hash(triggerUtc, title, body, payload);
}

/// Concrete notification specification resolved for one eligible future
/// Calendar event.
class CalendarEventReminderSpec {
  final String eventId;
  final String notificationKey;
  final DateTime triggerUtc;
  final String title;
  final String body;
  final String payload;
  final bool usesMorningDefault;

  CalendarEventReminderSpec({
    required this.eventId,
    required this.notificationKey,
    required DateTime triggerUtc,
    required this.title,
    required this.body,
    required this.payload,
    required this.usesMorningDefault,
  }) : triggerUtc = triggerUtc.toUtc();

  CalendarReminderScheduleSignature get signature =>
      CalendarReminderScheduleSignature(
        triggerUtc: triggerUtc,
        title: title,
        body: body,
        payload: payload,
      );
}

/// Diff plan produced by [CalendarReminderEngine.planReconciliation].
class CalendarReminderReconciliationPlan {
  /// Keys to cancel prior to scheduling (removed, disabled, expired, or
  /// modified schedules whose previous notification must be replaced).
  final List<String> keysToCancel;

  /// New or updated future notifications to schedule.
  final List<CalendarEventReminderSpec> specsToSchedule;

  const CalendarReminderReconciliationPlan({
    required this.keysToCancel,
    required this.specsToSchedule,
  });

  bool get isNoOp => keysToCancel.isEmpty && specsToSchedule.isEmpty;
}

/// Pure-domain local notification planning engine for Calendar events.
///
/// Rules:
/// - Zero Flutter widget, Drift SQLite, or plugin imports.
/// - Deterministic disjoint notification key: `'cal-evt-<eventId>'`.
/// - Timed events use `(startDate, startTime)` in `Africa/Addis_Ababa` (`UTC+3`).
/// - All-day events (or timed events missing a valid `startTime`) default to a
///   consistent local morning time (`09:00` EAT / `06:00` UTC), never midnight.
/// - Multi-day events schedule a single reminder anchored to `startDate`.
/// - Triggers at or before `nowUtc` are skipped (`null`) so past events never
///   fire an unexpected immediate notification.
class CalendarReminderEngine {
  static const String calendarReminderChannelId = 'calendar_reminders_channel';
  static const int defaultAllDayReminderHour = 9;
  static const int defaultAllDayReminderMinute = 0;

  static String notificationKey(String eventId) => 'cal-evt-$eventId';

  static String payloadForEvent(String eventId) => 'calendar:$eventId';

  static String formatNotificationDateSpan(CalendarEventEntity event) {
    final start = event.startDate;
    final end = event.endDate ?? start;
    if (!event.isMultiDay) {
      return SharedDateFormatter.formatDual(start, useAmharic: false);
    }
    final sMonth = start.gregorianShortMonthName;
    final eMonth = end.gregorianShortMonthName;
    final spanDays = event.spanInDays;
    if (start.year == end.year && start.month == end.month) {
      return '$sMonth ${start.day} – ${end.day} ($spanDays days)';
    }
    if (start.year == end.year) {
      return '$sMonth ${start.day} – $eMonth ${end.day} ($spanDays days)';
    }
    return '$sMonth ${start.day}, ${start.year} – '
        '$eMonth ${end.day}, ${end.year} ($spanDays days)';
  }

  /// Resolves the next occurrence [CalendarDate] for [event] at [nowUtc] in
  /// `Africa/Addis_Ababa` (`UTC+3`) when [event] recurs (`daily`, `weekly`,
  /// `monthly`, `yearly`), or `event.startDate` for single/multi-day events.
  static CalendarDate? nextOccurrenceDateForEvent(
    CalendarEventEntity event, {
    DateTime? nowUtc,
  }) {
    final effectiveNow = (nowUtc ?? EthiopiaClock.nowUtc()).toUtc();
    final parsedTime =
        event.isAllDay ? null : DayTimeOfDay.tryParse(event.startTime);
    final hour = parsedTime?.hour ?? defaultAllDayReminderHour;
    final minute = parsedTime?.minute ?? defaultAllDayReminderMinute;

    final baseDate = event.startDate;
    final baseTrigger = LocalDateTime(
      date: baseDate,
      hour: hour,
      minute: minute,
    ).toUtcInstant();
    final recurrence = event.recurrence?.trim().toLowerCase();

    if (recurrence == null || recurrence.isEmpty || recurrence == 'none') {
      return baseDate;
    }

    if (baseTrigger.isAfter(effectiveNow)) {
      return baseDate;
    }

    final nowEthDate = CalendarDate.fromUtcInstantInEthiopia(effectiveNow);
    switch (recurrence) {
      case 'daily':
        final deltaDays = (nowEthDate.jdn - baseDate.jdn).clamp(0, 1000000);
        var candidateDate = baseDate.addDays(deltaDays);
        var candidateTrigger = LocalDateTime(
          date: candidateDate,
          hour: hour,
          minute: minute,
        ).toUtcInstant();
        if (!candidateTrigger.isAfter(effectiveNow)) {
          candidateDate = candidateDate.addDays(1);
        }
        return candidateDate;
      case 'weekly':
        final weeks = ((nowEthDate.jdn - baseDate.jdn) ~/ 7).clamp(0, 200000);
        var candidateDate = baseDate.addDays(weeks * 7);
        var candidateTrigger = LocalDateTime(
          date: candidateDate,
          hour: hour,
          minute: minute,
        ).toUtcInstant();
        if (!candidateTrigger.isAfter(effectiveNow)) {
          candidateDate = candidateDate.addDays(7);
        }
        return candidateDate;
      case 'monthly':
        var months = ((nowEthDate.year - baseDate.year) * 12) +
            (nowEthDate.month - baseDate.month);
        if (months < 0) months = 0;
        var candidateDate = _addGregorianMonthsClamped(baseDate, months);
        var candidateTrigger = LocalDateTime(
          date: candidateDate,
          hour: hour,
          minute: minute,
        ).toUtcInstant();
        if (!candidateTrigger.isAfter(effectiveNow)) {
          candidateDate = _addGregorianMonthsClamped(baseDate, months + 1);
        }
        return candidateDate;
      case 'yearly':
        var years = nowEthDate.year - baseDate.year;
        if (years < 0) years = 0;
        var candidateDate = _addGregorianYearsClamped(baseDate, years);
        var candidateTrigger = LocalDateTime(
          date: candidateDate,
          hour: hour,
          minute: minute,
        ).toUtcInstant();
        if (!candidateTrigger.isAfter(effectiveNow)) {
          candidateDate = _addGregorianYearsClamped(baseDate, years + 1);
        }
        return candidateDate;
      default:
        return baseDate;
    }
  }

  static CalendarDate _addGregorianMonthsClamped(
    CalendarDate base,
    int monthsToAdd,
  ) {
    final zeroBasedMonth = (base.month - 1) + monthsToAdd;
    final targetYear = base.year + (zeroBasedMonth ~/ 12);
    final targetMonth = (zeroBasedMonth % 12) + 1;
    final maxDay = CalendarEngine.daysInGregorianMonth(targetYear, targetMonth);
    final targetDay = base.day <= maxDay ? base.day : maxDay;
    return CalendarDate(year: targetYear, month: targetMonth, day: targetDay);
  }

  static CalendarDate _addGregorianYearsClamped(
    CalendarDate base,
    int yearsToAdd,
  ) {
    final targetYear = base.year + yearsToAdd;
    final maxDay = CalendarEngine.daysInGregorianMonth(targetYear, base.month);
    final targetDay = base.day <= maxDay ? base.day : maxDay;
    return CalendarDate(year: targetYear, month: base.month, day: targetDay);
  }

  /// Resolves the UTC trigger instant for [event] under `Africa/Addis_Ababa`
  /// (`UTC+3`), or `null` when `hasReminder` is `false`.
  static DateTime? resolveTriggerUtc(
    CalendarEventEntity event, {
    DateTime? nowUtc,
  }) {
    if (!event.hasReminder) return null;
    final occurrenceDate = nowUtc != null
        ? (nextOccurrenceDateForEvent(event, nowUtc: nowUtc) ?? event.startDate)
        : event.startDate;
    final DayTimeOfDay? parsedTime =
        event.isAllDay ? null : DayTimeOfDay.tryParse(event.startTime);
    final hour = parsedTime?.hour ?? defaultAllDayReminderHour;
    final minute = parsedTime?.minute ?? defaultAllDayReminderMinute;

    return LocalDateTime(
      date: occurrenceDate,
      hour: hour,
      minute: minute,
    ).toUtcInstant();
  }

  /// Returns whether [event] falls back to the 9:00 AM EAT morning time.
  static bool usesMorningDefault(CalendarEventEntity event) {
    return event.isAllDay || DayTimeOfDay.tryParse(event.startTime) == null;
  }

  /// Computes a schedulable future [CalendarEventReminderSpec], returning `null`
  /// when reminders are disabled or the resolved trigger has already passed.
  static CalendarEventReminderSpec? buildScheduleSpec(
    CalendarEventEntity event, {
    DateTime? nowUtc,
  }) {
    final effectiveNow = (nowUtc ?? EthiopiaClock.nowUtc()).toUtc();
    final triggerUtc = resolveTriggerUtc(event, nowUtc: effectiveNow);
    if (triggerUtc == null) return null;

    if (!triggerUtc.isAfter(effectiveNow)) {
      return null;
    }

    final trimmedTitle = event.title.trim();
    final title = trimmedTitle.isEmpty ? 'Calendar Event' : trimmedTitle;
    final parsedTime =
        event.isAllDay ? null : DayTimeOfDay.tryParse(event.startTime);
    final morningFallback = parsedTime == null;
    final timeLabel = morningFallback
        ? 'All day · 9:00 AM EAT reminder'
        : '${parsedTime.toDisplay12Hour()} EAT';
    final dateLabel = formatNotificationDateSpan(event);
    final locationText = event.location?.trim();
    final locationPart = (locationText != null && locationText.isNotEmpty)
        ? ' · $locationText'
        : '';

    return CalendarEventReminderSpec(
      eventId: event.id,
      notificationKey: notificationKey(event.id),
      triggerUtc: triggerUtc,
      title: title,
      body: '$timeLabel · $dateLabel$locationPart',
      payload: payloadForEvent(event.id),
      usesMorningDefault: morningFallback,
    );
  }

  /// Plans minimal cancel + schedule operations comparing [events] against
  /// [trackedSchedules] at [nowUtc].
  static CalendarReminderReconciliationPlan planReconciliation({
    required Iterable<CalendarEventEntity> events,
    required Map<String, CalendarReminderScheduleSignature> trackedSchedules,
    DateTime? nowUtc,
  }) {
    final effectiveNow = (nowUtc ?? EthiopiaClock.nowUtc()).toUtc();
    final desiredByKey = <String, CalendarEventReminderSpec>{};
    for (final event in events) {
      final spec = buildScheduleSpec(event, nowUtc: effectiveNow);
      if (spec != null) {
        desiredByKey[spec.notificationKey] = spec;
      }
    }

    final keysToCancel = <String>[];
    for (final existingKey in trackedSchedules.keys) {
      if (!desiredByKey.containsKey(existingKey)) {
        keysToCancel.add(existingKey);
      }
    }

    final specsToSchedule = <CalendarEventReminderSpec>[];
    for (final entry in desiredByKey.entries) {
      final existingSig = trackedSchedules[entry.key];
      if (existingSig == null) {
        specsToSchedule.add(entry.value);
      } else if (existingSig != entry.value.signature) {
        keysToCancel.add(entry.key);
        specsToSchedule.add(entry.value);
      }
    }

    return CalendarReminderReconciliationPlan(
      keysToCancel: List<String>.unmodifiable(keysToCancel),
      specsToSchedule: List<CalendarEventReminderSpec>.unmodifiable(
        specsToSchedule,
      ),
    );
  }
}
