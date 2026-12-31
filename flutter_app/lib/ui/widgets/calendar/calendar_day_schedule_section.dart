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
import 'calendar_day_hour_grid.dart';
import 'calendar_day_timeline_helper.dart';
import 'calendar_event_cards.dart';
import 'calendar_header_controls.dart';

/// Selected-day schedule section shared by Month (`showDayBanner: false`,
/// `useHourGrid: false`) and Stage 4.1 Day hour-grid view (`useHourGrid: true`).
class CalendarDayScheduleSection extends StatelessWidget {
  static const ValueKey<String> dayTimelineKey =
      ValueKey<String>('calendar_day_timeline');

  static ValueKey<String> overlapClusterKey(int index) =>
      ValueKey<String>('calendar_day_overlap_cluster_$index');

  final bool showDayBanner;

  /// When `true`, renders the Stage 4.1 vertical 24-hour grid for timed events.
  /// Defaults to [showDayBanner] so Month view's embedded schedule stays
  /// unchanged while Day view always uses the hour-grid.
  final bool useHourGrid;
  final CalendarDate selectedDate;
  final CalendarDate today;
  final CalendarSystem primarySystem;
  final List<CalendarEventEntity> dayEvents;
  final List<CalendarEventOccurrence>? dayOccurrences;
  final List<TaskCalendarOccurrence> dayTasks;
  final List<NoteEntity>? notes;
  final CalendarEventNoteIndex? eventNoteIndex;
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

  /// Optional override for deterministic current-time indicator tests.
  final LocalDateTime? currentTimeOverride;

  const CalendarDayScheduleSection({
    super.key,
    required this.showDayBanner,
    bool? useHourGrid,
    required this.selectedDate,
    required this.today,
    required this.primarySystem,
    required this.dayEvents,
    this.dayOccurrences,
    required this.dayTasks,
    this.notes,
    this.eventNoteIndex,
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
    this.currentTimeOverride,
  }) : useHourGrid = useHourGrid ?? showDayBanner;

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
        ],
        if (useHourGrid)
          _buildDayHourGridBody(
            context: context,
            timeline: timeline,
            uniqueTasks: uniqueTasks,
          )
        else ...[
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
                eventNoteIndex: eventNoteIndex,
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

  Widget _buildDayHourGridBody({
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

    final gridLayout = CalendarDayHourGridLayout.fromTimeline(timeline);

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
              eventNoteIndex: eventNoteIndex,
              forDate: selectedDate,
              onTap: () => onEditEvent(occ.event),
            ),
        ],
        if (timeline.timedClusters.isNotEmpty) ...[
          if (timeline.allDayEvents.isNotEmpty)
            const SizedBox(height: SharedDesignTokens.spacingSm),
          Row(
            children: [
              Expanded(child: _buildSectionLabel(context, 'TIMED SCHEDULE')),
              if (gridLayout.overlapClusterCount > 0)
                Text(
                  gridLayout.overlapClusterCount == 1
                      ? '1 overlap'
                      : '${gridLayout.overlapClusterCount} overlaps',
                  style: DaywellTypography.caption2(color: semantic.warning)
                      .copyWith(fontWeight: FontWeight.w600),
                ),
            ],
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          CalendarDayHourGrid(
            selectedDate: selectedDate,
            today: today,
            layout: gridLayout,
            notes: notes,
            eventNoteIndex: eventNoteIndex,
            onEditEvent: onEditEvent,
            currentTimeOverride: currentTimeOverride,
          ),
        ],
        if (uniqueTasks.isNotEmpty) ...[
          if (timeline.hasEvents)
            const SizedBox(height: SharedDesignTokens.spacingSm),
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
