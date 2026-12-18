import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_models.dart';
import '../../widgets/finance/finance_modal_theme.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_formatters.dart';

enum _BudgetMenuAction { edit, delete }

enum _CommitmentMenuAction { linkAccount, edit, delete }

enum _RecurringMenuAction { edit, delete }

enum _SavingsGoalMenuAction { edit, delete }

/// Stage 4.6 Plan Workspace: Monthly Category Budgets, Commitments & Bills,
/// Recurring Rules, and Savings Goals (Vault vs Virtual Reserve) styled with
/// canonical Daywell Finance tokens and ADR-021 grouped iOS-inspired primitives.
class FinancePlanTab extends StatefulWidget {
  static const String defaultSection = 'all';
  static const Set<String> supportedSections = <String>{
    'all',
    'budgets',
    'commitments',
    'recurring',
    'savings',
  };

  /// Stable key for a Plan workspace section segment.
  static ValueKey<String> sectionSegmentKey(String sectionId) =>
      ValueKey<String>('plan_section_segment_$sectionId');

  /// Returns the normalized section filter if supported, otherwise `'all'`.
  static String normalizeSection(String section) {
    final normalized = section.trim().toLowerCase();
    return supportedSections.contains(normalized) ? normalized : defaultSection;
  }

  final FinanceController controller;
  final String initialSection;

  const FinancePlanTab({
    super.key,
    required this.controller,
    this.initialSection = defaultSection,
  });

  @override
  State<FinancePlanTab> createState() => _FinancePlanTabState();
}

class _FinancePlanTabState extends State<FinancePlanTab> {
  static const Uuid _uuid = Uuid();
  late String _sectionFilter;
  late int _budgetYear;
  late int _budgetMonth;

  @override
  void initState() {
    super.initState();
    _sectionFilter = FinancePlanTab.normalizeSection(widget.initialSection);
    final today = CalendarDate.today();
    _budgetYear = today.year;
    _budgetMonth = today.month;
  }

  @override
  void didUpdateWidget(covariant FinancePlanTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextSection = FinancePlanTab.normalizeSection(widget.initialSection);
    final previousSection =
        FinancePlanTab.normalizeSection(oldWidget.initialSection);
    if (nextSection != previousSection) {
      _sectionFilter = nextSection;
    }
  }

  String get _budgetMonthIso =>
      '${_budgetYear.toString().padLeft(4, '0')}-${_budgetMonth.toString().padLeft(2, '0')}';

  void _shiftBudgetMonth(int delta) {
    setState(() {
      var m = _budgetMonth + delta;
      var y = _budgetYear;
      while (m > 12) {
        m -= 12;
        y += 1;
      }
      while (m < 1) {
        m += 12;
        y -= 1;
      }
      _budgetYear = y;
      _budgetMonth = m;
    });
  }

  @override
  Widget build(BuildContext context) {
    final content = Builder(
      builder: (scopedContext) => _buildContent(scopedContext),
    );
    if (DaywellFinanceTheme.isActive(context)) {
      return content;
    }
    return FinanceThemeScope(child: content);
  }

  Widget _buildContent(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;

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
          _buildPlanningHorizonCard(context),
          SizedBox(height: metrics.spacingCompact),
          DaywellSegmentedControl<String>.finance(
            semanticLabel: 'Plan workspace section',
            options: [
              DaywellSegmentOption<String>(
                key: FinancePlanTab.sectionSegmentKey('all'),
                value: 'all',
                label: 'All',
              ),
              DaywellSegmentOption<String>(
                key: FinancePlanTab.sectionSegmentKey('budgets'),
                value: 'budgets',
                label: 'Budgets',
              ),
              DaywellSegmentOption<String>(
                key: FinancePlanTab.sectionSegmentKey('commitments'),
                value: 'commitments',
                label: 'Bills',
              ),
              DaywellSegmentOption<String>(
                key: FinancePlanTab.sectionSegmentKey('recurring'),
                value: 'recurring',
                label: 'Recurring',
              ),
              DaywellSegmentOption<String>(
                key: FinancePlanTab.sectionSegmentKey('savings'),
                value: 'savings',
                label: 'Savings',
              ),
            ],
            selectedValue: _sectionFilter,
            onChanged: (next) => setState(() => _sectionFilter = next),
          ),
          SizedBox(height: metrics.spacingLg),
          if (_sectionFilter == 'all' || _sectionFilter == 'budgets') ...[
            _buildBudgetsSection(context),
            SizedBox(height: metrics.spacingLg),
          ],
          if (_sectionFilter == 'all' || _sectionFilter == 'commitments') ...[
            _buildCommitmentsSection(context),
            SizedBox(height: metrics.spacingLg),
          ],
          if (_sectionFilter == 'all' || _sectionFilter == 'recurring') ...[
            _buildRecurringSection(context),
            SizedBox(height: metrics.spacingLg),
          ],
          if (_sectionFilter == 'all' || _sectionFilter == 'savings') ...[
            _buildSavingsSection(context),
            SizedBox(height: metrics.spacingLg),
          ],
        ],
      ),
    );
  }

  Widget _buildPlanningHorizonCard(BuildContext context) {
    final state = widget.controller.state;
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;

    return DaywellCard(
      color: semantic.groupedSecondaryBackground,
      borderColor: semantic.separator,
      borderWidth: hairline,
      borderRadius: metrics.groupedSectionRadius,
      elevation: metrics.elevationNone,
      padding: EdgeInsets.all(metrics.spacingCompact),
      child: Wrap(
        spacing: metrics.spacingSm,
        runSpacing: metrics.spacingXs,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      'Safe Harbor Planning Horizon',
                      style: DaywellTypography.footnote(
                        color: semantic.labelSecondary,
                      ),
                    ),
                  ),
                  const FinanceInfoButton(
                    title: 'Safe Harbor Horizon',
                    message:
                        'Available to Spend reserves funds for unpaid bills and scheduled commitments due on or before this date.',
                  ),
                ],
              ),
              Text(
                SharedDateFormatter.formatDual(
                  state.effectivePlanningPeriodEnd,
                  useAmharic: false,
                ),
                style: DaywellTypography.subhead(
                  color: semantic.labelPrimary,
                ).copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          Wrap(
            spacing: metrics.spacingXs,
            runSpacing: metrics.spacingXs,
            children: [
              DaywellButton.finance(
                label: 'Set Date',
                variant: DaywellFinanceButtonVariant.tinted,
                size: DaywellFinanceButtonSize.small,
                onPressed: () async {
                  final picked = await FinanceUiFormatters.pickCalendarDate(
                    context,
                    initialDate: state.effectivePlanningPeriodEnd,
                  );
                  if (picked != null) {
                    widget.controller.setPlanningPeriodEnd(picked);
                  }
                },
              ),
              if (state.planningPeriodEnd != null)
                DaywellButton.finance(
                  label: 'Reset',
                  variant: DaywellFinanceButtonVariant.plain,
                  size: DaywellFinanceButtonSize.small,
                  onPressed: () =>
                      widget.controller.setPlanningPeriodEnd(null),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ==================== 1. BUDGETS SECTION ====================

  Widget _buildBudgetsSection(BuildContext context) {
    final state = widget.controller.state;
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final monthIso = _budgetMonthIso;
    final monthBudgets =
        state.budgets.where((b) => b.monthIso == monthIso).toList();
    final monthParts = monthIso.split('-');
    final todayCal = CalendarDate.today();
    final budgetYear = monthParts.length == 2
        ? (int.tryParse(monthParts[0]) ?? todayCal.year)
        : todayCal.year;
    final budgetMonth = monthParts.length == 2
        ? (int.tryParse(monthParts[1]) ?? todayCal.month).clamp(1, 12)
        : todayCal.month;
    final monthBounds = CalendarDate.monthBounds(
      CalendarSystem.gregorian,
      budgetYear,
      budgetMonth,
    );
    final spendReport = DoubleEntryEngine.calculateCanonicalCategorySpend(
      entries: state.journalEntries,
      postings: state.postings,
      accounts: state.accounts,
      categories: state.categories,
      debts: state.debts,
      allocations: state.settlementAllocations,
      startDateIso: monthBounds.start.toIsoString(),
      endDateIso: monthBounds.end.toIsoString(),
    );
    final categoryById = {for (final c in state.categories) c.id: c};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FinanceSectionBar(
          title: 'Monthly Category Budgets',
          count: monthBudgets.length,
          trailing: DaywellButton.finance(
            label: 'Add Budget',
            leadingIcon: DaywellIcons.add,
            variant: DaywellFinanceButtonVariant.tinted,
            size: DaywellFinanceButtonSize.small,
            onPressed: () => _openBudgetEditorSheet(context),
          ),
        ),
        SizedBox(height: metrics.spacingSm),
        DaywellCard(
          color: semantic.groupedSecondaryBackground,
          borderColor: semantic.separator,
          borderWidth: hairline,
          borderRadius: metrics.groupedSectionRadius,
          elevation: metrics.elevationNone,
          padding: EdgeInsets.symmetric(
            horizontal: metrics.spacingXs,
            vertical: metrics.spacingXxs,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              DaywellIconButton(
                icon: DaywellIcons.chevronLeft,
                tooltip: 'Previous month',
                foregroundColor: semantic.tint,
                onPressed: () => _shiftBudgetMonth(-1),
              ),
              Flexible(
                child: Semantics(
                  header: true,
                  child: Text(
                    monthIso,
                    textAlign: TextAlign.center,
                    style: DaywellTypography.withTabularFigures(
                      DaywellTypography.subhead(
                        color: semantic.labelPrimary,
                      ).copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ),
              DaywellIconButton(
                icon: DaywellIcons.chevronRight,
                tooltip: 'Next month',
                foregroundColor: semantic.tint,
                onPressed: () => _shiftBudgetMonth(1),
              ),
            ],
          ),
        ),
        SizedBox(height: metrics.spacingCompact),
        if (monthBudgets.isEmpty)
          DaywellEmptyState.finance(
            icon: DaywellIcons.pieChart,
            message: 'No budgets set for $monthIso',
            subtitle:
                'Set monthly spending caps by category to monitor burn rate.',
            actionLabel: 'Set Category Budget',
            grouped: true,
            onActionPressed: () => _openBudgetEditorSheet(context),
          )
        else
          DaywellGroupedSection(
            showSeparators: true,
            separatorIndent: metrics.spacingMd,
            cardPadding: EdgeInsets.zero,
            children: [
              for (final budget in monthBudgets)
                Builder(
                  builder: (ctx) {
                    final spent =
                        DoubleEntryEngine.getCanonicalBudgetSpentCents(
                      spendReport,
                      budget.categoryId,
                      state.categories,
                    );
                    final limit =
                        budget.limitCents <= 0 ? 1 : budget.limitCents;
                    final ratio = spent / limit;
                    final isOverLimit = spent > budget.limitCents;
                    final tone = ratio > 1.0
                        ? DaywellStatusTone.warning
                        : (ratio >= 0.8
                            ? DaywellStatusTone.info
                            : DaywellStatusTone.success);
                    final catLabel =
                        FinanceUiFormatters.formatCategoryBreadcrumb(
                      budget.categoryId,
                      categoryById,
                    );
                    final deltaText = FinanceUiFormatters.formatEtbCents(
                      (spent - budget.limitCents).abs(),
                    );
                    final statusText = isOverLimit
                        ? '$deltaText over limit'
                        : '$deltaText remaining';

                    return Padding(
                      padding: EdgeInsets.all(metrics.spacingCompact),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  catLabel,
                                  style: DaywellTypography.subhead(
                                    color: semantic.labelPrimary,
                                  ).copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                              if (budget.rolloverEnabled)
                                Padding(
                                  padding: EdgeInsets.only(
                                    right: metrics.spacingXs,
                                  ),
                                  child: const DaywellStatusBadge.finance(
                                    label: 'Rollover',
                                    tone: DaywellStatusTone.info,
                                    showIcon: false,
                                    compact: true,
                                  ),
                                ),
                              FinanceOverflowMenuButton<_BudgetMenuAction>(
                                key: ValueKey<String>(
                                  'plan_budget_more_${budget.id}',
                                ),
                                tooltip: 'Budget actions',
                                onSelected: (action) async {
                                  switch (action) {
                                    case _BudgetMenuAction.edit:
                                      await _openBudgetEditorSheet(
                                        context,
                                        existing: budget,
                                      );
                                    case _BudgetMenuAction.delete:
                                      final ok =
                                          await showFinanceConfirmationDialog(
                                        context,
                                        title: 'Delete Budget?',
                                        message:
                                            'Remove budget for "$catLabel" ($monthIso)?',
                                        confirmLabel: 'Delete',
                                        isDestructive: true,
                                      );
                                      if (ok) {
                                        await widget.controller
                                            .deleteBudget(budget.id);
                                      }
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem<_BudgetMenuAction>(
                                    value: _BudgetMenuAction.edit,
                                    child: Text('Edit'),
                                  ),
                                  PopupMenuItem<_BudgetMenuAction>(
                                    value: _BudgetMenuAction.delete,
                                    child: Text('Delete'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          SizedBox(height: metrics.spacingXs),
                          DaywellProgressBar.finance(
                            value: ratio.clamp(0.0, 1.0),
                            tone: tone,
                            label: '${(ratio * 100).round()}% used',
                            valueText:
                                '${FinanceUiFormatters.formatEtbCents(spent)} / ${FinanceUiFormatters.formatEtbCents(budget.limitCents)}',
                          ),
                          SizedBox(height: metrics.spacingXs),
                          Text(
                            statusText,
                            style: DaywellTypography.withTabularFigures(
                              DaywellTypography.caption1(
                                color: isOverLimit
                                    ? semantic.warning
                                    : semantic.labelSecondary,
                              ).copyWith(
                                fontWeight: isOverLimit
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
      ],
    );
  }

  // ==================== 2. COMMITMENTS & BILLS ====================

  Widget _buildCommitmentsSection(BuildContext context) {
    final state = widget.controller.state;
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final today = CalendarDate.today();
    final accountById = {for (final a in state.accounts) a.id: a};
    final categoryById = {for (final c in state.categories) c.id: c};
    final sorted = List<CommitmentModel>.from(state.commitments)
      ..sort((a, b) {
        if (a.isPaid != b.isPaid) return a.isPaid ? 1 : -1;
        return a.dueDate.jdn.compareTo(b.dueDate.jdn);
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FinanceSectionBar(
          title: 'Commitments & Upcoming Bills',
          count: state.pendingCommitments.length,
          trailing: DaywellButton.finance(
            label: 'Add Bill',
            leadingIcon: DaywellIcons.add,
            variant: DaywellFinanceButtonVariant.tinted,
            size: DaywellFinanceButtonSize.small,
            onPressed: () => _openCommitmentEditorSheet(context),
          ),
        ),
        SizedBox(height: metrics.spacingCompact),
        if (sorted.isEmpty)
          DaywellEmptyState.finance(
            icon: DaywellIcons.eventNote,
            message: 'No financial commitments',
            subtitle:
                'Track upcoming rent, utilities, and scheduled debt installments.',
            actionLabel: 'Add Commitment',
            grouped: true,
            onActionPressed: () => _openCommitmentEditorSheet(context),
          )
        else
          DaywellGroupedSection(
            showSeparators: true,
            separatorIndent: metrics.spacingMd,
            cardPadding: EdgeInsets.zero,
            children: [
              for (final item in sorted)
                Builder(
                  builder: (ctx) {
                    final cmRes = state.resolveCommitmentCurrency(item);
                    final etbAccounts = state.activeEtbUserAccounts;
                    final isOverdue =
                        !item.isPaid && item.dueDate.jdn < today.jdn;
                    final isPartial =
                        item.status == CommitmentStatus.partial;
                    final tone = item.isPaid
                        ? DaywellStatusTone.success
                        : (isOverdue
                            ? DaywellStatusTone.warning
                            : DaywellStatusTone.info);
                    final amountLabel = cmRes.isEligibleEtb
                        ? FinanceUiFormatters.formatEtbCents(item.amountCents)
                        : FinanceUiFormatters.formatCurrencyCents(
                            item.amountCents,
                            currencyCode: cmRes.currencyCode,
                          );
                    final canMarkPaid = !item.isPaid && cmRes.isEligibleEtb;
                    final canLinkAccount = !item.isPaid &&
                        cmRes.needsReview &&
                        item.linkedDebtId == null &&
                        etbAccounts.isNotEmpty;
                    final canEdit = !item.isPaid && !cmRes.isExcludedNonEtb;
                    final linkedAcc = item.linkedAccountId != null
                        ? accountById[item.linkedAccountId]
                        : null;
                    final linkedCat = item.categoryId != null
                        ? categoryById[item.categoryId]
                        : null;
                    final dueMeta = <String>[
                      'Due: ${SharedDateFormatter.formatDual(item.dueDate, useAmharic: false)}',
                      if (linkedAcc != null) linkedAcc.name,
                      if (linkedCat != null) linkedCat.name,
                      if (item.linkedDebtId != null) 'Debt linked',
                      if (item.recurringRuleId != null) 'Recurring',
                      if (cmRes.isExpectedIncome) 'Expected income',
                    ].join(' · ');

                    return Padding(
                      padding: EdgeInsets.all(metrics.spacingCompact),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  item.title,
                                  style: DaywellTypography.subhead(
                                    color: item.isPaid
                                        ? semantic.labelSecondary
                                        : semantic.labelPrimary,
                                  ).copyWith(
                                    fontWeight: FontWeight.w700,
                                    decoration: item.isPaid
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                              ),
                              SizedBox(width: metrics.spacingSm),
                              FinanceAmountText(
                                text: amountLabel,
                                color: item.isPaid
                                    ? semantic.labelTertiary
                                    : (cmRes.needsReview
                                        ? semantic.warning
                                        : semantic.labelPrimary),
                                strikethrough: item.isPaid,
                              ),
                            ],
                          ),
                          SizedBox(height: metrics.spacingXs),
                          Wrap(
                            spacing: metrics.spacingSm,
                            runSpacing: metrics.spacingXs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                dueMeta,
                                style: DaywellTypography.footnote(
                                  color: semantic.labelSecondary,
                                ),
                              ),
                              DaywellStatusBadge.finance(
                                label: item.isPaid
                                    ? 'Paid'
                                    : (isOverdue
                                        ? 'Overdue'
                                        : (isPartial ? 'Partial' : 'Due')),
                                tone: tone,
                                compact: true,
                              ),
                              if (cmRes.isExcludedNonEtb)
                                DaywellStatusBadge.finance(
                                  label:
                                      'Legacy (${cmRes.currencyCode ?? 'Non-ETB'}) · Read-only',
                                  tone: DaywellStatusTone.warning,
                                  showIcon: false,
                                  compact: true,
                                )
                              else if (cmRes.needsReview)
                                const DaywellStatusBadge.finance(
                                  label: 'Account Needed',
                                  tone: DaywellStatusTone.warning,
                                  showIcon: false,
                                  compact: true,
                                ),
                            ],
                          ),
                          if (isPartial) ...[
                            SizedBox(height: metrics.spacingXs),
                            Text(
                              'Settled ${FinanceUiFormatters.formatEtbCents(item.verifiedSettledCents)} · Remaining ${FinanceUiFormatters.formatEtbCents(item.remainingCents)}',
                              style: DaywellTypography.withTabularFigures(
                                DaywellTypography.caption1(
                                  color: semantic.labelSecondary,
                                ),
                              ),
                            ),
                          ],
                          SizedBox(height: metrics.spacingXs),
                          Row(
                            children: [
                              if (canMarkPaid)
                                DaywellButton.finance(
                                  label: item.direction ==
                                          CommitmentDirection.inflow
                                      ? 'Record Receipt'
                                      : 'Mark Paid',
                                  leadingIcon: DaywellIcons.checkCircleOutline,
                                  variant: DaywellFinanceButtonVariant.tinted,
                                  size: DaywellFinanceButtonSize.small,
                                  onPressed: () => _openMarkCommitmentPaidSheet(
                                    context,
                                    item,
                                  ),
                                )
                              else if (canLinkAccount)
                                DaywellButton.finance(
                                  label: 'Link ETB Account',
                                  leadingIcon: DaywellIcons.link,
                                  variant: DaywellFinanceButtonVariant.tinted,
                                  size: DaywellFinanceButtonSize.small,
                                  onPressed: () => _promptLinkCommitmentAccount(
                                    context,
                                    item,
                                    etbAccounts,
                                  ),
                                ),
                              const Spacer(),
                              FinanceOverflowMenuButton<_CommitmentMenuAction>(
                                tooltip: 'Bill actions',
                                onSelected: (action) async {
                                  switch (action) {
                                    case _CommitmentMenuAction.linkAccount:
                                      await _promptLinkCommitmentAccount(
                                        context,
                                        item,
                                        etbAccounts,
                                      );
                                    case _CommitmentMenuAction.edit:
                                      await _openCommitmentEditorSheet(
                                        context,
                                        existing: item,
                                      );
                                    case _CommitmentMenuAction.delete:
                                      final ok =
                                          await showFinanceConfirmationDialog(
                                        context,
                                        title: 'Delete Commitment?',
                                        message: 'Remove "${item.title}"?',
                                        confirmLabel: 'Delete',
                                        isDestructive: true,
                                      );
                                      if (ok) {
                                        await widget.controller
                                            .deleteCommitment(item.id);
                                      }
                                  }
                                },
                                itemBuilder: (_) => [
                                  if (canLinkAccount && canMarkPaid)
                                    const PopupMenuItem(
                                      value: _CommitmentMenuAction.linkAccount,
                                      child: Text('Link ETB Account'),
                                    ),
                                  if (canEdit)
                                    const PopupMenuItem(
                                      value: _CommitmentMenuAction.edit,
                                      child: Text('Edit'),
                                    ),
                                  const PopupMenuItem(
                                    value: _CommitmentMenuAction.delete,
                                    child: Text('Delete'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
      ],
    );
  }

  // ==================== 3. RECURRING RULES ====================

  Widget _buildRecurringSection(BuildContext context) {
    final state = widget.controller.state;
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final accountById = {for (final a in state.accounts) a.id: a};
    final categoryById = {for (final c in state.categories) c.id: c};
    final debtById = {for (final d in state.debts) d.id: d};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FinanceSectionBar(
          title: 'Recurring Rules & Schedules',
          count: state.activeRecurringRules.length,
          trailing: DaywellButton.finance(
            label: 'Add Rule',
            leadingIcon: DaywellIcons.add,
            variant: DaywellFinanceButtonVariant.tinted,
            size: DaywellFinanceButtonSize.small,
            onPressed: () => _openRecurringRuleSheet(context),
          ),
        ),
        SizedBox(height: metrics.spacingSm),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: DaywellButton.finance(
            label: 'Process Due Schedules',
            leadingIcon: DaywellIcons.play,
            variant: DaywellFinanceButtonVariant.gray,
            size: DaywellFinanceButtonSize.small,
            onPressed: () async {
              final count = await widget.controller.processDueRecurringRules();
              if (!context.mounted) return;
              final err = widget.controller.state.errorMessage;
              showFinanceSnackBar(
                context,
                message: err ??
                    (count > 0
                        ? 'Processed $count recurring schedule(s).'
                        : 'No recurring schedules are currently due.'),
              );
            },
          ),
        ),
        SizedBox(height: metrics.spacingCompact),
        if (state.recurringRules.isEmpty)
          DaywellEmptyState.finance(
            icon: DaywellIcons.repeat,
            message: 'No recurring schedules yet',
            subtitle:
                'Automate monthly salary, rent commitments, or recurring transfers.',
            actionLabel: 'Create Recurring Rule',
            grouped: true,
            onActionPressed: () => _openRecurringRuleSheet(context),
          )
        else
          DaywellGroupedSection(
            showSeparators: true,
            separatorIndent: metrics.spacingMd,
            cardPadding: EdgeInsets.zero,
            children: [
              for (final rule in state.recurringRules)
                Builder(
                  builder: (ctx) {
                    final srcAcc = rule.accountId != null
                        ? accountById[rule.accountId]
                        : null;
                    final dstAcc = rule.destinationAccountId != null
                        ? accountById[rule.destinationAccountId]
                        : null;
                    final linkedCat = rule.categoryId != null
                        ? categoryById[rule.categoryId]
                        : null;
                    final linkedDebt = rule.linkedDebtId != null
                        ? debtById[rule.linkedDebtId]
                        : null;
                    final bool ruleEligibleEtb;
                    String? displayCurrency;
                    bool isExcludedForeign = false;

                    if (rule.linkedDebtId != null &&
                        rule.linkedDebtId!.isNotEmpty) {
                      ruleEligibleEtb = linkedDebt != null &&
                          state.isDebtEligibleEtb(linkedDebt);
                      final dCls = linkedDebt != null
                          ? state.classifyDebt(linkedDebt)
                          : null;
                      if (ruleEligibleEtb) {
                        displayCurrency = 'ETB';
                      } else if (dCls != null && dCls.isExcludedNonEtb) {
                        displayCurrency = dCls.nativeCurrencyCode;
                        isExcludedForeign = true;
                      }
                    } else if (rule.ruleType == RecurringRuleType.transfer) {
                      ruleEligibleEtb = srcAcc != null &&
                          dstAcc != null &&
                          DoubleEntryEngine.isActiveVerifiedEtbAccount(
                              srcAcc) &&
                          DoubleEntryEngine.isActiveVerifiedEtbAccount(
                              dstAcc) &&
                          srcAcc.id != dstAcc.id;
                      if (ruleEligibleEtb) {
                        displayCurrency = 'ETB';
                      } else if (srcAcc != null &&
                          dstAcc != null &&
                          DoubleEntryEngine.classifyCurrencyCode(
                                  srcAcc.currencyCode) ==
                              CurrencyValidationTier.verifiedNonEtb &&
                          DoubleEntryEngine.normalizeCurrencyCode(
                                  srcAcc.currencyCode) ==
                              DoubleEntryEngine.normalizeCurrencyCode(
                                  dstAcc.currencyCode)) {
                        displayCurrency =
                            DoubleEntryEngine.normalizeCurrencyCode(
                          srcAcc.currencyCode,
                        );
                        isExcludedForeign = true;
                      }
                    } else {
                      ruleEligibleEtb = srcAcc != null &&
                          DoubleEntryEngine.isActiveVerifiedEtbAccount(srcAcc);
                      if (ruleEligibleEtb) {
                        displayCurrency = 'ETB';
                      } else if (srcAcc != null &&
                          DoubleEntryEngine.classifyCurrencyCode(
                                  srcAcc.currencyCode) ==
                              CurrencyValidationTier.verifiedNonEtb) {
                        displayCurrency =
                            DoubleEntryEngine.normalizeCurrencyCode(
                          srcAcc.currencyCode,
                        );
                        isExcludedForeign = true;
                      }
                    }

                    final cadence = rule.interval > 1
                        ? 'Every ${rule.interval} ${rule.frequency.name}'
                        : rule.frequency.name;
                    final scheduleMeta = <String>[
                      rule.ruleType.name,
                      cadence,
                      rule.autoPost ? 'Auto-post' : 'Generates bill',
                      'Next: ${rule.nextOccurrenceDate.toIsoString()}',
                    ].join(' · ');
                    final associationMeta = <String>[
                      if (rule.ruleType == RecurringRuleType.transfer &&
                          srcAcc != null &&
                          dstAcc != null)
                        '${srcAcc.name} → ${dstAcc.name}'
                      else if (srcAcc != null)
                        srcAcc.name,
                      if (rule.ruleType != RecurringRuleType.transfer &&
                          linkedCat != null)
                        linkedCat.name,
                      if (linkedDebt != null) 'Debt linked',
                    ].join(' · ');

                    return Padding(
                      padding: EdgeInsets.all(metrics.spacingCompact),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  rule.title,
                                  style: DaywellTypography.subhead(
                                    color: rule.isActive
                                        ? semantic.labelPrimary
                                        : semantic.labelSecondary,
                                  ).copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                              SizedBox(width: metrics.spacingSm),
                              FinanceAmountText(
                                text: ruleEligibleEtb
                                    ? FinanceUiFormatters.formatEtbCents(
                                        rule.amountCents,
                                      )
                                    : FinanceUiFormatters.formatCurrencyCents(
                                        rule.amountCents,
                                        currencyCode: displayCurrency,
                                      ),
                                color: !ruleEligibleEtb && !isExcludedForeign
                                    ? semantic.warning
                                    : (rule.isActive
                                        ? semantic.labelPrimary
                                        : semantic.labelTertiary),
                              ),
                            ],
                          ),
                          SizedBox(height: metrics.spacingXs),
                          Wrap(
                            spacing: metrics.spacingSm,
                            runSpacing: metrics.spacingXs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                scheduleMeta,
                                style: DaywellTypography.footnote(
                                  color: semantic.labelSecondary,
                                ),
                              ),
                              if (rule.isActive && ruleEligibleEtb)
                                const DaywellStatusBadge.finance(
                                  label: 'Active',
                                  tone: DaywellStatusTone.success,
                                  showIcon: false,
                                  compact: true,
                                ),
                              if (!rule.isActive)
                                const DaywellStatusBadge.finance(
                                  label: 'Paused',
                                  tone: DaywellStatusTone.warning,
                                  showIcon: false,
                                  compact: true,
                                ),
                              if (!ruleEligibleEtb)
                                DaywellStatusBadge.finance(
                                  label: isExcludedForeign
                                      ? 'Legacy ($displayCurrency) · Read-only'
                                      : 'Legacy Account · Read-only',
                                  tone: DaywellStatusTone.warning,
                                  showIcon: false,
                                  compact: true,
                                ),
                            ],
                          ),
                          if (associationMeta.isNotEmpty) ...[
                            SizedBox(height: metrics.spacingXxs),
                            Text(
                              associationMeta,
                              style: DaywellTypography.caption1(
                                color: semantic.labelTertiary,
                              ),
                            ),
                          ],
                          SizedBox(height: metrics.spacingXs),
                          Row(
                            children: [
                              DaywellButton.finance(
                                label: rule.isActive ? 'Pause' : 'Resume',
                                variant: DaywellFinanceButtonVariant.gray,
                                size: DaywellFinanceButtonSize.small,
                                enabled: rule.isActive || ruleEligibleEtb,
                                onPressed: (!rule.isActive && !ruleEligibleEtb)
                                    ? null
                                    : () async {
                                        await widget.controller
                                            .upsertRecurringRule(
                                          rule.copyWith(
                                            isActive: !rule.isActive,
                                          ),
                                        );
                                        final err = widget
                                            .controller.state.errorMessage;
                                        if (err != null && context.mounted) {
                                          showFinanceSnackBar(
                                            context,
                                            message: err,
                                          );
                                        }
                                      },
                              ),
                              const Spacer(),
                              FinanceOverflowMenuButton<_RecurringMenuAction>(
                                tooltip: 'Schedule actions',
                                onSelected: (action) async {
                                  switch (action) {
                                    case _RecurringMenuAction.edit:
                                      await _openRecurringRuleSheet(
                                        context,
                                        existing: rule,
                                      );
                                    case _RecurringMenuAction.delete:
                                      final ok =
                                          await showFinanceConfirmationDialog(
                                        context,
                                        title: 'Delete Recurring Rule?',
                                        message:
                                            'Remove schedule "${rule.title}"?',
                                        confirmLabel: 'Delete',
                                        isDestructive: true,
                                      );
                                      if (ok) {
                                        await widget.controller
                                            .deleteRecurringRule(rule.id);
                                      }
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: _RecurringMenuAction.edit,
                                    child: Text('Edit'),
                                  ),
                                  PopupMenuItem(
                                    value: _RecurringMenuAction.delete,
                                    child: Text('Delete'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
      ],
    );
  }

  // ==================== 4. SAVINGS GOALS ====================

  Widget _buildSavingsSection(BuildContext context) {
    final state = widget.controller.state;
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final accountById = {for (final a in state.accounts) a.id: a};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FinanceSectionBar(
          title: 'Savings Goals & Vaults',
          count: state.savingsGoals.length,
          trailing: DaywellButton.finance(
            label: 'Add Goal',
            leadingIcon: DaywellIcons.add,
            variant: DaywellFinanceButtonVariant.tinted,
            size: DaywellFinanceButtonSize.small,
            onPressed: () => _openSavingsGoalEditorSheet(context),
          ),
        ),
        SizedBox(height: metrics.spacingCompact),
        if (state.savingsGoals.isEmpty)
          DaywellEmptyState.finance(
            icon: DaywellIcons.savings,
            message: 'No savings goals yet',
            subtitle:
                'Link a goal to a Savings Vault account or reserve virtual cash from liquid accounts.',
            actionLabel: 'Create Savings Goal',
            grouped: true,
            onActionPressed: () => _openSavingsGoalEditorSheet(context),
          )
        else
          DaywellGroupedSection(
            showSeparators: true,
            separatorIndent: metrics.spacingMd,
            cardPadding: EdgeInsets.zero,
            children: [
              for (final goal in state.savingsGoals)
                Builder(
                  builder: (ctx) {
                    final target = goal.targetCents <= 0 ? 1 : goal.targetCents;
                    final linkedAcc = goal.linkedAccountId != null
                        ? accountById[goal.linkedAccountId]
                        : null;
                    final isVaultGoal = goal.isVaultLinked;
                    final isVaultEligibleEtb = !isVaultGoal ||
                        (linkedAcc != null &&
                            DoubleEntryEngine.isActiveVerifiedEtbAccount(
                                linkedAcc) &&
                            linkedAcc.subType.isSavingsVault);
                    final vaultTier = linkedAcc != null
                        ? DoubleEntryEngine.classifyCurrencyCode(
                            linkedAcc.currencyCode,
                          )
                        : CurrencyValidationTier.unverified;
                    final goalCurrency = !isVaultGoal
                        ? 'ETB'
                        : (isVaultEligibleEtb
                            ? 'ETB'
                            : (vaultTier ==
                                    CurrencyValidationTier.verifiedNonEtb
                                ? DoubleEntryEngine.normalizeCurrencyCode(
                                    linkedAcc!.currencyCode,
                                  )
                                : null));
                    final allocatedDisplay = linkedAcc != null
                        ? state.getAccountBalanceCents(linkedAcc)
                        : goal.currentAllocatedCents;
                    final ratio = (allocatedDisplay / target).clamp(0.0, 1.0);
                    final isCompleted = goal.targetCents > 0 &&
                        allocatedDisplay >= goal.targetCents;
                    final remainingCents =
                        goal.targetCents > allocatedDisplay
                            ? goal.targetCents - allocatedDisplay
                            : 0;
                    final useEtbFormat = !isVaultGoal || isVaultEligibleEtb;
                    final allocatedText = useEtbFormat
                        ? FinanceUiFormatters.formatEtbCents(allocatedDisplay)
                        : FinanceUiFormatters.formatCurrencyCents(
                            allocatedDisplay,
                            currencyCode: goalCurrency,
                          );
                    final targetText = useEtbFormat
                        ? FinanceUiFormatters.formatEtbCents(goal.targetCents)
                        : FinanceUiFormatters.formatCurrencyCents(
                            goal.targetCents,
                            currencyCode: goalCurrency,
                          );
                    final progressText = '$allocatedText / $targetText';
                    final remainingAmountText = useEtbFormat
                        ? FinanceUiFormatters.formatEtbCents(remainingCents)
                        : FinanceUiFormatters.formatCurrencyCents(
                            remainingCents,
                            currencyCode: goalCurrency,
                          );
                    final remainingText = isCompleted
                        ? 'Goal reached'
                        : '$remainingAmountText remaining';
                    final progressTone = isCompleted
                        ? DaywellStatusTone.success
                        : (isVaultGoal && !isVaultEligibleEtb
                            ? DaywellStatusTone.warning
                            : DaywellStatusTone.info);

                    return Padding(
                      padding: EdgeInsets.all(metrics.spacingCompact),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: metrics.spacingSm,
                            runSpacing: metrics.spacingXs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                goal.title,
                                style: DaywellTypography.subhead(
                                  color: semantic.labelPrimary,
                                ).copyWith(fontWeight: FontWeight.w700),
                              ),
                              DaywellStatusBadge.finance(
                                label: isVaultGoal
                                    ? (linkedAcc != null
                                        ? 'Vault: ${linkedAcc.name}'
                                        : 'Missing Vault')
                                    : 'Virtual Reserve',
                                tone: isVaultGoal
                                    ? (isVaultEligibleEtb
                                        ? DaywellStatusTone.info
                                        : DaywellStatusTone.warning)
                                    : DaywellStatusTone.success,
                                showIcon: false,
                                compact: true,
                              ),
                              if (isCompleted)
                                const DaywellStatusBadge.finance(
                                  label: 'Completed',
                                  tone: DaywellStatusTone.success,
                                  compact: true,
                                ),
                              if (isVaultGoal && !isVaultEligibleEtb)
                                DaywellStatusBadge.finance(
                                  label: vaultTier ==
                                          CurrencyValidationTier.verifiedNonEtb
                                      ? 'Legacy ($goalCurrency) · Read-only'
                                      : 'Vault Unavailable · Read-only',
                                  tone: DaywellStatusTone.warning,
                                  showIcon: false,
                                  compact: true,
                                ),
                            ],
                          ),
                          SizedBox(height: metrics.spacingXs),
                          DaywellProgressBar.finance(
                            value: ratio,
                            tone: progressTone,
                            label: '${(ratio * 100).round()}% saved',
                            valueText: progressText,
                          ),
                          SizedBox(height: metrics.spacingXs),
                          Wrap(
                            spacing: metrics.spacingSm,
                            runSpacing: metrics.spacingXxs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                remainingText,
                                style: DaywellTypography.withTabularFigures(
                                  DaywellTypography.caption1(
                                    color: isCompleted
                                        ? semantic.success
                                        : semantic.labelSecondary,
                                  ).copyWith(
                                    fontWeight: isCompleted
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                              if (goal.targetDate != null)
                                Text(
                                  'Target: ${SharedDateFormatter.formatDual(goal.targetDate!, useAmharic: false)}',
                                  style: DaywellTypography.caption1(
                                    color: semantic.labelTertiary,
                                  ),
                                ),
                            ],
                          ),
                          SizedBox(height: metrics.spacingXs),
                          Row(
                            children: [
                              DaywellButton.finance(
                                label: 'Fund / Withdraw',
                                leadingIcon: DaywellIcons.sortOrder,
                                variant: DaywellFinanceButtonVariant.tinted,
                                size: DaywellFinanceButtonSize.small,
                                enabled: isVaultEligibleEtb,
                                onPressed: isVaultEligibleEtb
                                    ? () =>
                                        _openFundSavingsGoalSheet(context, goal)
                                    : null,
                              ),
                              const Spacer(),
                              FinanceOverflowMenuButton<
                                  _SavingsGoalMenuAction>(
                                tooltip: 'Goal actions',
                                onSelected: (action) async {
                                  switch (action) {
                                    case _SavingsGoalMenuAction.edit:
                                      await _openSavingsGoalEditorSheet(
                                        context,
                                        existing: goal,
                                      );
                                    case _SavingsGoalMenuAction.delete:
                                      final ok =
                                          await showFinanceConfirmationDialog(
                                        context,
                                        title: 'Delete Savings Goal?',
                                        message: 'Delete "${goal.title}"?',
                                        confirmLabel: 'Delete',
                                        isDestructive: true,
                                      );
                                      if (ok) {
                                        await widget.controller
                                            .deleteSavingsGoal(goal.id);
                                      }
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: _SavingsGoalMenuAction.edit,
                                    child: Text('Edit'),
                                  ),
                                  PopupMenuItem(
                                    value: _SavingsGoalMenuAction.delete,
                                    child: Text('Delete'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
      ],
    );
  }

  // ==================== SHARED SHEET HEADER ====================

  Widget _buildSheetHeader(
    BuildContext ctx, {
    required String title,
    required VoidCallback onClose,
    String? subtitle,
  }) {
    final semantic = ctx.daywellColors;
    final metrics = ctx.daywellMetrics;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: DaywellTypography.title3(
                    color: semantic.labelPrimary,
                  ).copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (subtitle != null && subtitle.isNotEmpty) ...[
                SizedBox(height: metrics.spacingXxs),
                Text(
                  subtitle,
                  style: DaywellTypography.footnote(
                    color: semantic.labelSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        DaywellIconButton(
          icon: DaywellIcons.closeRounded,
          tooltip: 'Close',
          foregroundColor: semantic.labelSecondary,
          onPressed: onClose,
        ),
      ],
    );
  }

  // ==================== MODAL SHEETS ====================

  Future<void> _openBudgetEditorSheet(
    BuildContext context, {
    BudgetModel? existing,
  }) async {
    final state = widget.controller.state;
    final categoryItems = FinanceUiFormatters.buildCategoryDropdownItems(
      state.activeCategories,
      type: 'expense',
    );
    final initialCatId = existing?.categoryId ??
        (categoryItems.isNotEmpty ? categoryItems.first.value : null);
    final initialLimitText = existing != null
        ? FinanceUiFormatters.formatCentsAsInput(existing.limitCents)
        : '';
    final initialRollover = existing?.rolloverEnabled ?? false;

    String? catId = initialCatId;
    final limitCtrl = TextEditingController(text: initialLimitText);
    var rollover = initialRollover;
    String? error;
    var didSave = false;
    Future<void> Function(BuildContext)? submitFromGuard;

    bool hasUnsaved() {
      if (didSave) return false;
      return limitCtrl.text.trim() != initialLimitText.trim() ||
          catId != initialCatId ||
          rollover != initialRollover;
    }

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.fit,
      handleKeyboardInsets: true,
      hasUnsavedChanges: hasUnsaved,
      onSaveUnsavedChanges: (sheetCtx) async {
        await submitFromGuard?.call(sheetCtx);
      },
      unsavedChangesTitle:
          existing == null ? 'Discard Budget?' : 'Discard Budget Changes?',
      unsavedChangesMessage: 'Save this budget or discard your changes?',
      unsavedChangesSaveLabel: 'Save Budget',
      unsavedChangesDiscardLabel: 'Discard',
      builder: (sheetCtx) => _RouteOwnedDisposables(
        disposables: [limitCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) {
            final metrics = ctx.daywellMetrics;

            Future<void> submitBudget(BuildContext popContext) async {
              if (catId == null) {
                setModalState(() => error = 'Select an expense category.');
                return;
              }
              final cents = FinanceUiFormatters.parseEtbToCents(limitCtrl.text);
              if (cents == null || cents <= 0) {
                setModalState(
                  () => error = 'Enter a valid limit greater than 0.',
                );
                return;
              }
              await widget.controller.upsertBudget(
                BudgetModel(
                  id: existing?.id ?? 'budget-${_uuid.v4()}',
                  categoryId: catId!,
                  monthIso: existing?.monthIso ?? _budgetMonthIso,
                  limitCents: cents,
                  rolloverEnabled: rollover,
                ),
              );
              final err = widget.controller.state.errorMessage;
              if (err != null) {
                setModalState(() => error = err);
                return;
              }
              didSave = true;
              if (popContext.mounted) Navigator.of(popContext).pop();
            }

            submitFromGuard = submitBudget;

            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                metrics.screenMarginHorizontal,
                metrics.spacingSm,
                metrics.screenMarginHorizontal,
                metrics.spacingLg,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildSheetHeader(
                    ctx,
                    title: existing == null
                        ? 'Set Budget ($_budgetMonthIso)'
                        : 'Edit Budget (${existing.monthIso})',
                    onClose: () => Navigator.of(sheetCtx).maybePop(),
                  ),
                  if (error != null) ...[
                    SizedBox(height: metrics.spacingSm),
                    DaywellStatusBanner.finance(
                      message: error!,
                      tone: DaywellStatusTone.error,
                    ),
                  ],
                  SizedBox(height: metrics.spacingCompact),
                  DaywellGroupedSection(
                    showSeparators: true,
                    separatorIndent: metrics.spacingMd,
                    cardPadding: EdgeInsets.zero,
                    children: [
                      DaywellDropdownField<String>.finance(
                        label: 'Expense Category',
                        value: categoryItems.any((i) => i.value == catId)
                            ? catId
                            : (categoryItems.isNotEmpty
                                ? categoryItems.first.value
                                : null),
                        items: categoryItems,
                        onChanged: (v) => setModalState(() => catId = v),
                      ),
                      DaywellTextField.finance(
                        controller: limitCtrl,
                        style: DaywellFinanceTextFieldStyle.borderless,
                        label: 'Monthly Limit (ETB)',
                        hintText: '5000.00',
                        isRequired: true,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                      DaywellSwitchTile.finance(
                        title: 'Enable Rollover',
                        subtitle: 'Carry unused budget guidance forward',
                        value: rollover,
                        onChanged: (v) => setModalState(() => rollover = v),
                      ),
                    ],
                  ),
                  SizedBox(height: metrics.spacingMd),
                  DaywellButton.finance(
                    label: 'Save Budget',
                    variant: DaywellFinanceButtonVariant.filled,
                    size: DaywellFinanceButtonSize.large,
                    fullWidth: true,
                    onPressed: () => submitBudget(sheetCtx),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _openCommitmentEditorSheet(
    BuildContext context, {
    CommitmentModel? existing,
  }) async {
    final state = widget.controller.state;
    final initialTitle = existing?.title ?? '';
    final initialAmountText = existing != null
        ? FinanceUiFormatters.formatCentsAsInput(existing.amountCents)
        : '';
    final initialDueDate = existing?.dueDate ?? CalendarDate.today();

    final titleCtrl = TextEditingController(text: initialTitle);
    final amountCtrl = TextEditingController(text: initialAmountText);
    var dueDate = initialDueDate;
    final catItems =
        FinanceUiFormatters.buildCategoryDropdownItemsWithPreserved(
      state.categories,
      type: 'expense',
      preserveCategoryId: existing?.categoryId,
    );
    final initialCatId = FinanceUiFormatters.resolveCategorySelectionValue(
          existing?.categoryId,
          state.categories,
          type: 'expense',
          preserveUnmatchedHistorical: existing != null,
        ) ??
        (catItems.isNotEmpty ? catItems.first.value : null);
    String? catId = initialCatId;
    final initialLinkedDebtId = existing?.linkedDebtId;
    String? linkedDebtId = initialLinkedDebtId;
    final etbAccounts = state.activeEtbSpendableAccounts;
    final initialLinkedAccountId = existing?.linkedAccountId ??
        (linkedDebtId == null && etbAccounts.isNotEmpty
            ? etbAccounts.first.id
            : null);
    String? linkedAccountId = initialLinkedAccountId;
    final activePayables = state.debts
        .where(
          (d) =>
              d.debtType == DebtType.payable &&
              d.status == DebtStatus.active &&
              state.isDebtEligibleEtb(d),
        )
        .toList();
    String? error;
    var didSave = false;
    Future<void> Function(BuildContext)? submitFromGuard;

    bool hasUnsaved() {
      if (didSave) return false;
      return titleCtrl.text.trim() != initialTitle.trim() ||
          amountCtrl.text.trim() != initialAmountText.trim() ||
          dueDate != initialDueDate ||
          catId != initialCatId ||
          linkedAccountId != initialLinkedAccountId ||
          linkedDebtId != initialLinkedDebtId;
    }

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.fit,
      handleKeyboardInsets: true,
      hasUnsavedChanges: hasUnsaved,
      onSaveUnsavedChanges: (sheetCtx) async {
        await submitFromGuard?.call(sheetCtx);
      },
      unsavedChangesTitle: existing == null
          ? 'Discard Commitment?'
          : 'Discard Commitment Changes?',
      unsavedChangesMessage: 'Save this commitment or discard your changes?',
      unsavedChangesSaveLabel:
          existing == null ? 'Add Commitment' : 'Save Changes',
      unsavedChangesDiscardLabel: 'Discard',
      builder: (sheetCtx) => _RouteOwnedDisposables(
        disposables: [titleCtrl, amountCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) {
            final metrics = ctx.daywellMetrics;

            Future<void> submitCommitment(BuildContext popContext) async {
              final title = titleCtrl.text.trim();
              final cents =
                  FinanceUiFormatters.parseEtbToCents(amountCtrl.text);
              if (title.isEmpty) {
                setModalState(() => error = 'Enter a commitment title.');
                return;
              }
              if (cents == null || cents <= 0) {
                setModalState(() => error = 'Enter a valid amount > 0.');
                return;
              }
              if (linkedAccountId == null && linkedDebtId == null) {
                setModalState(
                  () => error =
                      'Link an active ETB account or ETB payable debt.',
                );
                return;
              }
              final model = CommitmentModel(
                id: existing?.id ?? 'com-${_uuid.v4()}',
                title: title,
                amountCents: cents,
                dueDate: dueDate,
                isPaid: existing?.isPaid ?? false,
                direction: existing?.direction ?? CommitmentDirection.outflow,
                verifiedSettledCents: existing?.verifiedSettledCents ?? 0,
                legacyPaidUnverified: existing?.legacyPaidUnverified ?? false,
                categoryId: catId,
                linkedAccountId: linkedAccountId,
                linkedDebtId: linkedDebtId,
                settlementEntryId: existing?.settlementEntryId,
                recurringRuleId: existing?.recurringRuleId,
              );
              if (existing == null) {
                await widget.controller.addCommitment(model);
              } else {
                await widget.controller.updateCommitment(model);
              }
              final err = widget.controller.state.errorMessage;
              if (err != null) {
                setModalState(() => error = err);
                return;
              }
              didSave = true;
              if (popContext.mounted) Navigator.of(popContext).pop();
            }

            submitFromGuard = submitCommitment;

            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                metrics.screenMarginHorizontal,
                metrics.spacingSm,
                metrics.screenMarginHorizontal,
                metrics.spacingLg,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildSheetHeader(
                    ctx,
                    title: existing == null
                        ? 'New Commitment / Bill'
                        : 'Edit Commitment',
                    onClose: () => Navigator.of(sheetCtx).maybePop(),
                  ),
                  if (error != null) ...[
                    SizedBox(height: metrics.spacingSm),
                    DaywellStatusBanner.finance(
                      message: error!,
                      tone: DaywellStatusTone.error,
                    ),
                  ],
                  SizedBox(height: metrics.spacingCompact),
                  DaywellGroupedSection(
                    showSeparators: true,
                    separatorIndent: metrics.spacingMd,
                    cardPadding: EdgeInsets.zero,
                    children: [
                      DaywellTextField.finance(
                        controller: titleCtrl,
                        style: DaywellFinanceTextFieldStyle.borderless,
                        label: 'Title',
                        hintText: 'e.g. Apartment Rent',
                        isRequired: true,
                      ),
                      DaywellTextField.finance(
                        controller: amountCtrl,
                        style: DaywellFinanceTextFieldStyle.borderless,
                        label: 'Amount (ETB)',
                        isRequired: true,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                      DaywellDropdownField<String>.finance(
                        label: 'Category',
                        value: catItems.any((i) => i.value == catId)
                            ? catId
                            : (catItems.isNotEmpty
                                ? catItems.first.value
                                : null),
                        items: catItems,
                        onChanged: (v) => setModalState(() => catId = v),
                      ),
                      if (etbAccounts.isNotEmpty)
                        DaywellDropdownField<String?>.finance(
                          label: 'Linked ETB Account',
                          value: etbAccounts.any((a) => a.id == linkedAccountId)
                              ? linkedAccountId
                              : null,
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text(
                                'None (Requires Debt or Account Link)',
                              ),
                            ),
                            for (final a in etbAccounts)
                              DropdownMenuItem<String?>(
                                value: a.id,
                                child: Text(a.name),
                              ),
                          ],
                          onChanged: (v) =>
                              setModalState(() => linkedAccountId = v),
                        ),
                      if (activePayables.isNotEmpty)
                        DaywellDropdownField<String?>.finance(
                          label: 'Linked Payable Debt (Optional)',
                          value: activePayables.any((d) => d.id == linkedDebtId)
                              ? linkedDebtId
                              : null,
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('None (Standard Bill)'),
                            ),
                            for (final d in activePayables)
                              DropdownMenuItem<String?>(
                                value: d.id,
                                child: Text(
                                  'Payable ${FinanceUiFormatters.formatEtbCents(d.outstandingCents)}',
                                ),
                              ),
                          ],
                          onChanged: (v) =>
                              setModalState(() => linkedDebtId = v),
                        ),
                      DaywellDatePickerField.finance(
                        label: 'Due Date',
                        value: dueDate,
                        showDualCalendar: true,
                        useAmharic: false,
                        onTap: () async {
                          final picked =
                              await FinanceUiFormatters.pickCalendarDate(
                            ctx,
                            initialDate: dueDate,
                          );
                          if (picked != null) {
                            setModalState(() => dueDate = picked);
                          }
                        },
                      ),
                    ],
                  ),
                  SizedBox(height: metrics.spacingMd),
                  DaywellButton.finance(
                    label: existing == null ? 'Add Commitment' : 'Save Changes',
                    variant: DaywellFinanceButtonVariant.filled,
                    size: DaywellFinanceButtonSize.large,
                    fullWidth: true,
                    onPressed: () => submitCommitment(sheetCtx),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _promptLinkCommitmentAccount(
    BuildContext context,
    CommitmentModel item,
    List<AccountModel> etbAccounts,
  ) async {
    String? selectedAccountId =
        etbAccounts.isNotEmpty ? etbAccounts.first.id : null;
    String? error;

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.fit,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final metrics = ctx.daywellMetrics;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              metrics.screenMarginHorizontal,
              metrics.spacingSm,
              metrics.screenMarginHorizontal,
              metrics.spacingLg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildSheetHeader(
                  ctx,
                  title: 'Link ETB Account',
                  subtitle:
                      'Assign an active ETB account to "${item.title}" to include it in ETB Safe Harbor.',
                  onClose: () => Navigator.of(sheetCtx).pop(),
                ),
                if (error != null) ...[
                  SizedBox(height: metrics.spacingSm),
                  DaywellStatusBanner.finance(
                    message: error!,
                    tone: DaywellStatusTone.error,
                  ),
                ],
                SizedBox(height: metrics.spacingCompact),
                DaywellGroupedSection(
                  showSeparators: false,
                  cardPadding: EdgeInsets.zero,
                  children: [
                    DaywellDropdownField<String>.finance(
                      label: 'ETB Account',
                      value: selectedAccountId,
                      items: [
                        for (final a in etbAccounts)
                          DropdownMenuItem(value: a.id, child: Text(a.name)),
                      ],
                      onChanged: (v) =>
                          setSheetState(() => selectedAccountId = v),
                    ),
                  ],
                ),
                SizedBox(height: metrics.spacingMd),
                DaywellButton.finance(
                  label: 'Link Account',
                  variant: DaywellFinanceButtonVariant.filled,
                  size: DaywellFinanceButtonSize.large,
                  fullWidth: true,
                  onPressed: () async {
                    if (selectedAccountId == null) {
                      setSheetState(
                        () => error = 'Select an active ETB account.',
                      );
                      return;
                    }
                    final ok = await widget.controller.linkCommitmentToAccount(
                      commitmentId: item.id,
                      accountId: selectedAccountId!,
                    );
                    if (!ok) {
                      setSheetState(
                        () => error = widget.controller.state.errorMessage ??
                            'Unable to link account.',
                      );
                      return;
                    }
                    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                  },
                ),
                SizedBox(height: metrics.spacingXs),
                DaywellButton.finance(
                  label: 'Cancel',
                  variant: DaywellFinanceButtonVariant.plain,
                  size: DaywellFinanceButtonSize.medium,
                  fullWidth: true,
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openMarkCommitmentPaidSheet(
    BuildContext context,
    CommitmentModel item,
  ) async {
    final state = widget.controller.state;
    final accounts = state.activeEtbSpendableAccounts;
    String? accountId = item.linkedAccountId != null &&
            accounts.any((a) => a.id == item.linkedAccountId)
        ? item.linkedAccountId
        : (accounts.isNotEmpty ? accounts.first.id : null);
    final catType =
        item.direction == CommitmentDirection.inflow ? 'income' : 'expense';
    final catItems =
        FinanceUiFormatters.buildCategoryDropdownItemsWithPreserved(
      state.categories,
      type: catType,
      preserveCategoryId: item.categoryId,
    );
    String? catId = FinanceUiFormatters.resolveCategorySelectionValue(
          item.categoryId,
          state.categories,
          type: catType,
          preserveUnmatchedHistorical: true,
        ) ??
        (catItems.isNotEmpty ? catItems.first.value : null);
    var paidDate = CalendarDate.today();
    var isSaving = false;
    String? error;

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.fit,
      handleKeyboardInsets: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final metrics = ctx.daywellMetrics;
          final semantic = ctx.daywellColors;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              metrics.screenMarginHorizontal,
              metrics.spacingSm,
              metrics.screenMarginHorizontal,
              metrics.spacingLg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildSheetHeader(
                  ctx,
                  title: 'Pay "${item.title}"',
                  subtitle:
                      'Amount: ${FinanceUiFormatters.formatEtbCents(item.amountCents)}',
                  onClose: () => Navigator.of(sheetCtx).pop(),
                ),
                if (error != null) ...[
                  SizedBox(height: metrics.spacingSm),
                  DaywellStatusBanner.finance(
                    message: error!,
                    tone: DaywellStatusTone.error,
                  ),
                ],
                SizedBox(height: metrics.spacingCompact),
                if (accounts.isEmpty)
                  const DaywellStatusBanner.finance(
                    message:
                        'Add an active ETB account before paying a commitment.',
                    tone: DaywellStatusTone.warning,
                  )
                else ...[
                  DaywellGroupedSection(
                    showSeparators: true,
                    separatorIndent: metrics.spacingMd,
                    cardPadding: EdgeInsets.zero,
                    children: [
                      DaywellDropdownField<String>.finance(
                        label: item.direction == CommitmentDirection.inflow
                            ? 'Receive Into ETB Account'
                            : 'Pay From ETB Account',
                        value: accountId ?? accounts.first.id,
                        items: [
                          for (final a in accounts)
                            DropdownMenuItem(value: a.id, child: Text(a.name)),
                        ],
                        onChanged: (v) => setModalState(() => accountId = v),
                      ),
                      if (item.linkedDebtId == null && catItems.isNotEmpty)
                        DaywellDropdownField<String>.finance(
                          label: item.direction == CommitmentDirection.inflow
                              ? 'Income Category'
                              : 'Expense Category',
                          value: catItems.any((i) => i.value == catId)
                              ? catId
                              : catItems.first.value,
                          items: catItems,
                          onChanged: (v) => setModalState(() => catId = v),
                        ),
                      DaywellDatePickerField.finance(
                        label: 'Paid Date',
                        value: paidDate,
                        showDualCalendar: true,
                        useAmharic: false,
                        onTap: () async {
                          final picked =
                              await FinanceUiFormatters.pickCalendarDate(
                            ctx,
                            initialDate: paidDate,
                          );
                          if (picked != null) {
                            setModalState(() => paidDate = picked);
                          }
                        },
                      ),
                    ],
                  ),
                  if (item.remainingCents > 0 &&
                      item.remainingCents < item.amountCents) ...[
                    SizedBox(height: metrics.spacingXs),
                    Text(
                      'Remaining balance to settle: ${FinanceUiFormatters.formatEtbCents(item.remainingCents)}',
                      style: DaywellTypography.withTabularFigures(
                        DaywellTypography.footnote(
                          color: semantic.labelSecondary,
                        ),
                      ),
                    ),
                  ],
                  SizedBox(height: metrics.spacingMd),
                  DaywellButton.finance(
                    label: item.direction == CommitmentDirection.inflow
                        ? 'Record Receipt & Settle'
                        : 'Post Payment & Mark Paid',
                    variant: DaywellFinanceButtonVariant.filled,
                    size: DaywellFinanceButtonSize.large,
                    fullWidth: true,
                    isLoading: isSaving,
                    onPressed: isSaving
                        ? null
                        : () async {
                            setModalState(() {
                              isSaving = true;
                              error = null;
                            });
                            final settled = await widget.controller
                                .recordCommitmentSettlement(
                              commitmentId: item.id,
                              accountId: accountId ?? accounts.first.id,
                              amountCents: item.remainingCents > 0
                                  ? item.remainingCents
                                  : item.amountCents,
                              categoryId: catId,
                              settledDate: paidDate,
                            );
                            final err = widget.controller.state.errorMessage;
                            if (settled == null || err != null) {
                              if (ctx.mounted) {
                                setModalState(() {
                                  isSaving = false;
                                  error = err ?? 'Unable to record settlement.';
                                });
                              }
                              return;
                            }
                            if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                          },
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openRecurringRuleSheet(
    BuildContext context, {
    RecurringRuleModel? existing,
  }) async {
    final state = widget.controller.state;
    final initialTitle = existing?.title ?? '';
    final initialAmountText = existing != null
        ? FinanceUiFormatters.formatCentsAsInput(existing.amountCents)
        : '';
    final initialIntervalText = (existing?.interval ?? 1).toString();
    final initialRuleType = existing?.ruleType ?? RecurringRuleType.expense;
    final initialFrequency = existing?.frequency ?? RecurrenceFrequency.monthly;
    final initialStartDate = existing?.startDate ?? CalendarDate.today();
    final initialAutoPost = existing?.autoPost ?? false;

    final titleCtrl = TextEditingController(text: initialTitle);
    final amountCtrl = TextEditingController(text: initialAmountText);
    final intervalCtrl = TextEditingController(text: initialIntervalText);
    var ruleType = initialRuleType;
    var frequency = initialFrequency;
    var startDate = initialStartDate;
    var autoPost = initialAutoPost;

    List<AccountModel> eligibleFor(RecurringRuleType type) =>
        type == RecurringRuleType.transfer
            ? [
                ...state.activeEtbSpendableAccounts,
                ...state.activeEtbVaultAccounts,
              ]
            : state.activeEtbSpendableAccounts;

    final initialAccounts = eligibleFor(ruleType);
    final initialAccountId = existing?.accountId != null &&
            initialAccounts.any((a) => a.id == existing!.accountId)
        ? existing!.accountId
        : (initialAccounts.isNotEmpty ? initialAccounts.first.id : null);
    final initialDestAccountId = existing?.destinationAccountId != null &&
            initialAccounts.any((a) => a.id == existing!.destinationAccountId)
        ? existing!.destinationAccountId
        : (initialAccounts.length > 1 ? initialAccounts[1].id : null);
    final initialCategoryId = existing?.categoryId;

    String? accountId = initialAccountId;
    String? destAccountId = initialDestAccountId;
    String? categoryId = initialCategoryId;
    String? error;
    var didSave = false;
    Future<void> Function(BuildContext)? submitFromGuard;

    bool hasUnsaved() {
      if (didSave) return false;
      return titleCtrl.text.trim() != initialTitle.trim() ||
          amountCtrl.text.trim() != initialAmountText.trim() ||
          intervalCtrl.text.trim() != initialIntervalText.trim() ||
          ruleType != initialRuleType ||
          frequency != initialFrequency ||
          startDate != initialStartDate ||
          autoPost != initialAutoPost ||
          accountId != initialAccountId ||
          (ruleType == RecurringRuleType.transfer &&
              destAccountId != initialDestAccountId);
    }

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.fit,
      handleKeyboardInsets: true,
      hasUnsavedChanges: hasUnsaved,
      onSaveUnsavedChanges: (sheetCtx) async {
        await submitFromGuard?.call(sheetCtx);
      },
      unsavedChangesTitle:
          existing == null ? 'Discard Rule?' : 'Discard Rule Changes?',
      unsavedChangesMessage:
          'Save this recurring rule or discard your changes?',
      unsavedChangesSaveLabel: 'Save Recurring Rule',
      unsavedChangesDiscardLabel: 'Discard',
      builder: (sheetCtx) => _RouteOwnedDisposables(
        disposables: [titleCtrl, amountCtrl, intervalCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) {
            final metrics = ctx.daywellMetrics;
            final accounts = eligibleFor(ruleType);
            if (accountId == null || !accounts.any((a) => a.id == accountId)) {
              accountId = accounts.isNotEmpty ? accounts.first.id : null;
            }
            if (ruleType == RecurringRuleType.transfer &&
                (destAccountId == null ||
                    destAccountId == accountId ||
                    !accounts.any((a) => a.id == destAccountId))) {
              destAccountId = accounts.length > 1
                  ? accounts
                      .firstWhere(
                        (a) => a.id != accountId,
                        orElse: () => accounts.first,
                      )
                      .id
                  : null;
            }
            final catType =
                ruleType == RecurringRuleType.income ? 'income' : 'expense';
            final catItems =
                FinanceUiFormatters.buildCategoryDropdownItemsWithPreserved(
              state.categories,
              type: catType,
              preserveCategoryId: existing?.categoryId,
            );
            categoryId = FinanceUiFormatters.resolveCategorySelectionValue(
                  categoryId,
                  state.categories,
                  type: catType,
                  preserveUnmatchedHistorical: existing != null,
                ) ??
                (catItems.isNotEmpty ? catItems.first.value : null);

            Future<void> submitRule(BuildContext popContext) async {
              final title = titleCtrl.text.trim();
              final cents =
                  FinanceUiFormatters.parseEtbToCents(amountCtrl.text);
              final interval = int.tryParse(intervalCtrl.text.trim()) ?? 1;
              if (title.isEmpty) {
                setModalState(() => error = 'Enter a title.');
                return;
              }
              if (cents == null || cents <= 0) {
                setModalState(() => error = 'Enter amount > 0.');
                return;
              }
              if (accountId == null) {
                setModalState(
                  () => error = 'Select an active ETB account.',
                );
                return;
              }
              if (ruleType == RecurringRuleType.transfer &&
                  (destAccountId == null || destAccountId == accountId)) {
                setModalState(
                  () => error =
                      'Select two distinct active ETB accounts for transfer.',
                );
                return;
              }
              await widget.controller.upsertRecurringRule(
                RecurringRuleModel(
                  id: existing?.id ?? 'rec-${_uuid.v4()}',
                  title: title,
                  ruleType: ruleType,
                  amountCents: cents,
                  frequency: frequency,
                  interval: interval < 1 ? 1 : interval,
                  startDate: startDate,
                  nextOccurrenceDate:
                      existing?.nextOccurrenceDate ?? startDate,
                  accountId: accountId,
                  destinationAccountId: ruleType == RecurringRuleType.transfer
                      ? destAccountId
                      : null,
                  categoryId: categoryId,
                  isActive: existing?.isActive ?? true,
                  autoPost: ruleType == RecurringRuleType.commitment
                      ? false
                      : autoPost,
                ),
              );
              final err = widget.controller.state.errorMessage;
              if (err != null) {
                setModalState(() => error = err);
                return;
              }
              didSave = true;
              if (popContext.mounted) Navigator.of(popContext).pop();
            }

            submitFromGuard = submitRule;

            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                metrics.screenMarginHorizontal,
                metrics.spacingSm,
                metrics.screenMarginHorizontal,
                metrics.spacingLg,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildSheetHeader(
                    ctx,
                    title:
                        existing == null ? 'New Recurring Rule' : 'Edit Rule',
                    onClose: () => Navigator.of(sheetCtx).maybePop(),
                  ),
                  if (error != null) ...[
                    SizedBox(height: metrics.spacingSm),
                    DaywellStatusBanner.finance(
                      message: error!,
                      tone: DaywellStatusTone.error,
                    ),
                  ],
                  SizedBox(height: metrics.spacingCompact),
                  DaywellGroupedSection(
                    showSeparators: true,
                    separatorIndent: metrics.spacingMd,
                    cardPadding: EdgeInsets.zero,
                    children: [
                      DaywellTextField.finance(
                        controller: titleCtrl,
                        style: DaywellFinanceTextFieldStyle.borderless,
                        label: 'Rule Title',
                        hintText: 'e.g. Monthly Rent or Salary',
                        isRequired: true,
                      ),
                      DaywellDropdownField<RecurringRuleType>.finance(
                        label: 'Rule Type',
                        value: ruleType,
                        items: const [
                          DropdownMenuItem(
                            value: RecurringRuleType.expense,
                            child: Text('Expense'),
                          ),
                          DropdownMenuItem(
                            value: RecurringRuleType.income,
                            child: Text('Income'),
                          ),
                          DropdownMenuItem(
                            value: RecurringRuleType.transfer,
                            child: Text('Transfer'),
                          ),
                          DropdownMenuItem(
                            value: RecurringRuleType.commitment,
                            child: Text('Upcoming Bill / Commitment'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) setModalState(() => ruleType = v);
                        },
                      ),
                      DaywellTextField.finance(
                        controller: amountCtrl,
                        style: DaywellFinanceTextFieldStyle.borderless,
                        label: 'Amount (ETB)',
                        isRequired: true,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                      DaywellDropdownField<RecurrenceFrequency>.finance(
                        label: 'Frequency',
                        value: frequency,
                        items: const [
                          DropdownMenuItem(
                            value: RecurrenceFrequency.weekly,
                            child: Text('Weekly'),
                          ),
                          DropdownMenuItem(
                            value: RecurrenceFrequency.biweekly,
                            child: Text('Every 2 Weeks'),
                          ),
                          DropdownMenuItem(
                            value: RecurrenceFrequency.monthly,
                            child: Text('Monthly'),
                          ),
                          DropdownMenuItem(
                            value: RecurrenceFrequency.quarterly,
                            child: Text('Quarterly'),
                          ),
                          DropdownMenuItem(
                            value: RecurrenceFrequency.yearly,
                            child: Text('Yearly'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) setModalState(() => frequency = v);
                        },
                      ),
                      DaywellTextField.finance(
                        controller: intervalCtrl,
                        style: DaywellFinanceTextFieldStyle.borderless,
                        label: 'Repeat Every N Cycles',
                        keyboardType: TextInputType.number,
                      ),
                      if (accounts.isNotEmpty)
                        DaywellDropdownField<String>.finance(
                          label: ruleType == RecurringRuleType.income
                              ? 'Deposit Account'
                              : 'Account',
                          value: accounts.any((a) => a.id == accountId)
                              ? accountId
                              : accounts.first.id,
                          items: [
                            for (final a in accounts)
                              DropdownMenuItem(
                                value: a.id,
                                child: Text(a.name),
                              ),
                          ],
                          onChanged: (v) => setModalState(() => accountId = v),
                        ),
                      if (ruleType == RecurringRuleType.transfer &&
                          accounts.length > 1)
                        DaywellDropdownField<String>.finance(
                          label: 'Destination Account',
                          value: accounts.any((a) => a.id == destAccountId)
                              ? destAccountId
                              : accounts.last.id,
                          items: [
                            for (final a in accounts)
                              DropdownMenuItem(
                                value: a.id,
                                child: Text(a.name),
                              ),
                          ],
                          onChanged: (v) =>
                              setModalState(() => destAccountId = v),
                        ),
                      if (ruleType != RecurringRuleType.transfer &&
                          catItems.isNotEmpty)
                        DaywellDropdownField<String>.finance(
                          label: 'Category',
                          value: categoryId,
                          items: catItems,
                          onChanged: (v) => setModalState(() => categoryId = v),
                        ),
                      DaywellSwitchTile.finance(
                        title: 'Auto-Post Directly to Ledger',
                        subtitle:
                            'When off, generates an unpaid Commitment bill instead',
                        value: autoPost,
                        onChanged: (v) => setModalState(() => autoPost = v),
                      ),
                      DaywellDatePickerField.finance(
                        label: 'Start Date',
                        value: startDate,
                        showDualCalendar: true,
                        useAmharic: false,
                        onTap: () async {
                          final picked =
                              await FinanceUiFormatters.pickCalendarDate(
                            ctx,
                            initialDate: startDate,
                          );
                          if (picked != null) {
                            setModalState(() => startDate = picked);
                          }
                        },
                      ),
                    ],
                  ),
                  SizedBox(height: metrics.spacingMd),
                  DaywellButton.finance(
                    label: 'Save Recurring Rule',
                    variant: DaywellFinanceButtonVariant.filled,
                    size: DaywellFinanceButtonSize.large,
                    fullWidth: true,
                    onPressed: () => submitRule(sheetCtx),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _openSavingsGoalEditorSheet(
    BuildContext context, {
    SavingsGoalModel? existing,
  }) async {
    final state = widget.controller.state;
    final vaults = state.vaultAssetAccounts;
    final initialTitle = existing?.title ?? '';
    final initialTargetText = existing != null
        ? FinanceUiFormatters.formatCentsAsInput(existing.targetCents)
        : '';
    final initialLinkedAccountId = existing?.linkedAccountId;
    final initialTargetDate = existing?.targetDate;

    final titleCtrl = TextEditingController(text: initialTitle);
    final targetCtrl = TextEditingController(text: initialTargetText);
    String? linkedAccountId = initialLinkedAccountId;
    var targetDate = initialTargetDate;
    String? error;
    var didSave = false;
    Future<void> Function(BuildContext)? submitFromGuard;

    bool hasUnsaved() {
      if (didSave) return false;
      return titleCtrl.text.trim() != initialTitle.trim() ||
          targetCtrl.text.trim() != initialTargetText.trim() ||
          linkedAccountId != initialLinkedAccountId ||
          targetDate != initialTargetDate;
    }

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.fit,
      handleKeyboardInsets: true,
      hasUnsavedChanges: hasUnsaved,
      onSaveUnsavedChanges: (sheetCtx) async {
        await submitFromGuard?.call(sheetCtx);
      },
      unsavedChangesTitle:
          existing == null ? 'Discard Goal?' : 'Discard Goal Changes?',
      unsavedChangesMessage: 'Save this savings goal or discard your changes?',
      unsavedChangesSaveLabel: 'Save Goal',
      unsavedChangesDiscardLabel: 'Discard',
      builder: (sheetCtx) => _RouteOwnedDisposables(
        disposables: [titleCtrl, targetCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) {
            final metrics = ctx.daywellMetrics;

            Future<void> submitGoal(BuildContext popContext) async {
              final title = titleCtrl.text.trim();
              final target =
                  FinanceUiFormatters.parseEtbToCents(targetCtrl.text);
              if (title.isEmpty) {
                setModalState(() => error = 'Enter a goal title.');
                return;
              }
              if (target == null || target <= 0) {
                setModalState(() => error = 'Enter target > 0.');
                return;
              }
              final model = SavingsGoalModel(
                id: existing?.id ?? 'sav-${_uuid.v4()}',
                title: title,
                targetCents: target,
                currentAllocatedCents: existing?.currentAllocatedCents ?? 0,
                targetDate: targetDate,
                linkedAccountId: linkedAccountId,
              );
              if (existing == null) {
                await widget.controller.addSavingsGoal(model);
              } else {
                await widget.controller.updateSavingsGoal(model);
              }
              final err = widget.controller.state.errorMessage;
              if (err != null) {
                setModalState(() => error = err);
                return;
              }
              didSave = true;
              if (popContext.mounted) Navigator.of(popContext).pop();
            }

            submitFromGuard = submitGoal;

            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                metrics.screenMarginHorizontal,
                metrics.spacingSm,
                metrics.screenMarginHorizontal,
                metrics.spacingLg,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildSheetHeader(
                    ctx,
                    title: existing == null
                        ? 'New Savings Goal'
                        : 'Edit Savings Goal',
                    onClose: () => Navigator.of(sheetCtx).maybePop(),
                  ),
                  if (error != null) ...[
                    SizedBox(height: metrics.spacingSm),
                    DaywellStatusBanner.finance(
                      message: error!,
                      tone: DaywellStatusTone.error,
                    ),
                  ],
                  SizedBox(height: metrics.spacingCompact),
                  DaywellGroupedSection(
                    showSeparators: true,
                    separatorIndent: metrics.spacingMd,
                    cardPadding: EdgeInsets.zero,
                    children: [
                      DaywellTextField.finance(
                        controller: titleCtrl,
                        style: DaywellFinanceTextFieldStyle.borderless,
                        label: 'Goal Name',
                        hintText: 'e.g. Emergency Fund',
                        isRequired: true,
                      ),
                      DaywellTextField.finance(
                        controller: targetCtrl,
                        style: DaywellFinanceTextFieldStyle.borderless,
                        label: 'Target Amount (ETB)',
                        isRequired: true,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                      DaywellDropdownField<String?>.finance(
                        label: 'Backing Mode',
                        value: vaults.any((v) => v.id == linkedAccountId)
                            ? linkedAccountId
                            : null,
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text(
                              'Virtual Reserve (Earmarked from Liquid Cash)',
                            ),
                          ),
                          for (final v in vaults)
                            DropdownMenuItem<String?>(
                              value: v.id,
                              child: Text('Vault Account: ${v.name}'),
                            ),
                        ],
                        onChanged: (v) =>
                            setModalState(() => linkedAccountId = v),
                      ),
                      DaywellDatePickerField.finance(
                        label: 'Target Date',
                        hintText: 'Optional',
                        value: targetDate,
                        showDualCalendar: true,
                        useAmharic: false,
                        allowClear: targetDate != null,
                        onCleared: () =>
                            setModalState(() => targetDate = null),
                        onTap: () async {
                          final picked =
                              await FinanceUiFormatters.pickCalendarDate(
                            ctx,
                            initialDate:
                                targetDate ?? CalendarDate.today().addDays(90),
                          );
                          if (picked != null) {
                            setModalState(() => targetDate = picked);
                          }
                        },
                      ),
                    ],
                  ),
                  SizedBox(height: metrics.spacingMd),
                  DaywellButton.finance(
                    label: 'Save Goal',
                    variant: DaywellFinanceButtonVariant.filled,
                    size: DaywellFinanceButtonSize.large,
                    fullWidth: true,
                    onPressed: () => submitGoal(sheetCtx),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _openFundSavingsGoalSheet(
    BuildContext context,
    SavingsGoalModel goal,
  ) async {
    final state = widget.controller.state;
    final liquid = state.liquidAssetAccounts;
    final amountCtrl = TextEditingController();
    var isWithdraw = false;
    String? sourceAccountId = liquid.isNotEmpty ? liquid.first.id : null;
    String? error;
    var didSave = false;
    Future<void> Function(BuildContext)? submitFromGuard;

    bool hasUnsaved() {
      if (didSave) return false;
      return amountCtrl.text.trim().isNotEmpty;
    }

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.fit,
      handleKeyboardInsets: true,
      hasUnsavedChanges: hasUnsaved,
      onSaveUnsavedChanges: (sheetCtx) async {
        await submitFromGuard?.call(sheetCtx);
      },
      unsavedChangesTitle: 'Discard Adjustment?',
      unsavedChangesMessage: 'Apply this savings adjustment or discard it?',
      unsavedChangesSaveLabel: 'Apply',
      unsavedChangesDiscardLabel: 'Discard',
      builder: (sheetCtx) => _RouteOwnedDisposables(
        disposables: [amountCtrl],
        child: StatefulBuilder(
          builder: (ctx, setModalState) {
            final metrics = ctx.daywellMetrics;

            Future<void> submitAdjustment(BuildContext popContext) async {
              final cents =
                  FinanceUiFormatters.parseEtbToCents(amountCtrl.text);
              if (cents == null || cents <= 0) {
                setModalState(() => error = 'Enter amount > 0.');
                return;
              }
              if (goal.isVaultLinked && sourceAccountId == null) {
                setModalState(() => error = 'Select a liquid account.');
                return;
              }
              await widget.controller.fundSavingsGoal(
                goalId: goal.id,
                deltaCents: isWithdraw ? -cents : cents,
                sourceAccountId: sourceAccountId,
              );
              final err = widget.controller.state.errorMessage;
              if (err != null) {
                setModalState(() => error = err);
                return;
              }
              didSave = true;
              if (popContext.mounted) Navigator.of(popContext).pop();
            }

            submitFromGuard = submitAdjustment;

            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                metrics.screenMarginHorizontal,
                metrics.spacingSm,
                metrics.screenMarginHorizontal,
                metrics.spacingLg,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildSheetHeader(
                    ctx,
                    title: goal.isVaultLinked
                        ? 'Transfer Vault: ${goal.title}'
                        : 'Adjust Reserve: ${goal.title}',
                    onClose: () => Navigator.of(sheetCtx).maybePop(),
                  ),
                  if (error != null) ...[
                    SizedBox(height: metrics.spacingSm),
                    DaywellStatusBanner.finance(
                      message: error!,
                      tone: DaywellStatusTone.error,
                    ),
                  ],
                  SizedBox(height: metrics.spacingCompact),
                  DaywellSegmentedControl<bool>.finance(
                    semanticLabel: 'Savings adjustment direction',
                    options: const [
                      DaywellSegmentOption<bool>(
                        value: false,
                        label: 'Fund / Deposit',
                      ),
                      DaywellSegmentOption<bool>(
                        value: true,
                        label: 'Withdraw / Release',
                      ),
                    ],
                    selectedValue: isWithdraw,
                    onChanged: (v) => setModalState(() => isWithdraw = v),
                  ),
                  SizedBox(height: metrics.spacingCompact),
                  if (goal.isVaultLinked && liquid.isEmpty) ...[
                    const DaywellStatusBanner.finance(
                      message:
                          'No liquid account available for vault transfer.',
                      tone: DaywellStatusTone.warning,
                    ),
                    SizedBox(height: metrics.spacingCompact),
                  ],
                  DaywellGroupedSection(
                    showSeparators: true,
                    separatorIndent: metrics.spacingMd,
                    cardPadding: EdgeInsets.zero,
                    children: [
                      if (goal.isVaultLinked && liquid.isNotEmpty)
                        DaywellDropdownField<String>.finance(
                          label: isWithdraw
                              ? 'Destination Liquid Account'
                              : 'Source Liquid Account',
                          value: sourceAccountId ?? liquid.first.id,
                          items: [
                            for (final a in liquid)
                              DropdownMenuItem(
                                value: a.id,
                                child: Text(a.name),
                              ),
                          ],
                          onChanged: (v) =>
                              setModalState(() => sourceAccountId = v),
                        ),
                      DaywellTextField.finance(
                        controller: amountCtrl,
                        style: DaywellFinanceTextFieldStyle.borderless,
                        label: 'Amount (ETB)',
                        isRequired: true,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: metrics.spacingMd),
                  DaywellButton.finance(
                    label: isWithdraw ? 'Withdraw' : 'Fund Goal',
                    variant: DaywellFinanceButtonVariant.filled,
                    size: DaywellFinanceButtonSize.large,
                    fullWidth: true,
                    onPressed: () => submitAdjustment(sheetCtx),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Owns modal [ChangeNotifier] controllers for the full mounted lifetime of a
/// bottom-sheet route, disposing each exactly once in [State.dispose] after the
/// route's exit transition finishes and descendant fields unmount.
class _RouteOwnedDisposables extends StatefulWidget {
  final List<ChangeNotifier> disposables;
  final Widget child;

  const _RouteOwnedDisposables({
    required this.disposables,
    required this.child,
  });

  @override
  State<_RouteOwnedDisposables> createState() => _RouteOwnedDisposablesState();
}

class _RouteOwnedDisposablesState extends State<_RouteOwnedDisposables> {
  @override
  void dispose() {
    for (final item in widget.disposables) {
      item.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
