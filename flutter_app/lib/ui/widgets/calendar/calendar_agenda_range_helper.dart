import '../../../core/date/shared_date.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/calendar/calendar_view_helpers.dart';
import '../../../domain/tasks/task_calendar_engine.dart';

/// Grouped items for a single civil day inside the continuous scrolling agenda.
class AgendaDaySection {
  final CalendarDate date;
  final String dateIso;
  final List<CalendarEventEntity> allDayEvents;
  final List<CalendarEventEntity> timedEvents;
  final List<CalendarEventOccurrence> allDayEventOccurrences;
  final List<CalendarEventOccurrence> timedEventOccurrences;
  final List<TaskCalendarOccurrence> tasks;
  final Set<String> ongoingBeforeRangeEventIds;
  final Set<String> ongoingBeforeRangeOccurrenceKeys;

  const AgendaDaySection({
    required this.date,
    required this.dateIso,
    required this.allDayEvents,
    required this.timedEvents,
    this.allDayEventOccurrences = const <CalendarEventOccurrence>[],
    this.timedEventOccurrences = const <CalendarEventOccurrence>[],
    required this.tasks,
    this.ongoingBeforeRangeEventIds = const <String>{},
    this.ongoingBeforeRangeOccurrenceKeys = const <String>{},
  });

  bool get isEmpty =>
      allDayEvents.isEmpty && timedEvents.isEmpty && tasks.isEmpty;

  int get itemCount => allDayEvents.length + timedEvents.length + tasks.length;

  List<CalendarEventEntity> get allEvents =>
      <CalendarEventEntity>[...allDayEvents, ...timedEvents];

  List<CalendarEventOccurrence> get allEventOccurrences =>
      <CalendarEventOccurrence>[
        ...allDayEventOccurrences,
        ...timedEventOccurrences,
      ];
}

/// Real per-day activity summary derived strictly from live Calendar events
/// and projected task occurrences (no synthetic indicators).
class DayTickerActivity {
  final bool hasEvents;
  final bool hasStoredTasks;
  final bool hasProjectedTasks;

  const DayTickerActivity({
    required this.hasEvents,
    required this.hasStoredTasks,
    required this.hasProjectedTasks,
  });

  bool get hasAny => hasEvents || hasStoredTasks || hasProjectedTasks;
}

/// Grouped continuous-agenda output alongside counts for matching events
/// residing outside the currently loaded date range.
class ContinuousAgendaBuildResult {
  final List<AgendaDaySection> sections;
  final int earlierEventCount;
  final int laterEventCount;
  final CalendarDate? latestEarlierEventDate;
  final CalendarDate? earliestLaterEventDate;

  const ContinuousAgendaBuildResult({
    required this.sections,
    required this.earlierEventCount,
    required this.laterEventCount,
    this.latestEarlierEventDate,
    this.earliestLaterEventDate,
  });
}

/// Pure helpers for Stage C2.1 DayTicker window math and continuous scrolling
/// agenda range management.
class CalendarAgendaRangeHelper {
  static const int dayTickerVisibleDays = 5;
  static const int initialDaysBefore = 30;
  static const int initialDaysAfter = 60;
  static const int chunkDays = 30;
  static const int maxRetainedSpanDays = 365;

  /// Builds the initial bounded range around [anchorDate] (`-30d` .. `+60d`).
  static DateRange buildInitialLoadedRange(CalendarDate anchorDate) {
    return DateRange(
      start: anchorDate.subtractDays(initialDaysBefore),
      end: anchorDate.addDays(initialDaysAfter),
    );
  }

  /// Expands [current] earlier by [days] with no hard historical limit.
  /// When the span exceeds [maxRetainedSpanDays], trims the far future edge so
  /// memory remains bounded while allowing arbitrary navigation.
  static DateRange expandEarlier(
    DateRange current, {
    int days = chunkDays,
    bool trimOppositeEdge = true,
  }) {
    final nextStart = current.start.subtractDays(days);
    var nextEnd = current.end;
    if (trimOppositeEdge &&
        nextEnd.differenceInDays(nextStart) > maxRetainedSpanDays) {
      nextEnd = nextStart.addDays(maxRetainedSpanDays);
    }
    return DateRange(start: nextStart, end: nextEnd);
  }

  /// Expands [current] later by [days] with no hard future limit.
  /// When the span exceeds [maxRetainedSpanDays], trims the far past edge so
  /// memory remains bounded while allowing arbitrary navigation.
  static DateRange expandLater(
    DateRange current, {
    int days = chunkDays,
    bool trimOppositeEdge = true,
  }) {
    final nextEnd = current.end.addDays(days);
    var nextStart = current.start;
    if (trimOppositeEdge &&
        nextEnd.differenceInDays(nextStart) > maxRetainedSpanDays) {
      nextStart = nextEnd.subtractDays(maxRetainedSpanDays);
    }
    return DateRange(start: nextStart, end: nextEnd);
  }

  /// Returns a consecutive [visibleDays]-day sequence starting at [startDate].
  static List<CalendarDate> buildDayTickerDates(
    CalendarDate startDate, {
    int visibleDays = dayTickerVisibleDays,
  }) {
    return List<CalendarDate>.generate(
      visibleDays,
      (index) => startDate.addDays(index),
      growable: false,
    );
  }

  /// Resolves the first visible date of the DayTicker window so [selectedDate]
  /// remains visible without jittering when it is already inside
  /// `[currentStart, currentStart + visibleDays - 1]`.
  static CalendarDate resolveTickerWindowStart({
    required CalendarDate selectedDate,
    CalendarDate? currentStart,
    int visibleDays = dayTickerVisibleDays,
  }) {
    final leadingOffset = visibleDays ~/ 2;
    if (currentStart == null) {
      return selectedDate.subtractDays(leadingOffset);
    }
    final currentEnd = currentStart.addDays(visibleDays - 1);
    if (!selectedDate.isBefore(currentStart) &&
        !selectedDate.isAfter(currentEnd)) {
      return currentStart;
    }
    return selectedDate.subtractDays(leadingOffset);
  }

  /// Computes a restrained, real-data activity summary for a DayTicker cell.
  static DayTickerActivity buildDayTickerActivity({
    required CalendarDate date,
    required Iterable<CalendarEventEntity> events,
    required Iterable<TaskCalendarOccurrence> projectedTasks,
    required String categoryFilter,
  }) {
    final hasEvents = events.any(
      (ev) =>
          ev.occursOn(date) &&
          CalendarViewHelpers.matchesCategoryFilter(
            ev.category,
            categoryFilter,
          ),
    );
    var hasStoredTasks = false;
    var hasProjectedTasks = false;
    for (final occ in projectedTasks) {
      if (occ.occurrenceDate != date) continue;
      if (occ.isProjectedOccurrence) {
        hasProjectedTasks = true;
      } else {
        hasStoredTasks = true;
      }
      if (hasStoredTasks && hasProjectedTasks) break;
    }
    return DayTickerActivity(
      hasEvents: hasEvents,
      hasStoredTasks: hasStoredTasks,
      hasProjectedTasks: hasProjectedTasks,
    );
  }

  /// Formats a concise month/year context label for a DayTicker date range
  /// respecting [primarySystem] (Gregorian or 13-month Ethiopian).
  static String formatTickerRangeLabel(
    List<CalendarDate> dates,
    CalendarSystem primarySystem,
  ) {
    if (dates.isEmpty) return '';
    return CalendarViewHelpers.formatShortDateSpanForSystem(
      dates.first,
      dates.last,
      primarySystem,
    );
  }

  /// Returns a compact boundary cue (e.g. `Sep`, `Mes`, `Pag`) only on the
  /// first day of a month in the active [system] so month and Pagume crossings
  /// remain immediately clear without cluttering ordinary cells.
  static String? formatTickerMonthBoundaryCue(
    CalendarDate date,
    CalendarSystem system,
  ) {
    if (system == CalendarSystem.ethiopian) {
      final eth = date.toEthiopian();
      if (eth.day != 1) return null;
      final name = CalendarMetadata.ethiopianEnglishMonths[eth.month - 1];
      return name.length > 3 ? name.substring(0, 3) : name;
    }
    if (date.day != 1) return null;
    return date.gregorianShortMonthName;
  }

  /// Formats a restrained, dual-calendar agenda day heading keeping the active
  /// calendar system primary.
  static String formatAgendaDayHeading(
    CalendarDate date, {
    required CalendarDate today,
    required CalendarSystem primarySystem,
  }) {
    final prefix = date == today
        ? 'Today · '
        : date == today.addDays(1)
            ? 'Tomorrow · '
            : date == today.subtractDays(1)
                ? 'Yesterday · '
                : '';
    final eth = date.toEthiopian();
    if (primarySystem == CalendarSystem.ethiopian) {
      return '$prefix${date.shortEnglishWeekdayName}, '
          '${eth.englishMonthName} ${eth.day}, ${eth.year} E.C.';
    }
    return '$prefix${date.shortEnglishWeekdayName}, '
        '${date.gregorianShortMonthName} ${date.day}, ${date.year}';
  }

  /// Formats the secondary calendar line for an agenda day heading.
  static String formatAgendaDaySecondary(
    CalendarDate date, {
    required CalendarSystem primarySystem,
  }) {
    final eth = date.toEthiopian();
    if (primarySystem == CalendarSystem.ethiopian) {
      return '${date.gregorianShortMonthName} ${date.day}, ${date.year}';
    }
    return '${eth.englishMonthName} ${eth.day}, ${eth.year} E.C.';
  }

  /// Groups filtered events and projected tasks inside [range] into
  /// chronological [AgendaDaySection] entries without duplicating multi-day
  /// events or spamming empty dates.
  ///
  /// When [expandMultiDayAcrossDates] is `true` (used by Stage 4.2 lazy Agenda),
  /// each occurrence appears on every active civil date within
  /// `[max(occ.start, range.start), min(occ.end, range.end)]` inclusive,
  /// deduplicated per day by `(event.id.trim(), occ.startDate)`, while
  /// preserving the original [CalendarEventEntity] identity and true occurrence
  /// span. Middle days of timed multi-day events and end days without an
  /// explicit end time are placed in `allDayEventOccurrences` to match Day View
  /// (Stage 4.1) classification parity.
  ///
  /// Defaults to `false` to preserve Stage C1/C2.1 callers that place each
  /// occurrence once on `effectiveStartDate = max(occ.start, range.start)`.
  ///
  /// When [searchQuery] is empty, [today] and [selectedDate] are included if
  /// they fall inside [range] so DayTicker/Today navigation always has a
  /// stable anchor section to scroll to.
  static ContinuousAgendaBuildResult buildContinuousAgendaSections({
    required DateRange range,
    required Iterable<CalendarEventEntity> events,
    required Iterable<TaskCalendarOccurrence> projectedTasks,
    required String categoryFilter,
    required String searchQuery,
    required CalendarDate today,
    required CalendarDate selectedDate,
    bool expandMultiDayAcrossDates = false,
  }) {
    final query = searchQuery.trim().toLowerCase();
    final filteredEvents = CalendarViewHelpers.filterEventsForAgenda(
      events: events,
      range: range,
      categoryFilter: categoryFilter,
      searchQuery: searchQuery,
    );

    final byDateIso = <String, _MutableDayBucket>{};

    _MutableDayBucket bucketFor(CalendarDate date) {
      final iso = date.toIsoString();
      return byDateIso.putIfAbsent(iso, () => _MutableDayBucket(date, iso));
    }

    for (final entry in filteredEvents.inRange) {
      final occ = entry.occurrence;
      final ev = entry.event;
      final trimmedId = ev.id.trim();
      final hasExplicitStartTime =
          ev.startTime != null && ev.startTime!.trim().isNotEmpty;
      final hasExplicitEndTime =
          ev.endTime != null && ev.endTime!.trim().isNotEmpty;

      if (!expandMultiDayAcrossDates) {
        final targetDate = CalendarDate.parse(entry.effectiveSortDateIso);
        final bucket = bucketFor(targetDate);
        if (trimmedId.isNotEmpty &&
            !bucket.seenOccurrenceIdentities.add((trimmedId, occ.startDate))) {
          continue;
        }
        if (entry.continuesFromBeforeWindow) {
          bucket.ongoingBeforeRangeEventIds.add(ev.id);
          bucket.ongoingBeforeRangeOccurrenceKeys.add(occ.occurrenceKey);
        }
        final isAllDay = ev.isAllDay || !hasExplicitStartTime;
        if (isAllDay) {
          bucket.allDayEventOccurrences.add(occ);
        } else {
          bucket.timedEventOccurrences.add(occ);
        }
        continue;
      }

      // Stage 4.2 multi-day parity: place the occurrence on every active civil
      // date inside [max(occ.startDate, range.start), min(occ.endDate, range.end)]
      // inclusive (exact end-date boundary exclusion, never endDate + 1).
      final activeStart =
          occ.startDate.isBefore(range.start) ? range.start : occ.startDate;
      final activeEnd =
          occ.endDate.isAfter(range.end) ? range.end : occ.endDate;
      final isMultiDay = occ.endDate.isAfter(occ.startDate);

      var cursorJdn = activeStart.jdn;
      final endJdn = activeEnd.jdn;
      while (cursorJdn <= endJdn) {
        final targetDate = CalendarDate.fromJdn(cursorJdn);
        final bucket = bucketFor(targetDate);
        if (trimmedId.isEmpty ||
            bucket.seenOccurrenceIdentities.add((trimmedId, occ.startDate))) {
          if (entry.continuesFromBeforeWindow && targetDate == range.start) {
            bucket.ongoingBeforeRangeEventIds.add(ev.id);
            bucket.ongoingBeforeRangeOccurrenceKeys.add(occ.occurrenceKey);
          }

          final bool treatAsAllDay;
          if (ev.isAllDay) {
            treatAsAllDay = true;
          } else if (!isMultiDay) {
            treatAsAllDay = !hasExplicitStartTime;
          } else if (targetDate == occ.startDate) {
            treatAsAllDay = !hasExplicitStartTime;
          } else if (targetDate == occ.endDate) {
            treatAsAllDay = !hasExplicitEndTime;
          } else {
            // Middle day of a timed multi-day event ("Continues all day").
            treatAsAllDay = true;
          }

          if (treatAsAllDay) {
            bucket.allDayEventOccurrences.add(occ);
          } else {
            bucket.timedEventOccurrences.add(occ);
          }
        }
        cursorJdn += 1;
      }
    }

    for (final occ in projectedTasks) {
      if (!range.contains(occ.occurrenceDate)) continue;
      if (query.isNotEmpty) {
        final titleMatches = occ.task.title.toLowerCase().contains(query);
        final rec = occ.recurrenceSummary?.toLowerCase();
        final recMatches = rec != null && rec.contains(query);
        if (!titleMatches && !recMatches) continue;
      }
      bucketFor(occ.occurrenceDate).tasks.add(occ);
    }

    if (query.isEmpty) {
      if (range.contains(today)) {
        bucketFor(today);
      }
      if (range.contains(selectedDate)) {
        bucketFor(selectedDate);
      }
    }

    final sortedKeys = byDateIso.keys.toList()..sort();
    final sections = <AgendaDaySection>[];
    for (final key in sortedKeys) {
      final bucket = byDateIso[key]!;
      bucket.allDayEventOccurrences.sort((a, b) {
        final titleCmp = a.event.title.compareTo(b.event.title);
        if (titleCmp != 0) return titleCmp;
        final startCmp = a.startDate.compareTo(b.startDate);
        if (startCmp != 0) return startCmp;
        return a.event.id.compareTo(b.event.id);
      });
      bucket.timedEventOccurrences.sort((a, b) {
        final timeCmp = (a.event.startTime ?? '00:00').compareTo(
          b.event.startTime ?? '00:00',
        );
        if (timeCmp != 0) return timeCmp;
        final titleCmp = a.event.title.compareTo(b.event.title);
        if (titleCmp != 0) return titleCmp;
        final startCmp = a.startDate.compareTo(b.startDate);
        if (startCmp != 0) return startCmp;
        return a.event.id.compareTo(b.event.id);
      });
      bucket.tasks.sort((a, b) {
        final timeCmp = (a.scheduledTime ?? '23:59').compareTo(
          b.scheduledTime ?? '23:59',
        );
        if (timeCmp != 0) return timeCmp;
        return a.task.title.compareTo(b.task.title);
      });
      final allDayEvents = bucket.allDayEventOccurrences
          .map((occ) => occ.event)
          .toList(growable: false);
      final timedEvents = bucket.timedEventOccurrences
          .map((occ) => occ.event)
          .toList(growable: false);
      sections.add(
        AgendaDaySection(
          date: bucket.date,
          dateIso: bucket.dateIso,
          allDayEvents: List<CalendarEventEntity>.unmodifiable(allDayEvents),
          timedEvents: List<CalendarEventEntity>.unmodifiable(timedEvents),
          allDayEventOccurrences: List<CalendarEventOccurrence>.unmodifiable(
            bucket.allDayEventOccurrences,
          ),
          timedEventOccurrences: List<CalendarEventOccurrence>.unmodifiable(
            bucket.timedEventOccurrences,
          ),
          tasks: List<TaskCalendarOccurrence>.unmodifiable(bucket.tasks),
          ongoingBeforeRangeEventIds: Set<String>.unmodifiable(
            bucket.ongoingBeforeRangeEventIds,
          ),
          ongoingBeforeRangeOccurrenceKeys: Set<String>.unmodifiable(
            bucket.ongoingBeforeRangeOccurrenceKeys,
          ),
        ),
      );
    }

    return ContinuousAgendaBuildResult(
      sections: List<AgendaDaySection>.unmodifiable(sections),
      earlierEventCount: filteredEvents.earlierCount,
      laterEventCount: filteredEvents.laterCount,
      latestEarlierEventDate: filteredEvents.latestEarlierDate,
      earliestLaterEventDate: filteredEvents.earliestLaterDate,
    );
  }
}

class _MutableDayBucket {
  final CalendarDate date;
  final String dateIso;
  final List<CalendarEventOccurrence> allDayEventOccurrences =
      <CalendarEventOccurrence>[];
  final List<CalendarEventOccurrence> timedEventOccurrences =
      <CalendarEventOccurrence>[];
  final List<TaskCalendarOccurrence> tasks = <TaskCalendarOccurrence>[];
  final Set<String> ongoingBeforeRangeEventIds = <String>{};
  final Set<String> ongoingBeforeRangeOccurrenceKeys = <String>{};
  final Set<(String, CalendarDate)> seenOccurrenceIdentities =
      <(String, CalendarDate)>{};

  _MutableDayBucket(this.date, this.dateIso);
}
