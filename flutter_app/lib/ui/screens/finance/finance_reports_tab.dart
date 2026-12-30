import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../application/finance/finance_reports_cache.dart';
import '../../../application/finance/finance_state.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_reports_engine.dart';
import '../../../domain/finance/unified_transaction_presenter.dart';
import '../../../services/export/finance_export_service.dart';
import '../../widgets/finance/finance_modal_theme.dart';
import '../../widgets/finance/finance_overview_insight_sheets.dart'
    show filterOverviewTransactions;
import '../../widgets/finance/finance_reports_sections.dart';
import '../../widgets/finance/finance_reports_sheets.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/finance/finance_transaction_detail_sheet.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_formatters.dart';

/// Destination display mode for [FinanceReportsTab] (Stage F8B).
enum FinanceReportsViewMode {
  /// Default combined Reports & Export Hub screen.
  all,

  /// Financial reports, period comparison, summaries, and toggleable detailed
  /// financial statements only.
  reportsOnly,

  /// Ledger integrity diagnostics, Finance-only JSON portability, SQLite
  /// analytical export, and individual CSV exports rendered directly expanded.
  auditOnly,
}

/// Daywell Finance Reports Tab (Stage 2 Quiet Ledger redesign):
/// Ethiopian-first `Today | Week | Month` personal financial understanding &
/// planning destination with `More Ranges` (Ethiopian Year, Last 30 Days,
/// Custom Ethiopian range, Gregorian Year), honest planning outlook,
/// deterministic insights, interactive charts/drilldowns, collapsed Detailed
/// Financial Statements, and preserved `auditOnly` diagnostics/exports.
class FinanceReportsTab extends StatefulWidget {
  final FinanceController controller;
  final FinanceReportsViewMode viewMode;
  final VoidCallback? onOpenSmsDrafts;
  final VoidCallback? onOpenPlan;
  final void Function({String? partyId, String? debtId})? onOpenPeopleBalances;

  const FinanceReportsTab({
    super.key,
    required this.controller,
    this.viewMode = FinanceReportsViewMode.all,
    this.onOpenSmsDrafts,
    this.onOpenPlan,
    this.onOpenPeopleBalances,
  });

  @override
  State<FinanceReportsTab> createState() => _FinanceReportsTabState();
}

class _FinanceReportsTabState extends State<FinanceReportsTab> {
  final FinanceReportsCache _cache = FinanceReportsCache();

  FinanceReportsTabMode _tabMode = FinanceReportsTabMode.month;
  FinanceExtendedRangeMode _extendedMode = FinanceExtendedRangeMode.none;

  late CalendarDate _dayAnchor;
  late CalendarDate _weekAnchor;
  late int _ethYear;
  late int _ethMonth;
  late int _gregYear;
  CalendarDate? _customStart;
  CalendarDate? _customEnd;
  CalendarDate? _jumpBackWeekAnchor;

  int? _selectedChartIndex;
  bool _showAllCategories = false;
  String? _selectedTodayCategoryId;

  String? _portabilityStatusMessage;
  bool _portabilityStatusIsError = false;

  bool _showDetailedStatements = false;
  bool _showAuditAndExport = true;
  bool _showCsvExports = false;

  @override
  void initState() {
    super.initState();
    final today = CalendarDate.today();
    final ethToday = today.toEthiopian();
    _dayAnchor = today;
    _weekAnchor = today;
    _ethYear = ethToday.year;
    _ethMonth = ethToday.month;
    _gregYear = today.year;
  }

  void _selectTabMode(FinanceReportsTabMode mode) {
    if (_tabMode == mode && _extendedMode == FinanceExtendedRangeMode.none) {
      return;
    }
    setState(() {
      _tabMode = mode;
      _extendedMode = FinanceExtendedRangeMode.none;
      _selectedChartIndex = null;
      _selectedTodayCategoryId = null;
      _showAllCategories = false;
      if (mode != FinanceReportsTabMode.today) {
        _jumpBackWeekAnchor = null;
      }
    });
  }

  void _returnToCurrentMonth() {
    final today = CalendarDate.today();
    final ethToday = today.toEthiopian();
    setState(() {
      _tabMode = FinanceReportsTabMode.month;
      _extendedMode = FinanceExtendedRangeMode.none;
      _ethYear = ethToday.year;
      _ethMonth = ethToday.month;
      _selectedChartIndex = null;
      _selectedTodayCategoryId = null;
      _showAllCategories = false;
      _jumpBackWeekAnchor = null;
    });
  }

  void _stepDay(int delta, CalendarDate today) {
    final next = _dayAnchor.addDays(delta);
    if (next.jdn > today.jdn) return;
    setState(() {
      _dayAnchor = next;
      _selectedTodayCategoryId = null;
      _jumpBackWeekAnchor = null;
    });
  }

  void _stepWeek(int delta, CalendarDate today) {
    final next = _weekAnchor.addDays(delta * 7);
    if (delta > 0 && _weekAnchor.jdn >= today.jdn) return;
    final clamped = next.jdn > today.jdn ? today : next;
    setState(() {
      _weekAnchor = clamped;
      _selectedChartIndex = null;
      _showAllCategories = false;
    });
  }

  void _handleEthMonthChanged(int nextYear, int nextMonth, CalendarDate today) {
    final ethToday = today.toEthiopian();
    final isAfterToday = nextYear > ethToday.year ||
        (nextYear == ethToday.year && nextMonth > ethToday.month);
    setState(() {
      if (isAfterToday) {
        _ethYear = ethToday.year;
        _ethMonth = ethToday.month;
      } else {
        _ethYear = nextYear;
        _ethMonth = nextMonth;
      }
      _selectedChartIndex = null;
      _showAllCategories = false;
    });
  }

  void _stepEthYear(int delta, CalendarDate today) {
    final ethToday = today.toEthiopian();
    final next = _ethYear + delta;
    if (next > ethToday.year) return;
    setState(() {
      _ethYear = next;
      _selectedChartIndex = null;
      _showAllCategories = false;
    });
  }

  void _stepGregYear(int delta, CalendarDate today) {
    final next = _gregYear + delta;
    if (next > today.year) return;
    setState(() {
      _gregYear = next;
      _selectedChartIndex = null;
      _showAllCategories = false;
    });
  }

  Future<void> _openMoreRangesSheet(CalendarDate today) async {
    final picked = await showReportsMoreRangesSheet(
      context,
      currentMode: _extendedMode,
    );
    if (picked == null || !mounted) return;
    if (picked == FinanceExtendedRangeMode.custom) {
      await _openCustomRangeSheet(today);
      return;
    }
    setState(() {
      _extendedMode = picked;
      _selectedChartIndex = null;
      _selectedTodayCategoryId = null;
      _showAllCategories = false;
      _jumpBackWeekAnchor = null;
    });
  }

  Future<void> _openCustomRangeSheet(CalendarDate today) async {
    final range = await showReportsCustomRangeSheet(
      context,
      initialStart: _customStart ?? today.addDays(-29),
      initialEnd: _customEnd ?? today,
      today: today,
    );
    if (range == null || !mounted) return;
    setState(() {
      _customStart = range.start;
      _customEnd = range.end;
      _extendedMode = FinanceExtendedRangeMode.custom;
      _selectedChartIndex = null;
      _selectedTodayCategoryId = null;
      _showAllCategories = false;
      _jumpBackWeekAnchor = null;
    });
  }

  void _jumpToDayFromWeek(CalendarDate day, CalendarDate weekAnchor) {
    setState(() {
      _jumpBackWeekAnchor = weekAnchor;
      _dayAnchor = day;
      _tabMode = FinanceReportsTabMode.today;
      _extendedMode = FinanceExtendedRangeMode.none;
      _selectedChartIndex = null;
      _selectedTodayCategoryId = null;
    });
  }

  void _returnToWeekFromDay() {
    final anchor = _jumpBackWeekAnchor;
    if (anchor == null) return;
    setState(() {
      _weekAnchor = anchor;
      _jumpBackWeekAnchor = null;
      _tabMode = FinanceReportsTabMode.week;
      _extendedMode = FinanceExtendedRangeMode.none;
      _selectedChartIndex = null;
      _selectedTodayCategoryId = null;
    });
  }

  void _openPeriodTransactionsSheet(
    BuildContext context, {
    required String title,
    required String subtitle,
    required List<UnifiedTransactionViewModel> transactions,
    String? footerNote,
    VoidCallback? onJumpToDay,
    String? jumpToDayLabel,
  }) {
    unawaited(
      showReportsTransactionsSheet(
        context,
        title: title,
        subtitle: subtitle,
        transactions: transactions,
        controller: widget.controller,
        onOpenSmsDrafts: widget.onOpenSmsDrafts,
        onOpenPeopleBalances: widget.onOpenPeopleBalances,
        footerNote: footerNote,
        onJumpToDay: onJumpToDay,
        jumpToDayLabel: jumpToDayLabel,
      ),
    );
  }

  void _handleInsightTap(
    BuildContext context,
    FinanceReportInsight insight,
    FinanceReportPeriod period,
    List<UnifiedTransactionViewModel> allVms,
    FinanceCategoryReportBundle categories,
  ) {
    switch (insight.action) {
      case FinanceInsightAction.none:
        return;
      case FinanceInsightAction.smsDrafts:
        widget.onOpenSmsDrafts?.call();
        return;
      case FinanceInsightAction.plan:
        widget.onOpenPlan?.call();
        return;
      case FinanceInsightAction.transactions:
        final startIso = insight.drilldownStartIso ?? period.startIso;
        final endIso = insight.drilldownEndIso ?? period.endIso;
        final matching = filterOverviewTransactions(
          viewModels: allVms,
          startIso: startIso,
          endIso: endIso,
          categoryIds: insight.drilldownCategoryIds,
        );
        _openPeriodTransactionsSheet(
          context,
          title: insight.title,
          subtitle: insight.evidenceLabel,
          transactions: matching,
          footerNote: insight.body,
        );
        return;
      case FinanceInsightAction.category:
        final ids = insight.drilldownCategoryIds;
        if (ids != null && ids.isNotEmpty) {
          final targetRow = _findCategoryRowById(
            categories.report.rows,
            ids.first,
          );
          if (targetRow != null) {
            unawaited(
              showReportsCategoryDetailSheet(
                context,
                row: targetRow,
                period: period,
                allTransactions: allVms,
                controller: widget.controller,
                onOpenSmsDrafts: widget.onOpenSmsDrafts,
                onOpenPeopleBalances: widget.onOpenPeopleBalances,
              ),
            );
            return;
          }
        }
        final matching = filterOverviewTransactions(
          viewModels: allVms,
          startIso: insight.drilldownStartIso ?? period.startIso,
          endIso: insight.drilldownEndIso ?? period.endIso,
          categoryIds: ids,
          expensesOnly: true,
        );
        _openPeriodTransactionsSheet(
          context,
          title: insight.title,
          subtitle: insight.evidenceLabel,
          transactions: matching,
          footerNote: insight.body,
        );
        return;
      case FinanceInsightAction.entryDetail:
        final entryId = insight.drilldownEntryId;
        if (entryId == null || entryId.isEmpty) return;
        unawaited(
          FinanceTransactionDetailSheet.show(
            context,
            controller: widget.controller,
            initialEntryId: entryId,
            onOpenSmsDrafts: widget.onOpenSmsDrafts,
            onOpenPeopleBalances: widget.onOpenPeopleBalances,
          ),
        );
        return;
    }
  }

  CategorySpendRow? _findCategoryRowById(
    List<CategorySpendRow> rows,
    String targetId,
  ) {
    for (final row in rows) {
      if (row.categoryId == targetId) return row;
      final nested = _findCategoryRowById(row.children, targetId);
      if (nested != null) return nested;
    }
    return null;
  }

  TextStyle _tabularMonoStyle(Color color) {
    return DaywellTypography.withTabularFigures(
      DaywellTypography.mono(color: color),
    );
  }

  Color _deltaColor(BuildContext context, MetricComparisonDelta delta) {
    final semantic = context.daywellColors;
    if (delta.isPositiveOutcome == true) return semantic.income;
    if (delta.isPositiveOutcome == false) return semantic.expense;
    return semantic.labelSecondary;
  }

  String _formatDeltaText(MetricComparisonDelta delta) {
    final formatted = FinanceUiFormatters.formatEtbCents(
      delta.deltaCents,
      includePlusSign: true,
    );
    return '$formatted (${delta.percentageDisplay})';
  }

  @override
  Widget build(BuildContext context) {
    Widget content = Builder(
      builder: _buildReportsContent,
    );
    if (!DaywellFinanceTheme.isActive(context)) {
      content = FinanceThemeScope(child: content);
    }
    return content;
  }

  Widget _buildReportsContent(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final state = widget.controller.state;
    final today = CalendarDate.today();
    final todayIso = today.toIsoString();
    final showReports = widget.viewMode != FinanceReportsViewMode.auditOnly;
    final showAudit = widget.viewMode != FinanceReportsViewMode.reportsOnly;
    final isAuditOnly = widget.viewMode == FinanceReportsViewMode.auditOnly;
    final children = <Widget>[];

    if (showReports) {
      final snapshot = _cache.periodSnapshot(
        state,
        tabMode: _tabMode,
        extendedMode: _extendedMode,
        dayAnchor: _dayAnchor,
        weekAnchor: _weekAnchor,
        ethYear: _ethYear,
        ethMonth: _ethMonth,
        gregYear: _gregYear,
        customStart: _customStart,
        customEnd: _customEnd,
        today: today,
      );
      final period = snapshot.period;
      final presented = _cache.presentedTransactions(state);
      final allVms = presented.activeEtbSorted;
      final outlook = _cache.planningOutlook(state, today: today);
      final pendingSmsCount = _cache.pendingSmsDraftCount(state);
      final accountBalances = _cache.accountBalances(state);
      final savingsVaults = _cache.savingsVaults(state);
      final balanceSheet = _cache.balanceSheet(state, today: today);

      final isTodayMode = !period.isExtendedRange &&
          period.tabMode == FinanceReportsTabMode.today;
      final isWeekMode = !period.isExtendedRange &&
          period.tabMode == FinanceReportsTabMode.week;

      children.addAll(<Widget>[
        _buildTopHeader(context, today),
        SizedBox(height: metrics.spacingSm),
        DaywellSegmentedControl<FinanceReportsTabMode>.finance(
          key: const ValueKey<String>('reports_mode_segmented'),
          semanticLabel: 'Report timeframe',
          selectedValue: _tabMode,
          onChanged: _selectTabMode,
          options: const [
            DaywellSegmentOption<FinanceReportsTabMode>(
              value: FinanceReportsTabMode.today,
              label: 'Today',
            ),
            DaywellSegmentOption<FinanceReportsTabMode>(
              value: FinanceReportsTabMode.week,
              label: 'Week',
            ),
            DaywellSegmentOption<FinanceReportsTabMode>(
              value: FinanceReportsTabMode.month,
              label: 'Month',
            ),
          ],
        ),
        if (period.isExtendedRange) ...[
          SizedBox(height: metrics.spacingSm),
          _buildExtendedRangeBanner(context, period),
        ],
        SizedBox(height: metrics.spacingSm),
        _buildPeriodNavigator(context, period, today),
        SizedBox(height: metrics.spacingMd),
        if (isTodayMode)
          ..._buildTodayBody(
            context,
            snapshot: snapshot,
            allVms: allVms,
            outlook: outlook,
            pendingSmsCount: pendingSmsCount,
          )
        else if (isWeekMode)
          ..._buildWeekBody(
            context,
            snapshot: snapshot,
            allVms: allVms,
            outlook: outlook,
          )
        else
          ..._buildMonthOrExtendedBody(
            context,
            snapshot: snapshot,
            allVms: allVms,
            outlook: outlook,
            savingsVaults: savingsVaults,
            balanceSheet: balanceSheet,
            accountBalances: accountBalances,
          ),
        SizedBox(height: metrics.spacingMd),
      ]);
    }

    if (isAuditOnly) {
      children.addAll(<Widget>[
        _buildAuditSection(context, state),
        SizedBox(height: metrics.spacingMd),
        _buildExportAndPortabilitySection(context, state, todayIso),
      ]);
    } else if (showAudit) {
      children.addAll(<Widget>[
        _buildToggleSectionHeader(
          title: 'Diagnostics & Data Exports',
          isExpanded: _showAuditAndExport,
          onToggle: () =>
              setState(() => _showAuditAndExport = !_showAuditAndExport),
        ),
        if (_showAuditAndExport) ...[
          SizedBox(height: metrics.spacingSm),
          _buildAuditSection(context, state),
          SizedBox(height: metrics.spacingMd),
          _buildExportAndPortabilitySection(context, state, todayIso),
        ],
      ]);
    }

    children.add(SizedBox(height: metrics.spacingLg));

    return ColoredBox(
      color: semantic.groupedBackground,
      child: ListView(
        key: ValueKey<FinanceReportsViewMode>(widget.viewMode),
        padding: EdgeInsets.symmetric(
          horizontal: metrics.screenMarginHorizontal,
          vertical: metrics.spacingMd,
        ),
        children: children,
      ),
    );
  }

  Widget _buildTopHeader(BuildContext context, CalendarDate today) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              'Reports',
              style: DaywellTypography.title2(color: semantic.labelPrimary)
                  .copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ),
        SizedBox(width: metrics.spacingSm),
        DaywellButton.finance(
          key: const ValueKey<String>('reports_more_ranges_button'),
          label: 'More Ranges',
          leadingIcon: DaywellIcons.calendar,
          variant: DaywellFinanceButtonVariant.plain,
          size: DaywellFinanceButtonSize.small,
          onPressed: () => unawaited(_openMoreRangesSheet(today)),
        ),
      ],
    );
  }

  Widget _buildExtendedRangeBanner(
    BuildContext context,
    FinanceReportPeriod period,
  ) {
    return DaywellStatusBanner.finance(
      message: 'Showing ${period.primaryLabel} · ${period.secondaryLabel}',
      tone: DaywellStatusTone.info,
      actionLabel: 'Return to Month',
      onActionPressed: _returnToCurrentMonth,
    );
  }

  Widget _buildPeriodNavigator(
    BuildContext context,
    FinanceReportPeriod period,
    CalendarDate today,
  ) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;

    if (!period.isExtendedRange &&
        period.tabMode == FinanceReportsTabMode.month) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DaywellCalendarMonthSelector.finance(
            year: _ethYear,
            month: _ethMonth,
            system: CalendarSystem.ethiopian,
            showSecondaryDateRange: true,
            onChanged: (y, m) => _handleEthMonthChanged(y, m, today),
          ),
          if (period.isPagume) ...[
            SizedBox(height: metrics.spacingXxs),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: metrics.spacingXs),
              child: Text(
                'Pagume · ${period.daysInCurrent}-day 13th month '
                '(compared by daily average)',
                textAlign: TextAlign.center,
                style:
                    DaywellTypography.caption2(color: semantic.labelTertiary),
              ),
            ),
          ],
        ],
      );
    }

    VoidCallback? onPrev;
    VoidCallback? onNext;
    String prevTooltip = 'Previous period';
    String nextTooltip = 'Next period';

    if (period.extendedMode == FinanceExtendedRangeMode.ethiopianYear) {
      onPrev = () => _stepEthYear(-1, today);
      onNext = period.canStepNext ? () => _stepEthYear(1, today) : null;
      prevTooltip = 'Previous Ethiopian year';
      nextTooltip = 'Next Ethiopian year';
    } else if (period.extendedMode == FinanceExtendedRangeMode.gregorianYear) {
      onPrev = () => _stepGregYear(-1, today);
      onNext = period.canStepNext ? () => _stepGregYear(1, today) : null;
      prevTooltip = 'Previous Gregorian year';
      nextTooltip = 'Next Gregorian year';
    } else if (!period.isExtendedRange &&
        period.tabMode == FinanceReportsTabMode.today) {
      onPrev = () => _stepDay(-1, today);
      onNext = period.canStepNext ? () => _stepDay(1, today) : null;
      prevTooltip = 'Previous day';
      nextTooltip = 'Next day';
    } else if (!period.isExtendedRange &&
        period.tabMode == FinanceReportsTabMode.week) {
      onPrev = () => _stepWeek(-1, today);
      onNext = period.canStepNext ? () => _stepWeek(1, today) : null;
      prevTooltip = 'Previous week';
      nextTooltip = 'Next week';
    } else if (period.extendedMode == FinanceExtendedRangeMode.custom) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: semantic.groupedSecondaryBackground,
          borderRadius: BorderRadius.circular(metrics.smallRadius),
          border: Border.all(color: semantic.separator, width: hairline),
        ),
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
                  children: [
                    Text(
                      period.primaryLabel,
                      style: DaywellTypography.subhead(
                        color: semantic.labelPrimary,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      period.secondaryLabel,
                      style: DaywellTypography.caption1(
                        color: semantic.labelSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              DaywellButton.finance(
                label: 'Change',
                variant: DaywellFinanceButtonVariant.plain,
                size: DaywellFinanceButtonSize.small,
                onPressed: () => unawaited(_openCustomRangeSheet(today)),
              ),
            ],
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: semantic.groupedSecondaryBackground,
        borderRadius: BorderRadius.circular(metrics.smallRadius),
        border: Border.all(color: semantic.separator, width: hairline),
      ),
      child: Row(
        children: [
          if (onPrev != null)
            DaywellIconButton(
              icon: DaywellIcons.chevronLeft,
              tooltip: prevTooltip,
              foregroundColor: semantic.tint,
              onPressed: onPrev,
            )
          else
            SizedBox(width: metrics.spacingCompact),
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: metrics.spacingXs),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    period.primaryLabel,
                    textAlign: TextAlign.center,
                    style: DaywellTypography.subhead(
                      color: semantic.labelPrimary,
                    ).copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    period.secondaryLabel,
                    textAlign: TextAlign.center,
                    style: DaywellTypography.caption1(
                      color: semantic.labelSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (onPrev != null)
            DaywellIconButton(
              icon: DaywellIcons.chevronRight,
              tooltip: nextTooltip,
              foregroundColor:
                  onNext != null ? semantic.tint : semantic.labelTertiary,
              onPressed: onNext,
            )
          else
            SizedBox(width: metrics.spacingCompact),
        ],
      ),
    );
  }

  List<Widget> _buildTodayBody(
    BuildContext context, {
    required FinanceReportsPeriodSnapshot snapshot,
    required List<UnifiedTransactionViewModel> allVms,
    required FinancePlanningOutlook outlook,
    required int pendingSmsCount,
  }) {
    final metrics = context.daywellMetrics;
    final period = snapshot.period;
    final dayVms = filterOverviewTransactions(
      viewModels: allVms,
      startIso: period.startIso,
      endIso: period.endIso,
    );

    final filteredDayVms = _selectedTodayCategoryId == null
        ? dayVms
        : _filterVmsByCategoryId(
            allVms: allVms,
            period: period,
            rows: snapshot.categories.report.rows,
            categoryId: _selectedTodayCategoryId!,
          );

    final dueOrOverdueCount =
        outlook.overdueItems.length + outlook.dueTodayItems.length;

    return <Widget>[
      if (_jumpBackWeekAnchor != null) ...[
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: DaywellButton.finance(
            label: 'Back to week',
            leadingIcon: DaywellIcons.chevronLeft,
            variant: DaywellFinanceButtonVariant.plain,
            size: DaywellFinanceButtonSize.small,
            onPressed: _returnToWeekFromDay,
          ),
        ),
        SizedBox(height: metrics.spacingXs),
      ],
      ReportsHeadlineSummaryCard(
        period: period,
        comparison: snapshot.comparison,
        cashMovement: snapshot.cashMovement,
        typicalWeekday: snapshot.typicalWeekday,
      ),
      if (pendingSmsCount > 0) ...[
        SizedBox(height: metrics.spacingSm),
        DaywellStatusBanner.finance(
          message: pendingSmsCount == 1
              ? '1 bank SMS message awaiting review (not yet counted)'
              : '$pendingSmsCount bank SMS messages awaiting review (not yet counted)',
          tone: DaywellStatusTone.info,
          actionLabel: widget.onOpenSmsDrafts != null ? 'Review' : null,
          onActionPressed: widget.onOpenSmsDrafts,
        ),
      ],
      if (dueOrOverdueCount > 0) ...[
        SizedBox(height: metrics.spacingSm),
        DaywellStatusBanner.finance(
          message: dueOrOverdueCount == 1
              ? '1 scheduled bill is overdue or due today'
              : '$dueOrOverdueCount scheduled bills are overdue or due today',
          tone: outlook.overdueItems.isNotEmpty
              ? DaywellStatusTone.warning
              : DaywellStatusTone.info,
          actionLabel: widget.onOpenPlan != null ? 'Open Plan' : null,
          onActionPressed: widget.onOpenPlan,
        ),
      ],
      if (snapshot.categories.comparisonRows.length >= 2) ...[
        SizedBox(height: metrics.spacingMd),
        ReportsCategoryBreakdownSection(
          bundle: snapshot.categories,
          showAllCategories: _showAllCategories,
          onToggleShowAll: () =>
              setState(() => _showAllCategories = !_showAllCategories),
          selectedCategoryId: _selectedTodayCategoryId,
          initialLimit: 5,
          onTapCategory: (row) {
            setState(() {
              _selectedTodayCategoryId =
                  _selectedTodayCategoryId == row.categoryId
                      ? null
                      : row.categoryId;
            });
          },
        ),
      ],
      SizedBox(height: metrics.spacingMd),
      ReportsActivitySection(
        title: _selectedTodayCategoryId != null
            ? 'Filtered Activity'
            : "Day's Activity",
        items: filteredDayVms,
        controller: widget.controller,
        onOpenSmsDrafts: widget.onOpenSmsDrafts,
        onOpenPeopleBalances: widget.onOpenPeopleBalances,
        viewAllLabel: _selectedTodayCategoryId != null ? 'Clear filter' : null,
        onViewAll: _selectedTodayCategoryId != null
            ? () => setState(() => _selectedTodayCategoryId = null)
            : null,
        emptyState: DaywellEmptyState.finance(
          icon: DaywellIcons.checkCircleOutline,
          message: 'No spending or income recorded for ${period.primaryLabel}.',
          actionLabel: 'View Yesterday',
          onActionPressed: () => _stepDay(-1, CalendarDate.today()),
          compact: true,
          grouped: true,
        ),
      ),
      SizedBox(height: metrics.spacingMd),
      ReportsPlanningOutlookSection(
        outlook: outlook,
        onOpenPlan: widget.onOpenPlan,
        onOpenPeopleBalances: widget.onOpenPeopleBalances,
        compact: true,
      ),
    ];
  }

  List<UnifiedTransactionViewModel> _filterVmsByCategoryId({
    required List<UnifiedTransactionViewModel> allVms,
    required FinanceReportPeriod period,
    required List<CategorySpendRow> rows,
    required String categoryId,
  }) {
    final matched = _findCategoryRowById(rows, categoryId);
    final ids = matched != null
        ? FinanceReportsEngine.collectCategorySubtreeIds(matched)
        : <String>{categoryId};
    return filterOverviewTransactions(
      viewModels: allVms,
      startIso: period.startIso,
      endIso: period.endIso,
      categoryIds: ids,
      expensesOnly: true,
    );
  }

  List<Widget> _buildWeekBody(
    BuildContext context, {
    required FinanceReportsPeriodSnapshot snapshot,
    required List<UnifiedTransactionViewModel> allVms,
    required FinancePlanningOutlook outlook,
  }) {
    final metrics = context.daywellMetrics;
    final period = snapshot.period;
    final weekVms = filterOverviewTransactions(
      viewModels: allVms,
      startIso: period.startIso,
      endIso: period.endIso,
    );
    final largest = List<UnifiedTransactionViewModel>.of(weekVms)
      ..sort((a, b) => b.amountCents.abs().compareTo(a.amountCents.abs()));
    final topFive = largest.take(5).toList(growable: false);

    final selectedBucket = (_selectedChartIndex != null &&
            _selectedChartIndex! >= 0 &&
            _selectedChartIndex! < snapshot.chartBuckets.length)
        ? snapshot.chartBuckets[_selectedChartIndex!]
        : null;

    return <Widget>[
      ReportsHeadlineSummaryCard(
        period: period,
        comparison: snapshot.comparison,
        cashMovement: snapshot.cashMovement,
      ),
      if (snapshot.chartBuckets.any((b) => b.hasActivity)) ...[
        SizedBox(height: metrics.spacingMd),
        ReportsChartSection(
          period: period,
          buckets: snapshot.chartBuckets,
          selectedIndex: _selectedChartIndex,
          onSelectBucket: (idx) {
            setState(() {
              _selectedChartIndex = _selectedChartIndex == idx ? null : idx;
            });
          },
          onJumpToSelectedDay: selectedBucket == null
              ? null
              : () => _jumpToDayFromWeek(selectedBucket.start, _weekAnchor),
          onOpenSelectedBucketTransactions: selectedBucket == null
              ? null
              : () {
                  final bucketVms = filterOverviewTransactions(
                    viewModels: allVms,
                    startIso: selectedBucket.start.toIsoString(),
                    endIso: selectedBucket.end.toIsoString(),
                  );
                  _openPeriodTransactionsSheet(
                    context,
                    title: selectedBucket.label,
                    subtitle: '${bucketVms.length} entries',
                    transactions: bucketVms,
                    jumpToDayLabel: 'View day',
                    onJumpToDay: () =>
                        _jumpToDayFromWeek(selectedBucket.start, _weekAnchor),
                  );
                },
        ),
      ],
      if (snapshot.insights.isNotEmpty) ...[
        SizedBox(height: metrics.spacingMd),
        ReportsInsightsSection(
          insights: snapshot.insights,
          onTapInsight: (insight) => _handleInsightTap(
            context,
            insight,
            period,
            allVms,
            snapshot.categories,
          ),
        ),
      ],
      SizedBox(height: metrics.spacingMd),
      ReportsCategoryBreakdownSection(
        bundle: snapshot.categories,
        showAllCategories: _showAllCategories,
        onToggleShowAll: () =>
            setState(() => _showAllCategories = !_showAllCategories),
        onTapCategory: (row) => unawaited(
          showReportsCategoryDetailSheet(
            context,
            row: row,
            period: period,
            allTransactions: allVms,
            controller: widget.controller,
            onOpenSmsDrafts: widget.onOpenSmsDrafts,
            onOpenPeopleBalances: widget.onOpenPeopleBalances,
          ),
        ),
      ),
      SizedBox(height: metrics.spacingMd),
      ReportsPlanningOutlookSection(
        outlook: outlook,
        onOpenPlan: widget.onOpenPlan,
        onOpenPeopleBalances: widget.onOpenPeopleBalances,
        compact: true,
      ),
      SizedBox(height: metrics.spacingMd),
      ReportsActivitySection(
        title: 'Largest Transactions',
        items: topFive,
        controller: widget.controller,
        onOpenSmsDrafts: widget.onOpenSmsDrafts,
        onOpenPeopleBalances: widget.onOpenPeopleBalances,
        viewAllLabel:
            weekVms.length > 5 ? 'View all (${weekVms.length})' : null,
        onViewAll: weekVms.length > 5
            ? () => _openPeriodTransactionsSheet(
                  context,
                  title: period.primaryLabel,
                  subtitle: period.secondaryLabel,
                  transactions: weekVms,
                )
            : null,
        emptyState: DaywellEmptyState.finance(
          icon: DaywellIcons.receipt,
          message: 'No transactions recorded during ${period.primaryLabel}.',
          compact: true,
          grouped: true,
        ),
      ),
    ];
  }

  List<Widget> _buildMonthOrExtendedBody(
    BuildContext context, {
    required FinanceReportsPeriodSnapshot snapshot,
    required List<UnifiedTransactionViewModel> allVms,
    required FinancePlanningOutlook outlook,
    required SavingsVaultsReport savingsVaults,
    required AlignedBalanceSheetReport balanceSheet,
    required AccountBalancesReport accountBalances,
  }) {
    final metrics = context.daywellMetrics;
    final period = snapshot.period;
    final selectedBucket = (_selectedChartIndex != null &&
            _selectedChartIndex! >= 0 &&
            _selectedChartIndex! < snapshot.chartBuckets.length)
        ? snapshot.chartBuckets[_selectedChartIndex!]
        : null;

    return <Widget>[
      ReportsHeadlineSummaryCard(
        period: period,
        comparison: snapshot.comparison,
        cashMovement: snapshot.cashMovement,
        onTapContextLine: snapshot.cashMovement.hasNonOrdinaryActivity
            ? () => setState(() => _showDetailedStatements = true)
            : null,
      ),
      if (snapshot.chartBuckets.any((b) => b.hasActivity)) ...[
        SizedBox(height: metrics.spacingMd),
        ReportsChartSection(
          period: period,
          buckets: snapshot.chartBuckets,
          selectedIndex: _selectedChartIndex,
          onSelectBucket: (idx) {
            setState(() {
              _selectedChartIndex = _selectedChartIndex == idx ? null : idx;
            });
          },
          onOpenSelectedBucketTransactions: selectedBucket == null
              ? null
              : () {
                  final bucketVms = filterOverviewTransactions(
                    viewModels: allVms,
                    startIso: selectedBucket.start.toIsoString(),
                    endIso: selectedBucket.end.toIsoString(),
                  );
                  _openPeriodTransactionsSheet(
                    context,
                    title: selectedBucket.label,
                    subtitle: '${bucketVms.length} entries',
                    transactions: bucketVms,
                  );
                },
        ),
      ],
      if (snapshot.insights.isNotEmpty) ...[
        SizedBox(height: metrics.spacingMd),
        ReportsInsightsSection(
          insights: snapshot.insights,
          onTapInsight: (insight) => _handleInsightTap(
            context,
            insight,
            period,
            allVms,
            snapshot.categories,
          ),
        ),
      ],
      SizedBox(height: metrics.spacingMd),
      ReportsCategoryBreakdownSection(
        bundle: snapshot.categories,
        showAllCategories: _showAllCategories,
        onToggleShowAll: () =>
            setState(() => _showAllCategories = !_showAllCategories),
        onTapCategory: (row) => unawaited(
          showReportsCategoryDetailSheet(
            context,
            row: row,
            period: period,
            allTransactions: allVms,
            controller: widget.controller,
            onOpenSmsDrafts: widget.onOpenSmsDrafts,
            onOpenPeopleBalances: widget.onOpenPeopleBalances,
          ),
        ),
      ),
      SizedBox(height: metrics.spacingMd),
      LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 680.0;
          final budgetSection = ReportsBudgetCheckSection(
            groups: snapshot.budgetGroups,
            onOpenPlan: widget.onOpenPlan,
          );
          final savingsSection = ReportsSavingsSection(report: savingsVaults);
          if (isWide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: budgetSection),
                SizedBox(width: metrics.spacingMd),
                Expanded(child: savingsSection),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              budgetSection,
              SizedBox(height: metrics.spacingMd),
              savingsSection,
            ],
          );
        },
      ),
      SizedBox(height: metrics.spacingMd),
      ReportsPlanningOutlookSection(
        outlook: outlook,
        onOpenPlan: widget.onOpenPlan,
        onOpenPeopleBalances: widget.onOpenPeopleBalances,
      ),
      SizedBox(height: metrics.spacingMd),
      _buildToggleSectionHeader(
        title: 'Detailed Financial Statements',
        isExpanded: _showDetailedStatements,
        onToggle: () => setState(
          () => _showDetailedStatements = !_showDetailedStatements,
        ),
      ),
      if (_showDetailedStatements) ...[
        SizedBox(height: metrics.spacingSm),
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 680.0;
            final cashStmt = ReportsCashMovementStatement(
              movement: snapshot.cashMovement,
            );
            final netWorthStmt = ReportsNetWorthStatement(
              sheet: balanceSheet,
            );
            if (isWide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: cashStmt),
                  SizedBox(width: metrics.spacingMd),
                  Expanded(child: netWorthStmt),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                cashStmt,
                SizedBox(height: metrics.spacingMd),
                netWorthStmt,
              ],
            );
          },
        ),
        SizedBox(height: metrics.spacingMd),
        ReportsAccountBalancesStatement(report: accountBalances),
      ],
    ];
  }

  Widget _buildToggleSectionHeader({
    required String title,
    required bool isExpanded,
    required VoidCallback onToggle,
  }) {
    return DaywellSectionHeader(
      title: title,
      trailing: DaywellButton.finance(
        label: isExpanded ? 'Hide' : 'Show',
        variant: DaywellFinanceButtonVariant.plain,
        size: DaywellFinanceButtonSize.small,
        onPressed: onToggle,
      ),
    );
  }

  Widget _buildAuditSection(BuildContext context, FinanceModuleState state) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final audit = state.debtControlAudit;
    final report = state.migrationReport;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FinanceSectionBar(
          title: 'Ledger Integrity & v7 Audit',
          trailing: DaywellButton.finance(
            label: 'Refresh Audit',
            leadingIcon: DaywellIcons.verified,
            variant: DaywellFinanceButtonVariant.plain,
            size: DaywellFinanceButtonSize.small,
            onPressed: widget.controller.refreshAuditDiagnostics,
          ),
        ),
        SizedBox(height: metrics.spacingSm),
        DaywellGroupedSection(
          cardPadding: EdgeInsets.symmetric(
            horizontal: metrics.spacingCompact,
            vertical: metrics.spacingSm,
          ),
          showSeparators: false,
          children: [
            if (audit != null) ...[
              _reportRow(
                context,
                'Debt Control Reconciliation',
                audit.isTierABalanced ? 'Balanced' : 'Mismatch Detected',
                valueColor:
                    audit.isTierABalanced ? semantic.income : semantic.error,
                showDivider: report != null ||
                    state.unverifiedLegacyPaidCount > 0 ||
                    !audit.isTierABalanced,
              ),
              if (!audit.isTierABalanced)
                for (final detail in audit.mismatchDetails)
                  Padding(
                    padding: EdgeInsets.only(top: metrics.spacingXxs),
                    child: Text(
                      '• $detail',
                      style: DaywellTypography.footnote(color: semantic.error),
                    ),
                  ),
            ],
            if (report != null) ...[
              _reportRow(
                context,
                'Migration Baseline',
                'v${report.fromVersion} -> v${report.toVersion}',
                showDivider: true,
              ),
              _reportRow(
                context,
                'Accounts Audited / Opening Entries',
                '${report.accountsAudited} / ${report.entriesCreated}',
                showDivider: report.legacyPaidFlaggedCount > 0 ||
                    report.summary.isNotEmpty ||
                    report.errors.isNotEmpty ||
                    report.warnings.isNotEmpty,
              ),
              if (report.legacyPaidFlaggedCount > 0)
                _reportRow(
                  context,
                  'Legacy Unverified Paid Flagged',
                  '${report.legacyPaidFlaggedCount}',
                  valueColor: semantic.warning,
                ),
              Padding(
                padding: EdgeInsets.symmetric(vertical: metrics.spacingXs),
                child: Text(
                  report.summary,
                  style: DaywellTypography.footnote(
                    color: semantic.labelSecondary,
                  ),
                ),
              ),
              for (final err in report.errors)
                Padding(
                  padding: EdgeInsets.only(top: metrics.spacingXs),
                  child: Text(
                    'Error: $err',
                    style: DaywellTypography.footnote(color: semantic.error),
                  ),
                ),
              for (final warn in report.warnings)
                Padding(
                  padding: EdgeInsets.only(top: metrics.spacingXs),
                  child: Text(
                    'Notice: $warn',
                    style: DaywellTypography.footnote(color: semantic.warning),
                  ),
                ),
            ] else
              Padding(
                padding: EdgeInsets.symmetric(vertical: metrics.spacingXs),
                child: Text(
                  'No v7 migration warnings recorded on this database.',
                  style: DaywellTypography.footnote(
                    color: semantic.labelSecondary,
                  ),
                ),
              ),
            if (state.unverifiedLegacyPaidCount > 0) ...[
              _reportRow(
                context,
                'Unverified Legacy Paid Commitments',
                '${state.unverifiedLegacyPaidCount}',
                valueColor: semantic.warning,
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildExportAndPortabilitySection(
    BuildContext context,
    FinanceModuleState state,
    String todayIso,
  ) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FinanceSectionBar(
          title: 'Reports Export & Finance-Only Portability Hub',
          infoTitle: 'Finance-Only Portability',
          infoMessage:
              'Finance-only JSON export and restore operate strictly on Finance records and preserve Tasks, Notes, Projects, Calendar events, Reminders, and Inbox items untouched. Full cross-module device backups live in Settings.',
        ),
        SizedBox(height: metrics.spacingSm),
        DaywellGroupedSection(
          cardPadding: EdgeInsets.all(metrics.spacingCompact),
          showSeparators: true,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Finance-Only Portability (JSON)',
                  style: DaywellTypography.subhead(
                    color: semantic.labelPrimary,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
                SizedBox(height: metrics.spacingSm),
                Wrap(
                  spacing: metrics.spacingSm,
                  runSpacing: metrics.spacingSm,
                  children: [
                    DaywellButton.finance(
                      label: 'Export Finance-Only JSON',
                      leadingIcon: DaywellIcons.download,
                      variant: DaywellFinanceButtonVariant.filled,
                      size: DaywellFinanceButtonSize.small,
                      onPressed: () async {
                        try {
                          final json =
                              await widget.controller.exportFinanceOnlyJson();
                          if (!context.mounted) return;
                          await _showExportPreviewSheet(
                            context,
                            filename: 'daywell_finance_only_$todayIso.json',
                            payload: json,
                          );
                        } catch (e) {
                          if (!mounted) return;
                          setState(() {
                            _portabilityStatusMessage = e.toString();
                            _portabilityStatusIsError = true;
                          });
                        }
                      },
                    ),
                    DaywellButton.finance(
                      label: 'Restore Finance-Only JSON',
                      leadingIcon: DaywellIcons.upload,
                      variant: DaywellFinanceButtonVariant.tinted,
                      size: DaywellFinanceButtonSize.small,
                      onPressed: () => _openFinanceOnlyImportSheet(context),
                    ),
                  ],
                ),
                if (_portabilityStatusMessage != null) ...[
                  SizedBox(height: metrics.spacingSm),
                  DaywellStatusBanner.finance(
                    message: _portabilityStatusMessage!,
                    tone: _portabilityStatusIsError
                        ? DaywellStatusTone.error
                        : DaywellStatusTone.success,
                    liveRegion: true,
                    onDismiss: () {
                      setState(() => _portabilityStatusMessage = null);
                    },
                  ),
                ],
              ],
            ),
            Padding(
              padding: EdgeInsets.only(top: metrics.spacingCompact),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Analytical SQLite Script (13 Tables)',
                    style: DaywellTypography.subhead(
                      color: semantic.labelPrimary,
                    ).copyWith(fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: metrics.spacingSm),
                  _exportButton(
                    context,
                    label: 'Analytical SQLite (.sql)',
                    filename: 'daywell_finance_export_$todayIso.sql',
                    builder: () =>
                        FinanceExportService.exportSqliteAnalyticalScript(
                      accounts: state.accounts,
                      categories: state.categories,
                      parties: state.parties,
                      entries: state.journalEntries,
                      postings: state.postings,
                      debts: state.debts,
                      allocations: state.settlementAllocations,
                      budgets: state.budgets,
                      recurringRules: state.recurringRules,
                      commitments: state.commitments,
                      commitmentSettlements: state.commitmentSettlements,
                      savingsGoals: state.savingsGoals,
                      transactions: state.transactions,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        SizedBox(height: metrics.spacingCompact),
        FinanceCollapsibleCard(
          title: 'Individual Finance CSV Tables (13 UTF-8 BOM)',
          subtitle: 'Export individual Finance tables as CSV',
          leadingIcon: DaywellIcons.download,
          isExpanded: _showCsvExports,
          onToggle: () => setState(() => _showCsvExports = !_showCsvExports),
          child: Wrap(
            spacing: metrics.spacingSm,
            runSpacing: metrics.spacingSm,
            children: [
              _exportButton(
                context,
                label: 'Accounts CSV',
                filename: 'daywell_accounts_$todayIso.csv',
                builder: () => FinanceExportService.exportAccountsCsv(
                  state.accounts,
                  state.postings,
                  entries: state.journalEntries,
                ),
              ),
              _exportButton(
                context,
                label: 'Categories CSV',
                filename: 'daywell_categories_$todayIso.csv',
                builder: () => FinanceExportService.exportCategoriesCsv(
                  state.categories,
                ),
              ),
              _exportButton(
                context,
                label: 'Parties CSV',
                filename: 'daywell_parties_$todayIso.csv',
                builder: () =>
                    FinanceExportService.exportPartiesCsv(state.parties),
              ),
              _exportButton(
                context,
                label: 'Journal Entries CSV',
                filename: 'daywell_journal_entries_$todayIso.csv',
                builder: () => FinanceExportService.exportJournalEntriesCsv(
                  state.journalEntries,
                  postings: state.postings,
                  accounts: state.accounts,
                  debts: state.debts,
                  allocations: state.settlementAllocations,
                ),
              ),
              _exportButton(
                context,
                label: 'Postings CSV',
                filename: 'daywell_postings_$todayIso.csv',
                builder: () =>
                    FinanceExportService.exportPostingsCsv(state.postings),
              ),
              _exportButton(
                context,
                label: 'Debts CSV',
                filename: 'daywell_debts_$todayIso.csv',
                builder: () => FinanceExportService.exportDebtsCsv(
                  state.debts,
                  entries: state.journalEntries,
                  postings: state.postings,
                  accounts: state.accounts,
                  allocations: state.settlementAllocations,
                ),
              ),
              _exportButton(
                context,
                label: 'Settlement Allocations CSV',
                filename: 'daywell_settlement_allocations_$todayIso.csv',
                builder: () =>
                    FinanceExportService.exportSettlementAllocationsCsv(
                  state.settlementAllocations,
                ),
              ),
              _exportButton(
                context,
                label: 'Commitments CSV',
                filename: 'daywell_commitments_$todayIso.csv',
                builder: () => FinanceExportService.exportCommitmentsCsv(
                  state.commitments,
                  accounts: state.accounts,
                  debts: state.debts,
                  entries: state.journalEntries,
                  postings: state.postings,
                  allocations: state.settlementAllocations,
                  recurringRules: state.recurringRules,
                  settlements: state.commitmentSettlements,
                ),
              ),
              _exportButton(
                context,
                label: 'Commitment Settlements CSV',
                filename: 'daywell_commitment_settlements_$todayIso.csv',
                builder: () =>
                    FinanceExportService.exportCommitmentSettlementsCsv(
                  state.commitmentSettlements,
                ),
              ),
              _exportButton(
                context,
                label: 'Savings Goals CSV',
                filename: 'daywell_savings_goals_$todayIso.csv',
                builder: () => FinanceExportService.exportSavingsGoalsCsv(
                  state.savingsGoals,
                ),
              ),
              _exportButton(
                context,
                label: 'Budgets CSV',
                filename: 'daywell_budgets_$todayIso.csv',
                builder: () =>
                    FinanceExportService.exportBudgetsCsv(state.budgets),
              ),
              _exportButton(
                context,
                label: 'Recurring Rules CSV',
                filename: 'daywell_recurring_rules_$todayIso.csv',
                builder: () => FinanceExportService.exportRecurringRulesCsv(
                  state.recurringRules,
                ),
              ),
              _exportButton(
                context,
                label: 'Transactions CSV',
                filename: 'daywell_transactions_$todayIso.csv',
                builder: () => FinanceExportService.exportTransactionsCsv(
                  state.transactions,
                  entries: state.journalEntries,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openFinanceOnlyImportSheet(BuildContext context) async {
    final textCtrl = TextEditingController();

    final submitted = await showDaywellSheet<String>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.fit,
      handleKeyboardInsets: true,
      builder: (sheetCtx) => FinanceModalDisposeScope(
        disposables: [textCtrl],
        child: Builder(
          builder: (ctx) {
            final semantic = ctx.daywellColors;
            final metrics = ctx.daywellMetrics;
            final hairline = ctx.daywellHairline;

            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                metrics.screenMarginHorizontal,
                metrics.spacingSm,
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
                        child: Text(
                          'Restore Finance-Only JSON',
                          style: DaywellTypography.headline(
                            color: semantic.labelPrimary,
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
                  SizedBox(height: metrics.spacingSm),
                  Text(
                    'Paste a Finance-only JSON snapshot (financeOnly: true). Only Finance tables will be replaced; Tasks, Notes, Projects, Calendar, Reminders, and Inbox stay untouched. Full backups must be restored from Settings.',
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ),
                  ),
                  SizedBox(height: metrics.spacingCompact),
                  DaywellTextField.finance(
                    controller: textCtrl,
                    maxLines: 6,
                    minLines: 4,
                    style: DaywellFinanceTextFieldStyle.filled,
                    hintText: '{"financeOnly": true, ...}',
                    semanticLabel: 'Finance-only JSON payload',
                  ),
                  SizedBox(height: metrics.spacingXs),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: DaywellButton.finance(
                      label: 'Paste from Clipboard',
                      leadingIcon: DaywellIcons.paste,
                      variant: DaywellFinanceButtonVariant.plain,
                      size: DaywellFinanceButtonSize.small,
                      onPressed: () async {
                        final clip =
                            await Clipboard.getData(Clipboard.kTextPlain);
                        if (clip?.text != null) {
                          textCtrl.text = clip!.text!;
                        }
                      },
                    ),
                  ),
                  SizedBox(height: metrics.spacingCompact),
                  Divider(
                    height: hairline,
                    thickness: hairline,
                    color: semantic.separator,
                  ),
                  SizedBox(height: metrics.spacingCompact),
                  Wrap(
                    spacing: metrics.spacingSm,
                    runSpacing: metrics.spacingSm,
                    alignment: WrapAlignment.end,
                    children: [
                      DaywellButton.finance(
                        label: 'Cancel',
                        variant: DaywellFinanceButtonVariant.gray,
                        size: DaywellFinanceButtonSize.medium,
                        onPressed: () => Navigator.of(sheetCtx).pop(),
                      ),
                      DaywellButton.finance(
                        label: 'Restore Finance',
                        variant: DaywellFinanceButtonVariant.filled,
                        size: DaywellFinanceButtonSize.medium,
                        onPressed: () =>
                            Navigator.of(sheetCtx).pop(textCtrl.text.trim()),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    if (submitted == null || submitted.isEmpty || !mounted) return;

    final ok = await widget.controller.importFinanceOnlyJson(submitted);
    if (!mounted) return;
    setState(() {
      if (ok) {
        _portabilityStatusIsError = false;
        _portabilityStatusMessage =
            'Finance-only snapshot restored cleanly. Tasks, Notes, Projects, Calendar, Reminders, and Inbox were preserved untouched.';
      } else {
        _portabilityStatusIsError = true;
        _portabilityStatusMessage =
            'Finance restore rejected (existing data preserved): '
            '${widget.controller.state.errorMessage ?? 'Invalid payload.'}';
      }
    });
  }

  Widget _reportMetricDeltaRow(
    BuildContext context, {
    required String label,
    required String value,
    FinanceAmountTone valueTone = FinanceAmountTone.neutral,
    Color? valueColor,
    required MetricComparisonDelta delta,
    bool isProminent = false,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    final amountWidget = FinanceAmountText(
      text: value,
      tone: valueTone,
      color: valueColor,
      isProminent: isProminent,
      textAlign: TextAlign.end,
    );
    final deltaWidget = Text(
      _formatDeltaText(delta),
      textAlign: TextAlign.end,
      style: DaywellTypography.withTabularFigures(
        DaywellTypography.caption1(color: _deltaColor(context, delta)),
      ),
    );

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: metrics.spacingCompact,
        vertical: metrics.spacingSm,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stackVertically =
              constraints.maxWidth < 280.0 || textScale >= 1.5;
          final labelWidget = Text(
            label,
            style: (isProminent
                    ? DaywellTypography.subhead(color: semantic.labelPrimary)
                    : DaywellTypography.footnote(
                        color: semantic.labelSecondary,
                      ))
                .copyWith(
              fontWeight: isProminent ? FontWeight.w600 : FontWeight.w400,
            ),
          );

          if (stackVertically) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                labelWidget,
                SizedBox(height: metrics.spacingXxs),
                FinanceAmountText(
                  text: value,
                  tone: valueTone,
                  color: valueColor,
                  isProminent: isProminent,
                  textAlign: TextAlign.start,
                ),
                Text(
                  _formatDeltaText(delta),
                  textAlign: TextAlign.start,
                  style: DaywellTypography.withTabularFigures(
                    DaywellTypography.caption1(
                      color: _deltaColor(context, delta),
                    ),
                  ),
                ),
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: labelWidget),
              SizedBox(width: metrics.spacingSm),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    amountWidget,
                    deltaWidget,
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _reportRow(
    BuildContext context,
    String label,
    String value, {
    Color? valueColor,
    FinanceAmountTone valueTone = FinanceAmountTone.neutral,
    bool emphasize = false,
    bool showDivider = false,
    EdgeInsetsGeometry padding = const EdgeInsets.symmetric(vertical: 4),
  }) {
    return FinanceMetricRow(
      label: label,
      value: value,
      valueColor: valueColor,
      valueTone: valueTone,
      emphasize: emphasize,
      showDivider: showDivider,
      padding: padding,
    );
  }

  Widget _exportButton(
    BuildContext context, {
    required String label,
    required String filename,
    required String Function() builder,
  }) {
    return DaywellButton.finance(
      label: label,
      leadingIcon: DaywellIcons.download,
      variant: DaywellFinanceButtonVariant.tinted,
      size: DaywellFinanceButtonSize.small,
      onPressed: () {
        final payload = builder();
        _showExportPreviewSheet(
          context,
          filename: filename,
          payload: payload,
        );
      },
    );
  }

  Future<void> _showExportPreviewSheet(
    BuildContext context, {
    required String filename,
    required String payload,
  }) async {
    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.large,
      initialChildSize: 0.78,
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
                    child: Semantics(
                      header: true,
                      child: Text(
                        filename,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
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
                  DaywellGroupedSection(
                    cardPadding: EdgeInsets.all(metrics.spacingCompact),
                    showSeparators: false,
                    children: [
                      SelectableText(
                        payload,
                        style: _tabularMonoStyle(semantic.labelPrimary),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Divider(
              height: hairline,
              thickness: hairline,
              color: semantic.separator,
            ),
            Padding(
              padding: EdgeInsets.all(metrics.screenMarginHorizontal),
              child: Wrap(
                spacing: metrics.spacingSm,
                runSpacing: metrics.spacingSm,
                alignment: WrapAlignment.end,
                children: [
                  DaywellButton.finance(
                    label: 'Copy',
                    leadingIcon: DaywellIcons.copy,
                    variant: DaywellFinanceButtonVariant.gray,
                    size: DaywellFinanceButtonSize.small,
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: payload));
                      if (sheetCtx.mounted) {
                        showFinanceSnackBar(
                          sheetCtx,
                          message: 'Copied $filename to clipboard.',
                        );
                      }
                    },
                  ),
                  DaywellButton.finance(
                    label: 'Share',
                    leadingIcon: DaywellIcons.share,
                    variant: DaywellFinanceButtonVariant.filled,
                    size: DaywellFinanceButtonSize.small,
                    onPressed: () async {
                      try {
                        await Share.share(payload, subject: filename);
                      } catch (_) {
                        await Clipboard.setData(ClipboardData(text: payload));
                      }
                    },
                  ),
                  DaywellButton.finance(
                    label: 'Close',
                    variant: DaywellFinanceButtonVariant.plain,
                    size: DaywellFinanceButtonSize.small,
                    onPressed: () => Navigator.of(sheetCtx).pop(),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
