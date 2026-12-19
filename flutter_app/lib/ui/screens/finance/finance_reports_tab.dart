import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../application/finance/finance_state.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_models.dart';
import '../../../services/export/finance_export_service.dart';
import '../../widgets/finance/finance_modal_theme.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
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

/// Stage 4.7 Reports & Export Hub Tab:
/// Dual-calendar period comparison (with Ethiopian Pagume 5/6 leap support),
/// Occurrence P&L & Liquid Cash Flow deltas, Aligned Balance Sheet,
/// Verified-ETB Account Balances, Savings Vaults & Goals,
/// Monthly Budget Progress, Canonical Hierarchical Category Spend,
/// Ledger Integrity & v7 Audit, all 13 UTF-8 BOM CSV exports,
/// 13-table SQLite analytical export, and Finance-only JSON portability.
class FinanceReportsTab extends StatefulWidget {
  final FinanceController controller;
  final FinanceReportsViewMode viewMode;

  const FinanceReportsTab({
    super.key,
    required this.controller,
    this.viewMode = FinanceReportsViewMode.all,
  });

  @override
  State<FinanceReportsTab> createState() => _FinanceReportsTabState();
}

class _FinanceReportsTabState extends State<FinanceReportsTab> {
  ReportPeriodMode _periodMode = ReportPeriodMode.thisMonth;
  late int _ethYear;
  late int _ethMonth;
  CalendarDate? _customStart;
  CalendarDate? _customEnd;
  String? _portabilityStatusMessage;
  bool _portabilityStatusIsError = false;

  bool _showDetailedStatements = false;
  bool _showAuditAndExport = true;
  bool _showCsvExports = false;

  @override
  void initState() {
    super.initState();
    final ethToday = EthiopianDate.today();
    _ethYear = ethToday.year;
    _ethMonth = ethToday.month;
  }

  void _shiftEthMonth(int delta) {
    setState(() {
      var m = _ethMonth + delta;
      var y = _ethYear;
      while (m > 13) {
        m -= 13;
        y += 1;
      }
      while (m < 1) {
        m += 13;
        y -= 1;
      }
      _ethYear = y;
      _ethMonth = m;
    });
  }

  Future<void> _selectPeriodMode(ReportPeriodMode mode) async {
    if (mode == ReportPeriodMode.custom) {
      final today = CalendarDate.today();
      final start = await FinanceUiFormatters.pickCalendarDate(
        context,
        initialDate: _customStart ?? today.addDays(-30),
      );
      if (start == null || !mounted) return;
      final end = await FinanceUiFormatters.pickCalendarDate(
        context,
        initialDate: _customEnd ?? today,
        firstDate: start,
      );
      if (end == null || !mounted) return;
      setState(() {
        _customStart = start;
        _customEnd = end;
        _periodMode = ReportPeriodMode.custom;
      });
    } else if (_periodMode != mode) {
      setState(() => _periodMode = mode);
    }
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
    final todayIso = CalendarDate.today().toIsoString();
    final showReports = widget.viewMode != FinanceReportsViewMode.auditOnly;
    final showAudit = widget.viewMode != FinanceReportsViewMode.reportsOnly;
    final isAuditOnly = widget.viewMode == FinanceReportsViewMode.auditOnly;
    final children = <Widget>[];

    if (showReports) {
      final period = DoubleEntryEngine.resolveReportPeriodWithComparison(
        mode: _periodMode,
        ethYear: _ethYear,
        ethMonth: _ethMonth,
        customStartIso: _customStart?.toIsoString(),
        customEndIso: _customEnd?.toIsoString(),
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
      final categorySpendReport =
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
      final accountBalancesReport =
          DoubleEntryEngine.buildAccountBalancesReport(
        accounts: state.accounts,
        entries: state.journalEntries,
        postings: state.postings,
      );
      final savingsVaultsReport =
          DoubleEntryEngine.buildSavingsVaultsAndGoalsReport(
        accounts: state.accounts,
        entries: state.journalEntries,
        postings: state.postings,
        savingsGoals: state.savingsGoals,
      );
      final activeBudgetMonthIso =
          DoubleEntryEngine.resolveActiveReportMonthIso(
        mode: _periodMode,
        startDateIso: period.currentStart,
        endDateIso: period.currentEnd,
        todayIso: todayIso,
      );
      final budgetProgressReport =
          DoubleEntryEngine.buildMonthlyBudgetProgressReport(
        budgets: state.budgets,
        categories: state.categories,
        entries: state.journalEntries,
        postings: state.postings,
        accounts: state.accounts,
        debts: state.debts,
        allocations: state.settlementAllocations,
        monthIso: activeBudgetMonthIso,
      );
      final alignedBalanceSheet =
          DoubleEntryEngine.buildAlignedBalanceSheetReport(
        accounts: state.accounts,
        entries: state.journalEntries,
        postings: state.postings,
        debts: state.debts,
        allocations: state.settlementAllocations,
        breakdown: state.availableToSpendBreakdown,
      );

      children.addAll(<Widget>[
        _buildPeriodSelectorSection(context, period),
        SizedBox(height: metrics.spacingMd),
        _buildIncomeExpenseSection(context, period, comparison),
        SizedBox(height: metrics.spacingMd),
        _buildCategorySpendSection(context, categorySpendReport),
        SizedBox(height: metrics.spacingMd),
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 680.0;
            final budgetSection =
                _buildMonthlyBudgetSection(context, budgetProgressReport);
            final savingsSection =
                _buildSavingsVaultsSection(context, savingsVaultsReport);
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
              final isWide = constraints.maxWidth >= 640.0;
              final cashSection =
                  _buildCashFlowSection(context, period, comparison);
              final pnlSection =
                  _buildOccurrencePnlSection(context, period, comparison);
              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: cashSection),
                    SizedBox(width: metrics.spacingMd),
                    Expanded(child: pnlSection),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  cashSection,
                  SizedBox(height: metrics.spacingMd),
                  pnlSection,
                ],
              );
            },
          ),
          SizedBox(height: metrics.spacingMd),
          _buildAlignedBalanceSheetSection(context, alignedBalanceSheet),
          SizedBox(height: metrics.spacingMd),
          _buildAccountBalancesSection(context, accountBalancesReport),
        ],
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

  Widget _buildPeriodSelectorSection(
    BuildContext context,
    ResolvedReportPeriod period,
  ) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;

    final dateRangeText = Text(
      '${period.currentStart} – ${period.currentEnd}',
      style: DaywellTypography.withTabularFigures(
        DaywellTypography.caption1(color: semantic.labelSecondary),
      ),
    );

    return DaywellCard(
      color: semantic.groupedSecondaryBackground,
      borderColor: semantic.separator,
      borderWidth: hairline,
      borderRadius: metrics.groupedSectionRadius,
      elevation: metrics.elevationNone,
      padding: EdgeInsets.all(metrics.spacingCompact),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FinanceSectionBar(
            title: 'Report Period',
            subtitle: '${period.label} · vs. ${period.baselineLabel}',
            trailing: dateRangeText,
          ),
          SizedBox(height: metrics.spacingCompact),
          DaywellSegmentedControl<ReportPeriodMode>.finance(
            semanticLabel: 'Standard report period',
            selectedValue: _periodMode,
            onChanged: _selectPeriodMode,
            options: const [
              DaywellSegmentOption<ReportPeriodMode>(
                value: ReportPeriodMode.thisMonth,
                label: 'This Month',
              ),
              DaywellSegmentOption<ReportPeriodMode>(
                value: ReportPeriodMode.last30Days,
                label: 'Last 30 Days',
              ),
              DaywellSegmentOption<ReportPeriodMode>(
                value: ReportPeriodMode.thisYear,
                label: 'This Year',
              ),
            ],
          ),
          SizedBox(height: metrics.spacingSm),
          DaywellSegmentedControl<ReportPeriodMode>.finance(
            semanticLabel: 'Calendar and custom report period',
            selectedValue: _periodMode,
            onChanged: _selectPeriodMode,
            options: const [
              DaywellSegmentOption<ReportPeriodMode>(
                value: ReportPeriodMode.ethiopianMonth,
                label: 'Ethiopian Month',
              ),
              DaywellSegmentOption<ReportPeriodMode>(
                value: ReportPeriodMode.custom,
                label: 'Custom',
              ),
            ],
          ),
          if (_periodMode == ReportPeriodMode.ethiopianMonth) ...[
            SizedBox(height: metrics.spacingSm),
            DecoratedBox(
              decoration: BoxDecoration(
                color: semantic.groupedBackground,
                borderRadius: BorderRadius.circular(metrics.smallRadius),
                border: Border.all(
                  color: semantic.separator,
                  width: hairline,
                ),
              ),
              child: Row(
                children: [
                  DaywellIconButton(
                    icon: DaywellIcons.chevronLeft,
                    tooltip: 'Previous Ethiopian month',
                    foregroundColor: semantic.tint,
                    onPressed: () => _shiftEthMonth(-1),
                  ),
                  Expanded(
                    child: Text(
                      period.label,
                      textAlign: TextAlign.center,
                      style: DaywellTypography.subhead(
                        color: semantic.labelPrimary,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  DaywellIconButton(
                    icon: DaywellIcons.chevronRight,
                    tooltip: 'Next Ethiopian month',
                    foregroundColor: semantic.tint,
                    onPressed: () => _shiftEthMonth(1),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildIncomeExpenseSection(
    BuildContext context,
    ResolvedReportPeriod period,
    PeriodComparisonReport comparison,
  ) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final netCents = comparison.currentOccurrence.netCashflowCents;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FinanceSectionBar(
          title: 'Income vs. Expenses',
          subtitle: '${period.label} compared with ${period.baselineLabel}',
        ),
        SizedBox(height: metrics.spacingSm),
        DaywellGroupedSection(
          children: [
            _reportMetricDeltaRow(
              context,
              label: 'Income Received',
              value: FinanceUiFormatters.formatEtbCents(
                comparison.currentOccurrence.incomeCents,
                includePlusSign: true,
              ),
              valueTone: FinanceAmountTone.income,
              delta: comparison.occurrenceIncome,
            ),
            _reportMetricDeltaRow(
              context,
              label: 'Total Expenses',
              value: FinanceUiFormatters.formatEtbCents(
                -comparison.currentOccurrence.expenseCents,
              ),
              valueTone: FinanceAmountTone.expense,
              delta: comparison.occurrenceExpense,
            ),
            _reportMetricDeltaRow(
              context,
              label: 'Net Result',
              value: FinanceUiFormatters.formatEtbCents(
                netCents,
                includePlusSign: true,
              ),
              valueColor: netCents >= 0 ? semantic.income : semantic.error,
              delta: comparison.occurrenceNet,
              isProminent: true,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCashFlowSection(
    BuildContext context,
    ResolvedReportPeriod period,
    PeriodComparisonReport comparison,
  ) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final netCents = comparison.currentLiquidCash.netCashflowCents;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FinanceSectionBar(
          title: 'Cash Flow (Liquid ETB Movement)',
          subtitle: 'vs. ${period.baselineLabel}',
        ),
        SizedBox(height: metrics.spacingSm),
        DaywellGroupedSection(
          children: [
            _reportMetricDeltaRow(
              context,
              label: 'Cash Inflow',
              value: FinanceUiFormatters.formatEtbCents(
                comparison.currentLiquidCash.inflowCents,
                includePlusSign: true,
              ),
              valueTone: FinanceAmountTone.income,
              delta: comparison.cashInflow,
            ),
            _reportMetricDeltaRow(
              context,
              label: 'Cash Outflow',
              value: FinanceUiFormatters.formatEtbCents(
                -comparison.currentLiquidCash.outflowCents,
              ),
              valueTone: FinanceAmountTone.expense,
              delta: comparison.cashOutflow,
            ),
            _reportMetricDeltaRow(
              context,
              label: 'Net Cash Flow',
              value: FinanceUiFormatters.formatEtbCents(
                netCents,
                includePlusSign: true,
              ),
              valueColor: netCents >= 0 ? semantic.income : semantic.error,
              delta: comparison.cashNet,
              isProminent: true,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildOccurrencePnlSection(
    BuildContext context,
    ResolvedReportPeriod period,
    PeriodComparisonReport comparison,
  ) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final netCents = comparison.currentOccurrence.netCashflowCents;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FinanceSectionBar(
          title: 'Occurrence P&L (Economic Date)',
          subtitle: 'vs. ${period.baselineLabel}',
        ),
        SizedBox(height: metrics.spacingSm),
        DaywellGroupedSection(
          children: [
            _reportMetricDeltaRow(
              context,
              label: 'Earned Income',
              value: FinanceUiFormatters.formatEtbCents(
                comparison.currentOccurrence.incomeCents,
                includePlusSign: true,
              ),
              valueTone: FinanceAmountTone.income,
              delta: comparison.occurrenceIncome,
            ),
            _reportMetricDeltaRow(
              context,
              label: 'Incurred Expense',
              value: FinanceUiFormatters.formatEtbCents(
                -comparison.currentOccurrence.expenseCents,
              ),
              valueTone: FinanceAmountTone.expense,
              delta: comparison.occurrenceExpense,
            ),
            _reportMetricDeltaRow(
              context,
              label: 'Net Savings (P&L)',
              value: FinanceUiFormatters.formatEtbCents(
                netCents,
                includePlusSign: true,
              ),
              valueColor: netCents >= 0 ? semantic.income : semantic.error,
              delta: comparison.occurrenceNet,
              isProminent: true,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAlignedBalanceSheetSection(
    BuildContext context,
    AlignedBalanceSheetReport sheet,
  ) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FinanceSectionBar(
          title: 'Balance Sheet Snapshot (ETB)',
          subtitle: 'Horizon <= ${sheet.planningPeriodEndIso}',
        ),
        SizedBox(height: metrics.spacingSm),
        DaywellGroupedSection(
          cardPadding: EdgeInsets.symmetric(
            horizontal: metrics.spacingCompact,
            vertical: metrics.spacingSm,
          ),
          showSeparators: false,
          children: [
            _reportRow(
              context,
              'Liquid Cash (Bank / Cash / Mobile Money)',
              FinanceUiFormatters.formatEtbCents(sheet.liquidCashCents),
              showDivider: true,
            ),
            _reportRow(
              context,
              'Dedicated Savings Vaults',
              FinanceUiFormatters.formatEtbCents(sheet.vaultSavingsCents),
              showDivider: true,
            ),
            if (sheet.prepaidCardCreditCents > 0)
              _reportRow(
                context,
                '+ Prepaid Card Credit (Included)',
                FinanceUiFormatters.formatEtbCents(
                  sheet.prepaidCardCreditCents,
                ),
                valueTone: FinanceAmountTone.income,
                showDivider: true,
              ),
            _reportRow(
              context,
              'Active Receivables',
              FinanceUiFormatters.formatEtbCents(sheet.receivablesCents),
              showDivider: true,
            ),
            _reportRow(
              context,
              '- Short-Term Credit Card Owed',
              FinanceUiFormatters.formatEtbCents(
                -sheet.shortTermCreditOwedCents,
              ),
              valueTone: FinanceAmountTone.expense,
              showDivider: true,
            ),
            _reportRow(
              context,
              '- Active Payables (Total Liabilities)',
              FinanceUiFormatters.formatEtbCents(-sheet.activePayablesCents),
              valueTone: FinanceAmountTone.expense,
            ),
            Padding(
              padding: EdgeInsets.only(left: metrics.spacingMd),
              child: _reportRow(
                context,
                'Due in Horizon (<= ${sheet.planningPeriodEndIso})',
                FinanceUiFormatters.formatEtbCents(sheet.duePayablesCents),
                valueColor: semantic.labelSecondary,
                showDivider: true,
              ),
            ),
            _reportRow(
              context,
              'Net Financial Position',
              FinanceUiFormatters.formatEtbCents(
                sheet.netFinancialPositionCents,
                includePlusSign: sheet.netFinancialPositionCents > 0,
              ),
              emphasize: true,
              padding: EdgeInsets.symmetric(vertical: metrics.spacingSm),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAccountBalancesSection(
    BuildContext context,
    AccountBalancesReport report,
  ) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hasAnyActive = report.liquidAccounts.isNotEmpty ||
        report.vaultAccounts.isNotEmpty ||
        report.creditCardAccounts.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FinanceSectionBar(
          title: 'Account Balances (ETB)',
          trailing: report.archivedCount > 0
              ? DaywellStatusBadge.finance(
                  label: '${report.archivedCount} Archived',
                  tone: DaywellStatusTone.info,
                  showIcon: false,
                  compact: true,
                )
              : null,
        ),
        SizedBox(height: metrics.spacingSm),
        if (!hasAnyActive && report.nonEtbReviewAccounts.isEmpty)
          const DaywellEmptyState.finance(
            icon: DaywellIcons.wallet,
            message: 'No active ETB accounts configured.',
            compact: true,
            grouped: true,
          )
        else
          DaywellGroupedSection(
            cardPadding: EdgeInsets.symmetric(
              horizontal: metrics.spacingCompact,
              vertical: metrics.spacingSm,
            ),
            showSeparators: false,
            children: [
              if (!hasAnyActive)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: metrics.spacingSm),
                  child: Text(
                    'No active ETB accounts configured.',
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ),
                  ),
                ),
              if (report.liquidAccounts.isNotEmpty) ...[
                _reportRow(
                  context,
                  'Liquid Accounts',
                  FinanceUiFormatters.formatEtbCents(report.liquidTotalCents),
                  emphasize: true,
                ),
                for (var i = 0; i < report.liquidAccounts.length; i++)
                  _reportRow(
                    context,
                    '  ${report.liquidAccounts[i].name} '
                    '(${FinanceUiFormatters.accountSubTypeLabel(report.liquidAccounts[i].subType)})',
                    FinanceUiFormatters.formatEtbCents(
                      report.liquidAccounts[i].balanceCents,
                    ),
                    showDivider: i == report.liquidAccounts.length - 1 &&
                        (report.vaultAccounts.isNotEmpty ||
                            report.creditCardAccounts.isNotEmpty ||
                            report.nonEtbReviewAccounts.isNotEmpty),
                  ),
              ],
              if (report.vaultAccounts.isNotEmpty) ...[
                _reportRow(
                  context,
                  'Savings Vaults',
                  FinanceUiFormatters.formatEtbCents(report.vaultTotalCents),
                  emphasize: true,
                ),
                for (var i = 0; i < report.vaultAccounts.length; i++)
                  _reportRow(
                    context,
                    '  ${report.vaultAccounts[i].name}',
                    FinanceUiFormatters.formatEtbCents(
                      report.vaultAccounts[i].balanceCents,
                    ),
                    showDivider: i == report.vaultAccounts.length - 1 &&
                        (report.creditCardAccounts.isNotEmpty ||
                            report.nonEtbReviewAccounts.isNotEmpty),
                  ),
              ],
              if (report.creditCardAccounts.isNotEmpty) ...[
                _reportRow(
                  context,
                  'Credit Cards',
                  'Owed ${FinanceUiFormatters.formatEtbCents(report.creditCardOwedTotalCents)}',
                  emphasize: true,
                ),
                for (var i = 0; i < report.creditCardAccounts.length; i++)
                  _reportRow(
                    context,
                    '  ${report.creditCardAccounts[i].name}',
                    report.creditCardAccounts[i].prepaidCents > 0
                        ? 'Prepaid +${FinanceUiFormatters.formatEtbCents(report.creditCardAccounts[i].prepaidCents)}'
                        : 'Owed ${FinanceUiFormatters.formatEtbCents(report.creditCardAccounts[i].owedCents)}',
                    valueColor: report.creditCardAccounts[i].owedCents > 0
                        ? semantic.expense
                        : semantic.income,
                    showDivider: i == report.creditCardAccounts.length - 1 &&
                        report.nonEtbReviewAccounts.isNotEmpty,
                  ),
              ],
              if (report.nonEtbReviewAccounts.isNotEmpty) ...[
                Padding(
                  padding: EdgeInsets.only(
                    top: metrics.spacingSm,
                    bottom: metrics.spacingXs,
                  ),
                  child: Row(
                    children: [
                      DaywellStatusBadge.finance(
                        label: 'Legacy · Read-Only',
                        tone: DaywellStatusTone.warning,
                        icon: DaywellIcons.warning,
                        compact: true,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.only(bottom: metrics.spacingXs),
                  child: Text(
                    'Legacy Non-ETB Accounts (Preserved Read-Only)',
                    style: DaywellTypography.caption1(
                      color: semantic.warning,
                    ).copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                for (final acc in report.nonEtbReviewAccounts)
                  _reportRow(
                    context,
                    '${acc.name} (${acc.currencyCode})',
                    FinanceUiFormatters.formatCurrencyCents(
                      acc.balanceCents,
                      currencyCode: acc.currencyCode,
                    ),
                    valueColor: semantic.labelSecondary,
                  ),
              ],
            ],
          ),
      ],
    );
  }

  Widget _buildSavingsVaultsSection(
    BuildContext context,
    SavingsVaultsReport report,
  ) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FinanceSectionBar(
          title: 'Savings Vaults & Goals',
          trailing: FinanceAmountText(
            text: 'Vaults: '
                '${FinanceUiFormatters.formatEtbCents(report.totalVaultBalanceCents)}',
          ),
        ),
        SizedBox(height: metrics.spacingSm),
        if (report.goals.isEmpty)
          const DaywellEmptyState.finance(
            icon: DaywellIcons.savings,
            message: 'No savings goals configured yet.',
            compact: true,
            grouped: true,
          )
        else
          DaywellGroupedSection(
            children: [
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
                            : 'Virtual Earmark',
                        valueText:
                            '${FinanceUiFormatters.formatEtbCents(goal.allocatedCents)} / '
                            '${FinanceUiFormatters.formatEtbCents(goal.targetCents)} '
                            '(${goal.percentComplete}%)',
                      ),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildMonthlyBudgetSection(
    BuildContext context,
    MonthlyBudgetProgressReport report,
  ) {
    final metrics = context.daywellMetrics;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FinanceSectionBar(
          title: 'Monthly Budget Progress (${report.monthIso})',
          trailing: report.items.isNotEmpty
              ? FinanceAmountText(
                  text:
                      '${FinanceUiFormatters.formatEtbCents(report.totalSpentCents)} / '
                      '${FinanceUiFormatters.formatEtbCents(report.totalLimitCents)}',
                )
              : null,
        ),
        SizedBox(height: metrics.spacingSm),
        if (report.items.isEmpty)
          DaywellEmptyState.finance(
            icon: DaywellIcons.pieChart,
            message: 'No monthly budgets set for ${report.monthIso}.',
            compact: true,
            grouped: true,
          )
        else
          DaywellGroupedSection(
            children: [
              for (final item in report.items)
                Padding(
                  padding: EdgeInsets.all(metrics.spacingCompact),
                  child: DaywellProgressBar.finance(
                    value: item.limitCents > 0
                        ? (item.spentCents / item.limitCents).clamp(0.0, 1.0)
                        : 0.0,
                    tone: item.isOverBudget
                        ? DaywellStatusTone.error
                        : DaywellStatusTone.success,
                    label: item.categoryName,
                    valueText:
                        '${FinanceUiFormatters.formatEtbCents(item.spentCents)} / '
                        '${FinanceUiFormatters.formatEtbCents(item.limitCents)} '
                        '(${item.percentUsed}%)',
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildCategorySpendSection(
    BuildContext context,
    CanonicalCategorySpendReport report,
  ) {
    final metrics = context.daywellMetrics;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FinanceSectionBar(
          title: 'Category Expense Breakdown',
          infoTitle: 'Category Rollup',
          infoMessage:
              'Subcategory spending rolls up into parent categories automatically without double counting.',
          trailing: FinanceAmountText(
            text:
                'Total ${FinanceUiFormatters.formatEtbCents(report.totalExpenseCents)}',
          ),
        ),
        SizedBox(height: metrics.spacingSm),
        if (report.rows.isEmpty)
          const DaywellEmptyState.finance(
            icon: DaywellIcons.category,
            message: 'No categorized expenses in this reporting window.',
            compact: true,
            grouped: true,
          )
        else
          DaywellGroupedSection(
            cardPadding: EdgeInsets.all(metrics.spacingCompact),
            showSeparators: false,
            children: [
              for (var i = 0; i < report.rows.length; i++) ...[
                if (i > 0) SizedBox(height: metrics.spacingSm),
                _buildCategoryHierarchyRow(context, report.rows[i], depth: 0),
              ],
            ],
          ),
      ],
    );
  }

  Widget _buildCategoryHierarchyRow(
    BuildContext context,
    CategorySpendRow row, {
    required int depth,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final labelSuffix = row.children.isNotEmpty
        ? ' (incl. ${row.children.length} sub)'
        : (row.isArchived ? ' (Archived)' : '');

    return Padding(
      padding: EdgeInsets.only(
        left: depth * metrics.spacingMd,
        bottom: metrics.spacingXs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DaywellProgressBar.finance(
            value: row.exactShareRatio.clamp(0.0, 1.0),
            label: '${row.categoryName}$labelSuffix',
            valueText:
                '${FinanceUiFormatters.formatEtbCents(row.rollupCents)} '
                '(${row.sharePercent}%)',
          ),
          if (row.children.isNotEmpty) ...[
            SizedBox(height: metrics.spacingXs),
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: semantic.separator, width: hairline),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final child in row.children)
                    _buildCategoryHierarchyRow(
                      context,
                      child,
                      depth: depth + 1,
                    ),
                ],
              ),
            ),
          ],
        ],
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
