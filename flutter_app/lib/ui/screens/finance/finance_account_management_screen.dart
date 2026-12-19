import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_reconciliation.dart';
import '../../widgets/finance/finance_account_carousel.dart';
import '../../widgets/finance/finance_account_sheets.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_formatters.dart';

/// Secondary Finance Settings destination grouping rarely used account creation,
/// inspection, starting-balance adjustment, reconciliation workspace access,
/// and account lifecycle actions outside the everyday card-first workspace.
class FinanceAccountManagementScreen extends StatefulWidget {
  static const Key screenKey = ValueKey<String>(
    'finance_account_management_screen',
  );
  static const Key addAccountRowKey = ValueKey<String>(
    'finance_account_mgmt_add_account_row',
  );
  static const Key accountSelectorKey = ValueKey<String>(
    'finance_account_mgmt_selector_row',
  );
  static const Key viewDetailsRowKey = ValueKey<String>(
    'finance_account_mgmt_view_details_row',
  );
  static const Key editAccountRowKey = ValueKey<String>(
    'finance_account_mgmt_edit_row',
  );
  static const Key adjustOpeningRowKey = ValueKey<String>(
    'finance_account_mgmt_adjust_opening_row',
  );
  static const Key balanceCheckRowKey = ValueKey<String>(
    'finance_account_mgmt_balance_check_row',
  );
  static const Key archiveAccountRowKey = ValueKey<String>(
    'finance_account_mgmt_archive_row',
  );
  static const Key deleteAccountRowKey = ValueKey<String>(
    'finance_account_mgmt_delete_row',
  );

  final FinanceController controller;
  final String? initialSelectedAccountId;
  final ValueChanged<String>? onSelectedAccountChanged;
  final VoidCallback? onOpenBalanceCheck;
  final VoidCallback? onOpenTransactions;
  final VoidCallback? onOpenSmsDrafts;
  final void Function(String draftId)? onInspectSmsDraft;
  final VoidCallback? onOpenLegacyArchive;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;

  const FinanceAccountManagementScreen({
    super.key,
    required this.controller,
    this.initialSelectedAccountId,
    this.onSelectedAccountChanged,
    this.onOpenBalanceCheck,
    this.onOpenTransactions,
    this.onOpenSmsDrafts,
    this.onInspectSmsDraft,
    this.onOpenLegacyArchive,
    this.onOpenPeopleBalances,
  });

  /// Pushes [FinanceAccountManagementScreen] wrapped in [FinanceThemeScope]
  /// with clean back navigation and optional selection sync back to the host.
  static Future<void> open(
    BuildContext context, {
    required FinanceController controller,
    String? initialSelectedAccountId,
    ValueChanged<String>? onSelectedAccountChanged,
    VoidCallback? onOpenBalanceCheck,
    VoidCallback? onOpenTransactions,
    VoidCallback? onOpenSmsDrafts,
    void Function(String draftId)? onInspectSmsDraft,
    VoidCallback? onOpenLegacyArchive,
    void Function({String? partyId, String? debtId})? onOpenPeopleBalances,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext routeContext) => FinanceAccountManagementScreen(
          controller: controller,
          initialSelectedAccountId: initialSelectedAccountId,
          onSelectedAccountChanged: onSelectedAccountChanged,
          onOpenBalanceCheck: onOpenBalanceCheck != null
              ? () {
                  Navigator.of(routeContext).pop();
                  onOpenBalanceCheck();
                }
              : null,
          onOpenTransactions: onOpenTransactions != null
              ? () {
                  Navigator.of(routeContext).pop();
                  onOpenTransactions();
                }
              : null,
          onOpenSmsDrafts: onOpenSmsDrafts != null
              ? () {
                  Navigator.of(routeContext).pop();
                  onOpenSmsDrafts();
                }
              : null,
          onInspectSmsDraft: onInspectSmsDraft != null
              ? (String draftId) {
                  Navigator.of(routeContext).pop();
                  onInspectSmsDraft(draftId);
                }
              : null,
          onOpenLegacyArchive: onOpenLegacyArchive != null
              ? () {
                  Navigator.of(routeContext).pop();
                  onOpenLegacyArchive();
                }
              : null,
          onOpenPeopleBalances: onOpenPeopleBalances != null
              ? ({partyId, debtId}) {
                  Navigator.of(routeContext).pop();
                  onOpenPeopleBalances(partyId: partyId, debtId: debtId);
                }
              : null,
        ),
      ),
    );
  }

  @override
  State<FinanceAccountManagementScreen> createState() =>
      _FinanceAccountManagementScreenState();
}

class _FinanceAccountManagementScreenState
    extends State<FinanceAccountManagementScreen> {
  String? _selectedAccountId;
  bool _showArchivedAccounts = false;
  bool _showLegacyArchive = false;

  @override
  void initState() {
    super.initState();
    _selectedAccountId = widget.initialSelectedAccountId;
  }

  void _selectAccount(String accountId) {
    if (_selectedAccountId != accountId) {
      setState(() => _selectedAccountId = accountId);
    }
    widget.onSelectedAccountChanged?.call(accountId);
  }

  String? _resolveSelectedAccountId(List<AccountModel> eligibleAccounts) {
    if (eligibleAccounts.isEmpty) return null;
    if (_selectedAccountId != null &&
        eligibleAccounts.any((a) => a.id == _selectedAccountId)) {
      return _selectedAccountId;
    }
    return eligibleAccounts.first.id;
  }

  @override
  Widget build(BuildContext context) {
    return FinanceThemeScope(
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (BuildContext scopedContext, _) {
          return _buildScaffold(scopedContext);
        },
      ),
    );
  }

  Widget _buildScaffold(BuildContext context) {
    final state = widget.controller.state;
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final double separatorIndent =
        DaywellGroupedSection.leadingIconSeparatorIndent(context);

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

    final items = [
      for (final account in activeUserAccounts)
        FinanceAccountCarouselItem(
          account: account,
          balanceCents: state.getAccountBalanceCents(account),
          summary: summaryById[account.id],
        ),
    ];

    final resolvedSelectedId = _resolveSelectedAccountId(activeUserAccounts);
    FinanceAccountCarouselItem? selectedItem;
    if (items.isNotEmpty && resolvedSelectedId != null) {
      for (final item in items) {
        if (item.account.id == resolvedSelectedId) {
          selectedItem = item;
          break;
        }
      }
      selectedItem ??= items.first;
    }

    return Scaffold(
      key: FinanceAccountManagementScreen.screenKey,
      backgroundColor: semantic.groupedBackground,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DaywellNavBar.finance(
            leading: DaywellIconButton(
              icon: DaywellIcons.back,
              tooltip: 'Back',
              semanticLabel: 'Back to Finance Settings',
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            title: 'Account Management',
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                metrics.screenMarginHorizontal,
                metrics.spacingCompact,
                metrics.screenMarginHorizontal,
                metrics.spacingXl,
              ),
              children: [
                DaywellGroupedSection(
                  title: 'Accounts',
                  separatorIndent: separatorIndent,
                  children: [
                    DaywellListRow(
                      key: FinanceAccountManagementScreen.addAccountRowKey,
                      leadingIcon: DaywellIcons.addCircle,
                      leadingIconColor: semantic.tint,
                      title: 'Add Account',
                      subtitle:
                          'Create an ETB cash, bank, mobile money, vault, or '
                          'credit card account',
                      showChevron: true,
                      minHeight: metrics.minTouchTarget,
                      onTap: () => FinanceAccountSheets.openAccountEditorSheet(
                        context,
                        controller: widget.controller,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: metrics.spacingLg),
                if (selectedItem == null)
                  const DaywellEmptyState.finance(
                    icon: DaywellIcons.wallet,
                    message: 'No active accounts yet',
                    subtitle: 'Add an ETB account above to review details, '
                        'adjust starting balances, or reconcile against SMS.',
                    compact: true,
                    grouped: true,
                  )
                else ...[
                  DaywellGroupedSection(
                    title: 'Account Management',
                    subtitle: _accountRoleSubtitle(selectedItem),
                    separatorIndent: separatorIndent,
                    children: [
                      DaywellListRow(
                        key: FinanceAccountManagementScreen.accountSelectorKey,
                        leadingIcon: FinanceUiFormatters.accountSubTypeIcon(
                          selectedItem.account.subType,
                        ),
                        leadingIconColor: semantic.tint,
                        title: selectedItem.account.name,
                        subtitle: items.length > 1
                            ? 'Selected account · Tap to choose another account'
                            : FinanceUiFormatters.accountSubTypeLabel(
                                selectedItem.account.subType,
                              ),
                        trailing: FinanceAmountText(
                          text: selectedItem.account.type ==
                                  AccountType.liability
                              ? 'Owed: ${FinanceUiFormatters.formatEtbCents(selectedItem.balanceCents)}'
                              : FinanceUiFormatters.formatEtbCents(
                                  selectedItem.balanceCents,
                                ),
                          tone: selectedItem.account.type ==
                                      AccountType.liability &&
                                  selectedItem.balanceCents > 0
                              ? FinanceAmountTone.expense
                              : FinanceAmountTone.neutral,
                          textAlign: TextAlign.end,
                        ),
                        showChevron: items.length > 1,
                        minHeight: metrics.minTouchTarget,
                        onTap: items.length > 1
                            ? () async {
                                final pickedId =
                                    await showFinanceAccountSwitchPicker(
                                  context,
                                  items: items,
                                  selectedAccountId: selectedItem!.account.id,
                                );
                                if (pickedId != null && mounted) {
                                  _selectAccount(pickedId);
                                }
                              }
                            : null,
                      ),
                      DaywellListRow(
                        key: FinanceAccountManagementScreen.viewDetailsRowKey,
                        leadingIcon: DaywellIcons.info,
                        leadingIconColor: semantic.tint,
                        title: 'View Details & Balance Check',
                        subtitle: _detailsRowSubtitle(selectedItem),
                        showChevron: true,
                        minHeight: metrics.minTouchTarget,
                        onTap: () =>
                            FinanceAccountSheets.openAccountDetailSheet(
                          context,
                          controller: widget.controller,
                          account: selectedItem!.account,
                          initialSummary: selectedItem.summary,
                          onOpenTransactions: widget.onOpenTransactions,
                          onOpenMoreReconciliation: widget.onOpenBalanceCheck,
                          onOpenSmsDrafts: widget.onOpenSmsDrafts,
                          onInspectSmsDraft: widget.onInspectSmsDraft,
                          onOpenPeopleBalances: widget.onOpenPeopleBalances,
                        ),
                      ),
                      DaywellListRow(
                        key: FinanceAccountManagementScreen.editAccountRowKey,
                        leadingIcon: DaywellIcons.edit,
                        leadingIconColor: semantic.labelSecondary,
                        title: 'Edit / Starting Balance',
                        subtitle:
                            'Rename account, adjust kind, or review opening '
                            'date',
                        showChevron: true,
                        minHeight: metrics.minTouchTarget,
                        onTap: () =>
                            FinanceAccountSheets.openAccountEditorSheet(
                          context,
                          controller: widget.controller,
                          existing: selectedItem!.account,
                        ),
                      ),
                      DaywellListRow(
                        key: FinanceAccountManagementScreen.adjustOpeningRowKey,
                        leadingIcon: DaywellIcons.balanceScale,
                        leadingIconColor: semantic.labelSecondary,
                        title: 'Adjust Starting Balance',
                        subtitle: 'Post an auditable starting balance revision',
                        showChevron: true,
                        minHeight: metrics.minTouchTarget,
                        onTap: () => FinanceAccountSheets
                            .openOpeningBalanceRevisionSheet(
                          context,
                          controller: widget.controller,
                          account: selectedItem!.account,
                          summary: selectedItem.summary,
                        ),
                      ),
                      if (widget.onOpenBalanceCheck != null)
                        DaywellListRow(
                          key:
                              FinanceAccountManagementScreen.balanceCheckRowKey,
                          leadingIcon: DaywellIcons.smsApproved,
                          leadingIconColor: semantic.tint,
                          title: 'Open Balance Check Workspace',
                          subtitle:
                              'Compare recorded ledger vs latest SMS across '
                              'accounts',
                          showChevron: true,
                          minHeight: metrics.minTouchTarget,
                          onTap: widget.onOpenBalanceCheck,
                        ),
                    ],
                  ),
                  SizedBox(height: metrics.spacingLg),
                  DaywellGroupedSection(
                    title: 'Account Actions · ${selectedItem.account.name}',
                    separatorIndent: separatorIndent,
                    children: [
                      DaywellListRow(
                        key:
                            FinanceAccountManagementScreen.archiveAccountRowKey,
                        leadingIcon: DaywellIcons.archive,
                        leadingIconColor: semantic.labelSecondary,
                        title: 'Archive Account',
                        subtitle:
                            'Hide from everyday Accounts while preserving all '
                            'history',
                        minHeight: metrics.minTouchTarget,
                        onTap: () => FinanceAccountSheets.handleCardAction(
                          context,
                          controller: widget.controller,
                          account: selectedItem!.account,
                          summary: selectedItem.summary,
                          action: FinanceAccountCardAction.archive,
                          selectedAccountId: resolvedSelectedId,
                          onSelectedAccountChanged: _selectAccount,
                          isMounted: () => mounted,
                        ),
                      ),
                      DaywellListRow(
                        key: FinanceAccountManagementScreen.deleteAccountRowKey,
                        leadingIcon: DaywellIcons.delete,
                        leadingIconColor: semantic.destructive,
                        title: 'Delete Account',
                        titleStyle: DaywellTypography.subhead(
                          color: semantic.destructive,
                        ).copyWith(fontWeight: FontWeight.w500),
                        subtitle:
                            'Permanently remove an account with no recorded '
                            'transactions',
                        minHeight: metrics.minTouchTarget,
                        onTap: () => FinanceAccountSheets.handleCardAction(
                          context,
                          controller: widget.controller,
                          account: selectedItem!.account,
                          summary: selectedItem.summary,
                          action: FinanceAccountCardAction.delete,
                          selectedAccountId: resolvedSelectedId,
                          onSelectedAccountChanged: _selectAccount,
                          isMounted: () => mounted,
                        ),
                      ),
                    ],
                  ),
                ],
                if (archivedAccounts.isNotEmpty) ...[
                  SizedBox(height: metrics.spacingLg),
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
                        onTap: () =>
                            FinanceAccountSheets.openAccountDetailSheet(
                          context,
                          controller: widget.controller,
                          account: acc,
                          initialSummary: summaryById[acc.id],
                          onOpenTransactions: widget.onOpenTransactions,
                          onOpenMoreReconciliation: widget.onOpenBalanceCheck,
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
                          selectedAccountId: resolvedSelectedId,
                          onSelectedAccountChanged: _selectAccount,
                          onOpenTransactions: widget.onOpenTransactions,
                          onOpenMoreReconciliation: widget.onOpenBalanceCheck,
                          onOpenSmsDrafts: widget.onOpenSmsDrafts,
                          onInspectSmsDraft: widget.onInspectSmsDraft,
                          onOpenPeopleBalances: widget.onOpenPeopleBalances,
                          isMounted: () => mounted,
                        ),
                      ),
                    ],
                ],
                if (legacyNonEtbAccounts.isNotEmpty ||
                    legacyEntriesCount > 0) ...[
                  SizedBox(height: metrics.spacingCompact),
                  FinanceCollapsibleCard(
                    title: 'Legacy Non-ETB Archive (Read-Only)',
                    subtitle: '${legacyNonEtbAccounts.length} account(s) · '
                        '$legacyEntriesCount entry(s) excluded from ETB',
                    leadingIcon: DaywellIcons.archive,
                    leadingIconColor: semantic.labelSecondary,
                    isExpanded: _showLegacyArchive,
                    onToggle: () => setState(
                      () => _showLegacyArchive = !_showLegacyArchive,
                    ),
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
                SizedBox(height: metrics.spacingMd),
                Text(
                  'Available to Spend, Everyday Cash, and Savings Vault totals '
                  'remain available in Overview and Reports.',
                  style: DaywellTypography.footnote(
                    color: semantic.labelSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _accountRoleSubtitle(FinanceAccountCarouselItem item) {
    if (item.account.subType.isSavingsVault) {
      return 'Protected Savings Vault · Excluded from Available to Spend';
    }
    if (item.account.subType.isCreditCard) {
      if (item.balanceCents < 0) {
        return 'Credit Card with Prepaid Credit · '
            'Included in Available to Spend';
      }
      return 'Short-Term Credit Liability · Reduces Available to Spend';
    }
    return 'Everyday Liquid Account · Included in Available to Spend';
  }

  String _detailsRowSubtitle(FinanceAccountCarouselItem item) {
    final summary = item.summary;
    if (summary == null) {
      return 'Recent activity and SMS balance comparison';
    }
    if (summary.isDiscrepancy && summary.differenceCents != null) {
      final diffText = FinanceUiFormatters.formatEtbCents(
        summary.differenceCents!,
        includePlusSign: true,
      );
      return 'Latest SMS differs by $diffText';
    }
    if (summary.pendingDraftCountForAccount > 0) {
      return '${summary.pendingDraftCountForAccount} SMS draft(s) awaiting '
          'review';
    }
    if (summary.reportedBalanceCents != null) {
      return 'Latest SMS matches recorded balance';
    }
    return 'Recent activity and SMS balance comparison';
  }
}
