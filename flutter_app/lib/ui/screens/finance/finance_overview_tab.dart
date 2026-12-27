import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../application/finance/finance_overview_snapshot.dart';
import '../../../application/finance/finance_state.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_models.dart';
import '../../../domain/finance/finance_reconciliation.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../widgets/finance/finance_modal_theme.dart';
import '../../widgets/finance/finance_overview_calendar_sheet.dart';
import '../../widgets/finance/finance_overview_insight_sheets.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/finance/finance_transaction_detail_sheet.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_formatters.dart';
import 'finance_sms_drafts_sheet.dart';

/// Visual Finance Overview Snapshot: Available to Spend hero, Income vs.
/// Expenses comparison, category spending breakdown, 7-day real cashflow trend,
/// and recent activity. Accounts live in Accounts; recording actions live in
/// Transactions.
class FinanceOverviewTab extends StatefulWidget {
  final FinanceController controller;
  final VoidCallback? onOpenTransactions;
  final VoidCallback? onOpenPlan;
  final VoidCallback? onOpenBillsCommitments;
  final VoidCallback? onOpenSavingsGoals;
  final VoidCallback? onOpenReports;
  final VoidCallback? onOpenAccounts;
  final void Function({String? accountId})? onOpenAccount;
  final VoidCallback? onOpenMoreTab;
  final VoidCallback? onOpenSmsDrafts;
  final VoidCallback? onOpenLegacyArchive;
  final VoidCallback? onOpenPeopleBalances;
  final void Function({String? partyId, String? debtId})?
      onOpenPeopleBalancesFocus;
  final bool listenToController;

  const FinanceOverviewTab({
    super.key,
    required this.controller,
    this.onOpenTransactions,
    this.onOpenPlan,
    this.onOpenBillsCommitments,
    this.onOpenSavingsGoals,
    this.onOpenReports,
    this.onOpenAccounts,
    this.onOpenAccount,
    this.onOpenMoreTab,
    this.onOpenSmsDrafts,
    this.onOpenLegacyArchive,
    this.onOpenPeopleBalances,
    this.onOpenPeopleBalancesFocus,
    this.listenToController = true,
  });

  static const ValueKey<String> heroCardKey =
      ValueKey<String>('finance_overview_hero_card');

  static const ValueKey<String> dailyPaceKey =
      ValueKey<String>('finance_overview_daily_pace');

  static const ValueKey<String> breakdownButtonKey =
      ValueKey<String>('finance_overview_breakdown_btn');

  static const ValueKey<String> statStripKey =
      ValueKey<String>('finance_overview_stat_strip');

  static const ValueKey<String> netWorthTileKey =
      ValueKey<String>('finance_overview_net_worth_tile');

  static const ValueKey<String> vaultSavingsTileKey =
      ValueKey<String>('finance_overview_vault_savings_tile');

  static const ValueKey<String> owedToYouTileKey =
      ValueKey<String>('finance_overview_owed_to_you_btn');

  static const ValueKey<String> youOweTileKey =
      ValueKey<String>('finance_overview_you_owe_tile');

  static const ValueKey<String> moreAlertsButtonKey =
      ValueKey<String>('finance_overview_more_alerts_btn');

  static const ValueKey<String> pendingSmsChipKey =
      ValueKey<String>('finance_overview_pending_sms_chip');

  static const ValueKey<String> pendingSmsChipDismissKey =
      ValueKey<String>('finance_overview_pending_sms_chip_dismiss');

  static const ValueKey<String> upcomingSectionKey =
      ValueKey<String>('finance_overview_upcoming_section');

  static const ValueKey<String> seePlanButtonKey =
      ValueKey<String>('finance_overview_see_plan_btn');

  static ValueKey<String> upcomingItemKey(String id) =>
      ValueKey<String>('finance_overview_upcoming_item_$id');

  static const ValueKey<String> horizonButtonKey =
      ValueKey<String>('finance_overview_horizon_btn');

  static const ValueKey<String> horizonExpiredNoticeKey =
      ValueKey<String>('finance_overview_horizon_expired');

  static const ValueKey<String> calendarExplorerButtonKey =
      ValueKey<String>('finance_overview_calendar_explorer_btn');

  static const ValueKey<String> periodSwitcherKey =
      ValueKey<String>('finance_overview_period_switcher');

  static const ValueKey<String> cashFlowCardKey =
      ValueKey<String>('finance_overview_cashflow_card');

  static const ValueKey<String> cashFlowIncomeRowKey =
      ValueKey<String>('finance_overview_cashflow_income_row');

  static const ValueKey<String> cashFlowExpensesRowKey =
      ValueKey<String>('finance_overview_cashflow_expenses_row');

  static const ValueKey<String> spendingBreakdownSectionKey =
      ValueKey<String>('finance_overview_spending_breakdown');

  static const ValueKey<String> spendingBreakdownCardKey =
      ValueKey<String>('finance_overview_spending_card');

  static const ValueKey<String> spendingBudgetBarKey =
      ValueKey<String>('finance_overview_spending_budget_bar');

  static ValueKey<String> spendingCategoryRowKey(String id) =>
      ValueKey<String>('finance_overview_spending_cat_$id');

  static const ValueKey<String> trendChartCardKey =
      ValueKey<String>('finance_overview_trend_chart');

  static ValueKey<String> trendBucketKey(int index) =>
      ValueKey<String>('finance_overview_trend_bucket_$index');

  static const ValueKey<String> accountsSnapshotSectionKey =
      ValueKey<String>('finance_overview_accounts_snapshot');

  static const ValueKey<String> accountsSeeAllButtonKey =
      ValueKey<String>('finance_overview_accounts_see_all_btn');

  static ValueKey<String> accountSnapshotTileKey(String accountId) =>
      ValueKey<String>('finance_overview_account_tile_$accountId');

  static const ValueKey<String> recentActivitySectionKey =
      ValueKey<String>('finance_overview_recent_activity');

  static const ValueKey<String> recentActivitySeeAllButtonKey =
      ValueKey<String>('finance_overview_recent_activity_see_all_btn');

  static ValueKey<String> recentActivityRowKey(String entryId) =>
      ValueKey<String>('finance_overview_recent_tx_$entryId');

  /// Computes integer-safe daily spending pace in ETB cents across
  /// `[today, horizonEnd]` inclusive. Returns `null` when in shortfall/zero,
  /// when the horizon is in the past, or when the rounded-down pace is `< 1`
  /// cent/day.
  static ({int centsPerDay, int remainingDays})? computeDailyPace({
    required int availableToSpendCents,
    required CalendarDate today,
    required CalendarDate horizonEnd,
  }) {
    if (availableToSpendCents <= 0) return null;
    final remainingDays = horizonEnd.differenceInDays(today) + 1;
    if (remainingDays <= 0) return null;
    final centsPerDay = availableToSpendCents ~/ remainingDays;
    if (centsPerDay <= 0) return null;
    return (centsPerDay: centsPerDay, remainingDays: remainingDays);
  }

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
  bool _showLegacyArchive = false;
  String? _dismissedSmsChipSignature;

  Widget _buildScopedContent(BuildContext context) {
    if (DaywellFinanceTheme.isActive(context)) {
      return _buildContent(context);
    }
    return FinanceThemeScope(
      child: Builder(builder: _buildContent),
    );
  }

  void _openAccount({String? accountId}) {
    if (widget.onOpenAccount != null) {
      widget.onOpenAccount!(accountId: accountId);
    } else {
      widget.onOpenAccounts?.call();
    }
  }

  VoidCallback? get _openSavingsGoalsCallback =>
      widget.onOpenSavingsGoals ?? widget.onOpenPlan;

  VoidCallback? get _openBillsCommitmentsCallback =>
      widget.onOpenBillsCommitments ?? widget.onOpenPlan;

  void _openSmsDrafts(BuildContext context) {
    if (widget.onOpenSmsDrafts != null) {
      widget.onOpenSmsDrafts!();
      return;
    }
    unawaited(
      FinanceSmsDraftsSheet.openReviewScreen(
        context,
        controller: widget.controller,
        startInSingleDraftReview: false,
      ),
    );
  }

  void Function({String? partyId, String? debtId})? get _openPeopleCallback {
    if (widget.onOpenPeopleBalancesFocus != null) {
      return widget.onOpenPeopleBalancesFocus;
    }
    if (widget.onOpenPeopleBalances != null) {
      return ({String? partyId, String? debtId}) =>
          widget.onOpenPeopleBalances!();
    }
    return null;
  }

  ({String? partyId, String? debtId}) _resolveObligationFocus(
    FinanceModuleState state, {
    required DebtType debtType,
  }) {
    final summary = state.peopleBalancesSummary;
    final matchingParties = <PersonBalanceSummary>[];
    final matchingPartyDebts = <DebtTimelineItem>[];
    for (final person in summary.people) {
      final debtsForType = person.activeEtbDebts
          .where(
            (item) =>
                item.debt.debtType == debtType &&
                item.debt.status == DebtStatus.active,
          )
          .toList(growable: false);
      if (debtsForType.isNotEmpty) {
        matchingParties.add(person);
        matchingPartyDebts.addAll(debtsForType);
      }
    }
    final matchingUnassigned = summary.unassignedEtbRecords
        .where(
          (item) =>
              item.debt.debtType == debtType &&
              item.debt.status == DebtStatus.active,
        )
        .toList(growable: false);

    if (matchingParties.length == 1 && matchingUnassigned.isEmpty) {
      return (
        partyId: matchingParties.first.party.id,
        debtId: matchingPartyDebts.length == 1
            ? matchingPartyDebts.first.debt.id
            : null,
      );
    }
    if (matchingParties.isEmpty && matchingUnassigned.length == 1) {
      return (partyId: null, debtId: matchingUnassigned.first.debt.id);
    }
    return (partyId: null, debtId: null);
  }

  Future<void> _copyStatAmount(
    BuildContext context, {
    required String label,
    required String formattedAmount,
  }) async {
    unawaited(HapticFeedback.selectionClick());
    await Clipboard.setData(ClipboardData(text: formattedAmount));
    if (!context.mounted) return;
    showFinanceSnackBar(
      context,
      message: 'Copied $label: $formattedAmount',
      clearCurrent: true,
    );
  }

  Future<void> _resetPlanningHorizon(
    BuildContext context,
    FinanceModuleState state,
  ) async {
    if (state.planningPeriodEnd == null) {
      showFinanceSnackBar(
        context,
        message: 'Already using month-end horizon.',
        clearCurrent: true,
      );
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    await widget.controller.setPlanningPeriodEnd(null);
    if (!context.mounted) return;
    showFinanceSnackBar(
      context,
      message: 'Planning horizon reset to end of month.',
      clearCurrent: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.listenToController) {
      return _buildScopedContent(context);
    }
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, _) => _buildScopedContent(context),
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
          actionLabel:
              (widget.onOpenAccount != null || widget.onOpenAccounts != null)
                  ? 'Check Accounts'
                  : null,
          onActionPressed:
              (widget.onOpenAccount != null || widget.onOpenAccounts != null)
                  ? () => _openAccount(
                        accountId: discrepancies.length == 1
                            ? discrepancies.first.account.id
                            : null,
                      )
                  : null,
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
          actionLabel: 'Open SMS Inbox',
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
    final legacyNonEtbAccounts = state.legacyNonEtbAccounts;
    final legacyEntriesCount = state.legacyNonEtbEntryCount;

    final selectedPeriodMode =
        normalizeOverviewPeriodMode(state.overviewPeriodMode);
    final snapshot = widget.controller.overviewCache.overviewSnapshot(
      state,
      periodMode: selectedPeriodMode,
    );
    final discrepancies = snapshot.reconciliation.discrepancies;
    final today = snapshot.today;
    final periodSnapshot = snapshot.monthSnapshot;
    final activePeriod = periodSnapshot.period;
    final periodReport = periodSnapshot.comparison;
    final periodCategories = periodSnapshot.categorySpend;
    final budgetSummary = widget.controller.overviewCache.monthlyBudgetSummary(
      state,
      periodSnapshot: periodSnapshot,
      today: today,
    );
    final trendBuckets = periodSnapshot.buckets;
    final hasTrendActivity = trendBuckets.any((b) => b.hasActivity);
    final accountsSnapshot =
        widget.controller.overviewCache.accountsSnapshot(state);
    final visibleAccounts = accountsSnapshot.etbAccounts;
    final visibleRecentActivity = snapshot.recentActivity;
    final todayEntryCount = snapshot.todayEntryCount;
    final spendingDisplayRows = buildOverviewSpendingDisplayRows(
      report: periodCategories,
      maxTopCategories: 4,
    );
    final openPeople = _openPeopleCallback;

    final horizonLabel = SharedDateFormatter.formatGregorianShort(
      state.effectivePlanningPeriodEnd,
    );
    final bool isHorizonExpired = state.planningPeriodEnd != null &&
        state.effectivePlanningPeriodEnd.isBefore(today);
    final dailyPace = FinanceOverviewTab.computeDailyPace(
      availableToSpendCents: breakdown.availableToSpendCents,
      today: today,
      horizonEnd: state.effectivePlanningPeriodEnd,
    );
    final payablesCents = state.totalPayablesCents;

    final alerts = _buildAlerts(
      context,
      state: state,
      discrepancies: discrepancies,
      horizonLabel: horizonLabel,
    );
    final upcoming = widget.controller.overviewCache.upcomingObligations(
      state,
      today: today,
    );
    final bool smsDraftsMaskedByTopAlert = alerts.isNotEmpty &&
        alerts.first.id != 'sms_drafts' &&
        state.pendingSmsDraftCount > 0;
    final String? smsChipSignature = smsDraftsMaskedByTopAlert
        ? '${alerts.first.id}:${state.pendingSmsDraftCount}'
        : null;
    final bool showMaskedSmsChip = smsDraftsMaskedByTopAlert &&
        smsChipSignature != _dismissedSmsChipSignature;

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
            padding: EdgeInsets.zero,
            child: Semantics(
              container: true,
              customSemanticsActions: state.planningPeriodEnd != null
                  ? <CustomSemanticsAction, VoidCallback>{
                      const CustomSemanticsAction(
                        label: 'Reset planning horizon',
                      ): () => unawaited(_resetPlanningHorizon(context, state)),
                    }
                  : null,
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(metrics.cardRadius),
                child: InkWell(
                  key: FinanceOverviewTab.heroCardKey,
                  borderRadius: BorderRadius.circular(metrics.cardRadius),
                  onTap: () => unawaited(_showBreakdownSheet(context, state)),
                  onLongPress: () =>
                      unawaited(_resetPlanningHorizon(context, state)),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      metrics.spacingMd,
                      metrics.spacingMd,
                      metrics.spacingMd,
                      metrics.spacingSm,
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
                                      'Everyday cash minus upcoming bills, '
                                      'payables, and savings reserves due '
                                      'through your selected horizon. Savings '
                                      'vaults, receivables, and expected '
                                      'income are excluded until received.',
                                ),
                              ],
                            ),
                            if (state.isShortfall || isHorizonExpired)
                              Wrap(
                                spacing: metrics.spacingXs,
                                runSpacing: metrics.spacingXxs,
                                children: [
                                  if (state.isShortfall)
                                    const DaywellStatusBadge.finance(
                                      label: 'Shortfall',
                                      tone: DaywellStatusTone.error,
                                      compact: true,
                                    ),
                                  if (isHorizonExpired)
                                    const DaywellStatusBadge.finance(
                                      key: FinanceOverviewTab
                                          .horizonExpiredNoticeKey,
                                      label: 'Horizon passed',
                                      tone: DaywellStatusTone.warning,
                                      compact: true,
                                    ),
                                ],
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
                        if (dailyPace != null) ...[
                          SizedBox(height: metrics.spacingXxs),
                          Text(
                            '~${FinanceUiFormatters.formatEtbCents(
                              dailyPace.centsPerDay,
                            )}/day · ${dailyPace.remainingDays} '
                            '${dailyPace.remainingDays == 1 ? 'day' : 'days'} '
                            'left',
                            key: FinanceOverviewTab.dailyPaceKey,
                            style: DaywellTypography.withTabularFigures(
                              DaywellTypography.footnote(
                                color: semantic.labelSecondary,
                              ),
                            ).copyWith(fontWeight: FontWeight.w500),
                          ),
                        ],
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
                        if (isHorizonExpired) ...[
                          SizedBox(height: metrics.spacingXxs),
                          Text(
                            'Obligations after $horizonLabel are excluded '
                            'until reset.',
                            style: DaywellTypography.caption1(
                              color: semantic.labelSecondary,
                            ),
                          ),
                        ],
                        SizedBox(height: metrics.spacingXxs),
                        _buildHeroMetaRow(
                          context,
                          state: state,
                          horizonLabel: horizonLabel,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // 1b. Compact Interactive 2×2 Financial Stat Strip
          SizedBox(height: metrics.spacingSm),
          _buildFinancialStatStrip(
            context,
            state: state,
            breakdown: breakdown,
            payablesCents: payablesCents,
            hairline: hairline,
            softSeparator: softSeparator,
          ),

          // 2. Consolidated Status Strip (+ masked SMS chip & disclosure sheet)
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
            if (showMaskedSmsChip) ...[
              SizedBox(height: metrics.spacingXs),
              _buildMaskedPendingSmsChip(
                context,
                count: state.pendingSmsDraftCount,
                signature: smsChipSignature!,
              ),
            ],
            if (alerts.length > 1) ...[
              SizedBox(height: metrics.spacingXxs),
              _buildMoreAlertsLink(context, alerts.sublist(1)),
            ],
          ],

          // 2a. Upcoming & Due Soon (collapses completely when empty)
          if (upcoming.items.isNotEmpty) ...[
            SizedBox(height: metrics.spacingCompact),
            _buildUpcomingSection(
              context,
              summary: upcoming,
              today: today,
            ),
          ],
          SizedBox(height: metrics.spacingCompact),

          // 2b. Compact Calendar Activity Explorer entry point
          DaywellGroupedSection.finance(
            children: [
              DaywellListRow(
                key: FinanceOverviewTab.calendarExplorerButtonKey,
                leading: Container(
                  width: 32.0,
                  height: 32.0,
                  decoration: BoxDecoration(
                    color: semantic.tint.withValues(
                      alpha: isDark ? 0.18 : 0.10,
                    ),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    DaywellIcons.calendarMonth,
                    size: DaywellIconSize.compact,
                    color: semantic.tint,
                  ),
                ),
                title: 'Activity by Date',
                titleMaxLines: 1,
                subtitle: todayEntryCount == 0
                    ? 'Browse daily transactions across accounts'
                    : '$todayEntryCount '
                        '${todayEntryCount == 1 ? 'entry' : 'entries'} today',
                showChevron: true,
                semanticLabel: todayEntryCount == 0
                    ? 'Activity by Date, browse daily transactions'
                    : 'Activity by Date, $todayEntryCount '
                        '${todayEntryCount == 1 ? 'entry' : 'entries'} today',
                onTap: () => unawaited(
                  FinanceOverviewCalendarSheet.show(
                    context,
                    controller: widget.controller,
                    initialDate: today,
                    onOpenSmsDrafts: widget.onOpenSmsDrafts,
                    onOpenPeopleBalances: openPeople,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: metrics.spacingLg),

          // 3. Unified Period Switcher controlling Cash Flow & Spending
          DaywellSegmentedControl<ReportPeriodMode>.finance(
            key: FinanceOverviewTab.periodSwitcherKey,
            options: overviewPeriodSegmentOptions,
            selectedValue: selectedPeriodMode,
            semanticLabel: 'Overview summary period',
            onChanged: (mode) => unawaited(
              widget.controller.setOverviewPeriodMode(mode),
            ),
          ),
          SizedBox(height: metrics.spacingMd),

          // 4. Period-synced Income vs. Expenses summary (interactive)
          FinanceSectionBar(
            title: _periodSectionTitle(selectedPeriodMode),
            subtitle: activePeriod.label,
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
          _buildInteractiveInsightCard(
            context,
            key: FinanceOverviewTab.cashFlowCardKey,
            semanticLabel: '${_periodSectionTitle(selectedPeriodMode)} cash '
                'flow summary. Tap to explore details.',
            onTap: () => unawaited(
              FinanceCashFlowSheet.show(
                context,
                controller: widget.controller,
                initialPeriodMode: selectedPeriodMode,
                onOpenReports: widget.onOpenReports,
                onOpenSmsDrafts: widget.onOpenSmsDrafts,
                onOpenPeopleBalances: openPeople,
              ),
            ),
            child: _buildIncomeExpenseSnapshotCard(
              context,
              incomeCents: periodReport.currentOccurrence.incomeCents,
              expenseCents: periodReport.currentOccurrence.expenseCents,
              netCents: periodReport.currentOccurrence.netCashflowCents,
              hairline: hairline,
              softSeparator: softSeparator,
              onTapIncome: () => unawaited(
                FinanceCashFlowSheet.show(
                  context,
                  controller: widget.controller,
                  initialPeriodMode: selectedPeriodMode,
                  onOpenReports: widget.onOpenReports,
                  onOpenSmsDrafts: widget.onOpenSmsDrafts,
                  onOpenPeopleBalances: openPeople,
                ),
              ),
              onTapExpenses: () => unawaited(
                FinanceSpendingBreakdownSheet.show(
                  context,
                  controller: widget.controller,
                  initialPeriodMode: selectedPeriodMode,
                  onOpenReports: widget.onOpenReports,
                  onOpenSmsDrafts: widget.onOpenSmsDrafts,
                  onOpenPeopleBalances: openPeople,
                ),
              ),
            ),
          ),

          // 5. Spending & Budget overview (same selected period boundaries)
          if (spendingDisplayRows.isNotEmpty ||
              budgetSummary.hasPositiveBudget) ...[
            SizedBox(height: metrics.spacingLg),
            FinanceSectionBar(
              key: FinanceOverviewTab.spendingBreakdownSectionKey,
              title: 'Spending Breakdown',
              subtitle: _periodSpendingSubtitle(selectedPeriodMode),
              trailing: DaywellButton.finance(
                label: 'Explore',
                trailingIcon: DaywellIcons.chevronRight,
                variant: DaywellFinanceButtonVariant.plain,
                size: DaywellFinanceButtonSize.small,
                onPressed: () => unawaited(
                  FinanceSpendingBreakdownSheet.show(
                    context,
                    controller: widget.controller,
                    initialPeriodMode: selectedPeriodMode,
                    onOpenReports: widget.onOpenReports,
                    onOpenSmsDrafts: widget.onOpenSmsDrafts,
                    onOpenPeopleBalances: openPeople,
                  ),
                ),
              ),
            ),
            SizedBox(height: metrics.spacingSm),
            _buildSpendingBudgetCard(
              context,
              totalSpendingCents: periodCategories.totalExpenseCents,
              budgetSummary: budgetSummary,
              displayRows: spendingDisplayRows,
              selectedPeriodMode: selectedPeriodMode,
              openPeople: openPeople,
              hairline: hairline,
              softSeparator: softSeparator,
            ),
          ],

          // 5. Cash Flow Trend (synchronized with selected period)
          if (hasTrendActivity) ...[
            SizedBox(height: metrics.spacingLg),
            FinanceSectionBar(
              title: 'Cash Flow Trend',
              subtitle: _trendSubtitle(activePeriod, trendBuckets),
              trailing: DaywellButton.finance(
                label: 'Explore',
                trailingIcon: DaywellIcons.chevronRight,
                variant: DaywellFinanceButtonVariant.plain,
                size: DaywellFinanceButtonSize.small,
                onPressed: () => unawaited(
                  FinanceTrendSheet.show(
                    context,
                    controller: widget.controller,
                    initialPeriodMode: selectedPeriodMode,
                    onOpenReports: widget.onOpenReports,
                    onOpenSmsDrafts: widget.onOpenSmsDrafts,
                    onOpenPeopleBalances: openPeople,
                  ),
                ),
              ),
            ),
            SizedBox(height: metrics.spacingSm),
            _buildInteractiveInsightCard(
              context,
              key: FinanceOverviewTab.trendChartCardKey,
              semanticLabel:
                  'Cash flow trend for ${activePeriod.label}. Tap a bar or '
                  'card to inspect intervals.',
              onTap: () => unawaited(
                FinanceTrendSheet.show(
                  context,
                  controller: widget.controller,
                  initialPeriodMode: selectedPeriodMode,
                  onOpenReports: widget.onOpenReports,
                  onOpenSmsDrafts: widget.onOpenSmsDrafts,
                  onOpenPeopleBalances: openPeople,
                ),
              ),
              child: _buildPeriodTrendCard(
                context,
                buckets: trendBuckets,
                netCents: periodReport.currentOccurrence.netCashflowCents,
                onSelectBucket: (idx) => unawaited(
                  FinanceTrendSheet.show(
                    context,
                    controller: widget.controller,
                    initialPeriodMode: selectedPeriodMode,
                    initialSelectedBucketIndex: idx,
                    onOpenReports: widget.onOpenReports,
                    onOpenSmsDrafts: widget.onOpenSmsDrafts,
                    onOpenPeopleBalances: openPeople,
                  ),
                ),
              ),
            ),
          ],

          // 6. Accounts Snapshot (current ETB balances, period-independent)
          if (visibleAccounts.isNotEmpty) ...[
            SizedBox(height: metrics.spacingLg),
            FinanceSectionBar(
              key: FinanceOverviewTab.accountsSnapshotSectionKey,
              title: 'Accounts',
              trailing: (widget.onOpenAccounts != null ||
                      widget.onOpenAccount != null)
                  ? DaywellButton.finance(
                      key: FinanceOverviewTab.accountsSeeAllButtonKey,
                      label: 'See All',
                      variant: DaywellFinanceButtonVariant.plain,
                      size: DaywellFinanceButtonSize.small,
                      onPressed: () => _openAccount(),
                    )
                  : null,
            ),
            SizedBox(height: metrics.spacingSm),
            _buildAccountsSnapshotRail(
              context,
              items: visibleAccounts,
            ),
          ],

          // 7. Recent Financial Activity (up to 5 confirmed ETB entries)
          SizedBox(height: metrics.spacingLg),
          FinanceSectionBar(
            key: FinanceOverviewTab.recentActivitySectionKey,
            title: 'Recent Activity',
            trailing: widget.onOpenTransactions != null
                ? DaywellButton.finance(
                    key: FinanceOverviewTab.recentActivitySeeAllButtonKey,
                    label: 'See All',
                    variant: DaywellFinanceButtonVariant.plain,
                    size: DaywellFinanceButtonSize.small,
                    onPressed: widget.onOpenTransactions,
                  )
                : null,
          ),
          SizedBox(height: metrics.spacingSm),
          if (visibleRecentActivity.isEmpty)
            DaywellEmptyState.finance(
              icon: DaywellIcons.receipt,
              message: 'No recent activity yet',
              subtitle: 'Record transactions in Transactions to see them here.',
              actionLabel: widget.onOpenTransactions != null
                  ? 'Go to Transactions'
                  : null,
              onActionPressed: widget.onOpenTransactions,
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
                for (final vm in visibleRecentActivity)
                  _buildRecentActivityRow(context, vm: vm),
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
          key: FinanceOverviewTab.breakdownButtonKey,
          label: 'Breakdown',
          trailingIcon: DaywellIcons.chevronRight,
          variant: DaywellFinanceButtonVariant.plain,
          size: DaywellFinanceButtonSize.small,
          onPressed: () => unawaited(_showBreakdownSheet(context, state)),
        ),
        if (state.planningPeriodEnd != null)
          DaywellButton.finance(
            label: 'Reset Month',
            variant: DaywellFinanceButtonVariant.plain,
            size: DaywellFinanceButtonSize.small,
            onPressed: () => unawaited(_resetPlanningHorizon(context, state)),
          ),
      ],
    );
  }

  Widget _buildFinancialStatStrip(
    BuildContext context, {
    required FinanceModuleState state,
    required AvailableToSpendBreakdown breakdown,
    required int payablesCents,
    required double hairline,
    required Color softSeparator,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final double textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final openPeople = _openPeopleCallback;
    final openSavings = _openSavingsGoalsCallback;

    final tiles = <Widget>[
      _buildStatTile(
        context,
        tileKey: FinanceOverviewTab.netWorthTileKey,
        label: 'Net Worth',
        formattedValue: FinanceUiFormatters.formatEtbCents(
          state.netFinancialPositionCents,
        ),
        valueColor: state.netFinancialPositionCents < 0
            ? semantic.error
            : semantic.labelPrimary,
        semanticHint: widget.onOpenReports != null
            ? 'Open Reports and Balance Sheet'
            : null,
        onTap: widget.onOpenReports,
      ),
      _buildStatTile(
        context,
        tileKey: FinanceOverviewTab.vaultSavingsTileKey,
        label: 'Vault Savings',
        formattedValue: FinanceUiFormatters.formatEtbCents(
          breakdown.vaultSavingsCents,
        ),
        valueColor: semantic.labelPrimary,
        semanticHint: openSavings != null ? 'Open Savings Goals' : null,
        onTap: openSavings,
      ),
      if (breakdown.receivablesCents > 0)
        _buildStatTile(
          context,
          tileKey: FinanceOverviewTab.owedToYouTileKey,
          label: 'Owed to You',
          formattedValue: FinanceUiFormatters.formatEtbCents(
            breakdown.receivablesCents,
          ),
          valueColor: semantic.income,
          semanticHint: openPeople != null
              ? 'Open receivables in People & Balances'
              : null,
          onTap: openPeople != null
              ? () {
                  final focus = _resolveObligationFocus(
                    state,
                    debtType: DebtType.receivable,
                  );
                  openPeople(partyId: focus.partyId, debtId: focus.debtId);
                }
              : null,
        ),
      if (payablesCents > 0)
        _buildStatTile(
          context,
          tileKey: FinanceOverviewTab.youOweTileKey,
          label: 'You Owe',
          formattedValue: FinanceUiFormatters.formatEtbCents(payablesCents),
          valueColor: semantic.expense,
          semanticHint:
              openPeople != null ? 'Open payables in People & Balances' : null,
          onTap: openPeople != null
              ? () {
                  final focus = _resolveObligationFocus(
                    state,
                    debtType: DebtType.payable,
                  );
                  openPeople(partyId: focus.partyId, debtId: focus.debtId);
                }
              : null,
        ),
    ];

    return DaywellCard.finance(
      key: FinanceOverviewTab.statStripKey,
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(metrics.cardRadius),
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final bool stackSingleColumn =
                constraints.maxWidth < 312.0 || textScale >= 1.35;

            if (stackSingleColumn) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < tiles.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: hairline,
                        thickness: hairline,
                        color: softSeparator,
                      ),
                    tiles[i],
                  ],
                ],
              );
            }

            final rows = <Widget>[];
            for (var i = 0; i < tiles.length; i += 2) {
              if (i > 0) {
                rows.add(
                  Divider(
                    height: hairline,
                    thickness: hairline,
                    color: softSeparator,
                  ),
                );
              }
              if (i + 1 < tiles.length) {
                rows.add(
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: tiles[i]),
                        VerticalDivider(
                          width: hairline,
                          thickness: hairline,
                          color: softSeparator,
                        ),
                        Expanded(child: tiles[i + 1]),
                      ],
                    ),
                  ),
                );
              } else {
                rows.add(tiles[i]);
              }
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: rows,
            );
          },
        ),
      ),
    );
  }

  Widget _buildStatTile(
    BuildContext context, {
    required Key tileKey,
    required String label,
    required String formattedValue,
    required Color valueColor,
    String? semanticHint,
    VoidCallback? onTap,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final bool isInteractive = onTap != null;
    final String fullHint = isInteractive && semanticHint != null
        ? '$semanticHint. Long press to copy.'
        : 'Long press to copy.';

    return Semantics(
      button: isInteractive,
      label: '$label: $formattedValue',
      hint: fullHint,
      excludeSemantics: true,
      onTap: onTap,
      onLongPress: () => unawaited(
        _copyStatAmount(
          context,
          label: label,
          formattedAmount: formattedValue,
        ),
      ),
      customSemanticsActions: <CustomSemanticsAction, VoidCallback>{
        const CustomSemanticsAction(label: 'Copy amount'): () => unawaited(
              _copyStatAmount(
                context,
                label: label,
                formattedAmount: formattedValue,
              ),
            ),
      },
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: tileKey,
          onTap: onTap,
          onLongPress: () => unawaited(
            _copyStatAmount(
              context,
              label: label,
              formattedAmount: formattedValue,
            ),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: metrics.spacingCompact,
                vertical: metrics.spacingSm,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DaywellTypography.caption1(
                            color: semantic.labelSecondary,
                          ),
                        ),
                      ),
                      if (isInteractive) ...[
                        SizedBox(width: metrics.spacingXxs),
                        Icon(
                          DaywellIcons.chevronRight,
                          size: DaywellIconSize.xs,
                          color: semantic.labelTertiary,
                        ),
                      ],
                    ],
                  ),
                  SizedBox(height: metrics.spacingXxs),
                  Text(
                    formattedValue,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: DaywellTypography.withTabularFigures(
                      DaywellTypography.subhead(color: valueColor),
                    ).copyWith(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMaskedPendingSmsChip(
    BuildContext context, {
    required int count,
    required String signature,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final label = count == 1
        ? '1 SMS draft pending · Review'
        : '$count SMS drafts pending · Review';

    return DaywellCard.finance(
      padding: EdgeInsets.zero,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: '$label. Open SMS Inbox.',
              excludeSemantics: true,
              onTap: () => _openSmsDrafts(context),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: FinanceOverviewTab.pendingSmsChipKey,
                  onTap: () => _openSmsDrafts(context),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: metrics.minTouchTarget,
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: metrics.spacingCompact,
                        vertical: metrics.spacingXs,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            DaywellIcons.sms,
                            size: DaywellIconSize.compact,
                            color: semantic.tint,
                          ),
                          SizedBox(width: metrics.spacingSm),
                          Expanded(
                            child: Text(
                              label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: DaywellTypography.footnote(
                                color: semantic.labelPrimary,
                              ).copyWith(fontWeight: FontWeight.w500),
                            ),
                          ),
                          SizedBox(width: metrics.spacingXs),
                          Icon(
                            DaywellIcons.chevronRight,
                            size: DaywellIconSize.xs,
                            color: semantic.labelTertiary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Tooltip(
            message: 'Dismiss notice',
            child: Semantics(
              button: true,
              label: 'Dismiss pending SMS notice',
              excludeSemantics: true,
              onTap: () => setState(() {
                _dismissedSmsChipSignature = signature;
              }),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: FinanceOverviewTab.pendingSmsChipDismissKey,
                  onTap: () => setState(() {
                    _dismissedSmsChipSignature = signature;
                  }),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: metrics.minTouchTarget,
                      minHeight: metrics.minTouchTarget,
                    ),
                    child: Center(
                      child: Icon(
                        DaywellIcons.close,
                        size: DaywellIconSize.xs,
                        color: semantic.labelTertiary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUpcomingSection(
    BuildContext context, {
    required OverviewUpcomingSummary summary,
    required CalendarDate today,
  }) {
    final metrics = context.daywellMetrics;
    final openPlan = _openBillsCommitmentsCallback;
    final subtitle = summary.totalCount > summary.items.length
        ? 'Showing ${summary.items.length} of ${summary.totalCount}'
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FinanceSectionBar(
          key: FinanceOverviewTab.upcomingSectionKey,
          title: 'Upcoming & Due Soon',
          count: summary.totalCount,
          subtitle: subtitle,
          trailing: openPlan != null
              ? DaywellButton.finance(
                  key: FinanceOverviewTab.seePlanButtonKey,
                  label: 'See Plan',
                  trailingIcon: DaywellIcons.chevronRight,
                  variant: DaywellFinanceButtonVariant.plain,
                  size: DaywellFinanceButtonSize.small,
                  onPressed: openPlan,
                )
              : null,
        ),
        SizedBox(height: metrics.spacingSm),
        DaywellGroupedSection.finance(
          showSeparators: true,
          separatorIndent: metrics.spacingMd,
          cardPadding: EdgeInsets.zero,
          children: [
            for (final item in summary.items)
              _buildUpcomingRow(
                context,
                item: item,
                today: today,
                onTap: openPlan,
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildUpcomingRow(
    BuildContext context, {
    required OverviewUpcomingObligation item,
    required CalendarDate today,
    VoidCallback? onTap,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final dateLabel = SharedDateFormatter.formatGregorianShort(item.dueDate);
    final isDueToday = !item.isOverdue && item.dueDate.isSameDay(today);
    final formattedAmount = FinanceUiFormatters.formatEtbCents(
      item.amountCents,
    );

    final statusParts = <String>[
      if (item.isOverdue)
        'Overdue · $dateLabel'
      else if (isDueToday)
        'Due today · $dateLabel'
      else
        'Due $dateLabel',
      if (item.isPartial) 'Partial',
      if (item.isRecurring) 'Recurring',
    ];
    final statusText = statusParts.join(' · ');
    final Color statusColor = item.isOverdue
        ? semantic.error
        : (isDueToday ? semantic.warning : semantic.labelSecondary);
    final Color amountColor =
        item.isOverdue ? semantic.error : semantic.labelPrimary;

    final Widget rowBody = ConstrainedBox(
      constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: metrics.spacingCompact,
          vertical: metrics.spacingSm,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DaywellTypography.subhead(
                      color: semantic.labelPrimary,
                    ).copyWith(fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: metrics.spacingXxs),
                  Text(
                    statusText,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: DaywellTypography.caption1(
                      color: statusColor,
                    ).copyWith(
                      fontWeight: item.isOverdue || isDueToday
                          ? FontWeight.w500
                          : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: metrics.spacingSm),
            Text(
              formattedAmount,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DaywellTypography.withTabularFigures(
                DaywellTypography.subhead(color: amountColor),
              ).copyWith(fontWeight: FontWeight.w600),
            ),
            if (onTap != null) ...[
              SizedBox(width: metrics.spacingXs),
              ExcludeSemantics(
                child: Icon(
                  DaywellIcons.chevronRight,
                  size: DaywellIconSize.xs,
                  color: semantic.labelTertiary,
                ),
              ),
            ],
          ],
        ),
      ),
    );

    return Semantics(
      container: true,
      button: onTap != null,
      label: '${item.title}, $statusText, $formattedAmount',
      hint: onTap != null ? 'Opens Bills and Commitments' : null,
      excludeSemantics: true,
      onTap: onTap,
      child: onTap != null
          ? Material(
              color: Colors.transparent,
              child: InkWell(
                key: FinanceOverviewTab.upcomingItemKey(item.id),
                onTap: onTap,
                child: rowBody,
              ),
            )
          : KeyedSubtree(
              key: FinanceOverviewTab.upcomingItemKey(item.id),
              child: rowBody,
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

  String _periodSectionTitle(ReportPeriodMode mode) {
    return switch (mode) {
      ReportPeriodMode.thisMonth || ReportPeriodMode.custom => 'This Month',
      ReportPeriodMode.ethiopianMonth => 'Ethiopian Month',
      ReportPeriodMode.last30Days => 'Last 30 Days',
      ReportPeriodMode.thisYear => 'This Year',
    };
  }

  String _periodSpendingSubtitle(ReportPeriodMode mode) {
    return switch (mode) {
      ReportPeriodMode.thisMonth ||
      ReportPeriodMode.custom =>
        'This month by category',
      ReportPeriodMode.ethiopianMonth => 'Ethiopian month by category',
      ReportPeriodMode.last30Days => 'Last 30 days by category',
      ReportPeriodMode.thisYear => 'This year by category',
    };
  }

  Widget _buildIncomeExpenseSnapshotCard(
    BuildContext context, {
    required int incomeCents,
    required int expenseCents,
    required int netCents,
    required double hairline,
    required Color softSeparator,
    required VoidCallback onTapIncome,
    required VoidCallback onTapExpenses,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final safeIncome = math.max(0, incomeCents);
    final safeExpense = math.max(0, expenseCents);
    final peak = math.max(safeIncome, safeExpense);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    final incomeText = FinanceUiFormatters.formatEtbCents(
      incomeCents,
      includePlusSign: incomeCents > 0,
    );
    final expenseText = FinanceUiFormatters.formatEtbCents(
      -expenseCents,
      includePlusSign: expenseCents < 0,
    );
    final netText = FinanceUiFormatters.formatEtbCents(
      netCents,
      includePlusSign: netCents > 0,
    );
    final Color netColor = netCents > 0
        ? semantic.income
        : (netCents < 0 ? semantic.error : semantic.labelPrimary);
    final Color expenseColor =
        expenseCents < 0 ? semantic.income : semantic.expense;
    final Color incomeColor =
        incomeCents == 0 ? semantic.labelPrimary : semantic.income;

    final incomeTile = _buildCashFlowTile(
      context,
      key: FinanceOverviewTab.cashFlowIncomeRowKey,
      label: 'Income',
      valueText: incomeText,
      ratio: peak > 0 ? safeIncome / peak : 0.0,
      barColor: semantic.income,
      valueColor: incomeColor,
      semanticHint: 'Open cash flow details',
      onTap: onTapIncome,
    );
    final expensesTile = _buildCashFlowTile(
      context,
      key: FinanceOverviewTab.cashFlowExpensesRowKey,
      label: 'Expenses',
      valueText: expenseText,
      ratio: peak > 0 ? safeExpense / peak : 0.0,
      barColor: expenseColor,
      valueColor: expenseCents == 0 ? semantic.labelPrimary : expenseColor,
      semanticHint: 'Open spending breakdown',
      onTap: onTapExpenses,
    );
    final netRow = FinanceMetricRow(
      label: 'Net',
      value: netText,
      valueColor: netColor,
      emphasize: true,
    );
    final divider = Padding(
      padding: EdgeInsets.symmetric(vertical: metrics.spacingSm),
      child: Divider(
        height: hairline,
        thickness: hairline,
        color: softSeparator,
      ),
    );

    return DaywellCard.finance(
      padding: EdgeInsets.all(metrics.spacingMd),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final useStacked = constraints.maxWidth < 240.0 || textScale >= 1.5;
          if (useStacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                incomeTile,
                divider,
                netRow,
                divider,
                expensesTile,
              ],
            );
          }
          // Keep an empty center gap so tapping the card center passes
          // through to cashFlowCardKey and opens FinanceCashFlowSheet.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: incomeTile),
                  SizedBox(width: metrics.spacingMd),
                  Expanded(child: expensesTile),
                ],
              ),
              divider,
              netRow,
            ],
          );
        },
      ),
    );
  }

  Widget _buildCashFlowTile(
    BuildContext context, {
    required Key key,
    required String label,
    required String valueText,
    required double ratio,
    required Color barColor,
    required Color valueColor,
    required String semanticHint,
    required VoidCallback onTap,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final clamped = ratio.clamp(0.0, 1.0);

    return Semantics(
      button: true,
      label: '$label: $valueText',
      hint: semanticHint,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(metrics.smallRadius),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: metrics.spacingXxs,
                vertical: metrics.spacingXxs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DaywellTypography.footnote(
                            color: semantic.labelSecondary,
                          ).copyWith(fontWeight: FontWeight.w500),
                        ),
                      ),
                      Icon(
                        DaywellIcons.chevronRight,
                        size: DaywellIconSize.xs,
                        color: semantic.labelTertiary,
                      ),
                    ],
                  ),
                  SizedBox(height: metrics.spacingXxs),
                  Text(
                    valueText,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: DaywellTypography.withTabularFigures(
                      DaywellTypography.subhead(color: valueColor),
                    ).copyWith(fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: metrics.spacingXs),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(metrics.smallRadius),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final trackWidth = constraints.hasBoundedWidth
                            ? constraints.maxWidth
                            : 80.0;
                        return Stack(
                          children: [
                            Container(
                              height: 6.0,
                              width: trackWidth,
                              color: semantic.fillSecondary,
                            ),
                            Container(
                              height: 6.0,
                              width: clamped > 0
                                  ? math.max(4.0, trackWidth * clamped)
                                  : 0.0,
                              color: barColor,
                            ),
                          ],
                        );
                      },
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

  Widget _buildSpendingBudgetCard(
    BuildContext context, {
    required int totalSpendingCents,
    required OverviewBudgetSummary budgetSummary,
    required List<FinanceSpendingDisplayRow> displayRows,
    required ReportPeriodMode selectedPeriodMode,
    required void Function({String? partyId, String? debtId})? openPeople,
    required double hairline,
    required Color softSeparator,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hasBudget = budgetSummary.hasPositiveBudget;
    final budgetPercent = budgetSummary.utilizationPercent ?? 0;
    final DaywellStatusTone? budgetTone = budgetSummary.isOverBudget
        ? DaywellStatusTone.error
        : (budgetPercent >= 85 ? DaywellStatusTone.warning : null);
    final budgetHelperText = budgetSummary.isOverBudget
        ? 'Over by ${FinanceUiFormatters.formatEtbCents(
            budgetSummary.totalSpentCents - budgetSummary.totalLimitCents,
          )}'
        : '${FinanceUiFormatters.formatEtbCents(
            budgetSummary.remainingCents,
          )} remaining of ${FinanceUiFormatters.formatEtbCents(
            budgetSummary.totalLimitCents,
          )}';

    void openSheet({String? selectedRowId}) {
      unawaited(
        FinanceSpendingBreakdownSheet.show(
          context,
          controller: widget.controller,
          initialPeriodMode: selectedPeriodMode,
          initialSelectedRowId: selectedRowId,
          onOpenReports: widget.onOpenReports,
          onOpenSmsDrafts: widget.onOpenSmsDrafts,
          onOpenPeopleBalances: openPeople,
        ),
      );
    }

    return DaywellCard.finance(
      padding: EdgeInsets.all(metrics.spacingMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  label: 'Total spending '
                      '${FinanceUiFormatters.formatEtbCents(
                    totalSpendingCents,
                  )}. Tap to explore categories.',
                  excludeSemantics: true,
                  onTap: () => openSheet(),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: FinanceOverviewTab.spendingBreakdownCardKey,
                      borderRadius: BorderRadius.circular(metrics.smallRadius),
                      onTap: () => openSheet(),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: metrics.minTouchTarget,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              'Total Spending',
                              style: DaywellTypography.footnote(
                                color: semantic.labelSecondary,
                              ).copyWith(fontWeight: FontWeight.w500),
                            ),
                            SizedBox(height: metrics.spacingXxs),
                            Text(
                              FinanceUiFormatters.formatEtbCents(
                                totalSpendingCents,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: DaywellTypography.withTabularFigures(
                                DaywellTypography.title3(
                                  color: semantic.labelPrimary,
                                ),
                              ).copyWith(fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.onOpenReports != null) ...[
                SizedBox(width: metrics.spacingSm),
                DaywellButton.finance(
                  label: 'Reports',
                  variant: DaywellFinanceButtonVariant.plain,
                  size: DaywellFinanceButtonSize.small,
                  onPressed: widget.onOpenReports,
                ),
              ],
            ],
          ),
          if (hasBudget) ...[
            SizedBox(height: metrics.spacingSm),
            DaywellProgressBar.finance(
              key: FinanceOverviewTab.spendingBudgetBarKey,
              value: (budgetSummary.utilizationRatio ?? 0.0).clamp(0.0, 1.0),
              label: 'Monthly Budget',
              valueText: '$budgetPercent%',
              tone: budgetTone,
            ),
            SizedBox(height: metrics.spacingXxs),
            Text(
              budgetHelperText,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: DaywellTypography.withTabularFigures(
                DaywellTypography.caption1(
                  color: budgetSummary.isOverBudget
                      ? semantic.error
                      : semantic.labelSecondary,
                ),
              ),
            ),
          ],
          if (displayRows.isNotEmpty) ...[
            Padding(
              padding: EdgeInsets.symmetric(vertical: metrics.spacingSm),
              child: Divider(
                height: hairline,
                thickness: hairline,
                color: softSeparator,
              ),
            ),
            for (var i = 0; i < displayRows.length; i++) ...[
              if (i > 0) SizedBox(height: metrics.spacingXs),
              _buildSpendingCategoryRow(
                context,
                row: displayRows[i],
                budgetItem:
                    displayRows[i].isOther || !budgetSummary.isApplicablePeriod
                        ? null
                        : budgetSummary.byCategoryId[displayRows[i].id],
                onTap: () => openSheet(selectedRowId: displayRows[i].id),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildSpendingCategoryRow(
    BuildContext context, {
    required FinanceSpendingDisplayRow row,
    required OverviewBudgetCategoryItem? budgetItem,
    required VoidCallback onTap,
  }) {
    final metrics = context.daywellMetrics;
    final hasCategoryBudget = budgetItem != null && budgetItem.hasPositiveLimit;
    final String valueText = hasCategoryBudget
        ? '${FinanceUiFormatters.formatEtbCents(budgetItem.spentCents)} / '
            '${FinanceUiFormatters.formatEtbCents(budgetItem.limitCents)}'
        : '${FinanceUiFormatters.formatEtbCents(row.amountCents)} '
            '(${row.sharePercent}%)';
    final double barValue = hasCategoryBudget
        ? (budgetItem.utilizationRatio ?? 0.0).clamp(0.0, 1.0)
        : row.exactShareRatio;
    final DaywellStatusTone? barTone = hasCategoryBudget
        ? (budgetItem.isOverBudget
            ? DaywellStatusTone.error
            : ((budgetItem.utilizationPercent ?? 0) >= 85
                ? DaywellStatusTone.warning
                : null))
        : (row.isOther ? DaywellStatusTone.info : null);

    return Semantics(
      button: true,
      label: '${row.label}: $valueText',
      hint: 'Filter spending breakdown to ${row.label}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: FinanceOverviewTab.spendingCategoryRowKey(row.id),
          borderRadius: BorderRadius.circular(metrics.smallRadius),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: metrics.spacingXxs,
                vertical: metrics.spacingXxs,
              ),
              child: Center(
                child: DaywellProgressBar.finance(
                  value: barValue,
                  label: row.label,
                  valueText: valueText,
                  tone: barTone,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _trendSubtitle(
    ResolvedReportPeriod period,
    List<FinanceOverviewTrendBucket> buckets,
  ) {
    final cadence = switch (period.mode) {
      ReportPeriodMode.thisYear => 'Monthly',
      _ =>
        (buckets.isNotEmpty && buckets.every((b) => b.start.isSameDay(b.end)))
            ? 'Daily'
            : 'Weekly',
    };
    return '$cadence · ${period.label}';
  }

  Widget _buildPeriodTrendCard(
    BuildContext context, {
    required List<FinanceOverviewTrendBucket> buckets,
    required int netCents,
    required ValueChanged<int> onSelectBucket,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final netColor = switch (netCents) {
      > 0 => semantic.income,
      < 0 => semantic.error,
      _ => semantic.labelSecondary,
    };

    return DaywellCard.finance(
      padding: EdgeInsets.all(metrics.spacingMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: metrics.spacingSm,
            runSpacing: metrics.spacingXxs,
            children: [
              Text(
                'Net Movement',
                style: DaywellTypography.caption1(
                  color: semantic.labelSecondary,
                ).copyWith(fontWeight: FontWeight.w500),
              ),
              Text(
                FinanceUiFormatters.formatEtbCents(
                  netCents,
                  includePlusSign: true,
                ),
                style: DaywellTypography.withTabularFigures(
                  DaywellTypography.footnote(color: netColor),
                ).copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          SizedBox(height: metrics.spacingSm),
          FinanceOverviewTrendChart(
            buckets: buckets,
            selectedIndex: null,
            maxBarHeight: 76.0,
            barKeyBuilder: FinanceOverviewTab.trendBucketKey,
            onSelectBucket: onSelectBucket,
          ),
          SizedBox(height: metrics.spacingXs),
          Text(
            'Tap a bar to inspect that interval.',
            style: DaywellTypography.caption2(
              color: semantic.labelTertiary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInteractiveInsightCard(
    BuildContext context, {
    required Key key,
    required String semanticLabel,
    required VoidCallback onTap,
    required Widget child,
  }) {
    final metrics = context.daywellMetrics;
    return Semantics(
      button: true,
      label: semanticLabel,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(metrics.cardRadius),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(metrics.cardRadius),
          onTap: onTap,
          child: child,
        ),
      ),
    );
  }

  Widget _buildAccountsSnapshotRail(
    BuildContext context, {
    required List<OverviewAccountSnapshotItem> items,
  }) {
    final metrics = context.daywellMetrics;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) SizedBox(width: metrics.spacingSm),
            _buildAccountSnapshotTile(context, item: items[i]),
          ],
        ],
      ),
    );
  }

  Widget _buildAccountSnapshotTile(
    BuildContext context, {
    required OverviewAccountSnapshotItem item,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final account = item.account;
    final typeLabel = FinanceUiFormatters.accountSubTypeLabel(account.subType);
    final balanceText = FinanceUiFormatters.formatCurrencyCents(
      item.balanceCents,
      currencyCode: item.currencyCode,
    );
    final bool isNegative = item.balanceCents < 0;
    final Color balanceColor =
        isNegative ? semantic.error : semantic.labelPrimary;
    final Color iconColor = isNegative ? semantic.error : semantic.tint;
    final bool canOpen =
        widget.onOpenAccount != null || widget.onOpenAccounts != null;

    return SizedBox(
      width: 168.0,
      child: DaywellCard.finance(
        padding: EdgeInsets.zero,
        child: Semantics(
          button: canOpen,
          label: '${account.name}, $typeLabel, $balanceText',
          excludeSemantics: true,
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(metrics.cardRadius),
            child: InkWell(
              key: FinanceOverviewTab.accountSnapshotTileKey(account.id),
              borderRadius: BorderRadius.circular(metrics.cardRadius),
              onTap: canOpen ? () => _openAccount(accountId: account.id) : null,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
                child: Padding(
                  padding: EdgeInsets.all(metrics.spacingCompact),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 28.0,
                            height: 28.0,
                            decoration: BoxDecoration(
                              color: iconColor.withValues(
                                alpha: isDark ? 0.20 : 0.10,
                              ),
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              FinanceUiFormatters.accountSubTypeIcon(
                                account.subType,
                              ),
                              size: DaywellIconSize.xs,
                              color: iconColor,
                            ),
                          ),
                          SizedBox(width: metrics.spacingXs),
                          Expanded(
                            child: Text(
                              typeLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DaywellTypography.caption2(
                                color: semantic.labelTertiary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: metrics.spacingSm),
                      Text(
                        account.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DaywellTypography.footnote(
                          color: semantic.labelSecondary,
                        ).copyWith(fontWeight: FontWeight.w500),
                      ),
                      SizedBox(height: metrics.spacingXxs),
                      Text(
                        balanceText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DaywellTypography.withTabularFigures(
                          DaywellTypography.subhead(color: balanceColor),
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRecentActivityRow(
    BuildContext context, {
    required UnifiedTransactionViewModel vm,
  }) {
    final semantic = context.daywellColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final amountText = FinanceTransactionDetailSheet.formatVmSignedAmount(vm);
    final isRefund =
        vm.transactionType == UnifiedTransactionType.expenseRefund ||
            vm.isRefundEntry;
    final Color accentColor = switch (vm.direction) {
      UnifiedFinancialDirection.inflow => semantic.income,
      UnifiedFinancialDirection.outflow => semantic.expense,
      UnifiedFinancialDirection.internalTransfer => semantic.transfer,
      UnifiedFinancialDirection.nonCash => semantic.labelSecondary,
    };
    final IconData leadingIcon = isRefund
        ? DaywellIcons.undo
        : switch (vm.direction) {
            UnifiedFinancialDirection.inflow => DaywellIcons.arrowDown,
            UnifiedFinancialDirection.outflow => DaywellIcons.arrowUp,
            UnifiedFinancialDirection.internalTransfer => DaywellIcons.transfer,
            UnifiedFinancialDirection.nonCash => DaywellIcons.receipt,
          };

    final parsedDate =
        SharedDateFormatter.tryParseFlexibleToCalendarDate(vm.occurrenceDate);
    final dateLabel = parsedDate != null
        ? SharedDateFormatter.formatGregorianShort(parsedDate)
        : vm.occurrenceDate;
    final categoryOrTypeLabel =
        (vm.categoryName != null && vm.categoryName!.isNotEmpty)
            ? vm.categoryName!
            : (isRefund ? 'Refund' : vm.typeLabel);
    final subtitleParts = <String>[
      categoryOrTypeLabel,
      if (vm.accountsDisplayLabel != null &&
          vm.accountsDisplayLabel!.isNotEmpty)
        vm.accountsDisplayLabel!,
      dateLabel,
    ];

    return DaywellListRow(
      key: FinanceOverviewTab.recentActivityRowKey(vm.entryId),
      leading: Container(
        width: 32.0,
        height: 32.0,
        decoration: BoxDecoration(
          color: accentColor.withValues(alpha: isDark ? 0.18 : 0.10),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Icon(
          leadingIcon,
          size: DaywellIconSize.compact,
          color: accentColor,
        ),
      ),
      title: vm.title,
      titleMaxLines: 1,
      subtitle: subtitleParts.join(' · '),
      trailingValue: amountText,
      trailingValueColor: accentColor,
      showChevron: true,
      semanticLabel: '${vm.title}, $amountText, $dateLabel',
      onTap: () => unawaited(
        FinanceTransactionDetailSheet.show(
          context,
          controller: widget.controller,
          initialEntryId: vm.entryId,
          onOpenSmsDrafts: widget.onOpenSmsDrafts,
          onOpenPeopleBalances: _openPeopleCallback,
        ),
      ),
      onLongPress: () => unawaited(
        FinanceTransactionDetailSheet.showContextActions(
          context,
          controller: widget.controller,
          vm: vm,
          onOpenSmsDrafts: widget.onOpenSmsDrafts,
          onOpenPeopleBalances: _openPeopleCallback,
        ),
      ),
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'More actions'): () => unawaited(
              FinanceTransactionDetailSheet.showContextActions(
                context,
                controller: widget.controller,
                vm: vm,
                onOpenSmsDrafts: widget.onOpenSmsDrafts,
                onOpenPeopleBalances: _openPeopleCallback,
              ),
            ),
      },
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
            final discrepancies = widget.controller.overviewCache
                .reconciliation(state)
                .discrepancies;
            final horizonLabel = SharedDateFormatter.formatGregorianShort(
              state.effectivePlanningPeriodEnd,
            );
            final alerts = _buildAlerts(
              ctx,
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
                                  final alert = alerts[i];
                                  Navigator.of(sheetCtx).pop();
                                  if (alert.id == 'sms_drafts' &&
                                      widget.onOpenSmsDrafts == null) {
                                    if (mounted) {
                                      _openSmsDrafts(this.context);
                                    }
                                  } else {
                                    alert.onActionPressed!();
                                  }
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
      firstDate: CalendarDate.today(),
    );
    if (picked != null) {
      unawaited(widget.controller.setPlanningPeriodEnd(picked));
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
