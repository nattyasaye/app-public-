import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/calendar/calendar_view_helpers.dart';
import '../../../domain/notes/note_models.dart';
import '../../../domain/tasks/task_calendar_engine.dart';
import '../../../domain/tasks/task_models.dart';
import '../shared_ui_widgets.dart';
import 'calendar_event_cards.dart';

/// 30-day Agenda window view with live search, earlier/later jump controls,
/// and chronological event + task listing.
class CalendarAgendaView extends StatelessWidget {
  final TextEditingController searchController;
  final String searchQuery;
  final CalendarDate agendaAnchorDate;
  final CalendarDate selectedDate;
  final CalendarDate today;
  final List<CalendarEventEntity> events;
  final List<TaskEntity> allTasks;
  final List<NoteEntity>? notes;
  final String effectiveCategoryFilter;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<CalendarDate> onAgendaAnchorChanged;
  final void Function(CalendarEventEntity event) onEditEvent;
  final VoidCallback onAddEvent;
  final void Function(String taskId)? onOpenTask;
  final void Function(TaskEntity task)? onToggleTask;
  final bool showSearchField;

  const CalendarAgendaView({
    super.key,
    required this.searchController,
    required this.searchQuery,
    required this.agendaAnchorDate,
    required this.selectedDate,
    required this.today,
    required this.events,
    required this.allTasks,
    this.notes,
    required this.effectiveCategoryFilter,
    required this.onSearchChanged,
    required this.onAgendaAnchorChanged,
    required this.onEditEvent,
    required this.onAddEvent,
    this.onOpenTask,
    this.onToggleTask,
    this.showSearchField = true,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final query = searchQuery.trim().toLowerCase();

    final agendaRange = CalendarViewHelpers.buildAgendaWindowRange(
      agendaAnchorDate,
    );
    final agendaEventResult = CalendarViewHelpers.filterEventsForAgenda(
      events: events,
      range: agendaRange,
      categoryFilter: effectiveCategoryFilter,
      searchQuery: searchQuery,
    );
    var agendaTasks = TaskCalendarEngine.projectTasksForDateRange(
      allTasks,
      agendaRange,
    );

    if (query.isNotEmpty) {
      agendaTasks = agendaTasks.where(
        (t) {
          final title = t.task.title.toLowerCase();
          final rec = t.recurrenceSummary?.toLowerCase();
          final inRec = rec != null && rec.contains(query);
          return title.contains(query) || inRec;
        },
      ).toList();
    }

    final combined = <({
      String sortDate,
      int kindOrder,
      String sortTime,
      CalendarEventEntity? event,
      bool continuesFromBeforeWindow,
      TaskCalendarOccurrence? occ,
    })>[
      for (final entry in agendaEventResult.inRange)
        (
          sortDate: entry.effectiveSortDateIso,
          kindOrder: 0,
          sortTime: entry.event.isAllDay
              ? '00:00'
              : (entry.event.startTime ?? '00:00'),
          event: entry.event,
          continuesFromBeforeWindow: entry.continuesFromBeforeWindow,
          occ: null,
        ),
      for (final occ in agendaTasks)
        (
          sortDate: occ.occurrenceDateIso,
          kindOrder: 1,
          sortTime: occ.scheduledTime ?? '23:59',
          event: null,
          continuesFromBeforeWindow: false,
          occ: occ,
        ),
    ];
    combined.sort((a, b) {
      final dc = a.sortDate.compareTo(b.sortDate);
      if (dc != 0) return dc;
      final kc = a.kindOrder.compareTo(b.kindOrder);
      if (kc != 0) return kc;
      return a.sortTime.compareTo(b.sortTime);
    });

    final hasOutsideWindow =
        agendaEventResult.earlierCount > 0 || agendaEventResult.laterCount > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showSearchField) ...[
          DaywellSearchField(
            controller: searchController,
            hintText: 'Search events & tasks in window...',
            onChanged: onSearchChanged,
          ),
          const SizedBox(height: SharedDesignTokens.spacingCompact),
        ],
        Container(
          padding: const EdgeInsets.only(bottom: SharedDesignTokens.spacingXs),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: semantic.divider),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.date_range_outlined,
                    size: DaywellIconSize.sm,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingXs),
                  Expanded(
                    child: Text(
                      '${CalendarViewHelpers.formatShortDateSpan(agendaRange.start, agendaRange.end)} (${CalendarViewHelpers.agendaHorizonDays}-day window)',
                      style: textTheme.bodySmall?.copyWith(
                        color: semantic.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  DaywellIconButton(
                    icon: Icons.chevron_left,
                    tooltip: 'Previous 30 days',
                    onPressed: () => onAgendaAnchorChanged(
                      agendaAnchorDate.subtractDays(
                        CalendarViewHelpers.agendaHorizonDays,
                      ),
                    ),
                  ),
                  DaywellIconButton(
                    icon: Icons.chevron_right,
                    tooltip: 'Next 30 days',
                    onPressed: () => onAgendaAnchorChanged(
                      agendaAnchorDate.addDays(
                        CalendarViewHelpers.agendaHorizonDays,
                      ),
                    ),
                  ),
                ],
              ),
              if (hasOutsideWindow ||
                  !agendaRange.contains(selectedDate) ||
                  agendaAnchorDate != today) ...[
                const SizedBox(height: SharedDesignTokens.spacingXs),
                Wrap(
                  spacing: SharedDesignTokens.spacingXs,
                  runSpacing: SharedDesignTokens.spacingXs,
                  children: [
                    if (agendaEventResult.earlierCount > 0 &&
                        agendaEventResult.latestEarlierDate != null)
                      DaywellButton(
                        label: '${agendaEventResult.earlierCount} earlier',
                        variant: DaywellButtonVariant.text,
                        size: DaywellButtonSize.compact,
                        onPressed: () => onAgendaAnchorChanged(
                          agendaEventResult.latestEarlierDate!,
                        ),
                      ),
                    if (agendaEventResult.laterCount > 0 &&
                        agendaEventResult.earliestLaterDate != null)
                      DaywellButton(
                        label: '${agendaEventResult.laterCount} later',
                        variant: DaywellButtonVariant.text,
                        size: DaywellButtonSize.compact,
                        onPressed: () => onAgendaAnchorChanged(
                          agendaEventResult.earliestLaterDate!,
                        ),
                      ),
                    if (!agendaRange.contains(selectedDate))
                      DaywellButton(
                        label: 'From Selected',
                        variant: DaywellButtonVariant.outlined,
                        size: DaywellButtonSize.compact,
                        onPressed: () => onAgendaAnchorChanged(selectedDate),
                      ),
                    if (agendaAnchorDate != today)
                      DaywellButton(
                        label: 'Today',
                        variant: DaywellButtonVariant.outlined,
                        size: DaywellButtonSize.compact,
                        onPressed: () => onAgendaAnchorChanged(today),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: SharedDesignTokens.spacingCompact),
        if (combined.isEmpty)
          DaywellContentState(
            status: DaywellContentStatus.empty,
            emptyIcon: Icons.calendar_month_outlined,
            emptyMessage: 'No events or scheduled tasks in this 30-day window',
            emptySubtitle: hasOutsideWindow
                ? 'Use the earlier/later window controls above to view other dates, or add a new event.'
                : 'Add an event or schedule tasks to populate your 30-day agenda.',
            emptyActionLabel: 'Add Event',
            onEmptyAction: onAddEvent,
          )
        else
          for (final item in combined)
            if (item.event != null)
              CalendarEventCard(
                event: item.event!,
                notes: notes,
                showDateChip: true,
                isOngoingBeforeWindow: item.continuesFromBeforeWindow,
                onTap: () => onEditEvent(item.event!),
              )
            else if (item.occ != null)
              CalendarTaskOccurrenceCard(
                occurrence: item.occ!,
                showDateChip: true,
                onOpenTask: onOpenTask,
                onToggleTask: onToggleTask,
              ),
      ],
    );
  }
}
