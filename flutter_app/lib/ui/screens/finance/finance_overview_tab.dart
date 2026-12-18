import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../application/finance/finance_state.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_reconciliation.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_composer_sheet.dart';
import 'finance_formatters.dart';
import 'finance_sms_drafts_sheet.dart';

/// Stage 1 UX-simplified Overview Tab: prioritizes numeric hierarchy,
/// contextual disclosures, and single-source-of-truth quick actions.
class FinanceOverviewTab extends StatefulWidget {
  final FinanceController controller;
  final VoidCallback? onOpenTransactions;
  final VoidCallback? onOpenPlan;
  final VoidCallback? onOpenReports;
  final VoidCallback? onOpenAccounts;
  final VoidCallback? onOpenMoreTab;
  final VoidCallback? onOpenSmsDrafts;
  final VoidCallback? onOpenLegacyArchive;
  final VoidCallback? onOpenPeopleBalances;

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
    this.onOpenPeopleBalances,
  });

  @override
  State<FinanceOverviewTab> createState() => _FinanceOverviewTabState();
}

class _FinanceOverviewTabState extends State<FinanceOverviewTab> {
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
          color: colorScheme.primaryContainer.withValues(alpha: 0.36),
          borderColor:
              (state.isShortfall ? semantic.error : colorScheme.primary)
                  .withValues(alpha: 0.28),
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
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          'Available to Spend',
                          style: textTheme.labelLarge?.copyWith(
                            color: colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const FinanceInfoButton(
                        title: 'Available to Spend',
                        message:
                            'Everyday cash minus upcoming bills, payables, and savings reserves due through your selected horizon. Savings vaults, receivables, and expected income are excluded until received.',
                      ),
                    ],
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
              FinanceAmountText(
                text: FinanceUiFormatters.formatEtbCents(
                  breakdown.availableToSpendCents,
                ),
                isHero: true,
                color: breakdown.availableToSpendCents < 0
                    ? semantic.error
                    : colorScheme.primary,
              ),
              if (breakdown.prepaidCardCreditCents > 0) ...[
                const SizedBox(height: SharedDesignTokens.spacingXs),
                FinanceMetricRow(
                  label: '+ Prepaid Card Credit',
                  value: FinanceUiFormatters.formatEtbCents(
                    breakdown.prepaidCardCreditCents,
                    includePlusSign: true,
                  ),
                  valueColor: semantic.income,
                ),
              ],
              const SizedBox(height: SharedDesignTokens.spacingCompact),
              Divider(
                height: 1,
                color: colorScheme.onPrimaryContainer.withValues(alpha: 0.14),
              ),
              const SizedBox(height: SharedDesignTokens.spacingCompact),
              Wrap(
                spacing: SharedDesignTokens.spacingLg,
                runSpacing: SharedDesignTokens.spacingSm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FinanceStatCell(
                    label: 'Net Worth',
                    value: FinanceUiFormatters.formatEtbCents(
                      state.netFinancialPositionCents,
                    ),
                  ),
                  FinanceStatCell(
                    label: 'Vault Savings',
                    value: FinanceUiFormatters.formatEtbCents(
                      breakdown.vaultSavingsCents,
                    ),
                  ),
                  if (widget.onOpenPeopleBalances != null)
                    Semantics(
                      button: true,
                      label: 'Owed to You, open People & Balances',
                      child: InkWell(
                        key: const ValueKey<String>(
                          'finance_overview_owed_to_you_btn',
                        ),
                        borderRadius: BorderRadius.circular(
                          SharedDesignTokens.radiusSm,
                        ),
                        onTap: widget.onOpenPeopleBalances,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: SharedDesignTokens.spacingXs,
                              vertical: SharedDesignTokens.spacingXxs,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Flexible(
                                  child: FinanceStatCell(
                                    label: 'Owed to You',
                                    value: FinanceUiFormatters.formatEtbCents(
                                      breakdown.receivablesCents,
                                    ),
                                  ),
                                ),
                                const SizedBox(
                                  width: SharedDesignTokens.spacingXxs,
                                ),
                                Icon(
                                  DaywellIcons.chevronRight,
                                  size: DaywellIconSize.xs,
                                  color: colorScheme.primary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    FinanceStatCell(
                      label: 'Owed to You',
                      value: FinanceUiFormatters.formatEtbCents(
                        breakdown.receivablesCents,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),

        // 2. Concise Status Alerts (only when actionable)
        if (state.isShortfall) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DaywellStatusBanner.finance(
            tone: DaywellStatusTone.error,
            title: 'Upcoming Obligations Exceed Cash',
            message:
                'Shortfall of ${FinanceUiFormatters.formatEtbCents(-breakdown.availableToSpendCents)} through ${SharedDateFormatter.formatGregorianShort(state.effectivePlanningPeriodEnd)}.',
            actionLabel: widget.onOpenPlan != null ? 'Review Planning' : null,
            onActionPressed: widget.onOpenPlan,
          ),
        ],
        if (state.pendingSmsDraftCount > 0) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DaywellStatusBanner.finance(
            tone: DaywellStatusTone.info,
            title: '${state.pendingSmsDraftCount} SMS draft(s) ready to review',
            message: 'Pending drafts do not affect balances until approved.',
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
          DaywellStatusBanner.finance(
            tone: DaywellStatusTone.warning,
            title:
                '${discrepancies.length} account balance(s) differ from latest SMS',
            message: 'Compare SMS and recorded balances in Accounts.',
            actionLabel:
                widget.onOpenAccounts != null ? 'Check Accounts' : null,
            onActionPressed: widget.onOpenAccounts,
          ),
        ],
        if (state.hasLegacyNonEtbRecords &&
            !state.legacyNonEtbNoticeDismissed) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DaywellStatusBanner.finance(
            tone: DaywellStatusTone.info,
            title: 'Historical Non-ETB Records Preserved',
            message:
                'Kept read-only in Legacy Archive and excluded from ETB totals.',
            onDismiss: widget.controller.dismissLegacyNonEtbNotice,
          ),
        ],
        if (state.unverifiedLegacyPaidCount > 0) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DaywellStatusBanner.finance(
            tone: DaywellStatusTone.warning,
            title: 'Legacy Paid Commitments Need Verification',
            message:
                '${state.unverifiedLegacyPaidCount} migrated item(s) await payment confirmation.',
            actionLabel: widget.onOpenPlan != null ? 'Verify in Plan' : null,
            onActionPressed: widget.onOpenPlan,
          ),
        ],
        if (state.migrationReport != null &&
            (state.migrationReport!.hasErrors ||
                state.migrationReport!.hasWarnings)) ...[
          const SizedBox(height: SharedDesignTokens.spacingCompact),
          DaywellStatusBanner.finance(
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

        // 3. Focused Quick Actions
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
            ],
          ),
        ],
        const SizedBox(height: SharedDesignTokens.spacingLg),

        // 4. This Month Summary
        FinanceSectionBar(
          title: 'This Month',
          trailing: widget.onOpenReports != null
              ? DaywellButton(
                  label: 'Full Report',
                  variant: DaywellButtonVariant.text,
                  size: DaywellButtonSize.compact,
                  onPressed: widget.onOpenReports,
                )
              : null,
        ),
        const SizedBox(height: SharedDesignTokens.spacingXs),
        DaywellCard(
          borderColor: semantic.divider,
          padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                monthPeriod.label,
                style: textTheme.labelMedium?.copyWith(
                  color: semantic.textSecondary,
                ),
              ),
              const SizedBox(height: SharedDesignTokens.spacingXs),
              FinanceMetricRow(
                label: 'Income',
                value: FinanceUiFormatters.formatEtbCents(
                  monthReport.currentOccurrence.incomeCents,
                  includePlusSign: true,
                ),
                valueColor: semantic.income,
              ),
              FinanceMetricRow(
                label: 'Expenses',
                value: FinanceUiFormatters.formatEtbCents(
                  -monthReport.currentOccurrence.expenseCents,
                ),
                valueColor: semantic.expense,
              ),
              Divider(color: semantic.divider),
              FinanceMetricRow(
                label: 'Net',
                value: FinanceUiFormatters.formatEtbCents(
                  monthReport.currentOccurrence.netCashflowCents,
                  includePlusSign: true,
                ),
                valueColor: monthReport.currentOccurrence.netCashflowCents >= 0
                    ? semantic.income
                    : semantic.error,
                emphasize: true,
              ),
              if (monthCategories.rows.isNotEmpty) ...[
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                Text(
                  'Top Spending',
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
        FinanceSectionBar(
          title: 'Accounts',
          count: activeUserAccounts.length,
          trailing: widget.onOpenAccounts != null
              ? DaywellButton(
                  label: 'Manage',
                  variant: DaywellButtonVariant.text,
                  size: DaywellButtonSize.compact,
                  onPressed: widget.onOpenAccounts,
                )
              : null,
        ),
        const SizedBox(height: SharedDesignTokens.spacingCompact),
        if (activeUserAccounts.isEmpty)
          DaywellEmptyState(
            icon: Icons.account_balance_wallet_outlined,
            message: 'No active accounts yet',
            actionLabel:
                widget.onOpenAccounts != null ? 'Go to Accounts' : null,
            onActionPressed: widget.onOpenAccounts,
          )
        else
          DaywellCard(
            borderColor: semantic.divider,
            padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
            child: Column(
              children: [
                for (var i = 0; i < activeUserAccounts.take(6).length; i++) ...[
                  if (i > 0) Divider(height: 1, color: semantic.divider),
                  Builder(
                    builder: (_) {
                      final account = activeUserAccounts[i];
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
                            vertical: SharedDesignTokens.spacingSm,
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
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.bodyMedium?.copyWith(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      summary?.isDiscrepancy == true
                                          ? '${FinanceUiFormatters.accountSubTypeLabel(account.subType)} · SMS differs'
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
                              FinanceAmountText(
                                text: isLiability
                                    ? (bal < 0
                                        ? 'Prepaid ${FinanceUiFormatters.formatEtbCents(-bal)}'
                                        : 'Owed ${FinanceUiFormatters.formatEtbCents(bal)}')
                                    : FinanceUiFormatters.formatEtbCents(bal),
                                color: isLiability && bal > 0
                                    ? semantic.error
                                    : semantic.textPrimary,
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
                  Divider(height: 1, color: semantic.divider),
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
          FinanceCollapsibleCard(
            title: 'Legacy Non-ETB Archive (Read-Only)',
            subtitle:
                '${legacyNonEtbAccounts.length} account(s) · $legacyEntriesCount entry(s) excluded from ETB',
            isExpanded: _showLegacyArchive,
            onToggle: () =>
                setState(() => _showLegacyArchive = !_showLegacyArchive),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final acc in legacyNonEtbAccounts)
                  FinanceMetricRow(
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
            ),
          ),
        ],
        const SizedBox(height: SharedDesignTokens.spacingLg),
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
    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      builder: (sheetCtx) {
        final semantic = sheetCtx.daywellColors;
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            SharedDesignTokens.spacingMd,
            SharedDesignTokens.spacingXs,
            SharedDesignTokens.spacingMd,
            SharedDesignTokens.spacingMd,
          ),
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
                  'Through ${SharedDateFormatter.formatDual(state.effectivePlanningPeriodEnd, useAmharic: false)}',
                  style: Theme.of(sheetCtx).textTheme.bodySmall?.copyWith(
                        color: semantic.textSecondary,
                      ),
                ),
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                FinanceMetricRow(
                  label: 'Everyday Cash',
                  value: FinanceUiFormatters.formatEtbCents(b.liquidCashCents),
                  valueColor: semantic.income,
                ),
                if (b.prepaidCardCreditCents > 0)
                  FinanceMetricRow(
                    label: '+ Prepaid Card Credit',
                    value: FinanceUiFormatters.formatEtbCents(
                      b.prepaidCardCreditCents,
                      includePlusSign: true,
                    ),
                    valueColor: semantic.income,
                  ),
                FinanceMetricRow(
                  label: '− Short-Term Credit Card Owed',
                  value: FinanceUiFormatters.formatEtbCents(
                    -b.shortTermCreditOwedCents,
                  ),
                  valueColor: semantic.expense,
                ),
                FinanceMetricRow(
                  label: '− Due Payables',
                  value: FinanceUiFormatters.formatEtbCents(
                    -b.duePayablesCents,
                  ),
                  valueColor: semantic.expense,
                ),
                FinanceMetricRow(
                  label: '− Due Bills & Commitments',
                  value: FinanceUiFormatters.formatEtbCents(
                    -b.dueNonDebtCommitmentsCents,
                  ),
                  valueColor: semantic.warning,
                ),
                FinanceMetricRow(
                  label: '− Virtual Savings Reserves',
                  value: FinanceUiFormatters.formatEtbCents(
                    -b.virtualSavingsReservedCents,
                  ),
                  valueColor: semantic.transfer,
                ),
                const Divider(),
                FinanceMetricRow(
                  label: 'Available to Spend',
                  value: FinanceUiFormatters.formatEtbCents(
                    b.availableToSpendCents,
                  ),
                  valueColor: b.availableToSpendCents < 0
                      ? semantic.error
                      : Theme.of(sheetCtx).colorScheme.primary,
                  emphasize: true,
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                Text(
                  'Excluded: Vault Savings (${FinanceUiFormatters.formatEtbCents(b.vaultSavingsCents)}), Owed to You (${FinanceUiFormatters.formatEtbCents(b.receivablesCents)}), and Expected Income.',
                  style: Theme.of(sheetCtx).textTheme.bodySmall?.copyWith(
                        color: semantic.textSecondary,
                      ),
                ),
                const SizedBox(height: SharedDesignTokens.spacingMd),
                DaywellButton.finance(
                  label: 'Close',
                  fullWidth: true,
                  variant: DaywellFinanceButtonVariant.gray,
                  size: DaywellFinanceButtonSize.large,
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
