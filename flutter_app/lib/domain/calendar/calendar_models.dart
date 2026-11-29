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

  bool occursOn(CalendarDate day) => dateRange.contains(day);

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
