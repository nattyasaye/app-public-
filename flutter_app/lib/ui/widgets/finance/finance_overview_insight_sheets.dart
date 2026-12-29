import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../application/finance/finance_overview_snapshot.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../screens/finance/finance_formatters.dart';
import '../shared_ui_widgets.dart';
import 'finance_shared_widgets.dart';
import 'finance_transaction_detail_sheet.dart';

export '../../../application/finance/finance_overview_snapshot.dart'
    show FinanceOverviewTrendBucket, buildOverviewTrendBuckets;

/// Shared period options surfaced inside Overview and insight sheets.
const List<DaywellSegmentOption<ReportPeriodMode>>
    overviewPeriodSegmentOptions = <DaywellSegmentOption<ReportPeriodMode>>[
  DaywellSegmentOption<ReportPeriodMode>(
    value: ReportPeriodMode.thisMonth,
    label: 'Month',
    semanticLabel: 'This month',
  ),
  DaywellSegmentOption<ReportPeriodMode>(
    value: ReportPeriodMode.ethiopianMonth,
    label: 'ET Month',
    semanticLabel: 'Ethiopian month',
  ),
  DaywellSegmentOption<ReportPeriodMode>(
    value: ReportPeriodMode.last30Days,
    label: '30 Days',
    semanticLabel: 'Last 30 days',
  ),
  DaywellSegmentOption<ReportPeriodMode>(
    value: ReportPeriodMode.thisYear,
    label: 'Year',
    semanticLabel: 'This year',
  ),
];

/// Display row for Spending Breakdown cards and sheets (supports `"Other"`).
@immutable
class FinanceSpendingDisplayRow {
  final String id;
  final String label;
  final int amountCents;
  final int sharePercent;
  final double exactShareRatio;
  final bool isOther;
  final Set<String> categoryIds;

  const FinanceSpendingDisplayRow({
    required this.id,
    required this.label,
    required this.amountCents,
    required this.sharePercent,
    required this.exactShareRatio,
    required this.categoryIds,
    this.isOther = false,
  });
}

/// Builds concise top-N categories plus an accurate `"Other"` remainder row.
List<FinanceSpendingDisplayRow> buildOverviewSpendingDisplayRows({
  required CanonicalCategorySpendReport report,
  int maxTopCategories = 4,
}) {
  if (report.rows.isEmpty) return const <FinanceSpendingDisplayRow>[];

  final safeMax = math.max(1, maxTopCategories);
  final totalCents = report.totalExpenseCents > 0
      ? report.totalExpenseCents
      : report.rows.fold<int>(0, (sum, r) => sum + r.rollupCents);

  if (report.rows.length <= safeMax) {
    return <FinanceSpendingDisplayRow>[
      for (final row in report.rows)
        FinanceSpendingDisplayRow(
          id: row.categoryId,
          label: row.categoryName,
          amountCents: row.rollupCents,
          sharePercent: row.sharePercent,
          exactShareRatio: row.exactShareRatio.clamp(0.0, 1.0),
          categoryIds: _collectCategorySubtreeIds(row),
        ),
    ];
  }

  final topRows = report.rows.take(safeMax).toList(growable: false);
  final remainderRows = report.rows.skip(safeMax).toList(growable: false);
  final otherCents =
      remainderRows.fold<int>(0, (sum, r) => sum + r.rollupCents);
  final otherIds = <String>{
    for (final r in remainderRows) ..._collectCategorySubtreeIds(r),
  };
  final otherRatio =
      totalCents > 0 ? (otherCents / totalCents).clamp(0.0, 1.0) : 0.0;
  final otherPercent = (otherRatio * 100).round();

  return <FinanceSpendingDisplayRow>[
    for (final row in topRows)
      FinanceSpendingDisplayRow(
        id: row.categoryId,
        label: row.categoryName,
        amountCents: row.rollupCents,
        sharePercent: row.sharePercent,
        exactShareRatio: row.exactShareRatio.clamp(0.0, 1.0),
        categoryIds: _collectCategorySubtreeIds(row),
      ),
    if (otherCents > 0)
      FinanceSpendingDisplayRow(
        id: '__other__',
        label: 'Other',
        amountCents: otherCents,
        sharePercent: otherPercent,
        exactShareRatio: otherRatio,
        isOther: true,
        categoryIds: otherIds,
      ),
  ];
}

Set<String> _collectCategorySubtreeIds(CategorySpendRow row) {
  final ids = <String>{row.categoryId};
  for (final child in row.children) {
    ids.addAll(_collectCategorySubtreeIds(child));
  }
  return ids;
}

/// Filters active ETB transactions inside `[startIso, endIso]`, optionally
/// restricted to expense-bearing categories (including `expenseRefund` entries
/// so drill-downs match net category spending while excluding internal
/// transfers and unrelated inflows).
List<UnifiedTransactionViewModel> filterOverviewTransactions({
  required List<UnifiedTransactionViewModel> viewModels,
  required String startIso,
  required String endIso,
  Set<String>? categoryIds,
  bool expensesOnly = false,
}) {
  final filtered = viewModels.where((vm) {
    if (!vm.isEtb || vm.isVoided || vm.isSuperseded) return false;
    if (vm.occurrenceDate.compareTo(startIso) < 0 ||
        vm.occurrenceDate.compareTo(endIso) > 0) {
      return false;
    }
    if (expensesOnly) {
      final isRefund =
          vm.transactionType == UnifiedTransactionType.expenseRefund ||
              vm.isRefundEntry;
      if (vm.direction == UnifiedFinancialDirection.internalTransfer ||
          (!isRefund && vm.direction == UnifiedFinancialDirection.inflow)) {
        return false;
      }
      final isExpenseType = isRefund ||
          vm.transactionType == UnifiedTransactionType.expense ||
          vm.transactionType == UnifiedTransactionType.manualSplitExpense ||
          vm.transactionType == UnifiedTransactionType.smsSplitExpense ||
          vm.transactionType == UnifiedTransactionType.thirdPartyPaidExpense ||
          vm.transactionType ==
              UnifiedTransactionType.receivableSettledExpense ||
          vm.transactionType == UnifiedTransactionType.commitmentPayment ||
          (vm.personalExpenseCents != null && vm.personalExpenseCents! > 0);
      if (!isExpenseType) return false;
    }
    if (categoryIds != null && categoryIds.isNotEmpty) {
      final matchesMain =
          vm.categoryId != null && categoryIds.contains(vm.categoryId);
      final matchesFee =
          vm.feeCategoryId != null && categoryIds.contains(vm.feeCategoryId);
      if (!matchesMain && !matchesFee) return false;
    }
    return true;
  }).toList(growable: false)
    ..sort((a, b) {
      final dateCmp = b.occurrenceDate.compareTo(a.occurrenceDate);
      if (dateCmp != 0) return dateCmp;
      return b.createdAt.compareTo(a.createdAt);
    });
  return filtered;
}

// =============================================================================
// 1. Cash Flow Detail Sheet
// =============================================================================

/// Majority-screen interactive Cash Flow detail sheet for Overview.
class FinanceCashFlowSheet extends StatefulWidget {
  final FinanceController controller;
  final ScrollController scrollController;
  final ReportPeriodMode? initialPeriodMode;
  final VoidCallback? onOpenReports;
  final VoidCallback? onOpenSmsDrafts;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;

  const FinanceCashFlowSheet({
    super.key,
    required this.controller,
    required this.scrollController,
    this.initialPeriodMode,
    this.onOpenReports,
    this.onOpenSmsDrafts,
    this.onOpenPeopleBalances,
  });

  static const ValueKey<String> sheetKey =
      ValueKey<String>('finance_overview_cashflow_sheet');
  static const ValueKey<String> openReportsButtonKey =
      ValueKey<String>('finance_overview_cashflow_open_reports_btn');

  static Future<void> show(
    BuildContext context, {
    required FinanceController controller,
    ReportPeriodMode? initialPeriodMode,
    VoidCallback? onOpenReports,
    VoidCallback? onOpenSmsDrafts,
    void Function({String? partyId, String? debtId})? onOpenPeopleBalances,
  }) async {
    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.large,
      initialChildSize: 0.82,
      minChildSize: 0.55,
      maxChildSize: 0.92,
      scrollableBuilder: (BuildContext sheetCtx, ScrollController scroll) {
        return FinanceCashFlowSheet(
          controller: controller,
          scrollController: scroll,
          initialPeriodMode: initialPeriodMode,
          onOpenReports: onOpenReports,
          onOpenSmsDrafts: onOpenSmsDrafts,
          onOpenPeopleBalances: onOpenPeopleBalances,
        );
      },
    );
  }

  @override
  State<FinanceCashFlowSheet> createState() => _FinanceCashFlowSheetState();
}

class _FinanceCashFlowSheetState extends State<FinanceCashFlowSheet> {
  late ReportPeriodMode _periodMode;

  @override
  void initState() {
    super.initState();
    _periodMode = normalizeOverviewPeriodMode(
      widget.initialPeriodMode ?? widget.controller.state.overviewPeriodMode,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, _) {
        final state = widget.controller.state;
        final semantic = context.daywellColors;
        final metrics = context.daywellMetrics;
        final hairline = context.daywellHairline;

        final periodSnapshot = widget.controller.overviewCache.periodSnapshot(
          state,
          mode: _periodMode,
        );
        final period = periodSnapshot.period;
        final report = periodSnapshot.comparison;
        final buckets = periodSnapshot.buckets;
        final hasTrendActivity = buckets.any((b) => b.hasActivity);
        final hasPreviousData = report.previousOccurrence.incomeCents > 0 ||
            report.previousOccurrence.expenseCents > 0;

        final allVms = widget.controller.overviewCache
            .presentedTransactions(state)
            .allViewModels;
        final periodEntries = filterOverviewTransactions(
          viewModels: allVms,
          startIso: period.currentStart,
          endIso: period.currentEnd,
        );
        final visibleEntries = periodEntries.take(25).toList(growable: false);

        final income = math.max(0, report.currentOccurrence.incomeCents);
        final expense = math.max(0, report.currentOccurrence.expenseCents);
        final net = report.currentOccurrence.netCashflowCents;
        final peak = math.max(income, expense);

        return ListView(
          key: FinanceCashFlowSheet.sheetKey,
          controller: widget.scrollController,
          padding: EdgeInsets.fromLTRB(
            metrics.screenMarginHorizontal,
            metrics.spacingXxs,
            metrics.screenMarginHorizontal,
            metrics.spacingXl,
          ),
          children: [
            _InsightSheetHeader(
              title: 'Cash Flow',
              subtitle: FinanceUiFormatters.formatReportPeriodLabel(period),
              onClose: () => Navigator.of(context).pop(),
            ),
            SizedBox(height: metrics.spacingCompact),
            DaywellSegmentedControl<ReportPeriodMode>.finance(
              options: overviewPeriodSegmentOptions,
              selectedValue: _periodMode,
              semanticLabel: 'Cash flow period',
              onChanged: (mode) {
                setState(() => _periodMode = mode);
              },
            ),
            SizedBox(height: metrics.spacingMd),
            DaywellCard.finance(
              padding: EdgeInsets.all(metrics.spacingMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (peak > 0) ...[
                    _InsightComparisonBar(
                      label: 'Income',
                      valueText: FinanceUiFormatters.formatEtbCents(income),
                      ratio: income / peak,
                      barColor: semantic.income,
                      valueColor: semantic.income,
                    ),
                    SizedBox(height: metrics.spacingSm),
                    _InsightComparisonBar(
                      label: 'Expenses',
                      valueText: FinanceUiFormatters.formatEtbCents(expense),
                      ratio: expense / peak,
                      barColor: semantic.expense,
                      valueColor: semantic.expense,
                    ),
                  ] else ...[
                    FinanceMetricRow(
                      label: 'Income',
                      value: FinanceUiFormatters.formatEtbCents(income),
                      valueTone: FinanceAmountTone.income,
                    ),
                    FinanceMetricRow(
                      label: 'Expenses',
                      value: FinanceUiFormatters.formatEtbCents(expense),
                      valueTone: FinanceAmountTone.expense,
                    ),
                  ],
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: metrics.spacingSm),
                    child: Divider(
                      height: hairline,
                      thickness: hairline,
                      color: semantic.separator.withValues(alpha: 0.65),
                    ),
                  ),
                  FinanceMetricRow(
                    label: 'Net Cash Flow',
                    value: FinanceUiFormatters.formatEtbCents(
                      net,
                      includePlusSign: true,
                    ),
                    valueColor: net >= 0 ? semantic.income : semantic.error,
                    emphasize: true,
                  ),
                  if (hasPreviousData) ...[
                    SizedBox(height: metrics.spacingXs),
                    Text(
                      'vs ${period.baselineLabel}: '
                      'Income ${report.occurrenceIncome.percentageDisplay} · '
                      'Expenses ${report.occurrenceExpense.percentageDisplay}',
                      style: DaywellTypography.withTabularFigures(
                        DaywellTypography.caption1(
                          color: semantic.labelSecondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (hasTrendActivity) ...[
              SizedBox(height: metrics.spacingMd),
              const _InsightSectionLabel(title: 'Period Trend'),
              SizedBox(height: metrics.spacingXs),
              DaywellCard.finance(
                padding: EdgeInsets.all(metrics.spacingMd),
                child: FinanceOverviewTrendChart(
                  buckets: buckets,
                  selectedIndex: null,
                ),
              ),
            ],
            SizedBox(height: metrics.spacingMd),
            _InsightSectionLabel(
              title: 'Transactions',
              trailing: periodEntries.length > visibleEntries.length
                  ? 'Showing ${visibleEntries.length} of ${periodEntries.length}'
                  : '${periodEntries.length}',
            ),
            SizedBox(height: metrics.spacingXs),
            if (visibleEntries.isEmpty)
              const DaywellEmptyState.finance(
                icon: DaywellIcons.receipt,
                message: 'No transactions in this period',
                compact: true,
                grouped: true,
              )
            else
              DaywellGroupedSection.finance(
                separatorIndent:
                    DaywellGroupedSection.leadingIconSeparatorIndent(
                  context,
                  leadingWidth: 30.0,
                ),
                children: [
                  for (final vm in visibleEntries)
                    FinanceTransactionRow(
                      vm: vm,
                      controller: widget.controller,
                      onOpenSmsDrafts: widget.onOpenSmsDrafts,
                      onOpenPeopleBalances: widget.onOpenPeopleBalances,
                    ),
                ],
              ),
            if (widget.onOpenReports != null) ...[
              SizedBox(height: metrics.spacingMd),
              DaywellButton.finance(
                key: FinanceCashFlowSheet.openReportsButtonKey,
                label: 'Open Full Reports',
                leadingIcon: DaywellIcons.analytics,
                variant: DaywellFinanceButtonVariant.tinted,
                fullWidth: true,
                size: DaywellFinanceButtonSize.large,
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onOpenReports!();
                },
              ),
            ],
          ],
        );
      },
    );
  }
}

// =============================================================================
// 2. Spending Breakdown Detail Sheet
// =============================================================================

/// Majority-screen interactive Spending Breakdown sheet with category filter
/// and clear navigation to Reports.
class FinanceSpendingBreakdownSheet extends StatefulWidget {
  final FinanceController controller;
  final ScrollController scrollController;
  final ReportPeriodMode? initialPeriodMode;
  final String? initialSelectedRowId;
  final VoidCallback? onOpenReports;
  final VoidCallback? onOpenSmsDrafts;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;

  const FinanceSpendingBreakdownSheet({
    super.key,
    required this.controller,
    required this.scrollController,
    this.initialPeriodMode,
    this.initialSelectedRowId,
    this.onOpenReports,
    this.onOpenSmsDrafts,
    this.onOpenPeopleBalances,
  });

  static const ValueKey<String> sheetKey =
      ValueKey<String>('finance_overview_spending_sheet');
  static const ValueKey<String> openReportsButtonKey =
      ValueKey<String>('finance_overview_spending_open_reports_btn');

  static ValueKey<String> categoryRowKey(String id) =>
      ValueKey<String>('finance_overview_spending_sheet_cat_$id');

  static Future<void> show(
    BuildContext context, {
    required FinanceController controller,
    ReportPeriodMode? initialPeriodMode,
    String? initialSelectedRowId,
    VoidCallback? onOpenReports,
    VoidCallback? onOpenSmsDrafts,
    void Function({String? partyId, String? debtId})? onOpenPeopleBalances,
  }) async {
    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.large,
      initialChildSize: 0.82,
      minChildSize: 0.55,
      maxChildSize: 0.92,
      scrollableBuilder: (BuildContext sheetCtx, ScrollController scroll) {
        return FinanceSpendingBreakdownSheet(
          controller: controller,
          scrollController: scroll,
          initialPeriodMode: initialPeriodMode,
          initialSelectedRowId: initialSelectedRowId,
          onOpenReports: onOpenReports,
          onOpenSmsDrafts: onOpenSmsDrafts,
          onOpenPeopleBalances: onOpenPeopleBalances,
        );
      },
    );
  }

  @override
  State<FinanceSpendingBreakdownSheet> createState() =>
      _FinanceSpendingBreakdownSheetState();
}

class _FinanceSpendingBreakdownSheetState
    extends State<FinanceSpendingBreakdownSheet> {
  late ReportPeriodMode _periodMode;
  String? _selectedRowId;

  @override
  void initState() {
    super.initState();
    _periodMode = normalizeOverviewPeriodMode(
      widget.initialPeriodMode ?? widget.controller.state.overviewPeriodMode,
    );
    _selectedRowId = widget.initialSelectedRowId;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, _) {
        final state = widget.controller.state;
        final semantic = context.daywellColors;
        final metrics = context.daywellMetrics;

        final periodSnapshot = widget.controller.overviewCache.periodSnapshot(
          state,
          mode: _periodMode,
        );
        final period = periodSnapshot.period;
        final categoryReport = periodSnapshot.categorySpend;
        final comparison = periodSnapshot.comparison;

        final displayRows = buildOverviewSpendingDisplayRows(
          report: categoryReport,
          maxTopCategories: 6,
        );
        FinanceSpendingDisplayRow? activeSelection;
        if (_selectedRowId != null) {
          for (final row in displayRows) {
            if (row.id == _selectedRowId) {
              activeSelection = row;
              break;
            }
          }
        }

        final allVms = widget.controller.overviewCache
            .presentedTransactions(state)
            .allViewModels;
        final entries = filterOverviewTransactions(
          viewModels: allVms,
          startIso: period.currentStart,
          endIso: period.currentEnd,
          expensesOnly: true,
          categoryIds: activeSelection?.categoryIds,
        );
        final visibleEntries = entries.take(25).toList(growable: false);
        final hasPreviousExpenses =
            comparison.previousOccurrence.expenseCents > 0;

        return ListView(
          key: FinanceSpendingBreakdownSheet.sheetKey,
          controller: widget.scrollController,
          padding: EdgeInsets.fromLTRB(
            metrics.screenMarginHorizontal,
            metrics.spacingXxs,
            metrics.screenMarginHorizontal,
            metrics.spacingXl,
          ),
          children: [
            _InsightSheetHeader(
              title: 'Spending Breakdown',
              subtitle: FinanceUiFormatters.formatReportPeriodLabel(period),
              onClose: () => Navigator.of(context).pop(),
            ),
            SizedBox(height: metrics.spacingCompact),
            DaywellSegmentedControl<ReportPeriodMode>.finance(
              options: overviewPeriodSegmentOptions,
              selectedValue: _periodMode,
              semanticLabel: 'Spending period',
              onChanged: (mode) {
                setState(() {
                  _periodMode = mode;
                  _selectedRowId = null;
                });
              },
            ),
            SizedBox(height: metrics.spacingMd),
            DaywellCard.finance(
              padding: EdgeInsets.all(metrics.spacingMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Total Expenses',
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ),
                  ),
                  SizedBox(height: metrics.spacingXxs),
                  FinanceAmountText(
                    text: FinanceUiFormatters.formatEtbCents(
                      categoryReport.totalExpenseCents,
                    ),
                    isHero: true,
                    maxLines: 2,
                    color: semantic.labelPrimary,
                  ),
                  if (hasPreviousExpenses) ...[
                    SizedBox(height: metrics.spacingXxs),
                    Text(
                      '${comparison.occurrenceExpense.percentageDisplay} vs '
                      '${period.baselineLabel}',
                      style: DaywellTypography.withTabularFigures(
                        DaywellTypography.caption1(
                          color: semantic.labelSecondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(height: metrics.spacingMd),
            _InsightSectionLabel(
              title: 'Categories',
              trailing:
                  activeSelection != null ? 'Tap to clear' : 'Tap to filter',
            ),
            SizedBox(height: metrics.spacingXs),
            if (displayRows.isEmpty)
              const DaywellEmptyState.finance(
                icon: DaywellIcons.pieChart,
                message: 'No expenses in this period',
                subtitle: 'Transfers are excluded from spending totals.',
                compact: true,
                grouped: true,
              )
            else
              DaywellCard.finance(
                padding: EdgeInsets.all(metrics.spacingSm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < displayRows.length; i++) ...[
                      if (i > 0) SizedBox(height: metrics.spacingXxs),
                      _buildCategoryRow(context, displayRows[i]),
                    ],
                  ],
                ),
              ),
            SizedBox(height: metrics.spacingMd),
            _InsightSectionLabel(
              title: activeSelection != null
                  ? '${activeSelection.label} Expenses'
                  : 'Expense Transactions',
              trailing: entries.length > visibleEntries.length
                  ? 'Showing ${visibleEntries.length} of ${entries.length}'
                  : '${entries.length}',
            ),
            SizedBox(height: metrics.spacingXs),
            if (visibleEntries.isEmpty)
              DaywellEmptyState.finance(
                icon: DaywellIcons.receipt,
                message: activeSelection != null
                    ? 'No matching entries for ${activeSelection.label}'
                    : 'No expense transactions in this period',
                compact: true,
                grouped: true,
              )
            else
              DaywellGroupedSection.finance(
                separatorIndent:
                    DaywellGroupedSection.leadingIconSeparatorIndent(
                  context,
                  leadingWidth: 30.0,
                ),
                children: [
                  for (final vm in visibleEntries)
                    FinanceTransactionRow(
                      vm: vm,
                      controller: widget.controller,
                      onOpenSmsDrafts: widget.onOpenSmsDrafts,
                      onOpenPeopleBalances: widget.onOpenPeopleBalances,
                    ),
                ],
              ),
            if (widget.onOpenReports != null) ...[
              SizedBox(height: metrics.spacingMd),
              DaywellButton.finance(
                key: FinanceSpendingBreakdownSheet.openReportsButtonKey,
                label: 'Open Full Reports',
                leadingIcon: DaywellIcons.analytics,
                variant: DaywellFinanceButtonVariant.tinted,
                fullWidth: true,
                size: DaywellFinanceButtonSize.large,
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onOpenReports!();
                },
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildCategoryRow(
    BuildContext context,
    FinanceSpendingDisplayRow row,
  ) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final isSelected = _selectedRowId == row.id;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final valueText = '${FinanceUiFormatters.formatEtbCents(row.amountCents)} '
        '(${row.sharePercent}%)';

    return Semantics(
      button: true,
      selected: isSelected,
      label: '${row.label}: $valueText',
      child: Material(
        color: isSelected
            ? semantic.tint.withValues(alpha: isDark ? 0.18 : 0.10)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(metrics.smallRadius),
        child: InkWell(
          key: FinanceSpendingBreakdownSheet.categoryRowKey(row.id),
          borderRadius: BorderRadius.circular(metrics.smallRadius),
          onTap: () => setState(() {
            _selectedRowId = isSelected ? null : row.id;
          }),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: metrics.spacingXs,
                vertical: metrics.spacingXs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: DaywellProgressBar.finance(
                      value: row.exactShareRatio,
                      label: row.label,
                      valueText: valueText,
                      tone: row.isOther ? DaywellStatusTone.info : null,
                    ),
                  ),
                  if (isSelected) ...[
                    SizedBox(width: metrics.spacingXs),
                    Icon(
                      DaywellIcons.check,
                      size: DaywellIconSize.xs,
                      color: semantic.tint,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// 3. Financial Trend Detail Sheet
// =============================================================================

/// Majority-screen interactive Financial Trend sheet with selectable period
/// buckets and matching transaction drilldown.
class FinanceTrendSheet extends StatefulWidget {
  final FinanceController controller;
  final ScrollController scrollController;
  final ReportPeriodMode? initialPeriodMode;
  final int? initialSelectedBucketIndex;
  final VoidCallback? onOpenReports;
  final VoidCallback? onOpenSmsDrafts;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;

  const FinanceTrendSheet({
    super.key,
    required this.controller,
    required this.scrollController,
    this.initialPeriodMode,
    this.initialSelectedBucketIndex,
    this.onOpenReports,
    this.onOpenSmsDrafts,
    this.onOpenPeopleBalances,
  });

  static const ValueKey<String> sheetKey =
      ValueKey<String>('finance_overview_trend_sheet');
  static const ValueKey<String> openReportsButtonKey =
      ValueKey<String>('finance_overview_trend_open_reports_btn');

  static ValueKey<String> barKey(int index) =>
      ValueKey<String>('finance_overview_trend_bar_$index');

  static Future<void> show(
    BuildContext context, {
    required FinanceController controller,
    ReportPeriodMode? initialPeriodMode,
    int? initialSelectedBucketIndex,
    VoidCallback? onOpenReports,
    VoidCallback? onOpenSmsDrafts,
    void Function({String? partyId, String? debtId})? onOpenPeopleBalances,
  }) async {
    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.large,
      initialChildSize: 0.82,
      minChildSize: 0.55,
      maxChildSize: 0.92,
      scrollableBuilder: (BuildContext sheetCtx, ScrollController scroll) {
        return FinanceTrendSheet(
          controller: controller,
          scrollController: scroll,
          initialPeriodMode: initialPeriodMode,
          initialSelectedBucketIndex: initialSelectedBucketIndex,
          onOpenReports: onOpenReports,
          onOpenSmsDrafts: onOpenSmsDrafts,
          onOpenPeopleBalances: onOpenPeopleBalances,
        );
      },
    );
  }

  @override
  State<FinanceTrendSheet> createState() => _FinanceTrendSheetState();
}

class _FinanceTrendSheetState extends State<FinanceTrendSheet> {
  late ReportPeriodMode _periodMode;
  int? _selectedBucketIndex;

  @override
  void initState() {
    super.initState();
    _periodMode = normalizeOverviewPeriodMode(
      widget.initialPeriodMode ?? widget.controller.state.overviewPeriodMode,
    );
    _selectedBucketIndex = widget.initialSelectedBucketIndex;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, _) {
        final state = widget.controller.state;
        final semantic = context.daywellColors;
        final metrics = context.daywellMetrics;

        final periodSnapshot = widget.controller.overviewCache.periodSnapshot(
          state,
          mode: _periodMode,
        );
        final period = periodSnapshot.period;
        final comparison = periodSnapshot.comparison;
        final buckets = periodSnapshot.buckets;
        FinanceOverviewTrendBucket? selectedBucket;
        if (_selectedBucketIndex != null &&
            _selectedBucketIndex! >= 0 &&
            _selectedBucketIndex! < buckets.length) {
          selectedBucket = buckets[_selectedBucketIndex!];
        }

        final hasPreviousData = comparison.previousOccurrence.incomeCents > 0 ||
            comparison.previousOccurrence.expenseCents > 0;
        final hasAnyActivity = buckets.any((b) => b.hasActivity);

        final rangeStart =
            selectedBucket?.start.toIsoString() ?? period.currentStart;
        final rangeEnd = selectedBucket?.end.toIsoString() ?? period.currentEnd;
        final allVms = widget.controller.overviewCache
            .presentedTransactions(state)
            .allViewModels;
        final entries = filterOverviewTransactions(
          viewModels: allVms,
          startIso: rangeStart,
          endIso: rangeEnd,
        );
        final visibleEntries = entries.take(25).toList(growable: false);

        return ListView(
          key: FinanceTrendSheet.sheetKey,
          controller: widget.scrollController,
          padding: EdgeInsets.fromLTRB(
            metrics.screenMarginHorizontal,
            metrics.spacingXxs,
            metrics.screenMarginHorizontal,
            metrics.spacingXl,
          ),
          children: [
            _InsightSheetHeader(
              title: 'Financial Trend',
              subtitle: FinanceUiFormatters.formatReportPeriodLabel(period),
              onClose: () => Navigator.of(context).pop(),
            ),
            SizedBox(height: metrics.spacingCompact),
            DaywellSegmentedControl<ReportPeriodMode>.finance(
              options: overviewPeriodSegmentOptions,
              selectedValue: _periodMode,
              semanticLabel: 'Trend period',
              onChanged: (mode) {
                setState(() {
                  _periodMode = mode;
                  _selectedBucketIndex = null;
                });
              },
            ),
            SizedBox(height: metrics.spacingMd),
            if (!hasAnyActivity)
              const DaywellEmptyState.finance(
                icon: DaywellIcons.analytics,
                message: 'No trend data for this period',
                subtitle:
                    'Record income or expenses to see cash flow over time.',
                compact: true,
                grouped: true,
              )
            else ...[
              DaywellCard.finance(
                padding: EdgeInsets.all(metrics.spacingMd),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FinanceOverviewTrendChart(
                      buckets: buckets,
                      selectedIndex: selectedBucket?.index,
                      onSelectBucket: (idx) => setState(() {
                        _selectedBucketIndex =
                            _selectedBucketIndex == idx ? null : idx;
                      }),
                    ),
                    SizedBox(height: metrics.spacingXs),
                    Text(
                      selectedBucket != null
                          ? 'Showing ${selectedBucket.label}. Tap again for all.'
                          : 'Tap a bar to inspect that interval.',
                      style: DaywellTypography.caption1(
                        color: semantic.labelTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: metrics.spacingCompact),
              DaywellCard.finance(
                padding: EdgeInsets.all(metrics.spacingMd),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FinanceMetricRow(
                      label: selectedBucket != null
                          ? '${selectedBucket.label} Income'
                          : 'Period Income',
                      value: FinanceUiFormatters.formatEtbCents(
                        selectedBucket?.incomeCents ??
                            comparison.currentOccurrence.incomeCents,
                      ),
                      valueTone: FinanceAmountTone.income,
                    ),
                    FinanceMetricRow(
                      label: selectedBucket != null
                          ? '${selectedBucket.label} Expenses'
                          : 'Period Expenses',
                      value: FinanceUiFormatters.formatEtbCents(
                        selectedBucket?.expenseCents ??
                            comparison.currentOccurrence.expenseCents,
                      ),
                      valueTone: FinanceAmountTone.expense,
                    ),
                    FinanceMetricRow(
                      label: 'Net',
                      value: FinanceUiFormatters.formatEtbCents(
                        selectedBucket?.netCents ??
                            comparison.currentOccurrence.netCashflowCents,
                        includePlusSign: true,
                      ),
                      valueColor: switch (selectedBucket?.netCents ??
                          comparison.currentOccurrence.netCashflowCents) {
                        > 0 => semantic.income,
                        < 0 => semantic.error,
                        _ => semantic.labelSecondary,
                      },
                      emphasize: true,
                    ),
                    if (selectedBucket == null && hasPreviousData) ...[
                      SizedBox(height: metrics.spacingXxs),
                      Text(
                        'vs ${period.baselineLabel}: '
                        'Income ${comparison.occurrenceIncome.percentageDisplay} · '
                        'Expenses ${comparison.occurrenceExpense.percentageDisplay}',
                        style: DaywellTypography.withTabularFigures(
                          DaywellTypography.caption1(
                            color: semantic.labelSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            SizedBox(height: metrics.spacingMd),
            _InsightSectionLabel(
              title: selectedBucket != null
                  ? '${selectedBucket.label} Transactions'
                  : 'Period Transactions',
              trailing: entries.length > visibleEntries.length
                  ? 'Showing ${visibleEntries.length} of ${entries.length}'
                  : '${entries.length}',
            ),
            SizedBox(height: metrics.spacingXs),
            if (visibleEntries.isEmpty)
              const DaywellEmptyState.finance(
                icon: DaywellIcons.receipt,
                message: 'No transactions in this interval',
                compact: true,
                grouped: true,
              )
            else
              DaywellGroupedSection.finance(
                separatorIndent:
                    DaywellGroupedSection.leadingIconSeparatorIndent(
                  context,
                  leadingWidth: 30.0,
                ),
                children: [
                  for (final vm in visibleEntries)
                    FinanceTransactionRow(
                      vm: vm,
                      controller: widget.controller,
                      onOpenSmsDrafts: widget.onOpenSmsDrafts,
                      onOpenPeopleBalances: widget.onOpenPeopleBalances,
                    ),
                ],
              ),
            if (widget.onOpenReports != null) ...[
              SizedBox(height: metrics.spacingMd),
              DaywellButton.finance(
                key: FinanceTrendSheet.openReportsButtonKey,
                label: 'Open Full Reports',
                leadingIcon: DaywellIcons.analytics,
                variant: DaywellFinanceButtonVariant.tinted,
                fullWidth: true,
                size: DaywellFinanceButtonSize.large,
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onOpenReports!();
                },
              ),
            ],
          ],
        );
      },
    );
  }
}

// =============================================================================
// Shared Internal Primitives
// =============================================================================

class _InsightSheetHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  final VoidCallback onClose;

  const _InsightSheetHeader({
    required this.title,
    required this.subtitle,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: DaywellTypography.title3(
                    color: semantic.labelPrimary,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                subtitle,
                style: DaywellTypography.caption1(
                  color: semantic.labelSecondary,
                ),
              ),
            ],
          ),
        ),
        Semantics(
          button: true,
          label: 'Close $title',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(metrics.minTouchTarget),
              onTap: onClose,
              child: SizedBox(
                width: metrics.minTouchTarget,
                height: metrics.minTouchTarget,
                child: Center(
                  child: Container(
                    width: 30.0,
                    height: 30.0,
                    decoration: BoxDecoration(
                      color: semantic.fillSecondary,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      DaywellIcons.close,
                      size: DaywellIconSize.xs,
                      color: semantic.labelSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _InsightSectionLabel extends StatelessWidget {
  final String title;
  final String? trailing;

  const _InsightSectionLabel({
    required this.title,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: metrics.spacingSm,
      runSpacing: metrics.spacingXxs,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: DaywellTypography.footnote(
              color: semantic.labelSecondary,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        if (trailing != null)
          Text(
            trailing!,
            style: DaywellTypography.caption1(
              color: semantic.labelTertiary,
            ),
          ),
      ],
    );
  }
}

class _InsightComparisonBar extends StatelessWidget {
  final String label;
  final String valueText;
  final double ratio;
  final Color barColor;
  final Color valueColor;

  const _InsightComparisonBar({
    required this.label,
    required this.valueText,
    required this.ratio,
    required this.barColor,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final clamped = ratio.clamp(0.0, 1.0);
    return Semantics(
      label: '$label: $valueText',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: metrics.spacingSm,
            runSpacing: metrics.spacingXxs,
            children: [
              Text(
                label,
                style: DaywellTypography.footnote(
                  color: semantic.labelSecondary,
                ).copyWith(fontWeight: FontWeight.w500),
              ),
              Text(
                valueText,
                style: DaywellTypography.withTabularFigures(
                  DaywellTypography.footnote(color: valueColor),
                ).copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          SizedBox(height: metrics.spacingXxs),
          ClipRRect(
            borderRadius: BorderRadius.circular(metrics.smallRadius),
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final width =
                    constraints.hasBoundedWidth ? constraints.maxWidth : 120.0;
                return Stack(
                  children: [
                    Container(
                      height: 8.0,
                      width: width,
                      color: semantic.fillSecondary,
                    ),
                    Container(
                      height: 8.0,
                      width: clamped > 0 ? math.max(4.0, width * clamped) : 0.0,
                      color: barColor,
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Reusable Quiet Ledger paired bar chart for cash-flow trend buckets.
///
/// Distinguishes Income from Expenses and positive from negative intervals
/// using both geometry/fill and color:
/// - Positive Income: solid rounded-top bar above the zero baseline.
/// - Positive Expenses: outlined flat-top bar above the zero baseline.
/// - Negative Income (reversal): outlined rounded-bottom bar below baseline.
/// - Negative Expenses (refund): outlined flat-bottom bar below baseline.
/// - Zero values render strictly at height `0.0` on the zero baseline.
class FinanceOverviewTrendChart extends StatelessWidget {
  final List<FinanceOverviewTrendBucket> buckets;
  final int? selectedIndex;
  final ValueChanged<int>? onSelectBucket;
  final Key Function(int index)? barKeyBuilder;
  final double maxBarHeight;

  const FinanceOverviewTrendChart({
    super.key,
    required this.buckets,
    required this.selectedIndex,
    this.onSelectBucket,
    this.barKeyBuilder,
    this.maxBarHeight = 96.0,
  });

  static const ValueKey<String> zeroBaselineKey =
      ValueKey<String>('finance_trend_zero_baseline');

  static ValueKey<String> positiveIncomeBarKey(int index) =>
      ValueKey<String>('finance_trend_pos_income_$index');

  static ValueKey<String> positiveExpenseBarKey(int index) =>
      ValueKey<String>('finance_trend_pos_expense_$index');

  static ValueKey<String> negativeIncomeBarKey(int index) =>
      ValueKey<String>('finance_trend_neg_income_$index');

  static ValueKey<String> negativeExpenseBarKey(int index) =>
      ValueKey<String>('finance_trend_neg_expense_$index');

  /// Computes a unified proportional vertical scale across positive and
  /// negative bucket components while preserving exact zero-baseline geometry.
  static ({
    int maxPositive,
    int maxNegative,
    bool hasNegative,
    double positiveTrackHeight,
    double negativeTrackHeight,
  }) computeScale(
    List<FinanceOverviewTrendBucket> buckets, {
    double maxBarHeight = 96.0,
  }) {
    var maxPositive = 0;
    var maxNegative = 0;
    var hasNegative = false;
    for (final b in buckets) {
      if (b.incomeCents > maxPositive) maxPositive = b.incomeCents;
      if (b.expenseCents > maxPositive) maxPositive = b.expenseCents;
      if (b.incomeCents < 0) {
        hasNegative = true;
        if (-b.incomeCents > maxNegative) maxNegative = -b.incomeCents;
      }
      if (b.expenseCents < 0) {
        hasNegative = true;
        if (-b.expenseCents > maxNegative) maxNegative = -b.expenseCents;
      }
    }
    if (!hasNegative) {
      return (
        maxPositive: maxPositive,
        maxNegative: 0,
        hasNegative: false,
        positiveTrackHeight: maxBarHeight,
        negativeTrackHeight: 0.0,
      );
    }
    if (maxPositive == 0) {
      return (
        maxPositive: 0,
        maxNegative: maxNegative,
        hasNegative: true,
        positiveTrackHeight: 0.0,
        negativeTrackHeight: maxBarHeight,
      );
    }
    final totalSpan = maxPositive + maxNegative;
    final positiveHeight = maxBarHeight * (maxPositive / totalSpan);
    final negativeHeight = maxBarHeight * (maxNegative / totalSpan);
    return (
      maxPositive: maxPositive,
      maxNegative: maxNegative,
      hasNegative: true,
      positiveTrackHeight: positiveHeight,
      negativeTrackHeight: negativeHeight,
    );
  }

  /// Returns exact proportional bar height for a signed value on either side
  /// of the zero baseline. Zero always returns `0.0` (never a fake stub).
  static double computeBarHeight(
    int valueCents, {
    required int maxPositive,
    required int maxNegative,
    required double positiveTrackHeight,
    required double negativeTrackHeight,
  }) {
    if (valueCents > 0 && maxPositive > 0 && positiveTrackHeight > 0) {
      return (valueCents / maxPositive) * positiveTrackHeight;
    }
    if (valueCents < 0 && maxNegative > 0 && negativeTrackHeight > 0) {
      return (-valueCents / maxNegative) * negativeTrackHeight;
    }
    return 0.0;
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scale = computeScale(buckets, maxBarHeight: maxBarHeight);
    final bool useScrollable = buckets.length > 7;
    final resolveBarKey = barKeyBuilder ?? FinanceTrendSheet.barKey;
    final double baselineThickness =
        scale.hasNegative ? math.max(hairline, 1.0) : hairline;
    final Color baselineColor = scale.hasNegative
        ? semantic.labelTertiary
        : semantic.separator.withValues(alpha: 0.65);

    Widget buildColumn(FinanceOverviewTrendBucket bucket) {
      final isSelected = selectedIndex == bucket.index;
      final isDimmed = selectedIndex != null && !isSelected;
      final double opacity = isDimmed ? 0.35 : 1.0;
      final bool hasPositiveIncome = bucket.incomeCents > 0;
      final bool hasNegativeIncome = bucket.incomeCents < 0;
      final bool hasPositiveExpense = bucket.expenseCents > 0;
      final bool hasNegativeExpense = bucket.expenseCents < 0;
      final bool hasNegativeNetComponent =
          hasNegativeIncome || hasNegativeExpense;

      final posIncomeHeight = hasPositiveIncome
          ? computeBarHeight(
              bucket.incomeCents,
              maxPositive: scale.maxPositive,
              maxNegative: scale.maxNegative,
              positiveTrackHeight: scale.positiveTrackHeight,
              negativeTrackHeight: scale.negativeTrackHeight,
            )
          : 0.0;
      final posExpenseHeight = hasPositiveExpense
          ? computeBarHeight(
              bucket.expenseCents,
              maxPositive: scale.maxPositive,
              maxNegative: scale.maxNegative,
              positiveTrackHeight: scale.positiveTrackHeight,
              negativeTrackHeight: scale.negativeTrackHeight,
            )
          : 0.0;
      final negIncomeHeight = hasNegativeIncome
          ? computeBarHeight(
              bucket.incomeCents,
              maxPositive: scale.maxPositive,
              maxNegative: scale.maxNegative,
              positiveTrackHeight: scale.positiveTrackHeight,
              negativeTrackHeight: scale.negativeTrackHeight,
            )
          : 0.0;
      final negExpenseHeight = hasNegativeExpense
          ? computeBarHeight(
              bucket.expenseCents,
              maxPositive: scale.maxPositive,
              maxNegative: scale.maxNegative,
              positiveTrackHeight: scale.positiveTrackHeight,
              negativeTrackHeight: scale.negativeTrackHeight,
            )
          : 0.0;

      final incomePosColor = semantic.income.withValues(alpha: opacity);
      final incomeNegBorder = semantic.warning.withValues(alpha: opacity);
      final incomeNegFill =
          semantic.warning.withValues(alpha: (isDark ? 0.28 : 0.16) * opacity);
      final expensePosBorder = semantic.expense.withValues(alpha: opacity);
      final expensePosFill =
          semantic.expense.withValues(alpha: (isDark ? 0.45 : 0.28) * opacity);
      final expenseNegBorder = semantic.income.withValues(alpha: opacity);
      final expenseNegFill =
          semantic.income.withValues(alpha: (isDark ? 0.25 : 0.16) * opacity);

      final barStack = Container(
        padding: EdgeInsets.symmetric(
          horizontal: metrics.spacingXxs,
          vertical: metrics.spacingXxs,
        ),
        decoration: BoxDecoration(
          color: isSelected
              ? semantic.tint.withValues(alpha: isDark ? 0.20 : 0.10)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(metrics.smallRadius),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (scale.positiveTrackHeight > 0)
              SizedBox(
                height: scale.positiveTrackHeight,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Flexible(
                      child: Container(
                        key: FinanceOverviewTrendChart.positiveIncomeBarKey(
                          bucket.index,
                        ),
                        width: 8.0,
                        height: posIncomeHeight,
                        decoration: hasPositiveIncome
                            ? BoxDecoration(
                                color: incomePosColor,
                                borderRadius: BorderRadius.vertical(
                                  top: Radius.circular(metrics.smallRadius),
                                ),
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(width: 2.0),
                    Flexible(
                      child: Container(
                        key: FinanceOverviewTrendChart.positiveExpenseBarKey(
                          bucket.index,
                        ),
                        width: 8.0,
                        height: posExpenseHeight,
                        decoration: hasPositiveExpense
                            ? BoxDecoration(
                                color: expensePosFill,
                                border: Border.all(
                                  color: expensePosBorder,
                                  width: 1.5,
                                ),
                              )
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
            Divider(
              key: bucket.index == buckets.first.index
                  ? FinanceOverviewTrendChart.zeroBaselineKey
                  : null,
              height: baselineThickness,
              thickness: baselineThickness,
              color: baselineColor,
            ),
            if (scale.negativeTrackHeight > 0)
              SizedBox(
                height: scale.negativeTrackHeight,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(
                      child: Container(
                        key: FinanceOverviewTrendChart.negativeIncomeBarKey(
                          bucket.index,
                        ),
                        width: 8.0,
                        height: negIncomeHeight,
                        decoration: hasNegativeIncome
                            ? BoxDecoration(
                                color: incomeNegFill,
                                border: Border.all(
                                  color: incomeNegBorder,
                                  width: 1.5,
                                ),
                                borderRadius: BorderRadius.vertical(
                                  bottom: Radius.circular(metrics.smallRadius),
                                ),
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(width: 2.0),
                    Flexible(
                      child: Container(
                        key: FinanceOverviewTrendChart.negativeExpenseBarKey(
                          bucket.index,
                        ),
                        width: 8.0,
                        height: negExpenseHeight,
                        decoration: hasNegativeExpense
                            ? BoxDecoration(
                                color: expenseNegFill,
                                border: Border.all(
                                  color: expenseNegBorder,
                                  width: 1.5,
                                ),
                              )
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
            SizedBox(height: metrics.spacingXxs),
            Text(
              hasNegativeNetComponent
                  ? '${bucket.shortLabel}*'
                  : bucket.shortLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DaywellTypography.caption2(
                color: isSelected ? semantic.tint : semantic.labelTertiary,
              ).copyWith(
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      );

      final refundNote =
          hasNegativeNetComponent ? ' (includes net refund or reversal)' : '';
      final incomeFormatted =
          FinanceUiFormatters.formatEtbCents(bucket.incomeCents);
      final expenseFormatted =
          FinanceUiFormatters.formatEtbCents(bucket.expenseCents);
      final netFormatted = FinanceUiFormatters.formatEtbCents(
        bucket.netCents,
        includePlusSign: true,
      );
      final semanticText = '${bucket.label}$refundNote: '
          'Income $incomeFormatted, '
          'Expenses $expenseFormatted, '
          'Net $netFormatted';

      if (onSelectBucket == null) {
        return Semantics(
          label: semanticText,
          excludeSemantics: true,
          child: barStack,
        );
      }

      return Semantics(
        button: true,
        selected: isSelected,
        label: semanticText,
        excludeSemantics: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: resolveBarKey(bucket.index),
            borderRadius: BorderRadius.circular(metrics.smallRadius),
            onTap: () => onSelectBucket!(bucket.index),
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: metrics.minTouchTarget),
              child: barStack,
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: metrics.spacingMd,
          runSpacing: metrics.spacingXxs,
          children: [
            _ChartLegendMarker(
              color: semantic.income,
              label: 'Income',
              outlinedSquare: false,
            ),
            _ChartLegendMarker(
              color: semantic.expense,
              label: 'Expenses',
              outlinedSquare: true,
            ),
          ],
        ),
        SizedBox(height: metrics.spacingSm),
        if (useScrollable)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final bucket in buckets)
                  SizedBox(
                    width: math.max(metrics.minTouchTarget, 48.0),
                    child: buildColumn(bucket),
                  ),
              ],
            ),
          )
        else
          Row(
            children: [
              for (final bucket in buckets)
                Expanded(child: buildColumn(bucket)),
            ],
          ),
        if (scale.hasNegative) ...[
          SizedBox(height: metrics.spacingXxs),
          Text(
            '* Below zero baseline: net refund or reversal',
            style: DaywellTypography.caption2(color: semantic.labelTertiary),
          ),
        ],
      ],
    );
  }
}

class _ChartLegendMarker extends StatelessWidget {
  final Color color;
  final String label;
  final bool outlinedSquare;

  const _ChartLegendMarker({
    required this.color,
    required this.label,
    required this.outlinedSquare,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Container(
            width: 8.0,
            height: 8.0,
            decoration: outlinedSquare
                ? BoxDecoration(
                    color: color.withValues(alpha: isDark ? 0.45 : 0.28),
                    border: Border.all(color: color, width: 1.5),
                    shape: BoxShape.rectangle,
                  )
                : BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
          ),
        ),
        SizedBox(width: metrics.spacingXs),
        Text(
          label,
          style: DaywellTypography.caption1(color: semantic.labelSecondary),
        ),
      ],
    );
  }
}

/// Shared Quiet Ledger transaction row used by Overview Recent Activity and
/// Finance Overview insight sheets.
///
/// Centralizes direction color/icon mapping (including refunds, transfers,
/// splits, and debt entries), signed ETB formatting, date/account subtitle
/// composition, semantics, and tap navigation to [FinanceTransactionDetailSheet].
class FinanceTransactionRow extends StatelessWidget {
  final UnifiedTransactionViewModel vm;
  final FinanceController controller;
  final VoidCallback? onOpenSmsDrafts;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;
  final bool compact;
  final bool enableContextActions;

  const FinanceTransactionRow({
    super.key,
    required this.vm,
    required this.controller,
    this.onOpenSmsDrafts,
    this.onOpenPeopleBalances,
    this.compact = true,
    this.enableContextActions = false,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final amountText = FinanceTransactionDetailSheet.formatVmSignedAmount(vm);
    final isRefund =
        vm.transactionType == UnifiedTransactionType.expenseRefund ||
            vm.isRefundEntry;
    final Color accentColor = switch (vm.displayDirection) {
      UnifiedFinancialDirection.inflow => semantic.income,
      UnifiedFinancialDirection.outflow => semantic.expense,
      UnifiedFinancialDirection.internalTransfer => semantic.transfer,
      UnifiedFinancialDirection.nonCash => semantic.labelSecondary,
    };
    final IconData leadingIcon = isRefund
        ? DaywellIcons.undo
        : switch (vm.transactionType) {
            UnifiedTransactionType.transfer ||
            UnifiedTransactionType.smsSplitTransfer =>
              DaywellIcons.transfer,
            UnifiedTransactionType.thirdPartyPaidExpense => DaywellIcons.people,
            UnifiedTransactionType.receivableSettledExpense =>
              DaywellIcons.receipt,
            UnifiedTransactionType.lend ||
            UnifiedTransactionType.borrow ||
            UnifiedTransactionType.cashSettlement ||
            UnifiedTransactionType.nonCashSettlement ||
            UnifiedTransactionType.debtWriteOff ||
            UnifiedTransactionType.openingDebt =>
              DaywellIcons.handshake,
            UnifiedTransactionType.manualSplitExpense ||
            UnifiedTransactionType.smsSplitExpense ||
            UnifiedTransactionType.smsSplitReceivable =>
              DaywellIcons.split,
            _ => switch (vm.displayDirection) {
                UnifiedFinancialDirection.inflow => DaywellIcons.arrowDown,
                UnifiedFinancialDirection.outflow => DaywellIcons.arrowUp,
                UnifiedFinancialDirection.internalTransfer =>
                  DaywellIcons.transfer,
                UnifiedFinancialDirection.nonCash => DaywellIcons.receipt,
              },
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
    final double iconContainerSize = compact ? 30.0 : 32.0;
    final double iconSize =
        compact ? DaywellIconSize.xs : DaywellIconSize.compact;

    return DaywellListRow(
      leading: Container(
        width: iconContainerSize,
        height: iconContainerSize,
        decoration: BoxDecoration(
          color: accentColor.withValues(alpha: isDark ? 0.18 : 0.10),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Icon(
          leadingIcon,
          size: iconSize,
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
          controller: controller,
          initialEntryId: vm.entryId,
          onOpenSmsDrafts: onOpenSmsDrafts,
          onOpenPeopleBalances: onOpenPeopleBalances,
        ),
      ),
      onLongPress: enableContextActions
          ? () => unawaited(
                FinanceTransactionDetailSheet.showContextActions(
                  context,
                  controller: controller,
                  vm: vm,
                  onOpenSmsDrafts: onOpenSmsDrafts,
                  onOpenPeopleBalances: onOpenPeopleBalances,
                ),
              )
          : null,
      customSemanticsActions: enableContextActions
          ? {
              const CustomSemanticsAction(label: 'More actions'): () =>
                  unawaited(
                    FinanceTransactionDetailSheet.showContextActions(
                      context,
                      controller: controller,
                      vm: vm,
                      onOpenSmsDrafts: onOpenSmsDrafts,
                      onOpenPeopleBalances: onOpenPeopleBalances,
                    ),
                  ),
            }
          : null,
    );
  }
}
