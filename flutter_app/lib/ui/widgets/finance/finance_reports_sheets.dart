import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_reports_engine.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../screens/finance/finance_formatters.dart';
import '../shared_ui_widgets.dart';
import 'finance_overview_insight_sheets.dart';
import 'finance_shared_widgets.dart';
import 'finance_transaction_detail_sheet.dart';

/// Opens the secondary `More Ranges` action sheet for extended/custom ranges.
Future<FinanceExtendedRangeMode?> showReportsMoreRangesSheet(
  BuildContext context, {
  required FinanceExtendedRangeMode currentMode,
}) {
  return showDaywellSheet<FinanceExtendedRangeMode>(
    context: context,
    useFinanceTheme: true,
    detent: DaywellSheetDetent.fit,
    builder: (sheetCtx) {
      final semantic = sheetCtx.daywellColors;
      final metrics = sheetCtx.daywellMetrics;

      Widget optionRow({
        required FinanceExtendedRangeMode mode,
        required IconData icon,
        required String title,
        required String subtitle,
      }) {
        final isSelected = currentMode == mode;
        return DaywellListRow(
          leading: Icon(
            icon,
            color: isSelected ? semantic.tint : semantic.labelSecondary,
          ),
          title: title,
          subtitle: subtitle,
          trailing: isSelected
              ? Icon(DaywellIcons.check, color: semantic.tint)
              : null,
          onTap: () => Navigator.of(sheetCtx).pop(mode),
        );
      }

      return SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            metrics.screenMarginHorizontal,
            metrics.spacingXs,
            metrics.screenMarginHorizontal,
            metrics.spacingMd,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'More Ranges',
                        style: DaywellTypography.headline(
                          color: semantic.labelPrimary,
                        ),
                      ),
                    ),
                  ),
                  DaywellIconButton(
                    icon: DaywellIcons.close,
                    tooltip: 'Close',
                    foregroundColor: semantic.labelSecondary,
                    onPressed: () => Navigator.of(sheetCtx).pop(),
                  ),
                ],
              ),
              SizedBox(height: metrics.spacingXs),
              DaywellGroupedSection.finance(
                children: [
                  optionRow(
                    mode: FinanceExtendedRangeMode.ethiopianYear,
                    icon: DaywellIcons.calendarMonth,
                    title: 'Ethiopian Year',
                    subtitle: 'Meskerem 1 through Pagume 5/6',
                  ),
                  optionRow(
                    mode: FinanceExtendedRangeMode.last30Days,
                    icon: DaywellIcons.history,
                    title: 'Last 30 Days',
                    subtitle: 'Rolling 30-day window ending today',
                  ),
                  optionRow(
                    mode: FinanceExtendedRangeMode.custom,
                    icon: DaywellIcons.calendar,
                    title: 'Custom Date Range',
                    subtitle: 'Pick start and end dates in Ethiopian calendar',
                  ),
                  optionRow(
                    mode: FinanceExtendedRangeMode.gregorianYear,
                    icon: DaywellIcons.scheduleEvent,
                    title: 'Gregorian Year',
                    subtitle: 'Jan 1 through Dec 31',
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Opens an Ethiopian-first custom date-range picker bottom sheet reusing
/// [DaywellCalendarMonthSelector.finance] and [CalendarDate.monthDaysGrid].
Future<({CalendarDate start, CalendarDate end})?> showReportsCustomRangeSheet(
  BuildContext context, {
  required CalendarDate initialStart,
  required CalendarDate initialEnd,
  CalendarDate? today,
}) {
  final effectiveToday = today ?? CalendarDate.today();
  return showDaywellSheet<({CalendarDate start, CalendarDate end})>(
    context: context,
    useFinanceTheme: true,
    detent: DaywellSheetDetent.large,
    initialChildSize: 0.78,
    minChildSize: 0.55,
    maxChildSize: 0.94,
    builder: (sheetCtx) => _EthiopianCustomRangePickerBody(
      initialStart: initialStart,
      initialEnd: initialEnd,
      today: effectiveToday,
    ),
  );
}

class _EthiopianCustomRangePickerBody extends StatefulWidget {
  final CalendarDate initialStart;
  final CalendarDate initialEnd;
  final CalendarDate today;

  const _EthiopianCustomRangePickerBody({
    required this.initialStart,
    required this.initialEnd,
    required this.today,
  });

  @override
  State<_EthiopianCustomRangePickerBody> createState() =>
      _EthiopianCustomRangePickerBodyState();
}

class _EthiopianCustomRangePickerBodyState
    extends State<_EthiopianCustomRangePickerBody> {
  late int _displayYear;
  late int _displayMonth;
  CalendarDate? _startDate;
  CalendarDate? _endDate;

  CalendarDate _clampToToday(CalendarDate date) =>
      date.isAfter(widget.today) ? widget.today : date;

  @override
  void initState() {
    super.initState();
    final clampedStart = _clampToToday(widget.initialStart);
    final clampedEnd = _clampToToday(widget.initialEnd);
    final normalizedStart =
        clampedStart.isAfter(clampedEnd) ? clampedEnd : clampedStart;
    final normalizedEnd =
        clampedStart.isAfter(clampedEnd) ? clampedStart : clampedEnd;
    final endEth = normalizedEnd.toEthiopian();
    _displayYear = endEth.year;
    _displayMonth = endEth.month;
    _startDate = normalizedStart;
    _endDate = normalizedEnd;
  }

  void _onTapDay(CalendarDate date) {
    if (date.isAfter(widget.today)) return;
    setState(() {
      if (_startDate == null || (_startDate != null && _endDate != null)) {
        _startDate = date;
        _endDate = null;
      } else if (date.isBefore(_startDate!)) {
        _endDate = _startDate;
        _startDate = date;
      } else {
        _endDate = date;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final daysGrid = CalendarDate.monthDaysGrid(
      CalendarSystem.ethiopian,
      _displayYear,
      _displayMonth,
    );
    final firstDay = daysGrid.first;
    final leadingBlanks = (firstDay.weekday - 1).clamp(0, 6);
    final canApply = _startDate != null;
    final effectiveStart = _startDate;
    final effectiveEnd = _endDate ?? _startDate;
    final summaryText = (effectiveStart != null && effectiveEnd != null)
        ? FinanceReportsEngine.formatEthiopianRangeLabel(
            effectiveStart,
            effectiveEnd,
          )
        : 'Select a start date';
    final gregSubtitle = (effectiveStart != null && effectiveEnd != null)
        ? FinanceReportsEngine.formatGregorianRangeLabel(
            effectiveStart,
            effectiveEnd,
          )
        : 'Ethiopian calendar primary';

    const weekdayHeaders = <String>['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          metrics.screenMarginHorizontal,
          metrics.spacingXs,
          metrics.screenMarginHorizontal,
          metrics.spacingMd,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Custom Ethiopian Range',
                      style: DaywellTypography.headline(
                        color: semantic.labelPrimary,
                      ),
                    ),
                  ),
                ),
                DaywellIconButton(
                  icon: DaywellIcons.close,
                  tooltip: 'Close',
                  foregroundColor: semantic.labelSecondary,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            SizedBox(height: metrics.spacingXs),
            DaywellGroupedSection.finance(
              cardPadding: EdgeInsets.all(metrics.spacingCompact),
              showSeparators: false,
              children: [
                Text(
                  summaryText,
                  style: DaywellTypography.subhead(
                    color: semantic.labelPrimary,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
                SizedBox(height: metrics.spacingXxs),
                Text(
                  gregSubtitle,
                  style: DaywellTypography.caption1(
                    color: semantic.labelSecondary,
                  ),
                ),
              ],
            ),
            SizedBox(height: metrics.spacingSm),
            DaywellCalendarMonthSelector.finance(
              year: _displayYear,
              month: _displayMonth,
              system: CalendarSystem.ethiopian,
              showYearControls: true,
              showSecondaryDateRange: true,
              useAmharic: false,
              onChanged: (y, m) {
                final todayEth = widget.today.toEthiopian();
                final isAfterCurrentMonth = y > todayEth.year ||
                    (y == todayEth.year && m > todayEth.month);
                setState(() {
                  if (isAfterCurrentMonth) {
                    _displayYear = todayEth.year;
                    _displayMonth = todayEth.month;
                  } else {
                    _displayYear = y;
                    _displayMonth = m;
                  }
                });
              },
            ),
            SizedBox(height: metrics.spacingSm),
            DaywellGroupedSection.finance(
              cardPadding: EdgeInsets.all(metrics.spacingSm),
              showSeparators: false,
              footerText: 'Historical and current dates only; future dates are '
                  'disabled.',
              children: [
                LayoutBuilder(
                  builder: (gridCtx, constraints) {
                    const double colGap = 4.0;
                    const double rowGap = 4.0;
                    final double textScale =
                        MediaQuery.textScalerOf(gridCtx).scale(14.0) / 14.0;
                    final double minCellSize = metrics.minTouchTarget;
                    final double minCellHeight =
                        textScale > 1.3 ? minCellSize + 8.0 : minCellSize;
                    final double rawCellWidth =
                        (constraints.maxWidth - (6 * colGap)) / 7.0;
                    final double cellWidth =
                        math.max(minCellSize, rawCellWidth);
                    final double cellHeight =
                        math.max(minCellHeight, cellWidth);
                    final double gridWidth = (7 * cellWidth) + (6 * colGap);
                    final bool needsHorizontalScroll =
                        gridWidth > constraints.maxWidth + 0.5;

                    final calendarContent = SizedBox(
                      width: gridWidth,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              for (var i = 0;
                                  i < weekdayHeaders.length;
                                  i++) ...[
                                if (i > 0) const SizedBox(width: colGap),
                                SizedBox(
                                  width: cellWidth,
                                  child: Text(
                                    weekdayHeaders[i],
                                    maxLines: 1,
                                    textAlign: TextAlign.center,
                                    style: DaywellTypography.caption1(
                                      color: semantic.labelTertiary,
                                    ).copyWith(fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          SizedBox(height: metrics.spacingXs),
                          GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 7,
                              mainAxisSpacing: rowGap,
                              crossAxisSpacing: colGap,
                              mainAxisExtent: cellHeight,
                            ),
                            itemCount: leadingBlanks + daysGrid.length,
                            itemBuilder: (ctx, index) {
                              if (index < leadingBlanks) {
                                return const SizedBox.shrink();
                              }
                              final dayDate = daysGrid[index - leadingBlanks];
                              final ethDay = dayDate.toEthiopian().day;
                              final isFuture = dayDate.isAfter(widget.today);
                              final isStart = !isFuture &&
                                  _startDate != null &&
                                  dayDate.jdn == _startDate!.jdn;
                              final isEnd = !isFuture &&
                                  _endDate != null &&
                                  dayDate.jdn == _endDate!.jdn;
                              final isSelected = isStart || isEnd;
                              final isInRange = !isFuture &&
                                  _startDate != null &&
                                  _endDate != null &&
                                  dayDate.jdn > _startDate!.jdn &&
                                  dayDate.jdn < _endDate!.jdn;
                              final isToday = dayDate.jdn == widget.today.jdn;

                              final bgColor = isSelected
                                  ? semantic.tint
                                  : (isInRange
                                      ? semantic.tint.withValues(alpha: 0.14)
                                      : Colors.transparent);
                              final textColor = isFuture
                                  ? semantic.labelQuaternary
                                  : (isSelected
                                      ? Theme.of(context).colorScheme.onPrimary
                                      : (isToday
                                          ? semantic.tint
                                          : semantic.labelPrimary));
                              final dayLabel =
                                  FinanceUiFormatters.formatEthiopianDayLong(
                                dayDate,
                              );

                              return Semantics(
                                button: true,
                                enabled: !isFuture,
                                selected: isSelected,
                                label: isFuture
                                    ? '$dayLabel, future date, unavailable'
                                    : dayLabel,
                                excludeSemantics: true,
                                child: Material(
                                  key: ValueKey<String>(
                                    'custom_range_day_${dayDate.toIsoString()}',
                                  ),
                                  color: bgColor,
                                  borderRadius: BorderRadius.circular(
                                    metrics.smallRadius,
                                  ),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(
                                      metrics.smallRadius,
                                    ),
                                    onTap: isFuture
                                        ? null
                                        : () => _onTapDay(dayDate),
                                    child: Center(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Padding(
                                          padding: const EdgeInsets.all(2),
                                          child: Text(
                                            '$ethDay',
                                            style: DaywellTypography
                                                .withTabularFigures(
                                              DaywellTypography.footnote(
                                                color: textColor,
                                              ),
                                            ).copyWith(
                                              fontWeight:
                                                  (isSelected || isToday)
                                                      ? FontWeight.w600
                                                      : FontWeight.w400,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    );

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (needsHorizontalScroll) ...[
                          Padding(
                            padding: EdgeInsets.only(bottom: metrics.spacingXs),
                            child: Text(
                              'Swipe sideways to view all days',
                              textAlign: TextAlign.center,
                              style: DaywellTypography.caption2(
                                color: semantic.labelTertiary,
                              ),
                            ),
                          ),
                        ],
                        if (needsHorizontalScroll)
                          SingleChildScrollView(
                            key: const ValueKey<String>(
                              'custom_range_calendar_hscroll',
                            ),
                            scrollDirection: Axis.horizontal,
                            child: calendarContent,
                          )
                        else
                          calendarContent,
                      ],
                    );
                  },
                ),
              ],
            ),
            SizedBox(height: metrics.spacingMd),
            Wrap(
              spacing: metrics.spacingSm,
              runSpacing: metrics.spacingSm,
              alignment: WrapAlignment.end,
              children: [
                DaywellButton.finance(
                  label: 'Cancel',
                  variant: DaywellFinanceButtonVariant.gray,
                  size: DaywellFinanceButtonSize.medium,
                  onPressed: () => Navigator.of(context).pop(),
                ),
                DaywellButton.finance(
                  label: 'Apply Range',
                  variant: DaywellFinanceButtonVariant.filled,
                  size: DaywellFinanceButtonSize.medium,
                  onPressed: canApply
                      ? () {
                          final s = _startDate!;
                          final e = _endDate ?? s;
                          Navigator.of(context).pop((start: s, end: e));
                        }
                      : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens a focused transaction drilldown sheet using Ethiopian dates and
/// existing [FinanceTransactionRow] detail navigation.
Future<void> showReportsTransactionsSheet(
  BuildContext context, {
  required String title,
  required String subtitle,
  required List<UnifiedTransactionViewModel> transactions,
  required FinanceController controller,
  VoidCallback? onOpenSmsDrafts,
  void Function({String? partyId, String? debtId})? onOpenPeopleBalances,
  String? footerNote,
  VoidCallback? onJumpToDay,
  String? jumpToDayLabel,
}) {
  return showDaywellSheet<void>(
    context: context,
    useFinanceTheme: true,
    detent: DaywellSheetDetent.large,
    initialChildSize: 0.72,
    minChildSize: 0.45,
    maxChildSize: 0.94,
    scrollableBuilder: (sheetCtx, scrollController) {
      final semantic = sheetCtx.daywellColors;
      final metrics = sheetCtx.daywellMetrics;
      final hairline = sheetCtx.daywellHairline;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              metrics.screenMarginHorizontal,
              metrics.spacingXs,
              metrics.spacingSm,
              metrics.spacingSm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: DaywellTypography.headline(
                            color: semantic.labelPrimary,
                          ),
                        ),
                      ),
                      SizedBox(height: metrics.spacingXxs),
                      Text(
                        subtitle,
                        style: DaywellTypography.caption1(
                          color: semantic.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                DaywellIconButton(
                  icon: DaywellIcons.close,
                  tooltip: 'Close',
                  foregroundColor: semantic.labelSecondary,
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                ),
              ],
            ),
          ),
          Divider(
            height: hairline,
            thickness: hairline,
            color: semantic.separator,
          ),
          if (onJumpToDay != null && jumpToDayLabel != null)
            Padding(
              padding: EdgeInsets.fromLTRB(
                metrics.screenMarginHorizontal,
                metrics.spacingSm,
                metrics.screenMarginHorizontal,
                0,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: DaywellButton.finance(
                  label: jumpToDayLabel,
                  leadingIcon: DaywellIcons.calendar,
                  variant: DaywellFinanceButtonVariant.tinted,
                  size: DaywellFinanceButtonSize.small,
                  onPressed: () {
                    Navigator.of(sheetCtx).pop();
                    onJumpToDay();
                  },
                ),
              ),
            ),
          Expanded(
            child: transactions.isEmpty
                ? Padding(
                    padding: EdgeInsets.all(metrics.screenMarginHorizontal),
                    child: const DaywellEmptyState.finance(
                      icon: DaywellIcons.receipt,
                      message: 'No matching transactions in this period.',
                      compact: true,
                      grouped: true,
                    ),
                  )
                : ListView(
                    controller: scrollController,
                    padding: EdgeInsets.all(metrics.screenMarginHorizontal),
                    children: [
                      DaywellGroupedSection.finance(
                        separatorIndent:
                            DaywellGroupedSection.leadingIconSeparatorIndent(
                          sheetCtx,
                          leadingWidth: 30.0,
                        ),
                        children: [
                          for (final vm in transactions)
                            ReportsTransactionRow(
                              vm: vm,
                              controller: controller,
                              onOpenSmsDrafts: onOpenSmsDrafts,
                              onOpenPeopleBalances: onOpenPeopleBalances,
                            ),
                        ],
                      ),
                      if (footerNote != null) ...[
                        SizedBox(height: metrics.spacingSm),
                        Text(
                          footerNote,
                          style: DaywellTypography.caption1(
                            color: semantic.labelTertiary,
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      );
    },
  );
}

/// Opens a category detail sheet showing child categories and matching entries.
Future<void> showReportsCategoryDetailSheet(
  BuildContext context, {
  required CategorySpendRow row,
  required FinanceReportPeriod period,
  required List<UnifiedTransactionViewModel> allTransactions,
  required FinanceController controller,
  VoidCallback? onOpenSmsDrafts,
  void Function({String? partyId, String? debtId})? onOpenPeopleBalances,
}) {
  final subtreeIds = FinanceReportsEngine.collectCategorySubtreeIds(row);
  final matching = filterOverviewTransactions(
    viewModels: allTransactions,
    startIso: period.startIso,
    endIso: period.effectiveComparisonEndIso,
    categoryIds: subtreeIds,
    expensesOnly: true,
  );
  return showDaywellSheet<void>(
    context: context,
    useFinanceTheme: true,
    detent: DaywellSheetDetent.large,
    initialChildSize: 0.74,
    minChildSize: 0.45,
    maxChildSize: 0.94,
    scrollableBuilder: (sheetCtx, scrollController) {
      final semantic = sheetCtx.daywellColors;
      final metrics = sheetCtx.daywellMetrics;
      final hairline = sheetCtx.daywellHairline;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              metrics.screenMarginHorizontal,
              metrics.spacingXs,
              metrics.spacingSm,
              metrics.spacingSm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          row.categoryName,
                          style: DaywellTypography.headline(
                            color: semantic.labelPrimary,
                          ),
                        ),
                      ),
                      SizedBox(height: metrics.spacingXxs),
                      Text(
                        '${FinanceUiFormatters.formatEtbCents(row.rollupCents)} '
                        '(${row.sharePercent}% of spending) · '
                        '${period.primaryLabel}',
                        style: DaywellTypography.withTabularFigures(
                          DaywellTypography.caption1(
                            color: semantic.labelSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                DaywellIconButton(
                  icon: DaywellIcons.close,
                  tooltip: 'Close',
                  foregroundColor: semantic.labelSecondary,
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                ),
              ],
            ),
          ),
          Divider(
            height: hairline,
            thickness: hairline,
            color: semantic.separator,
          ),
          Expanded(
            child: ListView(
              controller: scrollController,
              padding: EdgeInsets.all(metrics.screenMarginHorizontal),
              children: [
                if (row.children.isNotEmpty) ...[
                  DaywellGroupedSection.finance(
                    title: 'Subcategories',
                    cardPadding: EdgeInsets.all(metrics.spacingCompact),
                    showSeparators: false,
                    children: [
                      for (var i = 0; i < row.children.length; i++) ...[
                        if (i > 0) SizedBox(height: metrics.spacingSm),
                        InkWell(
                          borderRadius: BorderRadius.circular(
                            metrics.smallRadius,
                          ),
                          onTap: () => unawaited(
                            showReportsCategoryDetailSheet(
                              sheetCtx,
                              row: row.children[i],
                              period: period,
                              allTransactions: allTransactions,
                              controller: controller,
                              onOpenSmsDrafts: onOpenSmsDrafts,
                              onOpenPeopleBalances: onOpenPeopleBalances,
                            ),
                          ),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              vertical: metrics.spacingXxs,
                            ),
                            child: DaywellProgressBar.finance(
                              value: row.children[i].exactShareRatio
                                  .clamp(0.0, 1.0),
                              label: row.children[i].categoryName,
                              valueText:
                                  '${FinanceUiFormatters.formatEtbCents(row.children[i].rollupCents)} '
                                  '(${row.children[i].sharePercent}%)',
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  SizedBox(height: metrics.spacingMd),
                ],
                if (matching.isEmpty)
                  const DaywellEmptyState.finance(
                    icon: DaywellIcons.receipt,
                    message: 'No transactions found for this category.',
                    compact: true,
                    grouped: true,
                  )
                else
                  DaywellGroupedSection.finance(
                    title: 'Entries (${matching.length})',
                    separatorIndent:
                        DaywellGroupedSection.leadingIconSeparatorIndent(
                      sheetCtx,
                      leadingWidth: 30.0,
                    ),
                    children: [
                      for (final vm in matching)
                        ReportsTransactionRow(
                          vm: vm,
                          controller: controller,
                          onOpenSmsDrafts: onOpenSmsDrafts,
                          onOpenPeopleBalances: onOpenPeopleBalances,
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// Reports transaction row displaying Ethiopian civil dates while reusing
/// [FinanceTransactionDetailSheet] and semantic direction colors/icons.
class ReportsTransactionRow extends StatelessWidget {
  final UnifiedTransactionViewModel vm;
  final FinanceController controller;
  final VoidCallback? onOpenSmsDrafts;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;

  const ReportsTransactionRow({
    super.key,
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
        ? FinanceUiFormatters.formatEthiopianDayShort(parsedDate)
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
