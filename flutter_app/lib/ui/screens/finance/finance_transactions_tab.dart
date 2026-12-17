import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../../application/daily_rhythm/daily_rhythm_controller.dart';
import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../../../domain/finance/finance_contracts.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../widgets/daily_rhythm_workflow_widgets.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/finance/finance_transaction_detail_sheet.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_composer_sheet.dart';
import 'finance_formatters.dart';
import 'finance_sms_drafts_sheet.dart';

/// Destination display mode for [FinanceTransactionsTab] (Stage F7B).
enum FinanceTransactionsViewMode {
  /// Default ledger view: active ETB entries, optional inclusive Show Voided
  /// chip, and collapsed read-only legacy non-ETB archive card.
  all,

  /// Voided entries only: eligible ETB voided entries in the primary list, and
  /// voided legacy/non-ETB entries separated in a collapsed read-only section.
  voidedOnly,

  /// Legacy/non-ETB archive view: displays both active and voided legacy
  /// entries directly expanded (read-only) and excludes eligible ETB entries.
  legacyOnly,
}

/// Stage 2C Transactions & Ledger Tab powered by [UnifiedTransactionPresenter].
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
  });

  @override
  State<FinanceTransactionsTab> createState() => _FinanceTransactionsTabState();
}

class _FinanceTransactionsTabState extends State<FinanceTransactionsTab> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _showVoided = false;
  bool _showLegacyEntries = false;
  bool _showPendingSmsReview = false;
  bool _showMoreFilters = false;
  int? _lastHandledInspectNonce;
  bool _isDetailSheetOpen = false;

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
      FinanceSmsDraftsSheet.show(
        context,
        controller: widget.controller,
        onOpenPeopleBalances: widget.onOpenPeopleBalances,
      );
    }
  }

  void _inspectSmsDraft(BuildContext context, String draftId) {
    if (widget.onInspectSmsDraft != null) {
      widget.onInspectSmsDraft!(draftId);
    } else {
      FinanceSmsDraftsSheet.show(
        context,
        controller: widget.controller,
        initialInspectDraftId: draftId,
        onOpenPeopleBalances: widget.onOpenPeopleBalances,
      );
    }
  }

  void _setSearchQuery(String query) {
    if (widget.isolateFilterState) {
      setState(() => _localSearchQuery = query);
    } else {
      widget.controller.setSearchQuery(query);
    }
  }

  void _setTypeFilter(String filter) {
    if (widget.isolateFilterState) {
      setState(() => _localTypeFilter = filter);
    } else {
      widget.controller.setTypeFilter(filter);
    }
  }

  void _setAccountFilter(String accountId) {
    if (widget.isolateFilterState) {
      setState(() => _localAccountFilter = accountId);
    } else {
      widget.controller.setAccountFilter(accountId);
    }
  }

  void _setDatePresetFilter(String preset) {
    if (widget.isolateFilterState) {
      setState(() {
        _localDatePresetFilter = preset;
        if (preset != 'custom') {
          _localCustomStartDate = null;
          _localCustomEndDate = null;
        }
      });
    } else {
      widget.controller.setDatePresetFilter(preset);
    }
  }

  void _setCustomDateRange(CalendarDate? start, CalendarDate? end) {
    if (widget.isolateFilterState) {
      setState(() {
        _localDatePresetFilter = 'custom';
        _localCustomStartDate = start;
        _localCustomEndDate = end;
      });
    } else {
      widget.controller.setCustomDateRange(start, end);
    }
  }

  void _setTxDisplayLimit(int limit) {
    if (widget.isolateFilterState) {
      setState(() => _localTxDisplayLimit = limit);
    } else {
      widget.controller.setTxDisplayLimit(limit);
    }
  }

  @override
  void initState() {
    super.initState();
    _searchCtrl.text = _activeSearchQuery;
    if (widget.viewMode == FinanceTransactionsViewMode.all &&
        widget.requestedShowVoidedNonce != null) {
      _showVoided = true;
      _showMoreFilters = true;
    } else if (_hasActiveSecondaryFilter) {
      _showMoreFilters = true;
    }
    _maybeScheduleRequestedInspect();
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
        _showMoreFilters = true;
      });
    }
    if (oldWidget.isolateFilterState != widget.isolateFilterState) {
      _searchCtrl.text = _activeSearchQuery;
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
    _searchCtrl.dispose();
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
      builder: (context, _) => _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final state = widget.controller.state;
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
    final pendingSmsDrafts = isAllMode
        ? state.smsDrafts
            .where(
              (d) =>
                  d.status == SmsDraftStatus.needsReview &&
                  !d.isNonLedgerNotice,
            )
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
    final activeSummary = switch (widget.viewMode) {
      FinanceTransactionsViewMode.all => '${etbFiltered.length} ETB entries',
      FinanceTransactionsViewMode.voidedOnly =>
        '${etbFiltered.length} voided ETB entries',
      FinanceTransactionsViewMode.legacyOnly =>
        '${legacyFiltered.length} legacy entries',
    };

    return Column(
      children: [
        DaywellSearchFilterBar(
          searchController: _searchCtrl,
          searchHintText: 'Search description, person, category, or account...',
          onSearchChanged: _setSearchQuery,
          onSearchCleared: () {
            _searchCtrl.clear();
            _setSearchQuery('');
          },
          trailingAction: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DaywellIconButton(
                icon: Icons.sms_outlined,
                tooltip: state.pendingSmsDraftCount > 0
                    ? 'SMS Drafts (${state.pendingSmsDraftCount})'
                    : 'SMS Drafts',
                isSelected: state.pendingSmsDraftCount > 0,
                onPressed: () => _openSmsDrafts(context),
              ),
              const SizedBox(width: SharedDesignTokens.spacingXs),
              DaywellButton(
                label: '+ Record',
                size: DaywellButtonSize.compact,
                onPressed: () => FinanceComposerSheet.show(
                  context,
                  controller: widget.controller,
                ),
              ),
            ],
          ),
          hasActiveFilters: hasActiveFilters,
          activeSummary: activeSummary,
          clearFiltersLabel: 'Clear Filters',
          onClearFilters: _clearFilters,
          filterControls: [
            _compactTypeChip('all', 'All'),
            _compactTypeChip('expense', 'Expense'),
            _compactTypeChip('income', 'Income'),
            _compactTypeChip('transfer', 'Transfer'),
            FilterChip(
              label: Text(
                _showMoreFilters ? 'Less Filters' : 'More Filters',
              ),
              selected: _showMoreFilters,
              onSelected: (val) => setState(() => _showMoreFilters = val),
            ),
            if (_showMoreFilters) ...[
              _compactTypeChip('split', 'Split'),
              _compactTypeChip('debt', 'Debt'),
              _compactTypeChip('settlement', 'Settlement'),
              if (isAllMode)
                FilterChip(
                  label: const Text('Show Voided'),
                  selected: _showVoided,
                  onSelected: (val) => setState(() => _showVoided = val),
                ),
              _buildAccountFilterDropdown(context),
              _buildDateFilterDropdown(context),
            ],
          ],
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
    );
  }

  Widget _buildFinanceCloseCard(BuildContext context) {
    final drCtrl = widget.dailyRhythmController!;
    final state = widget.controller.state;
    return ListenableBuilder(
      listenable: drCtrl,
      builder: (context, _) {
        final today = CalendarDate.today();
        final todayIso = today.toIsoString();
        final summary = DailyRhythmWorkflows.inspectFinanceDay(
          entries: state.journalEntries,
          targetDateIso: todayIso,
          today: today,
        );
        return DailyFinanceCloseCard(
          summary: summary,
          record: drCtrl.state.dayFor(todayIso),
          isShowingTodayFilter: _activeDatePresetFilter == 'today',
          isSaving: drCtrl.state.isSaving,
          errorMessage: drCtrl.state.errorMessage,
          onFilterToday: () => _setDatePresetFilter('today'),
          onConfirmClose: () async {
            final res = await drCtrl.confirmFinanceClose(
              dateIso: todayIso,
              entries: state.journalEntries,
              today: today,
            );
            if (!context.mounted || !res.applied) return;
            ScaffoldMessenger.of(context).clearSnackBars();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  summary.hasTransactions
                      ? "Today's Finance transactions confirmed."
                      : 'Confirmed no transactions today.',
                ),
                duration: const Duration(seconds: 2),
              ),
            );
          },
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
    final isAllMode = widget.viewMode == FinanceTransactionsViewMode.all;
    final isLegacyMode =
        widget.viewMode == FinanceTransactionsViewMode.legacyOnly;
    final hasCloseCard = isAllMode && widget.dailyRhythmController != null;
    final hasActiveFilters = _isAnyActiveFilter || (isAllMode && _showVoided);
    final hasLegacySection = !isLegacyMode && legacyFiltered.isNotEmpty;
    final hasPendingSmsReview = isAllMode && pendingSmsDraftVms.isNotEmpty;

    if (visibleEntries.isEmpty && !hasLegacySection) {
      final emptyState = switch (widget.viewMode) {
        FinanceTransactionsViewMode.all => DaywellEmptyState(
            icon: Icons.receipt_long_outlined,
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
        FinanceTransactionsViewMode.voidedOnly => DaywellEmptyState(
            icon: Icons.block,
            message: hasActiveFilters
                ? 'No voided entries match these filters'
                : 'No voided entries recorded',
            subtitle:
                'Voided ledger entries remain preserved here for audit history.',
            actionLabel: hasActiveFilters ? 'Clear Filters' : null,
            onActionPressed: hasActiveFilters ? _clearFilters : null,
          ),
        FinanceTransactionsViewMode.legacyOnly => DaywellEmptyState(
            icon: Icons.archive_outlined,
            message: hasActiveFilters
                ? 'No legacy non-ETB entries match these filters'
                : 'No legacy non-ETB entries archived',
            subtitle:
                'Historical non-ETB or unclassified entries excluded from ETB totals appear here as read-only.',
            actionLabel: hasActiveFilters ? 'Clear Filters' : null,
            onActionPressed: hasActiveFilters ? _clearFilters : null,
          ),
      };
      if (!hasCloseCard && !hasPendingSmsReview && pendingSmsDraftCount == 0) {
        return emptyState;
      }
      return SingleChildScrollView(
        padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hasPendingSmsReview) ...[
              _buildPendingSmsReviewCard(
                context,
                pendingSmsDraftVms: pendingSmsDraftVms,
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
            ] else if (pendingSmsDraftCount > 0) ...[
              DaywellStatusBanner(
                tone: DaywellStatusTone.info,
                title: '$pendingSmsDraftCount SMS draft(s) awaiting review',
                message: 'Approve drafts before they post to your ledger.',
                actionLabel: 'Review Drafts',
                onActionPressed: () => _openSmsDrafts(context),
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
            ],
            if (hasCloseCard) ...[
              _buildFinanceCloseCard(context),
              const SizedBox(height: SharedDesignTokens.spacingMd),
            ],
            emptyState,
          ],
        ),
      );
    }

    final hasMoreButton = filtered.length > visibleCount;
    return ListView(
      padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
      children: [
        if (hasPendingSmsReview) ...[
          _buildPendingSmsReviewCard(
            context,
            pendingSmsDraftVms: pendingSmsDraftVms,
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
        ] else if (pendingSmsDraftCount > 0) ...[
          DaywellStatusBanner(
            tone: DaywellStatusTone.info,
            title: '$pendingSmsDraftCount SMS draft(s) awaiting review',
            message: 'Approve drafts before they post to your ledger.',
            actionLabel: 'Review Drafts',
            onActionPressed: () => _openSmsDrafts(context),
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
        ],
        if (hasCloseCard) ...[
          _buildFinanceCloseCard(context),
          const SizedBox(height: SharedDesignTokens.spacingSm),
        ],
        if (visibleEntries.isEmpty)
          DaywellCard(
            padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
            child: Center(
              child: Text(
                hasActiveFilters
                    ? (isAllMode
                        ? 'No matching ETB ledger entries.'
                        : 'No matching voided ETB ledger entries.')
                    : (isAllMode
                        ? 'No ETB ledger entries recorded yet.'
                        : 'No voided ETB ledger entries.'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.daywellColors.textSecondary,
                    ),
              ),
            ),
          )
        else ...[
          for (final entry in visibleEntries) ...[
            if (entry.isManualPortion)
              _buildManualSplitPortionRowCard(
                context,
                item: entry.portion!,
                parentVm: entry.parentVm!,
              )
            else
              _buildTransactionRowCard(context, vm: entry.vm!),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
          if (hasMoreButton)
            Center(
              child: DaywellButton(
                label:
                    'Load More (${filtered.length - visibleCount} remaining)',
                variant: DaywellButtonVariant.outlined,
                onPressed: () => _setTxDisplayLimit(_activeTxDisplayLimit + 25),
              ),
            ),
        ],
        if (hasLegacySection) ...[
          const SizedBox(height: SharedDesignTokens.spacingSm),
          _buildLegacyEntriesCard(
            context,
            legacyEntries: legacyFiltered,
          ),
        ],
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
      UnifiedFinancialDirection.nonCash => semantic.textPrimary,
    };
  }

  Widget _buildPendingSmsReviewCard(
    BuildContext context, {
    required List<UnifiedSmsDraftViewModel> pendingSmsDraftVms,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    return FinanceCollapsibleCard(
      title: 'Pending SMS Review (${pendingSmsDraftVms.length})',
      subtitle: 'Not in ledger balances · Review before posting',
      badge: const DaywellStatusBadge(
        label: 'Pending',
        tone: DaywellStatusTone.warning,
        showIcon: false,
      ),
      isExpanded: _showPendingSmsReview,
      onToggle: () =>
          setState(() => _showPendingSmsReview = !_showPendingSmsReview),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final vm in pendingSmsDraftVms) ...[
            Builder(
              builder: (context) {
                final amountText =
                    UnifiedTransactionPresenter.formatDraftSignedAmount(vm);
                final amountColor = _pendingSmsAmountColor(semantic, vm);
                final dateObj =
                    SharedDateFormatter.tryParseFlexibleToCalendarDate(
                  vm.occurrenceDate,
                );
                final dateText = dateObj != null
                    ? SharedDateFormatter.formatDual(dateObj, useAmharic: false)
                    : vm.occurrenceDate;
                final subtitleParts = <String>[
                  if (vm.categoryName != null) vm.categoryName!,
                  if (vm.accountsDisplayLabel != null) vm.accountsDisplayLabel!,
                  if (vm.counterpartyName != null &&
                      vm.counterpartyName != vm.title)
                    vm.counterpartyName!,
                ];
                return Semantics(
                  button: true,
                  label: '${vm.title}, $amountText, ${vm.lifecycleLabel}',
                  child: DaywellCard(
                    borderColor: semantic.warning.withValues(alpha: 0.45),
                    onTap: () => _inspectSmsDraft(context, vm.draftId),
                    padding: const EdgeInsets.all(
                      SharedDesignTokens.spacingCompact,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    vm.title,
                                    style: textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  if (subtitleParts.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      subtitleParts.join(' · '),
                                      style: textTheme.bodySmall?.copyWith(
                                        color: semantic.textSecondary,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: SharedDesignTokens.spacingSm),
                            FinanceAmountText(
                              text: amountText,
                              color: amountColor,
                              isProminent: true,
                              textAlign: TextAlign.end,
                            ),
                          ],
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        Wrap(
                          spacing: SharedDesignTokens.spacingSm,
                          runSpacing: SharedDesignTokens.spacingXs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              dateText,
                              style: textTheme.labelSmall?.copyWith(
                                color: semantic.textMuted,
                              ),
                            ),
                            DaywellStatusBadge(
                              label:
                                  '${vm.providerDisplayName} · ${vm.typeLabel}',
                              tone: DaywellStatusTone.info,
                              showIcon: false,
                            ),
                            DaywellStatusBadge(
                              label: vm.lifecycleLabel,
                              tone: DaywellStatusTone.warning,
                              showIcon: false,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
          Align(
            alignment: Alignment.centerRight,
            child: DaywellButton(
              label: 'Open SMS Drafts',
              variant: DaywellButtonVariant.outlined,
              size: DaywellButtonSize.compact,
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
    return FinanceCollapsibleCard(
      title: 'Legacy Non-ETB Entries (${legacyEntries.length}) · Read-Only',
      subtitle: 'Excluded from ETB totals',
      isExpanded: _showLegacyEntries,
      onToggle: () => setState(() => _showLegacyEntries = !_showLegacyEntries),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final entry in legacyEntries) ...[
            if (entry.isManualPortion)
              _buildManualSplitPortionRowCard(
                context,
                item: entry.portion!,
                parentVm: entry.parentVm!,
              )
            else
              _buildTransactionRowCard(context, vm: entry.vm!),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
        ],
      ),
    );
  }

  Widget _compactTypeChip(String value, String label) {
    final selected = _activeTypeFilter == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => _setTypeFilter(value),
    );
  }

  Widget _buildAccountFilterDropdown(BuildContext context) {
    final state = widget.controller.state;
    final accounts = widget.viewMode == FinanceTransactionsViewMode.legacyOnly
        ? state.accounts.where((a) => !a.isSystem).toList(growable: false)
        : state.etbUserAccounts;
    final activeAcc = _activeAccountFilter;
    return DropdownButton<String>(
      value: activeAcc == 'all' || accounts.any((a) => a.id == activeAcc)
          ? activeAcc
          : 'all',
      underline: const SizedBox.shrink(),
      items: [
        const DropdownMenuItem(value: 'all', child: Text('All Accounts')),
        for (final a in accounts)
          DropdownMenuItem(
            value: a.id,
            child: Text(a.name),
          ),
      ],
      onChanged: (val) {
        if (val != null) _setAccountFilter(val);
      },
    );
  }

  Widget _buildDateFilterDropdown(BuildContext context) {
    return DropdownButton<String>(
      value: _activeDatePresetFilter,
      underline: const SizedBox.shrink(),
      items: const [
        DropdownMenuItem(value: 'all', child: Text('Any Date')),
        DropdownMenuItem(value: 'today', child: Text('Today')),
        DropdownMenuItem(value: 'yesterday', child: Text('Yesterday')),
        DropdownMenuItem(value: 'this_week', child: Text('Last 7 Days')),
        DropdownMenuItem(value: 'this_month', child: Text('This Month')),
        DropdownMenuItem(value: 'custom', child: Text('Custom Range...')),
      ],
      onChanged: (val) async {
        if (val == null) return;
        if (val == 'custom') {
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
          _setDatePresetFilter(val);
        }
      },
    );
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

  Widget _buildTransactionRowCard(
    BuildContext context, {
    required UnifiedTransactionViewModel vm,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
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

    final dateObj = SharedDateFormatter.tryParseFlexibleToCalendarDate(
      vm.occurrenceDate,
    );
    final dateText = dateObj != null
        ? SharedDateFormatter.formatDual(dateObj, useAmharic: false)
        : vm.occurrenceDate;

    final originTag = vm.splitGroup != null
        ? '${vm.splitGroup!.kind == UnifiedSplitGroupKind.smsSplit ? 'SMS Split' : 'Manual Split'} (${vm.splitGroup!.portionIndex + 1}/${vm.splitGroup!.totalPortions})'
        : (vm.isSmsDerived && vm.smsContext != null
            ? 'SMS · ${vm.smsContext!.providerDisplayName}'
            : null);

    return Semantics(
      button: true,
      label: '${vm.title}, $amountDisplay, $dateText',
      child: DaywellCard(
        borderColor: semantic.divider,
        onTap: () => unawaited(_openEntryDetail(vm.entryId)),
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          vm.title,
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: vm.isVoided ? semantic.textMuted : null,
                            decoration:
                                vm.isVoided ? TextDecoration.lineThrough : null,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitleText,
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                          ),
                        ),
                        if (feeHint != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            feeHint,
                            style: textTheme.labelSmall?.copyWith(
                              color: semantic.textMuted,
                            ),
                          ),
                        ],
                        if (!vm.isVoided &&
                            vm.status ==
                                UnifiedTransactionStatus.needsCurrencyReview &&
                            vm.currencyStatusReason != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            vm.currencyStatusReason!,
                            style: textTheme.labelSmall?.copyWith(
                              color: semantic.warning,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingSm),
                  FinanceAmountText(
                    text: amountDisplay,
                    color: amountColor,
                    isProminent: true,
                    strikethrough: vm.isVoided || vm.isSuperseded,
                    textAlign: TextAlign.end,
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingXs),
              Wrap(
                spacing: SharedDesignTokens.spacingSm,
                runSpacing: SharedDesignTokens.spacingXs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    dateText,
                    style: textTheme.labelSmall
                        ?.copyWith(color: semantic.textMuted),
                  ),
                  DaywellStatusBadge(
                    label: vm.typeLabel,
                    tone: vm.rawEntryType == EntryType.writeOff
                        ? DaywellStatusTone.warning
                        : DaywellStatusTone.info,
                    showIcon: false,
                  ),
                  if (originTag != null)
                    Text(
                      originTag,
                      style: textTheme.labelSmall?.copyWith(
                        color: semantic.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  if (vm.isSuperseded)
                    const DaywellStatusBadge(
                      label: 'Superseded',
                      tone: DaywellStatusTone.info,
                      showIcon: false,
                    )
                  else if (vm.isVoided)
                    const DaywellStatusBadge(
                      label: 'Voided',
                      tone: DaywellStatusTone.error,
                      showIcon: false,
                    )
                  else if (vm.status == UnifiedTransactionStatus.legacyNonEtb)
                    DaywellStatusBadge(
                      label: 'Legacy (${vm.currencyCode ?? 'Non-ETB'})',
                      tone: DaywellStatusTone.warning,
                      showIcon: false,
                    )
                  else if (vm.status ==
                      UnifiedTransactionStatus.needsCurrencyReview)
                    const DaywellStatusBadge(
                      label: 'Legacy · Unclassified',
                      tone: DaywellStatusTone.warning,
                      showIcon: false,
                    ),
                  if (vm.isRefundEntry)
                    const DaywellStatusBadge(
                      label: 'Refund',
                      tone: DaywellStatusTone.success,
                      showIcon: false,
                    )
                  else if (vm.isFullyRefunded)
                    const DaywellStatusBadge(
                      label: 'Refunded',
                      tone: DaywellStatusTone.success,
                      showIcon: false,
                    )
                  else if (vm.isPartiallyRefunded)
                    const DaywellStatusBadge(
                      label: 'Partial Refund',
                      tone: DaywellStatusTone.info,
                      showIcon: false,
                    ),
                  if (vm.isCorrected && !vm.isSuperseded)
                    const DaywellStatusBadge(
                      label: 'Edited',
                      tone: DaywellStatusTone.success,
                      showIcon: false,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildManualSplitPortionRowCard(
    BuildContext context, {
    required UnifiedManualSplitPortionFeedItem item,
    required UnifiedTransactionViewModel parentVm,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final amountDisplay = '-${_formatVmCents(parentVm, item.amountCents)}';
    final amountColor = (item.isVoided || item.isSuperseded)
        ? semantic.textMuted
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

    return Semantics(
      button: true,
      label: '${item.title}, $amountDisplay, $dateText',
      child: DaywellCard(
        borderColor: semantic.divider,
        onTap: () => unawaited(
          _openEntryDetail(
            item.parentEntryId,
            manualPortionIndex: item.portionIndex,
          ),
        ),
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: item.isVoided ? semantic.textMuted : null,
                            decoration: item.isVoided
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitleText,
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                          ),
                        ),
                        if (feeHint != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            feeHint,
                            style: textTheme.labelSmall?.copyWith(
                              color: semantic.textMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingSm),
                  FinanceAmountText(
                    text: amountDisplay,
                    color: amountColor,
                    isProminent: true,
                    strikethrough: item.isVoided || item.isSuperseded,
                    textAlign: TextAlign.end,
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingXs),
              Wrap(
                spacing: SharedDesignTokens.spacingSm,
                runSpacing: SharedDesignTokens.spacingXs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    dateText,
                    style: textTheme.labelSmall
                        ?.copyWith(color: semantic.textMuted),
                  ),
                  DaywellStatusBadge(
                    label: item.typeLabel,
                    tone: DaywellStatusTone.info,
                    showIcon: false,
                  ),
                  Text(
                    '${item.splitBadgeLabel} · From "${item.parentTitle}"',
                    style: textTheme.labelSmall?.copyWith(
                      color: semantic.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (item.isSuperseded)
                    const DaywellStatusBadge(
                      label: 'Superseded',
                      tone: DaywellStatusTone.info,
                      showIcon: false,
                    )
                  else if (item.isVoided)
                    const DaywellStatusBadge(
                      label: 'Voided',
                      tone: DaywellStatusTone.error,
                      showIcon: false,
                    )
                  else if (parentVm.status ==
                      UnifiedTransactionStatus.legacyNonEtb)
                    DaywellStatusBadge(
                      label: 'Legacy (${parentVm.currencyCode ?? 'Non-ETB'})',
                      tone: DaywellStatusTone.warning,
                      showIcon: false,
                    )
                  else if (parentVm.status ==
                      UnifiedTransactionStatus.needsCurrencyReview)
                    const DaywellStatusBadge(
                      label: 'Legacy · Unclassified',
                      tone: DaywellStatusTone.warning,
                      showIcon: false,
                    ),
                  if (item.isCorrected && !item.isSuperseded)
                    const DaywellStatusBadge(
                      label: 'Edited',
                      tone: DaywellStatusTone.success,
                      showIcon: false,
                    ),
                ],
              ),
            ],
          ),
        ),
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
