import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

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
import '../daily_rhythm_dashboard_widgets.dart';
import '../shared_ui_widgets.dart';
import 'calendar_agenda_range_helper.dart';
import 'calendar_event_cards.dart';
import 'calendar_search_results_view.dart';

/// Continuous, vertically scrolling date-grouped Calendar agenda synchronized
/// bidirectionally with [CalendarDayTicker] and header navigation.
///
/// Uses a bounded sliding window (`-30d` .. `+60d` initially) that dynamically
/// expands earlier and later in 30-day chunks with zero hard date limits while
/// keeping memory bounded.
class CalendarAgendaView extends StatefulWidget {
  static ValueKey<String> daySectionKey(CalendarDate date) =>
      ValueKey<String>('calendar_agenda_section_${date.toIsoString()}');

  static const ValueKey<String> loadEarlierButtonKey =
      ValueKey<String>('calendar_agenda_load_earlier');
  static const ValueKey<String> loadLaterButtonKey =
      ValueKey<String>('calendar_agenda_load_later');

  final TextEditingController searchController;
  final String searchQuery;
  final CalendarDate agendaAnchorDate;
  final CalendarDate selectedDate;
  final CalendarDate today;
  final CalendarSystem primarySystem;
  final List<CalendarEventEntity> events;
  final List<TaskEntity> allTasks;
  final List<NoteEntity>? notes;
  final DailyRhythmTimelineSummary? rhythmSummary;
  final String effectiveCategoryFilter;
  final int scrollToDateNonce;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<CalendarDate> onAgendaAnchorChanged;
  final ValueChanged<CalendarDate>? onVisibleDateChanged;
  final ValueChanged<CalendarDate>? onSelectDate;
  final void Function(CalendarEventEntity event) onEditEvent;
  final VoidCallback onAddEvent;
  final void Function(CalendarDate date)? onAddEventOnDate;
  final void Function(String taskId)? onOpenTask;
  final void Function(TaskEntity task)? onToggleTask;
  final bool showSearchField;
  final List<CalendarEventEntity>? searchEventResults;
  final bool isSearchLoading;
  final String? searchErrorMessage;
  final VoidCallback? onRetrySearch;
  final VoidCallback? onClearSearch;
  final void Function(CalendarEventEntity event, CalendarDate targetDate)?
      onSelectSearchEvent;
  final void Function(TaskEntity task, CalendarDate targetDate)?
      onSelectSearchTask;

  const CalendarAgendaView({
    super.key,
    required this.searchController,
    required this.searchQuery,
    required this.agendaAnchorDate,
    required this.selectedDate,
    required this.today,
    this.primarySystem = CalendarSystem.gregorian,
    required this.events,
    required this.allTasks,
    this.notes,
    this.rhythmSummary,
    required this.effectiveCategoryFilter,
    this.scrollToDateNonce = 0,
    required this.onSearchChanged,
    required this.onAgendaAnchorChanged,
    this.onVisibleDateChanged,
    this.onSelectDate,
    required this.onEditEvent,
    required this.onAddEvent,
    this.onAddEventOnDate,
    this.onOpenTask,
    this.onToggleTask,
    this.showSearchField = true,
    this.searchEventResults,
    this.isSearchLoading = false,
    this.searchErrorMessage,
    this.onRetrySearch,
    this.onClearSearch,
    this.onSelectSearchEvent,
    this.onSelectSearchTask,
  });

  @override
  State<CalendarAgendaView> createState() => _CalendarAgendaViewState();
}

class _CalendarAgendaViewState extends State<CalendarAgendaView> {
  static const double _boundaryLoadThresholdPx = 180.0;
  static const double _activeHeadingAnchorOffsetPx = 32.0;

  final ScrollController _scrollController = ScrollController();
  final GlobalKey _viewportKey = GlobalKey();
  final Map<String, GlobalKey> _sectionKeys = <String, GlobalKey>{};

  late DateRange _loadedRange;
  bool _isProgrammaticScroll = false;
  bool _isExpandingBoundary = false;
  int _scrollCommandToken = 0;
  CalendarDate? _lastScrollEmittedDate;
  DateTime? _lastBoundaryLoadAt;

  bool get _isSearching => widget.searchQuery.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    final initialAnchor = widget.selectedDate;
    _loadedRange = CalendarAgendaRangeHelper.buildInitialLoadedRange(
      initialAnchor,
    );
    _lastScrollEmittedDate = initialAnchor;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isSearching) return;
      _scrollToDate(widget.selectedDate, animate: false);
    });
  }

  @override
  void didUpdateWidget(covariant CalendarAgendaView oldWidget) {
    super.didUpdateWidget(oldWidget);

    final anchorChanged = widget.agendaAnchorDate != oldWidget.agendaAnchorDate;
    final nonceChanged =
        widget.scrollToDateNonce != oldWidget.scrollToDateNonce;
    final selectedChanged = widget.selectedDate != oldWidget.selectedDate;
    final cameFromAgendaScroll =
        selectedChanged && widget.selectedDate == _lastScrollEmittedDate;
    final searchCleared =
        oldWidget.searchQuery.trim().isNotEmpty && !_isSearching;

    if (nonceChanged || (selectedChanged && !cameFromAgendaScroll)) {
      _handleExternalDateNavigation(
        widget.selectedDate,
        animate: !anchorChanged,
      );
    } else if (anchorChanged &&
        !_loadedRange.contains(widget.agendaAnchorDate)) {
      setState(() {
        _loadedRange = CalendarAgendaRangeHelper.buildInitialLoadedRange(
          widget.agendaAnchorDate,
        );
      });
      if (!_isSearching) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _scrollToDate(widget.agendaAnchorDate, animate: false);
        });
      }
    } else if (searchCleared) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scrollToDate(widget.selectedDate, animate: false);
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  GlobalKey _keyForDateIso(String dateIso) {
    return _sectionKeys.putIfAbsent(dateIso, () => GlobalKey());
  }

  void _pruneUnusedSectionKeys(List<AgendaDaySection> sections) {
    final active = sections.map((s) => s.dateIso).toSet();
    _sectionKeys.removeWhere((iso, _) => !active.contains(iso));
  }

  void _handleExternalDateNavigation(
    CalendarDate targetDate, {
    bool animate = true,
  }) {
    final needsRecenter = !_loadedRange.contains(targetDate);
    if (needsRecenter) {
      setState(() {
        _loadedRange = CalendarAgendaRangeHelper.buildInitialLoadedRange(
          targetDate,
        );
      });
    }
    _lastScrollEmittedDate = targetDate;
    if (_isSearching) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollToDate(targetDate, animate: animate && !needsRecenter);
    });
  }

  void _scrollToDate(CalendarDate targetDate, {required bool animate}) {
    if (!_scrollController.hasClients) return;
    final key = _sectionKeys[targetDate.toIsoString()];
    final targetContext = key?.currentContext;
    if (targetContext == null) return;
    final renderObject = targetContext.findRenderObject();
    if (renderObject == null) return;
    final viewport = RenderAbstractViewport.maybeOf(renderObject);
    if (viewport == null) return;

    final rawOffset = viewport.getOffsetToReveal(renderObject, 0.0).offset;
    final position = _scrollController.position;
    final targetOffset = rawOffset.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );

    if ((targetOffset - position.pixels).abs() < 1.0) {
      return;
    }

    final token = ++_scrollCommandToken;
    _isProgrammaticScroll = true;
    _lastScrollEmittedDate = targetDate;

    final shouldAnimate = animate && !MediaQuery.disableAnimationsOf(context);
    if (!shouldAnimate) {
      _scrollController.jumpTo(targetOffset);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && token == _scrollCommandToken) {
          _isProgrammaticScroll = false;
        }
      });
      return;
    }

    unawaited(
      _scrollController
          .animateTo(
        targetOffset,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      )
          .whenComplete(() {
        if (mounted && token == _scrollCommandToken) {
          _isProgrammaticScroll = false;
        }
      }),
    );
  }

  void _expandEarlier({bool preserveScrollOffset = true}) {
    if (_isExpandingBoundary) return;
    _isExpandingBoundary = true;
    _lastBoundaryLoadAt = DateTime.now();

    final hasClients = _scrollController.hasClients;
    final prevMaxExtent =
        hasClients ? _scrollController.position.maxScrollExtent : 0.0;
    final prevPixels = hasClients ? _scrollController.position.pixels : 0.0;

    final nextRange = CalendarAgendaRangeHelper.expandEarlier(_loadedRange);
    setState(() => _loadedRange = nextRange);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        if (mounted && preserveScrollOffset && _scrollController.hasClients) {
          final position = _scrollController.position;
          final delta = position.maxScrollExtent - prevMaxExtent;
          if (delta > 0.5) {
            final token = ++_scrollCommandToken;
            _isProgrammaticScroll = true;
            _scrollController.jumpTo(
              (prevPixels + delta).clamp(
                position.minScrollExtent,
                position.maxScrollExtent,
              ),
            );
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && token == _scrollCommandToken) {
                _isProgrammaticScroll = false;
              }
            });
          }
        }
      } finally {
        _isExpandingBoundary = false;
      }
    });
  }

  void _expandLater() {
    if (_isExpandingBoundary) return;
    _isExpandingBoundary = true;
    _lastBoundaryLoadAt = DateTime.now();

    final nextRange = CalendarAgendaRangeHelper.expandLater(_loadedRange);
    setState(() => _loadedRange = nextRange);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _isExpandingBoundary = false;
    });
  }

  void _jumpToDateAndExpand(CalendarDate targetDate) {
    setState(() {
      _loadedRange = CalendarAgendaRangeHelper.buildInitialLoadedRange(
        targetDate,
      );
    });
    _lastScrollEmittedDate = targetDate;
    widget.onSelectDate?.call(targetDate);
    if (!_isSearching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scrollToDate(targetDate, animate: false);
      });
    } else if (_scrollController.hasClients) {
      _scrollController.jumpTo(_scrollController.position.minScrollExtent);
    }
  }

  bool _onScrollNotification(
    ScrollNotification notification,
    List<AgendaDaySection> sections,
  ) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (_isProgrammaticScroll) return false;

    if (notification is ScrollUpdateNotification ||
        notification is ScrollEndNotification) {
      final metrics = notification.metrics;
      final canThrottle = _lastBoundaryLoadAt == null ||
          DateTime.now().difference(_lastBoundaryLoadAt!) >
              const Duration(milliseconds: 350);

      if (canThrottle &&
          !_isExpandingBoundary &&
          metrics.maxScrollExtent > 0 &&
          !_isSearching) {
        if (metrics.pixels <=
            metrics.minScrollExtent + _boundaryLoadThresholdPx) {
          _expandEarlier(preserveScrollOffset: true);
        } else if (metrics.pixels >=
            metrics.maxScrollExtent - _boundaryLoadThresholdPx) {
          _expandLater();
        }
      }

      if (!_isSearching && widget.onVisibleDateChanged != null) {
        final prominent = _resolveProminentVisibleDate(sections);
        if (prominent != null &&
            prominent != _lastScrollEmittedDate &&
            prominent != widget.selectedDate) {
          _lastScrollEmittedDate = prominent;
          widget.onVisibleDateChanged!(prominent);
        }
      }
    }
    return false;
  }

  CalendarDate? _resolveProminentVisibleDate(List<AgendaDaySection> sections) {
    if (sections.isEmpty) return null;
    final viewportBox =
        _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.hasSize) return null;
    final viewportTopY = viewportBox.localToGlobal(Offset.zero).dy;
    final anchorY = viewportTopY + _activeHeadingAnchorOffsetPx;

    CalendarDate? lastAboveAnchor;
    CalendarDate? firstVisible;

    for (final section in sections) {
      final box = _sectionKeys[section.dateIso]
          ?.currentContext
          ?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final topY = box.localToGlobal(Offset.zero).dy;
      if (topY <= anchorY) {
        lastAboveAnchor = section.date;
      } else {
        firstVisible ??= section.date;
      }
    }

    return lastAboveAnchor ?? firstVisible ?? sections.first.date;
  }

  Future<void> _openRhythmDetailSheet(
    DailyRhythmCalendarDayInspection inspection,
  ) {
    return showDaywellSheet<void>(
      context: context,
      detent: DaywellSheetDetent.fit,
      useFinanceTheme: false,
      builder: (BuildContext sheetContext) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            SharedDesignTokens.spacingMd,
            SharedDesignTokens.spacingXs,
            SharedDesignTokens.spacingMd,
            SharedDesignTokens.spacingLg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Daily Rhythm',
                        style: DaywellTypography.title3(
                          color: sheetContext.daywellColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  DaywellIconButton(
                    icon: DaywellIcons.close,
                    tooltip: 'Close Daily Rhythm',
                    onPressed: () => Navigator.of(sheetContext).pop(),
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              DailyRhythmCalendarDetailCard(inspection: inspection),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isSearching) {
      final matchingEvents = widget.searchEventResults ??
          CalendarViewHelpers.searchEvents(
            widget.events,
            widget.searchQuery,
            categoryFilter: widget.effectiveCategoryFilter,
          );
      final matchingTasks = TaskCalendarEngine.searchCalendarTasks(
        widget.allTasks,
        widget.searchQuery,
      );
      final resultsView = CalendarSearchResultsView(
        query: widget.searchQuery,
        events: matchingEvents,
        tasks: matchingTasks,
        primarySystem: widget.primarySystem,
        notes: widget.notes,
        isLoading: widget.isSearchLoading,
        errorMessage: widget.searchErrorMessage,
        onRetry: widget.onRetrySearch,
        onClearSearch: widget.onClearSearch,
        onSelectEvent: (CalendarEventEntity event, CalendarDate targetDate) {
          if (widget.onSelectSearchEvent != null) {
            widget.onSelectSearchEvent!(event, targetDate);
          } else {
            widget.onSelectDate?.call(targetDate);
            widget.onEditEvent(event);
          }
        },
        onSelectTask:
            (widget.onSelectSearchTask != null || widget.onOpenTask != null)
                ? (TaskEntity task, CalendarDate targetDate) {
                    if (widget.onSelectSearchTask != null) {
                      widget.onSelectSearchTask!(task, targetDate);
                    } else {
                      widget.onSelectDate?.call(targetDate);
                      widget.onOpenTask?.call(task.id);
                    }
                  }
                : null,
      );
      if (!widget.showSearchField) {
        return resultsView;
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              SharedDesignTokens.spacingMd,
              SharedDesignTokens.spacingSm,
              SharedDesignTokens.spacingMd,
              SharedDesignTokens.spacingXs,
            ),
            child: DaywellSearchField(
              controller: widget.searchController,
              hintText: 'Search events & tasks...',
              onChanged: widget.onSearchChanged,
            ),
          ),
          Expanded(child: resultsView),
        ],
      );
    }

    final semantic = context.daywellColors;
    final projectedTasks = TaskCalendarEngine.projectTasksForDateRange(
      widget.allTasks,
      _loadedRange,
    );
    final buildResult = CalendarAgendaRangeHelper.buildContinuousAgendaSections(
      range: _loadedRange,
      events: widget.events,
      projectedTasks: projectedTasks,
      categoryFilter: widget.effectiveCategoryFilter,
      searchQuery: widget.searchQuery,
      today: widget.today,
      selectedDate: widget.selectedDate,
    );
    final sections = buildResult.sections;
    _pruneUnusedSectionKeys(sections);

    final hasOutsideMatches =
        buildResult.earlierEventCount > 0 || buildResult.laterEventCount > 0;
    final rangeSummary = CalendarAgendaRangeHelper.formatTickerRangeLabel(
      <CalendarDate>[_loadedRange.start, _loadedRange.end],
      widget.primarySystem,
    );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showSearchField) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              SharedDesignTokens.spacingMd,
              SharedDesignTokens.spacingSm,
              SharedDesignTokens.spacingMd,
              SharedDesignTokens.spacingXs,
            ),
            child: DaywellSearchField(
              controller: widget.searchController,
              hintText: 'Search events & tasks...',
              onChanged: widget.onSearchChanged,
            ),
          ),
        ],
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) =>
                _onScrollNotification(notification, sections),
            child: SingleChildScrollView(
              key: _viewportKey,
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                SharedDesignTokens.spacingMd,
                SharedDesignTokens.spacingXs,
                SharedDesignTokens.spacingMd,
                SharedDesignTokens.spacingXl,
              ),
              child: Center(
                heightFactor: 1.0,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _AgendaBoundaryBar(
                        key: CalendarAgendaView.loadEarlierButtonKey,
                        label: buildResult.earlierEventCount > 0 &&
                                buildResult.latestEarlierEventDate != null
                            ? 'Load earlier (${buildResult.earlierEventCount} earlier)'
                            : 'Load earlier dates',
                        rangeHint: _isSearching ? rangeSummary : null,
                        onPressed: () {
                          if (_isSearching &&
                              buildResult.latestEarlierEventDate != null) {
                            _jumpToDateAndExpand(
                              buildResult.latestEarlierEventDate!,
                            );
                          } else {
                            _expandEarlier(preserveScrollOffset: true);
                          }
                        },
                      ),
                      if (sections.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: SharedDesignTokens.spacingLg,
                          ),
                          child: DaywellContentState(
                            status: DaywellContentStatus.empty,
                            emptyIcon: Icons.calendar_month_outlined,
                            emptyMessage: _isSearching
                                ? 'No matching events or tasks in loaded dates'
                                : 'No events or tasks scheduled in this range',
                            emptySubtitle: hasOutsideMatches
                                ? 'Use Load earlier or Load later to jump to other matching dates.'
                                : 'Add an event or schedule tasks to populate your agenda.',
                            emptyActionLabel: 'Add Event',
                            onEmptyAction: widget.onAddEvent,
                          ),
                        )
                      else
                        for (final section in sections)
                          _AgendaDaySectionWidget(
                            key: _keyForDateIso(section.dateIso),
                            section: section,
                            isSelected: section.date == widget.selectedDate,
                            isToday: section.date == widget.today,
                            today: widget.today,
                            primarySystem: widget.primarySystem,
                            notes: widget.notes,
                            rhythmInspection: widget.rhythmSummary != null
                                ? DailyRhythmWorkflows.describeCalendarDay(
                                    dateIso: section.dateIso,
                                    timelineSummary: widget.rhythmSummary!,
                                  )
                                : null,
                            onEditEvent: widget.onEditEvent,
                            onAddEvent: () {
                              if (widget.onAddEventOnDate != null) {
                                widget.onAddEventOnDate!(section.date);
                              } else {
                                widget.onAddEvent();
                              }
                            },
                            onOpenTask: widget.onOpenTask,
                            onToggleTask: widget.onToggleTask,
                            onOpenRhythmDetail: _openRhythmDetailSheet,
                          ),
                      const SizedBox(height: SharedDesignTokens.spacingXs),
                      Divider(
                        height: 1,
                        thickness: 0.5,
                        color: semantic.divider,
                      ),
                      _AgendaBoundaryBar(
                        key: CalendarAgendaView.loadLaterButtonKey,
                        label: buildResult.laterEventCount > 0 &&
                                buildResult.earliestLaterEventDate != null
                            ? 'Load later (${buildResult.laterEventCount} later)'
                            : 'Load later dates',
                        rangeHint: rangeSummary,
                        onPressed: () {
                          if (_isSearching &&
                              buildResult.earliestLaterEventDate != null) {
                            _jumpToDateAndExpand(
                              buildResult.earliestLaterEventDate!,
                            );
                          } else {
                            _expandLater();
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    return content;
  }
}

class _AgendaBoundaryBar extends StatelessWidget {
  final String label;
  final String? rangeHint;
  final VoidCallback onPressed;

  const _AgendaBoundaryBar({
    super.key,
    required this.label,
    this.rangeHint,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final hint = rangeHint;

    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: SharedDesignTokens.spacingXs,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: DaywellButton(
              label: label,
              variant: DaywellButtonVariant.text,
              size: DaywellButtonSize.compact,
              onPressed: onPressed,
            ),
          ),
          if (hint != null && hint.isNotEmpty)
            Text(
              hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: DaywellTypography.caption2(color: semantic.textMuted),
            ),
        ],
      ),
    );
  }
}

class _AgendaDaySectionWidget extends StatelessWidget {
  final AgendaDaySection section;
  final bool isSelected;
  final bool isToday;
  final CalendarDate today;
  final CalendarSystem primarySystem;
  final List<NoteEntity>? notes;
  final DailyRhythmCalendarDayInspection? rhythmInspection;
  final void Function(CalendarEventEntity event) onEditEvent;
  final VoidCallback onAddEvent;
  final void Function(String taskId)? onOpenTask;
  final void Function(TaskEntity task)? onToggleTask;
  final ValueChanged<DailyRhythmCalendarDayInspection> onOpenRhythmDetail;

  const _AgendaDaySectionWidget({
    super.key,
    required this.section,
    required this.isSelected,
    required this.isToday,
    required this.today,
    required this.primarySystem,
    this.notes,
    this.rhythmInspection,
    required this.onEditEvent,
    required this.onAddEvent,
    this.onOpenTask,
    this.onToggleTask,
    required this.onOpenRhythmDetail,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final metrics = context.daywellMetrics;
    final primaryHeading = CalendarAgendaRangeHelper.formatAgendaDayHeading(
      section.date,
      today: today,
      primarySystem: primarySystem,
    );
    final secondaryHeading = CalendarAgendaRangeHelper.formatAgendaDaySecondary(
      section.date,
      primarySystem: primarySystem,
    );
    final rhythm = rhythmInspection;
    final showRhythmMarker =
        rhythm != null && DailyRhythmCalendarCellMarker.shouldDisplay(rhythm);

    final headingColor =
        (isToday || isSelected) ? colorScheme.primary : semantic.textPrimary;

    return Container(
      key: CalendarAgendaView.daySectionKey(section.date),
      padding: const EdgeInsets.only(
        top: SharedDesignTokens.spacingCompact,
        bottom: SharedDesignTokens.spacingXs,
      ),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: semantic.divider.withValues(alpha: 0.65),
            width: metrics.hairlineThickness(context),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        primaryHeading,
                        style: DaywellTypography.subhead(color: headingColor)
                            .copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        secondaryHeading,
                        style: DaywellTypography.caption1(
                          color: semantic.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (showRhythmMarker)
                Semantics(
                  button: true,
                  label:
                      '${rhythm.accessibleLabel}. Tap for Daily Rhythm details.',
                  excludeSemantics: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(
                      SharedDesignTokens.radiusSm,
                    ),
                    onTap: () => onOpenRhythmDetail(rhythm),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      child: Center(
                        child: DailyRhythmCalendarCellMarker(
                          inspection: rhythm,
                          isSelected: false,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: SharedDesignTokens.spacingXs),
          if (section.isEmpty)
            Row(
              children: [
                Expanded(
                  child: Text(
                    'No events or tasks scheduled',
                    style: DaywellTypography.footnote(
                      color: semantic.textMuted,
                    ),
                  ),
                ),
                DaywellButton(
                  label: 'Add Event',
                  variant: DaywellButtonVariant.text,
                  size: DaywellButtonSize.compact,
                  onPressed: onAddEvent,
                ),
              ],
            )
          else ...[
            for (final occ in section.allDayEventOccurrences)
              CalendarEventCard(
                event: occ.event,
                occurrence: occ,
                notes: notes,
                forDate: section.date,
                showDateChip: false,
                isOngoingBeforeWindow: section.ongoingBeforeRangeOccurrenceKeys
                    .contains(occ.occurrenceKey),
                onTap: () => onEditEvent(occ.event),
              ),
            for (final occ in section.timedEventOccurrences)
              CalendarEventCard(
                event: occ.event,
                occurrence: occ,
                notes: notes,
                forDate: section.date,
                showDateChip: false,
                isOngoingBeforeWindow: section.ongoingBeforeRangeOccurrenceKeys
                    .contains(occ.occurrenceKey),
                onTap: () => onEditEvent(occ.event),
              ),
            for (final occ in section.tasks)
              CalendarTaskOccurrenceCard(
                occurrence: occ,
                showDateChip: false,
                onOpenTask: onOpenTask,
                onToggleTask: onToggleTask,
              ),
          ],
        ],
      ),
    );
  }
}
