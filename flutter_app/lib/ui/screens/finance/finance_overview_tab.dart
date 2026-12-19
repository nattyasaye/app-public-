import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../application/finance/finance_state.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_models.dart';
import '../../../domain/finance/finance_reconciliation.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_composer_sheet.dart';
import 'finance_formatters.dart';
import 'finance_sms_drafts_sheet.dart';

/// Stage 4.2 + Visual Refinement V3.1 Finance Overview Tab adopting the
/// Quiet Ledger — Calm Emerald & Warm Paper direction with V2 Finance-scoped
/// grouped surfaces, consolidated alert disclosure, tonal Quick Actions, and
/// tabular numeric hierarchy.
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

  static ValueKey<String> quickActionKey(String id) =>
      ValueKey<String>('finance_overview_quick_action_$id');

  static const ValueKey<String> moreAlertsButtonKey =
      ValueKey<String>('finance_overview_more_alerts_btn');

  static const ValueKey<String> horizonButtonKey =
      ValueKey<String>('finance_overview_horizon_btn');

  @override
  State<FinanceOverviewTab> createState() => _FinanceOverviewTabState();
}

class _OverviewAlertItem {
  final String id;
  final DaywellStatusTone tone;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onActionPressed;
  final VoidCallback? onDismiss;

  const _OverviewAlertItem({
    required this.id,
    required this.tone,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onActionPressed,
    this.onDismiss,
  });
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

  List<_OverviewAlertItem> _buildAlerts(
    BuildContext context, {
    required FinanceModuleState state,
    required List<AccountReconciliationSummary> discrepancies,
    required String horizonLabel,
  }) {
    final breakdown = state.availableToSpendBreakdown;
    final alerts = <_OverviewAlertItem>[];

    // Ordered by urgency so genuine exceptions always surface first, followed
    // by actionable review notices and dismissible informational records.
    if (state.isShortfall) {
      alerts.add(
        _OverviewAlertItem(
          id: 'shortfall',
          tone: DaywellStatusTone.error,
          title: 'Upcoming Obligations Exceed Cash',
          message: 'Shortfall of '
              '${FinanceUiFormatters.formatEtbCents(
            -breakdown.availableToSpendCents,
          )} '
              'through $horizonLabel.',
          actionLabel: widget.onOpenPlan != null ? 'Review Planning' : null,
          onActionPressed: widget.onOpenPlan,
        ),
      );
    }

    if (state.migrationReport != null && state.migrationReport!.hasErrors) {
      alerts.add(
        _OverviewAlertItem(
          id: 'migration_error',
          tone: DaywellStatusTone.error,
          title: 'Ledger Migration Notices',
          message: state.migrationReport!.summary,
          actionLabel: widget.onOpenReports != null ? 'View Audit' : null,
          onActionPressed: widget.onOpenReports,
        ),
      );
    }

    if (discrepancies.isNotEmpty) {
      alerts.add(
        _OverviewAlertItem(
          id: 'sms_discrepancy',
          tone: DaywellStatusTone.warning,
          title: '${discrepancies.length} account balance(s) differ from '
              'latest SMS',
          message: 'Compare SMS and recorded balances in Accounts.',
          actionLabel: widget.onOpenAccounts != null ? 'Check Accounts' : null,
          onActionPressed: widget.onOpenAccounts,
        ),
      );
    }

    if (state.unverifiedLegacyPaidCount > 0) {
      alerts.add(
        _OverviewAlertItem(
          id: 'legacy_paid_unverified',
          tone: DaywellStatusTone.warning,
          title: 'Legacy Paid Commitments Need Verification',
          message: '${state.unverifiedLegacyPaidCount} migrated item(s) await '
              'payment confirmation.',
          actionLabel: widget.onOpenPlan != null ? 'Verify in Plan' : null,
          onActionPressed: widget.onOpenPlan,
        ),
      );
    }

    if (state.migrationReport != null &&
        !state.migrationReport!.hasErrors &&
        state.migrationReport!.hasWarnings) {
      alerts.add(
        _OverviewAlertItem(
          id: 'migration_warning',
          tone: DaywellStatusTone.warning,
          title: 'Ledger Migration Notices',
          message: state.migrationReport!.summary,
          actionLabel: widget.onOpenReports != null ? 'View Audit' : null,
          onActionPressed: widget.onOpenReports,
        ),
      );
    }

    if (state.pendingSmsDraftCount > 0) {
      alerts.add(
        _OverviewAlertItem(
          id: 'sms_drafts',
          tone: DaywellStatusTone.info,
          title: '${state.pendingSmsDraftCount} SMS draft(s) ready to review',
          message: 'Pending drafts do not affect balances until approved.',
          actionLabel: 'Review in Transactions',
          onActionPressed: widget.onOpenSmsDrafts ??
              () => FinanceSmsDraftsSheet.openReviewScreen(
                    context,
                    controller: widget.controller,
                    startInSingleDraftReview: false,
                  ),
        ),
      );
    }

    if (state.hasLegacyNonEtbRecords && !state.legacyNonEtbNoticeDismissed) {
      alerts.add(
        _OverviewAlertItem(
          id: 'legacy_non_etb',
          tone: DaywellStatusTone.info,
          title: 'Historical Non-ETB Records Preserved',
          message: 'Kept read-only in Legacy Archive and excluded from ETB '
              'totals.',
          onDismiss: widget.controller.dismissLegacyNonEtbNotice,
        ),
      );
    }

    return alerts;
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

    final alerts = _buildAlerts(
      context,
      state: state,
      discrepancies: discrepancies,
      horizonLabel: horizonLabel,
    );

    final Color softSeparator = semantic.separator.withValues(alpha: 0.65);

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
          // 1. Available to Spend Hero Surface (borderless unless in shortfall)
          DaywellCard.finance(
            bordered: state.isShortfall,
            borderColor: state.isShortfall
                ? semantic.error.withValues(alpha: isDark ? 0.50 : 0.35)
                : null,
            padding: EdgeInsets.fromLTRB(
              metrics.spacingMd,
              metrics.spacingMd,
              metrics.spacingMd,
              metrics.spacingCompact,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: metrics.spacingSm,
                  runSpacing: metrics.spacingXxs,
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
                              style: DaywellTypography.footnote(
                                color: semantic.labelSecondary,
                              ).copyWith(fontWeight: FontWeight.w500),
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
                FinanceAmountText(
                  text: FinanceUiFormatters.formatEtbCents(
                    breakdown.availableToSpendCents,
                  ),
                  isHero: true,
                  maxLines: 2,
                  color: breakdown.availableToSpendCents < 0
                      ? semantic.error
                      : semantic.labelPrimary,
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
                SizedBox(height: metrics.spacingXxs),
                _buildHeroMetaRow(
                  context,
                  state: state,
                  horizonLabel: horizonLabel,
                ),
                SizedBox(height: metrics.spacingXs),
                Divider(
                  height: hairline,
                  thickness: hairline,
                  color: softSeparator,
                ),
                SizedBox(height: metrics.spacingCompact),
                _buildHeroStatsStrip(
                  context,
                  state: state,
                  breakdown: breakdown,
                ),
              ],
            ),
          ),

          // 2. Consolidated Status Strip (+ disclosure sheet for extra notices)
          if (alerts.isNotEmpty) ...[
            SizedBox(height: metrics.spacingCompact),
            DaywellStatusBanner.financeCompact(
              tone: alerts.first.tone,
              title: alerts.first.title,
              message: alerts.first.message,
              actionLabel: alerts.first.actionLabel,
              onActionPressed: alerts.first.onActionPressed,
              onDismiss: alerts.first.onDismiss,
            ),
            if (alerts.length > 1) ...[
              SizedBox(height: metrics.spacingXxs),
              _buildMoreAlertsLink(context, alerts.sublist(1)),
            ],
          ],
          SizedBox(height: metrics.spacingLg),

          // 3. Restrained Tonal Quick Actions (single selective emerald primary)
          const FinanceSectionBar(title: 'Quick Actions'),
          SizedBox(height: metrics.spacingSm),
          _buildQuickActionsRow(
            context,
            actions: [
              _QuickActionSpec(
                id: 'expense',
                label: 'Expense',
                icon: DaywellIcons.removeCircle,
                isPrimary: true,
                onTap: () => FinanceComposerSheet.show(
                  context,
                  controller: widget.controller,
                  initialMode: FinanceComposerMode.expense,
                ),
              ),
              _QuickActionSpec(
                id: 'income',
                label: 'Income',
                icon: DaywellIcons.addCircle,
                isTinted: true,
                onTap: () => FinanceComposerSheet.show(
                  context,
                  controller: widget.controller,
                  initialMode: FinanceComposerMode.income,
                ),
              ),
              _QuickActionSpec(
                id: 'transfer',
                label: 'Transfer',
                icon: DaywellIcons.transfer,
                onTap: () => FinanceComposerSheet.show(
                  context,
                  controller: widget.controller,
                  initialMode: FinanceComposerMode.transfer,
                ),
              ),
              _QuickActionSpec(
                id: 'more',
                label: _showMoreQuickActions ? 'Less' : 'More',
                icon: _showMoreQuickActions
                    ? DaywellIcons.expandLess
                    : DaywellIcons.expandMore,
                isTinted: _showMoreQuickActions,
                tooltip: _showMoreQuickActions
                    ? 'Show fewer quick actions'
                    : 'Show more quick actions',
                onTap: () => setState(
                  () => _showMoreQuickActions = !_showMoreQuickActions,
                ),
              ),
            ],
          ),
          if (_showMoreQuickActions) ...[
            SizedBox(height: metrics.spacingSm),
            _buildQuickActionsRow(
              context,
              actions: [
                _QuickActionSpec(
                  id: 'split',
                  label: 'Split Expense',
                  icon: DaywellIcons.split,
                  onTap: () => FinanceComposerSheet.show(
                    context,
                    controller: widget.controller,
                    initialMode: FinanceComposerMode.split,
                  ),
                ),
                _QuickActionSpec(
                  id: 'lend',
                  label: 'Lend',
                  icon: DaywellIcons.arrowUp,
                  onTap: () => FinanceComposerSheet.show(
                    context,
                    controller: widget.controller,
                    initialMode: FinanceComposerMode.lend,
                  ),
                ),
                _QuickActionSpec(
                  id: 'borrow',
                  label: 'Borrow',
                  icon: DaywellIcons.arrowDown,
                  onTap: () => FinanceComposerSheet.show(
                    context,
                    controller: widget.controller,
                    initialMode: FinanceComposerMode.borrow,
                  ),
                ),
                _QuickActionSpec(
                  id: 'sms_drafts',
                  label: state.pendingSmsDraftCount > 0
                      ? 'Needs Review (${state.pendingSmsDraftCount})'
                      : 'SMS Import',
                  icon: DaywellIcons.sms,
                  isTinted: state.pendingSmsDraftCount > 0,
                  onTap: widget.onOpenSmsDrafts ??
                      () => FinanceSmsDraftsSheet.openReviewScreen(
                            context,
                            controller: widget.controller,
                            startInSingleDraftReview: false,
                          ),
                ),
              ],
            ),
          ],
          SizedBox(height: metrics.spacingLg),

          // 4. This Month Summary (borderless grouped surface)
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
          DaywellCard.finance(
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
                    color: softSeparator,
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
                    color: softSeparator,
                  ),
                  SizedBox(height: metrics.spacingCompact),
                  Text(
                    'Top Spending',
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ).copyWith(fontWeight: FontWeight.w500),
                  ),
                  SizedBox(height: metrics.spacingSm),
                  for (final row in monthCategories.rows.take(3))
                    Padding(
                      padding: EdgeInsets.only(bottom: metrics.spacingSm),
                      child: DaywellProgressBar.finance(
                        value: row.exactShareRatio.clamp(0.0, 1.0),
                        label: row.categoryName,
                        valueText: '${FinanceUiFormatters.formatEtbCents(
                          row.rollupCents,
                        )} (${row.sharePercent}%)',
                      ),
                    ),
                ],
              ],
            ),
          ),
          SizedBox(height: metrics.spacingLg),

          // 5. Account Balances Snapshot (borderless grouped list)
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
            DaywellGroupedSection.finance(
              separatorIndent: DaywellGroupedSection.leadingIconSeparatorIndent(
                context,
                leadingWidth: 32.0,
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
                    leading: _buildAccountIconCircle(
                      context,
                      icon: DaywellIcons.wallet,
                      color: semantic.tint,
                    ),
                    title: 'View All ${activeUserAccounts.length} Accounts',
                    titleStyle: DaywellTypography.subhead(
                      color: semantic.tint,
                    ).copyWith(fontWeight: FontWeight.w500),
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

  Widget _buildHeroMetaRow(
    BuildContext context, {
    required FinanceModuleState state,
    required String horizonLabel,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;

    final Widget horizonLink = Semantics(
      button: true,
      label: 'Through $horizonLabel, change planning horizon',
      child: Tooltip(
        message: 'Change planning horizon',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: FinanceOverviewTab.horizonButtonKey,
            borderRadius: BorderRadius.circular(metrics.smallRadius),
            onTap: () => _pickHorizonDate(context, state),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
              child: Padding(
                padding: EdgeInsets.only(right: metrics.spacingXs),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        DaywellIcons.scheduleEvent,
                        size: DaywellIconSize.xs,
                        color: semantic.labelSecondary,
                      ),
                    ),
                    SizedBox(width: metrics.spacingXs),
                    Flexible(
                      child: Text(
                        'Through $horizonLabel',
                        style: DaywellTypography.footnote(
                          color: semantic.labelSecondary,
                        ).copyWith(fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return Wrap(
      spacing: metrics.spacingXs,
      runSpacing: 0,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        horizonLink,
        DaywellButton.finance(
          label: 'Breakdown',
          trailingIcon: DaywellIcons.chevronRight,
          variant: DaywellFinanceButtonVariant.plain,
          size: DaywellFinanceButtonSize.small,
          onPressed: () => _showBreakdownSheet(context, state),
        ),
        if (state.planningPeriodEnd != null)
          DaywellButton.finance(
            label: 'Reset Month',
            variant: DaywellFinanceButtonVariant.plain,
            size: DaywellFinanceButtonSize.small,
            onPressed: () => widget.controller.setPlanningPeriodEnd(null),
          ),
      ],
    );
  }

  Widget _buildHeroStatsStrip(
    BuildContext context, {
    required FinanceModuleState state,
    required AvailableToSpendBreakdown breakdown,
  }) {
    final metrics = context.daywellMetrics;
    final double textScale = MediaQuery.textScalerOf(context).scale(1.0);

    final Widget netWorthCell = _buildQuietStatItem(
      context,
      label: 'Net Worth',
      value: FinanceUiFormatters.formatEtbCents(
        state.netFinancialPositionCents,
      ),
    );
    final Widget vaultCell = _buildQuietStatItem(
      context,
      label: 'Vault Savings',
      value: FinanceUiFormatters.formatEtbCents(
        breakdown.vaultSavingsCents,
      ),
    );
    final Widget owedCell = widget.onOpenPeopleBalances != null
        ? _buildOwedToYouLink(
            context,
            receivablesCents: breakdown.receivablesCents,
          )
        : _buildQuietStatItem(
            context,
            label: 'Owed to You',
            value: FinanceUiFormatters.formatEtbCents(
              breakdown.receivablesCents,
            ),
          );

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool stackOrWrap =
            constraints.maxWidth < 312.0 || textScale >= 1.35;

        if (stackOrWrap) {
          return Wrap(
            spacing: metrics.spacingLg,
            runSpacing: metrics.spacingSm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              netWorthCell,
              vaultCell,
              owedCell,
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: netWorthCell),
            SizedBox(width: metrics.spacingSm),
            Expanded(child: vaultCell),
            SizedBox(width: metrics.spacingSm),
            Expanded(child: owedCell),
          ],
        );
      },
    );
  }

  Widget _buildQuietStatItem(
    BuildContext context, {
    required String label,
    required String value,
    bool showTrailingChevron = false,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DaywellTypography.caption1(
                  color: semantic.labelSecondary,
                ),
              ),
            ),
            if (showTrailingChevron) ...[
              SizedBox(width: metrics.spacingXxs),
              ExcludeSemantics(
                child: Icon(
                  DaywellIcons.chevronRight,
                  size: DaywellIconSize.xs,
                  color: semantic.tint,
                ),
              ),
            ],
          ],
        ),
        SizedBox(height: metrics.spacingXxs),
        Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: DaywellTypography.withTabularFigures(
            DaywellTypography.footnote(color: semantic.labelPrimary),
          ).copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  Widget _buildOwedToYouLink(
    BuildContext context, {
    required int receivablesCents,
  }) {
    final metrics = context.daywellMetrics;
    final formatted = FinanceUiFormatters.formatEtbCents(receivablesCents);

    return Semantics(
      button: true,
      label: 'Owed to You, open People & Balances',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const ValueKey<String>('finance_overview_owed_to_you_btn'),
          borderRadius: BorderRadius.circular(metrics.smallRadius),
          onTap: widget.onOpenPeopleBalances,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: 1.0,
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: metrics.spacingXs),
                child: _buildQuietStatItem(
                  context,
                  label: 'Owed to You',
                  value: formatted,
                  showTrailingChevron: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMoreAlertsLink(
    BuildContext context,
    List<_OverviewAlertItem> remainingAlerts,
  ) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final int errorCount =
        remainingAlerts.where((a) => a.tone == DaywellStatusTone.error).length;
    final int warningCount = remainingAlerts
        .where((a) => a.tone == DaywellStatusTone.warning)
        .length;
    final int attentionCount = errorCount + warningCount;
    final bool hasUrgent = errorCount > 0;
    final bool hasWarning = warningCount > 0;

    final String label = attentionCount > 0
        ? '${remainingAlerts.length} more '
            '${remainingAlerts.length == 1 ? 'alert' : 'alerts'} '
            '· $attentionCount need attention'
        : '${remainingAlerts.length} more '
            '${remainingAlerts.length == 1 ? 'notice' : 'notices'}';

    final Color indicatorColor = hasUrgent
        ? semantic.error
        : (hasWarning ? semantic.warning : semantic.labelTertiary);

    return Semantics(
      button: true,
      label: '$label. View all notices',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: FinanceOverviewTab.moreAlertsButtonKey,
          borderRadius: BorderRadius.circular(metrics.smallRadius),
          onTap: () => _showAlertsSheet(context),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: metrics.spacingCompact,
                vertical: metrics.spacingXs,
              ),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: Container(
                      width: 6.0,
                      height: 6.0,
                      decoration: BoxDecoration(
                        color: indicatorColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  SizedBox(width: metrics.spacingSm),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: DaywellTypography.footnote(
                        color: attentionCount > 0
                            ? semantic.labelPrimary
                            : semantic.labelSecondary,
                      ).copyWith(fontWeight: FontWeight.w500),
                    ),
                  ),
                  SizedBox(width: metrics.spacingSm),
                  Text(
                    'View all',
                    style: DaywellTypography.footnote(
                      color: semantic.tint,
                    ).copyWith(fontWeight: FontWeight.w500),
                  ),
                  SizedBox(width: metrics.spacingXxs),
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

  Widget _buildQuickActionsRow(
    BuildContext context, {
    required List<_QuickActionSpec> actions,
  }) {
    final metrics = context.daywellMetrics;
    final double textScale = MediaQuery.textScalerOf(context).scale(1.0);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool useWrap = constraints.maxWidth < 280.0 || textScale >= 1.5;

        if (useWrap) {
          return Wrap(
            spacing: metrics.spacingSm,
            runSpacing: metrics.spacingSm,
            alignment: WrapAlignment.spaceEvenly,
            children: [
              for (final action in actions)
                SizedBox(
                  width: ((constraints.maxWidth - metrics.spacingSm) / 2)
                      .clamp(84.0, 160.0),
                  child: _buildQuickActionTile(context, action),
                ),
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < actions.length; i++) ...[
              if (i > 0) SizedBox(width: metrics.spacingXs),
              Expanded(child: _buildQuickActionTile(context, actions[i])),
            ],
          ],
        );
      },
    );
  }

  Widget _buildQuickActionTile(
    BuildContext context,
    _QuickActionSpec action,
  ) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final Color circleBackground;
    final Color iconColor;
    if (action.isPrimary) {
      circleBackground = semantic.tint;
      iconColor = colorScheme.onPrimary;
    } else if (action.isTinted) {
      circleBackground = colorScheme.primaryContainer;
      iconColor = semantic.tint;
    } else {
      circleBackground =
          isDark ? semantic.fillSecondary : semantic.groupedSecondaryBackground;
      iconColor = semantic.labelPrimary;
    }

    Widget tile = Semantics(
      button: true,
      label: action.tooltip ?? action.label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: FinanceOverviewTab.quickActionKey(action.id),
          borderRadius: BorderRadius.circular(metrics.cardRadius),
          onTap: action.onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: metrics.minTouchTarget,
              minHeight: metrics.minTouchTarget,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: metrics.spacingXxs,
                vertical: metrics.spacingXs,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 44.0,
                    height: 44.0,
                    decoration: BoxDecoration(
                      color: circleBackground,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      action.icon,
                      size: DaywellIconSize.md,
                      color: iconColor,
                    ),
                  ),
                  SizedBox(height: metrics.spacingXs),
                  Text(
                    action.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: DaywellTypography.caption1(
                      color: action.isPrimary
                          ? semantic.labelPrimary
                          : semantic.labelSecondary,
                    ).copyWith(
                      fontWeight:
                          action.isPrimary ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (action.tooltip != null && action.tooltip!.isNotEmpty) {
      tile = Tooltip(message: action.tooltip!, child: tile);
    }

    return tile;
  }

  Widget _buildAccountIconCircle(
    BuildContext context, {
    required IconData icon,
    required Color color,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: 32.0,
      height: 32.0,
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.18 : 0.10),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Icon(
        icon,
        size: DaywellIconSize.compact,
        color: color,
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
    final metrics = context.daywellMetrics;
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
      leading: _buildAccountIconCircle(
        context,
        icon: FinanceUiFormatters.accountSubTypeIcon(account.subType),
        color: iconColor,
      ),
      title: account.name,
      titleMaxLines: 1,
      titleStyle: DaywellTypography.subhead(
        color: semantic.labelPrimary,
      ).copyWith(fontWeight: FontWeight.w500),
      subtitle: hasDiscrepancy ? null : subTypeLabel,
      subtitleWidget: hasDiscrepancy
          ? Wrap(
              spacing: metrics.spacingXs,
              runSpacing: metrics.spacingXxs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  subTypeLabel,
                  style: DaywellTypography.footnote(
                    color: semantic.labelSecondary,
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: Container(
                        width: 6.0,
                        height: 6.0,
                        decoration: BoxDecoration(
                          color: semantic.warning,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    SizedBox(width: metrics.spacingXxs),
                    Flexible(
                      child: Text(
                        'SMS differs',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: DaywellTypography.caption1(
                          color: semantic.onWarningContainer,
                        ).copyWith(fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
              ],
            )
          : null,
      trailingValue: amountText,
      trailingValueColor: valueColor,
      trailingValueStyle: DaywellTypography.subhead(
        color: valueColor,
      ).copyWith(fontWeight: FontWeight.w600),
      showChevron: widget.onOpenAccounts != null,
      onTap: widget.onOpenAccounts,
      semanticLabel: '${account.name}, $subTypeLabel, $amountText'
          '${hasDiscrepancy ? ', SMS differs' : ''}',
    );
  }

  Future<void> _showAlertsSheet(BuildContext context) async {
    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      builder: (BuildContext sheetCtx) {
        return ListenableBuilder(
          listenable: widget.controller,
          builder: (BuildContext ctx, _) {
            final semantic = ctx.daywellColors;
            final metrics = ctx.daywellMetrics;
            final state = widget.controller.state;
            final summaries = FinanceReconciliationHelper.buildAccountSummaries(
              accounts: state.accounts,
              entries: state.journalEntries,
              postings: state.postings,
              smsDrafts: state.smsDrafts,
            );
            final discrepancies =
                summaries.where((s) => s.isDiscrepancy).toList(growable: false);
            final horizonLabel = SharedDateFormatter.formatGregorianShort(
              state.effectivePlanningPeriodEnd,
            );
            final alerts = _buildAlerts(
              context,
              state: state,
              discrepancies: discrepancies,
              horizonLabel: horizonLabel,
            );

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
                        'Attention & Notices',
                        style: DaywellTypography.title3(
                          color: semantic.labelPrimary,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    SizedBox(height: metrics.spacingCompact),
                    if (alerts.isEmpty)
                      const DaywellEmptyState.finance(
                        icon: DaywellIcons.checkCircleOutline,
                        message: 'No active notices',
                        compact: true,
                        grouped: true,
                      )
                    else
                      for (var i = 0; i < alerts.length; i++) ...[
                        if (i > 0) SizedBox(height: metrics.spacingSm),
                        DaywellStatusBanner.finance(
                          tone: alerts[i].tone,
                          title: alerts[i].title,
                          message: alerts[i].message,
                          actionLabel: alerts[i].actionLabel,
                          onActionPressed: alerts[i].onActionPressed != null
                              ? () {
                                  final action = alerts[i].onActionPressed!;
                                  Navigator.of(sheetCtx).pop();
                                  action();
                                }
                              : null,
                          onDismiss: alerts[i].onDismiss,
                        ),
                      ],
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
      },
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
                    ).copyWith(fontWeight: FontWeight.w600),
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
                DaywellGroupedSection.finance(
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
                      valueColor: semantic.onWarningContainer,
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
                        color: semantic.separator.withValues(alpha: 0.65),
                      ),
                    ),
                    FinanceMetricRow(
                      label: 'Available to Spend',
                      value: FinanceUiFormatters.formatEtbCents(
                        b.availableToSpendCents,
                      ),
                      valueColor: b.availableToSpendCents < 0
                          ? semantic.error
                          : semantic.labelPrimary,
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

class _QuickActionSpec {
  final String id;
  final String label;
  final IconData icon;
  final bool isPrimary;
  final bool isTinted;
  final String? tooltip;
  final VoidCallback onTap;

  const _QuickActionSpec({
    required this.id,
    required this.label,
    required this.icon,
    this.isPrimary = false,
    this.isTinted = false,
    this.tooltip,
    required this.onTap,
  });
}
