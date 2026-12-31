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
import '../../../domain/tasks/task_recurrence_engine.dart';
import '../shared_ui_widgets.dart';
import 'calendar_style_helpers.dart';

/// Compact, lazily rendered full-repository Calendar search results view.
///
/// Displays matching persisted [CalendarEventEntity] records and matching
/// Calendar-linked [TaskEntity] records across all dates (not limited to the
/// visible Month, Week, Day, or Agenda window), preserving dual
/// Ethiopian/Gregorian date identity, multi-day spans, and single-entry
/// recurrence context without duplicating projected occurrences.
class CalendarSearchResultsView extends StatelessWidget {
  static const ValueKey<String> listKey =
      ValueKey<String>('calendar_search_results_list');
  static const ValueKey<String> summaryKey =
      ValueKey<String>('calendar_search_results_summary');

  static ValueKey<String> eventCardKey(String eventId) =>
      ValueKey<String>('calendar_search_event_$eventId');
  static ValueKey<String> taskCardKey(String taskId) =>
      ValueKey<String>('calendar_search_task_$taskId');

  final String query;
  final List<CalendarEventEntity> events;
  final List<TaskEntity> tasks;
  final CalendarSystem primarySystem;
  final List<NoteEntity>? notes;
  final CalendarEventNoteIndex? eventNoteIndex;
  final bool isLoading;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final VoidCallback? onClearSearch;
  final void Function(CalendarEventEntity event, CalendarDate targetDate)
      onSelectEvent;
  final void Function(TaskEntity task, CalendarDate targetDate)? onSelectTask;

  const CalendarSearchResultsView({
    super.key,
    required this.query,
    required this.events,
    required this.tasks,
    required this.primarySystem,
    this.notes,
    this.eventNoteIndex,
    this.isLoading = false,
    this.errorMessage,
    this.onRetry,
    this.onClearSearch,
    required this.onSelectEvent,
    this.onSelectTask,
  });

  @override
  Widget build(BuildContext context) {
    final trimmedQuery = query.trim();
    if (isLoading) {
      return const DaywellContentState(
        status: DaywellContentStatus.loading,
        loadingLabel: 'Searching calendar...',
        statePadding: EdgeInsets.all(SharedDesignTokens.spacingLg),
      );
    }

    final cleanError = errorMessage?.trim();
    if (cleanError != null && cleanError.isNotEmpty) {
      return Center(
        child: DaywellContentState(
          status: DaywellContentStatus.error,
          errorTitle: 'Could not search calendar',
          errorMessage: cleanError,
          retryLabel: 'Retry',
          onRetry: onRetry,
          statePadding: const EdgeInsets.all(SharedDesignTokens.spacingLg),
        ),
      );
    }

    final totalCount = events.length + tasks.length;
    if (totalCount == 0) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(SharedDesignTokens.spacingLg),
          child: DaywellContentState(
            status: DaywellContentStatus.empty,
            emptyIcon: DaywellIcons.search,
            emptyMessage: 'No matching events or tasks',
            emptySubtitle: trimmedQuery.isEmpty
                ? 'Type a title, note, or location to search saved Calendar entries.'
                : 'No saved Calendar entries match "$trimmedQuery".',
            emptyActionLabel: onClearSearch != null && trimmedQuery.isNotEmpty
                ? 'Clear search'
                : null,
            onEmptyAction: onClearSearch,
          ),
        ),
      );
    }

    final rows = <_SearchRowItem>[
      _SearchRowItem.summary(
        eventCount: events.length,
        taskCount: tasks.length,
        query: trimmedQuery,
      ),
      if (events.isNotEmpty) ...[
        _SearchRowItem.header('EVENTS (${events.length})'),
        for (final ev in events) _SearchRowItem.event(ev),
      ],
      if (tasks.isNotEmpty) ...[
        _SearchRowItem.header('TASKS (${tasks.length})'),
        for (final task in tasks) _SearchRowItem.task(task),
      ],
    ];

    return ListView.builder(
      key: listKey,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(
        SharedDesignTokens.spacingMd,
        SharedDesignTokens.spacingSm,
        SharedDesignTokens.spacingMd,
        SharedDesignTokens.spacingXl,
      ),
      itemCount: rows.length,
      itemBuilder: (BuildContext context, int index) {
        final item = rows[index];
        return Center(
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: SizedBox(
              width: double.infinity,
              child: _buildRow(context, item),
            ),
          ),
        );
      },
    );
  }

  Widget _buildRow(BuildContext context, _SearchRowItem item) {
    final semantic = context.daywellColors;
    switch (item.kind) {
      case _SearchRowKind.summary:
        final summaryParts = <String>[];
        if (item.eventCount > 0) {
          summaryParts.add(
            '${item.eventCount} ${item.eventCount == 1 ? 'event' : 'events'}',
          );
        }
        if (item.taskCount > 0) {
          summaryParts.add(
            '${item.taskCount} ${item.taskCount == 1 ? 'task' : 'tasks'}',
          );
        }
        return Padding(
          key: summaryKey,
          padding: const EdgeInsets.only(bottom: SharedDesignTokens.spacingXs),
          child: Semantics(
            liveRegion: true,
            label: '${summaryParts.join(', ')} found for ${item.query}',
            child: Text(
              '${summaryParts.join(' · ')} for "${item.query}"',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: DaywellTypography.footnote(color: semantic.textSecondary),
            ),
          ),
        );
      case _SearchRowKind.header:
        return Padding(
          padding: const EdgeInsets.only(
            top: SharedDesignTokens.spacingSm,
            bottom: SharedDesignTokens.spacingXs,
          ),
          child: Semantics(
            header: true,
            child: Text(
              item.headerLabel!,
              style: DaywellTypography.caption(color: semantic.textMuted)
                  .copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.6),
            ),
          ),
        );
      case _SearchRowKind.event:
        final event = item.event!;
        final occurrence = CalendarViewHelpers.buildPersistedOccurrence(event);
        return _CalendarSearchEventCard(
          key: eventCardKey(event.id),
          event: event,
          occurrence: occurrence,
          primarySystem: primarySystem,
          notes: notes,
          eventNoteIndex: eventNoteIndex,
          onTap: () => onSelectEvent(event, occurrence.startDate),
        );
      case _SearchRowKind.task:
        final task = item.task!;
        final primaryDate =
            TaskCalendarEngine.getTaskPrimaryCalendarDate(task)!;
        final selectTask = onSelectTask;
        return _CalendarSearchTaskCard(
          key: taskCardKey(task.id),
          task: task,
          targetDate: primaryDate,
          primarySystem: primarySystem,
          onTap:
              selectTask != null ? () => selectTask(task, primaryDate) : null,
        );
    }
  }
}

enum _SearchRowKind { summary, header, event, task }

class _SearchRowItem {
  final _SearchRowKind kind;
  final int eventCount;
  final int taskCount;
  final String query;
  final String? headerLabel;
  final CalendarEventEntity? event;
  final TaskEntity? task;

  const _SearchRowItem._({
    required this.kind,
    this.eventCount = 0,
    this.taskCount = 0,
    this.query = '',
    this.headerLabel,
    this.event,
    this.task,
  });

  factory _SearchRowItem.summary({
    required int eventCount,
    required int taskCount,
    required String query,
  }) =>
      _SearchRowItem._(
        kind: _SearchRowKind.summary,
        eventCount: eventCount,
        taskCount: taskCount,
        query: query,
      );

  factory _SearchRowItem.header(String label) =>
      _SearchRowItem._(kind: _SearchRowKind.header, headerLabel: label);

  factory _SearchRowItem.event(CalendarEventEntity event) =>
      _SearchRowItem._(kind: _SearchRowKind.event, event: event);

  factory _SearchRowItem.task(TaskEntity task) =>
      _SearchRowItem._(kind: _SearchRowKind.task, task: task);
}

class _CalendarSearchEventCard extends StatelessWidget {
  final CalendarEventEntity event;
  final CalendarEventOccurrence occurrence;
  final CalendarSystem primarySystem;
  final List<NoteEntity>? notes;
  final CalendarEventNoteIndex? eventNoteIndex;
  final VoidCallback onTap;

  const _CalendarSearchEventCard({
    super.key,
    required this.event,
    required this.occurrence,
    required this.primarySystem,
    this.notes,
    this.eventNoteIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final accent = calendarCategoryAccentColor(context, event.category);
    final dualDates = CalendarViewHelpers.formatDualDateSpanForSystem(
      occurrence.startDate,
      occurrence.endDate,
      primarySystem,
    );
    final multiDay = CalendarViewHelpers.describeMultiDayEvent(
      event,
      occurrenceRange: occurrence.range,
    );
    final linkedNotesCount = eventNoteIndex != null
        ? eventNoteIndex!.countForEvent(event.id)
        : (notes != null
            ? CalendarNotesHelper.countNotesForEvent(notes!, event.id)
            : 0);
    final normalizedRecurrence = CalendarEventRecurrence.normalize(
      event.recurrence,
    );
    final recurrenceLabel =
        normalizedRecurrence != null ? 'Repeats $normalizedRecurrence' : null;
    final String cleanLocation = event.location?.trim() ?? '';
    final bool hasLocation = cleanLocation.isNotEmpty;
    final String cleanNotes = event.notes?.trim() ?? '';
    final bool hasNotes = cleanNotes.isNotEmpty;

    final semanticParts = <String>[
      event.title,
      dualDates.primary,
      dualDates.secondary,
      if (multiDay.isMultiDay) '${multiDay.spanDays}-day span',
      if (multiDay.contextTimeLabel.isNotEmpty) multiDay.contextTimeLabel,
      if (hasLocation) cleanLocation,
      if (recurrenceLabel != null) recurrenceLabel,
      calendarCategoryLabel(event.category),
      'Tap to view on Calendar',
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: SharedDesignTokens.spacingSm),
      child: Semantics(
        button: true,
        label: semanticParts.join(', '),
        excludeSemantics: true,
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
                Container(
                  width: multiDay.isMultiDay ? 4 : 10,
                  height: multiDay.isMultiDay ? 40 : 10,
                  margin: EdgeInsets.only(top: multiDay.isMultiDay ? 2 : 5),
                  decoration: BoxDecoration(
                    color: multiDay.isMultiDay ? colorScheme.primary : accent,
                    borderRadius:
                        multiDay.isMultiDay ? BorderRadius.circular(2) : null,
                    shape: multiDay.isMultiDay
                        ? BoxShape.rectangle
                        : BoxShape.circle,
                  ),
                ),
                const SizedBox(width: SharedDesignTokens.spacingCompact),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LayoutBuilder(
                        builder: (BuildContext context, BoxConstraints box) {
                          final textScale =
                              MediaQuery.textScalerOf(context).scale(1.0);
                          final stackBadges =
                              box.maxWidth < 320 || textScale >= 1.3;
                          final titleText = Text(
                            event.title,
                            style: textTheme.titleSmall?.copyWith(
                              color: semantic.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          );
                          final badges = Wrap(
                            spacing: SharedDesignTokens.spacingXs,
                            runSpacing: SharedDesignTokens.spacingXs,
                            alignment: stackBadges
                                ? WrapAlignment.start
                                : WrapAlignment.end,
                            children: [
                              if (multiDay.isMultiDay)
                                DaywellStatusBadge(
                                  label: '${multiDay.spanDays}-day span',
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
                                titleText,
                                const SizedBox(
                                  height: SharedDesignTokens.spacingXs,
                                ),
                                badges,
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: titleText),
                              const SizedBox(
                                width: SharedDesignTokens.spacingSm,
                              ),
                              Flexible(child: badges),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 2),
                      Text(
                        dualDates.primary,
                        style: DaywellTypography.caption1(
                          color: colorScheme.primary,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        dualDates.secondary,
                        style: DaywellTypography.caption2(
                          color: semantic.textMuted,
                        ),
                      ),
                      if (hasNotes) ...[
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        Text(
                          cleanNotes,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                          ),
                        ),
                      ],
                      const SizedBox(height: SharedDesignTokens.spacingXs),
                      Wrap(
                        spacing: SharedDesignTokens.spacingSm,
                        runSpacing: SharedDesignTokens.spacingXs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (multiDay.contextTimeLabel.isNotEmpty)
                            _SearchMetaChip(
                              icon: DaywellIcons.time,
                              label: multiDay.contextTimeLabel,
                              color: semantic.textMuted,
                            ),
                          if (hasLocation)
                            _SearchMetaChip(
                              icon: Icons.location_on_outlined,
                              label: cleanLocation,
                              color: semantic.textMuted,
                              maxWidth: 200,
                            ),
                          if (recurrenceLabel != null)
                            _SearchMetaChip(
                              icon: Icons.repeat,
                              label: recurrenceLabel,
                              color: semantic.success,
                            ),
                          if (event.hasReminder)
                            _SearchMetaChip(
                              icon: Icons.notifications_active_outlined,
                              label: 'Reminder',
                              color: colorScheme.primary,
                            ),
                          if (linkedNotesCount > 0)
                            _SearchMetaChip(
                              icon: DaywellIcons.noteEdit,
                              label:
                                  '$linkedNotesCount ${linkedNotesCount == 1 ? 'note' : 'notes'}',
                              color: colorScheme.primary,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CalendarSearchTaskCard extends StatelessWidget {
  final TaskEntity task;
  final CalendarDate targetDate;
  final CalendarSystem primarySystem;
  final VoidCallback? onTap;

  const _CalendarSearchTaskCard({
    super.key,
    required this.task,
    required this.targetDate,
    required this.primarySystem,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final dualDates = CalendarViewHelpers.formatDualDateSpanForSystem(
      targetDate,
      targetDate,
      primarySystem,
    );
    final dateKindLabel = task.scheduledDate != null &&
            task.dueDate != null &&
            task.scheduledDate == task.dueDate
        ? 'Scheduled & Due'
        : task.scheduledDate != null
            ? 'Scheduled'
            : 'Due';
    final recConfig = TaskRecurrenceEngine.resolveEffectiveConfig(task);
    final recSummary = recConfig != null
        ? TaskRecurrenceEngine.formatSummary(recConfig).trim()
        : '';
    final String cleanDescription = task.description?.trim() ?? '';
    final bool hasDescription = cleanDescription.isNotEmpty;

    final semanticParts = <String>[
      task.title,
      task.isCompleted ? 'Completed task' : 'Task',
      '$dateKindLabel ${dualDates.primary}',
      dualDates.secondary,
      if (recSummary.isNotEmpty) recSummary,
      if (onTap != null) 'Tap to open task on Calendar',
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: SharedDesignTokens.spacingSm),
      child: Semantics(
        button: onTap != null,
        label: semanticParts.join(', '),
        excludeSemantics: true,
        child: DaywellCard(
          color: semantic.infoContainer,
          borderColor: semantic.info.withValues(alpha: 0.45),
          onTap: onTap,
          padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    task.isCompleted
                        ? DaywellIcons.checkCircle
                        : DaywellIcons.radioUnchecked,
                    size: DaywellIconSize.md,
                    color: semantic.info,
                  ),
                ),
                const SizedBox(width: SharedDesignTokens.spacingCompact),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LayoutBuilder(
                        builder: (BuildContext context, BoxConstraints box) {
                          final textScale =
                              MediaQuery.textScalerOf(context).scale(1.0);
                          final stackBadge =
                              box.maxWidth < 320 || textScale >= 1.3;
                          final titleText = Text(
                            task.title,
                            style: textTheme.titleSmall?.copyWith(
                              color: task.isCompleted
                                  ? semantic.textDisabled
                                  : semantic.onInfoContainer,
                              decoration: task.isCompleted
                                  ? TextDecoration.lineThrough
                                  : null,
                              fontWeight: FontWeight.w600,
                            ),
                          );
                          final badge = DaywellStatusBadge(
                            label: dateKindLabel,
                            tone: task.scheduledDate != null
                                ? DaywellStatusTone.info
                                : DaywellStatusTone.warning,
                            showIcon: false,
                          );
                          if (stackBadge) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                titleText,
                                const SizedBox(
                                  height: SharedDesignTokens.spacingXs,
                                ),
                                badge,
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: titleText),
                              const SizedBox(
                                width: SharedDesignTokens.spacingSm,
                              ),
                              Flexible(child: badge),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 2),
                      Text(
                        dualDates.primary,
                        style: DaywellTypography.caption1(
                          color: semantic.info,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        dualDates.secondary,
                        style: DaywellTypography.caption2(
                          color: semantic.textMuted,
                        ),
                      ),
                      if (hasDescription) ...[
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        Text(
                          cleanDescription,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                          ),
                        ),
                      ],
                      if ((task.scheduledTime != null &&
                              task.scheduledTime!.trim().isNotEmpty) ||
                          recSummary.isNotEmpty) ...[
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        Wrap(
                          spacing: SharedDesignTokens.spacingSm,
                          runSpacing: SharedDesignTokens.spacingXs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (task.scheduledTime != null &&
                                task.scheduledTime!.trim().isNotEmpty)
                              _SearchMetaChip(
                                icon: DaywellIcons.time,
                                label: task.estimatedDurationMinutes != null
                                    ? '${task.scheduledTime} · ${task.estimatedDurationMinutes}m'
                                    : task.scheduledTime!,
                                color: semantic.textMuted,
                              ),
                            if (recSummary.isNotEmpty)
                              _SearchMetaChip(
                                icon: Icons.repeat,
                                label: recSummary,
                                color: semantic.transfer,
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
      ),
    );
  }
}

class _SearchMetaChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final double? maxWidth;

  const _SearchMetaChip({
    required this.icon,
    required this.label,
    required this.color,
    this.maxWidth,
  });

  @override
  Widget build(BuildContext context) {
    final textWidget = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: DaywellIconSize.xs, color: color),
        const SizedBox(width: SharedDesignTokens.spacingXs),
        if (maxWidth != null)
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth!),
            child: textWidget,
          )
        else
          Flexible(child: textWidget),
      ],
    );
  }
}
