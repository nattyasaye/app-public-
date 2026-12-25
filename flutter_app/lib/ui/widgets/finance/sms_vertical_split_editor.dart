import 'dart:async';

import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/finance_contracts.dart';
import '../../screens/finance/finance_formatters.dart';
import '../shared_ui_widgets.dart';
import 'finance_shared_widgets.dart';
import 'sms_review_edit_sheets.dart';

/// User-facing label for a [SmsSplitAllocationType].
String smsSplitAllocationTypeLabel(SmsSplitAllocationType type) {
  return switch (type) {
    SmsSplitAllocationType.personalExpense => 'Personal expense',
    SmsSplitAllocationType.receivable => 'Money to collect',
    SmsSplitAllocationType.transfer => 'Account transfer',
  };
}

/// Snapshot captured on allocation removal so users can safely undo.
class SmsSplitUndoSnapshot {
  final String label;
  final List<SmsSplitAllocationModel> allocations;
  final bool finalPortionManualOverride;
  final bool restoredSplitFromAutoCollapse;

  const SmsSplitUndoSnapshot({
    required this.label,
    required this.allocations,
    required this.finalPortionManualOverride,
    this.restoredSplitFromAutoCollapse = false,
  });
}

/// Action returned from [showSmsSplitAllocationSheet].
enum SmsSplitAllocationSheetAction { save, remove }

/// Outcome from [showSmsSplitAllocationSheet].
class SmsSplitAllocationSheetResult {
  final SmsSplitAllocationSheetAction action;
  final SmsSplitAllocationModel? allocation;
  final bool assignFeeHere;

  const SmsSplitAllocationSheetResult({
    required this.action,
    this.allocation,
    this.assignFeeHere = false,
  });
}

/// Returns the next unique `split-N` identifier absent from [existing].
String nextSmsSplitAllocationId(List<SmsSplitAllocationModel> existing) {
  var maxNum = existing.length;
  final pattern = RegExp(r'^split-(\d+)$');
  for (final row in existing) {
    final m = pattern.firstMatch(row.id);
    if (m != null) {
      final n = int.tryParse(m.group(1)!);
      if (n != null && n > maxNum) maxNum = n;
    }
  }
  return 'split-${maxNum + 1}';
}

/// Vertical, grouped allocation editor replacing the horizontal split carousel
/// in the canonical Stage 2C/2D full-screen and embedded SMS review flow.
///
/// Consumes [FinanceSmsParsers.validateSmsSplitAllocations] directly with zero
/// duplicate accounting formulas. Every allocation is visible without swiping.
class SmsVerticalSplitEditor extends StatelessWidget {
  final String draftId;
  final List<SmsSplitAllocationModel> allocations;
  final SmsSplitValidationResult validation;
  final int feeCents;
  final bool feeIncludedInSmsAmount;
  final String feeCategoryName;
  final int smsTotalCents;
  final int totalOutflowCents;
  final String? sourceAccountName;
  final CalendarDate defaultOccurrenceDate;
  final List<TransactionCategoryModel> categories;
  final List<AccountModel> destAccounts;
  final List<PartyModel> parties;
  final SmsSplitUndoSnapshot? undoSnapshot;
  final VoidCallback onCancelSplit;
  final ValueChanged<int> onEditAllocation;
  final VoidCallback onAddAllocation;
  final ValueChanged<int> onAssignFee;
  final VoidCallback? onUndoRemoval;
  final VoidCallback? onDismissUndo;
  final VoidCallback? onConvertSingleAllocation;

  const SmsVerticalSplitEditor({
    super.key,
    required this.draftId,
    required this.allocations,
    required this.validation,
    required this.feeCents,
    required this.feeIncludedInSmsAmount,
    required this.feeCategoryName,
    required this.smsTotalCents,
    required this.totalOutflowCents,
    this.sourceAccountName,
    required this.defaultOccurrenceDate,
    required this.categories,
    required this.destAccounts,
    required this.parties,
    this.undoSnapshot,
    required this.onCancelSplit,
    required this.onEditAllocation,
    required this.onAddAllocation,
    required this.onAssignFee,
    this.onUndoRemoval,
    this.onDismissUndo,
    this.onConvertSingleAllocation,
  });

  String _contextLabel(SmsSplitAllocationModel row) {
    if (row.type == SmsSplitAllocationType.personalExpense) {
      final cat = categories.where((c) => c.id == row.categoryId).firstOrNull;
      return cat?.name ?? 'Select category';
    }
    if (row.type == SmsSplitAllocationType.transfer) {
      final dest = destAccounts
          .where((a) => a.id == row.destinationAccountId)
          .firstOrNull;
      if (dest == null) return 'Select destination account';
      if (sourceAccountName != null && sourceAccountName!.isNotEmpty) {
        return '$sourceAccountName → ${dest.name}';
      }
      return 'To ${dest.name}';
    }
    final person = parties.where((p) => p.id == row.partyId).firstOrNull;
    final base = person?.name ?? 'Unassigned person';
    if (row.dueDate != null && row.dueDate!.trim().isNotEmpty) {
      final rawDue = row.dueDate!.trim();
      final parsedDue =
          SharedDateFormatter.tryParseFlexibleToCalendarDate(rawDue);
      final dueLabel = parsedDue != null
          ? SharedDateFormatter.formatDual(parsedDue, useAmharic: false)
          : rawDue;
      return '$base · Due $dueLabel';
    }
    return base;
  }

  String _rowTitle(SmsSplitAllocationModel row, int index) {
    final desc = row.description?.trim();
    if (desc != null && desc.isNotEmpty) return desc;
    final ctx = _contextLabel(row);
    if (ctx.isNotEmpty) return ctx;
    return 'Allocation ${index + 1}';
  }

  String? _rowIssue(SmsSplitAllocationModel row) {
    if (row.amountCents <= 0) {
      return 'Amount must be greater than zero.';
    }
    if (feeCents > 0 && row.feeAssigned && row.amountCents <= feeCents) {
      return 'Must exceed the ${FinanceUiFormatters.formatEtbCents(feeCents)} fee.';
    }
    if (row.type == SmsSplitAllocationType.personalExpense) {
      final catId = row.categoryId?.trim();
      if (catId == null || catId.isEmpty) return 'Select a category.';
      final cat = categories.where((c) => c.id == catId).firstOrNull;
      if (cat == null) return 'Category not found.';
      if (cat.isArchived) return 'Category "${cat.name}" is archived.';
      if (cat.type != 'expense') return 'Select an expense category.';
    } else if (row.type == SmsSplitAllocationType.transfer) {
      final destId = row.destinationAccountId?.trim();
      if (destId == null || destId.isEmpty) {
        return 'Select a destination account.';
      }
      final dest = destAccounts.where((a) => a.id == destId).firstOrNull;
      if (dest == null) return 'Select an active ETB destination account.';
    } else {
      final partyId = row.partyId?.trim();
      if (partyId != null && partyId.isNotEmpty) {
        final party = parties.where((p) => p.id == partyId).firstOrNull;
        if (party != null && party.isArchived) {
          return 'Person "${party.name}" is archived.';
        }
      }
    }
    return null;
  }

  List<String> _crossAllocationErrors() {
    if (validation.errors.isEmpty) return const <String>[];
    final rowPrefix = RegExp(r'^Portion (\d+):');
    return [
      for (final err in validation.errors)
        if (() {
          final match = rowPrefix.firstMatch(err);
          if (match == null) return true;
          final idx = int.tryParse(match.group(1) ?? '');
          if (idx == null || idx < 1 || idx > allocations.length) return true;
          return _rowIssue(allocations[idx - 1]) == null;
        }())
          err,
    ];
  }

  Widget _buildSingleSpecialBanner(
    BuildContext context,
    SmsSplitAllocationModel single,
  ) {
    final isReceivable = single.type == SmsSplitAllocationType.receivable;
    final typeLabel = isReceivable ? 'Money to collect' : 'Account transfer';
    final convertLabel = isReceivable ? 'Switch to Lend' : 'Switch to Transfer';
    return DaywellStatusBanner.finance(
      key: const ValueKey<String>('sms_split_single_special_banner'),
      tone: DaywellStatusTone.warning,
      message:
          'Only one $typeLabel allocation remains. Its purpose is preserved. '
          'Add another allocation or switch this transaction explicitly before approving.',
      actionLabel: onConvertSingleAllocation != null ? convertLabel : null,
      onActionPressed: onConvertSingleAllocation,
    );
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final count = allocations.length;
    final countLabel = count == 1 ? '1 allocation' : '$count allocations';
    final isSingleNonExpense = count == 1 &&
        allocations.first.type != SmsSplitAllocationType.personalExpense;

    final feeAssignedCount = allocations.where((a) => a.feeAssigned).length;
    final principalAllocated = validation.personalPrincipalCents +
        validation.receivablePrincipalCents +
        validation.transferPrincipalCents;
    final displayAllocatedPrincipal = validation.isFeeAssignmentValid &&
            feeCents > 0 &&
            principalAllocated > 0
        ? principalAllocated
        : validation.allocatedCents;

    final compactRowPadding = EdgeInsets.symmetric(
      horizontal: metrics.spacingMd,
      vertical: metrics.spacingSm,
    );

    final crossAllocationErrors = _crossAllocationErrors();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (undoSnapshot != null && onUndoRemoval != null) ...[
          DaywellStatusBanner.financeCompact(
            key: const ValueKey<String>('sms_split_undo_banner'),
            tone: DaywellStatusTone.info,
            message: 'Removed "${undoSnapshot!.label}".',
            actionLabel: 'Undo',
            onActionPressed: onUndoRemoval,
            onDismiss: onDismissUndo,
          ),
          SizedBox(height: metrics.spacingSm),
        ],
        if (isSingleNonExpense) ...[
          _buildSingleSpecialBanner(context, allocations.first),
          SizedBox(height: metrics.spacingSm),
        ],
        DaywellGroupedSection.finance(
          key: ValueKey<String>('sms_vertical_split_section_$draftId'),
          title: 'Split transaction · $countLabel',
          actionLabel: 'Cancel split',
          onActionPressed: onCancelSplit,
          footerText: feeCents > 0
              ? 'Transaction fees are always your personal expense '
                  '($feeCategoryName) and never increase another person\'s debt.'
              : null,
          children: [
            for (var i = 0; i < count; i++)
              _buildAllocationRow(
                context,
                index: i,
                row: allocations[i],
                semantic: semantic,
                metrics: metrics,
                hairline: hairline,
                compactRowPadding: compactRowPadding,
                showFeePrompt: feeCents > 0 &&
                    !allocations[i].feeAssigned &&
                    feeAssignedCount != 1,
              ),
            DaywellListRow(
              key: const ValueKey<String>('sms_split_add_allocation_btn'),
              contentPadding: compactRowPadding,
              leadingIcon: DaywellIcons.add,
              title: 'Add allocation',
              showChevron: true,
              onTap: onAddAllocation,
            ),
          ],
        ),
        SizedBox(height: metrics.spacingSm),
        _SmsSplitReconciliationCard(
          smsTotalCents: smsTotalCents,
          displayAllocatedPrincipal: displayAllocatedPrincipal,
          totalOutflowCents: totalOutflowCents,
          feeCents: feeCents,
          feeIncludedInSmsAmount: feeIncludedInSmsAmount,
          feeAssignedCount: feeAssignedCount,
          validation: validation,
        ),
        if (!validation.isValid && crossAllocationErrors.isNotEmpty) ...[
          SizedBox(height: metrics.spacingSm),
          DaywellStatusBanner.financeCompact(
            key: const ValueKey<String>('sms_split_validation_banner'),
            tone: DaywellStatusTone.error,
            message: crossAllocationErrors.join(' '),
          ),
        ],
      ],
    );
  }

  Widget _buildAllocationRow(
    BuildContext context, {
    required int index,
    required SmsSplitAllocationModel row,
    required DaywellSemanticColors semantic,
    required DaywellLayoutMetrics metrics,
    required double hairline,
    required EdgeInsets compactRowPadding,
    required bool showFeePrompt,
  }) {
    final title = _rowTitle(row, index);
    final ctx = _contextLabel(row);
    final typeLabel = smsSplitAllocationTypeLabel(row.type);
    final carriesFee = feeCents > 0 && row.feeAssigned;
    final netCents = carriesFee ? row.amountCents - feeCents : row.amountCents;
    final parsedDate =
        (row.occurrenceDate != null && row.occurrenceDate!.trim().isNotEmpty)
            ? CalendarDate.tryParse(row.occurrenceDate!.trim())
            : null;
    final hasCustomDate =
        parsedDate != null && parsedDate != defaultOccurrenceDate;
    final issue = _rowIssue(row);

    final subtitleParts = <String>[
      typeLabel,
      if (ctx != title) ctx,
      if (hasCustomDate)
        SharedDateFormatter.formatDual(parsedDate, useAmharic: false),
      if (carriesFee)
        'Includes ${FinanceUiFormatters.formatEtbCents(feeCents)} fee (yours)',
    ];

    final amountDisplay = FinanceUiFormatters.formatEtbCents(
      carriesFee && netCents > 0 ? netCents : row.amountCents,
    );
    final String? amountSub = carriesFee && netCents > 0
        ? 'Total ${FinanceUiFormatters.formatEtbCents(row.amountCents)}'
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellListRow(
          key: ValueKey<String>('sms_split_row_${draftId}_${row.id}'),
          contentPadding: compactRowPadding,
          title: title,
          subtitle: subtitleParts.join(' · '),
          trailingValue: amountDisplay,
          trailingSubtitle: amountSub,
          showChevron: true,
          onTap: () => onEditAllocation(index),
        ),
        if (issue != null || showFeePrompt)
          Padding(
            padding: EdgeInsets.fromLTRB(
              metrics.spacingMd,
              0,
              metrics.spacingMd,
              metrics.spacingSm,
            ),
            child: Wrap(
              spacing: metrics.spacingSm,
              runSpacing: metrics.spacingXxs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (issue != null)
                  Text(
                    issue,
                    style: DaywellTypography.caption1(color: semantic.error),
                  ),
                if (showFeePrompt)
                  DaywellButton.finance(
                    key: ValueKey<String>('sms_split_assign_fee_${row.id}'),
                    label:
                        'Assign ${FinanceUiFormatters.formatEtbCents(feeCents)} fee here',
                    variant: DaywellFinanceButtonVariant.plain,
                    size: DaywellFinanceButtonSize.small,
                    onPressed: () => onAssignFee(index),
                  ),
              ],
            ),
          ),
        if (index < allocations.length - 1)
          Divider(
            height: hairline,
            thickness: hairline,
            indent: metrics.spacingMd,
            color: semantic.separator,
          ),
      ],
    );
  }
}

class _SmsSplitReconciliationCard extends StatefulWidget {
  final int smsTotalCents;
  final int displayAllocatedPrincipal;
  final int totalOutflowCents;
  final int feeCents;
  final bool feeIncludedInSmsAmount;
  final int feeAssignedCount;
  final SmsSplitValidationResult validation;

  const _SmsSplitReconciliationCard({
    required this.smsTotalCents,
    required this.displayAllocatedPrincipal,
    required this.totalOutflowCents,
    required this.feeCents,
    required this.feeIncludedInSmsAmount,
    required this.feeAssignedCount,
    required this.validation,
  });

  @override
  State<_SmsSplitReconciliationCard> createState() =>
      _SmsSplitReconciliationCardState();
}

class _SmsSplitReconciliationCardState
    extends State<_SmsSplitReconciliationCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final remaining = widget.validation.remainingCents;
    final hasFee = widget.feeCents > 0;
    final feeModeText = widget.feeIncludedInSmsAmount
        ? 'Included in SMS total'
        : 'Charged on top';

    final String statusAnnouncement = remaining == 0
        ? 'Balanced.'
        : '${remaining > 0 ? 'Remaining' : 'Over-allocated'} ${FinanceUiFormatters.formatEtbCents(remaining.abs())}.';
    final Color statusColor = remaining == 0 ? semantic.income : semantic.error;

    return DaywellGroupedSection.finance(
      key: const ValueKey<String>('sms_split_reconciliation_section'),
      children: [
        Semantics(
          button: true,
          expanded: _expanded,
          label: 'Reconciliation summary. '
              'Allocated ${FinanceUiFormatters.formatEtbCents(widget.displayAllocatedPrincipal)}'
              '. $statusAnnouncement',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: const ValueKey<String>('sms_split_reconciliation_toggle'),
              onTap: () => setState(() => _expanded = !_expanded),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: metrics.spacingMd,
                    vertical: metrics.spacingSm,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: metrics.spacingCompact,
                          runSpacing: metrics.spacingXxs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _CompactSummaryItem(
                              label: 'Allocated',
                              value: FinanceUiFormatters.formatEtbCents(
                                widget.displayAllocatedPrincipal,
                              ),
                              valueColor: semantic.labelPrimary,
                            ),
                            if (remaining != 0)
                              _CompactSummaryItem(
                                key: const ValueKey<String>(
                                  'sms_split_remaining_row',
                                ),
                                label: remaining > 0 ? 'Remaining' : 'Over by',
                                value: FinanceUiFormatters.formatEtbCents(
                                  remaining.abs(),
                                ),
                                valueColor: semantic.error,
                                emphasize: true,
                              )
                            else
                              Text(
                                'Balanced',
                                style: DaywellTypography.withTabularFigures(
                                  DaywellTypography.footnote(
                                    color: statusColor,
                                  ),
                                ).copyWith(fontWeight: FontWeight.w600),
                              ),
                            if (hasFee)
                              _CompactSummaryItem(
                                label: 'Fee',
                                value: FinanceUiFormatters.formatEtbCents(
                                  widget.feeCents,
                                ),
                                valueColor: widget.feeAssignedCount == 1
                                    ? semantic.labelSecondary
                                    : semantic.warning,
                              ),
                          ],
                        ),
                      ),
                      SizedBox(width: metrics.spacingXs),
                      Icon(
                        _expanded
                            ? DaywellIcons.expandLess
                            : DaywellIcons.expandMore,
                        size: DaywellIconSize.sm,
                        color: semantic.labelTertiary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_expanded) ...[
          Divider(
            height: hairline,
            thickness: hairline,
            indent: metrics.spacingMd,
            color: semantic.separator,
          ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: metrics.spacingMd,
              vertical: metrics.spacingSm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FinanceMetricRow(
                  label: 'Original SMS amount',
                  value:
                      FinanceUiFormatters.formatEtbCents(widget.smsTotalCents),
                ),
                SizedBox(height: metrics.spacingXs),
                FinanceMetricRow(
                  label: hasFee && widget.validation.isFeeAssignmentValid
                      ? 'Allocated principal'
                      : 'Allocated total',
                  value: FinanceUiFormatters.formatEtbCents(
                    widget.displayAllocatedPrincipal,
                  ),
                ),
                if (hasFee) ...[
                  SizedBox(height: metrics.spacingXs),
                  FinanceMetricRow(
                    label: 'Transaction fee ($feeModeText)',
                    value: FinanceUiFormatters.formatEtbCents(widget.feeCents),
                    valueColor: widget.feeAssignedCount == 1
                        ? semantic.labelPrimary
                        : semantic.warning,
                  ),
                ],
                SizedBox(height: metrics.spacingXs),
                FinanceMetricRow(
                  label: 'Total deducted',
                  value: FinanceUiFormatters.formatEtbCents(
                    widget.totalOutflowCents,
                  ),
                  emphasize: true,
                ),
                if (remaining != 0) ...[
                  SizedBox(height: metrics.spacingXs),
                  FinanceMetricRow(
                    label: remaining > 0
                        ? 'Remaining unallocated'
                        : 'Over-allocated by',
                    value: FinanceUiFormatters.formatEtbCents(remaining.abs()),
                    valueColor: semantic.error,
                    emphasize: true,
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _CompactSummaryItem extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;
  final bool emphasize;

  const _CompactSummaryItem({
    super.key,
    required this.label,
    required this.value,
    required this.valueColor,
    this.emphasize = false,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    return Wrap(
      spacing: metrics.spacingXxs,
      runSpacing: 0,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          label,
          style: DaywellTypography.caption1(color: semantic.labelSecondary),
        ),
        Text(
          value,
          style: DaywellTypography.withTabularFigures(
            DaywellTypography.footnote(color: valueColor),
          ).copyWith(
            fontWeight: emphasize ? FontWeight.w700 : FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// Focused Stage 2D modal sheet to add or edit a single SMS split allocation.
///
/// Validates strictly before saving so zero-value placeholder allocations are
/// never created and failed validation preserves user input.
Future<SmsSplitAllocationSheetResult?> showSmsSplitAllocationSheet(
  BuildContext context, {
  required FinanceController controller,
  required String draftId,
  required bool isNew,
  bool isInitialSplit = false,
  required SmsSplitAllocationModel initialAllocation,
  required int targetTotalCents,
  required int feeCents,
  required String feeCategoryName,
  required CalendarDate defaultOccurrenceDate,
  required List<TransactionCategoryModel> categories,
  required List<AccountModel> destAccounts,
  required List<PartyModel> parties,
  required bool canRemove,
}) {
  final sheetTitle = isInitialSplit
      ? 'Split into second transaction'
      : (isNew ? 'Add allocation' : 'Edit allocation');
  return showDaywellSheet<SmsSplitAllocationSheetResult>(
    context: context,
    useFinanceTheme: true,
    detent: DaywellSheetDetent.large,
    scrollableBuilder: (sheetCtx, scrollController) =>
        _SmsSplitAllocationSheetBody(
      controller: controller,
      scrollController: scrollController,
      sheetTitle: sheetTitle,
      draftId: draftId,
      isNew: isNew,
      isInitialSplit: isInitialSplit,
      initialAllocation: initialAllocation,
      targetTotalCents: targetTotalCents,
      feeCents: feeCents,
      feeCategoryName: feeCategoryName,
      defaultOccurrenceDate: defaultOccurrenceDate,
      categories: categories,
      destAccounts: destAccounts,
      parties: parties,
      canRemove: canRemove,
    ),
  );
}

class _SmsSplitAllocationSheetBody extends StatefulWidget {
  final FinanceController controller;
  final ScrollController scrollController;
  final String sheetTitle;
  final String draftId;
  final bool isNew;
  final bool isInitialSplit;
  final SmsSplitAllocationModel initialAllocation;
  final int targetTotalCents;
  final int feeCents;
  final String feeCategoryName;
  final CalendarDate defaultOccurrenceDate;
  final List<TransactionCategoryModel> categories;
  final List<AccountModel> destAccounts;
  final List<PartyModel> parties;
  final bool canRemove;

  const _SmsSplitAllocationSheetBody({
    required this.controller,
    required this.scrollController,
    required this.sheetTitle,
    required this.draftId,
    required this.isNew,
    required this.isInitialSplit,
    required this.initialAllocation,
    required this.targetTotalCents,
    required this.feeCents,
    required this.feeCategoryName,
    required this.defaultOccurrenceDate,
    required this.categories,
    required this.destAccounts,
    required this.parties,
    required this.canRemove,
  });

  @override
  State<_SmsSplitAllocationSheetBody> createState() =>
      _SmsSplitAllocationSheetBodyState();
}

class _SmsSplitAllocationSheetBodyState
    extends State<_SmsSplitAllocationSheetBody> {
  late SmsSplitAllocationType _type;
  late TextEditingController _amountCtrl;
  late TextEditingController _descCtrl;
  late CalendarDate _occurrenceDate;
  String? _categoryId;
  String? _destinationAccountId;
  String? _partyId;
  String? _dueDate;
  late bool _assignFeeHere;
  late List<PartyModel> _parties;
  String? _error;

  @override
  void initState() {
    super.initState();
    final a = widget.initialAllocation;
    _type = a.type;
    _amountCtrl = TextEditingController(
      text: a.amountCents > 0 ? (a.amountCents / 100).toStringAsFixed(2) : '',
    );
    _descCtrl = TextEditingController(text: a.description ?? '');
    _occurrenceDate =
        (a.occurrenceDate != null && a.occurrenceDate!.trim().isNotEmpty)
            ? (CalendarDate.tryParse(a.occurrenceDate!.trim()) ??
                widget.defaultOccurrenceDate)
            : widget.defaultOccurrenceDate;
    _categoryId = a.categoryId;
    _destinationAccountId = a.destinationAccountId;
    _partyId = a.partyId;
    _dueDate = a.dueDate;
    _assignFeeHere = widget.feeCents > 0 && a.feeAssigned;
    _parties = List<PartyModel>.from(widget.parties);
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  String _categoryName() {
    if (_categoryId == null) return 'Select category';
    return widget.categories
            .where((c) => c.id == _categoryId)
            .firstOrNull
            ?.name ??
        'Select category';
  }

  String _destinationName() {
    if (_destinationAccountId == null) return 'Select account';
    return widget.destAccounts
            .where((a) => a.id == _destinationAccountId)
            .firstOrNull
            ?.name ??
        'Select account';
  }

  String _partyName() {
    if (_partyId == null || _partyId!.trim().isEmpty) {
      return 'Leave unassigned';
    }
    return _parties.where((p) => p.id == _partyId).firstOrNull?.name ??
        'Leave unassigned';
  }

  int? get _parsedAmountCents {
    final trimmed = _amountCtrl.text.trim();
    if (trimmed.isEmpty) return null;
    return FinanceSmsParsers.parseSmsAmountToCents(trimmed);
  }

  void _handleSave() {
    final amount = _parsedAmountCents;
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Enter a valid amount greater than zero in ETB.');
      return;
    }
    if (widget.isInitialSplit && amount >= widget.targetTotalCents) {
      setState(() {
        _error =
            'Enter less than ${FinanceUiFormatters.formatEtbCents(widget.targetTotalCents)} so the first allocation keeps a positive amount.';
      });
      return;
    }
    if (_assignFeeHere && widget.feeCents > 0 && amount <= widget.feeCents) {
      setState(() {
        _error =
            'Amount must exceed the ${FinanceUiFormatters.formatEtbCents(widget.feeCents)} transaction fee.';
      });
      return;
    }
    if (_type == SmsSplitAllocationType.personalExpense) {
      if (_categoryId == null || _categoryId!.trim().isEmpty) {
        setState(() => _error = 'Select an expense category.');
        return;
      }
    } else if (_type == SmsSplitAllocationType.transfer) {
      if (_destinationAccountId == null ||
          _destinationAccountId!.trim().isEmpty) {
        setState(() => _error = 'Select a destination account.');
        return;
      }
    }

    final cleanDesc = _descCtrl.text.trim();
    final updated = SmsSplitAllocationModel(
      id: widget.initialAllocation.id,
      type: _type,
      amountCents: amount,
      occurrenceDate: _occurrenceDate.toIsoString(),
      categoryId:
          _type == SmsSplitAllocationType.personalExpense ? _categoryId : null,
      destinationAccountId: _type == SmsSplitAllocationType.transfer
          ? _destinationAccountId
          : null,
      partyId: _type == SmsSplitAllocationType.receivable ? _partyId : null,
      dueDate: _type == SmsSplitAllocationType.receivable ? _dueDate : null,
      description: cleanDesc.isEmpty ? null : cleanDesc,
      feeAssigned: widget.feeCents > 0 && _assignFeeHere,
    );

    Navigator.of(context).pop(
      SmsSplitAllocationSheetResult(
        action: SmsSplitAllocationSheetAction.save,
        allocation: updated,
        assignFeeHere: widget.feeCents > 0 && _assignFeeHere,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final compactRowPadding = EdgeInsets.symmetric(
      horizontal: metrics.spacingMd,
      vertical: metrics.spacingSm,
    );
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final parsed = _parsedAmountCents;
    final netAfterFee =
        (parsed != null && _assignFeeHere && widget.feeCents > 0)
            ? parsed - widget.feeCents
            : null;
    final firstRemaining =
        (widget.isInitialSplit && parsed != null && parsed > 0)
            ? widget.targetTotalCents - parsed
            : null;
    final showRemove = !widget.isNew && widget.canRemove;
    final useSingleActionRow =
        !showRemove || (screenWidth >= 360.0 && textScale < 1.3);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            metrics.spacingMd,
            metrics.spacingXs,
            metrics.spacingSm,
            metrics.spacingXs,
          ),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    widget.sheetTitle,
                    style:
                        DaywellTypography.headline(color: semantic.labelPrimary)
                            .copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              DaywellIconButton(
                icon: DaywellIcons.close,
                tooltip: 'Close',
                semanticLabel: 'Close',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            controller: widget.scrollController,
            padding: EdgeInsets.fromLTRB(
              metrics.spacingMd,
              metrics.spacingXs,
              metrics.spacingMd,
              metrics.spacingMd + bottomInset,
            ),
            children: [
              DaywellSegmentedControl<SmsSplitAllocationType>.finance(
                options: const [
                  DaywellSegmentOption<SmsSplitAllocationType>(
                    key: ValueKey<String>('sms_split_type_expense'),
                    value: SmsSplitAllocationType.personalExpense,
                    label: 'Expense',
                  ),
                  DaywellSegmentOption<SmsSplitAllocationType>(
                    key: ValueKey<String>('sms_split_type_receivable'),
                    value: SmsSplitAllocationType.receivable,
                    label: 'Collect',
                  ),
                  DaywellSegmentOption<SmsSplitAllocationType>(
                    key: ValueKey<String>('sms_split_type_transfer'),
                    value: SmsSplitAllocationType.transfer,
                    label: 'Transfer',
                  ),
                ],
                selectedValue: _type,
                onChanged: (next) {
                  setState(() {
                    _type = next;
                    _error = null;
                    if (next == SmsSplitAllocationType.personalExpense &&
                        _categoryId == null) {
                      _categoryId = widget.categories
                          .where((c) => !c.isArchived && c.type == 'expense')
                          .firstOrNull
                          ?.id;
                    } else if (next == SmsSplitAllocationType.transfer &&
                        _destinationAccountId == null) {
                      _destinationAccountId =
                          widget.destAccounts.firstOrNull?.id;
                    }
                  });
                },
              ),
              SizedBox(height: metrics.spacingCompact),
              DaywellTextField.finance(
                key: const ValueKey<String>('sms_split_sheet_amount_field'),
                controller: _amountCtrl,
                label: _assignFeeHere && widget.feeCents > 0
                    ? 'Allocation total incl. your fee (ETB)'
                    : 'Amount (ETB)',
                hintText: '0.00',
                autofocus: widget.isNew,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() => _error = null),
              ),
              if (firstRemaining != null) ...[
                SizedBox(height: metrics.spacingXs),
                Text(
                  firstRemaining > 0
                      ? 'First allocation will keep ${FinanceUiFormatters.formatEtbCents(firstRemaining)}.'
                      : 'Amount must be less than ${FinanceUiFormatters.formatEtbCents(widget.targetTotalCents)}.',
                  style: DaywellTypography.caption1(
                    color: firstRemaining > 0
                        ? semantic.labelSecondary
                        : semantic.error,
                  ),
                ),
              ],
              if (netAfterFee != null && parsed != null && parsed > 0) ...[
                SizedBox(height: metrics.spacingXs),
                Text(
                  netAfterFee > 0
                      ? (_type == SmsSplitAllocationType.receivable
                          ? 'Person owes ${FinanceUiFormatters.formatEtbCents(netAfterFee)}. Your ${FinanceUiFormatters.formatEtbCents(widget.feeCents)} fee stays your expense.'
                          : 'Principal ${FinanceUiFormatters.formatEtbCents(netAfterFee)} + your fee ${FinanceUiFormatters.formatEtbCents(widget.feeCents)}.')
                      : 'Amount must exceed the ${FinanceUiFormatters.formatEtbCents(widget.feeCents)} fee.',
                  style: DaywellTypography.caption1(
                    color: netAfterFee > 0
                        ? semantic.labelSecondary
                        : semantic.error,
                  ),
                ),
              ],
              SizedBox(height: metrics.spacingCompact),
              DaywellTextField.finance(
                key: const ValueKey<String>('sms_split_sheet_desc_field'),
                controller: _descCtrl,
                label: 'Description (optional)',
                hintText: 'e.g., Groceries, friend\'s share',
                onChanged: (_) => setState(() => _error = null),
              ),
              SizedBox(height: metrics.spacingCompact),
              DaywellGroupedSection.finance(
                children: [
                  DaywellListRow(
                    key: const ValueKey<String>('sms_split_sheet_date_row'),
                    contentPadding: compactRowPadding,
                    title: 'Date',
                    trailingValue: SharedDateFormatter.formatDual(
                      _occurrenceDate,
                      useAmharic: false,
                    ),
                    showChevron: true,
                    onTap: () async {
                      final picked = await FinanceUiFormatters.pickCalendarDate(
                        context,
                        initialDate: _occurrenceDate,
                      );
                      if (picked != null && mounted) {
                        setState(() => _occurrenceDate = picked);
                      }
                    },
                  ),
                  if (_type == SmsSplitAllocationType.personalExpense)
                    DaywellListRow(
                      key: const ValueKey<String>(
                        'sms_split_sheet_category_row',
                      ),
                      contentPadding: compactRowPadding,
                      title: 'Category',
                      trailingValue: _categoryName(),
                      showChevron: true,
                      onTap: () async {
                        final picked = await showSmsCategoryPickerSheet(
                          context: context,
                          title: 'Category',
                          categories: widget.categories,
                          type: 'expense',
                          selectedCategoryId: _categoryId,
                        );
                        if (picked != null && mounted) {
                          setState(() {
                            _categoryId = picked;
                            _error = null;
                          });
                        }
                      },
                    )
                  else if (_type == SmsSplitAllocationType.transfer)
                    DaywellListRow(
                      key: const ValueKey<String>('sms_split_sheet_dest_row'),
                      contentPadding: compactRowPadding,
                      title: 'Destination account',
                      trailingValue: _destinationName(),
                      showChevron: true,
                      onTap: () async {
                        final picked = await showSmsAccountPickerSheet(
                          context: context,
                          title: 'Destination account',
                          accounts: widget.destAccounts,
                          selectedAccountId: _destinationAccountId,
                        );
                        if (picked != null && mounted) {
                          setState(() {
                            _destinationAccountId = picked;
                            _error = null;
                          });
                        }
                      },
                    )
                  else ...[
                    DaywellListRow(
                      key: const ValueKey<String>('sms_split_sheet_person_row'),
                      contentPadding: compactRowPadding,
                      title: 'Person',
                      trailingValue: _partyName(),
                      showChevron: true,
                      onTap: () async {
                        final pickedId = await showSmsPersonPickerSheet(
                          context: context,
                          controller: widget.controller,
                          title: 'Person',
                          activeParties: widget.controller.state.parties
                              .where((p) => !p.isArchived)
                              .toList(growable: false),
                          selectedPartyId: _partyId,
                        );
                        if (pickedId != null && mounted) {
                          setState(() {
                            _partyId = pickedId;
                            _parties = widget.controller.state.parties
                                .where((p) => !p.isArchived)
                                .toList(growable: false);
                          });
                        }
                      },
                    ),
                    DaywellListRow(
                      key: const ValueKey<String>(
                        'sms_split_sheet_due_date_row',
                      ),
                      contentPadding: compactRowPadding,
                      title: 'Due date',
                      trailingValue: () {
                        final rawDue = _dueDate?.trim();
                        if (rawDue == null || rawDue.isEmpty) {
                          return 'Optional';
                        }
                        final parsedDue =
                            SharedDateFormatter.tryParseFlexibleToCalendarDate(
                          rawDue,
                        );
                        return parsedDue != null
                            ? SharedDateFormatter.formatDual(
                                parsedDue,
                                useAmharic: false,
                              )
                            : rawDue;
                      }(),
                      showChevron: true,
                      onTap: () async {
                        final initial = (_dueDate != null
                                ? CalendarDate.tryParse(_dueDate!)
                                : null) ??
                            _occurrenceDate;
                        final picked =
                            await FinanceUiFormatters.pickCalendarDate(
                          context,
                          initialDate: initial,
                        );
                        if (picked != null && mounted) {
                          setState(() => _dueDate = picked.toIsoString());
                        }
                      },
                    ),
                  ],
                  if (widget.feeCents > 0)
                    DaywellSwitchTile.finance(
                      key: const ValueKey<String>('sms_split_sheet_fee_toggle'),
                      title:
                          'Reconcile ${FinanceUiFormatters.formatEtbCents(widget.feeCents)} fee here',
                      subtitle: 'Counts under ${widget.feeCategoryName}',
                      value: _assignFeeHere,
                      onChanged: (v) => setState(() {
                        _assignFeeHere = v;
                        _error = null;
                      }),
                    ),
                ],
              ),
              if (_error != null) ...[
                SizedBox(height: metrics.spacingSm),
                DaywellStatusBanner.financeCompact(
                  key: const ValueKey<String>('sms_split_sheet_error_banner'),
                  tone: DaywellStatusTone.error,
                  message: _error!,
                ),
              ],
            ],
          ),
        ),
        Container(
          key: const ValueKey<String>('sms_split_sheet_pinned_footer'),
          decoration: BoxDecoration(
            color: semantic.groupedElevatedBackground,
            border: Border(
              top: BorderSide(color: semantic.separator, width: hairline),
            ),
          ),
          padding: EdgeInsets.fromLTRB(
            metrics.spacingMd,
            metrics.spacingSm,
            metrics.spacingMd,
            metrics.spacingSm,
          ),
          child: useSingleActionRow
              ? Row(
                  children: [
                    if (showRemove) ...[
                      Expanded(
                        child: DaywellButton.finance(
                          key: const ValueKey<String>(
                            'sms_split_sheet_remove_btn',
                          ),
                          label: 'Remove',
                          variant: DaywellFinanceButtonVariant.destructive,
                          onPressed: () {
                            Navigator.of(context).pop(
                              const SmsSplitAllocationSheetResult(
                                action: SmsSplitAllocationSheetAction.remove,
                              ),
                            );
                          },
                        ),
                      ),
                      SizedBox(width: metrics.spacingSm),
                    ],
                    Expanded(
                      child: DaywellButton.finance(
                        key: const ValueKey<String>(
                          'sms_split_sheet_cancel_btn',
                        ),
                        label: 'Cancel',
                        variant: DaywellFinanceButtonVariant.gray,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                    SizedBox(width: metrics.spacingSm),
                    Expanded(
                      flex: showRemove ? 2 : 1,
                      child: DaywellButton.finance(
                        key: const ValueKey<String>(
                          'sms_split_sheet_save_btn',
                        ),
                        label:
                            widget.isNew ? 'Add allocation' : 'Save allocation',
                        variant: DaywellFinanceButtonVariant.filled,
                        onPressed: _handleSave,
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DaywellButton.finance(
                      key: const ValueKey<String>('sms_split_sheet_save_btn'),
                      label:
                          widget.isNew ? 'Add allocation' : 'Save allocation',
                      variant: DaywellFinanceButtonVariant.filled,
                      fullWidth: true,
                      onPressed: _handleSave,
                    ),
                    SizedBox(height: metrics.spacingXs),
                    Row(
                      children: [
                        if (showRemove) ...[
                          Expanded(
                            child: DaywellButton.finance(
                              key: const ValueKey<String>(
                                'sms_split_sheet_remove_btn',
                              ),
                              label: 'Remove',
                              variant: DaywellFinanceButtonVariant.destructive,
                              onPressed: () {
                                Navigator.of(context).pop(
                                  const SmsSplitAllocationSheetResult(
                                    action:
                                        SmsSplitAllocationSheetAction.remove,
                                  ),
                                );
                              },
                            ),
                          ),
                          SizedBox(width: metrics.spacingSm),
                        ],
                        Expanded(
                          child: DaywellButton.finance(
                            key: const ValueKey<String>(
                              'sms_split_sheet_cancel_btn',
                            ),
                            label: 'Cancel',
                            variant: DaywellFinanceButtonVariant.gray,
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}
