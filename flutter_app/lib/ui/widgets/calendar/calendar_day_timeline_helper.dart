import 'dart:math' as math;

import '../../../core/date/shared_date.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/calendar/calendar_view_helpers.dart';
import '../../../domain/tasks/task_calendar_engine.dart';

/// Positioned timed event block inside a single Day view timeline cluster.
class CalendarTimelineBlock {
  final CalendarEventEntity event;
  final CalendarEventOccurrence? occurrence;
  final MultiDayEventInfo multiDay;
  final int startMinutes;
  final int endMinutes;
  final bool hasExplicitEndTime;
  final String startLabel;
  final String? endLabel;
  final int laneIndex;
  final int laneCount;

  const CalendarTimelineBlock({
    required this.event,
    this.occurrence,
    required this.multiDay,
    required this.startMinutes,
    required this.endMinutes,
    required this.hasExplicitEndTime,
    required this.startLabel,
    this.endLabel,
    required this.laneIndex,
    required this.laneCount,
  });

  bool get overlaps => laneCount > 1;
}

/// Connected chronological group of timed events whose intervals overlap
/// (single non-overlapping events form a 1-lane cluster).
class CalendarTimelineCluster {
  final int startMinutes;
  final int endMinutes;
  final int laneCount;
  final List<CalendarTimelineBlock> blocks;

  const CalendarTimelineCluster({
    required this.startMinutes,
    required this.endMinutes,
    required this.laneCount,
    required this.blocks,
  });

  bool get hasOverlap => laneCount > 1;
}

/// Deduplicated, Day-timeline-ready split of a single civil day's events.
class CalendarDayTimelineData {
  final List<CalendarEventEntity> allDayEvents;
  final List<CalendarEventOccurrence> allDayOccurrences;
  final List<CalendarTimelineCluster> timedClusters;
  final int totalEventCount;

  const CalendarDayTimelineData({
    required this.allDayEvents,
    this.allDayOccurrences = const <CalendarEventOccurrence>[],
    required this.timedClusters,
    required this.totalEventCount,
  });

  bool get hasEvents => totalEventCount > 0;
}

/// Pure presentation helper for Stage C2.3 Day timeline grouping, overlap
/// lane assignment, deduplication, and consistent item-count summaries.
///
/// Uses Daywell's existing [DayTimeOfDay] (`HH:MM` Addis Ababa local wall time)
/// and [CalendarViewHelpers] without introducing timezone conversions.
class CalendarDayTimelineHelper {
  static const int _minutesPerDay = 24 * 60;
  static const int _defaultDurationMinutes = 60;

  /// Human-readable singular/plural summary for header metadata.
  static String formatItemCountSummary({
    required int eventCount,
    required int taskCount,
  }) {
    if (eventCount == 0 && taskCount == 0) {
      return 'No events or tasks';
    }
    final parts = <String>[];
    if (eventCount > 0) {
      parts.add(eventCount == 1 ? '1 event' : '$eventCount events');
    }
    if (taskCount > 0) {
      parts.add(taskCount == 1 ? '1 task' : '$taskCount tasks');
    }
    return parts.join(' · ');
  }

  /// Deduplicates stored series events by non-empty id while preserving
  /// canonical ordering. For projected per-day occurrences (including
  /// overlapping multi-day recurrences), use [deduplicateEventOccurrences].
  static List<CalendarEventEntity> deduplicateEvents(
    Iterable<CalendarEventEntity> events,
  ) {
    final seenIds = <String>{};
    final unique = <CalendarEventEntity>[];
    for (final ev in events) {
      final id = ev.id.trim();
      if (id.isNotEmpty && !seenIds.add(id)) continue;
      unique.add(ev);
    }
    return unique;
  }

  /// Deduplicates projected [CalendarEventOccurrence]s by
  /// `(event.id, startDate)` so true duplicates are suppressed while
  /// legitimate overlapping multi-day recurring occurrences stay distinct.
  static List<CalendarEventOccurrence> deduplicateEventOccurrences(
    Iterable<CalendarEventOccurrence> occurrences,
  ) {
    final seenIdentities = <(String, CalendarDate)>{};
    final unique = <CalendarEventOccurrence>[];
    for (final occ in occurrences) {
      final id = occ.event.id.trim();
      if (id.isNotEmpty && !seenIdentities.add(occ.identity)) continue;
      unique.add(occ);
    }
    return unique;
  }

  /// Deduplicates stored and projected task occurrences for a single date,
  /// skipping archived/cancelled tasks and duplicate recurring previews.
  static List<TaskCalendarOccurrence> deduplicateTasks(
    Iterable<TaskCalendarOccurrence> occurrences,
  ) {
    final seenOccurrenceIds = <String>{};
    final seenStoredTaskIds = <String>{};
    final stored = <TaskCalendarOccurrence>[];
    final projectedCandidates = <TaskCalendarOccurrence>[];

    for (final occ in occurrences) {
      if (occ.task.isArchived || occ.task.status == 'cancelled') continue;
      if (!seenOccurrenceIds.add(occ.id)) continue;
      if (occ.isProjectedOccurrence) {
        projectedCandidates.add(occ);
      } else {
        if (!seenStoredTaskIds.add(occ.sourceTaskId)) continue;
        stored.add(occ);
      }
    }

    final result = <TaskCalendarOccurrence>[...stored];
    for (final occ in projectedCandidates) {
      if (seenStoredTaskIds.contains(occ.sourceTaskId)) continue;
      result.add(occ);
    }
    return result;
  }

  /// Splits [dayEvents] into All-Day & Multi-Day spans vs. timed timeline
  /// clusters for [date].
  ///
  /// Multi-day timed events stay on the timed rail on their start day
  /// (`startTime` -> end of day) and on their end day when `endTime` is set
  /// (`00:00` -> `endTime`). Middle days (`Continues all day`) and end days
  /// without an explicit `endTime` appear in [allDayEvents] so they remain
  /// clearly visible without falsely anchoring to an earlier day's start time.
  static CalendarDayTimelineData buildDayTimeline({
    required Iterable<CalendarEventEntity> dayEvents,
    required CalendarDate date,
  }) {
    final expanded = <CalendarEventOccurrence>[];
    for (final ev in dayEvents) {
      final onDay = ev.occurrencesOn(date);
      if (onDay.isNotEmpty) {
        expanded.addAll(onDay);
      } else {
        expanded.add(
          CalendarEventOccurrence(
            event: ev,
            startDate: ev.startDate,
            endDate: ev.endDate ?? ev.startDate,
          ),
        );
      }
    }
    return buildDayTimelineForOccurrences(
      dayOccurrences: expanded,
      date: date,
    );
  }

  /// Occurrence-aware timeline builder preserving overlapping multi-day
  /// recurring occurrences while suppressing duplicate `(event.id, startDate)`
  /// entries.
  static CalendarDayTimelineData buildDayTimelineForOccurrences({
    required Iterable<CalendarEventOccurrence> dayOccurrences,
    required CalendarDate date,
  }) {
    final uniqueOccurrences = deduplicateEventOccurrences(dayOccurrences);
    final allDayOccurrences = <CalendarEventOccurrence>[];
    final timedCandidates = <_RawTimedBlock>[];

    for (final occ in uniqueOccurrences) {
      final ev = occ.event;
      final multi = CalendarViewHelpers.describeMultiDayEvent(
        ev,
        targetDate: date,
        occurrenceRange: occ.range,
      );
      final startTod = DayTimeOfDay.tryParse(ev.startTime);
      final endTod = DayTimeOfDay.tryParse(ev.endTime);

      final bool treatAsAllDay = ev.isAllDay ||
          (multi.isMultiDay &&
              multi.position == MultiDayEventPosition.middle) ||
          (multi.isMultiDay &&
              multi.position == MultiDayEventPosition.end &&
              endTod == null) ||
          (!multi.isMultiDay && startTod == null) ||
          (multi.isMultiDay &&
              multi.position == MultiDayEventPosition.start &&
              startTod == null);

      if (treatAsAllDay) {
        allDayOccurrences.add(occ);
        continue;
      }

      final int startMinutes;
      final int endMinutes;
      final bool hasExplicitEndTime;
      final String startLabel;
      final String? endLabel;

      if (multi.isMultiDay && multi.position == MultiDayEventPosition.start) {
        startMinutes = startTod!.totalMinutes;
        endMinutes = _minutesPerDay;
        hasExplicitEndTime = false;
        startLabel = startTod.toIsoString();
        endLabel = 'Cont.';
      } else if (multi.isMultiDay &&
          multi.position == MultiDayEventPosition.end) {
        startMinutes = 0;
        endMinutes = endTod!.totalMinutes;
        hasExplicitEndTime = true;
        startLabel = '00:00';
        endLabel = endTod.toIsoString();
      } else {
        startMinutes = startTod!.totalMinutes;
        if (endTod != null && endTod.totalMinutes >= startMinutes) {
          endMinutes = endTod.totalMinutes;
          hasExplicitEndTime = true;
          endLabel = endTod.toIsoString();
        } else {
          endMinutes = math.min(
            startMinutes + _defaultDurationMinutes,
            _minutesPerDay,
          );
          hasExplicitEndTime = false;
          endLabel = null;
        }
        startLabel = startTod.toIsoString();
      }

      timedCandidates.add(
        _RawTimedBlock(
          event: ev,
          occurrence: occ,
          multiDay: multi,
          startMinutes: startMinutes,
          endMinutes: endMinutes,
          effectiveEndMinutes: math.max(endMinutes, startMinutes + 1),
          hasExplicitEndTime: hasExplicitEndTime,
          startLabel: startLabel,
          endLabel: endLabel,
        ),
      );
    }

    timedCandidates.sort((a, b) {
      final startCmp = a.startMinutes.compareTo(b.startMinutes);
      if (startCmp != 0) return startCmp;
      final endCmp = a.endMinutes.compareTo(b.endMinutes);
      if (endCmp != 0) return endCmp;
      final titleCmp = a.event.title.toLowerCase().compareTo(
            b.event.title.toLowerCase(),
          );
      if (titleCmp != 0) return titleCmp;
      final occStartCmp =
          a.occurrence.startDate.compareTo(b.occurrence.startDate);
      if (occStartCmp != 0) return occStartCmp;
      return a.event.id.compareTo(b.event.id);
    });

    final clusters = _buildClusters(timedCandidates);
    final allDayEvents =
        allDayOccurrences.map((occ) => occ.event).toList(growable: false);

    return CalendarDayTimelineData(
      allDayEvents: List<CalendarEventEntity>.unmodifiable(allDayEvents),
      allDayOccurrences:
          List<CalendarEventOccurrence>.unmodifiable(allDayOccurrences),
      timedClusters: List<CalendarTimelineCluster>.unmodifiable(clusters),
      totalEventCount: allDayOccurrences.length + timedCandidates.length,
    );
  }

  static List<CalendarTimelineCluster> _buildClusters(
    List<_RawTimedBlock> sorted,
  ) {
    if (sorted.isEmpty) return const <CalendarTimelineCluster>[];

    final clusters = <CalendarTimelineCluster>[];
    var clusterItems = <_RawTimedBlock>[];
    var clusterStart = sorted.first.startMinutes;
    var clusterEffectiveEnd = sorted.first.effectiveEndMinutes;
    var clusterDisplayEnd = sorted.first.endMinutes;

    void flushCluster() {
      if (clusterItems.isEmpty) return;
      final laneEnds = <int>[];
      final assignedLanes = <int>[];

      for (final item in clusterItems) {
        var laneIdx = -1;
        for (var i = 0; i < laneEnds.length; i++) {
          if (laneEnds[i] <= item.startMinutes) {
            laneIdx = i;
            break;
          }
        }
        if (laneIdx == -1) {
          laneIdx = laneEnds.length;
          laneEnds.add(item.effectiveEndMinutes);
        } else {
          laneEnds[laneIdx] = item.effectiveEndMinutes;
        }
        assignedLanes.add(laneIdx);
      }

      final laneCount = laneEnds.length;
      final blocks = <CalendarTimelineBlock>[
        for (var i = 0; i < clusterItems.length; i++)
          CalendarTimelineBlock(
            event: clusterItems[i].event,
            occurrence: clusterItems[i].occurrence,
            multiDay: clusterItems[i].multiDay,
            startMinutes: clusterItems[i].startMinutes,
            endMinutes: clusterItems[i].endMinutes,
            hasExplicitEndTime: clusterItems[i].hasExplicitEndTime,
            startLabel: clusterItems[i].startLabel,
            endLabel: clusterItems[i].endLabel,
            laneIndex: assignedLanes[i],
            laneCount: laneCount,
          ),
      ];

      clusters.add(
        CalendarTimelineCluster(
          startMinutes: clusterStart,
          endMinutes: clusterDisplayEnd,
          laneCount: laneCount,
          blocks: List<CalendarTimelineBlock>.unmodifiable(blocks),
        ),
      );
    }

    for (final item in sorted) {
      if (clusterItems.isEmpty) {
        clusterItems = <_RawTimedBlock>[item];
        clusterStart = item.startMinutes;
        clusterEffectiveEnd = item.effectiveEndMinutes;
        clusterDisplayEnd = item.endMinutes;
      } else if (item.startMinutes < clusterEffectiveEnd) {
        clusterItems.add(item);
        if (item.effectiveEndMinutes > clusterEffectiveEnd) {
          clusterEffectiveEnd = item.effectiveEndMinutes;
        }
        if (item.endMinutes > clusterDisplayEnd) {
          clusterDisplayEnd = item.endMinutes;
        }
      } else {
        flushCluster();
        clusterItems = <_RawTimedBlock>[item];
        clusterStart = item.startMinutes;
        clusterEffectiveEnd = item.effectiveEndMinutes;
        clusterDisplayEnd = item.endMinutes;
      }
    }
    flushCluster();
    return clusters;
  }
}

class _RawTimedBlock {
  final CalendarEventEntity event;
  final CalendarEventOccurrence occurrence;
  final MultiDayEventInfo multiDay;
  final int startMinutes;
  final int endMinutes;
  final int effectiveEndMinutes;
  final bool hasExplicitEndTime;
  final String startLabel;
  final String? endLabel;

  const _RawTimedBlock({
    required this.event,
    required this.occurrence,
    required this.multiDay,
    required this.startMinutes,
    required this.endMinutes,
    required this.effectiveEndMinutes,
    required this.hasExplicitEndTime,
    required this.startLabel,
    this.endLabel,
  });
}

/// Positioned visual and hit-target geometry for a single timed event block
/// inside the Stage 4.1 vertical 24-hour Day grid.
class CalendarDayHourGridBlock {
  final CalendarTimelineBlock block;
  final int clusterIndex;
  final double top;
  final double height;
  final double hitTop;
  final double hitHeight;
  final double leftFraction;
  final double widthFraction;
  final bool isShort;
  final bool startsAtMidnight;
  final bool spansToMidnight;

  const CalendarDayHourGridBlock({
    required this.block,
    required this.clusterIndex,
    required this.top,
    required this.height,
    required this.hitTop,
    required this.hitHeight,
    required this.leftFraction,
    required this.widthFraction,
    required this.isShort,
    required this.startsAtMidnight,
    required this.spansToMidnight,
  });

  int get laneIndex => block.laneIndex;

  int get laneCount => block.laneCount;

  bool get overlaps => block.overlaps;
}

/// Complete vertical geometry for a single Day view's 24-hour timeline grid.
class CalendarDayHourGridLayout {
  static const int startHour = 0;
  static const int endHour = 24;
  static const int minutesPerDay = 24 * 60;
  static const double defaultHourHeight = 56.0;
  static const double minVisualBlockHeight = 28.0;
  static const double minTouchTargetHeight = 48.0;
  static const double defaultFocusHour = 8.0;

  final double hourHeight;
  final double totalHeight;
  final List<CalendarDayHourGridBlock> blocks;
  final List<CalendarTimelineCluster> clusters;
  final int overlapClusterCount;

  const CalendarDayHourGridLayout({
    required this.hourHeight,
    required this.totalHeight,
    required this.blocks,
    required this.clusters,
    required this.overlapClusterCount,
  });

  /// Converts local civil minutes since midnight `[0..1440]` into a vertical
  /// pixel offset within the grid canvas.
  double yForMinutes(int minutes) {
    final clamped = minutes.clamp(0, minutesPerDay);
    return (clamped / 60.0) * hourHeight;
  }

  /// Resolves a calm, predictable initial vertical scroll offset inside the
  /// hour grid without jumping to current time on non-current dates.
  ///
  /// - When [hasAllDayEvents] is true, starts at `0.0` so all-day/multi-day
  ///   entries remain visible at the top of the schedule.
  /// - Otherwise, when timed events exist, scrolls slightly above the first
  ///   timed event.
  /// - Otherwise, on today with [currentTimeMinutes], scrolls slightly above
  ///   current local civil time; on unrelated empty dates, uses `08:00`.
  double resolveInitialScrollOffset({
    required CalendarDate selectedDate,
    required CalendarDate today,
    required bool hasAllDayEvents,
    int? currentTimeMinutes,
    double leadingMarginPx = 36.0,
  }) {
    if (hasAllDayEvents) return 0.0;
    if (blocks.isNotEmpty) {
      return math.max(0.0, blocks.first.top - leadingMarginPx);
    }
    if (selectedDate == today && currentTimeMinutes != null) {
      return math.max(
        0.0,
        yForMinutes(currentTimeMinutes) - (hourHeight * 1.5),
      );
    }
    return math.max(0.0, (defaultFocusHour * hourHeight) - leadingMarginPx);
  }

  /// Computes deterministic vertical positions and fractional column widths
  /// from [timeline]'s overlap-clustered timed blocks.
  factory CalendarDayHourGridLayout.fromTimeline(
    CalendarDayTimelineData timeline, {
    double hourHeight = defaultHourHeight,
    double minBlockHeight = minVisualBlockHeight,
    double minHitHeight = minTouchTargetHeight,
  }) {
    final resolvedHourHeight = hourHeight > 0 ? hourHeight : defaultHourHeight;
    final totalHeight = (endHour - startHour) * resolvedHourHeight;
    final positioned = <CalendarDayHourGridBlock>[];
    var overlapCount = 0;

    for (var clusterIdx = 0;
        clusterIdx < timeline.timedClusters.length;
        clusterIdx++) {
      final cluster = timeline.timedClusters[clusterIdx];
      if (cluster.hasOverlap) {
        overlapCount += 1;
      }
      for (final block in cluster.blocks) {
        final safeStart = block.startMinutes.clamp(0, minutesPerDay);
        final safeEnd = math.max(
          safeStart,
          block.endMinutes.clamp(0, minutesPerDay),
        );
        final rawTop = (safeStart / 60.0) * resolvedHourHeight;
        final rawHeight = ((safeEnd - safeStart) / 60.0) * resolvedHourHeight;
        final visualHeight = math.min(
          totalHeight,
          math.max(rawHeight, minBlockHeight),
        );
        final clampedTop = math.max(
          0.0,
          math.min(rawTop, totalHeight - visualHeight),
        );

        final hitHeight = math.min(
          totalHeight,
          math.max(visualHeight, minHitHeight),
        );
        final clampedHitTop = math.max(
          0.0,
          math.min(clampedTop, totalHeight - hitHeight),
        );

        final safeLaneCount = math.max(1, block.laneCount);
        final safeLaneIndex = block.laneIndex.clamp(0, safeLaneCount - 1);
        final durationMinutes = safeEnd - safeStart;
        final startsAtMidnight = block.multiDay.isMultiDay &&
            block.multiDay.position == MultiDayEventPosition.end &&
            safeStart == 0;
        final spansToMidnight = block.multiDay.isMultiDay &&
            block.multiDay.position == MultiDayEventPosition.start &&
            safeEnd >= minutesPerDay;

        positioned.add(
          CalendarDayHourGridBlock(
            block: block,
            clusterIndex: clusterIdx,
            top: clampedTop,
            height: visualHeight,
            hitTop: clampedHitTop,
            hitHeight: hitHeight,
            leftFraction: safeLaneIndex / safeLaneCount,
            widthFraction: 1.0 / safeLaneCount,
            isShort: durationMinutes < 40 || visualHeight < 44.0,
            startsAtMidnight: startsAtMidnight,
            spansToMidnight: spansToMidnight,
          ),
        );
      }
    }

    return CalendarDayHourGridLayout(
      hourHeight: resolvedHourHeight,
      totalHeight: totalHeight,
      blocks: List<CalendarDayHourGridBlock>.unmodifiable(positioned),
      clusters: timeline.timedClusters,
      overlapClusterCount: overlapCount,
    );
  }
}
