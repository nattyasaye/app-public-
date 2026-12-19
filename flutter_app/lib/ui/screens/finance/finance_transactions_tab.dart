import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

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

  /// Stable test key for the expandable More Filters trigger.
  static const Key moreFiltersButtonKey =
      ValueKey<String>('tx_more_filters_btn');

  /// Stable test key for the Show Voided switch row.
  static const Key showVoidedSwitchKey =
      ValueKey<String>('tx_show_voided_switch');

  @override
  State<FinanceTransactionsTab> createState() => _FinanceTransactionsTabState();
}

class _FinanceTransactionsTabState extends State<FinanceTransactionsTab> {
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  bool _showVoided = false;
  bool _showLegacyEntries = false;
  bool _showPendingSmsReview = true;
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

    return ColoredBox(
      color: semantic.groupedBackground,
      child: Column(
        children: [
          _buildSearchAndFilterHeader(
            context,
            pendingSmsDraftCount: state.pendingSmsDraftCount,
            hasActiveFilters: hasActiveFilters,
            activeSummary: activeSummary,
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
    required String activeSummary,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;

    final trailingActions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DaywellIconButton(
          icon: DaywellIcons.sms,
          tooltip: pendingSmsDraftCount > 0
              ? 'Needs Review ($pendingSmsDraftCount)'
              : 'Import & Manage SMS',
          isSelected: pendingSmsDraftCount > 0,
          onPressed: () => _openSmsDrafts(context),
        ),
        SizedBox(width: metrics.spacingXs),
        DaywellButton.finance(
          label: '+ Record',
          variant: DaywellFinanceButtonVariant.filled,
          size: DaywellFinanceButtonSize.small,
          onPressed: () => FinanceComposerSheet.show(
            context,
            controller: widget.controller,
          ),
        ),
      ],
    );

    final searchField = DaywellSearchField.finance(
      controller: _searchCtrl,
      hintText: 'Search description, person, category, or account...',
      semanticLabel: 'Search transactions',
      onChanged: _setSearchQuery,
      onCleared: () {
        _searchCtrl.clear();
        _setSearchQuery('');
      },
    );

    final int activeSecondaryCount = _countActiveSecondaryFilters(
      isAllMode: widget.viewMode == FinanceTransactionsViewMode.all,
    );
    final bool filtersActive = _showMoreFilters || activeSecondaryCount > 0;
    final String moreFiltersLabel = _showMoreFilters
        ? 'Less Filters'
        : (activeSecondaryCount > 0
            ? 'More Filters ($activeSecondaryCount)'
            : 'More Filters');

    return DecoratedBox(
      decoration: BoxDecoration(color: semantic.groupedBackground),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              metrics.screenMarginHorizontal,
              metrics.spacingCompact,
              metrics.screenMarginHorizontal,
              metrics.spacingSm,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    final double textScale =
                        MediaQuery.textScalerOf(context).scale(1.0);
                    final bool stackTrailing = constraints.maxWidth < 260.0 ||
                        (constraints.maxWidth < 310.0 && textScale >= 1.5);
                    if (stackTrailing) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          searchField,
                          SizedBox(height: metrics.spacingXs),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: trailingActions,
                          ),
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(child: searchField),
                        SizedBox(width: metrics.spacingXs),
                        trailingActions,
                      ],
                    );
                  },
                ),
                SizedBox(height: metrics.spacingSm),
                DaywellSegmentedControl<String>.finance(
                  semanticLabel: 'Transaction type filter',
                  selectedValue: _activeTypeFilter,
                  onChanged: _setTypeFilter,
                  options: const [
                    DaywellSegmentOption(value: 'all', label: 'All'),
                    DaywellSegmentOption(value: 'expense', label: 'Expense'),
                    DaywellSegmentOption(value: 'income', label: 'Income'),
                    DaywellSegmentOption(value: 'transfer', label: 'Transfer'),
                  ],
                ),
                SizedBox(height: metrics.spacingXs),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: metrics.spacingSm,
                  runSpacing: metrics.spacingXs,
                  children: [
                    Text(
                      activeSummary,
                      style: DaywellTypography.footnote(
                        color: semantic.labelSecondary,
                      ).copyWith(fontFeatures: const [
                        FontFeature.tabularFigures(),
                      ]),
                    ),
                    Wrap(
                      spacing: metrics.spacingXs,
                      runSpacing: metrics.spacingXs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (hasActiveFilters)
                          DaywellButton.finance(
                            label: 'Clear Filters',
                            variant: DaywellFinanceButtonVariant.plain,
                            size: DaywellFinanceButtonSize.small,
                            onPressed: _clearFilters,
                          ),
                        DaywellButton.finance(
                          key: FinanceTransactionsTab.moreFiltersButtonKey,
                          label: moreFiltersLabel,
                          leadingIcon: DaywellIcons.tune,
                          variant: filtersActive
                              ? DaywellFinanceButtonVariant.tinted
                              : DaywellFinanceButtonVariant.gray,
                          size: DaywellFinanceButtonSize.small,
                          onPressed: () {
                            setState(
                              () => _showMoreFilters = !_showMoreFilters,
                            );
                            if (_showMoreFilters &&
                                _scrollCtrl.hasClients &&
                                _scrollCtrl.offset > 0) {
                              unawaited(
                                _scrollCtrl.animateTo(
                                  0,
                                  duration: const Duration(milliseconds: 220),
                                  curve: Curves.easeOutCubic,
                                ),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ),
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

  int _countActiveSecondaryFilters({required bool isAllMode}) {
    var count = 0;
    if (_activeTypeFilter == 'split' ||
        _activeTypeFilter == 'debt' ||
        _activeTypeFilter == 'settlement') {
      count++;
    }
    if (_activeAccountFilter != 'all') count++;
    if (_activeDatePresetFilter != 'all') count++;
    if (isAllMode && _showVoided) count++;
    return count;
  }

  Widget _buildSecondaryFiltersSection(BuildContext context) {
    final metrics = context.daywellMetrics;
    final isAllMode = widget.viewMode == FinanceTransactionsViewMode.all;
    final accountLabel = _resolveSelectedAccountLabel(context);
    final dateLabel = _resolveSelectedDateLabel();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellSegmentedControl<String>.finance(
          semanticLabel: 'Special transaction type filter',
          selectedValue: _activeTypeFilter,
          onChanged: _setTypeFilter,
          options: const [
            DaywellSegmentOption(value: 'split', label: 'Split'),
            DaywellSegmentOption(value: 'debt', label: 'Debt'),
            DaywellSegmentOption(value: 'settlement', label: 'Settlement'),
          ],
        ),
        SizedBox(height: metrics.spacingSm),
        DaywellGroupedSection(
          showSeparators: true,
          separatorIndent:
              DaywellGroupedSection.leadingIconSeparatorIndent(context),
          margin: EdgeInsets.only(bottom: metrics.spacingCompact),
          children: [
            DaywellListRow(
              leadingIcon: DaywellIcons.bank,
              title: 'Account',
              trailingValue: accountLabel,
              showChevron: true,
              onTap: () => unawaited(_pickAccountFilter(context)),
            ),
            DaywellListRow(
              leadingIcon: DaywellIcons.calendar,
              title: 'Date Range',
              trailingValue: dateLabel,
              showChevron: true,
              onTap: () => unawaited(_pickDateFilter(context)),
            ),
            if (isAllMode)
              DaywellSwitchTile.finance(
                key: FinanceTransactionsTab.showVoidedSwitchKey,
                leadingIcon: DaywellIcons.voided,
                title: 'Show Voided',
                value: _showVoided,
                onChanged: (bool val) => setState(() => _showVoided = val),
              ),
          ],
        ),
      ],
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

  String _resolveSelectedDateLabel() {
    switch (_activeDatePresetFilter) {
      case 'today':
        return 'Today';
      case 'yesterday':
        return 'Yesterday';
      case 'this_week':
        return 'Last 7 Days';
      case 'this_month':
        return 'This Month';
      case 'custom':
        final start = _activeCustomStartDate;
        final end = _activeCustomEndDate;
        if (start != null && end != null) {
          return '${SharedDateFormatter.formatGregorianShort(start)} – '
              '${SharedDateFormatter.formatGregorianShort(end)}';
        }
        return 'Custom Range';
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
            DaywellFinanceFeedback.success(
              context,
              clearCurrent: true,
              duration: const Duration(seconds: 2),
              message: summary.hasTransactions
                  ? "Today's Finance transactions confirmed."
                  : 'Confirmed no transactions today.',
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

      if (!_showMoreFilters &&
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
          if (_showMoreFilters) _buildSecondaryFiltersSection(context),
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
              actionLabel: 'Manage SMS',
              onActionPressed: () => _openSmsDrafts(context),
            ),
            SizedBox(height: metrics.spacingCompact),
          ],
          if (hasCloseCard) ...[
            _buildFinanceCloseCard(context),
            SizedBox(height: metrics.spacingMd),
          ],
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
        if (_showMoreFilters) _buildSecondaryFiltersSection(context),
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
            actionLabel: 'Manage SMS',
            onActionPressed: () => _openSmsDrafts(context),
          ),
          SizedBox(height: metrics.spacingCompact),
        ],
        if (hasCloseCard) ...[
          _buildFinanceCloseCard(context),
          SizedBox(height: metrics.spacingCompact),
        ],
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

  IconData _pendingSmsDirectionIcon(UnifiedSmsDraftViewModel vm) {
    return switch (vm.direction) {
      UnifiedFinancialDirection.inflow => DaywellIcons.incomeArrow,
      UnifiedFinancialDirection.outflow => DaywellIcons.expenseArrow,
      UnifiedFinancialDirection.internalTransfer => DaywellIcons.transfer,
      UnifiedFinancialDirection.nonCash => DaywellIcons.sms,
    };
  }

  (String, DaywellFinanceStatusKind) _pendingSmsStatusMeta(
    SmsDraftReviewIssueSummary? issues,
  ) {
    if (issues == null) {
      return ('Needs review', DaywellFinanceStatusKind.warning);
    }
    if (issues.nonLedgerNotice) {
      return ('Notice', DaywellFinanceStatusKind.info);
    }
    if (issues.isMatchedApprovedTransferCounterpart) {
      return ('Already recorded', DaywellFinanceStatusKind.error);
    }
    return switch (issues.severity) {
      SmsDraftReviewSeverity.duplicateOrPair => (
          'Possible duplicate',
          DaywellFinanceStatusKind.warning,
        ),
      SmsDraftReviewSeverity.actionRequired => (
          'Needs attention',
          DaywellFinanceStatusKind.warning,
        ),
      SmsDraftReviewSeverity.warning => (
          issues.amountMismatch ? 'Check amount' : 'Needs review',
          DaywellFinanceStatusKind.warning,
        ),
      SmsDraftReviewSeverity.info || SmsDraftReviewSeverity.ready => (
          'Needs review',
          DaywellFinanceStatusKind.needsReview,
        ),
    };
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
      subtitle: 'Suggested from SMS · Not in balances yet',
      leadingIcon: DaywellIcons.sms,
      badge: DaywellStatusBadge.financeStatus(
        label: 'Drafts',
        kind: DaywellFinanceStatusKind.warning,
        compact: true,
        showIcon: false,
      ),
      isExpanded: _showPendingSmsReview,
      onToggle: () =>
          setState(() => _showPendingSmsReview = !_showPendingSmsReview),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DaywellGroupedSection.finance(
            showSeparators: true,
            separatorIndent: DaywellGroupedSection.leadingIconSeparatorIndent(
              context,
              leadingWidth: 36.0,
            ),
            margin: EdgeInsets.only(bottom: metrics.spacingSm),
            children: [
              for (final vm in pendingSmsDraftVms)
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
                    final (statusBadgeLabel, statusBadgeKind) =
                        _pendingSmsStatusMeta(issues);
                    final amountText =
                        UnifiedTransactionPresenter.formatDraftSignedAmount(vm);
                    final amountColor = _pendingSmsAmountColor(semantic, vm);
                    final dateObj =
                        SharedDateFormatter.tryParseFlexibleToCalendarDate(
                      vm.occurrenceDate,
                    );
                    final dateText = dateObj != null
                        ? SharedDateFormatter.formatDual(
                            dateObj,
                            useAmharic: false,
                          )
                        : vm.occurrenceDate;
                    final isDebtVm =
                        vm.effectiveClassification.isDebtClassification;
                    final subtitleParts = <String>[
                      if (vm.categoryName != null) vm.categoryName!,
                      if (vm.accountsDisplayLabel != null)
                        vm.accountsDisplayLabel!
                      else if (!vm.isNonLedgerNotice)
                        'Select account',
                      if (isDebtVm)
                        vm.reviewedPartyName ??
                            (vm.effectiveClassification
                                    .isSettlementClassification
                                ? 'Select debt'
                                : 'Select person')
                      else if (vm.counterpartyName != null &&
                          vm.counterpartyName != vm.title)
                        vm.counterpartyName!,
                      if (vm.feeCents > 0)
                        '+${FinanceUiFormatters.formatEtbCents(vm.feeCents)} fee',
                    ];
                    return DaywellListRow(
                      key: ValueKey<String>('tx_needs_review_${vm.draftId}'),
                      leading: _TransactionLeadingBadge(
                        icon: _pendingSmsDirectionIcon(vm),
                        accentColor: amountColor,
                      ),
                      title: vm.title,
                      titleMaxLines: 2,
                      subtitle: subtitleParts.join(' · '),
                      supportingWidget: Wrap(
                        spacing: metrics.spacingXs,
                        runSpacing: metrics.spacingXxs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            dateText,
                            style: DaywellTypography.caption1(
                              color: semantic.labelTertiary,
                            ),
                          ),
                          DaywellStatusBadge.financeStatus(
                            label:
                                '${vm.providerDisplayName} · ${vm.typeLabel}',
                            kind: DaywellFinanceStatusKind.info,
                            compact: true,
                            showIcon: false,
                            quiet: true,
                          ),
                          if (vm.hasReviewedSplits)
                            DaywellStatusBadge.financeStatus(
                              label: 'Split (${vm.reviewedSplitCount})',
                              kind: DaywellFinanceStatusKind.info,
                              compact: true,
                              showIcon: false,
                            ),
                          DaywellStatusBadge.financeStatus(
                            label: statusBadgeLabel,
                            kind: statusBadgeKind,
                            compact: true,
                            showIcon: false,
                          ),
                        ],
                      ),
                      trailing: FinanceAmountText(
                        text: amountText,
                        color: amountColor,
                        isProminent: true,
                        textAlign: TextAlign.end,
                      ),
                      showChevron: true,
                      semanticLabel:
                          'SMS draft, ${vm.title}, $amountText, $statusBadgeLabel',
                      onTap: () => _inspectSmsDraft(context, vm.draftId),
                    );
                  },
                ),
            ],
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: DaywellButton.finance(
              label: 'Import & Manage SMS',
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
