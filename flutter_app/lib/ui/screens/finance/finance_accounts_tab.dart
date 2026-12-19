import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_reconciliation.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../widgets/finance/finance_account_carousel.dart';
import '../../widgets/finance/finance_account_sheets.dart';
import '../../widgets/finance/finance_account_transaction_history.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_sms_drafts_sheet.dart';

/// Card-first Accounts Workspace: pinned collapsible payment-card-inspired
/// Daywell account header with circular swipe navigation and embedded
/// account-specific transaction history.
///
/// Account creation, inspection actions, starting-balance adjustments,
/// balance-check navigation, and account lifecycle actions live in Finance
/// Settings (`FinanceAccountManagementScreen`).
class FinanceAccountsTab extends StatefulWidget {
  static const Key scrollViewKey = ValueKey<String>(
    'finance_accounts_scroll_view',
  );

  final FinanceController controller;
  final VoidCallback? onOpenTransactions;
  final VoidCallback? onOpenMoreReconciliation;
  final VoidCallback? onOpenSmsDrafts;
  final void Function(String draftId)? onInspectSmsDraft;
  final VoidCallback? onOpenLegacyArchive;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;
  final String? selectedAccountId;
  final ValueChanged<String>? onSelectedAccountChanged;

  const FinanceAccountsTab({
    super.key,
    required this.controller,
    this.onOpenTransactions,
    this.onOpenMoreReconciliation,
    this.onOpenSmsDrafts,
    this.onInspectSmsDraft,
    this.onOpenLegacyArchive,
    this.onOpenPeopleBalances,
    this.selectedAccountId,
    this.onSelectedAccountChanged,
  });

  @override
  State<FinanceAccountsTab> createState() => _FinanceAccountsTabState();
}

class _FinanceAccountsTabState extends State<FinanceAccountsTab> {
  static const String _pageStorageSelectionKey =
      'finance_accounts_selected_account_id';

  final ScrollController _scrollCtrl = ScrollController();
  bool _showArchivedAccounts = false;
  bool _showLegacyArchive = false;
  bool _showVoidedTransactions = false;
  int _txDisplayLimit = 30;
  String? _localSelectedAccountId;

  @override
  void initState() {
    super.initState();
    _localSelectedAccountId = widget.selectedAccountId;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_localSelectedAccountId == null && widget.selectedAccountId == null) {
      final stored = PageStorage.maybeOf(context)?.readState(
        context,
        identifier: _pageStorageSelectionKey,
      );
      if (stored is String && stored.isNotEmpty) {
        _localSelectedAccountId = stored;
      }
    }
  }

  @override
  void didUpdateWidget(covariant FinanceAccountsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedAccountId != oldWidget.selectedAccountId &&
        widget.selectedAccountId != null) {
      _localSelectedAccountId = widget.selectedAccountId;
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _handleSelectAccount(String accountId) {
    if (_localSelectedAccountId != accountId) {
      setState(() {
        _localSelectedAccountId = accountId;
        _txDisplayLimit = 30;
      });
    }
    PageStorage.maybeOf(context)?.writeState(
      context,
      accountId,
      identifier: _pageStorageSelectionKey,
    );
    widget.onSelectedAccountChanged?.call(accountId);
  }

  String? _resolveSelectedAccountId(List<AccountModel> eligibleAccounts) {
    if (eligibleAccounts.isEmpty) return null;
    final candidate = widget.selectedAccountId ?? _localSelectedAccountId;
    if (candidate != null &&
        eligibleAccounts.any((account) => account.id == candidate)) {
      return candidate;
    }
    return eligibleAccounts.first.id;
  }

  @override
  Widget build(BuildContext context) {
    final Widget body = ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => _buildContent(context),
    );
    if (DaywellFinanceTheme.isActive(context)) {
      return body;
    }
    return FinanceThemeScope(child: body);
  }

  Widget _buildContent(BuildContext context) {
    final state = widget.controller.state;
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final brightness = Theme.of(context).brightness;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final activeUserAccounts = state.activeEtbUserAccounts;
    final archivedAccounts = state.archivedEtbAccounts;
    final legacyNonEtbAccounts = state.legacyNonEtbAccounts;
    final legacyEntriesCount = state.legacyNonEtbEntryCount;

    final summaries = FinanceReconciliationHelper.buildAccountSummaries(
      accounts: state.accounts,
      entries: state.journalEntries,
      postings: state.postings,
      smsDrafts: state.smsDrafts,
    );
    final summaryById = {for (final s in summaries) s.accountId: s};
    final discrepancyCount = summaries.where((s) => s.isDiscrepancy).length;
    final resolvedSelectedId = _resolveSelectedAccountId(activeUserAccounts);
    final carouselItems = [
      for (final account in activeUserAccounts)
        FinanceAccountCarouselItem(
          account: account,
          balanceCents: state.getAccountBalanceCents(account),
          summary: summaryById[account.id],
        ),
    ];

    FinanceAccountCarouselItem? resolvedSelectedItem;
    if (carouselItems.isNotEmpty && resolvedSelectedId != null) {
      for (final item in carouselItems) {
        if (item.account.id == resolvedSelectedId) {
          resolvedSelectedItem = item;
          break;
        }
      }
      resolvedSelectedItem ??= carouselItems.first;
    }

    final List<UnifiedTransactionViewModel>? allViewModels =
        resolvedSelectedItem == null
            ? null
            : UnifiedTransactionPresenter.presentAll(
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
    final Map<String, List<PostingModel>>? postingsByEntry =
        resolvedSelectedItem == null
            ? null
            : (() {
                final map = <String, List<PostingModel>>{};
                for (final p in state.postings) {
                  map.putIfAbsent(p.entryId, () => []).add(p);
                }
                return map;
              })();

    final Widget? discrepancyBanner = discrepancyCount > 0
        ? DaywellStatusBanner.financeCompact(
            tone: DaywellStatusTone.warning,
            title: '$discrepancyCount account(s) differ from latest SMS',
            message:
                'Tap the account card to compare SMS details or add an entry.',
            actionLabel: 'Review in Transactions',
            onActionPressed: widget.onOpenSmsDrafts ??
                () => FinanceSmsDraftsSheet.openReviewScreen(
                      context,
                      controller: widget.controller,
                      startInSingleDraftReview: false,
                    ),
          )
        : null;
    final Widget? secondaryArchiveSections = _buildSecondaryArchiveSections(
      context,
      archivedAccounts: archivedAccounts,
      legacyNonEtbAccounts: legacyNonEtbAccounts,
      legacyEntriesCount: legacyEntriesCount,
      summaryById: summaryById,
    );

    final double hMargin = metrics.screenMarginHorizontal;

    return ColoredBox(
      color: semantic.groupedBackground,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double availableWidth = constraints.hasBoundedWidth
              ? constraints.maxWidth
              : MediaQuery.sizeOf(context).width;

          if (activeUserAccounts.isEmpty) {
            return CustomScrollView(
              key: FinanceAccountsTab.scrollViewKey,
              controller: _scrollCtrl,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.all(hMargin),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (discrepancyBanner != null) ...[
                          discrepancyBanner,
                          SizedBox(height: metrics.spacingCompact),
                        ],
                        DaywellEmptyState.finance(
                          icon: DaywellIcons.wallet,
                          message: 'No active accounts yet',
                          subtitle: 'Add an ETB cash, bank, or savings account '
                              'here or from Account Management in Settings.',
                          actionLabel: 'Add Account',
                          actionIcon: DaywellIcons.add,
                          onActionPressed: () =>
                              FinanceAccountSheets.openAccountEditorSheet(
                            context,
                            controller: widget.controller,
                          ),
                        ),
                        if (secondaryArchiveSections != null) ...[
                          SizedBox(height: metrics.spacingMd),
                          secondaryArchiveSections,
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            );
          }

          final headerExtents = computeFinanceAccountHeaderExtents(
            context: context,
            availableWidth: availableWidth,
            itemCount: carouselItems.length,
          );

          return CustomScrollView(
            key: FinanceAccountsTab.scrollViewKey,
            controller: _scrollCtrl,
            slivers: [
              SliverPersistentHeader(
                pinned: true,
                delegate: FinanceAccountHeaderSliverDelegate(
                  items: carouselItems,
                  selectedAccountId: resolvedSelectedId,
                  expandedHeight: headerExtents.maxExtent,
                  collapsedHeight: headerExtents.minExtent,
                  cardHeight: headerExtents.cardHeight,
                  availableWidth: availableWidth,
                  textScale: textScale,
                  brightness: brightness,
                  disableAnimations: disableAnimations,
                  onSelectedAccountChanged: _handleSelectAccount,
                  onOpenDetails: (item) =>
                      FinanceAccountSheets.openAccountDetailSheet(
                    context,
                    controller: widget.controller,
                    account: item.account,
                    initialSummary: item.summary,
                    onOpenTransactions: widget.onOpenTransactions,
                    onOpenMoreReconciliation: widget.onOpenMoreReconciliation,
                    onOpenSmsDrafts: widget.onOpenSmsDrafts,
                    onInspectSmsDraft: widget.onInspectSmsDraft,
                    onOpenPeopleBalances: widget.onOpenPeopleBalances,
                  ),
                ),
              ),
              if (discrepancyBanner != null)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    hMargin,
                    metrics.spacingSm,
                    hMargin,
                    0.0,
                  ),
                  sliver: SliverToBoxAdapter(child: discrepancyBanner),
                ),
              if (resolvedSelectedItem != null)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    hMargin,
                    discrepancyBanner != null
                        ? metrics.spacingCompact
                        : metrics.spacingSm,
                    hMargin,
                    0.0,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: FinanceAccountTransactionHistory(
                      controller: widget.controller,
                      account: resolvedSelectedItem.account,
                      showVoided: _showVoidedTransactions,
                      onShowVoidedChanged: (bool value) =>
                          setState(() => _showVoidedTransactions = value),
                      displayLimit: _txDisplayLimit,
                      onLoadMore: () => setState(() => _txDisplayLimit += 25),
                      onOpenSmsDrafts: widget.onOpenSmsDrafts,
                      onInspectSmsDraft: widget.onInspectSmsDraft,
                      onOpenPeopleBalances: widget.onOpenPeopleBalances,
                      precomputedViewModels: allViewModels,
                      postingsByEntry: postingsByEntry,
                    ),
                  ),
                ),
              if (secondaryArchiveSections != null)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    hMargin,
                    metrics.spacingMd,
                    hMargin,
                    metrics.spacingXl,
                  ),
                  sliver: SliverToBoxAdapter(child: secondaryArchiveSections),
                )
              else
                SliverToBoxAdapter(
                  child: SizedBox(height: metrics.spacingXl),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget? _buildSecondaryArchiveSections(
    BuildContext context, {
    required List<AccountModel> archivedAccounts,
    required List<AccountModel> legacyNonEtbAccounts,
    required int legacyEntriesCount,
    required Map<String, AccountReconciliationSummary> summaryById,
  }) {
    final bool hasArchived = archivedAccounts.isNotEmpty;
    final bool hasLegacy =
        legacyNonEtbAccounts.isNotEmpty || legacyEntriesCount > 0;
    if (!hasArchived && !hasLegacy) return null;

    final state = widget.controller.state;
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final selectedId = _resolveSelectedAccountId(state.activeEtbUserAccounts);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasArchived) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: DaywellButton.finance(
              label: _showArchivedAccounts
                  ? 'Hide Archived (${archivedAccounts.length})'
                  : 'Show Archived (${archivedAccounts.length})',
              variant: DaywellFinanceButtonVariant.plain,
              size: DaywellFinanceButtonSize.medium,
              onPressed: () => setState(
                () => _showArchivedAccounts = !_showArchivedAccounts,
              ),
            ),
          ),
          if (_showArchivedAccounts)
            for (final acc in archivedAccounts) ...[
              SizedBox(height: metrics.spacingSm),
              FinanceAccountCard(
                item: FinanceAccountCarouselItem(
                  account: acc,
                  balanceCents: state.getAccountBalanceCents(acc),
                  summary: summaryById[acc.id],
                  isArchivedView: true,
                ),
                isSelected: false,
                showActionsMenu: true,
                onTap: () => FinanceAccountSheets.openAccountDetailSheet(
                  context,
                  controller: widget.controller,
                  account: acc,
                  initialSummary: summaryById[acc.id],
                  onOpenTransactions: widget.onOpenTransactions,
                  onOpenMoreReconciliation: widget.onOpenMoreReconciliation,
                  onOpenSmsDrafts: widget.onOpenSmsDrafts,
                  onInspectSmsDraft: widget.onInspectSmsDraft,
                  onOpenPeopleBalances: widget.onOpenPeopleBalances,
                ),
                onActionSelected: (action) =>
                    FinanceAccountSheets.handleCardAction(
                  context,
                  controller: widget.controller,
                  account: acc,
                  summary: summaryById[acc.id],
                  action: action,
                  selectedAccountId: selectedId,
                  onSelectedAccountChanged: _handleSelectAccount,
                  onOpenTransactions: widget.onOpenTransactions,
                  onOpenMoreReconciliation: widget.onOpenMoreReconciliation,
                  onOpenSmsDrafts: widget.onOpenSmsDrafts,
                  onInspectSmsDraft: widget.onInspectSmsDraft,
                  onOpenPeopleBalances: widget.onOpenPeopleBalances,
                  isMounted: () => mounted,
                ),
              ),
            ],
        ],
        if (hasLegacy) ...[
          if (hasArchived) SizedBox(height: metrics.spacingCompact),
          FinanceCollapsibleCard(
            title: 'Legacy Non-ETB Archive (Read-Only)',
            subtitle: '${legacyNonEtbAccounts.length} account(s) · '
                '$legacyEntriesCount entry(s) excluded from ETB',
            leadingIcon: DaywellIcons.archive,
            leadingIconColor: semantic.labelSecondary,
            isExpanded: _showLegacyArchive,
            onToggle: () =>
                setState(() => _showLegacyArchive = !_showLegacyArchive),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final acc in legacyNonEtbAccounts) ...[
                  FinanceAccountSheets.buildLegacyAccountRow(
                    context,
                    controller: widget.controller,
                    account: acc,
                  ),
                  SizedBox(height: metrics.spacingSm),
                ],
                if (legacyEntriesCount > 0 &&
                    (widget.onOpenLegacyArchive != null ||
                        widget.onOpenTransactions != null))
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: DaywellButton.finance(
                      label: widget.onOpenLegacyArchive != null
                          ? 'Open Legacy Archive'
                          : 'View in Transactions',
                      leadingIcon: DaywellIcons.archive,
                      variant: DaywellFinanceButtonVariant.plain,
                      size: DaywellFinanceButtonSize.medium,
                      onPressed: widget.onOpenLegacyArchive ??
                          widget.onOpenTransactions,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
