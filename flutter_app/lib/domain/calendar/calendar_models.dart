import '../../core/date/shared_date.dart';
import '../../core/shared_foundation_core.dart';

/// Pure domain model for a Daywell Calendar event.
///
/// Invariants:
/// - Zero dependencies on Flutter widgets or Drift SQLite implementation.
/// - Validated [dateIso] and optional [endDateIso] backed by [CalendarDate]
///   and [DateRange].
class CalendarEventEntity {
  static const Set<String> allowedRecurrences = {
    'none',
    'daily',
    'weekly',
    'monthly',
    'yearly',
  };

  final String id;
  final String title;
  final String dateIso; // Canonical YYYY-MM-DD
  final String? endDateIso; // Optional canonical YYYY-MM-DD for multi-day span
  final String? startTime; // HH:mm
  final String? endTime; // HH:mm
  final bool isAllDay;
  // Supported: 'work', 'personal', 'health', 'finance', 'holiday', 'family'.
  final String category;
  final String colorHex;
  final bool hasReminder;
  final String? notes;
  final String? location;
  final String? recurrence; // 'none', 'daily', 'weekly', 'monthly', 'yearly'
  final DateTime createdAt;
  final DateTime updatedAt;

  CalendarEventEntity({
    required this.id,
    required this.title,
    required String dateIso,
    String? endDateIso,
    String? startTime,
    String? endTime,
    this.isAllDay = false,
    this.category = SharedCalendarContracts.defaultCategory,
    this.colorHex = '#1B4D3E',
    this.hasReminder = false,
    String? notes,
    String? location,
    String? recurrence,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : dateIso = CalendarDate.parse(dateIso).toIsoString(),
        endDateIso = _validateEndDateIso(dateIso, endDateIso),
        startTime = _validateOptionalTime(startTime),
        endTime = _validateOptionalTime(endTime),
        notes = _normalizeOptionalNotes(notes),
        location = _normalizeOptionalLocation(location),
        recurrence = _validateOptionalRecurrence(recurrence),
        createdAt = (createdAt ?? EthiopiaClock.nowUtc()).toUtc(),
        updatedAt = (updatedAt ?? EthiopiaClock.nowUtc()).toUtc() {
    if (!isAllDay &&
        !isMultiDay &&
        this.startTime != null &&
        this.endTime != null) {
      final startTod = DayTimeOfDay.parse(this.startTime!);
      final endTod = DayTimeOfDay.parse(this.endTime!);
      if (endTod < startTod) {
        throw ArgumentError(
          'CalendarEventEntity endTime (${this.endTime}) cannot precede '
          'startTime (${this.startTime}) on the same day.',
        );
      }
    }
  }

  static String? _validateEndDateIso(String startIso, String? endIso) {
    if (endIso == null || endIso.trim().isEmpty) return null;
    final start = CalendarDate.parse(startIso);
    final end = CalendarDate.parse(endIso);
    if (end.isBefore(start)) {
      throw ArgumentError(
        'CalendarEventEntity endDateIso (${end.toIsoString()}) cannot precede '
        'dateIso (${start.toIsoString()}).',
      );
    }
    return end.toIsoString();
  }

  static String? _validateOptionalTime(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return DayTimeOfDay.parse(raw).toIsoString();
  }

  static String? _normalizeOptionalNotes(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static String? _normalizeOptionalLocation(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static String? _validateOptionalRecurrence(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final normalized = raw.trim().toLowerCase();
    if (!allowedRecurrences.contains(normalized)) {
      final allowedList = allowedRecurrences.join(', ');
      throw ArgumentError(
        'CalendarEventEntity recurrence "$raw" is not one of $allowedList.',
      );
    }
    return normalized;
  }

  CalendarDate get startDate => CalendarDate.parse(dateIso);

  CalendarDate? get endDate =>
      endDateIso != null ? CalendarDate.parse(endDateIso!) : null;

  DateRange get dateRange =>
      DateRange(start: startDate, end: endDate ?? startDate);

  EthiopianDate get ethiopianStartDate => startDate.toEthiopian();

  bool get isMultiDay => endDateIso != null && endDateIso != dateIso;

  int get spanInDays => dateRange.lengthInDays;

  bool get isRecurring => CalendarEventRecurrence.isRecurring(recurrence);

  /// Projects all occurrence date ranges of this event that overlap [range].
  ///
  /// Uses the existing Gregorian recurrence semantics (`daily`, `weekly`,
  /// `monthly`, `yearly`, fixed interval 1, unbounded forward from [dateIso])
  /// while preserving multi-day duration (`spanInDays`) and never mutating or
  /// duplicating this entity.
  List<DateRange> occurrenceRangesInRange(DateRange range) {
    return CalendarEventRecurrence.occurrenceRangesInRange(this, range);
  }

  /// Projects all distinct [CalendarEventOccurrence]s of this event that
  /// overlap [range], ordered chronologically by occurrence start date.
  List<CalendarEventOccurrence> occurrencesInRange(DateRange range) {
    return occurrenceRangesInRange(range)
        .map(
          (occRange) => CalendarEventOccurrence(
            event: this,
            startDate: occRange.start,
            endDate: occRange.end,
          ),
        )
        .toList(growable: false);
  }

  /// Projects all distinct [CalendarEventOccurrence]s of this event covering
  /// [day], preserving overlapping multi-day recurring occurrences.
  List<CalendarEventOccurrence> occurrencesOn(CalendarDate day) {
    return occurrencesInRange(DateRange.single(day));
  }

  /// Resolves one deterministic occurrence [DateRange] covering [day], or
  /// `null` when this event does not occur on [day].
  ///
  /// When overlapping multi-day recurrences both cover [day] (for example, a
  /// 3-day event repeating daily), this returns the latest occurrence starting
  /// on or before [day]. Callers that must preserve all legitimate overlapping
  /// occurrences should use [occurrencesOn] or [occurrencesInRange].
  DateRange? occurrenceRangeOn(CalendarDate day) {
    return CalendarEventRecurrence.occurrenceRangeOn(this, day);
  }

  /// Returns the latest occurrence start date strictly before [day], or `null`
  /// if no occurrence starts prior to [day].
  CalendarDate? latestOccurrenceStartBefore(CalendarDate day) {
    return CalendarEventRecurrence.latestOccurrenceStartBefore(this, day);
  }

  /// Returns the earliest occurrence start date strictly after [day], or
  /// `null` if no future occurrence exists within valid Gregorian bounds.
  CalendarDate? nextOccurrenceStartAfter(CalendarDate day) {
    return CalendarEventRecurrence.nextOccurrenceStartAfter(this, day);
  }

  bool occursOn(CalendarDate day) => occurrenceRangeOn(day) != null;

  CalendarEventEntity copyWith({
    String? title,
    String? dateIso,
    String? endDateIso,
    bool clearEndDate = false,
    String? startTime,
    bool clearStartTime = false,
    String? endTime,
    bool clearEndTime = false,
    bool? isAllDay,
    String? category,
    String? colorHex,
    bool? hasReminder,
    String? notes,
    bool clearNotes = false,
    String? location,
    bool clearLocation = false,
    String? recurrence,
    bool clearRecurrence = false,
    DateTime? updatedAt,
  }) {
    return CalendarEventEntity(
      id: id,
      title: title ?? this.title,
      dateIso: dateIso ?? this.dateIso,
      endDateIso: clearEndDate ? null : (endDateIso ?? this.endDateIso),
      startTime: clearStartTime ? null : (startTime ?? this.startTime),
      endTime: clearEndTime ? null : (endTime ?? this.endTime),
      isAllDay: isAllDay ?? this.isAllDay,
      category: category ?? this.category,
      colorHex: colorHex ?? this.colorHex,
      hasReminder: hasReminder ?? this.hasReminder,
      notes: clearNotes ? null : (notes ?? this.notes),
      location: clearLocation ? null : (location ?? this.location),
      recurrence: clearRecurrence ? null : (recurrence ?? this.recurrence),
      createdAt: createdAt,
      updatedAt: updatedAt ?? EthiopiaClock.nowUtc(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'dateIso': dateIso,
        'date': dateIso,
        'endDateIso': endDateIso,
        'endDate': endDateIso,
        'startTime': startTime,
        'endTime': endTime,
        'isAllDay': isAllDay,
        'category': category,
        'colorHex': colorHex,
        'hasReminder': hasReminder,
        'notes': notes,
        'location': location,
        'recurrence': recurrence,
        'createdAt': EthiopiaClock.toUtcIsoString(createdAt),
        'updatedAt': EthiopiaClock.toUtcIsoString(updatedAt),
      };

  factory CalendarEventEntity.fromJson(Map<String, dynamic> json) {
    final rawDate = (json['dateIso'] ?? json['date'])?.toString() ?? '';
    final date = SharedDateFormatter.parseFlexibleToCalendarDate(rawDate);
    final rawEnd = (json['endDateIso'] ?? json['endDate'])?.toString().trim();
    final parsedEndDate = rawEnd != null && rawEnd.isNotEmpty
        ? SharedDateFormatter.parseFlexibleToCalendarDate(rawEnd)
        : null;
    final parsedEndIso = parsedEndDate?.toIsoString();
    final notesValue = _normalizeOptionalNotes(json['notes'] as String?);
    final descValue = _normalizeOptionalNotes(json['description'] as String?);
    final rawNotes = notesValue ?? descValue;
    final rawCategory = json['category'] as String?;

    return CalendarEventEntity(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      dateIso: date.toIsoString(),
      endDateIso: parsedEndIso,
      startTime: json['startTime'] as String?,
      endTime: json['endTime'] as String?,
      isAllDay: (json['isAllDay'] as bool?) ?? false,
      category: rawCategory ?? SharedCalendarContracts.defaultCategory,
      colorHex: (json['colorHex'] as String?) ?? '#1B4D3E',
      hasReminder: (json['hasReminder'] as bool?) ?? false,
      notes: rawNotes,
      location: json['location'] as String?,
      recurrence: json['recurrence'] as String?,
      createdAt:
          EthiopiaClock.tryParseInstantUtc(json['createdAt']?.toString()),
      updatedAt:
          EthiopiaClock.tryParseInstantUtc(json['updatedAt']?.toString()),
    );
  }
}

/// Canonical pure-domain Gregorian recurrence projection helpers shared by
/// Calendar views and `CalendarReminderEngine`.
///
/// Semantics mirror the existing stored model and reminder engine exactly:
/// - Frequencies: `daily`, `weekly`, `monthly`, `yearly` (fixed interval `1`).
/// - Calendar basis: proleptic Gregorian (`CalendarEngine`).
/// - Starts at `event.startDate`, unbounded forward, never before `startDate`.
/// - Month-end and Feb 29 dates clamp against the original `event.startDate`.
/// - Multi-day events preserve `event.spanInDays` on every occurrence.
class CalendarEventRecurrence {
  const CalendarEventRecurrence._();

  static final int _minGregorianJdn = CalendarEngine.gregorianToJdn(1, 1, 1);
  static final int _maxGregorianJdn =
      CalendarEngine.gregorianToJdn(9999, 12, 31);

  static String? normalize(String? recurrence) {
    final normalized = recurrence?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty || normalized == 'none') {
      return null;
    }
    if (normalized == 'daily' ||
        normalized == 'weekly' ||
        normalized == 'monthly' ||
        normalized == 'yearly') {
      return normalized;
    }
    return null;
  }

  static bool isRecurring(String? recurrence) => normalize(recurrence) != null;

  /// Adds [monthsToAdd] Gregorian months to [base], clamping day-of-month
  /// against [base.day] for shorter target months (e.g. Jan 31 -> Feb 28 ->
  /// Mar 31). Throws [ArgumentError] if the resolved year leaves `1..9999`.
  static CalendarDate addGregorianMonthsClamped(
    CalendarDate base,
    int monthsToAdd,
  ) {
    final clamped = addGregorianMonthsClampedOrNull(base, monthsToAdd);
    if (clamped == null) {
      throw ArgumentError(
        'Gregorian month offset $monthsToAdd from ${base.toIsoString()} '
        'leaves supported range 0001..9999.',
      );
    }
    return clamped;
  }

  /// Null-safe variant of [addGregorianMonthsClamped] returning `null` if the
  /// target year falls outside `1..9999`.
  static CalendarDate? addGregorianMonthsClampedOrNull(
    CalendarDate base,
    int monthsToAdd,
  ) {
    final zeroBasedMonth = (base.month - 1) + monthsToAdd;
    final targetYear = base.year + (zeroBasedMonth ~/ 12);
    if (targetYear < 1 || targetYear > 9999) return null;
    final targetMonth = (zeroBasedMonth % 12) + 1;
    final maxDay = CalendarEngine.daysInGregorianMonth(targetYear, targetMonth);
    final targetDay = base.day <= maxDay ? base.day : maxDay;
    return CalendarDate(year: targetYear, month: targetMonth, day: targetDay);
  }

  /// Adds [yearsToAdd] Gregorian years to [base], clamping Feb 29 to Feb 28 in
  /// non-leap years while preserving Feb 29 in leap years. Throws
  /// [ArgumentError] if the resolved year leaves `1..9999`.
  static CalendarDate addGregorianYearsClamped(
    CalendarDate base,
    int yearsToAdd,
  ) {
    final clamped = addGregorianYearsClampedOrNull(base, yearsToAdd);
    if (clamped == null) {
      throw ArgumentError(
        'Gregorian year offset $yearsToAdd from ${base.toIsoString()} '
        'leaves supported range 0001..9999.',
      );
    }
    return clamped;
  }

  /// Null-safe variant of [addGregorianYearsClamped] returning `null` if the
  /// target year falls outside `1..9999`.
  static CalendarDate? addGregorianYearsClampedOrNull(
    CalendarDate base,
    int yearsToAdd,
  ) {
    final targetYear = base.year + yearsToAdd;
    if (targetYear < 1 || targetYear > 9999) return null;
    final maxDay = CalendarEngine.daysInGregorianMonth(targetYear, base.month);
    final targetDay = base.day <= maxDay ? base.day : maxDay;
    return CalendarDate(year: targetYear, month: base.month, day: targetDay);
  }

  /// Returns every occurrence [DateRange] of [event] overlapping [range], in
  /// chronological order by occurrence start date.
  static List<DateRange> occurrenceRangesInRange(
    CalendarEventEntity event,
    DateRange range,
  ) {
    final anchorStart = event.startDate;
    if (anchorStart.isAfter(range.end)) {
      return const <DateRange>[];
    }

    final frequency = normalize(event.recurrence);
    if (frequency == null) {
      return event.dateRange.overlaps(range)
          ? <DateRange>[event.dateRange]
          : const <DateRange>[];
    }

    final spanOffset = event.spanInDays - 1;
    final earliestJdn = range.start.jdn - spanOffset;
    final clampedEarliestJdn =
        earliestJdn < _minGregorianJdn ? _minGregorianJdn : earliestJdn;
    final earliestPossibleStart = CalendarDate.fromJdn(clampedEarliestJdn);
    final searchStart = earliestPossibleStart.isBefore(anchorStart)
        ? anchorStart
        : earliestPossibleStart;

    final results = <DateRange>[];

    void addIfValid(CalendarDate occStart) {
      final endJdn = occStart.jdn + spanOffset;
      if (endJdn > _maxGregorianJdn) return;
      final occEnd =
          spanOffset == 0 ? occStart : CalendarDate.fromJdn(endJdn);
      if (occEnd.isBefore(range.start)) return;
      results.add(DateRange(start: occStart, end: occEnd));
    }

    switch (frequency) {
      case 'daily':
        var startJdn = searchStart.jdn;
        while (startJdn <= range.end.jdn && startJdn <= _maxGregorianJdn) {
          final endJdn = startJdn + spanOffset;
          if (endJdn > _maxGregorianJdn) break;
          final occStart = CalendarDate.fromJdn(startJdn);
          final occEnd =
              spanOffset == 0 ? occStart : CalendarDate.fromJdn(endJdn);
          if (!occEnd.isBefore(range.start)) {
            results.add(DateRange(start: occStart, end: occEnd));
          }
          startJdn += 1;
        }
        break;
      case 'weekly':
        var index = (searchStart.jdn - anchorStart.jdn) ~/ 7;
        while (true) {
          final startJdn = anchorStart.jdn + (index * 7);
          if (startJdn > range.end.jdn || startJdn > _maxGregorianJdn) break;
          if (startJdn >= earliestPossibleStart.jdn) {
            final endJdn = startJdn + spanOffset;
            if (endJdn > _maxGregorianJdn) break;
            final occStart = CalendarDate.fromJdn(startJdn);
            final occEnd =
                spanOffset == 0 ? occStart : CalendarDate.fromJdn(endJdn);
            results.add(DateRange(start: occStart, end: occEnd));
          }
          index += 1;
        }
        break;
      case 'monthly':
        var index = ((searchStart.year - anchorStart.year) * 12) +
            (searchStart.month - anchorStart.month);
        if (index < 0) index = 0;
        while (true) {
          final occStart = addGregorianMonthsClampedOrNull(anchorStart, index);
          if (occStart == null || occStart.isAfter(range.end)) break;
          if (!occStart.isBefore(earliestPossibleStart)) {
            addIfValid(occStart);
          }
          index += 1;
        }
        break;
      case 'yearly':
        var index = searchStart.year - anchorStart.year;
        if (index < 0) index = 0;
        while (true) {
          final occStart = addGregorianYearsClampedOrNull(anchorStart, index);
          if (occStart == null || occStart.isAfter(range.end)) break;
          if (!occStart.isBefore(earliestPossibleStart)) {
            addIfValid(occStart);
          }
          index += 1;
        }
        break;
    }

    return List<DateRange>.unmodifiable(results);
  }

  /// Resolves one deterministic occurrence [DateRange] of [event] covering
  /// [day], or `null`.
  ///
  /// When overlapping multi-day recurrences both cover [day], returns the
  /// latest occurrence starting on or before [day]. Callers that must
  /// preserve all overlapping occurrences should use [occurrenceRangesInRange]
  /// with `DateRange.single(day)` (or [CalendarEventEntity.occurrencesOn]).
  static DateRange? occurrenceRangeOn(
    CalendarEventEntity event,
    CalendarDate day,
  ) {
    final anchorStart = event.startDate;
    if (day.isBefore(anchorStart)) return null;

    final frequency = normalize(event.recurrence);
    if (frequency == null) {
      return event.dateRange.contains(day) ? event.dateRange : null;
    }

    final spanOffset = event.spanInDays - 1;
    if (frequency == 'daily') {
      final endJdn = day.jdn + spanOffset;
      if (endJdn > _maxGregorianJdn) return null;
      return DateRange(
        start: day,
        end: spanOffset == 0 ? day : CalendarDate.fromJdn(endJdn),
      );
    }

    final matches = occurrenceRangesInRange(event, DateRange.single(day));
    return matches.isEmpty ? null : matches.last;
  }

  /// Returns the latest occurrence start date of [event] strictly before
  /// [day], or `null` when no occurrence starts before [day].
  static CalendarDate? latestOccurrenceStartBefore(
    CalendarEventEntity event,
    CalendarDate day,
  ) {
    final anchorStart = event.startDate;
    if (!anchorStart.isBefore(day)) return null;

    final frequency = normalize(event.recurrence);
    if (frequency == null) {
      return anchorStart;
    }

    switch (frequency) {
      case 'daily':
        return day.subtractDays(1);
      case 'weekly':
        final index = (day.jdn - 1 - anchorStart.jdn) ~/ 7;
        return anchorStart.addDays(index * 7);
      case 'monthly':
        var index = ((day.year - anchorStart.year) * 12) +
            (day.month - anchorStart.month);
        if (index < 0) return null;
        while (index >= 0) {
          final candidate = addGregorianMonthsClampedOrNull(anchorStart, index);
          if (candidate != null && candidate.isBefore(day)) {
            return candidate;
          }
          index -= 1;
        }
        return null;
      case 'yearly':
        var index = day.year - anchorStart.year;
        if (index < 0) return null;
        while (index >= 0) {
          final candidate = addGregorianYearsClampedOrNull(anchorStart, index);
          if (candidate != null && candidate.isBefore(day)) {
            return candidate;
          }
          index -= 1;
        }
        return null;
      default:
        return anchorStart;
    }
  }

  /// Returns the earliest occurrence start date of [event] strictly after
  /// [day], or `null` when none exists within supported Gregorian bounds.
  static CalendarDate? nextOccurrenceStartAfter(
    CalendarEventEntity event,
    CalendarDate day,
  ) {
    final anchorStart = event.startDate;
    if (anchorStart.isAfter(day)) return anchorStart;

    final frequency = normalize(event.recurrence);
    if (frequency == null) {
      return null;
    }

    switch (frequency) {
      case 'daily':
        final nextJdn = day.jdn + 1;
        if (nextJdn > _maxGregorianJdn) return null;
        return CalendarDate.fromJdn(nextJdn);
      case 'weekly':
        final index = ((day.jdn - anchorStart.jdn) ~/ 7) + 1;
        final nextJdn = anchorStart.jdn + (index * 7);
        if (nextJdn > _maxGregorianJdn) return null;
        return CalendarDate.fromJdn(nextJdn);
      case 'monthly':
        var index = ((day.year - anchorStart.year) * 12) +
            (day.month - anchorStart.month);
        if (index < 0) index = 0;
        while (true) {
          final candidate = addGregorianMonthsClampedOrNull(anchorStart, index);
          if (candidate == null) return null;
          if (candidate.isAfter(day)) return candidate;
          index += 1;
        }
      case 'yearly':
        var index = day.year - anchorStart.year;
        if (index < 0) index = 0;
        while (true) {
          final candidate = addGregorianYearsClampedOrNull(anchorStart, index);
          if (candidate == null) return null;
          if (candidate.isAfter(day)) return candidate;
          index += 1;
        }
      default:
        return null;
    }
  }
}

/// Lightweight, non-persisted projection of a single occurrence of a stored
/// [CalendarEventEntity].
///
/// Identity is `(originalEventId, occurrenceStartDate)` so overlapping
/// multi-day recurring occurrences stay distinct without duplicating or
/// mutating stored database records.
class CalendarEventOccurrence {
  final CalendarEventEntity event;
  final CalendarDate startDate;
  final CalendarDate endDate;

  const CalendarEventOccurrence({
    required this.event,
    required this.startDate,
    required this.endDate,
  });

  /// Canonical collision-free occurrence identity `(eventId, startDate)`.
  (String, CalendarDate) get identity => (event.id.trim(), startDate);

  /// Stable string identity key for widget keys and string sets.
  String get occurrenceKey => '${event.id.trim()}@${startDate.toIsoString()}';

  /// Occurrence span `[startDate, endDate]`.
  DateRange get range => DateRange(start: startDate, end: endDate);

  /// Inclusive span length in civil days.
  int get spanDays => range.lengthInDays;

  /// True when this occurrence starts on a different date than the stored
  /// series anchor (`event.startDate`).
  bool get isProjectedOccurrence => startDate != event.startDate;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CalendarEventOccurrence &&
        other.event.id.trim() == event.id.trim() &&
        other.startDate == startDate &&
        other.endDate == endDate;
  }

  @override
  int get hashCode => Object.hash(event.id.trim(), startDate, endDate);
}
