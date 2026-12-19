import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_reconciliation.dart';
import '../../screens/finance/finance_formatters.dart';
import '../shared_ui_widgets.dart';
import 'finance_shared_widgets.dart';

/// Menu actions supported on an individual Finance account card (used in
/// archived-account lists or explicit callers).
enum FinanceAccountCardAction {
  details,
  edit,
  reviseOpeningBalance,
  archive,
  unarchive,
  delete,
}

/// Immutable display bundle for an account card in [FinanceAccountCarousel],
/// [FinanceAccountStickySummaryBar], or archived-account lists.
@immutable
class FinanceAccountCarouselItem {
  final AccountModel account;
  final int balanceCents;
  final AccountReconciliationSummary? summary;
  final bool isArchivedView;

  const FinanceAccountCarouselItem({
    required this.account,
    required this.balanceCents,
    this.summary,
    this.isArchivedView = false,
  });
}

/// Computed scroll extents for the collapsible Finance account header based on
/// viewport width, item count, and active text scaling.
@immutable
class FinanceAccountHeaderExtents {
  final double minExtent;
  final double maxExtent;
  final double cardHeight;

  const FinanceAccountHeaderExtents({
    required this.minExtent,
    required this.maxExtent,
    required this.cardHeight,
  });
}

/// Computes bounded expanded and collapsed header extents for
/// [FinanceAccountHeaderSliverDelegate].
FinanceAccountHeaderExtents computeFinanceAccountHeaderExtents({
  required BuildContext context,
  required double availableWidth,
  required int itemCount,
}) {
  final metrics = context.daywellMetrics;
  final textScale = MediaQuery.textScalerOf(context).scale(1.0);
  final bool hasMultiple = itemCount > 1;
  final bool compactSticky = availableWidth < 520.0 || textScale >= 1.45;
  final double scaledCollapsedExtra =
      (textScale - 1.0).clamp(0.0, 1.5) * (compactSticky ? 40.0 : 24.0);
  final double minExtent =
      (compactSticky ? 96.0 : 66.0) + scaledCollapsedExtra;

  // Approximate payment-card proportions (ISO 7810 ~1.586:1) bounded cleanly
  // across phone and wide viewports while keeping vertical scroll comfortable.
  final double effectiveCardWidth = hasMultiple
      ? (availableWidth < 680.0
          ? availableWidth * 0.90
          : (availableWidth * 0.50).clamp(320.0, 380.0))
      : (availableWidth - metrics.screenMarginHorizontal * 2).clamp(
          260.0,
          420.0,
        );
  final double baseCardHeight = (effectiveCardWidth / 1.62).clamp(200.0, 224.0);
  final bool isNarrowScaled = availableWidth < 340.0 && textScale >= 1.5;
  final double cardScaleFactor = isNarrowScaled ? 210.0 : 168.0;
  final double extraCardScaled =
      (textScale - 1.0).clamp(0.0, 1.5) * cardScaleFactor;
  final double cardHeight = math.max(
    baseCardHeight,
    baseCardHeight + extraCardScaled,
  );

  // Minimal borderless indicator strip shown only when multiple accounts exist.
  final double stripHeight = !hasMultiple
      ? 0.0
      : 48.0 + (textScale - 1.0).clamp(0.0, 1.5) * 20.0;
  final double stripGap = hasMultiple ? metrics.spacingXxs : 0.0;
  final double rawMaxExtent = metrics.spacingXs +
      cardHeight +
      stripGap +
      stripHeight +
      metrics.spacingXs;
  final double maxExtent = math.max(minExtent + 48.0, rawMaxExtent);

  return FinanceAccountHeaderExtents(
    minExtent: minExtent,
    maxExtent: maxExtent,
    cardHeight: cardHeight,
  );
}

/// Shared Finance account picker sheet powered by [showDaywellOptionPicker].
Future<String?> showFinanceAccountSwitchPicker(
  BuildContext context, {
  required List<FinanceAccountCarouselItem> items,
  required String? selectedAccountId,
}) async {
  if (items.isEmpty) return null;
  final semantic = context.daywellColors;
  final options = <DaywellOptionItem<String>>[
    for (final item in items)
      DaywellOptionItem<String>(
        value: item.account.id,
        title: item.account.name,
        subtitle: _buildAccountPickerSubtitle(item),
        trailingText: item.account.type == AccountType.liability
            ? 'Owed: ${FinanceUiFormatters.formatEtbCents(item.balanceCents)}'
            : FinanceUiFormatters.formatEtbCents(item.balanceCents),
        leadingIcon: FinanceUiFormatters.accountSubTypeIcon(
          item.account.subType,
        ),
        leadingIconColor: _resolveAccountAccentColor(
          semantic,
          item.account,
          item.balanceCents,
        ),
      ),
  ];

  return showDaywellOptionPicker<String>(
    context: context,
    title: 'Select Account',
    subtitle: 'Choose an active ETB account.',
    options: options,
    selectedValue: selectedAccountId ?? items.first.account.id,
    enableSearch: items.length > 6,
    searchHintText: 'Search accounts...',
    useFinanceTheme: true,
  );
}

String _buildAccountPickerSubtitle(FinanceAccountCarouselItem item) {
  final typeLabel = FinanceUiFormatters.accountSubTypeLabel(
    item.account.subType,
  );
  final parts = <String>[typeLabel];
  if (item.account.subType.isSavingsVault) {
    parts.add('Protected vault');
  } else if (item.account.subType.isCreditCard && item.balanceCents < 0) {
    parts.add('Prepaid credit');
  }
  if (item.summary?.isDiscrepancy == true) {
    parts.add('SMS differs');
  } else if ((item.summary?.pendingDraftCountForAccount ?? 0) > 0) {
    parts.add('${item.summary!.pendingDraftCountForAccount} SMS pending');
  }
  return parts.join(' · ');
}

/// Shared context actions for an individual [FinanceAccountCarouselItem].
List<DaywellMenuAction<FinanceAccountCardAction>>
    buildFinanceAccountMenuActions(
  FinanceAccountCarouselItem item,
) {
  return <DaywellMenuAction<FinanceAccountCardAction>>[
    const DaywellMenuAction<FinanceAccountCardAction>(
      value: FinanceAccountCardAction.details,
      label: 'View Details & Balance Check',
      icon: DaywellIcons.info,
    ),
    if (!item.isArchivedView) ...[
      const DaywellMenuAction<FinanceAccountCardAction>(
        value: FinanceAccountCardAction.edit,
        label: 'Edit / Starting Balance',
        icon: DaywellIcons.edit,
      ),
      const DaywellMenuAction<FinanceAccountCardAction>(
        value: FinanceAccountCardAction.reviseOpeningBalance,
        label: 'Adjust Starting Balance',
        icon: DaywellIcons.balanceScale,
      ),
    ],
    DaywellMenuAction<FinanceAccountCardAction>(
      value: item.isArchivedView
          ? FinanceAccountCardAction.unarchive
          : FinanceAccountCardAction.archive,
      label: item.isArchivedView ? 'Restore' : 'Archive',
      icon: item.isArchivedView ? DaywellIcons.unarchive : DaywellIcons.archive,
    ),
    const DaywellMenuAction<FinanceAccountCardAction>(
      value: FinanceAccountCardAction.delete,
      label: 'Delete',
      icon: DaywellIcons.delete,
      isDestructive: true,
    ),
  ];
}

/// Circularly swipeable Finance account carousel built on Flutter's [PageView]
/// without external carousel packages.
class FinanceAccountCarousel extends StatefulWidget {
  static const int _loopHalfCycles = 500;

  static const Key pageViewKey = ValueKey<String>(
    'finance_account_carousel_page_view',
  );
  static const Key previousButtonKey = ValueKey<String>(
    'finance_account_carousel_prev_btn',
  );
  static const Key nextButtonKey = ValueKey<String>(
    'finance_account_carousel_next_btn',
  );
  static const Key accountSelectorKey = ValueKey<String>(
    'finance_account_carousel_selector',
  );

  static Key cardKey(String accountId) =>
      ValueKey<String>('finance_account_card_$accountId');

  static Key indicatorKey(int index) =>
      ValueKey<String>('finance_account_indicator_$index');

  final List<FinanceAccountCarouselItem> items;
  final String? selectedAccountId;
  final ValueChanged<String> onSelectedAccountChanged;
  final ValueChanged<FinanceAccountCarouselItem> onOpenDetails;
  final ValueChanged<FinanceAccountCarouselItem>? onEditAccount;
  final ValueChanged<FinanceAccountCarouselItem>? onReviseOpeningBalance;
  final ValueChanged<FinanceAccountCarouselItem>? onToggleArchiveAccount;
  final ValueChanged<FinanceAccountCarouselItem>? onDeleteAccount;
  final double? fixedCardHeight;
  final EdgeInsetsGeometry? edgeHorizontalPadding;

  const FinanceAccountCarousel({
    super.key,
    required this.items,
    required this.selectedAccountId,
    required this.onSelectedAccountChanged,
    required this.onOpenDetails,
    this.onEditAccount,
    this.onReviseOpeningBalance,
    this.onToggleArchiveAccount,
    this.onDeleteAccount,
    this.fixedCardHeight,
    this.edgeHorizontalPadding,
  });

  @override
  State<FinanceAccountCarousel> createState() => _FinanceAccountCarouselState();
}

class _FinanceAccountCarouselState extends State<FinanceAccountCarousel> {
  PageController? _pageController;
  final List<PageController> _retiredControllers = <PageController>[];
  double _currentViewportFraction = 1.0;
  int _currentItemCount = 0;
  int _activeVirtualPage = 0;
  int? _programmaticTargetVirtualPage;
  int _programmaticRequestId = 0;
  int? _pendingSyncRealIndex;
  bool _maintenanceScheduled = false;

  @override
  void dispose() {
    _flushRetiredControllers(scheduleIfStillAttached: false);
    _pageController?.dispose();
    _pageController = null;
    super.dispose();
  }

  int get _resolvedIndex {
    if (widget.items.isEmpty) return 0;
    final targetId = widget.selectedAccountId;
    if (targetId != null) {
      final idx = widget.items.indexWhere(
        (item) => item.account.id == targetId,
      );
      if (idx >= 0) return idx;
    }
    return 0;
  }

  int _virtualCenterPage(int realIndex, int itemCount) {
    if (itemCount <= 1) return 0;
    return FinanceAccountCarousel._loopHalfCycles * itemCount +
        (realIndex % itemCount);
  }

  int _realIndexForVirtual(int virtualPage, int itemCount) {
    if (itemCount <= 1) return 0;
    final mod = virtualPage % itemCount;
    return mod < 0 ? mod + itemCount : mod;
  }

  int _shortestVirtualTarget(
    int currentVirtualPage,
    int targetRealIndex,
    int itemCount,
  ) {
    if (itemCount <= 1) return 0;
    final currentReal = _realIndexForVirtual(currentVirtualPage, itemCount);
    final normalizedTarget = _realIndexForVirtual(targetRealIndex, itemCount);
    int delta = normalizedTarget - currentReal;
    final half = itemCount / 2;
    if (delta > half) {
      delta -= itemCount;
    } else if (delta < -half) {
      delta += itemCount;
    }
    return currentVirtualPage + delta;
  }

  double _resolveViewportFraction(double availableWidth, int itemCount) {
    if (itemCount <= 1 || !availableWidth.isFinite || availableWidth <= 0) {
      return 1.0;
    }
    if (availableWidth < 680.0) {
      return 0.90;
    }
    return (340.0 / availableWidth).clamp(0.46, 0.56);
  }

  PageController _ensurePageController(
    double viewportFraction,
    int targetRealIndex,
    int itemCount,
  ) {
    final bool needsLoopChange =
        (_currentItemCount <= 1) != (itemCount <= 1) ||
            (_currentItemCount != itemCount && itemCount > 1);
    final int initialVirtualPage =
        _virtualCenterPage(targetRealIndex, itemCount);
    final existing = _pageController;
    if (existing == null) {
      _currentViewportFraction = viewportFraction;
      _currentItemCount = itemCount;
      _activeVirtualPage = initialVirtualPage;
      final created = PageController(
        initialPage: initialVirtualPage,
        viewportFraction: viewportFraction,
        keepPage: false,
      );
      _pageController = created;
      return created;
    }
    if ((_currentViewportFraction - viewportFraction).abs() > 0.005 ||
        needsLoopChange) {
      // Never dispose a controller synchronously during build while PageView's
      // ScrollableState may still hold it until didUpdateWidget runs.
      _retiredControllers.add(existing);
      _programmaticTargetVirtualPage = initialVirtualPage;
      _pendingSyncRealIndex = targetRealIndex;
      _currentViewportFraction = viewportFraction;
      _currentItemCount = itemCount;
      _activeVirtualPage = initialVirtualPage;
      final replacement = PageController(
        initialPage: initialVirtualPage,
        viewportFraction: viewportFraction,
        keepPage: false,
      );
      _pageController = replacement;
      _schedulePostFrameMaintenance();
      return replacement;
    }
    return existing;
  }

  void _schedulePostFrameMaintenance() {
    if (_maintenanceScheduled) return;
    _maintenanceScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maintenanceScheduled = false;
      _flushRetiredControllers(scheduleIfStillAttached: mounted);
      if (!mounted) {
        _pendingSyncRealIndex = null;
        return;
      }
      final expectedReal = _pendingSyncRealIndex;
      _pendingSyncRealIndex = null;
      final active = _pageController;
      final itemCount = widget.items.length;
      final desiredReal = _resolvedIndex;
      if (active != null && active.hasClients && itemCount > 0) {
        final liveVirtual = active.page?.round();
        if (liveVirtual == null ||
            _realIndexForVirtual(liveVirtual, itemCount) != desiredReal) {
          final targetVirtual = _virtualCenterPage(desiredReal, itemCount);
          _activeVirtualPage = targetVirtual;
          active.jumpToPage(targetVirtual);
        } else {
          _activeVirtualPage = liveVirtual;
        }
      }
      if (expectedReal != null && _programmaticTargetVirtualPage != null) {
        final targetReal = _realIndexForVirtual(
          _programmaticTargetVirtualPage!,
          itemCount,
        );
        if (targetReal == expectedReal || targetReal == desiredReal) {
          _programmaticTargetVirtualPage = null;
        }
      }
    });
  }

  void _flushRetiredControllers({required bool scheduleIfStillAttached}) {
    if (_retiredControllers.isEmpty) return;
    final stillAttached = <PageController>[];
    for (final controller in _retiredControllers) {
      if (controller.hasClients) {
        stillAttached.add(controller);
      } else {
        controller.dispose();
      }
    }
    _retiredControllers
      ..clear()
      ..addAll(stillAttached);
    if (stillAttached.isNotEmpty && scheduleIfStillAttached) {
      _schedulePostFrameMaintenance();
    }
  }

  @override
  void didUpdateWidget(covariant FinanceAccountCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final itemCount = widget.items.length;
    if (itemCount == 0) return;
    final nextRealIndex = _resolvedIndex;
    final controller = _pageController;
    if (controller != null && controller.hasClients) {
      final currentVirtual = controller.page?.round();
      if (currentVirtual != null &&
          _realIndexForVirtual(currentVirtual, itemCount) != nextRealIndex) {
        final targetVirtual = _shortestVirtualTarget(
          currentVirtual,
          nextRealIndex,
          itemCount,
        );
        if (_programmaticTargetVirtualPage != targetVirtual) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final active = _pageController;
            if (!mounted || active == null || !active.hasClients) return;
            final count = widget.items.length;
            if (count == 0) return;
            final desiredReal = _resolvedIndex;
            final liveVirtual = active.page?.round();
            if (liveVirtual == null) return;
            if (_realIndexForVirtual(liveVirtual, count) == desiredReal) {
              return;
            }
            final liveTarget = _shortestVirtualTarget(
              liveVirtual,
              desiredReal,
              count,
            );
            if (_programmaticTargetVirtualPage == liveTarget) return;
            _animateOrJumpToVirtualPage(active, liveTarget);
          });
        }
      }
    }
  }

  void _animateOrJumpToVirtualPage(
    PageController controller,
    int targetVirtualPage,
  ) {
    final requestId = ++_programmaticRequestId;
    _programmaticTargetVirtualPage = targetVirtualPage;
    _activeVirtualPage = targetVirtualPage;
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.jumpToPage(targetVirtualPage);
      if (_programmaticRequestId == requestId) {
        _programmaticTargetVirtualPage = null;
      }
    } else {
      unawaited(
        controller
            .animateToPage(
          targetVirtualPage,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        )
            .whenComplete(() {
          if (mounted && _programmaticRequestId == requestId) {
            _programmaticTargetVirtualPage = null;
            _recenterIfNearBoundary(controller);
          }
        }),
      );
    }
  }

  void _recenterIfNearBoundary(PageController controller) {
    final count = widget.items.length;
    if (count <= 1 || !controller.hasClients) return;
    final totalVirtual = count * FinanceAccountCarousel._loopHalfCycles * 2;
    final live = controller.page?.round();
    if (live == null) return;
    final margin = count * 20;
    if (live < margin || live > totalVirtual - margin) {
      final real = _realIndexForVirtual(live, count);
      final recentered = _virtualCenterPage(real, count);
      _activeVirtualPage = recentered;
      controller.jumpToPage(recentered);
    }
  }

  void _stepBy(int delta) {
    final count = widget.items.length;
    if (count <= 1) return;
    final currentReal = _resolvedIndex;
    final nextReal = (currentReal + delta + count) % count;
    final item = widget.items[nextReal];
    if (item.account.id != widget.selectedAccountId) {
      widget.onSelectedAccountChanged(item.account.id);
    }
    final controller = _pageController;
    if (controller != null && controller.hasClients) {
      final currentVirtual = controller.page?.round() ??
          _virtualCenterPage(currentReal, count);
      _animateOrJumpToVirtualPage(controller, currentVirtual + delta);
    }
  }

  void _selectRealIndex(int targetRealIndex) {
    final count = widget.items.length;
    if (count == 0) return;
    final normalized = _realIndexForVirtual(targetRealIndex, count);
    final item = widget.items[normalized];
    if (item.account.id != widget.selectedAccountId) {
      widget.onSelectedAccountChanged(item.account.id);
    }
    final controller = _pageController;
    if (controller != null && controller.hasClients && count > 1) {
      final currentVirtual = controller.page?.round() ??
          _virtualCenterPage(_resolvedIndex, count);
      final targetVirtual = _shortestVirtualTarget(
        currentVirtual,
        normalized,
        count,
      );
      if (targetVirtual != currentVirtual) {
        _animateOrJumpToVirtualPage(controller, targetVirtual);
      }
    }
  }

  Future<void> _openAccountPicker(
    BuildContext context,
    int selectedIndex,
  ) async {
    final pickedId = await showFinanceAccountSwitchPicker(
      context,
      items: widget.items,
      selectedAccountId: widget.items[selectedIndex].account.id,
    );
    if (pickedId == null || !mounted) return;
    final targetIdx = widget.items.indexWhere(
      (item) => item.account.id == pickedId,
    );
    if (targetIdx >= 0) {
      _selectRealIndex(targetIdx);
    }
  }

  void _handleCardAction(
    FinanceAccountCarouselItem item,
    FinanceAccountCardAction action,
  ) {
    switch (action) {
      case FinanceAccountCardAction.details:
        widget.onOpenDetails(item);
      case FinanceAccountCardAction.edit:
        widget.onEditAccount?.call(item);
      case FinanceAccountCardAction.reviseOpeningBalance:
        widget.onReviseOpeningBalance?.call(item);
      case FinanceAccountCardAction.archive:
      case FinanceAccountCardAction.unarchive:
        widget.onToggleArchiveAccount?.call(item);
      case FinanceAccountCardAction.delete:
        widget.onDeleteAccount?.call(item);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) {
      return const SizedBox.shrink();
    }
    final metrics = context.daywellMetrics;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final itemCount = widget.items.length;
    final selectedIndex = _resolvedIndex;
    final selectedItem = widget.items[selectedIndex];
    final hasMultiple = itemCount > 1;
    final EdgeInsetsGeometry outerPadding =
        widget.edgeHorizontalPadding ?? EdgeInsets.zero;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final availableWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final viewportFraction = _resolveViewportFraction(
          availableWidth,
          itemCount,
        );
        final double effectiveCardWidth = hasMultiple
            ? (availableWidth < 680.0
                ? availableWidth * 0.90
                : (availableWidth * 0.50).clamp(320.0, 380.0))
            : (availableWidth - metrics.screenMarginHorizontal * 2).clamp(
                260.0,
                420.0,
              );
        final double baseCardHeight =
            (effectiveCardWidth / 1.62).clamp(200.0, 224.0);
        final bool isNarrowScaled = availableWidth < 340.0 && textScale >= 1.5;
        final double scaleFactor = isNarrowScaled ? 210.0 : 168.0;
        final double extraScaled =
            (textScale - 1.0).clamp(0.0, 1.5) * scaleFactor;
        final double cardHeight = widget.fixedCardHeight ??
            math.max(baseCardHeight, baseCardHeight + extraScaled);
        final pageController = _ensurePageController(
          viewportFraction,
          selectedIndex,
          itemCount,
        );
        final int virtualItemCount = hasMultiple
            ? itemCount * FinanceAccountCarousel._loopHalfCycles * 2
            : itemCount;

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: cardHeight,
              child: PageView.builder(
                key: FinanceAccountCarousel.pageViewKey,
                controller: pageController,
                padEnds: !hasMultiple || viewportFraction >= 0.85,
                physics: hasMultiple
                    ? const PageScrollPhysics()
                    : const NeverScrollableScrollPhysics(),
                itemCount: virtualItemCount,
                onPageChanged: (int virtualPage) {
                  if (_programmaticTargetVirtualPage != null &&
                      virtualPage != _programmaticTargetVirtualPage) {
                    return;
                  }
                  if (_programmaticTargetVirtualPage == virtualPage) {
                    _programmaticTargetVirtualPage = null;
                  }
                  final realIdx = _realIndexForVirtual(virtualPage, itemCount);
                  _activeVirtualPage = virtualPage;
                  final accountId = widget.items[realIdx].account.id;
                  if (accountId != widget.selectedAccountId) {
                    widget.onSelectedAccountChanged(accountId);
                  }
                  _recenterIfNearBoundary(pageController);
                },
                itemBuilder: (BuildContext context, int virtualIndex) {
                  final realIndex = _realIndexForVirtual(
                    virtualIndex,
                    itemCount,
                  );
                  final item = widget.items[realIndex];
                  final bool isSelected = hasMultiple
                      ? (realIndex == selectedIndex &&
                          virtualIndex == _activeVirtualPage)
                      : realIndex == selectedIndex;
                  final bool isVisuallySelected = realIndex == selectedIndex;
                  final EdgeInsetsGeometry horizontalGap = hasMultiple
                      ? EdgeInsets.symmetric(horizontal: metrics.spacingXs)
                      : outerPadding;

                  return Padding(
                    padding: horizontalGap,
                    child: AnimatedOpacity(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 160),
                      opacity: isVisuallySelected ? 1.0 : 0.84,
                      child: AnimatedScale(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        scale:
                            !hasMultiple || isVisuallySelected ? 1.0 : 0.96,
                        child: FinanceAccountCard(
                          key: isSelected
                              ? FinanceAccountCarousel.cardKey(item.account.id)
                              : ValueKey<String>(
                                  'finance_account_card_${item.account.id}_v$virtualIndex',
                                ),
                          item: item,
                          isSelected: isVisuallySelected,
                          showActionsMenu: false,
                          onTap: () {
                            if (isSelected) {
                              widget.onOpenDetails(item);
                            } else {
                              _animateOrJumpToVirtualPage(
                                pageController,
                                virtualIndex,
                              );
                            }
                          },
                          onActionSelected: (action) =>
                              _handleCardAction(item, action),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (hasMultiple) ...[
              SizedBox(height: metrics.spacingXxs),
              Padding(
                padding: outerPadding,
                child: _CarouselIndicatorStrip(
                  selectedIndex: selectedIndex,
                  totalCount: itemCount,
                  selectedAccountName: selectedItem.account.name,
                  onPrevious: () => _stepBy(-1),
                  onNext: () => _stepBy(1),
                  onOpenPicker: () =>
                      _openAccountPicker(context, selectedIndex),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Compact pinned sticky account summary shown when vertically scrolling the
/// Accounts workspace past the expanded Daywell account card. Supports smooth
/// circular horizontal swiping between accounts without a Switch button.
class FinanceAccountStickySummaryBar extends StatelessWidget {
  static const Key barKey = ValueKey<String>('finance_account_sticky_bar');

  final FinanceAccountCarouselItem item;
  final int selectedIndex;
  final int totalCount;
  final VoidCallback onTapSummary;
  final VoidCallback? onPreviousAccount;
  final VoidCallback? onNextAccount;

  const FinanceAccountStickySummaryBar({
    super.key,
    required this.item,
    required this.selectedIndex,
    required this.totalCount,
    required this.onTapSummary,
    this.onPreviousAccount,
    this.onNextAccount,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final account = item.account;
    final isLiability = account.type == AccountType.liability;
    final formattedBal = FinanceUiFormatters.formatEtbCents(item.balanceCents);
    final displayBalance = isLiability ? 'Owed: $formattedBal' : formattedBal;
    final accentColor = _resolveAccountAccentColor(
      semantic,
      account,
      item.balanceCents,
    );
    final balanceTone = _resolveAccountBalanceTone(account, item.balanceCents);
    final Color backgroundColor = Color.alphaBlend(
      accentColor.withValues(alpha: isDark ? 0.14 : 0.05),
      semantic.groupedSecondaryBackground,
    );

    final subtitleParts = <String>[
      FinanceUiFormatters.accountSubTypeLabel(account.subType),
      if (totalCount > 1) '${selectedIndex + 1} of $totalCount',
      if (account.subType.isSavingsVault) 'Protected',
      if (item.summary?.isDiscrepancy == true) 'SMS differs',
    ];
    final subtitleText = subtitleParts.join(' · ');

    final Widget summaryTrigger = Semantics(
      button: true,
      label: '${account.name}, $subtitleText, balance $displayBalance. '
          '${totalCount > 1 ? 'Swipe left or right to switch accounts. ' : ''}'
          'Double tap to view account details',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(metrics.smallRadius),
          onTap: onTapSummary,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: metrics.spacingXxs),
              child: Row(
                children: [
                  Container(
                    width: 34.0,
                    height: 34.0,
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(metrics.smallRadius),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      FinanceUiFormatters.accountSubTypeIcon(account.subType),
                      size: DaywellIconSize.compact,
                      color: accentColor,
                    ),
                  ),
                  SizedBox(width: metrics.spacingSm),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          account.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DaywellTypography.headline(
                            color: semantic.labelPrimary,
                          ),
                        ),
                        SizedBox(height: metrics.spacingXxs),
                        Text(
                          subtitleText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DaywellTypography.caption1(
                            color: semantic.labelSecondary,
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
      ),
    );

    final Widget amountReadout = FinanceAmountText(
      text: displayBalance,
      tone: balanceTone,
      maxLines: 1,
      textAlign: TextAlign.end,
    );

    return GestureDetector(
      key: FinanceAccountStickySummaryBar.barKey,
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: totalCount > 1
          ? (DragEndDetails details) {
              final velocity = details.primaryVelocity ?? 0.0;
              if (velocity < -180.0 && onNextAccount != null) {
                onNextAccount!();
              } else if (velocity > 180.0 && onPreviousAccount != null) {
                onPreviousAccount!();
              }
            }
          : null,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: backgroundColor,
          border: Border(
            bottom: BorderSide(color: semantic.separator, width: hairline),
          ),
        ),
        child: SingleChildScrollView(
          primary: false,
          physics: const NeverScrollableScrollPhysics(),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: metrics.screenMarginHorizontal,
              vertical: metrics.spacingXs,
            ),
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(1.0);
                final bool compactStacked =
                    constraints.maxWidth < 460.0 || textScale >= 1.45;
                if (compactStacked) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      summaryTrigger,
                      SizedBox(height: metrics.spacingXxs),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: amountReadout,
                      ),
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: summaryTrigger),
                    SizedBox(width: metrics.spacingSm),
                    amountReadout,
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

/// Pinned [SliverPersistentHeaderDelegate] coordinating vertical collapse
/// between the expanded [FinanceAccountCarousel] deck and the compact
/// [FinanceAccountStickySummaryBar].
class FinanceAccountHeaderSliverDelegate
    extends SliverPersistentHeaderDelegate {
  final List<FinanceAccountCarouselItem> items;
  final String? selectedAccountId;
  final double expandedHeight;
  final double collapsedHeight;
  final double cardHeight;
  final double availableWidth;
  final double textScale;
  final Brightness brightness;
  final bool disableAnimations;
  final ValueChanged<String> onSelectedAccountChanged;
  final ValueChanged<FinanceAccountCarouselItem> onOpenDetails;

  FinanceAccountHeaderSliverDelegate({
    required this.items,
    required this.selectedAccountId,
    required this.expandedHeight,
    required this.collapsedHeight,
    required this.cardHeight,
    required this.availableWidth,
    required this.textScale,
    required this.brightness,
    required this.disableAnimations,
    required this.onSelectedAccountChanged,
    required this.onOpenDetails,
  });

  @override
  double get minExtent => collapsedHeight;

  @override
  double get maxExtent => math.max(collapsedHeight, expandedHeight);

  int get _resolvedIndex {
    if (items.isEmpty) return 0;
    if (selectedAccountId != null) {
      final idx = items.indexWhere((i) => i.account.id == selectedAccountId);
      if (idx >= 0) return idx;
    }
    return 0;
  }

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final double resolvedMax = maxExtent;
    final double resolvedMin = minExtent;
    final double currentExtent =
        (resolvedMax - shrinkOffset).clamp(resolvedMin, resolvedMax);
    final double collapseRange = math.max(1.0, resolvedMax - resolvedMin);
    final double t = (shrinkOffset / collapseRange).clamp(0.0, 1.0);
    final bool showSticky = t >= 0.72;
    final double expandedOpacity =
        t <= 0.48 ? 1.0 : (1.0 - ((t - 0.48) / 0.28).clamp(0.0, 1.0));
    final double stickyOpacity = ((t - 0.66) / 0.24).clamp(0.0, 1.0);

    final selectedIndex = _resolvedIndex;
    final selectedItem = items[selectedIndex];
    final count = items.length;

    final Widget expandedCarousel = Padding(
      padding: EdgeInsets.symmetric(vertical: metrics.spacingXs),
      child: FinanceAccountCarousel(
        items: items,
        selectedAccountId: selectedItem.account.id,
        fixedCardHeight: cardHeight,
        edgeHorizontalPadding: EdgeInsets.symmetric(
          horizontal: metrics.screenMarginHorizontal,
        ),
        onSelectedAccountChanged: onSelectedAccountChanged,
        onOpenDetails: onOpenDetails,
      ),
    );

    final Widget stickySummary = FinanceAccountStickySummaryBar(
      item: selectedItem,
      selectedIndex: selectedIndex,
      totalCount: count,
      onTapSummary: () => onOpenDetails(selectedItem),
      onPreviousAccount: count > 1
          ? () => onSelectedAccountChanged(
                items[(selectedIndex - 1 + count) % count].account.id,
              )
          : null,
      onNextAccount: count > 1
          ? () => onSelectedAccountChanged(
                items[(selectedIndex + 1) % count].account.id,
              )
          : null,
    );

    return ColoredBox(
      color: semantic.groupedBackground,
      child: SizedBox(
        height: currentExtent,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  minHeight: resolvedMax,
                  maxHeight: resolvedMax,
                  child: Opacity(
                    opacity: expandedOpacity,
                    child: IgnorePointer(
                      ignoring: showSticky,
                      child: ExcludeSemantics(
                        excluding: showSticky,
                        child: expandedCarousel,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (stickyOpacity > 0.0 || showSticky)
              Positioned.fill(
                child: Opacity(
                  opacity: stickyOpacity,
                  child: IgnorePointer(
                    ignoring: !showSticky,
                    child: ExcludeSemantics(
                      excluding: !showSticky,
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          height: resolvedMin,
                          width: double.infinity,
                          child: stickySummary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant FinanceAccountHeaderSliverDelegate oldDelegate) {
    return !identical(items, oldDelegate.items) ||
        selectedAccountId != oldDelegate.selectedAccountId ||
        expandedHeight != oldDelegate.expandedHeight ||
        collapsedHeight != oldDelegate.collapsedHeight ||
        cardHeight != oldDelegate.cardHeight ||
        availableWidth != oldDelegate.availableWidth ||
        textScale != oldDelegate.textScale ||
        brightness != oldDelegate.brightness ||
        disableAnimations != oldDelegate.disableAnimations;
  }
}

/// Minimal borderless indicator strip providing subtle circular dot cues,
/// circular `<` / `>` chevrons, and a tappable account counter for users who
/// cannot perform horizontal swipe gestures.
class _CarouselIndicatorStrip extends StatelessWidget {
  final int selectedIndex;
  final int totalCount;
  final String selectedAccountName;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onOpenPicker;

  const _CarouselIndicatorStrip({
    required this.selectedIndex,
    required this.totalCount,
    required this.selectedAccountName,
    required this.onPrevious,
    required this.onNext,
    required this.onOpenPicker,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        DaywellIconButton(
          key: FinanceAccountCarousel.previousButtonKey,
          icon: DaywellIcons.chevronLeft,
          tooltip: 'Previous account',
          semanticLabel: 'Previous account',
          foregroundColor: semantic.labelSecondary,
          onPressed: onPrevious,
        ),
        Flexible(
          child: Semantics(
            button: true,
            label: 'Account ${selectedIndex + 1} of $totalCount: '
                '$selectedAccountName. Double tap to choose an account',
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: FinanceAccountCarousel.accountSelectorKey,
                borderRadius: BorderRadius.circular(metrics.smallRadius),
                onTap: onOpenPicker,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: metrics.minTouchTarget,
                    minWidth: 72.0,
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: metrics.spacingSm,
                      vertical: metrics.spacingXxs,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Wrap(
                          spacing: metrics.spacingXs,
                          runSpacing: metrics.spacingXs,
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            for (var i = 0; i < math.min(totalCount, 8); i++)
                              _IndicatorDot(
                                key: FinanceAccountCarousel.indicatorKey(i),
                                isSelected: i == (selectedIndex % 8),
                              ),
                          ],
                        ),
                        SizedBox(height: metrics.spacingXxs),
                        Text(
                          '${selectedIndex + 1} of $totalCount',
                          style: DaywellTypography.caption1(
                            color: semantic.labelSecondary,
                          ).copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        DaywellIconButton(
          key: FinanceAccountCarousel.nextButtonKey,
          icon: DaywellIcons.chevronRight,
          tooltip: 'Next account',
          semanticLabel: 'Next account',
          foregroundColor: semantic.labelSecondary,
          onPressed: onNext,
        ),
      ],
    );
  }
}

class _IndicatorDot extends StatelessWidget {
  final bool isSelected;

  const _IndicatorDot({
    super.key,
    required this.isSelected,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 160),
      width: isSelected ? 18.0 : 6.0,
      height: 6.0,
      decoration: BoxDecoration(
        color: isSelected ? semantic.tint : semantic.fillPrimary,
        borderRadius: BorderRadius.circular(metrics.pillRadius),
      ),
    );
  }
}

/// Payment-card-inspired Daywell account card using only canonical Daywell
/// tokens and real account information (no Visa branding, no fabricated card
/// numbers, expiry dates, or CVVs).
class FinanceAccountCard extends StatelessWidget {
  final FinanceAccountCarouselItem item;
  final bool isSelected;
  final VoidCallback onTap;
  final ValueChanged<FinanceAccountCardAction>? onActionSelected;
  final bool? showActionsMenu;

  const FinanceAccountCard({
    super.key,
    required this.item,
    required this.isSelected,
    required this.onTap,
    this.onActionSelected,
    this.showActionsMenu,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final account = item.account;
    final summary = item.summary;
    final isLiability = account.type == AccountType.liability;
    final isVault = account.subType.isSavingsVault;
    final isArchived = item.isArchivedView;
    final formattedBal = FinanceUiFormatters.formatEtbCents(item.balanceCents);
    final displayBalance = isLiability ? 'Owed: $formattedBal' : formattedBal;
    final bool renderMenu =
        (showActionsMenu ?? isArchived) && onActionSelected != null;

    final String balanceCaption;
    if (isArchived) {
      balanceCaption =
          isLiability ? 'Archived Owed Balance' : 'Archived Balance';
    } else if (isLiability && item.balanceCents < 0) {
      balanceCaption = 'Prepaid Card Credit';
    } else if (isLiability) {
      balanceCaption = 'Amount Owed';
    } else if (isVault) {
      balanceCaption = 'Protected Vault Balance';
    } else {
      balanceCaption = 'Current Balance';
    }

    final _CardPalette palette = _resolveCardPalette(
      semantic: semantic,
      account: account,
      balanceCents: item.balanceCents,
      isArchived: isArchived,
      isDark: isDark,
    );

    final String typeLabel =
        FinanceUiFormatters.accountSubTypeLabel(account.subType);
    final String statusTag = _buildCompactStatusTag(
      account: account,
      balanceCents: item.balanceCents,
      summary: summary,
      isArchived: isArchived,
    );
    final String? secondaryLine = _buildSecondaryStatusLine(
      account: account,
      balanceCents: item.balanceCents,
      summary: summary,
    );

    final String semanticCardLabel = [
      account.name,
      typeLabel,
      '$balanceCaption: $displayBalance',
      if (isVault) 'Protected vault, excluded from Available to Spend',
      if (summary?.isDiscrepancy == true) 'SMS balance differs',
      if ((summary?.pendingDraftCountForAccount ?? 0) > 0)
        '${summary!.pendingDraftCountForAccount} SMS pending',
      if (isSelected)
        'Selected account. Double tap to view details and balance check'
      else
        'Double tap to select account',
    ].join(', ');

    final double cardRadius = metrics.sheetTopRadius;
    final Color shadowColor = isDark
        ? SharedDesignTokens.shadowFloatingColorDark
        : SharedDesignTokens.shadowFloatingColorLight;

    final Widget cardBody = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Top row: Brand wordmark + subtle account-type mark & ETB / menu.
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 32.0,
              height: 32.0,
              decoration: BoxDecoration(
                color: palette.chipFill,
                borderRadius: BorderRadius.circular(metrics.smallRadius),
              ),
              alignment: Alignment.center,
              child: Icon(
                FinanceUiFormatters.accountSubTypeIcon(account.subType),
                size: DaywellIconSize.sm,
                color: palette.foreground,
              ),
            ),
            SizedBox(width: metrics.spacingSm),
            Expanded(
              child: ExcludeSemantics(
                child: Text(
                  'DAYWELL',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DaywellTypography.caption1(
                    color: palette.foregroundMuted,
                  ).copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.4,
                  ),
                ),
              ),
            ),
            if (renderMenu)
              DaywellContextMenuButton<FinanceAccountCardAction>.finance(
                tooltip: 'Account actions',
                semanticLabel: 'Actions for ${account.name}',
                actions: buildFinanceAccountMenuActions(item),
                onSelected: onActionSelected!,
              )
            else
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: metrics.spacingSm,
                  vertical: metrics.spacingXxs,
                ),
                decoration: BoxDecoration(
                  color: palette.chipFill,
                  borderRadius: BorderRadius.circular(metrics.smallRadius),
                ),
                child: Text(
                  'ETB',
                  maxLines: 1,
                  style: DaywellTypography.caption2(
                    color: palette.foreground,
                  ).copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
          ],
        ),

        // Middle: Prominent tabular account balance.
        Padding(
          padding: EdgeInsets.symmetric(vertical: metrics.spacingSm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                balanceCaption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DaywellTypography.caption1(
                  color: palette.foregroundMuted,
                ).copyWith(fontWeight: FontWeight.w500),
              ),
              SizedBox(height: metrics.spacingXxs),
              Text(
                displayBalance,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: DaywellTypography.title1(
                  color: palette.foreground,
                ).copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),

        // Bottom: Cardholder-style account name + type & concise status cue.
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    account.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: DaywellTypography.headline(
                      color: palette.foreground,
                    ).copyWith(
                      letterSpacing: 0.1,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  SizedBox(height: metrics.spacingXxs),
                  Text(
                    secondaryLine ?? typeLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DaywellTypography.caption1(
                      color: palette.foregroundMuted,
                    ),
                  ),
                ],
              ),
            ),
            if (statusTag.isNotEmpty) ...[
              SizedBox(width: metrics.spacingSm),
              Flexible(
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: metrics.spacingSm,
                    vertical: metrics.spacingXs,
                  ),
                  decoration: BoxDecoration(
                    color: palette.chipFill,
                    borderRadius: BorderRadius.circular(metrics.smallRadius),
                  ),
                  child: Text(
                    statusTag,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: DaywellTypography.caption2(
                      color: palette.foreground,
                    ).copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );

    return Semantics(
      button: true,
      label: semanticCardLabel,
      excludeSemantics: true,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(cardRadius),
          gradient: palette.gradient,
          border: isArchived
              ? Border.all(
                  color: semantic.separator,
                  width: context.daywellHairline,
                )
              : null,
          boxShadow: (!isArchived && isSelected)
              ? [
                  BoxShadow(
                    color: shadowColor.withValues(alpha: isDark ? 0.35 : 0.18),
                    blurRadius: SharedDesignTokens.shadowFloatingBlurRadius,
                    offset: const Offset(
                      SharedDesignTokens.shadowFloatingOffsetX,
                      SharedDesignTokens.shadowFloatingOffsetY,
                    ),
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(cardRadius),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              // Subtle decorative payment-card geometric motif (non-semantic).
              if (!isArchived) ...[
                Positioned(
                  right: -44.0,
                  top: -52.0,
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: Container(
                        width: 176.0,
                        height: 176.0,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: palette.motifColor,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 36.0,
                  bottom: -74.0,
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: Container(
                        width: 148.0,
                        height: 148.0,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: palette.motifColor.withValues(alpha: 0.05),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(cardRadius),
                  onTap: onTap,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: metrics.spacingComfortable,
                      vertical: metrics.spacingMd,
                    ),
                    child: LayoutBuilder(
                      builder: (
                        BuildContext context,
                        BoxConstraints cardConstraints,
                      ) {
                        if (cardConstraints.hasBoundedHeight) {
                          return SingleChildScrollView(
                            primary: false,
                            physics: const ClampingScrollPhysics(),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: math.max(
                                  0.0,
                                  cardConstraints.maxHeight,
                                ),
                              ),
                              child: cardBody,
                            ),
                          );
                        }
                        return cardBody;
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _buildCompactStatusTag({
    required AccountModel account,
    required int balanceCents,
    required AccountReconciliationSummary? summary,
    required bool isArchived,
  }) {
    if (isArchived) return 'Archived';
    if (summary?.isDiscrepancy == true) return 'SMS differs';
    if (account.subType.isSavingsVault) return 'Vault · Protected';
    if (account.subType.isCreditCard && balanceCents < 0) {
      return 'Prepaid Credit';
    }
    if (account.subType.isCreditCard && balanceCents > 0) {
      return 'Liability';
    }
    if (summary?.reportedBalanceCents != null) return 'SMS matched';
    if ((summary?.pendingDraftCountForAccount ?? 0) > 0) {
      return '${summary!.pendingDraftCountForAccount} SMS pending';
    }
    return '';
  }

  String? _buildSecondaryStatusLine({
    required AccountModel account,
    required int balanceCents,
    required AccountReconciliationSummary? summary,
  }) {
    final typeLabel = FinanceUiFormatters.accountSubTypeLabel(account.subType);
    if (summary?.isDiscrepancy == true &&
        (summary?.pendingDraftCountForAccount ?? 0) > 0) {
      return '$typeLabel · ${summary!.pendingDraftCountForAccount} SMS pending';
    }
    if (account.subType.isSavingsVault) {
      return '$typeLabel · Excluded from spending';
    }
    if (account.subType.isCreditCard && balanceCents > 0) {
      return '$typeLabel · Short-term liability';
    }
    if (summary?.latestProviderLabel != null) {
      return '$typeLabel · ${summary!.latestProviderLabel}';
    }
    return typeLabel;
  }
}

@immutable
class _CardPalette {
  final Gradient gradient;
  final Color foreground;
  final Color foregroundMuted;
  final Color chipFill;
  final Color motifColor;

  const _CardPalette({
    required this.gradient,
    required this.foreground,
    required this.foregroundMuted,
    required this.chipFill,
    required this.motifColor,
  });
}

_CardPalette _resolveCardPalette({
  required DaywellSemanticColors semantic,
  required AccountModel account,
  required int balanceCents,
  required bool isArchived,
  required bool isDark,
}) {
  if (isArchived) {
    return _CardPalette(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          semantic.groupedSecondaryBackground,
          semantic.fillTertiary,
        ],
      ),
      foreground: semantic.labelPrimary,
      foregroundMuted: semantic.labelSecondary,
      chipFill: semantic.fillSecondary,
      motifColor: semantic.fillPrimary.withValues(alpha: 0.2),
    );
  }

  const Color onDarkCard = SharedDesignTokens.onPrimaryLight;
  final Color onDarkMuted = onDarkCard.withValues(alpha: 0.82);
  final Color darkChipFill = onDarkCard.withValues(alpha: 0.16);
  final Color darkMotif = onDarkCard.withValues(alpha: 0.08);

  if (account.type == AccountType.liability && balanceCents > 0) {
    final Color deepLiabilityStart = Color.alphaBlend(
      SharedDesignTokens.onSemanticErrorContainerLight.withValues(alpha: 0.72),
      SharedDesignTokens.cardDark,
    );
    final Color deepLiabilityEnd = Color.alphaBlend(
      SharedDesignTokens.semanticError.withValues(alpha: isDark ? 0.42 : 0.56),
      SharedDesignTokens.cardDark,
    );
    return _CardPalette(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [deepLiabilityStart, deepLiabilityEnd],
      ),
      foreground: onDarkCard,
      foregroundMuted: onDarkMuted,
      chipFill: darkChipFill,
      motifColor: darkMotif,
    );
  }

  if (account.subType.isCreditCard && balanceCents < 0) {
    return _CardPalette(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          SharedDesignTokens.primaryEmeraldDark,
          SharedDesignTokens.onSemanticIncomeContainerLight,
        ],
      ),
      foreground: onDarkCard,
      foregroundMuted: onDarkMuted,
      chipFill: darkChipFill,
      motifColor: darkMotif,
    );
  }

  if (account.subType.isSavingsVault) {
    final Color vaultEnd = Color.alphaBlend(
      SharedDesignTokens.semanticTransfer.withValues(
        alpha: isDark ? 0.50 : 0.62,
      ),
      SharedDesignTokens.primaryEmeraldDark,
    );
    return _CardPalette(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          SharedDesignTokens.onSemanticTransferContainerLight,
          vaultEnd,
        ],
      ),
      foreground: onDarkCard,
      foregroundMuted: onDarkMuted,
      chipFill: darkChipFill,
      motifColor: darkMotif,
    );
  }

  // Standard liquid account: Daywell signature deep emerald payment card.
  return _CardPalette(
    gradient: const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        SharedDesignTokens.primaryEmeraldDark,
        SharedDesignTokens.primaryEmerald,
        SharedDesignTokens.primaryEmeraldLight,
      ],
    ),
    foreground: onDarkCard,
    foregroundMuted: onDarkMuted,
    chipFill: darkChipFill,
    motifColor: darkMotif,
  );
}

FinanceAmountTone _resolveAccountBalanceTone(
  AccountModel account,
  int balanceCents,
) {
  if (account.type == AccountType.liability && balanceCents > 0) {
    return FinanceAmountTone.expense;
  }
  if (account.subType.isCreditCard && balanceCents < 0) {
    return FinanceAmountTone.income;
  }
  return FinanceAmountTone.neutral;
}

Color _resolveAccountAccentColor(
  DaywellSemanticColors semantic,
  AccountModel account,
  int balanceCents,
) {
  if (account.type == AccountType.liability) {
    if (balanceCents < 0) {
      return semantic.income;
    }
    return semantic.expense;
  }
  if (account.subType.isSavingsVault) {
    return semantic.transfer;
  }
  return semantic.tint;
}
