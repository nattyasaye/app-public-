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
import 'calendar_agenda_range_helper.dart';
import 'calendar_agenda_view.dart';
import 'calendar_day_schedule_section.dart';
import 'calendar_day_ticker.dart';
import 'calendar_header_controls.dart';
import 'calendar_month_grid.dart';
import 'calendar_week_view.dart';

/// Stateless loaded workspace body for `CalendarView`, rendering the unified
/// Stage 3.1 top bar, collapsible search bar, active-filter strip, slim
/// view-mode switcher, and active Month/Week/Day/Agenda (or unified Search) content.
class CalendarWorkspaceContent extends StatelessWidget {
  final CalendarModuleState calendarState;
  final String viewMode;
  final CalendarDate displayedMonth;
  final CalendarDate agendaAnchorDate;
  final CalendarDate? tickerWindowStartDate;
  final int agendaScrollToDateNonce;
  final String categoryFilter;
  final bool isSearchExpanded;
  final TextEditingController searchController;
  final FocusNode? searchFocusNode;
  final String searchQuery;
  final List<TaskEntity> allTasks;
  final List<NoteEntity>? notes;
  final DailyRhythmState? rhythmState;
  final bool showInlineWorkspaceActions;
  final VoidCallback onOpenMonthYearJump;
  final VoidCallback onOpenToday;
  final VoidCallback onToggleSearch;
  final VoidCallback onOpenOptions;
  final VoidCallback? onOpenQuickCapture;
  final VoidCallback? onOpenMore;
  final VoidCallback onClearCategoryFilter;
  final ValueChanged<int> onNavigateMonth;
  final VoidCallback onRequestNotificationPermission;
  final VoidCallback onClearReminderNotice;
  final ValueChanged<String> onSelectViewMode;
  final ValueChanged<CalendarMonthDensityMode>? onSelectDensityMode;
  final ValueChanged<CalendarDate> onSelectDate;
  final ValueChanged<CalendarDate>? onTickerSelectDate;
  final ValueChanged<int>? onStepTickerWindow;
  final ValueChanged<CalendarDate>? onAgendaVisibleDateChanged;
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
  final List<CalendarEventEntity>? searchEventResults;
  final bool isSearchLoading;
  final String? searchErrorMessage;
  final VoidCallback? onRetrySearch;
  final void Function(CalendarEventEntity event, CalendarDate targetDate)?
      onSelectSearchEvent;
  final void Function(TaskEntity task, CalendarDate targetDate)?
      onSelectSearchTask;

  const CalendarWorkspaceContent({
    super.key,
    required this.calendarState,
    required this.viewMode,
    required this.displayedMonth,
    required this.agendaAnchorDate,
    this.tickerWindowStartDate,
    this.agendaScrollToDateNonce = 0,
    required this.categoryFilter,
    this.isSearchExpanded = false,
    required this.searchController,
    this.searchFocusNode,
    required this.searchQuery,
    required this.allTasks,
    this.notes,
    this.rhythmState,
    this.showInlineWorkspaceActions = false,
    required this.onOpenMonthYearJump,
    required this.onOpenToday,
    required this.onToggleSearch,
    required this.onOpenOptions,
    this.onOpenQuickCapture,
    this.onOpenMore,
    required this.onClearCategoryFilter,
    required this.onNavigateMonth,
    required this.onRequestNotificationPermission,
    required this.onClearReminderNotice,
    required this.onSelectViewMode,
    this.onSelectDensityMode,
    required this.onSelectDate,
    this.onTickerSelectDate,
    this.onStepTickerWindow,
    this.onAgendaVisibleDateChanged,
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
    this.searchEventResults,
    this.isSearchLoading = false,
    this.searchErrorMessage,
    this.onRetrySearch,
    this.onSelectSearchEvent,
    this.onSelectSearchTask,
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
    final dayOccurrences = CalendarViewHelpers.filterEventOccurrencesForDay(
      calendarState.events,
      selectedDate,
      categoryFilter: effectiveCategoryFilter,
    );
    final dayEvents =
        dayOccurrences.map((occ) => occ.event).toList(growable: false);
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

    final effectiveTickerStart = tickerWindowStartDate ??
        CalendarAgendaRangeHelper.resolveTickerWindowStart(
          selectedDate: selectedDate,
        );
    final tickerRange = DateRange(
      start: effectiveTickerStart,
      end: effectiveTickerStart.addDays(
        CalendarAgendaRangeHelper.dayTickerVisibleDays - 1,
      ),
    );
    final isAgendaSurface = hasActiveSearchQuery || viewMode == 'agenda';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: semantic.canvas,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                SharedDesignTokens.spacingCompact,
                SharedDesignTokens.spacingXs,
                SharedDesignTokens.spacingXs,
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
                    showInlineWorkspaceActions: showInlineWorkspaceActions,
                    onOpenMonthYearJump: onOpenMonthYearJump,
                    onOpenToday: onOpenToday,
                    onToggleSearch: onToggleSearch,
                    onAddEvent: () => onAddEvent(),
                    onOpenOptions: onOpenOptions,
                    onOpenQuickCapture: onOpenQuickCapture,
                    onOpenMore: onOpenMore,
                  ),
                  CalendarAnimatedSearchReveal(
                    isVisible: showHeaderSearchBar,
                    child: Padding(
                      padding: const EdgeInsets.only(
                        top: SharedDesignTokens.spacingXs,
                        right: SharedDesignTokens.spacingSm,
                      ),
                      child: CalendarSearchBar(
                        controller: searchController,
                        focusNode: searchFocusNode,
                        autofocus: isSearchExpanded && !hasActiveSearchQuery,
                        onChanged: onSearchChanged,
                        onCleared: onClearSearch,
                        onCancelled: onCancelSearch,
                      ),
                    ),
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  Padding(
                    padding: const EdgeInsets.only(
                      right: SharedDesignTokens.spacingSm,
                    ),
                    child: CalendarViewModeSwitcher(
                      viewMode: viewMode,
                      onSelectViewMode: onSelectViewMode,
                    ),
                  ),
                  if (effectiveCategoryFilter != 'all')
                    Padding(
                      padding: const EdgeInsets.only(
                        right: SharedDesignTokens.spacingSm,
                      ),
                      child: CalendarActiveFilterStrip(
                        categoryLabel: selectedCategoryLabel,
                        onClear: onClearCategoryFilter,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Divider(
          height: metrics.hairlineThickness(context),
          thickness: metrics.hairlineThickness(context),
          color: semantic.divider,
        ),
        if (isAgendaSurface) ...[
          if (!hasActiveSearchQuery)
            CalendarDayTicker(
              windowStartDate: effectiveTickerStart,
              selectedDate: selectedDate,
              today: today,
              primarySystem: primarySystem,
              events: calendarState.events,
              projectedTasks: TaskCalendarEngine.projectTasksForDateRange(
                allTasks,
                tickerRange,
              ),
              effectiveCategoryFilter: effectiveCategoryFilter,
              rhythmSummary: rhythmSummary,
              onSelectDate: onTickerSelectDate ?? onSelectDate,
              onStepWindow: onStepTickerWindow ??
                  (delta) => onSelectDate(selectedDate.addDays(delta)),
            ),
          if (reminderNotice != null && reminderNotice.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SharedDesignTokens.spacingMd,
                SharedDesignTokens.spacingSm,
                SharedDesignTokens.spacingMd,
                0,
              ),
              child: DaywellStatusBanner(
                tone: DaywellStatusTone.warning,
                title: 'Notifications disabled',
                message: reminderNotice,
                actionLabel: 'Allow',
                onActionPressed: onRequestNotificationPermission,
                onDismiss: onClearReminderNotice,
              ),
            ),
          Expanded(
            child: CalendarAgendaView(
              searchController: searchController,
              searchQuery: searchQuery,
              agendaAnchorDate: agendaAnchorDate,
              selectedDate: selectedDate,
              today: today,
              primarySystem: primarySystem,
              events: calendarState.events,
              allTasks: allTasks,
              notes: notes,
              rhythmSummary: rhythmSummary,
              effectiveCategoryFilter: effectiveCategoryFilter,
              scrollToDateNonce: agendaScrollToDateNonce,
              onSearchChanged: onSearchChanged,
              onAgendaAnchorChanged: onAgendaAnchorChanged,
              onVisibleDateChanged: onAgendaVisibleDateChanged,
              onSelectDate: onTickerSelectDate ?? onSelectDate,
              onEditEvent: onEditEvent,
              onAddEvent: () => onAddEvent(),
              onAddEventOnDate: (date) => onAddEvent(initialDate: date),
              onOpenTask: onOpenTask,
              onToggleTask: onToggleTask,
              showSearchField: false,
              searchEventResults: searchEventResults,
              isSearchLoading: isSearchLoading,
              searchErrorMessage: searchErrorMessage,
              onRetrySearch: onRetrySearch,
              onClearSearch: onClearSearch,
              onSelectSearchEvent: onSelectSearchEvent,
              onSelectSearchTask: onSelectSearchTask,
            ),
          ),
        ] else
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
                if (viewMode == 'month') ...[
                  CalendarMonthGridCard(
                    monthGrid: monthGrid,
                    primarySystem: primarySystem,
                    selectedDate: selectedDate,
                    today: today,
                    events: calendarState.events,
                    monthOccurrences: monthOccurrences,
                    effectiveCategoryFilter: effectiveCategoryFilter,
                    rhythmSummary: rhythmSummary,
                    densityMode: calendarState.monthDensityMode,
                    onSelectDate: onSelectDate,
                    onNavigateMonth: onNavigateMonth,
                    onEditEvent: onEditEvent,
                    onOpenTask: onOpenTask,
                    onToggleTask: onToggleTask,
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingMd),
                  CalendarDayScheduleSection(
                    showDayBanner: false,
                    selectedDate: selectedDate,
                    today: today,
                    primarySystem: primarySystem,
                    dayEvents: dayEvents,
                    dayOccurrences: dayOccurrences,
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
                    onOpenDay: () => onSelectViewMode('day'),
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
                    dayOccurrences: dayOccurrences,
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
