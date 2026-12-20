import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../../../domain/notes/note_models.dart';
import '../../../domain/tasks/task_calendar_engine.dart';
import '../../../domain/tasks/task_models.dart';
import '../daily_rhythm_dashboard_widgets.dart';
import '../shared_ui_widgets.dart';
import 'calendar_event_cards.dart';
import 'calendar_header_controls.dart';

/// Selected-day schedule section shared by Month and Day views, including the
/// optional Day banner, event/task cards, and Daily Rhythm status card.
class CalendarDayScheduleSection extends StatelessWidget {
  final bool showDayBanner;
  final CalendarDate selectedDate;
  final CalendarDate today;
  final CalendarSystem primarySystem;
  final List<CalendarEventEntity> dayEvents;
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showDayBanner) ...[
          CalendarDayBanner(
            selectedDate: selectedDate,
            today: today,
            primarySystem: primarySystem,
            onStepDay: onStepDay,
          ),
          const SizedBox(height: SharedDesignTokens.spacingCompact),
        ],
        DaywellSectionHeader(
          title: 'Schedule for ${SharedDateFormatter.formatDual(selectedDate)}',
          actionLabel: onOpenTasks != null ? 'Open Tasks' : null,
          onActionPressed: onOpenTasks,
        ),
        Text(
          '${dayEvents.length} events · ${dayTasks.length} tasks',
          style: textTheme.bodySmall?.copyWith(color: semantic.textMuted),
        ),
        const SizedBox(height: SharedDesignTokens.spacingSm),
        if (dayEvents.isEmpty && dayTasks.isEmpty)
          DaywellContentState(
            status: DaywellContentStatus.empty,
            emptyIcon: Icons.calendar_month_outlined,
            emptyMessage: 'No events or tasks scheduled',
            emptySubtitle:
                'Add a calendar event or assign a due/scheduled date to a task.',
            emptyActionLabel: 'Add Event',
            onEmptyAction: onAddEvent,
          )
        else ...[
          for (final ev in dayEvents)
            CalendarEventCard(
              event: ev,
              notes: notes,
              forDate: selectedDate,
              onTap: () => onEditEvent(ev),
            ),
          for (final occ in dayTasks)
            CalendarTaskOccurrenceCard(
              occurrence: occ,
              onOpenTask: onOpenTask,
              onToggleTask: onToggleTask,
            ),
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
}
