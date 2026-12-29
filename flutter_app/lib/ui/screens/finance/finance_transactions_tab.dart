import 'dart:async' show Timer, unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_slidable/flutter_slidable.dart';

import '../../../application/daily_rhythm/daily_rhythm_controller.dart';
import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/daily_rhythm/daily_rhythm_models.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../../../domain/finance/finance_contracts.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../widgets/finance/daily_finance_review_reminder.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/finance/finance_transaction_detail_sheet.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_composer_sheet.dart';
import 'finance_formatters.dart';

/// Destination display mode for [FinanceTransactionsTab] (Stage F7B).
enum FinanceTransactionsViewMode {
  /// Default ledger view: active ETB entries, optional inclusive Show Voided
  /// toggle, and collapsed read-only legacy non-ETB archive card.
  all,

  /// Voided entries only: eligible ETB voided entries in the primary list, and
  /// voided legacy/non-ETB entries separated in a collapsed read-only section.
  voidedOnly,

  /// Legacy/non-ETB archive view: displays both active and voided legacy
  /// entries directly expanded (read-only) and excludes eligible ETB entries.
  legacyOnly,
}

/// Stage 4.3 Transactions & Ledger Tab powered by [UnifiedTransactionPresenter].
class FinanceTransactionsTab extends StatefulWidget {
  final FinanceController controller;
  final DailyRhythmController? dailyRhythmController;
  final int? requestedShowVoidedNonce;
  final ({String entryId, int nonce})? requestedInspectEntry;
  final int? requestedSearchOpenNonce;
  final ValueChanged<int>? onSearchOpenHandled;
  final int? requestedDailyReviewNonce;
  final FinanceTransactionsViewMode viewMode;
  final bool isolateFilterState;
  final VoidCallback? onOpenSmsDrafts;
  final void Function(String draftId)? onInspectSmsDraft;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;
  final ValueChanged<bool>? onDailyReviewPopoverVisibilityChanged;
  final DateTime Function()? nowUtcProvider;

  const FinanceTransactionsTab({
    super.key,
    required this.controller,
    this.dailyRhythmController,
    this.requestedShowVoidedNonce,
    this.requestedInspectEntry,
    this.requestedSearchOpenNonce,
    this.onSearchOpenHandled,
    this.requestedDailyReviewNonce,
    this.viewMode = FinanceTransactionsViewMode.all,
    this.isolateFilterState = false,
    this.onOpenSmsDrafts,
    this.onInspectSmsDraft,
    this.onOpenPeopleBalances,
    this.onDailyReviewPopoverVisibilityChanged,
    this.nowUtcProvider,
  });

  /// Stable test key for the expandable More Filters trigger.
  static const Key moreFiltersButtonKey =
      ValueKey<String>('tx_more_filters_btn');

  /// Stable test key for the Show Voided switch row.
  static const Key showVoidedSwitchKey =
      ValueKey<String>('tx_show_voided_switch');

  /// Retained compatibility key for the former collapsible search icon button
  /// removed from the Transactions tab body in Stage C7.
  static const Key searchToggleButtonKey =
      ValueKey<String>('tx_search_toggle_btn');

  /// Stable test key for the collapsible search input field.
  static const Key searchFieldKey = ValueKey<String>('tx_search_field');

  /// Stable test key for the subtle pull-to-search drag indicator.
  static const Key pullToSearchIndicatorKey =
      ValueKey<String>('tx_pull_to_search_indicator');

  /// Retained compatibility key for the former tab-level SMS Inbox icon button
  /// moved to the parent Finance header in Stage C7.
  static const Key smsInboxButtonKey = ValueKey<String>('tx_sms_inbox_btn');

  /// Stable test key for horizontal filter chips.
  static ValueKey<String> filterChipKey(String id) =>
      ValueKey<String>('tx_filter_chip_$id');

  /// Stable test key for the floating Record (+) transaction button.
  static const Key recordFabKey = ValueKey<String>('tx_record_fab');

  /// Retained compatibility key for the former pending SMS drafts banner
  /// removed from the Transactions list in Stage C7.
  static const Key pendingSmsBannerKey =
      ValueKey<String>('tx_pending_sms_banner');

  /// Stable test key for a swipeable ledger transaction row.
  static ValueKey<String> swipeableRowKey(String entryId) =>
      ValueKey<String>('tx_slidable_$entryId');

  /// Stable test key for the swipe-right Edit action button.
  static ValueKey<String> swipeEditActionKey(String entryId) =>
      ValueKey<String>('tx_swipe_edit_$entryId');

  /// Stable test key for the swipe-left Void action button.
  static ValueKey<String> swipeVoidActionKey(String entryId) =>
      ValueKey<String>('tx_swipe_void_$entryId');

  @override
  State<FinanceTransactionsTab> createState() => _FinanceTransactionsTabState();
}

class _FinanceTransactionsTabState extends State<FinanceTransactionsTab> {
  static const String _kLedgerSwipeGroupTag = 'finance_ledger_swipe_actions';
  static const double _kPullToSearchThreshold = 72.0;

  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();
  bool _showVoided = false;
  bool _showLegacyEntries = false;
  bool _isSearchOpen = false;
  bool _isRecordPickerOpen = false;
  int? _lastHandledInspectNonce;
  int? _lastHandledSearchOpenNonce;
  int? _lastHandledDailyReviewNonce;
  bool _reportedPopoverVisible = false;
  bool _pendingDailyReviewOpenOnEligible = false;
  bool _isDetailSheetOpen = false;
  bool _isSwipeActionInFlight = false;
  double _pullDownAccumulated = 0.0;
  bool _isDailyReviewPopoverOpen = false;
  bool _isReviewActionInFlight = false;
  String? _reviewErrorMessage;
  String? _lastAutoOpenedReviewCycleKey;
  String? _lastScheduledStaleClearKey;
  Timer? _reviewReminderTimer;
  Listenable? _mergedListenable;

  String _localSearchQuery = '';
  String _localTypeFilter = 'all';
  String _localAccountFilter = 'all';
  String _localDatePresetFilter = 'all';
  CalendarDate? _localCustomStartDate;
  CalendarDate? _localCustomEndDate;
  int _localTxDisplayLimit = 25;

  String get _activeSearchQuery => widget.isolateFilterState
      ? _localSearchQuery
      : widget.controller.state.searchQuery;
  String get _activeTypeFilter => widget.isolateFilterState
      ? _localTypeFilter
      : widget.controller.state.typeFilter;
  String get _activeAccountFilter => widget.isolateFilterState
      ? _localAccountFilter
      : widget.controller.state.accountFilter;
  String get _activeDatePresetFilter => widget.isolateFilterState
      ? _localDatePresetFilter
      : widget.controller.state.datePresetFilter;
  CalendarDate? get _activeCustomStartDate => widget.isolateFilterState
      ? _localCustomStartDate
      : widget.controller.state.customStartDate;
  CalendarDate? get _activeCustomEndDate => widget.isolateFilterState
      ? _localCustomEndDate
      : widget.controller.state.customEndDate;
  int get _activeTxDisplayLimit => widget.isolateFilterState
      ? _localTxDisplayLimit
      : widget.controller.state.txDisplayLimit;
  bool get _isAnyActiveFilter =>
      _activeTypeFilter != 'all' ||
      _activeAccountFilter != 'all' ||
      _activeDatePresetFilter != 'all' ||
      _activeSearchQuery.trim().isNotEmpty;

  void _setSearchQuery(String query) {
    if (widget.isolateFilterState) {
      setState(() {
        final changed = query != _localSearchQuery;
        _localSearchQuery = query;
        if (changed) _localTxDisplayLimit = 25;
      });
    } else {
      widget.controller.setSearchQuery(query);
    }
  }

  void _setTypeFilter(String filter) {
    if (widget.isolateFilterState) {
      setState(() {
        final changed = filter != _localTypeFilter;
        _localTypeFilter = filter;
        if (changed) _localTxDisplayLimit = 25;
      });
    } else {
      widget.controller.setTypeFilter(filter);
    }
  }

  void _setAccountFilter(String accountId) {
    if (widget.isolateFilterState) {
      setState(() {
        final changed = accountId != _localAccountFilter;
        _localAccountFilter = accountId;
        if (changed) _localTxDisplayLimit = 25;
      });
    } else {
      widget.controller.setAccountFilter(accountId);
    }
  }

  void _setDatePresetFilter(String preset) {
    if (widget.isolateFilterState) {
      setState(() {
        final isCustom = preset == 'custom';
        final changed = preset != _localDatePresetFilter ||
            (!isCustom &&
                (_localCustomStartDate != null || _localCustomEndDate != null));
        _localDatePresetFilter = preset;
        if (!isCustom) {
          _localCustomStartDate = null;
          _localCustomEndDate = null;
        }
        if (changed) _localTxDisplayLimit = 25;
      });
    } else {
      widget.controller.setDatePresetFilter(preset);
    }
  }

  void _setCustomDateRange(CalendarDate? start, CalendarDate? end) {
    if (widget.isolateFilterState) {
      setState(() {
        final changed = _localDatePresetFilter != 'custom' ||
            start != _localCustomStartDate ||
            end != _localCustomEndDate;
        _localDatePresetFilter = 'custom';
        _localCustomStartDate = start;
        _localCustomEndDate = end;
        if (changed) _localTxDisplayLimit = 25;
      });
    } else {
      widget.controller.setCustomDateRange(start, end);
    }
  }

  void _setShowVoided(bool value) {
    if (_showVoided == value) return;
    setState(() {
      _showVoided = value;
      if (widget.isolateFilterState) {
        _localTxDisplayLimit = 25;
      }
    });
    if (!widget.isolateFilterState) {
      widget.controller.setTxDisplayLimit(25);
    }
  }

  void _setTxDisplayLimit(int limit) {
    if (widget.isolateFilterState) {
      setState(() => _localTxDisplayLimit = limit);
    } else {
      widget.controller.setTxDisplayLimit(limit);
    }
  }

  void _openSearch() {
    if (!_isSearchOpen) {
      setState(() {
        _isSearchOpen = true;
        _pullDownAccumulated = 0.0;
      });
    } else if (_pullDownAccumulated != 0.0) {
      setState(() => _pullDownAccumulated = 0.0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isSearchOpen) {
        _searchFocusNode.requestFocus();
      }
    });
  }

  void _closeAndClearSearch() {
    _searchFocusNode.unfocus();
    _searchCtrl.clear();
    _setSearchQuery('');
    setState(() {
      _isSearchOpen = false;
      _pullDownAccumulated = 0.0;
    });
  }

  void _maybeScheduleRequestedSearchOpen() {
    final nonce = widget.requestedSearchOpenNonce;
    if (nonce == null || nonce == _lastHandledSearchOpenNonce) return;
    _lastHandledSearchOpenNonce = nonce;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onSearchOpenHandled?.call(nonce);
      _openSearch();
    });
  }

  void _reportPopoverVisibility(bool visible) {
    if (_reportedPopoverVisible == visible) return;
    _reportedPopoverVisible = visible;
    widget.onDailyReviewPopoverVisibilityChanged?.call(visible);
  }

  void _maybeScheduleRequestedDailyReviewOpen() {
    if (widget.viewMode != FinanceTransactionsViewMode.all ||
        widget.dailyRhythmController == null) {
      return;
    }
    final nonce = widget.requestedDailyReviewNonce;
    if (nonce == null || nonce == _lastHandledDailyReviewNonce) return;
    _lastHandledDailyReviewNonce = nonce;
    _pendingDailyReviewOpenOnEligible = true;
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (_isSearchOpen ||
        notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }

    if (notification is ScrollEndNotification) {
      if (_pullDownAccumulated != 0.0) {
        setState(() => _pullDownAccumulated = 0.0);
      }
      return false;
    }

    if (notification.metrics.pixels > 0.5) {
      if (_pullDownAccumulated != 0.0) {
        setState(() => _pullDownAccumulated = 0.0);
      }
      return false;
    }

    double nextPull = _pullDownAccumulated;
    if (notification is OverscrollNotification &&
        notification.dragDetails != null &&
        notification.overscroll < 0) {
      nextPull = (_pullDownAccumulated + (-notification.overscroll))
          .clamp(0.0, _kPullToSearchThreshold + 24.0);
    } else if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null &&
        notification.metrics.pixels < 0) {
      nextPull = (-notification.metrics.pixels)
          .clamp(0.0, _kPullToSearchThreshold + 24.0);
    } else if (notification is ScrollUpdateNotification &&
        notification.scrollDelta != null &&
        notification.scrollDelta! > 0 &&
        _pullDownAccumulated > 0) {
      nextPull = (_pullDownAccumulated - notification.scrollDelta!)
          .clamp(0.0, _kPullToSearchThreshold + 24.0);
    }

    if (nextPull >= _kPullToSearchThreshold) {
      _openSearch();
      return false;
    }

    if (nextPull != _pullDownAccumulated) {
      setState(() => _pullDownAccumulated = nextPull);
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _rebuildMergedListenable();
    _searchCtrl.text = _activeSearchQuery;
    _isSearchOpen = _activeSearchQuery.trim().isNotEmpty;
    if (widget.viewMode == FinanceTransactionsViewMode.all &&
        widget.requestedShowVoidedNonce != null) {
      _showVoided = true;
    }
    _maybeScheduleRequestedInspect();
    _maybeScheduleRequestedSearchOpen();
    _maybeScheduleRequestedDailyReviewOpen();
  }

  void _rebuildMergedListenable() {
    final drCtrl = widget.dailyRhythmController;
    _mergedListenable = drCtrl != null
        ? Listenable.merge(<Listenable>[widget.controller, drCtrl])
        : widget.controller;
  }

  void _maybeScheduleRequestedInspect() {
    if (widget.viewMode != FinanceTransactionsViewMode.all) return;
    final req = widget.requestedInspectEntry;
    if (req == null || req.nonce == _lastHandledInspectNonce) return;
    _lastHandledInspectNonce = req.nonce;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          widget.viewMode != FinanceTransactionsViewMode.all ||
          _isDetailSheetOpen) {
        return;
      }
      unawaited(_openEntryDetail(req.entryId));
    });
  }

  Future<void> _openEntryDetail(
    String entryId, {
    int? manualPortionIndex,
  }) async {
    if (_isDetailSheetOpen || !mounted) return;
    _isDetailSheetOpen = true;
    try {
      await FinanceTransactionDetailSheet.show(
        context,
        controller: widget.controller,
        initialEntryId: entryId,
        initialInspectManualPortionIndex: manualPortionIndex,
        onOpenSmsDrafts: widget.onOpenSmsDrafts,
        onInspectSmsDraft: widget.onInspectSmsDraft,
        onOpenPeopleBalances: widget.onOpenPeopleBalances,
      );
    } finally {
      _isDetailSheetOpen = false;
    }
  }

  @override
  void didUpdateWidget(covariant FinanceTransactionsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.dailyRhythmController != widget.dailyRhythmController) {
      _rebuildMergedListenable();
    }
    if (widget.dailyRhythmController == null ||
        widget.viewMode != FinanceTransactionsViewMode.all ||
        widget.nowUtcProvider != null) {
      _reviewReminderTimer?.cancel();
      _reviewReminderTimer = null;
    }
    if (widget.viewMode == FinanceTransactionsViewMode.all &&
        widget.requestedShowVoidedNonce != null &&
        widget.requestedShowVoidedNonce != oldWidget.requestedShowVoidedNonce) {
      setState(() {
        _showVoided = true;
      });
    }
    if (oldWidget.isolateFilterState != widget.isolateFilterState) {
      _searchCtrl.text = _activeSearchQuery;
      _isSearchOpen = _activeSearchQuery.trim().isNotEmpty;
    } else if (_activeSearchQuery != _searchCtrl.text &&
        !_searchFocusNode.hasFocus) {
      _searchCtrl.text = _activeSearchQuery;
      if (_activeSearchQuery.trim().isNotEmpty && !_isSearchOpen) {
        _isSearchOpen = true;
      }
    }
    if (widget.requestedInspectEntry != oldWidget.requestedInspectEntry) {
      _maybeScheduleRequestedInspect();
    }
    if (widget.requestedSearchOpenNonce != oldWidget.requestedSearchOpenNonce) {
      _maybeScheduleRequestedSearchOpen();
    }
    if (widget.requestedDailyReviewNonce !=
            oldWidget.requestedDailyReviewNonce ||
        widget.dailyRhythmController != oldWidget.dailyRhythmController) {
      _maybeScheduleRequestedDailyReviewOpen();
    }
  }

  void _clearFilters() {
    _searchCtrl.clear();
    if (widget.isolateFilterState) {
      setState(() {
        if (widget.viewMode == FinanceTransactionsViewMode.all) {
          _showVoided = false;
        }
        _localSearchQuery = '';
        _localTypeFilter = 'all';
        _localAccountFilter = 'all';
        _localDatePresetFilter = 'all';
        _localCustomStartDate = null;
        _localCustomEndDate = null;
        _localTxDisplayLimit = 25;
      });
    } else {
      if (widget.viewMode == FinanceTransactionsViewMode.all && _showVoided) {
        setState(() {
          _showVoided = false;
        });
      }
      widget.controller.clearAllFilters();
    }
  }

  @override
  void dispose() {
    _reportPopoverVisibility(false);
    _reviewReminderTimer?.cancel();
    _reviewReminderTimer = null;
    _searchCtrl.dispose();
    _searchFocusNode.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _syncReviewBoundaryTimer({
    required DateTime nowUtc,
    required LocalDateTime nowLocal,
    required DailyFinanceReviewReminderEvaluation evaluation,
  }) {
    _reviewReminderTimer?.cancel();
    _reviewReminderTimer = null;
    if (widget.nowUtcProvider != null ||
        widget.dailyRhythmController == null ||
        widget.viewMode != FinanceTransactionsViewMode.all) {
      return;
    }

    final DateTime nextMidnightUtc = LocalDateTime(
      date: nowLocal.date.addDays(1),
      hour: 0,
      minute: 0,
      second: 0,
    ).toUtcInstant();
    DateTime nextBoundaryUtc = nextMidnightUtc;

    if (!evaluation.isEligible &&
        nowLocal.hour < DailyRhythmWorkflows.financeReviewStartHour) {
      final todayWindowUtc = LocalDateTime(
        date: nowLocal.date,
        hour: DailyRhythmWorkflows.financeReviewStartHour,
        minute: 0,
        second: 0,
      ).toUtcInstant();
      if (todayWindowUtc.isBefore(nextBoundaryUtc)) {
        nextBoundaryUtc = todayWindowUtc;
      }
    } else if (evaluation.isSnoozed && evaluation.snoozedUntilUtc != null) {
      final snoozeEnd = evaluation.snoozedUntilUtc!.toUtc();
      if (snoozeEnd.isAfter(nowUtc) && snoozeEnd.isBefore(nextBoundaryUtc)) {
        nextBoundaryUtc = snoozeEnd;
      }
    }

    final Duration rawDelay =
        nextBoundaryUtc.difference(nowUtc) + const Duration(seconds: 1);
    final Duration delay = rawDelay < const Duration(seconds: 1)
        ? const Duration(seconds: 1)
        : rawDelay;
    _reviewReminderTimer = Timer(delay, () {
      if (mounted) {
        setState(() {});
      }
    });
  }

  void _syncDailyReviewLifecycle({
    required DailyRhythmController drCtrl,
    required DailyFinanceReviewReminderEvaluation evaluation,
    required String todayIso,
  }) {
    final drState = drCtrl.state;
    final persistedSnooze = drState.financeReviewSnooze;
    if (!drState.isLoading &&
        evaluation.shouldClearStaleSnooze &&
        persistedSnooze != null) {
      final clearKey = '${persistedSnooze.dateIso}|'
          '${persistedSnooze.snoozedUntilUtc.toUtc().toIso8601String()}|'
          '$todayIso';
      if (clearKey != _lastScheduledStaleClearKey) {
        _lastScheduledStaleClearKey = clearKey;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          unawaited(drCtrl.clearFinanceReviewReminderSnooze());
        });
      }
    } else if (!evaluation.shouldClearStaleSnooze) {
      _lastScheduledStaleClearKey = null;
    }

    if (!evaluation.isVisible) {
      _lastAutoOpenedReviewCycleKey = null;
      _pendingDailyReviewOpenOnEligible = false;
      if (_reportedPopoverVisible) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _reportPopoverVisibility(false);
        });
      }
      if (_isDailyReviewPopoverOpen || _reviewErrorMessage != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() {
            _isDailyReviewPopoverOpen = false;
            _reviewErrorMessage = null;
          });
        });
      }
      return;
    }

    if (drState.isLoading) return;

    if (_pendingDailyReviewOpenOnEligible) {
      _pendingDailyReviewOpenOnEligible = false;
      if (!_isDailyReviewPopoverOpen) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (!_isDailyReviewPopoverOpen &&
              !drCtrl.state.dayFor(todayIso).isFinanceComplete) {
            setState(() {
              _isDailyReviewPopoverOpen = true;
              _reviewErrorMessage = null;
            });
            _reportPopoverVisibility(true);
          }
        });
      }
    }

    if (evaluation.phase == DailyFinanceReviewReminderPhase.active) {
      final cycleKey = '$todayIso|'
          '${evaluation.needsReconfirmation ? 'reconfirm' : 'open'}';
      if (cycleKey != _lastAutoOpenedReviewCycleKey) {
        _lastAutoOpenedReviewCycleKey = cycleKey;
        if (!_isDailyReviewPopoverOpen) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (!_isDailyReviewPopoverOpen &&
                !drCtrl.state.dayFor(todayIso).isFinanceComplete) {
              setState(() {
                _isDailyReviewPopoverOpen = true;
                _reviewErrorMessage = null;
              });
              _reportPopoverVisibility(true);
            }
          });
        }
      }
    }

    final shouldReportVisible = _isDailyReviewPopoverOpen;
    if (shouldReportVisible != _reportedPopoverVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _reportPopoverVisibility(_isDailyReviewPopoverOpen);
      });
    }
  }

  void _toggleDailyReviewPopover() {
    setState(() {
      _isDailyReviewPopoverOpen = !_isDailyReviewPopoverOpen;
      if (!_isDailyReviewPopoverOpen) {
        _reviewErrorMessage = null;
      }
    });
    _reportPopoverVisibility(_isDailyReviewPopoverOpen);
  }

  void _closeDailyReviewPopover() {
    if (!_isDailyReviewPopoverOpen) return;
    setState(() {
      _isDailyReviewPopoverOpen = false;
      _reviewErrorMessage = null;
    });
    _reportPopoverVisibility(false);
  }

  Future<void> _snoozeDailyFinanceReview({
    required DailyRhythmController drCtrl,
    required String todayIso,
    required DateTime nowUtc,
  }) async {
    if (_isReviewActionInFlight) return;
    setState(() {
      _isReviewActionInFlight = true;
      _reviewErrorMessage = null;
    });
    try {
      final snooze = await drCtrl.snoozeFinanceReviewReminder(
        todayIso: todayIso,
        nowUtc: nowUtc,
      );
      if (!mounted) return;
      if (snooze == null) {
        setState(() {
          _reviewErrorMessage =
              drCtrl.state.errorMessage ?? 'Could not snooze review reminder.';
        });
        return;
      }
      setState(() {
        _isDailyReviewPopoverOpen = false;
        _lastAutoOpenedReviewCycleKey = null;
        _reviewErrorMessage = null;
      });
      _reportPopoverVisibility(false);
    } finally {
      if (mounted) {
        setState(() => _isReviewActionInFlight = false);
      }
    }
  }

  Future<void> _confirmDailyFinanceReview({
    required DailyRhythmController drCtrl,
    required String todayIso,
    required DateTime nowUtc,
  }) async {
    if (_isReviewActionInFlight) return;
    setState(() {
      _isReviewActionInFlight = true;
      _reviewErrorMessage = null;
    });
    final String previousStatus =
        drCtrl.state.dayFor(todayIso).financeCloseStatus;
    final String undoTargetStatus =
        previousStatus == DailyRhythmFinanceCloseStatuses.needsReconfirmation
            ? DailyRhythmFinanceCloseStatuses.needsReconfirmation
            : DailyRhythmFinanceCloseStatuses.open;
    try {
      final result = await drCtrl.confirmFinanceClose(
        dateIso: todayIso,
        entries: widget.controller.state.journalEntries,
        todayInstant: nowUtc,
      );
      if (!mounted) return;
      final isNowClosed = drCtrl.state.dayFor(todayIso).isFinanceComplete;
      if (!result.applied && !isNowClosed) {
        setState(() {
          _reviewErrorMessage = drCtrl.state.errorMessage ??
              'Could not confirm Daily Finance review.';
        });
        return;
      }
      setState(() {
        _isDailyReviewPopoverOpen = false;
        _lastAutoOpenedReviewCycleKey = null;
        _reviewErrorMessage = null;
      });
      _reportPopoverVisibility(false);
      var undoExecuted = false;
      DaywellFinanceFeedback.success(
        context,
        message: 'Daily Finance review confirmed. Balances unchanged.',
        clearCurrent: true,
        actionLabel: result.applied ? 'Undo' : null,
        onAction: result.applied
            ? () {
                if (undoExecuted) return;
                undoExecuted = true;
                unawaited(
                  drCtrl.reopenFinanceDay(
                    dateIso: todayIso,
                    targetStatus: undoTargetStatus,
                    todayInstant: nowUtc,
                  ),
                );
              }
            : null,
      );
    } finally {
      if (mounted) {
        setState(() => _isReviewActionInFlight = false);
      }
    }
  }

  String _formatVmCents(UnifiedTransactionViewModel vm, int cents) =>
      FinanceTransactionDetailSheet.formatVmCents(vm, cents);

  String _formatVmSignedAmount(UnifiedTransactionViewModel vm) =>
      FinanceTransactionDetailSheet.formatVmSignedAmount(vm);

  String _formatRowDisplayAmount(UnifiedTransactionViewModel vm) {
    if (vm.feeCents > 0 &&
        !vm.isMixedCurrency &&
        vm.principalCents > 0 &&
        vm.totalOutflowCents > vm.amountCents &&
        vm.displayDirection != UnifiedFinancialDirection.inflow &&
        vm.transactionType != UnifiedTransactionType.thirdPartyPaidExpense) {
      final total = _formatVmCents(vm, vm.totalOutflowCents);
      return switch (vm.displayDirection) {
        UnifiedFinancialDirection.outflow => '-$total',
        UnifiedFinancialDirection.internalTransfer ||
        UnifiedFinancialDirection.nonCash =>
          total,
        UnifiedFinancialDirection.inflow => '+$total',
      };
    }
    return _formatVmSignedAmount(vm);
  }

  Color _amountColor(
    DaywellSemanticColors semantic,
    UnifiedTransactionViewModel vm,
  ) =>
      FinanceTransactionDetailSheet.amountColor(semantic, vm);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _mergedListenable ?? widget.controller,
      builder: (BuildContext context, _) {
        if (DaywellFinanceTheme.isActive(context)) {
          return _buildContent(context);
        }
        return FinanceThemeScope(
          child: Builder(builder: _buildContent),
        );
      },
    );
  }

  Widget _buildContent(BuildContext context) {
    final state = widget.controller.state;
    final semantic = context.daywellColors;

    if (state.isLoading &&
        state.journalEntries.isEmpty &&
        state.accounts.isEmpty) {
      return ColoredBox(
        color: semantic.groupedBackground,
        child: const DaywellLoadingIndicator.finance(
          label: 'Loading ledger entries...',
        ),
      );
    }

    if (state.errorMessage != null &&
        state.journalEntries.isEmpty &&
        state.accounts.isEmpty) {
      return ColoredBox(
        color: semantic.groupedBackground,
        child: DaywellErrorState.finance(
          message: state.errorMessage!,
          onRetry: widget.controller.loadAll,
        ),
      );
    }

    final viewModels = UnifiedTransactionPresenter.presentAll(
      accounts: state.accounts,
      entries: state.journalEntries,
      postings: state.postings,
      categories: state.categories,
      parties: state.parties,
      debts: state.debts,
      allocations: state.settlementAllocations,
      commitments: state.commitments,
      commitmentSettlements: state.commitmentSettlements,
      smsDrafts: state.smsDrafts,
    );
    final postingsByEntry = <String, List<PostingModel>>{};
    for (final p in state.postings) {
      postingsByEntry.putIfAbsent(p.entryId, () => []).add(p);
    }

    final rawFeedEntries = <_TransactionFeedEntry>[];
    for (final vm in viewModels) {
      if (vm.transactionType == UnifiedTransactionType.manualSplitExpense) {
        final portionItems =
            UnifiedTransactionPresenter.buildManualSplitPortionFeedItems(vm);
        if (portionItems.isNotEmpty) {
          for (final item in portionItems) {
            rawFeedEntries.add(
              _TransactionFeedEntry.manualPortion(
                item: item,
                parentVm: vm,
              ),
            );
          }
          continue;
        }
      }
      rawFeedEntries.add(_TransactionFeedEntry.ledger(vm));
    }

    final filtered = _filterFeedEntries(
      feedEntries: rawFeedEntries,
      postingsByEntry: postingsByEntry,
    );
    final etbFiltered =
        filtered.where((entry) => entry.isEtb).toList(growable: false);
    final legacyFiltered =
        filtered.where((entry) => !entry.isEtb).toList(growable: false);

    final isAllMode = widget.viewMode == FinanceTransactionsViewMode.all;
    final isLegacyMode =
        widget.viewMode == FinanceTransactionsViewMode.legacyOnly;
    final eligibleAllCount = rawFeedEntries.where((entry) {
      switch (widget.viewMode) {
        case FinanceTransactionsViewMode.all:
          if (!_showVoided && entry.isVoided) return false;
          return entry.isEtb;
        case FinanceTransactionsViewMode.voidedOnly:
          return entry.isEtb && entry.isVoided;
        case FinanceTransactionsViewMode.legacyOnly:
          return !entry.isEtb;
      }
    }).length;
    final primaryFiltered = isLegacyMode ? legacyFiltered : etbFiltered;
    final activeLimit = _activeTxDisplayLimit;
    var visibleCount = activeLimit < primaryFiltered.length
        ? activeLimit
        : primaryFiltered.length;
    if (visibleCount > 0 && visibleCount < primaryFiltered.length) {
      final boundaryEntry = primaryFiltered[visibleCount - 1];
      while (visibleCount < primaryFiltered.length &&
          _isSameDateGroup(boundaryEntry, primaryFiltered[visibleCount])) {
        visibleCount += 1;
      }
    }
    final visibleEntries =
        primaryFiltered.take(visibleCount).toList(growable: false);
    final hasActiveFilters = _isAnyActiveFilter || (isAllMode && _showVoided);

    final double pullProgress =
        (_pullDownAccumulated / _kPullToSearchThreshold).clamp(0.0, 1.0);
    final bool showPullHint = !_isSearchOpen && _pullDownAccumulated > 16.0;

    final Widget content = Column(
      children: [
        _buildSearchAndFilterHeader(
          context,
          hasActiveFilters: hasActiveFilters,
          allCount: eligibleAllCount,
        ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildTransactionsBody(
                context,
                filtered: primaryFiltered,
                legacyFiltered: legacyFiltered,
                visibleEntries: visibleEntries,
                visibleCount: visibleCount,
              ),
              if (showPullHint)
                Positioned(
                  top: context.daywellMetrics.spacingSm,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Center(
                      child: Opacity(
                        key: FinanceTransactionsTab.pullToSearchIndicatorKey,
                        opacity: pullProgress,
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: context.daywellMetrics.spacingCompact,
                            vertical: context.daywellMetrics.spacingXs,
                          ),
                          decoration: BoxDecoration(
                            color: semantic.groupedElevatedBackground,
                            borderRadius: BorderRadius.circular(
                              context.daywellMetrics.smallRadius + 8,
                            ),
                            border: Border.all(
                              color: semantic.separator,
                              width: DaywellHairline.of(context),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                DaywellIcons.search,
                                size: DaywellIconSize.xs,
                                color: semantic.tint,
                              ),
                              SizedBox(
                                width: context.daywellMetrics.spacingXs,
                              ),
                              Text(
                                pullProgress >= 0.85
                                    ? 'Release to search'
                                    : 'Pull to search',
                                style: DaywellTypography.caption1(
                                  color: semantic.labelSecondary,
                                ).copyWith(fontWeight: FontWeight.w500),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    final DailyRhythmController? drCtrl =
        isAllMode ? widget.dailyRhythmController : null;
    final DateTime nowUtc =
        (widget.nowUtcProvider?.call() ?? EthiopiaClock.nowUtc()).toUtc();
    final LocalDateTime nowLocal = LocalDateTime.fromUtcInstant(nowUtc);
    final String todayIso = nowLocal.date.toIsoString();
    final DailyFinanceReviewReminderEvaluation? reminderEval = drCtrl != null
        ? DailyRhythmWorkflows.evaluateFinanceReviewReminder(
            record: drCtrl.state.dayFor(todayIso),
            todayIso: todayIso,
            snooze: drCtrl.state.financeReviewSnooze,
            nowUtc: nowUtc,
            nowLocal: nowLocal,
          )
        : null;
    final DailyRhythmFinanceDaySummary? financeDaySummary =
        (drCtrl != null && reminderEval != null && reminderEval.isVisible)
            ? DailyRhythmWorkflows.inspectFinanceDay(
                entries: state.journalEntries,
                targetDateIso: todayIso,
                todayInstant: nowUtc,
              )
            : null;
    if (drCtrl != null && reminderEval != null) {
      _syncDailyReviewLifecycle(
        drCtrl: drCtrl,
        evaluation: reminderEval,
        todayIso: todayIso,
      );
      _syncReviewBoundaryTimer(
        nowUtc: nowUtc,
        nowLocal: nowLocal,
        evaluation: reminderEval,
      );
    }

    final metrics = context.daywellMetrics;
    final double screenWidth = MediaQuery.sizeOf(context).width;
    final double pillMaxWidth = (screenWidth -
            (metrics.screenMarginHorizontal * 2) -
            56.0 -
            metrics.spacingCompact)
        .clamp(metrics.minTouchTarget, 240.0);

    return ColoredBox(
      color: semantic.groupedBackground,
      child: Stack(
        fit: StackFit.expand,
        children: [
          content,
          if (drCtrl != null &&
              reminderEval != null &&
              reminderEval.isVisible) ...[
            if (_isDailyReviewPopoverOpen)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: _closeDailyReviewPopover,
                  child: const SizedBox.expand(),
                ),
              ),
            if (_isDailyReviewPopoverOpen)
              PositionedDirectional(
                start: 0,
                end: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  left: true,
                  right: true,
                  bottom: true,
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: metrics.screenMarginHorizontal,
                      end: metrics.screenMarginHorizontal,
                      bottom: metrics.spacingCompact + 56.0 + metrics.spacingXs,
                    ),
                    child: Align(
                      alignment: AlignmentDirectional.bottomStart,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: 320.0,
                          maxHeight: MediaQuery.sizeOf(context).height * 0.65,
                        ),
                        child: SingleChildScrollView(
                          child: DailyFinanceReviewPopover(
                            postedTransactionCount:
                                financeDaySummary?.transactionCount ?? 0,
                            pendingSmsCount: state.pendingSmsDraftCount,
                            needsReconfirmation:
                                reminderEval.needsReconfirmation,
                            isSnoozed: reminderEval.isSnoozed,
                            snoozedUntilUtc: reminderEval.snoozedUntilUtc,
                            isSaving: _isReviewActionInFlight ||
                                drCtrl.state.isSaving,
                            isShowingTodayFilter:
                                _activeDatePresetFilter == 'today',
                            errorMessage: _reviewErrorMessage,
                            onFilterToday: () {
                              _setDatePresetFilter('today');
                              _closeDailyReviewPopover();
                            },
                            onOpenSmsDrafts: widget.onOpenSmsDrafts != null
                                ? () {
                                    _closeDailyReviewPopover();
                                    widget.onOpenSmsDrafts!();
                                  }
                                : null,
                            onRemindLater: () => unawaited(
                              _snoozeDailyFinanceReview(
                                drCtrl: drCtrl,
                                todayIso: todayIso,
                                nowUtc: nowUtc,
                              ),
                            ),
                            onConfirm: () => unawaited(
                              _confirmDailyFinanceReview(
                                drCtrl: drCtrl,
                                todayIso: todayIso,
                                nowUtc: nowUtc,
                              ),
                            ),
                            onClose: _closeDailyReviewPopover,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
          if (isAllMode)
            PositionedDirectional(
              end: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                left: false,
                right: true,
                bottom: true,
                child: Padding(
                  padding: EdgeInsetsDirectional.only(
                    end: metrics.screenMarginHorizontal,
                    bottom: metrics.spacingCompact,
                  ),
                  child: _buildRecordFab(context),
                ),
              ),
            ),
          if (drCtrl != null && reminderEval != null && reminderEval.isVisible)
            PositionedDirectional(
              start: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                left: true,
                right: false,
                bottom: true,
                child: Padding(
                  padding: EdgeInsetsDirectional.only(
                    start: metrics.screenMarginHorizontal,
                    bottom: metrics.spacingCompact,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: pillMaxWidth),
                    child: DailyFinanceReviewReminderPill(
                      isOpen: _isDailyReviewPopoverOpen,
                      isSnoozed: reminderEval.isSnoozed,
                      needsReconfirmation: reminderEval.needsReconfirmation,
                      snoozedUntilUtc: reminderEval.snoozedUntilUtc,
                      onPressed: _toggleDailyReviewPopover,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilterHeader(
    BuildContext context, {
    required bool hasActiveFilters,
    required int allCount,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final isAllMode = widget.viewMode == FinanceTransactionsViewMode.all;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final bool isSecondaryTypeSelected = _activeTypeFilter == 'split' ||
        _activeTypeFilter == 'debt' ||
        _activeTypeFilter == 'settlement';
    final int activeMoreCount =
        (isSecondaryTypeSelected ? 1 : 0) + (isAllMode && _showVoided ? 1 : 0);
    final String? secondaryTypeLabel = switch (_activeTypeFilter) {
      'split' => 'Split',
      'debt' => 'Debt',
      'settlement' => 'Settlement',
      _ => null,
    };
    final String moreLabel;
    if (secondaryTypeLabel != null && isAllMode && _showVoided) {
      moreLabel = 'More: $secondaryTypeLabel (2)';
    } else if (secondaryTypeLabel != null) {
      moreLabel = 'More: $secondaryTypeLabel';
    } else if (activeMoreCount > 0) {
      moreLabel = 'More ($activeMoreCount)';
    } else {
      moreLabel = 'More';
    }

    final String accountChipLabel = _activeAccountFilter == 'all'
        ? 'Account'
        : _resolveSelectedAccountLabel(context);
    final String dateChipLabel = _activeDatePresetFilter == 'all'
        ? 'Date'
        : _resolveSelectedDateLabel(compact: true);
    final String allLabel = allCount > 0 ? 'All ($allCount)' : 'All';

    return DecoratedBox(
      decoration: BoxDecoration(color: semantic.groupedBackground),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(
              horizontal: metrics.screenMarginHorizontal,
              vertical: metrics.spacingXxs,
            ),
            child: Row(
              children: [
                _FinanceFilterChip(
                  key: FinanceTransactionsTab.filterChipKey('all'),
                  label: allLabel,
                  isSelected: _activeTypeFilter == 'all',
                  semanticLabel: allCount > 0
                      ? 'All transactions, $allCount entries'
                      : 'All transactions',
                  onTap: () => _setTypeFilter('all'),
                ),
                SizedBox(width: metrics.spacingSm),
                _FinanceFilterChip(
                  key: FinanceTransactionsTab.filterChipKey('expense'),
                  label: 'Expense',
                  isSelected: _activeTypeFilter == 'expense',
                  onTap: () => _setTypeFilter('expense'),
                ),
                SizedBox(width: metrics.spacingSm),
                _FinanceFilterChip(
                  key: FinanceTransactionsTab.filterChipKey('income'),
                  label: 'Income',
                  isSelected: _activeTypeFilter == 'income',
                  onTap: () => _setTypeFilter('income'),
                ),
                SizedBox(width: metrics.spacingSm),
                _FinanceFilterChip(
                  key: FinanceTransactionsTab.filterChipKey('transfer'),
                  label: 'Transfer',
                  isSelected: _activeTypeFilter == 'transfer',
                  onTap: () => _setTypeFilter('transfer'),
                ),
                SizedBox(width: metrics.spacingSm),
                _FinanceFilterChip(
                  key: FinanceTransactionsTab.filterChipKey('account'),
                  label: accountChipLabel,
                  isSelected: _activeAccountFilter != 'all',
                  showChevron: true,
                  maxLabelWidth: 132.0,
                  semanticLabel: _activeAccountFilter == 'all'
                      ? 'Account filter, All Accounts'
                      : 'Account filter, $accountChipLabel',
                  onTap: () => unawaited(_pickAccountFilter(context)),
                ),
                SizedBox(width: metrics.spacingSm),
                _FinanceFilterChip(
                  key: FinanceTransactionsTab.filterChipKey('date'),
                  label: dateChipLabel,
                  isSelected: _activeDatePresetFilter != 'all',
                  showChevron: true,
                  maxLabelWidth: 148.0,
                  semanticLabel: _activeDatePresetFilter == 'all'
                      ? 'Date filter, Any Date'
                      : 'Date filter, $dateChipLabel',
                  onTap: () => unawaited(_pickDateFilter(context)),
                ),
                SizedBox(width: metrics.spacingSm),
                _FinanceFilterChip(
                  key: FinanceTransactionsTab.moreFiltersButtonKey,
                  label: moreLabel,
                  leadingIcon: DaywellIcons.tune,
                  isSelected: activeMoreCount > 0,
                  showChevron: true,
                  semanticLabel: activeMoreCount > 0
                      ? 'More filters, $moreLabel'
                      : 'More filters',
                  onTap: () => unawaited(_showMoreFiltersSheet(context)),
                ),
                if (hasActiveFilters) ...[
                  SizedBox(width: metrics.spacingSm),
                  _FinanceFilterChip(
                    key: FinanceTransactionsTab.filterChipKey('reset'),
                    label: 'Reset',
                    leadingIcon: DaywellIcons.clear,
                    isSelected: false,
                    semanticLabel: 'Clear all filters',
                    onTap: _clearFilters,
                  ),
                ],
              ],
            ),
          ),
          Builder(
            builder: (context) {
              final searchContent = _isSearchOpen
                  ? Padding(
                      padding: EdgeInsets.fromLTRB(
                        metrics.screenMarginHorizontal,
                        metrics.spacingXxs,
                        metrics.screenMarginHorizontal,
                        metrics.spacingSm,
                      ),
                      child: DaywellSearchField.finance(
                        key: FinanceTransactionsTab.searchFieldKey,
                        controller: _searchCtrl,
                        focusNode: _searchFocusNode,
                        hintText: 'Search transactions...',
                        semanticLabel: 'Search transactions',
                        showCancelButton: true,
                        cancelLabel: 'Cancel',
                        onChanged: _setSearchQuery,
                        onCleared: () {
                          _searchCtrl.clear();
                          _setSearchQuery('');
                        },
                        onCancelled: _closeAndClearSearch,
                      ),
                    )
                  : const SizedBox.shrink();
              if (disableAnimations) return searchContent;
              return AnimatedSize(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: searchContent,
              );
            },
          ),
          ColoredBox(
            color: semantic.separator.withValues(alpha: 0.72),
            child: SizedBox(
              height: DaywellHairline.of(context),
              width: double.infinity,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showMoreFiltersSheet(BuildContext context) async {
    final isAllMode = widget.viewMode == FinanceTransactionsViewMode.all;
    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.medium,
      builder: (BuildContext sheetCtx) {
        return ListenableBuilder(
          listenable: widget.controller,
          builder: (BuildContext ctx, _) {
            return StatefulBuilder(
              builder: (BuildContext ctx, StateSetter setSheetState) {
                final semantic = ctx.daywellColors;
                final metrics = ctx.daywellMetrics;
                final activeType = _activeTypeFilter;
                final hasAnyFilter =
                    _isAnyActiveFilter || (isAllMode && _showVoided);

                Widget buildSecondaryTypeRow({
                  required String value,
                  required String title,
                  required String subtitle,
                  required IconData icon,
                }) {
                  final isSelected = activeType == value;
                  return DaywellListRow(
                    leadingIcon: icon,
                    title: title,
                    subtitle: subtitle,
                    trailing: isSelected
                        ? Icon(
                            DaywellIcons.check,
                            size: DaywellIconSize.sm,
                            color: semantic.tint,
                          )
                        : null,
                    onTap: () {
                      final next = isSelected ? 'all' : value;
                      _setTypeFilter(next);
                      setSheetState(() {});
                      Navigator.of(sheetCtx).pop();
                    },
                  );
                }

                return Padding(
                  padding: EdgeInsets.fromLTRB(
                    metrics.screenMarginHorizontal,
                    metrics.spacingSm,
                    metrics.screenMarginHorizontal,
                    metrics.spacingLg,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: EdgeInsets.only(bottom: metrics.spacingSm),
                        child: Text(
                          'More Filters',
                          style: DaywellTypography.title3(
                            color: semantic.labelPrimary,
                          ).copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      DaywellGroupedSection.finance(
                        title: 'Transaction Type',
                        showSeparators: true,
                        separatorIndent:
                            DaywellGroupedSection.leadingIconSeparatorIndent(
                          ctx,
                        ),
                        children: [
                          buildSecondaryTypeRow(
                            value: 'split',
                            title: 'Split',
                            subtitle: 'Manual and SMS split entries',
                            icon: DaywellIcons.split,
                          ),
                          buildSecondaryTypeRow(
                            value: 'debt',
                            title: 'Debt',
                            subtitle: 'Lending, borrowing, and receivables',
                            icon: DaywellIcons.people,
                          ),
                          buildSecondaryTypeRow(
                            value: 'settlement',
                            title: 'Settlement',
                            subtitle: 'Debt repayments and collections',
                            icon: DaywellIcons.handshake,
                          ),
                        ],
                      ),
                      if (isAllMode) ...[
                        SizedBox(height: metrics.spacingMd),
                        DaywellGroupedSection.finance(
                          title: 'Visibility',
                          children: [
                            DaywellSwitchTile.finance(
                              key: FinanceTransactionsTab.showVoidedSwitchKey,
                              leadingIcon: DaywellIcons.voided,
                              title: 'Show Voided',
                              value: _showVoided,
                              onChanged: (bool val) {
                                _setShowVoided(val);
                                setSheetState(() {});
                              },
                            ),
                          ],
                        ),
                      ],
                      if (hasAnyFilter) ...[
                        SizedBox(height: metrics.spacingMd),
                        DaywellButton.finance(
                          label: 'Clear Filters',
                          variant: DaywellFinanceButtonVariant.gray,
                          fullWidth: true,
                          onPressed: () {
                            _clearFilters();
                            setSheetState(() {});
                            Navigator.of(sheetCtx).pop();
                          },
                        ),
                      ],
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  String _resolveSelectedAccountLabel(BuildContext context) {
    if (_activeAccountFilter == 'all') return 'All Accounts';
    final state = widget.controller.state;
    final accounts = widget.viewMode == FinanceTransactionsViewMode.legacyOnly
        ? state.accounts.where((a) => !a.isSystem)
        : state.etbUserAccounts;
    for (final account in accounts) {
      if (account.id == _activeAccountFilter) {
        return account.name;
      }
    }
    return 'All Accounts';
  }

  String _resolveSelectedDateLabel({bool compact = false}) {
    switch (_activeDatePresetFilter) {
      case 'today':
        return 'Today';
      case 'yesterday':
        return 'Yesterday';
      case 'this_week':
        return compact ? '7 Days' : 'Last 7 Days';
      case 'this_month':
        return 'This Month';
      case 'custom':
        final start = _activeCustomStartDate;
        final end = _activeCustomEndDate;
        if (start != null && end != null) {
          return '${SharedDateFormatter.formatGregorianShort(start)} – '
              '${SharedDateFormatter.formatGregorianShort(end)}';
        }
        return compact ? 'Custom' : 'Custom Range';
      default:
        return 'Any Date';
    }
  }

  Future<void> _pickAccountFilter(BuildContext context) async {
    final state = widget.controller.state;
    final accounts = widget.viewMode == FinanceTransactionsViewMode.legacyOnly
        ? state.accounts.where((a) => !a.isSystem).toList(growable: false)
        : state.etbUserAccounts;
    final items = <DaywellOptionItem<String>>[
      const DaywellOptionItem<String>(
        value: 'all',
        title: 'All Accounts',
      ),
      for (final a in accounts)
        DaywellOptionItem<String>(
          value: a.id,
          title: a.name,
          subtitle: a.currencyCode,
        ),
    ];
    final picked = await showDaywellOptionPicker<String>(
      context: context,
      title: 'Filter by Account',
      options: items,
      selectedValue: items.any((item) => item.value == _activeAccountFilter)
          ? _activeAccountFilter
          : 'all',
      allowClear: _activeAccountFilter != 'all',
      clearLabel: 'All Accounts',
      onCleared: () => _setAccountFilter('all'),
      enableSearch: items.length > 6,
      searchHintText: 'Search accounts...',
      useFinanceTheme: true,
    );
    if (!mounted || picked == null) return;
    _setAccountFilter(picked);
  }

  Future<void> _pickDateFilter(BuildContext context) async {
    const items = <DaywellOptionItem<String>>[
      DaywellOptionItem<String>(value: 'all', title: 'Any Date'),
      DaywellOptionItem<String>(value: 'today', title: 'Today'),
      DaywellOptionItem<String>(value: 'yesterday', title: 'Yesterday'),
      DaywellOptionItem<String>(value: 'this_week', title: 'Last 7 Days'),
      DaywellOptionItem<String>(value: 'this_month', title: 'This Month'),
      DaywellOptionItem<String>(value: 'custom', title: 'Custom Range...'),
    ];
    final picked = await showDaywellOptionPicker<String>(
      context: context,
      title: 'Filter by Date',
      options: items,
      selectedValue: _activeDatePresetFilter,
      allowClear: _activeDatePresetFilter != 'all',
      clearLabel: 'Any Date',
      onCleared: () => _setDatePresetFilter('all'),
      enableSearch: false,
      useFinanceTheme: true,
    );
    if (!context.mounted || picked == null) return;
    if (picked == 'custom') {
      final today = CalendarDate.today();
      final start = await FinanceUiFormatters.pickCalendarDate(
        context,
        initialDate: _activeCustomStartDate ?? today.addDays(-30),
      );
      if (start == null || !context.mounted) return;
      final end = await FinanceUiFormatters.pickCalendarDate(
        context,
        initialDate: _activeCustomEndDate ?? today,
        firstDate: start,
      );
      if (end == null) return;
      _setCustomDateRange(start, end);
    } else {
      _setDatePresetFilter(picked);
    }
  }

  Widget _buildRecordFab(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final colorScheme = Theme.of(context).colorScheme;

    return FloatingActionButton(
      key: FinanceTransactionsTab.recordFabKey,
      heroTag: 'finance_transactions_record_fab',
      tooltip: 'Record transaction',
      backgroundColor: semantic.tint,
      foregroundColor: colorScheme.onPrimary,
      elevation: metrics.elevationMedium,
      focusElevation: metrics.elevationMedium,
      hoverElevation: metrics.elevationMedium,
      highlightElevation: metrics.elevationLow,
      shape: const CircleBorder(),
      onPressed: () => unawaited(_openRecordTypePicker(context)),
      child: const Icon(
        DaywellIcons.add,
        size: DaywellIconSize.lg,
      ),
    );
  }

  Future<void> _openRecordTypePicker(BuildContext context) async {
    if (_isRecordPickerOpen || !mounted) return;
    _closeDailyReviewPopover();
    _isRecordPickerOpen = true;
    final FinanceComposerMode? selectedMode;
    try {
      selectedMode = await showDaywellActionSheet<FinanceComposerMode>(
        context: context,
        title: 'Record Transaction',
        cancelLabel: 'Cancel',
        isDismissible: true,
        useFinanceTheme: true,
        actions: const <DaywellMenuAction<FinanceComposerMode>>[
          DaywellMenuAction<FinanceComposerMode>(
            value: FinanceComposerMode.expense,
            label: 'Expense',
            icon: DaywellIcons.removeCircle,
          ),
          DaywellMenuAction<FinanceComposerMode>(
            value: FinanceComposerMode.income,
            label: 'Income',
            icon: DaywellIcons.addCircle,
          ),
          DaywellMenuAction<FinanceComposerMode>(
            value: FinanceComposerMode.transfer,
            label: 'Transfer',
            icon: DaywellIcons.transfer,
          ),
          DaywellMenuAction<FinanceComposerMode>(
            value: FinanceComposerMode.split,
            label: 'Split Expense',
            icon: DaywellIcons.split,
          ),
          DaywellMenuAction<FinanceComposerMode>(
            value: FinanceComposerMode.lend,
            label: 'Lend',
            icon: DaywellIcons.arrowUp,
          ),
          DaywellMenuAction<FinanceComposerMode>(
            value: FinanceComposerMode.borrow,
            label: 'Borrow',
            icon: DaywellIcons.arrowDown,
          ),
          DaywellMenuAction<FinanceComposerMode>(
            value: FinanceComposerMode.collectRepayment,
            label: 'Collect Repayment',
            icon: DaywellIcons.handshake,
          ),
          DaywellMenuAction<FinanceComposerMode>(
            value: FinanceComposerMode.payBackDebt,
            label: 'Pay Back Debt',
            icon: DaywellIcons.arrowUp,
          ),
        ],
      );
    } finally {
      _isRecordPickerOpen = false;
    }

    if (!context.mounted || selectedMode == null) return;
    await FinanceComposerSheet.show(
      context,
      controller: widget.controller,
      initialMode: selectedMode,
    );
  }

  Widget _buildTransactionsBody(
    BuildContext context, {
    required List<_TransactionFeedEntry> filtered,
    required List<_TransactionFeedEntry> legacyFiltered,
    required List<_TransactionFeedEntry> visibleEntries,
    required int visibleCount,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final isAllMode = widget.viewMode == FinanceTransactionsViewMode.all;
    final isLegacyMode =
        widget.viewMode == FinanceTransactionsViewMode.legacyOnly;
    final hasActiveFilters = _isAnyActiveFilter || (isAllMode && _showVoided);
    final hasLegacySection = !isLegacyMode && legacyFiltered.isNotEmpty;

    final bottomClearance = (isAllMode
            ? metrics.spacingMd + 56.0 + metrics.spacingLg
            : metrics.spacingXl) +
        MediaQuery.paddingOf(context).bottom;
    final listPadding = EdgeInsets.fromLTRB(
      metrics.screenMarginHorizontal,
      metrics.spacingCompact,
      metrics.screenMarginHorizontal,
      bottomClearance,
    );

    if (visibleEntries.isEmpty && !hasLegacySection) {
      final emptyState = switch (widget.viewMode) {
        FinanceTransactionsViewMode.all => DaywellEmptyState.finance(
            icon: DaywellIcons.receipt,
            message: hasActiveFilters
                ? 'No ledger entries match these filters'
                : 'No ledger entries recorded yet',
            subtitle:
                'Use the + button to record expenses, income, transfers, splits, or loans.',
            actionLabel: hasActiveFilters ? 'Clear Filters' : null,
            onActionPressed: hasActiveFilters ? _clearFilters : null,
          ),
        FinanceTransactionsViewMode.voidedOnly => DaywellEmptyState.finance(
            icon: DaywellIcons.voided,
            message: hasActiveFilters
                ? 'No voided entries match these filters'
                : 'No voided entries recorded',
            subtitle:
                'Voided ledger entries remain preserved here for audit history.',
            actionLabel: hasActiveFilters ? 'Clear Filters' : null,
            onActionPressed: hasActiveFilters ? _clearFilters : null,
          ),
        FinanceTransactionsViewMode.legacyOnly => DaywellEmptyState.finance(
            icon: DaywellIcons.archive,
            message: hasActiveFilters
                ? 'No legacy non-ETB entries match these filters'
                : 'No legacy non-ETB entries archived',
            subtitle:
                'Historical non-ETB or unclassified entries excluded from ETB totals appear here as read-only.',
            actionLabel: hasActiveFilters ? 'Clear Filters' : null,
            onActionPressed: hasActiveFilters ? _clearFilters : null,
          ),
      };

      return NotificationListener<ScrollNotification>(
        onNotification: _handleScrollNotification,
        child: ListView(
          controller: _scrollCtrl,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: listPadding,
          children: [emptyState],
        ),
      );
    }

    final dateGroups = _buildDateGroups(visibleEntries);
    final entryById = <String, JournalEntryModel>{
      for (final entry in widget.controller.state.journalEntries)
        entry.id: entry,
    };

    final hasMoreButton = filtered.length > visibleCount;
    return NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: SlidableAutoCloseBehavior(
        child: ListView(
          controller: _scrollCtrl,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: listPadding,
          children: [
            if (visibleEntries.isEmpty)
              DaywellCard.finance(
                padding: EdgeInsets.all(metrics.spacingMd),
                child: Center(
                  child: Text(
                    hasActiveFilters
                        ? (isAllMode
                            ? 'No matching ETB ledger entries.'
                            : 'No matching voided ETB ledger entries.')
                        : (isAllMode
                            ? 'No ETB ledger entries recorded yet.'
                            : 'No voided ETB ledger entries.'),
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ),
                  ),
                ),
              )
            else ...[
              for (final group in dateGroups)
                _buildDateGroupSection(
                  context,
                  group: group,
                  entryById: entryById,
                  enableSwipeActions: !isLegacyMode,
                ),
              if (hasMoreButton)
                Padding(
                  padding: EdgeInsets.only(top: metrics.spacingXs),
                  child: Center(
                    child: DaywellButton.finance(
                      label:
                          'Load More (${filtered.length - visibleCount} remaining)',
                      variant: DaywellFinanceButtonVariant.tinted,
                      size: DaywellFinanceButtonSize.medium,
                      onPressed: () => _setTxDisplayLimit(visibleCount + 25),
                    ),
                  ),
                ),
            ],
            if (hasLegacySection) ...[
              SizedBox(height: metrics.spacingCompact),
              _buildLegacyEntriesCard(
                context,
                legacyEntries: legacyFiltered,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDateGroupSection(
    BuildContext context, {
    required _LedgerDateGroup group,
    Map<String, JournalEntryModel> entryById =
        const <String, JournalEntryModel>{},
    bool enableSwipeActions = true,
  }) {
    final metrics = context.daywellMetrics;
    final groupTitle = group.parsedDate != null
        ? SharedDateFormatter.formatDual(group.parsedDate!, useAmharic: false)
        : group.fallbackLabel;
    return DaywellGroupedSection.finance(
      title: groupTitle,
      margin: EdgeInsets.only(bottom: metrics.spacingCompact),
      showSeparators: true,
      separatorIndent: DaywellGroupedSection.leadingIconSeparatorIndent(
        context,
        leadingWidth: 36.0,
      ),
      children: [
        for (final entry in group.entries)
          if (entry.isManualPortion)
            _buildManualSplitPortionRow(
              context,
              item: entry.portion!,
              parentVm: entry.parentVm!,
            )
          else
            _buildTransactionRow(
              context,
              vm: entry.vm!,
              entry: entryById[entry.vm!.entryId],
              enableSwipeActions: enableSwipeActions,
            ),
      ],
    );
  }

  Widget _buildLegacyEntriesCard(
    BuildContext context, {
    required List<_TransactionFeedEntry> legacyEntries,
  }) {
    final dateGroups = _buildDateGroups(legacyEntries);

    return FinanceCollapsibleCard(
      title: 'Legacy Non-ETB Entries (${legacyEntries.length}) · Read-Only',
      subtitle: 'Excluded from ETB totals',
      leadingIcon: DaywellIcons.archive,
      isExpanded: _showLegacyEntries,
      onToggle: () => setState(() => _showLegacyEntries = !_showLegacyEntries),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final group in dateGroups)
            _buildDateGroupSection(
              context,
              group: group,
              enableSwipeActions: false,
            ),
        ],
      ),
    );
  }

  Widget _buildTransactionRow(
    BuildContext context, {
    required UnifiedTransactionViewModel vm,
    JournalEntryModel? entry,
    bool enableSwipeActions = true,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final bool isInactive = vm.isVoided || vm.isSuperseded;
    final amountDisplay = _formatRowDisplayAmount(vm);
    final amountColor = _amountColor(semantic, vm);
    final metadataText = _buildRowMetadataText(vm);

    final dateObj = _parseLedgerCalendarDate(vm.occurrenceDate);
    final dateText = dateObj != null
        ? SharedDateFormatter.formatDual(dateObj, useAmharic: false)
        : vm.occurrenceDate;

    final Color iconAccent = isInactive ? semantic.labelTertiary : amountColor;
    final Color titleColor =
        isInactive ? semantic.labelTertiary : semantic.labelPrimary;
    final TextDecoration? strikeDecoration =
        isInactive ? TextDecoration.lineThrough : null;

    final Widget titleWidget = Text(
      vm.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: DaywellTypography.semanticBody(color: titleColor).copyWith(
        fontWeight: FontWeight.w600,
        decoration: strikeDecoration,
      ),
    );

    final String? currencyReviewWarning = (!vm.isVoided &&
            vm.status == UnifiedTransactionStatus.needsCurrencyReview &&
            vm.currencyStatusReason != null)
        ? vm.currencyStatusReason!
        : null;

    final Widget subtitleWidget = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          metadataText,
          maxLines: textScale >= 1.5 ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: DaywellTypography.footnote(
            color: semantic.labelSecondary,
          ),
        ),
        if (currencyReviewWarning != null) ...[
          SizedBox(height: metrics.spacingXxs),
          Text(
            currencyReviewWarning,
            style: DaywellTypography.caption1(color: semantic.warning),
          ),
        ],
      ],
    );

    final Widget trailingWidget = FinanceAmountText(
      text: amountDisplay,
      color: amountColor,
      isProminent: true,
      strikethrough: isInactive,
      textAlign: TextAlign.end,
    );

    final String semanticLabel = (vm.feeCents > 0 &&
            !vm.isMixedCurrency &&
            vm.principalCents > 0 &&
            vm.transactionType != UnifiedTransactionType.thirdPartyPaidExpense)
        ? '${vm.title}, ${vm.typeLabel}, principal ${_formatVmCents(vm, vm.principalCents)}, fee ${_formatVmCents(vm, vm.feeCents)}, total ${_formatVmCents(vm, vm.totalOutflowCents)}, $metadataText, $dateText'
        : '${vm.title}, ${vm.typeLabel}, $amountDisplay, $metadataText, $dateText';

    Widget buildRow(BuildContext rowContext) {
      return DaywellListRow(
        leading: _TransactionLeadingBadge(
          icon: _resolveLedgerRowIcon(vm),
          accentColor: iconAccent,
        ),
        titleWidget: titleWidget,
        subtitleWidget: subtitleWidget,
        trailing: trailingWidget,
        trailingSpacing: metrics.spacingCompact,
        showChevron: false,
        semanticLabel: semanticLabel,
        onTap: () {
          Slidable.of(rowContext)?.close();
          unawaited(_openEntryDetail(vm.entryId));
        },
        onLongPress: () {
          Slidable.of(rowContext)?.close();
          unawaited(
            FinanceTransactionDetailSheet.showContextActions(
              context,
              controller: widget.controller,
              vm: vm,
              onViewDetails: () => unawaited(_openEntryDetail(vm.entryId)),
              onOpenSmsDrafts: widget.onOpenSmsDrafts,
              onInspectSmsDraft: widget.onInspectSmsDraft,
              onOpenPeopleBalances: widget.onOpenPeopleBalances,
            ),
          );
        },
        customSemanticsActions: {
          const CustomSemanticsAction(label: 'More actions'): () {
            Slidable.of(rowContext)?.close();
            unawaited(
              FinanceTransactionDetailSheet.showContextActions(
                context,
                controller: widget.controller,
                vm: vm,
                onViewDetails: () => unawaited(_openEntryDetail(vm.entryId)),
                onOpenSmsDrafts: widget.onOpenSmsDrafts,
                onInspectSmsDraft: widget.onInspectSmsDraft,
                onOpenPeopleBalances: widget.onOpenPeopleBalances,
              ),
            );
          },
        },
      );
    }

    if (!enableSwipeActions || entry == null || (!vm.canEdit && !vm.canVoid)) {
      return buildRow(context);
    }

    final colorScheme = Theme.of(context).colorScheme;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final Widget motion =
        disableAnimations ? const BehindMotion() : const DrawerMotion();

    return Slidable(
      key: FinanceTransactionsTab.swipeableRowKey(vm.entryId),
      groupTag: _kLedgerSwipeGroupTag,
      closeOnScroll: true,
      useTextDirection: true,
      startActionPane: vm.canEdit
          ? ActionPane(
              motion: motion,
              extentRatio: 0.28,
              openThreshold: 0.35,
              closeThreshold: 0.25,
              dragDismissible: false,
              children: [
                _buildSwipeAction(
                  context,
                  key: FinanceTransactionsTab.swipeEditActionKey(vm.entryId),
                  icon: DaywellIcons.edit,
                  label: 'Edit',
                  semanticLabel: 'Edit ${vm.title}',
                  backgroundColor: colorScheme.primaryContainer,
                  foregroundColor: semantic.tint,
                  onPressed: () => unawaited(
                    _handleSwipeEdit(vm: vm, entry: entry),
                  ),
                ),
              ],
            )
          : null,
      endActionPane: vm.canVoid
          ? ActionPane(
              motion: motion,
              extentRatio: 0.28,
              openThreshold: 0.35,
              closeThreshold: 0.25,
              dragDismissible: false,
              children: [
                _buildSwipeAction(
                  context,
                  key: FinanceTransactionsTab.swipeVoidActionKey(vm.entryId),
                  icon: DaywellIcons.voided,
                  label: 'Void',
                  semanticLabel: 'Void ${vm.title}',
                  backgroundColor: semantic.errorContainer,
                  foregroundColor: semantic.onErrorContainer,
                  onPressed: () => unawaited(
                    _handleSwipeVoid(vm: vm, entry: entry),
                  ),
                ),
              ],
            )
          : null,
      child: Builder(
        builder: (rowContext) => buildRow(rowContext),
      ),
    );
  }

  Widget _buildSwipeAction(
    BuildContext context, {
    required Key key,
    required IconData icon,
    required String label,
    required String semanticLabel,
    required Color backgroundColor,
    required Color foregroundColor,
    required VoidCallback onPressed,
  }) {
    final metrics = context.daywellMetrics;
    return CustomSlidableAction(
      key: key,
      backgroundColor: backgroundColor,
      foregroundColor: foregroundColor,
      autoClose: true,
      padding: EdgeInsets.symmetric(horizontal: metrics.spacingXs),
      onPressed: (_) => onPressed(),
      child: Semantics(
        button: true,
        label: semanticLabel,
        excludeSemantics: true,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: DaywellIconSize.md, color: foregroundColor),
              SizedBox(height: metrics.spacingXxs),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DaywellTypography.caption1(color: foregroundColor)
                    .copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleSwipeEdit({
    required UnifiedTransactionViewModel vm,
    required JournalEntryModel entry,
  }) async {
    if (_isSwipeActionInFlight || !mounted || !vm.canEdit) return;
    _isSwipeActionInFlight = true;
    try {
      await FinanceComposerSheet.show(
        context,
        controller: widget.controller,
        editingEntry: entry,
      );
    } finally {
      _isSwipeActionInFlight = false;
    }
  }

  Future<void> _handleSwipeVoid({
    required UnifiedTransactionViewModel vm,
    required JournalEntryModel entry,
  }) async {
    if (_isSwipeActionInFlight || !mounted || !vm.canVoid) return;
    _isSwipeActionInFlight = true;
    try {
      await FinanceTransactionDetailSheet.confirmVoidEntry(
        context,
        controller: widget.controller,
        entry: entry,
      );
    } finally {
      _isSwipeActionInFlight = false;
    }
  }

  Widget _buildManualSplitPortionRow(
    BuildContext context, {
    required UnifiedManualSplitPortionFeedItem item,
    required UnifiedTransactionViewModel parentVm,
  }) {
    final semantic = context.daywellColors;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final bool isInactive = item.isVoided || item.isSuperseded;
    final amountDisplay = '-${_formatVmCents(parentVm, item.amountCents)}';
    final amountColor = isInactive ? semantic.labelTertiary : semantic.expense;
    final metadataText = _buildManualSplitMetadataText(item, parentVm);

    final dateObj = _parseLedgerCalendarDate(item.occurrenceDate);
    final dateText = dateObj != null
        ? SharedDateFormatter.formatDual(dateObj, useAmharic: false)
        : item.occurrenceDate;

    final iconData =
        item.allocationKind == UnifiedManualSplitAllocationKind.receivable
            ? DaywellIcons.people
            : DaywellIcons.split;

    return DaywellListRow(
      leading: _TransactionLeadingBadge(
        icon: isInactive ? DaywellIcons.voided : iconData,
        accentColor: amountColor,
      ),
      titleWidget: Text(
        item.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: DaywellTypography.semanticBody(
          color: isInactive ? semantic.labelTertiary : semantic.labelPrimary,
        ).copyWith(
          fontWeight: FontWeight.w600,
          decoration: isInactive ? TextDecoration.lineThrough : null,
        ),
      ),
      subtitleWidget: Text(
        metadataText,
        maxLines: textScale >= 1.5 ? 2 : 1,
        overflow: TextOverflow.ellipsis,
        style: DaywellTypography.footnote(
          color: semantic.labelSecondary,
        ),
      ),
      trailing: FinanceAmountText(
        text: amountDisplay,
        color: amountColor,
        isProminent: true,
        strikethrough: isInactive,
        textAlign: TextAlign.end,
      ),
      trailingSpacing: context.daywellMetrics.spacingCompact,
      showChevron: false,
      semanticLabel:
          '${item.title}, ${item.typeLabel}, $amountDisplay, $metadataText, $dateText',
      onTap: () => unawaited(
        _openEntryDetail(
          item.parentEntryId,
          manualPortionIndex: item.portionIndex,
        ),
      ),
    );
  }

  IconData _resolveLedgerRowIcon(UnifiedTransactionViewModel vm) {
    if (vm.isVoided || vm.isSuperseded) return DaywellIcons.voided;
    if (vm.isRefundEntry) return DaywellIcons.undo;
    if (vm.transactionType == UnifiedTransactionType.transfer ||
        vm.transactionType == UnifiedTransactionType.smsSplitTransfer) {
      return DaywellIcons.transfer;
    }
    if (vm.isSplitPortion || vm.isManualSplit) return DaywellIcons.split;
    if (vm.transactionType == UnifiedTransactionType.thirdPartyPaidExpense) {
      return DaywellIcons.people;
    }
    if (vm.transactionType == UnifiedTransactionType.receivableSettledExpense) {
      return DaywellIcons.receipt;
    }
    if (vm.rawEntryType == EntryType.debtIssuance || vm.isSettlement) {
      return DaywellIcons.people;
    }
    if (vm.rawEntryType == EntryType.writeOff) return DaywellIcons.warning;
    if (vm.transactionType == UnifiedTransactionType.openingBalance ||
        vm.transactionType == UnifiedTransactionType.openingDebt) {
      return DaywellIcons.bank;
    }
    return switch (vm.displayDirection) {
      UnifiedFinancialDirection.inflow => DaywellIcons.incomeArrow,
      UnifiedFinancialDirection.outflow => DaywellIcons.expenseArrow,
      UnifiedFinancialDirection.internalTransfer => DaywellIcons.transfer,
      UnifiedFinancialDirection.nonCash => DaywellIcons.receipt,
    };
  }

  List<_TransactionFeedEntry> _filterFeedEntries({
    required List<_TransactionFeedEntry> feedEntries,
    required Map<String, List<PostingModel>> postingsByEntry,
  }) {
    final today = CalendarDate.today();
    final query = _activeSearchQuery.trim().toLowerCase();
    final activeAccFilter = _activeAccountFilter;
    final activeType = _activeTypeFilter;

    final list = feedEntries.where((entry) {
      switch (widget.viewMode) {
        case FinanceTransactionsViewMode.all:
          if (!_showVoided && entry.isVoided) return false;
        case FinanceTransactionsViewMode.voidedOnly:
          if (!entry.isVoided) return false;
        case FinanceTransactionsViewMode.legacyOnly:
          break;
      }

      if (entry.isManualPortion) {
        final item = entry.portion!;
        final parentVm = entry.parentVm!;

        if (activeAccFilter != 'all') {
          final ps =
              postingsByEntry[item.parentEntryId] ?? const <PostingModel>[];
          final hasAccount = item.primaryAccountId == activeAccFilter ||
              parentVm.involvedAccounts.any((a) => a.id == activeAccFilter) ||
              ps.any((p) => p.accountId == activeAccFilter);
          if (!hasAccount) return false;
        }

        if (!_matchesPortionTypeFilter(item, activeType)) {
          return false;
        }

        final entryDate = entry.parsedDate;
        if (entryDate != null && !_matchesDateFilter(entryDate, today)) {
          return false;
        }

        if (query.isNotEmpty) {
          final matchesQuery =
              UnifiedTransactionPresenter.matchesManualSplitPortionQuery(
            item,
            query,
          );
          final matchesParentAccount = parentVm.involvedAccounts.any(
            (a) => !a.isSystem && a.name.toLowerCase().contains(query),
          );
          if (!matchesQuery && !matchesParentAccount) return false;
        }
        return true;
      }

      final vm = entry.vm!;
      if (activeAccFilter != 'all') {
        final ps = postingsByEntry[vm.entryId] ?? const <PostingModel>[];
        final hasAccount =
            vm.involvedAccounts.any((a) => a.id == activeAccFilter) ||
                ps.any((p) => p.accountId == activeAccFilter);
        if (!hasAccount) return false;
      }

      if (!_matchesTypeFilter(vm, activeType)) {
        return false;
      }

      final entryDate = entry.parsedDate;
      if (entryDate != null && !_matchesDateFilter(entryDate, today)) {
        return false;
      }

      if (query.isNotEmpty) {
        final haystackParts = <String>[
          vm.title,
          vm.description,
          if (vm.legacyNote != null) vm.legacyNote!,
          vm.typeLabel,
          if (vm.accountsDisplayLabel != null) vm.accountsDisplayLabel!,
          for (final a in vm.involvedAccounts)
            if (!a.isSystem) a.name,
          if (vm.categoryName != null) vm.categoryName!,
          if (vm.counterpartyName != null) vm.counterpartyName!,
          if (vm.commitmentTitle != null) vm.commitmentTitle!,
          if (vm.smsContext?.providerDisplayName != null)
            vm.smsContext!.providerDisplayName,
          if (vm.smsContext?.transactionReference != null)
            vm.smsContext!.transactionReference!,
        ];
        final haystack = haystackParts.join(' ').toLowerCase();
        if (!haystack.contains(query)) return false;
      }
      return true;
    }).toList();

    list.sort(_compareFeedEntries);
    return list;
  }

  bool _matchesPortionTypeFilter(
    UnifiedManualSplitPortionFeedItem item,
    String filter,
  ) {
    if (filter == 'all') return true;
    if (filter == 'split') return true;
    if (filter == 'expense') {
      return item.allocationKind ==
          UnifiedManualSplitAllocationKind.personalExpense;
    }
    if (filter == 'debt') {
      return item.allocationKind == UnifiedManualSplitAllocationKind.receivable;
    }
    return false;
  }

  bool _matchesTypeFilter(
    UnifiedTransactionViewModel vm,
    String filter,
  ) {
    if (filter == 'all') return true;
    if (filter == 'transfer') {
      return vm.transactionType == UnifiedTransactionType.transfer ||
          vm.transactionType == UnifiedTransactionType.smsSplitTransfer;
    }
    if (filter == 'split') {
      return vm.isManualSplit || vm.isSplitPortion;
    }
    if (filter == 'debt') {
      return vm.rawEntryType == EntryType.debtIssuance;
    }
    if (filter == 'settlement') {
      return vm.isSettlement;
    }
    if (filter == 'income') {
      return vm.transactionType == UnifiedTransactionType.income ||
          vm.transactionType == UnifiedTransactionType.expenseRefund ||
          vm.transactionType == UnifiedTransactionType.commitmentReceipt ||
          (vm.rawEntryType == EntryType.adjustment &&
              vm.direction == UnifiedFinancialDirection.inflow);
    }
    if (filter == 'expense') {
      return vm.transactionType == UnifiedTransactionType.expense ||
          vm.transactionType == UnifiedTransactionType.manualSplitExpense ||
          vm.transactionType == UnifiedTransactionType.smsSplitExpense ||
          vm.transactionType == UnifiedTransactionType.commitmentPayment ||
          vm.transactionType == UnifiedTransactionType.thirdPartyPaidExpense ||
          vm.transactionType ==
              UnifiedTransactionType.receivableSettledExpense ||
          (vm.rawEntryType == EntryType.adjustment &&
              vm.direction == UnifiedFinancialDirection.outflow);
    }
    return true;
  }

  bool _matchesDateFilter(
    CalendarDate date,
    CalendarDate today,
  ) {
    switch (_activeDatePresetFilter) {
      case 'today':
        return date == today;
      case 'yesterday':
        return date == today.addDays(-1);
      case 'this_week':
        return date.jdn >= today.addDays(-6).jdn && date.jdn <= today.jdn;
      case 'this_month':
        return date.year == today.year && date.month == today.month;
      case 'custom':
        final start = _activeCustomStartDate;
        final end = _activeCustomEndDate;
        if (start != null && date.jdn < start.jdn) return false;
        if (end != null && date.jdn > end.jdn) return false;
        return true;
      default:
        return true;
    }
  }

  String _buildRowMetadataText(UnifiedTransactionViewModel vm) {
    final String? contextLabel = switch (vm.transactionType) {
      UnifiedTransactionType.transfer ||
      UnifiedTransactionType.smsSplitTransfer =>
        (vm.accountsDisplayLabel?.contains('→') ?? false) ? null : 'Transfer',
      UnifiedTransactionType.lend => 'Lent',
      UnifiedTransactionType.borrow => 'Borrowed',
      UnifiedTransactionType.thirdPartyPaidExpense => 'Paid by other',
      UnifiedTransactionType.receivableSettledExpense =>
        'Offset from receivable',
      UnifiedTransactionType.cashSettlement ||
      UnifiedTransactionType.nonCashSettlement =>
        vm.typeLabel,
      UnifiedTransactionType.debtWriteOff => 'Write-Off',
      UnifiedTransactionType.openingBalance ||
      UnifiedTransactionType.openingDebt ||
      UnifiedTransactionType.adjustment =>
        vm.typeLabel,
      _ => null,
    };

    final String? splitTag = vm.splitGroup != null
        ? '${vm.splitGroup!.kind == UnifiedSplitGroupKind.smsSplit ? 'SMS Split' : 'Manual Split'} (${vm.splitGroup!.portionIndex + 1}/${vm.splitGroup!.totalPortions})'
        : null;

    final String? statusTag = vm.isSuperseded
        ? 'Superseded'
        : (vm.isVoided
            ? 'Voided'
            : (vm.status == UnifiedTransactionStatus.legacyNonEtb
                ? 'Legacy (${vm.currencyCode ?? 'Non-ETB'})'
                : (vm.status == UnifiedTransactionStatus.needsCurrencyReview
                    ? 'Legacy · Unclassified'
                    : null)));

    final String? refundTag = vm.isRefundEntry
        ? 'Refund'
        : (vm.isFullyRefunded
            ? 'Refunded'
            : (vm.isPartiallyRefunded ? 'Partial Refund' : null));

    final String? feeContextTag = (vm.feeCents > 0 &&
            !vm.isMixedCurrency &&
            (vm.transactionType == UnifiedTransactionType.lend ||
                vm.transactionType ==
                    UnifiedTransactionType.smsSplitReceivable ||
                vm.transactionType == UnifiedTransactionType.borrow ||
                vm.transactionType == UnifiedTransactionType.cashSettlement))
        ? 'Your bank fee'
        : null;

    final rawParts = <String>[
      if (vm.categoryName != null) vm.categoryName!,
      if (vm.accountsDisplayLabel != null) vm.accountsDisplayLabel!,
      if (vm.counterpartyName != null)
        vm.counterpartyName!
      else if (vm.isUnassignedReceivable)
        'Unassigned person',
      if (contextLabel != null) contextLabel,
      if (splitTag != null) splitTag,
      if (statusTag != null) statusTag,
      if (refundTag != null) refundTag,
      if (feeContextTag != null) feeContextTag,
    ];

    final deduped = _dedupeMetadataParts(rawParts, title: vm.title);
    return deduped.isEmpty ? vm.typeLabel : deduped.join(' · ');
  }

  String _buildManualSplitMetadataText(
    UnifiedManualSplitPortionFeedItem item,
    UnifiedTransactionViewModel parentVm,
  ) {
    final String? statusTag = item.isSuperseded
        ? 'Superseded'
        : (item.isVoided
            ? 'Voided'
            : (parentVm.status == UnifiedTransactionStatus.legacyNonEtb
                ? 'Legacy (${parentVm.currencyCode ?? 'Non-ETB'})'
                : (parentVm.status ==
                        UnifiedTransactionStatus.needsCurrencyReview
                    ? 'Legacy · Unclassified'
                    : null)));

    final rawParts = <String>[
      if (item.categoryName != null) item.categoryName!,
      if (item.primaryAccountName != null) item.primaryAccountName!,
      if (item.counterpartyName != null) item.counterpartyName!,
      if (item.allocationKind == UnifiedManualSplitAllocationKind.receivable)
        'Receivable',
      item.splitBadgeLabel,
      if (statusTag != null) statusTag,
      if (item.parentFeeCents > 0 && !parentVm.isMixedCurrency)
        'Your parent fee ${_formatVmCents(parentVm, item.parentFeeCents)}',
    ];

    final deduped = _dedupeMetadataParts(rawParts, title: item.title);
    return deduped.isEmpty ? item.typeLabel : deduped.join(' · ');
  }

  List<String> _dedupeMetadataParts(
    List<String> parts, {
    required String title,
  }) {
    final seen = <String>{title.trim().toLowerCase()};
    final result = <String>[];
    for (final part in parts) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      final key = trimmed.toLowerCase();
      if (seen.add(key)) {
        result.add(trimmed);
      }
    }
    return result;
  }

  List<_LedgerDateGroup> _buildDateGroups(
    List<_TransactionFeedEntry> entries,
  ) {
    final groups = <_LedgerDateGroup>[];
    for (final entry in entries) {
      if (groups.isEmpty || !_isSameDateGroup(groups.last.anchor, entry)) {
        groups.add(
          _LedgerDateGroup(
            anchor: entry,
            parsedDate: entry.parsedDate,
            fallbackLabel: entry.occurrenceDate,
            entries: [entry],
          ),
        );
      } else {
        groups.last.entries.add(entry);
      }
    }
    return groups;
  }
}

final RegExp _ethiopianIsoDatePattern = RegExp(
  r'^(?:(?:EC|E\.C\.|ዓ\.ም\.?)\s*)?(\d{4}-\d{2}-\d{2})(?:\s*(?:EC|E\.C\.|ዓ\.ም\.?))?$',
  caseSensitive: false,
);

final RegExp _ethiopianNamedDatePattern = RegExp(
  r'^([^\s\d,]+)\s+(\d{1,2}),?\s+(\d{4})(?:\s*(?:EC|E\.C\.|ዓ\.ም\.?))?$',
  caseSensitive: false,
);

/// Parses canonical Gregorian `YYYY-MM-DD`, ISO-8601 timestamps (normalized to
/// `Africa/Addis_Ababa`, UTC+3), and explicit Ethiopian calendar strings via
/// existing shared date utilities. Returns `null` for unparseable dates so
/// callers fall back safely to lexical comparison.
CalendarDate? _parseLedgerCalendarDate(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;

  final sharedParsed =
      SharedDateFormatter.tryParseFlexibleToCalendarDate(trimmed);
  if (sharedParsed != null) return sharedParsed;

  final isoMatch = _ethiopianIsoDatePattern.firstMatch(trimmed);
  if (isoMatch != null) {
    final isoPart = isoMatch.group(1)!;
    final hasEraMarker = trimmed.length > isoPart.length;
    final monthPart = int.tryParse(isoPart.substring(5, 7));
    if (hasEraMarker || monthPart == 13) {
      try {
        return EthiopianDate.parse(isoPart).toCalendarDate();
      } on FormatException {
        return null;
      } on ArgumentError {
        return null;
      }
    }
  }

  final namedMatch = _ethiopianNamedDatePattern.firstMatch(trimmed);
  if (namedMatch != null) {
    final monthToken = namedMatch.group(1)!;
    final day = int.tryParse(namedMatch.group(2)!);
    final year = int.tryParse(namedMatch.group(3)!);
    if (day != null && year != null) {
      final monthTokenLower = monthToken.toLowerCase();
      var monthIndex = CalendarMetadata.ethiopianEnglishMonths
          .indexWhere((m) => m.toLowerCase() == monthTokenLower);
      if (monthIndex < 0) {
        monthIndex =
            CalendarMetadata.ethiopianAmharicMonths.indexOf(monthToken);
      }
      if (monthIndex >= 0) {
        try {
          return EthiopianDate(
            year: year,
            month: monthIndex + 1,
            day: day,
          ).toCalendarDate();
        } on FormatException {
          return null;
        } on ArgumentError {
          return null;
        }
      }
    }
  }

  return null;
}

bool _isSameDateGroup(_TransactionFeedEntry a, _TransactionFeedEntry b) {
  final aDate = a.parsedDate;
  final bDate = b.parsedDate;
  if (aDate != null && bDate != null) {
    return aDate.jdn == bDate.jdn;
  }
  return aDate == null &&
      bDate == null &&
      a.occurrenceDate.trim() == b.occurrenceDate.trim();
}

int _compareFeedEntries(_TransactionFeedEntry a, _TransactionFeedEntry b) {
  final aDate = a.parsedDate;
  final bDate = b.parsedDate;
  if (aDate != null && bDate != null) {
    final jdnCmp = bDate.jdn.compareTo(aDate.jdn);
    if (jdnCmp != 0) return jdnCmp;
  } else if (aDate != null) {
    return -1;
  } else if (bDate != null) {
    return 1;
  } else {
    final lexCmp = b.occurrenceDate.trim().compareTo(a.occurrenceDate.trim());
    if (lexCmp != 0) return lexCmp;
  }
  final createdCmp = b.createdAt.compareTo(a.createdAt);
  if (createdCmp != 0) return createdCmp;
  return a.portionOrder.compareTo(b.portionOrder);
}

class _LedgerDateGroup {
  final _TransactionFeedEntry anchor;
  final CalendarDate? parsedDate;
  final String fallbackLabel;
  final List<_TransactionFeedEntry> entries;

  _LedgerDateGroup({
    required this.anchor,
    required this.parsedDate,
    required this.fallbackLabel,
    required this.entries,
  });
}

class _TransactionLeadingBadge extends StatelessWidget {
  final IconData icon;
  final Color accentColor;

  const _TransactionLeadingBadge({
    required this.icon,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36.0,
      height: 36.0,
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.12),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Icon(
        icon,
        size: DaywellIconSize.compact,
        color: accentColor,
      ),
    );
  }
}

class _TransactionFeedEntry {
  final UnifiedTransactionViewModel? vm;
  final UnifiedManualSplitPortionFeedItem? portion;
  final UnifiedTransactionViewModel? parentVm;
  final CalendarDate? parsedDate;

  const _TransactionFeedEntry._({
    this.vm,
    this.portion,
    this.parentVm,
    required this.parsedDate,
  });

  factory _TransactionFeedEntry.ledger(UnifiedTransactionViewModel vm) =>
      _TransactionFeedEntry._(
        vm: vm,
        parsedDate: _parseLedgerCalendarDate(vm.occurrenceDate),
      );

  factory _TransactionFeedEntry.manualPortion({
    required UnifiedManualSplitPortionFeedItem item,
    required UnifiedTransactionViewModel parentVm,
  }) =>
      _TransactionFeedEntry._(
        portion: item,
        parentVm: parentVm,
        parsedDate: _parseLedgerCalendarDate(item.occurrenceDate),
      );

  bool get isManualPortion => portion != null && parentVm != null;
  bool get isEtb => isManualPortion ? portion!.isEtb : vm!.isEtb;
  bool get isVoided => isManualPortion ? portion!.isVoided : vm!.isVoided;
  String get occurrenceDate =>
      isManualPortion ? portion!.occurrenceDate : vm!.occurrenceDate;
  DateTime get createdAt =>
      isManualPortion ? portion!.createdAt : vm!.createdAt;
  int get portionOrder => isManualPortion ? portion!.portionIndex : -1;
}

class _FinanceFilterChip extends StatelessWidget {
  final String label;
  final IconData? leadingIcon;
  final bool isSelected;
  final bool showChevron;
  final double? maxLabelWidth;
  final String? semanticLabel;
  final VoidCallback onTap;

  const _FinanceFilterChip({
    super.key,
    required this.label,
    this.leadingIcon,
    required this.isSelected,
    this.showChevron = false,
    this.maxLabelWidth,
    this.semanticLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final Color backgroundColor = isSelected
        ? semantic.tint.withValues(alpha: isDark ? 0.22 : 0.14)
        : semantic.groupedSecondaryBackground;
    final Color borderColor = isSelected ? semantic.tint : semantic.separator;
    final Color foregroundColor =
        isSelected ? semantic.tint : semantic.labelPrimary;
    final BorderRadius radius = BorderRadius.circular(metrics.smallRadius + 6);

    final Widget labelText = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: DaywellTypography.footnote(color: foregroundColor).copyWith(
        fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );

    return Semantics(
      button: true,
      selected: isSelected,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
            child: Center(
              widthFactor: 1.0,
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: metrics.spacingCompact,
                  vertical: metrics.spacingXs,
                ),
                decoration: BoxDecoration(
                  color: backgroundColor,
                  borderRadius: radius,
                  border: Border.all(
                    color: borderColor,
                    width: isSelected ? 1.0 : DaywellHairline.of(context),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (leadingIcon != null) ...[
                      Icon(
                        leadingIcon,
                        size: DaywellIconSize.xs,
                        color: foregroundColor,
                      ),
                      SizedBox(width: metrics.spacingXxs),
                    ],
                    if (maxLabelWidth != null)
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: maxLabelWidth!),
                        child: labelText,
                      )
                    else
                      labelText,
                    if (showChevron) ...[
                      SizedBox(width: metrics.spacingXxs),
                      Icon(
                        DaywellIcons.expandMore,
                        size: DaywellIconSize.xs,
                        color: foregroundColor,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
