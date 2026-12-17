import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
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

/// Stages 4.10 & 4.13 Plan Tab: Monthly Category Budgets, Commitments & Bills,
/// Recurring Rules, and Savings Goals (Vault vs Virtual Reserve).
class FinancePlanTab extends StatefulWidget {
  static const String defaultSection = 'all';
  static const Set<String> supportedSections = <String>{
    'all',
    'budgets',
    'commitments',
    'recurring',
    'savings',
  };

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
    final state = widget.controller.state;
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
      children: [
        // Planning Horizon Control
        DaywellCard(
          borderColor: semantic.divider,
          padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
          child: Wrap(
            spacing: SharedDesignTokens.spacingSm,
            runSpacing: SharedDesignTokens.spacingXs,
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
                          style: textTheme.labelMedium?.copyWith(
                            color: semantic.textSecondary,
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
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: SharedDesignTokens.spacingXs,
                children: [
                  DaywellButton(
                    label: 'Set Date',
                    variant: DaywellButtonVariant.outlined,
                    size: DaywellButtonSize.compact,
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
                    DaywellButton(
                      label: 'Reset',
                      variant: DaywellButtonVariant.text,
                      size: DaywellButtonSize.compact,
                      onPressed: () =>
                          widget.controller.setPlanningPeriodEnd(null),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: SharedDesignTokens.spacingCompact),

        // Sub-section filter chips
        Wrap(
          spacing: SharedDesignTokens.spacingSm,
          runSpacing: SharedDesignTokens.spacingSm,
          children: [
            _filterChip('all', 'All'),
            _filterChip('budgets', 'Budgets'),
            _filterChip('commitments', 'Bills'),
            _filterChip('recurring', 'Recurring'),
            _filterChip('savings', 'Savings'),
          ],
        ),
        const SizedBox(height: SharedDesignTokens.spacingMd),

        if (_sectionFilter == 'all' || _sectionFilter == 'budgets') ...[
          _buildBudgetsSection(context),
          const SizedBox(height: SharedDesignTokens.spacingLg),
        ],
        if (_sectionFilter == 'all' || _sectionFilter == 'commitments') ...[
          _buildCommitmentsSection(context),
          const SizedBox(height: SharedDesignTokens.spacingLg),
        ],
        if (_sectionFilter == 'all' || _sectionFilter == 'recurring') ...[
          _buildRecurringSection(context),
          const SizedBox(height: SharedDesignTokens.spacingLg),
        ],
        if (_sectionFilter == 'all' || _sectionFilter == 'savings') ...[
          _buildSavingsSection(context),
          const SizedBox(height: SharedDesignTokens.spacingLg),
        ],
      ],
    );
  }

  Widget _filterChip(String id, String label) {
    return ChoiceChip(
      label: Text(label),
      selected: _sectionFilter == id,
      onSelected: (_) => setState(() => _sectionFilter = id),
    );
  }

  // ==================== 1. BUDGETS SECTION ====================

  Widget _buildBudgetsSection(BuildContext context) {
    final state = widget.controller.state;
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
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
        DaywellSectionHeader(
          title: 'Monthly Category Budgets',
          count: monthBudgets.length,
          actionLabel: '+ Add Budget',
          onActionPressed: () => _openBudgetEditorSheet(context),
        ),
        const SizedBox(height: SharedDesignTokens.spacingSm),
        Wrap(
          spacing: SharedDesignTokens.spacingSm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            DaywellIconButton(
              icon: Icons.chevron_left,
              tooltip: 'Previous month',
              onPressed: () => _shiftBudgetMonth(-1),
            ),
            Text(
              monthIso,
              style:
                  textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
            ),
            DaywellIconButton(
              icon: Icons.chevron_right,
              tooltip: 'Next month',
              onPressed: () => _shiftBudgetMonth(1),
            ),
          ],
        ),
        const SizedBox(height: SharedDesignTokens.spacingSm),
        if (monthBudgets.isEmpty)
          DaywellEmptyState(
            icon: Icons.pie_chart_outline,
            message: 'No budgets set for $monthIso',
            subtitle:
                'Set monthly spending caps by category to monitor burn rate.',
            actionLabel: 'Set Category Budget',
            onActionPressed: () => _openBudgetEditorSheet(context),
          )
        else
          for (final budget in monthBudgets) ...[
            Builder(
              builder: (ctx) {
                final spent = DoubleEntryEngine.getCanonicalBudgetSpentCents(
                  spendReport,
                  budget.categoryId,
                  state.categories,
                );
                final limit = budget.limitCents <= 0 ? 1 : budget.limitCents;
                final ratio = spent / limit;
                final tone = ratio > 1.0
                    ? DaywellStatusTone.warning
                    : (ratio >= 0.8
                        ? DaywellStatusTone.info
                        : DaywellStatusTone.success);
                final catLabel = FinanceUiFormatters.formatCategoryBreadcrumb(
                  budget.categoryId,
                  categoryById,
                );
                return DaywellCard(
                  borderColor: semantic.divider,
                  padding:
                      const EdgeInsets.all(SharedDesignTokens.spacingCompact),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              catLabel,
                              style: textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          if (budget.rolloverEnabled)
                            const Padding(
                              padding: EdgeInsets.only(right: 4),
                              child: DaywellStatusBadge(
                                label: 'Rollover',
                                tone: DaywellStatusTone.info,
                                showIcon: false,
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
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      DaywellProgressBar(
                        value: ratio.clamp(0.0, 1.0),
                        tone: tone,
                        label: '${(ratio * 100).round()}% used',
                        valueText:
                            '${FinanceUiFormatters.formatEtbCents(spent)} / ${FinanceUiFormatters.formatEtbCents(budget.limitCents)}',
                      ),
                      if (spent > budget.limitCents)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '${FinanceUiFormatters.formatEtbCents(spent - budget.limitCents)} over limit',
                            style: textTheme.labelSmall?.copyWith(
                              color: semantic.warning,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
      ],
    );
  }

  // ==================== 2. COMMITMENTS & BILLS ====================

  Widget _buildCommitmentsSection(BuildContext context) {
    final state = widget.controller.state;
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final today = CalendarDate.today();
    final sorted = List<CommitmentModel>.from(state.commitments)
      ..sort((a, b) {
        if (a.isPaid != b.isPaid) return a.isPaid ? 1 : -1;
        return a.dueDate.jdn.compareTo(b.dueDate.jdn);
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellSectionHeader(
          title: 'Commitments & Upcoming Bills',
          count: state.pendingCommitments.length,
          actionLabel: '+ Add Bill',
          onActionPressed: () => _openCommitmentEditorSheet(context),
        ),
        const SizedBox(height: SharedDesignTokens.spacingCompact),
        if (sorted.isEmpty)
          DaywellEmptyState(
            icon: Icons.event_note_outlined,
            message: 'No financial commitments',
            subtitle:
                'Track upcoming rent, utilities, and scheduled debt installments.',
            actionLabel: 'Add Commitment',
            onActionPressed: () => _openCommitmentEditorSheet(context),
          )
        else
          for (final item in sorted) ...[
            Builder(
              builder: (ctx) {
                final cmRes = state.resolveCommitmentCurrency(item);
                final etbAccounts = state.activeEtbUserAccounts;
                final isOverdue = !item.isPaid && item.dueDate.jdn < today.jdn;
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
                final dueMeta = <String>[
                  'Due: ${SharedDateFormatter.formatDual(item.dueDate, useAmharic: false)}',
                  if (item.linkedDebtId != null) 'Debt linked',
                  if (cmRes.isExpectedIncome) 'Expected income',
                ].join(' · ');

                return DaywellCard(
                  borderColor: semantic.divider,
                  padding:
                      const EdgeInsets.all(SharedDesignTokens.spacingCompact),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.title,
                              style: textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                                decoration: item.isPaid
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                          ),
                          const SizedBox(width: SharedDesignTokens.spacingSm),
                          FinanceAmountText(
                            text: amountLabel,
                            color: item.isPaid
                                ? semantic.textMuted
                                : (cmRes.needsReview
                                    ? semantic.warning
                                    : semantic.textPrimary),
                            strikethrough: item.isPaid,
                          ),
                        ],
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingXs),
                      Wrap(
                        spacing: SharedDesignTokens.spacingSm,
                        runSpacing: SharedDesignTokens.spacingXs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            dueMeta,
                            style: textTheme.bodySmall?.copyWith(
                              color: semantic.textSecondary,
                            ),
                          ),
                          DaywellStatusBadge(
                            label: item.isPaid
                                ? 'Paid'
                                : (isOverdue ? 'Overdue' : 'Due'),
                            tone: tone,
                          ),
                          if (cmRes.isExcludedNonEtb)
                            DaywellStatusBadge(
                              label:
                                  'Legacy (${cmRes.currencyCode ?? 'Non-ETB'}) · Read-only',
                              tone: DaywellStatusTone.warning,
                              showIcon: false,
                            )
                          else if (cmRes.needsReview)
                            const DaywellStatusBadge(
                              label: 'Account Needed',
                              tone: DaywellStatusTone.warning,
                              showIcon: false,
                            ),
                        ],
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingXs),
                      Row(
                        children: [
                          if (canMarkPaid)
                            DaywellButton(
                              label:
                                  item.direction == CommitmentDirection.inflow
                                      ? 'Record Receipt'
                                      : 'Mark Paid',
                              leadingIcon: Icons.check_circle_outline,
                              variant: DaywellButtonVariant.secondary,
                              size: DaywellButtonSize.compact,
                              onPressed: () =>
                                  _openMarkCommitmentPaidSheet(context, item),
                            )
                          else if (canLinkAccount)
                            DaywellButton(
                              label: 'Link ETB Account',
                              leadingIcon: Icons.link,
                              variant: DaywellButtonVariant.secondary,
                              size: DaywellButtonSize.compact,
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
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
      ],
    );
  }

  // ==================== 3. RECURRING RULES ====================

  Widget _buildRecurringSection(BuildContext context) {
    final state = widget.controller.state;
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final accountById = {for (final a in state.accounts) a.id: a};
    final debtById = {for (final d in state.debts) d.id: d};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellSectionHeader(
          title: 'Recurring Rules & Schedules',
          count: state.activeRecurringRules.length,
          actionLabel: '+ Add Rule',
          onActionPressed: () => _openRecurringRuleSheet(context),
        ),
        const SizedBox(height: SharedDesignTokens.spacingSm),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: DaywellButton(
            label: 'Process Due Schedules',
            leadingIcon: Icons.play_arrow_outlined,
            variant: DaywellButtonVariant.outlined,
            size: DaywellButtonSize.compact,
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
        const SizedBox(height: SharedDesignTokens.spacingCompact),
        if (state.recurringRules.isEmpty)
          DaywellEmptyState(
            icon: Icons.repeat_outlined,
            message: 'No recurring schedules yet',
            subtitle:
                'Automate monthly salary, rent commitments, or recurring transfers.',
            actionLabel: 'Create Recurring Rule',
            onActionPressed: () => _openRecurringRuleSheet(context),
          )
        else
          for (final rule in state.recurringRules) ...[
            Builder(
              builder: (ctx) {
                final srcAcc =
                    rule.accountId != null ? accountById[rule.accountId] : null;
                final dstAcc = rule.destinationAccountId != null
                    ? accountById[rule.destinationAccountId]
                    : null;
                final linkedDebt = rule.linkedDebtId != null
                    ? debtById[rule.linkedDebtId]
                    : null;
                final bool ruleEligibleEtb;
                String? displayCurrency;
                bool isExcludedForeign = false;

                if (rule.linkedDebtId != null &&
                    rule.linkedDebtId!.isNotEmpty) {
                  ruleEligibleEtb =
                      linkedDebt != null && state.isDebtEligibleEtb(linkedDebt);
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
                      DoubleEntryEngine.isActiveVerifiedEtbAccount(srcAcc) &&
                      DoubleEntryEngine.isActiveVerifiedEtbAccount(dstAcc) &&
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
                    displayCurrency = DoubleEntryEngine.normalizeCurrencyCode(
                        srcAcc.currencyCode);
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
                    displayCurrency = DoubleEntryEngine.normalizeCurrencyCode(
                        srcAcc.currencyCode);
                    isExcludedForeign = true;
                  }
                }

                return DaywellCard(
                  borderColor: semantic.divider,
                  padding:
                      const EdgeInsets.all(SharedDesignTokens.spacingCompact),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              rule.title,
                              style: textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(width: SharedDesignTokens.spacingSm),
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
                                : null,
                          ),
                        ],
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingXs),
                      Wrap(
                        spacing: SharedDesignTokens.spacingSm,
                        runSpacing: SharedDesignTokens.spacingXs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${rule.ruleType.name} · ${rule.frequency.name} · ${rule.autoPost ? 'Auto-post' : 'Generates bill'} · Next: ${rule.nextOccurrenceDate.toIsoString()}',
                            style: textTheme.bodySmall?.copyWith(
                              color: semantic.textSecondary,
                            ),
                          ),
                          if (!rule.isActive)
                            const DaywellStatusBadge(
                              label: 'Paused',
                              tone: DaywellStatusTone.warning,
                              showIcon: false,
                            ),
                          if (!ruleEligibleEtb)
                            DaywellStatusBadge(
                              label: isExcludedForeign
                                  ? 'Legacy ($displayCurrency) · Read-only'
                                  : 'Legacy Account · Read-only',
                              tone: DaywellStatusTone.warning,
                              showIcon: false,
                            ),
                        ],
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingXs),
                      Row(
                        children: [
                          DaywellButton(
                            label: rule.isActive ? 'Pause' : 'Resume',
                            variant: DaywellButtonVariant.outlined,
                            size: DaywellButtonSize.compact,
                            onPressed: (!rule.isActive && !ruleEligibleEtb)
                                ? null
                                : () async {
                                    await widget.controller.upsertRecurringRule(
                                      rule.copyWith(isActive: !rule.isActive),
                                    );
                                    final err =
                                        widget.controller.state.errorMessage;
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
                                    message: 'Remove schedule "${rule.title}"?',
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
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
      ],
    );
  }

  // ==================== 4. SAVINGS GOALS ====================

  Widget _buildSavingsSection(BuildContext context) {
    final state = widget.controller.state;
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final accountById = {for (final a in state.accounts) a.id: a};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellSectionHeader(
          title: 'Savings Goals & Vaults',
          count: state.savingsGoals.length,
          actionLabel: '+ Add Goal',
          onActionPressed: () => _openSavingsGoalEditorSheet(context),
        ),
        const SizedBox(height: SharedDesignTokens.spacingCompact),
        if (state.savingsGoals.isEmpty)
          DaywellEmptyState(
            icon: Icons.savings_outlined,
            message: 'No savings goals yet',
            subtitle:
                'Link a goal to a Savings Vault account or reserve virtual cash from liquid accounts.',
            actionLabel: 'Create Savings Goal',
            onActionPressed: () => _openSavingsGoalEditorSheet(context),
          )
        else
          for (final goal in state.savingsGoals) ...[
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
                        : (vaultTier == CurrencyValidationTier.verifiedNonEtb
                            ? DoubleEntryEngine.normalizeCurrencyCode(
                                linkedAcc!.currencyCode,
                              )
                            : null));
                final allocatedDisplay = linkedAcc != null
                    ? state.getAccountBalanceCents(linkedAcc)
                    : goal.currentAllocatedCents;
                final ratio = (allocatedDisplay / target).clamp(0.0, 1.0);

                return DaywellCard(
                  borderColor: semantic.divider,
                  padding:
                      const EdgeInsets.all(SharedDesignTokens.spacingCompact),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: SharedDesignTokens.spacingSm,
                        runSpacing: SharedDesignTokens.spacingXs,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            goal.title,
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          DaywellStatusBadge(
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
                          ),
                          if (isVaultGoal && !isVaultEligibleEtb)
                            DaywellStatusBadge(
                              label: vaultTier ==
                                      CurrencyValidationTier.verifiedNonEtb
                                  ? 'Legacy ($goalCurrency) · Read-only'
                                  : 'Vault Unavailable · Read-only',
                              tone: DaywellStatusTone.warning,
                              showIcon: false,
                            ),
                        ],
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      DaywellProgressBar(
                        value: ratio,
                        label: '${(ratio * 100).round()}% saved',
                        valueText: (!isVaultGoal || isVaultEligibleEtb)
                            ? '${FinanceUiFormatters.formatEtbCents(allocatedDisplay)} / ${FinanceUiFormatters.formatEtbCents(goal.targetCents)}'
                            : '${FinanceUiFormatters.formatCurrencyCents(allocatedDisplay, currencyCode: goalCurrency)} / ${FinanceUiFormatters.formatCurrencyCents(goal.targetCents, currencyCode: goalCurrency)}',
                      ),
                      if (goal.targetDate != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'Target: ${SharedDateFormatter.formatDual(goal.targetDate!, useAmharic: false)}',
                            style: textTheme.labelSmall?.copyWith(
                              color: semantic.textSecondary,
                            ),
                          ),
                        ),
                      const SizedBox(height: SharedDesignTokens.spacingXs),
                      Row(
                        children: [
                          DaywellButton(
                            label: 'Fund / Withdraw',
                            leadingIcon: Icons.swap_vert,
                            variant: DaywellButtonVariant.secondary,
                            size: DaywellButtonSize.compact,
                            onPressed: isVaultEligibleEtb
                                ? () => _openFundSavingsGoalSheet(context, goal)
                                : null,
                          ),
                          const Spacer(),
                          FinanceOverflowMenuButton<_SavingsGoalMenuAction>(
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
            const SizedBox(height: SharedDesignTokens.spacingSm),
          ],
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
    var isPromptingDiscard = false;
    var lastDirty = false;
    void Function(VoidCallback)? updateModal;

    bool hasUnsaved() {
      if (didSave) return false;
      return limitCtrl.text.trim() != initialLimitText.trim() ||
          catId != initialCatId ||
          rollover != initialRollover;
    }

    limitCtrl.addListener(() {
      final dirty = hasUnsaved();
      if (dirty != lastDirty) {
        lastDirty = dirty;
        updateModal?.call(() {});
      }
    });

    Widget buildSheet(BuildContext sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          updateModal = setModalState;

          Future<void> submitBudget() async {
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
            if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
          }

          return PopScope<Object?>(
            canPop: !hasUnsaved(),
            onPopInvokedWithResult: (bool didPop, Object? _) async {
              if (didPop || isPromptingDiscard) return;
              isPromptingDiscard = true;
              try {
                final action = await showFinanceUnsavedChangesDialog(
                  ctx,
                  title: existing == null
                      ? 'Discard Budget?'
                      : 'Discard Budget Changes?',
                  message: 'Save this budget or discard your changes?',
                  saveLabel: 'Save Budget',
                  discardLabel: 'Discard',
                );
                if (!ctx.mounted) return;
                if (action == DaywellUnsavedChangesAction.save) {
                  await submitBudget();
                } else if (action == DaywellUnsavedChangesAction.discard) {
                  didSave = true;
                  if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                }
              } finally {
                isPromptingDiscard = false;
              }
            },
            child: Padding(
              padding: EdgeInsets.only(
                left: SharedDesignTokens.spacingMd,
                right: SharedDesignTokens.spacingMd,
                top: SharedDesignTokens.spacingMd,
                bottom: MediaQuery.viewInsetsOf(ctx).bottom +
                    SharedDesignTokens.spacingMd,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      existing == null
                          ? 'Set Budget ($_budgetMonthIso)'
                          : 'Edit Budget (${existing.monthIso})',
                      style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      DaywellStatusBanner(
                        message: error!,
                        tone: DaywellStatusTone.error,
                      ),
                    ],
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellDropdownField<String>(
                      label: 'Expense Category',
                      value: categoryItems.any((i) => i.value == catId)
                          ? catId
                          : (categoryItems.isNotEmpty
                              ? categoryItems.first.value
                              : null),
                      items: categoryItems,
                      onChanged: (v) => setModalState(() => catId = v),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellTextField(
                      controller: limitCtrl,
                      label: 'Monthly Limit (ETB)',
                      hintText: '5000.00',
                      isRequired: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                    DaywellSwitchTile(
                      title: 'Enable Rollover',
                      subtitle: 'Carry unused budget guidance forward',
                      value: rollover,
                      onChanged: (v) => setModalState(() => rollover = v),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingMd),
                    DaywellButton(
                      label: 'Save Budget',
                      fullWidth: true,
                      onPressed: submitBudget,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }

    await showFinanceModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => _RouteOwnedDisposables(
        disposables: [limitCtrl],
        child: buildSheet(sheetCtx),
      ),
    );
    updateModal = null;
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
    var isPromptingDiscard = false;
    var lastDirty = false;
    void Function(VoidCallback)? updateModal;

    bool hasUnsaved() {
      if (didSave) return false;
      return titleCtrl.text.trim() != initialTitle.trim() ||
          amountCtrl.text.trim() != initialAmountText.trim() ||
          dueDate != initialDueDate ||
          catId != initialCatId ||
          linkedAccountId != initialLinkedAccountId ||
          linkedDebtId != initialLinkedDebtId;
    }

    void syncDirty() {
      final dirty = hasUnsaved();
      if (dirty != lastDirty) {
        lastDirty = dirty;
        updateModal?.call(() {});
      }
    }

    titleCtrl.addListener(syncDirty);
    amountCtrl.addListener(syncDirty);

    Widget buildSheet(BuildContext sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          updateModal = setModalState;

          Future<void> submitCommitment() async {
            final title = titleCtrl.text.trim();
            final cents = FinanceUiFormatters.parseEtbToCents(amountCtrl.text);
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
                () => error = 'Link an active ETB account or ETB payable debt.',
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
            if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
          }

          return PopScope<Object?>(
            canPop: !hasUnsaved(),
            onPopInvokedWithResult: (bool didPop, Object? _) async {
              if (didPop || isPromptingDiscard) return;
              isPromptingDiscard = true;
              try {
                final action = await showFinanceUnsavedChangesDialog(
                  ctx,
                  title: existing == null
                      ? 'Discard Commitment?'
                      : 'Discard Commitment Changes?',
                  message: 'Save this commitment or discard your changes?',
                  saveLabel:
                      existing == null ? 'Add Commitment' : 'Save Changes',
                  discardLabel: 'Discard',
                );
                if (!ctx.mounted) return;
                if (action == DaywellUnsavedChangesAction.save) {
                  await submitCommitment();
                } else if (action == DaywellUnsavedChangesAction.discard) {
                  didSave = true;
                  if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                }
              } finally {
                isPromptingDiscard = false;
              }
            },
            child: Padding(
              padding: EdgeInsets.only(
                left: SharedDesignTokens.spacingMd,
                right: SharedDesignTokens.spacingMd,
                top: SharedDesignTokens.spacingMd,
                bottom: MediaQuery.viewInsetsOf(ctx).bottom +
                    SharedDesignTokens.spacingMd,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      existing == null
                          ? 'New Commitment / Bill'
                          : 'Edit Commitment',
                      style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      DaywellStatusBanner(
                        message: error!,
                        tone: DaywellStatusTone.error,
                      ),
                    ],
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellTextField(
                      controller: titleCtrl,
                      label: 'Title',
                      hintText: 'e.g. Apartment Rent',
                      isRequired: true,
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellTextField(
                      controller: amountCtrl,
                      label: 'Amount (ETB)',
                      isRequired: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellDropdownField<String>(
                      label: 'Category',
                      value: catItems.any((i) => i.value == catId)
                          ? catId
                          : (catItems.isNotEmpty ? catItems.first.value : null),
                      items: catItems,
                      onChanged: (v) => setModalState(() => catId = v),
                    ),
                    if (etbAccounts.isNotEmpty) ...[
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      DaywellDropdownField<String?>(
                        label: 'Linked ETB Account',
                        value: etbAccounts.any((a) => a.id == linkedAccountId)
                            ? linkedAccountId
                            : null,
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('None (Requires Debt or Account Link)'),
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
                    ],
                    if (activePayables.isNotEmpty) ...[
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      DaywellDropdownField<String?>(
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
                        onChanged: (v) => setModalState(() => linkedDebtId = v),
                      ),
                    ],
                    const SizedBox(height: SharedDesignTokens.spacingSm),
                    Wrap(
                      spacing: SharedDesignTokens.spacingSm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Due Date: ${SharedDateFormatter.formatDual(dueDate, useAmharic: false)}',
                        ),
                        DaywellButton(
                          label: 'Change',
                          variant: DaywellButtonVariant.text,
                          size: DaywellButtonSize.compact,
                          onPressed: () async {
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
                    const SizedBox(height: SharedDesignTokens.spacingMd),
                    DaywellButton(
                      label:
                          existing == null ? 'Add Commitment' : 'Save Changes',
                      fullWidth: true,
                      onPressed: submitCommitment,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }

    await showFinanceModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => _RouteOwnedDisposables(
        disposables: [titleCtrl, amountCtrl],
        child: buildSheet(sheetCtx),
      ),
    );
    updateModal = null;
  }

  Future<void> _promptLinkCommitmentAccount(
    BuildContext context,
    CommitmentModel item,
    List<AccountModel> etbAccounts,
  ) async {
    String? selectedAccountId =
        etbAccounts.isNotEmpty ? etbAccounts.first.id : null;
    String? error;
    await showFinanceDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Link ETB Account'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Assign an active ETB account to "${item.title}" to include it in ETB Safe Harbor.',
              ),
              if (error != null) ...[
                const SizedBox(height: SharedDesignTokens.spacingSm),
                DaywellStatusBanner(
                  message: error!,
                  tone: DaywellStatusTone.error,
                ),
              ],
              const SizedBox(height: SharedDesignTokens.spacingCompact),
              DaywellDropdownField<String>(
                label: 'ETB Account',
                value: selectedAccountId,
                items: [
                  for (final a in etbAccounts)
                    DropdownMenuItem(value: a.id, child: Text(a.name)),
                ],
                onChanged: (v) => setDialogState(() => selectedAccountId = v),
              ),
            ],
          ),
          actions: [
            DaywellButton(
              label: 'Cancel',
              variant: DaywellButtonVariant.text,
              size: DaywellButtonSize.compact,
              onPressed: () => Navigator.of(dialogCtx).pop(),
            ),
            DaywellButton(
              label: 'Link Account',
              size: DaywellButtonSize.compact,
              onPressed: () async {
                if (selectedAccountId == null) {
                  setDialogState(() => error = 'Select an active ETB account.');
                  return;
                }
                final ok = await widget.controller.linkCommitmentToAccount(
                  commitmentId: item.id,
                  accountId: selectedAccountId!,
                );
                if (!ok) {
                  setDialogState(
                    () => error = widget.controller.state.errorMessage ??
                        'Unable to link account.',
                  );
                  return;
                }
                if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
              },
            ),
          ],
        ),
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

    await showFinanceModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: SharedDesignTokens.spacingMd,
            right: SharedDesignTokens.spacingMd,
            top: SharedDesignTokens.spacingMd,
            bottom: MediaQuery.viewInsetsOf(ctx).bottom +
                SharedDesignTokens.spacingMd,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Pay "${item.title}"',
                  style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                if (error != null) ...[
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  DaywellStatusBanner(
                    message: error!,
                    tone: DaywellStatusTone.error,
                  ),
                ],
                const SizedBox(height: SharedDesignTokens.spacingXs),
                Text(
                  'Amount: ${FinanceUiFormatters.formatEtbCents(item.amountCents)}',
                ),
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                if (accounts.isEmpty)
                  const DaywellStatusBanner(
                    message:
                        'Add an active ETB account before paying a commitment.',
                    tone: DaywellStatusTone.warning,
                  )
                else ...[
                  DaywellDropdownField<String>(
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
                  if (item.linkedDebtId == null && catItems.isNotEmpty) ...[
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellDropdownField<String>(
                      label: item.direction == CommitmentDirection.inflow
                          ? 'Income Category'
                          : 'Expense Category',
                      value: catItems.any((i) => i.value == catId)
                          ? catId
                          : catItems.first.value,
                      items: catItems,
                      onChanged: (v) => setModalState(() => catId = v),
                    ),
                  ],
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  Wrap(
                    spacing: SharedDesignTokens.spacingSm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('Paid Date: ${paidDate.toIsoString()}'),
                      DaywellButton(
                        label: 'Pick Date',
                        variant: DaywellButtonVariant.text,
                        size: DaywellButtonSize.compact,
                        onPressed: () async {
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
                  const SizedBox(height: SharedDesignTokens.spacingMd),
                  DaywellButton(
                    label: item.direction == CommitmentDirection.inflow
                        ? 'Record Receipt & Settle'
                        : 'Post Payment & Mark Paid',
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
          ),
        ),
      ),
    );
  }

  Future<void> _openRecurringRuleSheet(
    BuildContext context, {
    RecurringRuleModel? existing,
  }) async {
    final state = widget.controller.state;
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final amountCtrl = TextEditingController(
      text: existing != null
          ? FinanceUiFormatters.formatCentsAsInput(existing.amountCents)
          : '',
    );
    final intervalCtrl = TextEditingController(
      text: (existing?.interval ?? 1).toString(),
    );
    var ruleType = existing?.ruleType ?? RecurringRuleType.expense;
    var frequency = existing?.frequency ?? RecurrenceFrequency.monthly;
    var startDate = existing?.startDate ?? CalendarDate.today();
    var autoPost = existing?.autoPost ?? false;

    List<AccountModel> eligibleFor(RecurringRuleType type) =>
        type == RecurringRuleType.transfer
            ? [
                ...state.activeEtbSpendableAccounts,
                ...state.activeEtbVaultAccounts,
              ]
            : state.activeEtbSpendableAccounts;

    final initialAccounts = eligibleFor(ruleType);
    String? accountId = existing?.accountId != null &&
            initialAccounts.any((a) => a.id == existing!.accountId)
        ? existing!.accountId
        : (initialAccounts.isNotEmpty ? initialAccounts.first.id : null);
    String? destAccountId = existing?.destinationAccountId != null &&
            initialAccounts.any((a) => a.id == existing!.destinationAccountId)
        ? existing!.destinationAccountId
        : (initialAccounts.length > 1 ? initialAccounts[1].id : null);
    String? categoryId = existing?.categoryId;
    String? error;

    Widget buildSheet(BuildContext sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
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

          return Padding(
            padding: EdgeInsets.only(
              left: SharedDesignTokens.spacingMd,
              right: SharedDesignTokens.spacingMd,
              top: SharedDesignTokens.spacingMd,
              bottom: MediaQuery.viewInsetsOf(ctx).bottom +
                  SharedDesignTokens.spacingMd,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    existing == null ? 'New Recurring Rule' : 'Edit Rule',
                    style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: SharedDesignTokens.spacingSm),
                    DaywellStatusBanner(
                      message: error!,
                      tone: DaywellStatusTone.error,
                    ),
                  ],
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                  DaywellTextField(
                    controller: titleCtrl,
                    label: 'Rule Title',
                    hintText: 'e.g. Monthly Rent or Salary',
                    isRequired: true,
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                  DaywellDropdownField<RecurringRuleType>(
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
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                  DaywellTextField(
                    controller: amountCtrl,
                    label: 'Amount (ETB)',
                    isRequired: true,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                  DaywellDropdownField<RecurrenceFrequency>(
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
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                  DaywellTextField(
                    controller: intervalCtrl,
                    label: 'Repeat Every N Cycles',
                    keyboardType: TextInputType.number,
                  ),
                  if (accounts.isNotEmpty) ...[
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellDropdownField<String>(
                      label: ruleType == RecurringRuleType.income
                          ? 'Deposit Account'
                          : 'Account',
                      value: accounts.any((a) => a.id == accountId)
                          ? accountId
                          : accounts.first.id,
                      items: [
                        for (final a in accounts)
                          DropdownMenuItem(value: a.id, child: Text(a.name)),
                      ],
                      onChanged: (v) => setModalState(() => accountId = v),
                    ),
                  ],
                  if (ruleType == RecurringRuleType.transfer &&
                      accounts.length > 1) ...[
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellDropdownField<String>(
                      label: 'Destination Account',
                      value: accounts.any((a) => a.id == destAccountId)
                          ? destAccountId
                          : accounts.last.id,
                      items: [
                        for (final a in accounts)
                          DropdownMenuItem(value: a.id, child: Text(a.name)),
                      ],
                      onChanged: (v) => setModalState(() => destAccountId = v),
                    ),
                  ],
                  if (ruleType != RecurringRuleType.transfer &&
                      catItems.isNotEmpty) ...[
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellDropdownField<String>(
                      label: 'Category',
                      value: categoryId,
                      items: catItems,
                      onChanged: (v) => setModalState(() => categoryId = v),
                    ),
                  ],
                  DaywellSwitchTile(
                    title: 'Auto-Post Directly to Ledger',
                    subtitle:
                        'When off, generates an unpaid Commitment bill instead',
                    value: autoPost,
                    onChanged: (v) => setModalState(() => autoPost = v),
                  ),
                  Wrap(
                    spacing: SharedDesignTokens.spacingSm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('Start Date: ${startDate.toIsoString()}'),
                      DaywellButton(
                        label: 'Change',
                        variant: DaywellButtonVariant.text,
                        size: DaywellButtonSize.compact,
                        onPressed: () async {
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
                  const SizedBox(height: SharedDesignTokens.spacingMd),
                  DaywellButton(
                    label: 'Save Recurring Rule',
                    fullWidth: true,
                    onPressed: () async {
                      final title = titleCtrl.text.trim();
                      final cents = FinanceUiFormatters.parseEtbToCents(
                        amountCtrl.text,
                      );
                      final interval =
                          int.tryParse(intervalCtrl.text.trim()) ?? 1;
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
                          (destAccountId == null ||
                              destAccountId == accountId)) {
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
                          destinationAccountId:
                              ruleType == RecurringRuleType.transfer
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
                      if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                    },
                  ),
                ],
              ),
            ),
          );
        },
      );
    }

    await showFinanceModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => _RouteOwnedDisposables(
        disposables: [titleCtrl, amountCtrl, intervalCtrl],
        child: buildSheet(sheetCtx),
      ),
    );
  }

  Future<void> _openSavingsGoalEditorSheet(
    BuildContext context, {
    SavingsGoalModel? existing,
  }) async {
    final state = widget.controller.state;
    final vaults = state.vaultAssetAccounts;
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final targetCtrl = TextEditingController(
      text: existing != null
          ? FinanceUiFormatters.formatCentsAsInput(existing.targetCents)
          : '',
    );
    String? linkedAccountId = existing?.linkedAccountId;
    var targetDate = existing?.targetDate;
    String? error;

    Widget buildSheet(BuildContext sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: SharedDesignTokens.spacingMd,
            right: SharedDesignTokens.spacingMd,
            top: SharedDesignTokens.spacingMd,
            bottom: MediaQuery.viewInsetsOf(ctx).bottom +
                SharedDesignTokens.spacingMd,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  existing == null ? 'New Savings Goal' : 'Edit Savings Goal',
                  style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                if (error != null) ...[
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  DaywellStatusBanner(
                    message: error!,
                    tone: DaywellStatusTone.error,
                  ),
                ],
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                DaywellTextField(
                  controller: titleCtrl,
                  label: 'Goal Name',
                  hintText: 'e.g. Emergency Fund',
                  isRequired: true,
                ),
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                DaywellTextField(
                  controller: targetCtrl,
                  label: 'Target Amount (ETB)',
                  isRequired: true,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                DaywellDropdownField<String?>(
                  label: 'Backing Mode',
                  value: vaults.any((v) => v.id == linkedAccountId)
                      ? linkedAccountId
                      : null,
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child:
                          Text('Virtual Reserve (Earmarked from Liquid Cash)'),
                    ),
                    for (final v in vaults)
                      DropdownMenuItem<String?>(
                        value: v.id,
                        child: Text('Vault Account: ${v.name}'),
                      ),
                  ],
                  onChanged: (v) => setModalState(() => linkedAccountId = v),
                ),
                const SizedBox(height: SharedDesignTokens.spacingSm),
                Wrap(
                  spacing: SharedDesignTokens.spacingSm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      targetDate == null
                          ? 'Target Date: Optional'
                          : 'Target: ${targetDate!.toIsoString()}',
                    ),
                    DaywellButton(
                      label: targetDate == null ? 'Set Date' : 'Change',
                      variant: DaywellButtonVariant.text,
                      size: DaywellButtonSize.compact,
                      onPressed: () async {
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
                const SizedBox(height: SharedDesignTokens.spacingMd),
                DaywellButton(
                  label: 'Save Goal',
                  fullWidth: true,
                  onPressed: () async {
                    final title = titleCtrl.text.trim();
                    final target = FinanceUiFormatters.parseEtbToCents(
                      targetCtrl.text,
                    );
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
                      currentAllocatedCents:
                          existing?.currentAllocatedCents ?? 0,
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
                    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                  },
                ),
              ],
            ),
          ),
        ),
      );
    }

    await showFinanceModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => _RouteOwnedDisposables(
        disposables: [titleCtrl, targetCtrl],
        child: buildSheet(sheetCtx),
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

    Widget buildSheet(BuildContext sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: SharedDesignTokens.spacingMd,
            right: SharedDesignTokens.spacingMd,
            top: SharedDesignTokens.spacingMd,
            bottom: MediaQuery.viewInsetsOf(ctx).bottom +
                SharedDesignTokens.spacingMd,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${goal.isVaultLinked ? 'Transfer Vault' : 'Adjust Reserve'}: ${goal.title}',
                  style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                if (error != null) ...[
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  DaywellStatusBanner(
                    message: error!,
                    tone: DaywellStatusTone.error,
                  ),
                ],
                const SizedBox(height: SharedDesignTokens.spacingSm),
                Wrap(
                  spacing: SharedDesignTokens.spacingSm,
                  children: [
                    ChoiceChip(
                      label: const Text('Fund / Deposit'),
                      selected: !isWithdraw,
                      onSelected: (_) =>
                          setModalState(() => isWithdraw = false),
                    ),
                    ChoiceChip(
                      label: const Text('Withdraw / Release'),
                      selected: isWithdraw,
                      onSelected: (_) => setModalState(() => isWithdraw = true),
                    ),
                  ],
                ),
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                if (goal.isVaultLinked) ...[
                  if (liquid.isEmpty)
                    const DaywellStatusBanner(
                      message:
                          'No liquid account available for vault transfer.',
                      tone: DaywellStatusTone.warning,
                    )
                  else
                    DaywellDropdownField<String>(
                      label: isWithdraw
                          ? 'Destination Liquid Account'
                          : 'Source Liquid Account',
                      value: sourceAccountId ?? liquid.first.id,
                      items: [
                        for (final a in liquid)
                          DropdownMenuItem(value: a.id, child: Text(a.name)),
                      ],
                      onChanged: (v) =>
                          setModalState(() => sourceAccountId = v),
                    ),
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                ],
                DaywellTextField(
                  controller: amountCtrl,
                  label: 'Amount (ETB)',
                  isRequired: true,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
                const SizedBox(height: SharedDesignTokens.spacingMd),
                DaywellButton(
                  label: isWithdraw ? 'Withdraw' : 'Fund Goal',
                  fullWidth: true,
                  onPressed: () async {
                    final cents = FinanceUiFormatters.parseEtbToCents(
                      amountCtrl.text,
                    );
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
                    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                  },
                ),
              ],
            ),
          ),
        ),
      );
    }

    await showFinanceModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => _RouteOwnedDisposables(
        disposables: [amountCtrl],
        child: buildSheet(sheetCtx),
      ),
    );
  }
}

/// Owns modal [ChangeNotifier] controllers for the full mounted lifetime of a
/// dialog or bottom-sheet route, disposing each exactly once in [State.dispose]
/// after the route's exit transition finishes and descendant fields unmount.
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
