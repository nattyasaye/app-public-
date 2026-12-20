import 'package:flutter/material.dart';

import '../../../application/calendar/calendar_state.dart';
import '../../../application/daily_rhythm/daily_rhythm_state.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/calendar/calendar_view_helpers.dart';
import '../../../domain/daily_rhythm/daily_rhythm_models.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../../../domain/notes/note_models.dart';
import '../../../domain/tasks/task_calendar_engine.dart';
import '../../../domain/tasks/task_models.dart';
import '../shared_ui_widgets.dart';
import 'calendar_agenda_view.dart';
import 'calendar_day_schedule_section.dart';
import 'calendar_header_controls.dart';
import 'calendar_month_grid.dart';
import 'calendar_week_view.dart';

/// Stateless loaded workspace body for `CalendarView`, rendering the compact
/// C1.2 header, collapsible search bar, active-filter strip, slim view-mode
/// switcher, and active Month/Week/Day/Agenda (or unified Search) content.
class CalendarWorkspaceContent extends StatelessWidget {
  final CalendarModuleState calendarState;
  final String viewMode;
  final CalendarDate displayedMonth;
  final CalendarDate agendaAnchorDate;
  final String categoryFilter;
  final bool isSearchExpanded;
  final TextEditingController searchController;
  final FocusNode? searchFocusNode;
  final String searchQuery;
  final List<TaskEntity> allTasks;
  final List<NoteEntity>? notes;
  final DailyRhythmState? rhythmState;
  final VoidCallback onOpenMonthYearJump;
  final VoidCallback onOpenToday;
  final VoidCallback onToggleSearch;
  final VoidCallback onOpenOptions;
  final VoidCallback onClearCategoryFilter;
  final ValueChanged<int> onNavigateMonth;
  final VoidCallback onRequestNotificationPermission;
  final VoidCallback onClearReminderNotice;
  final ValueChanged<String> onSelectViewMode;
  final ValueChanged<CalendarDate> onSelectDate;
  final ValueChanged<int> onStepWeek;
  final ValueChanged<int> onStepDay;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final VoidCallback onCancelSearch;
  final ValueChanged<CalendarDate> onAgendaAnchorChanged;
  final void Function(CalendarEventEntity event) onEditEvent;
  final void Function({CalendarDate? initialDate}) onAddEvent;
  final VoidCallback? onOpenTasks;
  final void Function(String taskId)? onOpenTask;
  final void Function(TaskEntity task)? onToggleTask;
  final VoidCallback? onRetryRhythm;

  const CalendarWorkspaceContent({
    super.key,
    required this.calendarState,
    required this.viewMode,
    required this.displayedMonth,
    required this.agendaAnchorDate,
    required this.categoryFilter,
    this.isSearchExpanded = false,
    required this.searchController,
    this.searchFocusNode,
    required this.searchQuery,
    required this.allTasks,
    this.notes,
    this.rhythmState,
    required this.onOpenMonthYearJump,
    required this.onOpenToday,
    required this.onToggleSearch,
    required this.onOpenOptions,
    required this.onClearCategoryFilter,
    required this.onNavigateMonth,
    required this.onRequestNotificationPermission,
    required this.onClearReminderNotice,
    required this.onSelectViewMode,
    required this.onSelectDate,
    required this.onStepWeek,
    required this.onStepDay,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onCancelSearch,
    required this.onAgendaAnchorChanged,
    required this.onEditEvent,
    required this.onAddEvent,
    this.onOpenTasks,
    this.onOpenTask,
    this.onToggleTask,
    this.onRetryRhythm,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final selectedDate = calendarState.selectedCalendarDate;
    final primarySystem = calendarState.primaryCalendarSystem;
    final today = CalendarDate.today();
    final monthGrid = CalendarViewHelpers.buildCalendarMonthGrid(
      displayedMonth,
      primarySystem,
    );
    final firstCell = monthGrid.cells.first.date;
    final lastCell = monthGrid.cells.last.date;
    final minProj = selectedDate.isBefore(firstCell) ? selectedDate : firstCell;
    final maxProj = selectedDate.isAfter(lastCell) ? selectedDate : lastCell;
    final monthOccurrences = TaskCalendarEngine.projectTasksForDateRange(
      allTasks,
      DateRange(start: minProj, end: maxProj),
    );
    final categoryOptions = CalendarViewHelpers.buildCategoryFilterOptions(
      calendarState.events,
    );
    final effectiveCategoryFilter = (categoryFilter == 'all' ||
            categoryOptions.any((opt) => opt.key == categoryFilter))
        ? categoryFilter
        : 'all';
    String selectedCategoryLabel = 'All Categories';
    for (final opt in categoryOptions) {
      if (opt.key == effectiveCategoryFilter) {
        selectedCategoryLabel = opt.label;
        break;
      }
    }
    final hasActiveSearchQuery = searchQuery.trim().isNotEmpty;
    final showHeaderSearchBar =
        isSearchExpanded || hasActiveSearchQuery || viewMode == 'agenda';
    final dayEvents = CalendarViewHelpers.filterEventsForDay(
      calendarState.events,
      selectedDate,
      categoryFilter: effectiveCategoryFilter,
    );
    final dayTasks = TaskCalendarEngine.occurrencesOnDate(
      monthOccurrences,
      selectedDate,
    );
    final DailyRhythmTimelineSummary? rhythmSummary = rhythmState?.summary;
    final DailyRhythmCalendarDayInspection? selectedRhythmInspection =
        rhythmSummary != null
            ? DailyRhythmWorkflows.describeCalendarDay(
                dateIso: selectedDate.toIsoString(),
                timelineSummary: rhythmSummary,
              )
            : null;
    final reminderNotice = calendarState.reminderNoticeMessage;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SharedDesignTokens.spacingMd,
            SharedDesignTokens.spacingXs,
            SharedDesignTokens.spacingMd,
            SharedDesignTokens.spacingXs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CalendarMonthHeaderBar(
                monthGrid: monthGrid,
                primarySystem: primarySystem,
                isSearchActive: isSearchExpanded || hasActiveSearchQuery,
                hasActiveCategoryFilter: effectiveCategoryFilter != 'all',
                onOpenMonthYearJump: onOpenMonthYearJump,
                onOpenToday: onOpenToday,
                onToggleSearch: onToggleSearch,
                onOpenOptions: onOpenOptions,
              ),
              if (showHeaderSearchBar) ...[
                const SizedBox(height: SharedDesignTokens.spacingXs),
                CalendarSearchBar(
                  controller: searchController,
                  focusNode: searchFocusNode,
                  autofocus: isSearchExpanded && !hasActiveSearchQuery,
                  onChanged: onSearchChanged,
                  onCleared: onClearSearch,
                  onCancelled: onCancelSearch,
                ),
              ],
              const SizedBox(height: SharedDesignTokens.spacingXs),
              CalendarViewModeSwitcher(
                viewMode: viewMode,
                onSelectViewMode: onSelectViewMode,
              ),
              if (effectiveCategoryFilter != 'all')
                CalendarActiveFilterStrip(
                  categoryLabel: selectedCategoryLabel,
                  onClear: onClearCategoryFilter,
                ),
            ],
          ),
        ),
        Divider(
          height: metrics.hairlineThickness(context),
          thickness: metrics.hairlineThickness(context),
          color: semantic.divider,
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
            children: [
              if (reminderNotice != null &&
                  reminderNotice.trim().isNotEmpty) ...[
                DaywellStatusBanner(
                  tone: DaywellStatusTone.warning,
                  title: 'Notifications disabled',
                  message: reminderNotice,
                  actionLabel: 'Allow',
                  onActionPressed: onRequestNotificationPermission,
                  onDismiss: onClearReminderNotice,
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
              ],
              if (hasActiveSearchQuery || viewMode == 'agenda')
                CalendarAgendaView(
                  searchController: searchController,
                  searchQuery: searchQuery,
                  agendaAnchorDate: agendaAnchorDate,
                  selectedDate: selectedDate,
                  today: today,
                  events: calendarState.events,
                  allTasks: allTasks,
                  notes: notes,
                  effectiveCategoryFilter: effectiveCategoryFilter,
                  onSearchChanged: onSearchChanged,
                  onAgendaAnchorChanged: onAgendaAnchorChanged,
                  onEditEvent: onEditEvent,
                  onAddEvent: () => onAddEvent(),
                  onOpenTask: onOpenTask,
                  onToggleTask: onToggleTask,
                  showSearchField: false,
                )
              else if (viewMode == 'month') ...[
                CalendarMonthGridCard(
                  monthGrid: monthGrid,
                  primarySystem: primarySystem,
                  selectedDate: selectedDate,
                  today: today,
                  events: calendarState.events,
                  monthOccurrences: monthOccurrences,
                  effectiveCategoryFilter: effectiveCategoryFilter,
                  rhythmSummary: rhythmSummary,
                  onSelectDate: onSelectDate,
                  onNavigateMonth: onNavigateMonth,
                ),
                const SizedBox(height: SharedDesignTokens.spacingMd),
                CalendarDayScheduleSection(
                  showDayBanner: false,
                  selectedDate: selectedDate,
                  today: today,
                  primarySystem: primarySystem,
                  dayEvents: dayEvents,
                  dayTasks: dayTasks,
                  notes: notes,
                  isRhythmLoading: rhythmState?.isLoading == true,
                  rhythmErrorMessage: rhythmState?.errorMessage,
                  selectedRhythmInspection: selectedRhythmInspection,
                  onStepDay: onStepDay,
                  onOpenTasks: onOpenTasks,
                  onEditEvent: onEditEvent,
                  onAddEvent: () => onAddEvent(),
                  onOpenTask: onOpenTask,
                  onToggleTask: onToggleTask,
                  onRetryRhythm: onRetryRhythm,
                ),
              ] else if (viewMode == 'week')
                CalendarWeekView(
                  calendarState: calendarState,
                  selectedDate: selectedDate,
                  today: today,
                  allTasks: allTasks,
                  notes: notes,
                  effectiveCategoryFilter: effectiveCategoryFilter,
                  rhythmSummary: rhythmSummary,
                  selectedRhythmInspection: selectedRhythmInspection,
                  onStepWeek: onStepWeek,
                  onSelectDate: onSelectDate,
                  onEditEvent: onEditEvent,
                  onAddEvent: (date) => onAddEvent(initialDate: date),
                  onOpenTask: onOpenTask,
                  onToggleTask: onToggleTask,
                )
              else
                CalendarDayScheduleSection(
                  showDayBanner: true,
                  selectedDate: selectedDate,
                  today: today,
                  primarySystem: primarySystem,
                  dayEvents: dayEvents,
                  dayTasks: dayTasks,
                  notes: notes,
                  isRhythmLoading: rhythmState?.isLoading == true,
                  rhythmErrorMessage: rhythmState?.errorMessage,
                  selectedRhythmInspection: selectedRhythmInspection,
                  onStepDay: onStepDay,
                  onOpenTasks: onOpenTasks,
                  onEditEvent: onEditEvent,
                  onAddEvent: () => onAddEvent(),
                  onOpenTask: onOpenTask,
                  onToggleTask: onToggleTask,
                  onRetryRhythm: onRetryRhythm,
                ),
            ],
          ),
        ),
      ],
    );
  }
}
