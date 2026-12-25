import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../../application/daily_rhythm/daily_rhythm_controller.dart';
import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../../../domain/finance/finance_contracts.dart';
import '../../../domain/finance/finance_reconciliation.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../widgets/daily_rhythm_workflow_widgets.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/finance/finance_transaction_detail_sheet.dart';
import '../../widgets/finance/sms_inbox_row.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_composer_sheet.dart';
import 'finance_formatters.dart';
import 'finance_sms_drafts_sheet.dart';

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
  final FinanceTransactionsViewMode viewMode;
  final bool isolateFilterState;
  final VoidCallback? onOpenSmsDrafts;
  final void Function(String draftId)? onInspectSmsDraft;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;
  final DateTime Function()? nowUtcProvider;

  const FinanceTransactionsTab({
    super.key,
    required this.controller,
    this.dailyRhythmController,
    this.requestedShowVoidedNonce,
    this.requestedInspectEntry,
    this.viewMode = FinanceTransactionsViewMode.all,
    this.isolateFilterState = false,
    this.onOpenSmsDrafts,
    this.onInspectSmsDraft,
    this.onOpenPeopleBalances,
    this.nowUtcProvider,
  });

  /// Stable test key for the expandable More Filters trigger.
  static const Key moreFiltersButtonKey =
      ValueKey<String>('tx_more_filters_btn');

  /// Stable test key for the Show Voided switch row.
  static const Key showVoidedSwitchKey =
      ValueKey<String>('tx_show_voided_switch');

  /// Stable test key for the collapsible search icon button.
  static const Key searchToggleButtonKey =
      ValueKey<String>('tx_search_toggle_btn');

  /// Stable test key for the collapsible search input field.
  static const Key searchFieldKey = ValueKey<String>('tx_search_field');

  /// Stable test key for the Transactions SMS Inbox icon button.
  static const Key smsInboxButtonKey = ValueKey<String>('tx_sms_inbox_btn');

  /// Stable test key for horizontal filter chips.
  static ValueKey<String> filterChipKey(String id) =>
      ValueKey<String>('tx_filter_chip_$id');

  /// Stable test key for quick recording shortcuts in Transactions.
  static ValueKey<String> quickActionKey(String id) =>
      ValueKey<String>('tx_quick_action_$id');

  @override
  State<FinanceTransactionsTab> createState() => _FinanceTransactionsTabState();
}

class _FinanceTransactionsTabState extends State<FinanceTransactionsTab>
    with WidgetsBindingObserver {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();
  bool _showVoided = false;
  bool _showLegacyEntries = false;
  bool _showPendingSmsReview = true;
  bool _isSearchOpen = false;
  bool _showMoreQuickActions = false;
  int? _lastHandledInspectNonce;
  bool _isDetailSheetOpen = false;

  DateTime _nowUtc() =>
      (widget.nowUtcProvider ?? EthiopiaClock.nowUtc)().toUtc();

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
  bool get _hasActiveSecondaryFilter =>
      _activeTypeFilter == 'split' ||
      _activeTypeFilter == 'debt' ||
      _activeTypeFilter == 'settlement' ||
      _activeAccountFilter != 'all' ||
      _activeDatePresetFilter != 'all';

  void _openSmsDrafts(BuildContext context) {
    if (widget.onOpenSmsDrafts != null) {
      widget.onOpenSmsDrafts!();
    } else {
      FinanceSmsDraftsSheet.openReviewScreen(
        context,
        controller: widget.controller,
        startInSingleDraftReview: false,
        onOpenPeopleBalances: widget.onOpenPeopleBalances,
      );
    }
  }

  void _inspectSmsDraft(BuildContext context, String draftId) {
    if (widget.onInspectSmsDraft != null) {
      widget.onInspectSmsDraft!(draftId);
    } else {
      FinanceSmsDraftsSheet.openReviewScreen(
        context,
        controller: widget.controller,
        initialInspectDraftId: draftId,
        startInSingleDraftReview: true,
        onOpenPeopleBalances: widget.onOpenPeopleBalances,
      );
    }
  }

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

  void _toggleSearch() {
    final nextOpen = !_isSearchOpen;
    setState(() {
      _isSearchOpen = nextOpen;
    });
    if (nextOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isSearchOpen) {
          _searchFocusNode.requestFocus();
        }
      });
    } else {
      _searchFocusNode.unfocus();
    }
  }

  void _closeAndClearSearch() {
    _searchFocusNode.unfocus();
    _searchCtrl.clear();
    _setSearchQuery('');
    setState(() {
      _isSearchOpen = false;
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _searchCtrl.text = _activeSearchQuery;
    _isSearchOpen = _activeSearchQuery.trim().isNotEmpty;
    if (widget.viewMode == FinanceTransactionsViewMode.all &&
        widget.requestedShowVoidedNonce != null) {
      _showVoided = true;
    }
    _maybeScheduleRequestedInspect();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      // Re-evaluate offline Ethiopia UTC+3 daily review schedule on foreground.
      setState(() {});
    }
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
    WidgetsBinding.instance.removeObserver(this);
    _searchCtrl.dispose();
    _searchFocusNode.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  String _formatVmCents(UnifiedTransactionViewModel vm, int cents) =>
      FinanceTransactionDetailSheet.formatVmCents(vm, cents);

  String _formatVmSignedAmount(UnifiedTransactionViewModel vm) =>
      FinanceTransactionDetailSheet.formatVmSignedAmount(vm);

  Color _amountColor(
    DaywellSemanticColors semantic,
    UnifiedTransactionViewModel vm,
  ) =>
      FinanceTransactionDetailSheet.amountColor(semantic, vm);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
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
    final pendingSmsDrafts = isAllMode
        ? state.smsDrafts
            .where((d) => d.status == SmsDraftStatus.needsReview)
            .toList(growable: false)
        : const <FinanceSmsDraftModel>[];
    final pendingSmsDraftVms = pendingSmsDrafts.isEmpty
        ? const <UnifiedSmsDraftViewModel>[]
        : UnifiedTransactionPresenter.presentSmsDrafts(
            drafts: pendingSmsDrafts,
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
    final primaryFiltered = isLegacyMode ? legacyFiltered : etbFiltered;
    final activeLimit = _activeTxDisplayLimit;
    final visibleCount = activeLimit < primaryFiltered.length
        ? activeLimit
        : primaryFiltered.length;
    final visibleEntries =
        primaryFiltered.take(visibleCount).toList(growable: false);
    final hasActiveFilters = _isAnyActiveFilter || (isAllMode && _showVoided);

    return ColoredBox(
      color: semantic.groupedBackground,
      child: Column(
        children: [
          _buildSearchAndFilterHeader(
            context,
            pendingSmsDraftCount: state.pendingSmsDraftCount,
            hasActiveFilters: hasActiveFilters,
            allCount: eligibleAllCount,
          ),
          Expanded(
            child: _buildTransactionsBody(
              context,
              pendingSmsDraftCount: state.pendingSmsDraftCount,
              pendingSmsDraftVms: pendingSmsDraftVms,
              filtered: primaryFiltered,
              legacyFiltered: legacyFiltered,
              visibleEntries: visibleEntries,
              visibleCount: visibleCount,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilterHeader(
    BuildContext context, {
    required int pendingSmsDraftCount,
    required bool hasActiveFilters,
    required int allCount,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final isAllMode = widget.viewMode == FinanceTransactionsViewMode.all;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final String headerTitle = switch (widget.viewMode) {
      FinanceTransactionsViewMode.all => 'Transactions',
      FinanceTransactionsViewMode.voidedOnly => 'Voided Entries',
      FinanceTransactionsViewMode.legacyOnly => 'Legacy Archive',
    };

    final bool hasSearchQuery = _activeSearchQuery.trim().isNotEmpty;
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

    final String accountChipLabel =
        _activeAccountFilter == 'all' ? 'Account' : _resolveSelectedAccountLabel(context);
    final String dateChipLabel =
        _activeDatePresetFilter == 'all' ? 'Date' : _resolveSelectedDateLabel(compact: true);
    final String allLabel = allCount > 0 ? 'All ($allCount)' : 'All';

    return DecoratedBox(
      decoration: BoxDecoration(color: semantic.groupedBackground),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              metrics.screenMarginHorizontal,
              metrics.spacingXs,
              metrics.spacingXs,
              0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      headerTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DaywellTypography.title3(
                        color: semantic.labelPrimary,
                      ).copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                DaywellIconButton(
                  key: FinanceTransactionsTab.searchToggleButtonKey,
                  icon: _isSearchOpen ? DaywellIcons.close : DaywellIcons.search,
                  tooltip: _isSearchOpen ? 'Close search' : 'Search transactions',
                  semanticLabel: _isSearchOpen
                      ? 'Close transaction search'
                      : (hasSearchQuery
                          ? 'Open search, active query'
                          : 'Search transactions'),
                  isSelected: _isSearchOpen || hasSearchQuery,
                  onPressed: _toggleSearch,
                ),
                DaywellIconButton(
                  key: FinanceTransactionsTab.smsInboxButtonKey,
                  icon: DaywellIcons.sms,
                  tooltip: pendingSmsDraftCount > 0
                      ? 'SMS Inbox ($pendingSmsDraftCount)'
                      : 'SMS Inbox',
                  isSelected: pendingSmsDraftCount > 0,
                  onPressed: () => _openSmsDrafts(context),
                ),
              ],
            ),
          ),
          AnimatedSize(
            duration: disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _isSearchOpen
                ? Padding(
                    padding: EdgeInsets.fromLTRB(
                      metrics.screenMarginHorizontal,
                      metrics.spacingXxs,
                      metrics.screenMarginHorizontal,
                      metrics.spacingXs,
                    ),
                    child: DaywellSearchField.finance(
                      key: FinanceTransactionsTab.searchFieldKey,
                      controller: _searchCtrl,
                      focusNode: _searchFocusNode,
                      hintText:
                          'Search description, person, category, or account...',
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
                : const SizedBox.shrink(),
          ),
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
                  semanticLabel:
                      allCount > 0 ? 'All transactions, $allCount entries' : 'All transactions',
                  onTap: () => _setTypeFilter('all'),
                ),
                SizedBox(width: metrics.spacingXs),
                _FinanceFilterChip(
                  key: FinanceTransactionsTab.filterChipKey('expense'),
                  label: 'Expense',
                  isSelected: _activeTypeFilter == 'expense',
                  onTap: () => _setTypeFilter('expense'),
                ),
                SizedBox(width: metrics.spacingXs),
                _FinanceFilterChip(
                  key: FinanceTransactionsTab.filterChipKey('income'),
                  label: 'Income',
                  isSelected: _activeTypeFilter == 'income',
                  onTap: () => _setTypeFilter('income'),
                ),
                SizedBox(width: metrics.spacingXs),
                _FinanceFilterChip(
                  key: FinanceTransactionsTab.filterChipKey('transfer'),
                  label: 'Transfer',
                  isSelected: _activeTypeFilter == 'transfer',
                  onTap: () => _setTypeFilter('transfer'),
                ),
                SizedBox(width: metrics.spacingXs),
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
                SizedBox(width: metrics.spacingXs),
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
                SizedBox(width: metrics.spacingXs),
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
                  SizedBox(width: metrics.spacingXs),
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
          ColoredBox(
            color: semantic.separator,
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

  Widget _buildQuickRecordSection(BuildContext context) {
    final metrics = context.daywellMetrics;
    final primaryActions = <_TxQuickActionSpec>[
      _TxQuickActionSpec(
        id: 'expense',
        label: 'Expense',
        icon: DaywellIcons.removeCircle,
        isPrimary: true,
        onTap: () => FinanceComposerSheet.show(
          context,
          controller: widget.controller,
          initialMode: FinanceComposerMode.expense,
        ),
      ),
      _TxQuickActionSpec(
        id: 'income',
        label: 'Income',
        icon: DaywellIcons.addCircle,
        isTinted: true,
        onTap: () => FinanceComposerSheet.show(
          context,
          controller: widget.controller,
          initialMode: FinanceComposerMode.income,
        ),
      ),
      _TxQuickActionSpec(
        id: 'transfer',
        label: 'Transfer',
        icon: DaywellIcons.transfer,
        onTap: () => FinanceComposerSheet.show(
          context,
          controller: widget.controller,
          initialMode: FinanceComposerMode.transfer,
        ),
      ),
      _TxQuickActionSpec(
        id: 'more',
        label: _showMoreQuickActions ? 'Less' : 'More',
        icon: _showMoreQuickActions
            ? DaywellIcons.expandLess
            : DaywellIcons.expandMore,
        isTinted: _showMoreQuickActions,
        tooltip: _showMoreQuickActions
            ? 'Show fewer recording options'
            : 'Show more recording options',
        onTap: () => setState(
          () => _showMoreQuickActions = !_showMoreQuickActions,
        ),
      ),
    ];

    final secondaryActions = <_TxQuickActionSpec>[
      _TxQuickActionSpec(
        id: 'split',
        label: 'Split Expense',
        icon: DaywellIcons.split,
        onTap: () => FinanceComposerSheet.show(
          context,
          controller: widget.controller,
          initialMode: FinanceComposerMode.split,
        ),
      ),
      _TxQuickActionSpec(
        id: 'lend',
        label: 'Lend',
        icon: DaywellIcons.arrowUp,
        onTap: () => FinanceComposerSheet.show(
          context,
          controller: widget.controller,
          initialMode: FinanceComposerMode.lend,
        ),
      ),
      _TxQuickActionSpec(
        id: 'borrow',
        label: 'Borrow',
        icon: DaywellIcons.arrowDown,
        onTap: () => FinanceComposerSheet.show(
          context,
          controller: widget.controller,
          initialMode: FinanceComposerMode.borrow,
        ),
      ),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildTxQuickActionsRow(context, actions: primaryActions),
        if (_showMoreQuickActions) ...[
          SizedBox(height: metrics.spacingSm),
          _buildTxQuickActionsRow(context, actions: secondaryActions),
        ],
      ],
    );
  }

  Widget _buildTxQuickActionsRow(
    BuildContext context, {
    required List<_TxQuickActionSpec> actions,
  }) {
    final metrics = context.daywellMetrics;
    final double textScale = MediaQuery.textScalerOf(context).scale(1.0);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool useWrap = constraints.maxWidth < 290.0 || textScale >= 1.5;

        if (useWrap) {
          return Wrap(
            spacing: metrics.spacingSm,
            runSpacing: metrics.spacingSm,
            alignment: WrapAlignment.spaceEvenly,
            children: [
              for (final action in actions)
                SizedBox(
                  width: ((constraints.maxWidth - metrics.spacingSm) / 2)
                      .clamp(84.0, 168.0),
                  child: _buildTxQuickActionTile(context, action),
                ),
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < actions.length; i++) ...[
              if (i > 0) SizedBox(width: metrics.spacingXs),
              Expanded(child: _buildTxQuickActionTile(context, actions[i])),
            ],
          ],
        );
      },
    );
  }

  Widget _buildTxQuickActionTile(
    BuildContext context,
    _TxQuickActionSpec action,
  ) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final Color circleBackground;
    final Color iconColor;
    if (action.isPrimary) {
      circleBackground = semantic.tint;
      iconColor = colorScheme.onPrimary;
    } else if (action.isTinted) {
      circleBackground = colorScheme.primaryContainer;
      iconColor = semantic.tint;
    } else {
      circleBackground =
          isDark ? semantic.fillSecondary : semantic.groupedElevatedBackground;
      iconColor = semantic.labelPrimary;
    }

    Widget tile = Semantics(
      button: true,
      label: action.tooltip ?? action.label,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: FinanceTransactionsTab.quickActionKey(action.id),
          borderRadius: BorderRadius.circular(metrics.cardRadius),
          onTap: action.onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: metrics.minTouchTarget,
              minHeight: metrics.minTouchTarget,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: metrics.spacingXxs,
                vertical: metrics.spacingXxs,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 40.0,
                    height: 40.0,
                    decoration: BoxDecoration(
                      color: circleBackground,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      action.icon,
                      size: DaywellIconSize.sm,
                      color: iconColor,
                    ),
                  ),
                  SizedBox(height: metrics.spacingXxs),
                  Text(
                    action.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: DaywellTypography.caption1(
                      color: action.isPrimary
                          ? semantic.labelPrimary
                          : semantic.labelSecondary,
                    ).copyWith(
                      fontWeight:
                          action.isPrimary ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (action.tooltip != null && action.tooltip!.isNotEmpty) {
      tile = Tooltip(message: action.tooltip!, child: tile);
    }

    return tile;
  }

  Widget _buildFinanceCloseCard(BuildContext context) {
    final drCtrl = widget.dailyRhythmController!;
    final state = widget.controller.state;
    final metrics = context.daywellMetrics;
    return ListenableBuilder(
      listenable: drCtrl,
      builder: (context, _) {
        final nowUtc = _nowUtc();
        final today = CalendarDate.fromUtcInstantInEthiopia(nowUtc);
        final todayIso = today.toIsoString();
        final record = drCtrl.state.dayFor(todayIso);
        final shouldShow = DailyRhythmWorkflows.shouldShowFinanceReviewCard(
          record: record,
          dateIso: todayIso,
          nowUtc: nowUtc,
        );
        if (!shouldShow) {
          return const SizedBox.shrink();
        }
        final summary = DailyRhythmWorkflows.inspectFinanceDay(
          entries: state.journalEntries,
          targetDateIso: todayIso,
          today: today,
          todayInstant: nowUtc,
        );
        final previousStatus = record.financeCloseStatus;
        return Padding(
          padding: EdgeInsets.only(bottom: metrics.spacingCompact),
          child: DailyFinanceCloseCard.finance(
            summary: summary,
            record: record,
            isShowingTodayFilter: _activeDatePresetFilter == 'today',
            isSaving: drCtrl.state.isSaving,
            errorMessage: drCtrl.state.errorMessage,
            onFilterToday: () => _setDatePresetFilter('today'),
            onConfirmClose: () async {
              final confirmUtc = _nowUtc();
              final res = await drCtrl.confirmFinanceClose(
                dateIso: todayIso,
                entries: state.journalEntries,
                today: today,
                todayInstant: confirmUtc,
              );
              if (!context.mounted || !res.applied) return;
              DaywellFinanceFeedback.success(
                context,
                clearCurrent: true,
                duration: const Duration(seconds: 5),
                actionLabel: 'Undo',
                onAction: () {
                  unawaited(
                    drCtrl.reopenFinanceDay(
                      dateIso: todayIso,
                      targetStatus: previousStatus,
                      today: today,
                      todayInstant: _nowUtc(),
                    ),
                  );
                },
                message: summary.hasTransactions
                    ? "Today's Finance review confirmed."
                    : 'Confirmed no transactions today.',
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildTransactionsBody(
    BuildContext context, {
    required int pendingSmsDraftCount,
    required List<UnifiedSmsDraftViewModel> pendingSmsDraftVms,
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
    final hasCloseCard = isAllMode && widget.dailyRhythmController != null;
    final hasActiveFilters = _isAnyActiveFilter || (isAllMode && _showVoided);
    final hasLegacySection = !isLegacyMode && legacyFiltered.isNotEmpty;
    final hasPendingSmsReview = isAllMode && pendingSmsDraftVms.isNotEmpty;

    final listPadding = EdgeInsets.fromLTRB(
      metrics.screenMarginHorizontal,
      metrics.spacingCompact,
      metrics.screenMarginHorizontal,
      metrics.spacingXl,
    );

    if (visibleEntries.isEmpty && !hasLegacySection) {
      final emptyState = switch (widget.viewMode) {
        FinanceTransactionsViewMode.all => DaywellEmptyState.finance(
            icon: DaywellIcons.receipt,
            message: hasActiveFilters
                ? 'No ledger entries match these filters'
                : 'No ledger entries recorded yet',
            subtitle:
                'Record expenses, income, transfers, split expenses, or settlements.',
            actionLabel: hasActiveFilters ? 'Clear Filters' : 'Record Entry',
            onActionPressed: hasActiveFilters
                ? _clearFilters
                : () => FinanceComposerSheet.show(
                      context,
                      controller: widget.controller,
                    ),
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

      if (!isAllMode &&
          !hasCloseCard &&
          !hasPendingSmsReview &&
          pendingSmsDraftCount == 0) {
        return ListView(
          controller: _scrollCtrl,
          padding: listPadding,
          children: [emptyState],
        );
      }

      return ListView(
        controller: _scrollCtrl,
        padding: listPadding,
        children: [
          if (isAllMode) ...[
            _buildQuickRecordSection(context),
            SizedBox(height: metrics.spacingCompact),
          ],
          if (hasPendingSmsReview) ...[
            _buildPendingSmsReviewCard(
              context,
              pendingSmsDraftVms: pendingSmsDraftVms,
            ),
            SizedBox(height: metrics.spacingCompact),
          ] else if (isAllMode && pendingSmsDraftCount > 0) ...[
            DaywellStatusBanner.financeCompact(
              tone: DaywellStatusTone.info,
              title: '$pendingSmsDraftCount SMS draft(s) awaiting review',
              message: 'Approve drafts before they post to your ledger.',
              actionLabel: 'Open SMS Inbox',
              onActionPressed: () => _openSmsDrafts(context),
            ),
            SizedBox(height: metrics.spacingCompact),
          ],
          if (hasCloseCard) _buildFinanceCloseCard(context),
          emptyState,
        ],
      );
    }

    final dateGroups =
        <({String dateIso, List<_TransactionFeedEntry> entries})>[];
    for (final entry in visibleEntries) {
      if (dateGroups.isEmpty ||
          dateGroups.last.dateIso != entry.occurrenceDate) {
        dateGroups.add((dateIso: entry.occurrenceDate, entries: [entry]));
      } else {
        dateGroups.last.entries.add(entry);
      }
    }

    final hasMoreButton = filtered.length > visibleCount;
    return ListView(
      controller: _scrollCtrl,
      padding: listPadding,
      children: [
        if (isAllMode) ...[
          _buildQuickRecordSection(context),
          SizedBox(height: metrics.spacingCompact),
        ],
        if (hasPendingSmsReview) ...[
          _buildPendingSmsReviewCard(
            context,
            pendingSmsDraftVms: pendingSmsDraftVms,
          ),
          SizedBox(height: metrics.spacingCompact),
        ] else if (isAllMode && pendingSmsDraftCount > 0) ...[
          DaywellStatusBanner.financeCompact(
            tone: DaywellStatusTone.info,
            title: '$pendingSmsDraftCount SMS draft(s) awaiting review',
            message: 'Approve drafts before they post to your ledger.',
            actionLabel: 'Open SMS Inbox',
            onActionPressed: () => _openSmsDrafts(context),
          ),
          SizedBox(height: metrics.spacingCompact),
        ],
        if (hasCloseCard) _buildFinanceCloseCard(context),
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
          if (hasPendingSmsReview) ...[
            const FinanceSectionBar(title: 'History'),
            SizedBox(height: metrics.spacingXs),
          ],
          for (final group in dateGroups)
            _buildDateGroupSection(context, group: group),
          if (hasMoreButton)
            Padding(
              padding: EdgeInsets.only(top: metrics.spacingXs),
              child: Center(
                child: DaywellButton.finance(
                  label:
                      'Load More (${filtered.length - visibleCount} remaining)',
                  variant: DaywellFinanceButtonVariant.tinted,
                  size: DaywellFinanceButtonSize.medium,
                  onPressed: () =>
                      _setTxDisplayLimit(_activeTxDisplayLimit + 25),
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
    );
  }

  Widget _buildDateGroupSection(
    BuildContext context, {
    required ({String dateIso, List<_TransactionFeedEntry> entries}) group,
  }) {
    final metrics = context.daywellMetrics;
    final dateObj =
        SharedDateFormatter.tryParseFlexibleToCalendarDate(group.dateIso);
    final groupTitle = dateObj != null
        ? SharedDateFormatter.formatDual(dateObj, useAmharic: false)
        : group.dateIso;
    return DaywellGroupedSection(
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
            _buildTransactionRow(context, vm: entry.vm!),
      ],
    );
  }

  Color _pendingSmsAmountColor(
    DaywellSemanticColors semantic,
    UnifiedSmsDraftViewModel vm,
  ) {
    return switch (vm.direction) {
      UnifiedFinancialDirection.inflow => semantic.income,
      UnifiedFinancialDirection.outflow => semantic.expense,
      UnifiedFinancialDirection.internalTransfer => semantic.transfer,
      UnifiedFinancialDirection.nonCash => semantic.labelPrimary,
    };
  }

  ({
    String subtitle,
    bool needsAttention,
    Color? subtitleColor,
    Color? dotColor,
    bool isMuted,
  }) _pendingSmsPreviewMeta(
    DaywellSemanticColors semantic,
    UnifiedSmsDraftViewModel vm,
    SmsDraftReviewIssueSummary? issues,
  ) {
    if (issues != null && issues.nonLedgerNotice) {
      return (
        subtitle: 'Notice',
        needsAttention: false,
        subtitleColor: null,
        dotColor: null,
        isMuted: true,
      );
    }
    if (issues != null && issues.isMatchedApprovedTransferCounterpart) {
      return (
        subtitle: 'Already recorded',
        needsAttention: true,
        subtitleColor: semantic.error,
        dotColor: semantic.error,
        isMuted: false,
      );
    }
    if (issues != null) {
      if (issues.possiblePairOrDuplicateTitle != null ||
          issues.severity == SmsDraftReviewSeverity.duplicateOrPair) {
        return (
          subtitle: 'Possible duplicate',
          needsAttention: true,
          subtitleColor: semantic.warning,
          dotColor: semantic.warning,
          isMuted: false,
        );
      }
      if (issues.missingAccount) {
        return (
          subtitle: 'Select account',
          needsAttention: true,
          subtitleColor: semantic.warning,
          dotColor: semantic.warning,
          isMuted: false,
        );
      }
      if (issues.missingDestination) {
        return (
          subtitle: 'Select destination',
          needsAttention: true,
          subtitleColor: semantic.warning,
          dotColor: semantic.warning,
          isMuted: false,
        );
      }
      if (issues.missingPerson) {
        return (
          subtitle: 'Select person',
          needsAttention: true,
          subtitleColor: semantic.warning,
          dotColor: semantic.warning,
          isMuted: false,
        );
      }
      if (issues.missingDebt) {
        return (
          subtitle: 'Select debt',
          needsAttention: true,
          subtitleColor: semantic.warning,
          dotColor: semantic.warning,
          isMuted: false,
        );
      }
      if (issues.debtOverpayment) {
        return (
          subtitle: 'Exceeds remaining debt',
          needsAttention: true,
          subtitleColor: semantic.warning,
          dotColor: semantic.warning,
          isMuted: false,
        );
      }
      if (issues.uncertainTypeOrDirection) {
        return (
          subtitle: 'Confirm type',
          needsAttention: true,
          subtitleColor: semantic.warning,
          dotColor: semantic.warning,
          isMuted: false,
        );
      }
      if (issues.amountMismatch) {
        return (
          subtitle: 'Check total',
          needsAttention: true,
          subtitleColor: semantic.warning,
          dotColor: semantic.warning,
          isMuted: false,
        );
      }
      if (issues.awaitingCounterpartMatch) {
        return (
          subtitle: 'Awaiting counterpart',
          needsAttention: true,
          subtitleColor: semantic.warning,
          dotColor: semantic.warning,
          isMuted: false,
        );
      }
      if (issues.severity == SmsDraftReviewSeverity.actionRequired ||
          issues.severity == SmsDraftReviewSeverity.warning) {
        return (
          subtitle: 'Needs attention',
          needsAttention: true,
          subtitleColor: semantic.warning,
          dotColor: semantic.warning,
          isMuted: false,
        );
      }
    }

    final readyParts = <String>[
      if (vm.accountsDisplayLabel != null &&
          vm.accountsDisplayLabel!.trim().isNotEmpty)
        vm.accountsDisplayLabel!.trim()
      else
        vm.providerDisplayName,
      if (vm.hasReviewedSplits) 'Split (${vm.reviewedSplitCount})',
      if (vm.feeCents > 0)
        'Fee ${FinanceUiFormatters.formatEtbCents(vm.feeCents)}',
    ];
    return (
      subtitle: readyParts.join(' · '),
      needsAttention: false,
      subtitleColor: null,
      dotColor: null,
      isMuted: false,
    );
  }

  Widget _buildPendingSmsReviewCard(
    BuildContext context, {
    required List<UnifiedSmsDraftViewModel> pendingSmsDraftVms,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    return FinanceCollapsibleCard(
      key: const ValueKey<String>('tx_needs_review_section'),
      title: 'Needs Review (${pendingSmsDraftVms.length})',
      subtitle: 'Not in balances yet',
      leadingIcon: DaywellIcons.sms,
      isExpanded: _showPendingSmsReview,
      onToggle: () =>
          setState(() => _showPendingSmsReview = !_showPendingSmsReview),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DaywellGroupedSection.finance(
            showSeparators: true,
            separatorIndent: metrics.spacingMd,
            margin: EdgeInsets.only(bottom: metrics.spacingSm),
            children: [
              for (final vm in pendingSmsDraftVms.take(3))
                Builder(
                  builder: (BuildContext context) {
                    final state = widget.controller.state;
                    final rawDraft = state.smsDrafts
                        .where((d) => d.id == vm.draftId)
                        .firstOrNull;
                    final issues = rawDraft != null
                        ? FinanceReconciliationHelper.classifyDraftIssues(
                            draft: rawDraft,
                            allDrafts: state.smsDrafts,
                            selectedType: rawDraft.suggestedType,
                            selectedClassification:
                                rawDraft.effectiveClassification,
                            selectedAccountId: rawDraft.suggestedAccountId,
                            selectedDestinationAccountId:
                                rawDraft.reviewedDestinationAccountId,
                            selectedPartyId: rawDraft.reviewedPartyId,
                            selectedDebtId: rawDraft.reviewedDebtId,
                            selectedPrincipalCentsOverride:
                                rawDraft.effectivePrincipalCents,
                            accounts: state.accounts,
                            parties: state.parties,
                            debts: state.debts,
                            entries: state.journalEntries,
                            postings: state.postings,
                          )
                        : null;
                    final meta = _pendingSmsPreviewMeta(semantic, vm, issues);
                    final amountText =
                        UnifiedTransactionPresenter.formatDraftSignedAmount(vm);
                    final amountColor = meta.isMuted
                        ? semantic.labelTertiary
                        : _pendingSmsAmountColor(semantic, vm);
                    final dateObj =
                        SharedDateFormatter.tryParseFlexibleToCalendarDate(
                      vm.occurrenceDate,
                    );
                    final shortDate =
                        SmsInboxRow.formatShortDateLabel(dateObj);
                    final isNoticeOnly = issues?.nonLedgerNotice == true &&
                        amountText == meta.subtitle;
                    return SmsInboxRow(
                      key: ValueKey<String>('tx_needs_review_${vm.draftId}'),
                      title: vm.title,
                      subtitle: meta.subtitle,
                      subtitleColor: meta.subtitleColor,
                      amountText: isNoticeOnly || amountText.isEmpty
                          ? null
                          : amountText,
                      amountColor: amountColor,
                      dateLabel: shortDate.isEmpty ? null : shortDate,
                      needsAttention: meta.needsAttention,
                      attentionDotColor: meta.dotColor,
                      isMuted: meta.isMuted,
                      semanticLabel: isNoticeOnly
                          ? 'SMS draft, ${vm.title}, ${meta.subtitle}'
                          : 'SMS draft, ${vm.title}, $amountText, ${meta.subtitle}',
                      onTap: () => _inspectSmsDraft(context, vm.draftId),
                    );
                  },
                ),
            ],
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: DaywellButton.finance(
              label: pendingSmsDraftVms.length > 3
                  ? 'See All (${pendingSmsDraftVms.length})'
                  : 'See All',
              variant: DaywellFinanceButtonVariant.plain,
              size: DaywellFinanceButtonSize.small,
              trailingIcon: DaywellIcons.chevronRight,
              onPressed: () => _openSmsDrafts(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLegacyEntriesCard(
    BuildContext context, {
    required List<_TransactionFeedEntry> legacyEntries,
  }) {
    final dateGroups =
        <({String dateIso, List<_TransactionFeedEntry> entries})>[];
    for (final entry in legacyEntries) {
      if (dateGroups.isEmpty ||
          dateGroups.last.dateIso != entry.occurrenceDate) {
        dateGroups.add((dateIso: entry.occurrenceDate, entries: [entry]));
      } else {
        dateGroups.last.entries.add(entry);
      }
    }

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
            _buildDateGroupSection(context, group: group),
        ],
      ),
    );
  }

  Widget _buildTransactionRow(
    BuildContext context, {
    required UnifiedTransactionViewModel vm,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final amountDisplay = _formatVmSignedAmount(vm);
    final amountColor = _amountColor(semantic, vm);
    final feeHint = _buildRowFeeHint(vm);

    final subtitleParts = <String>[
      if (vm.categoryName != null) vm.categoryName!,
      if (vm.accountsDisplayLabel != null) vm.accountsDisplayLabel!,
      if (vm.counterpartyName != null)
        vm.counterpartyName!
      else if (vm.isUnassignedReceivable)
        'Unassigned person',
    ];
    final subtitleText =
        subtitleParts.isEmpty ? vm.typeLabel : subtitleParts.join(' · ');

    final dateObj =
        SharedDateFormatter.tryParseFlexibleToCalendarDate(vm.occurrenceDate);
    final dateText = dateObj != null
        ? SharedDateFormatter.formatDual(dateObj, useAmharic: false)
        : vm.occurrenceDate;

    final originTag = vm.splitGroup != null
        ? '${vm.splitGroup!.kind == UnifiedSplitGroupKind.smsSplit ? 'SMS Split' : 'Manual Split'} (${vm.splitGroup!.portionIndex + 1}/${vm.splitGroup!.totalPortions})'
        : (vm.isSmsDerived && vm.smsContext != null
            ? 'SMS · ${vm.smsContext!.providerDisplayName}'
            : null);

    final Color iconAccent =
        (vm.isVoided || vm.isSuperseded) ? semantic.labelTertiary : amountColor;

    return DaywellListRow(
      leading: _TransactionLeadingBadge(
        icon: _resolveLedgerRowIcon(vm),
        accentColor: iconAccent,
      ),
      titleWidget: Text(
        vm.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: DaywellTypography.semanticBody(
          color: (vm.isVoided || vm.isSuperseded)
              ? semantic.labelTertiary
              : semantic.labelPrimary,
        ).copyWith(
          fontWeight: FontWeight.w600,
          decoration: (vm.isVoided || vm.isSuperseded)
              ? TextDecoration.lineThrough
              : null,
        ),
      ),
      subtitleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            subtitleText,
            style: DaywellTypography.footnote(
              color: semantic.labelSecondary,
            ),
          ),
          if (feeHint != null) ...[
            SizedBox(height: metrics.spacingXxs),
            Text(
              feeHint,
              style: DaywellTypography.caption1(
                color: semantic.labelTertiary,
              ),
            ),
          ],
          if (!vm.isVoided &&
              vm.status == UnifiedTransactionStatus.needsCurrencyReview &&
              vm.currencyStatusReason != null) ...[
            SizedBox(height: metrics.spacingXxs),
            Text(
              vm.currencyStatusReason!,
              style: DaywellTypography.caption1(color: semantic.warning),
            ),
          ],
        ],
      ),
      supportingWidget: Wrap(
        spacing: metrics.spacingXs,
        runSpacing: metrics.spacingXxs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          DaywellStatusBadge.financeStatus(
            label: vm.typeLabel,
            kind: vm.rawEntryType == EntryType.writeOff
                ? DaywellFinanceStatusKind.warning
                : DaywellFinanceStatusKind.neutral,
            compact: true,
            showIcon: false,
          ),
          if (originTag != null)
            Text(
              originTag,
              style: DaywellTypography.caption1(
                color: semantic.labelSecondary,
              ).copyWith(fontWeight: FontWeight.w500),
            ),
          if (vm.isSuperseded)
            DaywellStatusBadge.financeStatus(
              label: 'Superseded',
              kind: DaywellFinanceStatusKind.info,
              compact: true,
              showIcon: false,
            )
          else if (vm.isVoided)
            DaywellStatusBadge.financeStatus(
              label: 'Voided',
              kind: DaywellFinanceStatusKind.error,
              compact: true,
              showIcon: false,
            )
          else if (vm.status == UnifiedTransactionStatus.legacyNonEtb)
            DaywellStatusBadge.financeStatus(
              label: 'Legacy (${vm.currencyCode ?? 'Non-ETB'})',
              kind: DaywellFinanceStatusKind.warning,
              compact: true,
              showIcon: false,
            )
          else if (vm.status == UnifiedTransactionStatus.needsCurrencyReview)
            DaywellStatusBadge.financeStatus(
              label: 'Legacy · Unclassified',
              kind: DaywellFinanceStatusKind.warning,
              compact: true,
              showIcon: false,
            ),
          if (vm.isRefundEntry)
            DaywellStatusBadge.financeStatus(
              label: 'Refund',
              kind: DaywellFinanceStatusKind.approved,
              compact: true,
              showIcon: false,
            )
          else if (vm.isFullyRefunded)
            DaywellStatusBadge.financeStatus(
              label: 'Refunded',
              kind: DaywellFinanceStatusKind.approved,
              compact: true,
              showIcon: false,
            )
          else if (vm.isPartiallyRefunded)
            DaywellStatusBadge.financeStatus(
              label: 'Partial Refund',
              kind: DaywellFinanceStatusKind.info,
              compact: true,
              showIcon: false,
            ),
          if (vm.isCorrected && !vm.isSuperseded)
            DaywellStatusBadge.financeStatus(
              label: 'Edited',
              kind: DaywellFinanceStatusKind.approved,
              compact: true,
              showIcon: false,
            ),
        ],
      ),
      trailing: FinanceAmountText(
        text: amountDisplay,
        color: amountColor,
        isProminent: true,
        strikethrough: vm.isVoided || vm.isSuperseded,
        textAlign: TextAlign.end,
      ),
      showChevron: true,
      semanticLabel: '${vm.title}, ${vm.typeLabel}, $amountDisplay, $dateText',
      onTap: () => unawaited(_openEntryDetail(vm.entryId)),
      onLongPress: () => unawaited(
        FinanceTransactionDetailSheet.showContextActions(
          context,
          controller: widget.controller,
          vm: vm,
          onViewDetails: () => unawaited(_openEntryDetail(vm.entryId)),
          onOpenSmsDrafts: widget.onOpenSmsDrafts,
          onInspectSmsDraft: widget.onInspectSmsDraft,
          onOpenPeopleBalances: widget.onOpenPeopleBalances,
        ),
      ),
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'More actions'): () => unawaited(
              FinanceTransactionDetailSheet.showContextActions(
                context,
                controller: widget.controller,
                vm: vm,
                onViewDetails: () => unawaited(_openEntryDetail(vm.entryId)),
                onOpenSmsDrafts: widget.onOpenSmsDrafts,
                onInspectSmsDraft: widget.onInspectSmsDraft,
                onOpenPeopleBalances: widget.onOpenPeopleBalances,
              ),
            ),
      },
    );
  }

  Widget _buildManualSplitPortionRow(
    BuildContext context, {
    required UnifiedManualSplitPortionFeedItem item,
    required UnifiedTransactionViewModel parentVm,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final amountDisplay = '-${_formatVmCents(parentVm, item.amountCents)}';
    final amountColor = (item.isVoided || item.isSuperseded)
        ? semantic.labelTertiary
        : semantic.expense;
    final feeHint = (item.parentFeeCents > 0 && !parentVm.isMixedCurrency)
        ? 'Parent fee ${_formatVmCents(parentVm, item.parentFeeCents)} · Parent total ${_formatVmCents(parentVm, item.parentTotalOutflowCents)}'
        : null;

    final subtitleParts = <String>[
      if (item.categoryName != null) item.categoryName!,
      if (item.primaryAccountName != null) item.primaryAccountName!,
      if (item.counterpartyName != null) item.counterpartyName!,
    ];
    final subtitleText =
        subtitleParts.isEmpty ? item.typeLabel : subtitleParts.join(' · ');

    final dateObj = SharedDateFormatter.tryParseFlexibleToCalendarDate(
      item.occurrenceDate,
    );
    final dateText = dateObj != null
        ? SharedDateFormatter.formatDual(dateObj, useAmharic: false)
        : item.occurrenceDate;

    final iconData =
        item.allocationKind == UnifiedManualSplitAllocationKind.receivable
            ? DaywellIcons.people
            : DaywellIcons.split;

    return DaywellListRow(
      leading: _TransactionLeadingBadge(
        icon: (item.isVoided || item.isSuperseded)
            ? DaywellIcons.voided
            : iconData,
        accentColor: amountColor,
      ),
      titleWidget: Text(
        item.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: DaywellTypography.semanticBody(
          color: (item.isVoided || item.isSuperseded)
              ? semantic.labelTertiary
              : semantic.labelPrimary,
        ).copyWith(
          fontWeight: FontWeight.w600,
          decoration: (item.isVoided || item.isSuperseded)
              ? TextDecoration.lineThrough
              : null,
        ),
      ),
      subtitleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            subtitleText,
            style: DaywellTypography.footnote(
              color: semantic.labelSecondary,
            ),
          ),
          if (feeHint != null) ...[
            SizedBox(height: metrics.spacingXxs),
            Text(
              feeHint,
              style: DaywellTypography.caption1(
                color: semantic.labelTertiary,
              ),
            ),
          ],
        ],
      ),
      supportingWidget: Wrap(
        spacing: metrics.spacingXs,
        runSpacing: metrics.spacingXxs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          DaywellStatusBadge.financeStatus(
            label: item.typeLabel,
            kind: DaywellFinanceStatusKind.neutral,
            compact: true,
            showIcon: false,
          ),
          Text(
            '${item.splitBadgeLabel} · From "${item.parentTitle}"',
            style: DaywellTypography.caption1(
              color: semantic.labelSecondary,
            ).copyWith(fontWeight: FontWeight.w500),
          ),
          if (item.isSuperseded)
            DaywellStatusBadge.financeStatus(
              label: 'Superseded',
              kind: DaywellFinanceStatusKind.info,
              compact: true,
              showIcon: false,
            )
          else if (item.isVoided)
            DaywellStatusBadge.financeStatus(
              label: 'Voided',
              kind: DaywellFinanceStatusKind.error,
              compact: true,
              showIcon: false,
            )
          else if (parentVm.status == UnifiedTransactionStatus.legacyNonEtb)
            DaywellStatusBadge.financeStatus(
              label: 'Legacy (${parentVm.currencyCode ?? 'Non-ETB'})',
              kind: DaywellFinanceStatusKind.warning,
              compact: true,
              showIcon: false,
            )
          else if (parentVm.status ==
              UnifiedTransactionStatus.needsCurrencyReview)
            DaywellStatusBadge.financeStatus(
              label: 'Legacy · Unclassified',
              kind: DaywellFinanceStatusKind.warning,
              compact: true,
              showIcon: false,
            ),
          if (item.isCorrected && !item.isSuperseded)
            DaywellStatusBadge.financeStatus(
              label: 'Edited',
              kind: DaywellFinanceStatusKind.approved,
              compact: true,
              showIcon: false,
            ),
        ],
      ),
      trailing: FinanceAmountText(
        text: amountDisplay,
        color: amountColor,
        isProminent: true,
        strikethrough: item.isVoided || item.isSuperseded,
        textAlign: TextAlign.end,
      ),
      showChevron: true,
      semanticLabel:
          '${item.title}, ${item.typeLabel}, $amountDisplay, $dateText',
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
    if (vm.rawEntryType == EntryType.debtIssuance || vm.isSettlement) {
      return DaywellIcons.people;
    }
    if (vm.rawEntryType == EntryType.writeOff) return DaywellIcons.warning;
    if (vm.transactionType == UnifiedTransactionType.openingBalance ||
        vm.transactionType == UnifiedTransactionType.openingDebt) {
      return DaywellIcons.bank;
    }
    return switch (vm.direction) {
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

        final entryDate = SharedDateFormatter.tryParseFlexibleToCalendarDate(
          item.occurrenceDate,
        );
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

      final entryDate = SharedDateFormatter.tryParseFlexibleToCalendarDate(
        vm.occurrenceDate,
      );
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

    list.sort((a, b) {
      final dateCmp = b.occurrenceDate.compareTo(a.occurrenceDate);
      if (dateCmp != 0) return dateCmp;
      final createdCmp = b.createdAt.compareTo(a.createdAt);
      if (createdCmp != 0) return createdCmp;
      return a.portionOrder.compareTo(b.portionOrder);
    });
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

  String? _buildRowFeeHint(UnifiedTransactionViewModel vm) {
    if (vm.feeCents <= 0 || vm.isMixedCurrency) return null;
    final feeFmt = _formatVmCents(vm, vm.feeCents);
    final principalFmt = _formatVmCents(vm, vm.principalCents);
    final totalFmt = _formatVmCents(vm, vm.totalOutflowCents);

    if (vm.transactionType == UnifiedTransactionType.transfer ||
        vm.transactionType == UnifiedTransactionType.smsSplitTransfer) {
      return 'Source debited $totalFmt · Includes $feeFmt fee';
    }
    if (vm.transactionType == UnifiedTransactionType.lend ||
        vm.transactionType == UnifiedTransactionType.smsSplitReceivable) {
      return 'Friend owes $principalFmt · Your bank fee $feeFmt · Bank debited $totalFmt';
    }
    if (vm.transactionType == UnifiedTransactionType.borrow ||
        (vm.transactionType == UnifiedTransactionType.cashSettlement &&
            vm.direction == UnifiedFinancialDirection.inflow)) {
      return 'Principal $principalFmt · Personal bank fee $feeFmt';
    }
    return 'Principal $principalFmt · Includes $feeFmt fee';
  }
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
    final metrics = context.daywellMetrics;
    return Container(
      width: 36.0,
      height: 36.0,
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(metrics.smallRadius),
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

  const _TransactionFeedEntry._({
    this.vm,
    this.portion,
    this.parentVm,
  });

  factory _TransactionFeedEntry.ledger(UnifiedTransactionViewModel vm) =>
      _TransactionFeedEntry._(vm: vm);

  factory _TransactionFeedEntry.manualPortion({
    required UnifiedManualSplitPortionFeedItem item,
    required UnifiedTransactionViewModel parentVm,
  }) =>
      _TransactionFeedEntry._(portion: item, parentVm: parentVm);

  bool get isManualPortion => portion != null && parentVm != null;
  bool get isEtb => isManualPortion ? portion!.isEtb : vm!.isEtb;
  bool get isVoided => isManualPortion ? portion!.isVoided : vm!.isVoided;
  String get occurrenceDate =>
      isManualPortion ? portion!.occurrenceDate : vm!.occurrenceDate;
  DateTime get createdAt =>
      isManualPortion ? portion!.createdAt : vm!.createdAt;
  int get portionOrder => isManualPortion ? portion!.portionIndex : -1;
}

class _TxQuickActionSpec {
  final String id;
  final String label;
  final IconData icon;
  final bool isPrimary;
  final bool isTinted;
  final String? tooltip;
  final VoidCallback onTap;

  const _TxQuickActionSpec({
    required this.id,
    required this.label,
    required this.icon,
    this.isPrimary = false,
    this.isTinted = false,
    this.tooltip,
    required this.onTap,
  });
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
