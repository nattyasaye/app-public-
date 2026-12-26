import 'dart:async';

import 'package:flutter/material.dart';

import '../../../application/finance/finance_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/finance_contracts.dart';
import '../../screens/finance/finance_formatters.dart';
import '../shared_ui_widgets.dart';
import 'finance_modal_theme.dart';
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
  final int? principalCents;
  final bool assignFeeHere;

  const SmsSplitAllocationSheetResult({
    required this.action,
    this.allocation,
    this.principalCents,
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

/// Horizontal swipeable principal-only SMS split card rail used by
/// `SmsTransactionReviewScreen`.
///
/// Displays each allocation's **principal amount only** inside a native Flutter
/// [PageView.builder] with peeking adjacent cards (`viewportFraction: 0.86`),
/// compact position dots, a single `"Fee included"` badge on the fee-bearing
/// card, and `"Auto-calculated"` on the final card when 3–4 splits are active.
///
/// Horizontal gestures are handled exclusively by the [PageView] with no nested
/// vertical scrollables inside cards, so vertical scrolling and horizontal
/// swiping never fight each other.
class SmsVerticalSplitEditor extends StatefulWidget {
  final String draftId;
  final List<SmsSplitAllocationModel> allocations;
  final SmsSplitValidationResult validation;
  final int feeCents;
  final bool feeIncludedInSmsAmount;
  final String feeCategoryName;
  final int smsTotalCents;
  final int totalOutflowCents;
  final int? principalTotalCents;
  final int selectedIndex;
  final ValueChanged<int>? onSelectedIndexChanged;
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
    this.principalTotalCents,
    this.selectedIndex = 0,
    this.onSelectedIndexChanged,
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

  @override
  State<SmsVerticalSplitEditor> createState() => _SmsVerticalSplitEditorState();
}

class _SmsVerticalSplitEditorState extends State<SmsVerticalSplitEditor> {
  static const double _cardViewportFraction = 0.86;

  late PageController _pageController;
  late int _currentIndex;

  int get _clampedSelectedIndex {
    if (widget.allocations.isEmpty) return 0;
    return widget.selectedIndex.clamp(0, widget.allocations.length - 1);
  }

  @override
  void initState() {
    super.initState();
    _currentIndex = _clampedSelectedIndex;
    _pageController = PageController(
      initialPage: _currentIndex,
      viewportFraction: _cardViewportFraction,
    );
  }

  @override
  void didUpdateWidget(covariant SmsVerticalSplitEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextClamped = _clampedSelectedIndex;
    if (oldWidget.draftId != widget.draftId) {
      _currentIndex = nextClamped;
      if (_pageController.hasClients) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_pageController.hasClients) return;
          _pageController.jumpToPage(_currentIndex);
        });
      } else {
        _pageController.dispose();
        _pageController = PageController(
          initialPage: _currentIndex,
          viewportFraction: _cardViewportFraction,
        );
      }
      return;
    }
    if (oldWidget.allocations.length < 2 && widget.allocations.length >= 2) {
      _currentIndex = nextClamped;
      _pageController.dispose();
      _pageController = PageController(
        initialPage: _currentIndex,
        viewportFraction: _cardViewportFraction,
      );
      return;
    }
    final parentChangedIndex = oldWidget.selectedIndex != widget.selectedIndex;
    final currentOutOfRange = _currentIndex >= widget.allocations.length;
    if (currentOutOfRange ||
        (parentChangedIndex && nextClamped != _currentIndex)) {
      _currentIndex = nextClamped;
      if (_pageController.hasClients && widget.allocations.isNotEmpty) {
        final target = _currentIndex;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_pageController.hasClients) return;
          final currentPage = _pageController.page?.round();
          if (currentPage != target) {
            _pageController.animateToPage(
              target,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
            );
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToPage(int index) {
    if (widget.allocations.isEmpty) return;
    final target = index.clamp(0, widget.allocations.length - 1);
    if (target != _currentIndex) {
      setState(() => _currentIndex = target);
      widget.onSelectedIndexChanged?.call(target);
    }
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  int get _effectivePrincipalTotalCents {
    if (widget.principalTotalCents != null) {
      return widget.principalTotalCents!;
    }
    final derived =
        widget.totalOutflowCents - (widget.feeCents > 0 ? widget.feeCents : 0);
    return derived > 0 ? derived : 0;
  }

  String _contextLabel(SmsSplitAllocationModel row) {
    if (row.type == SmsSplitAllocationType.personalExpense) {
      final cat =
          widget.categories.where((c) => c.id == row.categoryId).firstOrNull;
      return cat?.name ?? 'Select category';
    }
    if (row.type == SmsSplitAllocationType.transfer) {
      final dest = widget.destAccounts
          .where((a) => a.id == row.destinationAccountId)
          .firstOrNull;
      if (dest == null) return 'Select destination account';
      if (widget.sourceAccountName != null &&
          widget.sourceAccountName!.isNotEmpty) {
        return '${widget.sourceAccountName} → ${dest.name}';
      }
      return 'To ${dest.name}';
    }
    final person = widget.parties.where((p) => p.id == row.partyId).firstOrNull;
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

  String _cardDescription(SmsSplitAllocationModel row) {
    final desc = row.description?.trim();
    if (desc != null && desc.isNotEmpty) return desc;
    return '';
  }

  String? _rowIssue(SmsSplitAllocationModel row, int principalCents) {
    if (principalCents <= 0) {
      return 'Principal must be greater than zero.';
    }
    if (row.type == SmsSplitAllocationType.personalExpense) {
      final catId = row.categoryId?.trim();
      if (catId == null || catId.isEmpty) return 'Select a category.';
      final cat = widget.categories.where((c) => c.id == catId).firstOrNull;
      if (cat == null) return 'Category not found.';
      if (cat.isArchived) return 'Category "${cat.name}" is archived.';
      if (cat.type != 'expense') return 'Select an expense category.';
    } else if (row.type == SmsSplitAllocationType.transfer) {
      final destId = row.destinationAccountId?.trim();
      if (destId == null || destId.isEmpty) {
        return 'Select a destination account.';
      }
      final dest = widget.destAccounts.where((a) => a.id == destId).firstOrNull;
      if (dest == null) return 'Select an active ETB destination account.';
    } else {
      final partyId = row.partyId?.trim();
      if (partyId != null && partyId.isNotEmpty) {
        final party = widget.parties.where((p) => p.id == partyId).firstOrNull;
        if (party != null && party.isArchived) {
          return 'Person "${party.name}" is archived.';
        }
      }
    }
    return null;
  }

  double _resolveRailHeight(
    BuildContext context, {
    required bool hasAnyIssue,
    required bool hasAnyFeeBadge,
    required bool hasAnyAutoCalculatedBadge,
  }) {
    final size = MediaQuery.sizeOf(context);
    final textScale =
        MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 2.0);
    // Target ~18–22% of viewport height on standard phones while ensuring zero
    // overflow under narrow widths or large accessibility text scales.
    final baseViewportHeight = (size.height * 0.20).clamp(148.0, 192.0);
    final issueExtra = hasAnyIssue ? 24.0 : 0.0;
    final badgeCount =
        (hasAnyFeeBadge ? 1 : 0) + (hasAnyAutoCalculatedBadge ? 1 : 0);
    final badgeExtra =
        textScale > 1.3 ? badgeCount * (textScale - 1.0) * 38.0 : 0.0;
    final scaledExtra = (textScale - 1.0) * 86.0;
    return baseViewportHeight + issueExtra + badgeExtra + scaledExtra;
  }

  /// Filters out ordinary arithmetic total-mismatch or manual fee-assignment
  /// errors because the principal-only editor auto-balances totals and fee
  /// ownership. Only genuine data-integrity errors remain visible here.
  List<String> _crossAllocationErrors(List<int> principals) {
    if (widget.validation.errors.isEmpty) return const <String>[];
    final rowPrefix = RegExp(r'^Portion (\d+):');
    bool isOrdinaryBalanceOrFeeError(String msg) {
      final lower = msg.toLowerCase();
      return lower.contains('must be allocated before approval') ||
          lower.contains('exceeds bank deduction') ||
          lower.contains('which portion covers the bank transfer fee') ||
          lower.contains('only one split portion can cover');
    }

    return [
      for (final err in widget.validation.errors)
        if (!isOrdinaryBalanceOrFeeError(err) &&
            (() {
              final match = rowPrefix.firstMatch(err);
              if (match == null) return true;
              final idx = int.tryParse(match.group(1) ?? '');
              if (idx == null || idx < 1 || idx > widget.allocations.length) {
                return true;
              }
              return _rowIssue(
                    widget.allocations[idx - 1],
                    principals[idx - 1],
                  ) ==
                  null;
            }()))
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
          'Add another allocation or switch this transaction explicitly before '
          'approving.',
      actionLabel:
          widget.onConvertSingleAllocation != null ? convertLabel : null,
      onActionPressed: widget.onConvertSingleAllocation,
    );
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final count = widget.allocations.length;
    if (count == 0) return const SizedBox.shrink();

    final countLabel = count == 1 ? '1 allocation' : '$count allocations';
    final isSingleNonExpense = count == 1 &&
        widget.allocations.first.type != SmsSplitAllocationType.personalExpense;
    final safeIndex = _currentIndex.clamp(0, count - 1);
    final atMaxSplits = count >= FinanceSmsParsers.maxSmsSplitAllocations;
    final principals = [
      for (final row in widget.allocations)
        FinanceSmsParsers.extractSplitPrincipalCents(row, widget.feeCents),
    ];
    final hasAnyIssue = [
      for (var i = 0; i < count; i++)
        _rowIssue(widget.allocations[i], principals[i]) != null,
    ].any((hasErr) => hasErr);
    final crossErrors = _crossAllocationErrors(principals);
    final feeOwnerIndex = FinanceSmsParsers.findSplitFeeOwnerIndex(
      widget.allocations,
      widget.feeCents,
    );
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final hasAnyFeeBadge = widget.feeCents > 0 && feeOwnerIndex >= 0;
    final hasAnyAutoCalculatedBadge = count >= 3;
    final railHeight = _resolveRailHeight(
      context,
      hasAnyIssue: hasAnyIssue,
      hasAnyFeeBadge: hasAnyFeeBadge,
      hasAnyAutoCalculatedBadge: hasAnyAutoCalculatedBadge,
    );

    final headerLabel = Text(
      'Split transaction · $countLabel',
      style: DaywellTypography.footnote(
        color: semantic.labelSecondary,
      ).copyWith(fontWeight: FontWeight.w600),
    );
    final cancelButton = DaywellButton.finance(
      key: const ValueKey<String>('sms_split_cancel_btn'),
      label: 'Cancel split',
      variant: DaywellFinanceButtonVariant.plain,
      size: DaywellFinanceButtonSize.small,
      onPressed: widget.onCancelSplit,
    );
    final principalTotalLabel = Text(
      'Principal total: '
      '${FinanceUiFormatters.formatEtbCents(_effectivePrincipalTotalCents)}',
      style: DaywellTypography.withTabularFigures(
        DaywellTypography.caption1(color: semantic.labelSecondary),
      ).copyWith(fontWeight: FontWeight.w500),
    );
    final addSplitButton = DaywellButton.finance(
      key: const ValueKey<String>('sms_split_add_allocation_btn'),
      label: atMaxSplits ? 'Max 4 splits' : '+ Add split',
      variant: DaywellFinanceButtonVariant.tinted,
      size: DaywellFinanceButtonSize.small,
      onPressed: atMaxSplits ? null : widget.onAddAllocation,
    );

    Widget buildResponsiveActionRow({
      required Widget leading,
      required Widget action,
    }) {
      return LayoutBuilder(
        builder: (BuildContext rowContext, BoxConstraints constraints) {
          final bool stackVertically =
              textScale > 1.3 || constraints.maxWidth < 300.0;
          if (stackVertically) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                leading,
                SizedBox(height: metrics.spacingXxs),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: action,
                ),
              ],
            );
          }
          final double maxActionWidth =
              (constraints.maxWidth - 96.0 - metrics.spacingSm)
                  .clamp(0.0, constraints.maxWidth);
          return Row(
            children: [
              Expanded(child: leading),
              SizedBox(width: metrics.spacingSm),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxActionWidth),
                child: action,
              ),
            ],
          );
        },
      );
    }

    return Column(
      key: ValueKey<String>('sms_vertical_split_section_${widget.draftId}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.undoSnapshot != null && widget.onUndoRemoval != null) ...[
          DaywellStatusBanner.financeCompact(
            key: const ValueKey<String>('sms_split_undo_banner'),
            tone: DaywellStatusTone.info,
            message: 'Removed "${widget.undoSnapshot!.label}".',
            actionLabel: 'Undo',
            onActionPressed: widget.onUndoRemoval,
            onDismiss: widget.onDismissUndo,
          ),
          SizedBox(height: metrics.spacingSm),
        ],
        if (isSingleNonExpense) ...[
          _buildSingleSpecialBanner(context, widget.allocations.first),
          SizedBox(height: metrics.spacingSm),
        ],
        Padding(
          padding: EdgeInsets.symmetric(horizontal: metrics.spacingXxs),
          child: buildResponsiveActionRow(
            leading: headerLabel,
            action: cancelButton,
          ),
        ),
        SizedBox(height: metrics.spacingXxs),
        if (count == 1)
          SizedBox(
            height: railHeight,
            child: _buildSplitCard(
              context,
              index: 0,
              row: widget.allocations[0],
              principalCents: principals[0],
              isAutoCalculated: false,
              bearsFee: widget.feeCents > 0 && feeOwnerIndex == 0,
              isSelected: true,
              totalCount: count,
            ),
          )
        else ...[
          SizedBox(
            height: railHeight,
            child: PageView.builder(
              key: ValueKey<String>('sms_split_pageview_${widget.draftId}'),
              controller: _pageController,
              scrollDirection: Axis.horizontal,
              physics: const PageScrollPhysics(),
              itemCount: count,
              onPageChanged: (page) {
                if (!mounted) return;
                setState(() => _currentIndex = page);
                widget.onSelectedIndexChanged?.call(page);
              },
              itemBuilder: (pageContext, index) {
                final row = widget.allocations[index];
                final isAutoCalc = count >= 3 && index == count - 1;
                final bearsFee = widget.feeCents > 0 && feeOwnerIndex == index;
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: metrics.spacingXxs),
                  child: _buildSplitCard(
                    pageContext,
                    index: index,
                    row: row,
                    principalCents: principals[index],
                    isAutoCalculated: isAutoCalc,
                    bearsFee: bearsFee,
                    isSelected: index == safeIndex,
                    totalCount: count,
                  ),
                );
              },
            ),
          ),
          SizedBox(height: metrics.spacingXs),
          _buildPositionIndicator(
            context,
            safeIndex: safeIndex,
            count: count,
            semantic: semantic,
            metrics: metrics,
          ),
        ],
        SizedBox(height: metrics.spacingXs),
        buildResponsiveActionRow(
          leading: principalTotalLabel,
          action: addSplitButton,
        ),
        if (widget.feeCents > 0) ...[
          SizedBox(height: metrics.spacingXxs),
          Text(
            'Fee (${FinanceUiFormatters.formatEtbCents(widget.feeCents)}) '
            'stays your expense (${widget.feeCategoryName}).',
            style: DaywellTypography.caption1(
              color: semantic.labelSecondary,
            ),
          ),
        ],
        if (!widget.validation.isValid && crossErrors.isNotEmpty) ...[
          SizedBox(height: metrics.spacingSm),
          DaywellStatusBanner.financeCompact(
            key: const ValueKey<String>('sms_split_validation_banner'),
            tone: DaywellStatusTone.error,
            message: crossErrors.join(' '),
          ),
        ],
      ],
    );
  }

  Widget _buildPositionIndicator(
    BuildContext context, {
    required int safeIndex,
    required int count,
    required DaywellSemanticColors semantic,
    required DaywellLayoutMetrics metrics,
  }) {
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: metrics.spacingXxs,
      children: [
        Padding(
          padding: EdgeInsets.only(right: metrics.spacingXs),
          child: Text(
            '${safeIndex + 1} of $count',
            key: ValueKey<String>('sms_split_position_label_${widget.draftId}'),
            style: DaywellTypography.withTabularFigures(
              DaywellTypography.caption1(color: semantic.labelSecondary),
            ).copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        for (var i = 0; i < count; i++)
          Semantics(
            button: true,
            selected: i == safeIndex,
            label: 'Allocation ${i + 1} of $count',
            child: InkWell(
              key: ValueKey<String>('sms_split_indicator_$i'),
              borderRadius: BorderRadius.circular(metrics.smallRadius),
              onTap: () => _goToPage(i),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: 48.0,
                  minHeight: 48.0,
                ),
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: i == safeIndex ? 18.0 : 7.0,
                    height: 7.0,
                    decoration: BoxDecoration(
                      color: i == safeIndex
                          ? semantic.tint
                          : semantic.opaqueSeparator,
                      borderRadius: BorderRadius.circular(4.0),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSplitCard(
    BuildContext context, {
    required int index,
    required SmsSplitAllocationModel row,
    required int principalCents,
    required bool isAutoCalculated,
    required bool bearsFee,
    required bool isSelected,
    required int totalCount,
  }) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final typeLabel = smsSplitAllocationTypeLabel(row.type);
    final ctxLabel = _contextLabel(row);
    final desc = _cardDescription(row);
    final issue = _rowIssue(row, principalCents);
    final amountText = FinanceUiFormatters.formatEtbCents(principalCents);

    final tone = isAutoCalculated
        ? FinanceAmountTone.neutral
        : switch (row.type) {
            SmsSplitAllocationType.personalExpense => FinanceAmountTone.expense,
            SmsSplitAllocationType.receivable => FinanceAmountTone.neutral,
            SmsSplitAllocationType.transfer => FinanceAmountTone.transfer,
          };

    return Semantics(
      button: true,
      label: 'Split ${index + 1} of $totalCount, $typeLabel, $amountText'
          '${bearsFee ? ', fee included' : ''}'
          '${isAutoCalculated ? ', auto-calculated' : ''}',
      child: Material(
        color: isAutoCalculated
            ? semantic.groupedBackground
            : semantic.groupedSecondaryBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(metrics.cardRadius),
          side: BorderSide(
            color: issue != null
                ? semantic.error
                : (isSelected ? semantic.tint : semantic.separator),
            width: isSelected ? hairline * 2.0 : hairline,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey<String>('sms_split_row_${widget.draftId}_${row.id}'),
          onTap: () {
            _currentIndex = index;
            widget.onSelectedIndexChanged?.call(index);
            widget.onEditAllocation(index);
          },
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: metrics.spacingMd,
              vertical: metrics.spacingSm,
            ),
            child: LayoutBuilder(
              builder: (BuildContext cardContext, BoxConstraints constraints) {
                final textScale =
                    MediaQuery.textScalerOf(cardContext).scale(1.0);
                final bool stackBadges =
                    textScale > 1.3 || constraints.maxWidth < 220.0;
                final double maxInlineBadgeWidth = (constraints.maxWidth * 0.65)
                    .clamp(0.0, constraints.maxWidth);

                final Widget cardHeaderTitle = Text(
                  'Split ${index + 1} · $typeLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DaywellTypography.caption1(
                    color: semantic.labelSecondary,
                  ).copyWith(fontWeight: FontWeight.w600),
                );
                final Widget? autoCalculatedBadge = isAutoCalculated
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            DaywellIcons.lock,
                            size: DaywellIconSize.xs,
                            color: semantic.labelTertiary,
                          ),
                          SizedBox(width: metrics.spacingXxs),
                          Flexible(
                            child: Text(
                              'Auto-calculated',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: DaywellTypography.caption2(
                                color: semantic.tint,
                              ).copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      )
                    : null;

                final Widget amountWidget = FinanceAmountText(
                  text: amountText,
                  tone: tone,
                  isMuted: isAutoCalculated,
                  maxLines: 1,
                );
                final Widget? feeBadge = bearsFee
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            DaywellIcons.check,
                            size: DaywellIconSize.xs,
                            color: semantic.tint,
                          ),
                          SizedBox(width: metrics.spacingXxs),
                          Flexible(
                            child: Text(
                              'Fee included',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: DaywellTypography.caption2(
                                color: semantic.labelSecondary,
                              ).copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      )
                    : null;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (autoCalculatedBadge != null && stackBadges)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          cardHeaderTitle,
                          SizedBox(height: metrics.spacingXxs),
                          autoCalculatedBadge,
                        ],
                      )
                    else
                      Row(
                        children: [
                          Expanded(child: cardHeaderTitle),
                          if (autoCalculatedBadge != null) ...[
                            SizedBox(width: metrics.spacingXs),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: maxInlineBadgeWidth,
                              ),
                              child: autoCalculatedBadge,
                            ),
                          ],
                        ],
                      ),
                    if (feeBadge != null && stackBadges)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          amountWidget,
                          SizedBox(height: metrics.spacingXxs),
                          feeBadge,
                        ],
                      )
                    else
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(child: amountWidget),
                          if (feeBadge != null) ...[
                            SizedBox(width: metrics.spacingXs),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: maxInlineBadgeWidth,
                              ),
                              child: feeBadge,
                            ),
                          ],
                        ],
                      ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          ctxLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DaywellTypography.subhead(
                            color: semantic.labelPrimary,
                          ).copyWith(fontWeight: FontWeight.w600),
                        ),
                        if (desc.isNotEmpty)
                          Text(
                            desc,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DaywellTypography.caption1(
                              color: semantic.labelSecondary,
                            ),
                          ),
                        if (issue != null)
                          Text(
                            issue,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DaywellTypography.caption2(
                              color: semantic.error,
                            ).copyWith(fontWeight: FontWeight.w600),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Focused modal sheet to add or edit a single SMS split allocation using
/// **principal-only** entry and one mutually exclusive `"Include transaction
/// fee"` toggle.
Future<SmsSplitAllocationSheetResult?> showSmsSplitAllocationSheet(
  BuildContext context, {
  required FinanceController controller,
  required String draftId,
  required bool isNew,
  bool isInitialSplit = false,
  required SmsSplitAllocationModel initialAllocation,
  required int initialPrincipalCents,
  required int allocationIndex,
  required int totalAllocations,
  required int principalTotalCents,
  required int maxEditablePrincipalCents,
  required bool isAutoCalculatedFinal,
  required bool isOnlyFeeOwner,
  required int feeCents,
  required String feeCategoryName,
  String? sourceAccountName,
  int? otherEditablePrincipalsCents,
  required CalendarDate defaultOccurrenceDate,
  required List<TransactionCategoryModel> categories,
  required List<AccountModel> destAccounts,
  required List<PartyModel> parties,
  required bool canRemove,
}) {
  final sheetTitle = isInitialSplit
      ? 'Split into second transaction'
      : (isNew ? 'Add allocation' : 'Edit Split ${allocationIndex + 1}');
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
      initialPrincipalCents: initialPrincipalCents,
      allocationIndex: allocationIndex,
      totalAllocations: totalAllocations,
      principalTotalCents: principalTotalCents,
      maxEditablePrincipalCents: maxEditablePrincipalCents,
      isAutoCalculatedFinal: isAutoCalculatedFinal,
      isOnlyFeeOwner: isOnlyFeeOwner,
      feeCents: feeCents,
      feeCategoryName: feeCategoryName,
      sourceAccountName: sourceAccountName,
      otherEditablePrincipalsCents: otherEditablePrincipalsCents,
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
  final int initialPrincipalCents;
  final int allocationIndex;
  final int totalAllocations;
  final int principalTotalCents;
  final int maxEditablePrincipalCents;
  final bool isAutoCalculatedFinal;
  final bool isOnlyFeeOwner;
  final int feeCents;
  final String feeCategoryName;
  final String? sourceAccountName;
  final int? otherEditablePrincipalsCents;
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
    required this.initialPrincipalCents,
    required this.allocationIndex,
    required this.totalAllocations,
    required this.principalTotalCents,
    required this.maxEditablePrincipalCents,
    required this.isAutoCalculatedFinal,
    required this.isOnlyFeeOwner,
    required this.feeCents,
    required this.feeCategoryName,
    this.sourceAccountName,
    this.otherEditablePrincipalsCents,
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
  late bool _includeFee;
  late List<PartyModel> _parties;
  String? _amountError;
  String? _error;
  String? _feeHint;

  @override
  void initState() {
    super.initState();
    final a = widget.initialAllocation;
    _type = a.type;
    _amountCtrl = TextEditingController(
      text: widget.initialPrincipalCents > 0
          ? FinanceUiFormatters.formatCentsAsInput(widget.initialPrincipalCents)
          : '',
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
    _includeFee = widget.feeCents > 0 && a.feeAssigned;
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

  int? get _parsedPrincipalCents {
    if (widget.isAutoCalculatedFinal) {
      return widget.initialPrincipalCents;
    }
    final trimmed = _amountCtrl.text.trim();
    if (trimmed.isEmpty) return null;
    return FinanceSmsParsers.parseSmsAmountToCents(trimmed);
  }

  String? _validatePrincipalInput({
    required String raw,
    required int? principal,
    required bool allowEmpty,
  }) {
    if (widget.isAutoCalculatedFinal) return null;
    if (allowEmpty && raw.trim().isEmpty) return null;
    if (principal == null || principal <= 0) {
      return 'Enter a principal amount greater than zero.';
    }
    if (principal >= widget.principalTotalCents) {
      return 'Amount must be less than the available principal.';
    }
    if (widget.totalAllocations >= 3 &&
        principal > widget.maxEditablePrincipalCents) {
      final maxLabel = FinanceUiFormatters.formatEtbCents(
        widget.maxEditablePrincipalCents,
      );
      return widget.maxEditablePrincipalCents > 0
          ? 'Amount must be less than the available principal (max $maxLabel).'
          : 'Amount must be less than the available principal.';
    }
    return null;
  }

  Future<void> _handleSave() async {
    final principal = _parsedPrincipalCents;
    final amountError = _validatePrincipalInput(
      raw: _amountCtrl.text,
      principal: principal,
      allowEmpty: false,
    );
    if (amountError != null) {
      setState(() {
        _amountError = amountError;
        _error = null;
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

    // Exact confirmation dialog when editing Split 2's principal in a 2-split.
    final isTwoSplitSecondEdit = !widget.isInitialSplit &&
        !widget.isNew &&
        widget.totalAllocations == 2 &&
        widget.allocationIndex == 1 &&
        principal != null &&
        principal != widget.initialPrincipalCents;

    if (isTwoSplitSecondEdit) {
      final recalculatedSplit1 = widget.principalTotalCents - principal;
      final newValText = FinanceUiFormatters.formatEtbCents(principal);
      final recalcText = FinanceUiFormatters.formatEtbCents(recalculatedSplit1);
      final totalText = FinanceUiFormatters.formatCentsAsInput(
        widget.principalTotalCents,
      );
      final confirmed = await showFinanceConfirmationDialog(
        context,
        title: 'Update Split 1?',
        message: 'Changing Split 2 to $newValText will update Split 1 to '
            '$recalcText so the total equals $totalText ETB.',
        cancelLabel: 'Cancel',
        confirmLabel: 'Confirm',
      );
      if (!mounted) return;
      if (!confirmed) {
        final origText = FinanceUiFormatters.formatCentsAsInput(
          widget.initialPrincipalCents,
        );
        _amountCtrl.value = TextEditingValue(
          text: origText,
          selection: TextSelection.collapsed(offset: origText.length),
        );
        setState(() {
          _amountError = null;
          _error = null;
        });
        return;
      }
    }

    final resolvedPrincipal = principal ?? widget.initialPrincipalCents;
    final carriesFee = widget.feeCents > 0 && _includeFee;
    final cleanDesc = _descCtrl.text.trim();
    final updated = SmsSplitAllocationModel(
      id: widget.initialAllocation.id,
      type: _type,
      amountCents: resolvedPrincipal + (carriesFee ? widget.feeCents : 0),
      occurrenceDate: _occurrenceDate.toIsoString(),
      categoryId:
          _type == SmsSplitAllocationType.personalExpense ? _categoryId : null,
      destinationAccountId: _type == SmsSplitAllocationType.transfer
          ? _destinationAccountId
          : null,
      partyId: _type == SmsSplitAllocationType.receivable ? _partyId : null,
      dueDate: _type == SmsSplitAllocationType.receivable ? _dueDate : null,
      description: cleanDesc.isEmpty ? null : cleanDesc,
      feeAssigned: carriesFee,
    );

    Navigator.of(context).pop(
      SmsSplitAllocationSheetResult(
        action: SmsSplitAllocationSheetAction.save,
        allocation: updated,
        principalCents: resolvedPrincipal,
        assignFeeHere: carriesFee,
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
    final parsed = _parsedPrincipalCents;

    final int? siblingPreviewCents = (!widget.isAutoCalculatedFinal &&
            parsed != null &&
            parsed > 0 &&
            (widget.isInitialSplit ||
                (widget.totalAllocations == 2 && widget.allocationIndex == 0)))
        ? widget.principalTotalCents - parsed
        : null;

    final int? otherEditableCents = widget.otherEditablePrincipalsCents ??
        (widget.totalAllocations >= 3 && widget.maxEditablePrincipalCents > 0
            ? (widget.principalTotalCents -
                widget.maxEditablePrincipalCents -
                1)
            : null);
    final int? autoFinalPreviewCents = (!widget.isAutoCalculatedFinal &&
            widget.totalAllocations >= 3 &&
            parsed != null &&
            parsed > 0 &&
            otherEditableCents != null)
        ? widget.principalTotalCents - otherEditableCents - parsed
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
              if (widget.isAutoCalculatedFinal)
                DaywellGroupedSection.finance(
                  key: const ValueKey<String>('sms_split_auto_calculated_box'),
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: metrics.spacingMd,
                        vertical: metrics.spacingSm,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Principal amount',
                                  style: DaywellTypography.caption1(
                                    color: semantic.labelSecondary,
                                  ).copyWith(fontWeight: FontWeight.w500),
                                ),
                              ),
                              Text(
                                'Auto-calculated',
                                style: DaywellTypography.caption2(
                                  color: semantic.tint,
                                ).copyWith(fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                          SizedBox(height: metrics.spacingXxs),
                          FinanceAmountText(
                            text: FinanceUiFormatters.formatEtbCents(
                              widget.initialPrincipalCents,
                            ),
                            tone: widget.initialPrincipalCents > 0
                                ? FinanceAmountTone.neutral
                                : FinanceAmountTone.expense,
                          ),
                          SizedBox(height: metrics.spacingXxs),
                          Text(
                            'Remaining principal from the other allocations.',
                            style: DaywellTypography.caption1(
                              color: semantic.labelSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              else ...[
                DaywellTextField.finance(
                  key: const ValueKey<String>('sms_split_sheet_amount_field'),
                  controller: _amountCtrl,
                  label: 'Principal amount (ETB)',
                  hintText: '0.00',
                  errorText: _amountError,
                  autofocus: widget.isNew,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (value) => setState(() {
                    final parsedNext = value.trim().isEmpty
                        ? null
                        : FinanceSmsParsers.parseSmsAmountToCents(value.trim());
                    _amountError = _validatePrincipalInput(
                      raw: value,
                      principal: parsedNext,
                      allowEmpty: true,
                    );
                    _error = null;
                  }),
                ),
                if (siblingPreviewCents != null && _amountError == null) ...[
                  SizedBox(height: metrics.spacingXs),
                  Text(
                    siblingPreviewCents > 0
                        ? (widget.isInitialSplit
                            ? 'Split 1 will be '
                                '${FinanceUiFormatters.formatEtbCents(siblingPreviewCents)}.'
                            : 'Split 2 will update to '
                                '${FinanceUiFormatters.formatEtbCents(siblingPreviewCents)}.')
                        : 'Amount must be less than the available principal.',
                    style: DaywellTypography.caption1(
                      color: siblingPreviewCents > 0
                          ? semantic.labelSecondary
                          : semantic.error,
                    ),
                  ),
                ],
                if (autoFinalPreviewCents != null && _amountError == null) ...[
                  SizedBox(height: metrics.spacingXs),
                  Text(
                    autoFinalPreviewCents > 0
                        ? 'Split ${widget.totalAllocations} will update to '
                            '${FinanceUiFormatters.formatEtbCents(autoFinalPreviewCents)}.'
                        : 'Amount must be less than the available principal.',
                    style: DaywellTypography.caption1(
                      color: autoFinalPreviewCents > 0
                          ? semantic.labelSecondary
                          : semantic.error,
                    ),
                  ),
                ],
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
                  if (widget.sourceAccountName != null &&
                      widget.sourceAccountName!.trim().isNotEmpty)
                    DaywellListRow(
                      key:
                          const ValueKey<String>('sms_split_sheet_account_row'),
                      contentPadding: compactRowPadding,
                      title: 'Account',
                      trailingValue: widget.sourceAccountName!.trim(),
                    ),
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
                      title: 'Include transaction fee',
                      subtitle:
                          'Stays your expense (${widget.feeCategoryName})',
                      value: _includeFee,
                      onChanged: (v) {
                        if (!v && widget.isOnlyFeeOwner) {
                          setState(() {
                            _includeFee = true;
                            _feeHint = 'One allocation must include the fee. '
                                'Turn this on in another allocation to move it.';
                          });
                          return;
                        }
                        setState(() {
                          _includeFee = v;
                          _feeHint = null;
                          _error = null;
                        });
                      },
                    ),
                ],
              ),
              if (_feeHint != null) ...[
                SizedBox(height: metrics.spacingXs),
                Text(
                  _feeHint!,
                  key: const ValueKey<String>('sms_split_sheet_fee_hint'),
                  style: DaywellTypography.caption1(
                    color: semantic.labelSecondary,
                  ),
                ),
              ],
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
                        onPressed: () => unawaited(_handleSave()),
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
                      onPressed: () => unawaited(_handleSave()),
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
