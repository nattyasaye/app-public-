import 'dart:async';

import 'package:flutter/material.dart';

import '../../application/calendar/calendar_controller.dart';
import '../../application/daily_rhythm/daily_rhythm_controller.dart';
import '../../application/notes/notes_controller.dart';
import '../../application/projects/projects_controller.dart';
import '../../application/tasks/tasks_controller.dart';
import '../../core/date/shared_date.dart';
import '../../core/shared_foundation.dart';
import '../../domain/calendar/calendar_models.dart';
import '../../domain/calendar/calendar_view_helpers.dart';
import '../../domain/notes/calendar_notes_helpers.dart';
import '../../domain/notes/note_models.dart';
import '../../domain/tasks/task_models.dart';
import '../shell/daywell_shell_routes.dart';
import '../widgets/calendar/calendar_agenda_range_helper.dart';
import '../widgets/calendar/calendar_event_form_sheet.dart';
import '../widgets/calendar/calendar_header_controls.dart';
import '../widgets/calendar/calendar_month_year_jump_dialog.dart';
import '../widgets/calendar/calendar_options_sheet.dart';
import '../widgets/calendar/calendar_style_helpers.dart';
import '../widgets/calendar/calendar_task_actions.dart';
import '../widgets/calendar/calendar_workspace_content.dart';
import '../widgets/shared_ui_widgets.dart';

/// Interactive Dual Ethiopian-Gregorian Calendar workspace integrating
/// [CalendarController] events with [TasksController] deadlines, scheduled
/// tasks, and projected recurring task occurrences without duplicating records.
class CalendarView extends StatefulWidget {
  final CalendarController calendarController;
  final TasksController? tasksController;
  final ProjectsController? projectsController;
  final DailyRhythmController? dailyRhythmController;
  final NotesController? notesController;
  final DaywellShellController? shellController;
  final ({String eventId, int nonce})? requestedEventFocus;
  final void Function(String taskId)? onOpenTask;
  final void Function(String noteId)? onOpenNote;
  final VoidCallback? onOpenTasks;
  final VoidCallback? onOpenQuickCapture;
  final VoidCallback? onOpenMore;

  const CalendarView({
    super.key,
    required this.calendarController,
    this.tasksController,
    this.projectsController,
    this.dailyRhythmController,
    this.notesController,
    this.shellController,
    this.requestedEventFocus,
    this.onOpenTask,
    this.onOpenNote,
    this.onOpenTasks,
    this.onOpenQuickCapture,
    this.onOpenMore,
  });

  @override
  State<CalendarView> createState() => _CalendarViewState();
}

class _CalendarViewState extends State<CalendarView> {
  late CalendarDate _displayedMonth;
  late CalendarDate _lastSyncedSelectedDate;
  late CalendarSystem _lastPrimarySystem;
  late String _lastSyncedViewMode;
  late int _lastExternalFocusNonce;
  CalendarDate _agendaAnchorDate = CalendarDate.today();
  late CalendarDate _tickerWindowStartDate;
  int _agendaScrollNonce = 0;
  bool _isUpdatingDateFromAgendaScroll = false;
  String _categoryFilter = 'all';
  String _searchQuery = '';
  bool _isSearchExpanded = false;
  int _searchRequestId = 0;
  List<CalendarEventEntity> _searchEventResults = const <CalendarEventEntity>[];
  bool _isSearchLoading = false;
  String? _searchErrorMessage;
  List<CalendarEventEntity>? _lastObservedControllerEvents;
  List<NoteEntity>? _lastIndexedNotes;
  CalendarEventNoteIndex _cachedEventNoteIndex =
      const CalendarEventNoteIndex.empty();
  late final TextEditingController _searchController;
  late final FocusNode _searchFocusNode;
  final List<({String viewMode, CalendarDate selectedDate})> _navHistory =
      <({String viewMode, CalendarDate selectedDate})>[];
  bool _isPoppingNavHistory = false;
  int? _lastHandledEventFocusNonce;

  String get _currentViewMode =>
      normalizeCalendarViewMode(widget.calendarController.state.viewMode);

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _searchFocusNode = FocusNode();
    final state = widget.calendarController.state;
    _lastObservedControllerEvents = state.events;
    _lastSyncedSelectedDate = state.selectedCalendarDate;
    _lastPrimarySystem = state.primaryCalendarSystem;
    _lastSyncedViewMode = normalizeCalendarViewMode(state.viewMode);
    _lastExternalFocusNonce = state.externalFocusNonce;
    _displayedMonth = CalendarViewHelpers.normalizeMonthAnchor(
      _lastSyncedSelectedDate,
      _lastPrimarySystem,
    );
    _agendaAnchorDate = _lastSyncedSelectedDate;
    _tickerWindowStartDate = CalendarAgendaRangeHelper.resolveTickerWindowStart(
      selectedDate: _lastSyncedSelectedDate,
    );
    _navHistory.add(
      (viewMode: _lastSyncedViewMode, selectedDate: _lastSyncedSelectedDate),
    );
    widget.calendarController.addListener(_onCalendarStateChanged);
    widget.shellController?.registerTabBackHandler(
      DaywellTabId.calendar,
      _handleModuleBack,
    );
    _scheduleEventFocusIfNeeded();
  }

  @override
  void didUpdateWidget(covariant CalendarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.calendarController != widget.calendarController) {
      oldWidget.calendarController.removeListener(_onCalendarStateChanged);
      widget.calendarController.addListener(_onCalendarStateChanged);
      _syncFromController(controllerSwapped: true);
    }
    if (!identical(oldWidget.shellController, widget.shellController)) {
      oldWidget.shellController?.unregisterTabBackHandler(
        DaywellTabId.calendar,
        _handleModuleBack,
      );
      widget.shellController?.registerTabBackHandler(
        DaywellTabId.calendar,
        _handleModuleBack,
      );
    }
    _scheduleEventFocusIfNeeded();
  }

  void _scheduleEventFocusIfNeeded() {
    final focus = widget.requestedEventFocus;
    if (focus == null || focus.nonce == _lastHandledEventFocusNonce) return;
    _lastHandledEventFocusNonce = focus.nonce;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      CalendarEventEntity? target;
      for (final evt in widget.calendarController.state.events) {
        if (evt.id == focus.eventId) {
          target = evt;
          break;
        }
      }
      if (target == null) return;
      unawaited(_openEventForm(existing: target));
    });
  }

  @override
  void dispose() {
    _searchRequestId += 1;
    widget.shellController?.unregisterTabBackHandler(
      DaywellTabId.calendar,
      _handleModuleBack,
    );
    widget.calendarController.removeListener(_onCalendarStateChanged);
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _recordNavState({
    required String viewMode,
    required CalendarDate selectedDate,
  }) {
    if (_isPoppingNavHistory) return;
    if (_navHistory.isNotEmpty &&
        _navHistory.last.viewMode == viewMode &&
        _navHistory.last.selectedDate == selectedDate) {
      return;
    }
    _navHistory.add((viewMode: viewMode, selectedDate: selectedDate));
    if (_navHistory.length > 30) {
      _navHistory.removeAt(0);
    }
  }

  Future<bool> _handleModuleBack() async {
    if (_isSearchExpanded || _searchQuery.trim().isNotEmpty) {
      _cancelSearch();
      return true;
    }
    if (_navHistory.length <= 1) return false;
    _navHistory.removeLast();
    final target = _navHistory.last;
    _isPoppingNavHistory = true;
    try {
      final system = widget.calendarController.state.primaryCalendarSystem;
      if (mounted) {
        setState(() {
          _lastSyncedViewMode = target.viewMode;
          _lastSyncedSelectedDate = target.selectedDate;
          _displayedMonth = CalendarViewHelpers.normalizeMonthAnchor(
            target.selectedDate,
            system,
          );
          _agendaAnchorDate = target.selectedDate;
          _tickerWindowStartDate =
              CalendarAgendaRangeHelper.resolveTickerWindowStart(
            selectedDate: target.selectedDate,
            currentStart: _tickerWindowStartDate,
          );
          _agendaScrollNonce += 1;
        });
      }
      if (widget.calendarController.state.viewMode != target.viewMode) {
        widget.calendarController.setViewMode(target.viewMode);
      }
      if (widget.calendarController.state.selectedCalendarDate !=
          target.selectedDate) {
        widget.calendarController.setSelectedCalendarDate(target.selectedDate);
      }
    } finally {
      _isPoppingNavHistory = false;
    }
    return true;
  }

  void _onCalendarStateChanged() => _syncFromController();

  String _resolveEffectiveCategoryFilter(
    String rawFilter,
    Iterable<CalendarEventEntity> events,
  ) {
    if (rawFilter == 'all') return 'all';
    final categoryOptions =
        CalendarViewHelpers.buildCategoryFilterOptions(events);
    return categoryOptions.any((opt) => opt.key == rawFilter)
        ? rawFilter
        : 'all';
  }

  void _syncFromController({bool controllerSwapped = false}) {
    final state = widget.calendarController.state;
    final selected = state.selectedCalendarDate;
    final system = state.primaryCalendarSystem;
    final mode = normalizeCalendarViewMode(state.viewMode);
    final eventsChanged =
        !identical(state.events, _lastObservedControllerEvents);
    if (eventsChanged || controllerSwapped) {
      _lastObservedControllerEvents = state.events;
      final effectiveCategory = _resolveEffectiveCategoryFilter(
        _categoryFilter,
        state.events,
      );
      final categoryInvalidated = effectiveCategory != _categoryFilter;
      final hasActiveSearch = _searchQuery.trim().isNotEmpty;
      if (controllerSwapped) {
        if (categoryInvalidated) {
          _categoryFilter = effectiveCategory;
        }
        if (hasActiveSearch && mounted) {
          _searchEventResults = const <CalendarEventEntity>[];
          _searchErrorMessage = null;
          _isSearchLoading = true;
          unawaited(_runRepositorySearch(_searchQuery));
        }
      } else if (hasActiveSearch && mounted) {
        setState(() {
          if (categoryInvalidated) {
            _categoryFilter = effectiveCategory;
          }
          _searchEventResults = const <CalendarEventEntity>[];
          _searchErrorMessage = null;
          _isSearchLoading = true;
        });
        unawaited(_runRepositorySearch(_searchQuery));
      } else if (categoryInvalidated && mounted) {
        setState(() {
          _categoryFilter = effectiveCategory;
        });
      }
    }
    final systemChanged = system != _lastPrimarySystem;
    final modeChanged = mode != _lastSyncedViewMode;
    final dateChanged = selected != _lastSyncedSelectedDate;
    final hasExternalFocus =
        state.externalFocusNonce != _lastExternalFocusNonce;
    if (hasExternalFocus) {
      _lastExternalFocusNonce = state.externalFocusNonce;
    }
    if (!(controllerSwapped ||
        dateChanged ||
        modeChanged ||
        systemChanged ||
        hasExternalFocus)) {
      return;
    }

    final shouldExitAgendaForFocus = hasExternalFocus && mode == 'agenda';
    final targetMode = shouldExitAgendaForFocus ? 'month' : mode;
    _lastSyncedSelectedDate = selected;
    _lastPrimarySystem = system;
    _lastSyncedViewMode = targetMode;
    if (!_isUpdatingDateFromAgendaScroll) {
      _recordNavState(viewMode: targetMode, selectedDate: selected);
    }

    final nextTickerStart = CalendarAgendaRangeHelper.resolveTickerWindowStart(
      selectedDate: selected,
      currentStart: controllerSwapped ? null : _tickerWindowStartDate,
    );
    final tickerWindowChanged = nextTickerStart != _tickerWindowStartDate;

    final selectedCoords = CalendarViewHelpers.getMonthCoordinatesForSystem(
      selected,
      system,
    );
    final displayedCoords = CalendarViewHelpers.getMonthCoordinatesForSystem(
      _displayedMonth,
      system,
    );
    final needsMonthUpdate = controllerSwapped ||
        systemChanged ||
        selectedCoords.year != displayedCoords.year ||
        selectedCoords.month != displayedCoords.month;
    final needsAgendaAnchorUpdate = controllerSwapped || hasExternalFocus;
    if ((needsMonthUpdate ||
            tickerWindowChanged ||
            needsAgendaAnchorUpdate) &&
        mounted) {
      setState(() {
        if (needsMonthUpdate) {
          _displayedMonth = CalendarViewHelpers.normalizeMonthAnchor(
            selected,
            system,
          );
        }
        if (needsAgendaAnchorUpdate) {
          _agendaAnchorDate = selected;
          if (hasExternalFocus) {
            _agendaScrollNonce += 1;
          }
        }
        _tickerWindowStartDate = nextTickerStart;
      });
    } else if (needsAgendaAnchorUpdate) {
      _agendaAnchorDate = selected;
      if (hasExternalFocus) {
        _agendaScrollNonce += 1;
      }
    }
    if (shouldExitAgendaForFocus) {
      if (controllerSwapped) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (widget.calendarController.state.viewMode == 'agenda') {
            widget.calendarController.setViewMode('month');
          }
        });
      } else {
        widget.calendarController.setViewMode('month');
      }
    }
  }

  void _setViewMode(String nextMode) {
    final normalized = normalizeCalendarViewMode(nextMode);
    if (widget.calendarController.state.viewMode == normalized) return;
    widget.calendarController.setViewMode(normalized);
  }

  void _toggleSearch() {
    if (_isSearchExpanded || _searchQuery.trim().isNotEmpty) {
      _cancelSearch();
    } else {
      setState(() {
        _isSearchExpanded = true;
        _searchErrorMessage = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isSearchExpanded) {
          _searchFocusNode.requestFocus();
        }
      });
    }
  }

  void _handleSearchChanged(String rawValue) {
    final hasQuery = rawValue.trim().isNotEmpty;
    if (!hasQuery) {
      _searchRequestId += 1;
      setState(() {
        _searchQuery = rawValue;
        _searchEventResults = const <CalendarEventEntity>[];
        _isSearchLoading = false;
        _searchErrorMessage = null;
      });
      return;
    }
    setState(() {
      _searchQuery = rawValue;
      _isSearchLoading = true;
      _searchErrorMessage = null;
    });
    unawaited(_runRepositorySearch(rawValue));
  }

  Future<void> _runRepositorySearch(String rawValue) async {
    final trimmed = rawValue.trim();
    if (trimmed.isEmpty) return;
    final requestId = ++_searchRequestId;
    final controller = widget.calendarController;
    final activeCategory = _resolveEffectiveCategoryFilter(
      _categoryFilter,
      controller.state.events,
    );
    try {
      final results = await controller.searchEvents(
        trimmed,
        categoryFilter: activeCategory,
      );
      if (!mounted ||
          requestId != _searchRequestId ||
          _searchQuery.trim() != trimmed) {
        return;
      }
      setState(() {
        _searchEventResults = results;
        _isSearchLoading = false;
        _searchErrorMessage = null;
      });
    } catch (_) {
      if (!mounted || requestId != _searchRequestId) return;
      setState(() {
        _searchEventResults = const <CalendarEventEntity>[];
        _isSearchLoading = false;
        _searchErrorMessage =
            'Unable to search saved calendar events. Please try again.';
      });
    }
  }

  void _retrySearch() {
    if (_searchQuery.trim().isEmpty) return;
    setState(() {
      _searchEventResults = const <CalendarEventEntity>[];
      _isSearchLoading = true;
      _searchErrorMessage = null;
    });
    unawaited(_runRepositorySearch(_searchQuery));
  }

  void _clearSearch() {
    _searchRequestId += 1;
    if (_searchController.text.isNotEmpty) {
      _searchController.clear();
    }
    if (_searchQuery.isNotEmpty ||
        _searchEventResults.isNotEmpty ||
        _isSearchLoading ||
        _searchErrorMessage != null) {
      setState(() {
        _searchQuery = '';
        _searchEventResults = const <CalendarEventEntity>[];
        _isSearchLoading = false;
        _searchErrorMessage = null;
      });
    }
  }

  void _cancelSearch() {
    _searchRequestId += 1;
    _searchFocusNode.unfocus();
    if (_searchController.text.isNotEmpty) {
      _searchController.clear();
    }
    setState(() {
      _isSearchExpanded = false;
      _searchQuery = '';
      _searchEventResults = const <CalendarEventEntity>[];
      _isSearchLoading = false;
      _searchErrorMessage = null;
    });
  }

  void _applyDateNavigation({
    required CalendarDate targetDate,
    CalendarDate? displayedMonth,
    CalendarDate? tickerWindowStartDate,
    CalendarDate? agendaAnchorDate,
    CalendarSystem? system,
    bool bumpAgendaScrollNonce = true,
  }) {
    final resolvedSystem =
        system ?? widget.calendarController.state.primaryCalendarSystem;
    final nextMonth = displayedMonth ??
        CalendarViewHelpers.normalizeMonthAnchor(targetDate, resolvedSystem);
    final nextTickerStart = tickerWindowStartDate ??
        CalendarAgendaRangeHelper.resolveTickerWindowStart(
          selectedDate: targetDate,
          currentStart: _tickerWindowStartDate,
        );
    final nextAgendaAnchor = agendaAnchorDate ?? targetDate;
    setState(() {
      _displayedMonth = nextMonth;
      _agendaAnchorDate = nextAgendaAnchor;
      _tickerWindowStartDate = nextTickerStart;
      if (bumpAgendaScrollNonce) {
        _agendaScrollNonce += 1;
      }
    });
    if (widget.calendarController.state.selectedCalendarDate != targetDate) {
      widget.calendarController.setSelectedCalendarDate(targetDate);
    }
  }

  void _navigateToSearchDate(CalendarDate targetDate) {
    _applyDateNavigation(
      targetDate: targetDate,
      agendaAnchorDate: targetDate,
    );
  }

  void _handleSelectSearchEvent(
    CalendarEventEntity event,
    CalendarDate targetDate,
  ) {
    _cancelSearch();
    _navigateToSearchDate(targetDate);
    unawaited(_openEventForm(existing: event));
  }

  void _handleSelectSearchTask(TaskEntity task, CalendarDate targetDate) {
    _cancelSearch();
    _navigateToSearchDate(targetDate);
    widget.onOpenTask?.call(task.id);
  }

  void _navigateMonth(int delta) {
    if (delta == 0) return;
    final state = widget.calendarController.state;
    final system = state.primaryCalendarSystem;
    final nextAnchor = CalendarViewHelpers.stepMonthAnchor(
      _displayedMonth,
      system,
      delta,
    );
    final nextCoords = CalendarViewHelpers.getMonthCoordinatesForSystem(
      nextAnchor,
      system,
    );
    final nextSelected = CalendarViewHelpers.resolveDateForMonthJump(
      currentSelectedDate: state.selectedCalendarDate,
      system: system,
      targetYear: nextCoords.year,
      targetMonth: nextCoords.month,
    );
    _applyDateNavigation(
      targetDate: nextSelected,
      displayedMonth: nextAnchor,
      agendaAnchorDate: nextSelected,
      system: system,
    );
  }

  void _stepWeek(int deltaWeeks) {
    if (deltaWeeks == 0) return;
    final next = CalendarViewHelpers.stepWeekDate(
      widget.calendarController.state.selectedCalendarDate,
      deltaWeeks,
    );
    _applyDateNavigation(targetDate: next, agendaAnchorDate: next);
  }

  void _stepDay(int deltaDays) {
    if (deltaDays == 0) return;
    final current = widget.calendarController.state.selectedCalendarDate;
    final next = current.addDays(deltaDays);
    _applyDateNavigation(targetDate: next, agendaAnchorDate: next);
  }

  void _handleTickerSelectDate(CalendarDate date) {
    _applyDateNavigation(
      targetDate: date,
      agendaAnchorDate: _agendaAnchorDate,
    );
  }

  void _handleStepTickerWindow(int deltaDays) {
    if (deltaDays == 0) return;
    final nextStart = _tickerWindowStartDate.addDays(deltaDays);
    final nextSelected =
        widget.calendarController.state.selectedCalendarDate.addDays(deltaDays);
    _applyDateNavigation(
      targetDate: nextSelected,
      tickerWindowStartDate: nextStart,
      agendaAnchorDate: _agendaAnchorDate,
    );
  }

  void _handleAgendaVisibleDateChanged(CalendarDate date) {
    if (widget.calendarController.state.selectedCalendarDate == date) return;
    _isUpdatingDateFromAgendaScroll = true;
    try {
      widget.calendarController.setSelectedCalendarDate(date);
    } finally {
      _isUpdatingDateFromAgendaScroll = false;
    }
  }

  void _jumpToToday() {
    final today = CalendarDate.today();
    final system = widget.calendarController.state.primaryCalendarSystem;
    _applyDateNavigation(
      targetDate: today,
      agendaAnchorDate: today,
      system: system,
    );
  }

  Future<void> _openMonthYearJumpDialog() {
    final state = widget.calendarController.state;
    final system = state.primaryCalendarSystem;
    return showCalendarMonthYearJumpDialog(
      context: context,
      displayedMonth: _displayedMonth,
      selectedDate: state.selectedCalendarDate,
      system: system,
      onJumpToToday: _jumpToToday,
      onSelectDate: (resolved) {
        _applyDateNavigation(
          targetDate: resolved,
          agendaAnchorDate: resolved,
          system: system,
        );
      },
    );
  }

  Future<void> _openOptionsSheet({required bool includeWorkspaceShortcuts}) {
    return showCalendarOptionsSheet(
      context: context,
      calendarController: widget.calendarController,
      categoryFilter: _categoryFilter,
      onSelectCategoryFilter: (next) {
        setState(() => _categoryFilter = next);
        if (_searchQuery.trim().isNotEmpty) {
          setState(() {
            _isSearchLoading = true;
            _searchErrorMessage = null;
          });
          unawaited(_runRepositorySearch(_searchQuery));
        }
      },
      onOpenQuickCapture:
          includeWorkspaceShortcuts ? widget.onOpenQuickCapture : null,
      onOpenMore: includeWorkspaceShortcuts ? widget.onOpenMore : null,
    );
  }

  Future<void> _openEventForm({
    CalendarEventEntity? existing,
    CalendarDate? initialDate,
  }) {
    return showCalendarEventFormSheet(
      context: context,
      calendarController: widget.calendarController,
      notesController: widget.notesController,
      tasksController: widget.tasksController,
      onOpenNote: widget.onOpenNote,
      existing: existing,
      initialDate: initialDate,
    );
  }

  @override
  Widget build(BuildContext context) {
    final mergeListenable = Listenable.merge(<Listenable>[
      widget.calendarController,
      if (widget.tasksController != null) widget.tasksController!,
      if (widget.dailyRhythmController != null) widget.dailyRhythmController!,
      if (widget.notesController != null) widget.notesController!,
    ]);

    return ListenableBuilder(
      listenable: mergeListenable,
      builder: (BuildContext context, Widget? _) {
        final calendarState = widget.calendarController.state;
        final errorMessage = calendarState.errorMessage;
        final isLoaded = !calendarState.isLoading &&
            (errorMessage == null || errorMessage.trim().isEmpty);

        return Scaffold(
          appBar: isLoaded
              ? null
              : AppBar(
                  toolbarHeight: 52,
                  title: const Text('Calendar'),
                  actions: [
                    if (widget.onOpenQuickCapture != null)
                      DaywellIconButton(
                        icon: DaywellIcons.quickCapture,
                        tooltip: 'Quick Capture',
                        semanticLabel: 'Open Quick Capture',
                        foregroundColor: Theme.of(context).colorScheme.primary,
                        onPressed: widget.onOpenQuickCapture,
                      ),
                    if (widget.onOpenMore != null)
                      DaywellIconButton(
                        icon: DaywellIcons.navMoreSelected,
                        tooltip: 'More & Settings',
                        semanticLabel: 'Open More and Settings',
                        onPressed: widget.onOpenMore,
                      ),
                  ],
                ),
          body: Builder(
            builder: (BuildContext context) {
              if (calendarState.isLoading) {
                return const DaywellContentState(
                  status: DaywellContentStatus.loading,
                  loadingLabel: 'Loading calendar events...',
                  statePadding: EdgeInsets.all(SharedDesignTokens.spacingLg),
                );
              }
              if (errorMessage != null && errorMessage.trim().isNotEmpty) {
                return Center(
                  child: DaywellContentState(
                    status: DaywellContentStatus.error,
                    errorTitle: 'Unable to load calendar events',
                    errorMessage: errorMessage,
                    retryLabel: 'Retry',
                    onRetry: () =>
                        unawaited(widget.calendarController.loadAll()),
                    statePadding:
                        const EdgeInsets.all(SharedDesignTokens.spacingLg),
                  ),
                );
              }

              final tasksCtrl = widget.tasksController;
              final rhythmCtrl = widget.dailyRhythmController;
              final currentNotes = widget.notesController?.state.notes;
              if (!identical(_lastIndexedNotes, currentNotes)) {
                _lastIndexedNotes = currentNotes;
                _cachedEventNoteIndex = currentNotes != null
                    ? CalendarNotesHelper.buildEventNoteIndex(currentNotes)
                    : const CalendarEventNoteIndex.empty();
              }
              return LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final showInlineWorkspaceActions = constraints.maxWidth >=
                      CalendarMonthHeaderBar.wideViewportBreakpoint;
                  return CalendarWorkspaceContent(
                    calendarState: calendarState,
                    viewMode: _currentViewMode,
                    displayedMonth: _displayedMonth,
                    agendaAnchorDate: _agendaAnchorDate,
                    tickerWindowStartDate: _tickerWindowStartDate,
                    agendaScrollToDateNonce: _agendaScrollNonce,
                    categoryFilter: _categoryFilter,
                    isSearchExpanded: _isSearchExpanded,
                    searchController: _searchController,
                    searchFocusNode: _searchFocusNode,
                    searchQuery: _searchQuery,
                    allTasks: tasksCtrl?.state.tasks ?? const <TaskEntity>[],
                    notes: currentNotes,
                    eventNoteIndex: _cachedEventNoteIndex,
                    rhythmState: rhythmCtrl?.state,
                    showInlineWorkspaceActions: showInlineWorkspaceActions,
                    onOpenMonthYearJump: () =>
                        unawaited(_openMonthYearJumpDialog()),
                    onOpenToday: _jumpToToday,
                    onToggleSearch: _toggleSearch,
                    onOpenOptions: () => unawaited(
                      _openOptionsSheet(
                        includeWorkspaceShortcuts: !showInlineWorkspaceActions,
                      ),
                    ),
                    onOpenQuickCapture: widget.onOpenQuickCapture,
                    onOpenMore: widget.onOpenMore,
                    onClearCategoryFilter: () {
                      setState(() => _categoryFilter = 'all');
                      if (_searchQuery.trim().isNotEmpty) {
                        setState(() {
                          _isSearchLoading = true;
                          _searchErrorMessage = null;
                        });
                        unawaited(_runRepositorySearch(_searchQuery));
                      }
                    },
                    onNavigateMonth: _navigateMonth,
                    onRequestNotificationPermission: () => unawaited(
                      widget.calendarController.requestNotificationPermission(),
                    ),
                    onClearReminderNotice:
                        widget.calendarController.clearReminderNotice,
                    onSelectViewMode: _setViewMode,
                    onSelectDensityMode:
                        widget.calendarController.setMonthDensityMode,
                    onSelectDate:
                        widget.calendarController.setSelectedCalendarDate,
                    onTickerSelectDate: _handleTickerSelectDate,
                    onStepTickerWindow: _handleStepTickerWindow,
                    onAgendaVisibleDateChanged: _handleAgendaVisibleDateChanged,
                    onStepWeek: _stepWeek,
                    onStepDay: _stepDay,
                    onSearchChanged: _handleSearchChanged,
                    onClearSearch: _clearSearch,
                    onCancelSearch: _cancelSearch,
                    onAgendaAnchorChanged: (anchor) =>
                        setState(() => _agendaAnchorDate = anchor),
                    onEditEvent: (ev) =>
                        unawaited(_openEventForm(existing: ev)),
                    onAddEvent: ({CalendarDate? initialDate}) =>
                        unawaited(_openEventForm(initialDate: initialDate)),
                    onOpenTasks: widget.onOpenTasks,
                    onOpenTask: widget.onOpenTask,
                    searchEventResults: _searchEventResults,
                    isSearchLoading: _isSearchLoading,
                    searchErrorMessage: _searchErrorMessage,
                    onRetrySearch: _retrySearch,
                    onSelectSearchEvent: _handleSelectSearchEvent,
                    onSelectSearchTask: widget.onOpenTask != null
                        ? _handleSelectSearchTask
                        : null,
                    onToggleTask: tasksCtrl != null
                        ? (TaskEntity task) => unawaited(
                              toggleCalendarTaskWithUndo(
                                context: context,
                                task: task,
                                tasksController: tasksCtrl,
                                projectsController: widget.projectsController,
                                isMounted: () => mounted,
                              ),
                            )
                        : null,
                    onRetryRhythm: rhythmCtrl != null
                        ? () => unawaited(rhythmCtrl.loadAll())
                        : null,
                  );
                },
              );
            },
          ),
        );
      },
    );
  }
}
