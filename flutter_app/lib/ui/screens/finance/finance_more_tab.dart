import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../application/daily_rhythm/daily_rhythm_controller.dart';
import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/daily_rhythm/daily_rhythm_models.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_models.dart';
import '../../../domain/finance/finance_reconciliation.dart';
import '../../widgets/finance/finance_modal_theme.dart';
import '../../widgets/finance/finance_shared_widgets.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'finance_composer_sheet.dart';
import 'finance_formatters.dart';
import 'finance_plan_tab.dart';
import 'finance_sms_drafts_sheet.dart';

/// Destination display mode for [FinanceMoreTab] (Stage F9B).
enum FinanceMoreViewMode {
  /// Default combined Finance More view with all five sections.
  all,

  /// Standalone Balance Check & Reconciliation view, displayed immediately
  /// expanded without collapse controls or the other four More sections.
  balanceCheckOnly,

  /// Standalone Categories Manager view, displayed immediately expanded
  /// without collapse controls or the other four More sections.
  categoriesOnly,
}

/// Stage 4.8 Finance More Workspace: hosts Planning (Bills, Budgets, Goals &
/// People), SMS-vs-Recorded Balance Check & Reconciliation, Categories Manager,
/// and Advanced Ledger Tools / Onboarding Re-entry using Finance-scoped
/// grouped surfaces and iOS 15–18 visual hierarchy with Android-native behavior.
class FinanceMoreTab extends StatefulWidget {
  static const Key accountManagementKey = ValueKey<String>(
    'finance_more_tab_account_management',
  );

  static const Key resetDailyReviewKey = ValueKey<String>(
    'finance_more_tab_reset_daily_review',
  );

  final FinanceController controller;
  final DailyRhythmController? dailyRhythmController;
  final VoidCallback? onOpenAccounts;
  final VoidCallback? onOpenAccountManagement;
  final VoidCallback? onOpenReports;
  final VoidCallback? onOpenSmsDrafts;
  final VoidCallback? onOpenPlan;
  final FinanceMoreViewMode viewMode;

  const FinanceMoreTab({
    super.key,
    required this.controller,
    this.dailyRhythmController,
    this.onOpenAccounts,
    this.onOpenAccountManagement,
    this.onOpenReports,
    this.onOpenSmsDrafts,
    this.onOpenPlan,
    this.viewMode = FinanceMoreViewMode.all,
  });

  @override
  State<FinanceMoreTab> createState() => _FinanceMoreTabState();
}

class _FinanceMoreTabState extends State<FinanceMoreTab> {
  static const Uuid _uuid = Uuid();
  static const List<({String hex, String label})> _categoryPalette = [
    (hex: '#1B4D3E', label: 'Forest Green'),
    (hex: '#0D9488', label: 'Teal'),
    (hex: '#10B981', label: 'Emerald'),
    (hex: '#3B82F6', label: 'Blue'),
    (hex: '#F59E0B', label: 'Amber'),
    (hex: '#EF4444', label: 'Red'),
    (hex: '#8B5CF6', label: 'Violet'),
  ];

  String _categoryTabType = 'expense';
  bool _showReconciliation = false;
  bool _showCategories = false;

  @override
  Widget build(BuildContext context) {
    final content = ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => _buildContent(context),
    );
    if (DaywellFinanceTheme.isActive(context)) {
      return content;
    }
    return FinanceThemeScope(child: content);
  }

  Widget _buildContent(BuildContext context) {
    final state = widget.controller.state;
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;

    final isAllMode = widget.viewMode == FinanceMoreViewMode.all;
    final showBalanceCheck =
        isAllMode || widget.viewMode == FinanceMoreViewMode.balanceCheckOnly;
    final showCategories =
        isAllMode || widget.viewMode == FinanceMoreViewMode.categoriesOnly;
    final summaries = showBalanceCheck
        ? FinanceReconciliationHelper.buildAccountSummaries(
            accounts: state.accounts,
            entries: state.journalEntries,
            postings: state.postings,
            smsDrafts: state.smsDrafts,
          )
        : const <AccountReconciliationSummary>[];
    final discrepancies = showBalanceCheck
        ? summaries.where((s) => s.isDiscrepancy).toList(growable: false)
        : const <AccountReconciliationSummary>[];
    final activeGoals = isAllMode
        ? state.savingsGoals
            .where((g) => g.status == SavingsGoalStatus.active)
            .length
        : 0;
    final unpaidCommitments = isAllMode ? state.pendingCommitments.length : 0;
    final openDebts = isAllMode
        ? state.debts.where((d) => d.status == DebtStatus.active).length
        : 0;
    final audit = isAllMode ? state.debtControlAudit : null;

    final balanceCheckBadge = DaywellStatusBadge.finance(
      label: discrepancies.isEmpty
          ? 'All Matched'
          : '${discrepancies.length} Difference(s)',
      tone: discrepancies.isEmpty
          ? DaywellStatusTone.success
          : DaywellStatusTone.warning,
      showIcon: false,
      compact: true,
    );

    final balanceCheckHeader = Wrap(
      spacing: metrics.spacingXs,
      runSpacing: metrics.spacingXxs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Balance Check & Reconciliation',
            style: DaywellTypography.headline(
              color: semantic.labelPrimary,
            ).copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        balanceCheckBadge,
      ],
    );

    final balanceCheckBody = showBalanceCheck
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Imported SMS balances never modify your recorded ledger automatically.',
                style: DaywellTypography.footnote(
                  color: semantic.labelSecondary,
                ),
              ),
              SizedBox(height: metrics.spacingSm),
              if (summaries.isEmpty)
                const DaywellEmptyState.finance(
                  icon: DaywellIcons.balanceScale,
                  message: 'No accounts yet',
                  subtitle:
                      'Add an account to compare recorded balances with SMS alerts.',
                  compact: true,
                  grouped: true,
                )
              else
                DaywellGroupedSection(
                  backgroundColor: semantic.groupedBackground,
                  children: [
                    for (final s in summaries)
                      _buildReconciliationRow(context, s),
                  ],
                ),
              SizedBox(height: metrics.spacingCompact),
              Wrap(
                spacing: metrics.spacingSm,
                runSpacing: metrics.spacingXs,
                children: [
                  if (discrepancies.isNotEmpty ||
                      (widget.viewMode ==
                              FinanceMoreViewMode.balanceCheckOnly &&
                          state.pendingSmsDraftCount > 0))
                    DaywellButton.finance(
                      label: state.pendingSmsDraftCount > 0
                          ? 'Open SMS Inbox (${state.pendingSmsDraftCount})'
                          : 'Open SMS Inbox',
                      variant: state.pendingSmsDraftCount > 0
                          ? DaywellFinanceButtonVariant.tinted
                          : DaywellFinanceButtonVariant.gray,
                      size: DaywellFinanceButtonSize.small,
                      leadingIcon: DaywellIcons.sms,
                      onPressed: widget.onOpenSmsDrafts ??
                          () => FinanceSmsDraftsSheet.openReviewScreen(
                                context,
                                controller: widget.controller,
                                startInSingleDraftReview: false,
                              ),
                    ),
                  DaywellButton.finance(
                    label: 'Add Missing Transaction',
                    variant: DaywellFinanceButtonVariant.gray,
                    size: DaywellFinanceButtonSize.small,
                    leadingIcon: DaywellIcons.add,
                    onPressed: () => FinanceComposerSheet.show(
                      context,
                      controller: widget.controller,
                    ),
                  ),
                  if (widget.onOpenAccounts != null)
                    DaywellButton.finance(
                      label: 'Open Accounts',
                      variant: DaywellFinanceButtonVariant.plain,
                      size: DaywellFinanceButtonSize.small,
                      trailingIcon: DaywellIcons.chevronRight,
                      onPressed: widget.onOpenAccounts,
                    ),
                ],
              ),
            ],
          )
        : const SizedBox.shrink();

    final categoriesBody = showCategories
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildCategoryControls(context),
              SizedBox(height: metrics.spacingCompact),
              _buildCategoryHierarchyList(context),
            ],
          )
        : const SizedBox.shrink();

    final VoidCallback openSmsDrafts = widget.onOpenSmsDrafts ??
        () => FinanceSmsDraftsSheet.openReviewScreen(
              context,
              controller: widget.controller,
              startInSingleDraftReview: false,
            );

    final VoidCallback openPlan = widget.onOpenPlan ??
        () {
          pushFinanceRoute<void>(
            context: context,
            builder: (_) => Scaffold(
              appBar: AppBar(
                title: const Text('Planning & Budgets'),
              ),
              body: FinancePlanTab(
                controller: widget.controller,
              ),
            ),
          );
        };

    final String auditSummaryText = audit != null
        ? (audit.isTierABalanced
            ? 'Ledger diagnostics balanced · ${state.journalEntries.length} total entries'
            : 'Ledger diagnostic alert · check Reports audit card')
        : 'Ledger diagnostics, exports, and account onboarding setup';

    return ColoredBox(
      color: semantic.groupedBackground,
      child: ListView(
        key: ValueKey<FinanceMoreViewMode>(widget.viewMode),
        padding: EdgeInsets.fromLTRB(
          metrics.screenMarginHorizontal,
          metrics.spacingCompact,
          metrics.screenMarginHorizontal,
          metrics.spacingXl,
        ),
        children: [
          if (isAllMode) ...[
            _buildHighlightedActionCard(
              context,
              icon: DaywellIcons.analytics,
              title: 'Planning: Budgets, Bills & Goals',
              subtitle:
                  '${state.budgets.length} budget(s) · $unpaidCommitments bill(s) due · $activeGoals goal(s) · $openDebts loan/split(s)',
              useTabularSubtitle: true,
              actionLabel: 'Open Planning',
              actionVariant: DaywellFinanceButtonVariant.filled,
              onPressed: openPlan,
            ),
            SizedBox(height: metrics.spacingMd),
          ],
          if (showBalanceCheck) ...[
            if (isAllMode)
              FinanceCollapsibleCard(
                title: 'Balance Check & Reconciliation',
                leadingIcon: DaywellIcons.balanceScale,
                badge: balanceCheckBadge,
                isExpanded: _showReconciliation || discrepancies.isNotEmpty,
                onToggle: () => setState(
                  () => _showReconciliation = !_showReconciliation,
                ),
                child: balanceCheckBody,
              )
            else
              DaywellCard(
                color: semantic.groupedSecondaryBackground,
                borderColor: semantic.separator,
                borderWidth: hairline,
                borderRadius: metrics.groupedSectionRadius,
                elevation: metrics.elevationNone,
                padding: EdgeInsets.all(metrics.spacingCompact),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding:
                          EdgeInsets.symmetric(vertical: metrics.spacingXxs),
                      child: balanceCheckHeader,
                    ),
                    SizedBox(height: metrics.spacingXs),
                    Divider(
                      height: hairline,
                      thickness: hairline,
                      color: semantic.separator,
                    ),
                    SizedBox(height: metrics.spacingSm),
                    balanceCheckBody,
                  ],
                ),
              ),
          ],
          if (showCategories) ...[
            if (isAllMode) SizedBox(height: metrics.spacingMd),
            if (isAllMode)
              FinanceCollapsibleCard(
                title: 'Categories (${state.activeCategories.length})',
                leadingIcon: DaywellIcons.category,
                isExpanded: _showCategories,
                onToggle: () =>
                    setState(() => _showCategories = !_showCategories),
                child: categoriesBody,
              )
            else
              DaywellCard(
                color: semantic.groupedSecondaryBackground,
                borderColor: semantic.separator,
                borderWidth: hairline,
                borderRadius: metrics.groupedSectionRadius,
                elevation: metrics.elevationNone,
                padding: EdgeInsets.all(metrics.spacingCompact),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding:
                          EdgeInsets.symmetric(vertical: metrics.spacingXxs),
                      child: Semantics(
                        header: true,
                        child: Text(
                          'Categories (${state.activeCategories.length})',
                          style: DaywellTypography.headline(
                            color: semantic.labelPrimary,
                          ).copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    SizedBox(height: metrics.spacingXs),
                    Divider(
                      height: hairline,
                      thickness: hairline,
                      color: semantic.separator,
                    ),
                    SizedBox(height: metrics.spacingSm),
                    categoriesBody,
                  ],
                ),
              ),
          ],
          if (isAllMode) ...[
            SizedBox(height: metrics.spacingLg),
            DaywellGroupedSection(
              title: 'Advanced Tools & Setup',
              footerText: auditSummaryText,
              separatorIndent:
                  DaywellGroupedSection.leadingIconSeparatorIndent(context),
              children: [
                if (widget.onOpenAccountManagement != null)
                  DaywellListRow(
                    key: FinanceMoreTab.accountManagementKey,
                    leadingIcon: DaywellIcons.wallet,
                    title: 'Account Management',
                    subtitle:
                        'Add accounts, edit or adjust starting balances, and '
                        'check details',
                    showChevron: true,
                    onTap: widget.onOpenAccountManagement,
                  ),
                if (widget.onOpenReports != null)
                  DaywellListRow(
                    leadingIcon: DaywellIcons.analytics,
                    title: 'Reports, Audit & Exports',
                    subtitle: 'Statements, diagnostics, backup & CSV exports',
                    showChevron: true,
                    onTap: widget.onOpenReports,
                  ),
                DaywellListRow(
                  leadingIcon: DaywellIcons.sms,
                  title: 'SMS Inbox',
                  subtitle: state.pendingSmsDraftCount > 0
                      ? '${state.pendingSmsDraftCount} awaiting review'
                      : 'Bank & wallet alerts',
                  showChevron: true,
                  onTap: openSmsDrafts,
                ),
                DaywellListRow(
                  leadingIcon: DaywellIcons.reset,
                  title: 'Re-open Account Setup',
                  subtitle: 'Keep existing accounts and entries safe',
                  showChevron: true,
                  onTap: () => _confirmReopenSetup(context),
                ),
                if (widget.dailyRhythmController != null)
                  DaywellListRow(
                    key: FinanceMoreTab.resetDailyReviewKey,
                    leadingIcon: DaywellIcons.eventAvailable,
                    title: "Reset Today's Finance Review",
                    subtitle:
                        "Show today's daily review confirmation again after 20:00 without changing any entries",
                    showChevron: true,
                    onTap: () => _confirmResetTodayFinanceReview(context),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHighlightedActionCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    int? badgeCount,
    required String subtitle,
    bool useTabularSubtitle = false,
    required String actionLabel,
    required DaywellFinanceButtonVariant actionVariant,
    required VoidCallback onPressed,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    final subtitleBase = DaywellTypography.footnote(
      color: semantic.labelSecondary,
    );
    final subtitleStyle = useTabularSubtitle
        ? DaywellTypography.withTabularFigures(subtitleBase)
        : subtitleBase;

    final Widget textBlock = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(top: metrics.spacingXxs),
          child: ExcludeSemantics(
            child: Icon(
              icon,
              size: DaywellIconSize.md,
              color: semantic.tint,
            ),
          ),
        ),
        SizedBox(width: metrics.spacingCompact),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: metrics.spacingXs,
                runSpacing: metrics.spacingXxs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: DaywellTypography.subhead(
                        color: semantic.labelPrimary,
                      ).copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (badgeCount != null)
                    DaywellStatusBadge.finance(
                      label: '$badgeCount',
                      tone: DaywellStatusTone.info,
                      showIcon: false,
                      compact: true,
                    ),
                ],
              ),
              SizedBox(height: metrics.spacingXxs),
              Text(subtitle, style: subtitleStyle),
            ],
          ),
        ),
      ],
    );

    return DaywellCard(
      color: semantic.groupedSecondaryBackground,
      borderColor: semantic.separator,
      borderWidth: hairline,
      borderRadius: metrics.groupedSectionRadius,
      elevation: metrics.elevationNone,
      padding: EdgeInsets.all(metrics.spacingMd),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stackVertically =
              constraints.maxWidth < 340.0 || textScale > 1.3;
          final button = DaywellButton.finance(
            label: actionLabel,
            variant: actionVariant,
            size: DaywellFinanceButtonSize.small,
            fullWidth: stackVertically,
            onPressed: onPressed,
          );
          if (stackVertically) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                textBlock,
                SizedBox(height: metrics.spacingCompact),
                button,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: textBlock),
              SizedBox(width: metrics.spacingSm),
              button,
            ],
          );
        },
      ),
    );
  }

  Widget _buildReconciliationRow(
    BuildContext context,
    AccountReconciliationSummary s,
  ) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final summaryLine =
        'Recorded: ${FinanceUiFormatters.formatEtbCents(s.recordedBalanceCents)}'
        '${s.reportedBalanceCents != null ? ' · SMS (${s.latestProviderLabel ?? ''}): ${FinanceUiFormatters.formatEtbCents(s.reportedBalanceCents!)}' : ' · No SMS balance yet'}';

    final Widget? statusBadge = s.isDiscrepancy
        ? const DaywellStatusBadge.finance(
            label: 'Differs',
            tone: DaywellStatusTone.warning,
            showIcon: false,
            compact: true,
          )
        : (s.reportedBalanceCents != null
            ? const DaywellStatusBadge.finance(
                label: 'Matched',
                tone: DaywellStatusTone.success,
                showIcon: false,
                compact: true,
              )
            : null);

    return DaywellListRow(
      contentPadding: EdgeInsets.symmetric(
        horizontal: metrics.spacingCompact,
        vertical: metrics.spacingSm,
      ),
      title: s.accountName,
      subtitleWidget: Text(
        summaryLine,
        style: DaywellTypography.withTabularFigures(
          DaywellTypography.footnote(color: semantic.labelSecondary),
        ),
      ),
      supportingWidget: s.isDiscrepancy && s.differenceCents != null
          ? Text(
              'Difference: ${FinanceUiFormatters.formatEtbCents(s.differenceCents!, includePlusSign: true)}',
              style: DaywellTypography.withTabularFigures(
                DaywellTypography.footnote(color: semantic.warning),
              ).copyWith(fontWeight: FontWeight.w700),
            )
          : null,
      statusIndicator: statusBadge,
    );
  }

  Widget _buildCategoryControls(BuildContext context) {
    final metrics = context.daywellMetrics;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    final segmented = DaywellSegmentedControl<String>.finance(
      selectedValue: _categoryTabType,
      semanticLabel: 'Category type filter',
      options: const [
        DaywellSegmentOption<String>(
          value: 'expense',
          label: 'Expense Categories',
        ),
        DaywellSegmentOption<String>(
          value: 'income',
          label: 'Income Categories',
        ),
      ],
      onChanged: (value) => setState(() => _categoryTabType = value),
    );

    final addButton = DaywellButton.finance(
      label: '+ Add Category',
      variant: DaywellFinanceButtonVariant.tinted,
      size: DaywellFinanceButtonSize.small,
      onPressed: () => _openCategoryEditorSheet(context),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final stackVertically = constraints.maxWidth < 400.0 || textScale > 1.2;
        if (stackVertically) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              segmented,
              SizedBox(height: metrics.spacingSm),
              Align(
                alignment: Alignment.centerRight,
                child: addButton,
              ),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: segmented),
            SizedBox(width: metrics.spacingSm),
            addButton,
          ],
        );
      },
    );
  }

  Future<void> _confirmReopenSetup(BuildContext context) async {
    final confirmed = await showFinanceConfirmationDialog(
      context,
      title: 'Re-open Account Setup?',
      message:
          'Open the guided account setup flow again. Your existing accounts and transactions stay safe.',
      confirmLabel: 'Open Setup',
    );
    if (confirmed) {
      await widget.controller.resetSetup();
    }
  }

  Future<void> _confirmResetTodayFinanceReview(BuildContext context) async {
    final drCtrl = widget.dailyRhythmController;
    if (drCtrl == null) return;
    final today = CalendarDate.today();
    final todayIso = today.toIsoString();
    final record = drCtrl.state.dayFor(todayIso);
    final isConfirmed =
        DailyRhythmFinanceCloseStatuses.isClosed(record.financeCloseStatus);
    final confirmed = await showFinanceConfirmationDialog(
      context,
      title: "Reset Today's Finance Review?",
      message: isConfirmed
          ? "This reverses today's daily Finance review confirmation so the review card will appear again in Transactions after 20:00 (Africa/Addis_Ababa time). No transactions, accounts, or balances are changed or deleted."
          : "Today's daily Finance review is not currently confirmed. It will appear automatically in Transactions after 20:00 (Africa/Addis_Ababa time). No transactions, accounts, or balances are changed.",
      confirmLabel: isConfirmed ? 'Reset Review' : 'OK',
    );
    if (!confirmed || !isConfirmed) return;
    final res = await drCtrl.reopenFinanceDay(dateIso: todayIso, today: today);
    if (!context.mounted) return;
    if (res.applied) {
      DaywellFinanceFeedback.info(
        context,
        message:
            "Today's Finance review was reset and will appear after 20:00.",
      );
    }
  }

  Widget _buildCategoryHierarchyList(BuildContext context) {
    final semantic = context.daywellColors;
    final allCats = widget.controller.state.categories
        .where((c) => c.type == _categoryTabType)
        .toList()
      ..sort((a, b) {
        final cmp = a.sortOrder.compareTo(b.sortOrder);
        return cmp != 0 ? cmp : a.name.compareTo(b.name);
      });

    if (allCats.isEmpty) {
      return DaywellEmptyState.finance(
        icon: DaywellIcons.category,
        message: 'No $_categoryTabType categories',
        actionLabel: 'Add Category',
        onActionPressed: () => _openCategoryEditorSheet(context),
        compact: true,
        grouped: true,
      );
    }

    final parents = allCats
        .where(
          (c) => c.parentId == null || !allCats.any((p) => p.id == c.parentId),
        )
        .toList();

    return DaywellGroupedSection(
      backgroundColor: semantic.groupedBackground,
      children: [
        for (final parent in parents) ...[
          _buildCategoryRow(context, parent, isChild: false),
          for (final child in allCats.where((c) => c.parentId == parent.id))
            _buildCategoryRow(context, child, isChild: true),
        ],
      ],
    );
  }

  Widget _buildCategoryRow(
    BuildContext context,
    TransactionCategoryModel category, {
    required bool isChild,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final dotColor = FinanceUiFormatters.parseColorHex(
      category.colorHex,
      Theme.of(context).colorScheme.primary,
    );

    return DaywellListRow(
      contentPadding: EdgeInsets.only(
        left: isChild
            ? metrics.spacingLg + metrics.spacingXs
            : metrics.spacingCompact,
        right: metrics.spacingXs,
        top: metrics.spacingXxs,
        bottom: metrics.spacingXxs,
      ),
      leading: ExcludeSemantics(
        child: Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: dotColor,
            shape: BoxShape.circle,
            border: Border.all(
              color: semantic.separator,
              width: hairline,
            ),
          ),
        ),
      ),
      title: category.name,
      titleStyle: DaywellTypography.subhead(
        color: category.isArchived
            ? semantic.labelTertiary
            : semantic.labelPrimary,
      ).copyWith(
        fontWeight: isChild ? FontWeight.w400 : FontWeight.w600,
        decoration: category.isArchived ? TextDecoration.lineThrough : null,
      ),
      subtitle: category.isArchived ? 'Archived' : null,
      trailing: Wrap(
        spacing: 0,
        runSpacing: 0,
        alignment: WrapAlignment.end,
        children: [
          DaywellIconButton(
            icon: DaywellIcons.edit,
            tooltip: 'Edit category',
            iconSize: DaywellIconSize.sm,
            onPressed: () =>
                _openCategoryEditorSheet(context, existing: category),
          ),
          DaywellIconButton(
            icon: category.isArchived
                ? DaywellIcons.unarchive
                : DaywellIcons.archive,
            tooltip: category.isArchived ? 'Restore' : 'Archive',
            iconSize: DaywellIconSize.sm,
            onPressed: () => widget.controller.archiveCategory(category.id),
          ),
          if (!category.isDefault)
            DaywellIconButton(
              icon: DaywellIcons.delete,
              tooltip: 'Delete category',
              iconSize: DaywellIconSize.sm,
              isDestructive: true,
              onPressed: () async {
                final confirmed = await showFinanceConfirmationDialog(
                  context,
                  title: 'Delete Category?',
                  message:
                      'Delete "${category.name}"? Categories referenced by postings, commitments, budgets, or recurring rules cannot be deleted.',
                  confirmLabel: 'Delete',
                  isDestructive: true,
                  icon: DaywellIcons.delete,
                );
                if (confirmed) {
                  await widget.controller.deleteCategory(category.id);
                }
              },
            ),
        ],
      ),
    );
  }

  Future<void> _openCategoryEditorSheet(
    BuildContext context, {
    TransactionCategoryModel? existing,
  }) async {
    final session = _CategoryEditorSession();

    await showDaywellSheet<void>(
      context: context,
      useFinanceTheme: true,
      detent: DaywellSheetDetent.fit,
      handleKeyboardInsets: true,
      hasUnsavedChanges: () => session.hasUnsavedChanges,
      unsavedChangesTitle:
          existing == null ? 'Discard Category?' : 'Discard Category Changes?',
      unsavedChangesMessage: 'Save this category or discard your changes?',
      unsavedChangesSaveLabel:
          existing == null ? 'Create Category' : 'Save Changes',
      unsavedChangesDiscardLabel: 'Discard',
      onSaveUnsavedChanges: (sheetCtx) =>
          session.onSave?.call(sheetCtx) ?? Future<void>.value(),
      builder: (_) => _FinanceCategoryEditorSheet(
        controller: widget.controller,
        existing: existing,
        initialType: existing?.type ?? _categoryTabType,
        palette: _categoryPalette,
        generateId: () => 'cat-${_uuid.v4()}',
        session: session,
        buildColorSwatch: _buildColorSwatch,
      ),
    );
  }

  Widget _buildColorSwatch(
    BuildContext context, {
    required String hex,
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final swatchColor = FinanceUiFormatters.parseColorHex(
      hex,
      Theme.of(context).colorScheme.primary,
    );
    final checkColor =
        ThemeData.estimateBrightnessForColor(swatchColor) == Brightness.dark
            ? const DaywellSemanticColors.light().groupedSecondaryBackground
            : const DaywellSemanticColors.light().labelPrimary;

    return Semantics(
      button: true,
      selected: isSelected,
      label: '$label color ($hex)',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: metrics.minTouchTarget,
            height: metrics.minTouchTarget,
            child: Center(
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color:
                        isSelected ? semantic.labelPrimary : semantic.separator,
                    width: isSelected ? 2.5 : context.daywellHairline,
                  ),
                ),
                padding: const EdgeInsets.all(2),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: swatchColor,
                    shape: BoxShape.circle,
                  ),
                  child: isSelected
                      ? Icon(
                          DaywellIcons.check,
                          size: DaywellIconSize.xs,
                          color: checkColor,
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryEditorSession {
  bool hasUnsavedChanges = false;
  Future<void> Function(BuildContext sheetContext)? onSave;
}

class _FinanceCategoryEditorSheet extends StatefulWidget {
  final FinanceController controller;
  final TransactionCategoryModel? existing;
  final String initialType;
  final List<({String hex, String label})> palette;
  final String Function() generateId;
  final _CategoryEditorSession session;
  final Widget Function(
    BuildContext context, {
    required String hex,
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) buildColorSwatch;

  const _FinanceCategoryEditorSheet({
    required this.controller,
    required this.existing,
    required this.initialType,
    required this.palette,
    required this.generateId,
    required this.session,
    required this.buildColorSwatch,
  });

  @override
  State<_FinanceCategoryEditorSheet> createState() =>
      _FinanceCategoryEditorSheetState();
}

class _FinanceCategoryEditorSheetState
    extends State<_FinanceCategoryEditorSheet> {
  static const ValueKey<String> _nameFieldKey = ValueKey<String>(
    'finance_category_name_field',
  );

  late final TextEditingController _nameCtrl;
  late final FocusNode _nameFocusNode;
  late final String _initialName;
  late final String _initialCatType;
  late final String? _initialParentId;
  late final String _initialColorHex;

  late String _catType;
  String? _parentId;
  late String _colorHex;
  String? _error;
  bool _didSave = false;

  @override
  void initState() {
    super.initState();
    _initialName = widget.existing?.name ?? '';
    _initialCatType = widget.initialType;
    _initialParentId = widget.existing?.parentId;
    _initialColorHex = widget.existing?.colorHex ?? '#1B4D3E';

    _catType = _initialCatType;
    _parentId = _initialParentId;
    _colorHex = _initialColorHex;

    _nameCtrl = TextEditingController(text: _initialName);
    _nameFocusNode = FocusNode(debugLabel: 'FinanceCategoryName');
    _nameCtrl.addListener(_syncDirtyState);
    widget.session.onSave = _submitCategory;
    _syncDirtyState();
  }

  @override
  void dispose() {
    widget.session.onSave = null;
    widget.session.hasUnsavedChanges = false;
    _nameCtrl.removeListener(_syncDirtyState);
    _nameCtrl.dispose();
    _nameFocusNode.dispose();
    super.dispose();
  }

  void _syncDirtyState() {
    widget.session.hasUnsavedChanges = !_didSave &&
        (_nameCtrl.text.trim() != _initialName.trim() ||
            _catType != _initialCatType ||
            _parentId != _initialParentId ||
            _colorHex != _initialColorHex);
  }

  Future<void> _submitCategory(BuildContext sheetCtx) async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      if (mounted) {
        setState(() => _error = 'Enter a category name.');
      }
      return;
    }
    final existing = widget.existing;
    if (existing == null) {
      await widget.controller.addCategory(
        TransactionCategoryModel(
          id: widget.generateId(),
          name: name,
          type: _catType,
          colorHex: _colorHex,
          parentId: _parentId,
        ),
      );
    } else {
      await widget.controller.updateCategoryDetails(
        existing.id,
        name: name,
        colorHex: _colorHex,
        parentId: _parentId,
        clearParentId: _parentId == null,
      );
    }
    final err = widget.controller.state.errorMessage;
    if (err != null) {
      if (mounted) {
        setState(() => _error = err);
      }
      return;
    }
    _didSave = true;
    widget.session.hasUnsavedChanges = false;
    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final existing = widget.existing;
    final parentCandidates = widget.controller.state.categories
        .where(
          (c) =>
              c.type == _catType &&
              c.parentId == null &&
              c.id != existing?.id &&
              !c.isArchived,
        )
        .toList();

    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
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
                    existing == null ? 'New Category' : 'Edit Category',
                    style: DaywellTypography.title3(
                      color: semantic.labelPrimary,
                    ).copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              DaywellIconButton(
                icon: DaywellIcons.close,
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
          if (_error != null) ...[
            SizedBox(height: metrics.spacingSm),
            DaywellStatusBanner.finance(
              message: _error!,
              tone: DaywellStatusTone.error,
              onDismiss: () => setState(() => _error = null),
            ),
          ],
          SizedBox(height: metrics.spacingCompact),
          if (existing == null) ...[
            DaywellSegmentedControl<String>.finance(
              selectedValue: _catType,
              semanticLabel: 'Category type',
              options: const [
                DaywellSegmentOption<String>(
                  value: 'expense',
                  label: 'Expense',
                ),
                DaywellSegmentOption<String>(
                  value: 'income',
                  label: 'Income',
                ),
              ],
              onChanged: (value) => setState(() {
                _catType = value;
                _parentId = null;
                _syncDirtyState();
              }),
            ),
            SizedBox(height: metrics.spacingCompact),
          ],
          DaywellGroupedSection(
            backgroundColor: semantic.groupedSecondaryBackground,
            children: [
              DaywellTextField.finance(
                key: _nameFieldKey,
                controller: _nameCtrl,
                focusNode: _nameFocusNode,
                label: 'Category Name',
                isRequired: true,
                textInputAction: TextInputAction.done,
                style: DaywellFinanceTextFieldStyle.borderless,
              ),
              DaywellDropdownField<String?>.finance(
                label: 'Parent Group (Optional)',
                style: DaywellFinanceDropdownStyle.borderless,
                value: parentCandidates.any((c) => c.id == _parentId)
                    ? _parentId
                    : null,
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Top-Level Category'),
                  ),
                  for (final p in parentCandidates)
                    DropdownMenuItem<String?>(
                      value: p.id,
                      child: Text(p.name),
                    ),
                ],
                onChanged: (val) => setState(() {
                  _parentId = val;
                  _syncDirtyState();
                }),
              ),
            ],
          ),
          SizedBox(height: metrics.spacingCompact),
          Text(
            'Color',
            style: DaywellTypography.footnote(
              color: semantic.labelSecondary,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: metrics.spacingXs),
          Wrap(
            spacing: metrics.spacingXs,
            runSpacing: metrics.spacingXs,
            children: [
              for (final entry in widget.palette)
                widget.buildColorSwatch(
                  context,
                  hex: entry.hex,
                  label: entry.label,
                  isSelected: _colorHex == entry.hex,
                  onTap: () => setState(() {
                    _colorHex = entry.hex;
                    _syncDirtyState();
                  }),
                ),
            ],
          ),
          SizedBox(height: metrics.spacingMd),
          DaywellButton.finance(
            label: existing == null ? 'Create Category' : 'Save Changes',
            variant: DaywellFinanceButtonVariant.filled,
            fullWidth: true,
            onPressed: () => _submitCategory(context),
          ),
        ],
      ),
    );
  }
}
