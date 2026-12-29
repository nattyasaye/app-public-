import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../shared_ui_widgets.dart';
import 'finance_shared_widgets.dart';
import 'finance_transaction_detail_sheet.dart';

/// Account-scoped presentation item wrapping either a standard
/// [UnifiedTransactionViewModel] or an expanded
/// [UnifiedManualSplitPortionFeedItem] without parent double-counting.
@immutable
class FinanceAccountHistoryEntry {
  final UnifiedTransactionViewModel? vm;
  final UnifiedManualSplitPortionFeedItem? portion;
  final UnifiedTransactionViewModel? parentVm;
  final int accountNetCents;
  final String signedAmountText;
  final FinanceAmountTone amountTone;
  final String? directionalAccountLabel;
  final String? feeHint;

  const FinanceAccountHistoryEntry._({
    this.vm,
    this.portion,
    this.parentVm,
    required this.accountNetCents,
    required this.signedAmountText,
    required this.amountTone,
    this.directionalAccountLabel,
    this.feeHint,
  });

  factory FinanceAccountHistoryEntry.ledger({
    required UnifiedTransactionViewModel vm,
    required int accountNetCents,
    required String signedAmountText,
    required FinanceAmountTone amountTone,
    String? directionalAccountLabel,
    String? feeHint,
  }) =>
      FinanceAccountHistoryEntry._(
        vm: vm,
        accountNetCents: accountNetCents,
        signedAmountText: signedAmountText,
        amountTone: amountTone,
        directionalAccountLabel: directionalAccountLabel,
        feeHint: feeHint,
      );

  factory FinanceAccountHistoryEntry.manualPortion({
    required UnifiedManualSplitPortionFeedItem item,
    required UnifiedTransactionViewModel parentVm,
    required int accountNetCents,
    required String signedAmountText,
    required FinanceAmountTone amountTone,
    String? feeHint,
  }) =>
      FinanceAccountHistoryEntry._(
        portion: item,
        parentVm: parentVm,
        accountNetCents: accountNetCents,
        signedAmountText: signedAmountText,
        amountTone: amountTone,
        feeHint: feeHint,
      );

  bool get isManualPortion => portion != null && parentVm != null;
  String get rowKey => isManualPortion ? portion!.key : vm!.entryId;
  bool get isEtb => isManualPortion ? portion!.isEtb : vm!.isEtb;
  bool get isVoided => isManualPortion ? portion!.isVoided : vm!.isVoided;
  bool get isSuperseded =>
      isManualPortion ? portion!.isSuperseded : vm!.isSuperseded;
  String get occurrenceDate =>
      isManualPortion ? portion!.occurrenceDate : vm!.occurrenceDate;
  DateTime get createdAt =>
      isManualPortion ? portion!.createdAt : vm!.createdAt;
  int get portionOrder => isManualPortion ? portion!.portionIndex : -1;
}

/// Partitioned active-ETB and legacy-non-ETB transaction history for a single
/// account, plus hidden inactive entry counts for the `Show Voided` toggle.
@immutable
class FinanceAccountHistorySectionData {
  final List<FinanceAccountHistoryEntry> etbEntries;
  final List<FinanceAccountHistoryEntry> legacyEntries;
  final int hiddenVoidedEtbCount;
  final int totalVoidedOrSupersededCount;

  const FinanceAccountHistorySectionData({
    required this.etbEntries,
    required this.legacyEntries,
    required this.hiddenVoidedEtbCount,
    required this.totalVoidedOrSupersededCount,
  });
}

/// Authoritative double-entry account history resolver delegating
/// presentation to [UnifiedTransactionPresenter] and computing net posting
/// impact strictly from ledger postings (`PostingModel`).
class FinanceAccountHistoryBuilder {
  const FinanceAccountHistoryBuilder._();

  static FinanceAccountHistorySectionData buildForAccount({
    required AccountModel account,
    required List<UnifiedTransactionViewModel> allViewModels,
    required Map<String, List<PostingModel>> postingsByEntry,
    required bool includeVoided,
  }) {
    final entries = <FinanceAccountHistoryEntry>[];
    var hiddenVoidedEtbCount = 0;
    var totalVoidedOrSupersededCount = 0;

    for (final vm in allViewModels) {
      if (vm.transactionType == UnifiedTransactionType.manualSplitExpense) {
        final portionItems =
            UnifiedTransactionPresenter.buildManualSplitPortionFeedItems(vm);
        if (portionItems.isNotEmpty) {
          final ps = postingsByEntry[vm.entryId] ?? const <PostingModel>[];
          final parentMatches = ps.any((p) => p.accountId == account.id) ||
              vm.involvedAccounts.any((a) => a.id == account.id);
          for (final portion in portionItems) {
            final matchesPortion =
                portion.primaryAccountId == account.id || parentMatches;
            if (!matchesPortion) continue;

            final bool isInactive = portion.isVoided || portion.isSuperseded;
            if (isInactive) {
              totalVoidedOrSupersededCount++;
              if (!includeVoided) {
                if (portion.isEtb) {
                  hiddenVoidedEtbCount++;
                }
                continue;
              }
            }

            final int signedCents = -portion.amountCents;
            final String formattedPortion =
                FinanceTransactionDetailSheet.formatVmCents(
              vm,
              portion.amountCents,
            );
            final String signedText = '-$formattedPortion';
            final FinanceAmountTone tone = isInactive
                ? FinanceAmountTone.muted
                : FinanceAmountTone.expense;
            final String? feeHint;
            if (portion.parentFeeCents > 0 && !vm.isMixedCurrency) {
              final feeText = FinanceTransactionDetailSheet.formatVmCents(
                vm,
                portion.parentFeeCents,
              );
              final totalText = FinanceTransactionDetailSheet.formatVmCents(
                vm,
                portion.parentTotalOutflowCents,
              );
              feeHint = 'Parent fee $feeText · Parent total $totalText';
            } else {
              feeHint = null;
            }

            entries.add(
              FinanceAccountHistoryEntry.manualPortion(
                item: portion,
                parentVm: vm,
                accountNetCents: signedCents,
                signedAmountText: signedText,
                amountTone: tone,
                feeHint: feeHint,
              ),
            );
          }
          continue;
        }
      }

      final ps = postingsByEntry[vm.entryId] ?? const <PostingModel>[];
      final bool matchesAccount = ps.any((p) => p.accountId == account.id) ||
          vm.involvedAccounts.any((a) => a.id == account.id);
      if (!matchesAccount) continue;

      final bool isInactive = vm.isVoided || vm.isSuperseded;
      if (isInactive) {
        totalVoidedOrSupersededCount++;
        if (!includeVoided) {
          if (vm.isEtb) {
            hiddenVoidedEtbCount++;
          }
          continue;
        }
      }

      final int netForAccount = _resolveAccountNetCents(
        accountId: account.id,
        vm: vm,
        postings: ps,
      );
      final String signedAmountText = _formatAccountSignedAmount(
        account: account,
        vm: vm,
        netForAccount: netForAccount,
      );
      final FinanceAmountTone tone = _resolveAccountAmountTone(
        vm: vm,
        netForAccount: netForAccount,
        isInactive: isInactive,
      );
      final String? directionalLabel = _resolveDirectionalAccountLabel(
        accountId: account.id,
        vm: vm,
      );
      final String? feeHint = _resolveAccountFeeHint(
        accountId: account.id,
        vm: vm,
        netForAccount: netForAccount,
      );

      entries.add(
        FinanceAccountHistoryEntry.ledger(
          vm: vm,
          accountNetCents: netForAccount,
          signedAmountText: signedAmountText,
          amountTone: tone,
          directionalAccountLabel: directionalLabel,
          feeHint: feeHint,
        ),
      );
    }

    entries.sort((a, b) {
      final dateCmp = b.occurrenceDate.compareTo(a.occurrenceDate);
      if (dateCmp != 0) return dateCmp;
      final createdCmp = b.createdAt.compareTo(a.createdAt);
      if (createdCmp != 0) return createdCmp;
      return a.portionOrder.compareTo(b.portionOrder);
    });

    final etbEntries = entries.where((e) => e.isEtb).toList(growable: false);
    final legacyEntries =
        entries.where((e) => !e.isEtb).toList(growable: false);

    return FinanceAccountHistorySectionData(
      etbEntries: etbEntries,
      legacyEntries: legacyEntries,
      hiddenVoidedEtbCount: hiddenVoidedEtbCount,
      totalVoidedOrSupersededCount: totalVoidedOrSupersededCount,
    );
  }

  static int _resolveAccountNetCents({
    required String accountId,
    required UnifiedTransactionViewModel vm,
    required List<PostingModel> postings,
  }) {
    final accountPostings = postings.where((p) => p.accountId == accountId);
    if (accountPostings.isEmpty) {
      return switch (vm.displayDirection) {
        UnifiedFinancialDirection.inflow => vm.amountCents,
        UnifiedFinancialDirection.outflow => -vm.amountCents,
        UnifiedFinancialDirection.internalTransfer ||
        UnifiedFinancialDirection.nonCash =>
          0,
      };
    }
    return accountPostings.fold<int>(
      0,
      (int sum, PostingModel p) =>
          sum +
          (p.direction == PostingDirection.debit
              ? p.amountCents
              : -p.amountCents),
    );
  }

  static String _formatAccountSignedAmount({
    required AccountModel account,
    required UnifiedTransactionViewModel vm,
    required int netForAccount,
  }) {
    if (vm.isMixedCurrency) {
      return FinanceTransactionDetailSheet.formatVmSignedAmount(vm);
    }
    if (vm.transactionType == UnifiedTransactionType.openingBalance) {
      final absText = FinanceTransactionDetailSheet.formatVmCents(
        vm,
        netForAccount.abs(),
      );
      if (account.type == AccountType.liability && netForAccount < 0) {
        return 'Owed: $absText';
      }
      if (netForAccount < 0) {
        return '-$absText';
      }
      return FinanceTransactionDetailSheet.formatVmCents(vm, netForAccount);
    }
    if (netForAccount > 0) {
      final formatted = FinanceTransactionDetailSheet.formatVmCents(
        vm,
        netForAccount,
      );
      return '+$formatted';
    }
    if (netForAccount < 0) {
      final formatted = FinanceTransactionDetailSheet.formatVmCents(
        vm,
        -netForAccount,
      );
      return '-$formatted';
    }
    return FinanceTransactionDetailSheet.formatVmCents(vm, 0);
  }

  static FinanceAmountTone _resolveAccountAmountTone({
    required UnifiedTransactionViewModel vm,
    required int netForAccount,
    required bool isInactive,
  }) {
    if (isInactive) return FinanceAmountTone.muted;
    if (vm.transactionType == UnifiedTransactionType.transfer ||
        vm.transactionType == UnifiedTransactionType.smsSplitTransfer) {
      return FinanceAmountTone.transfer;
    }
    if (vm.transactionType == UnifiedTransactionType.openingBalance) {
      return FinanceAmountTone.neutral;
    }
    if (netForAccount > 0) return FinanceAmountTone.income;
    if (netForAccount < 0) return FinanceAmountTone.expense;
    return FinanceAmountTone.neutral;
  }

  static String? _resolveDirectionalAccountLabel({
    required String accountId,
    required UnifiedTransactionViewModel vm,
  }) {
    if (vm.transactionType == UnifiedTransactionType.transfer ||
        vm.transactionType == UnifiedTransactionType.smsSplitTransfer) {
      if (vm.sourceAccountId == accountId &&
          vm.destinationAccountName != null) {
        return 'To ${vm.destinationAccountName!}';
      }
      if (vm.destinationAccountId == accountId &&
          vm.sourceAccountName != null) {
        return 'From ${vm.sourceAccountName!}';
      }
    }
    return vm.accountsDisplayLabel;
  }

  static String? _resolveAccountFeeHint({
    required String accountId,
    required UnifiedTransactionViewModel vm,
    required int netForAccount,
  }) {
    if (vm.feeCents <= 0 || vm.isMixedCurrency) return null;
    final feeFmt = FinanceTransactionDetailSheet.formatVmCents(vm, vm.feeCents);
    final principalFmt = FinanceTransactionDetailSheet.formatVmCents(
      vm,
      vm.principalCents,
    );
    final totalFmt = FinanceTransactionDetailSheet.formatVmCents(
      vm,
      vm.totalOutflowCents,
    );

    if (vm.transactionType == UnifiedTransactionType.transfer ||
        vm.transactionType == UnifiedTransactionType.smsSplitTransfer) {
      if (vm.sourceAccountId == accountId) {
        return 'Transfer $principalFmt · Includes $feeFmt fee';
      }
      if (vm.destinationAccountId == accountId &&
          vm.sourceAccountId != accountId) {
        return null;
      }
      if (netForAccount < 0) {
        return 'Source debited $totalFmt · Includes $feeFmt fee';
      }
      return null;
    }

    if (vm.transactionType == UnifiedTransactionType.lend ||
        vm.transactionType == UnifiedTransactionType.smsSplitReceivable) {
      return 'Friend owes $principalFmt · Your bank fee $feeFmt · '
          'Debited $totalFmt';
    }
    if (vm.transactionType == UnifiedTransactionType.borrow ||
        (vm.transactionType == UnifiedTransactionType.cashSettlement &&
            vm.direction == UnifiedFinancialDirection.inflow)) {
      return 'Principal $principalFmt · Personal bank fee $feeFmt';
    }
    return 'Principal $principalFmt · Includes $feeFmt fee';
  }
}

/// Embedded Stage 4.5b transaction history list scoped dynamically to the
/// currently selected account in the Accounts workspace.
class FinanceAccountTransactionHistory extends StatefulWidget {
  static const Key sectionKey = ValueKey<String>(
    'finance_account_history_section',
  );
  static const Key showVoidedSwitchKey = ValueKey<String>(
    'finance_account_history_show_voided_switch',
  );
  static const Key loadMoreButtonKey = ValueKey<String>(
    'finance_account_history_load_more_btn',
  );
  static const Key transactionCountFooterKey = ValueKey<String>(
    'finance_account_history_count_footer',
  );

  static String formatCountFooter({
    required int visibleCount,
    required int totalCount,
    required int hiddenVoidedCount,
    required bool showVoided,
  }) {
    final bool isFiltered = hiddenVoidedCount > 0 && !showVoided;
    final bool isPaginated = visibleCount < totalCount;
    final String noun = totalCount == 1 ? 'transaction' : 'transactions';
    final String label = isFiltered ? 'active $noun' : noun;
    final String base = isPaginated
        ? 'Showing $visibleCount of $totalCount $label'
        : '$totalCount $label';
    if (isFiltered) {
      return '$base ($hiddenVoidedCount hidden)';
    }
    return base;
  }

  static Key entryRowKey(String rowKey) =>
      ValueKey<String>('finance_account_history_row_$rowKey');

  final FinanceController controller;
  final AccountModel account;
  final bool showVoided;
  final ValueChanged<bool> onShowVoidedChanged;
  final int displayLimit;
  final VoidCallback onLoadMore;
  final VoidCallback? onOpenSmsDrafts;
  final void Function(String draftId)? onInspectSmsDraft;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;
  final List<UnifiedTransactionViewModel>? precomputedViewModels;
  final Map<String, List<PostingModel>>? postingsByEntry;

  const FinanceAccountTransactionHistory({
    super.key,
    required this.controller,
    required this.account,
    required this.showVoided,
    required this.onShowVoidedChanged,
    required this.displayLimit,
    required this.onLoadMore,
    this.onOpenSmsDrafts,
    this.onInspectSmsDraft,
    this.onOpenPeopleBalances,
    this.precomputedViewModels,
    this.postingsByEntry,
  });

  @override
  State<FinanceAccountTransactionHistory> createState() =>
      _FinanceAccountTransactionHistoryState();
}

class _FinanceAccountTransactionHistoryState
    extends State<FinanceAccountTransactionHistory> {
  bool _isOpeningDetail = false;
  bool _showLegacyEntries = false;

  @override
  void didUpdateWidget(covariant FinanceAccountTransactionHistory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.account.id != oldWidget.account.id && _showLegacyEntries) {
      _showLegacyEntries = false;
    }
  }

  Future<void> _openEntryDetail(
    String entryId, {
    int? manualPortionIndex,
  }) async {
    if (_isOpeningDetail || !mounted) return;
    _isOpeningDetail = true;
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
      _isOpeningDetail = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final state = widget.controller.state;

    final allViewModels = widget.precomputedViewModels ??
        UnifiedTransactionPresenter.presentAll(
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
    final Map<String, List<PostingModel>> postingsByEntry =
        widget.postingsByEntry ??
            (() {
              final map = <String, List<PostingModel>>{};
              for (final p in state.postings) {
                map.putIfAbsent(p.entryId, () => []).add(p);
              }
              return map;
            })();

    final historyData = FinanceAccountHistoryBuilder.buildForAccount(
      account: widget.account,
      allViewModels: allViewModels,
      postingsByEntry: postingsByEntry,
      includeVoided: widget.showVoided,
    );

    final visibleLimit = widget.displayLimit < historyData.etbEntries.length
        ? widget.displayLimit
        : historyData.etbEntries.length;
    final visibleEntries =
        historyData.etbEntries.take(visibleLimit).toList(growable: false);
    final hasMore = historyData.etbEntries.length > visibleLimit;
    final showVoidedToggle =
        historyData.totalVoidedOrSupersededCount > 0 || widget.showVoided;

    final dateGroups =
        <({String dateIso, List<FinanceAccountHistoryEntry> entries})>[];
    for (final entry in visibleEntries) {
      if (dateGroups.isEmpty ||
          dateGroups.last.dateIso != entry.occurrenceDate) {
        dateGroups.add((dateIso: entry.occurrenceDate, entries: [entry]));
      } else {
        dateGroups.last.entries.add(entry);
      }
    }

    return Column(
      key: FinanceAccountTransactionHistory.sectionKey,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FinanceSectionBar(
          title: 'Transactions',
        ),
        if (showVoidedToggle) ...[
          SizedBox(height: metrics.spacingSm),
          DaywellGroupedSection(
            margin: EdgeInsets.zero,
            children: [
              DaywellSwitchTile.finance(
                key: FinanceAccountTransactionHistory.showVoidedSwitchKey,
                leadingIcon: DaywellIcons.voided,
                title: 'Show Voided & Superseded',
                subtitle:
                    historyData.hiddenVoidedEtbCount > 0 && !widget.showVoided
                        ? '${historyData.hiddenVoidedEtbCount} hidden entry(s)'
                        : 'Include voided and replaced audit entries',
                value: widget.showVoided,
                onChanged: widget.onShowVoidedChanged,
              ),
            ],
          ),
        ],
        SizedBox(height: metrics.spacingCompact),
        if (visibleEntries.isEmpty)
          DaywellEmptyState.finance(
            compact: true,
            grouped: true,
            icon: DaywellIcons.receipt,
            message: historyData.hiddenVoidedEtbCount > 0 && !widget.showVoided
                ? 'No active transactions for ${widget.account.name}'
                : 'No transactions for ${widget.account.name} yet',
            subtitle: historyData.hiddenVoidedEtbCount > 0 && !widget.showVoided
                ? '${historyData.hiddenVoidedEtbCount} voided or superseded '
                    'entry(s) hidden.'
                : 'Income, expenses, transfers, splits, and settlements for '
                    'this account appear here. Record new entries in '
                    'Transactions.',
            actionLabel:
                historyData.hiddenVoidedEtbCount > 0 && !widget.showVoided
                    ? 'Show Voided (${historyData.hiddenVoidedEtbCount})'
                    : null,
            onActionPressed:
                historyData.hiddenVoidedEtbCount > 0 && !widget.showVoided
                    ? () => widget.onShowVoidedChanged(true)
                    : null,
          )
        else ...[
          for (final group in dateGroups)
            _buildDateGroupSection(context, group: group),
          if (hasMore)
            Padding(
              padding: EdgeInsets.only(top: metrics.spacingXs),
              child: Center(
                child: DaywellButton.finance(
                  key: FinanceAccountTransactionHistory.loadMoreButtonKey,
                  label: 'Load More '
                      '(${historyData.etbEntries.length - visibleLimit} '
                      'remaining)',
                  variant: DaywellFinanceButtonVariant.tinted,
                  size: DaywellFinanceButtonSize.medium,
                  onPressed: widget.onLoadMore,
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.only(
              top: hasMore ? metrics.spacingSm : metrics.spacingXs,
            ),
            child: Center(
              child: Text(
                FinanceAccountTransactionHistory.formatCountFooter(
                  visibleCount: visibleEntries.length,
                  totalCount: historyData.etbEntries.length,
                  hiddenVoidedCount: historyData.hiddenVoidedEtbCount,
                  showVoided: widget.showVoided,
                ),
                key: FinanceAccountTransactionHistory.transactionCountFooterKey,
                textAlign: TextAlign.center,
                style: DaywellTypography.withTabularFigures(
                  DaywellTypography.footnote(color: semantic.labelTertiary),
                ),
              ),
            ),
          ),
        ],
        if (historyData.legacyEntries.isNotEmpty) ...[
          SizedBox(height: metrics.spacingCompact),
          _buildLegacyEntriesCard(
            context,
            legacyEntries: historyData.legacyEntries,
          ),
        ],
      ],
    );
  }

  Widget _buildDateGroupSection(
    BuildContext context, {
    required ({String dateIso, List<FinanceAccountHistoryEntry> entries}) group,
  }) {
    final metrics = context.daywellMetrics;
    final dateObj = SharedDateFormatter.tryParseFlexibleToCalendarDate(
      group.dateIso,
    );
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
            _buildManualSplitPortionRow(context, entry: entry)
          else
            _buildTransactionRow(context, entry: entry),
      ],
    );
  }

  Widget _buildLegacyEntriesCard(
    BuildContext context, {
    required List<FinanceAccountHistoryEntry> legacyEntries,
  }) {
    final dateGroups =
        <({String dateIso, List<FinanceAccountHistoryEntry> entries})>[];
    for (final entry in legacyEntries) {
      if (dateGroups.isEmpty ||
          dateGroups.last.dateIso != entry.occurrenceDate) {
        dateGroups.add((dateIso: entry.occurrenceDate, entries: [entry]));
      } else {
        dateGroups.last.entries.add(entry);
      }
    }

    return FinanceCollapsibleCard(
      title: 'Legacy Entries (${legacyEntries.length}) · Read-Only',
      subtitle: 'Historical non-ETB entries touching ${widget.account.name}',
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
    required FinanceAccountHistoryEntry entry,
  }) {
    final vm = entry.vm!;
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final bool isInactive = vm.isVoided || vm.isSuperseded;
    final Color amountColor = _resolveToneColor(
      semantic,
      entry.amountTone,
      vm.status,
      isInactive: isInactive,
    );

    final subtitleParts = <String>[
      if (vm.categoryName != null) vm.categoryName!,
      if (entry.directionalAccountLabel != null) entry.directionalAccountLabel!,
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

    final String? originTag;
    if (vm.splitGroup != null) {
      final split = vm.splitGroup!;
      final splitKind = split.kind == UnifiedSplitGroupKind.smsSplit
          ? 'SMS Split'
          : 'Manual Split';
      originTag =
          '$splitKind (${split.portionIndex + 1}/${split.totalPortions})';
    } else if (vm.isSmsDerived && vm.smsContext != null) {
      originTag = 'SMS · ${vm.smsContext!.providerDisplayName}';
    } else {
      originTag = null;
    }

    final Color iconAccent = isInactive ? semantic.labelTertiary : amountColor;

    return DaywellListRow(
      key: FinanceAccountTransactionHistory.entryRowKey(entry.rowKey),
      leading: _HistoryLeadingBadge(
        icon: _resolveLedgerRowIcon(vm),
        accentColor: iconAccent,
      ),
      titleWidget: Text(
        vm.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: DaywellTypography.semanticBody(
          color: isInactive ? semantic.labelTertiary : semantic.labelPrimary,
        ).copyWith(
          fontWeight: FontWeight.w600,
          decoration: isInactive ? TextDecoration.lineThrough : null,
        ),
      ),
      subtitleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            subtitleText,
            style: DaywellTypography.footnote(color: semantic.labelSecondary),
          ),
          if (entry.feeHint != null) ...[
            SizedBox(height: metrics.spacingXxs),
            Text(
              entry.feeHint!,
              style: DaywellTypography.caption1(color: semantic.labelTertiary),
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
        text: entry.signedAmountText,
        color: amountColor,
        isProminent: true,
        strikethrough: isInactive,
        textAlign: TextAlign.end,
      ),
      showChevron: true,
      semanticLabel: [
        vm.title,
        vm.typeLabel,
        if (subtitleText != vm.typeLabel) subtitleText,
        if (originTag != null) originTag,
        if (vm.isSuperseded)
          'Superseded'
        else if (vm.isVoided)
          'Voided'
        else if (vm.status == UnifiedTransactionStatus.legacyNonEtb)
          'Legacy (${vm.currencyCode ?? 'Non-ETB'})'
        else if (vm.status == UnifiedTransactionStatus.needsCurrencyReview)
          'Legacy · Unclassified',
        if (vm.isRefundEntry)
          'Refund'
        else if (vm.isFullyRefunded)
          'Refunded'
        else if (vm.isPartiallyRefunded)
          'Partial Refund',
        if (vm.isCorrected && !vm.isSuperseded) 'Edited',
        entry.signedAmountText,
        dateText,
      ].join(', '),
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
    required FinanceAccountHistoryEntry entry,
  }) {
    final item = entry.portion!;
    final parentVm = entry.parentVm!;
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final bool isInactive = item.isVoided || item.isSuperseded;
    final Color amountColor =
        isInactive ? semantic.labelTertiary : semantic.expense;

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

    final IconData iconData =
        item.allocationKind == UnifiedManualSplitAllocationKind.receivable
            ? DaywellIcons.people
            : DaywellIcons.split;

    return DaywellListRow(
      key: FinanceAccountTransactionHistory.entryRowKey(entry.rowKey),
      leading: _HistoryLeadingBadge(
        icon: isInactive ? DaywellIcons.voided : iconData,
        accentColor: amountColor,
      ),
      titleWidget: Text(
        item.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: DaywellTypography.semanticBody(
          color: isInactive ? semantic.labelTertiary : semantic.labelPrimary,
        ).copyWith(
          fontWeight: FontWeight.w600,
          decoration: isInactive ? TextDecoration.lineThrough : null,
        ),
      ),
      subtitleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            subtitleText,
            style: DaywellTypography.footnote(color: semantic.labelSecondary),
          ),
          if (entry.feeHint != null) ...[
            SizedBox(height: metrics.spacingXxs),
            Text(
              entry.feeHint!,
              style: DaywellTypography.caption1(color: semantic.labelTertiary),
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
        text: entry.signedAmountText,
        color: amountColor,
        isProminent: true,
        strikethrough: isInactive,
        textAlign: TextAlign.end,
      ),
      showChevron: true,
      semanticLabel: [
        item.title,
        item.typeLabel,
        if (subtitleText != item.typeLabel) subtitleText,
        item.splitBadgeLabel,
        if (item.isSuperseded)
          'Superseded'
        else if (item.isVoided)
          'Voided'
        else if (parentVm.status == UnifiedTransactionStatus.legacyNonEtb)
          'Legacy (${parentVm.currencyCode ?? 'Non-ETB'})'
        else if (parentVm.status ==
            UnifiedTransactionStatus.needsCurrencyReview)
          'Legacy · Unclassified',
        if (item.isCorrected && !item.isSuperseded) 'Edited',
        entry.signedAmountText,
        dateText,
      ].join(', '),
      onTap: () => unawaited(
        _openEntryDetail(
          item.parentEntryId,
          manualPortionIndex: item.portionIndex,
        ),
      ),
    );
  }

  Color _resolveToneColor(
    DaywellSemanticColors semantic,
    FinanceAmountTone tone,
    UnifiedTransactionStatus status, {
    required bool isInactive,
  }) {
    if (isInactive) return semantic.labelTertiary;
    if (status == UnifiedTransactionStatus.needsCurrencyReview) {
      return semantic.warning;
    }
    return switch (tone) {
      FinanceAmountTone.income => semantic.income,
      FinanceAmountTone.expense => semantic.expense,
      FinanceAmountTone.transfer => semantic.transfer,
      FinanceAmountTone.muted => semantic.labelTertiary,
      FinanceAmountTone.neutral => semantic.labelPrimary,
    };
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
}

class _HistoryLeadingBadge extends StatelessWidget {
  final IconData icon;
  final Color accentColor;

  const _HistoryLeadingBadge({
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
