import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/finance_contracts.dart';
import '../../screens/finance/finance_formatters.dart';
import '../shared_ui_widgets.dart';
import 'finance_modal_theme.dart';

/// **Legacy compatibility widget (Stage 2D):** The canonical full-screen and
/// embedded SMS review screen (`SmsTransactionReviewScreen`) now uses
/// `SmsVerticalSplitEditor` (`sms_vertical_split_editor.dart`). This file is
/// retained solely for the legacy `modalSheet` inline editor in
/// `finance_sms_drafts_sheet.dart` and existing Stage 1 / carousel regression
/// tests (`showFinanceSmsSplitPortionSheet`, `FinanceSmsSplitCarousel`).
///
/// Accessible swipeable card carousel for reviewing and inspecting SMS split
/// allocations without rendering every expanded form vertically.
///
/// Horizontal swiping only changes the visible split card and never approves,
/// dismisses, deletes, or edits any accounting values.
class FinanceSmsSplitCarousel extends StatefulWidget {
  final String draftId;
  final List<SmsSplitAllocationModel> allocations;
  final int feeCents;
  final String feeCategoryName;
  final bool finalPortionManualOverride;
  final String? sourceAccountName;
  final CalendarDate defaultOccurrenceDate;
  final List<TransactionCategoryModel> categories;
  final List<AccountModel> destAccounts;
  final List<PartyModel> parties;
  final int selectedIndex;
  final ValueChanged<int> onSelectedIndexChanged;
  final ValueChanged<int> onInspectEdit;
  final ValueChanged<int> onQuickAssignFee;

  const FinanceSmsSplitCarousel({
    super.key,
    required this.draftId,
    required this.allocations,
    required this.feeCents,
    required this.feeCategoryName,
    required this.finalPortionManualOverride,
    this.sourceAccountName,
    required this.defaultOccurrenceDate,
    required this.categories,
    required this.destAccounts,
    required this.parties,
    required this.selectedIndex,
    required this.onSelectedIndexChanged,
    required this.onInspectEdit,
    required this.onQuickAssignFee,
  });

  @override
  State<FinanceSmsSplitCarousel> createState() =>
      _FinanceSmsSplitCarouselState();
}

class _FinanceSmsSplitCarouselState extends State<FinanceSmsSplitCarousel> {
  late PageController _pageController;
  late int _currentIndex;
  final Map<String, double> _measuredHeights = <String, double>{};

  String _heightKey(String rowId) => '${widget.draftId}::$rowId';

  int get _clampedSelectedIndex {
    if (widget.allocations.isEmpty) return 0;
    return widget.selectedIndex.clamp(0, widget.allocations.length - 1);
  }

  @override
  void initState() {
    super.initState();
    _currentIndex = _clampedSelectedIndex;
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void didUpdateWidget(covariant FinanceSmsSplitCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.draftId != widget.draftId) {
      _measuredHeights.clear();
    } else {
      final validKeys = {
        for (final row in widget.allocations) _heightKey(row.id),
      };
      _measuredHeights.removeWhere((k, _) => !validKeys.contains(k));
    }
    final nextClamped = _clampedSelectedIndex;
    if (nextClamped != _currentIndex) {
      _currentIndex = nextClamped;
      if (_pageController.hasClients) {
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
    if (target == _currentIndex) return;
    setState(() => _currentIndex = target);
    widget.onSelectedIndexChanged(target);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  String _typeLabel(SmsSplitAllocationType type) {
    return switch (type) {
      SmsSplitAllocationType.personalExpense => 'Personal expense',
      SmsSplitAllocationType.receivable => 'Money to collect',
      SmsSplitAllocationType.transfer => 'Account transfer',
    };
  }

  DaywellStatusTone _typeTone(SmsSplitAllocationType type) {
    return switch (type) {
      SmsSplitAllocationType.personalExpense => DaywellStatusTone.info,
      SmsSplitAllocationType.receivable => DaywellStatusTone.warning,
      SmsSplitAllocationType.transfer => DaywellStatusTone.info,
    };
  }

  String _contextLabel(SmsSplitAllocationModel row) {
    if (row.type == SmsSplitAllocationType.personalExpense) {
      final cat =
          widget.categories.where((c) => c.id == row.categoryId).firstOrNull;
      return cat?.name ?? 'Uncategorized expense';
    }
    if (row.type == SmsSplitAllocationType.transfer) {
      final dest = widget.destAccounts
          .where((a) => a.id == row.destinationAccountId)
          .firstOrNull;
      if (dest == null) return 'Select destination account';
      if (widget.sourceAccountName != null &&
          widget.sourceAccountName!.isNotEmpty) {
        return '${widget.sourceAccountName} -> ${dest.name}';
      }
      return 'To ${dest.name}';
    }
    final person = widget.parties.where((p) => p.id == row.partyId).firstOrNull;
    final base = person?.name ?? 'Unassigned person';
    if (row.dueDate != null && row.dueDate!.trim().isNotEmpty) {
      return '$base · Due ${row.dueDate!.trim()}';
    }
    return base;
  }

  String _cardTitle(SmsSplitAllocationModel row) {
    final desc = row.description?.trim();
    if (desc != null && desc.isNotEmpty) return desc;
    return _contextLabel(row);
  }

  double _estimateCardHeight(BuildContext context) {
    final textScale =
        MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 2.0);
    final width = MediaQuery.sizeOf(context).width;
    final isNarrow = width < 380;
    final hasFee = widget.feeCents > 0;
    final baseHeight = hasFee ? 280.0 : 220.0;
    final narrowExtra = isNarrow ? 36.0 : 0.0;
    return (baseHeight + narrowExtra) * (0.50 + (0.60 * textScale));
  }

  double _resolveViewportHeight(BuildContext context, int safeIndex) {
    final estimated = _estimateCardHeight(context);
    if (_measuredHeights.isEmpty) return estimated;
    final activeKey = _heightKey(widget.allocations[safeIndex].id);
    final activeHeight = _measuredHeights[activeKey];
    if (activeHeight != null && activeHeight > 0) {
      return activeHeight + 1.0;
    }
    var maxMeasured = 0.0;
    for (final row in widget.allocations) {
      final h = _measuredHeights[_heightKey(row.id)];
      if (h != null && h > maxMeasured) maxMeasured = h;
    }
    return maxMeasured > 0 ? maxMeasured + 1.0 : estimated;
  }

  void _recordMeasuredHeight(String rowId, double height) {
    if (height <= 0 || !mounted) return;
    final key = _heightKey(rowId);
    final previous = _measuredHeights[key];
    if (previous == null || (previous - height).abs() > 0.5) {
      setState(() => _measuredHeights[key] = height);
    }
  }

  Widget _buildSplitCard(
    BuildContext context, {
    required int index,
    required bool showPositionBadge,
  }) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final row = widget.allocations[index];
    final totalCount = widget.allocations.length;
    final isFinalRow = index == totalCount - 1;
    final showAutoTag =
        isFinalRow && totalCount >= 2 && !widget.finalPortionManualOverride;
    final carriesFee = widget.feeCents > 0 && row.feeAssigned;
    final netPrincipalCents =
        carriesFee ? row.amountCents - widget.feeCents : row.amountCents;
    final feeExceedsSplit =
        carriesFee && row.amountCents > 0 && netPrincipalCents <= 0;
    final rowDateParsed =
        (row.occurrenceDate != null && row.occurrenceDate!.trim().isNotEmpty)
            ? CalendarDate.tryParse(row.occurrenceDate!.trim())
            : null;
    final rowDate = rowDateParsed ?? widget.defaultOccurrenceDate;
    final hasCustomDate = rowDate != widget.defaultOccurrenceDate;
    final ctxLabel = _contextLabel(row);
    final title = _cardTitle(row);

    final amountLabel = carriesFee
        ? (row.type == SmsSplitAllocationType.receivable
            ? 'Receivable principal'
            : row.type == SmsSplitAllocationType.transfer
                ? 'Transfer principal'
                : 'Principal')
        : (row.type == SmsSplitAllocationType.receivable
            ? 'Receivable'
            : row.type == SmsSplitAllocationType.transfer
                ? 'Transfer'
                : 'Principal');

    final displayPrincipal = feeExceedsSplit
        ? FinanceUiFormatters.formatEtbCents(row.amountCents)
        : FinanceUiFormatters.formatEtbCents(
            netPrincipalCents < 0 ? 0 : netPrincipalCents,
          );

    return DaywellCard(
      key: ValueKey('sms-split-card-${widget.draftId}-${row.id}'),
      padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
      child: InkWell(
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        onTap: () => widget.onInspectEdit(index),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: SharedDesignTokens.spacingXs,
              runSpacing: SharedDesignTokens.spacingXxs,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Wrap(
                  spacing: SharedDesignTokens.spacingXs,
                  runSpacing: SharedDesignTokens.spacingXxs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DaywellStatusBadge(
                      label: _typeLabel(row.type),
                      tone: _typeTone(row.type),
                      showIcon: false,
                    ),
                    if (showAutoTag)
                      const DaywellStatusBadge(
                        label: 'Auto remainder',
                        tone: DaywellStatusTone.info,
                        showIcon: false,
                      ),
                  ],
                ),
                if (showPositionBadge)
                  Text(
                    'Split ${index + 1} of $totalCount',
                    style: textTheme.labelSmall?.copyWith(
                      color: semantic.textMuted,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: SharedDesignTokens.spacingXxs),
            Wrap(
              spacing: SharedDesignTokens.spacingSm,
              runSpacing: SharedDesignTokens.spacingXxs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  displayPrincipal,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  amountLabel,
                  style: textTheme.labelSmall?.copyWith(
                    color: semantic.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: SharedDesignTokens.spacingXxs),
            Text(
              [
                if (title != ctxLabel) ctxLabel,
                if (widget.sourceAccountName != null &&
                    widget.sourceAccountName!.isNotEmpty &&
                    row.type != SmsSplitAllocationType.transfer)
                  widget.sourceAccountName!,
                if (hasCustomDate)
                  SharedDateFormatter.formatDual(rowDate, useAmharic: false),
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: semantic.textSecondary,
              ),
            ),
            if (widget.feeCents > 0) ...[
              const SizedBox(height: SharedDesignTokens.spacingXs),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: SharedDesignTokens.spacingXs,
                  vertical: SharedDesignTokens.spacingXxs,
                ),
                decoration: BoxDecoration(
                  color: feeExceedsSplit
                      ? semantic.errorContainer
                      : carriesFee
                          ? semantic.successContainer
                          : semantic.surfaceSubtle,
                  borderRadius:
                      BorderRadius.circular(SharedDesignTokens.radiusSm),
                  border: Border.all(
                    color: feeExceedsSplit
                        ? semantic.error
                        : carriesFee
                            ? semantic.success
                            : semantic.border,
                  ),
                ),
                child: carriesFee
                    ? Text(
                        feeExceedsSplit
                            ? 'Split must exceed '
                                '${FinanceUiFormatters.formatEtbCents(
                                widget.feeCents,
                              )} fee.'
                            : '+ '
                                '${FinanceUiFormatters.formatEtbCents(
                                widget.feeCents,
                              )} your fee · Total '
                                '${FinanceUiFormatters.formatEtbCents(
                                row.amountCents,
                              )}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelSmall?.copyWith(
                          color: feeExceedsSplit
                              ? semantic.error
                              : semantic.success,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      )
                    : InkWell(
                        borderRadius:
                            BorderRadius.circular(SharedDesignTokens.radiusSm),
                        onTap: () => widget.onQuickAssignFee(index),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              Icon(
                                Icons.radio_button_unchecked,
                                size: 16,
                                color: colorScheme.primary,
                              ),
                              const SizedBox(
                                width: SharedDesignTokens.spacingXs,
                              ),
                              Expanded(
                                child: Text(
                                  'Assign '
                                  '${FinanceUiFormatters.formatEtbCents(
                                    widget.feeCents,
                                  )} fee here',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelSmall?.copyWith(
                                    color: colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
              ),
            ],
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Align(
              alignment: Alignment.centerRight,
              child: DaywellButton(
                label: 'Edit split',
                leadingIcon: Icons.edit_outlined,
                variant: DaywellButtonVariant.outlined,
                size: DaywellButtonSize.compact,
                onPressed: () => widget.onInspectEdit(index),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.allocations.length;
    if (count == 0) return const SizedBox.shrink();

    // Graceful single-split mode: hide unnecessary carousel controls.
    if (count == 1) {
      return _buildSplitCard(
        context,
        index: 0,
        showPositionBadge: false,
      );
    }

    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final safeIndex = _currentIndex.clamp(0, count - 1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              key: ValueKey('sms-split-prev-${widget.draftId}'),
              tooltip: 'Previous split',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: const Icon(Icons.chevron_left),
              onPressed: safeIndex > 0 ? () => _goToPage(safeIndex - 1) : null,
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Split ${safeIndex + 1} of $count',
                    textAlign: TextAlign.center,
                    style: textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (var i = 0; i < count; i++)
                        GestureDetector(
                          onTap: () => _goToPage(i),
                          behavior: HitTestBehavior.opaque,
                          child: Semantics(
                            button: true,
                            selected: i == safeIndex,
                            label: 'Go to split ${i + 1} of $count',
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              width: i == safeIndex ? 18 : 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: i == safeIndex
                                    ? colorScheme.primary
                                    : semantic.border,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              key: ValueKey('sms-split-next-${widget.draftId}'),
              tooltip: 'Next split',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: const Icon(Icons.chevron_right),
              onPressed:
                  safeIndex < count - 1 ? () => _goToPage(safeIndex + 1) : null,
            ),
          ],
        ),
        const SizedBox(height: SharedDesignTokens.spacingXxs),
        SizedBox(
          height: _resolveViewportHeight(context, safeIndex),
          child: PageView.builder(
            key: ValueKey('sms-split-pageview-${widget.draftId}'),
            controller: _pageController,
            physics: const BouncingScrollPhysics(),
            itemCount: count,
            onPageChanged: (page) {
              if (!mounted) return;
              setState(() => _currentIndex = page);
              widget.onSelectedIndexChanged(page);
            },
            itemBuilder: (pageContext, index) => SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: _MeasureSize(
                onHeightChanged: (height) => _recordMeasuredHeight(
                  widget.allocations[index].id,
                  height,
                ),
                child: _buildSplitCard(
                  pageContext,
                  index: index,
                  showPositionBadge: true,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Focused modal editor sheet for inspecting and editing a single SMS split
/// allocation while preserving the parent carousel selection.
Future<void> showFinanceSmsSplitPortionSheet({
  required BuildContext context,
  required String draftId,
  required int initialIndex,
  required List<SmsSplitAllocationModel> Function() readAllocations,
  required bool Function() readFinalPortionManualOverride,
  required int totalReportedCents,
  required int feeCents,
  required String feeCategoryName,
  required CalendarDate defaultOccurrenceDate,
  required List<DropdownMenuItem<String>> categoryItems,
  required List<AccountModel> destAccounts,
  required List<PartyModel> activeParties,
  required void Function(
    List<SmsSplitAllocationModel> nextRows, {
    bool? finalPortionManualOverride,
  }) onUpdateAllocations,
  required Future<PartyModel?> Function() onCreateParty,
  required ValueChanged<int> onRemovedIndex,
}) {
  return showFinanceModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => _FinanceSmsSplitPortionSheetBody(
      draftId: draftId,
      index: initialIndex,
      readAllocations: readAllocations,
      readFinalPortionManualOverride: readFinalPortionManualOverride,
      totalReportedCents: totalReportedCents,
      feeCents: feeCents,
      feeCategoryName: feeCategoryName,
      defaultOccurrenceDate: defaultOccurrenceDate,
      categoryItems: categoryItems,
      destAccounts: destAccounts,
      activeParties: activeParties,
      onUpdateAllocations: onUpdateAllocations,
      onCreateParty: onCreateParty,
      onRemovedIndex: onRemovedIndex,
    ),
  );
}

class _FinanceSmsSplitPortionSheetBody extends StatefulWidget {
  final String draftId;
  final int index;
  final List<SmsSplitAllocationModel> Function() readAllocations;
  final bool Function() readFinalPortionManualOverride;
  final int totalReportedCents;
  final int feeCents;
  final String feeCategoryName;
  final CalendarDate defaultOccurrenceDate;
  final List<DropdownMenuItem<String>> categoryItems;
  final List<AccountModel> destAccounts;
  final List<PartyModel> activeParties;
  final void Function(
    List<SmsSplitAllocationModel> nextRows, {
    bool? finalPortionManualOverride,
  }) onUpdateAllocations;
  final Future<PartyModel?> Function() onCreateParty;
  final ValueChanged<int> onRemovedIndex;

  const _FinanceSmsSplitPortionSheetBody({
    required this.draftId,
    required this.index,
    required this.readAllocations,
    required this.readFinalPortionManualOverride,
    required this.totalReportedCents,
    required this.feeCents,
    required this.feeCategoryName,
    required this.defaultOccurrenceDate,
    required this.categoryItems,
    required this.destAccounts,
    required this.activeParties,
    required this.onUpdateAllocations,
    required this.onCreateParty,
    required this.onRemovedIndex,
  });

  @override
  State<_FinanceSmsSplitPortionSheetBody> createState() =>
      _FinanceSmsSplitPortionSheetBodyState();
}

class _FinanceSmsSplitPortionSheetBodyState
    extends State<_FinanceSmsSplitPortionSheetBody> {
  late List<PartyModel> _parties;
  String? _amountError;

  @override
  void initState() {
    super.initState();
    _parties = List<PartyModel>.from(widget.activeParties);
  }

  void _applyUpdate(
    List<SmsSplitAllocationModel> rows, {
    bool? finalPortionManualOverride,
  }) {
    widget.onUpdateAllocations(
      rows,
      finalPortionManualOverride: finalPortionManualOverride,
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final rows = List<SmsSplitAllocationModel>.from(widget.readAllocations());
    if (rows.isEmpty || widget.index >= rows.length) {
      return const SizedBox.shrink();
    }
    final idx = widget.index;
    final row = rows[idx];
    final isFinalRow = idx == rows.length - 1;
    final showAutoTag = isFinalRow &&
        rows.length >= 2 &&
        !widget.readFinalPortionManualOverride();
    final carriesFee = widget.feeCents > 0 && row.feeAssigned;
    final netRowCents = row.amountCents - widget.feeCents;
    final rowDateParsed =
        (row.occurrenceDate != null && row.occurrenceDate!.trim().isNotEmpty)
            ? CalendarDate.tryParse(row.occurrenceDate!.trim())
            : null;
    final rowDate = rowDateParsed ?? widget.defaultOccurrenceDate;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    final amountFieldLabel =
        carriesFee ? 'Split total incl. your fee (ETB)' : 'Split amount (ETB)';

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          SharedDesignTokens.spacingMd,
          SharedDesignTokens.spacingXs,
          SharedDesignTokens.spacingMd,
          SharedDesignTokens.spacingMd + bottomInset,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: SharedDesignTokens.spacingXs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Edit split ${idx + 1} of ${rows.length}',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (showAutoTag)
                          const DaywellStatusBadge(
                            label: 'Auto remainder',
                            tone: DaywellStatusTone.info,
                            showIcon: false,
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              DaywellDropdownField<SmsSplitAllocationType>(
                label: 'Type',
                value: row.type,
                items: const [
                  DropdownMenuItem(
                    value: SmsSplitAllocationType.personalExpense,
                    child: Text('Personal expense'),
                  ),
                  DropdownMenuItem(
                    value: SmsSplitAllocationType.receivable,
                    child: Text('Money to collect'),
                  ),
                  DropdownMenuItem(
                    value: SmsSplitAllocationType.transfer,
                    child: Text('Account transfer'),
                  ),
                ],
                onChanged: (nextType) {
                  if (nextType == null) return;
                  final currentRows = List<SmsSplitAllocationModel>.from(
                    widget.readAllocations(),
                  );
                  const fallbackCatId =
                      SystemControlAccounts.canonicalDefaultExpenseCategoryId;
                  final defaultCat = widget.categoryItems.isNotEmpty
                      ? widget.categoryItems.first.value ?? fallbackCatId
                      : fallbackCatId;
                  if (nextType == SmsSplitAllocationType.personalExpense) {
                    currentRows[idx] = currentRows[idx].copyWith(
                      type: nextType,
                      categoryId: currentRows[idx].categoryId ?? defaultCat,
                      clearPartyId: true,
                      clearDueDate: true,
                      clearDestinationAccountId: true,
                    );
                  } else if (nextType == SmsSplitAllocationType.transfer) {
                    final currentDest = currentRows[idx].destinationAccountId;
                    final validDest = currentDest != null &&
                        widget.destAccounts.any((a) => a.id == currentDest);
                    final nextDest = validDest
                        ? currentDest
                        : (widget.destAccounts.isNotEmpty
                            ? widget.destAccounts.first.id
                            : null);
                    currentRows[idx] = currentRows[idx].copyWith(
                      type: nextType,
                      destinationAccountId: nextDest,
                      clearDestinationAccountId: nextDest == null,
                      clearCategoryId: true,
                      clearPartyId: true,
                      clearDueDate: true,
                    );
                  } else {
                    currentRows[idx] = currentRows[idx].copyWith(
                      type: nextType,
                      clearCategoryId: true,
                      clearDestinationAccountId: true,
                    );
                  }
                  _applyUpdate(currentRows);
                },
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              DaywellTextField(
                key: ValueKey('sheet-split-amt-${widget.draftId}-${row.id}'),
                initialValue: (row.amountCents / 100).toStringAsFixed(2),
                label: amountFieldLabel,
                errorText: _amountError,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (raw) {
                  final trimmed = raw.trim();
                  final parsed = trimmed.isEmpty
                      ? null
                      : FinanceSmsParsers.parseSmsAmountToCents(trimmed);
                  if (parsed == null || parsed <= 0) {
                    setState(() {
                      _amountError =
                          'Enter a valid amount greater than zero in ETB.';
                    });
                    return;
                  }
                  if (_amountError != null) {
                    _amountError = null;
                  }
                  final currentRows = List<SmsSplitAllocationModel>.from(
                    widget.readAllocations(),
                  );
                  final res =
                      FinanceSmsParsers.recalculateSplitPortionsOnAmountEdit(
                    allocations: currentRows,
                    editedIndex: idx,
                    newAmountCents: parsed,
                    targetTotalCents: widget.totalReportedCents,
                    finalPortionManualOverride:
                        widget.readFinalPortionManualOverride(),
                  );
                  _applyUpdate(
                    res.allocations,
                    finalPortionManualOverride: res.finalPortionManualOverride,
                  );
                },
              ),
              if (carriesFee && row.amountCents > 0 && netRowCents > 0) ...[
                const SizedBox(height: SharedDesignTokens.spacingXxs),
                Text(
                  row.type == SmsSplitAllocationType.receivable
                      ? 'Person owes '
                          '${FinanceUiFormatters.formatEtbCents(netRowCents)} '
                          '· your fee '
                          '${FinanceUiFormatters.formatEtbCents(
                          widget.feeCents,
                        )} is never added to their balance'
                      : row.type == SmsSplitAllocationType.transfer
                          ? 'Transfer '
                              '${FinanceUiFormatters.formatEtbCents(
                              netRowCents,
                            )} + your fee '
                              '${FinanceUiFormatters.formatEtbCents(
                              widget.feeCents,
                            )} = '
                              '${FinanceUiFormatters.formatEtbCents(
                              row.amountCents,
                            )}'
                          : 'Principal '
                              '${FinanceUiFormatters.formatEtbCents(
                              netRowCents,
                            )} + fee '
                              '${FinanceUiFormatters.formatEtbCents(
                              widget.feeCents,
                            )} = '
                              '${FinanceUiFormatters.formatEtbCents(
                              row.amountCents,
                            )}',
                  style: textTheme.labelSmall?.copyWith(
                    color: semantic.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ] else if (carriesFee &&
                  row.amountCents > 0 &&
                  netRowCents <= 0) ...[
                const SizedBox(height: SharedDesignTokens.spacingXxs),
                Text(
                  'Split amount must exceed '
                  '${FinanceUiFormatters.formatEtbCents(widget.feeCents)} fee.',
                  style: textTheme.labelSmall?.copyWith(
                    color: semantic.error,
                  ),
                ),
              ],
              const SizedBox(height: SharedDesignTokens.spacingSm),
              Wrap(
                spacing: SharedDesignTokens.spacingSm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Date: '
                    '${SharedDateFormatter.formatDual(
                      rowDate,
                      useAmharic: false,
                    )}',
                    style: textTheme.bodySmall?.copyWith(
                      color: semantic.textSecondary,
                    ),
                  ),
                  DaywellButton(
                    label: 'Change Date',
                    variant: DaywellButtonVariant.text,
                    size: DaywellButtonSize.compact,
                    onPressed: () async {
                      final picked = await FinanceUiFormatters.pickCalendarDate(
                        context,
                        initialDate: rowDate,
                      );
                      if (picked != null && mounted) {
                        final currentRows = List<SmsSplitAllocationModel>.from(
                          widget.readAllocations(),
                        );
                        currentRows[idx] = currentRows[idx].copyWith(
                          occurrenceDate: picked.toIsoString(),
                        );
                        _applyUpdate(currentRows);
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              if (row.type == SmsSplitAllocationType.personalExpense)
                DaywellDropdownField<String>(
                  label: 'Category',
                  value: widget.categoryItems.any(
                    (i) => i.value == row.categoryId,
                  )
                      ? row.categoryId
                      : null,
                  items: widget.categoryItems,
                  onChanged: (catId) {
                    final currentRows = List<SmsSplitAllocationModel>.from(
                      widget.readAllocations(),
                    );
                    currentRows[idx] = currentRows[idx].copyWith(
                      categoryId: catId,
                      clearCategoryId: catId == null,
                    );
                    _applyUpdate(currentRows);
                  },
                )
              else if (row.type == SmsSplitAllocationType.transfer)
                DaywellDropdownField<String>(
                  label: 'Destination account',
                  hintText: 'Select destination...',
                  value: widget.destAccounts.any(
                    (a) => a.id == row.destinationAccountId,
                  )
                      ? row.destinationAccountId
                      : null,
                  items: [
                    for (final acc in widget.destAccounts)
                      DropdownMenuItem(
                        value: acc.id,
                        child: Text(
                          acc.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (destId) {
                    final currentRows = List<SmsSplitAllocationModel>.from(
                      widget.readAllocations(),
                    );
                    currentRows[idx] = currentRows[idx].copyWith(
                      destinationAccountId: destId,
                      clearDestinationAccountId: destId == null,
                    );
                    _applyUpdate(currentRows);
                  },
                )
              else ...[
                DaywellDropdownField<String>(
                  label: 'Person (optional)',
                  value: _parties.any((p) => p.id == row.partyId)
                      ? row.partyId
                      : '',
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Leave unassigned (identify later)'),
                    ),
                    for (final p in _parties)
                      DropdownMenuItem(
                        value: p.id,
                        child: Text(
                          p.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (partyId) {
                    final currentRows = List<SmsSplitAllocationModel>.from(
                      widget.readAllocations(),
                    );
                    final clean =
                        (partyId == null || partyId.isEmpty) ? null : partyId;
                    currentRows[idx] = currentRows[idx].copyWith(
                      partyId: clean,
                      clearPartyId: clean == null,
                    );
                    _applyUpdate(currentRows);
                  },
                ),
                Wrap(
                  spacing: SharedDesignTokens.spacingSm,
                  children: [
                    DaywellButton(
                      label: '+ New person',
                      variant: DaywellButtonVariant.text,
                      size: DaywellButtonSize.compact,
                      onPressed: () async {
                        final created = await widget.onCreateParty();
                        if (created != null && mounted) {
                          final currentRows =
                              List<SmsSplitAllocationModel>.from(
                            widget.readAllocations(),
                          );
                          if (idx < currentRows.length) {
                            currentRows[idx] = currentRows[idx].copyWith(
                              partyId: created.id,
                            );
                            if (!_parties.any((p) => p.id == created.id)) {
                              _parties = [..._parties, created];
                            }
                            _applyUpdate(currentRows);
                          }
                        }
                      },
                    ),
                    DaywellButton(
                      label: row.dueDate != null
                          ? 'Due: ${row.dueDate}'
                          : 'Set due date',
                      variant: DaywellButtonVariant.text,
                      size: DaywellButtonSize.compact,
                      onPressed: () async {
                        final rawDue = row.dueDate;
                        final parsedDue = rawDue != null
                            ? CalendarDate.tryParse(rawDue)
                            : null;
                        final picked =
                            await FinanceUiFormatters.pickCalendarDate(
                          context,
                          initialDate:
                              parsedDue ?? widget.defaultOccurrenceDate,
                        );
                        if (picked != null && mounted) {
                          final currentRows =
                              List<SmsSplitAllocationModel>.from(
                            widget.readAllocations(),
                          );
                          currentRows[idx] = currentRows[idx].copyWith(
                            dueDate: picked.toIsoString(),
                          );
                          _applyUpdate(currentRows);
                        }
                      },
                    ),
                  ],
                ),
              ],
              const SizedBox(height: SharedDesignTokens.spacingSm),
              DaywellTextField(
                key: ValueKey('sheet-split-desc-${widget.draftId}-${row.id}'),
                initialValue: row.description ?? '',
                label: 'Description (optional)',
                onChanged: (val) {
                  final currentRows = List<SmsSplitAllocationModel>.from(
                    widget.readAllocations(),
                  );
                  currentRows[idx] = currentRows[idx].copyWith(
                    description: val,
                    clearDescription: val.trim().isEmpty,
                  );
                  _applyUpdate(currentRows);
                },
              ),
              if (widget.feeCents > 0) ...[
                const SizedBox(height: SharedDesignTokens.spacingSm),
                Container(
                  decoration: BoxDecoration(
                    color: carriesFee
                        ? semantic.successContainer
                        : semantic.surfaceSubtle,
                    borderRadius:
                        BorderRadius.circular(SharedDesignTokens.radiusSm),
                    border: Border.all(
                      color: carriesFee ? semantic.success : semantic.border,
                    ),
                  ),
                  child: InkWell(
                    borderRadius:
                        BorderRadius.circular(SharedDesignTokens.radiusSm),
                    onTap: () {
                      final currentRows = List<SmsSplitAllocationModel>.from(
                        widget.readAllocations(),
                      );
                      final updated = [
                        for (var i = 0; i < currentRows.length; i++)
                          currentRows[i].copyWith(feeAssigned: i == idx),
                      ];
                      _applyUpdate(updated);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(
                        SharedDesignTokens.spacingSm,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            carriesFee
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            size: 20,
                            color: carriesFee
                                ? colorScheme.primary
                                : semantic.textMuted,
                          ),
                          const SizedBox(width: SharedDesignTokens.spacingSm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Assign transaction fee ('
                                  '${FinanceUiFormatters.formatEtbCents(
                                    widget.feeCents,
                                  )}) to this split',
                                  style: textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  'Always your personal expense '
                                  '(${widget.feeCategoryName}). For '
                                  'reconciliation only — never charged to '
                                  'another person.',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: semantic.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: SharedDesignTokens.spacingMd),
              Row(
                mainAxisAlignment: rows.length > 1
                    ? MainAxisAlignment.spaceBetween
                    : MainAxisAlignment.end,
                children: [
                  if (rows.length > 1)
                    DaywellButton(
                      label: 'Remove split',
                      variant: DaywellButtonVariant.text,
                      size: DaywellButtonSize.compact,
                      leadingIcon: Icons.delete_outline,
                      onPressed: () {
                        final currentRows = List<SmsSplitAllocationModel>.from(
                          widget.readAllocations(),
                        );
                        final res = FinanceSmsParsers.removeSmsSplitPortion(
                          allocations: currentRows,
                          index: idx,
                          targetTotalCents: widget.totalReportedCents,
                          finalPortionManualOverride:
                              widget.readFinalPortionManualOverride(),
                          feeCents: widget.feeCents,
                        );
                        widget.onUpdateAllocations(
                          res.allocations,
                          finalPortionManualOverride:
                              res.finalPortionManualOverride,
                        );
                        widget.onRemovedIndex(idx);
                        Navigator.of(context).pop();
                      },
                    ),
                  DaywellButton(
                    label: 'Done',
                    variant: DaywellButtonVariant.primary,
                    size: DaywellButtonSize.compact,
                    onPressed: _amountError != null
                        ? null
                        : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MeasureSize extends SingleChildRenderObjectWidget {
  final ValueChanged<double> onHeightChanged;

  const _MeasureSize({
    required this.onHeightChanged,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderMeasureSize(onHeightChanged);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMeasureSize renderObject,
  ) {
    renderObject.onHeightChanged = onHeightChanged;
  }
}

class _RenderMeasureSize extends RenderProxyBox {
  ValueChanged<double> onHeightChanged;
  double? _lastReportedHeight;

  _RenderMeasureSize(this.onHeightChanged);

  @override
  void performLayout() {
    super.performLayout();
    final currentHeight = child?.size.height;
    if (currentHeight == null) return;
    if (_lastReportedHeight != null &&
        (_lastReportedHeight! - currentHeight).abs() <= 0.5) {
      return;
    }
    _lastReportedHeight = currentHeight;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached) {
        onHeightChanged(currentHeight);
      }
    });
  }
}
