import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_models.dart';
import '../../../domain/finance/finance_reconciliation.dart';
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

/// Stage 4 More Tab: hosts Planning (Bills, Budgets, Goals & People),
/// SMS-vs-Recorded Balance Check & Reconciliation, Categories Manager,
/// and Advanced Ledger Tools / Onboarding Re-entry.
class FinanceMoreTab extends StatefulWidget {
  final FinanceController controller;
  final VoidCallback? onOpenAccounts;
  final VoidCallback? onOpenReports;
  final VoidCallback? onOpenSmsDrafts;
  final VoidCallback? onOpenPlan;
  final FinanceMoreViewMode viewMode;

  const FinanceMoreTab({
    super.key,
    required this.controller,
    this.onOpenAccounts,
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
  String _categoryTabType = 'expense';
  bool _showReconciliation = false;
  bool _showCategories = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final state = widget.controller.state;
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;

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

    final balanceCheckHeader = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: SharedDesignTokens.spacingXs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Balance Check & Reconciliation',
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            DaywellStatusBadge(
              label: discrepancies.isEmpty
                  ? 'All Matched'
                  : '${discrepancies.length} Difference(s)',
              tone: discrepancies.isEmpty
                  ? DaywellStatusTone.success
                  : DaywellStatusTone.warning,
              showIcon: false,
            ),
          ],
        ),
        Text(
          'Compare recorded ETB balances with imported SMS alerts',
          style: textTheme.bodySmall?.copyWith(
            color: semantic.textSecondary,
          ),
        ),
      ],
    );

    return ListView(
      key: ValueKey<FinanceMoreViewMode>(widget.viewMode),
      padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
      children: [
        if (isAllMode) ...[
          // 0. Top-level SMS Drafts Inbox entry point
          DaywellCard(
            padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
            child: Row(
              children: [
                Icon(
                  Icons.sms_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: SharedDesignTokens.spacingSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'SMS Drafts',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        state.pendingSmsDraftCount > 0
                            ? '${state.pendingSmsDraftCount} pending CBE, Telebirr, or BOA alert(s) to review'
                            : 'Review and import bank or Telebirr SMS alerts safely',
                        style: textTheme.bodySmall?.copyWith(
                          color: semantic.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: SharedDesignTokens.spacingSm),
                DaywellButton(
                  label: state.pendingSmsDraftCount > 0
                      ? 'SMS Drafts (${state.pendingSmsDraftCount})'
                      : 'Open SMS Drafts',
                  variant: state.pendingSmsDraftCount > 0
                      ? DaywellButtonVariant.secondary
                      : DaywellButtonVariant.outlined,
                  size: DaywellButtonSize.compact,
                  onPressed: widget.onOpenSmsDrafts ??
                      () => FinanceSmsDraftsSheet.show(
                            context,
                            controller: widget.controller,
                          ),
                ),
              ],
            ),
          ),
          const SizedBox(height: SharedDesignTokens.spacingMd),

          // 1. Planning: Budgets, Bills, Goals & People
          DaywellCard(
            padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Planning: Budgets, Bills & Goals',
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${state.budgets.length} budget(s) · $unpaidCommitments bill(s) due · $activeGoals savings goal(s) · $openDebts loan/split(s)',
                            style: textTheme.bodySmall?.copyWith(
                              color: semantic.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    DaywellButton(
                      label: 'Open Planning',
                      variant: DaywellButtonVariant.primary,
                      size: DaywellButtonSize.compact,
                      onPressed: widget.onOpenPlan ??
                          () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => Scaffold(
                                  appBar: AppBar(
                                    title: const Text('Planning & Budgets'),
                                  ),
                                  body: FinancePlanTab(
                                    controller: widget.controller,
                                  ),
                                ),
                              ),
                            );
                          },
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: SharedDesignTokens.spacingMd),
        ],

        if (showBalanceCheck) ...[
          // 2. Balance Check & Reconciliation
          DaywellCard(
            padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isAllMode)
                  InkWell(
                    borderRadius:
                        BorderRadius.circular(SharedDesignTokens.radiusSm),
                    onTap: () => setState(
                      () => _showReconciliation = !_showReconciliation,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(child: balanceCheckHeader),
                          Icon(
                            _showReconciliation
                                ? Icons.expand_less
                                : Icons.expand_more,
                            color: semantic.textMuted,
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: balanceCheckHeader,
                  ),
                if (!isAllMode ||
                    _showReconciliation ||
                    discrepancies.isNotEmpty) ...[
                  const Divider(),
                  Text(
                    'Imported SMS balances never modify your recorded ledger automatically. Review pending SMS drafts, record a missing transaction, or adjust an account\'s starting balance.',
                    style: textTheme.bodySmall?.copyWith(
                      color: semantic.textSecondary,
                    ),
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  for (final s in summaries) ...[
                    Container(
                      margin: const EdgeInsets.only(
                        bottom: SharedDesignTokens.spacingXs,
                      ),
                      padding: const EdgeInsets.all(
                        SharedDesignTokens.spacingSm,
                      ),
                      decoration: BoxDecoration(
                        color: semantic.surfaceSubtle,
                        borderRadius: BorderRadius.circular(
                          SharedDesignTokens.radiusSm,
                        ),
                        border: Border.all(color: semantic.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  s.accountName,
                                  style: textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              if (s.isDiscrepancy)
                                const DaywellStatusBadge(
                                  label: 'Differs',
                                  tone: DaywellStatusTone.warning,
                                  showIcon: false,
                                )
                              else if (s.reportedBalanceCents != null)
                                const DaywellStatusBadge(
                                  label: 'Matched',
                                  tone: DaywellStatusTone.success,
                                  showIcon: false,
                                ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Recorded: ${FinanceUiFormatters.formatEtbCents(s.recordedBalanceCents)}'
                            '${s.reportedBalanceCents != null ? ' · SMS (${s.latestProviderLabel ?? ''}): ${FinanceUiFormatters.formatEtbCents(s.reportedBalanceCents!)}' : ' · No SMS balance yet'}',
                            style: textTheme.bodySmall?.copyWith(
                              color: semantic.textSecondary,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                          if (s.isDiscrepancy && s.differenceCents != null)
                            Text(
                              'Difference: ${FinanceUiFormatters.formatEtbCents(s.differenceCents!, includePlusSign: true)}',
                              style: textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: semantic.warning,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  Wrap(
                    spacing: SharedDesignTokens.spacingSm,
                    runSpacing: SharedDesignTokens.spacingXs,
                    children: [
                      DaywellButton(
                        label: state.pendingSmsDraftCount > 0
                            ? 'SMS Drafts (${state.pendingSmsDraftCount})'
                            : 'Open SMS Drafts',
                        variant: DaywellButtonVariant.outlined,
                        size: DaywellButtonSize.compact,
                        onPressed: widget.onOpenSmsDrafts ??
                            () => FinanceSmsDraftsSheet.show(
                                  context,
                                  controller: widget.controller,
                                ),
                      ),
                      DaywellButton(
                        label: 'Add Missing Transaction',
                        variant: DaywellButtonVariant.outlined,
                        size: DaywellButtonSize.compact,
                        onPressed: () => FinanceComposerSheet.show(
                          context,
                          controller: widget.controller,
                        ),
                      ),
                      if (widget.onOpenAccounts != null)
                        DaywellButton(
                          label: 'Open Accounts',
                          variant: DaywellButtonVariant.text,
                          size: DaywellButtonSize.compact,
                          onPressed: widget.onOpenAccounts,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
        if (showCategories) ...[
          if (isAllMode) const SizedBox(height: SharedDesignTokens.spacingMd),

          // 3. Categories Manager (Expandable)
          DaywellCard(
            padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isAllMode)
                  InkWell(
                    borderRadius:
                        BorderRadius.circular(SharedDesignTokens.radiusSm),
                    onTap: () =>
                        setState(() => _showCategories = !_showCategories),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Categories (${state.activeCategories.length})',
                                  style: textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  'Organize expense & income groups and subcategories',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: semantic.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            _showCategories
                                ? Icons.expand_less
                                : Icons.expand_more,
                            color: semantic.textMuted,
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Categories (${state.activeCategories.length})',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Organize expense & income groups and subcategories',
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (!isAllMode || _showCategories) ...[
                  const Divider(),
                  Wrap(
                    spacing: SharedDesignTokens.spacingSm,
                    runSpacing: SharedDesignTokens.spacingSm,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Wrap(
                        spacing: SharedDesignTokens.spacingSm,
                        children: [
                          ChoiceChip(
                            label: const Text('Expense Categories'),
                            selected: _categoryTabType == 'expense',
                            onSelected: (_) =>
                                setState(() => _categoryTabType = 'expense'),
                          ),
                          ChoiceChip(
                            label: const Text('Income Categories'),
                            selected: _categoryTabType == 'income',
                            onSelected: (_) =>
                                setState(() => _categoryTabType = 'income'),
                          ),
                        ],
                      ),
                      DaywellButton(
                        label: '+ Add Category',
                        variant: DaywellButtonVariant.outlined,
                        size: DaywellButtonSize.compact,
                        onPressed: () => _openCategoryEditorSheet(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                  _buildCategoryHierarchyList(context),
                ],
              ],
            ),
          ),
        ],
        if (isAllMode) ...[
          const SizedBox(height: SharedDesignTokens.spacingMd),

          // 4. Advanced Ledger Tools & Setup
          DaywellCard(
            padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Advanced Tools & Setup',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  audit != null
                      ? (audit.isTierABalanced
                          ? 'Ledger diagnostics balanced · ${state.journalEntries.length} total entries'
                          : 'Ledger diagnostic alert · check Reports audit card')
                      : 'Ledger diagnostics, exports, and account onboarding setup',
                  style: textTheme.bodySmall?.copyWith(
                    color: semantic.textSecondary,
                  ),
                ),
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                Wrap(
                  spacing: SharedDesignTokens.spacingSm,
                  runSpacing: SharedDesignTokens.spacingSm,
                  children: [
                    if (widget.onOpenReports != null)
                      DaywellButton(
                        label: 'Reports, Audit & Exports',
                        leadingIcon: Icons.analytics_outlined,
                        variant: DaywellButtonVariant.outlined,
                        size: DaywellButtonSize.compact,
                        onPressed: widget.onOpenReports,
                      ),
                    DaywellButton(
                      label: 'SMS Drafts',
                      leadingIcon: Icons.sms_outlined,
                      variant: DaywellButtonVariant.outlined,
                      size: DaywellButtonSize.compact,
                      onPressed: widget.onOpenSmsDrafts ??
                          () => FinanceSmsDraftsSheet.show(
                                context,
                                controller: widget.controller,
                              ),
                    ),
                    DaywellButton(
                      label: 'Re-open Account Setup',
                      leadingIcon: Icons.restart_alt,
                      variant: DaywellButtonVariant.text,
                      size: DaywellButtonSize.compact,
                      onPressed: () async {
                        final confirmed = await DaywellConfirmationDialog.show(
                          context,
                          title: 'Re-open Account Setup?',
                          message:
                              'Open the guided account setup flow again. Your existing accounts and transactions stay safe.',
                          confirmLabel: 'Open Setup',
                        );
                        if (confirmed) {
                          await widget.controller.resetSetup();
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: SharedDesignTokens.spacingLg),
      ],
    );
  }

  Widget _buildCategoryHierarchyList(BuildContext context) {
    final allCats = widget.controller.state.categories
        .where((c) => c.type == _categoryTabType)
        .toList()
      ..sort((a, b) {
        final cmp = a.sortOrder.compareTo(b.sortOrder);
        return cmp != 0 ? cmp : a.name.compareTo(b.name);
      });

    if (allCats.isEmpty) {
      return DaywellEmptyState(
        icon: Icons.category_outlined,
        message: 'No $_categoryTabType categories',
        actionLabel: 'Add Category',
        onActionPressed: () => _openCategoryEditorSheet(context),
      );
    }

    final parents = allCats
        .where(
          (c) => c.parentId == null || !allCats.any((p) => p.id == c.parentId),
        )
        .toList();

    return Column(
      children: [
        for (final parent in parents) ...[
          _buildCategoryTile(context, parent, isChild: false),
          for (final child in allCats.where((c) => c.parentId == parent.id))
            _buildCategoryTile(context, child, isChild: true),
        ],
      ],
    );
  }

  Widget _buildCategoryTile(
    BuildContext context,
    TransactionCategoryModel category, {
    required bool isChild,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final dotColor = FinanceUiFormatters.parseColorHex(
      category.colorHex,
      Theme.of(context).colorScheme.primary,
    );

    return Padding(
      padding: EdgeInsets.only(
        left: isChild ? SharedDesignTokens.spacingLg : 0,
      ),
      child: ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: SharedDesignTokens.spacingSm,
        ),
        leading: Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: dotColor,
            shape: BoxShape.circle,
          ),
        ),
        title: Text(
          category.name,
          style: textTheme.bodyMedium?.copyWith(
            fontWeight: isChild ? FontWeight.normal : FontWeight.w600,
            decoration: category.isArchived ? TextDecoration.lineThrough : null,
            color:
                category.isArchived ? semantic.textMuted : semantic.textPrimary,
          ),
        ),
        trailing: Wrap(
          spacing: 0,
          children: [
            DaywellIconButton(
              icon: Icons.edit_outlined,
              tooltip: 'Edit category',
              iconSize: DaywellIconSize.sm,
              onPressed: () =>
                  _openCategoryEditorSheet(context, existing: category),
            ),
            DaywellIconButton(
              icon: category.isArchived
                  ? Icons.unarchive_outlined
                  : Icons.archive_outlined,
              tooltip: category.isArchived ? 'Restore' : 'Archive',
              iconSize: DaywellIconSize.sm,
              onPressed: () => widget.controller.archiveCategory(category.id),
            ),
            if (!category.isDefault)
              DaywellIconButton(
                icon: Icons.delete_outline,
                tooltip: 'Delete category',
                iconSize: DaywellIconSize.sm,
                isDestructive: true,
                onPressed: () async {
                  final confirmed = await DaywellConfirmationDialog.show(
                    context,
                    title: 'Delete Category?',
                    message:
                        'Delete "${category.name}"? Categories referenced by postings, commitments, budgets, or recurring rules cannot be deleted.',
                    confirmLabel: 'Delete',
                    isDestructive: true,
                    icon: Icons.delete_outline,
                  );
                  if (confirmed) {
                    await widget.controller.deleteCategory(category.id);
                  }
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openCategoryEditorSheet(
    BuildContext context, {
    TransactionCategoryModel? existing,
  }) async {
    final initialName = existing?.name ?? '';
    final initialCatType = existing?.type ?? _categoryTabType;
    final initialParentId = existing?.parentId;
    final initialColorHex = existing?.colorHex ?? '#1B4D3E';

    final nameCtrl = TextEditingController(text: initialName);
    var catType = initialCatType;
    var parentId = initialParentId;
    var colorHex = initialColorHex;
    String? error;
    var didSave = false;
    var isPromptingDiscard = false;
    var lastDirty = false;
    void Function(VoidCallback)? updateModal;

    bool hasUnsaved() {
      if (didSave) return false;
      return nameCtrl.text.trim() != initialName.trim() ||
          catType != initialCatType ||
          parentId != initialParentId ||
          colorHex != initialColorHex;
    }

    nameCtrl.addListener(() {
      final dirty = hasUnsaved();
      if (dirty != lastDirty) {
        lastDirty = dirty;
        updateModal?.call(() {});
      }
    });

    const palette = [
      '#1B4D3E',
      '#0D9488',
      '#10B981',
      '#3B82F6',
      '#F59E0B',
      '#EF4444',
      '#8B5CF6',
    ];

    Widget buildSheet(BuildContext sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          updateModal = setModalState;
          final parentCandidates = widget.controller.state.categories
              .where(
                (c) =>
                    c.type == catType &&
                    c.parentId == null &&
                    c.id != existing?.id &&
                    !c.isArchived,
              )
              .toList();

          Future<void> submitCategory() async {
            final name = nameCtrl.text.trim();
            if (name.isEmpty) {
              setModalState(
                () => error = 'Enter a category name.',
              );
              return;
            }
            if (existing == null) {
              await widget.controller.addCategory(
                TransactionCategoryModel(
                  id: 'cat-${_uuid.v4()}',
                  name: name,
                  type: catType,
                  colorHex: colorHex,
                  parentId: parentId,
                ),
              );
            } else {
              await widget.controller.updateCategoryDetails(
                existing.id,
                name: name,
                colorHex: colorHex,
                parentId: parentId,
                clearParentId: parentId == null,
              );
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
                final action = await DaywellUnsavedChangesDialog.show(
                  ctx,
                  title: existing == null
                      ? 'Discard Category?'
                      : 'Discard Category Changes?',
                  message: 'Save this category or discard your changes?',
                  saveLabel:
                      existing == null ? 'Create Category' : 'Save Changes',
                  discardLabel: 'Discard',
                );
                if (!ctx.mounted) return;
                if (action == DaywellUnsavedChangesAction.save) {
                  await submitCategory();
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
                      existing == null ? 'New Category' : 'Edit Category',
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
                    if (existing == null) ...[
                      Wrap(
                        spacing: SharedDesignTokens.spacingSm,
                        children: [
                          ChoiceChip(
                            label: const Text('Expense'),
                            selected: catType == 'expense',
                            onSelected: (_) => setModalState(() {
                              catType = 'expense';
                              parentId = null;
                            }),
                          ),
                          ChoiceChip(
                            label: const Text('Income'),
                            selected: catType == 'income',
                            onSelected: (_) => setModalState(() {
                              catType = 'income';
                              parentId = null;
                            }),
                          ),
                        ],
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                    ],
                    DaywellTextField(
                      controller: nameCtrl,
                      label: 'Category Name',
                      isRequired: true,
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    DaywellDropdownField<String?>(
                      label: 'Parent Group (Optional)',
                      value: parentCandidates.any((c) => c.id == parentId)
                          ? parentId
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
                      onChanged: (val) => setModalState(() => parentId = val),
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    Wrap(
                      spacing: SharedDesignTokens.spacingSm,
                      runSpacing: SharedDesignTokens.spacingSm,
                      children: [
                        for (final hex in palette)
                          ChoiceChip(
                            label: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 12,
                                  height: 12,
                                  decoration: BoxDecoration(
                                    color: FinanceUiFormatters.parseColorHex(
                                      hex,
                                      Theme.of(ctx).colorScheme.primary,
                                    ),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(hex),
                              ],
                            ),
                            selected: colorHex == hex,
                            onSelected: (_) =>
                                setModalState(() => colorHex = hex),
                          ),
                      ],
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingMd),
                    DaywellButton(
                      label:
                          existing == null ? 'Create Category' : 'Save Changes',
                      fullWidth: true,
                      onPressed: submitCategory,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => FinanceModalDisposeScope(
        disposables: [nameCtrl],
        child: buildSheet(sheetCtx),
      ),
    );
    updateModal = null;
  }
}
