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

  /// Bounded rolling OS-scheduling horizon per recurrence frequency so recurring
  /// events continue delivering while Daywell stays closed without exhausting
  /// Android AlarmManager quotas.
  static const int dailyRecurrenceWindowCount = 14;
  static const int weeklyRecurrenceWindowCount = 12;
  static const int monthlyRecurrenceWindowCount = 6;
  static const int yearlyRecurrenceWindowCount = 3;

  static int rollingWindowCountForRecurrence(String? recurrence) {
    switch (recurrence?.trim().toLowerCase()) {
      case 'daily':
        return dailyRecurrenceWindowCount;
      case 'weekly':
        return weeklyRecurrenceWindowCount;
      case 'monthly':
        return monthlyRecurrenceWindowCount;
      case 'yearly':
        return yearlyRecurrenceWindowCount;
      default:
        return 1;
    }
  }

  static bool isRecurringEvent(CalendarEventEntity event) {
    final normalized = event.recurrence?.trim().toLowerCase();
    return normalized == 'daily' ||
        normalized == 'weekly' ||
        normalized == 'monthly' ||
        normalized == 'yearly';
  }

  static String notificationKey(
    String eventId, {
    CalendarDate? occurrenceDate,
  }) {
    if (occurrenceDate == null) {
      return 'cal-evt-$eventId';
    }
    return 'cal-evt-$eventId-${occurrenceDate.toIsoString()}';
  }

  static String payloadForEvent(String eventId) => 'calendar:$eventId';

  static String formatNotificationDateSpan(CalendarEventEntity event) {
    return formatNotificationDateSpanForOccurrence(event, event.startDate);
  }

  static String formatNotificationDateSpanForOccurrence(
    CalendarEventEntity event,
    CalendarDate occurrenceStart,
  ) {
    final start = occurrenceStart;
    final end = event.isMultiDay
        ? start.addDays(event.spanInDays - 1)
        : start;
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
    if (!isRecurringEvent(event)) {
      return event.startDate;
    }
    final upcoming = upcomingOccurrenceDatesForEvent(
      event,
      nowUtc: effectiveNow,
      maxCount: 1,
    );
    return upcoming.isNotEmpty ? upcoming.first : event.startDate;
  }

  /// Resolves up to [maxCount] upcoming future occurrence dates (at or after
  /// [nowUtc] in `Africa/Addis_Ababa`, strictly greater than [nowUtc]) for
  /// [event], preserving month-end and leap-day clamping against the original
  /// `event.startDate`.
  static List<CalendarDate> upcomingOccurrenceDatesForEvent(
    CalendarEventEntity event, {
    DateTime? nowUtc,
    int? maxCount,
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

    if (!isRecurringEvent(event)) {
      return baseTrigger.isAfter(effectiveNow)
          ? <CalendarDate>[baseDate]
          : const <CalendarDate>[];
    }

    final limit =
        (maxCount ?? rollingWindowCountForRecurrence(recurrence)).clamp(1, 60);
    final nowEthDate = CalendarDate.fromUtcInstantInEthiopia(effectiveNow);
    final results = <CalendarDate>[];

    switch (recurrence) {
      case 'daily':
        var startIndex = baseTrigger.isAfter(effectiveNow)
            ? 0
            : (nowEthDate.jdn - baseDate.jdn).clamp(0, 1000000);
        var firstDate = baseDate.addDays(startIndex);
        if (!LocalDateTime(date: firstDate, hour: hour, minute: minute)
            .toUtcInstant()
            .isAfter(effectiveNow)) {
          startIndex += 1;
        }
        for (var i = 0; i < limit; i++) {
          results.add(baseDate.addDays(startIndex + i));
        }
        return List<CalendarDate>.unmodifiable(results);
      case 'weekly':
        var startIndex = baseTrigger.isAfter(effectiveNow)
            ? 0
            : ((nowEthDate.jdn - baseDate.jdn) ~/ 7).clamp(0, 200000);
        var firstDate = baseDate.addDays(startIndex * 7);
        if (!LocalDateTime(date: firstDate, hour: hour, minute: minute)
            .toUtcInstant()
            .isAfter(effectiveNow)) {
          startIndex += 1;
        }
        for (var i = 0; i < limit; i++) {
          results.add(baseDate.addDays((startIndex + i) * 7));
        }
        return List<CalendarDate>.unmodifiable(results);
      case 'monthly':
        var startIndex = 0;
        if (!baseTrigger.isAfter(effectiveNow)) {
          startIndex = ((nowEthDate.year - baseDate.year) * 12) +
              (nowEthDate.month - baseDate.month);
          if (startIndex < 0) startIndex = 0;
          final candidate = _addGregorianMonthsClamped(baseDate, startIndex);
          if (!LocalDateTime(date: candidate, hour: hour, minute: minute)
              .toUtcInstant()
              .isAfter(effectiveNow)) {
            startIndex += 1;
          }
        }
        for (var i = 0; i < limit; i++) {
          results.add(_addGregorianMonthsClamped(baseDate, startIndex + i));
        }
        return List<CalendarDate>.unmodifiable(results);
      case 'yearly':
        var startIndex = 0;
        if (!baseTrigger.isAfter(effectiveNow)) {
          startIndex = nowEthDate.year - baseDate.year;
          if (startIndex < 0) startIndex = 0;
          final candidate = _addGregorianYearsClamped(baseDate, startIndex);
          if (!LocalDateTime(date: candidate, hour: hour, minute: minute)
              .toUtcInstant()
              .isAfter(effectiveNow)) {
            startIndex += 1;
          }
        }
        for (var i = 0; i < limit; i++) {
          results.add(_addGregorianYearsClamped(baseDate, startIndex + i));
        }
        return List<CalendarDate>.unmodifiable(results);
      default:
        return baseTrigger.isAfter(effectiveNow)
            ? <CalendarDate>[baseDate]
            : const <CalendarDate>[];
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

  /// Computes the next schedulable future [CalendarEventReminderSpec], returning
  /// `null` when reminders are disabled or no future occurrence remains.
  static CalendarEventReminderSpec? buildScheduleSpec(
    CalendarEventEntity event, {
    DateTime? nowUtc,
  }) {
    final specs = buildScheduleSpecs(event, nowUtc: nowUtc, maxOccurrences: 1);
    return specs.isEmpty ? null : specs.first;
  }

  /// Computes a bounded rolling window of future [CalendarEventReminderSpec]
  /// entries for [event] (`1` for non-recurring events; `14` daily / `12` weekly
  /// / `6` monthly / `3` yearly for recurring events unless overridden by
  /// [maxOccurrences]).
  static List<CalendarEventReminderSpec> buildScheduleSpecs(
    CalendarEventEntity event, {
    DateTime? nowUtc,
    int? maxOccurrences,
  }) {
    if (!event.hasReminder) return const <CalendarEventReminderSpec>[];
    final effectiveNow = (nowUtc ?? EthiopiaClock.nowUtc()).toUtc();
    final recurring = isRecurringEvent(event);
    final occurrenceDates = upcomingOccurrenceDatesForEvent(
      event,
      nowUtc: effectiveNow,
      maxCount: maxOccurrences,
    );
    if (occurrenceDates.isEmpty) {
      return const <CalendarEventReminderSpec>[];
    }

    final trimmedTitle = event.title.trim();
    final title = trimmedTitle.isEmpty ? 'Calendar Event' : trimmedTitle;
    final parsedTime =
        event.isAllDay ? null : DayTimeOfDay.tryParse(event.startTime);
    final morningFallback = parsedTime == null;
    final hour = parsedTime?.hour ?? defaultAllDayReminderHour;
    final minute = parsedTime?.minute ?? defaultAllDayReminderMinute;
    final timeLabel = morningFallback
        ? 'All day · 9:00 AM EAT reminder'
        : '${parsedTime.toDisplay12Hour()} EAT';
    final locationText = event.location?.trim();
    final locationPart = (locationText != null && locationText.isNotEmpty)
        ? ' · $locationText'
        : '';

    final specs = <CalendarEventReminderSpec>[];
    for (final occDate in occurrenceDates) {
      final triggerUtc = LocalDateTime(
        date: occDate,
        hour: hour,
        minute: minute,
      ).toUtcInstant();
      if (!triggerUtc.isAfter(effectiveNow)) {
        continue;
      }
      final dateLabel = formatNotificationDateSpanForOccurrence(event, occDate);
      specs.add(
        CalendarEventReminderSpec(
          eventId: event.id,
          notificationKey: notificationKey(
            event.id,
            occurrenceDate: recurring ? occDate : null,
          ),
          triggerUtc: triggerUtc,
          title: title,
          body: '$timeLabel · $dateLabel$locationPart',
          payload: payloadForEvent(event.id),
          usesMorningDefault: morningFallback,
        ),
      );
    }

    return List<CalendarEventReminderSpec>.unmodifiable(specs);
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
      for (final spec in buildScheduleSpecs(event, nowUtc: effectiveNow)) {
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
