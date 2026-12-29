import '../../core/date/shared_date.dart';
import '../../core/shared_foundation_core.dart';
import 'calendar_models.dart';

class CalendarCategoryOption {
  final String key;
  final String label;

  const CalendarCategoryOption({
    required this.key,
    required this.label,
  });
}

enum MultiDayEventPosition {
  single,
  start,
  middle,
  end,
}

class MultiDayEventInfo {
  final bool isMultiDay;
  final int spanDays;
  final CalendarDate startDate;
  final CalendarDate endDate;
  final String dateSpanLabel;
  final int? dayIndex;
  final MultiDayEventPosition position;
  final String? dayProgressLabel;
  final String contextTimeLabel;

  const MultiDayEventInfo({
    required this.isMultiDay,
    required this.spanDays,
    required this.startDate,
    required this.endDate,
    required this.dateSpanLabel,
    this.dayIndex,
    required this.position,
    this.dayProgressLabel,
    required this.contextTimeLabel,
  });
}

class MonthCellEventIndicators {
  final List<CalendarEventEntity> events;
  final List<CalendarEventOccurrence> occurrences;
  final bool hasEvents;
  final bool hasSingleDayEvents;
  final bool hasMultiDayEvents;
  final bool multiDayContinuesFromPrev;
  final bool multiDayContinuesToNext;

  const MonthCellEventIndicators({
    required this.events,
    this.occurrences = const <CalendarEventOccurrence>[],
    required this.hasEvents,
    required this.hasSingleDayEvents,
    required this.hasMultiDayEvents,
    required this.multiDayContinuesFromPrev,
    required this.multiDayContinuesToNext,
  });
}

class AgendaEventEntry {
  final CalendarEventEntity event;
  final String effectiveSortDateIso;
  final bool continuesFromBeforeWindow;
  final CalendarDate? occurrenceStartDate;
  final CalendarDate? occurrenceEndDate;

  const AgendaEventEntry({
    required this.event,
    required this.effectiveSortDateIso,
    required this.continuesFromBeforeWindow,
    this.occurrenceStartDate,
    this.occurrenceEndDate,
  });

  CalendarDate get resolvedOccurrenceStart =>
      occurrenceStartDate ?? event.startDate;

  CalendarDate get resolvedOccurrenceEnd =>
      occurrenceEndDate ?? event.endDate ?? event.startDate;

  DateRange get resolvedOccurrenceRange =>
      DateRange(start: resolvedOccurrenceStart, end: resolvedOccurrenceEnd);

  CalendarEventOccurrence get occurrence => CalendarEventOccurrence(
        event: event,
        startDate: resolvedOccurrenceStart,
        endDate: resolvedOccurrenceEnd,
      );

  (String, CalendarDate) get occurrenceIdentity =>
      (event.id.trim(), resolvedOccurrenceStart);

  String get occurrenceKey => occurrence.occurrenceKey;

  bool get isProjectedOccurrence =>
      occurrenceStartDate != null && occurrenceStartDate != event.startDate;
}

class AgendaEventFilterResult {
  final List<AgendaEventEntry> inRange;
  final int earlierCount;
  final int laterCount;
  final CalendarDate? latestEarlierDate;
  final CalendarDate? earliestLaterDate;

  const AgendaEventFilterResult({
    required this.inRange,
    required this.earlierCount,
    required this.laterCount,
    this.latestEarlierDate,
    this.earliestLaterDate,
  });
}

/// Pure-domain Calendar presentation, category filtering, multi-day, and
/// Agenda date-range helpers shared with Web Preview logic.
class CalendarViewHelpers {
  static const int agendaHorizonDays = 30;

  static const List<CalendarCategoryOption> standardCategories =
      <CalendarCategoryOption>[
    CalendarCategoryOption(key: 'personal', label: 'Personal'),
    CalendarCategoryOption(key: 'work', label: 'Work'),
    CalendarCategoryOption(key: 'finance', label: 'Finance'),
    CalendarCategoryOption(key: 'health', label: 'Health'),
    CalendarCategoryOption(key: 'family', label: 'Family'),
  ];

  static String normalizeCategoryKey(String? category) {
    final trimmed = (category ?? '').trim().toLowerCase();
    return trimmed.isNotEmpty
        ? trimmed
        : SharedCalendarContracts.defaultCategory;
  }

  static String formatCategoryLabel(String? category) {
    final key = normalizeCategoryKey(category);
    for (final opt in standardCategories) {
      if (opt.key == key) return opt.label;
    }
    if (key == 'general') return 'General';
    if (key == 'holiday') return 'Holiday';
    final words = key.replaceAll(RegExp(r'[_-]+'), ' ').trim();
    if (words.isEmpty) return 'Personal';
    return '${words[0].toUpperCase()}${words.substring(1)}';
  }

  static bool matchesCategoryFilter(String? eventCategory, String filter) {
    final normalizedFilter = filter.trim().toLowerCase();
    if (normalizedFilter.isEmpty || normalizedFilter == 'all') {
      return true;
    }
    return normalizeCategoryKey(eventCategory) == normalizedFilter;
  }

  static List<CalendarCategoryOption> buildCategoryFilterOptions(
    Iterable<CalendarEventEntity> events,
  ) {
    final seen = <String>{};
    final options = <CalendarCategoryOption>[];

    for (final opt in standardCategories) {
      seen.add(opt.key);
      options.add(opt);
    }

    for (final ev in events) {
      final key = normalizeCategoryKey(ev.category);
      if (seen.add(key)) {
        options.add(
          CalendarCategoryOption(
            key: key,
            label: formatCategoryLabel(ev.category),
          ),
        );
      }
    }

    return options;
  }

  static List<CalendarCategoryOption> buildFormCategoryOptions(
    String? currentCategory,
  ) {
    final options = List<CalendarCategoryOption>.from(standardCategories);
    if (currentCategory != null && currentCategory.trim().isNotEmpty) {
      final normalized = normalizeCategoryKey(currentCategory);
      final alreadyIncluded = options.any((o) => o.key == normalized);
      if (!alreadyIncluded) {
        options.add(
          CalendarCategoryOption(
            key: currentCategory.trim(),
            label: formatCategoryLabel(currentCategory),
          ),
        );
      }
    }
    return options;
  }

  static String formatShortDateSpan(CalendarDate start, CalendarDate end) {
    if (start == end) {
      return '${start.gregorianShortMonthName} ${start.day}';
    }
    if (start.year != end.year) {
      return '${start.gregorianShortMonthName} ${start.day}, ${start.year} – '
          '${end.gregorianShortMonthName} ${end.day}, ${end.year}';
    }
    if (start.month == end.month) {
      return '${start.gregorianShortMonthName} ${start.day} – ${end.day}';
    }
    return '${start.gregorianShortMonthName} ${start.day} – '
        '${end.gregorianShortMonthName} ${end.day}';
  }

  static MultiDayEventInfo describeMultiDayEvent(
    CalendarEventEntity event, {
    CalendarDate? targetDate,
    DateRange? occurrenceRange,
  }) {
    final resolvedRange = occurrenceRange ??
        (targetDate != null
            ? (event.occurrenceRangeOn(targetDate) ?? event.dateRange)
            : event.dateRange);
    final start = resolvedRange.start;
    final end = resolvedRange.end;
    final spanDays = event.spanInDays;
    final isMultiDay = event.isMultiDay;
    final dateSpanLabel = formatShortDateSpan(start, end);

    final endTimePart = event.endTime != null ? ' – ${event.endTime}' : '';
    final baseTimeLabel = event.isAllDay
        ? 'All Day'
        : (event.startTime != null && event.startTime!.isNotEmpty)
            ? '${event.startTime}$endTimePart'
            : 'All Day';

    if (!isMultiDay) {
      return MultiDayEventInfo(
        isMultiDay: false,
        spanDays: 1,
        startDate: start,
        endDate: end,
        dateSpanLabel: dateSpanLabel,
        position: MultiDayEventPosition.single,
        contextTimeLabel: baseTimeLabel,
      );
    }

    int? dayIndex;
    var position = MultiDayEventPosition.start;
    if (targetDate != null && resolvedRange.contains(targetDate)) {
      dayIndex = targetDate.differenceInDays(start) + 1;
      if (dayIndex == 1) {
        position = MultiDayEventPosition.start;
      } else if (dayIndex == spanDays) {
        position = MultiDayEventPosition.end;
      } else {
        position = MultiDayEventPosition.middle;
      }
    }

    final dayProgressLabel =
        dayIndex != null ? 'Day $dayIndex of $spanDays' : null;

    final String contextTimeLabel;
    if (event.isAllDay) {
      contextTimeLabel = position == MultiDayEventPosition.middle
          ? 'All Day · Continues'
          : 'All Day';
    } else if (dayIndex == null) {
      contextTimeLabel = baseTimeLabel;
    } else if (position == MultiDayEventPosition.start) {
      contextTimeLabel = event.startTime != null
          ? 'Starts ${event.startTime}'
          : 'Starts today';
    } else if (position == MultiDayEventPosition.middle) {
      contextTimeLabel = 'Continues all day';
    } else {
      contextTimeLabel =
          event.endTime != null ? 'Ends ${event.endTime}' : 'Ends today';
    }

    return MultiDayEventInfo(
      isMultiDay: true,
      spanDays: spanDays,
      startDate: start,
      endDate: end,
      dateSpanLabel: dateSpanLabel,
      dayIndex: dayIndex,
      position: position,
      dayProgressLabel: dayProgressLabel,
      contextTimeLabel: contextTimeLabel,
    );
  }

  static bool matchesSearchQuery(
    CalendarEventEntity event,
    String searchQuery,
  ) {
    final q = searchQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    return event.title.toLowerCase().contains(q) ||
        (event.notes?.toLowerCase().contains(q) ?? false) ||
        (event.location?.toLowerCase().contains(q) ?? false);
  }

  /// Deterministic ordering for full-repository Calendar search results:
  /// start date ascending, all-day first, start time ascending, title, id.
  static int compareSearchResultEvents(
    CalendarEventEntity a,
    CalendarEventEntity b,
  ) {
    final dateCmp = a.dateIso.compareTo(b.dateIso);
    if (dateCmp != 0) return dateCmp;
    if (a.isAllDay != b.isAllDay) return a.isAllDay ? -1 : 1;
    final timeCmp = (a.startTime ?? '00:00').compareTo(b.startTime ?? '00:00');
    if (timeCmp != 0) return timeCmp;
    final titleCmp = a.title.toLowerCase().compareTo(b.title.toLowerCase());
    if (titleCmp != 0) return titleCmp;
    return a.id.compareTo(b.id);
  }

  /// Searches the full supplied [events] collection without any date-window
  /// restriction, deduplicating by persisted event ID and sorting results
  /// deterministically.
  ///
  /// Matches trimmed, case-insensitive substrings across `title`, `notes`, and
  /// `location`, and applies [categoryFilter] using normalized category keys.
  static List<CalendarEventEntity> searchEvents(
    Iterable<CalendarEventEntity> events,
    String searchQuery, {
    String categoryFilter = 'all',
  }) {
    final trimmed = searchQuery.trim();
    if (trimmed.isEmpty) return const <CalendarEventEntity>[];

    final seenIds = <String>{};
    final matches = <CalendarEventEntity>[];
    for (final ev in events) {
      if (!matchesCategoryFilter(ev.category, categoryFilter)) continue;
      if (!matchesSearchQuery(ev, trimmed)) continue;
      final normalizedId = ev.id.trim();
      if (normalizedId.isNotEmpty && !seenIds.add(normalizedId)) {
        continue;
      }
      matches.add(ev);
    }

    matches.sort(compareSearchResultEvents);
    return List<CalendarEventEntity>.unmodifiable(matches);
  }

  /// Formats primary and secondary dual-calendar date labels for a single date
  /// or multi-day span while preserving Ethiopian 13-month (Pagume 5/6) and
  /// Gregorian identity.
  static ({String primary, String secondary}) formatDualDateSpanForSystem(
    CalendarDate start,
    CalendarDate end,
    CalendarSystem primarySystem,
  ) {
    final gregorianLabel = _formatGregorianFullDateSpan(start, end);
    final ethiopianLabel = _formatEthiopianFullDateSpan(start, end);
    if (primarySystem == CalendarSystem.ethiopian) {
      return (primary: ethiopianLabel, secondary: gregorianLabel);
    }
    return (primary: gregorianLabel, secondary: ethiopianLabel);
  }

  static String _formatGregorianFullDateSpan(
    CalendarDate start,
    CalendarDate end,
  ) {
    if (start == end) {
      return '${start.gregorianShortMonthName} ${start.day}, ${start.year}';
    }
    if (start.year != end.year) {
      return '${start.gregorianShortMonthName} ${start.day}, ${start.year} – '
          '${end.gregorianShortMonthName} ${end.day}, ${end.year}';
    }
    if (start.month == end.month) {
      return '${start.gregorianShortMonthName} ${start.day}–${end.day}, '
          '${start.year}';
    }
    return '${start.gregorianShortMonthName} ${start.day} – '
        '${end.gregorianShortMonthName} ${end.day}, ${start.year}';
  }

  static String _formatEthiopianFullDateSpan(
    CalendarDate start,
    CalendarDate end,
  ) {
    final startEth = start.toEthiopian();
    final endEth = end.toEthiopian();
    if (start == end) {
      return '${startEth.englishMonthName} ${startEth.day}, ${startEth.year} E.C.';
    }
    if (startEth.year != endEth.year) {
      return '${startEth.englishMonthName} ${startEth.day}, ${startEth.year} – '
          '${endEth.englishMonthName} ${endEth.day}, ${endEth.year} E.C.';
    }
    if (startEth.month == endEth.month) {
      return '${startEth.englishMonthName} ${startEth.day}–${endEth.day}, '
          '${startEth.year} E.C.';
    }
    return '${startEth.englishMonthName} ${startEth.day} – '
        '${endEth.englishMonthName} ${endEth.day}, ${startEth.year} E.C.';
  }

  /// Resolves the canonical persisted occurrence identity for a search result
  /// without duplicating recurring series.
  static CalendarEventOccurrence buildPersistedOccurrence(
    CalendarEventEntity event,
  ) {
    return CalendarEventOccurrence(
      event: event,
      startDate: event.startDate,
      endDate: event.endDate ?? event.startDate,
    );
  }

  /// Returns distinct [CalendarEventOccurrence]s covering [day], preserving
  /// overlapping multi-day recurring occurrences while suppressing true
  /// duplicate `(event.id, occurrenceStartDate)` entries.
  static List<CalendarEventOccurrence> filterEventOccurrencesForDay(
    Iterable<CalendarEventEntity> events,
    CalendarDate day, {
    required String categoryFilter,
    String searchQuery = '',
  }) {
    final seenIdentities = <(String, CalendarDate)>{};
    final filtered = <CalendarEventOccurrence>[];

    for (final ev in events) {
      if (!matchesCategoryFilter(ev.category, categoryFilter)) continue;
      if (!matchesSearchQuery(ev, searchQuery)) continue;
      for (final occ in ev.occurrencesOn(day)) {
        final trimmedId = ev.id.trim();
        if (trimmedId.isNotEmpty && !seenIdentities.add(occ.identity)) {
          continue;
        }
        filtered.add(occ);
      }
    }

    filtered.sort((a, b) {
      if (a.event.isAllDay && !b.event.isAllDay) return -1;
      if (!a.event.isAllDay && b.event.isAllDay) return 1;
      final timeCmp = (a.event.startTime ?? '00:00')
          .compareTo(b.event.startTime ?? '00:00');
      if (timeCmp != 0) return timeCmp;
      final titleCmp = a.event.title.compareTo(b.event.title);
      if (titleCmp != 0) return titleCmp;
      final startCmp = a.startDate.compareTo(b.startDate);
      if (startCmp != 0) return startCmp;
      return a.event.id.compareTo(b.event.id);
    });
    return filtered;
  }

  /// Returns distinct matching stored [CalendarEventEntity] series occurring on
  /// [day]. Callers requiring all overlapping multi-day recurring occurrences
  /// must use [filterEventOccurrencesForDay].
  static List<CalendarEventEntity> filterEventsForDay(
    Iterable<CalendarEventEntity> events,
    CalendarDate day, {
    required String categoryFilter,
    String searchQuery = '',
  }) {
    final filtered = events
        .where(
          (ev) =>
              ev.occursOn(day) &&
              matchesCategoryFilter(ev.category, categoryFilter) &&
              matchesSearchQuery(ev, searchQuery),
        )
        .toList(growable: false);

    filtered.sort((a, b) {
      if (a.isAllDay && !b.isAllDay) return -1;
      if (!a.isAllDay && b.isAllDay) return 1;
      return (a.startTime ?? '00:00').compareTo(b.startTime ?? '00:00');
    });
    return filtered;
  }

  static MonthCellEventIndicators filterEventsForMonthCell(
    Iterable<CalendarEventEntity> events,
    CalendarDate day, {
    required String categoryFilter,
  }) {
    final seenIdentities = <(String, CalendarDate)>{};
    final matchingOccurrences = <CalendarEventOccurrence>[];

    var hasSingleDayEvents = false;
    var hasMultiDayEvents = false;
    var multiDayContinuesFromPrev = false;
    var multiDayContinuesToNext = false;

    for (final ev in events) {
      if (!matchesCategoryFilter(ev.category, categoryFilter)) continue;
      for (final occ in ev.occurrencesOn(day)) {
        final trimmedId = ev.id.trim();
        if (trimmedId.isNotEmpty && !seenIdentities.add(occ.identity)) {
          continue;
        }
        matchingOccurrences.add(occ);
        if (ev.isMultiDay) {
          hasMultiDayEvents = true;
          if (occ.startDate.isBefore(day)) {
            multiDayContinuesFromPrev = true;
          }
          if (occ.endDate.isAfter(day)) {
            multiDayContinuesToNext = true;
          }
        } else {
          hasSingleDayEvents = true;
        }
      }
    }

    final matchingEvents = List<CalendarEventEntity>.unmodifiable(
      matchingOccurrences.map((occ) => occ.event),
    );

    return MonthCellEventIndicators(
      events: matchingEvents,
      occurrences: List<CalendarEventOccurrence>.unmodifiable(
        matchingOccurrences,
      ),
      hasEvents: matchingOccurrences.isNotEmpty,
      hasSingleDayEvents: hasSingleDayEvents,
      hasMultiDayEvents: hasMultiDayEvents,
      multiDayContinuesFromPrev: multiDayContinuesFromPrev,
      multiDayContinuesToNext: multiDayContinuesToNext,
    );
  }

  static DateRange buildAgendaWindowRange(
    CalendarDate anchorDate, {
    int horizonDays = agendaHorizonDays,
  }) {
    return DateRange(start: anchorDate, end: anchorDate.addDays(horizonDays));
  }

  static AgendaEventFilterResult filterEventsForAgenda({
    required Iterable<CalendarEventEntity> events,
    required DateRange range,
    required String categoryFilter,
    String searchQuery = '',
  }) {
    final inRange = <AgendaEventEntry>[];
    final seenOccurrenceIdentities = <(String, CalendarDate)>{};
    var earlierCount = 0;
    var laterCount = 0;
    CalendarDate? latestEarlierDate;
    CalendarDate? earliestLaterDate;

    for (final ev in events) {
      if (!matchesCategoryFilter(ev.category, categoryFilter)) continue;
      if (!matchesSearchQuery(ev, searchQuery)) continue;

      final occurrences = ev.occurrenceRangesInRange(range);
      if (occurrences.isNotEmpty) {
        final trimmedId = ev.id.trim();
        for (final occRange in occurrences) {
          if (trimmedId.isNotEmpty &&
              !seenOccurrenceIdentities.add((trimmedId, occRange.start))) {
            continue;
          }
          final continuesFromBeforeWindow = occRange.start.isBefore(
            range.start,
          );
          final effectiveDate =
              continuesFromBeforeWindow ? range.start : occRange.start;
          inRange.add(
            AgendaEventEntry(
              event: ev,
              effectiveSortDateIso: effectiveDate.toIsoString(),
              continuesFromBeforeWindow: continuesFromBeforeWindow,
              occurrenceStartDate: occRange.start,
              occurrenceEndDate: occRange.end,
            ),
          );
        }
      } else if (!ev.isRecurring) {
        final evRange = ev.dateRange;
        if (evRange.end.isBefore(range.start)) {
          earlierCount += 1;
          if (latestEarlierDate == null ||
              evRange.start.isAfter(latestEarlierDate)) {
            latestEarlierDate = evRange.start;
          }
        } else if (evRange.start.isAfter(range.end)) {
          laterCount += 1;
          if (earliestLaterDate == null ||
              evRange.start.isBefore(earliestLaterDate)) {
            earliestLaterDate = evRange.start;
          }
        }
      } else {
        final earlierStart = ev.latestOccurrenceStartBefore(range.start);
        if (earlierStart != null) {
          earlierCount += 1;
          if (latestEarlierDate == null ||
              earlierStart.isAfter(latestEarlierDate)) {
            latestEarlierDate = earlierStart;
          }
        }
        final laterStart = ev.nextOccurrenceStartAfter(range.end);
        if (laterStart != null) {
          laterCount += 1;
          if (earliestLaterDate == null ||
              laterStart.isBefore(earliestLaterDate)) {
            earliestLaterDate = laterStart;
          }
        }
      }
    }

    inRange.sort((a, b) {
      final dateCmp = a.effectiveSortDateIso.compareTo(b.effectiveSortDateIso);
      if (dateCmp != 0) return dateCmp;
      final aTime = a.event.isAllDay ? '00:00' : (a.event.startTime ?? '00:00');
      final bTime = b.event.isAllDay ? '00:00' : (b.event.startTime ?? '00:00');
      final timeCmp = aTime.compareTo(bTime);
      if (timeCmp != 0) return timeCmp;
      final titleCmp = a.event.title.compareTo(b.event.title);
      if (titleCmp != 0) return titleCmp;
      final startCmp =
          a.resolvedOccurrenceStart.compareTo(b.resolvedOccurrenceStart);
      if (startCmp != 0) return startCmp;
      return a.event.id.compareTo(b.event.id);
    });

    return AgendaEventFilterResult(
      inRange: inRange,
      earlierCount: earlierCount,
      laterCount: laterCount,
      latestEarlierDate: latestEarlierDate,
      earliestLaterDate: earliestLaterDate,
    );
  }

  static ({int year, int month}) getMonthCoordinatesForSystem(
    CalendarDate date,
    CalendarSystem system,
  ) {
    if (system == CalendarSystem.ethiopian) {
      final eth = date.toEthiopian();
      return (year: eth.year, month: eth.month);
    }
    return (year: date.year, month: date.month);
  }

  static CalendarDate normalizeMonthAnchor(
    CalendarDate date,
    CalendarSystem system,
  ) {
    return system == CalendarSystem.ethiopian
        ? date.startOfEthiopianMonth
        : date.startOfGregorianMonth;
  }

  static CalendarDate stepMonthAnchor(
    CalendarDate anchor,
    CalendarSystem system,
    int deltaMonths,
  ) {
    var cursor = normalizeMonthAnchor(anchor, system);
    final steps = deltaMonths.abs();
    for (var i = 0; i < steps; i++) {
      cursor = deltaMonths < 0
          ? (system == CalendarSystem.ethiopian
              ? cursor.previousEthiopianMonth()
              : cursor.previousGregorianMonth())
          : (system == CalendarSystem.ethiopian
              ? cursor.nextEthiopianMonth()
              : cursor.nextGregorianMonth());
      cursor = normalizeMonthAnchor(cursor, system);
    }
    return cursor;
  }

  static CalendarDate resolveDateForMonthJump({
    required CalendarDate currentSelectedDate,
    required CalendarSystem system,
    required int targetYear,
    required int targetMonth,
  }) {
    final maxMonth = system == CalendarSystem.ethiopian ? 13 : 12;
    final clampedMonth = targetMonth.clamp(1, maxMonth);
    final maxDays = CalendarDate.daysInMonthFor(
      system,
      targetYear,
      clampedMonth,
    );
    final currentDayInSystem = system == CalendarSystem.ethiopian
        ? currentSelectedDate.toEthiopian().day
        : currentSelectedDate.day;
    final clampedDay = currentDayInSystem.clamp(1, maxDays);

    return system == CalendarSystem.ethiopian
        ? CalendarDate.fromEthiopian(targetYear, clampedMonth, clampedDay)
        : CalendarDate(
            year: targetYear,
            month: clampedMonth,
            day: clampedDay,
          );
  }

  static List<CalendarMonthOption> buildMonthPickerOptions(
    CalendarSystem system,
    int year,
  ) {
    if (system == CalendarSystem.ethiopian) {
      return List<CalendarMonthOption>.generate(13, (idx) {
        final month = idx + 1;
        final name = CalendarMetadata.ethiopianEnglishMonths[idx];
        return CalendarMonthOption(
          month: month,
          name: name,
          shortName: name.substring(0, 3),
          amharicName: CalendarMetadata.ethiopianAmharicMonths[idx],
          daysInMonth: CalendarDate.daysInMonthFor(
            CalendarSystem.ethiopian,
            year,
            month,
          ),
          isPagume: month == 13,
        );
      }, growable: false);
    }
    return List<CalendarMonthOption>.generate(12, (idx) {
      final month = idx + 1;
      return CalendarMonthOption(
        month: month,
        name: CalendarMetadata.gregorianFullMonths[idx],
        shortName: CalendarMetadata.gregorianShortMonths[idx],
        daysInMonth: CalendarDate.daysInMonthFor(
          CalendarSystem.gregorian,
          year,
          month,
        ),
        isPagume: false,
      );
    }, growable: false);
  }

  static CalendarMonthGrid buildCalendarMonthGrid(
    CalendarDate anchorDate,
    CalendarSystem system,
  ) {
    final coords = getMonthCoordinatesForSystem(anchorDate, system);
    final monthDates = CalendarDate.monthDaysGrid(
      system,
      coords.year,
      coords.month,
    );
    final startDate = monthDates.first;
    final endDate = monthDates.last;
    final leadingCount = startDate.weekday - 1;
    final rawDates = <({CalendarDate date, bool isCurrentMonth})>[];

    for (var i = leadingCount; i > 0; i--) {
      rawDates.add((date: startDate.subtractDays(i), isCurrentMonth: false));
    }
    for (final d in monthDates) {
      rawDates.add((date: d, isCurrentMonth: true));
    }
    final trailingCount = (7 - (rawDates.length % 7)) % 7;
    for (var i = 1; i <= trailingCount; i++) {
      rawDates.add((date: endDate.addDays(i), isCurrentMonth: false));
    }

    final cells = rawDates.map((item) {
      final date = item.date;
      final eth = date.toEthiopian();
      if (system == CalendarSystem.ethiopian) {
        return CalendarMonthCell(
          date: date,
          ethiopian: eth,
          isCurrentMonth: item.isCurrentMonth,
          systemYear: eth.year,
          systemMonth: eth.month,
          systemDay: eth.day,
          secondaryDay: date.day,
          secondaryShortMonth: date.gregorianShortMonthName,
        );
      }
      return CalendarMonthCell(
        date: date,
        ethiopian: eth,
        isCurrentMonth: item.isCurrentMonth,
        systemYear: date.year,
        systemMonth: date.month,
        systemDay: date.day,
        secondaryDay: eth.day,
        secondaryShortMonth: eth.englishMonthName.substring(0, 3),
      );
    }).toList(growable: false);

    final isEth = system == CalendarSystem.ethiopian;
    return CalendarMonthGrid(
      system: system,
      year: coords.year,
      month: coords.month,
      startDate: startDate,
      endDate: endDate,
      daysInMonth: monthDates.length,
      isLeapYear: CalendarDate.isLeapYearFor(system, coords.year),
      monthName: isEth
          ? CalendarMetadata.ethiopianEnglishMonths[coords.month - 1]
          : CalendarMetadata.gregorianFullMonths[coords.month - 1],
      amharicMonthName: isEth
          ? CalendarMetadata.ethiopianAmharicMonths[coords.month - 1]
          : startDate.toEthiopian().amharicMonthName,
      cells: cells,
    );
  }

  static String formatMonthHeaderPrimary(CalendarMonthGrid grid) {
    return grid.system == CalendarSystem.ethiopian
        ? '${grid.monthName} ${grid.year} E.C.'
        : '${grid.monthName} ${grid.year}';
  }

  static String formatMonthHeaderSecondaryBadge(CalendarMonthGrid grid) {
    if (grid.system == CalendarSystem.ethiopian) {
      final startG = grid.startDate;
      final endG = grid.endDate;
      if (startG.year == endG.year && startG.month == endG.month) {
        return '${startG.gregorianShortMonthName} ${startG.year}';
      }
      if (startG.year == endG.year) {
        return '${startG.gregorianShortMonthName} – '
            '${endG.gregorianShortMonthName} ${startG.year}';
      }
      return '${startG.gregorianShortMonthName} ${startG.year} – '
          '${endG.gregorianShortMonthName} ${endG.year}';
    }
    final startEth = grid.startDate.toEthiopian();
    final endEth = grid.endDate.toEthiopian();
    if (startEth.year == endEth.year && startEth.month == endEth.month) {
      return '${startEth.amharicMonthName} ${startEth.year} ዓ.ም';
    }
    if (startEth.year == endEth.year) {
      return '${startEth.amharicMonthName} – '
          '${endEth.amharicMonthName} ${startEth.year} ዓ.ም';
    }
    return '${startEth.amharicMonthName} ${startEth.year} – '
        '${endEth.amharicMonthName} ${endEth.year} ዓ.ም';
  }

  static String formatShortDateSpanForSystem(
    CalendarDate start,
    CalendarDate end,
    CalendarSystem system,
  ) {
    if (system == CalendarSystem.gregorian) {
      return formatShortDateSpan(start, end);
    }
    final startEth = start.toEthiopian();
    const enMonths = CalendarMetadata.ethiopianEnglishMonths;
    final endEth = end.toEthiopian();
    final startName = enMonths[startEth.month - 1];
    final endName = enMonths[endEth.month - 1];
    if (start == end) {
      return '$startName ${startEth.day}';
    }
    if (startEth.year != endEth.year) {
      return '$startName ${startEth.day}, ${startEth.year} – '
          '$endName ${endEth.day}, ${endEth.year}';
    }
    if (startEth.month == endEth.month) {
      return '$startName ${startEth.day} – ${endEth.day}';
    }
    return '$startName ${startEth.day} – $endName ${endEth.day}';
  }

  static List<CalendarDate> buildWeekDates(CalendarDate anchorDate) {
    final monday = anchorDate.subtractDays(anchorDate.weekday - 1);
    return List<CalendarDate>.generate(
      7,
      (i) => monday.addDays(i),
      growable: false,
    );
  }

  static CalendarDate stepWeekDate(CalendarDate date, int deltaWeeks) {
    return date.addDays(deltaWeeks * 7);
  }

  static DayEventOccurrenceSplit groupEventOccurrencesForDaySplit(
    Iterable<CalendarEventEntity> events,
    CalendarDate day, {
    required String categoryFilter,
    String searchQuery = '',
  }) {
    final filtered = filterEventOccurrencesForDay(
      events,
      day,
      categoryFilter: categoryFilter,
      searchQuery: searchQuery,
    );
    final allDayOccurrences = <CalendarEventOccurrence>[];
    final timedOccurrences = <CalendarEventOccurrence>[];
    for (final occ in filtered) {
      final ev = occ.event;
      if (ev.isAllDay || ev.startTime == null || ev.startTime!.trim().isEmpty) {
        allDayOccurrences.add(occ);
      } else {
        timedOccurrences.add(occ);
      }
    }
    return DayEventOccurrenceSplit(
      allDayOccurrences:
          List<CalendarEventOccurrence>.unmodifiable(allDayOccurrences),
      timedOccurrences:
          List<CalendarEventOccurrence>.unmodifiable(timedOccurrences),
    );
  }

  static DayEventSplit groupEventsForDaySplit(
    Iterable<CalendarEventEntity> events,
    CalendarDate day, {
    required String categoryFilter,
    String searchQuery = '',
  }) {
    final filtered = filterEventsForDay(
      events,
      day,
      categoryFilter: categoryFilter,
      searchQuery: searchQuery,
    );
    final allDayEvents = <CalendarEventEntity>[];
    final timedEvents = <CalendarEventEntity>[];
    for (final ev in filtered) {
      if (ev.isAllDay || ev.startTime == null || ev.startTime!.trim().isEmpty) {
        allDayEvents.add(ev);
      } else {
        timedEvents.add(ev);
      }
    }
    return DayEventSplit(
      allDayEvents: List<CalendarEventEntity>.unmodifiable(allDayEvents),
      timedEvents: List<CalendarEventEntity>.unmodifiable(timedEvents),
    );
  }
}

class CalendarMonthCell {
  final CalendarDate date;
  final EthiopianDate ethiopian;
  final bool isCurrentMonth;
  final int systemYear;
  final int systemMonth;
  final int systemDay;
  final int secondaryDay;
  final String secondaryShortMonth;

  const CalendarMonthCell({
    required this.date,
    required this.ethiopian,
    required this.isCurrentMonth,
    required this.systemYear,
    required this.systemMonth,
    required this.systemDay,
    required this.secondaryDay,
    required this.secondaryShortMonth,
  });
}

class CalendarMonthGrid {
  final CalendarSystem system;
  final int year;
  final int month;
  final CalendarDate startDate;
  final CalendarDate endDate;
  final int daysInMonth;
  final bool isLeapYear;
  final String monthName;
  final String amharicMonthName;
  final List<CalendarMonthCell> cells;

  const CalendarMonthGrid({
    required this.system,
    required this.year,
    required this.month,
    required this.startDate,
    required this.endDate,
    required this.daysInMonth,
    required this.isLeapYear,
    required this.monthName,
    required this.amharicMonthName,
    required this.cells,
  });
}

class CalendarMonthOption {
  final int month;
  final String name;
  final String shortName;
  final String? amharicName;
  final int daysInMonth;
  final bool isPagume;

  const CalendarMonthOption({
    required this.month,
    required this.name,
    required this.shortName,
    this.amharicName,
    required this.daysInMonth,
    required this.isPagume,
  });
}

class DayEventSplit {
  final List<CalendarEventEntity> allDayEvents;
  final List<CalendarEventEntity> timedEvents;

  const DayEventSplit({
    required this.allDayEvents,
    required this.timedEvents,
  });
}

class DayEventOccurrenceSplit {
  final List<CalendarEventOccurrence> allDayOccurrences;
  final List<CalendarEventOccurrence> timedOccurrences;

  const DayEventOccurrenceSplit({
    required this.allDayOccurrences,
    required this.timedOccurrences,
  });

  List<CalendarEventEntity> get allDayEvents =>
      allDayOccurrences.map((occ) => occ.event).toList(growable: false);

  List<CalendarEventEntity> get timedEvents =>
      timedOccurrences.map((occ) => occ.event).toList(growable: false);
}
