import '../../core/date/shared_date.dart';
import '../../domain/calendar/calendar_models.dart';
import '../../domain/calendar/calendar_reminder_engine.dart';

/// Display density modes for the Calendar Month view (Stage C2.2).
enum CalendarMonthDensityMode {
  compact,
  stacked,
  list;

  String get label => switch (this) {
        CalendarMonthDensityMode.compact => 'Compact',
        CalendarMonthDensityMode.stacked => 'Stacked',
        CalendarMonthDensityMode.list => 'List',
      };
}

/// Immutable state container for the Daywell Calendar module.
class CalendarModuleState {
  final List<CalendarEventEntity> events;
  final CalendarDate selectedCalendarDate;
  final CalendarSystem primaryCalendarSystem;
  final String viewMode; // 'month', 'week', 'day', 'agenda'
  final CalendarMonthDensityMode monthDensityMode;
  final int externalFocusNonce;
  final bool isLoading;
  final String? errorMessage;
  final CalendarNotificationPermissionStatus notificationPermissionStatus;
  final String? reminderNoticeMessage;

  CalendarModuleState({
    this.events = const [],
    CalendarDate? selectedCalendarDate,
    DateTime? selectedDate,
    this.primaryCalendarSystem = CalendarSystem.gregorian,
    this.viewMode = 'month',
    this.monthDensityMode = CalendarMonthDensityMode.compact,
    this.externalFocusNonce = 0,
    this.isLoading = false,
    this.errorMessage,
    this.notificationPermissionStatus =
        CalendarNotificationPermissionStatus.unknown,
    this.reminderNoticeMessage,
  }) : selectedCalendarDate = selectedCalendarDate ??
            (selectedDate != null
                ? (selectedDate.isUtc
                    ? CalendarDate.fromUtcInstantInEthiopia(selectedDate)
                    : CalendarDate.fromDateComponents(selectedDate))
                : CalendarDate.today());

  /// UTC-midnight carrier kept for existing callers expecting [DateTime].
  DateTime get selectedDate => selectedCalendarDate.toGregorianUtcMidnight();

  CalendarModuleState copyWith({
    List<CalendarEventEntity>? events,
    CalendarDate? selectedCalendarDate,
    DateTime? selectedDate,
    CalendarSystem? primaryCalendarSystem,
    String? viewMode,
    CalendarMonthDensityMode? monthDensityMode,
    int? externalFocusNonce,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
    CalendarNotificationPermissionStatus? notificationPermissionStatus,
    String? reminderNoticeMessage,
    bool clearReminderNotice = false,
  }) {
    final resolvedDate = selectedCalendarDate ??
        (selectedDate != null
            ? (selectedDate.isUtc
                ? CalendarDate.fromUtcInstantInEthiopia(selectedDate)
                : CalendarDate.fromDateComponents(selectedDate))
            : this.selectedCalendarDate);
    return CalendarModuleState(
      events: events ?? this.events,
      selectedCalendarDate: resolvedDate,
      primaryCalendarSystem:
          primaryCalendarSystem ?? this.primaryCalendarSystem,
      viewMode: viewMode ?? this.viewMode,
      monthDensityMode: monthDensityMode ?? this.monthDensityMode,
      externalFocusNonce: externalFocusNonce ?? this.externalFocusNonce,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      notificationPermissionStatus:
          notificationPermissionStatus ?? this.notificationPermissionStatus,
      reminderNoticeMessage: clearReminderNotice
          ? null
          : (reminderNoticeMessage ?? this.reminderNoticeMessage),
    );
  }

  List<CalendarEventEntity> eventsForCalendarDate(CalendarDate date) {
    return events.where((e) => e.occursOn(date)).toList(growable: false);
  }

  List<CalendarEventEntity> eventsForDate(DateTime date) {
    final target = date.isUtc
        ? CalendarDate.fromUtcInstantInEthiopia(date)
        : CalendarDate.fromDateComponents(date);
    return eventsForCalendarDate(target);
  }
}
