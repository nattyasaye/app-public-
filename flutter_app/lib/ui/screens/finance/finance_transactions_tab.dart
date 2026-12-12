import 'dart:async';
import 'package:flutter/material.dart';

import '../../../application/daily_rhythm/daily_rhythm_controller.dart';
import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_models.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../widgets/daily_rhythm_workflow_widgets.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_composer_sheet.dart';
import 'finance_formatters.dart';
import 'finance_sms_drafts_sheet.dart';
import 'people_balances_sheets.dart';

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
  final FinanceTransactionsViewMode viewMode;
  final bool isolateFilterState;
  final VoidCallback? onOpenSmsDrafts;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;

  const FinanceTransactionsTab({
    super.key,
    required this.controller,
    this.dailyRhythmController,
    this.requestedShowVoidedNonce,
    this.viewMode = FinanceTransactionsViewMode.all,
    this.isolateFilterState = false,
    this.onOpenSmsDrafts,
    this.onOpenPeopleBalances,
  });

  @override
  State<FinanceTransactionsTab> createState() => _FinanceTransactionsTabState();
}

class _FinanceTransactionsTabState extends State<FinanceTransactionsTab> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _showVoided = false;
  bool _showLegacyEntries = false;
  bool _showMoreFilters = false;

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

  String _formatVmCents(UnifiedTransactionViewModel vm, int cents) {
    if (vm.isEtb) return FinanceUiFormatters.formatEtbCents(cents);
    return FinanceUiFormatters.formatCurrencyCents(
      cents,
      currencyCode: vm.currencyCode,
    );
  }

  String _formatVmSignedAmount(UnifiedTransactionViewModel vm) {
    if (vm.isMixedCurrency) {
      if (vm.mixedCurrencyLegSummaries.isNotEmpty) {
        return vm.mixedCurrencyLegSummaries
            .map(
              (leg) => FinanceUiFormatters.formatCurrencyCents(
                leg.amountCents,
                currencyCode: leg.currencyCode,
              ),
            )
            .join(' / ');
      }
      return 'Mixed (${vm.touchedCurrencies.join(' / ')})';
    }
    final base = _formatVmCents(vm, vm.amountCents);
    return switch (vm.direction) {
      UnifiedFinancialDirection.inflow => '+$base',
      UnifiedFinancialDirection.outflow => '-$base',
      UnifiedFinancialDirection.internalTransfer ||
      UnifiedFinancialDirection.nonCash =>
        base,
    };
  }

  Color _amountColor(
    DaywellSemanticColors semantic,
    UnifiedTransactionViewModel vm,
  ) {
    if (vm.isVoided || vm.isSuperseded) return semantic.textMuted;
    if (vm.status == UnifiedTransactionStatus.needsCurrencyReview) {
      return semantic.warning;
    }
    return switch (vm.direction) {
      UnifiedFinancialDirection.inflow => semantic.income,
      UnifiedFinancialDirection.outflow => semantic.expense,
      UnifiedFinancialDirection.internalTransfer => semantic.transfer,
      UnifiedFinancialDirection.nonCash => semantic.textPrimary,
    };
  }

  @override
  Widget build(BuildContext context) {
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

    final filtered = _filterViewModels(
      viewModels: viewModels,
      postingsByEntry: postingsByEntry,
    );
    final etbFiltered =
        filtered.where((vm) => vm.isEtb).toList(growable: false);
    final legacyFiltered =
        filtered.where((vm) => !vm.isEtb).toList(growable: false);

    final isAllMode = widget.viewMode == FinanceTransactionsViewMode.all;
    final isLegacyMode =
        widget.viewMode == FinanceTransactionsViewMode.legacyOnly;
    final primaryFiltered = isLegacyMode ? legacyFiltered : etbFiltered;
    final activeLimit = _activeTxDisplayLimit;
    final visibleCount = activeLimit < primaryFiltered.length
        ? activeLimit
        : primaryFiltered.length;
    final visibleVms =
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
          searchHintText:
              'Search description, person, category, or account...',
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
            filtered: primaryFiltered,
            legacyFiltered: legacyFiltered,
            visibleVms: visibleVms,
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
    required List<UnifiedTransactionViewModel> filtered,
    required List<UnifiedTransactionViewModel> legacyFiltered,
    required List<UnifiedTransactionViewModel> visibleVms,
    required int visibleCount,
  }) {
    final isAllMode = widget.viewMode == FinanceTransactionsViewMode.all;
    final isLegacyMode =
        widget.viewMode == FinanceTransactionsViewMode.legacyOnly;
    final hasCloseCard = isAllMode && widget.dailyRhythmController != null;
    final hasActiveFilters = _isAnyActiveFilter || (isAllMode && _showVoided);
    final hasLegacySection = !isLegacyMode && legacyFiltered.isNotEmpty;

    if (visibleVms.isEmpty && !hasLegacySection) {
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
      if (!hasCloseCard && pendingSmsDraftCount == 0) return emptyState;
      return SingleChildScrollView(
        padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (pendingSmsDraftCount > 0) ...[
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
        if (pendingSmsDraftCount > 0) ...[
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
        if (visibleVms.isEmpty)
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
          for (final vm in visibleVms) ...[
            _buildTransactionRowCard(context, vm: vm),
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
            legacyVms: legacyFiltered,
          ),
        ],
      ],
    );
  }

  Widget _buildLegacyEntriesCard(
    BuildContext context, {
    required List<UnifiedTransactionViewModel> legacyVms,
  }) {
    return FinanceCollapsibleCard(
      title: 'Legacy Non-ETB Entries (${legacyVms.length}) · Read-Only',
      subtitle: 'Excluded from ETB totals',
      isExpanded: _showLegacyEntries,
      onToggle: () => setState(() => _showLegacyEntries = !_showLegacyEntries),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final vm in legacyVms) ...[
            _buildTransactionRowCard(context, vm: vm),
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

  List<UnifiedTransactionViewModel> _filterViewModels({
    required List<UnifiedTransactionViewModel> viewModels,
    required Map<String, List<PostingModel>> postingsByEntry,
  }) {
    final today = CalendarDate.today();
    final query = _activeSearchQuery.trim().toLowerCase();
    final activeAccFilter = _activeAccountFilter;
    final activeType = _activeTypeFilter;

    final list = viewModels.where((vm) {
      switch (widget.viewMode) {
        case FinanceTransactionsViewMode.all:
          if (!_showVoided && vm.isVoided) return false;
        case FinanceTransactionsViewMode.voidedOnly:
          if (!vm.isVoided) return false;
        case FinanceTransactionsViewMode.legacyOnly:
          break;
      }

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
      return dateCmp != 0 ? dateCmp : b.createdAt.compareTo(a.createdAt);
    });
    return list;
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
        onTap: () => _openTransactionDetailSheet(context, initialEntryId: vm.entryId),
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
                            decoration: vm.isVoided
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
                    style:
                        textTheme.labelSmall?.copyWith(color: semantic.textMuted),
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

  DebtTimelineItem? _findDebtTimelineItem(String debtId) {
    final summary = widget.controller.peopleBalancesSummary;
    for (final p in summary.people) {
      for (final candidate in [
        ...p.activeEtbDebts,
        ...p.settledOrClosedDebts,
        ...p.excludedHistoricalOrNonEtbDebts,
      ]) {
        if (candidate.debt.id == debtId) return candidate;
      }
    }
    for (final candidate in [
      ...summary.unassignedEtbRecords,
      ...summary.unassignedReceivables,
      ...summary.excludedHistoricalOrNonEtbDebts,
    ]) {
      if (candidate.debt.id == debtId) return candidate;
    }
    return null;
  }

  Future<void> _openTransactionDetailSheet(
    BuildContext context, {
    required String initialEntryId,
  }) async {
    var activeEntryId = initialEntryId;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            return ListenableBuilder(
              listenable: widget.controller,
              builder: (ctx, _) {
                final state = widget.controller.state;
                final vm = UnifiedTransactionPresenter.presentEntry(
                  entryId: activeEntryId,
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
                if (vm == null) {
                  return Padding(
                    padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const DaywellStatusBanner(
                          message: 'This transaction is no longer available.',
                          tone: DaywellStatusTone.warning,
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingSm),
                        DaywellButton(
                          label: 'Close',
                          onPressed: () => Navigator.of(sheetCtx).pop(),
                        ),
                      ],
                    ),
                  );
                }

                final entry = state.journalEntries
                    .where((e) => e.id == vm.entryId)
                    .firstOrNull;
                final semantic = ctx.daywellColors;
                final textTheme = Theme.of(ctx).textTheme;
                final amountDisplay = _formatVmSignedAmount(vm);
                final amountColor = _amountColor(semantic, vm);

                final dateObj = SharedDateFormatter.tryParseFlexibleToCalendarDate(
                  vm.occurrenceDate,
                );
                final dateText = dateObj != null
                    ? SharedDateFormatter.formatDual(dateObj, useAmharic: false)
                    : vm.occurrenceDate;

                final refundSummary = entry == null
                    ? null
                    : DoubleEntryEngine.getExpenseRefundSummary(
                        originalEntryId: entry.id,
                        entries: state.journalEntries,
                        postings: state.postings,
                        accounts: state.accounts,
                        debts: state.debts,
                        allocations: state.settlementAllocations,
                      );

                final assignableItem = vm.assignableDebtIds.isNotEmpty
                    ? _findDebtTimelineItem(vm.assignableDebtIds.first)
                    : null;
                final settleableItem = vm.settleableDebtIds.isNotEmpty
                    ? _findDebtTimelineItem(vm.settleableDebtIds.first)
                    : null;
                final editableDebtItem = vm.editableDebtIds.isNotEmpty
                    ? _findDebtTimelineItem(vm.editableDebtIds.first)
                    : null;

                return Padding(
                  padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Section A — Summary
                        Wrap(
                          spacing: SharedDesignTokens.spacingSm,
                          runSpacing: SharedDesignTokens.spacingXs,
                          children: [
                            DaywellStatusBadge(
                              label: vm.typeLabel,
                              tone: DaywellStatusTone.info,
                              showIcon: false,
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
                              ),
                            if (vm.isCorrected && !vm.isSuperseded)
                              const DaywellStatusBadge(
                                label: 'Edited',
                                tone: DaywellStatusTone.success,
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
                          ],
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    vm.title,
                                    style: textTheme.titleLarge?.copyWith(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    dateText,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: semantic.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            DaywellIconButton(
                              icon: Icons.close,
                              tooltip: 'Close',
                              onPressed: () => Navigator.of(sheetCtx).pop(),
                            ),
                          ],
                        ),
                        const SizedBox(height: SharedDesignTokens.spacingSm),
                        DaywellCard(
                          color: semantic.surfaceSubtle,
                          borderColor: semantic.border,
                          padding: const EdgeInsets.all(
                            SharedDesignTokens.spacingCompact,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Amount',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: semantic.textMuted,
                                    ),
                                  ),
                                  Text(
                                    switch (vm.direction) {
                                      UnifiedFinancialDirection.inflow =>
                                        'Money In',
                                      UnifiedFinancialDirection.outflow =>
                                        'Money Out',
                                      UnifiedFinancialDirection
                                            .internalTransfer =>
                                        'Internal Transfer',
                                      UnifiedFinancialDirection.nonCash =>
                                        'Non-Cash Record',
                                    },
                                    style: textTheme.bodySmall?.copyWith(
                                      color: semantic.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              FinanceAmountText(
                                text: amountDisplay,
                                color: amountColor,
                                isHero: true,
                                strikethrough: vm.isVoided || vm.isSuperseded,
                              ),
                            ],
                          ),
                        ),
                        if (vm.isSuperseded) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          const DaywellStatusBanner(
                            title: 'Superseded Entry',
                            message:
                                'Replaced by a newer entry. Audit history is preserved.',
                            tone: DaywellStatusTone.info,
                          ),
                        ] else if (vm.isVoided) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          DaywellStatusBanner(
                            title: 'Voided Entry',
                            message: vm.voidReason?.trim().isNotEmpty == true
                                ? vm.voidReason!
                                : 'Marked void',
                            tone: DaywellStatusTone.warning,
                          ),
                        ],
                        if (!vm.isVoided && vm.isLegacyReadOnly) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          DaywellStatusBanner(
                            title: vm.status ==
                                    UnifiedTransactionStatus.legacyNonEtb
                                ? 'Legacy (${vm.currencyCode ?? 'Non-ETB'}) · Read-Only'
                                : 'Legacy Record · Read-Only',
                            message: vm.currencyStatusReason ??
                                'Preserved with original amounts and excluded from ETB totals. Editing is disabled.',
                            tone: DaywellStatusTone.warning,
                          ),
                        ],

                        // Section B — Transaction Information
                        const SizedBox(height: SharedDesignTokens.spacingMd),
                        DaywellCard(
                          borderColor: semantic.divider,
                          padding: const EdgeInsets.all(
                            SharedDesignTokens.spacingCompact,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Transaction information',
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(
                                height: SharedDesignTokens.spacingXs,
                              ),
                              if ((vm.transactionType ==
                                          UnifiedTransactionType.transfer ||
                                      vm.transactionType ==
                                          UnifiedTransactionType
                                              .smsSplitTransfer) &&
                                  (vm.sourceAccountName != null ||
                                      vm.destinationAccountName != null)) ...[
                                if (vm.sourceAccountName != null)
                                  FinanceMetricRow(
                                    label: 'From account',
                                    value: vm.sourceAccountName!,
                                  ),
                                if (vm.destinationAccountName != null)
                                  FinanceMetricRow(
                                    label: 'To account',
                                    value: vm.destinationAccountName!,
                                  ),
                              ] else if (vm.accountsDisplayLabel != null)
                                FinanceMetricRow(
                                  label: vm.involvedAccounts.length > 1
                                      ? 'Accounts'
                                      : 'Account',
                                  value: vm.accountsDisplayLabel!,
                                ),
                              if (vm.accountMovementDate != vm.occurrenceDate)
                                FinanceMetricRow(
                                  label: 'Account movement',
                                  value: vm.accountMovementDate,
                                ),
                              if (vm.categoryName != null)
                                FinanceMetricRow(
                                  label: 'Category',
                                  value: vm.categoryName!,
                                ),
                              if (vm.counterpartyName != null ||
                                  vm.isUnassignedReceivable ||
                                  vm.debtId != null)
                                FinanceMetricRow(
                                  label: 'Person',
                                  value: vm.counterpartyName ??
                                      'Unassigned (To Identify)',
                                ),
                              if (vm.debtPrincipalCents != null)
                                FinanceMetricRow(
                                  label: 'Debt principal',
                                  value: _formatVmCents(
                                    vm,
                                    vm.debtPrincipalCents!,
                                  ),
                                ),
                              if (vm.debtOutstandingCents != null)
                                FinanceMetricRow(
                                  label: 'Outstanding balance',
                                  value: _formatVmCents(
                                    vm,
                                    vm.debtOutstandingCents!,
                                  ),
                                ),
                              if (vm.debtDueDate != null)
                                FinanceMetricRow(
                                  label: 'Due date',
                                  value: vm.debtDueDate!,
                                ),
                              if (vm.commitmentTitle != null)
                                FinanceMetricRow(
                                  label: 'Commitment',
                                  value: vm.commitmentTitle!,
                                ),
                              if (vm.personalExpenseCents != null &&
                                  vm.receivableCents != null) ...[
                                FinanceMetricRow(
                                  label: 'Personal expense',
                                  value: _formatVmCents(
                                    vm,
                                    vm.personalExpenseCents!,
                                  ),
                                ),
                                FinanceMetricRow(
                                  label: 'Receivable portion',
                                  value: _formatVmCents(
                                    vm,
                                    vm.receivableCents!,
                                  ),
                                ),
                              ],
                              if (vm.interestCents > 0 && !vm.isMixedCurrency)
                                FinanceMetricRow(
                                  label: 'Interest',
                                  value: _formatVmCents(vm, vm.interestCents),
                                ),
                              if (vm.feeCents > 0 && !vm.isMixedCurrency)
                                FinanceMetricRow(
                                  label: (vm.transactionType ==
                                              UnifiedTransactionType.lend ||
                                          vm.transactionType ==
                                              UnifiedTransactionType
                                                  .smsSplitReceivable)
                                      ? 'Your bank fee'
                                      : 'Transaction fee',
                                  value: vm.feeCategoryName != null
                                      ? '${_formatVmCents(vm, vm.feeCents)} (${vm.feeCategoryName})'
                                      : _formatVmCents(vm, vm.feeCents),
                                ),
                              if (vm.description.trim().isNotEmpty &&
                                  vm.description != vm.title)
                                FinanceMetricRow(
                                  label: 'Description',
                                  value: vm.description,
                                ),
                              if (vm.legacyNote != null)
                                FinanceMetricRow(
                                  label: 'Note',
                                  value: vm.legacyNote!,
                                ),
                            ],
                          ),
                        ),

                        // Fee / Refund Breakdown Cards
                        if (vm.feeCents > 0 && !vm.isMixedCurrency) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          _buildFeeBreakdownCard(ctx, vm),
                        ],
                        if (vm.refundedCents > 0) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          DaywellStatusBanner(
                            tone: DaywellStatusTone.info,
                            message:
                                'Refunded so far: ${_formatVmCents(vm, vm.refundedCents)} of ${_formatVmCents(vm, vm.principalCents)} principal (${_formatVmCents(vm, vm.remainingRefundableCents)} remaining refundable${vm.feeCents > 0 ? '; excludes ${_formatVmCents(vm, vm.feeCents)} fee' : ''}).',
                          ),
                        ],

                        // Section C — Original Payment & Split Context
                        if (vm.smsContext != null || vm.splitGroup != null) ...[
                          const SizedBox(height: SharedDesignTokens.spacingMd),
                          _buildOriginalPaymentAndSplitCard(
                            ctx,
                            vm: vm,
                            onSelectSibling: (siblingEntryId) {
                              setSheetState(() {
                                activeEntryId = siblingEntryId;
                              });
                            },
                          ),
                        ],

                        if (!vm.isVoided &&
                            !vm.isLegacyReadOnly &&
                            !vm.canEdit &&
                            vm.editDisabledReason != null) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          DaywellStatusBanner(
                            title: 'Direct Correction Unavailable',
                            message: vm.editDisabledReason!,
                            tone: DaywellStatusTone.info,
                          ),
                        ],

                        // Section D — Contextual Actions
                        const SizedBox(height: SharedDesignTokens.spacingMd),
                        Wrap(
                          spacing: SharedDesignTokens.spacingSm,
                          runSpacing: SharedDesignTokens.spacingSm,
                          children: [
                            if (vm.canOpenInPeopleBalances &&
                                widget.onOpenPeopleBalances != null)
                              DaywellButton(
                                label: 'Open in People & Balances',
                                leadingIcon: Icons.people_outline,
                                variant: DaywellButtonVariant.outlined,
                                onPressed: () {
                                  Navigator.of(sheetCtx).pop();
                                  widget.onOpenPeopleBalances!(
                                    partyId: vm.partyId,
                                    debtId: vm.debtId,
                                  );
                                },
                              ),
                            if (vm.canAssignPerson && assignableItem != null)
                              DaywellButton(
                                label: 'Assign Person',
                                leadingIcon: Icons.person_add_outlined,
                                variant: DaywellButtonVariant.secondary,
                                onPressed: () =>
                                    PeopleBalancesSheets.showAssignPersonSheet(
                                  ctx,
                                  controller: widget.controller,
                                  item: assignableItem,
                                ),
                              ),
                            if (vm.canSettle && settleableItem != null)
                              DaywellButton(
                                label: 'Settle',
                                leadingIcon: Icons.payments_outlined,
                                variant: DaywellButtonVariant.primary,
                                onPressed: () =>
                                    PeopleBalancesSheets.showCashSettlementSheet(
                                  ctx,
                                  controller: widget.controller,
                                  item: settleableItem,
                                ),
                              ),
                            if (vm.canEditDebtInfo && editableDebtItem != null)
                              DaywellButton(
                                label: 'Edit Debt Information',
                                leadingIcon: Icons.edit_note_outlined,
                                variant: DaywellButtonVariant.outlined,
                                onPressed: () => PeopleBalancesSheets
                                    .showEditDebtMetadataSheet(
                                  ctx,
                                  controller: widget.controller,
                                  item: editableDebtItem,
                                ),
                              ),
                            if (vm.canEdit && entry != null)
                              DaywellButton(
                                label: 'Correct / Edit',
                                leadingIcon: Icons.edit_outlined,
                                variant: DaywellButtonVariant.secondary,
                                onPressed: () {
                                  Navigator.of(sheetCtx).pop();
                                  FinanceComposerSheet.show(
                                    context,
                                    controller: widget.controller,
                                    editingEntry: entry,
                                  );
                                },
                              ),
                            if (vm.canRefund &&
                                entry != null &&
                                refundSummary != null)
                              DaywellButton(
                                label: 'Refund Expense',
                                leadingIcon: Icons.undo_outlined,
                                variant: DaywellButtonVariant.outlined,
                                onPressed: () async {
                                  Navigator.of(sheetCtx).pop();
                                  await _openExpenseRefundSheet(
                                    context,
                                    entry: entry,
                                    summary: refundSummary,
                                  );
                                },
                              ),
                            if (vm.canVoid && entry != null)
                              DaywellButton(
                                label: 'Void Entry',
                                leadingIcon: Icons.block,
                                variant: DaywellButtonVariant.destructive,
                                onPressed: () async {
                                  Navigator.of(sheetCtx).pop();
                                  await _promptVoidReason(context, entry);
                                },
                              )
                            else if (vm.canRestore && entry != null)
                              DaywellButton(
                                label: 'Restore Entry',
                                leadingIcon: Icons.restore,
                                variant: DaywellButtonVariant.primary,
                                onPressed: () async {
                                  Navigator.of(sheetCtx).pop();
                                  await widget.controller
                                      .unvoidJournalEntry(entry.id);
                                  final err =
                                      widget.controller.state.errorMessage;
                                  if (err != null && context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(err)),
                                    );
                                  }
                                },
                              )
                            else if (vm.isVoided &&
                                vm.restoreDisabledReason != null)
                              Text(
                                vm.restoreDisabledReason!,
                                style: textTheme.bodySmall?.copyWith(
                                  color: semantic.textMuted,
                                ),
                              ),
                          ],
                        ),

                        // Section E — Accounting Details (Collapsed by Default)
                        const SizedBox(height: SharedDesignTokens.spacingMd),
                        ExpansionTile(
                          initiallyExpanded: false,
                          tilePadding: EdgeInsets.zero,
                          childrenPadding: const EdgeInsets.only(
                            top: SharedDesignTokens.spacingXs,
                          ),
                          title: Text(
                            'Accounting details',
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          subtitle: Text(
                            '${vm.accountingLines.length} balanced debit/credit line(s)',
                            style: textTheme.bodySmall?.copyWith(
                              color: semantic.textSecondary,
                            ),
                          ),
                          children: [
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Padding(
                                padding: const EdgeInsets.only(
                                  bottom: SharedDesignTokens.spacingXs,
                                ),
                                child: Text(
                                  'Entry ID: ${vm.entryId} · Type: ${vm.rawEntryType.name}'
                                  '${vm.correctionLineageIds.length > 1 || vm.supersededByEntryId != null ? '\nLineage: ${vm.correctionLineageIds.join(' → ')}${vm.supersededByEntryId != null ? ' (Superseded by ${vm.supersededByEntryId})' : ''}' : ''}',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: semantic.textMuted,
                                  ),
                                ),
                              ),
                            ),
                            for (final line in vm.accountingLines) ...[
                              DaywellCard(
                                borderColor: semantic.divider,
                                padding: const EdgeInsets.all(
                                  SharedDesignTokens.spacingCompact,
                                ),
                                child: Row(
                                  children: [
                                    DaywellStatusBadge(
                                      label: line.direction ==
                                              PostingDirection.debit
                                          ? 'DR'
                                          : 'CR',
                                      tone: line.direction ==
                                              PostingDirection.debit
                                          ? DaywellStatusTone.info
                                          : DaywellStatusTone.success,
                                      showIcon: false,
                                    ),
                                    const SizedBox(
                                      width: SharedDesignTokens.spacingSm,
                                    ),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            line.accountName,
                                            style: textTheme.bodyMedium
                                                ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          if (line.categoryName != null ||
                                              line.isFeePosting)
                                            Text(
                                              [
                                                if (line.categoryName != null)
                                                  line.categoryName!,
                                                if (line.isFeePosting) 'Fee',
                                              ].join(' · '),
                                              style: textTheme.bodySmall
                                                  ?.copyWith(
                                                color: semantic.textSecondary,
                                              ),
                                            ),
                                          if (line.note != null &&
                                              line.note!.isNotEmpty)
                                            Text(
                                              line.note!,
                                              style:
                                                  textTheme.bodySmall?.copyWith(
                                                color: semantic.textMuted,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    FinanceAmountText(
                                      text: line.currencyCode == 'ETB'
                                          ? FinanceUiFormatters.formatEtbCents(
                                              line.amountCents,
                                            )
                                          : FinanceUiFormatters
                                              .formatCurrencyCents(
                                              line.amountCents,
                                              currencyCode: line.currencyCode,
                                            ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(
                                height: SharedDesignTokens.spacingXs,
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildFeeBreakdownCard(
    BuildContext context,
    UnifiedTransactionViewModel vm,
  ) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;

    if (vm.transactionType == UnifiedTransactionType.transfer ||
        vm.transactionType == UnifiedTransactionType.smsSplitTransfer) {
      return DaywellCard(
        borderColor: semantic.divider,
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Transfer Fee Breakdown',
              style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            FinanceMetricRow(
              label: 'Destination credited',
              value: _formatVmCents(vm, vm.principalCents),
            ),
            FinanceMetricRow(
              label: 'Transfer fee',
              value: _formatVmCents(vm, vm.feeCents),
            ),
            Divider(color: semantic.divider),
            FinanceMetricRow(
              label: 'Source debited',
              value: _formatVmCents(vm, vm.totalOutflowCents),
              emphasize: true,
            ),
          ],
        ),
      );
    }

    if (vm.transactionType == UnifiedTransactionType.lend ||
        vm.transactionType == UnifiedTransactionType.smsSplitReceivable) {
      return DaywellCard(
        borderColor: semantic.divider,
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Receivable & Transfer Fee Breakdown',
              style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            FinanceMetricRow(
              label: 'Friend owes',
              value: _formatVmCents(vm, vm.principalCents),
            ),
            FinanceMetricRow(
              label: 'Your personal bank fee',
              value: _formatVmCents(vm, vm.feeCents),
            ),
            Divider(color: semantic.divider),
            FinanceMetricRow(
              label: 'Bank debited',
              value: _formatVmCents(vm, vm.totalOutflowCents),
              emphasize: true,
            ),
          ],
        ),
      );
    }

    if (vm.direction == UnifiedFinancialDirection.outflow) {
      return DaywellCard(
        borderColor: semantic.divider,
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Expense Fee Breakdown',
              style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            FinanceMetricRow(
              label: 'Principal',
              value: _formatVmCents(vm, vm.principalCents),
            ),
            FinanceMetricRow(
              label: 'Fee',
              value: _formatVmCents(vm, vm.feeCents),
            ),
            Divider(color: semantic.divider),
            FinanceMetricRow(
              label: 'Total deduction',
              value: _formatVmCents(vm, vm.totalOutflowCents),
              emphasize: true,
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildOriginalPaymentAndSplitCard(
    BuildContext context, {
    required UnifiedTransactionViewModel vm,
    required ValueChanged<String> onSelectSibling,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final sms = vm.smsContext;
    final split = vm.splitGroup;

    return DaywellCard(
      borderColor: semantic.border,
      padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Original payment & split context',
            style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (sms != null) ...[
            const SizedBox(height: SharedDesignTokens.spacingXs),
            FinanceMetricRow(
              label: 'SMS provider',
              value: sms.providerDisplayName,
            ),
            if (sms.transactionDateIso != null)
              FinanceMetricRow(
                label: 'SMS date',
                value: sms.transactionDateIso!,
              ),
            FinanceMetricRow(
              label: 'Original payment',
              value: sms.parsedFeeCents > 0
                  ? '${FinanceUiFormatters.formatEtbCents(sms.parsedTotalCents)} (Principal ${FinanceUiFormatters.formatEtbCents(sms.parsedPrincipalCents)} + Fee ${FinanceUiFormatters.formatEtbCents(sms.parsedFeeCents)})'
                  : FinanceUiFormatters.formatEtbCents(sms.parsedTotalCents),
            ),
            if (sms.transactionReference != null)
              FinanceMetricRow(
                label: 'Reference',
                value: sms.transactionReference!,
              ),
            if (sms.rawSmsText != null && sms.rawSmsText!.isNotEmpty)
              ExpansionTile(
                initiallyExpanded: false,
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(
                  bottom: SharedDesignTokens.spacingXs,
                ),
                title: Text(
                  'Original SMS message',
                  style: textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: semantic.textSecondary,
                  ),
                ),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SelectableText(
                      sms.rawSmsText!,
                      style: textTheme.bodySmall?.copyWith(
                        color: semantic.textSecondary,
                      ),
                    ),
                  ),
                ],
              )
            else
              Padding(
                padding: const EdgeInsets.only(
                  top: SharedDesignTokens.spacingXs,
                ),
                child: Text(
                  'Original SMS text is unavailable for this entry.',
                  style: textTheme.bodySmall?.copyWith(
                    color: semantic.textMuted,
                  ),
                ),
              ),
          ],
          if (split != null) ...[
            if (sms != null) Divider(color: semantic.divider),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    split.kind == UnifiedSplitGroupKind.smsSplit
                        ? 'Split portions (${split.portionIndex + 1} of ${split.totalPortions})'
                        : 'Manual split portions (${split.portions.length})',
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  'Total ${_formatVmCents(vm, split.totalOutflowCents)}',
                  style: textTheme.bodySmall?.copyWith(
                    color: semantic.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            for (final portion in split.portions) ...[
              _buildSplitPortionTile(
                context,
                vm: vm,
                portion: portion,
                onSelectSibling: onSelectSibling,
              ),
              const SizedBox(height: SharedDesignTokens.spacingXs),
            ],
            if (split.hasUnavailableSiblings)
              Text(
                'Some sibling entries in this split could not be resolved.',
                style: textTheme.labelSmall?.copyWith(color: semantic.textMuted),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildSplitPortionTile(
    BuildContext context, {
    required UnifiedTransactionViewModel vm,
    required UnifiedSplitPortionSummary portion,
    required ValueChanged<String> onSelectSibling,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final isNavigable =
        portion.available && portion.entryId != null && !portion.isCurrentEntry;
    final subtitleParts = <String>[
      portion.typeLabel,
      if (portion.categoryName != null) portion.categoryName!,
      if (portion.partyName != null) portion.partyName!,
      if (portion.isUnassignedReceivable) 'Unassigned',
      if (portion.feeCents > 0) 'Fee ${_formatVmCents(vm, portion.feeCents)}',
    ];
    final subtitle = portion.available
        ? subtitleParts.join(' · ')
        : 'Unavailable — original sibling entry could not be resolved';

    return Material(
      color: portion.isCurrentEntry ? semantic.surfaceSubtle : semantic.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        side: BorderSide(
          color: portion.isCurrentEntry ? semantic.primary : semantic.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: isNavigable ? () => onSelectSibling(portion.entryId!) : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: SharedDesignTokens.spacingSm,
              vertical: SharedDesignTokens.spacingXs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        portion.title,
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: textTheme.labelSmall?.copyWith(
                          color: semantic.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: SharedDesignTokens.spacingSm),
                FinanceAmountText(
                  text: _formatVmCents(vm, portion.principalCents),
                ),
                if (portion.isCurrentEntry) ...[
                  const SizedBox(width: SharedDesignTokens.spacingXs),
                  const DaywellStatusBadge(
                    label: 'Current',
                    tone: DaywellStatusTone.info,
                    showIcon: false,
                  ),
                ] else if (!portion.available) ...[
                  const SizedBox(width: SharedDesignTokens.spacingXs),
                  const DaywellStatusBadge(
                    label: 'Unavailable',
                    tone: DaywellStatusTone.warning,
                    showIcon: false,
                  ),
                ] else if (isNavigable) ...[
                  const SizedBox(width: SharedDesignTokens.spacingXs),
                  Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: semantic.textMuted,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _promptVoidReason(
    BuildContext context,
    JournalEntryModel entry,
  ) async {
    final reasonCtrl = TextEditingController();
    Widget buildDialog(BuildContext dialogCtx) {
      return AlertDialog(
        scrollable: true,
        title: const Text('Void Ledger Entry'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Voiding "${entry.description}" reverses its balance effect without deleting audit history.',
            ),
            const SizedBox(height: SharedDesignTokens.spacingCompact),
            DaywellTextField(
              controller: reasonCtrl,
              label: 'Void Reason',
              hintText: 'e.g. Duplicate entry or cancelled payment',
            ),
          ],
        ),
        actions: [
          DaywellButton(
            label: 'Cancel',
            variant: DaywellButtonVariant.text,
            size: DaywellButtonSize.compact,
            onPressed: () => Navigator.of(dialogCtx).pop(),
          ),
          DaywellButton(
            label: 'Void',
            variant: DaywellButtonVariant.destructive,
            size: DaywellButtonSize.compact,
            onPressed: () async {
              final reason = reasonCtrl.text.trim().isEmpty
                  ? 'Voided by user'
                  : reasonCtrl.text.trim();
              Navigator.of(dialogCtx).pop();
              await widget.controller.voidJournalEntry(entry.id, reason);
              final err = widget.controller.state.errorMessage;
              if (err != null && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(err)),
                );
              }
            },
          ),
        ],
      );
    }

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => FinanceModalDisposeScope(
        disposables: [reasonCtrl],
        child: buildDialog(dialogCtx),
      ),
    );
  }

  Future<void> _openExpenseRefundSheet(
    BuildContext context, {
    required JournalEntryModel entry,
    required ExpenseRefundSummary summary,
  }) async {
    final state = widget.controller.state;
    final spendableAccounts = state.activeEtbSpendableAccounts;
    if (spendableAccounts.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No active ETB liquid or credit card account available to receive the refund.',
            ),
          ),
        );
      }
      return;
    }

    String selectedAccountId = spendableAccounts.any(
      (a) => a.id == summary.originalAccountId,
    )
        ? summary.originalAccountId!
        : spendableAccounts.first.id;
    final amountCtrl = TextEditingController(
      text: FinanceUiFormatters.formatCentsAsInput(
        summary.remainingRefundableCents,
      ),
    );
    final minDate = SharedDateFormatter.parseFlexibleToCalendarDate(
      summary.originalOccurrenceDate ?? entry.occurrenceDate,
    );
    var refundDate = CalendarDate.today();
    if (refundDate.jdn < minDate.jdn) {
      refundDate = minDate;
    }
    String? validationError;
    var isSaving = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) {
        final body = StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final semantic = Theme.of(sheetCtx).brightness == Brightness.dark
                ? const DaywellSemanticColors.dark()
                : const DaywellSemanticColors.light();
            final textTheme = Theme.of(sheetCtx).textTheme;

            return Padding(
              padding: EdgeInsets.only(
                left: SharedDesignTokens.spacingMd,
                right: SharedDesignTokens.spacingMd,
                top: SharedDesignTokens.spacingMd,
                bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom +
                    SharedDesignTokens.spacingMd,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Refund Expense',
                            style: textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        DaywellIconButton(
                          icon: Icons.close,
                          tooltip: 'Close',
                          onPressed: () => Navigator.of(sheetCtx).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingXs),
                    Text(
                      '${DoubleEntryEngine.resolveDescriptionPreservingLegacyNote(description: entry.description, legacyNote: DoubleEntryEngine.resolveUnambiguousHistoricalPostingNote(state.postings.where((p) => p.entryId == entry.id).toList()))} · Remaining refundable: ${FinanceUiFormatters.formatEtbCents(summary.remainingRefundableCents)}',
                      style: textTheme.bodySmall?.copyWith(
                        color: semantic.textSecondary,
                      ),
                    ),
                    if (summary.originalFeeCents > 0) ...[
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      DaywellStatusBanner(
                        tone: DaywellStatusTone.info,
                        message:
                            'Maximum normal refund is principal only (${FinanceUiFormatters.formatEtbCents(summary.originalAmountCents)}). Bank fee (${FinanceUiFormatters.formatEtbCents(summary.originalFeeCents)}) is excluded.',
                      ),
                    ],
                    if (validationError != null) ...[
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      DaywellStatusBanner(
                        message: validationError!,
                        tone: DaywellStatusTone.error,
                        onDismiss: () =>
                            setSheetState(() => validationError = null),
                      ),
                    ],
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellDropdownField<String>(
                      label: 'Refund To Account',
                      value: selectedAccountId,
                      items: [
                        for (final acc in spendableAccounts)
                          DropdownMenuItem(
                            value: acc.id,
                            child: Text(
                              '${acc.name} (${FinanceUiFormatters.formatEtbCents(state.getAccountBalanceCents(acc))})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setSheetState(() => selectedAccountId = val);
                        }
                      },
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellTextField(
                      controller: amountCtrl,
                      label: 'Refund Amount (ETB)',
                      hintText: '0.00',
                      isRequired: true,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    Wrap(
                      spacing: SharedDesignTokens.spacingSm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Refund Date: ${SharedDateFormatter.formatDual(refundDate, useAmharic: false)}',
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                          ),
                        ),
                        DaywellButton(
                          label: 'Pick Date',
                          variant: DaywellButtonVariant.text,
                          size: DaywellButtonSize.compact,
                          onPressed: () async {
                            final picked =
                                await FinanceUiFormatters.pickCalendarDate(
                              sheetCtx,
                              initialDate: refundDate,
                              firstDate: minDate,
                            );
                            if (picked != null && sheetCtx.mounted) {
                              setSheetState(() => refundDate = picked);
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingMd),
                    DaywellButton(
                      label: 'Record Expense Refund',
                      leadingIcon: Icons.undo_outlined,
                      isLoading: isSaving,
                      fullWidth: true,
                      onPressed: isSaving
                          ? null
                          : () async {
                              final refundCents =
                                  FinanceUiFormatters.parseEtbToCents(
                                amountCtrl.text,
                              );
                              if (refundCents == null || refundCents <= 0) {
                                setSheetState(() {
                                  validationError =
                                      'Enter a refund amount greater than 0.';
                                });
                                return;
                              }
                              if (refundCents >
                                  summary.remainingRefundableCents) {
                                setSheetState(() {
                                  validationError =
                                      'Refund exceeds remaining refundable balance (${FinanceUiFormatters.formatEtbCents(summary.remainingRefundableCents)}).';
                                });
                                return;
                              }
                              setSheetState(() {
                                isSaving = true;
                                validationError = null;
                              });
                              final created =
                                  await widget.controller.recordExpenseRefund(
                                originalEntryId: entry.id,
                                refundAccountId: selectedAccountId,
                                refundCents: refundCents,
                                date: refundDate,
                              );
                              if (!sheetCtx.mounted) return;
                              if (created == null) {
                                setSheetState(() {
                                  isSaving = false;
                                  validationError =
                                      widget.controller.state.errorMessage ??
                                          'Could not record refund.';
                                });
                                return;
                              }
                              Navigator.of(sheetCtx).pop();
                            },
                    ),
                  ],
                ),
              ),
            );
          },
        );
        return FinanceModalDisposeScope(
          disposables: [amountCtrl],
          child: body,
        );
      },
    );
  }
}
