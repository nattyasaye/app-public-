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
import '../../../domain/notes/calendar_notes_helpers.dart';
import '../../../domain/notes/note_models.dart';
import '../../../domain/tasks/task_calendar_engine.dart';
import '../../../domain/tasks/task_models.dart';
import '../daily_rhythm_dashboard_widgets.dart';
import '../shared_ui_widgets.dart';
import 'calendar_agenda_range_helper.dart';
import 'calendar_event_cards.dart';
import 'calendar_search_results_view.dart';

/// Lazy, sliver-backed, vertically scrolling date-grouped Calendar agenda
/// synchronized bidirectionally with [CalendarDayTicker] and header navigation.
///
/// Uses a bounded sliding window (`-30d` .. `+60d` initially) anchored via
/// `CustomScrollView(center: ...)` so only visible sections (plus viewport
/// cache) are instantiated and prepending earlier date chunks preserves the
/// exact viewport scroll position with zero jump.
class CalendarAgendaView extends StatefulWidget {
  static const ValueKey<String> scrollViewKey =
      ValueKey<String>('calendar_agenda_scroll_view');
  static const ValueKey<String> centerSliverKey =
      ValueKey<String>('calendar_agenda_center_sliver');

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
  final CalendarEventNoteIndex? eventNoteIndex;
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
    this.eventNoteIndex,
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
  static const double _maxContentWidthPx = 760.0;
  static const double _boundaryLoadThresholdPx = 180.0;
  static const double _activeHeadingAnchorOffsetPx = 32.0;
  static const double _fallbackSectionHeightPx = 148.0;
  static const int _maxScrollRefinementSteps = 12;

  final ScrollController _scrollController = ScrollController();
  final GlobalKey _viewportKey = GlobalKey();
  final Map<String, GlobalKey> _sectionKeys = <String, GlobalKey>{};
  final Map<String, double> _measuredSectionHeights = <String, double>{};

  late DateRange _loadedRange;
  late CalendarDate _centerAnchorDate;
  bool _isProgrammaticScroll = false;
  bool _isExpandingBoundary = false;
  bool _visibleDateSyncScheduled = false;
  int _scrollCommandToken = 0;
  CalendarDate? _lastScrollEmittedDate;
  DateTime? _lastBoundaryLoadAt;

  // Memoized range-scoped projection & grouped section snapshots so ordinary
  // rebuilds (e.g. scrolling across already-loaded dates) do zero recurrence
  // re-expansion or task re-projection.
  DateRange? _cachedRange;
  List<CalendarEventEntity>? _cachedEventsSnapshot;
  List<TaskEntity>? _cachedTasksSnapshot;
  String? _cachedCategoryFilter;
  String? _cachedSearchQuery;
  CalendarDate? _cachedToday;
  CalendarDate? _cachedAnchorDate;
  List<TaskCalendarOccurrence> _cachedProjectedTasks =
      const <TaskCalendarOccurrence>[];
  ContinuousAgendaBuildResult? _cachedBuildResult;
  Set<String> _cachedSectionDateIsos = const <String>{};
  Map<String, int> _cachedSectionIndexByIso = const <String, int>{};
  List<AgendaDaySection> _cachedEarlierSections = const <AgendaDaySection>[];
  List<AgendaDaySection> _cachedLaterSections = const <AgendaDaySection>[];
  Map<String, int> _cachedEarlierKeyToIndex = const <String, int>{};
  Map<String, int> _cachedLaterKeyToIndex = const <String, int>{};

  // Memoized fallback event-note index when parent does not supply one.
  List<NoteEntity>? _cachedNotesSnapshot;
  CalendarEventNoteIndex _cachedFallbackEventNoteIndex =
      const CalendarEventNoteIndex.empty();

  bool get _isSearching => widget.searchQuery.trim().isNotEmpty;

  static String _itemKeyValue(String dateIso) => 'agenda_item_$dateIso';

  static bool _sameElementRefs<T>(List<T>? a, List<T> b) {
    if (a == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    final initialAnchor = widget.selectedDate;
    _centerAnchorDate = initialAnchor;
    _loadedRange = CalendarAgendaRangeHelper.buildInitialLoadedRange(
      initialAnchor,
    );
    _lastScrollEmittedDate = initialAnchor;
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
      _recenterToDate(widget.agendaAnchorDate);
    } else if (searchCleared) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scrollToDate(widget.selectedDate, animate: false);
      });
    }
  }

  @override
  void dispose() {
    _scrollCommandToken += 1;
    _scrollController.dispose();
    super.dispose();
  }

  void _releaseProgrammaticScroll(int token) {
    if (mounted && token == _scrollCommandToken) {
      _isProgrammaticScroll = false;
    }
  }

  GlobalKey _keyForDateIso(String dateIso) {
    return _sectionKeys.putIfAbsent(dateIso, () => GlobalKey());
  }

  void _pruneUnusedSectionKeys(Set<String> activeIsos) {
    _sectionKeys.removeWhere((iso, _) => !activeIsos.contains(iso));
    _measuredSectionHeights.removeWhere((iso, _) => !activeIsos.contains(iso));
  }

  CalendarEventNoteIndex _resolveEventNoteIndex() {
    if (widget.eventNoteIndex != null) {
      return widget.eventNoteIndex!;
    }
    final notes = widget.notes;
    if (notes == null) {
      _cachedNotesSnapshot = null;
      _cachedFallbackEventNoteIndex = const CalendarEventNoteIndex.empty();
      return _cachedFallbackEventNoteIndex;
    }
    if (!_sameElementRefs(_cachedNotesSnapshot, notes)) {
      _cachedNotesSnapshot = List<NoteEntity>.of(notes, growable: false);
      _cachedFallbackEventNoteIndex = CalendarNotesHelper.buildEventNoteIndex(
        notes,
      );
    }
    return _cachedFallbackEventNoteIndex;
  }

  void _ensureSectionsComputed() {
    final eventsUnchanged =
        _sameElementRefs(_cachedEventsSnapshot, widget.events);
    final tasksUnchanged =
        _sameElementRefs(_cachedTasksSnapshot, widget.allTasks);
    final rangeUnchanged = _cachedRange == _loadedRange;
    final filterUnchanged =
        _cachedCategoryFilter == widget.effectiveCategoryFilter;
    final queryUnchanged = _cachedSearchQuery == widget.searchQuery;
    final todayUnchanged = _cachedToday == widget.today;
    final selectedCovered = !_loadedRange.contains(widget.selectedDate) ||
        _cachedSectionDateIsos.contains(widget.selectedDate.toIsoString());

    final canReuseBuild = _cachedBuildResult != null &&
        rangeUnchanged &&
        eventsUnchanged &&
        tasksUnchanged &&
        filterUnchanged &&
        queryUnchanged &&
        todayUnchanged &&
        selectedCovered;

    if (canReuseBuild && _cachedAnchorDate == _centerAnchorDate) {
      return;
    }

    if (!canReuseBuild) {
      final canReuseTasks = rangeUnchanged && tasksUnchanged;
      if (!canReuseTasks) {
        _cachedProjectedTasks = TaskCalendarEngine.projectTasksForDateRange(
          widget.allTasks,
          _loadedRange,
        );
      }

      final buildResult =
          CalendarAgendaRangeHelper.buildContinuousAgendaSections(
        range: _loadedRange,
        events: widget.events,
        projectedTasks: _cachedProjectedTasks,
        categoryFilter: widget.effectiveCategoryFilter,
        searchQuery: widget.searchQuery,
        today: widget.today,
        selectedDate: widget.selectedDate,
        expandMultiDayAcrossDates: true,
      );

      _cachedRange = _loadedRange;
      _cachedEventsSnapshot = List<CalendarEventEntity>.of(
        widget.events,
        growable: false,
      );
      _cachedTasksSnapshot = List<TaskEntity>.of(
        widget.allTasks,
        growable: false,
      );
      _cachedCategoryFilter = widget.effectiveCategoryFilter;
      _cachedSearchQuery = widget.searchQuery;
      _cachedToday = widget.today;
      _cachedBuildResult = buildResult;

      final sections = buildResult.sections;
      final indexByIso = <String, int>{};
      for (var i = 0; i < sections.length; i++) {
        indexByIso[sections[i].dateIso] = i;
      }
      _cachedSectionIndexByIso = indexByIso;
      _cachedSectionDateIsos = indexByIso.keys.toSet();
      _pruneUnusedSectionKeys(_cachedSectionDateIsos);
    }

    final sections = _cachedBuildResult!.sections;
    if (sections.isNotEmpty) {
      if (sections.first.date.isAfter(_centerAnchorDate)) {
        _centerAnchorDate = sections.first.date;
      } else if (sections.last.date.isBefore(_centerAnchorDate)) {
        _centerAnchorDate = sections.last.date;
      }
    }

    // Reversed list for earlier sliver (index 0 sits immediately above center).
    final earlier = <AgendaDaySection>[];
    final later = <AgendaDaySection>[];
    for (final section in sections) {
      if (section.date.isBefore(_centerAnchorDate)) {
        earlier.add(section);
      } else {
        later.add(section);
      }
    }
    final reversedEarlier = earlier.reversed.toList(growable: false);
    final earlierKeyToIndex = <String, int>{};
    for (var i = 0; i < reversedEarlier.length; i++) {
      earlierKeyToIndex[_itemKeyValue(reversedEarlier[i].dateIso)] = i;
    }
    final laterKeyToIndex = <String, int>{};
    for (var i = 0; i < later.length; i++) {
      laterKeyToIndex[_itemKeyValue(later[i].dateIso)] = i;
    }

    _cachedAnchorDate = _centerAnchorDate;
    _cachedEarlierSections = reversedEarlier;
    _cachedLaterSections = List<AgendaDaySection>.unmodifiable(later);
    _cachedEarlierKeyToIndex = earlierKeyToIndex;
    _cachedLaterKeyToIndex = laterKeyToIndex;
  }

  void _recenterToDate(CalendarDate targetDate) {
    final token = ++_scrollCommandToken;
    _isProgrammaticScroll = true;
    _lastScrollEmittedDate = targetDate;
    setState(() {
      _centerAnchorDate = targetDate;
      _loadedRange = CalendarAgendaRangeHelper.buildInitialLoadedRange(
        targetDate,
      );
    });
    if (_isSearching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _releaseProgrammaticScroll(token);
      });
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || token != _scrollCommandToken) return;
      if (_scrollController.hasClients) {
        final position = _scrollController.position;
        final target = 0.0.clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        );
        _scrollController.jumpTo(target);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _releaseProgrammaticScroll(token);
      });
    });
  }

  void _handleExternalDateNavigation(
    CalendarDate targetDate, {
    bool animate = true,
  }) {
    if (!_loadedRange.contains(targetDate)) {
      _recenterToDate(targetDate);
      return;
    }
    _lastScrollEmittedDate = targetDate;
    if (_isSearching) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollToDate(targetDate, animate: animate);
    });
  }

  void _recordMountedSectionHeights() {
    for (final entry in _sectionKeys.entries) {
      final box = entry.value.currentContext?.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize && box.size.height > 0) {
        _measuredSectionHeights[entry.key] = box.size.height;
      }
    }
  }

  double _estimateMeanSectionHeightPx() {
    if (_measuredSectionHeights.isEmpty) return _fallbackSectionHeightPx;
    var total = 0.0;
    for (final height in _measuredSectionHeights.values) {
      total += height;
    }
    return (total / _measuredSectionHeights.length).clamp(48.0, 1200.0);
  }

  double _estimateSpanOffsetPx(
    List<AgendaDaySection> sections,
    int fromIndex,
    int toIndex,
  ) {
    if (fromIndex == toIndex) return 0.0;
    final meanHeight = _estimateMeanSectionHeightPx();
    final step = toIndex > fromIndex ? 1 : -1;
    var sum = 0.0;
    var idx = fromIndex;
    while (idx != toIndex) {
      final section = sections[idx];
      final h = _measuredSectionHeights[section.dateIso] ?? meanHeight;
      sum += step > 0 ? h : -h;
      idx += step;
    }
    return sum;
  }

  ({CalendarDate date, double topOffsetPx})? _captureVisibleAnchor() {
    final sections = _cachedBuildResult?.sections;
    if (sections == null || sections.isEmpty) return null;
    final viewportBox =
        _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.hasSize) return null;
    final viewportTopY = viewportBox.localToGlobal(Offset.zero).dy;

    for (final section in sections) {
      final box = _sectionKeys[section.dateIso]
          ?.currentContext
          ?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final topY = box.localToGlobal(Offset.zero).dy;
      if (topY + box.size.height > viewportTopY + 0.5) {
        return (date: section.date, topOffsetPx: topY - viewportTopY);
      }
    }
    return null;
  }

  void _restoreVisibleAnchor(
    ({CalendarDate date, double topOffsetPx}) anchor,
    int token,
  ) {
    if (!mounted ||
        token != _scrollCommandToken ||
        !_scrollController.hasClients) {
      _releaseProgrammaticScroll(token);
      return;
    }
    final position = _scrollController.position;
    final key = _sectionKeys[anchor.date.toIsoString()];
    final targetContext = key?.currentContext;
    final double targetOffset;
    if (targetContext != null) {
      final renderObject = targetContext.findRenderObject();
      final viewport = renderObject != null
          ? RenderAbstractViewport.maybeOf(renderObject)
          : null;
      if (viewport != null && renderObject != null) {
        targetOffset = (viewport.getOffsetToReveal(renderObject, 0.0).offset -
                anchor.topOffsetPx)
            .clamp(position.minScrollExtent, position.maxScrollExtent);
      } else {
        targetOffset = (-anchor.topOffsetPx)
            .clamp(position.minScrollExtent, position.maxScrollExtent);
      }
    } else {
      targetOffset = (-anchor.topOffsetPx)
          .clamp(position.minScrollExtent, position.maxScrollExtent);
    }

    if ((targetOffset - position.pixels).abs() > 0.5) {
      _scrollController.jumpTo(targetOffset);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _releaseProgrammaticScroll(token);
    });
  }

  void _scrollToDate(
    CalendarDate targetDate, {
    required bool animate,
    int attempt = 0,
    int? commandToken,
    double? lowOffset,
    double? highOffset,
    double? previousPixels,
    int stagnantSteps = 0,
  }) {
    final token = commandToken ?? ++_scrollCommandToken;
    if (token != _scrollCommandToken) return;
    if (!_scrollController.hasClients) {
      _releaseProgrammaticScroll(token);
      return;
    }

    _recordMountedSectionHeights();

    final targetIso = targetDate.toIsoString();
    final key = _sectionKeys[targetIso];
    final targetContext = key?.currentContext;
    final position = _scrollController.position;

    if (targetContext != null) {
      final renderObject = targetContext.findRenderObject();
      if (renderObject == null) {
        _releaseProgrammaticScroll(token);
        return;
      }
      final viewport = RenderAbstractViewport.maybeOf(renderObject);
      if (viewport == null) {
        _releaseProgrammaticScroll(token);
        return;
      }

      final rawOffset = viewport.getOffsetToReveal(renderObject, 0.0).offset;
      final targetOffset = rawOffset.clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );

      if ((targetOffset - position.pixels).abs() < 1.0) {
        _releaseProgrammaticScroll(token);
        return;
      }

      _isProgrammaticScroll = true;
      _lastScrollEmittedDate = targetDate;

      final shouldAnimate =
          attempt == 0 && animate && !MediaQuery.disableAnimationsOf(context);
      if (!shouldAnimate) {
        _scrollController.jumpTo(targetOffset);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _releaseProgrammaticScroll(token);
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
            .catchError((_) {})
            .whenComplete(() {
          _releaseProgrammaticScroll(token);
        }),
      );
      return;
    }

    // Bounded termination: avoid unbounded post-frame loops if geometry fails
    // to converge or target is removed mid-navigation.
    if (attempt >= _maxScrollRefinementSteps || stagnantSteps >= 2) {
      _releaseProgrammaticScroll(token);
      return;
    }

    final targetIndex = _cachedSectionIndexByIso[targetIso];
    final sections = _cachedBuildResult?.sections ?? const <AgendaDaySection>[];
    if (targetIndex == null || sections.isEmpty) {
      _releaseProgrammaticScroll(token);
      return;
    }

    int? nearestMountedIndex;
    double nearestMountedTopOffset = 0.0;
    final viewportBox =
        _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    final viewportTopY = viewportBox != null && viewportBox.hasSize
        ? viewportBox.localToGlobal(Offset.zero).dy
        : 0.0;

    for (var i = 0; i < sections.length; i++) {
      final box = _sectionKeys[sections[i].dateIso]
          ?.currentContext
          ?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      if (nearestMountedIndex == null ||
          (i - targetIndex).abs() < (nearestMountedIndex - targetIndex).abs()) {
        nearestMountedIndex = i;
        nearestMountedTopOffset =
            box.localToGlobal(Offset.zero).dy - viewportTopY;
      }
    }

    var nextLow = lowOffset;
    var nextHigh = highOffset;
    final double rawEstimate;
    if (nearestMountedIndex != null) {
      if (nearestMountedIndex < targetIndex) {
        if (nextLow == null || position.pixels > nextLow) {
          nextLow = position.pixels;
        }
      } else if (nearestMountedIndex > targetIndex) {
        if (nextHigh == null || position.pixels < nextHigh) {
          nextHigh = position.pixels;
        }
      }
      final spanDelta =
          _estimateSpanOffsetPx(sections, nearestMountedIndex, targetIndex);
      if (nextLow != null && nextHigh != null && nextHigh > nextLow + 1.0) {
        // Bracketed after an overshoot: bisect to guarantee convergence even
        // under extreme section-height variance.
        rawEstimate = (nextLow + nextHigh) / 2.0;
      } else {
        rawEstimate = position.pixels + nearestMountedTopOffset + spanDelta;
      }
    } else {
      final anchorIndex =
          _cachedSectionIndexByIso[_centerAnchorDate.toIsoString()] ?? 0;
      rawEstimate = _estimateSpanOffsetPx(sections, anchorIndex, targetIndex);
    }

    final estimatedOffset = rawEstimate.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );

    final movedPx = previousPixels != null
        ? (position.pixels - previousPixels).abs()
        : double.infinity;
    final nextStagnant =
        movedPx < 0.5 && (estimatedOffset - position.pixels).abs() < 0.5
            ? stagnantSteps + 1
            : 0;

    if (nextStagnant >= 2) {
      _releaseProgrammaticScroll(token);
      return;
    }

    _isProgrammaticScroll = true;
    _lastScrollEmittedDate = targetDate;
    final currentPixels = position.pixels;
    _scrollController.jumpTo(estimatedOffset);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || token != _scrollCommandToken) return;
      _scrollToDate(
        targetDate,
        animate: false,
        attempt: attempt + 1,
        commandToken: token,
        lowOffset: nextLow,
        highOffset: nextHigh,
        previousPixels: currentPixels,
        stagnantSteps: nextStagnant,
      );
    });
  }

  void _expandEarlier({bool fromUserTap = false}) {
    if (_isExpandingBoundary) return;
    _isExpandingBoundary = true;
    _lastBoundaryLoadAt = DateTime.now();

    final wasEmptyEarlier = _cachedEarlierSections.isEmpty;
    final prevRange = _loadedRange;
    final nextRange = CalendarAgendaRangeHelper.expandEarlier(prevRange);
    final willReanchor = nextRange.end.isBefore(_centerAnchorDate);
    final visibleAnchor = willReanchor ? _captureVisibleAnchor() : null;
    final token = (willReanchor || (fromUserTap && wasEmptyEarlier))
        ? ++_scrollCommandToken
        : null;

    if (token != null) {
      _isProgrammaticScroll = true;
    }

    setState(() {
      _loadedRange = nextRange;
      if (willReanchor) {
        if (visibleAnchor != null && nextRange.contains(visibleAnchor.date)) {
          _centerAnchorDate = visibleAnchor.date;
        } else {
          _centerAnchorDate = nextRange.end;
        }
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        if (!mounted) return;
        if (willReanchor && visibleAnchor != null && token != null) {
          _restoreVisibleAnchor(visibleAnchor, token);
          return;
        }
        if (fromUserTap && wasEmptyEarlier && token != null) {
          _handleFirstEarlierExpansionFeedback(nextRange, token);
          return;
        }
        if (token != null) {
          _releaseProgrammaticScroll(token);
        }
      } finally {
        _isExpandingBoundary = false;
      }
    });
  }

  void _handleFirstEarlierExpansionFeedback(DateRange nextRange, int token) {
    if (!mounted || token != _scrollCommandToken) return;
    final earlier = _cachedEarlierSections;
    if (earlier.isEmpty) {
      _releaseProgrammaticScroll(token);
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (messenger != null) {
        final rangeText = CalendarAgendaRangeHelper.formatTickerRangeLabel(
          <CalendarDate>[nextRange.start, nextRange.end],
          widget.primarySystem,
        );
        messenger.showSnackBar(
          SnackBar(
            content: Text('Loaded earlier dates ($rangeText) — no events yet'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      return;
    }

    if (!_scrollController.hasClients) {
      _releaseProgrammaticScroll(token);
      return;
    }

    final position = _scrollController.position;
    final viewportHeight = position.viewportDimension;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    // If the newly loaded earlier content fits comfortably within the viewport,
    // reveal minScrollExtent so both the new dates and Load earlier stay visible.
    if (position.minScrollExtent < 0 &&
        -position.minScrollExtent <= viewportHeight) {
      if (disableAnimations) {
        _scrollController.jumpTo(position.minScrollExtent);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _releaseProgrammaticScroll(token);
        });
      } else {
        unawaited(
          _scrollController
              .animateTo(
                position.minScrollExtent,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
              )
              .catchError((_) {})
              .whenComplete(() {
            _releaseProgrammaticScroll(token);
          }),
        );
      }
      return;
    }

    // For taller earlier loads, peek the newest newly loaded earlier date and
    // offer an explicit jump to reach the Load earlier bar immediately.
    _scrollToDate(
      earlier.first.date,
      animate: !disableAnimations,
      commandToken: token,
    );
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger != null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Loaded ${earlier.length} earlier ${earlier.length == 1 ? 'date' : 'dates'} above',
          ),
          action: SnackBarAction(
            label: 'Top',
            onPressed: () {
              if (!mounted || !_scrollController.hasClients) return;
              final topToken = ++_scrollCommandToken;
              _isProgrammaticScroll = true;
              final minExt = _scrollController.position.minScrollExtent;
              if (MediaQuery.disableAnimationsOf(context)) {
                _scrollController.jumpTo(minExt);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _releaseProgrammaticScroll(topToken);
                });
              } else {
                unawaited(
                  _scrollController
                      .animateTo(
                        minExt,
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                      )
                      .catchError((_) {})
                      .whenComplete(() {
                    _releaseProgrammaticScroll(topToken);
                  }),
                );
              }
            },
          ),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  void _expandLater() {
    if (_isExpandingBoundary) return;
    _isExpandingBoundary = true;
    _lastBoundaryLoadAt = DateTime.now();

    final nextRange = CalendarAgendaRangeHelper.expandLater(_loadedRange);
    final willReanchor = nextRange.start.isAfter(_centerAnchorDate);
    final visibleAnchor = willReanchor ? _captureVisibleAnchor() : null;
    final token = willReanchor ? ++_scrollCommandToken : null;

    if (token != null) {
      _isProgrammaticScroll = true;
    }

    setState(() {
      _loadedRange = nextRange;
      if (willReanchor) {
        if (visibleAnchor != null && nextRange.contains(visibleAnchor.date)) {
          _centerAnchorDate = visibleAnchor.date;
        } else {
          _centerAnchorDate = nextRange.start;
        }
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        if (!mounted) return;
        if (willReanchor && visibleAnchor != null && token != null) {
          _restoreVisibleAnchor(visibleAnchor, token);
          return;
        }
        if (token != null) {
          _releaseProgrammaticScroll(token);
        }
      } finally {
        _isExpandingBoundary = false;
      }
    });
  }

  void _jumpToDateAndExpand(CalendarDate targetDate) {
    _recenterToDate(targetDate);
    widget.onSelectDate?.call(targetDate);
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
      final hasScrollableSpan =
          metrics.maxScrollExtent > metrics.minScrollExtent;
      final canThrottle = _lastBoundaryLoadAt == null ||
          DateTime.now().difference(_lastBoundaryLoadAt!) >
              const Duration(milliseconds: 350);

      if (canThrottle &&
          !_isExpandingBoundary &&
          hasScrollableSpan &&
          !_isSearching) {
        if (metrics.pixels <=
            metrics.minScrollExtent + _boundaryLoadThresholdPx) {
          _expandEarlier();
        } else if (metrics.pixels >=
            metrics.maxScrollExtent - _boundaryLoadThresholdPx) {
          _expandLater();
        }
      }

      if (!_isSearching && widget.onVisibleDateChanged != null) {
        _scheduleVisibleDateSync();
      }
    }
    return false;
  }

  void _scheduleVisibleDateSync() {
    if (_visibleDateSyncScheduled) return;
    _visibleDateSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibleDateSyncScheduled = false;
      if (!mounted ||
          _isProgrammaticScroll ||
          _isSearching ||
          widget.onVisibleDateChanged == null) {
        return;
      }
      final sections =
          _cachedBuildResult?.sections ?? const <AgendaDaySection>[];
      final prominent = _resolveProminentVisibleDate(sections);
      if (prominent != null &&
          prominent != _lastScrollEmittedDate &&
          prominent != widget.selectedDate) {
        _lastScrollEmittedDate = prominent;
        widget.onVisibleDateChanged!(prominent);
      }
    });
  }

  CalendarDate? _resolveProminentVisibleDate(List<AgendaDaySection> sections) {
    if (sections.isEmpty) return null;
    final viewportBox =
        _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.attached || !viewportBox.hasSize) {
      return null;
    }
    final viewportTopY = viewportBox.localToGlobal(Offset.zero).dy;
    final anchorY = viewportTopY + _activeHeadingAnchorOffsetPx;

    CalendarDate? lastAboveAnchor;
    CalendarDate? firstVisible;

    for (final section in sections) {
      final box = _sectionKeys[section.dateIso]
          ?.currentContext
          ?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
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

  Widget _buildSectionItem(
    AgendaDaySection section,
    CalendarEventNoteIndex eventNoteIndex,
  ) {
    return _AgendaDaySectionWidget(
      key: ValueKey<String>(_itemKeyValue(section.dateIso)),
      sectionKey: _keyForDateIso(section.dateIso),
      section: section,
      isSelected: section.date == widget.selectedDate,
      isToday: section.date == widget.today,
      today: widget.today,
      primarySystem: widget.primarySystem,
      eventNoteIndex: eventNoteIndex,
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
    );
  }

  Widget _buildLoadEarlierBar(
    ContinuousAgendaBuildResult buildResult,
    String rangeSummary,
  ) {
    return _AgendaBoundaryBar(
      key: CalendarAgendaView.loadEarlierButtonKey,
      label: buildResult.earlierEventCount > 0 &&
              buildResult.latestEarlierEventDate != null
          ? 'Load earlier (${buildResult.earlierEventCount} earlier)'
          : 'Load earlier dates',
      rangeHint: _isSearching ? rangeSummary : null,
      onPressed: () {
        if (_isSearching && buildResult.latestEarlierEventDate != null) {
          _jumpToDateAndExpand(buildResult.latestEarlierEventDate!);
        } else {
          _expandEarlier(fromUserTap: true);
        }
      },
    );
  }

  Widget _buildLoadLaterFooter(
    BuildContext context,
    ContinuousAgendaBuildResult buildResult,
    String rangeSummary,
  ) {
    final semantic = context.daywellColors;
    return Padding(
      key: const ValueKey<String>('agenda_footer_load_later'),
      padding: const EdgeInsets.only(bottom: SharedDesignTokens.spacingXl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
              if (_isSearching && buildResult.earliestLaterEventDate != null) {
                _jumpToDateAndExpand(buildResult.earliestLaterEventDate!);
              } else {
                _expandLater();
              }
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final eventNoteIndex = _resolveEventNoteIndex();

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
        eventNoteIndex: eventNoteIndex,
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

    _ensureSectionsComputed();
    final buildResult = _cachedBuildResult!;
    final sections = buildResult.sections;
    final earlierSections = _cachedEarlierSections;
    final laterSections = _cachedLaterSections;

    final hasOutsideMatches =
        buildResult.earlierEventCount > 0 || buildResult.laterEventCount > 0;
    final rangeSummary = CalendarAgendaRangeHelper.formatTickerRangeLabel(
      <CalendarDate>[_loadedRange.start, _loadedRange.end],
      widget.primarySystem,
    );

    final showEarlierInsideCenter = earlierSections.isEmpty;
    final centerLeadingSlots = showEarlierInsideCenter ? 1 : 0;
    final centerItemCount = centerLeadingSlots + laterSections.length + 1;

    return Column(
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
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final horizontalPadding = constraints.maxWidth >
                      _maxContentWidthPx + (SharedDesignTokens.spacingMd * 2)
                  ? (constraints.maxWidth - _maxContentWidthPx) / 2.0
                  : SharedDesignTokens.spacingMd;

              return NotificationListener<ScrollNotification>(
                onNotification: (notification) =>
                    _onScrollNotification(notification, sections),
                child: Container(
                  key: _viewportKey,
                  child: CustomScrollView(
                    key: CalendarAgendaView.scrollViewKey,
                    controller: _scrollController,
                    center: CalendarAgendaView.centerSliverKey,
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      if (earlierSections.isNotEmpty)
                        SliverPadding(
                          padding: EdgeInsets.symmetric(
                            horizontal: horizontalPadding,
                          ),
                          sliver: SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (BuildContext context, int index) {
                                if (index == earlierSections.length) {
                                  return Padding(
                                    key: const ValueKey<String>(
                                      'agenda_header_load_earlier',
                                    ),
                                    padding: const EdgeInsets.only(
                                      top: SharedDesignTokens.spacingXs,
                                    ),
                                    child: _buildLoadEarlierBar(
                                      buildResult,
                                      rangeSummary,
                                    ),
                                  );
                                }
                                return _buildSectionItem(
                                  earlierSections[index],
                                  eventNoteIndex,
                                );
                              },
                              childCount: earlierSections.length + 1,
                              findChildIndexCallback: (Key key) {
                                if (key is ValueKey<String>) {
                                  if (key.value ==
                                      'agenda_header_load_earlier') {
                                    return earlierSections.length;
                                  }
                                  return _cachedEarlierKeyToIndex[key.value];
                                }
                                return null;
                              },
                            ),
                          ),
                        ),
                      if (sections.isEmpty)
                        SliverPadding(
                          key: CalendarAgendaView.centerSliverKey,
                          padding: EdgeInsets.fromLTRB(
                            horizontalPadding,
                            SharedDesignTokens.spacingXs,
                            horizontalPadding,
                            0,
                          ),
                          sliver: SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (showEarlierInsideCenter)
                                  _buildLoadEarlierBar(
                                    buildResult,
                                    rangeSummary,
                                  ),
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
                                ),
                                _buildLoadLaterFooter(
                                  context,
                                  buildResult,
                                  rangeSummary,
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          key: CalendarAgendaView.centerSliverKey,
                          padding: EdgeInsets.fromLTRB(
                            horizontalPadding,
                            earlierSections.isEmpty
                                ? SharedDesignTokens.spacingXs
                                : 0,
                            horizontalPadding,
                            0,
                          ),
                          sliver: SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (BuildContext context, int index) {
                                if (showEarlierInsideCenter && index == 0) {
                                  return KeyedSubtree(
                                    key: const ValueKey<String>(
                                      'agenda_header_load_earlier',
                                    ),
                                    child: _buildLoadEarlierBar(
                                      buildResult,
                                      rangeSummary,
                                    ),
                                  );
                                }
                                final sectionIdx = index - centerLeadingSlots;
                                if (sectionIdx == laterSections.length) {
                                  return _buildLoadLaterFooter(
                                    context,
                                    buildResult,
                                    rangeSummary,
                                  );
                                }
                                return _buildSectionItem(
                                  laterSections[sectionIdx],
                                  eventNoteIndex,
                                );
                              },
                              childCount: centerItemCount,
                              findChildIndexCallback: (Key key) {
                                if (key is ValueKey<String>) {
                                  if (showEarlierInsideCenter &&
                                      key.value ==
                                          'agenda_header_load_earlier') {
                                    return 0;
                                  }
                                  if (key.value == 'agenda_footer_load_later') {
                                    return centerLeadingSlots +
                                        laterSections.length;
                                  }
                                  final raw = _cachedLaterKeyToIndex[key.value];
                                  if (raw != null) {
                                    return raw + centerLeadingSlots;
                                  }
                                }
                                return null;
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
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
  final GlobalKey sectionKey;
  final AgendaDaySection section;
  final bool isSelected;
  final bool isToday;
  final CalendarDate today;
  final CalendarSystem primarySystem;
  final CalendarEventNoteIndex eventNoteIndex;
  final DailyRhythmCalendarDayInspection? rhythmInspection;
  final void Function(CalendarEventEntity event) onEditEvent;
  final VoidCallback onAddEvent;
  final void Function(String taskId)? onOpenTask;
  final void Function(TaskEntity task)? onToggleTask;
  final ValueChanged<DailyRhythmCalendarDayInspection> onOpenRhythmDetail;

  const _AgendaDaySectionWidget({
    super.key,
    required this.sectionKey,
    required this.section,
    required this.isSelected,
    required this.isToday,
    required this.today,
    required this.primarySystem,
    required this.eventNoteIndex,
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

    return KeyedSubtree(
      key: sectionKey,
      child: Container(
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
                  eventNoteIndex: eventNoteIndex,
                  forDate: section.date,
                  showDateChip: false,
                  isOngoingBeforeWindow: section
                      .ongoingBeforeRangeOccurrenceKeys
                      .contains(occ.occurrenceKey),
                  onTap: () => onEditEvent(occ.event),
                ),
              for (final occ in section.timedEventOccurrences)
                CalendarEventCard(
                  event: occ.event,
                  occurrence: occ,
                  eventNoteIndex: eventNoteIndex,
                  forDate: section.date,
                  showDateChip: false,
                  isOngoingBeforeWindow: section
                      .ongoingBeforeRangeOccurrenceKeys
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
      ),
    );
  }
}
