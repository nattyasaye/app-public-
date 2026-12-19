import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../application/finance/finance_state.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../screens/finance/finance_formatters.dart';
import '../shared_ui_widgets.dart';
import 'finance_shared_widgets.dart';
import 'finance_transaction_detail_sheet.dart';

/// Shared period options surfaced inside interactive Overview insight sheets.
const List<DaywellSegmentOption<ReportPeriodMode>> _overviewPeriodOptions =
    <DaywellSegmentOption<ReportPeriodMode>>[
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

/// Real-data interval bucket used inside Cash Flow and Financial Trend sheets.
@immutable
class FinanceOverviewTrendBucket {
  final int index;
  final String label;
  final String shortLabel;
  final CalendarDate start;
  final CalendarDate end;
  final int incomeCents;
  final int expenseCents;
  final int netCents;

  const FinanceOverviewTrendBucket({
    required this.index,
    required this.label,
    required this.shortLabel,
    required this.start,
    required this.end,
    required this.incomeCents,
    required this.expenseCents,
    required this.netCents,
  });

  bool get hasActivity => incomeCents > 0 || expenseCents > 0;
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

/// Builds real-data weekly or monthly buckets matching [period].
List<FinanceOverviewTrendBucket> buildOverviewTrendBuckets({
  required FinanceModuleState state,
  required ResolvedReportPeriod period,
}) {
  final start = CalendarDate.tryParse(period.currentStart);
  final end = CalendarDate.tryParse(period.currentEnd);
  if (start == null || end == null || end.isBefore(start)) {
    return const <FinanceOverviewTrendBucket>[];
  }

  final buckets = <FinanceOverviewTrendBucket>[];
  var index = 0;

  if (period.mode == ReportPeriodMode.thisYear) {
    var cursor = start.startOfGregorianMonth;
    while (!cursor.isAfter(end)) {
      final bucketStart = cursor.isBefore(start) ? start : cursor;
      final monthEnd = cursor.endOfGregorianMonth;
      final bucketEnd = monthEnd.isAfter(end) ? end : monthEnd;
      final pnl = state.occurrencePnlForRange(bucketStart, bucketEnd);
      buckets.add(
        FinanceOverviewTrendBucket(
          index: index++,
          label: '${cursor.gregorianFullMonthName} ${cursor.year}',
          shortLabel: cursor.gregorianShortMonthName.substring(0, 1),
          start: bucketStart,
          end: bucketEnd,
          incomeCents: math.max(0, pnl.incomeCents),
          expenseCents: math.max(0, pnl.expenseCents),
          netCents: pnl.netCashflowCents,
        ),
      );
      cursor = cursor.nextGregorianMonth().startOfGregorianMonth;
    }
    return buckets;
  }

  final totalDays = end.differenceInDays(start) + 1;
  if (totalDays <= 7) {
    var cursor = start;
    while (!cursor.isAfter(end)) {
      final pnl = state.occurrencePnlForRange(cursor, cursor);
      buckets.add(
        FinanceOverviewTrendBucket(
          index: index++,
          label: SharedDateFormatter.formatGregorianShort(cursor),
          shortLabel: cursor.shortEnglishWeekdayName.substring(0, 1),
          start: cursor,
          end: cursor,
          incomeCents: math.max(0, pnl.incomeCents),
          expenseCents: math.max(0, pnl.expenseCents),
          netCents: pnl.netCashflowCents,
        ),
      );
      cursor = cursor.addDays(1);
    }
    return buckets;
  }

  var cursor = start;
  while (!cursor.isAfter(end)) {
    final chunkEnd = cursor.addDays(6);
    final bucketEnd = chunkEnd.isAfter(end) ? end : chunkEnd;
    final pnl = state.occurrencePnlForRange(cursor, bucketEnd);
    final startLabel = '${cursor.gregorianShortMonthName} ${cursor.day}';
    final endLabel = bucketEnd.isSameDay(cursor)
        ? startLabel
        : '${bucketEnd.gregorianShortMonthName} ${bucketEnd.day}';
    buckets.add(
      FinanceOverviewTrendBucket(
        index: index++,
        label: bucketEnd.isSameDay(cursor)
            ? startLabel
            : '$startLabel – $endLabel',
        shortLabel: 'W${index}',
        start: cursor,
        end: bucketEnd,
        incomeCents: math.max(0, pnl.incomeCents),
        expenseCents: math.max(0, pnl.expenseCents),
        netCents: pnl.netCashflowCents,
      ),
    );
    cursor = bucketEnd.addDays(1);
  }
  return buckets;
}

/// Filters active ETB transactions inside `[startIso, endIso]`, optionally
/// restricted to expense-bearing categories (excluding internal transfers).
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
      if (vm.direction == UnifiedFinancialDirection.internalTransfer ||
          vm.direction == UnifiedFinancialDirection.inflow) {
        return false;
      }
      final isExpenseType = vm.transactionType ==
              UnifiedTransactionType.expense ||
          vm.transactionType == UnifiedTransactionType.manualSplitExpense ||
          vm.transactionType == UnifiedTransactionType.smsSplitExpense ||
          vm.transactionType == UnifiedTransactionType.thirdPartyPaidExpense ||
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
  final VoidCallback? onOpenReports;
  final VoidCallback? onOpenSmsDrafts;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;

  const FinanceCashFlowSheet({
    super.key,
    required this.controller,
    required this.scrollController,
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
  ReportPeriodMode _periodMode = ReportPeriodMode.thisMonth;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, _) {
        final state = widget.controller.state;
        final semantic = context.daywellColors;
        final metrics = context.daywellMetrics;
        final hairline = context.daywellHairline;
        final todayIso = CalendarDate.today().toIsoString();

        final period = DoubleEntryEngine.resolveReportPeriodWithComparison(
          mode: _periodMode,
          todayIso: todayIso,
        );
        final report = DoubleEntryEngine.calculatePeriodComparisonReport(
          period: period,
          accounts: state.accounts,
          entries: state.journalEntries,
          postings: state.postings,
          debts: state.debts,
          allocations: state.settlementAllocations,
        );
        final buckets = buildOverviewTrendBuckets(state: state, period: period);
        final hasTrendActivity = buckets.any((b) => b.hasActivity);
        final hasPreviousData = report.previousOccurrence.incomeCents > 0 ||
            report.previousOccurrence.expenseCents > 0;

        final allVms = _presentAll(state);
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
              subtitle: period.label,
              onClose: () => Navigator.of(context).pop(),
            ),
            SizedBox(height: metrics.spacingCompact),
            DaywellSegmentedControl.finance<ReportPeriodMode>(
              options: _overviewPeriodOptions,
              selectedValue: _periodMode,
              semanticLabel: 'Cash flow period',
              onChanged: (mode) => setState(() => _periodMode = mode),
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
                child: _PairedTrendChart(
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
                    _InsightTransactionRow(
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
  final VoidCallback? onOpenReports;
  final VoidCallback? onOpenSmsDrafts;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;

  const FinanceSpendingBreakdownSheet({
    super.key,
    required this.controller,
    required this.scrollController,
    this.onOpenReports,
    this.onOpenSmsDrafts,
    this.onOpenPeopleBalances,
  });

  static const ValueKey<String> sheetKey =
      ValueKey<String>('finance_overview_spending_sheet');
  static const ValueKey<String> openReportsButtonKey =
      ValueKey<String>('finance_overview_spending_open_reports_btn');

  static ValueKey<String> categoryRowKey(String id) =>
      ValueKey<String>('finance_overview_spending_cat_$id');

  static Future<void> show(
    BuildContext context, {
    required FinanceController controller,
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
  ReportPeriodMode _periodMode = ReportPeriodMode.thisMonth;
  String? _selectedRowId;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, _) {
        final state = widget.controller.state;
        final semantic = context.daywellColors;
        final metrics = context.daywellMetrics;
        final todayIso = CalendarDate.today().toIsoString();

        final period = DoubleEntryEngine.resolveReportPeriodWithComparison(
          mode: _periodMode,
          todayIso: todayIso,
        );
        final categoryReport =
            DoubleEntryEngine.calculateCanonicalCategorySpend(
          entries: state.journalEntries,
          postings: state.postings,
          accounts: state.accounts,
          categories: state.categories,
          debts: state.debts,
          allocations: state.settlementAllocations,
          startDateIso: period.currentStart,
          endDateIso: period.currentEnd,
        );
        final comparison = DoubleEntryEngine.calculatePeriodComparisonReport(
          period: period,
          accounts: state.accounts,
          entries: state.journalEntries,
          postings: state.postings,
          debts: state.debts,
          allocations: state.settlementAllocations,
        );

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

        final allVms = _presentAll(state);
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
              subtitle: period.label,
              onClose: () => Navigator.of(context).pop(),
            ),
            SizedBox(height: metrics.spacingCompact),
            DaywellSegmentedControl.finance<ReportPeriodMode>(
              options: _overviewPeriodOptions,
              selectedValue: _periodMode,
              semanticLabel: 'Spending period',
              onChanged: (mode) => setState(() {
                _periodMode = mode;
                _selectedRowId = null;
              }),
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
                    _InsightTransactionRow(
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
  final VoidCallback? onOpenReports;
  final VoidCallback? onOpenSmsDrafts;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;

  const FinanceTrendSheet({
    super.key,
    required this.controller,
    required this.scrollController,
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
  ReportPeriodMode _periodMode = ReportPeriodMode.last30Days;
  int? _selectedBucketIndex;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, _) {
        final state = widget.controller.state;
        final semantic = context.daywellColors;
        final metrics = context.daywellMetrics;
        final todayIso = CalendarDate.today().toIsoString();

        final period = DoubleEntryEngine.resolveReportPeriodWithComparison(
          mode: _periodMode,
          todayIso: todayIso,
        );
        final comparison = DoubleEntryEngine.calculatePeriodComparisonReport(
          period: period,
          accounts: state.accounts,
          entries: state.journalEntries,
          postings: state.postings,
          debts: state.debts,
          allocations: state.settlementAllocations,
        );
        final buckets = buildOverviewTrendBuckets(state: state, period: period);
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
        final allVms = _presentAll(state);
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
              subtitle: period.label,
              onClose: () => Navigator.of(context).pop(),
            ),
            SizedBox(height: metrics.spacingCompact),
            DaywellSegmentedControl.finance<ReportPeriodMode>(
              options: _overviewPeriodOptions,
              selectedValue: _periodMode,
              semanticLabel: 'Trend period',
              onChanged: (mode) => setState(() {
                _periodMode = mode;
                _selectedBucketIndex = null;
              }),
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
                    _PairedTrendChart(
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
                      valueColor: (selectedBucket?.netCents ??
                                  comparison
                                      .currentOccurrence.netCashflowCents) >=
                              0
                          ? semantic.income
                          : semantic.error,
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
                    _InsightTransactionRow(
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

List<UnifiedTransactionViewModel> _presentAll(FinanceModuleState state) {
  return UnifiedTransactionPresenter.presentAll(
    accounts: state.accounts,
    entries: state.journalEntries,
    postings: state.postings,
    categories: state.categories,
    parties: state.parties,
    debts: state.debts,
    allocations: state.settlementAllocations,
    commitments: state.commitments,
    commitmentSettlements: state.commitmentSettlements,
    smsDrafts: state.smsDrafts,
  );
}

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

class _PairedTrendChart extends StatelessWidget {
  final List<FinanceOverviewTrendBucket> buckets;
  final int? selectedIndex;
  final ValueChanged<int>? onSelectBucket;

  const _PairedTrendChart({
    required this.buckets,
    required this.selectedIndex,
    this.onSelectBucket,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    var maxVal = 0;
    for (final b in buckets) {
      if (b.incomeCents > maxVal) maxVal = b.incomeCents;
      if (b.expenseCents > maxVal) maxVal = b.expenseCents;
    }
    const double maxBarHeight = 96.0;
    final bool useScrollable = buckets.length > 7;

    Widget buildColumn(FinanceOverviewTrendBucket bucket) {
      final isSelected = selectedIndex == bucket.index;
      final isDimmed = selectedIndex != null && !isSelected;
      final incomeColor = bucket.incomeCents > 0
          ? semantic.income.withValues(alpha: isDimmed ? 0.35 : 1.0)
          : semantic.fillSecondary;
      final expenseColor = bucket.expenseCents > 0
          ? semantic.expense.withValues(alpha: isDimmed ? 0.35 : 1.0)
          : semantic.fillSecondary;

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
            SizedBox(
              height: maxBarHeight,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Flexible(
                    child: Container(
                      width: 8.0,
                      height: maxVal > 0 && bucket.incomeCents > 0
                          ? math.max(
                              4.0,
                              (bucket.incomeCents / maxVal) * maxBarHeight,
                            )
                          : 2.0,
                      decoration: BoxDecoration(
                        color: incomeColor,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(metrics.smallRadius),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 2.0),
                  Flexible(
                    child: Container(
                      width: 8.0,
                      height: maxVal > 0 && bucket.expenseCents > 0
                          ? math.max(
                              4.0,
                              (bucket.expenseCents / maxVal) * maxBarHeight,
                            )
                          : 2.0,
                      decoration: BoxDecoration(
                        color: expenseColor,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(metrics.smallRadius),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(
              height: hairline,
              thickness: hairline,
              color: semantic.separator.withValues(alpha: 0.65),
            ),
            SizedBox(height: metrics.spacingXxs),
            Text(
              bucket.shortLabel,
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

      final semanticText = '${bucket.label}: '
          'Income ${FinanceUiFormatters.formatEtbCents(bucket.incomeCents)}, '
          'Expenses ${FinanceUiFormatters.formatEtbCents(bucket.expenseCents)}';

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
            key: FinanceTrendSheet.barKey(bucket.index),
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
            _ChartLegendDot(color: semantic.income, label: 'Income'),
            _ChartLegendDot(color: semantic.expense, label: 'Expenses'),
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
      ],
    );
  }
}

class _ChartLegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _ChartLegendDot({
    required this.color,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Container(
            width: 8.0,
            height: 8.0,
            decoration: BoxDecoration(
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

class _InsightTransactionRow extends StatelessWidget {
  final UnifiedTransactionViewModel vm;
  final FinanceController controller;
  final VoidCallback? onOpenSmsDrafts;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;

  const _InsightTransactionRow({
    required this.vm,
    required this.controller,
    this.onOpenSmsDrafts,
    this.onOpenPeopleBalances,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final amountText = FinanceTransactionDetailSheet.formatVmSignedAmount(vm);
    final Color accentColor = switch (vm.direction) {
      UnifiedFinancialDirection.inflow => semantic.income,
      UnifiedFinancialDirection.outflow => semantic.expense,
      UnifiedFinancialDirection.internalTransfer => semantic.transfer,
      UnifiedFinancialDirection.nonCash => semantic.labelSecondary,
    };
    final IconData leadingIcon = switch (vm.transactionType) {
      UnifiedTransactionType.transfer ||
      UnifiedTransactionType.smsSplitTransfer =>
        DaywellIcons.transfer,
      UnifiedTransactionType.lend ||
      UnifiedTransactionType.borrow ||
      UnifiedTransactionType.cashSettlement ||
      UnifiedTransactionType.nonCashSettlement ||
      UnifiedTransactionType.debtWriteOff ||
      UnifiedTransactionType.openingDebt =>
        DaywellIcons.handshake,
      UnifiedTransactionType.expenseRefund => DaywellIcons.undo,
      UnifiedTransactionType.manualSplitExpense ||
      UnifiedTransactionType.smsSplitExpense ||
      UnifiedTransactionType.smsSplitReceivable =>
        DaywellIcons.split,
      _ => switch (vm.direction) {
          UnifiedFinancialDirection.inflow => DaywellIcons.arrowDown,
          UnifiedFinancialDirection.outflow => DaywellIcons.arrowUp,
          UnifiedFinancialDirection.internalTransfer => DaywellIcons.transfer,
          UnifiedFinancialDirection.nonCash => DaywellIcons.receipt,
        },
    };

    final parsedDate =
        SharedDateFormatter.tryParseFlexibleToCalendarDate(vm.occurrenceDate);
    final dateLabel = parsedDate != null
        ? SharedDateFormatter.formatGregorianShort(parsedDate)
        : vm.occurrenceDate;
    final subtitleParts = <String>[
      if (vm.categoryName != null && vm.categoryName!.isNotEmpty)
        vm.categoryName!
      else
        vm.typeLabel,
      if (vm.accountsDisplayLabel != null &&
          vm.accountsDisplayLabel!.isNotEmpty)
        vm.accountsDisplayLabel!,
      dateLabel,
    ];

    return DaywellListRow(
      leading: Container(
        width: 30.0,
        height: 30.0,
        decoration: BoxDecoration(
          color: accentColor.withValues(alpha: isDark ? 0.18 : 0.10),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Icon(
          leadingIcon,
          size: DaywellIconSize.xs,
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
    );
  }
}
