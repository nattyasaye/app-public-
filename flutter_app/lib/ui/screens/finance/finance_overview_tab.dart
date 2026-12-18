import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../application/finance/finance_state.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_reconciliation.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_composer_sheet.dart';
import 'finance_formatters.dart';
import 'finance_sms_drafts_sheet.dart';

/// Stage 4.2 Finance Overview Tab adopting ADR-021 grouped surfaces,
/// hairline borders, Stage 3 Finance components, and tabular numeric hierarchy.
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
      builder: (BuildContext context, _) {
        if (DaywellFinanceTheme.isActive(context)) {
          return _buildContent(context);
        }
        return FinanceThemeScope(
          child: Builder(builder: _buildContent),
        );
      },
    );
  }

  Widget _buildContent(BuildContext context) {
    final state = widget.controller.state;
    final breakdown = state.availableToSpendBreakdown;
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final isDark = Theme.of(context).brightness == Brightness.dark;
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

    final horizonLabel = SharedDateFormatter.formatGregorianShort(
      state.effectivePlanningPeriodEnd,
    );

    return ColoredBox(
      color: semantic.groupedBackground,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          metrics.screenMarginHorizontal,
          metrics.spacingCompact,
          metrics.screenMarginHorizontal,
          metrics.spacingXl,
        ),
        children: [
          // 1. Available to Spend Hero Card
          DaywellCard(
            color: semantic.groupedSecondaryBackground,
            borderColor: state.isShortfall
                ? semantic.error.withValues(alpha: isDark ? 0.45 : 0.35)
                : semantic.separator,
            borderWidth: hairline,
            borderRadius: metrics.groupedSectionRadius,
            elevation: metrics.elevationNone,
            padding: EdgeInsets.all(metrics.spacingMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: metrics.spacingSm,
                  runSpacing: metrics.spacingXs,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Semantics(
                            header: true,
                            child: Text(
                              'Available to Spend',
                              style: DaywellTypography.subhead(
                                color: semantic.labelSecondary,
                              ).copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ),
                        const FinanceInfoButton(
                          title: 'Available to Spend',
                          message:
                              'Everyday cash minus upcoming bills, payables, '
                              'and savings reserves due through your selected '
                              'horizon. Savings vaults, receivables, and '
                              'expected income are excluded until received.',
                        ),
                      ],
                    ),
                    if (state.isShortfall)
                      const DaywellStatusBadge.finance(
                        label: 'Shortfall',
                        tone: DaywellStatusTone.error,
                        compact: true,
                      ),
                  ],
                ),
                SizedBox(height: metrics.spacingXs),
                FinanceAmountText(
                  text: FinanceUiFormatters.formatEtbCents(
                    breakdown.availableToSpendCents,
                  ),
                  isHero: true,
                  maxLines: 2,
                  color: breakdown.availableToSpendCents < 0
                      ? semantic.error
                      : semantic.tint,
                ),
                if (breakdown.prepaidCardCreditCents > 0) ...[
                  SizedBox(height: metrics.spacingXs),
                  FinanceMetricRow(
                    label: '+ Prepaid Card Credit',
                    value: FinanceUiFormatters.formatEtbCents(
                      breakdown.prepaidCardCreditCents,
                      includePlusSign: true,
                    ),
                    valueTone: FinanceAmountTone.income,
                  ),
                ],
                SizedBox(height: metrics.spacingCompact),
                Wrap(
                  spacing: metrics.spacingXs,
                  runSpacing: metrics.spacingXs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DaywellButton.finance(
                      label: 'Through $horizonLabel',
                      leadingIcon: DaywellIcons.scheduleEvent,
                      variant: DaywellFinanceButtonVariant.gray,
                      size: DaywellFinanceButtonSize.small,
                      tooltip: 'Change planning horizon',
                      onPressed: () => _pickHorizonDate(context, state),
                    ),
                    DaywellButton.finance(
                      label: 'Breakdown',
                      leadingIcon: DaywellIcons.analytics,
                      variant: DaywellFinanceButtonVariant.tinted,
                      size: DaywellFinanceButtonSize.small,
                      onPressed: () => _showBreakdownSheet(context, state),
                    ),
                    if (state.planningPeriodEnd != null)
                      DaywellButton.finance(
                        label: 'Reset Month',
                        variant: DaywellFinanceButtonVariant.plain,
                        size: DaywellFinanceButtonSize.small,
                        onPressed: () =>
                            widget.controller.setPlanningPeriodEnd(null),
                      ),
                  ],
                ),
                SizedBox(height: metrics.spacingCompact),
                Divider(
                  height: hairline,
                  thickness: hairline,
                  color: semantic.separator,
                ),
                SizedBox(height: metrics.spacingCompact),
                Wrap(
                  spacing: metrics.spacingLg,
                  runSpacing: metrics.spacingSm,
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
                      _buildOwedToYouLink(
                        context,
                        receivablesCents: breakdown.receivablesCents,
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
            SizedBox(height: metrics.spacingCompact),
            DaywellStatusBanner.finance(
              tone: DaywellStatusTone.error,
              title: 'Upcoming Obligations Exceed Cash',
              message:
                  'Shortfall of '
                  '${FinanceUiFormatters.formatEtbCents(
                    -breakdown.availableToSpendCents,
                  )} '
                  'through $horizonLabel.',
              actionLabel:
                  widget.onOpenPlan != null ? 'Review Planning' : null,
              onActionPressed: widget.onOpenPlan,
            ),
          ],
          if (state.pendingSmsDraftCount > 0) ...[
            SizedBox(height: metrics.spacingCompact),
            DaywellStatusBanner.finance(
              tone: DaywellStatusTone.info,
              title:
                  '${state.pendingSmsDraftCount} SMS draft(s) ready to review',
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
            SizedBox(height: metrics.spacingCompact),
            DaywellStatusBanner.finance(
              tone: DaywellStatusTone.warning,
              title:
                  '${discrepancies.length} account balance(s) differ from '
                  'latest SMS',
              message: 'Compare SMS and recorded balances in Accounts.',
              actionLabel:
                  widget.onOpenAccounts != null ? 'Check Accounts' : null,
              onActionPressed: widget.onOpenAccounts,
            ),
          ],
          if (state.hasLegacyNonEtbRecords &&
              !state.legacyNonEtbNoticeDismissed) ...[
            SizedBox(height: metrics.spacingCompact),
            DaywellStatusBanner.finance(
              tone: DaywellStatusTone.info,
              title: 'Historical Non-ETB Records Preserved',
              message:
                  'Kept read-only in Legacy Archive and excluded from ETB '
                  'totals.',
              onDismiss: widget.controller.dismissLegacyNonEtbNotice,
            ),
          ],
          if (state.unverifiedLegacyPaidCount > 0) ...[
            SizedBox(height: metrics.spacingCompact),
            DaywellStatusBanner.finance(
              tone: DaywellStatusTone.warning,
              title: 'Legacy Paid Commitments Need Verification',
              message:
                  '${state.unverifiedLegacyPaidCount} migrated item(s) await '
                  'payment confirmation.',
              actionLabel: widget.onOpenPlan != null ? 'Verify in Plan' : null,
              onActionPressed: widget.onOpenPlan,
            ),
          ],
          if (state.migrationReport != null &&
              (state.migrationReport!.hasErrors ||
                  state.migrationReport!.hasWarnings)) ...[
            SizedBox(height: metrics.spacingCompact),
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
          SizedBox(height: metrics.spacingLg),

          // 3. Focused Quick Actions
          const FinanceSectionBar(title: 'Quick Actions'),
          SizedBox(height: metrics.spacingSm),
          Wrap(
            spacing: metrics.spacingSm,
            runSpacing: metrics.spacingSm,
            children: [
              DaywellButton.finance(
                label: 'Expense',
                leadingIcon: DaywellIcons.removeCircle,
                variant: DaywellFinanceButtonVariant.filled,
                size: DaywellFinanceButtonSize.medium,
                onPressed: () => FinanceComposerSheet.show(
                  context,
                  controller: widget.controller,
                  initialMode: FinanceComposerMode.expense,
                ),
              ),
              DaywellButton.finance(
                label: 'Income',
                leadingIcon: DaywellIcons.addCircle,
                variant: DaywellFinanceButtonVariant.tinted,
                size: DaywellFinanceButtonSize.medium,
                onPressed: () => FinanceComposerSheet.show(
                  context,
                  controller: widget.controller,
                  initialMode: FinanceComposerMode.income,
                ),
              ),
              DaywellButton.finance(
                label: 'Transfer',
                leadingIcon: DaywellIcons.transfer,
                variant: DaywellFinanceButtonVariant.gray,
                size: DaywellFinanceButtonSize.medium,
                onPressed: () => FinanceComposerSheet.show(
                  context,
                  controller: widget.controller,
                  initialMode: FinanceComposerMode.transfer,
                ),
              ),
              DaywellButton.finance(
                label: _showMoreQuickActions ? 'Less' : 'More',
                leadingIcon: _showMoreQuickActions
                    ? DaywellIcons.expandLess
                    : DaywellIcons.expandMore,
                variant: DaywellFinanceButtonVariant.plain,
                size: DaywellFinanceButtonSize.medium,
                tooltip: _showMoreQuickActions
                    ? 'Show fewer quick actions'
                    : 'Show more quick actions',
                onPressed: () => setState(
                  () => _showMoreQuickActions = !_showMoreQuickActions,
                ),
              ),
            ],
          ),
          if (_showMoreQuickActions) ...[
            SizedBox(height: metrics.spacingSm),
            Wrap(
              spacing: metrics.spacingSm,
              runSpacing: metrics.spacingSm,
              children: [
                DaywellButton.finance(
                  label: 'Split Expense',
                  leadingIcon: DaywellIcons.split,
                  variant: DaywellFinanceButtonVariant.gray,
                  size: DaywellFinanceButtonSize.medium,
                  onPressed: () => FinanceComposerSheet.show(
                    context,
                    controller: widget.controller,
                    initialMode: FinanceComposerMode.split,
                  ),
                ),
                DaywellButton.finance(
                  label: 'Lend',
                  leadingIcon: DaywellIcons.arrowUp,
                  variant: DaywellFinanceButtonVariant.gray,
                  size: DaywellFinanceButtonSize.medium,
                  onPressed: () => FinanceComposerSheet.show(
                    context,
                    controller: widget.controller,
                    initialMode: FinanceComposerMode.lend,
                  ),
                ),
                DaywellButton.finance(
                  label: 'Borrow',
                  leadingIcon: DaywellIcons.arrowDown,
                  variant: DaywellFinanceButtonVariant.gray,
                  size: DaywellFinanceButtonSize.medium,
                  onPressed: () => FinanceComposerSheet.show(
                    context,
                    controller: widget.controller,
                    initialMode: FinanceComposerMode.borrow,
                  ),
                ),
                DaywellButton.finance(
                  label: state.pendingSmsDraftCount > 0
                      ? 'SMS Drafts (${state.pendingSmsDraftCount})'
                      : 'SMS Drafts',
                  leadingIcon: DaywellIcons.sms,
                  variant: state.pendingSmsDraftCount > 0
                      ? DaywellFinanceButtonVariant.tinted
                      : DaywellFinanceButtonVariant.gray,
                  size: DaywellFinanceButtonSize.medium,
                  onPressed: widget.onOpenSmsDrafts ??
                      () => FinanceSmsDraftsSheet.show(
                            context,
                            controller: widget.controller,
                          ),
                ),
              ],
            ),
          ],
          SizedBox(height: metrics.spacingLg),

          // 4. This Month Summary
          FinanceSectionBar(
            title: 'This Month',
            subtitle: monthPeriod.label,
            trailing: widget.onOpenReports != null
                ? DaywellButton.finance(
                    label: 'Full Report',
                    variant: DaywellFinanceButtonVariant.plain,
                    size: DaywellFinanceButtonSize.small,
                    onPressed: widget.onOpenReports,
                  )
                : null,
          ),
          SizedBox(height: metrics.spacingSm),
          DaywellCard(
            color: semantic.groupedSecondaryBackground,
            borderColor: semantic.separator,
            borderWidth: hairline,
            borderRadius: metrics.groupedSectionRadius,
            elevation: metrics.elevationNone,
            padding: EdgeInsets.all(metrics.spacingMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FinanceMetricRow(
                  label: 'Income',
                  value: FinanceUiFormatters.formatEtbCents(
                    monthReport.currentOccurrence.incomeCents,
                    includePlusSign: true,
                  ),
                  valueTone: FinanceAmountTone.income,
                ),
                FinanceMetricRow(
                  label: 'Expenses',
                  value: FinanceUiFormatters.formatEtbCents(
                    -monthReport.currentOccurrence.expenseCents,
                  ),
                  valueTone: FinanceAmountTone.expense,
                ),
                Padding(
                  padding: EdgeInsets.symmetric(vertical: metrics.spacingXs),
                  child: Divider(
                    height: hairline,
                    thickness: hairline,
                    color: semantic.separator,
                  ),
                ),
                FinanceMetricRow(
                  label: 'Net',
                  value: FinanceUiFormatters.formatEtbCents(
                    monthReport.currentOccurrence.netCashflowCents,
                    includePlusSign: true,
                  ),
                  valueColor:
                      monthReport.currentOccurrence.netCashflowCents >= 0
                          ? semantic.income
                          : semantic.error,
                  emphasize: true,
                ),
                if (monthCategories.rows.isNotEmpty) ...[
                  SizedBox(height: metrics.spacingCompact),
                  Divider(
                    height: hairline,
                    thickness: hairline,
                    color: semantic.separator,
                  ),
                  SizedBox(height: metrics.spacingCompact),
                  Text(
                    'Top Spending',
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ).copyWith(fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: metrics.spacingSm),
                  for (final row in monthCategories.rows.take(3))
                    Padding(
                      padding: EdgeInsets.only(bottom: metrics.spacingSm),
                      child: DaywellProgressBar.finance(
                        value: row.exactShareRatio.clamp(0.0, 1.0),
                        label: row.categoryName,
                        valueText:
                            '${FinanceUiFormatters.formatEtbCents(
                              row.rollupCents,
                            )} (${row.sharePercent}%)',
                      ),
                    ),
                ],
              ],
            ),
          ),
          SizedBox(height: metrics.spacingLg),

          // 5. Account Balances Snapshot
          FinanceSectionBar(
            title: 'Accounts',
            count: activeUserAccounts.length,
            trailing: widget.onOpenAccounts != null
                ? DaywellButton.finance(
                    label: 'Manage',
                    variant: DaywellFinanceButtonVariant.plain,
                    size: DaywellFinanceButtonSize.small,
                    onPressed: widget.onOpenAccounts,
                  )
                : null,
          ),
          SizedBox(height: metrics.spacingSm),
          if (activeUserAccounts.isEmpty)
            DaywellEmptyState.finance(
              icon: DaywellIcons.wallet,
              message: 'No active accounts yet',
              actionLabel:
                  widget.onOpenAccounts != null ? 'Go to Accounts' : null,
              onActionPressed: widget.onOpenAccounts,
              compact: true,
              grouped: true,
            )
          else
            DaywellGroupedSection(
              separatorIndent: DaywellGroupedSection.leadingIconSeparatorIndent(
                context,
              ),
              children: [
                for (final account in activeUserAccounts.take(6))
                  _buildAccountSnapshotRow(
                    context,
                    state: state,
                    account: account,
                    summary: summaryById[account.id],
                  ),
                if (activeUserAccounts.length > 6 &&
                    widget.onOpenAccounts != null)
                  DaywellListRow(
                    leadingIcon: DaywellIcons.wallet,
                    leadingIconColor: semantic.tint,
                    title: 'View All ${activeUserAccounts.length} Accounts',
                    titleStyle: DaywellTypography.subhead(
                      color: semantic.tint,
                    ).copyWith(fontWeight: FontWeight.w600),
                    showChevron: true,
                    onTap: widget.onOpenAccounts,
                  ),
              ],
            ),

          // 6. Legacy Non-ETB Archive (Read-Only, collapsed)
          if (legacyNonEtbAccounts.isNotEmpty || legacyEntriesCount > 0) ...[
            SizedBox(height: metrics.spacingCompact),
            FinanceCollapsibleCard(
              title: 'Legacy Non-ETB Archive (Read-Only)',
              subtitle:
                  '${legacyNonEtbAccounts.length} account(s) · '
                  '$legacyEntriesCount entry(s) excluded from ETB',
              leadingIcon: DaywellIcons.archive,
              leadingIconColor: semantic.labelSecondary,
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
                      valueTone: FinanceAmountTone.muted,
                    ),
                  if (legacyEntriesCount > 0 &&
                      (widget.onOpenLegacyArchive != null ||
                          widget.onOpenTransactions != null)) ...[
                    SizedBox(height: metrics.spacingXs),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: DaywellButton.finance(
                        label: widget.onOpenLegacyArchive != null
                            ? 'Open Legacy Archive'
                            : 'View in Transactions',
                        leadingIcon: DaywellIcons.archive,
                        variant: DaywellFinanceButtonVariant.plain,
                        size: DaywellFinanceButtonSize.small,
                        onPressed: widget.onOpenLegacyArchive ??
                            widget.onOpenTransactions,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          SizedBox(height: metrics.spacingLg),
        ],
      ),
    );
  }

  Widget _buildOwedToYouLink(
    BuildContext context, {
    required int receivablesCents,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final formatted = FinanceUiFormatters.formatEtbCents(receivablesCents);

    return Semantics(
      button: true,
      label: 'Owed to You, open People & Balances',
      child: Material(
        color: semantic.fillTertiary,
        borderRadius: BorderRadius.circular(metrics.smallRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey<String>('finance_overview_owed_to_you_btn'),
          borderRadius: BorderRadius.circular(metrics.smallRadius),
          onTap: widget.onOpenPeopleBalances,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: metrics.spacingSm,
                vertical: metrics.spacingXs,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(
                    child: FinanceStatCell(
                      label: 'Owed to You',
                      value: formatted,
                    ),
                  ),
                  SizedBox(width: metrics.spacingXs),
                  ExcludeSemantics(
                    child: Icon(
                      DaywellIcons.chevronRight,
                      size: DaywellIconSize.xs,
                      color: semantic.tint,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAccountSnapshotRow(
    BuildContext context, {
    required FinanceModuleState state,
    required AccountModel account,
    required AccountReconciliationSummary? summary,
  }) {
    final semantic = context.daywellColors;
    final balanceCents = state.getAccountBalanceCents(account);
    final isLiability = account.type == AccountType.liability;
    final hasDiscrepancy = summary?.isDiscrepancy == true;
    final subTypeLabel =
        FinanceUiFormatters.accountSubTypeLabel(account.subType);

    final String amountText = isLiability
        ? (balanceCents < 0
            ? 'Prepaid ${FinanceUiFormatters.formatEtbCents(-balanceCents)}'
            : 'Owed ${FinanceUiFormatters.formatEtbCents(balanceCents)}')
        : FinanceUiFormatters.formatEtbCents(balanceCents);

    final Color iconColor = isLiability
        ? semantic.error
        : (account.subType.isSavingsVault ? semantic.transfer : semantic.tint);

    final Color valueColor = isLiability && balanceCents > 0
        ? semantic.error
        : semantic.labelPrimary;

    return DaywellListRow(
      leadingIcon: FinanceUiFormatters.accountSubTypeIcon(account.subType),
      leadingIconColor: iconColor,
      title: account.name,
      titleMaxLines: 1,
      subtitle: subTypeLabel,
      trailingValue: amountText,
      trailingValueColor: valueColor,
      statusIndicator: hasDiscrepancy
          ? const DaywellStatusBadge.finance(
              label: 'SMS differs',
              tone: DaywellStatusTone.warning,
              compact: true,
            )
          : null,
      showChevron: widget.onOpenAccounts != null,
      onTap: widget.onOpenAccounts,
      semanticLabel:
          '${account.name}, $subTypeLabel, $amountText'
          '${hasDiscrepancy ? ', SMS differs' : ''}',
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
    final horizonDual = SharedDateFormatter.formatDual(
      state.effectivePlanningPeriodEnd,
      useAmharic: false,
    );

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      builder: (BuildContext sheetCtx) {
        final semantic = sheetCtx.daywellColors;
        final metrics = sheetCtx.daywellMetrics;
        final hairline = sheetCtx.daywellHairline;

        return Padding(
          padding: EdgeInsets.fromLTRB(
            metrics.screenMarginHorizontal,
            metrics.spacingXs,
            metrics.screenMarginHorizontal,
            metrics.spacingMd,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Available to Spend Breakdown',
                    style: DaywellTypography.title3(
                      color: semantic.labelPrimary,
                    ).copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                SizedBox(height: metrics.spacingXxs),
                Text(
                  'Through $horizonDual',
                  style: DaywellTypography.footnote(
                    color: semantic.labelSecondary,
                  ),
                ),
                SizedBox(height: metrics.spacingCompact),
                DaywellGroupedSection(
                  showSeparators: false,
                  cardPadding: EdgeInsets.all(metrics.spacingMd),
                  children: [
                    FinanceMetricRow(
                      label: 'Everyday Cash',
                      value: FinanceUiFormatters.formatEtbCents(
                        b.liquidCashCents,
                      ),
                      valueTone: FinanceAmountTone.income,
                    ),
                    if (b.prepaidCardCreditCents > 0)
                      FinanceMetricRow(
                        label: '+ Prepaid Card Credit',
                        value: FinanceUiFormatters.formatEtbCents(
                          b.prepaidCardCreditCents,
                          includePlusSign: true,
                        ),
                        valueTone: FinanceAmountTone.income,
                      ),
                    FinanceMetricRow(
                      label: '− Short-Term Credit Card Owed',
                      value: FinanceUiFormatters.formatEtbCents(
                        -b.shortTermCreditOwedCents,
                      ),
                      valueTone: FinanceAmountTone.expense,
                    ),
                    FinanceMetricRow(
                      label: '− Due Payables',
                      value: FinanceUiFormatters.formatEtbCents(
                        -b.duePayablesCents,
                      ),
                      valueTone: FinanceAmountTone.expense,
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
                      valueTone: FinanceAmountTone.transfer,
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        vertical: metrics.spacingXs,
                      ),
                      child: Divider(
                        height: hairline,
                        thickness: hairline,
                        color: semantic.separator,
                      ),
                    ),
                    FinanceMetricRow(
                      label: 'Available to Spend',
                      value: FinanceUiFormatters.formatEtbCents(
                        b.availableToSpendCents,
                      ),
                      valueColor: b.availableToSpendCents < 0
                          ? semantic.error
                          : semantic.tint,
                      emphasize: true,
                    ),
                  ],
                ),
                SizedBox(height: metrics.spacingSm),
                Text(
                  'Excluded: Vault Savings '
                  '(${FinanceUiFormatters.formatEtbCents(
                    b.vaultSavingsCents,
                  )}), '
                  'Owed to You '
                  '(${FinanceUiFormatters.formatEtbCents(
                    b.receivablesCents,
                  )}), '
                  'and Expected Income.',
                  style: DaywellTypography.footnote(
                    color: semantic.labelSecondary,
                  ),
                ),
                SizedBox(height: metrics.spacingMd),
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
