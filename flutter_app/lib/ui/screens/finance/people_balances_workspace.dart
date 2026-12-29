import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../widgets/finance/finance_modal_theme.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/finance/finance_transaction_detail_sheet.dart';
import '../../widgets/finance/people_balances_cards.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'people_balances_sheets.dart';

enum PeopleBalancesSection {
  overview,
  people,
  allRecords,
  unassigned,
  archivedPeople,
  historical,
}

enum _PersonDirectoryFilter {
  all,
  openBalances,
  oweMe,
  iOwe,
  overdue,
}

enum _AllRecordsFilter {
  all,
  active,
  closed,
  receivables,
  payables,
  overdue,
  openingBalances,
  smsSplit,
}

/// Stage P5 People & Balances unified workspace integrated under
/// [FinanceDestination.debtsParties].
///
/// Consumes P4 projections from [FinanceController.peopleBalancesSummary]
/// directly without re-computing debt balances or offsetting receivables and
/// payables.
typedef PeopleBalancesBackHandler = ({
  bool Function() hasBackTarget,
  bool Function() handleBack,
});

typedef PeopleBalancesFocusRequest = ({
  String? partyId,
  String? debtId,
  int nonce,
});

typedef _PeopleNavItem = ({
  PeopleBalancesSection section,
  String label,
  IconData icon,
  int count,
});

class PeopleBalancesWorkspace extends StatefulWidget {
  final FinanceController controller;
  final ValueChanged<PeopleBalancesBackHandler?>? onRegisterBackHandler;
  final VoidCallback? onBackNavigationStateChanged;
  final bool showControllerErrorBanner;
  final PeopleBalancesFocusRequest? requestedFocus;
  final VoidCallback? onOpenSmsDrafts;
  final void Function(String draftId)? onInspectSmsDraft;

  const PeopleBalancesWorkspace({
    super.key,
    required this.controller,
    this.onRegisterBackHandler,
    this.onBackNavigationStateChanged,
    this.showControllerErrorBanner = true,
    this.requestedFocus,
    this.onOpenSmsDrafts,
    this.onInspectSmsDraft,
  });

  @override
  State<PeopleBalancesWorkspace> createState() =>
      _PeopleBalancesWorkspaceState();
}

class _PeopleBalancesWorkspaceState extends State<PeopleBalancesWorkspace> {
  PeopleBalancesSection _section = PeopleBalancesSection.overview;
  String? _selectedPartyId;
  bool _phoneShowingSectionDetail = false;
  int? _lastHandledFocusNonce;

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  _PersonDirectoryFilter _personFilter = _PersonDirectoryFilter.all;
  _AllRecordsFilter _recordFilter = _AllRecordsFilter.all;

  PeopleBalancesBackHandler get _backHandler => (
        hasBackTarget: () => _hasInternalBackTarget,
        handleBack: _handleInternalBack,
      );

  @override
  void initState() {
    super.initState();
    _applyRequestedFocus();
    widget.onRegisterBackHandler?.call(_backHandler);
    if (_hasInternalBackTarget) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          widget.onBackNavigationStateChanged?.call();
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant PeopleBalancesWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onRegisterBackHandler != widget.onRegisterBackHandler) {
      oldWidget.onRegisterBackHandler?.call(null);
      widget.onRegisterBackHandler?.call(_backHandler);
    }
    final nextFocus = widget.requestedFocus;
    if (nextFocus != null && nextFocus.nonce != _lastHandledFocusNonce) {
      setState(_applyRequestedFocus);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          widget.onBackNavigationStateChanged?.call();
        }
      });
    }
  }

  @override
  void dispose() {
    widget.onRegisterBackHandler?.call(null);
    _searchController.dispose();
    super.dispose();
  }

  bool get _hasInternalBackTarget =>
      _selectedPartyId != null || _phoneShowingSectionDetail;

  bool _handleInternalBack() {
    if (!mounted || !_hasInternalBackTarget) return false;
    setState(() {
      if (_selectedPartyId != null) {
        _selectedPartyId = null;
      } else if (_phoneShowingSectionDetail) {
        _phoneShowingSectionDetail = false;
      }
    });
    widget.onBackNavigationStateChanged?.call();
    return true;
  }

  void _applyRequestedFocus() {
    final req = widget.requestedFocus;
    if (req == null || req.nonce == _lastHandledFocusNonce) return;
    _lastHandledFocusNonce = req.nonce;

    final summary = widget.controller.peopleBalancesSummary;
    final rawPartyId = req.partyId?.trim();
    final rawDebtId = req.debtId?.trim();
    final normalizedPartyId =
        rawPartyId != null && rawPartyId.isNotEmpty ? rawPartyId : null;
    final normalizedDebtId =
        rawDebtId != null && rawDebtId.isNotEmpty ? rawDebtId : null;

    final debtItem = normalizedDebtId != null
        ? _findDebtItemById(summary, normalizedDebtId)
        : null;

    var targetParty = _findPerson(summary, normalizedPartyId);
    if (targetParty == null && debtItem?.party != null) {
      targetParty = _findPerson(summary, debtItem!.party!.id);
    }

    if (targetParty != null) {
      _selectedPartyId = targetParty.party.id;
      _section = targetParty.isArchived
          ? PeopleBalancesSection.archivedPeople
          : PeopleBalancesSection.people;
      _phoneShowingSectionDetail = false;
    } else if (debtItem != null) {
      _selectedPartyId = null;
      _section = debtItem.isExcludedHistoricalOrNonEtb
          ? PeopleBalancesSection.historical
          : PeopleBalancesSection.unassigned;
      _phoneShowingSectionDetail = true;
    } else {
      _selectedPartyId = null;
      _section = PeopleBalancesSection.overview;
      _phoneShowingSectionDetail = false;
    }

    if (debtItem != null) {
      final targetDebtId = debtItem.debt.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        PeopleBalancesSheets.showDebtDetailHistorySheet(
          context,
          controller: widget.controller,
          debtId: targetDebtId,
          onOpenSmsDrafts: widget.onOpenSmsDrafts,
          onInspectSmsDraft: widget.onInspectSmsDraft,
        );
      });
    }
  }

  DebtTimelineItem? _findDebtItemById(
    PeopleBalancesSummary summary,
    String debtId,
  ) {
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

  void _selectSection(
    PeopleBalancesSection nextSection, {
    required bool isWide,
  }) {
    setState(() {
      _section = nextSection;
      _selectedPartyId = null;
      _phoneShowingSectionDetail =
          !isWide && nextSection != PeopleBalancesSection.overview;
    });
    widget.onBackNavigationStateChanged?.call();
  }

  void _selectPerson(String partyId) {
    setState(() {
      _selectedPartyId = partyId;
    });
    widget.onBackNavigationStateChanged?.call();
  }

  PersonBalanceSummary? _findPerson(
    PeopleBalancesSummary summary,
    String? partyId,
  ) {
    if (partyId == null) return null;
    for (final p in summary.people) {
      if (p.party.id == partyId) return p;
    }
    return null;
  }

  Future<void> _inspectTransactionDetail(
    String entryId, {
    int? manualPortionIndex,
  }) async {
    await FinanceTransactionDetailSheet.show(
      context,
      controller: widget.controller,
      initialEntryId: entryId,
      initialInspectManualPortionIndex: manualPortionIndex,
      onOpenSmsDrafts: widget.onOpenSmsDrafts,
      onInspectSmsDraft: widget.onInspectSmsDraft,
      onOpenPeopleBalances: null,
    );
  }

  List<PersonFinancialHistoryEntry> _buildPersonFinancialHistory(
    PersonBalanceSummary person,
  ) {
    final state = widget.controller.state;
    final allDebts = <DebtTimelineItem>[
      ...person.activeEtbDebts,
      ...person.settledOrClosedDebts,
      ...person.excludedHistoricalOrNonEtbDebts,
    ];
    final events = <PersonFinancialHistoryEntry>[];
    final seenKeyIds = <String>{};

    void addEvent(PersonFinancialHistoryEntry event) {
      if (seenKeyIds.add(event.keyId)) {
        events.add(event);
      }
    }

    for (final item in allDebts) {
      final debt = item.debt;
      final resolution =
          UnifiedTransactionPresenter.resolveDebtHistoryTransactions(
        debt: debt,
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
      final currencyCode = PeopleBalancesUiHelpers.displayCurrencyForItem(item);
      final isSms = PeopleBalancesUiHelpers.isSmsOriginated(item);
      final fallbackTitle = (debt.description != null &&
              debt.description!.trim().isNotEmpty)
          ? debt.description!.trim()
          : (debt.debtType == DebtType.receivable ? 'Receivable' : 'Payable');

      final origin = resolution.origin;
      final originVm = origin.vm;
      final originTitle = originVm?.title ?? fallbackTitle;
      final isThirdPartyPaidExpense =
          debt.sourceType == DoubleEntryEngine.thirdPartyExpenseSourceType;
      final originKindLabel = debt.sourceType == 'opening_balance'
          ? 'Opening Balance'
          : isThirdPartyPaidExpense
              ? 'Paid by other'
              : (debt.debtType == DebtType.receivable ? 'Lent' : 'Borrowed');
      final int? originPortionIdx = (originVm != null && originVm.isManualSplit)
          ? origin.splitPortionIndex
          : null;
      addEvent(
        PersonFinancialHistoryEntry(
          keyId: 'origin_${debt.id}',
          kindLabel: originKindLabel,
          title: originTitle,
          dateIso: originVm?.occurrenceDate ??
              PeopleBalancesUiHelpers.originDateLabel(item),
          amountCents: debt.principalCents,
          currencyCode: currencyCode,
          isEtb: item.isEligibleEtb,
          isSmsOriginated: isSms || (originVm?.isSmsDerived ?? false),
          isVoided: origin.isVoided,
          isCorrected: origin.wasCorrected,
          isNonCash: isThirdPartyPaidExpense,
          isDebtOnly: !origin.available || origin.resolvedEntryId == null,
          debtItem: item,
          resolvedEntryId: origin.available ? origin.resolvedEntryId : null,
          manualPortionIndex: originPortionIdx,
        ),
      );

      for (final rec in item.settlements) {
        final sRes = resolution.settlementForAllocation(rec.allocation.id);
        final sVm = sRes?.vm;
        final isExpenseOffset =
            sRes?.kind == UnifiedDebtHistoryEntryKind.receivableExpenseOffset;
        final isNonCash = isExpenseOffset || (sRes?.isNonCash ?? rec.isNonCash);
        final settlementKindLabel = isExpenseOffset
            ? 'Expense Offset (Non-Cash)'
            : (isNonCash ? 'Non-Cash Settlement' : 'Cash Repayment');
        addEvent(
          PersonFinancialHistoryEntry(
            keyId: 'settlement_${rec.allocation.id}',
            kindLabel: settlementKindLabel,
            title:
                sVm?.title ?? rec.settlementEntry?.description ?? fallbackTitle,
            dateIso: sVm?.occurrenceDate ?? rec.allocation.settlementDate,
            amountCents: rec.allocation.allocatedCents,
            currencyCode: currencyCode,
            isEtb: item.isEligibleEtb,
            isSmsOriginated: sVm?.isSmsDerived ?? false,
            isVoided: sRes?.isVoided ?? rec.isVoided,
            isCorrected: sRes?.wasCorrected ?? false,
            isNonCash: isNonCash,
            isDebtOnly:
                sRes == null || !sRes.available || sRes.resolvedEntryId == null,
            debtItem: item,
            resolvedEntryId:
                (sRes != null && sRes.available) ? sRes.resolvedEntryId : null,
          ),
        );
      }

      final wo = resolution.writeOff;
      if (wo != null) {
        final woVm = wo.vm;
        addEvent(
          PersonFinancialHistoryEntry(
            keyId: 'writeoff_${debt.id}',
            kindLabel: 'Write-off',
            title: woVm?.title ?? fallbackTitle,
            dateIso: woVm?.occurrenceDate ??
                PeopleBalancesUiHelpers.originDateLabel(item),
            amountCents: woVm?.amountCents ?? debt.principalCents,
            currencyCode: currencyCode,
            isEtb: item.isEligibleEtb,
            isSmsOriginated: false,
            isVoided: wo.isVoided,
            isCorrected: wo.wasCorrected,
            isNonCash: true,
            isDebtOnly: !wo.available || wo.resolvedEntryId == null,
            debtItem: item,
            resolvedEntryId: wo.available ? wo.resolvedEntryId : null,
          ),
        );
      }
    }

    events.sort((a, b) => b.dateIso.compareTo(a.dateIso));
    return events;
  }

  bool _matchesPersonSearch(
    PersonBalanceSummary person,
    String normalizedQuery,
  ) {
    if (normalizedQuery.isEmpty) return true;
    final p = person.party;
    if (p.name.toLowerCase().contains(normalizedQuery)) return true;
    if ((p.phone ?? '').toLowerCase().contains(normalizedQuery)) return true;
    if ((p.notes ?? '').toLowerCase().contains(normalizedQuery)) return true;
    if (PeopleBalancesUiHelpers.formatPartyType(p.partyType)
        .toLowerCase()
        .contains(normalizedQuery)) {
      return true;
    }
    return false;
  }

  bool _matchesPersonFilter(
    PersonBalanceSummary person,
    _PersonDirectoryFilter filter,
  ) {
    switch (filter) {
      case _PersonDirectoryFilter.all:
        return true;
      case _PersonDirectoryFilter.openBalances:
        return person.hasOpenEtbBalances;
      case _PersonDirectoryFilter.oweMe:
        return person.grossReceivablesCents > 0;
      case _PersonDirectoryFilter.iOwe:
        return person.grossPayablesCents > 0;
      case _PersonDirectoryFilter.overdue:
        return person.totalOverdueCount > 0;
    }
  }

  List<PersonBalanceSummary> _filterPeople(
    PeopleBalancesSummary summary, {
    required bool archived,
    bool applyQuickFilter = true,
  }) {
    final normalized = _searchQuery.trim().toLowerCase();
    return summary.people.where((p) {
      if (p.isArchived != archived) return false;
      if (!_matchesPersonSearch(p, normalized)) return false;
      if (applyQuickFilter && !_matchesPersonFilter(p, _personFilter)) {
        return false;
      }
      return true;
    }).toList(growable: false);
  }

  List<DebtTimelineItem> _collectAllRecords(PeopleBalancesSummary summary) {
    final byId = <String, DebtTimelineItem>{};
    for (final person in summary.people) {
      for (final item in person.activeEtbDebts) {
        byId[item.debt.id] = item;
      }
      for (final item in person.settledOrClosedDebts) {
        byId[item.debt.id] = item;
      }
      for (final item in person.excludedHistoricalOrNonEtbDebts) {
        byId[item.debt.id] = item;
      }
    }
    for (final item in summary.unassignedEtbRecords) {
      byId.putIfAbsent(item.debt.id, () => item);
    }
    for (final item in summary.unassignedReceivables) {
      byId.putIfAbsent(item.debt.id, () => item);
    }
    for (final item in summary.excludedHistoricalOrNonEtbDebts) {
      byId.putIfAbsent(item.debt.id, () => item);
    }

    final normalized = _searchQuery.trim().toLowerCase();
    final filtered = byId.values.where((item) {
      final d = item.debt;
      if (normalized.isNotEmpty) {
        final haystack = <String>[
          d.description ?? '',
          d.sourceRef ?? '',
          d.sourceType ?? '',
          item.party?.name ?? '',
          item.party?.phone ?? '',
        ].join(' ').toLowerCase();
        if (!haystack.contains(normalized)) return false;
      }
      switch (_recordFilter) {
        case _AllRecordsFilter.all:
          return true;
        case _AllRecordsFilter.active:
          return item.isEligibleEtb && d.status == DebtStatus.active;
        case _AllRecordsFilter.closed:
          return !item.isExcludedHistoricalOrNonEtb &&
              d.status != DebtStatus.active;
        case _AllRecordsFilter.receivables:
          return !item.isExcludedHistoricalOrNonEtb &&
              d.debtType == DebtType.receivable;
        case _AllRecordsFilter.payables:
          return !item.isExcludedHistoricalOrNonEtb &&
              d.debtType == DebtType.payable;
        case _AllRecordsFilter.overdue:
          return item.isOverdue;
        case _AllRecordsFilter.openingBalances:
          return d.sourceType == 'opening_balance';
        case _AllRecordsFilter.smsSplit:
          return d.sourceType == 'sms_split';
      }
    }).toList(growable: false);

    return filtered;
  }

  Future<void> _openNewPersonSheet() async {
    final created = await PeopleBalancesSheets.showPartyFormSheet(
      context,
      controller: widget.controller,
    );
    if (created != null && mounted) {
      setState(() {
        _selectedPartyId = created.id;
      });
    }
  }

  Future<void> _openEditPersonSheet(PartyModel party) async {
    await PeopleBalancesSheets.showPartyFormSheet(
      context,
      controller: widget.controller,
      existing: party,
    );
  }

  Future<void> _openAddBalanceSheet({String? preselectedPartyId}) async {
    final createdDebt = await PeopleBalancesSheets.showAddBalanceSheet(
      context,
      controller: widget.controller,
      preselectedPartyId: preselectedPartyId,
    );
    if (createdDebt != null && mounted) {
      if (createdDebt.partyId != null && createdDebt.partyId!.isNotEmpty) {
        setState(() {
          _selectedPartyId = createdDebt.partyId;
        });
      }
    }
  }

  Future<void> _handleArchiveToggle(PersonBalanceSummary person) async {
    if (person.isArchived) {
      await widget.controller.unarchiveParty(person.party.id);
      return;
    }

    if (person.hasOpenEtbBalances) {
      await showFinanceDialog<void>(
        context: context,
        builder: (dialogCtx) => AlertDialog(
          icon: Icon(
            Icons.archive_outlined,
            color: Theme.of(dialogCtx).colorScheme.primary,
          ),
          title: Text('Cannot Archive ${person.party.name}'),
          content: Text(
            '${person.party.name} still has active ETB balances. '
            'Active balances must be settled or written off before archiving. '
            'Any archived person with open balances stays in global totals.',
          ),
          actions: [
            DaywellButton(
              label: 'OK',
              variant: DaywellButtonVariant.text,
              onPressed: () => Navigator.of(dialogCtx).pop(),
            ),
          ],
        ),
      );
      return;
    }

    final confirmed = await showFinanceConfirmationDialog(
      context,
      title: 'Archive ${person.party.name}?',
      message:
          '${person.party.name} will move to Archived People while keeping all closed records and history accessible.',
      confirmLabel: 'Archive',
      isDestructive: false,
      icon: Icons.archive_outlined,
    );
    if (!confirmed || !mounted) return;
    await widget.controller.archiveParty(person.party.id);
  }

  Widget _buildNavRows(
    BuildContext context,
    PeopleBalancesSummary summary, {
    required bool isWide,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;

    final activePeopleCount = summary.people.where((p) => !p.isArchived).length;
    final archivedPeopleCount =
        summary.people.where((p) => p.isArchived).length;
    final allRecordsCount = _collectAllRecordsCountUnfiltered(summary);

    final items = <_PeopleNavItem>[
      (
        section: PeopleBalancesSection.overview,
        label: 'Overview',
        icon: Icons.dashboard_outlined,
        count: 0,
      ),
      (
        section: PeopleBalancesSection.people,
        label: 'People',
        icon: Icons.people_outline,
        count: activePeopleCount,
      ),
      (
        section: PeopleBalancesSection.allRecords,
        label: 'All Records',
        icon: Icons.receipt_long_outlined,
        count: allRecordsCount,
      ),
      (
        section: PeopleBalancesSection.unassigned,
        label: 'Unassigned',
        icon: Icons.person_search_outlined,
        count: summary.unassignedReceivableCount,
      ),
      (
        section: PeopleBalancesSection.archivedPeople,
        label: 'Archived People',
        icon: Icons.archive_outlined,
        count: archivedPeopleCount,
      ),
      if (summary.excludedHistoricalOrNonEtbCount > 0 ||
          _section == PeopleBalancesSection.historical)
        (
          section: PeopleBalancesSection.historical,
          label: 'Historical & Non-ETB',
          icon: Icons.history_outlined,
          count: summary.excludedHistoricalOrNonEtbCount,
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in items)
          DaywellWorkspaceNavRow(
            itemKey: ValueKey<String>('pb_nav_${item.section.name}'),
            label: item.label,
            icon: item.icon,
            count: item.count,
            isSelected: _selectedPartyId == null &&
                _section == item.section &&
                (isWide ||
                    _phoneShowingSectionDetail ||
                    item.section == PeopleBalancesSection.overview),
            colorScheme: colorScheme,
            semantic: semantic,
            textTheme: textTheme,
            onTap: () => _selectSection(item.section, isWide: isWide),
          ),
      ],
    );
  }

  int _collectAllRecordsCountUnfiltered(PeopleBalancesSummary summary) {
    final ids = <String>{};
    for (final p in summary.people) {
      for (final d in p.activeEtbDebts) {
        ids.add(d.debt.id);
      }
      for (final d in p.settledOrClosedDebts) {
        ids.add(d.debt.id);
      }
      for (final d in p.excludedHistoricalOrNonEtbDebts) {
        ids.add(d.debt.id);
      }
    }
    for (final d in summary.unassignedEtbRecords) {
      ids.add(d.debt.id);
    }
    for (final d in summary.unassignedReceivables) {
      ids.add(d.debt.id);
    }
    for (final d in summary.excludedHistoricalOrNonEtbDebts) {
      ids.add(d.debt.id);
    }
    return ids.length;
  }

  Widget _buildSearchAndPersonFilters() {
    const filterChoices = <(_PersonDirectoryFilter filter, String label)>[
      (_PersonDirectoryFilter.all, 'All'),
      (_PersonDirectoryFilter.openBalances, 'Open'),
      (_PersonDirectoryFilter.oweMe, 'Owed to Me'),
      (_PersonDirectoryFilter.iOwe, 'I Owe'),
      (_PersonDirectoryFilter.overdue, 'Overdue'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellSearchField(
          key: const ValueKey<String>('pb_search_field'),
          controller: _searchController,
          hintText: 'Search people, phone, notes...',
          semanticLabel: 'Search people and balances',
          onChanged: (value) => setState(() => _searchQuery = value),
          onCleared: () => setState(() => _searchQuery = ''),
        ),
        const SizedBox(height: SharedDesignTokens.spacingSm),
        Wrap(
          spacing: SharedDesignTokens.spacingXs,
          runSpacing: SharedDesignTokens.spacingXs,
          children: [
            for (final choice in filterChoices)
              FilterChip(
                key: ValueKey<String>('pb_person_filter_${choice.$1.name}'),
                label: Text(choice.$2),
                selected: _personFilter == choice.$1,
                onSelected: (_) => setState(() => _personFilter = choice.$1),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildSectionContent(
    BuildContext context,
    PeopleBalancesSummary summary, {
    required bool isWide,
  }) {
    return switch (_section) {
      PeopleBalancesSection.overview => PeopleBalancesOverviewView(
          summary: summary,
          showActivePeopleList: !isWide,
          onAddBalance: () => _openAddBalanceSheet(),
          onNewPerson: _openNewPersonSheet,
          onReviewUnassigned: () => _selectSection(
            PeopleBalancesSection.unassigned,
            isWide: isWide,
          ),
          onOpenHistorical: () => _selectSection(
            PeopleBalancesSection.historical,
            isWide: isWide,
          ),
          onOpenAllPeople: () => _selectSection(
            PeopleBalancesSection.people,
            isWide: isWide,
          ),
          onSelectPerson: _selectPerson,
        ),
      PeopleBalancesSection.people => _buildPeopleDirectorySection(
          context,
          summary,
          isWide: isWide,
        ),
      PeopleBalancesSection.allRecords => _buildAllRecordsSection(
          context,
          summary,
        ),
      PeopleBalancesSection.unassigned => _buildUnassignedSection(
          context,
          summary,
        ),
      PeopleBalancesSection.archivedPeople => _buildArchivedPeopleSection(
          context,
          summary,
        ),
      PeopleBalancesSection.historical => _buildHistoricalSection(
          context,
          summary,
        ),
    };
  }

  Widget _buildPeopleDirectorySection(
    BuildContext context,
    PeopleBalancesSummary summary, {
    required bool isWide,
  }) {
    final matching = _filterPeople(summary, archived: false);
    final activeTotal = summary.people.where((p) => !p.isArchived).length;

    return Column(
      key: const ValueKey<String>('pb_section_people'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellSectionHeader(
          title: 'People',
          count: matching.length,
          actionLabel: 'New Person',
          onActionPressed: _openNewPersonSheet,
        ),
        if (!isWide) ...[
          const SizedBox(height: SharedDesignTokens.spacingSm),
          _buildSearchAndPersonFilters(),
        ],
        const SizedBox(height: SharedDesignTokens.spacingCompact),
        if (matching.isEmpty)
          DaywellEmptyState(
            icon: Icons.people_outline,
            message: activeTotal == 0
                ? 'No people added yet'
                : 'No people match your search or filter',
            subtitle: activeTotal == 0
                ? 'Add a person to track lending, borrowing, and opening balances.'
                : 'Try clearing the search or choosing another filter.',
            actionLabel: activeTotal == 0 ? 'New Person' : 'Clear Filters',
            onActionPressed: activeTotal == 0
                ? _openNewPersonSheet
                : () {
                    _searchController.clear();
                    setState(() {
                      _searchQuery = '';
                      _personFilter = _PersonDirectoryFilter.all;
                    });
                  },
          )
        else
          for (final person in matching) ...[
            PersonSummaryTile(
              summary: person,
              isSelected: _selectedPartyId == person.party.id,
              onTap: () => _selectPerson(person.party.id),
              onArchiveToggle: () => _handleArchiveToggle(person),
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
      ],
    );
  }

  Widget _buildAllRecordsSection(
    BuildContext context,
    PeopleBalancesSummary summary,
  ) {
    final records = _collectAllRecords(summary);
    const recordChips = <(_AllRecordsFilter filter, String label)>[
      (_AllRecordsFilter.all, 'All'),
      (_AllRecordsFilter.active, 'Active'),
      (_AllRecordsFilter.closed, 'Closed'),
      (_AllRecordsFilter.receivables, 'Owed to Me'),
      (_AllRecordsFilter.payables, 'I Owe'),
      (_AllRecordsFilter.overdue, 'Overdue'),
      (_AllRecordsFilter.openingBalances, 'Opening'),
      (_AllRecordsFilter.smsSplit, 'SMS Split'),
    ];

    final isDefaultFilter =
        _recordFilter == _AllRecordsFilter.all && _searchQuery.isEmpty;

    return Column(
      key: const ValueKey<String>('pb_section_all_records'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellSectionHeader(
          title: 'All Records',
          count: records.length,
          actionLabel: 'Add Balance',
          onActionPressed: () => _openAddBalanceSheet(),
        ),
        const SizedBox(height: SharedDesignTokens.spacingSm),
        DaywellSearchField(
          key: const ValueKey<String>('pb_records_search_field'),
          controller: _searchController,
          hintText: 'Search records by person or description...',
          semanticLabel: 'Search balance records',
          onChanged: (value) => setState(() => _searchQuery = value),
          onCleared: () => setState(() => _searchQuery = ''),
        ),
        const SizedBox(height: SharedDesignTokens.spacingSm),
        Wrap(
          spacing: SharedDesignTokens.spacingXs,
          runSpacing: SharedDesignTokens.spacingXs,
          children: [
            for (final chip in recordChips)
              FilterChip(
                key: ValueKey<String>('pb_record_filter_${chip.$1.name}'),
                label: Text(chip.$2),
                selected: _recordFilter == chip.$1,
                onSelected: (_) => setState(() => _recordFilter = chip.$1),
              ),
          ],
        ),
        const SizedBox(height: SharedDesignTokens.spacingCompact),
        if (records.isEmpty)
          DaywellEmptyState(
            icon: Icons.receipt_long_outlined,
            message: 'No matching balance records',
            subtitle:
                'Add a loan, borrowing, or opening balance or clear filters.',
            actionLabel: isDefaultFilter ? 'Add Balance' : 'Clear Filters',
            onActionPressed: isDefaultFilter
                ? () => _openAddBalanceSheet()
                : () {
                    _searchController.clear();
                    setState(() {
                      _searchQuery = '';
                      _recordFilter = _AllRecordsFilter.all;
                    });
                  },
          )
        else
          for (final item in records) ...[
            _buildDebtCard(context, item),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
      ],
    );
  }

  Widget _buildUnassignedSection(
    BuildContext context,
    PeopleBalancesSummary summary,
  ) {
    final activeItems = summary.unassignedReceivables;
    final allUnassigned = summary.unassignedEtbRecords.isNotEmpty
        ? summary.unassignedEtbRecords
        : activeItems;
    final activeIds = activeItems.map((e) => e.debt.id).toSet();
    final closedOrVoidedItems = allUnassigned
        .where((item) => !activeIds.contains(item.debt.id))
        .toList(growable: false);

    return Column(
      key: const ValueKey<String>('pb_section_unassigned'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FinanceSectionBar(
          title: 'Unassigned Receivables',
          count: activeItems.length,
          infoTitle: 'About Unassigned Receivables',
          infoMessage:
              'Unassigned receivables are already included in Owed to Me. Assigning a person updates only the party link without duplicating accounting entries.',
        ),
        const SizedBox(height: SharedDesignTokens.spacingCompact),
        if (activeItems.isEmpty)
          const DaywellEmptyState(
            icon: Icons.check_circle_outline,
            message: 'No unassigned receivables',
            subtitle:
                'All active receivables are already linked to a specific person.',
          )
        else
          for (final item in activeItems) ...[
            _buildDebtCard(context, item),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
        if (closedOrVoidedItems.isNotEmpty) ...[
          const SizedBox(height: SharedDesignTokens.spacingMd),
          DaywellSectionHeader(
            title: 'Closed & Voided Unassigned Records',
            count: closedOrVoidedItems.length,
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          for (final item in closedOrVoidedItems) ...[
            _buildDebtCard(context, item),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
        ],
      ],
    );
  }

  Widget _buildArchivedPeopleSection(
    BuildContext context,
    PeopleBalancesSummary summary,
  ) {
    final archived = _filterPeople(
      summary,
      archived: true,
      applyQuickFilter: false,
    );

    return Column(
      key: const ValueKey<String>('pb_section_archived_people'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FinanceSectionBar(
          title: 'Archived People',
          count: archived.length,
          infoTitle: 'About Archived People',
          infoMessage:
              'People are never deleted. Unarchiving restores them to the main directory; any open balances always remain in totals.',
        ),
        const SizedBox(height: SharedDesignTokens.spacingCompact),
        if (archived.isEmpty)
          const DaywellEmptyState(
            icon: Icons.archive_outlined,
            message: 'No archived people',
            subtitle:
                'People you archive later will appear here with their full record history.',
          )
        else
          for (final person in archived) ...[
            PersonSummaryTile(
              summary: person,
              isSelected: _selectedPartyId == person.party.id,
              onTap: () => _selectPerson(person.party.id),
              onArchiveToggle: () => _handleArchiveToggle(person),
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
      ],
    );
  }

  Widget _buildHistoricalSection(
    BuildContext context,
    PeopleBalancesSummary summary,
  ) {
    final items = summary.excludedHistoricalOrNonEtbDebts;

    return Column(
      key: const ValueKey<String>('pb_section_historical'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellSectionHeader(
          title: 'Historical & Non-ETB Records',
          count: items.length,
        ),
        const SizedBox(height: SharedDesignTokens.spacingSm),
        const DaywellStatusBanner(
          message:
              'Excluded from ETB Totals · Read-only. Records without verified ETB currency or in foreign currencies preserve their original currency and cannot be settled in ETB.',
          tone: DaywellStatusTone.warning,
        ),
        const SizedBox(height: SharedDesignTokens.spacingCompact),
        if (items.isEmpty)
          const DaywellEmptyState(
            icon: Icons.history_outlined,
            message: 'No excluded historical or non-ETB records',
            subtitle:
                'Legacy missing-currency or foreign-currency balances appear here safely separated from ETB totals.',
          )
        else
          for (final item in items) ...[
            DebtTimelineCard(
              item: item,
              showPartyName: true,
              readOnly: true,
              onInspectDetails: () =>
                  PeopleBalancesSheets.showDebtDetailHistorySheet(
                context,
                controller: widget.controller,
                debtId: item.debt.id,
                onOpenSmsDrafts: widget.onOpenSmsDrafts,
                onInspectSmsDraft: widget.onInspectSmsDraft,
              ),
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
      ],
    );
  }

  Widget _buildDebtCard(
    BuildContext context,
    DebtTimelineItem item, {
    bool showPartyName = true,
  }) {
    final readOnly = item.isExcludedHistoricalOrNonEtb;
    return DebtTimelineCard(
      item: item,
      showPartyName: showPartyName,
      readOnly: readOnly,
      onInspectDetails: () => PeopleBalancesSheets.showDebtDetailHistorySheet(
        context,
        controller: widget.controller,
        debtId: item.debt.id,
        onOpenSmsDrafts: widget.onOpenSmsDrafts,
        onInspectSmsDraft: widget.onInspectSmsDraft,
      ),
      onAssignPerson: !readOnly &&
              item.debt.isUnassignedReceivable &&
              item.debt.status != DebtStatus.voided
          ? () => PeopleBalancesSheets.showAssignPersonSheet(
                context,
                controller: widget.controller,
                item: item,
              )
          : null,
      onCashSettle: !readOnly && item.debt.status == DebtStatus.active
          ? () => PeopleBalancesSheets.showCashSettlementSheet(
                context,
                controller: widget.controller,
                item: item,
              )
          : null,
      onNonCashSettle: !readOnly && item.debt.status == DebtStatus.active
          ? () => PeopleBalancesSheets.showNonCashSettlementSheet(
                context,
                controller: widget.controller,
                item: item,
              )
          : null,
      onEditMetadata: !readOnly && item.debt.status != DebtStatus.voided
          ? () => PeopleBalancesSheets.showEditDebtMetadataSheet(
                context,
                controller: widget.controller,
                item: item,
              )
          : null,
      onWriteOff: !readOnly && item.debt.status == DebtStatus.active
          ? () => PeopleBalancesSheets.showWriteOffDialog(
                context,
                controller: widget.controller,
                item: item,
              )
          : null,
    );
  }

  Widget _buildWideLayout(
    BuildContext context,
    PeopleBalancesSummary summary,
    PersonBalanceSummary? selectedPerson,
    String? errorMessage,
  ) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final sidebarPeople = _filterPeople(summary, archived: false);

    return Row(
      key: const ValueKey<String>('pb_wide_layout'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 304.0,
          decoration: BoxDecoration(
            color: semantic.surfaceSubtle,
            border: Border(
              right: BorderSide(color: semantic.divider),
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: ListView(
              key: const ValueKey<String>('pb_wide_sidebar_list'),
              padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
              children: [
                Text(
                  'People & Balances',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                Row(
                  children: [
                    Expanded(
                      child: DaywellButton(
                        key: const ValueKey<String>(
                          'pb_sidebar_add_balance_btn',
                        ),
                        label: 'Add Balance',
                        variant: DaywellButtonVariant.primary,
                        size: DaywellButtonSize.compact,
                        onPressed: () => _openAddBalanceSheet(
                          preselectedPartyId: _selectedPartyId,
                        ),
                      ),
                    ),
                    const SizedBox(width: SharedDesignTokens.spacingSm),
                    Expanded(
                      child: DaywellButton(
                        key: const ValueKey<String>(
                          'pb_sidebar_new_person_btn',
                        ),
                        label: 'New Person',
                        variant: DaywellButtonVariant.secondary,
                        size: DaywellButtonSize.compact,
                        onPressed: _openNewPersonSheet,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                _buildViewsHeader(semantic),
                _buildNavRows(context, summary, isWide: true),
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                Divider(height: 1, color: semantic.divider),
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                DaywellWorkspaceNavSectionHeader(
                  label: 'PEOPLE DIRECTORY',
                  color: semantic.textMuted,
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                _buildSearchAndPersonFilters(),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                if (sidebarPeople.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: SharedDesignTokens.spacingMd,
                    ),
                    child: Text(
                      'No matching active people.',
                      style: textTheme.bodySmall?.copyWith(
                        color: semantic.textMuted,
                      ),
                    ),
                  )
                else
                  for (final person in sidebarPeople) ...[
                    PersonSummaryTile(
                      summary: person,
                      isSelected: _selectedPartyId == person.party.id,
                      onTap: () => _selectPerson(person.party.id),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingSm),
                  ],
              ],
            ),
          ),
        ),
        Expanded(
          child: SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 860.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.showControllerErrorBanner &&
                          errorMessage != null) ...[
                        _buildControllerErrorBanner(errorMessage),
                        const SizedBox(
                            height: SharedDesignTokens.spacingCompact),
                      ],
                      if (selectedPerson != null)
                        PersonDetailContent(
                          summary: selectedPerson,
                          onBack: _handleInternalBack,
                          onEditPerson: () =>
                              _openEditPersonSheet(selectedPerson.party),
                          onArchiveToggle: () =>
                              _handleArchiveToggle(selectedPerson),
                          onAddBalanceForPerson: () => _openAddBalanceSheet(
                            preselectedPartyId: selectedPerson.party.id,
                          ),
                          onInspectDebt: (item) =>
                              PeopleBalancesSheets.showDebtDetailHistorySheet(
                            context,
                            controller: widget.controller,
                            debtId: item.debt.id,
                            onOpenSmsDrafts: widget.onOpenSmsDrafts,
                            onInspectSmsDraft: widget.onInspectSmsDraft,
                          ),
                          onCashSettle: (item) =>
                              PeopleBalancesSheets.showCashSettlementSheet(
                            context,
                            controller: widget.controller,
                            item: item,
                          ),
                          onNonCashSettle: (item) =>
                              PeopleBalancesSheets.showNonCashSettlementSheet(
                            context,
                            controller: widget.controller,
                            item: item,
                          ),
                          onEditDebtMetadata: (item) =>
                              PeopleBalancesSheets.showEditDebtMetadataSheet(
                            context,
                            controller: widget.controller,
                            item: item,
                          ),
                          onWriteOffDebt: (item) =>
                              PeopleBalancesSheets.showWriteOffDialog(
                            context,
                            controller: widget.controller,
                            item: item,
                          ),
                          onCollectRepayment: () =>
                              PeopleBalancesSheets.showMultiDebtSettlementSheet(
                            context,
                            controller: widget.controller,
                            person: selectedPerson,
                            debtType: DebtType.receivable,
                          ),
                          onPayBackDebt: () =>
                              PeopleBalancesSheets.showMultiDebtSettlementSheet(
                            context,
                            controller: widget.controller,
                            person: selectedPerson,
                            debtType: DebtType.payable,
                          ),
                          financialHistory:
                              _buildPersonFinancialHistory(selectedPerson),
                          onInspectTransaction: _inspectTransactionDetail,
                        )
                      else
                        _buildSectionContent(context, summary, isWide: true),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildViewsHeader(DaywellSemanticColors semantic) {
    return Padding(
      padding: const EdgeInsets.only(bottom: SharedDesignTokens.spacingXs),
      child: DaywellWorkspaceNavSectionHeader(
        label: 'SECTIONS',
        color: semantic.textMuted,
      ),
    );
  }

  Widget _buildPhoneLayout(
    BuildContext context,
    PeopleBalancesSummary summary,
    PersonBalanceSummary? selectedPerson,
    String? errorMessage,
  ) {
    final activePeople = _filterPeople(summary, archived: false);
    final semantic = context.daywellColors;

    final Widget phoneContent;
    if (selectedPerson != null) {
      phoneContent = SingleChildScrollView(
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showControllerErrorBanner && errorMessage != null) ...[
              _buildControllerErrorBanner(errorMessage),
              const SizedBox(height: SharedDesignTokens.spacingCompact),
            ],
            PersonDetailContent(
              summary: selectedPerson,
              onBack: _handleInternalBack,
              onEditPerson: () => _openEditPersonSheet(selectedPerson.party),
              onArchiveToggle: () => _handleArchiveToggle(selectedPerson),
              onAddBalanceForPerson: () => _openAddBalanceSheet(
                preselectedPartyId: selectedPerson.party.id,
              ),
              onInspectDebt: (item) =>
                  PeopleBalancesSheets.showDebtDetailHistorySheet(
                context,
                controller: widget.controller,
                debtId: item.debt.id,
                onOpenSmsDrafts: widget.onOpenSmsDrafts,
                onInspectSmsDraft: widget.onInspectSmsDraft,
              ),
              onCashSettle: (item) =>
                  PeopleBalancesSheets.showCashSettlementSheet(
                context,
                controller: widget.controller,
                item: item,
              ),
              onNonCashSettle: (item) =>
                  PeopleBalancesSheets.showNonCashSettlementSheet(
                context,
                controller: widget.controller,
                item: item,
              ),
              onEditDebtMetadata: (item) =>
                  PeopleBalancesSheets.showEditDebtMetadataSheet(
                context,
                controller: widget.controller,
                item: item,
              ),
              onWriteOffDebt: (item) => PeopleBalancesSheets.showWriteOffDialog(
                context,
                controller: widget.controller,
                item: item,
              ),
              onCollectRepayment: () =>
                  PeopleBalancesSheets.showMultiDebtSettlementSheet(
                context,
                controller: widget.controller,
                person: selectedPerson,
                debtType: DebtType.receivable,
              ),
              onPayBackDebt: () =>
                  PeopleBalancesSheets.showMultiDebtSettlementSheet(
                context,
                controller: widget.controller,
                person: selectedPerson,
                debtType: DebtType.payable,
              ),
              financialHistory: _buildPersonFinancialHistory(selectedPerson),
              onInspectTransaction: _inspectTransactionDetail,
            ),
          ],
        ),
      );
    } else if (_phoneShowingSectionDetail) {
      phoneContent = SingleChildScrollView(
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: DaywellButton(
                key: const ValueKey<String>('pb_section_back_btn'),
                label: 'Back to People & Balances',
                leadingIcon: Icons.arrow_back,
                variant: DaywellButtonVariant.text,
                size: DaywellButtonSize.compact,
                onPressed: _handleInternalBack,
              ),
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            if (widget.showControllerErrorBanner && errorMessage != null) ...[
              _buildControllerErrorBanner(errorMessage),
              const SizedBox(height: SharedDesignTokens.spacingCompact),
            ],
            _buildSectionContent(context, summary, isWide: false),
          ],
        ),
      );
    } else {
      phoneContent = ListView(
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        children: [
          if (widget.showControllerErrorBanner && errorMessage != null) ...[
            _buildControllerErrorBanner(errorMessage),
            const SizedBox(height: SharedDesignTokens.spacingCompact),
          ],
          PeopleBalancesOverviewView(
            summary: summary,
            showActivePeopleList: false,
            onAddBalance: () => _openAddBalanceSheet(),
            onNewPerson: _openNewPersonSheet,
            onReviewUnassigned: () => _selectSection(
              PeopleBalancesSection.unassigned,
              isWide: false,
            ),
            onOpenHistorical: () => _selectSection(
              PeopleBalancesSection.historical,
              isWide: false,
            ),
            onOpenAllPeople: () => _selectSection(
              PeopleBalancesSection.people,
              isWide: false,
            ),
            onSelectPerson: _selectPerson,
          ),
          const SizedBox(height: SharedDesignTokens.spacingMd),
          DaywellCard.finance(
            padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildViewsHeader(semantic),
                _buildNavRows(context, summary, isWide: false),
              ],
            ),
          ),
          const SizedBox(height: SharedDesignTokens.spacingMd),
          DaywellSectionHeader(
            title: 'Search & Filter People',
            count: activePeople.length,
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          _buildSearchAndPersonFilters(),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          if (activePeople.isEmpty)
            const DaywellCard(
              padding: EdgeInsets.all(SharedDesignTokens.spacingCompact),
              child: Text('No active people match this filter.'),
            )
          else
            for (final person in activePeople) ...[
              PersonSummaryTile(
                summary: person,
                onTap: () => _selectPerson(person.party.id),
                onArchiveToggle: () => _handleArchiveToggle(person),
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
            ],
        ],
      );
    }

    final safeArea = SafeArea(
      key: const ValueKey<String>('pb_phone_layout'),
      bottom: false,
      child: phoneContent,
    );
    if (widget.onRegisterBackHandler != null) {
      return safeArea;
    }
    return PopScope(
      canPop: !_hasInternalBackTarget,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleInternalBack();
        }
      },
      child: safeArea,
    );
  }

  Widget _buildControllerErrorBanner(String errorMessage) {
    return DaywellErrorState.finance(
      key: const ValueKey<String>('pb_error_banner'),
      title: 'People & Balances Error',
      message: errorMessage,
      retryLabel: 'Reload',
      onRetry: widget.controller.loadAll,
      onDismiss: widget.controller.clearError,
      compact: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final state = widget.controller.state;
        if (state.isLoading && state.debts.isEmpty && state.parties.isEmpty) {
          return const DaywellContentState.finance(
            status: DaywellContentStatus.loading,
            loadingLabel: 'Loading People & Balances...',
          );
        }

        final summary = widget.controller.peopleBalancesSummary;
        final selectedPerson = _findPerson(summary, _selectedPartyId);
        final errorMessage = state.errorMessage;

        return LayoutBuilder(
          builder: (context, constraints) {
            final isWide =
                constraints.maxWidth >= SharedDesignTokens.breakpointExpanded;
            if (isWide) {
              return _buildWideLayout(
                context,
                summary,
                selectedPerson,
                errorMessage,
              );
            }
            return _buildPhoneLayout(
              context,
              summary,
              selectedPerson,
              errorMessage,
            );
          },
        );
      },
    );
  }
}
