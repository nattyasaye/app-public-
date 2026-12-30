import 'package:flutter/material.dart';

import '../../../application/daily_rhythm/daily_rhythm_controller.dart';
import '../../../application/finance/finance_controller.dart';
import '../../screens/finance/finance_accounts_tab.dart';
import '../../screens/finance/finance_more_tab.dart';
import '../../screens/finance/finance_navigation.dart';
import '../../screens/finance/finance_overview_tab.dart';
import '../../screens/finance/finance_plan_tab.dart';
import '../../screens/finance/finance_reports_tab.dart';
import '../../screens/finance/finance_sms_drafts_sheet.dart';
import '../../screens/finance/finance_transactions_tab.dart';
import '../../screens/finance/people_balances_workspace.dart';

/// Isolated workspace content host mapping every [FinanceDestination] (all 15
/// visible sidebar destinations plus compatibility-only
/// [FinanceDestination.legacyMore]) to its existing Finance screen (Stage F11B).
///
/// Wraps the active child in [ListenableBuilder] subscribed to [controller]
/// because [FinanceReportsTab] and [FinancePlanTab] read `controller.state`
/// directly during `build` without managing their own controller listener.
///
/// Assigns an explicit [ValueKey<FinanceDestination>] per destination so
/// each destination keeps isolated widget state and scroll position, while
/// sibling [FinanceTransactionsTab] destinations (`voidedEntries` and
/// `legacyArchive`) use isolated local filter state.
class FinanceWorkspaceContentHost extends StatelessWidget {
  final FinanceController controller;
  final FinanceDestination destination;
  final ValueChanged<FinanceDestination> onSelectDestination;
  final DailyRhythmController? dailyRhythmController;
  final int? requestedShowVoidedNonce;
  final ({String entryId, int nonce})? requestedTransactionInspect;
  final ({String draftId, int nonce})? requestedSmsDraftInspect;
  final int? requestedTransactionsSearchNonce;
  final ValueChanged<int>? onTransactionsSearchHandled;
  final int? requestedDailyReviewNonce;
  final void Function(String draftId)? onInspectSmsDraft;
  final VoidCallback? onOpenSmsImport;
  final VoidCallback? onOpenSmsReviewInTransactions;
  final ValueChanged<bool>? onDailyReviewPopoverVisibilityChanged;

  /// Optional legacy callback invoked by [FinanceOverviewTab.onOpenPlan] when
  /// the caller needs to preserve the existing pushed Planning route during
  /// transition. When omitted, routes inline to [FinanceDestination.budgets].
  final VoidCallback? onOpenLegacyPlan;

  /// Controls whether [PeopleBalancesWorkspace] renders its own controller
  /// error banner. Inside [FinanceView], `false` avoids duplicating the
  /// host error banner.
  final bool showPeopleErrorBanner;

  /// Optional handler registration for unifying [PeopleBalancesWorkspace]
  /// internal back navigation with [FinanceView] and [DaywellAppShell].
  final ValueChanged<
          ({bool Function() hasBackTarget, bool Function() handleBack})?>?
      onRegisterPeopleBackHandler;

  /// Notifies the host whenever [PeopleBalancesWorkspace] internal back
  /// state changes so standalone back scopes can refresh.
  final VoidCallback? onPeopleBackNavigationStateChanged;

  /// Optional focus request forwarded to [PeopleBalancesWorkspace] when
  /// opening a specific person/debt from a transaction detail sheet.
  final PeopleBalancesFocusRequest? requestedPeopleFocus;

  /// Optional callback invoked when a transaction detail action requests
  /// opening People & Balances for a specific [partyId] and/or [debtId].
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;

  /// Optional callback invoked when Overview requests opening Accounts focused
  /// on a specific [accountId].
  final void Function({String? accountId})? onOpenAccount;

  /// Currently selected account ID in [FinanceAccountsTab], preserved across
  /// destination switches within [FinanceView].
  final String? selectedAccountId;

  /// Notifies the parent workspace host when the selected account changes.
  final ValueChanged<String>? onSelectedAccountChanged;

  /// Optional callback opening the Finance Settings Account Management screen.
  final VoidCallback? onOpenAccountManagement;

  const FinanceWorkspaceContentHost({
    super.key,
    required this.controller,
    required this.destination,
    required this.onSelectDestination,
    this.dailyRhythmController,
    this.requestedShowVoidedNonce,
    this.requestedTransactionInspect,
    this.requestedSmsDraftInspect,
    this.requestedTransactionsSearchNonce,
    this.onTransactionsSearchHandled,
    this.requestedDailyReviewNonce,
    this.onInspectSmsDraft,
    this.onOpenSmsImport,
    this.onOpenSmsReviewInTransactions,
    this.onDailyReviewPopoverVisibilityChanged,
    this.onOpenLegacyPlan,
    this.showPeopleErrorBanner = true,
    this.onRegisterPeopleBackHandler,
    this.onPeopleBackNavigationStateChanged,
    this.requestedPeopleFocus,
    this.onOpenPeopleBalances,
    this.onOpenAccount,
    this.selectedAccountId,
    this.onSelectedAccountChanged,
    this.onOpenAccountManagement,
  });

  void _handleOpenPeopleBalances({String? partyId, String? debtId}) {
    if (onOpenPeopleBalances != null) {
      onOpenPeopleBalances!(partyId: partyId, debtId: debtId);
    } else {
      onSelectDestination(FinanceDestination.debtsParties);
    }
  }

  void _handleOpenAccount({String? accountId}) {
    final trimmed = accountId?.trim();
    final normalized = (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
    if (onOpenAccount != null) {
      onOpenAccount!(accountId: normalized);
      return;
    }
    if (normalized != null) {
      onSelectedAccountChanged?.call(normalized);
    }
    onSelectDestination(FinanceDestination.accounts);
  }

  Widget _buildDestination() {
    final key = ValueKey<FinanceDestination>(destination);
    return switch (destination) {
      FinanceDestination.overview => FinanceOverviewTab(
          key: key,
          controller: controller,
          listenToController: false,
          onOpenTransactions: () =>
              onSelectDestination(FinanceDestination.allTransactions),
          onOpenAccounts: () => _handleOpenAccount(),
          onOpenAccount: _handleOpenAccount,
          onOpenReports: () =>
              onSelectDestination(FinanceDestination.reportsStatements),
          onOpenMoreTab: () =>
              onSelectDestination(FinanceDestination.legacyMore),
          onOpenPlan: onOpenLegacyPlan ??
              () => onSelectDestination(FinanceDestination.budgets),
          onOpenBillsCommitments: () =>
              onSelectDestination(FinanceDestination.billsCommitments),
          onOpenSavingsGoals: () =>
              onSelectDestination(FinanceDestination.savingsGoals),
          onOpenSmsDrafts: onOpenSmsImport ??
              () => onSelectDestination(FinanceDestination.smsDrafts),
          onOpenLegacyArchive: () =>
              onSelectDestination(FinanceDestination.legacyArchive),
          onOpenPeopleBalances: () => _handleOpenPeopleBalances(),
          onOpenPeopleBalancesFocus: _handleOpenPeopleBalances,
        ),
      FinanceDestination.allTransactions => FinanceTransactionsTab(
          key: key,
          controller: controller,
          dailyRhythmController: dailyRhythmController,
          requestedShowVoidedNonce: requestedShowVoidedNonce,
          requestedInspectEntry: requestedTransactionInspect,
          requestedSearchOpenNonce: requestedTransactionsSearchNonce,
          onSearchOpenHandled: onTransactionsSearchHandled,
          requestedDailyReviewNonce: requestedDailyReviewNonce,
          viewMode: FinanceTransactionsViewMode.all,
          onOpenSmsDrafts: onOpenSmsImport ??
              () => onSelectDestination(FinanceDestination.smsDrafts),
          onInspectSmsDraft: onInspectSmsDraft,
          onOpenPeopleBalances: _handleOpenPeopleBalances,
          onDailyReviewPopoverVisibilityChanged:
              onDailyReviewPopoverVisibilityChanged,
        ),
      FinanceDestination.smsDrafts => FinanceSmsDraftsSheet(
          key: key,
          controller: controller,
          presentationMode: FinanceSmsDraftsPresentationMode.embedded,
          initialInspectDraftId: requestedSmsDraftInspect?.draftId,
          onOpenPeopleBalances: _handleOpenPeopleBalances,
        ),
      FinanceDestination.accounts => FinanceAccountsTab(
          key: key,
          controller: controller,
          selectedAccountId: selectedAccountId,
          onSelectedAccountChanged: onSelectedAccountChanged,
          onOpenTransactions: () =>
              onSelectDestination(FinanceDestination.allTransactions),
          onOpenMoreReconciliation: () =>
              onSelectDestination(FinanceDestination.balanceCheck),
          onOpenSmsDrafts: onOpenSmsImport ??
              () => onSelectDestination(FinanceDestination.smsDrafts),
          onInspectSmsDraft: onInspectSmsDraft,
          onOpenLegacyArchive: () =>
              onSelectDestination(FinanceDestination.legacyArchive),
          onOpenPeopleBalances: _handleOpenPeopleBalances,
        ),
      FinanceDestination.categories => FinanceMoreTab(
          key: key,
          controller: controller,
          onOpenAccounts: () =>
              onSelectDestination(FinanceDestination.accounts),
          onOpenReports: () =>
              onSelectDestination(FinanceDestination.reportsStatements),
          onOpenSmsDrafts: onOpenSmsImport ??
              () => onSelectDestination(FinanceDestination.smsDrafts),
          onOpenPlan: onOpenLegacyPlan ??
              () => onSelectDestination(FinanceDestination.budgets),
          viewMode: FinanceMoreViewMode.categoriesOnly,
        ),
      FinanceDestination.budgets => FinancePlanTab(
          key: key,
          controller: controller,
          initialSection: 'budgets',
        ),
      FinanceDestination.billsCommitments => FinancePlanTab(
          key: key,
          controller: controller,
          initialSection: 'commitments',
        ),
      FinanceDestination.recurringRules => FinancePlanTab(
          key: key,
          controller: controller,
          initialSection: 'recurring',
        ),
      FinanceDestination.savingsGoals => FinancePlanTab(
          key: key,
          controller: controller,
          initialSection: 'savings',
        ),
      FinanceDestination.debtsParties => PeopleBalancesWorkspace(
          key: key,
          controller: controller,
          showControllerErrorBanner: showPeopleErrorBanner,
          onRegisterBackHandler: onRegisterPeopleBackHandler,
          onBackNavigationStateChanged: onPeopleBackNavigationStateChanged,
          requestedFocus: requestedPeopleFocus,
          onOpenSmsDrafts: onOpenSmsImport ??
              () => onSelectDestination(FinanceDestination.smsDrafts),
          onInspectSmsDraft: onInspectSmsDraft,
        ),
      FinanceDestination.balanceCheck => FinanceMoreTab(
          key: key,
          controller: controller,
          onOpenAccounts: () =>
              onSelectDestination(FinanceDestination.accounts),
          onOpenReports: () =>
              onSelectDestination(FinanceDestination.reportsStatements),
          onOpenSmsDrafts: onOpenSmsImport ??
              () => onSelectDestination(FinanceDestination.smsDrafts),
          onOpenPlan: onOpenLegacyPlan ??
              () => onSelectDestination(FinanceDestination.budgets),
          viewMode: FinanceMoreViewMode.balanceCheckOnly,
        ),
      FinanceDestination.voidedEntries => FinanceTransactionsTab(
          key: key,
          controller: controller,
          dailyRhythmController: dailyRhythmController,
          requestedSearchOpenNonce: requestedTransactionsSearchNonce,
          onSearchOpenHandled: onTransactionsSearchHandled,
          viewMode: FinanceTransactionsViewMode.voidedOnly,
          isolateFilterState: true,
          onOpenSmsDrafts: onOpenSmsImport ??
              () => onSelectDestination(FinanceDestination.smsDrafts),
          onInspectSmsDraft: onInspectSmsDraft,
          onOpenPeopleBalances: _handleOpenPeopleBalances,
        ),
      FinanceDestination.legacyArchive => FinanceTransactionsTab(
          key: key,
          controller: controller,
          dailyRhythmController: dailyRhythmController,
          requestedSearchOpenNonce: requestedTransactionsSearchNonce,
          onSearchOpenHandled: onTransactionsSearchHandled,
          viewMode: FinanceTransactionsViewMode.legacyOnly,
          isolateFilterState: true,
          onOpenSmsDrafts: onOpenSmsImport ??
              () => onSelectDestination(FinanceDestination.smsDrafts),
          onInspectSmsDraft: onInspectSmsDraft,
          onOpenPeopleBalances: _handleOpenPeopleBalances,
        ),
      FinanceDestination.reportsStatements => FinanceReportsTab(
          key: key,
          controller: controller,
          viewMode: FinanceReportsViewMode.reportsOnly,
          onOpenSmsDrafts: onOpenSmsImport ??
              () => onSelectDestination(FinanceDestination.smsDrafts),
          onOpenPlan: onOpenLegacyPlan ??
              () => onSelectDestination(FinanceDestination.budgets),
          onOpenPeopleBalances: _handleOpenPeopleBalances,
        ),
      FinanceDestination.auditExports => FinanceReportsTab(
          key: key,
          controller: controller,
          viewMode: FinanceReportsViewMode.auditOnly,
        ),
      FinanceDestination.legacyMore => FinanceMoreTab(
          key: key,
          controller: controller,
          dailyRhythmController: dailyRhythmController,
          onOpenAccounts: () =>
              onSelectDestination(FinanceDestination.accounts),
          onOpenAccountManagement: onOpenAccountManagement,
          onOpenReports: () =>
              onSelectDestination(FinanceDestination.reportsStatements),
          onOpenSmsDrafts: onOpenSmsImport ??
              () => onSelectDestination(FinanceDestination.smsDrafts),
          onOpenPlan: onOpenLegacyPlan ??
              () => onSelectDestination(FinanceDestination.budgets),
          viewMode: FinanceMoreViewMode.all,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _buildDestination(),
    );
  }
}
