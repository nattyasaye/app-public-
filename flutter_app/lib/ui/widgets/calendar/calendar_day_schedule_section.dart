import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../../../domain/notes/calendar_notes_helpers.dart';
import '../../../domain/notes/note_models.dart';
import '../../../domain/tasks/task_calendar_engine.dart';
import '../../../domain/tasks/task_models.dart';
import '../daily_rhythm_dashboard_widgets.dart';
import '../shared_ui_widgets.dart';
import 'calendar_day_timeline_helper.dart';
import 'calendar_event_cards.dart';
import 'calendar_header_controls.dart';
import 'calendar_style_helpers.dart';

/// Selected-day schedule section shared by Month (`showDayBanner: false`) and
/// Stage C2.3 Day timeline view (`showDayBanner: true`).
class CalendarDayScheduleSection extends StatelessWidget {
  static const ValueKey<String> dayTimelineKey =
      ValueKey<String>('calendar_day_timeline');

  static ValueKey<String> overlapClusterKey(int index) =>
      ValueKey<String>('calendar_day_overlap_cluster_$index');

  final bool showDayBanner;
  final CalendarDate selectedDate;
  final CalendarDate today;
  final CalendarSystem primarySystem;
  final List<CalendarEventEntity> dayEvents;
  final List<CalendarEventOccurrence>? dayOccurrences;
  final List<TaskCalendarOccurrence> dayTasks;
  final List<NoteEntity>? notes;
  final bool isRhythmLoading;
  final String? rhythmErrorMessage;
  final DailyRhythmCalendarDayInspection? selectedRhythmInspection;
  final ValueChanged<int> onStepDay;
  final VoidCallback? onOpenTasks;
  final void Function(CalendarEventEntity event) onEditEvent;
  final VoidCallback onAddEvent;
  final void Function(String taskId)? onOpenTask;
  final void Function(TaskEntity task)? onToggleTask;
  final VoidCallback? onRetryRhythm;

  const CalendarDayScheduleSection({
    super.key,
    required this.showDayBanner,
    required this.selectedDate,
    required this.today,
    required this.primarySystem,
    required this.dayEvents,
    this.dayOccurrences,
    required this.dayTasks,
    this.notes,
    this.isRhythmLoading = false,
    this.rhythmErrorMessage,
    this.selectedRhythmInspection,
    required this.onStepDay,
    this.onOpenTasks,
    required this.onEditEvent,
    required this.onAddEvent,
    this.onOpenTask,
    this.onToggleTask,
    this.onRetryRhythm,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final inspection = selectedRhythmInspection;
    final errorMessage = rhythmErrorMessage;

    final effectiveOccurrences = dayOccurrences != null
        ? CalendarDayTimelineHelper.deduplicateEventOccurrences(
            dayOccurrences!,
          )
        : CalendarDayTimelineHelper.deduplicateEventOccurrences(
            dayEvents.expand((ev) {
              final onDay = ev.occurrencesOn(selectedDate);
              if (onDay.isNotEmpty) return onDay;
              return <CalendarEventOccurrence>[
                CalendarEventOccurrence(
                  event: ev,
                  startDate: ev.startDate,
                  endDate: ev.endDate ?? ev.startDate,
                ),
              ];
            }),
          );
    final timeline = CalendarDayTimelineHelper.buildDayTimelineForOccurrences(
      dayOccurrences: effectiveOccurrences,
      date: selectedDate,
    );
    final uniqueTasks = CalendarDayTimelineHelper.deduplicateTasks(dayTasks);
    final itemSummary = CalendarDayTimelineHelper.formatItemCountSummary(
      eventCount: timeline.totalEventCount,
      taskCount: uniqueTasks.length,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showDayBanner) ...[
          CalendarDayBanner(
            selectedDate: selectedDate,
            today: today,
            primarySystem: primarySystem,
            onStepDay: onStepDay,
            itemSummary: itemSummary,
            onOpenTasks: onOpenTasks,
            onAddEvent: (timeline.hasEvents || uniqueTasks.isNotEmpty)
                ? onAddEvent
                : null,
          ),
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          _buildDayTimelineBody(
            context: context,
            timeline: timeline,
            uniqueTasks: uniqueTasks,
          ),
        ] else ...[
          DaywellSectionHeader(
            title:
                'Schedule for ${SharedDateFormatter.formatDual(selectedDate)}',
            actionLabel: onOpenTasks != null ? 'Open Tasks' : null,
            onActionPressed: onOpenTasks,
          ),
          Text(
            itemSummary,
            style: textTheme.bodySmall?.copyWith(color: semantic.textMuted),
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          if (!timeline.hasEvents && uniqueTasks.isEmpty)
            DaywellContentState(
              status: DaywellContentStatus.empty,
              emptyIcon: Icons.calendar_month_outlined,
              emptyMessage: 'No events or tasks scheduled',
              emptySubtitle:
                  'Add a calendar event or assign a due/scheduled date to a '
                  'task.',
              emptyActionLabel: 'Add Event',
              onEmptyAction: onAddEvent,
            )
          else ...[
            for (final occ in effectiveOccurrences)
              CalendarEventCard(
                event: occ.event,
                occurrence: occ,
                notes: notes,
                forDate: selectedDate,
                onTap: () => onEditEvent(occ.event),
              ),
            for (final occ in uniqueTasks)
              CalendarTaskOccurrenceCard(
                occurrence: occ,
                onOpenTask: onOpenTask,
                onToggleTask: onToggleTask,
              ),
          ],
        ],
        if (isRhythmLoading && inspection == null) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          const DaywellCard(
            padding: EdgeInsets.all(SharedDesignTokens.spacingCompact),
            child: DaywellLoadingIndicator(
              label: 'Loading Daily Rhythm history...',
            ),
          ),
        ] else if (errorMessage != null && errorMessage.trim().isNotEmpty) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DaywellStatusBanner(
            tone: DaywellStatusTone.error,
            title: 'Unable to load Daily Rhythm history',
            message: errorMessage,
            actionLabel: onRetryRhythm != null ? 'Retry' : null,
            onActionPressed: onRetryRhythm,
          ),
        ] else if (inspection != null) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DailyRhythmCalendarDetailCard(inspection: inspection),
        ],
      ],
    );
  }

  Widget _buildDayTimelineBody({
    required BuildContext context,
    required CalendarDayTimelineData timeline,
    required List<TaskCalendarOccurrence> uniqueTasks,
  }) {
    final semantic = context.daywellColors;

    if (!timeline.hasEvents && uniqueTasks.isEmpty) {
      return DaywellContentState(
        key: dayTimelineKey,
        status: DaywellContentStatus.empty,
        emptyIcon: Icons.calendar_today_outlined,
        emptyMessage: 'Your day is open',
        emptySubtitle:
            'No events or tasks are scheduled. Add an event to build your day.',
        emptyActionLabel: 'Add Event',
        onEmptyAction: onAddEvent,
      );
    }

    return Column(
      key: dayTimelineKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (timeline.allDayEvents.isNotEmpty) ...[
          _buildSectionLabel(context, 'ALL-DAY & MULTI-DAY'),
          const SizedBox(height: SharedDesignTokens.spacingXs),
          for (final occ in timeline.allDayOccurrences)
            CalendarEventCard(
              event: occ.event,
              occurrence: occ,
              notes: notes,
              forDate: selectedDate,
              onTap: () => onEditEvent(occ.event),
            ),
        ],
        if (timeline.timedClusters.isNotEmpty) ...[
          if (timeline.allDayEvents.isNotEmpty)
            const SizedBox(height: SharedDesignTokens.spacingXs),
          _buildSectionLabel(context, 'TIMED SCHEDULE'),
          const SizedBox(height: SharedDesignTokens.spacingXs),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final useSideBySideLanes = constraints.maxWidth >= 520.0;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < timeline.timedClusters.length; i++)
                    _TimelineClusterRow(
                      key: timeline.timedClusters[i].hasOverlap
                          ? overlapClusterKey(i)
                          : null,
                      cluster: timeline.timedClusters[i],
                      isLastCluster: i == timeline.timedClusters.length - 1,
                      useSideBySideLanes: useSideBySideLanes,
                      notes: notes,
                      onEditEvent: onEditEvent,
                    ),
                ],
              );
            },
          ),
        ],
        if (uniqueTasks.isNotEmpty) ...[
          if (timeline.hasEvents)
            const SizedBox(height: SharedDesignTokens.spacingXs),
          _buildSectionLabel(context, 'TASKS (${uniqueTasks.length})'),
          const SizedBox(height: SharedDesignTokens.spacingXs),
          for (final occ in uniqueTasks)
            CalendarTaskOccurrenceCard(
              occurrence: occ,
              onOpenTask: onOpenTask,
              onToggleTask: onToggleTask,
            ),
        ],
        if (!timeline.hasEvents && uniqueTasks.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: SharedDesignTokens.spacingXs),
            child: Text(
              'No calendar events on this day.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: semantic.textMuted,
                  ),
            ),
          ),
      ],
    );
  }

  Widget _buildSectionLabel(BuildContext context, String text) {
    final semantic = context.daywellColors;
    return Semantics(
      header: true,
      child: Text(
        text,
        style: DaywellTypography.caption(color: semantic.textMuted).copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class _TimelineClusterRow extends StatelessWidget {
  final CalendarTimelineCluster cluster;
  final bool isLastCluster;
  final bool useSideBySideLanes;
  final List<NoteEntity>? notes;
  final void Function(CalendarEventEntity event) onEditEvent;

  const _TimelineClusterRow({
    super.key,
    required this.cluster,
    required this.isLastCluster,
    required this.useSideBySideLanes,
    required this.notes,
    required this.onEditEvent,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;

    if (!cluster.hasOverlap) {
      final block = cluster.blocks.single;
      return _SingleTimelineRow(
        block: block,
        isLast: isLastCluster,
        notes: notes,
        onTap: () => onEditEvent(block.event),
      );
    }

    final showLanes = useSideBySideLanes && cluster.laneCount <= 3;

    return Padding(
      padding: EdgeInsets.only(
        bottom: isLastCluster ? 0 : SharedDesignTokens.spacingSm,
      ),
      child: Container(
        padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
        decoration: BoxDecoration(
          color: semantic.surfaceSubtle,
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusMd),
          border: Border.all(
            color: semantic.warning.withValues(alpha: 0.45),
            width: 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(
                bottom: SharedDesignTokens.spacingXs,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.layers_outlined,
                    size: DaywellIconSize.xs,
                    color: semantic.warning,
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingXs),
                  Expanded(
                    child: Text(
                      'Overlap · ${cluster.blocks.length} events',
                      style: textTheme.labelSmall?.copyWith(
                        color: semantic.warning,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (showLanes)
              _buildLaneBoard(context)
            else
              for (var i = 0; i < cluster.blocks.length; i++)
                Padding(
                  padding: EdgeInsets.only(
                    bottom: i == cluster.blocks.length - 1
                        ? 0
                        : SharedDesignTokens.spacingXs,
                  ),
                  child: _TimelineEventCard(
                    block: cluster.blocks[i],
                    notes: notes,
                    showTimeInCard: true,
                    showOverlapBadge: true,
                    onTap: () => onEditEvent(cluster.blocks[i].event),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _buildLaneBoard(BuildContext context) {
    final lanes = List<List<CalendarTimelineBlock>>.generate(
      cluster.laneCount,
      (_) => <CalendarTimelineBlock>[],
    );
    for (final block in cluster.blocks) {
      lanes[block.laneIndex].add(block);
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var laneIdx = 0; laneIdx < lanes.length; laneIdx++) ...[
          if (laneIdx > 0) const SizedBox(width: SharedDesignTokens.spacingSm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < lanes[laneIdx].length; i++)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: i == lanes[laneIdx].length - 1
                          ? 0
                          : SharedDesignTokens.spacingXs,
                    ),
                    child: _TimelineEventCard(
                      block: lanes[laneIdx][i],
                      notes: notes,
                      showTimeInCard: true,
                      showOverlapBadge: false,
                      onTap: () => onEditEvent(lanes[laneIdx][i].event),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _SingleTimelineRow extends StatelessWidget {
  final CalendarTimelineBlock block;
  final bool isLast;
  final List<NoteEntity>? notes;
  final VoidCallback onTap;

  const _SingleTimelineRow({
    required this.block,
    required this.isLast,
    required this.notes,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final accent = calendarCategoryAccentColor(context, block.event.category);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 50,
            child: Padding(
              padding: const EdgeInsets.only(top: 10, right: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      block.startLabel,
                      maxLines: 1,
                      style: textTheme.labelMedium?.copyWith(
                        color: semantic.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (block.endLabel != null) ...[
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        block.endLabel!,
                        maxLines: 1,
                        style: textTheme.labelSmall?.copyWith(
                          color: semantic.textMuted,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          SizedBox(
            width: 16,
            child: Column(
              children: [
                const SizedBox(height: 15),
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.only(top: 4),
                      color: semantic.divider,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: SharedDesignTokens.spacingXs),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                bottom: isLast ? 0 : SharedDesignTokens.spacingSm,
              ),
              child: _TimelineEventCard(
                block: block,
                notes: notes,
                showTimeInCard: false,
                showOverlapBadge: false,
                onTap: onTap,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TimelineEventCard extends StatelessWidget {
  final CalendarTimelineBlock block;
  final List<NoteEntity>? notes;
  final bool showTimeInCard;
  final bool showOverlapBadge;
  final VoidCallback onTap;

  const _TimelineEventCard({
    required this.block,
    required this.notes,
    required this.showTimeInCard,
    required this.showOverlapBadge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final event = block.event;
    final multiDay = block.multiDay;
    final accent = calendarCategoryAccentColor(context, event.category);
    final linkedNotesCount = notes != null
        ? CalendarNotesHelper.countNotesForEvent(notes!, event.id)
        : 0;
    final hasRecurrence = event.recurrence != null &&
        event.recurrence!.trim().isNotEmpty &&
        event.recurrence!.trim().toLowerCase() != 'none';
    final hasLocation =
        event.location != null && event.location!.trim().isNotEmpty;
    final hasNotes = event.notes != null && event.notes!.trim().isNotEmpty;

    final String timeSummary;
    if (multiDay.isMultiDay) {
      timeSummary = multiDay.contextTimeLabel;
    } else if (block.endLabel != null) {
      timeSummary = '${block.startLabel} – ${block.endLabel}';
    } else {
      timeSummary = block.startLabel;
    }

    return DaywellCard(
      borderColor: multiDay.isMultiDay
          ? colorScheme.primary.withValues(alpha: 0.45)
          : showOverlapBadge
              ? semantic.warning.withValues(alpha: 0.45)
              : null,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(
        horizontal: SharedDesignTokens.spacingCompact,
        vertical: SharedDesignTokens.spacingSm,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 3.5,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: SharedDesignTokens.spacingSm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            event.title,
                            style: textTheme.titleSmall?.copyWith(
                              color: semantic.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: SharedDesignTokens.spacingXs),
                        Wrap(
                          spacing: SharedDesignTokens.spacingXs,
                          runSpacing: SharedDesignTokens.spacingXs,
                          alignment: WrapAlignment.end,
                          children: [
                            if (showOverlapBadge)
                              const DaywellStatusBadge(
                                label: 'Overlaps',
                                tone: DaywellStatusTone.warning,
                                showIcon: false,
                              ),
                            if (multiDay.isMultiDay)
                              DaywellStatusBadge(
                                label: multiDay.dayProgressLabel ??
                                    '${multiDay.spanDays}-day span',
                                tone: DaywellStatusTone.info,
                                showIcon: false,
                              ),
                            DaywellStatusBadge(
                              label: calendarCategoryLabel(event.category),
                              tone: calendarCategoryTone(event.category),
                              showIcon: false,
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (showTimeInCard ||
                        multiDay.isMultiDay ||
                        hasLocation ||
                        hasRecurrence ||
                        event.hasReminder ||
                        linkedNotesCount > 0) ...[
                      const SizedBox(height: SharedDesignTokens.spacingXs),
                      Wrap(
                        spacing: SharedDesignTokens.spacingSm,
                        runSpacing: SharedDesignTokens.spacingXs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (showTimeInCard || multiDay.isMultiDay)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.schedule_outlined,
                                  size: DaywellIconSize.xs,
                                  color: semantic.textMuted,
                                ),
                                const SizedBox(
                                  width: SharedDesignTokens.spacingXs,
                                ),
                                Text(
                                  timeSummary,
                                  style: textTheme.labelSmall?.copyWith(
                                    color: semantic.textMuted,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          if (multiDay.isMultiDay)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.date_range_outlined,
                                  size: DaywellIconSize.xs,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(
                                  width: SharedDesignTokens.spacingXs,
                                ),
                                Text(
                                  multiDay.dateSpanLabel,
                                  style: textTheme.labelSmall?.copyWith(
                                    color: colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          if (hasLocation)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.location_on_outlined,
                                  size: DaywellIconSize.xs,
                                  color: semantic.textMuted,
                                ),
                                const SizedBox(
                                  width: SharedDesignTokens.spacingXs,
                                ),
                                Flexible(
                                  child: Text(
                                    event.location!.trim(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.labelSmall?.copyWith(
                                      color: semantic.textMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          if (hasRecurrence)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.repeat,
                                  size: DaywellIconSize.xs,
                                  color: semantic.success,
                                ),
                                const SizedBox(
                                  width: SharedDesignTokens.spacingXs,
                                ),
                                Text(
                                  event.recurrence!.trim(),
                                  style: textTheme.labelSmall?.copyWith(
                                    color: semantic.success,
                                  ),
                                ),
                              ],
                            ),
                          if (event.hasReminder)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.notifications_active_outlined,
                                  size: DaywellIconSize.xs,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(
                                  width: SharedDesignTokens.spacingXs,
                                ),
                                Text(
                                  'Reminder',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          if (linkedNotesCount > 0)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.note_alt_outlined,
                                  size: DaywellIconSize.xs,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(
                                  width: SharedDesignTokens.spacingXs,
                                ),
                                Text(
                                  '$linkedNotesCount '
                                  '${linkedNotesCount == 1 ? 'note' : 'notes'}',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ],
                    if (hasNotes) ...[
                      const SizedBox(height: SharedDesignTokens.spacingXs),
                      Text(
                        event.notes!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: semantic.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
