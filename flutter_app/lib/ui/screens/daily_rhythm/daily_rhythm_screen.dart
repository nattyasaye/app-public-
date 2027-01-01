import 'dart:async';

import 'package:flutter/material.dart';

import '../../../application/daily_rhythm/daily_rhythm_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../../app_state.dart';
import '../../widgets/daily_rhythm/daily_rhythm_freeze_disclosure.dart';
import '../../widgets/daily_rhythm/daily_rhythm_monthly_history_section.dart';
import '../../widgets/daily_rhythm/daily_rhythm_requirements_section.dart';
import '../../widgets/daily_rhythm/daily_rhythm_seven_day_strip.dart';
import '../../widgets/daily_rhythm/daily_rhythm_streak_hero.dart';
import '../../widgets/shared_ui_widgets.dart';

/// Dedicated full-screen Daily Rhythm workspace.
///
/// Reuses existing [DailyRhythmController], [DailyRhythmWorkflows],
/// [TasksController], [FinanceController], and [CalendarController] without
/// altering domain rules, streak/freeze algorithms, persistence schema, or
/// notification scheduling.
class DailyRhythmScreen extends StatefulWidget {
  final AppStateManager state;
  final VoidCallback? onBack;
  final VoidCallback? onOpenTasksToday;
  final VoidCallback? onOpenFinance;
  final ValueChanged<CalendarDate>? onOpenCalendarDate;

  const DailyRhythmScreen({
    super.key,
    required this.state,
    this.onBack,
    this.onOpenTasksToday,
    this.onOpenFinance,
    this.onOpenCalendarDate,
  });

  @override
  State<DailyRhythmScreen> createState() => _DailyRhythmScreenState();
}

class _DailyRhythmScreenState extends State<DailyRhythmScreen> {
  late CalendarSystem _calendarSystem;
  late CalendarDate _visibleMonthAnchor;
  late String _selectedDateIso;
  late String _lastKnownTodayIso;
  Future<void>? _activeRefreshFuture;
  Timer? _midnightTimer;

  @override
  void initState() {
    super.initState();
    final initialToday = CalendarDate.tryParse(
          widget.state.dailyRhythmController.state.summary.todayIso,
        ) ??
        CalendarDate.today();
    _calendarSystem =
        widget.state.calendarController.state.primaryCalendarSystem;
    _visibleMonthAnchor = initialToday;
    _selectedDateIso = initialToday.toIsoString();
    _lastKnownTodayIso = initialToday.toIsoString();
    widget.state.dailyRhythmController.addListener(_handleRhythmChanged);
    _scheduleMidnightRollover();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.state.dailyRhythmController.ensureTodayIsCurrent();
    });
  }

  @override
  void didUpdateWidget(covariant DailyRhythmScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.dailyRhythmController !=
        widget.state.dailyRhythmController) {
      oldWidget.state.dailyRhythmController
          .removeListener(_handleRhythmChanged);
      widget.state.dailyRhythmController.addListener(_handleRhythmChanged);
      _syncRolledOverToday(
        widget.state.dailyRhythmController.state.summary.todayIso,
      );
    }
  }

  @override
  void dispose() {
    _midnightTimer?.cancel();
    widget.state.dailyRhythmController.removeListener(_handleRhythmChanged);
    super.dispose();
  }

  void _scheduleMidnightRollover() {
    _midnightTimer?.cancel();
    final delay = DailyRhythmController.timeUntilNextEthiopiaMidnight(
      EthiopiaClock.nowUtc(),
    );
    _midnightTimer = Timer(delay, () {
      if (!mounted) return;
      widget.state.dailyRhythmController.ensureTodayIsCurrent();
      _scheduleMidnightRollover();
    });
  }

  void _handleRhythmChanged() {
    if (!mounted) return;
    _syncRolledOverToday(
      widget.state.dailyRhythmController.state.summary.todayIso,
    );
  }

  void _syncRolledOverToday(String nextTodayIso) {
    if (nextTodayIso == _lastKnownTodayIso) return;
    final previousToday = CalendarDate.tryParse(_lastKnownTodayIso);
    final nextToday = CalendarDate.tryParse(nextTodayIso);
    final wasSelectingPreviousToday = _selectedDateIso == _lastKnownTodayIso;
    final wasViewingPreviousTodayMonth = previousToday != null &&
        nextToday != null &&
        (_calendarSystem == CalendarSystem.ethiopian
            ? (_visibleMonthAnchor.toEthiopian().year ==
                    previousToday.toEthiopian().year &&
                _visibleMonthAnchor.toEthiopian().month ==
                    previousToday.toEthiopian().month)
            : (_visibleMonthAnchor.year == previousToday.year &&
                _visibleMonthAnchor.month == previousToday.month));

    _lastKnownTodayIso = nextTodayIso;
    if (wasSelectingPreviousToday && nextToday != null) {
      setState(() {
        _selectedDateIso = nextTodayIso;
        if (wasViewingPreviousTodayMonth) {
          _visibleMonthAnchor = nextToday;
        }
      });
    }
  }

  Future<void> _handleRefresh() {
    final existing = _activeRefreshFuture;
    if (existing != null) return existing;
    final future = _runRefresh();
    _activeRefreshFuture = future;
    return future;
  }

  Future<void> _runRefresh() async {
    try {
      await Future.wait<void>(<Future<void>>[
        widget.state.dailyRhythmController.loadAll(),
        widget.state.tasksController.loadAll(),
        widget.state.financeController.loadAll(),
        widget.state.calendarController.loadAll(),
      ]);
    } finally {
      _activeRefreshFuture = null;
    }
  }

  void _handleBack() {
    if (widget.onBack != null) {
      widget.onBack!();
      return;
    }
    unawaited(Navigator.of(context).maybePop());
  }

  void _selectDate(String dateIso) {
    final parsed = CalendarDate.tryParse(dateIso);
    if (parsed == null) return;
    setState(() {
      _selectedDateIso = dateIso;
      _visibleMonthAnchor = parsed;
    });
  }

  void _previousMonth() {
    setState(() {
      _visibleMonthAnchor = _calendarSystem == CalendarSystem.ethiopian
          ? _visibleMonthAnchor.previousEthiopianMonth()
          : _visibleMonthAnchor.previousGregorianMonth();
    });
  }

  void _nextMonth() {
    setState(() {
      _visibleMonthAnchor = _calendarSystem == CalendarSystem.ethiopian
          ? _visibleMonthAnchor.nextEthiopianMonth()
          : _visibleMonthAnchor.nextGregorianMonth();
    });
  }

  void _jumpToToday(String todayIso) {
    final today = CalendarDate.tryParse(todayIso) ?? CalendarDate.today();
    setState(() {
      _selectedDateIso = today.toIsoString();
      _visibleMonthAnchor = today;
    });
  }

  void _handleCalendarSystemChanged(CalendarSystem system) {
    if (_calendarSystem == system) return;
    setState(() {
      _calendarSystem = system;
    });
  }

  Future<void> _toggleBibleStudy(String todayIso, bool value) async {
    await widget.state.dailyRhythmController.updateFaith(
      dateIso: todayIso,
      bibleStudyDone: value,
    );
  }

  Future<void> _togglePrayer(String todayIso, bool value) async {
    await widget.state.dailyRhythmController.updateFaith(
      dateIso: todayIso,
      prayerDone: value,
    );
  }

  Future<void> _confirmFinanceClose({
    required String todayIso,
    required bool wasNeedsReconfirmation,
  }) async {
    final financeState = widget.state.financeController.state;
    final result = await widget.state.dailyRhythmController.confirmFinanceClose(
      dateIso: todayIso,
      entries: financeState.journalEntries,
      classificationsByEntryId: financeState.classificationsByEntryId,
    );
    if (!mounted || !result.applied) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            wasNeedsReconfirmation
                ? 'Finance day reconfirmed.'
                : 'Finance day closed.',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  void _openTasksToday() {
    widget.state.tasksController.openDashboardFilter(
      viewFilter: 'active',
      dueDateFilter: 'today',
    );
    widget.onOpenTasksToday?.call();
  }

  void _openInCalendar(CalendarDate date) {
    widget.state.calendarController.openDateFromNavigation(date);
    widget.onOpenCalendarDate?.call(date);
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final double? adaptiveToolbarHeight = textScale > 1.3
        ? (kToolbarHeight * textScale.clamp(1.0, 2.0)).ceilToDouble()
        : null;

    final mergeListenable = Listenable.merge(<Listenable>[
      widget.state.dailyRhythmController,
      widget.state.tasksController,
      widget.state.financeController,
      widget.state.calendarController,
    ]);

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: adaptiveToolbarHeight,
        leading: DaywellIconButton(
          key: const ValueKey<String>('daily_rhythm_back_button'),
          icon: Icons.arrow_back_rounded,
          tooltip: 'Back',
          semanticLabel: 'Back',
          onPressed: _handleBack,
        ),
        title: ListenableBuilder(
          listenable: widget.state.dailyRhythmController,
          builder: (BuildContext context, Widget? _) {
            final today = CalendarDate.tryParse(
                  widget.state.dailyRhythmController.state.summary.todayIso,
                ) ??
                CalendarDate.today();
            final dualDate = SharedDateFormatter.formatDual(
              today,
              useAmharic: false,
            );
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Daily Rhythm',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  dualDate,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelMedium?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            );
          },
        ),
      ),
      body: ListenableBuilder(
        listenable: mergeListenable,
        builder: (BuildContext context, Widget? _) {
          final rhythmState = widget.state.dailyRhythmController.state;
          final tasksState = widget.state.tasksController.state;
          final financeState = widget.state.financeController.state;
          final summary = rhythmState.summary;
          final todayIso = summary.todayIso;

          if (rhythmState.isLoading && summary.startDateIso == null) {
            return const Center(
              child: DaywellLoadingIndicator(label: 'Loading Daily Rhythm...'),
            );
          }

          if (rhythmState.errorMessage != null &&
              summary.startDateIso == null &&
              !rhythmState.todayRecord.hasAnyActivity) {
            return Padding(
              padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
              child: Center(
                child: DaywellStatusBanner(
                  tone: DaywellStatusTone.error,
                  title: 'Unable to load Daily Rhythm',
                  message: rhythmState.errorMessage!,
                  actionLabel: 'Retry',
                  onActionPressed: () =>
                      unawaited(widget.state.dailyRhythmController.loadAll()),
                ),
              ),
            );
          }

          final taskSnapshot = DailyRhythmWorkflows.buildTaskReviewSnapshot(
            tasks: tasksState.tasks,
            planningEntries: tasksState.dailyPlanningEntries,
            targetDateIso: todayIso,
            todayIso: todayIso,
          );
          final financeSummary = DailyRhythmWorkflows.inspectFinanceDay(
            entries: financeState.journalEntries,
            classificationsByEntryId: financeState.classificationsByEntryId,
            targetDateIso: todayIso,
            todayIso: todayIso,
          );
          final overview = DailyRhythmWorkflows.buildDashboardOverview(
            timelineSummary: summary,
            taskSnapshot: taskSnapshot,
            financeSummary: financeSummary,
          );

          return RefreshIndicator(
            onRefresh: _handleRefresh,
            child: ListView(
              key: const PageStorageKey<String>('daywell_daily_rhythm_scroll'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(
                horizontal: SharedDesignTokens.spacingMd,
                vertical: SharedDesignTokens.spacingMd,
              ),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: SharedDesignTokens.breakpointMaxContentWidth,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        DailyRhythmStreakHero(overview: overview),
                        const SizedBox(height: SharedDesignTokens.spacingLg),
                        DailyRhythmSevenDayStrip(
                          timelineSummary: summary,
                          calendarSystem: _calendarSystem,
                          selectedDateIso: _selectedDateIso,
                          onSelectDate: _selectDate,
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingLg),
                        DailyRhythmRequirementsSection(
                          overview: overview,
                          isSaving: rhythmState.isSaving,
                          errorMessage: rhythmState.errorMessage,
                          onToggleBibleStudy: (bool value) =>
                              unawaited(_toggleBibleStudy(todayIso, value)),
                          onTogglePrayer: (bool value) =>
                              unawaited(_togglePrayer(todayIso, value)),
                          onOpenTasksToday: _openTasksToday,
                          onConfirmFinanceClose: () => unawaited(
                            _confirmFinanceClose(
                              todayIso: todayIso,
                              wasNeedsReconfirmation:
                                  overview.financeNeedsReconfirmation,
                            ),
                          ),
                          onOpenFinance: () => widget.onOpenFinance?.call(),
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingLg),
                        DailyRhythmMonthlyHistorySection(
                          timelineSummary: summary,
                          calendarSystem: _calendarSystem,
                          visibleMonthAnchor: _visibleMonthAnchor,
                          selectedDateIso: _selectedDateIso,
                          onCalendarSystemChanged: _handleCalendarSystemChanged,
                          onPreviousMonth: _previousMonth,
                          onNextMonth: _nextMonth,
                          onJumpToToday: () => _jumpToToday(todayIso),
                          onSelectDate: _selectDate,
                          onOpenInCalendar: _openInCalendar,
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingLg),
                        DailyRhythmFreezeDisclosure(overview: overview),
                        const SizedBox(height: SharedDesignTokens.spacingMd),
                        Text(
                          'Dates follow Ethiopia civil time (UTC+3). '
                          'Past and future dates are read-only.',
                          textAlign: TextAlign.center,
                          style: textTheme.labelSmall?.copyWith(
                            color: semantic.textMuted,
                          ),
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingLg),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
