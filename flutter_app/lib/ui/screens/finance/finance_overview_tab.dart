import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../application/finance/finance_state.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_reconciliation.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_composer_sheet.dart';
import 'finance_formatters.dart';
import 'finance_sms_drafts_sheet.dart';

/// Stage 4 Overview Tab: concise personal-finance snapshot answering:
/// 1) How much can I safely spend?
/// 2) Are there urgent alerts or SMS balance differences?
/// 3) How are my income, expenses, and accounts doing this month?
class FinanceOverviewTab extends StatefulWidget {
  final FinanceController controller;
  final VoidCallback? onOpenTransactions;
  final VoidCallback? onOpenPlan;
  final VoidCallback? onOpenReports;
  final VoidCallback? onOpenAccounts;
  final VoidCallback? onOpenMoreTab;
  final VoidCallback? onOpenSmsDrafts;
  final VoidCallback? onOpenLegacyArchive;

  const FinanceOverviewTab({
    super.key,
    required this.controller,
    this.onOpenTransactions,
    this.onOpenPlan,
    this.onOpenReports,
    this.onOpenAccounts,
    this.onOpenMoreTab,
    this.onOpenSmsDrafts,
    this.onOpenLegacyArchive,
  });

  @override
  State<FinanceOverviewTab> createState() => _FinanceOverviewTabState();
}

class _FinanceOverviewTabState extends State<FinanceOverviewTab> {
  bool _showHeroFormula = false;
  bool _showMoreQuickActions = false;
  bool _showLegacyArchive = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final state = widget.controller.state;
    final breakdown = state.availableToSpendBreakdown;
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final activeUserAccounts = state.activeEtbUserAccounts;
    final legacyNonEtbAccounts = state.legacyNonEtbAccounts;
    final legacyEntriesCount = state.legacyNonEtbEntryCount;

    final summaries = FinanceReconciliationHelper.buildAccountSummaries(
      accounts: state.accounts,
      entries: state.journalEntries,
      postings: state.postings,
      smsDrafts: state.smsDrafts,
    );
    final summaryById = {for (final s in summaries) s.accountId: s};
    final discrepancies =
        summaries.where((s) => s.isDiscrepancy).toList(growable: false);

    final todayIso = CalendarDate.today().toIsoString();
    final monthPeriod = DoubleEntryEngine.resolveReportPeriodWithComparison(
      mode: ReportPeriodMode.thisMonth,
      todayIso: todayIso,
    );
    final monthReport = DoubleEntryEngine.calculatePeriodComparisonReport(
      period: monthPeriod,
      accounts: state.accounts,
      entries: state.journalEntries,
      postings: state.postings,
      debts: state.debts,
      allocations: state.settlementAllocations,
    );
    final monthCategories = DoubleEntryEngine.calculateCanonicalCategorySpend(
      entries: state.journalEntries,
      postings: state.postings,
      accounts: state.accounts,
      categories: state.categories,
      debts: state.debts,
      allocations: state.settlementAllocations,
      startDateIso: monthPeriod.currentStart,
      endDateIso: monthPeriod.currentEnd,
    );

    return ListView(
      padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
      children: [
        // 1. Available to Spend Hero Card
        DaywellCard(
          color: colorScheme.primaryContainer.withValues(alpha: 0.42),
          borderColor:
              (state.isShortfall ? semantic.error : colorScheme.primary)
                  .withValues(alpha: 0.32),
          padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: SharedDesignTokens.spacingSm,
                runSpacing: SharedDesignTokens.spacingXs,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Available to Spend',
                    style: textTheme.labelLarge?.copyWith(
                      color: colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Wrap(
                    spacing: SharedDesignTokens.spacingXs,
                    runSpacing: SharedDesignTokens.spacingXs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ActionChip(
                        avatar: const Icon(Icons.event_outlined, size: 16),
                        label: Text(
                          'Through ${SharedDateFormatter.formatGregorianShort(state.effectivePlanningPeriodEnd)}',
                        ),
                        tooltip: 'Change planning horizon',
                        onPressed: () => _pickHorizonDate(context, state),
                      ),
                      if (state.planningPeriodEnd != null)
                        DaywellButton(
                          label: 'Reset Month',
                          variant: DaywellButtonVariant.text,
                          size: DaywellButtonSize.compact,
                          onPressed: () =>
                              widget.controller.setPlanningPeriodEnd(null),
                        ),
                      DaywellButton(
                        label: 'Breakdown',
                        leadingIcon: Icons.analytics_outlined,
                        variant: DaywellButtonVariant.outlined,
                        size: DaywellButtonSize.compact,
                        onPressed: () => _showBreakdownSheet(context, state),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              Text(
                FinanceUiFormatters.formatEtbCents(
                  breakdown.availableToSpendCents,
                ),
                style: textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: breakdown.availableToSpendCents < 0
                      ? semantic.error
                      : colorScheme.primary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Cash across everyday accounts minus upcoming obligations due through ${SharedDateFormatter.formatGregorianShort(state.effectivePlanningPeriodEnd)}.',
                style: textTheme.bodySmall?.copyWith(
                  color: semantic.textSecondary,
                ),
              ),
              if (breakdown.prepaidCardCreditCents > 0) ...[
                const SizedBox(height: SharedDesignTokens.spacingSm),
                _metricRow(
                  context,
                  label: '+ Prepaid Card Credit (Included)',
                  value: FinanceUiFormatters.formatEtbCents(
                    breakdown.prepaidCardCreditCents,
                    includePlusSign: true,
                  ),
                  valueColor: semantic.income,
                ),
              ],
              const SizedBox(height: SharedDesignTokens.spacingXs),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: DaywellButton(
                  label: _showHeroFormula ? 'Hide calculation' : 'How it works',
                  variant: DaywellButtonVariant.text,
                  size: DaywellButtonSize.compact,
                  onPressed: () =>
                      setState(() => _showHeroFormula = !_showHeroFormula),
                ),
              ),
              if (_showHeroFormula) ...[
                const Divider(),
                _metricRow(
                  context,
                  label: 'Everyday Cash (Bank, Cash, Mobile Money)',
                  value: FinanceUiFormatters.formatEtbCents(
                    breakdown.liquidCashCents,
                  ),
                  valueColor: semantic.income,
                ),
                if (breakdown.shortTermCreditOwedCents > 0)
                  _metricRow(
                    context,
                    label: '− Short-Term Credit Card Owed',
                    value: FinanceUiFormatters.formatEtbCents(
                      -breakdown.shortTermCreditOwedCents,
                    ),
                    valueColor: semantic.expense,
                  ),
                if (breakdown.duePayablesCents > 0)
                  _metricRow(
                    context,
                    label: '− Due Payables in Horizon',
                    value: FinanceUiFormatters.formatEtbCents(
                      -breakdown.duePayablesCents,
                    ),
                    valueColor: semantic.expense,
                  ),
                if (breakdown.dueNonDebtCommitmentsCents > 0)
                  _metricRow(
                    context,
                    label: '− Due Bills & Commitments',
                    value: FinanceUiFormatters.formatEtbCents(
                      -breakdown.dueNonDebtCommitmentsCents,
                    ),
                    valueColor: semantic.warning,
                  ),
                if (breakdown.virtualSavingsReservedCents > 0)
                  _metricRow(
                    context,
                    label: '− Virtual Savings Reserve',
                    value: FinanceUiFormatters.formatEtbCents(
                      -breakdown.virtualSavingsReservedCents,
                    ),
                    valueColor: semantic.transfer,
                  ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                Wrap(
                  spacing: SharedDesignTokens.spacingMd,
                  runSpacing: SharedDesignTokens.spacingSm,
                  children: [
                    _miniStatChip(
                      context,
                      'Net Worth',
                      FinanceUiFormatters.formatEtbCents(
                        state.netFinancialPositionCents,
                      ),
                    ),
                    _miniStatChip(
                      context,
                      'Vault Savings',
                      FinanceUiFormatters.formatEtbCents(
                        breakdown.vaultSavingsCents,
                      ),
                    ),
                    _miniStatChip(
                      context,
                      'Money Owed to You',
                      FinanceUiFormatters.formatEtbCents(
                        breakdown.receivablesCents,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),

        // 2. Important Alerts & Discrepancies
        if (state.isShortfall) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DaywellStatusBanner(
            tone: DaywellStatusTone.error,
            title: 'Upcoming Obligations Exceed Cash',
            message:
                'Bills and debts due through ${SharedDateFormatter.formatGregorianShort(state.effectivePlanningPeriodEnd)} exceed liquid cash by ${FinanceUiFormatters.formatEtbCents(-breakdown.availableToSpendCents)}.',
            actionLabel: widget.onOpenPlan != null ? 'Review Planning' : null,
            onActionPressed: widget.onOpenPlan,
          ),
        ],
        if (state.pendingSmsDraftCount > 0) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DaywellStatusBanner(
            tone: DaywellStatusTone.info,
            title: '${state.pendingSmsDraftCount} SMS draft(s) ready to review',
            message:
                'Imported bank or mobile money SMS stay as drafts until you approve them.',
            actionLabel: 'Review Drafts',
            onActionPressed: widget.onOpenSmsDrafts ??
                () => FinanceSmsDraftsSheet.show(
                      context,
                      controller: widget.controller,
                    ),
          ),
        ],
        if (discrepancies.isNotEmpty) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DaywellStatusBanner(
            tone: DaywellStatusTone.warning,
            title:
                '${discrepancies.length} account balance(s) differ from latest SMS',
            message:
                'Check Accounts or Reconciliation to review missing transactions without changing your ledger automatically.',
            actionLabel:
                widget.onOpenAccounts != null ? 'Check Accounts' : null,
            onActionPressed: widget.onOpenAccounts,
          ),
        ],
        if (state.hasLegacyNonEtbRecords &&
            !state.legacyNonEtbNoticeDismissed) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DaywellStatusBanner(
            tone: DaywellStatusTone.info,
            title: 'Historical Non-ETB Records Preserved',
            message:
                'Daywell Finance operates in ETB only. Historical non-ETB records are preserved read-only in Legacy Archive and excluded from ETB totals.',
            onDismiss: widget.controller.dismissLegacyNonEtbNotice,
          ),
        ],
        if (state.unverifiedLegacyPaidCount > 0) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DaywellStatusBanner(
            tone: DaywellStatusTone.warning,
            title: 'Legacy Paid Commitments Need Verification',
            message:
                '${state.unverifiedLegacyPaidCount} migrated commitment(s) were isolated with 0 cash impact until you record cash payment or mark unpaid.',
            actionLabel: widget.onOpenPlan != null ? 'Verify in Plan' : null,
            onActionPressed: widget.onOpenPlan,
          ),
        ],
        if (state.migrationReport != null &&
            (state.migrationReport!.hasErrors ||
                state.migrationReport!.hasWarnings)) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DaywellStatusBanner(
            tone: state.migrationReport!.hasErrors
                ? DaywellStatusTone.error
                : DaywellStatusTone.warning,
            title: 'Ledger Migration Notices',
            message: state.migrationReport!.summary,
            actionLabel: widget.onOpenReports != null ? 'View Audit' : null,
            onActionPressed: widget.onOpenReports,
          ),
        ],
        const SizedBox(height: SharedDesignTokens.spacingMd),

        // 3. Everyday Quick Actions
        Wrap(
          spacing: SharedDesignTokens.spacingSm,
          runSpacing: SharedDesignTokens.spacingSm,
          children: [
            DaywellButton(
              label: 'Expense',
              leadingIcon: Icons.remove_circle_outline,
              variant: DaywellButtonVariant.primary,
              size: DaywellButtonSize.compact,
              onPressed: () => FinanceComposerSheet.show(
                context,
                controller: widget.controller,
                initialMode: FinanceComposerMode.expense,
              ),
            ),
            DaywellButton(
              label: 'Income',
              leadingIcon: Icons.add_circle_outline,
              variant: DaywellButtonVariant.secondary,
              size: DaywellButtonSize.compact,
              onPressed: () => FinanceComposerSheet.show(
                context,
                controller: widget.controller,
                initialMode: FinanceComposerMode.income,
              ),
            ),
            DaywellButton(
              label: 'Transfer',
              leadingIcon: Icons.swap_horiz,
              variant: DaywellButtonVariant.outlined,
              size: DaywellButtonSize.compact,
              onPressed: () => FinanceComposerSheet.show(
                context,
                controller: widget.controller,
                initialMode: FinanceComposerMode.transfer,
              ),
            ),
            DaywellButton(
              label: state.pendingSmsDraftCount > 0
                  ? 'SMS Drafts (${state.pendingSmsDraftCount})'
                  : 'SMS Drafts',
              leadingIcon: Icons.sms_outlined,
              variant: DaywellButtonVariant.outlined,
              size: DaywellButtonSize.compact,
              onPressed: widget.onOpenSmsDrafts ??
                  () => FinanceSmsDraftsSheet.show(
                        context,
                        controller: widget.controller,
                      ),
            ),
            DaywellButton(
              label: _showMoreQuickActions ? 'Less' : 'More',
              leadingIcon:
                  _showMoreQuickActions ? Icons.expand_less : Icons.expand_more,
              variant: DaywellButtonVariant.text,
              size: DaywellButtonSize.compact,
              onPressed: () => setState(
                () => _showMoreQuickActions = !_showMoreQuickActions,
              ),
            ),
          ],
        ),
        if (_showMoreQuickActions) ...[
          const SizedBox(height: SharedDesignTokens.spacingSm),
          Wrap(
            spacing: SharedDesignTokens.spacingSm,
            runSpacing: SharedDesignTokens.spacingSm,
            children: [
              DaywellButton(
                label: 'Split Expense',
                leadingIcon: Icons.call_split,
                variant: DaywellButtonVariant.outlined,
                size: DaywellButtonSize.compact,
                onPressed: () => FinanceComposerSheet.show(
                  context,
                  controller: widget.controller,
                  initialMode: FinanceComposerMode.split,
                ),
              ),
              DaywellButton(
                label: 'Lend',
                leadingIcon: Icons.arrow_upward,
                variant: DaywellButtonVariant.outlined,
                size: DaywellButtonSize.compact,
                onPressed: () => FinanceComposerSheet.show(
                  context,
                  controller: widget.controller,
                  initialMode: FinanceComposerMode.lend,
                ),
              ),
              DaywellButton(
                label: 'Borrow',
                leadingIcon: Icons.arrow_downward,
                variant: DaywellButtonVariant.outlined,
                size: DaywellButtonSize.compact,
                onPressed: () => FinanceComposerSheet.show(
                  context,
                  controller: widget.controller,
                  initialMode: FinanceComposerMode.borrow,
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: SharedDesignTokens.spacingLg),

        // 4. Concise This Month Income vs. Expenses & Top Spending
        DaywellCard(
          padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'This Month Summary',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          monthPeriod.label,
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.onOpenReports != null)
                    DaywellButton(
                      label: 'Full Report',
                      variant: DaywellButtonVariant.text,
                      size: DaywellButtonSize.compact,
                      onPressed: widget.onOpenReports,
                    ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingCompact),
              _metricRow(
                context,
                label: 'Income Received',
                value: FinanceUiFormatters.formatEtbCents(
                  monthReport.currentOccurrence.incomeCents,
                  includePlusSign: true,
                ),
                valueColor: semantic.income,
              ),
              _metricRow(
                context,
                label: 'Expenses',
                value: FinanceUiFormatters.formatEtbCents(
                  -monthReport.currentOccurrence.expenseCents,
                ),
                valueColor: semantic.expense,
              ),
              const Divider(),
              _metricRow(
                context,
                label: 'Net This Month',
                value: FinanceUiFormatters.formatEtbCents(
                  monthReport.currentOccurrence.netCashflowCents,
                  includePlusSign: true,
                ),
                valueColor: monthReport.currentOccurrence.netCashflowCents >= 0
                    ? semantic.income
                    : semantic.error,
              ),
              if (monthCategories.rows.isNotEmpty) ...[
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                Text(
                  'Top Spending Categories',
                  style: textTheme.labelMedium?.copyWith(
                    color: semantic.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: SharedDesignTokens.spacingXs),
                for (final row in monthCategories.rows.take(3))
                  Padding(
                    padding: const EdgeInsets.only(
                      bottom: SharedDesignTokens.spacingXs,
                    ),
                    child: DaywellProgressBar(
                      value: row.exactShareRatio.clamp(0.0, 1.0),
                      label: row.categoryName,
                      valueText:
                          '${FinanceUiFormatters.formatEtbCents(row.rollupCents)} (${row.sharePercent}%)',
                    ),
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: SharedDesignTokens.spacingLg),

        // 5. Account Balances Snapshot
        DaywellSectionHeader(
          title: 'Accounts',
          count: activeUserAccounts.length,
          actionLabel: widget.onOpenAccounts != null ? 'Manage Accounts' : null,
          onActionPressed: widget.onOpenAccounts,
        ),
        const SizedBox(height: SharedDesignTokens.spacingCompact),
        if (activeUserAccounts.isEmpty)
          DaywellEmptyState(
            icon: Icons.account_balance_wallet_outlined,
            message: 'No active accounts yet',
            subtitle:
                'Open Accounts to add a bank, cash wallet, mobile money, savings vault, or credit card.',
            actionLabel:
                widget.onOpenAccounts != null ? 'Go to Accounts' : null,
            onActionPressed: widget.onOpenAccounts,
          )
        else
          DaywellCard(
            padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
            child: Column(
              children: [
                for (final account in activeUserAccounts.take(6)) ...[
                  Builder(
                    builder: (_) {
                      final bal = state.getAccountBalanceCents(account);
                      final isLiability = account.type == AccountType.liability;
                      final summary = summaryById[account.id];
                      return InkWell(
                        onTap: widget.onOpenAccounts,
                        borderRadius: BorderRadius.circular(
                          SharedDesignTokens.radiusSm,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: SharedDesignTokens.spacingXs,
                            horizontal: SharedDesignTokens.spacingXs,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                FinanceUiFormatters.accountSubTypeIcon(
                                  account.subType,
                                ),
                                size: 20,
                                color: isLiability
                                    ? semantic.error
                                    : (account.subType.isSavingsVault
                                        ? semantic.transfer
                                        : colorScheme.primary),
                              ),
                              const SizedBox(
                                  width: SharedDesignTokens.spacingSm),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      account.name,
                                      style: textTheme.bodyMedium?.copyWith(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      summary?.isDiscrepancy == true
                                          ? '${FinanceUiFormatters.accountSubTypeLabel(account.subType)} · Differs from SMS'
                                          : FinanceUiFormatters
                                              .accountSubTypeLabel(
                                              account.subType,
                                            ),
                                      style: textTheme.labelSmall?.copyWith(
                                        color: summary?.isDiscrepancy == true
                                            ? semantic.warning
                                            : semantic.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                isLiability
                                    ? (bal < 0
                                        ? 'Prepaid ${FinanceUiFormatters.formatEtbCents(-bal)}'
                                        : 'Owed ${FinanceUiFormatters.formatEtbCents(bal)}')
                                    : FinanceUiFormatters.formatEtbCents(bal),
                                style: textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                  color: isLiability && bal > 0
                                      ? semantic.error
                                      : semantic.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
                if (activeUserAccounts.length > 6 &&
                    widget.onOpenAccounts != null) ...[
                  const Divider(),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: DaywellButton(
                      label: 'View All ${activeUserAccounts.length} Accounts',
                      variant: DaywellButtonVariant.text,
                      size: DaywellButtonSize.compact,
                      onPressed: widget.onOpenAccounts,
                    ),
                  ),
                ],
              ],
            ),
          ),

        // 6. Legacy Non-ETB Archive (Read-Only, collapsed)
        if (legacyNonEtbAccounts.isNotEmpty || legacyEntriesCount > 0) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DaywellCard(
            padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  borderRadius:
                      BorderRadius.circular(SharedDesignTokens.radiusSm),
                  onTap: () =>
                      setState(() => _showLegacyArchive = !_showLegacyArchive),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Legacy Non-ETB Archive (Read-Only)',
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                '${legacyNonEtbAccounts.length} historical account(s) · $legacyEntriesCount legacy entry(s) excluded from ETB totals',
                                style: textTheme.bodySmall?.copyWith(
                                  color: semantic.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          _showLegacyArchive
                              ? Icons.expand_less
                              : Icons.expand_more,
                          color: semantic.textMuted,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_showLegacyArchive) ...[
                  const Divider(),
                  for (final acc in legacyNonEtbAccounts)
                    _metricRow(
                      context,
                      label: '${acc.name} (${acc.currencyCode})',
                      value: FinanceUiFormatters.formatCurrencyCents(
                        state.getAccountBalanceCents(acc),
                        currencyCode: acc.currencyCode,
                      ),
                      valueColor: semantic.textSecondary,
                    ),
                  if (legacyEntriesCount > 0 &&
                      (widget.onOpenLegacyArchive != null ||
                          widget.onOpenTransactions != null))
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: DaywellButton(
                        label: widget.onOpenLegacyArchive != null
                            ? 'Open Legacy Archive'
                            : 'View in Transactions',
                        variant: DaywellButtonVariant.text,
                        size: DaywellButtonSize.compact,
                        onPressed: widget.onOpenLegacyArchive ??
                            widget.onOpenTransactions,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: SharedDesignTokens.spacingLg),
      ],
    );
  }

  Widget _metricRow(
    BuildContext context, {
    required String label,
    required String value,
    Color? valueColor,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style:
                  textTheme.bodySmall?.copyWith(color: semantic.textSecondary),
            ),
          ),
          const SizedBox(width: SharedDesignTokens.spacingSm),
          Text(
            value,
            style: textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: valueColor ?? semantic.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniStatChip(BuildContext context, String label, String value) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: textTheme.labelSmall?.copyWith(color: semantic.textSecondary),
        ),
        Text(
          value,
          style: textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Future<void> _pickHorizonDate(
    BuildContext context,
    FinanceModuleState state,
  ) async {
    final picked = await FinanceUiFormatters.pickCalendarDate(
      context,
      initialDate: state.effectivePlanningPeriodEnd,
    );
    if (picked != null) {
      widget.controller.setPlanningPeriodEnd(picked);
    }
  }

  Future<void> _showBreakdownSheet(
    BuildContext context,
    FinanceModuleState state,
  ) async {
    final b = state.availableToSpendBreakdown;
    final semantic = context.daywellColors;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => Padding(
        padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Available to Spend Breakdown',
                style: Theme.of(sheetCtx).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                'Planning Horizon: ${SharedDateFormatter.formatDual(state.effectivePlanningPeriodEnd, useAmharic: false)}',
                style: Theme.of(sheetCtx).textTheme.bodySmall?.copyWith(
                      color: semantic.textSecondary,
                    ),
              ),
              const SizedBox(height: SharedDesignTokens.spacingCompact),
              _metricRow(
                sheetCtx,
                label: 'Everyday Cash (Bank, Cash, Mobile Money)',
                value: FinanceUiFormatters.formatEtbCents(b.liquidCashCents),
                valueColor: semantic.income,
              ),
              _metricRow(
                sheetCtx,
                label: '+ Prepaid Card Credit (Included)',
                value: FinanceUiFormatters.formatEtbCents(
                  b.prepaidCardCreditCents,
                  includePlusSign: true,
                ),
                valueColor: semantic.income,
              ),
              _metricRow(
                sheetCtx,
                label: '− Short-Term Credit Card Owed',
                value: FinanceUiFormatters.formatEtbCents(
                  -b.shortTermCreditOwedCents,
                ),
                valueColor: semantic.expense,
              ),
              _metricRow(
                sheetCtx,
                label: '− Due Payables (<= Horizon)',
                value: FinanceUiFormatters.formatEtbCents(-b.duePayablesCents),
                valueColor: semantic.expense,
              ),
              _metricRow(
                sheetCtx,
                label: '− Due Outflow Commitments (<= Horizon)',
                value: FinanceUiFormatters.formatEtbCents(
                  -b.dueNonDebtCommitmentsCents,
                ),
                valueColor: semantic.warning,
              ),
              _metricRow(
                sheetCtx,
                label: '− Virtual Savings Reserves',
                value: FinanceUiFormatters.formatEtbCents(
                  -b.virtualSavingsReservedCents,
                ),
                valueColor: semantic.transfer,
              ),
              const Divider(),
              _metricRow(
                sheetCtx,
                label: 'Available to Spend',
                value: FinanceUiFormatters.formatEtbCents(
                  b.availableToSpendCents,
                ),
                valueColor: b.availableToSpendCents < 0
                    ? semantic.error
                    : Theme.of(sheetCtx).colorScheme.primary,
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              Text(
                'Vault Savings (${FinanceUiFormatters.formatEtbCents(b.vaultSavingsCents)}), Money Owed to You (${FinanceUiFormatters.formatEtbCents(b.receivablesCents)}), and Expected Income do not increase Available to Spend until received.',
                style: Theme.of(sheetCtx).textTheme.bodySmall?.copyWith(
                      color: semantic.textSecondary,
                    ),
              ),
              const SizedBox(height: SharedDesignTokens.spacingMd),
              DaywellButton(
                label: 'Close',
                fullWidth: true,
                variant: DaywellButtonVariant.outlined,
                onPressed: () => Navigator.of(sheetCtx).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
