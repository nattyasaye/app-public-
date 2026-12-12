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
/// Renders a single active child without an `IndexedStack` or per-destination
/// `ValueKey` on the underlying screen widgets so Flutter naturally reuses the
/// existing `Element` and `State` when switching across sibling destinations
/// backed by the same screen class.
class FinanceWorkspaceContentHost extends StatelessWidget {
  final FinanceController controller;
  final FinanceDestination destination;
  final ValueChanged<FinanceDestination> onSelectDestination;
  final DailyRhythmController? dailyRhythmController;
  final int? requestedShowVoidedNonce;

  /// Optional legacy callback invoked by [FinanceOverviewTab.onOpenPlan] when
  /// the caller needs to preserve the existing pushed Planning route during
  /// transition. When omitted, routes inline to [FinanceDestination.budgets].
  final VoidCallback? onOpenLegacyPlan;

  const FinanceWorkspaceContentHost({
    super.key,
    required this.controller,
    required this.destination,
    required this.onSelectDestination,
    this.dailyRhythmController,
    this.requestedShowVoidedNonce,
    this.onOpenLegacyPlan,
  });

  Widget _buildDestination() {
    return switch (destination) {
      FinanceDestination.overview => FinanceOverviewTab(
          controller: controller,
          onOpenTransactions: () =>
              onSelectDestination(FinanceDestination.allTransactions),
          onOpenAccounts: () =>
              onSelectDestination(FinanceDestination.accounts),
          onOpenReports: () =>
              onSelectDestination(FinanceDestination.reportsStatements),
          onOpenMoreTab: () =>
              onSelectDestination(FinanceDestination.legacyMore),
          onOpenPlan: onOpenLegacyPlan ??
              () => onSelectDestination(FinanceDestination.budgets),
        ),
      FinanceDestination.allTransactions => FinanceTransactionsTab(
          controller: controller,
          dailyRhythmController: dailyRhythmController,
          requestedShowVoidedNonce: requestedShowVoidedNonce,
          viewMode: FinanceTransactionsViewMode.all,
        ),
      FinanceDestination.smsDrafts => FinanceSmsDraftsSheet(
          controller: controller,
          presentationMode: FinanceSmsDraftsPresentationMode.embedded,
        ),
      FinanceDestination.accounts => FinanceAccountsTab(
          controller: controller,
          onOpenTransactions: () =>
              onSelectDestination(FinanceDestination.allTransactions),
          onOpenMoreReconciliation: () =>
              onSelectDestination(FinanceDestination.balanceCheck),
        ),
      FinanceDestination.categories => FinanceMoreTab(
          controller: controller,
          onOpenAccounts: () =>
              onSelectDestination(FinanceDestination.accounts),
          onOpenReports: () =>
              onSelectDestination(FinanceDestination.reportsStatements),
          viewMode: FinanceMoreViewMode.categoriesOnly,
        ),
      FinanceDestination.budgets => FinancePlanTab(
          controller: controller,
          initialSection: 'budgets',
        ),
      FinanceDestination.billsCommitments => FinancePlanTab(
          controller: controller,
          initialSection: 'commitments',
        ),
      FinanceDestination.recurringRules => FinancePlanTab(
          controller: controller,
          initialSection: 'recurring',
        ),
      FinanceDestination.savingsGoals => FinancePlanTab(
          controller: controller,
          initialSection: 'savings',
        ),
      FinanceDestination.debtsParties => PeopleBalancesWorkspace(
          controller: controller,
        ),
      FinanceDestination.balanceCheck => FinanceMoreTab(
          controller: controller,
          onOpenAccounts: () =>
              onSelectDestination(FinanceDestination.accounts),
          onOpenReports: () =>
              onSelectDestination(FinanceDestination.reportsStatements),
          viewMode: FinanceMoreViewMode.balanceCheckOnly,
        ),
      FinanceDestination.voidedEntries => FinanceTransactionsTab(
          controller: controller,
          dailyRhythmController: dailyRhythmController,
          viewMode: FinanceTransactionsViewMode.voidedOnly,
        ),
      FinanceDestination.legacyArchive => FinanceTransactionsTab(
          controller: controller,
          dailyRhythmController: dailyRhythmController,
          viewMode: FinanceTransactionsViewMode.legacyOnly,
        ),
      FinanceDestination.reportsStatements => FinanceReportsTab(
          controller: controller,
          viewMode: FinanceReportsViewMode.reportsOnly,
        ),
      FinanceDestination.auditExports => FinanceReportsTab(
          controller: controller,
          viewMode: FinanceReportsViewMode.auditOnly,
        ),
      FinanceDestination.legacyMore => FinanceMoreTab(
          controller: controller,
          onOpenAccounts: () =>
              onSelectDestination(FinanceDestination.accounts),
          onOpenReports: () =>
              onSelectDestination(FinanceDestination.reportsStatements),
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
