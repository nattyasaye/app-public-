import 'dart:async';
import 'package:flutter/material.dart';
import '../../application/calendar/calendar_controller.dart';
import '../../application/calendar/calendar_state.dart';
import '../../application/daily_rhythm/daily_rhythm_controller.dart';
import '../../application/notes/notes_controller.dart';
import '../../application/projects/projects_controller.dart';
import '../../application/tasks/tasks_controller.dart';
import '../../core/date/shared_date.dart';
import '../../core/shared_foundation.dart';
import '../../core/theme/daywell_theme.dart';
import '../../domain/calendar/calendar_models.dart';
import '../../domain/calendar/calendar_reminder_engine.dart';
import '../../domain/calendar/calendar_view_helpers.dart';
import '../../domain/daily_rhythm/daily_rhythm_models.dart';
import '../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../../domain/notes/calendar_notes_helpers.dart';
import '../../domain/notes/note_helpers.dart';
import '../../domain/notes/note_models.dart';
import '../../domain/tasks/task_calendar_engine.dart';
import '../../domain/tasks/task_models.dart';
import '../shell/daywell_shell_routes.dart';
import '../widgets/daily_rhythm_dashboard_widgets.dart';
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
  static const List<String> _weekdayHeaders = <String>[
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  late CalendarDate _displayedMonth;
  late CalendarDate _lastSyncedSelectedDate;
  late CalendarSystem _lastPrimarySystem;
  late int _lastExternalFocusNonce;
  CalendarDate _agendaAnchorDate = CalendarDate.today();
  String _viewMode = 'month'; // 'month', 'week', 'day', 'agenda'
  String _categoryFilter = 'all';
  String _searchQuery = '';
  late final TextEditingController _searchController;
  final List<({String viewMode, CalendarDate selectedDate})> _navHistory =
      <({String viewMode, CalendarDate selectedDate})>[];
  bool _isPoppingNavHistory = false;
  int? _lastHandledEventFocusNonce;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    final state = widget.calendarController.state;
    _lastSyncedSelectedDate = state.selectedCalendarDate;
    _lastPrimarySystem = state.primaryCalendarSystem;
    _lastExternalFocusNonce = state.externalFocusNonce;
    _displayedMonth = CalendarViewHelpers.normalizeMonthAnchor(
      _lastSyncedSelectedDate,
      _lastPrimarySystem,
    );
    _navHistory.add(
      (viewMode: _viewMode, selectedDate: _lastSyncedSelectedDate),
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
      _syncDisplayedMonthFromController();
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
      unawaited(_showEventFormModal(existing: target));
    });
  }

  @override
  void dispose() {
    widget.shellController?.unregisterTabBackHandler(
      DaywellTabId.calendar,
      _handleModuleBack,
    );
    widget.calendarController.removeListener(_onCalendarStateChanged);
    _searchController.dispose();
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
    if (_navHistory.length <= 1) {
      return false;
    }
    _navHistory.removeLast();
    final target = _navHistory.last;
    _isPoppingNavHistory = true;
    try {
      final system = widget.calendarController.state.primaryCalendarSystem;
      if (mounted) {
        setState(() {
          _viewMode = target.viewMode;
          _lastSyncedSelectedDate = target.selectedDate;
          _displayedMonth = CalendarViewHelpers.normalizeMonthAnchor(
            target.selectedDate,
            system,
          );
        });
      }
      widget.calendarController.setSelectedCalendarDate(target.selectedDate);
    } finally {
      _isPoppingNavHistory = false;
    }
    return true;
  }

  void _onCalendarStateChanged() {
    _syncDisplayedMonthFromController();
  }

  void _syncDisplayedMonthFromController() {
    final state = widget.calendarController.state;
    final selected = state.selectedCalendarDate;
    final system = state.primaryCalendarSystem;
    final systemChanged = system != _lastPrimarySystem;
    final hasExternalFocus =
        state.externalFocusNonce != _lastExternalFocusNonce;
    if (hasExternalFocus) {
      _lastExternalFocusNonce = state.externalFocusNonce;
    }

    if (selected != _lastSyncedSelectedDate ||
        hasExternalFocus ||
        systemChanged) {
      final targetMode =
          hasExternalFocus && _viewMode == 'agenda' ? 'month' : _viewMode;
      _lastSyncedSelectedDate = selected;
      _lastPrimarySystem = system;
      _recordNavState(viewMode: targetMode, selectedDate: selected);

      final selectedCoords = CalendarViewHelpers.getMonthCoordinatesForSystem(
        selected,
        system,
      );
      final displayedCoords = CalendarViewHelpers.getMonthCoordinatesForSystem(
        _displayedMonth,
        system,
      );
      final needsMonthUpdate = systemChanged ||
          selectedCoords.year != displayedCoords.year ||
          selectedCoords.month != displayedCoords.month;
      final needsModeUpdate = targetMode != _viewMode;
      if ((needsMonthUpdate || needsModeUpdate) && mounted) {
        setState(() {
          if (needsModeUpdate) {
            _viewMode = targetMode;
          }
          if (needsMonthUpdate) {
            _displayedMonth = CalendarViewHelpers.normalizeMonthAnchor(
              selected,
              system,
            );
          }
        });
      }
    }
  }

  void _navigateMonth(int delta) {
    final system = widget.calendarController.state.primaryCalendarSystem;
    setState(() {
      _displayedMonth = CalendarViewHelpers.stepMonthAnchor(
        _displayedMonth,
        system,
        delta,
      );
    });
  }

  void _stepWeek(int deltaWeeks) {
    final current = widget.calendarController.state.selectedCalendarDate;
    final next = CalendarViewHelpers.stepWeekDate(current, deltaWeeks);
    widget.calendarController.setSelectedCalendarDate(next);
  }

  void _stepDay(int deltaDays) {
    final current = widget.calendarController.state.selectedCalendarDate;
    final next = current.addDays(deltaDays);
    widget.calendarController.setSelectedCalendarDate(next);
  }

  void _jumpToToday() {
    final today = CalendarDate.today();
    final system = widget.calendarController.state.primaryCalendarSystem;
    setState(() {
      _displayedMonth = CalendarViewHelpers.normalizeMonthAnchor(today, system);
      _agendaAnchorDate = today;
    });
    widget.calendarController.setSelectedCalendarDate(today);
  }

  Future<void> _showMonthYearJumpDialog() async {
    final state = widget.calendarController.state;
    final system = state.primaryCalendarSystem;
    final initialCoords = CalendarViewHelpers.getMonthCoordinatesForSystem(
      _displayedMonth,
      system,
    );
    var pickerYear = initialCoords.year;
    final currentMonth = initialCoords.month;
    final currentYear = initialCoords.year;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final semantic = ctx.daywellColors;
          final colorScheme = Theme.of(ctx).colorScheme;
          final textTheme = Theme.of(ctx).textTheme;
          final options = CalendarViewHelpers.buildMonthPickerOptions(
            system,
            pickerYear,
          );
          final isEth = system == CalendarSystem.ethiopian;
          final isLeap = CalendarDate.isLeapYearFor(system, pickerYear);

          return Dialog(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Padding(
                padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            isEth
                                ? 'Ethiopian Month & Year'
                                : 'Gregorian Month & Year',
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: semantic.textPrimary,
                            ),
                          ),
                        ),
                        DaywellButton(
                          label: 'Today',
                          variant: DaywellButtonVariant.secondary,
                          size: DaywellButtonSize.compact,
                          onPressed: () {
                            Navigator.pop(dialogContext);
                            _jumpToToday();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingSm),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SharedDesignTokens.spacingSm,
                        vertical: SharedDesignTokens.spacingXs,
                      ),
                      decoration: BoxDecoration(
                        color: semantic.surfaceSubtle,
                        borderRadius: BorderRadius.circular(
                          SharedDesignTokens.radiusMd,
                        ),
                        border: Border.all(color: semantic.border),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          DaywellIconButton(
                            icon: Icons.chevron_left,
                            tooltip: 'Previous Year',
                            onPressed: () =>
                                setDialogState(() => pickerYear -= 1),
                          ),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  isEth ? '$pickerYear E.C.' : '$pickerYear',
                                  textAlign: TextAlign.center,
                                  style: textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: semantic.textPrimary,
                                  ),
                                ),
                                if (isEth)
                                  Text(
                                    isLeap
                                        ? 'Leap year (Pagume 6d)'
                                        : 'Ordinary year (Pagume 5d)',
                                    textAlign: TextAlign.center,
                                    style: textTheme.labelSmall?.copyWith(
                                      color: semantic.textMuted,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          DaywellIconButton(
                            icon: Icons.chevron_right,
                            tooltip: 'Next Year',
                            onPressed: () =>
                                setDialogState(() => pickerYear += 1),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: options.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 2.15,
                      ),
                      itemBuilder: (_, idx) {
                        final opt = options[idx];
                        final sameYear = pickerYear == currentYear;
                        final isSelectedOption =
                            sameYear && opt.month == currentMonth;
                        return InkWell(
                          borderRadius: BorderRadius.circular(
                            SharedDesignTokens.radiusSm,
                          ),
                          onTap: () {
                            final resolved =
                                CalendarViewHelpers.resolveDateForMonthJump(
                              currentSelectedDate: state.selectedCalendarDate,
                              system: system,
                              targetYear: pickerYear,
                              targetMonth: opt.month,
                            );
                            Navigator.pop(dialogContext);
                            setState(() {
                              _displayedMonth =
                                  CalendarViewHelpers.normalizeMonthAnchor(
                                resolved,
                                system,
                              );
                            });
                            widget.calendarController.setSelectedCalendarDate(
                              resolved,
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: SharedDesignTokens.spacingXs,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: isSelectedOption
                                  ? colorScheme.primary
                                  : opt.isPagume
                                      ? colorScheme.primaryContainer
                                      : semantic.surfaceSubtle,
                              borderRadius: BorderRadius.circular(
                                SharedDesignTokens.radiusSm,
                              ),
                              border: Border.all(
                                color: isSelectedOption
                                    ? colorScheme.primary
                                    : semantic.border,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  opt.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: isSelectedOption
                                        ? colorScheme.onPrimary
                                        : semantic.textPrimary,
                                  ),
                                ),
                                if (opt.isPagume)
                                  Text(
                                    '13th · ${opt.daysInMonth}d',
                                    style: textTheme.labelSmall?.copyWith(
                                      fontSize: 10,
                                      color: isSelectedOption
                                          ? colorScheme.onPrimary
                                          : colorScheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  )
                                else if (opt.amharicName != null)
                                  Text(
                                    opt.amharicName!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.labelSmall?.copyWith(
                                      fontSize: 10,
                                      color: isSelectedOption
                                          ? colorScheme.onPrimary
                                          : semantic.textMuted,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingSm),
                    Align(
                      alignment: Alignment.centerRight,
                      child: DaywellButton(
                        label: 'Close',
                        variant: DaywellButtonVariant.text,
                        size: DaywellButtonSize.compact,
                        onPressed: () => Navigator.pop(dialogContext),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  String _categoryLabel(String category) {
    return CalendarViewHelpers.formatCategoryLabel(category);
  }

  DaywellStatusTone _categoryTone(String category) {
    switch (CalendarViewHelpers.normalizeCategoryKey(category)) {
      case 'work':
        return DaywellStatusTone.success;
      case 'finance':
        return DaywellStatusTone.warning;
      case 'health':
        return DaywellStatusTone.error;
      default:
        return DaywellStatusTone.info;
    }
  }

  Color _categoryAccentColor(BuildContext context, String category) {
    final semantic = context.daywellColors;
    final primary = Theme.of(context).colorScheme.primary;
    switch (CalendarViewHelpers.normalizeCategoryKey(category)) {
      case 'work':
        return primary;
      case 'finance':
        return semantic.warning;
      case 'health':
        return semantic.error;
      case 'family':
        return semantic.transfer;
      default:
        return semantic.info;
    }
  }

  Future<void> _toggleTaskWithUndo(TaskEntity task) async {
    final tasksCtrl = widget.tasksController;
    if (tasksCtrl == null) return;
    final projectsCtrl = widget.projectsController;
    final wasCompleted = task.isCompleted;
    final previousSnapshot = task;
    final res = await tasksCtrl.toggleTaskWithRecurrence(task.id);

    if (res.updatedTask != null &&
        projectsCtrl != null &&
        res.updatedTask!.projectId != null) {
      await projectsCtrl.syncTaskSectionLink(
        res.updatedTask!.projectId!,
        res.updatedTask!,
      );
    }
    if (res.generatedNextTask != null &&
        projectsCtrl != null &&
        res.generatedNextTask!.projectId != null) {
      await projectsCtrl.copyTaskSectionLink(
        res.generatedNextTask!.projectId!,
        task.id,
        res.generatedNextTask!,
      );
    }
    if (!mounted) return;
    final nextDate =
        res.generatedNextTask?.dueDate ?? res.generatedNextTask?.scheduledDate;
    final message = wasCompleted
        ? 'Reopened "${task.title}"'
        : res.generatedNextTask != null
            ? 'Completed "${task.title}" · Next: ${nextDate?.toIsoString() ?? 'scheduled'}'
            : res.seriesEnded
                ? 'Completed "${task.title}" · Series ended'
                : 'Completed "${task.title}"';

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            unawaited(() async {
              if (res.generatedNextTask != null &&
                  projectsCtrl != null &&
                  res.generatedNextTask!.projectId != null) {
                await projectsCtrl.detachTaskFromProjectSections(
                  res.generatedNextTask!.projectId!,
                  res.generatedNextTask!.id,
                );
              }
              await tasksCtrl.undoGeneratedRecurrenceCompletion(
                previousTask: previousSnapshot,
                generatedNextTaskId: res.generatedNextTask?.id,
              );
              if (projectsCtrl != null && previousSnapshot.projectId != null) {
                await projectsCtrl.syncTaskSectionLink(
                  previousSnapshot.projectId!,
                  previousSnapshot,
                );
              }
            }());
          },
        ),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  Future<CalendarDate?> _pickDate(CalendarDate initial) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.toGregorianUtcMidnight(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return null;
    return CalendarDate.fromDateComponents(picked);
  }

  Future<String?> _pickTime(String? initial) async {
    final parsed = initial != null ? DayTimeOfDay.tryParse(initial) : null;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: parsed?.hour ?? 10,
        minute: parsed?.minute ?? 0,
      ),
    );
    if (picked == null) return null;
    final hh = picked.hour.toString().padLeft(2, '0');
    final mm = picked.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  Future<void> _showEventFormModal({
    CalendarEventEntity? existing,
    CalendarDate? initialDate,
  }) async {
    final isEditing = existing != null;
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    var eventDate = existing?.startDate ??
        initialDate ??
        widget.calendarController.state.selectedCalendarDate;
    CalendarDate? endDate = existing?.endDate;
    var isAllDay = existing?.isAllDay ?? false;
    var startTime = existing?.startTime ?? '10:00';
    var endTime = existing?.endTime ?? '11:00';
    final rawExistingCategory = existing?.category.trim() ?? '';
    final normalizedExistingCategory =
        CalendarViewHelpers.normalizeCategoryKey(rawExistingCategory);
    final matchesStandardCategory = CalendarViewHelpers.standardCategories
        .any((opt) => opt.key == normalizedExistingCategory);
    var category = rawExistingCategory.isEmpty
        ? SharedCalendarContracts.defaultCategory
        : matchesStandardCategory
            ? normalizedExistingCategory
            : rawExistingCategory;
    final formCategoryOptions =
        CalendarViewHelpers.buildFormCategoryOptions(category);
    var hasReminder = existing?.hasReminder ?? true;
    String? titleError;
    String? timeError;
    final initialTitle = titleCtrl.text;
    final initialNotes = notesCtrl.text;
    final initialEventDate = eventDate;
    final initialEndDate = endDate;
    final initialIsAllDay = isAllDay;
    final initialStartTime = startTime;
    final initialEndTime = endTime;
    final initialCategory = category;
    final initialHasReminder = hasReminder;
    var didCommitOrDelete = false;
    var isPromptingDiscard = false;
    var lastDirty = false;
    var showMoreDetails =
        isEditing && (endDate != null || notesCtrl.text.trim().isNotEmpty);

    bool hasUnsavedChanges() {
      if (didCommitOrDelete) return false;
      return titleCtrl.text != initialTitle ||
          notesCtrl.text != initialNotes ||
          eventDate != initialEventDate ||
          endDate != initialEndDate ||
          isAllDay != initialIsAllDay ||
          startTime != initialStartTime ||
          endTime != initialEndTime ||
          category != initialCategory ||
          hasReminder != initialHasReminder;
    }

    var scopeAttached = false;
    void disposeControllers() {
      titleCtrl.dispose();
      notesCtrl.dispose();
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(SharedDesignTokens.radiusSheet),
        ),
      ),
      builder: (ctx) {
        scopeAttached = true;
        return _ModalDisposeScope(
          onDispose: disposeControllers,
          child: StatefulBuilder(
            builder: (modalContext, setModalState) {
              final semantic = modalContext.daywellColors;
              final dirty = hasUnsavedChanges();
              final selectedCategory =
                  formCategoryOptions.any((o) => o.key == category)
                      ? category
                      : SharedCalendarContracts.defaultCategory;
              final calendarState = widget.calendarController.state;
              final showPermissionWarning = hasReminder &&
                  calendarState.notificationPermissionStatus ==
                      CalendarNotificationPermissionStatus.denied;

              Future<bool> commitEvent({bool popModal = true}) async {
                final title = titleCtrl.text.trim();
                if (title.isEmpty) {
                  setModalState(
                    () => titleError = 'Event title is required',
                  );
                  return false;
                }
                if (!isAllDay && (endDate == null || endDate == eventDate)) {
                  final startTod = DayTimeOfDay.parse(startTime);
                  final endTod = DayTimeOfDay.parse(endTime);
                  if (endTod < startTod) {
                    setModalState(
                      () => timeError = 'End time cannot precede start time',
                    );
                    return false;
                  }
                }
                final trimmedNotes = notesCtrl.text.trim();
                if (isEditing) {
                  final updated = existing.copyWith(
                    title: title,
                    dateIso: eventDate.toIsoString(),
                    endDateIso: endDate?.toIsoString(),
                    clearEndDate: endDate == null,
                    startTime: isAllDay ? null : startTime,
                    endTime: isAllDay ? null : endTime,
                    clearStartTime: isAllDay,
                    clearEndTime: isAllDay,
                    isAllDay: isAllDay,
                    category: category,
                    hasReminder: hasReminder,
                    notes: trimmedNotes.isEmpty ? null : trimmedNotes,
                    clearNotes: trimmedNotes.isEmpty,
                  );
                  await widget.calendarController.updateEvent(updated);
                } else {
                  await widget.calendarController.createEvent(
                    title: title,
                    dateIso: eventDate.toIsoString(),
                    endDateIso: endDate?.toIsoString(),
                    startTime: isAllDay ? null : startTime,
                    endTime: isAllDay ? null : endTime,
                    isAllDay: isAllDay,
                    category: category,
                    hasReminder: hasReminder,
                    notes: trimmedNotes.isEmpty ? null : trimmedNotes,
                  );
                  widget.calendarController.setSelectedCalendarDate(eventDate);
                }
                didCommitOrDelete = true;
                if (popModal && ctx.mounted) Navigator.pop(ctx);
                return true;
              }

              Future<bool> confirmNavigateToNote() async {
                if (isPromptingDiscard || didCommitOrDelete) return false;
                if (!hasUnsavedChanges()) return true;
                isPromptingDiscard = true;
                try {
                  final action = await DaywellUnsavedChangesDialog.show(
                    modalContext,
                    saveLabel: isEditing ? 'Save' : 'Add Event',
                  );
                  if (!modalContext.mounted || !ctx.mounted) return false;
                  switch (action) {
                    case DaywellUnsavedChangesAction.save:
                      return await commitEvent(popModal: false);
                    case DaywellUnsavedChangesAction.discard:
                      didCommitOrDelete = true;
                      return true;
                    case DaywellUnsavedChangesAction.cancel:
                      return false;
                  }
                } finally {
                  isPromptingDiscard = false;
                }
              }

              Future<void> handleAttemptPop() async {
                if (isPromptingDiscard || didCommitOrDelete) return;
                if (!hasUnsavedChanges()) {
                  if (ctx.mounted) Navigator.pop(ctx);
                  return;
                }
                isPromptingDiscard = true;
                try {
                  final action = await DaywellUnsavedChangesDialog.show(
                    modalContext,
                    saveLabel: isEditing ? 'Save' : 'Add Event',
                  );
                  if (!modalContext.mounted || !ctx.mounted) return;
                  switch (action) {
                    case DaywellUnsavedChangesAction.save:
                      await commitEvent();
                      return;
                    case DaywellUnsavedChangesAction.discard:
                      didCommitOrDelete = true;
                      Navigator.pop(ctx);
                      return;
                    case DaywellUnsavedChangesAction.cancel:
                      return;
                  }
                } finally {
                  isPromptingDiscard = false;
                }
              }

              return PopScope<Object?>(
                canPop: !dirty,
                onPopInvokedWithResult: (bool didPop, Object? _) {
                  if (!didPop) {
                    unawaited(handleAttemptPop());
                  }
                },
                child: Padding(
                  padding: EdgeInsets.only(
                    top: SharedDesignTokens.spacingMd,
                    left: SharedDesignTokens.spacingMd,
                    right: SharedDesignTokens.spacingMd,
                    bottom: MediaQuery.of(modalContext).viewInsets.bottom +
                        SharedDesignTokens.spacingMd,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isEditing ? 'Edit Event' : 'Add Event',
                          style: Theme.of(modalContext).textTheme.titleLarge,
                        ),
                        const SizedBox(
                          height: SharedDesignTokens.spacingCompact,
                        ),
                        DaywellTextField(
                          controller: titleCtrl,
                          autofocus: !isEditing,
                          isRequired: true,
                          label: 'Event Title',
                          hintText: 'e.g. Clinic Appointment',
                          errorText: titleError,
                          onChanged: (_) {
                            final nowDirty = hasUnsavedChanges();
                            if (titleError != null || nowDirty != lastDirty) {
                              lastDirty = nowDirty;
                              setModalState(() => titleError = null);
                            }
                          },
                        ),
                        const SizedBox(
                          height: SharedDesignTokens.spacingCompact,
                        ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: DaywellButton(
                                label: 'Date: ${eventDate.toIsoString()}',
                                variant: DaywellButtonVariant.outlined,
                                size: DaywellButtonSize.compact,
                                leadingIcon: Icons.calendar_today_outlined,
                                onPressed: () async {
                                  final picked = await _pickDate(eventDate);
                                  if (picked != null) {
                                    setModalState(() {
                                      eventDate = picked;
                                      if (endDate != null &&
                                          endDate!.isBefore(eventDate)) {
                                        endDate = null;
                                      }
                                    });
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: SharedDesignTokens.spacingSm),
                            Expanded(
                              child: DaywellDropdownField<String>(
                                label: 'Category',
                                value: selectedCategory,
                                items: [
                                  for (final opt in formCategoryOptions)
                                    DropdownMenuItem(
                                      value: opt.key,
                                      child: Text(opt.label),
                                    ),
                                ],
                                onChanged: (v) {
                                  if (v != null) {
                                    setModalState(() => category = v);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingSm),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('All Day'),
                          value: isAllDay,
                          onChanged: (val) => setModalState(() {
                            isAllDay = val;
                            timeError = null;
                          }),
                        ),
                        if (!isAllDay) ...[
                          Row(
                            children: [
                              Expanded(
                                child: DaywellButton(
                                  label: 'Start: $startTime',
                                  variant: DaywellButtonVariant.outlined,
                                  size: DaywellButtonSize.compact,
                                  leadingIcon: Icons.schedule_outlined,
                                  onPressed: () async {
                                    final picked = await _pickTime(startTime);
                                    if (picked != null) {
                                      setModalState(() {
                                        startTime = picked;
                                        timeError = null;
                                      });
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(
                                width: SharedDesignTokens.spacingSm,
                              ),
                              Expanded(
                                child: DaywellButton(
                                  label: 'End: $endTime',
                                  variant: DaywellButtonVariant.outlined,
                                  size: DaywellButtonSize.compact,
                                  leadingIcon: Icons.schedule,
                                  onPressed: () async {
                                    final picked = await _pickTime(endTime);
                                    if (picked != null) {
                                      setModalState(() {
                                        endTime = picked;
                                        timeError = null;
                                      });
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                          if (timeError != null) ...[
                            const SizedBox(
                              height: SharedDesignTokens.spacingXs,
                            ),
                            Text(
                              timeError!,
                              style: Theme.of(modalContext)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: semantic.error),
                            ),
                          ],
                        ],
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Reminder'),
                          subtitle: Text(
                            !hasReminder
                                ? 'No notification scheduled for this event'
                                : isAllDay
                                    ? 'Notifies at 9:00 AM EAT on the start date'
                                    : 'Notifies at $startTime EAT${endDate != null && endDate != eventDate ? ' on the start date' : ''}',
                            style: Theme.of(modalContext)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  color: semantic.textSecondary,
                                ),
                          ),
                          value: hasReminder,
                          onChanged: (val) =>
                              setModalState(() => hasReminder = val),
                        ),
                        if (showPermissionWarning) ...[
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: SharedDesignTokens.spacingXs,
                            ),
                            child: Text(
                              'Device notification permission is off. Your reminder preference will still be saved.',
                              style: Theme.of(modalContext)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: semantic.warning),
                            ),
                          ),
                        ],
                        InkWell(
                          borderRadius: BorderRadius.circular(
                            SharedDesignTokens.radiusSm,
                          ),
                          onTap: () => setModalState(
                            () => showMoreDetails = !showMoreDetails,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: SharedDesignTokens.spacingXs,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    showMoreDetails
                                        ? 'Fewer details'
                                        : 'More details (Multi-day, Notes)',
                                    style: Theme.of(modalContext)
                                        .textTheme
                                        .labelLarge
                                        ?.copyWith(
                                          color: Theme.of(modalContext)
                                              .colorScheme
                                              .primary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                ),
                                Icon(
                                  showMoreDetails
                                      ? Icons.expand_less
                                      : Icons.expand_more,
                                  color: Theme.of(modalContext)
                                      .colorScheme
                                      .primary,
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (showMoreDetails) ...[
                          const SizedBox(height: SharedDesignTokens.spacingXs),
                          Wrap(
                            spacing: SharedDesignTokens.spacingSm,
                            runSpacing: SharedDesignTokens.spacingSm,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              DaywellButton(
                                label: endDate != null
                                    ? 'End: ${endDate!.toIsoString()}'
                                    : 'Multi-day End',
                                variant: DaywellButtonVariant.outlined,
                                size: DaywellButtonSize.compact,
                                leadingIcon: Icons.event_outlined,
                                onPressed: () async {
                                  final picked =
                                      await _pickDate(endDate ?? eventDate);
                                  if (picked != null &&
                                      !picked.isBefore(eventDate)) {
                                    setModalState(() => endDate = picked);
                                  }
                                },
                              ),
                              if (endDate != null)
                                DaywellIconButton(
                                  icon: Icons.clear,
                                  tooltip: 'Clear end date',
                                  onPressed: () =>
                                      setModalState(() => endDate = null),
                                ),
                            ],
                          ),
                          const SizedBox(
                            height: SharedDesignTokens.spacingCompact,
                          ),
                          DaywellTextField(
                            controller: notesCtrl,
                            label: 'Notes (optional)',
                            hintText: 'Location or details...',
                            maxLines: 2,
                            onChanged: (_) {
                              final nowDirty = hasUnsavedChanges();
                              if (nowDirty != lastDirty) {
                                lastDirty = nowDirty;
                                setModalState(() {});
                              }
                            },
                          ),
                        ],
                        if (isEditing && widget.notesController != null) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          _buildModalLinkedNotesSection(
                            modalContext: modalContext,
                            sheetNavigatorContext: ctx,
                            event: existing,
                            notesController: widget.notesController!,
                            onConfirmBeforeNavigate: confirmNavigateToNote,
                          ),
                        ],
                        const SizedBox(height: SharedDesignTokens.spacingMd),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            if (isEditing)
                              DaywellButton(
                                label: 'Delete',
                                variant: DaywellButtonVariant.destructive,
                                size: DaywellButtonSize.compact,
                                leadingIcon: Icons.delete_outline,
                                onPressed: () async {
                                  final confirmed =
                                      await DaywellConfirmationDialog.show(
                                    modalContext,
                                    title: 'Delete event?',
                                    message:
                                        'Delete "${existing.title}" from Calendar?',
                                    confirmLabel: 'Delete',
                                    isDestructive: true,
                                    icon: Icons.delete_outline,
                                  );
                                  if (!confirmed) return;
                                  await widget.calendarController
                                      .deleteEvent(existing.id);
                                  didCommitOrDelete = true;
                                  if (ctx.mounted) Navigator.pop(ctx);
                                },
                              )
                            else
                              const SizedBox.shrink(),
                            Row(
                              children: [
                                DaywellButton(
                                  label: 'Cancel',
                                  variant: DaywellButtonVariant.text,
                                  size: DaywellButtonSize.compact,
                                  onPressed: () =>
                                      unawaited(Navigator.of(ctx).maybePop()),
                                ),
                                const SizedBox(
                                  width: SharedDesignTokens.spacingSm,
                                ),
                                DaywellButton(
                                  label: isEditing ? 'Save' : 'Add Event',
                                  variant: DaywellButtonVariant.primary,
                                  size: DaywellButtonSize.compact,
                                  onPressed: () => unawaited(commitEvent()),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
    if (!scopeAttached) {
      disposeControllers();
    }
  }

  String _formatReadableNoteDate(DateTime utcUpdatedAt) {
    final eth =
        CalendarDate.fromUtcInstantInEthiopia(utcUpdatedAt).toEthiopian();
    return SharedDateFormatter.formatEthiopian(
      eth,
      useAmharic: false,
      includeEra: false,
    );
  }

  Widget _buildModalLinkedNotesSection({
    required BuildContext modalContext,
    required BuildContext sheetNavigatorContext,
    required CalendarEventEntity event,
    required NotesController notesController,
    required Future<bool> Function() onConfirmBeforeNavigate,
  }) {
    final semantic = modalContext.daywellColors;
    final colorScheme = Theme.of(modalContext).colorScheme;
    final textTheme = Theme.of(modalContext).textTheme;

    return ListenableBuilder(
      listenable: notesController,
      builder: (context, _) {
        final linkedNotes = CalendarNotesHelper.getNotesForEvent(
          notesController.state.notes,
          event.id,
          includeArchived: true,
          includeTrashed: false,
        );

        Future<void> handleOpenLinkedNote(String noteId) async {
          if (widget.onOpenNote == null) return;
          final approved = await onConfirmBeforeNavigate();
          if (!approved || !sheetNavigatorContext.mounted) return;
          Navigator.pop(sheetNavigatorContext);
          widget.onOpenNote!(noteId);
        }

        Future<void> handleCreateNote() async {
          if (widget.onOpenNote != null) {
            final approved = await onConfirmBeforeNavigate();
            if (!approved || !sheetNavigatorContext.mounted) return;
          }
          final created = await notesController.createNote(
            title: CalendarNotesHelper.buildDefaultEventNoteTitle(event),
            content: '',
            linkedModule: NoteEntity.calendarLinkModule,
            linkedId: event.id,
          );
          if (!sheetNavigatorContext.mounted) return;
          if (widget.onOpenNote != null) {
            Navigator.pop(sheetNavigatorContext);
            widget.onOpenNote!(created.id);
          } else {
            ScaffoldMessenger.of(sheetNavigatorContext).clearSnackBars();
            ScaffoldMessenger.of(sheetNavigatorContext).showSnackBar(
              SnackBar(
                content: Text('Created linked note "${created.displayTitle}"'),
              ),
            );
          }
        }

        void handleOpenLinkPicker() {
          unawaited(
            showModalBottomSheet<void>(
              context: modalContext,
              isScrollControlled: true,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(SharedDesignTokens.radiusSheet),
                ),
              ),
              builder: (_) => _LinkExistingEventNoteSheet(
                notesController: notesController,
                calendarController: widget.calendarController,
                tasksController: widget.tasksController,
                event: event,
              ),
            ),
          );
        }

        Future<void> handleUnlinkNote(NoteEntity note) async {
          final res = await notesController.unlinkNote(note.id);
          if (!mounted || res == null) return;
          ScaffoldMessenger.of(this.context).clearSnackBars();
          ScaffoldMessenger.of(this.context).showSnackBar(
            SnackBar(
              content: Text('Unlinked "${note.displayTitle}" from event'),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () {
                  unawaited(() async {
                    final targetExists = widget.calendarController.state.events
                        .any((e) => e.id == event.id);
                    if (!targetExists) {
                      if (mounted) {
                        ScaffoldMessenger.of(this.context).clearSnackBars();
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Could not undo: event is no longer available.',
                            ),
                          ),
                        );
                      }
                      return;
                    }
                    final restored = await notesController.linkNoteToEntity(
                      note.id,
                      module: NoteEntity.calendarLinkModule,
                      entityId: event.id,
                      allowReassign: false,
                    );
                    if (restored == null && mounted) {
                      ScaffoldMessenger.of(this.context).clearSnackBars();
                      ScaffoldMessenger.of(this.context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Could not undo: note relationship changed.',
                          ),
                        ),
                      );
                    }
                  }());
                },
              ),
              duration: const Duration(seconds: 4),
            ),
          );
        }

        return DaywellCard(
          color: semantic.surfaceSubtle,
          padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.note_alt_outlined,
                    size: DaywellIconSize.sm,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingXs),
                  Expanded(
                    child: Text(
                      'LINKED NOTES (${linkedNotes.length})',
                      style: DaywellTypography.caption(
                        color: semantic.textMuted,
                      ).copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              Wrap(
                spacing: SharedDesignTokens.spacingSm,
                runSpacing: SharedDesignTokens.spacingXs,
                children: [
                  DaywellButton(
                    label: 'Link Existing',
                    variant: DaywellButtonVariant.outlined,
                    size: DaywellButtonSize.compact,
                    leadingIcon: Icons.add_link,
                    onPressed: handleOpenLinkPicker,
                  ),
                  DaywellButton(
                    label: 'New Note',
                    variant: DaywellButtonVariant.secondary,
                    size: DaywellButtonSize.compact,
                    leadingIcon: Icons.note_add_outlined,
                    onPressed: () => unawaited(handleCreateNote()),
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              if (linkedNotes.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
                  decoration: BoxDecoration(
                    color: semantic.card,
                    borderRadius:
                        BorderRadius.circular(SharedDesignTokens.radiusSm),
                    border: Border.all(color: semantic.border),
                  ),
                  child: Text(
                    'No notes linked to this event yet. Create a new note or link an existing note for prep and follow-ups.',
                    style: textTheme.bodySmall?.copyWith(
                      color: semantic.textSecondary,
                    ),
                  ),
                )
              else
                Column(
                  children: [
                    for (var i = 0; i < linkedNotes.length; i++) ...[
                      if (i > 0)
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                      Builder(
                        builder: (_) {
                          final note = linkedNotes[i];
                          final preview =
                              CalendarNotesHelper.buildContentPreview(
                            note.content,
                          );
                          return DaywellCard(
                            padding: const EdgeInsets.symmetric(
                              horizontal: SharedDesignTokens.spacingSm,
                              vertical: SharedDesignTokens.spacingXs,
                            ),
                            onTap: widget.onOpenNote != null
                                ? () => unawaited(handleOpenLinkedNote(note.id))
                                : null,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: SharedDesignTokens.spacingXs,
                                        runSpacing: 2,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            note.displayTitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style:
                                                textTheme.bodyMedium?.copyWith(
                                              color: semantic.textPrimary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          DaywellStatusBadge(
                                            label: NoteDomainHelpers
                                                .formatFolderLabel(
                                              note.category,
                                            ),
                                            tone: DaywellStatusTone.info,
                                            showIcon: false,
                                          ),
                                          if (note.isArchived)
                                            const DaywellStatusBadge(
                                              label: 'Archived',
                                              tone: DaywellStatusTone.warning,
                                              showIcon: false,
                                            ),
                                        ],
                                      ),
                                      if (preview.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          preview,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: textTheme.bodySmall?.copyWith(
                                            color: semantic.textSecondary,
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 2),
                                      Text(
                                        'Updated ${_formatReadableNoteDate(note.updatedAt)}',
                                        style: textTheme.labelSmall?.copyWith(
                                          color: semantic.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (widget.onOpenNote != null)
                                  DaywellIconButton(
                                    icon: Icons.open_in_new,
                                    iconSize: DaywellIconSize.sm,
                                    tooltip: 'Open ${note.displayTitle}',
                                    onPressed: () => unawaited(
                                      handleOpenLinkedNote(note.id),
                                    ),
                                  ),
                                DaywellIconButton(
                                  icon: Icons.link_off_outlined,
                                  iconSize: DaywellIconSize.sm,
                                  tooltip: 'Unlink ${note.displayTitle}',
                                  onPressed: () =>
                                      unawaited(handleUnlinkNote(note)),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEventCard(
    BuildContext context,
    CalendarEventEntity ev, {
    bool showDateChip = false,
    CalendarDate? forDate,
    bool isOngoingBeforeWindow = false,
  }) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final accent = _categoryAccentColor(context, ev.category);
    final multiDay = CalendarViewHelpers.describeMultiDayEvent(
      ev,
      targetDate: forDate,
    );

    final linkedNotesCount = widget.notesController != null
        ? CalendarNotesHelper.countNotesForEvent(
            widget.notesController!.state.notes,
            ev.id,
          )
        : 0;

    return Padding(
      padding: const EdgeInsets.only(bottom: SharedDesignTokens.spacingSm),
      child: DaywellCard(
        borderColor: multiDay.isMultiDay
            ? colorScheme.primary.withValues(alpha: 0.45)
            : null,
        onTap: () => unawaited(_showEventFormModal(existing: ev)),
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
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
                      ev.startDate.gregorianShortMonthName.toUpperCase(),
                      style: textTheme.labelSmall?.copyWith(
                        color: semantic.textMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${ev.startDate.day}',
                      style: textTheme.titleSmall?.copyWith(
                        color: semantic.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (multiDay.isMultiDay)
                      Text(
                        ev.startDate.month == multiDay.endDate.month &&
                                ev.startDate.year == multiDay.endDate.year
                            ? '→ ${multiDay.endDate.day}'
                            : '→ ${multiDay.endDate.gregorianShortMonthName} ${multiDay.endDate.day}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelSmall?.copyWith(
                          fontSize: 10,
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: SharedDesignTokens.spacingCompact),
            ] else if (multiDay.isMultiDay) ...[
              Container(
                width: 4,
                height: 38,
                margin: const EdgeInsets.only(top: 2),
                decoration: BoxDecoration(
                  color: colorScheme.primary,
                  borderRadius: BorderRadius.circular(2),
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
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          ev.title,
                          style: textTheme.titleSmall?.copyWith(
                            color: semantic.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: SharedDesignTokens.spacingSm),
                      Wrap(
                        spacing: SharedDesignTokens.spacingXs,
                        runSpacing: SharedDesignTokens.spacingXs,
                        alignment: WrapAlignment.end,
                        children: [
                          if (multiDay.isMultiDay)
                            DaywellStatusBadge(
                              label: isOngoingBeforeWindow
                                  ? 'Ongoing · ${multiDay.spanDays}d'
                                  : (multiDay.dayProgressLabel ??
                                      '${multiDay.spanDays}-day span'),
                              tone: DaywellStatusTone.info,
                              showIcon: false,
                            ),
                          DaywellStatusBadge(
                            label: _categoryLabel(ev.category),
                            tone: _categoryTone(ev.category),
                            showIcon: false,
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (ev.notes != null && ev.notes!.trim().isNotEmpty) ...[
                    const SizedBox(height: SharedDesignTokens.spacingXs),
                    Text(
                      ev.notes!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: semantic.textSecondary,
                      ),
                    ),
                  ],
                  if (multiDay.contextTimeLabel.isNotEmpty ||
                      multiDay.isMultiDay ||
                      ev.hasReminder ||
                      (ev.location != null && ev.location!.trim().isNotEmpty) ||
                      (ev.recurrence != null &&
                          ev.recurrence!.trim().isNotEmpty &&
                          ev.recurrence!.trim().toLowerCase() != 'none') ||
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
                                  width: SharedDesignTokens.spacingXs),
                              Text(
                                multiDay.contextTimeLabel,
                                style: textTheme.labelSmall?.copyWith(
                                  color: semantic.textMuted,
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
                                  width: SharedDesignTokens.spacingXs),
                              Text(
                                multiDay.dateSpanLabel,
                                style: textTheme.labelSmall?.copyWith(
                                  color: colorScheme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        if (ev.location != null &&
                            ev.location!.trim().isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.location_on_outlined,
                                size: DaywellIconSize.xs,
                                color: semantic.textMuted,
                              ),
                              const SizedBox(
                                  width: SharedDesignTokens.spacingXs),
                              Flexible(
                                child: Text(
                                  ev.location!.trim(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelSmall?.copyWith(
                                    color: semantic.textMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        if (ev.recurrence != null &&
                            ev.recurrence!.trim().isNotEmpty &&
                            ev.recurrence!.trim().toLowerCase() != 'none')
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.repeat,
                                size: DaywellIconSize.xs,
                                color: semantic.success,
                              ),
                              const SizedBox(
                                  width: SharedDesignTokens.spacingXs),
                              Text(
                                ev.recurrence!.trim(),
                                style: textTheme.labelSmall?.copyWith(
                                  color: semantic.success,
                                ),
                              ),
                            ],
                          ),
                        if (ev.hasReminder)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.notifications_active_outlined,
                                size: DaywellIconSize.xs,
                                color: colorScheme.primary,
                              ),
                              const SizedBox(
                                  width: SharedDesignTokens.spacingXs),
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
                                  width: SharedDesignTokens.spacingXs),
                              Text(
                                '$linkedNotesCount ${linkedNotesCount == 1 ? 'note' : 'notes'}',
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
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTaskOccurrenceCard(
    BuildContext context,
    TaskCalendarOccurrence occ, {
    bool showDateChip = false,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final bool isPreview = occ.isProjectedOccurrence;

    final String badgeLabel;
    final DaywellStatusTone badgeTone;
    switch (occ.kind) {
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
    if (occ.scheduledTime != null && occ.scheduledTime!.isNotEmpty) {
      metadataParts.add(
        occ.estimatedDurationMinutes != null
            ? '${occ.scheduledTime} · ${occ.estimatedDurationMinutes}m'
            : occ.scheduledTime!,
      );
    }
    if (occ.companionDueDate != null) {
      metadataParts.add('Due ${occ.companionDueDate!.toIsoString()}');
    }
    if (occ.companionScheduledDate != null) {
      metadataParts
          .add('Scheduled ${occ.companionScheduledDate!.toIsoString()}');
    }
    if (occ.recurrenceSummary != null) {
      metadataParts.add(
        isPreview && occ.isCompletionBasedRecurrence
            ? '${occ.recurrenceSummary} (est.)'
            : occ.recurrenceSummary!,
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: SharedDesignTokens.spacingSm),
      child: DaywellCard(
        color: isPreview ? semantic.surfaceSubtle : semantic.infoContainer,
        borderColor: isPreview ? semantic.border : semantic.info,
        onTap: widget.onOpenTask != null
            ? () => widget.onOpenTask!(occ.sourceTaskId)
            : (!isPreview && widget.tasksController != null)
                ? () => unawaited(_toggleTaskWithUndo(occ.task))
                : null,
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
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
                      occ.occurrenceDate.gregorianShortMonthName.toUpperCase(),
                      style: textTheme.labelSmall?.copyWith(
                        color: semantic.textMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${occ.occurrenceDate.day}',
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
                  occ.completed
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  color: semantic.info,
                ),
                tooltip: occ.completed
                    ? 'Reopen ${occ.task.title}'
                    : 'Complete ${occ.task.title}',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                onPressed: widget.tasksController != null
                    ? () => unawaited(_toggleTaskWithUndo(occ.task))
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
                          occ.task.title,
                          style: textTheme.titleSmall?.copyWith(
                            color: occ.completed
                                ? semantic.textDisabled
                                : isPreview
                                    ? semantic.textPrimary
                                    : semantic.onInfoContainer,
                            decoration: occ.completed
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
    );
  }

  Widget _buildSplitDaySchedule({
    required BuildContext context,
    required CalendarDate date,
    required List<CalendarEventEntity> events,
    required List<TaskCalendarOccurrence> dayTasks,
    required String categoryFilter,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final effectiveSearchQuery = _viewMode == 'agenda' ? _searchQuery : '';
    final split = CalendarViewHelpers.groupEventsForDaySplit(
      events,
      date,
      categoryFilter: categoryFilter,
      searchQuery: effectiveSearchQuery,
    );

    if (split.allDayEvents.isEmpty &&
        split.timedEvents.isEmpty &&
        dayTasks.isEmpty) {
      return DaywellContentState(
        status: DaywellContentStatus.empty,
        emptyIcon: Icons.calendar_month_outlined,
        emptyMessage: 'No events or tasks scheduled',
        emptySubtitle:
            'Add a calendar event or assign a due/scheduled date to a task.',
        emptyActionLabel: 'Add Event',
        onEmptyAction: () => unawaited(_showEventFormModal(initialDate: date)),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (split.allDayEvents.isNotEmpty) ...[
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
          for (final ev in split.allDayEvents)
            _buildEventCard(context, ev, forDate: date),
        ],
        if (split.timedEvents.isNotEmpty) ...[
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
          for (final ev in split.timedEvents)
            _buildEventCard(context, ev, forDate: date),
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
          for (final occ in dayTasks) _buildTaskOccurrenceCard(context, occ),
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

  Widget _buildWeekViewSection({
    required BuildContext context,
    required CalendarModuleState calendarState,
    required CalendarDate selectedDate,
    required CalendarDate today,
    required List<TaskEntity> allTasks,
    required String effectiveCategoryFilter,
    required DailyRhythmTimelineSummary? rhythmSummary,
    required DailyRhythmCalendarDayInspection? selectedRhythmInspection,
  }) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final primarySystem = calendarState.primaryCalendarSystem;
    final secondarySystem = primarySystem == CalendarSystem.gregorian
        ? CalendarSystem.ethiopian
        : CalendarSystem.gregorian;
    final weekDates = CalendarViewHelpers.buildWeekDates(selectedDate);
    final weekRange = DateRange(start: weekDates.first, end: weekDates.last);
    final weekOccurrences = TaskCalendarEngine.projectTasksForDateRange(
      allTasks,
      weekRange,
    );
    final selectedDayTasks = TaskCalendarEngine.occurrencesOnDate(
      weekOccurrences,
      selectedDate,
    );

    final primarySpan = CalendarViewHelpers.formatShortDateSpanForSystem(
      weekDates.first,
      weekDates.last,
      primarySystem,
    );
    final secondarySpan = CalendarViewHelpers.formatShortDateSpanForSystem(
      weekDates.first,
      weekDates.last,
      secondarySystem,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellCard(
          color: semantic.surfaceSubtle,
          padding: const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingCompact,
            vertical: SharedDesignTokens.spacingSm,
          ),
          child: Row(
            children: [
              Icon(
                Icons.view_week_outlined,
                size: DaywellIconSize.sm,
                color: colorScheme.primary,
              ),
              const SizedBox(width: SharedDesignTokens.spacingSm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Week of $primarySpan',
                      style: textTheme.titleSmall?.copyWith(
                        color: semantic.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      secondarySpan,
                      style: textTheme.labelSmall?.copyWith(
                        color: semantic.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              DaywellIconButton(
                icon: Icons.chevron_left,
                tooltip: 'Previous Week',
                onPressed: () => _stepWeek(-1),
              ),
              DaywellIconButton(
                icon: Icons.chevron_right,
                tooltip: 'Next Week',
                onPressed: () => _stepWeek(1),
              ),
            ],
          ),
        ),
        const SizedBox(height: SharedDesignTokens.spacingCompact),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final isWide =
                constraints.maxWidth >= SharedDesignTokens.breakpointExpanded;
            if (isWide) {
              return DaywellCard(
                padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < weekDates.length; i++)
                        Expanded(
                          child: Builder(
                            builder: (_) {
                              final day = weekDates[i];
                              final isSelected = day == selectedDate;
                              final isToday = day == today;
                              final eth = day.toEthiopian();
                              final primaryDay =
                                  primarySystem == CalendarSystem.ethiopian
                                      ? eth.day
                                      : day.day;
                              final secondaryCue = primarySystem ==
                                      CalendarSystem.ethiopian
                                  ? '${day.gregorianShortMonthName} ${day.day}'
                                  : '${eth.englishMonthName.substring(0, 3)} ${eth.day}';
                              final effectiveSearchQuery =
                                  _viewMode == 'agenda' ? _searchQuery : '';
                              final split =
                                  CalendarViewHelpers.groupEventsForDaySplit(
                                calendarState.events,
                                day,
                                categoryFilter: effectiveCategoryFilter,
                                searchQuery: effectiveSearchQuery,
                              );
                              final dayTasks =
                                  TaskCalendarEngine.occurrencesOnDate(
                                weekOccurrences,
                                day,
                              );
                              final dayRhythm = rhythmSummary != null
                                  ? DailyRhythmWorkflows.describeCalendarDay(
                                      dateIso: day.toIsoString(),
                                      timelineSummary: rhythmSummary,
                                    )
                                  : null;
                              final showDayRhythmMarker = dayRhythm != null &&
                                  DailyRhythmCalendarCellMarker.shouldDisplay(
                                    dayRhythm,
                                  );

                              return Container(
                                margin: EdgeInsets.only(
                                  right: i < weekDates.length - 1 ? 6 : 0,
                                ),
                                padding: const EdgeInsets.all(
                                  SharedDesignTokens.spacingXs,
                                ),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? colorScheme.primaryContainer
                                      : isToday
                                          ? semantic.surfaceSubtle
                                          : semantic.card,
                                  borderRadius: BorderRadius.circular(
                                    SharedDesignTokens.radiusSm,
                                  ),
                                  border: Border.all(
                                    color: isSelected
                                        ? colorScheme.primary
                                        : semantic.border,
                                    width: isSelected ? 1.5 : 1,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    InkWell(
                                      borderRadius: BorderRadius.circular(
                                        SharedDesignTokens.radiusSm,
                                      ),
                                      onTap: () => widget.calendarController
                                          .setSelectedCalendarDate(day),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 4,
                                          horizontal: 2,
                                        ),
                                        child: Column(
                                          children: [
                                            Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment
                                                      .spaceBetween,
                                              children: [
                                                Text(
                                                  day.shortEnglishWeekdayName
                                                      .toUpperCase(),
                                                  style: textTheme.labelSmall
                                                      ?.copyWith(
                                                    color: isSelected
                                                        ? colorScheme.primary
                                                        : semantic.textMuted,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                if (showDayRhythmMarker)
                                                  DailyRhythmCalendarCellMarker(
                                                    inspection: dayRhythm,
                                                    isSelected: false,
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '$primaryDay',
                                              style: textTheme.titleMedium
                                                  ?.copyWith(
                                                fontWeight: FontWeight.w800,
                                                color: isSelected
                                                    ? colorScheme
                                                        .onPrimaryContainer
                                                    : semantic.textPrimary,
                                              ),
                                            ),
                                            Text(
                                              secondaryCue,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: textTheme.labelSmall
                                                  ?.copyWith(
                                                fontSize: 10,
                                                color: semantic.textMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    Divider(
                                      height: 8,
                                      color: semantic.divider,
                                    ),
                                    for (final ev in split.allDayEvents)
                                      _buildWeekColumnEventChip(
                                        context,
                                        ev,
                                        day: day,
                                        isAllDayBucket: true,
                                      ),
                                    for (final ev in split.timedEvents)
                                      _buildWeekColumnEventChip(
                                        context,
                                        ev,
                                        day: day,
                                        isAllDayBucket: false,
                                      ),
                                    for (final occ in dayTasks)
                                      _buildWeekColumnTaskChip(context, occ),
                                    if (split.allDayEvents.isEmpty &&
                                        split.timedEvents.isEmpty &&
                                        dayTasks.isEmpty)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 6,
                                        ),
                                        child: Text(
                                          'Free',
                                          textAlign: TextAlign.center,
                                          style: textTheme.labelSmall?.copyWith(
                                            color: semantic.textDisabled,
                                          ),
                                        ),
                                      ),
                                    const Spacer(),
                                    Align(
                                      alignment: Alignment.center,
                                      child: DaywellIconButton(
                                        icon: Icons.add,
                                        iconSize: DaywellIconSize.sm,
                                        tooltip:
                                            'Add event on ${day.toIsoString()}',
                                        onPressed: () => unawaited(
                                          _showEventFormModal(initialDate: day),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              );
            }

            // Compact Week Strip (< 840dp)
            return DaywellCard(
              padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
              child: Row(
                children: [
                  for (final day in weekDates)
                    Expanded(
                      child: Builder(
                        builder: (_) {
                          final isSelected = day == selectedDate;
                          final isToday = day == today;
                          final eth = day.toEthiopian();
                          final primaryDay =
                              primarySystem == CalendarSystem.ethiopian
                                  ? eth.day
                                  : day.day;
                          final secondaryDay =
                              primarySystem == CalendarSystem.ethiopian
                                  ? day.day
                                  : eth.day;
                          final indicators =
                              CalendarViewHelpers.filterEventsForMonthCell(
                            calendarState.events,
                            day,
                            categoryFilter: effectiveCategoryFilter,
                          );
                          final dayTasks = TaskCalendarEngine.occurrencesOnDate(
                            weekOccurrences,
                            day,
                          );
                          final hasStoredTasks =
                              dayTasks.any((t) => !t.isProjectedOccurrence);
                          final hasProjectedTasks =
                              dayTasks.any((t) => t.isProjectedOccurrence);
                          final dayRhythm = rhythmSummary != null
                              ? DailyRhythmWorkflows.describeCalendarDay(
                                  dateIso: day.toIsoString(),
                                  timelineSummary: rhythmSummary,
                                )
                              : null;

                          final bgColor = isSelected
                              ? colorScheme.primary
                              : isToday
                                  ? colorScheme.primaryContainer
                                  : semantic.card;
                          final fgColor = isSelected
                              ? colorScheme.onPrimary
                              : isToday
                                  ? colorScheme.onPrimaryContainer
                                  : semantic.textPrimary;

                          return Semantics(
                            label:
                                '${day.englishWeekdayName} ${day.toIsoString()}',
                            selected: isSelected,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(
                                SharedDesignTokens.radiusSm,
                              ),
                              onTap: () => widget.calendarController
                                  .setSelectedCalendarDate(day),
                              child: Container(
                                constraints: const BoxConstraints(
                                  minHeight: 62,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                  horizontal: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: bgColor,
                                  borderRadius: BorderRadius.circular(
                                    SharedDesignTokens.radiusSm,
                                  ),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      day.shortEnglishWeekdayName.toUpperCase(),
                                      style: textTheme.labelSmall?.copyWith(
                                        fontSize: 10,
                                        color: isSelected
                                            ? fgColor
                                            : semantic.textMuted,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '$primaryDay',
                                      style: textTheme.labelLarge?.copyWith(
                                        color: fgColor,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      '$secondaryDay',
                                      style: textTheme.labelSmall?.copyWith(
                                        fontSize: 10,
                                        color: isSelected
                                            ? fgColor
                                            : semantic.textMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    _CalendarCellIndicators(
                                      cellRhythm: dayRhythm,
                                      isSelected: isSelected,
                                      eventIndicators: indicators,
                                      hasStoredTasks: hasStoredTasks,
                                      hasProjectedTasks: hasProjectedTasks,
                                      fgColor: fgColor,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: SharedDesignTokens.spacingMd),
        DaywellSectionHeader(
          title:
              'Selected Day · ${SharedDateFormatter.formatDual(selectedDate)}',
          actionLabel: 'Add Event',
          onActionPressed: () =>
              unawaited(_showEventFormModal(initialDate: selectedDate)),
        ),
        const SizedBox(height: SharedDesignTokens.spacingSm),
        _buildSplitDaySchedule(
          context: context,
          date: selectedDate,
          events: calendarState.events,
          dayTasks: selectedDayTasks,
          categoryFilter: effectiveCategoryFilter,
        ),
        if (selectedRhythmInspection != null) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DailyRhythmCalendarDetailCard(inspection: selectedRhythmInspection),
        ],
        const SizedBox(height: SharedDesignTokens.spacingMd),
        Text(
          'THIS WEEK (MON–SUN)',
          style: DaywellTypography.caption(color: semantic.textMuted)
              .copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.6),
        ),
        const SizedBox(height: SharedDesignTokens.spacingSm),
        for (final day in weekDates)
          Builder(
            builder: (_) {
              final isSelected = day == selectedDate;
              final isToday = day == today;
              final eth = day.toEthiopian();
              final effectiveSearchQuery =
                  _viewMode == 'agenda' ? _searchQuery : '';
              final split = CalendarViewHelpers.groupEventsForDaySplit(
                calendarState.events,
                day,
                categoryFilter: effectiveCategoryFilter,
                searchQuery: effectiveSearchQuery,
              );
              final dayTasks = TaskCalendarEngine.occurrencesOnDate(
                weekOccurrences,
                day,
              );
              final dayHeading = primarySystem == CalendarSystem.ethiopian
                  ? '${day.shortEnglishWeekdayName}, ${eth.englishMonthName} ${eth.day}'
                  : '${day.shortEnglishWeekdayName}, ${day.gregorianShortMonthName} ${day.day}';
              final secondaryHeading = primarySystem == CalendarSystem.ethiopian
                  ? '${day.gregorianShortMonthName} ${day.day}'
                  : '${eth.englishMonthName.substring(0, 3)} ${eth.day}';

              final bool hasItems = split.allDayEvents.isNotEmpty ||
                  split.timedEvents.isNotEmpty ||
                  dayTasks.isNotEmpty;

              if (!hasItems && !isSelected) {
                return Container(
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: semantic.divider),
                    ),
                  ),
                  child: InkWell(
                    onTap: () =>
                        widget.calendarController.setSelectedCalendarDate(day),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SharedDesignTokens.spacingXs,
                        vertical: SharedDesignTokens.spacingXs,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: SharedDesignTokens.spacingXs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  dayHeading,
                                  style: textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: semantic.textPrimary,
                                  ),
                                ),
                                Text(
                                  secondaryHeading,
                                  style: textTheme.labelSmall?.copyWith(
                                    color: semantic.textMuted,
                                  ),
                                ),
                                if (isToday)
                                  const DaywellStatusBadge(
                                    label: 'Today',
                                    tone: DaywellStatusTone.info,
                                    showIcon: false,
                                  ),
                              ],
                            ),
                          ),
                          Text(
                            'Free',
                            style: textTheme.labelSmall?.copyWith(
                              color: semantic.textMuted,
                            ),
                          ),
                          const SizedBox(width: SharedDesignTokens.spacingXs),
                          DaywellIconButton(
                            icon: Icons.add,
                            iconSize: DaywellIconSize.sm,
                            tooltip: 'Add event on ${day.toIsoString()}',
                            onPressed: () => unawaited(
                              _showEventFormModal(initialDate: day),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }

              return Padding(
                padding: const EdgeInsets.only(
                  bottom: SharedDesignTokens.spacingSm,
                ),
                child: DaywellCard(
                  color: isSelected ? semantic.surfaceSubtle : semantic.card,
                  borderColor: isSelected ? colorScheme.primary : null,
                  padding: const EdgeInsets.all(
                    SharedDesignTokens.spacingCompact,
                  ),
                  onTap: () =>
                      widget.calendarController.setSelectedCalendarDate(day),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: SharedDesignTokens.spacingXs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  dayHeading,
                                  style: textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: isSelected
                                        ? colorScheme.primary
                                        : semantic.textPrimary,
                                  ),
                                ),
                                Text(
                                  secondaryHeading,
                                  style: textTheme.labelSmall?.copyWith(
                                    color: semantic.textMuted,
                                  ),
                                ),
                                if (isToday)
                                  const DaywellStatusBadge(
                                    label: 'Today',
                                    tone: DaywellStatusTone.info,
                                    showIcon: false,
                                  ),
                              ],
                            ),
                          ),
                          DaywellIconButton(
                            icon: Icons.add,
                            iconSize: DaywellIconSize.sm,
                            tooltip: 'Add event on ${day.toIsoString()}',
                            onPressed: () => unawaited(
                              _showEventFormModal(initialDate: day),
                            ),
                          ),
                        ],
                      ),
                      if (!hasItems)
                        Text(
                          'No events or tasks',
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textMuted,
                          ),
                        )
                      else ...[
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        for (final ev in [
                          ...split.allDayEvents,
                          ...split.timedEvents,
                        ])
                          _buildCompactWeekEventRow(context, ev, day),
                        for (final occ in dayTasks)
                          InkWell(
                            onTap: widget.onOpenTask != null
                                ? () => widget.onOpenTask!(occ.sourceTaskId)
                                : (!occ.isProjectedOccurrence &&
                                        widget.tasksController != null)
                                    ? () =>
                                        unawaited(_toggleTaskWithUndo(occ.task))
                                    : null,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Row(
                                children: [
                                  Icon(
                                    occ.isProjectedOccurrence
                                        ? Icons.repeat
                                        : occ.completed
                                            ? Icons.check_circle
                                            : Icons.radio_button_unchecked,
                                    size: DaywellIconSize.xs,
                                    color: occ.isProjectedOccurrence
                                        ? semantic.transfer
                                        : semantic.info,
                                  ),
                                  const SizedBox(
                                      width: SharedDesignTokens.spacingXs),
                                  Expanded(
                                    child: Text(
                                      occ.task.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.bodySmall?.copyWith(
                                        decoration: occ.completed
                                            ? TextDecoration.lineThrough
                                            : null,
                                        color: occ.completed
                                            ? semantic.textDisabled
                                            : semantic.textSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildCompactWeekEventRow(
    BuildContext context,
    CalendarEventEntity ev,
    CalendarDate day,
  ) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final accent = _categoryAccentColor(context, ev.category);
    final multiDay = CalendarViewHelpers.describeMultiDayEvent(
      ev,
      targetDate: day,
    );

    return InkWell(
      onTap: () => unawaited(_showEventFormModal(existing: ev)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: accent,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: SharedDesignTokens.spacingXs),
            Text(
              multiDay.contextTimeLabel,
              style: textTheme.labelSmall?.copyWith(
                color: semantic.textMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: SharedDesignTokens.spacingXs),
            Expanded(
              child: Text(
                ev.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodySmall?.copyWith(
                  color: semantic.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (ev.hasReminder)
              Icon(
                Icons.notifications_active_outlined,
                size: DaywellIconSize.xs,
                color: colorScheme.primary,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildWeekColumnEventChip(
    BuildContext context,
    CalendarEventEntity ev, {
    required CalendarDate day,
    required bool isAllDayBucket,
  }) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final accent = _categoryAccentColor(context, ev.category);
    final multiDay = CalendarViewHelpers.describeMultiDayEvent(
      ev,
      targetDate: day,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        onTap: () => unawaited(_showEventFormModal(existing: ev)),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color: isAllDayBucket
                ? colorScheme.primaryContainer
                : semantic.surfaceSubtle,
            borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
            border: Border(
              left: BorderSide(color: accent, width: 3),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      ev.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: isAllDayBucket
                            ? colorScheme.onPrimaryContainer
                            : semantic.textPrimary,
                      ),
                    ),
                  ),
                  if (ev.hasReminder)
                    Icon(
                      Icons.notifications_active_outlined,
                      size: 11,
                      color: colorScheme.primary,
                    ),
                ],
              ),
              Text(
                multiDay.isMultiDay
                    ? (multiDay.dayProgressLabel ?? multiDay.contextTimeLabel)
                    : (ev.startTime ?? 'All Day'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelSmall?.copyWith(
                  fontSize: 10,
                  color: semantic.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWeekColumnTaskChip(
    BuildContext context,
    TaskCalendarOccurrence occ,
  ) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        onTap: widget.onOpenTask != null
            ? () => widget.onOpenTask!(occ.sourceTaskId)
            : (!occ.isProjectedOccurrence && widget.tasksController != null)
                ? () => unawaited(_toggleTaskWithUndo(occ.task))
                : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: occ.isProjectedOccurrence
                ? semantic.surfaceSubtle
                : semantic.infoContainer,
            borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
          ),
          child: Text(
            occ.task.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.labelSmall?.copyWith(
              fontSize: 10,
              decoration: occ.completed ? TextDecoration.lineThrough : null,
              color: occ.completed
                  ? semantic.textDisabled
                  : semantic.onInfoContainer,
            ),
          ),
        ),
      ),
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

    return Scaffold(
      appBar: AppBar(
        title: const Text('Calendar'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: SharedDesignTokens.spacingXs),
            child: DaywellButton(
              label: 'Today',
              variant: DaywellButtonVariant.text,
              size: DaywellButtonSize.compact,
              onPressed: _jumpToToday,
            ),
          ),
          DaywellIconButton(
            icon: Icons.add,
            tooltip: 'Add Event',
            semanticLabel: 'Add Calendar Event',
            onPressed: () => unawaited(_showEventFormModal()),
          ),
          if (widget.onOpenQuickCapture != null)
            DaywellIconButton(
              icon: Icons.flash_on_rounded,
              tooltip: 'Quick Capture',
              semanticLabel: 'Open Quick Capture',
              foregroundColor: Theme.of(context).colorScheme.primary,
              onPressed: widget.onOpenQuickCapture,
            ),
          if (widget.onOpenMore != null)
            DaywellIconButton(
              icon: Icons.tune_rounded,
              tooltip: 'More & Settings',
              semanticLabel: 'Open More and Settings',
              onPressed: widget.onOpenMore,
            ),
        ],
      ),
      body: ListenableBuilder(
        listenable: mergeListenable,
        builder: (BuildContext context, Widget? _) {
          final calendarState = widget.calendarController.state;
          final semantic = context.daywellColors;
          final colorScheme = Theme.of(context).colorScheme;
          final textTheme = Theme.of(context).textTheme;

          if (calendarState.isLoading) {
            return const DaywellContentState(
              status: DaywellContentStatus.loading,
              loadingLabel: 'Loading calendar events...',
              statePadding: EdgeInsets.all(SharedDesignTokens.spacingLg),
            );
          }

          if (calendarState.errorMessage != null &&
              calendarState.errorMessage!.trim().isNotEmpty) {
            return Center(
              child: DaywellContentState(
                status: DaywellContentStatus.error,
                errorTitle: 'Unable to load calendar events',
                errorMessage: calendarState.errorMessage!,
                retryLabel: 'Retry',
                onRetry: () => unawaited(widget.calendarController.loadAll()),
                statePadding:
                    const EdgeInsets.all(SharedDesignTokens.spacingLg),
              ),
            );
          }

          final selectedDate = calendarState.selectedCalendarDate;
          final primarySystem = calendarState.primaryCalendarSystem;
          final today = CalendarDate.today();
          final monthGrid = CalendarViewHelpers.buildCalendarMonthGrid(
            _displayedMonth,
            primarySystem,
          );
          final monthCells = monthGrid.cells;
          final firstCell = monthCells.first.date;
          final lastCell = monthCells.last.date;
          final minProj =
              selectedDate.isBefore(firstCell) ? selectedDate : firstCell;
          final maxProj =
              selectedDate.isAfter(lastCell) ? selectedDate : lastCell;

          final allTasks =
              widget.tasksController?.state.tasks ?? const <TaskEntity>[];
          final monthOccurrences = TaskCalendarEngine.projectTasksForDateRange(
            allTasks,
            DateRange(start: minProj, end: maxProj),
          );

          final effectiveSearchQuery =
              _viewMode == 'agenda' ? _searchQuery : '';
          final query = effectiveSearchQuery.trim().toLowerCase();
          final categoryOptions =
              CalendarViewHelpers.buildCategoryFilterOptions(
            calendarState.events,
          );
          final effectiveCategoryFilter = (_categoryFilter == 'all' ||
                  categoryOptions.any((opt) => opt.key == _categoryFilter))
              ? _categoryFilter
              : 'all';

          final dayEvents = CalendarViewHelpers.filterEventsForDay(
            calendarState.events,
            selectedDate,
            categoryFilter: effectiveCategoryFilter,
            searchQuery: effectiveSearchQuery,
          );
          var dayTasks = TaskCalendarEngine.occurrencesOnDate(
            monthOccurrences,
            selectedDate,
          );

          if (query.isNotEmpty) {
            dayTasks = dayTasks.where(
              (t) {
                final title = t.task.title.toLowerCase();
                final rec = t.recurrenceSummary?.toLowerCase();
                final inRec = rec != null && rec.contains(query);
                return title.contains(query) || inRec;
              },
            ).toList(growable: false);
          }

          final rhythmState = widget.dailyRhythmController?.state;
          final DailyRhythmTimelineSummary? rhythmSummary =
              rhythmState?.summary;
          final DailyRhythmCalendarDayInspection? selectedRhythmInspection =
              rhythmSummary != null
                  ? DailyRhythmWorkflows.describeCalendarDay(
                      dateIso: selectedDate.toIsoString(),
                      timelineSummary: rhythmSummary,
                    )
                  : null;

          return ListView(
            padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
            children: [
              // Compact Month & Calendar System Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(
                            SharedDesignTokens.radiusSm,
                          ),
                          onTap: () => unawaited(
                            _showMonthYearJumpDialog(),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Wrap(
                              spacing: SharedDesignTokens.spacingXs,
                              runSpacing: SharedDesignTokens.spacingXs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        CalendarViewHelpers
                                            .formatMonthHeaderPrimary(
                                          monthGrid,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: textTheme.titleLarge?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          color: semantic.textPrimary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    Icon(
                                      Icons.arrow_drop_down,
                                      color: colorScheme.primary,
                                    ),
                                  ],
                                ),
                                DaywellStatusBadge(
                                  label: CalendarViewHelpers
                                      .formatMonthHeaderSecondaryBadge(
                                    monthGrid,
                                  ),
                                  tone: DaywellStatusTone.success,
                                  showIcon: false,
                                ),
                                if (primarySystem == CalendarSystem.ethiopian)
                                  DaywellStatusBadge(
                                    label:
                                        '${monthGrid.amharicMonthName} ${monthGrid.year} ዓ.ም',
                                    tone: DaywellStatusTone.info,
                                    showIcon: false,
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Selected: ${SharedDateFormatter.formatDual(selectedDate)}',
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  DaywellIconButton(
                    icon: Icons.chevron_left,
                    tooltip: 'Previous Month',
                    onPressed: () => _navigateMonth(-1),
                  ),
                  DaywellIconButton(
                    icon: Icons.chevron_right,
                    tooltip: 'Next Month',
                    onPressed: () => _navigateMonth(1),
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              Wrap(
                spacing: SharedDesignTokens.spacingSm,
                runSpacing: SharedDesignTokens.spacingSm,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SegmentedButton<CalendarSystem>(
                    showSelectedIcon: false,
                    style: SegmentedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    segments: const <ButtonSegment<CalendarSystem>>[
                      ButtonSegment<CalendarSystem>(
                        value: CalendarSystem.gregorian,
                        label: Text('Gregorian'),
                      ),
                      ButtonSegment<CalendarSystem>(
                        value: CalendarSystem.ethiopian,
                        label: Text('Ethiopian'),
                      ),
                    ],
                    selected: <CalendarSystem>{primarySystem},
                    onSelectionChanged: (Set<CalendarSystem> next) {
                      if (next.isNotEmpty) {
                        widget.calendarController
                            .setPrimaryCalendarSystem(next.first);
                      }
                    },
                  ),
                  Builder(
                    builder: (BuildContext context) {
                      var selectedFilterLabel = 'All Categories';
                      for (final opt in categoryOptions) {
                        if (opt.key == effectiveCategoryFilter) {
                          selectedFilterLabel = opt.label;
                          break;
                        }
                      }
                      return PopupMenuButton<String>(
                        tooltip: 'Filter by category',
                        initialValue: effectiveCategoryFilter,
                        onSelected: (v) => setState(() => _categoryFilter = v),
                        itemBuilder: (_) => <PopupMenuEntry<String>>[
                          const PopupMenuItem<String>(
                            value: 'all',
                            child: Text('All Categories'),
                          ),
                          for (final opt in categoryOptions)
                            PopupMenuItem<String>(
                              value: opt.key,
                              child: Text(opt.label),
                            ),
                        ],
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 36),
                          padding: const EdgeInsets.symmetric(
                            horizontal: SharedDesignTokens.spacingCompact,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: semantic.card,
                            borderRadius: BorderRadius.circular(
                              SharedDesignTokens.radiusMd,
                            ),
                            border: Border.all(
                              color: effectiveCategoryFilter == 'all'
                                  ? semantic.border
                                  : colorScheme.primary,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.filter_list,
                                size: DaywellIconSize.xs,
                                color: effectiveCategoryFilter == 'all'
                                    ? semantic.textMuted
                                    : colorScheme.primary,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  selectedFilterLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelMedium?.copyWith(
                                    color: effectiveCategoryFilter == 'all'
                                        ? semantic.textSecondary
                                        : colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 2),
                              Icon(
                                Icons.arrow_drop_down,
                                size: DaywellIconSize.sm,
                                color: semantic.textMuted,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              if (calendarState.reminderNoticeMessage != null &&
                  calendarState.reminderNoticeMessage!.trim().isNotEmpty) ...[
                DaywellStatusBanner(
                  tone: DaywellStatusTone.warning,
                  title: 'Notifications disabled',
                  message: calendarState.reminderNoticeMessage!,
                  actionLabel: 'Allow',
                  onActionPressed: () => unawaited(
                    widget.calendarController.requestNotificationPermission(),
                  ),
                  onDismiss: widget.calendarController.clearReminderNotice,
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
              ],

              // View Mode Switcher
              SegmentedButton<String>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: const <ButtonSegment<String>>[
                  ButtonSegment<String>(
                    value: 'month',
                    label: Text('Month'),
                  ),
                  ButtonSegment<String>(
                    value: 'week',
                    label: Text('Week'),
                  ),
                  ButtonSegment<String>(
                    value: 'day',
                    label: Text('Day'),
                  ),
                  ButtonSegment<String>(
                    value: 'agenda',
                    label: Text('Agenda'),
                  ),
                ],
                selected: <String>{_viewMode},
                onSelectionChanged: (Set<String> next) {
                  if (next.isNotEmpty) {
                    final nextMode = next.first;
                    setState(() => _viewMode = nextMode);
                    _recordNavState(
                      viewMode: nextMode,
                      selectedDate:
                          widget.calendarController.state.selectedCalendarDate,
                    );
                  }
                },
              ),
              const SizedBox(height: SharedDesignTokens.spacingCompact),

              if (_viewMode == 'month') ...[
                DaywellCard(
                  padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
                  child: Column(
                    children: [
                      if (primarySystem == CalendarSystem.ethiopian &&
                          monthGrid.month == 13) ...[
                        Builder(
                          builder: (_) {
                            final leapNote = monthGrid.isLeapYear
                                ? ', Ethiopian leap year'
                                : '';
                            return Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(
                                bottom: SharedDesignTokens.spacingSm,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: SharedDesignTokens.spacingSm,
                                vertical: SharedDesignTokens.spacingXs,
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.primaryContainer,
                                borderRadius: BorderRadius.circular(
                                  SharedDesignTokens.radiusSm,
                                ),
                              ),
                              child: Text(
                                'Pagume ${monthGrid.year} E.C. · 13th month '
                                '(${monthGrid.daysInMonth} days$leapNote)',
                                textAlign: TextAlign.center,
                                style: textTheme.labelSmall?.copyWith(
                                  color: colorScheme.onPrimaryContainer,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                      Row(
                        children: [
                          for (final header in _weekdayHeaders)
                            Expanded(
                              child: Center(
                                child: Text(
                                  header.toUpperCase(),
                                  style: textTheme.labelSmall?.copyWith(
                                    color: semantic.textMuted,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      for (var weekStart = 0;
                          weekStart < monthCells.length;
                          weekStart += 7)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              for (var col = 0; col < 7; col++)
                                Expanded(
                                  child: Builder(
                                    builder: (BuildContext context) {
                                      final cell = monthCells[weekStart + col];
                                      final cellDate = cell.date;
                                      final isSelected =
                                          cellDate == selectedDate;
                                      final isToday = cellDate == today;
                                      final secondaryLabel = cell
                                                  .secondaryDay ==
                                              1
                                          ? '${cell.secondaryShortMonth} ${cell.secondaryDay}'
                                          : '${cell.secondaryDay}';
                                      final cellEventIndicators =
                                          CalendarViewHelpers
                                              .filterEventsForMonthCell(
                                        calendarState.events,
                                        cellDate,
                                        categoryFilter: effectiveCategoryFilter,
                                      );
                                      final cellTasks =
                                          TaskCalendarEngine.occurrencesOnDate(
                                        monthOccurrences,
                                        cellDate,
                                      );
                                      final hasStoredTasks = cellTasks
                                          .any((t) => !t.isProjectedOccurrence);
                                      final hasProjectedTasks = cellTasks
                                          .any((t) => t.isProjectedOccurrence);
                                      final DailyRhythmCalendarDayInspection?
                                          cellRhythm;
                                      if (rhythmSummary != null) {
                                        cellRhythm = DailyRhythmWorkflows
                                            .describeCalendarDay(
                                          dateIso: cellDate.toIsoString(),
                                          timelineSummary: rhythmSummary,
                                        );
                                      } else {
                                        cellRhythm = null;
                                      }

                                      final Color bgColor = isSelected
                                          ? colorScheme.primary
                                          : isToday
                                              ? colorScheme.primaryContainer
                                              : semantic.card;
                                      final Color fgColor = isSelected
                                          ? colorScheme.onPrimary
                                          : isToday
                                              ? colorScheme.onPrimaryContainer
                                              : cell.isCurrentMonth
                                                  ? semantic.textPrimary
                                                  : semantic.textDisabled;

                                      return Semantics(
                                        label:
                                            '${cellDate.toIsoString()} (${cell.ethiopian.toEnglishString(includeEra: false)})',
                                        hint: cellRhythm?.accessibleLabel,
                                        child: InkWell(
                                          borderRadius: BorderRadius.circular(
                                            SharedDesignTokens.radiusSm,
                                          ),
                                          onTap: () {
                                            widget.calendarController
                                                .setSelectedCalendarDate(
                                              cellDate,
                                            );
                                          },
                                          child: Container(
                                            constraints: const BoxConstraints(
                                                minHeight: 48),
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: bgColor,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                SharedDesignTokens.radiusSm,
                                              ),
                                            ),
                                            child: Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                Text(
                                                  '${cell.systemDay}',
                                                  style: textTheme.labelMedium
                                                      ?.copyWith(
                                                    color: fgColor,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                Text(
                                                  secondaryLabel,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: textTheme.labelSmall
                                                      ?.copyWith(
                                                    fontSize: 10,
                                                    color: isSelected
                                                        ? fgColor
                                                        : semantic.textMuted,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                _CalendarCellIndicators(
                                                  cellRhythm: cellRhythm,
                                                  isSelected: isSelected,
                                                  eventIndicators:
                                                      cellEventIndicators,
                                                  hasStoredTasks:
                                                      hasStoredTasks,
                                                  hasProjectedTasks:
                                                      hasProjectedTasks,
                                                  fgColor: fgColor,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                      if (rhythmSummary != null) ...[
                        Divider(height: 16, color: semantic.divider),
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: DailyRhythmCalendarLegend(),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: SharedDesignTokens.spacingMd),
              ],

              if (_viewMode == 'week') ...[
                _buildWeekViewSection(
                  context: context,
                  calendarState: calendarState,
                  selectedDate: selectedDate,
                  today: today,
                  allTasks: allTasks,
                  effectiveCategoryFilter: effectiveCategoryFilter,
                  rhythmSummary: rhythmSummary,
                  selectedRhythmInspection: selectedRhythmInspection,
                ),
              ] else if (_viewMode == 'month' || _viewMode == 'day') ...[
                if (_viewMode == 'day') ...[
                  Builder(
                    builder: (BuildContext context) {
                      final eth = selectedDate.toEthiopian();
                      final isDayToday = selectedDate == today;
                      final primaryDateLabel = primarySystem ==
                              CalendarSystem.ethiopian
                          ? '${selectedDate.englishWeekdayName}, ${eth.englishMonthName} ${eth.day}, ${eth.year} E.C.'
                          : '${selectedDate.englishWeekdayName}, ${selectedDate.gregorianShortMonthName} ${selectedDate.day}, ${selectedDate.year}';
                      final secondaryDateLabel = primarySystem ==
                              CalendarSystem.ethiopian
                          ? '${selectedDate.gregorianShortMonthName} ${selectedDate.day}, ${selectedDate.year}'
                          : '${eth.englishMonthName} ${eth.day}, ${eth.year} E.C.';
                      return DaywellCard(
                        color: semantic.surfaceSubtle,
                        padding: const EdgeInsets.symmetric(
                          horizontal: SharedDesignTokens.spacingCompact,
                          vertical: SharedDesignTokens.spacingSm,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.today_outlined,
                              size: DaywellIconSize.sm,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(width: SharedDesignTokens.spacingSm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: SharedDesignTokens.spacingXs,
                                    runSpacing: SharedDesignTokens.spacingXs,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        primaryDateLabel,
                                        style: textTheme.titleSmall?.copyWith(
                                          color: semantic.textPrimary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (isDayToday)
                                        const DaywellStatusBadge(
                                          label: 'Today',
                                          tone: DaywellStatusTone.info,
                                          showIcon: false,
                                        ),
                                    ],
                                  ),
                                  Text(
                                    secondaryDateLabel,
                                    style: textTheme.labelSmall?.copyWith(
                                      color: semantic.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            DaywellIconButton(
                              icon: Icons.chevron_left,
                              tooltip: 'Previous Day',
                              onPressed: () => _stepDay(-1),
                            ),
                            DaywellIconButton(
                              icon: Icons.chevron_right,
                              tooltip: 'Next Day',
                              onPressed: () => _stepDay(1),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                ],
                DaywellSectionHeader(
                  title:
                      'Schedule for ${SharedDateFormatter.formatDual(selectedDate)}',
                  actionLabel: widget.onOpenTasks != null ? 'Open Tasks' : null,
                  onActionPressed: widget.onOpenTasks,
                ),
                Text(
                  '${dayEvents.length} events · ${dayTasks.length} tasks',
                  style: textTheme.bodySmall?.copyWith(
                    color: semantic.textMuted,
                  ),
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
                    onEmptyAction: () => unawaited(_showEventFormModal()),
                  )
                else ...[
                  for (final ev in dayEvents)
                    _buildEventCard(
                      context,
                      ev,
                      forDate: selectedDate,
                    ),
                  for (final occ in dayTasks)
                    _buildTaskOccurrenceCard(context, occ),
                ],
                if (rhythmState?.isLoading == true &&
                    selectedRhythmInspection == null) ...[
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                  const DaywellCard(
                    padding: EdgeInsets.all(SharedDesignTokens.spacingCompact),
                    child: DaywellLoadingIndicator(
                      label: 'Loading Daily Rhythm history...',
                    ),
                  ),
                ] else if (rhythmState?.errorMessage != null &&
                    rhythmState!.errorMessage!.trim().isNotEmpty) ...[
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                  DaywellStatusBanner(
                    tone: DaywellStatusTone.error,
                    title: 'Unable to load Daily Rhythm history',
                    message: rhythmState.errorMessage!,
                    actionLabel: 'Retry',
                    onActionPressed: () =>
                        unawaited(widget.dailyRhythmController!.loadAll()),
                  ),
                ] else if (selectedRhythmInspection != null) ...[
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                  DailyRhythmCalendarDetailCard(
                    inspection: selectedRhythmInspection,
                  ),
                ],
              ] else ...[
                DaywellSearchField(
                  controller: _searchController,
                  hintText: 'Search events & tasks in window...',
                  onChanged: (val) => setState(() => _searchQuery = val),
                ),
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                Builder(
                  builder: (BuildContext context) {
                    final agendaRange =
                        CalendarViewHelpers.buildAgendaWindowRange(
                      _agendaAnchorDate,
                    );
                    final agendaEventResult =
                        CalendarViewHelpers.filterEventsForAgenda(
                      events: calendarState.events,
                      range: agendaRange,
                      categoryFilter: effectiveCategoryFilter,
                      searchQuery: _searchQuery,
                    );
                    var agendaTasks =
                        TaskCalendarEngine.projectTasksForDateRange(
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
                          continuesFromBeforeWindow:
                              entry.continuesFromBeforeWindow,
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

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.only(
                            bottom: SharedDesignTokens.spacingXs,
                          ),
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
                                  const SizedBox(
                                      width: SharedDesignTokens.spacingXs),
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
                                    onPressed: () => setState(() {
                                      _agendaAnchorDate =
                                          _agendaAnchorDate.subtractDays(
                                        CalendarViewHelpers.agendaHorizonDays,
                                      );
                                    }),
                                  ),
                                  DaywellIconButton(
                                    icon: Icons.chevron_right,
                                    tooltip: 'Next 30 days',
                                    onPressed: () => setState(() {
                                      _agendaAnchorDate =
                                          _agendaAnchorDate.addDays(
                                        CalendarViewHelpers.agendaHorizonDays,
                                      );
                                    }),
                                  ),
                                ],
                              ),
                              if (agendaEventResult.earlierCount > 0 ||
                                  agendaEventResult.laterCount > 0 ||
                                  !agendaRange.contains(selectedDate) ||
                                  _agendaAnchorDate != today) ...[
                                const SizedBox(
                                    height: SharedDesignTokens.spacingXs),
                                Wrap(
                                  spacing: SharedDesignTokens.spacingXs,
                                  runSpacing: SharedDesignTokens.spacingXs,
                                  children: [
                                    if (agendaEventResult.earlierCount > 0 &&
                                        agendaEventResult.latestEarlierDate !=
                                            null)
                                      DaywellButton(
                                        label:
                                            '${agendaEventResult.earlierCount} earlier',
                                        variant: DaywellButtonVariant.text,
                                        size: DaywellButtonSize.compact,
                                        onPressed: () => setState(() {
                                          _agendaAnchorDate = agendaEventResult
                                              .latestEarlierDate!;
                                        }),
                                      ),
                                    if (agendaEventResult.laterCount > 0 &&
                                        agendaEventResult.earliestLaterDate !=
                                            null)
                                      DaywellButton(
                                        label:
                                            '${agendaEventResult.laterCount} later',
                                        variant: DaywellButtonVariant.text,
                                        size: DaywellButtonSize.compact,
                                        onPressed: () => setState(() {
                                          _agendaAnchorDate = agendaEventResult
                                              .earliestLaterDate!;
                                        }),
                                      ),
                                    if (!agendaRange.contains(selectedDate))
                                      DaywellButton(
                                        label: 'From Selected',
                                        variant: DaywellButtonVariant.outlined,
                                        size: DaywellButtonSize.compact,
                                        onPressed: () => setState(() {
                                          _agendaAnchorDate = selectedDate;
                                        }),
                                      ),
                                    if (_agendaAnchorDate != today)
                                      DaywellButton(
                                        label: 'Today',
                                        variant: DaywellButtonVariant.outlined,
                                        size: DaywellButtonSize.compact,
                                        onPressed: () => setState(() {
                                          _agendaAnchorDate = today;
                                        }),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(
                            height: SharedDesignTokens.spacingCompact),
                        if (combined.isEmpty)
                          Builder(
                            builder: (_) {
                              final hasOutsideWindow =
                                  agendaEventResult.earlierCount > 0 ||
                                      agendaEventResult.laterCount > 0;
                              return DaywellContentState(
                                status: DaywellContentStatus.empty,
                                emptyIcon: Icons.calendar_month_outlined,
                                emptyMessage:
                                    'No events or scheduled tasks in this 30-day window',
                                emptySubtitle: hasOutsideWindow
                                    ? 'Use the earlier/later window controls above to view other dates, or add a new event.'
                                    : 'Add an event or schedule tasks to populate your 30-day agenda.',
                                emptyActionLabel: 'Add Event',
                                onEmptyAction: () =>
                                    unawaited(_showEventFormModal()),
                              );
                            },
                          )
                        else
                          for (final item in combined)
                            if (item.event != null)
                              _buildEventCard(
                                context,
                                item.event!,
                                showDateChip: true,
                                isOngoingBeforeWindow:
                                    item.continuesFromBeforeWindow,
                              )
                            else if (item.occ != null)
                              _buildTaskOccurrenceCard(
                                context,
                                item.occ!,
                                showDateChip: true,
                              ),
                      ],
                    );
                  },
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _CalendarCellIndicators extends StatelessWidget {
  final DailyRhythmCalendarDayInspection? cellRhythm;
  final bool isSelected;
  final MonthCellEventIndicators eventIndicators;
  final bool hasStoredTasks;
  final bool hasProjectedTasks;
  final Color fgColor;

  const _CalendarCellIndicators({
    required this.cellRhythm,
    required this.isSelected,
    required this.eventIndicators,
    required this.hasStoredTasks,
    required this.hasProjectedTasks,
    required this.fgColor,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final rhythm = cellRhythm;
    DailyRhythmCalendarDayInspection? visibleRhythm;
    if (rhythm != null && DailyRhythmCalendarCellMarker.shouldDisplay(rhythm)) {
      visibleRhythm = rhythm;
    }
    final bool hasDots = eventIndicators.hasSingleDayEvents ||
        hasStoredTasks ||
        hasProjectedTasks;
    final bool hasIndicators =
        visibleRhythm != null || eventIndicators.hasMultiDayEvents || hasDots;

    if (!hasIndicators) {
      return const SizedBox(height: 10);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (eventIndicators.hasMultiDayEvents)
          Container(
            height: 3,
            margin: EdgeInsets.only(
              left: eventIndicators.multiDayContinuesFromPrev ? 0 : 4,
              right: eventIndicators.multiDayContinuesToNext ? 0 : 4,
              bottom: 2,
            ),
            decoration: BoxDecoration(
              color: isSelected ? semantic.warning : colorScheme.primary,
              borderRadius: BorderRadius.horizontal(
                left: Radius.circular(
                  eventIndicators.multiDayContinuesFromPrev ? 0 : 2,
                ),
                right: Radius.circular(
                  eventIndicators.multiDayContinuesToNext ? 0 : 2,
                ),
              ),
            ),
          ),
        if (visibleRhythm != null || hasDots)
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (visibleRhythm != null) ...[
                  DailyRhythmCalendarCellMarker(
                    inspection: visibleRhythm,
                    isSelected: isSelected,
                  ),
                  if (hasDots) const SizedBox(width: 2),
                ],
                if (eventIndicators.hasSingleDayEvents)
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(
                      color:
                          isSelected ? semantic.warning : colorScheme.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                if (hasStoredTasks)
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(
                      color: isSelected ? fgColor : semantic.info,
                      shape: BoxShape.circle,
                    ),
                  )
                else if (hasProjectedTasks)
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(
                      color: isSelected ? fgColor : semantic.transfer,
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _LinkExistingEventNoteSheet extends StatefulWidget {
  final NotesController notesController;
  final CalendarController? calendarController;
  final TasksController? tasksController;
  final CalendarEventEntity event;

  const _LinkExistingEventNoteSheet({
    required this.notesController,
    this.calendarController,
    this.tasksController,
    required this.event,
  });

  @override
  State<_LinkExistingEventNoteSheet> createState() =>
      _LinkExistingEventNoteSheetState();
}

class _LinkExistingEventNoteSheetState
    extends State<_LinkExistingEventNoteSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _describeExistingTarget(CalendarNoteLinkCandidate candidate) {
    if (candidate.linkedTaskId != null) {
      final linkedTask = widget.tasksController?.state.findTaskById(
        candidate.linkedTaskId!,
      );
      final taskTitle = linkedTask?.title.trim();
      if (taskTitle != null && taskTitle.isNotEmpty) {
        return 'task "$taskTitle"';
      }
      return 'an unavailable task';
    }
    if (candidate.linkedEventId != null) {
      final events = widget.calendarController?.state.events ??
          const <CalendarEventEntity>[];
      for (final ev in events) {
        if (ev.id == candidate.linkedEventId && ev.title.trim().isNotEmpty) {
          return 'Calendar event "${ev.title.trim()}"';
        }
      }
      return 'an unavailable Calendar event';
    }
    return candidate.note.linkedModule ?? 'another item';
  }

  Future<void> _handleSelectCandidate(
    BuildContext context,
    CalendarNoteLinkCandidate candidate,
  ) async {
    if (candidate.hasExistingPrimaryLink) {
      final existingTarget = _describeExistingTarget(candidate);
      final confirmed = await DaywellConfirmationDialog.show(
        context,
        title: 'Replace existing link?',
        message:
            '"${candidate.note.displayTitle}" is currently linked to $existingTarget. Replace that link with "${widget.event.title}"?',
        confirmLabel: 'Replace link',
        cancelLabel: 'Cancel',
        icon: Icons.swap_horiz,
      );
      if (!confirmed || !context.mounted) return;
    }

    await widget.notesController.linkNoteToEntity(
      candidate.note.id,
      module: NoteEntity.calendarLinkModule,
      entityId: widget.event.id,
      allowReassign: candidate.hasExistingPrimaryLink,
    );
    if (!context.mounted) return;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final candidates = CalendarNotesHelper.getAvailableNotesForEventLink(
      widget.notesController.state.notes,
      widget.event.id,
      query: _query,
    );

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          top: SharedDesignTokens.spacingMd,
          left: SharedDesignTokens.spacingMd,
          right: SharedDesignTokens.spacingMd,
          bottom: MediaQuery.of(context).viewInsets.bottom +
              SharedDesignTokens.spacingMd,
        ),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.65,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Link Existing Note',
                      style: DaywellTypography.fromToken(
                        SharedDesignTokens.typeTitle,
                        color: semantic.textPrimary,
                      ),
                    ),
                  ),
                  DaywellIconButton(
                    icon: Icons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              DaywellSearchField(
                controller: _searchCtrl,
                hintText: 'Search notes to link...',
                onChanged: (val) => setState(() => _query = val),
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              Expanded(
                child: candidates.isEmpty
                    ? DaywellEmptyState(
                        icon: Icons.note_alt_outlined,
                        message: _query.trim().isNotEmpty
                            ? 'No matching notes available to link.'
                            : 'No other notes available to link.',
                      )
                    : ListView.separated(
                        itemCount: candidates.length,
                        separatorBuilder: (_, __) => const SizedBox(
                          height: SharedDesignTokens.spacingXs,
                        ),
                        itemBuilder: (_, index) {
                          final candidate = candidates[index];
                          final note = candidate.note;
                          final preview =
                              CalendarNotesHelper.buildContentPreview(
                            note.content,
                            maxLength: 90,
                          );
                          final linkWarning = candidate.hasExistingPrimaryLink
                              ? 'Currently linked to ${_describeExistingTarget(candidate)}'
                              : null;

                          return DaywellCard(
                            padding: EdgeInsets.zero,
                            child: ListTile(
                              onTap: () => unawaited(
                                _handleSelectCandidate(context, candidate),
                              ),
                              leading: Icon(
                                Icons.description_outlined,
                                color: candidate.hasExistingPrimaryLink
                                    ? semantic.warning
                                    : colorScheme.primary,
                              ),
                              title: Wrap(
                                spacing: SharedDesignTokens.spacingXs,
                                runSpacing: 2,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    note.displayTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  DaywellStatusBadge(
                                    label: NoteDomainHelpers.formatFolderLabel(
                                      note.category,
                                    ),
                                    tone: DaywellStatusTone.info,
                                    showIcon: false,
                                  ),
                                  if (note.isArchived)
                                    const DaywellStatusBadge(
                                      label: 'Archived',
                                      tone: DaywellStatusTone.warning,
                                      showIcon: false,
                                    ),
                                ],
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (preview.isNotEmpty)
                                    Text(
                                      preview,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: semantic.textSecondary,
                                          ),
                                    ),
                                  if (linkWarning != null)
                                    Text(
                                      linkWarning,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(color: semantic.warning),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModalDisposeScope extends StatefulWidget {
  final VoidCallback onDispose;
  final Widget child;

  const _ModalDisposeScope({
    required this.onDispose,
    required this.child,
  });

  @override
  State<_ModalDisposeScope> createState() => _ModalDisposeScopeState();
}

class _ModalDisposeScopeState extends State<_ModalDisposeScope> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
