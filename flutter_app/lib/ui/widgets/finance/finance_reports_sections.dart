import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../application/finance/finance_overview_snapshot.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_models.dart';
import '../../../domain/finance/finance_reports_engine.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../screens/finance/finance_formatters.dart';
import '../shared_ui_widgets.dart';
import 'finance_overview_insight_sheets.dart';
import 'finance_reports_sheets.dart' show ReportsTransactionRow;
import 'finance_shared_widgets.dart';

/// Calm headline summary card (`Money Earned` · `Money Spent` · `Left Over`)
/// with honest, Pagume-safe comparisons and optional savings rate disclosure.
class ReportsHeadlineSummaryCard extends StatelessWidget {
  final FinanceReportPeriod period;
  final FinanceFairComparison comparison;
  final FinanceCashMovementSummary cashMovement;
  final FinanceTypicalWeekdayResult? typicalWeekday;
  final VoidCallback? onTapContextLine;

  const ReportsHeadlineSummaryCard({
    super.key,
    required this.period,
    required this.comparison,
    required this.cashMovement,
    this.typicalWeekday,
    this.onTapContextLine,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final cur = comparison.current;
    final isToday = period.tabMode == FinanceReportsTabMode.today &&
        !period.isExtendedRange;

    final primaryAmount = isToday ? cur.expenseCents : cur.netCents;
    final primaryLabel = isToday ? 'Money Spent' : 'Left Over';
    final primaryColor = isToday
        ? semantic.labelPrimary
        : (cur.netCents >= 0 ? semantic.income : semantic.expense);
    final primaryFormatted = isToday
        ? FinanceUiFormatters.formatEtbCents(primaryAmount)
        : FinanceUiFormatters.formatEtbCents(
            primaryAmount,
            includePlusSign: true,
          );

    String? deltaLine;
    Color deltaColor = semantic.labelSecondary;
    if (isToday) {
      if (typicalWeekday != null && typicalWeekday!.hasEnoughData) {
        deltaLine =
            'Typical ${typicalWeekday!.weekdayName}: '
            '${FinanceUiFormatters.formatEtbCents(typicalWeekday!.medianExpenseCents)} '
            '(median of last ${typicalWeekday!.sampleCount})';
      }
    } else if (comparison.hasBaselineHistory) {
      final expMetric = comparison.expense;
      if (expMetric.usedDailyAverage) {
        final curAvg = FinanceUiFormatters.formatEtbCents(
          expMetric.currentDailyAvgCents ?? 0,
        );
        final prevAvg = FinanceUiFormatters.formatEtbCents(
          expMetric.previousDailyAvgCents ?? 0,
        );
        deltaLine = 'Daily avg spent: $curAvg vs $prevAvg '
            '(${period.baselineLabel})';
      } else if (expMetric.isZeroBaseline) {
        deltaLine = 'No spending recorded in ${period.baselineLabel.toLowerCase()}';
      } else if (expMetric.percentageDisplay != null) {
        final diff = expMetric.deltaCents;
        final absDiff = FinanceUiFormatters.formatEtbCents(diff.abs());
        final verb = diff > 0 ? 'more' : (diff < 0 ? 'less' : 'same');
        deltaLine = diff == 0
            ? 'Same spending as ${period.baselineLabel.toLowerCase()}'
            : '$absDiff $verb spent vs ${period.baselineLabel.toLowerCase()} '
                '(${expMetric.percentageDisplay})';
        if (expMetric.isPositiveOutcome == true) {
          deltaColor = semantic.income;
        } else if (expMetric.isPositiveOutcome == false) {
          deltaColor = semantic.warning;
        }
      }
    } else if (!isToday && cur.totalEntryCount > 0) {
      deltaLine = 'Keep recording to unlock ${period.baselineLabel.toLowerCase()} comparisons.';
    }

    final contextParts = <String>[
      if (cashMovement.internalTransferCents > 0)
        'Moved between accounts: '
            '${FinanceUiFormatters.formatEtbCents(cashMovement.internalTransferCents)}',
      if (cashMovement.moneyLentCents > 0)
        'Lent: ${FinanceUiFormatters.formatEtbCents(cashMovement.moneyLentCents)}',
      if (cashMovement.moneyBorrowedCents > 0)
        'Borrowed: ${FinanceUiFormatters.formatEtbCents(cashMovement.moneyBorrowedCents)}',
      if (cashMovement.repaymentsCollectedCents > 0)
        'Collected: ${FinanceUiFormatters.formatEtbCents(cashMovement.repaymentsCollectedCents)}',
      if (cashMovement.repaymentsPaidCents > 0)
        'Debt repaid: ${FinanceUiFormatters.formatEtbCents(cashMovement.repaymentsPaidCents)}',
      if (cur.nonCashFundedExpenseCents > 0)
        'Non-cash covered: ${FinanceUiFormatters.formatEtbCents(cur.nonCashFundedExpenseCents)}',
    ];

    final showDailyAvgLine = !isToday &&
        period.elapsedDays > 1 &&
        cur.expenseCents > 0;

    return DaywellGroupedSection.finance(
      cardPadding: EdgeInsets.all(metrics.spacingMd),
      showSeparators: false,
      children: [
        Text(
          primaryLabel,
          style: DaywellTypography.footnote(color: semantic.labelSecondary)
              .copyWith(fontWeight: FontWeight.w500),
        ),
        SizedBox(height: metrics.spacingXxs),
        Text(
          primaryFormatted,
          style: DaywellTypography.withTabularFigures(
            DaywellTypography.title1(color: primaryColor),
          ).copyWith(fontWeight: FontWeight.w600),
        ),
        if (deltaLine != null) ...[
          SizedBox(height: metrics.spacingXxs),
          Text(
            deltaLine,
            style: DaywellTypography.withTabularFigures(
              DaywellTypography.caption1(color: deltaColor),
            ),
          ),
        ],
        if (period.comparisonNote != null) ...[
          SizedBox(height: metrics.spacingXxs),
          Text(
            period.comparisonNote!,
            style: DaywellTypography.caption2(color: semantic.labelTertiary),
          ),
        ],
        SizedBox(height: metrics.spacingCompact),
        Divider(
          height: context.daywellHairline,
          thickness: context.daywellHairline,
          color: semantic.separator,
        ),
        SizedBox(height: metrics.spacingCompact),
        LayoutBuilder(
          builder: (context, constraints) {
            final textScale = MediaQuery.textScalerOf(context).scale(1.0);
            final stack = constraints.maxWidth < 260.0 || textScale >= 1.5;
            final earnedCol = _SummaryStat(
              label: 'Money Earned',
              value: FinanceUiFormatters.formatEtbCents(
                cur.incomeCents,
                includePlusSign: cur.incomeCents > 0,
              ),
              color: semantic.income,
            );
            final spentOrNetCol = isToday
                ? _SummaryStat(
                    label: 'Left Over',
                    value: FinanceUiFormatters.formatEtbCents(
                      cur.netCents,
                      includePlusSign: true,
                    ),
                    color: cur.netCents >= 0
                        ? semantic.income
                        : semantic.expense,
                  )
                : _SummaryStat(
                    label: 'Money Spent',
                    value: FinanceUiFormatters.formatEtbCents(
                      cur.expenseCents,
                    ),
                    color: semantic.labelPrimary,
                  );

            if (stack) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  earnedCol,
                  SizedBox(height: metrics.spacingSm),
                  spentOrNetCol,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: earnedCol),
                SizedBox(width: metrics.spacingMd),
                Expanded(child: spentOrNetCol),
              ],
            );
          },
        ),
        if (!isToday && cur.savingsRatePercent != null) ...[
          SizedBox(height: metrics.spacingSm),
          Text(
            'Income vs. spending: ${cur.savingsRatePercent}% left over '
            '(not proof of cash held in bank)',
            style: DaywellTypography.caption2(color: semantic.labelTertiary),
          ),
        ],
        if (showDailyAvgLine) ...[
          SizedBox(height: metrics.spacingXxs),
          Text(
            'Daily average spent: '
            '${FinanceUiFormatters.formatEtbCents((cur.expenseCents / period.elapsedDays).round())} / day '
            '(across ${period.elapsedDays} days)',
            style: DaywellTypography.withTabularFigures(
              DaywellTypography.caption2(color: semantic.labelTertiary),
            ),
          ),
        ],
        if (contextParts.isNotEmpty) ...[
          SizedBox(height: metrics.spacingSm),
          InkWell(
            borderRadius: BorderRadius.circular(metrics.smallRadius),
            onTap: onTapContextLine,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: metrics.spacingXxs),
              child: Text(
                'Also in this period · ${contextParts.join(' · ')}',
                style: DaywellTypography.caption1(
                  color: onTapContextLine != null
                      ? semantic.tint
                      : semantic.labelSecondary,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _SummaryStat extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _SummaryStat({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: DaywellTypography.caption1(color: semantic.labelSecondary),
        ),
        SizedBox(height: metrics.spacingXxs),
        Text(
          value,
          style: DaywellTypography.withTabularFigures(
            DaywellTypography.subhead(color: color),
          ).copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

/// Interactive Quiet Ledger chart card reusing [FinanceOverviewTrendChart].
class ReportsChartSection extends StatelessWidget {
  final FinanceReportPeriod period;
  final List<FinanceReportsChartBucket> buckets;
  final int? selectedIndex;
  final ValueChanged<int> onSelectBucket;
  final VoidCallback? onOpenSelectedBucketTransactions;
  final VoidCallback? onJumpToSelectedDay;

  const ReportsChartSection({
    super.key,
    required this.period,
    required this.buckets,
    required this.selectedIndex,
    required this.onSelectBucket,
    this.onOpenSelectedBucketTransactions,
    this.onJumpToSelectedDay,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hasAny = buckets.any((b) => b.hasActivity);
    if (!hasAny) {
      return const SizedBox.shrink();
    }

    final overviewBuckets = <FinanceOverviewTrendBucket>[
      for (final b in buckets)
        FinanceOverviewTrendBucket(
          index: b.index,
          label: b.label,
          shortLabel: b.shortLabel,
          start: b.start,
          end: b.end,
          incomeCents: b.incomeCents,
          expenseCents: b.expenseCents,
          netCents: b.netCents,
        ),
    ];

    final selected = (selectedIndex != null &&
            selectedIndex! >= 0 &&
            selectedIndex! < buckets.length)
        ? buckets[selectedIndex!]
        : null;

    final title = period.tabMode == FinanceReportsTabMode.week &&
            !period.isExtendedRange
        ? '7-Day Rhythm'
        : (period.isPagume
            ? 'Pagume Daily Activity'
            : 'Period Activity');

    return DaywellGroupedSection.finance(
      title: title,
      cardPadding: EdgeInsets.all(metrics.spacingCompact),
      showSeparators: false,
      children: [
        FinanceOverviewTrendChart(
          buckets: overviewBuckets,
          selectedIndex: selectedIndex,
          onSelectBucket: onSelectBucket,
          barKeyBuilder: (idx) =>
              ValueKey<String>('reports_chart_bar_$idx'),
        ),
        if (selected != null) ...[
          SizedBox(height: metrics.spacingCompact),
          Divider(
            height: context.daywellHairline,
            thickness: context.daywellHairline,
            color: semantic.separator,
          ),
          SizedBox(height: metrics.spacingSm),
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1.0);
              final stack = constraints.maxWidth < 290.0 || textScale >= 1.5;
              final info = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    selected.label,
                    style: DaywellTypography.subhead(
                      color: semantic.labelPrimary,
                    ).copyWith(fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: metrics.spacingXxs),
                  Text(
                    'Earned ${FinanceUiFormatters.formatEtbCents(selected.incomeCents)} · '
                    'Spent ${FinanceUiFormatters.formatEtbCents(selected.expenseCents)}',
                    style: DaywellTypography.withTabularFigures(
                      DaywellTypography.caption1(
                        color: semantic.labelSecondary,
                      ),
                    ),
                  ),
                ],
              );
              final isSingleDay = selected.start.jdn == selected.end.jdn;
              final actionLabel = isSingleDay ? 'View day' : 'View entries';
              final actionCallback = isSingleDay
                  ? (onJumpToSelectedDay ?? onOpenSelectedBucketTransactions)
                  : onOpenSelectedBucketTransactions;
              final btn = actionCallback == null
                  ? const SizedBox.shrink()
                  : DaywellButton.finance(
                      label: actionLabel,
                      variant: DaywellFinanceButtonVariant.tinted,
                      size: DaywellFinanceButtonSize.small,
                      onPressed: actionCallback,
                    );
              if (stack) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    info,
                    if (actionCallback != null) ...[
                      SizedBox(height: metrics.spacingSm),
                      btn,
                    ],
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: info),
                  if (actionCallback != null) ...[
                    SizedBox(width: metrics.spacingSm),
                    btn,
                  ],
                ],
              );
            },
          ),
        ] else ...[
          SizedBox(height: metrics.spacingXs),
          Text(
            period.tabMode == FinanceReportsTabMode.week &&
                    !period.isExtendedRange
                ? 'Tap any day to see details or open that day.'
                : 'Tap any bar to inspect the supporting entries.',
            style: DaywellTypography.caption2(color: semantic.labelTertiary),
          ),
        ],
      ],
    );
  }
}

/// Renders up to 2 explainable, evidence-traceable insights.
class ReportsInsightsSection extends StatelessWidget {
  final List<FinanceReportInsight> insights;
  final ValueChanged<FinanceReportInsight> onTapInsight;

  const ReportsInsightsSection({
    super.key,
    required this.insights,
    required this.onTapInsight,
  });

  @override
  Widget build(BuildContext context) {
    if (insights.isEmpty) return const SizedBox.shrink();
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;

    return DaywellGroupedSection.finance(
      title: 'Key Takeaways',
      children: [
        for (final insight in insights)
          _InsightRow(
            insight: insight,
            semantic: semantic,
            metrics: metrics,
            onTap: insight.action == FinanceInsightAction.none
                ? null
                : () => onTapInsight(insight),
          ),
      ],
    );
  }
}

class _InsightRow extends StatelessWidget {
  final FinanceReportInsight insight;
  final DaywellSemanticColors semantic;
  final DaywellLayoutMetrics metrics;
  final VoidCallback? onTap;

  const _InsightRow({
    required this.insight,
    required this.semantic,
    required this.metrics,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color toneColor) = switch (insight.tone) {
      FinanceInsightTone.positive => (
          DaywellIcons.checkCircleOutline,
          semantic.income,
        ),
      FinanceInsightTone.warning => (
          DaywellIcons.warning,
          semantic.warning,
        ),
      FinanceInsightTone.info => (
          DaywellIcons.infoRounded,
          semantic.tint,
        ),
      FinanceInsightTone.neutral => (
          DaywellIcons.analytics,
          semantic.labelSecondary,
        ),
    };

    final body = Padding(
      padding: EdgeInsets.all(metrics.spacingCompact),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: DaywellIconSize.sm, color: toneColor),
          ),
          SizedBox(width: metrics.spacingSm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  insight.title,
                  style: DaywellTypography.subhead(
                    color: semantic.labelPrimary,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
                SizedBox(height: metrics.spacingXxs),
                Text(
                  insight.body,
                  style: DaywellTypography.footnote(
                    color: semantic.labelSecondary,
                  ),
                ),
                if (insight.actionLabel != null && onTap != null) ...[
                  SizedBox(height: metrics.spacingXs),
                  Text(
                    '${insight.actionLabel} · ${insight.evidenceLabel}',
                    style: DaywellTypography.caption1(
                      color: semantic.tint,
                    ).copyWith(fontWeight: FontWeight.w500),
                  ),
                ],
              ],
            ),
          ),
          if (onTap != null)
            Icon(
              DaywellIcons.chevronRight,
              size: DaywellIconSize.sm,
              color: semantic.labelTertiary,
            ),
        ],
      ),
    );

    if (onTap == null) return body;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
        child: body,
      ),
    );
  }
}

/// Interactive category spending section with expandable list & refund notes.
class ReportsCategoryBreakdownSection extends StatelessWidget {
  final FinanceCategoryReportBundle bundle;
  final bool showAllCategories;
  final VoidCallback onToggleShowAll;
  final ValueChanged<CategorySpendRow> onTapCategory;
  final int initialLimit;
  final String? selectedCategoryId;

  const ReportsCategoryBreakdownSection({
    super.key,
    required this.bundle,
    required this.showAllCategories,
    required this.onToggleShowAll,
    required this.onTapCategory,
    this.initialLimit = 6,
    this.selectedCategoryId,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final rows = bundle.comparisonRows;

    if (rows.isEmpty && bundle.netRefundCategories.isEmpty) {
      return const DaywellGroupedSection.finance(
        title: 'Where Your Money Went',
        showSeparators: false,
        children: [
          DaywellEmptyState.finance(
            icon: DaywellIcons.category,
            message: 'No expenses recorded in this period.',
            compact: true,
          ),
        ],
      );
    }

    final visibleRows = showAllCategories || rows.length <= initialLimit
        ? rows
        : rows.take(initialLimit).toList(growable: false);
    final hiddenCount = rows.length - visibleRows.length;

    return DaywellGroupedSection.finance(
      title: 'Where Your Money Went',
      headerTrailing: Text(
        FinanceUiFormatters.formatEtbCents(bundle.report.totalExpenseCents),
        style: DaywellTypography.withTabularFigures(
          DaywellTypography.footnote(color: semantic.labelSecondary),
        ).copyWith(fontWeight: FontWeight.w600),
      ),
      children: [
        for (final compRow in visibleRows)
          _CategoryRowTile(
            compRow: compRow,
            isSelected: selectedCategoryId == compRow.row.categoryId,
            onTap: () => onTapCategory(compRow.row),
          ),
        if (bundle.netRefundCategories.isNotEmpty)
          Padding(
            padding: EdgeInsets.all(metrics.spacingCompact),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Refunds exceeded spending in:',
                  style: DaywellTypography.caption1(
                    color: semantic.income,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
                SizedBox(height: metrics.spacingXxs),
                for (final credit in bundle.netRefundCategories)
                  Text(
                    '${credit.categoryName}: '
                    '+${FinanceUiFormatters.formatEtbCents(credit.netCreditCents)} net credit',
                    style: DaywellTypography.withTabularFigures(
                      DaywellTypography.caption1(
                        color: semantic.labelSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (rows.length > initialLimit)
          InkWell(
            onTap: onToggleShowAll,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: metrics.spacingCompact,
                  vertical: metrics.spacingSm,
                ),
                child: Text(
                  showAllCategories
                      ? 'Show fewer categories'
                      : 'Show all ${rows.length} categories ($hiddenCount more)',
                  textAlign: TextAlign.center,
                  style: DaywellTypography.footnote(
                    color: semantic.tint,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _CategoryRowTile extends StatelessWidget {
  final FinanceCategoryComparisonRow compRow;
  final bool isSelected;
  final VoidCallback onTap;

  const _CategoryRowTile({
    required this.compRow,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final row = compRow.row;
    final subCount = row.children.length;
    final delta = compRow.delta;

    String? deltaHint;
    if (delta != null && delta.percentageDisplay != null) {
      deltaHint = '${delta.percentageDisplay} vs previous';
    }

    return Material(
      color: isSelected
          ? semantic.tint.withValues(alpha: 0.08)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: metrics.spacingCompact,
              vertical: metrics.spacingSm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DaywellProgressBar.finance(
                  value: row.exactShareRatio.clamp(0.0, 1.0),
                  label: subCount > 0
                      ? '${row.categoryName} ($subCount sub)'
                      : (row.isArchived
                          ? '${row.categoryName} (Archived)'
                          : row.categoryName),
                  valueText:
                      '${FinanceUiFormatters.formatEtbCents(row.rollupCents)} '
                      '(${row.sharePercent}%)',
                ),
                if (deltaHint != null) ...[
                  SizedBox(height: metrics.spacingXxs),
                  Text(
                    deltaHint,
                    style: DaywellTypography.caption2(
                      color: delta!.isPositiveOutcome == true
                          ? semantic.income
                          : (delta.isPositiveOutcome == false
                              ? semantic.warning
                              : semantic.labelTertiary),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Transparent Gregorian Budget Check section (zero fictional ET budgets,
/// uncapped overrun `%` display).
class ReportsBudgetCheckSection extends StatelessWidget {
  final List<FinanceBudgetPeriodGroup> groups;
  final VoidCallback? onOpenPlan;

  const ReportsBudgetCheckSection({
    super.key,
    required this.groups,
    this.onOpenPlan,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;

    if (groups.isEmpty) {
      return DaywellGroupedSection.finance(
        title: 'Budget Check',
        showSeparators: false,
        children: [
          DaywellEmptyState.finance(
            icon: DaywellIcons.pieChart,
            message: 'No Gregorian budgets overlap this period.',
            compact: true,
            actionLabel: onOpenPlan != null ? 'Open Plan' : null,
            onActionPressed: onOpenPlan,
          ),
        ],
      );
    }

    final hasPartial = groups.any((g) => g.isPartialOverlap);

    return DaywellGroupedSection.finance(
      title: 'Budget Check',
      footerText: hasPartial || groups.length > 1
          ? 'Budgets are currently stored by Gregorian month. Overlapping '
              'months are shown separately so totals stay accurate.'
          : null,
      children: [
        for (final group in groups)
          Padding(
            padding: EdgeInsets.all(metrics.spacingCompact),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${group.label} (Gregorian)',
                        style: DaywellTypography.subhead(
                          color: semantic.labelPrimary,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      '${group.rawPercentUsed}%',
                      style: DaywellTypography.withTabularFigures(
                        DaywellTypography.footnote(
                          color: group.totalSpentCents > group.totalLimitCents
                              ? semantic.error
                              : semantic.labelSecondary,
                        ),
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                SizedBox(height: metrics.spacingSm),
                for (var i = 0; i < group.items.length; i++) ...[
                  if (i > 0) SizedBox(height: metrics.spacingSm),
                  DaywellProgressBar.finance(
                    value: group.items[i].barFraction,
                    tone: group.items[i].isOverBudget
                        ? DaywellStatusTone.error
                        : DaywellStatusTone.success,
                    label: group.items[i].categoryName,
                    valueText:
                        '${FinanceUiFormatters.formatEtbCents(group.items[i].spentCents)} / '
                        '${FinanceUiFormatters.formatEtbCents(group.items[i].limitCents)} '
                        '(${group.items[i].rawPercentUsed}%)',
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// Plain-language Savings Vaults & Goals section.
class ReportsSavingsSection extends StatelessWidget {
  final SavingsVaultsReport report;

  const ReportsSavingsSection({
    super.key,
    required this.report,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;

    return DaywellGroupedSection.finance(
      title: 'Savings Vaults & Goals',
      headerTrailing: Text(
        'Vaults: ${FinanceUiFormatters.formatEtbCents(report.totalVaultBalanceCents)}',
        style: DaywellTypography.withTabularFigures(
          DaywellTypography.caption1(color: semantic.labelSecondary),
        ),
      ),
      children: [
        if (report.goals.isEmpty)
          const DaywellEmptyState.finance(
            icon: DaywellIcons.savings,
            message: 'No savings goals configured yet.',
            compact: true,
          )
        else
          for (final goal in report.goals)
            Padding(
              padding: EdgeInsets.all(metrics.spacingCompact),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: metrics.spacingXs,
                    runSpacing: metrics.spacingXs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        goal.title,
                        style: DaywellTypography.subhead(
                          color: semantic.labelPrimary,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                      DaywellStatusBadge.finance(
                        label: goal.isExcludedNonEtbVault
                            ? 'Legacy · Excluded'
                            : goal.status.name,
                        tone: goal.isExcludedNonEtbVault
                            ? DaywellStatusTone.warning
                            : (goal.status == SavingsGoalStatus.completed
                                ? DaywellStatusTone.success
                                : DaywellStatusTone.info),
                        showIcon: false,
                        compact: true,
                      ),
                    ],
                  ),
                  SizedBox(height: metrics.spacingXs),
                  DaywellProgressBar.finance(
                    value: (goal.percentComplete / 100.0).clamp(0.0, 1.0),
                    label: goal.isVaultLinked
                        ? 'Vault: ${goal.linkedAccountName ?? 'Unknown'}'
                        : 'Set aside in cash',
                    valueText:
                        '${FinanceUiFormatters.formatEtbCents(goal.allocatedCents)} / '
                        '${FinanceUiFormatters.formatEtbCents(goal.targetCents)} '
                        '(${goal.percentComplete}%)',
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

/// Honest Financial Planning Outlook distinguishing Actual, Scheduled,
/// Expected, Receivables, Payables, and Uncertain records.
class ReportsPlanningOutlookSection extends StatefulWidget {
  final FinancePlanningOutlook outlook;
  final VoidCallback? onOpenPlan;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;
  final bool compact;

  const ReportsPlanningOutlookSection({
    super.key,
    required this.outlook,
    this.onOpenPlan,
    this.onOpenPeopleBalances,
    this.compact = false,
  });

  @override
  State<ReportsPlanningOutlookSection> createState() =>
      _ReportsPlanningOutlookSectionState();
}

class _ReportsPlanningOutlookSectionState
    extends State<ReportsPlanningOutlookSection> {
  final Set<FinancePlanningBucket> _expandedBuckets = <FinancePlanningBucket>{};

  void _toggleBucket(FinancePlanningBucket bucket) {
    setState(() {
      if (!_expandedBuckets.add(bucket)) {
        _expandedBuckets.remove(bucket);
      }
    });
  }

  VoidCallback? _resolveTapAction(FinancePlanningItem item) {
    final debtId = item.debtId?.trim();
    if (debtId != null &&
        debtId.isNotEmpty &&
        widget.onOpenPeopleBalances != null) {
      return () => widget.onOpenPeopleBalances!(
            partyId: item.partyId,
            debtId: debtId,
          );
    }
    final commitmentId = item.commitmentId?.trim();
    final hasPlanSource =
        (commitmentId != null && commitmentId.isNotEmpty) || item.isRecurring;
    if (hasPlanSource && widget.onOpenPlan != null) {
      return widget.onOpenPlan;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final outlook = widget.outlook;
    final compact = widget.compact;
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final horizonText = FinanceUiFormatters.formatEthiopianDayShort(
      outlook.horizonEnd,
    );

    if (!outlook.hasAnyActionableItems && compact) {
      return const SizedBox.shrink();
    }

    final nonOverdueScheduled = outlook.scheduledOutflows
        .where((i) => !i.isOverdue)
        .take(4)
        .toList(growable: false);

    return DaywellGroupedSection.finance(
      title: 'Planning Outlook',
      headerTrailing: widget.onOpenPlan != null
          ? DaywellButton.finance(
              label: 'Plan',
              variant: DaywellFinanceButtonVariant.plain,
              size: DaywellFinanceButtonSize.small,
              onPressed: widget.onOpenPlan,
            )
          : null,
      footerText: outlook.hasGregorianRecurringRules
          ? 'Note: monthly recurring rules currently advance on Gregorian '
              'calendar dates.'
          : null,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: metrics.spacingCompact,
            vertical: metrics.spacingSm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FinanceMetricRow(
                label: 'Actual cash available now',
                value: FinanceUiFormatters.formatEtbCents(
                  outlook.actualLiquidCashCents,
                ),
                emphasize: true,
              ),
              if (outlook.scheduledOutflows.isNotEmpty)
                FinanceMetricRow(
                  label: 'Scheduled bills (by $horizonText)',
                  value:
                      '-${FinanceUiFormatters.formatEtbCents(outlook.scheduledOutflowTotalCents)}',
                  valueTone: FinanceAmountTone.expense,
                ),
              if (outlook.projectedAfterScheduledCents != null)
                FinanceMetricRow(
                  label: 'If scheduled bills are paid',
                  value: FinanceUiFormatters.formatEtbCents(
                    outlook.projectedAfterScheduledCents!,
                  ),
                  valueColor: outlook.hasScheduledShortfall
                      ? semantic.error
                      : semantic.labelPrimary,
                  showDivider: true,
                ),
              if (compact && outlook.expectedInflows.isNotEmpty)
                FinanceMetricRow(
                  label: 'Expected income (not received yet)',
                  value:
                      '+${FinanceUiFormatters.formatEtbCents(outlook.expectedInflowTotalCents)}',
                  valueColor: semantic.labelSecondary,
                ),
              if (compact && outlook.totalReceivablesCents > 0)
                FinanceMetricRow(
                  label: 'Owed to you (not in cash)',
                  value: FinanceUiFormatters.formatEtbCents(
                    outlook.totalReceivablesCents,
                  ),
                  valueColor: semantic.labelSecondary,
                ),
              if (compact && outlook.totalPayablesCents > 0)
                FinanceMetricRow(
                  label: 'You owe others (total payables)',
                  value: FinanceUiFormatters.formatEtbCents(
                    outlook.totalPayablesCents,
                  ),
                  valueTone: FinanceAmountTone.expense,
                ),
            ],
          ),
        ),
        if (outlook.overdueItems.isNotEmpty)
          _PlanningGroupRows(
            label: 'Overdue (${outlook.overdueItems.length})',
            toneColor: semantic.warning,
            items: outlook.overdueItems.take(compact ? 3 : 6).toList(),
            resolveTapAction: _resolveTapAction,
          ),
        if (!compact && nonOverdueScheduled.isNotEmpty)
          _PlanningGroupRows(
            label: 'Scheduled (${nonOverdueScheduled.length})',
            toneColor: semantic.labelSecondary,
            items: nonOverdueScheduled,
            resolveTapAction: _resolveTapAction,
          ),
        if (!compact && outlook.expectedInflows.isNotEmpty)
          _PlanningExpandableGroup(
            groupKey: const ValueKey<String>(
              'planning_group_expected_inflows',
            ),
            label: 'Expected income (${outlook.expectedInflows.length})',
            subtitle: 'Not received yet · excluded from cash',
            valueText:
                '+${FinanceUiFormatters.formatEtbCents(outlook.expectedInflowTotalCents)}',
            valueColor: semantic.labelSecondary,
            toneColor: semantic.labelSecondary,
            isExpanded: _expandedBuckets.contains(
              FinancePlanningBucket.expected,
            ),
            onToggle: () => _toggleBucket(FinancePlanningBucket.expected),
            items: outlook.expectedInflows,
            resolveTapAction: _resolveTapAction,
          ),
        if (!compact && outlook.receivables.isNotEmpty)
          _PlanningExpandableGroup(
            groupKey: const ValueKey<String>('planning_group_receivables'),
            label: 'Owed to you (${outlook.receivables.length})',
            subtitle: 'Receivables · not in available cash',
            valueText: FinanceUiFormatters.formatEtbCents(
              outlook.totalReceivablesCents,
            ),
            valueColor: semantic.labelSecondary,
            toneColor: semantic.labelSecondary,
            isExpanded: _expandedBuckets.contains(
              FinancePlanningBucket.receivable,
            ),
            onToggle: () => _toggleBucket(FinancePlanningBucket.receivable),
            items: outlook.receivables,
            resolveTapAction: _resolveTapAction,
          ),
        if (!compact && outlook.payables.isNotEmpty)
          _PlanningExpandableGroup(
            groupKey: const ValueKey<String>('planning_group_payables'),
            label: 'You owe others (${outlook.payables.length})',
            subtitle: 'Total active payables',
            valueText: FinanceUiFormatters.formatEtbCents(
              outlook.totalPayablesCents,
            ),
            valueColor: semantic.expense,
            toneColor: semantic.expense,
            isExpanded: _expandedBuckets.contains(
              FinancePlanningBucket.payable,
            ),
            onToggle: () => _toggleBucket(FinancePlanningBucket.payable),
            items: outlook.payables,
            resolveTapAction: _resolveTapAction,
          ),
        if (!compact && outlook.uncertainItems.isNotEmpty)
          _PlanningExpandableGroup(
            groupKey: const ValueKey<String>('planning_group_uncertain'),
            label: 'Needs review (${outlook.uncertainItems.length})',
            subtitle: 'Omitted from totals until verified',
            valueText: '${outlook.uncertainItems.length} item'
                '${outlook.uncertainItems.length == 1 ? '' : 's'}',
            valueColor: semantic.warning,
            toneColor: semantic.warning,
            isExpanded: _expandedBuckets.contains(
              FinancePlanningBucket.uncertain,
            ),
            onToggle: () => _toggleBucket(FinancePlanningBucket.uncertain),
            items: outlook.uncertainItems,
            resolveTapAction: _resolveTapAction,
            showUncertaintyExplicitly: true,
          ),
      ],
    );
  }
}

class _PlanningExpandableGroup extends StatelessWidget {
  final Key groupKey;
  final String label;
  final String subtitle;
  final String valueText;
  final Color valueColor;
  final Color toneColor;
  final bool isExpanded;
  final VoidCallback onToggle;
  final List<FinancePlanningItem> items;
  final VoidCallback? Function(FinancePlanningItem item) resolveTapAction;
  final bool showUncertaintyExplicitly;

  const _PlanningExpandableGroup({
    required this.groupKey,
    required this.label,
    required this.subtitle,
    required this.valueText,
    required this.valueColor,
    required this.toneColor,
    required this.isExpanded,
    required this.onToggle,
    required this.items,
    required this.resolveTapAction,
    this.showUncertaintyExplicitly = false,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          toggled: isExpanded,
          label: '$label, $valueText. ${isExpanded ? 'Hide' : 'Show'} items',
          child: InkWell(
            key: groupKey,
            onTap: onToggle,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: metrics.spacingCompact,
                  vertical: metrics.spacingXs,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            label,
                            style: DaywellTypography.footnote(
                              color: semantic.labelPrimary,
                            ).copyWith(fontWeight: FontWeight.w500),
                          ),
                          Text(
                            subtitle,
                            style: DaywellTypography.caption2(
                              color: semantic.labelTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: metrics.spacingSm),
                    Text(
                      valueText,
                      style: DaywellTypography.withTabularFigures(
                        DaywellTypography.footnote(color: valueColor),
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                    SizedBox(width: metrics.spacingXxs),
                    Icon(
                      isExpanded
                          ? DaywellIcons.expandLess
                          : DaywellIcons.expandMore,
                      size: 18,
                      color: toneColor,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (isExpanded)
          _PlanningGroupRows(
            label: null,
            toneColor: toneColor,
            items: items,
            resolveTapAction: resolveTapAction,
            showUncertaintyExplicitly: showUncertaintyExplicitly,
          ),
      ],
    );
  }
}

class _PlanningGroupRows extends StatelessWidget {
  final String? label;
  final Color toneColor;
  final List<FinancePlanningItem> items;
  final VoidCallback? Function(FinancePlanningItem item) resolveTapAction;
  final bool showUncertaintyExplicitly;

  const _PlanningGroupRows({
    required this.label,
    required this.toneColor,
    required this.items,
    required this.resolveTapAction,
    this.showUncertaintyExplicitly = false,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: metrics.spacingCompact,
        vertical: metrics.spacingXs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (label != null) ...[
            Text(
              label!,
              style: DaywellTypography.caption1(
                color: toneColor,
              ).copyWith(fontWeight: FontWeight.w600),
            ),
          ],
          for (final item in items) _buildItemRow(context, item),
        ],
      ),
    );
  }

  Widget _buildItemRow(BuildContext context, FinancePlanningItem item) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final tapAction = resolveTapAction(item);
    final isUncertain =
        showUncertaintyExplicitly || item.bucket == FinancePlanningBucket.uncertain;
    final reasonText = (item.uncertaintyReason?.trim().isNotEmpty ?? false)
        ? item.uncertaintyReason!.trim()
        : (isUncertain ? 'Needs verification' : null);
    final dateText = item.dueDate != null
        ? FinanceUiFormatters.formatEthiopianDayShort(item.dueDate!)
        : (isUncertain ||
                item.bucket == FinancePlanningBucket.receivable ||
                item.bucket == FinancePlanningBucket.payable
            ? 'No due date'
            : null);

    final metaParts = <String>[
      if (dateText != null) dateText,
      if (reasonText != null && reasonText != dateText) reasonText,
      if (tapAction == null && !isUncertain) 'No linked detail view',
    ];

    final rowContent = ConstrainedBox(
      constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DaywellTypography.footnote(
                    color: semantic.labelPrimary,
                  ),
                ),
                if (metaParts.isNotEmpty)
                  Text(
                    metaParts.join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: DaywellTypography.caption2(
                      color: isUncertain || item.isOverdue
                          ? semantic.warning
                          : semantic.labelTertiary,
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(width: metrics.spacingSm),
          Text(
            FinanceUiFormatters.formatEtbCents(item.amountCents),
            style: DaywellTypography.withTabularFigures(
              DaywellTypography.footnote(
                color: isUncertain
                    ? semantic.labelSecondary
                    : semantic.labelPrimary,
              ),
            ),
          ),
          if (tapAction != null) ...[
            SizedBox(width: metrics.spacingXxs),
            Icon(
              DaywellIcons.chevronRight,
              size: 16,
              color: semantic.labelQuaternary,
            ),
          ],
        ],
      ),
    );

    if (tapAction == null) {
      return Semantics(
        button: false,
        child: rowContent,
      );
    }

    return Semantics(
      button: true,
      child: InkWell(
        onTap: tapAction,
        child: rowContent,
      ),
    );
  }
}

/// Decomposed Cash Movement statement (collapsed inside Detailed Statements).
class ReportsCashMovementStatement extends StatelessWidget {
  final FinanceCashMovementSummary movement;

  const ReportsCashMovementStatement({
    super.key,
    required this.movement,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    return DaywellGroupedSection.finance(
      title: 'Cash Movement (Bank & Cash)',
      cardPadding: EdgeInsets.symmetric(
        horizontal: metrics.spacingCompact,
        vertical: metrics.spacingSm,
      ),
      showSeparators: false,
      footerText: movement.hasDateMismatch
          ? 'Some entries cleared your bank on a different date than when they '
              'occurred, so cash movement may differ from spending.'
          : 'Internal transfers are shown once and excluded from Money Earned '
              'and Money Spent.',
      children: [
        FinanceMetricRow(
          label: 'Ordinary money received',
          value: FinanceUiFormatters.formatEtbCents(
            movement.ordinaryInflowCents,
            includePlusSign: movement.ordinaryInflowCents > 0,
          ),
          valueTone: FinanceAmountTone.income,
        ),
        FinanceMetricRow(
          label: 'Ordinary spending paid',
          value: FinanceUiFormatters.formatEtbCents(
            -movement.ordinaryOutflowCents,
          ),
          valueTone: FinanceAmountTone.expense,
        ),
        if (movement.refundsReceivedCents > 0)
          FinanceMetricRow(
            label: 'Refunds received',
            value: FinanceUiFormatters.formatEtbCents(
              movement.refundsReceivedCents,
              includePlusSign: true,
            ),
            valueTone: FinanceAmountTone.income,
          ),
        if (movement.feesPaidCents > 0)
          FinanceMetricRow(
            label: 'Bank & transfer fees paid',
            value: FinanceUiFormatters.formatEtbCents(-movement.feesPaidCents),
            valueTone: FinanceAmountTone.expense,
          ),
        if (movement.interestReceivedCents > 0)
          FinanceMetricRow(
            label: 'Interest received',
            value: FinanceUiFormatters.formatEtbCents(
              movement.interestReceivedCents,
              includePlusSign: true,
            ),
            valueTone: FinanceAmountTone.income,
          ),
        if (movement.interestPaidCents > 0)
          FinanceMetricRow(
            label: 'Interest paid',
            value: FinanceUiFormatters.formatEtbCents(
              -movement.interestPaidCents,
            ),
            valueTone: FinanceAmountTone.expense,
          ),
        if (movement.internalTransferCents > 0)
          FinanceMetricRow(
            label: 'Transfers between your accounts',
            value: FinanceUiFormatters.formatEtbCents(
              movement.internalTransferCents,
            ),
            valueColor: semantic.labelSecondary,
          ),
        if (movement.vaultTransferToVaultCents > 0)
          FinanceMetricRow(
            label: 'Moved to savings vaults',
            value: FinanceUiFormatters.formatEtbCents(
              -movement.vaultTransferToVaultCents,
            ),
            valueColor: semantic.labelSecondary,
          ),
        if (movement.vaultTransferFromVaultCents > 0)
          FinanceMetricRow(
            label: 'Moved from savings vaults',
            value: FinanceUiFormatters.formatEtbCents(
              movement.vaultTransferFromVaultCents,
              includePlusSign: true,
            ),
            valueColor: semantic.labelSecondary,
          ),
        if (movement.moneyLentCents > 0)
          FinanceMetricRow(
            label: 'Money lent (principal)',
            value: FinanceUiFormatters.formatEtbCents(-movement.moneyLentCents),
            valueColor: semantic.labelSecondary,
          ),
        if (movement.moneyBorrowedCents > 0)
          FinanceMetricRow(
            label: 'Money borrowed (principal)',
            value: FinanceUiFormatters.formatEtbCents(
              movement.moneyBorrowedCents,
              includePlusSign: true,
            ),
            valueColor: semantic.labelSecondary,
          ),
        if (movement.repaymentsCollectedCents > 0)
          FinanceMetricRow(
            label: 'Repayments collected (principal)',
            value: FinanceUiFormatters.formatEtbCents(
              movement.repaymentsCollectedCents,
              includePlusSign: true,
            ),
            valueColor: semantic.labelSecondary,
          ),
        if (movement.repaymentsPaidCents > 0)
          FinanceMetricRow(
            label: 'Debt repaid (principal)',
            value: FinanceUiFormatters.formatEtbCents(
              -movement.repaymentsPaidCents,
            ),
            valueColor: semantic.labelSecondary,
            showDivider: false,
          ),
        FinanceMetricRow(
          label: 'Net change in liquid cash',
          value: FinanceUiFormatters.formatEtbCents(
            movement.netLiquidChangeCents,
            includePlusSign: true,
          ),
          valueColor: movement.netLiquidChangeCents >= 0
              ? semantic.income
              : semantic.expense,
          emphasize: true,
        ),
      ],
    );
  }
}

/// Plain-language Balance Sheet (`What You Own & Owe`).
class ReportsNetWorthStatement extends StatelessWidget {
  final AlignedBalanceSheetReport sheet;

  const ReportsNetWorthStatement({
    super.key,
    required this.sheet,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    return DaywellGroupedSection.finance(
      title: 'What You Own & Owe',
      subtitle: 'As of today · bills horizon through ${sheet.planningPeriodEndIso}',
      cardPadding: EdgeInsets.symmetric(
        horizontal: metrics.spacingCompact,
        vertical: metrics.spacingSm,
      ),
      showSeparators: false,
      children: [
        FinanceMetricRow(
          label: 'Cash, Bank & Mobile Money',
          value: FinanceUiFormatters.formatEtbCents(sheet.liquidCashCents),
          showDivider: true,
        ),
        FinanceMetricRow(
          label: 'Savings Vaults',
          value: FinanceUiFormatters.formatEtbCents(sheet.vaultSavingsCents),
          showDivider: true,
        ),
        if (sheet.prepaidCardCreditCents > 0)
          FinanceMetricRow(
            label: 'Prepaid Card Credit (Included)',
            value: FinanceUiFormatters.formatEtbCents(
              sheet.prepaidCardCreditCents,
            ),
            valueTone: FinanceAmountTone.income,
            showDivider: true,
          ),
        FinanceMetricRow(
          label: 'Owed to You (Receivables)',
          value: FinanceUiFormatters.formatEtbCents(sheet.receivablesCents),
          showDivider: true,
        ),
        FinanceMetricRow(
          label: 'Card Balance Owed',
          value: FinanceUiFormatters.formatEtbCents(
            -sheet.shortTermCreditOwedCents,
          ),
          valueTone: FinanceAmountTone.expense,
          showDivider: true,
        ),
        FinanceMetricRow(
          label: 'Loans to Repay (Payables)',
          value: FinanceUiFormatters.formatEtbCents(-sheet.activePayablesCents),
          valueTone: FinanceAmountTone.expense,
          showDivider: true,
        ),
        FinanceMetricRow(
          label: 'Net Financial Position',
          value: FinanceUiFormatters.formatEtbCents(
            sheet.netFinancialPositionCents,
            includePlusSign: sheet.netFinancialPositionCents > 0,
          ),
          valueColor: sheet.netFinancialPositionCents >= 0
              ? semantic.income
              : semantic.expense,
          emphasize: true,
        ),
      ],
    );
  }
}

/// Account Balances statement preserving `Account Balances (ETB)` heading.
class ReportsAccountBalancesStatement extends StatelessWidget {
  final AccountBalancesReport report;

  const ReportsAccountBalancesStatement({
    super.key,
    required this.report,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hasAnyActive = report.liquidAccounts.isNotEmpty ||
        report.vaultAccounts.isNotEmpty ||
        report.creditCardAccounts.isNotEmpty;

    return DaywellGroupedSection.finance(
      title: 'Account Balances (ETB)',
      headerTrailing: report.archivedCount > 0
          ? DaywellStatusBadge.finance(
              label: '${report.archivedCount} Archived',
              tone: DaywellStatusTone.info,
              showIcon: false,
              compact: true,
            )
          : null,
      cardPadding: EdgeInsets.symmetric(
        horizontal: metrics.spacingCompact,
        vertical: metrics.spacingSm,
      ),
      showSeparators: false,
      children: [
        if (!hasAnyActive && report.nonEtbReviewAccounts.isEmpty)
          const DaywellEmptyState.finance(
            icon: DaywellIcons.wallet,
            message: 'No active ETB accounts configured.',
            compact: true,
          )
        else ...[
          if (report.liquidAccounts.isNotEmpty) ...[
            FinanceMetricRow(
              label: 'Liquid Accounts',
              value: FinanceUiFormatters.formatEtbCents(
                report.liquidTotalCents,
              ),
              emphasize: true,
            ),
            for (final acc in report.liquidAccounts)
              FinanceMetricRow(
                label: '  ${acc.name} '
                    '(${FinanceUiFormatters.accountSubTypeLabel(acc.subType)})',
                value: FinanceUiFormatters.formatEtbCents(acc.balanceCents),
              ),
          ],
          if (report.vaultAccounts.isNotEmpty) ...[
            FinanceMetricRow(
              label: 'Savings Vaults',
              value: FinanceUiFormatters.formatEtbCents(
                report.vaultTotalCents,
              ),
              emphasize: true,
            ),
            for (final acc in report.vaultAccounts)
              FinanceMetricRow(
                label: '  ${acc.name}',
                value: FinanceUiFormatters.formatEtbCents(acc.balanceCents),
              ),
          ],
          if (report.creditCardAccounts.isNotEmpty) ...[
            FinanceMetricRow(
              label: 'Credit Cards',
              value: 'Owed '
                  '${FinanceUiFormatters.formatEtbCents(report.creditCardOwedTotalCents)}',
              emphasize: true,
            ),
            for (final acc in report.creditCardAccounts)
              FinanceMetricRow(
                label: '  ${acc.name}',
                value: acc.prepaidCents > 0
                    ? 'Prepaid +${FinanceUiFormatters.formatEtbCents(acc.prepaidCents)}'
                    : 'Owed ${FinanceUiFormatters.formatEtbCents(acc.owedCents)}',
                valueColor: acc.owedCents > 0
                    ? semantic.expense
                    : semantic.income,
              ),
          ],
          if (report.nonEtbReviewAccounts.isNotEmpty) ...[
            SizedBox(height: metrics.spacingSm),
            Text(
              'Legacy non-ETB accounts (read-only, excluded from totals):',
              style: DaywellTypography.caption1(color: semantic.warning),
            ),
            for (final acc in report.nonEtbReviewAccounts)
              FinanceMetricRow(
                label: '${acc.name} (${acc.currencyCode})',
                value: FinanceUiFormatters.formatCurrencyCents(
                  acc.balanceCents,
                  currencyCode: acc.currencyCode,
                ),
                valueColor: semantic.labelSecondary,
              ),
          ],
        ],
      ],
    );
  }
}

/// Compact activity preview section (`Today` full list / `Week` largest items).
class ReportsActivitySection extends StatelessWidget {
  final String title;
  final List<UnifiedTransactionViewModel> items;
  final FinanceController controller;
  final VoidCallback? onOpenSmsDrafts;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;
  final VoidCallback? onViewAll;
  final String? viewAllLabel;
  final Widget? emptyState;

  const ReportsActivitySection({
    super.key,
    required this.title,
    required this.items,
    required this.controller,
    this.onOpenSmsDrafts,
    this.onOpenPeopleBalances,
    this.onViewAll,
    this.viewAllLabel,
    this.emptyState,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      if (emptyState == null) return const SizedBox.shrink();
      return DaywellGroupedSection.finance(
        title: title,
        showSeparators: false,
        children: [emptyState!],
      );
    }

    return DaywellGroupedSection.finance(
      title: title,
      headerTrailing: (onViewAll != null && viewAllLabel != null)
          ? DaywellButton.finance(
              label: viewAllLabel!,
              variant: DaywellFinanceButtonVariant.plain,
              size: DaywellFinanceButtonSize.small,
              onPressed: onViewAll,
            )
          : null,
      separatorIndent: DaywellGroupedSection.leadingIconSeparatorIndent(
        context,
        leadingWidth: 30.0,
      ),
      children: [
        for (final vm in items)
          ReportsTransactionRow(
            vm: vm,
            controller: controller,
            onOpenSmsDrafts: onOpenSmsDrafts,
            onOpenPeopleBalances: onOpenPeopleBalances,
          ),
      ],
    );
  }
}
