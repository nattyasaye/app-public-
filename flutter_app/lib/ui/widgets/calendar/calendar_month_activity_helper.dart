import '../../../core/date/shared_date.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/calendar/calendar_view_helpers.dart';
import '../../../domain/daily_rhythm/daily_rhythm_models.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../../../domain/notes/calendar_notes_helpers.dart';
import '../../../domain/notes/note_models.dart';
import '../../../domain/tasks/task_calendar_engine.dart';

/// Restrained daily schedule-activity tiers derived strictly from real,
/// deduplicated Calendar events and Task occurrences (Stage C2.2).
///
/// Daily Rhythm markers remain visually and semantically separate and do not
/// inflate schedule busyness tiers.
enum CalendarDayActivityLevel {
  none,
  light,
  moderate,
  busy;

  String get label => switch (this) {
        CalendarDayActivityLevel.none => 'no activity',
        CalendarDayActivityLevel.light => 'light activity',
        CalendarDayActivityLevel.moderate => 'moderate activity',
        CalendarDayActivityLevel.busy => 'busy activity',
      };
}

/// Compact item descriptor shared by Stacked Month pills and List Month rows.
class CalendarMonthPillItem {
  final String id;
  final String title;
  final bool isEvent;
  final bool isAllDay;
  final bool isMultiDay;
  final bool isProjectedTask;
  final bool isCompletedTask;
  final String? category;
  final String? timeLabel;
  final CalendarEventEntity? event;
  final CalendarEventOccurrence? eventOccurrence;
  final TaskCalendarOccurrence? taskOccurrence;

  const CalendarMonthPillItem({
    required this.id,
    required this.title,
    required this.isEvent,
    required this.isAllDay,
    required this.isMultiDay,
    required this.isProjectedTask,
    required this.isCompletedTask,
    this.category,
    this.timeLabel,
    this.event,
    this.eventOccurrence,
    this.taskOccurrence,
  });
}

/// Slice of stacked pills paired with the exact count of omitted unique items.
class CalendarStackedPillSlice {
  final List<CalendarMonthPillItem> visible;
  final int overflowCount;

  const CalendarStackedPillSlice({
    required this.visible,
    required this.overflowCount,
  });
}

/// Deduplicated real activity snapshot for a single Month civil day.
class CalendarDayActivity {
  final CalendarDate date;
  final MonthCellEventIndicators eventIndicators;
  final List<CalendarEventEntity> allDayEvents;
  final List<CalendarEventEntity> timedEvents;
  final List<CalendarEventOccurrence> allDayEventOccurrences;
  final List<CalendarEventOccurrence> timedEventOccurrences;
  final List<TaskCalendarOccurrence> storedTasks;
  final List<TaskCalendarOccurrence> projectedTasks;
  final List<CalendarMonthPillItem> items;
  final CalendarDayActivityLevel level;
  final DailyRhythmCalendarDayInspection? rhythm;
  final int linkedNoteCount;

  const CalendarDayActivity({
    required this.date,
    required this.eventIndicators,
    required this.allDayEvents,
    required this.timedEvents,
    this.allDayEventOccurrences = const <CalendarEventOccurrence>[],
    this.timedEventOccurrences = const <CalendarEventOccurrence>[],
    required this.storedTasks,
    required this.projectedTasks,
    required this.items,
    required this.level,
    this.rhythm,
    this.linkedNoteCount = 0,
  });

  int get uniqueEventCount => allDayEvents.length + timedEvents.length;

  int get uniqueStoredTaskCount => storedTasks.length;

  int get uniqueProjectedTaskCount => projectedTasks.length;

  int get totalUniqueItems =>
      uniqueEventCount + uniqueStoredTaskCount + uniqueProjectedTaskCount;

  bool get hasStoredTasks => storedTasks.isNotEmpty;

  bool get hasProjectedTasks => projectedTasks.isNotEmpty;

  bool get hasLinkedNotes => linkedNoteCount > 0;

  bool get hasAnyActivity => totalUniqueItems > 0;

  /// Returns up to [maxVisible] items plus the exact count of remaining items.
  CalendarStackedPillSlice sliceForStacked(int maxVisible) {
    final safeMax = maxVisible < 0 ? 0 : maxVisible;
    if (items.length <= safeMax) {
      return CalendarStackedPillSlice(visible: items, overflowCount: 0);
    }
    return CalendarStackedPillSlice(
      visible: items.sublist(0, safeMax),
      overflowCount: items.length - safeMax,
    );
  }

  /// Non-color-only description suitable for cell semantics and screen readers.
  String describeAccessibleActivity() {
    if (totalUniqueItems == 0 && linkedNoteCount == 0) {
      return 'No scheduled events or tasks';
    }
    final parts = <String>[];
    if (uniqueEventCount > 0) {
      parts.add(
        uniqueEventCount == 1 ? '1 event' : '$uniqueEventCount events',
      );
    }
    if (uniqueStoredTaskCount > 0) {
      parts.add(
        uniqueStoredTaskCount == 1 ? '1 task' : '$uniqueStoredTaskCount tasks',
      );
    }
    if (uniqueProjectedTaskCount > 0) {
      parts.add(
        uniqueProjectedTaskCount == 1
            ? '1 recurring task'
            : '$uniqueProjectedTaskCount recurring tasks',
      );
    }
    if (linkedNoteCount > 0) {
      parts.add(
        linkedNoteCount == 1 ? '1 note' : '$linkedNoteCount notes',
      );
    }
    parts.add(level.label);
    return parts.join(', ');
  }
}

/// Pure helpers computing deduplicated daily activity, intensity tiers, and
/// pill ordering for Month density modes while reusing Daywell's canonical
/// Calendar and Task projections.
class CalendarMonthActivityHelper {
  /// Returns the restrained activity tier for [uniqueItemCount].
  static CalendarDayActivityLevel levelForCount(int uniqueItemCount) {
    if (uniqueItemCount <= 0) return CalendarDayActivityLevel.none;
    if (uniqueItemCount == 1) return CalendarDayActivityLevel.light;
    if (uniqueItemCount <= 3) return CalendarDayActivityLevel.moderate;
    return CalendarDayActivityLevel.busy;
  }

  /// Consistent with `CalendarViewHelpers.groupEventsForDaySplit`.
  static bool isAllDayEvent(CalendarEventEntity event) {
    return event.isAllDay ||
        event.startTime == null ||
        event.startTime!.trim().isEmpty;
  }

  /// Responsive cap on stacked pills per day cell so dates remain legible.
  static int maxStackedPillsForLayout({
    required double width,
    required double textScale,
  }) {
    if (width < 360.0 || textScale >= 1.4) return 1;
    if (width >= 600.0) return 3;
    return 2;
  }

  /// Computes a deduplicated [CalendarDayActivity] for [date].
  ///
  /// - Reuses [CalendarViewHelpers.filterEventsForMonthCell] so category
  ///   filters and multi-day spans match the rest of Calendar exactly.
  /// - Deduplicates events by `event.id` and skips blank/empty records.
  /// - Reuses [TaskCalendarEngine.occurrencesOnDate], defensively skips
  ///   archived/cancelled tasks, deduplicates stored tasks by `sourceTaskId`,
  ///   and skips projected previews that duplicate a stored task on [date].
  /// - Keeps [rhythm] distinct from the event/task intensity count.
  static CalendarDayActivity buildDayActivity({
    required CalendarDate date,
    required Iterable<CalendarEventEntity> events,
    required List<TaskCalendarOccurrence> monthOccurrences,
    required String categoryFilter,
    DailyRhythmCalendarDayInspection? rhythm,
    int linkedNoteCount = 0,
  }) {
    final rawIndicators = CalendarViewHelpers.filterEventsForMonthCell(
      events,
      date,
      categoryFilter: categoryFilter,
    );

    final seenOccurrenceIdentities = <(String, CalendarDate)>{};
    final uniqueOccurrences = <CalendarEventOccurrence>[];
    var hasSingleDayEvents = false;
    var hasMultiDayEvents = false;
    var multiDayContinuesFromPrev = false;
    var multiDayContinuesToNext = false;

    for (final occ in rawIndicators.occurrences) {
      final ev = occ.event;
      final id = ev.id.trim();
      if (id.isEmpty || ev.title.trim().isEmpty) continue;
      if (!seenOccurrenceIdentities.add(occ.identity)) continue;
      uniqueOccurrences.add(occ);
      if (ev.isMultiDay) {
        hasMultiDayEvents = true;
        if (occ.startDate.isBefore(date)) multiDayContinuesFromPrev = true;
        if (occ.endDate.isAfter(date)) multiDayContinuesToNext = true;
      } else {
        hasSingleDayEvents = true;
      }
    }

    uniqueOccurrences.sort((a, b) {
      final aAllDay = isAllDayEvent(a.event);
      final bAllDay = isAllDayEvent(b.event);
      if (aAllDay && !bAllDay) return -1;
      if (!aAllDay && bAllDay) return 1;
      final timeCmp = (a.event.startTime ?? '00:00')
          .compareTo(b.event.startTime ?? '00:00');
      if (timeCmp != 0) return timeCmp;
      final titleCmp = a.event.title.compareTo(b.event.title);
      if (titleCmp != 0) return titleCmp;
      final startCmp = a.startDate.compareTo(b.startDate);
      if (startCmp != 0) return startCmp;
      return a.event.id.compareTo(b.event.id);
    });

    final allDayOccurrences = <CalendarEventOccurrence>[];
    final timedOccurrences = <CalendarEventOccurrence>[];
    for (final occ in uniqueOccurrences) {
      if (isAllDayEvent(occ.event)) {
        allDayOccurrences.add(occ);
      } else {
        timedOccurrences.add(occ);
      }
    }

    final rawTasks = TaskCalendarEngine.occurrencesOnDate(
      monthOccurrences,
      date,
    );
    final seenStoredTaskIds = <String>{};
    final seenOccurrenceIds = <String>{};
    final storedTasks = <TaskCalendarOccurrence>[];
    final projectedCandidates = <TaskCalendarOccurrence>[];

    for (final occ in rawTasks) {
      if (occ.task.isArchived || occ.task.status == 'cancelled') continue;
      if (occ.task.title.trim().isEmpty) continue;
      if (!seenOccurrenceIds.add(occ.id)) continue;
      if (occ.isProjectedOccurrence) {
        projectedCandidates.add(occ);
      } else {
        if (!seenStoredTaskIds.add(occ.sourceTaskId)) continue;
        storedTasks.add(occ);
      }
    }

    final projectedTasks = <TaskCalendarOccurrence>[];
    for (final occ in projectedCandidates) {
      if (seenStoredTaskIds.contains(occ.sourceTaskId)) continue;
      projectedTasks.add(occ);
    }

    final items = <CalendarMonthPillItem>[];
    for (final occ in uniqueOccurrences) {
      final ev = occ.event;
      final multi = CalendarViewHelpers.describeMultiDayEvent(
        ev,
        targetDate: date,
        occurrenceRange: occ.range,
      );
      items.add(
        CalendarMonthPillItem(
          id: 'evt:${occ.occurrenceKey}',
          title: ev.title,
          isEvent: true,
          isAllDay: isAllDayEvent(ev),
          isMultiDay: ev.isMultiDay,
          isProjectedTask: false,
          isCompletedTask: false,
          category: ev.category,
          timeLabel: multi.contextTimeLabel,
          event: ev,
          eventOccurrence: occ,
        ),
      );
    }
    for (final occ in storedTasks) {
      items.add(
        CalendarMonthPillItem(
          id: 'task:${occ.id}',
          title: occ.task.title,
          isEvent: false,
          isAllDay: occ.scheduledTime == null || occ.scheduledTime!.isEmpty,
          isMultiDay: false,
          isProjectedTask: false,
          isCompletedTask: occ.completed,
          timeLabel: occ.scheduledTime,
          taskOccurrence: occ,
        ),
      );
    }
    for (final occ in projectedTasks) {
      items.add(
        CalendarMonthPillItem(
          id: 'ptask:${occ.id}',
          title: occ.task.title,
          isEvent: false,
          isAllDay: occ.scheduledTime == null || occ.scheduledTime!.isEmpty,
          isMultiDay: false,
          isProjectedTask: true,
          isCompletedTask: false,
          timeLabel: occ.scheduledTime,
          taskOccurrence: occ,
        ),
      );
    }

    final uniqueEvents =
        uniqueOccurrences.map((occ) => occ.event).toList(growable: false);
    final allDayEvents =
        allDayOccurrences.map((occ) => occ.event).toList(growable: false);
    final timedEvents =
        timedOccurrences.map((occ) => occ.event).toList(growable: false);

    final indicators = MonthCellEventIndicators(
      events: List<CalendarEventEntity>.unmodifiable(uniqueEvents),
      occurrences: List<CalendarEventOccurrence>.unmodifiable(
        uniqueOccurrences,
      ),
      hasEvents: uniqueOccurrences.isNotEmpty,
      hasSingleDayEvents: hasSingleDayEvents,
      hasMultiDayEvents: hasMultiDayEvents,
      multiDayContinuesFromPrev: multiDayContinuesFromPrev,
      multiDayContinuesToNext: multiDayContinuesToNext,
    );

    final total =
        uniqueOccurrences.length + storedTasks.length + projectedTasks.length;

    return CalendarDayActivity(
      date: date,
      eventIndicators: indicators,
      allDayEvents: List<CalendarEventEntity>.unmodifiable(allDayEvents),
      timedEvents: List<CalendarEventEntity>.unmodifiable(timedEvents),
      allDayEventOccurrences:
          List<CalendarEventOccurrence>.unmodifiable(allDayOccurrences),
      timedEventOccurrences:
          List<CalendarEventOccurrence>.unmodifiable(timedOccurrences),
      storedTasks: List<TaskCalendarOccurrence>.unmodifiable(storedTasks),
      projectedTasks: List<TaskCalendarOccurrence>.unmodifiable(projectedTasks),
      items: List<CalendarMonthPillItem>.unmodifiable(items),
      level: levelForCount(total),
      rhythm: rhythm,
      linkedNoteCount: linkedNoteCount < 0 ? 0 : linkedNoteCount,
    );
  }

  /// Builds the deduplicated activity map for all [monthCells] keyed by
  /// canonical ISO date string (`YYYY-MM-DD`).
  ///
  /// Pre-indexes linked notes at most once per call (or reuses the caller's
  /// [dateNoteIndex] / [eventNoteIndex]) so individual day cells perform only
  /// O(1) JDN lookups.
  static Map<String, CalendarDayActivity> buildMonthActivityMap({
    required List<CalendarMonthCell> monthCells,
    required Iterable<CalendarEventEntity> events,
    required List<TaskCalendarOccurrence> monthOccurrences,
    required String categoryFilter,
    DailyRhythmTimelineSummary? rhythmSummary,
    Iterable<NoteEntity>? notes,
    CalendarEventNoteIndex? eventNoteIndex,
    CalendarDateNoteIndex? dateNoteIndex,
  }) {
    if (monthCells.isEmpty) {
      return const <String, CalendarDayActivity>{};
    }
    CalendarDateNoteIndex effectiveDateNotes =
        dateNoteIndex ?? const CalendarDateNoteIndex.empty();
    if (dateNoteIndex == null) {
      CalendarEventNoteIndex? effectiveEventNotes = eventNoteIndex;
      if (effectiveEventNotes == null && notes != null) {
        effectiveEventNotes = CalendarNotesHelper.buildEventNoteIndex(notes);
      }
      if (effectiveEventNotes != null && !effectiveEventNotes.isEmpty) {
        var minDate = monthCells.first.date;
        var maxDate = monthCells.first.date;
        for (final cell in monthCells) {
          if (cell.date.jdn < minDate.jdn) minDate = cell.date;
          if (cell.date.jdn > maxDate.jdn) maxDate = cell.date;
        }
        effectiveDateNotes = CalendarNotesHelper.buildDateNoteIndex(
          eventNoteIndex: effectiveEventNotes,
          events: events,
          range: DateRange(start: minDate, end: maxDate),
          categoryFilter: categoryFilter,
        );
      }
    }

    final result = <String, CalendarDayActivity>{};
    for (final cell in monthCells) {
      final cellDate = cell.date;
      final dateIso = cellDate.toIsoString();
      if (result.containsKey(dateIso)) continue;
      final DailyRhythmCalendarDayInspection? cellRhythm = rhythmSummary != null
          ? DailyRhythmWorkflows.describeCalendarDay(
              dateIso: dateIso,
              timelineSummary: rhythmSummary,
            )
          : null;
      result[dateIso] = buildDayActivity(
        date: cellDate,
        events: events,
        monthOccurrences: monthOccurrences,
        categoryFilter: categoryFilter,
        rhythm: cellRhythm,
        linkedNoteCount: effectiveDateNotes.countForDate(cellDate),
      );
    }
    return Map<String, CalendarDayActivity>.unmodifiable(result);
  }
}
