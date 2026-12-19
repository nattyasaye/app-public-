import 'dart:async';

import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/finance_contracts.dart';
import '../../../domain/finance/finance_reconciliation.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../widgets/finance/finance_account_carousel.dart';
import '../../widgets/finance/finance_account_transaction_history.dart';
import '../../widgets/finance/finance_modal_theme.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/finance/finance_transaction_detail_sheet.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_composer_sheet.dart';
import 'finance_formatters.dart';
import 'finance_sms_drafts_sheet.dart';

/// Stage 4.5a–4.5c Accounts Workspace: pinned collapsible Daywell account card
/// header, swipeable account switching, Available to Spend breakdown, Selected
/// Account actions, embedded account-specific transaction history, and
/// Finance-scoped account detail, editor, and opening-balance sheets.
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
    final breakdown = state.availableToSpendBreakdown;

    final activeUserAccounts = state.activeEtbUserAccounts;
    final archivedAccounts = state.archivedEtbAccounts;
    final legacyNonEtbAccounts = state.legacyNonEtbAccounts;
    final legacyEntriesCount = state.legacyNonEtbEntryCount;
    final creditCardAccounts = activeUserAccounts
        .where((a) => a.subType.isCreditCard)
        .toList(growable: false);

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

    final Widget balancesCard = _buildAccountBalancesCard(
      context,
      activeAccountCount: activeUserAccounts.length,
      breakdown: breakdown,
      creditCardAccounts: creditCardAccounts,
    );
    final Widget? discrepancyBanner = discrepancyCount > 0
        ? DaywellStatusBanner.finance(
            tone: DaywellStatusTone.warning,
            title: '$discrepancyCount account(s) differ from latest SMS',
            message:
                'Tap an account to compare SMS details or add a missing entry.',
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
                        balancesCard,
                        if (discrepancyBanner != null) ...[
                          SizedBox(height: metrics.spacingCompact),
                          discrepancyBanner,
                        ],
                        SizedBox(height: metrics.spacingMd),
                        DaywellEmptyState.finance(
                          icon: DaywellIcons.wallet,
                          message: 'No active accounts yet',
                          subtitle: 'Add an ETB cash, bank, or savings account '
                              'to start tracking balances.',
                          actionLabel: 'Add Account',
                          actionIcon: DaywellIcons.add,
                          onActionPressed: () =>
                              _openAccountEditorSheet(context),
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
                  onOpenDetails: (item) => _openAccountDetailSheet(
                    context,
                    item.account,
                    item.summary,
                  ),
                  onEditAccount: (item) => _openAccountEditorSheet(
                    context,
                    existing: item.account,
                  ),
                  onReviseOpeningBalance: (item) =>
                      _openOpeningBalanceRevisionSheet(
                    context,
                    item.account,
                    summary: item.summary,
                  ),
                  onToggleArchiveAccount: (item) => _handleAccountCardAction(
                    context,
                    item.account,
                    item.summary,
                    item.isArchivedView
                        ? FinanceAccountCardAction.unarchive
                        : FinanceAccountCardAction.archive,
                  ),
                  onDeleteAccount: (item) => _handleAccountCardAction(
                    context,
                    item.account,
                    item.summary,
                    FinanceAccountCardAction.delete,
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  hMargin,
                  metrics.spacingSm,
                  hMargin,
                  0.0,
                ),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      balancesCard,
                      if (discrepancyBanner != null) ...[
                        SizedBox(height: metrics.spacingCompact),
                        discrepancyBanner,
                      ],
                      if (resolvedSelectedItem != null) ...[
                        SizedBox(height: metrics.spacingCompact),
                        FinanceSelectedAccountActionsSection(
                          item: resolvedSelectedItem,
                          onOpenDetails: () => _openAccountDetailSheet(
                            context,
                            resolvedSelectedItem!.account,
                            resolvedSelectedItem.summary,
                          ),
                          onEditAccount: () => _openAccountEditorSheet(
                            context,
                            existing: resolvedSelectedItem!.account,
                          ),
                          onReviseOpeningBalance: () =>
                              _openOpeningBalanceRevisionSheet(
                            context,
                            resolvedSelectedItem!.account,
                            summary: resolvedSelectedItem.summary,
                          ),
                          onOpenBalanceCheck: widget.onOpenMoreReconciliation,
                        ),
                      ],
                      SizedBox(height: metrics.spacingMd),
                    ],
                  ),
                ),
              ),
              if (resolvedSelectedItem != null)
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: hMargin),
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

  Widget _buildAccountBalancesCard(
    BuildContext context, {
    required int activeAccountCount,
    required AvailableToSpendBreakdown breakdown,
    required List<AccountModel> creditCardAccounts,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;

    return DaywellCard(
      color: semantic.groupedSecondaryBackground,
      borderColor: semantic.separator,
      borderWidth: hairline,
      borderRadius: metrics.groupedSectionRadius,
      elevation: metrics.elevationNone,
      padding: EdgeInsets.symmetric(
        horizontal: metrics.spacingMd,
        vertical: metrics.spacingCompact,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: metrics.spacingSm,
            runSpacing: metrics.spacingSm,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Account Balances',
                    style: DaywellTypography.title3(
                      color: semantic.labelPrimary,
                    ).copyWith(fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: metrics.spacingXxs),
                  Text(
                    '$activeAccountCount active ETB account(s)',
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: metrics.spacingXs,
                runSpacing: metrics.spacingXs,
                children: [
                  if (widget.onOpenMoreReconciliation != null)
                    DaywellButton.finance(
                      key: const ValueKey<String>(
                        'finance_accounts_balance_check_btn',
                      ),
                      label: 'Balance Check',
                      leadingIcon: DaywellIcons.balanceScale,
                      variant: DaywellFinanceButtonVariant.gray,
                      size: DaywellFinanceButtonSize.small,
                      onPressed: widget.onOpenMoreReconciliation,
                    ),
                  DaywellButton.finance(
                    label: '+ Add Account',
                    variant: DaywellFinanceButtonVariant.filled,
                    size: DaywellFinanceButtonSize.small,
                    onPressed: () => _openAccountEditorSheet(context),
                  ),
                ],
              ),
            ],
          ),
          SizedBox(height: metrics.spacingSm),
          Divider(
            height: hairline,
            thickness: hairline,
            color: semantic.separator,
          ),
          SizedBox(height: metrics.spacingSm),
          Wrap(
            spacing: metrics.spacingSm,
            runSpacing: metrics.spacingXs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Available to Spend',
                style: DaywellTypography.footnote(
                  color: semantic.labelSecondary,
                ).copyWith(fontWeight: FontWeight.w600),
              ),
              const FinanceInfoButton(
                title: 'Available to Spend',
                message:
                    'Calculated from liquid ETB accounts minus credit card '
                    'obligations, due commitments, and virtual reserves. '
                    'Protected Savings Vaults are excluded.',
              ),
              if (breakdown.availableToSpendCents < 0)
                const DaywellStatusBadge.finance(
                  label: 'Shortfall',
                  tone: DaywellStatusTone.error,
                  icon: DaywellIcons.warning,
                  compact: true,
                ),
            ],
          ),
          SizedBox(height: metrics.spacingXxs),
          FinanceAmountText(
            text: FinanceUiFormatters.formatEtbCents(
              breakdown.availableToSpendCents,
            ),
            tone: breakdown.availableToSpendCents < 0
                ? FinanceAmountTone.expense
                : FinanceAmountTone.income,
            isProminent: true,
            maxLines: 2,
          ),
          SizedBox(height: metrics.spacingSm),
          Wrap(
            spacing: metrics.spacingLg,
            runSpacing: metrics.spacingSm,
            children: [
              FinanceStatCell(
                label: 'Everyday Cash',
                value: FinanceUiFormatters.formatEtbCents(
                  breakdown.liquidCashCents,
                ),
                tone: FinanceAmountTone.income,
              ),
              FinanceStatCell(
                label: 'Vaults',
                value: FinanceUiFormatters.formatEtbCents(
                  breakdown.vaultSavingsCents,
                ),
                supportingText: 'Protected · excluded',
              ),
              if (creditCardAccounts.isNotEmpty ||
                  breakdown.shortTermCreditOwedCents > 0 ||
                  breakdown.prepaidCardCreditCents > 0)
                FinanceStatCell(
                  label: breakdown.prepaidCardCreditCents > 0 &&
                          breakdown.shortTermCreditOwedCents == 0
                      ? 'Prepaid Card Credit'
                      : 'Credit Cards Owed',
                  value: breakdown.prepaidCardCreditCents > 0 &&
                          breakdown.shortTermCreditOwedCents == 0
                      ? FinanceUiFormatters.formatEtbCents(
                          breakdown.prepaidCardCreditCents,
                        )
                      : FinanceUiFormatters.formatEtbCents(
                          breakdown.shortTermCreditOwedCents,
                        ),
                  tone: breakdown.shortTermCreditOwedCents > 0
                      ? FinanceAmountTone.expense
                      : FinanceAmountTone.income,
                ),
            ],
          ),
        ],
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
                onTap: () => _openAccountDetailSheet(
                  context,
                  acc,
                  summaryById[acc.id],
                ),
                onActionSelected: (action) => _handleAccountCardAction(
                  context,
                  acc,
                  summaryById[acc.id],
                  action,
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
                  _buildLegacyAccountRow(context, acc),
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

  Future<void> _handleAccountCardAction(
    BuildContext context,
    AccountModel account,
    AccountReconciliationSummary? summary,
    FinanceAccountCardAction action,
  ) async {
    switch (action) {
      case FinanceAccountCardAction.details:
        await _openAccountDetailSheet(context, account, summary);
      case FinanceAccountCardAction.edit:
        await _openAccountEditorSheet(context, existing: account);
      case FinanceAccountCardAction.reviseOpeningBalance:
        await _openOpeningBalanceRevisionSheet(
          context,
          account,
          summary: summary,
        );
      case FinanceAccountCardAction.archive:
        final selectedBeforeArchive = _resolveSelectedAccountId(
          widget.controller.state.activeEtbUserAccounts,
        );
        await widget.controller.archiveAccount(account.id);
        final err = widget.controller.state.errorMessage;
        if (err != null && context.mounted) {
          showFinanceSnackBar(context, message: err);
        } else if (err == null &&
            mounted &&
            selectedBeforeArchive == account.id) {
          final remaining = widget.controller.state.activeEtbUserAccounts;
          if (remaining.isNotEmpty) {
            _handleSelectAccount(remaining.first.id);
          }
        }
      case FinanceAccountCardAction.unarchive:
        await widget.controller.unarchiveAccount(account.id);
        final err = widget.controller.state.errorMessage;
        if (err != null && context.mounted) {
          showFinanceSnackBar(context, message: err);
        }
      case FinanceAccountCardAction.delete:
        final confirmed = await showFinanceConfirmationDialog(
          context,
          title: 'Delete Account?',
          message:
              'Delete "${account.name}" permanently? Accounts with recorded '
              'transactions can be archived instead.',
          confirmLabel: 'Delete',
          isDestructive: true,
          icon: DaywellIcons.delete,
        );
        if (confirmed) {
          final selectedBeforeDelete = _resolveSelectedAccountId(
            widget.controller.state.activeEtbUserAccounts,
          );
          await widget.controller.deleteAccount(account.id);
          final err = widget.controller.state.errorMessage;
          if (err != null && context.mounted) {
            showFinanceSnackBar(context, message: err);
          } else if (err == null &&
              mounted &&
              selectedBeforeDelete == account.id) {
            final remaining = widget.controller.state.activeEtbUserAccounts;
            if (remaining.isNotEmpty) {
              _handleSelectAccount(remaining.first.id);
            }
          }
        }
    }
  }

  Widget _buildLegacyAccountRow(BuildContext context, AccountModel account) {
    final state = widget.controller.state;
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final balanceCents = state.getAccountBalanceCents(account);
    final currencyTier =
        DoubleEntryEngine.classifyCurrencyCode(account.currencyCode);
    final normalizedCode =
        DoubleEntryEngine.normalizeCurrencyCode(account.currencyCode);
    final formattedBal = FinanceUiFormatters.formatCurrencyCents(
      balanceCents,
      currencyCode: account.currencyCode,
    );

    return DaywellCard(
      color: semantic.groupedSecondaryBackground,
      borderColor: semantic.separator,
      borderWidth: hairline,
      borderRadius: metrics.groupedSectionRadius,
      elevation: metrics.elevationNone,
      padding: EdgeInsets.all(metrics.spacingMd),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: metrics.spacingXs,
                  runSpacing: metrics.spacingXs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      account.name,
                      style: DaywellTypography.subhead(
                        color: semantic.labelPrimary,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                    DaywellStatusBadge.finance(
                      label:
                          currencyTier == CurrencyValidationTier.verifiedNonEtb
                              ? 'Legacy ($normalizedCode) · Read-only'
                              : 'Legacy · Read-only',
                      tone: DaywellStatusTone.warning,
                      showIcon: false,
                      compact: true,
                    ),
                  ],
                ),
                SizedBox(height: metrics.spacingXxs),
                Text(
                  '${FinanceUiFormatters.accountSubTypeLabel(account.subType)}'
                  '${account.isArchived ? ' · Archived' : ''}',
                  style: DaywellTypography.footnote(
                    color: semantic.labelSecondary,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: metrics.spacingSm),
          FinanceAmountText(
            text: account.type == AccountType.liability
                ? 'Owed: $formattedBal'
                : formattedBal,
            tone: FinanceAmountTone.muted,
          ),
        ],
      ),
    );
  }

  Future<void> _openAccountDetailSheet(
    BuildContext context,
    AccountModel account,
    AccountReconciliationSummary? initialSummary,
  ) async {
    var isOpeningDetail = false;

    void dismissAccountSheet(BuildContext sheetCtx) {
      final route = ModalRoute.of(sheetCtx);
      if (route != null && route.isActive) {
        if (route.isCurrent) {
          Navigator.of(sheetCtx).pop();
        } else {
          Navigator.of(sheetCtx).removeRoute(route);
        }
      }
    }

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.large,
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      scrollableBuilder: (BuildContext sheetCtx, ScrollController scrollCtrl) {
        return ListenableBuilder(
          listenable: widget.controller,
          builder: (sheetCtx, _) {
            final state = widget.controller.state;
            final currentAccount =
                state.accounts.where((a) => a.id == account.id).firstOrNull ??
                    account;
            final balanceCents = state.getAccountBalanceCents(currentAccount);
            final accountById = {for (final a in state.accounts) a.id: a};
            final summary = FinanceReconciliationHelper.buildAccountSummaries(
                  accounts: state.accounts,
                  entries: state.journalEntries,
                  postings: state.postings,
                  smsDrafts: state.smsDrafts,
                ).where((s) => s.accountId == currentAccount.id).firstOrNull ??
                initialSummary;

            final relatedEntryIds = state.postings
                .where((p) => p.accountId == currentAccount.id)
                .map((p) => p.entryId)
                .toSet();
            final recentEntries = state.journalEntries
                .where((e) => !e.isVoided && relatedEntryIds.contains(e.id))
                .toList()
              ..sort((a, b) {
                final cmp = b.occurrenceDate.compareTo(a.occurrenceDate);
                return cmp != 0 ? cmp : b.createdAt.compareTo(a.createdAt);
              });
            final displayEntries =
                recentEntries.take(8).toList(growable: false);

            final semantic = sheetCtx.daywellColors;
            final metrics = sheetCtx.daywellMetrics;
            final hairline = sheetCtx.daywellHairline;
            final isLiability = currentAccount.type == AccountType.liability;
            final Color accentColor = isLiability
                ? (balanceCents < 0 ? semantic.income : semantic.expense)
                : (currentAccount.subType.isSavingsVault
                    ? semantic.transfer
                    : semantic.tint);

            return ListView(
              controller: scrollCtrl,
              padding: EdgeInsets.fromLTRB(
                metrics.spacingMd,
                metrics.spacingXs,
                metrics.spacingMd,
                metrics.spacingMd,
              ),
              children: [
                Row(
                  children: [
                    Container(
                      width: 36.0,
                      height: 36.0,
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(
                          metrics.smallRadius,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        FinanceUiFormatters.accountSubTypeIcon(
                          currentAccount.subType,
                        ),
                        size: DaywellIconSize.compact,
                        color: accentColor,
                      ),
                    ),
                    SizedBox(width: metrics.spacingCompact),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            currentAccount.name,
                            style: DaywellTypography.title3(
                              color: semantic.labelPrimary,
                            ).copyWith(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            FinanceUiFormatters.accountSubTypeLabel(
                              currentAccount.subType,
                            ),
                            style: DaywellTypography.footnote(
                              color: semantic.labelSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    DaywellIconButton(
                      icon: DaywellIcons.close,
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(sheetCtx).pop(),
                    ),
                  ],
                ),
                SizedBox(height: metrics.spacingCompact),
                DaywellCard(
                  color: semantic.groupedSecondaryBackground,
                  borderColor: semantic.separator,
                  borderWidth: hairline,
                  borderRadius: metrics.groupedSectionRadius,
                  elevation: metrics.elevationNone,
                  padding: EdgeInsets.all(metrics.spacingCompact),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isLiability
                            ? 'Recorded Amount Owed'
                            : 'Recorded Balance',
                        style: DaywellTypography.caption1(
                          color: semantic.labelSecondary,
                        ),
                      ),
                      SizedBox(height: metrics.spacingXxs),
                      FinanceAmountText(
                        text: FinanceUiFormatters.formatEtbCents(balanceCents),
                        tone: isLiability && balanceCents > 0
                            ? FinanceAmountTone.expense
                            : (currentAccount.subType.isCreditCard &&
                                    balanceCents < 0
                                ? FinanceAmountTone.income
                                : FinanceAmountTone.neutral),
                        isProminent: true,
                      ),
                      SizedBox(height: metrics.spacingXs),
                      Text(
                        'Starting balance: '
                        '${FinanceUiFormatters.formatEtbCents(currentAccount.openingBalanceCents)} '
                        'on ${currentAccount.openingBalanceDate}',
                        style: DaywellTypography.footnote(
                          color: semantic.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: metrics.spacingCompact),
                DaywellCard(
                  color: semantic.groupedSecondaryBackground,
                  borderColor: semantic.separator,
                  borderWidth: hairline,
                  borderRadius: metrics.groupedSectionRadius,
                  elevation: metrics.elevationNone,
                  padding: EdgeInsets.all(metrics.spacingCompact),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    'SMS Balance Check',
                                    style: DaywellTypography.subhead(
                                      color: semantic.labelPrimary,
                                    ).copyWith(fontWeight: FontWeight.w600),
                                  ),
                                ),
                                const FinanceInfoButton(
                                  title: 'SMS Balance Check',
                                  message:
                                      'Compares your recorded balance against '
                                      'the latest SMS alert. Imported SMS '
                                      'balances never alter your recorded '
                                      'ledger automatically.',
                                ),
                              ],
                            ),
                          ),
                          if (summary?.reportedBalanceCents != null)
                            DaywellStatusBadge.finance(
                              label: summary!.isDiscrepancy
                                  ? 'Difference'
                                  : 'Matched',
                              tone: summary.isDiscrepancy
                                  ? DaywellStatusTone.warning
                                  : DaywellStatusTone.success,
                              showIcon: false,
                              compact: true,
                            ),
                        ],
                      ),
                      SizedBox(height: metrics.spacingXs),
                      if (summary?.reportedBalanceCents == null)
                        Text(
                          'No SMS balance reported yet.',
                          style: DaywellTypography.footnote(
                            color: semantic.labelSecondary,
                          ),
                        )
                      else ...[
                        FinanceMetricRow(
                          label: 'Latest SMS '
                              '(${summary!.latestProviderLabel ?? 'SMS'} · '
                              '${summary.latestReportedAtLabel ?? ''})',
                          value: FinanceUiFormatters.formatEtbCents(
                            summary.reportedBalanceCents!,
                          ),
                        ),
                        if (summary.differenceCents != null &&
                            summary.differenceCents != 0)
                          FinanceMetricRow(
                            label: 'Difference (SMS − Recorded)',
                            value: FinanceUiFormatters.formatEtbCents(
                              summary.differenceCents!,
                              includePlusSign: true,
                            ),
                            valueColor: semantic.warning,
                            emphasize: true,
                          ),
                      ],
                      SizedBox(height: metrics.spacingSm),
                      Wrap(
                        spacing: metrics.spacingXs,
                        runSpacing: metrics.spacingXs,
                        children: [
                          DaywellButton.finance(
                            label: 'Review in Transactions',
                            variant: DaywellFinanceButtonVariant.tinted,
                            size: DaywellFinanceButtonSize.small,
                            onPressed: () {
                              Navigator.of(sheetCtx).pop();
                              if (widget.onOpenSmsDrafts != null) {
                                widget.onOpenSmsDrafts!();
                              } else {
                                FinanceSmsDraftsSheet.openReviewScreen(
                                  context,
                                  controller: widget.controller,
                                  startInSingleDraftReview: false,
                                );
                              }
                            },
                          ),
                          DaywellButton.finance(
                            label: 'Add Missing Entry',
                            variant: DaywellFinanceButtonVariant.gray,
                            size: DaywellFinanceButtonSize.small,
                            onPressed: () {
                              Navigator.of(sheetCtx).pop();
                              FinanceComposerSheet.show(
                                context,
                                controller: widget.controller,
                              );
                            },
                          ),
                          DaywellButton.finance(
                            label: 'Adjust Starting Balance',
                            variant: DaywellFinanceButtonVariant.plain,
                            size: DaywellFinanceButtonSize.small,
                            onPressed: () {
                              Navigator.of(sheetCtx).pop();
                              _openOpeningBalanceRevisionSheet(
                                context,
                                currentAccount,
                                summary: summary,
                                fromReconciliation: true,
                              );
                            },
                          ),
                          if (widget.onOpenMoreReconciliation != null)
                            DaywellButton.finance(
                              label: 'Full Balance Check',
                              variant: DaywellFinanceButtonVariant.plain,
                              size: DaywellFinanceButtonSize.small,
                              onPressed: () {
                                Navigator.of(sheetCtx).pop();
                                widget.onOpenMoreReconciliation!();
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                SizedBox(height: metrics.spacingMd),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Recent Transactions',
                      style: DaywellTypography.subhead(
                        color: semantic.labelPrimary,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                    if (widget.onOpenTransactions != null)
                      DaywellButton.finance(
                        label: 'All Transactions',
                        variant: DaywellFinanceButtonVariant.plain,
                        size: DaywellFinanceButtonSize.small,
                        onPressed: () {
                          Navigator.of(sheetCtx).pop();
                          widget.onOpenTransactions!();
                        },
                      ),
                  ],
                ),
                SizedBox(height: metrics.spacingXs),
                if (displayEntries.isEmpty)
                  Text(
                    'No transactions recorded for this account yet.',
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ),
                  )
                else
                  DaywellGroupedSection(
                    margin: EdgeInsets.zero,
                    showSeparators: true,
                    children: [
                      for (final entry in displayEntries)
                        Builder(
                          builder: (_) {
                            final entryPostings = state.postings
                                .where((p) => p.entryId == entry.id)
                                .toList(growable: false);
                            final netForAccount = entryPostings
                                .where((p) => p.accountId == currentAccount.id)
                                .fold<int>(
                                  0,
                                  (sum, p) =>
                                      sum +
                                      (p.direction == PostingDirection.debit
                                          ? p.amountCents
                                          : -p.amountCents),
                                );
                            final title = DoubleEntryEngine
                                .resolveDescriptionPreservingLegacyNote(
                              description: entry.description,
                              legacyNote: DoubleEntryEngine
                                  .resolveUnambiguousHistoricalPostingNote(
                                entryPostings,
                              ),
                            );
                            final endpoints =
                                entry.entryType == EntryType.transfer
                                    ? DoubleEntryEngine
                                        .resolveTransferDisplayEndpoints(
                                        postings: entryPostings,
                                        accounts: accountById.values,
                                      )
                                    : null;
                            final subLabel =
                                endpoints != null && endpoints.isUnambiguous
                                    ? '${entry.occurrenceDate} · '
                                        '${endpoints.sourceName} → '
                                        '${endpoints.destinationName}'
                                    : entry.occurrenceDate;
                            final signedNet =
                                isLiability ? -netForAccount : netForAccount;
                            final displayAmountText =
                                FinanceUiFormatters.formatEtbCents(
                              signedNet,
                              includePlusSign: true,
                            );

                            return DaywellListRow(
                              title: title,
                              titleMaxLines: 1,
                              subtitle: subLabel,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: metrics.spacingMd,
                                vertical: metrics.spacingXs,
                              ),
                              minHeight: metrics.minTouchTarget,
                              trailing: FinanceAmountText(
                                text: displayAmountText,
                                tone: signedNet >= 0
                                    ? FinanceAmountTone.income
                                    : FinanceAmountTone.expense,
                                textAlign: TextAlign.end,
                              ),
                              showChevron: true,
                              semanticLabel:
                                  '$title, $displayAmountText, $subLabel',
                              onTap: () {
                                if (isOpeningDetail) return;
                                isOpeningDetail = true;
                                unawaited(
                                  FinanceTransactionDetailSheet.show(
                                    sheetCtx,
                                    controller: widget.controller,
                                    initialEntryId: entry.id,
                                    onOpenSmsDrafts:
                                        widget.onOpenSmsDrafts != null
                                            ? () {
                                                dismissAccountSheet(sheetCtx);
                                                widget.onOpenSmsDrafts!();
                                              }
                                            : null,
                                    onInspectSmsDraft:
                                        widget.onInspectSmsDraft != null
                                            ? (draftId) {
                                                dismissAccountSheet(sheetCtx);
                                                widget.onInspectSmsDraft!(
                                                  draftId,
                                                );
                                              }
                                            : null,
                                    onOpenPeopleBalances:
                                        widget.onOpenPeopleBalances != null
                                            ? ({partyId, debtId}) {
                                                dismissAccountSheet(sheetCtx);
                                                widget.onOpenPeopleBalances!(
                                                  partyId: partyId,
                                                  debtId: debtId,
                                                );
                                              }
                                            : null,
                                  ).whenComplete(() {
                                    isOpeningDetail = false;
                                  }),
                                );
                              },
                            );
                          },
                        ),
                    ],
                  ),
                SizedBox(height: metrics.spacingSm),
                Row(
                  children: [
                    Expanded(
                      child: DaywellButton.finance(
                        label: 'Edit Account',
                        variant: DaywellFinanceButtonVariant.tinted,
                        size: DaywellFinanceButtonSize.medium,
                        onPressed: () {
                          Navigator.of(sheetCtx).pop();
                          _openAccountEditorSheet(
                            context,
                            existing: currentAccount,
                          );
                        },
                      ),
                    ),
                    SizedBox(width: metrics.spacingSm),
                    Expanded(
                      child: DaywellButton.finance(
                        label: 'Starting Balance History',
                        variant: DaywellFinanceButtonVariant.plain,
                        size: DaywellFinanceButtonSize.medium,
                        onPressed: () {
                          Navigator.of(sheetCtx).pop();
                          _openOpeningBalanceRevisionSheet(
                            context,
                            currentAccount,
                            summary: summary,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _openOpeningBalanceRevisionSheet(
    BuildContext context,
    AccountModel account, {
    AccountReconciliationSummary? summary,
    bool fromReconciliation = false,
  }) async {
    final initialProposedOpening = (fromReconciliation &&
            summary?.differenceCents != null &&
            summary!.differenceCents != 0)
        ? account.openingBalanceCents + summary.differenceCents!
        : account.openingBalanceCents;
    final initialBalText =
        FinanceUiFormatters.formatCentsAsInput(initialProposedOpening);
    final initialReasonText = (fromReconciliation &&
            summary?.differenceCents != null &&
            summary!.differenceCents != 0)
        ? 'Reconcile starting balance with latest SMS balance'
        : '';
    final initialOpeningDate = SharedDateFormatter.parseFlexibleToCalendarDate(
      account.openingBalanceDate,
    );

    final balCtrl = TextEditingController(text: initialBalText);
    final reasonCtrl = TextEditingController(text: initialReasonText);
    var openingDate = initialOpeningDate;
    String? error;
    var didSave = false;

    bool hasUnsaved() {
      if (didSave) return false;
      return balCtrl.text.trim() != initialBalText.trim() ||
          reasonCtrl.text.trim() != initialReasonText.trim() ||
          openingDate != initialOpeningDate;
    }

    final history =
        await widget.controller.getOpeningBalanceHistory(account.id);
    if (!context.mounted) {
      balCtrl.dispose();
      reasonCtrl.dispose();
      return;
    }

    final currentRecordedCents = summary?.recordedBalanceCents ??
        widget.controller.state.getAccountBalanceCents(account);

    Widget buildSheet(BuildContext sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          final semantic = ctx.daywellColors;
          final metrics = ctx.daywellMetrics;
          final parsedNewOpening =
              FinanceUiFormatters.parseEtbToCents(balCtrl.text);
          final adjustmentDelta = parsedNewOpening != null
              ? parsedNewOpening - account.openingBalanceCents
              : null;
          final resultingBalance = adjustmentDelta != null
              ? currentRecordedCents + adjustmentDelta
              : null;

          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              metrics.spacingMd,
              metrics.spacingXs,
              metrics.spacingMd,
              metrics.spacingMd,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Starting Balance · ${account.name}',
                        style: DaywellTypography.title3(
                          color: semantic.labelPrimary,
                        ).copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const FinanceInfoButton(
                      title: 'Starting Balance Revision',
                      message: 'Posts an auditable opening revision without '
                          'altering existing transactions.',
                    ),
                    DaywellIconButton(
                      icon: DaywellIcons.close,
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(sheetCtx).maybePop(),
                    ),
                  ],
                ),
                SizedBox(height: metrics.spacingCompact),
                DaywellGroupedSection(
                  title: 'Adjustment Preview',
                  margin: EdgeInsets.zero,
                  showSeparators: false,
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: metrics.spacingMd,
                        vertical: metrics.spacingSm,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          FinanceMetricRow(
                            label: 'Current Recorded Balance',
                            value: FinanceUiFormatters.formatEtbCents(
                              currentRecordedCents,
                            ),
                          ),
                          if (summary?.reportedBalanceCents != null)
                            FinanceMetricRow(
                              label: 'Latest SMS Balance '
                                  '(${summary!.latestProviderLabel ?? 'SMS'})',
                              value: FinanceUiFormatters.formatEtbCents(
                                summary.reportedBalanceCents!,
                              ),
                            ),
                          FinanceMetricRow(
                            label: 'Current Starting Balance',
                            value: FinanceUiFormatters.formatEtbCents(
                              account.openingBalanceCents,
                            ),
                          ),
                          if (adjustmentDelta != null &&
                              resultingBalance != null) ...[
                            FinanceMetricRow(
                              label: 'Proposed Adjustment',
                              value: FinanceUiFormatters.formatEtbCents(
                                adjustmentDelta,
                                includePlusSign: true,
                              ),
                              emphasize: true,
                            ),
                            FinanceMetricRow(
                              label: 'Resulting Recorded Balance',
                              value: FinanceUiFormatters.formatEtbCents(
                                resultingBalance,
                              ),
                              emphasize: true,
                              showDivider: true,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (error != null) ...[
                  SizedBox(height: metrics.spacingSm),
                  DaywellStatusBanner.finance(
                    message: error!,
                    tone: DaywellStatusTone.error,
                  ),
                ],
                SizedBox(height: metrics.spacingCompact),
                DaywellGroupedSection(
                  margin: EdgeInsets.zero,
                  showSeparators: true,
                  children: [
                    DaywellTextField.finance(
                      style: DaywellFinanceTextFieldStyle.borderless,
                      controller: balCtrl,
                      label: account.type == AccountType.liability
                          ? 'Starting Amount Owed (ETB)'
                          : 'Starting Balance (ETB)',
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setModalState(() {}),
                    ),
                    DaywellDatePickerField.finance(
                      style: DaywellFinancePickerStyle.borderless,
                      label: 'Starting Date',
                      value: openingDate,
                      showDualCalendar: true,
                      useAmharic: false,
                      onTap: () async {
                        final picked =
                            await FinanceUiFormatters.pickCalendarDate(
                          ctx,
                          initialDate: openingDate,
                        );
                        if (picked != null) {
                          setModalState(() => openingDate = picked);
                        }
                      },
                    ),
                    DaywellTextField.finance(
                      style: DaywellFinanceTextFieldStyle.borderless,
                      controller: reasonCtrl,
                      label: 'Reason for Adjustment',
                      hintText: 'e.g. Initial bank statement check',
                      isRequired: true,
                    ),
                  ],
                ),
                SizedBox(height: metrics.spacingMd),
                DaywellButton.finance(
                  label: 'Review & Save Adjustment',
                  variant: DaywellFinanceButtonVariant.filled,
                  size: DaywellFinanceButtonSize.large,
                  fullWidth: true,
                  onPressed: () async {
                    final cents =
                        FinanceUiFormatters.parseEtbToCents(balCtrl.text);
                    if (cents == null) {
                      setModalState(
                        () => error = 'Enter a valid decimal ETB balance.',
                      );
                      return;
                    }
                    if (reasonCtrl.text.trim().isEmpty) {
                      setModalState(
                        () => error = 'Enter a reason for this adjustment.',
                      );
                      return;
                    }
                    final delta = cents - account.openingBalanceCents;
                    final nextRecorded = currentRecordedCents + delta;
                    final smsInfo = summary?.reportedBalanceCents != null
                        ? 'Latest SMS balance: '
                            '${FinanceUiFormatters.formatEtbCents(summary!.reportedBalanceCents!)}. '
                        : '';
                    final confirmed = await showFinanceConfirmationDialog(
                      ctx,
                      title: 'Confirm Starting Balance Adjustment',
                      message:
                          'Recorded balance: ${FinanceUiFormatters.formatEtbCents(currentRecordedCents)}. '
                          '$smsInfo'
                          'Starting balance changes from ${FinanceUiFormatters.formatEtbCents(account.openingBalanceCents)} '
                          'to ${FinanceUiFormatters.formatEtbCents(cents)} '
                          '(adjustment ${FinanceUiFormatters.formatEtbCents(delta, includePlusSign: true)}), '
                          'resulting in ${FinanceUiFormatters.formatEtbCents(nextRecorded)}. '
                          'This posts an auditable opening-balance journal revision and leaves historical transactions unchanged.',
                      confirmLabel: 'Confirm Adjustment',
                      icon: DaywellIcons.balanceScale,
                    );
                    if (!confirmed || !ctx.mounted) return;
                    await widget.controller.reviseOpeningBalance(
                      accountId: account.id,
                      newOpeningBalanceCents: cents,
                      effectiveDate: openingDate,
                      reason: reasonCtrl.text.trim(),
                    );
                    final err = widget.controller.state.errorMessage;
                    if (err != null) {
                      setModalState(() => error = err);
                      return;
                    }
                    didSave = true;
                    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                  },
                ),
                if (history.isNotEmpty) ...[
                  SizedBox(height: metrics.spacingMd),
                  DaywellGroupedSection(
                    title: 'Adjustment History',
                    margin: EdgeInsets.zero,
                    showSeparators: true,
                    children: [
                      for (final item in history)
                        DaywellListRow(
                          title: item.description,
                          subtitle: item.voidReason != null
                              ? '${item.occurrenceDate} · ${item.voidReason}'
                              : item.occurrenceDate,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: metrics.spacingMd,
                            vertical: metrics.spacingXs,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      );
    }

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.fit,
      handleKeyboardInsets: true,
      hasUnsavedChanges: hasUnsaved,
      unsavedChangesTitle: 'Discard Adjustment?',
      unsavedChangesMessage:
          'Discard your starting balance adjustment changes?',
      unsavedChangesDiscardLabel: 'Discard',
      builder: (sheetCtx) => FinanceModalDisposeScope(
        disposables: [balCtrl, reasonCtrl],
        child: buildSheet(sheetCtx),
      ),
    );
  }

  Future<void> _openAccountEditorSheet(
    BuildContext context, {
    AccountModel? existing,
  }) async {
    final initialName = existing?.name ?? '';
    final initialBalanceText = existing != null
        ? FinanceUiFormatters.formatCentsAsInput(existing.openingBalanceCents)
        : '0.00';
    final initialSubType = existing?.subType ?? AccountSubType.bank;
    final initialOpeningDate = existing != null
        ? SharedDateFormatter.parseFlexibleToCalendarDate(
            existing.openingBalanceDate,
          )
        : CalendarDate.today();

    final nameCtrl = TextEditingController(text: initialName);
    final balCtrl = TextEditingController(text: initialBalanceText);
    var subType = initialSubType;
    var openingDate = initialOpeningDate;
    String? error;
    var didSave = false;
    Future<void> Function()? saveHandler;

    bool hasUnsaved() {
      if (didSave) return false;
      return nameCtrl.text.trim() != initialName.trim() ||
          balCtrl.text.trim() != initialBalanceText.trim() ||
          subType != initialSubType ||
          openingDate != initialOpeningDate;
    }

    final isLegacyLockedCurrency =
        existing != null && !DoubleEntryEngine.isEtb(existing.currencyCode);
    final currencyBadgeLabel = existing == null
        ? 'ETB'
        : FinanceUiFormatters.currencyDisplayLabel(existing.currencyCode);
    final currencySuffix = isLegacyLockedCurrency ? currencyBadgeLabel : 'ETB';

    Widget buildSheet(BuildContext sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          final semantic = ctx.daywellColors;
          final metrics = ctx.daywellMetrics;

          Future<void> submitAccount() async {
            final name = nameCtrl.text.trim();
            if (name.isEmpty) {
              setModalState(() => error = 'Enter an account name.');
              return;
            }
            if (isLegacyLockedCurrency) {
              await widget.controller.updateAccount(
                existing.copyWith(
                  name: name,
                  subType: subType,
                ),
              );
              final err = widget.controller.state.errorMessage;
              if (err != null) {
                setModalState(() => error = err);
                return;
              }
              didSave = true;
              if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
              return;
            }
            final rawBal = balCtrl.text.trim();
            final cents = rawBal.isEmpty
                ? 0
                : FinanceUiFormatters.parseEtbToCents(rawBal);
            if (cents == null) {
              setModalState(
                () => error = 'Enter a valid decimal balance.',
              );
              return;
            }
            final type = subType == AccountSubType.creditCard
                ? AccountType.liability
                : AccountType.asset;
            if (existing == null) {
              await widget.controller.addAccount(
                name: name,
                type: type,
                subType: subType,
                currencyCode: 'ETB',
                openingBalanceCents: cents,
                openingBalanceDate: openingDate.toIsoString(),
              );
            } else {
              final nextDateIso = openingDate.toIsoString();
              final openingChanged = existing.openingBalanceCents != cents ||
                  existing.openingBalanceDate != nextDateIso;
              if (openingChanged) {
                final recordedNow =
                    widget.controller.state.getAccountBalanceCents(existing);
                final delta = cents - existing.openingBalanceCents;
                final nextRecorded = recordedNow + delta;
                final confirmed = await showFinanceConfirmationDialog(
                  ctx,
                  title: 'Confirm Starting Balance Adjustment',
                  message:
                      'Recorded balance: ${FinanceUiFormatters.formatEtbCents(recordedNow)}. '
                      'Starting balance changes from ${FinanceUiFormatters.formatEtbCents(existing.openingBalanceCents)} '
                      'to ${FinanceUiFormatters.formatEtbCents(cents)} '
                      '(adjustment ${FinanceUiFormatters.formatEtbCents(delta, includePlusSign: true)}), '
                      'resulting in ${FinanceUiFormatters.formatEtbCents(nextRecorded)}. '
                      'Historical transactions remain unchanged.',
                  confirmLabel: 'Confirm Adjustment',
                  icon: DaywellIcons.balanceScale,
                );
                if (!confirmed || !ctx.mounted) return;
              }
              await widget.controller.updateAccount(
                existing.copyWith(
                  name: name,
                  type: type,
                  subType: subType,
                  openingBalanceCents: cents,
                  openingBalanceDate: nextDateIso,
                ),
              );
            }
            final err = widget.controller.state.errorMessage;
            if (err != null) {
              setModalState(() => error = err);
              return;
            }
            didSave = true;
            if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
          }

          saveHandler = submitAccount;

          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              metrics.spacingMd,
              metrics.spacingXs,
              metrics.spacingMd,
              metrics.spacingMd,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        existing == null ? 'New Account' : 'Edit Account',
                        style: DaywellTypography.title3(
                          color: semantic.labelPrimary,
                        ).copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    DaywellIconButton(
                      icon: DaywellIcons.close,
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(sheetCtx).maybePop(),
                    ),
                  ],
                ),
                if (error != null) ...[
                  SizedBox(height: metrics.spacingSm),
                  DaywellStatusBanner.finance(
                    message: error!,
                    tone: DaywellStatusTone.error,
                  ),
                ],
                if (isLegacyLockedCurrency) ...[
                  SizedBox(height: metrics.spacingSm),
                  DaywellStatusBanner.finance(
                    tone: DaywellStatusTone.warning,
                    title: 'Legacy Account ($currencyBadgeLabel)',
                    message:
                        'Historical non-ETB balances are preserved read-only '
                        'and excluded from ETB totals.',
                  ),
                ],
                SizedBox(height: metrics.spacingCompact),
                DaywellGroupedSection(
                  margin: EdgeInsets.zero,
                  showSeparators: true,
                  children: [
                    DaywellTextField.finance(
                      style: DaywellFinanceTextFieldStyle.borderless,
                      controller: nameCtrl,
                      label: 'Account Name',
                      isRequired: true,
                    ),
                    DaywellDropdownField<AccountSubType>.finance(
                      style: DaywellFinanceDropdownStyle.borderless,
                      label: 'Account Kind',
                      value: subType,
                      items: const [
                        DropdownMenuItem(
                          value: AccountSubType.bank,
                          child: Text('Bank Account (Liquid)'),
                        ),
                        DropdownMenuItem(
                          value: AccountSubType.cash,
                          child: Text('Cash Wallet (Liquid)'),
                        ),
                        DropdownMenuItem(
                          value: AccountSubType.mobileMoney,
                          child: Text('Mobile Money (Liquid)'),
                        ),
                        DropdownMenuItem(
                          value: AccountSubType.savingsVault,
                          child: Text('Savings Vault (Protected)'),
                        ),
                        DropdownMenuItem(
                          value: AccountSubType.creditCard,
                          child: Text('Credit Card (Short-Term Liability)'),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) setModalState(() => subType = val);
                      },
                    ),
                    DaywellTextField.finance(
                      style: DaywellFinanceTextFieldStyle.borderless,
                      controller: balCtrl,
                      enabled: !isLegacyLockedCurrency,
                      readOnly: isLegacyLockedCurrency,
                      label: subType == AccountSubType.creditCard
                          ? 'Starting Amount Owed ($currencySuffix)'
                          : 'Starting Balance ($currencySuffix)',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                    DaywellDatePickerField.finance(
                      style: DaywellFinancePickerStyle.borderless,
                      label: 'Starting Date',
                      value: openingDate,
                      enabled: !isLegacyLockedCurrency,
                      showDualCalendar: true,
                      useAmharic: false,
                      onTap: isLegacyLockedCurrency
                          ? null
                          : () async {
                              final picked =
                                  await FinanceUiFormatters.pickCalendarDate(
                                ctx,
                                initialDate: openingDate,
                              );
                              if (picked != null) {
                                setModalState(() => openingDate = picked);
                              }
                            },
                    ),
                  ],
                ),
                SizedBox(height: metrics.spacingMd),
                DaywellButton.finance(
                  label: existing == null ? 'Create Account' : 'Save Account',
                  variant: DaywellFinanceButtonVariant.filled,
                  size: DaywellFinanceButtonSize.large,
                  fullWidth: true,
                  onPressed: submitAccount,
                ),
              ],
            ),
          );
        },
      );
    }

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.fit,
      handleKeyboardInsets: true,
      hasUnsavedChanges: hasUnsaved,
      onSaveUnsavedChanges: (_) async => await saveHandler?.call(),
      unsavedChangesTitle:
          existing == null ? 'Discard Account?' : 'Discard Account Changes?',
      unsavedChangesMessage: 'Save this account or discard your changes?',
      unsavedChangesSaveLabel:
          existing == null ? 'Create Account' : 'Save Account',
      unsavedChangesDiscardLabel: 'Discard',
      builder: (sheetCtx) => FinanceModalDisposeScope(
        disposables: [nameCtrl, balCtrl],
        child: buildSheet(sheetCtx),
      ),
    );
    saveHandler = null;
  }
}
