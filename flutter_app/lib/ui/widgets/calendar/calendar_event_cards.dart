import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/calendar/calendar_view_helpers.dart';
import '../../../domain/notes/calendar_notes_helpers.dart';
import '../../../domain/notes/note_models.dart';
import '../../../domain/tasks/task_calendar_engine.dart';
import '../../../domain/tasks/task_models.dart';
import '../shared_ui_widgets.dart';
import 'calendar_style_helpers.dart';

/// Card presenting a single Calendar event with dual-context timing, multi-day
/// metadata, category badge, reminder indicator, and linked Notes count.
class CalendarEventCard extends StatelessWidget {
  final CalendarEventEntity event;
  final CalendarEventOccurrence? occurrence;
  final List<NoteEntity>? notes;
  final CalendarEventNoteIndex? eventNoteIndex;
  final bool showDateChip;
  final CalendarDate? forDate;
  final bool isOngoingBeforeWindow;
  final VoidCallback onTap;

  const CalendarEventCard({
    super.key,
    required this.event,
    this.occurrence,
    this.notes,
    this.eventNoteIndex,
    this.showDateChip = false,
    this.forDate,
    this.isOngoingBeforeWindow = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final accent = calendarCategoryAccentColor(context, event.category);
    final multiDay = CalendarViewHelpers.describeMultiDayEvent(
      event,
      targetDate: forDate,
      occurrenceRange: occurrence?.range,
    );

    final linkedNotesCount = eventNoteIndex != null
        ? eventNoteIndex!.countForEvent(event.id)
        : (notes != null
            ? CalendarNotesHelper.countNotesForEvent(notes!, event.id)
            : 0);

    return Padding(
      padding: const EdgeInsets.only(bottom: SharedDesignTokens.spacingSm),
      child: DaywellCard(
        borderColor: multiDay.isMultiDay
            ? colorScheme.primary.withValues(alpha: 0.45)
            : null,
        onTap: onTap,
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showDateChip) ...[
                Container(
                  width: 48,
                  padding: const EdgeInsets.symmetric(
                    vertical: SharedDesignTokens.spacingXs,
                    horizontal: 2,
                  ),
                  decoration: BoxDecoration(
                    color: semantic.surfaceSubtle,
                    borderRadius:
                        BorderRadius.circular(SharedDesignTokens.radiusSm),
                  ),
                  child: Column(
                    children: [
                      Text(
                        multiDay.startDate.gregorianShortMonthName
                            .toUpperCase(),
                        style: textTheme.labelSmall?.copyWith(
                          color: semantic.textMuted,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${multiDay.startDate.day}',
                        style: textTheme.titleSmall?.copyWith(
                          color: semantic.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (multiDay.isMultiDay)
                        Text(
                          multiDay.startDate.month == multiDay.endDate.month &&
                                  multiDay.startDate.year ==
                                      multiDay.endDate.year
                              ? '→ ${multiDay.endDate.day}'
                              : '→ ${multiDay.endDate.gregorianShortMonthName} ${multiDay.endDate.day}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DaywellTypography.caption2(
                            color: colorScheme.primary,
                          ).copyWith(fontWeight: FontWeight.w700),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: SharedDesignTokens.spacingCompact),
              ] else if (multiDay.isMultiDay) ...[
                Semantics(
                  label: multiDay.position == MultiDayEventPosition.start
                      ? 'Multi-day event starts'
                      : multiDay.position == MultiDayEventPosition.end
                          ? 'Multi-day event ends'
                          : 'Multi-day event continues',
                  child: Container(
                    width: 4,
                    height: 38,
                    margin: const EdgeInsets.only(top: 2),
                    decoration: BoxDecoration(
                      color: colorScheme.primary,
                      borderRadius: switch (multiDay.position) {
                        MultiDayEventPosition.start =>
                          const BorderRadius.vertical(top: Radius.circular(2)),
                        MultiDayEventPosition.middle => BorderRadius.zero,
                        MultiDayEventPosition.end =>
                          const BorderRadius.vertical(
                            bottom: Radius.circular(2),
                          ),
                        MultiDayEventPosition.single =>
                          BorderRadius.circular(2),
                      },
                    ),
                  ),
                ),
                const SizedBox(width: SharedDesignTokens.spacingCompact),
              ] else ...[
                Container(
                  width: 10,
                  height: 10,
                  margin: const EdgeInsets.only(top: 5),
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: SharedDesignTokens.spacingCompact),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LayoutBuilder(
                      builder: (BuildContext context, BoxConstraints box) {
                        final textScale =
                            MediaQuery.textScalerOf(context).scale(1.0);
                        final stackBadges =
                            box.maxWidth < 260 || textScale >= 1.35;
                        final titleWidget = Text(
                          event.title,
                          style: textTheme.titleSmall?.copyWith(
                            color: semantic.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        );
                        final badgeWrap = Wrap(
                          spacing: SharedDesignTokens.spacingXs,
                          runSpacing: SharedDesignTokens.spacingXs,
                          alignment: stackBadges
                              ? WrapAlignment.start
                              : WrapAlignment.end,
                          children: [
                            if (multiDay.isMultiDay)
                              DaywellStatusBadge(
                                label: isOngoingBeforeWindow
                                    ? (multiDay.dayProgressLabel != null
                                        ? 'Ongoing · ${multiDay.dayProgressLabel}'
                                        : 'Ongoing · ${multiDay.spanDays}d')
                                    : (multiDay.dayProgressLabel ??
                                        '${multiDay.spanDays}-day span'),
                                tone: DaywellStatusTone.info,
                                showIcon: false,
                              ),
                            DaywellStatusBadge(
                              label: calendarCategoryLabel(event.category),
                              tone: calendarCategoryTone(event.category),
                              showIcon: false,
                            ),
                          ],
                        );
                        if (stackBadges) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              titleWidget,
                              const SizedBox(
                                height: SharedDesignTokens.spacingXs,
                              ),
                              badgeWrap,
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: titleWidget),
                            const SizedBox(
                              width: SharedDesignTokens.spacingSm,
                            ),
                            Flexible(child: badgeWrap),
                          ],
                        );
                      },
                    ),
                    if (event.notes != null &&
                        event.notes!.trim().isNotEmpty) ...[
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
                    if (multiDay.contextTimeLabel.isNotEmpty ||
                        multiDay.isMultiDay ||
                        event.hasReminder ||
                        (event.location != null &&
                            event.location!.trim().isNotEmpty) ||
                        (event.recurrence != null &&
                            event.recurrence!.trim().isNotEmpty &&
                            event.recurrence!.trim().toLowerCase() != 'none') ||
                        linkedNotesCount > 0) ...[
                      const SizedBox(height: SharedDesignTokens.spacingXs),
                      Wrap(
                        spacing: SharedDesignTokens.spacingSm,
                        runSpacing: SharedDesignTokens.spacingXs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (multiDay.contextTimeLabel.isNotEmpty)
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
                                Flexible(
                                  child: Text(
                                    multiDay.contextTimeLabel,
                                    style: textTheme.labelSmall?.copyWith(
                                      color: semantic.textMuted,
                                    ),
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
                                Flexible(
                                  child: Text(
                                    multiDay.dateSpanLabel,
                                    style: textTheme.labelSmall?.copyWith(
                                      color: colorScheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          if (event.location != null &&
                              event.location!.trim().isNotEmpty)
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
                          if (event.recurrence != null &&
                              event.recurrence!.trim().isNotEmpty &&
                              event.recurrence!.trim().toLowerCase() != 'none')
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
                                Flexible(
                                  child: Text(
                                    event.recurrence!.trim(),
                                    style: textTheme.labelSmall?.copyWith(
                                      color: semantic.success,
                                    ),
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
                                Flexible(
                                  child: Text(
                                    'Reminder',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: colorScheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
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
                                Flexible(
                                  child: Text(
                                    '$linkedNotesCount ${linkedNotesCount == 1 ? 'note' : 'notes'}',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: colorScheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ],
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

/// Card presenting a scheduled, due, or projected recurring task occurrence
/// inside Calendar views without duplicating task storage.
class CalendarTaskOccurrenceCard extends StatelessWidget {
  final TaskCalendarOccurrence occurrence;
  final bool showDateChip;
  final void Function(String taskId)? onOpenTask;
  final void Function(TaskEntity task)? onToggleTask;

  const CalendarTaskOccurrenceCard({
    super.key,
    required this.occurrence,
    this.showDateChip = false,
    this.onOpenTask,
    this.onToggleTask,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final bool isPreview = occurrence.isProjectedOccurrence;

    final String badgeLabel;
    final DaywellStatusTone badgeTone;
    switch (occurrence.kind) {
      case TaskCalendarOccurrenceKind.dueAndScheduled:
        badgeLabel = 'Scheduled & Due';
        badgeTone = DaywellStatusTone.info;
      case TaskCalendarOccurrenceKind.scheduled:
        badgeLabel = 'Scheduled Task';
        badgeTone = DaywellStatusTone.info;
      case TaskCalendarOccurrenceKind.due:
        badgeLabel = 'Task Deadline';
        badgeTone = DaywellStatusTone.warning;
      case TaskCalendarOccurrenceKind.recurringPreview:
        badgeLabel = 'Upcoming Recurrence';
        badgeTone = DaywellStatusTone.info;
    }

    final metadataParts = <String>[];
    if (occurrence.scheduledTime != null &&
        occurrence.scheduledTime!.isNotEmpty) {
      metadataParts.add(
        occurrence.estimatedDurationMinutes != null
            ? '${occurrence.scheduledTime} · ${occurrence.estimatedDurationMinutes}m'
            : occurrence.scheduledTime!,
      );
    }
    if (occurrence.companionDueDate != null) {
      metadataParts.add('Due ${occurrence.companionDueDate!.toIsoString()}');
    }
    if (occurrence.companionScheduledDate != null) {
      metadataParts
          .add('Scheduled ${occurrence.companionScheduledDate!.toIsoString()}');
    }
    if (occurrence.recurrenceSummary != null) {
      metadataParts.add(
        isPreview && occurrence.isCompletionBasedRecurrence
            ? '${occurrence.recurrenceSummary} (est.)'
            : occurrence.recurrenceSummary!,
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: SharedDesignTokens.spacingSm),
      child: DaywellCard(
        color: isPreview ? semantic.surfaceSubtle : semantic.infoContainer,
        borderColor: isPreview ? semantic.border : semantic.info,
        onTap: onOpenTask != null
            ? () => onOpenTask!(occurrence.sourceTaskId)
            : (!isPreview && onToggleTask != null)
                ? () => onToggleTask!(occurrence.task)
                : null,
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showDateChip) ...[
                Container(
                  width: 44,
                  padding: const EdgeInsets.symmetric(
                    vertical: SharedDesignTokens.spacingXs,
                  ),
                  decoration: BoxDecoration(
                    color: semantic.card,
                    borderRadius:
                        BorderRadius.circular(SharedDesignTokens.radiusSm),
                  ),
                  child: Column(
                    children: [
                      Text(
                        occurrence.occurrenceDate.gregorianShortMonthName
                            .toUpperCase(),
                        style: textTheme.labelSmall?.copyWith(
                          color: semantic.textMuted,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${occurrence.occurrenceDate.day}',
                        style: textTheme.titleSmall?.copyWith(
                          color: semantic.info,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: SharedDesignTokens.spacingCompact),
              ] else if (isPreview) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.repeat,
                    size: DaywellIconSize.md,
                    color: semantic.transfer,
                    semanticLabel: 'Projected recurring task occurrence',
                  ),
                ),
                const SizedBox(width: SharedDesignTokens.spacingCompact),
              ] else ...[
                IconButton(
                  icon: Icon(
                    occurrence.completed
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    color: semantic.info,
                  ),
                  tooltip: occurrence.completed
                      ? 'Reopen ${occurrence.task.title}'
                      : 'Complete ${occurrence.task.title}',
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 48, minHeight: 48),
                  onPressed: onToggleTask != null
                      ? () => onToggleTask!(occurrence.task)
                      : null,
                ),
                const SizedBox(width: SharedDesignTokens.spacingXs),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            occurrence.task.title,
                            style: textTheme.titleSmall?.copyWith(
                              color: occurrence.completed
                                  ? semantic.textDisabled
                                  : isPreview
                                      ? semantic.textPrimary
                                      : semantic.onInfoContainer,
                              decoration: occurrence.completed
                                  ? TextDecoration.lineThrough
                                  : null,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: SharedDesignTokens.spacingSm),
                        DaywellStatusBadge(
                          label: badgeLabel,
                          tone: badgeTone,
                          showIcon: false,
                        ),
                      ],
                    ),
                    if (metadataParts.isNotEmpty) ...[
                      const SizedBox(height: SharedDesignTokens.spacingXs),
                      Text(
                        metadataParts.join(' · '),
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

/// Day schedule split into All-Day & Multi-Day, Timed Schedule, and Tasks.
class CalendarSplitDaySchedule extends StatelessWidget {
  final CalendarDate date;
  final List<CalendarEventEntity> events;
  final List<TaskCalendarOccurrence> dayTasks;
  final List<NoteEntity>? notes;
  final String categoryFilter;
  final String searchQuery;
  final void Function(CalendarEventEntity event) onEditEvent;
  final void Function(CalendarDate date) onAddEvent;
  final void Function(String taskId)? onOpenTask;
  final void Function(TaskEntity task)? onToggleTask;

  const CalendarSplitDaySchedule({
    super.key,
    required this.date,
    required this.events,
    required this.dayTasks,
    this.notes,
    required this.categoryFilter,
    this.searchQuery = '',
    required this.onEditEvent,
    required this.onAddEvent,
    this.onOpenTask,
    this.onToggleTask,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final split = CalendarViewHelpers.groupEventOccurrencesForDaySplit(
      events,
      date,
      categoryFilter: categoryFilter,
      searchQuery: searchQuery,
    );

    if (split.allDayOccurrences.isEmpty &&
        split.timedOccurrences.isEmpty &&
        dayTasks.isEmpty) {
      return DaywellContentState(
        status: DaywellContentStatus.empty,
        emptyIcon: Icons.calendar_month_outlined,
        emptyMessage: 'No events or tasks scheduled',
        emptySubtitle:
            'Add a calendar event or assign a due/scheduled date to a task.',
        emptyActionLabel: 'Add Event',
        onEmptyAction: () => onAddEvent(date),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (split.allDayOccurrences.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(
              bottom: SharedDesignTokens.spacingXs,
            ),
            child: Text(
              'ALL-DAY & MULTI-DAY',
              style: DaywellTypography.caption(color: semantic.textMuted)
                  .copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.6),
            ),
          ),
          for (final occ in split.allDayOccurrences)
            CalendarEventCard(
              event: occ.event,
              occurrence: occ,
              notes: notes,
              forDate: date,
              onTap: () => onEditEvent(occ.event),
            ),
        ],
        if (split.timedOccurrences.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(
              top: SharedDesignTokens.spacingXs,
              bottom: SharedDesignTokens.spacingXs,
            ),
            child: Text(
              'TIMED SCHEDULE',
              style: DaywellTypography.caption(color: semantic.textMuted)
                  .copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.6),
            ),
          ),
          for (final occ in split.timedOccurrences)
            CalendarEventCard(
              event: occ.event,
              occurrence: occ,
              notes: notes,
              forDate: date,
              onTap: () => onEditEvent(occ.event),
            ),
        ],
        if (dayTasks.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(
              top: SharedDesignTokens.spacingXs,
              bottom: SharedDesignTokens.spacingXs,
            ),
            child: Text(
              'TASKS (${dayTasks.length})',
              style: DaywellTypography.caption(color: semantic.textMuted)
                  .copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.6),
            ),
          ),
          for (final occ in dayTasks)
            CalendarTaskOccurrenceCard(
              occurrence: occ,
              onOpenTask: onOpenTask,
              onToggleTask: onToggleTask,
            ),
        ],
        if (split.allDayEvents.isEmpty &&
            split.timedEvents.isEmpty &&
            dayTasks.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: SharedDesignTokens.spacingXs),
            child: Text(
              'No calendar events on this day.',
              style: textTheme.bodySmall?.copyWith(color: semantic.textMuted),
            ),
          ),
      ],
    );
  }
}
