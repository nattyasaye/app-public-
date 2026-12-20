import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_view_helpers.dart';
import '../shared_ui_widgets.dart';

/// Monday-first weekday labels used by the Calendar Month grid.
const List<String> calendarWeekdayHeaders = <String>[
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];

/// Supported Calendar view modes mirroring `CalendarModuleState.viewMode`.
const Set<String> validCalendarViewModes = <String>{
  'month',
  'week',
  'day',
  'agenda',
};

/// Normalizes a controller view-mode string to one of the supported modes,
/// falling back safely to `'month'` if an unexpected value is encountered.
String normalizeCalendarViewMode(String mode) {
  return validCalendarViewModes.contains(mode) ? mode : 'month';
}

String calendarCategoryLabel(String category) {
  return CalendarViewHelpers.formatCategoryLabel(category);
}

DaywellStatusTone calendarCategoryTone(String category) {
  switch (CalendarViewHelpers.normalizeCategoryKey(category)) {
    case 'work':
      return DaywellStatusTone.success;
    case 'finance':
      return DaywellStatusTone.warning;
    case 'health':
      return DaywellStatusTone.error;
    default:
      return DaywellStatusTone.info;
  }
}

Color calendarCategoryAccentColor(BuildContext context, String category) {
  final semantic = context.daywellColors;
  final primary = Theme.of(context).colorScheme.primary;
  switch (CalendarViewHelpers.normalizeCategoryKey(category)) {
    case 'work':
      return primary;
    case 'finance':
      return semantic.warning;
    case 'health':
      return semantic.error;
    case 'family':
      return semantic.transfer;
    default:
      return semantic.info;
  }
}

String formatCalendarNoteDate(DateTime utcUpdatedAt) {
  final eth = CalendarDate.fromUtcInstantInEthiopia(utcUpdatedAt).toEthiopian();
  return SharedDateFormatter.formatEthiopian(
    eth,
    useAmharic: false,
    includeEra: false,
  );
}
