import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_reconciliation.dart';
import '../../screens/finance/finance_formatters.dart';
import '../shared_ui_widgets.dart';
import 'finance_shared_widgets.dart';

/// Menu actions supported on an individual Finance account card or sticky bar.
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

/// Computed scroll extents for the Stage 4.5b collapsible Finance account
/// header based on viewport width, item count, and active text scaling.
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
  final bool compactSticky = availableWidth < 560.0 || textScale >= 1.45;
  final double scaledCollapsedExtra =
      (textScale - 1.0).clamp(0.0, 1.5) * (compactSticky ? 46.0 : 28.0);
  final double minExtent =
      (compactSticky ? 112.0 : 66.0) + scaledCollapsedExtra;

  final bool isNarrowScaled = availableWidth < 340.0 && textScale >= 1.5;
  final double cardScaleFactor = isNarrowScaled ? 210.0 : 170.0;
  final double extraCardScaled =
      (textScale - 1.0).clamp(0.0, 1.5) * cardScaleFactor;
  final double cardHeight = math.max(188.0, 188.0 + extraCardScaled);

  final bool stackSwitch = availableWidth < 348.0 || textScale >= 1.5;
  final double stripHeight = !hasMultiple
      ? 0.0
      : (stackSwitch ? 128.0 : 56.0) +
          (textScale - 1.0).clamp(0.0, 1.5) * (stackSwitch ? 96.0 : 48.0);
  final double stripGap = hasMultiple ? metrics.spacingXs : 0.0;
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

/// Shared Finance account-switcher sheet powered by [showDaywellOptionPicker].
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
    title: 'Switch Account',
    subtitle: 'Jump directly to any active ETB account.',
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

/// Horizontally navigable Finance account carousel built strictly on Flutter's
/// [PageView] and Stage 3/4.1 Daywell Finance components without external
/// carousel packages.
class FinanceAccountCarousel extends StatefulWidget {
  static const Key pageViewKey = ValueKey<String>(
    'finance_account_carousel_page_view',
  );
  static const Key previousButtonKey = ValueKey<String>(
    'finance_account_carousel_prev_btn',
  );
  static const Key nextButtonKey = ValueKey<String>(
    'finance_account_carousel_next_btn',
  );
  static const Key switchAccountButtonKey = ValueKey<String>(
    'finance_account_carousel_switch_btn',
  );

  static Key cardKey(String accountId) =>
      ValueKey<String>('finance_account_card_$accountId');

  static Key indicatorKey(int index) =>
      ValueKey<String>('finance_account_indicator_$index');

  final List<FinanceAccountCarouselItem> items;
  final String? selectedAccountId;
  final ValueChanged<String> onSelectedAccountChanged;
  final ValueChanged<FinanceAccountCarouselItem> onOpenDetails;
  final ValueChanged<FinanceAccountCarouselItem> onEditAccount;
  final ValueChanged<FinanceAccountCarouselItem> onReviseOpeningBalance;
  final ValueChanged<FinanceAccountCarouselItem> onToggleArchiveAccount;
  final ValueChanged<FinanceAccountCarouselItem> onDeleteAccount;
  final VoidCallback? onOpenBalanceCheck;
  final bool includeSelectedActionsSection;
  final double? fixedCardHeight;
  final EdgeInsetsGeometry? edgeHorizontalPadding;

  const FinanceAccountCarousel({
    super.key,
    required this.items,
    required this.selectedAccountId,
    required this.onSelectedAccountChanged,
    required this.onOpenDetails,
    required this.onEditAccount,
    required this.onReviseOpeningBalance,
    required this.onToggleArchiveAccount,
    required this.onDeleteAccount,
    this.onOpenBalanceCheck,
    this.includeSelectedActionsSection = true,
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
  int? _programmaticTargetPage;
  int _programmaticRequestId = 0;
  int? _pendingSyncTargetPage;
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
    int targetIndex,
  ) {
    final existing = _pageController;
    if (existing == null) {
      _currentViewportFraction = viewportFraction;
      final created = PageController(
        initialPage: targetIndex,
        viewportFraction: viewportFraction,
        keepPage: false,
      );
      _pageController = created;
      return created;
    }
    if ((_currentViewportFraction - viewportFraction).abs() > 0.005) {
      // Never dispose a controller synchronously during build while PageView's
      // ScrollableState may still hold it until didUpdateWidget runs.
      _retiredControllers.add(existing);
      _programmaticTargetPage = targetIndex;
      _pendingSyncTargetPage = targetIndex;
      _currentViewportFraction = viewportFraction;
      final replacement = PageController(
        initialPage: targetIndex,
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
        _pendingSyncTargetPage = null;
        return;
      }
      final expectedTarget = _pendingSyncTargetPage;
      _pendingSyncTargetPage = null;
      final active = _pageController;
      final desired = _resolvedIndex;
      if (active != null && active.hasClients && widget.items.isNotEmpty) {
        final livePage = active.page;
        if (livePage == null || (livePage - desired).abs() > 0.01) {
          active.jumpToPage(desired);
        }
      }
      if (expectedTarget != null &&
          (_programmaticTargetPage == expectedTarget ||
              _programmaticTargetPage == desired)) {
        _programmaticTargetPage = null;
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
    if (widget.items.isEmpty) return;
    final nextIndex = _resolvedIndex;
    final controller = _pageController;
    if (controller != null && controller.hasClients) {
      final currentPage = controller.page?.round();
      if (currentPage != null &&
          currentPage != nextIndex &&
          _programmaticTargetPage != nextIndex) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final active = _pageController;
          if (!mounted || active == null || !active.hasClients) return;
          final desired = _resolvedIndex;
          final livePage = active.page?.round();
          if (livePage == desired || _programmaticTargetPage == desired) return;
          final requestId = ++_programmaticRequestId;
          _programmaticTargetPage = desired;
          if (MediaQuery.disableAnimationsOf(context)) {
            active.jumpToPage(desired);
            if (_programmaticRequestId == requestId) {
              _programmaticTargetPage = null;
            }
          } else {
            unawaited(
              active
                  .animateToPage(
                desired,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
              )
                  .whenComplete(() {
                if (mounted && _programmaticRequestId == requestId) {
                  _programmaticTargetPage = null;
                }
              }),
            );
          }
        });
      }
    }
  }

  void _selectIndex(int index) {
    if (index < 0 || index >= widget.items.length) return;
    final item = widget.items[index];
    if (item.account.id != widget.selectedAccountId) {
      widget.onSelectedAccountChanged(item.account.id);
    }
    final controller = _pageController;
    if (controller != null && controller.hasClients) {
      final currentPage = controller.page?.round();
      if (currentPage != index) {
        final requestId = ++_programmaticRequestId;
        _programmaticTargetPage = index;
        if (MediaQuery.disableAnimationsOf(context)) {
          controller.jumpToPage(index);
          if (_programmaticRequestId == requestId) {
            _programmaticTargetPage = null;
          }
        } else {
          unawaited(
            controller
                .animateToPage(
              index,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
            )
                .whenComplete(() {
              if (mounted && _programmaticRequestId == requestId) {
                _programmaticTargetPage = null;
              }
            }),
          );
        }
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
      _selectIndex(targetIdx);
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
        widget.onEditAccount(item);
      case FinanceAccountCardAction.reviseOpeningBalance:
        widget.onReviseOpeningBalance(item);
      case FinanceAccountCardAction.archive:
      case FinanceAccountCardAction.unarchive:
        widget.onToggleArchiveAccount(item);
      case FinanceAccountCardAction.delete:
        widget.onDeleteAccount(item);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) {
      return const SizedBox.shrink();
    }
    final metrics = context.daywellMetrics;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final selectedIndex = _resolvedIndex;
    final selectedItem = widget.items[selectedIndex];
    final hasMultiple = widget.items.length > 1;
    final EdgeInsetsGeometry outerPadding =
        widget.edgeHorizontalPadding ?? EdgeInsets.zero;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final availableWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final viewportFraction = _resolveViewportFraction(
          availableWidth,
          widget.items.length,
        );
        final bool isNarrowScaled = availableWidth < 340.0 && textScale >= 1.5;
        final double scaleFactor = isNarrowScaled ? 210.0 : 170.0;
        final double extraScaled =
            (textScale - 1.0).clamp(0.0, 1.5) * scaleFactor;
        final double cardHeight =
            widget.fixedCardHeight ?? math.max(188.0, 188.0 + extraScaled);
        final pageController = _ensurePageController(
          viewportFraction,
          selectedIndex,
        );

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
                itemCount: widget.items.length,
                onPageChanged: (int page) {
                  if (_programmaticTargetPage != null &&
                      page != _programmaticTargetPage) {
                    return;
                  }
                  if (_programmaticTargetPage == page) {
                    _programmaticTargetPage = null;
                  }
                  if (page >= 0 && page < widget.items.length) {
                    final accountId = widget.items[page].account.id;
                    if (accountId != widget.selectedAccountId) {
                      widget.onSelectedAccountChanged(accountId);
                    }
                  }
                },
                itemBuilder: (BuildContext context, int index) {
                  final item = widget.items[index];
                  final isSelected = index == selectedIndex;
                  final EdgeInsetsGeometry horizontalGap = hasMultiple
                      ? EdgeInsets.symmetric(horizontal: metrics.spacingXs)
                      : outerPadding;

                  return Padding(
                    padding: horizontalGap,
                    child: AnimatedOpacity(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 160),
                      opacity: isSelected ? 1.0 : 0.88,
                      child: FinanceAccountCard(
                        key: FinanceAccountCarousel.cardKey(item.account.id),
                        item: item,
                        isSelected: isSelected,
                        onTap: () {
                          if (isSelected) {
                            widget.onOpenDetails(item);
                          } else {
                            _selectIndex(index);
                          }
                        },
                        onActionSelected: (action) =>
                            _handleCardAction(item, action),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (hasMultiple) ...[
              SizedBox(height: metrics.spacingXs),
              Padding(
                padding: outerPadding,
                child: _CarouselNavigationStrip(
                  selectedIndex: selectedIndex,
                  totalCount: widget.items.length,
                  selectedAccountName: selectedItem.account.name,
                  onPrevious: selectedIndex > 0
                      ? () => _selectIndex(selectedIndex - 1)
                      : null,
                  onNext: selectedIndex < widget.items.length - 1
                      ? () => _selectIndex(selectedIndex + 1)
                      : null,
                  onOpenPicker: () =>
                      _openAccountPicker(context, selectedIndex),
                ),
              ),
            ],
            if (widget.includeSelectedActionsSection) ...[
              SizedBox(height: metrics.spacingCompact),
              Padding(
                padding: outerPadding,
                child: FinanceSelectedAccountActionsSection(
                  item: selectedItem,
                  onOpenDetails: () => widget.onOpenDetails(selectedItem),
                  onEditAccount: () => widget.onEditAccount(selectedItem),
                  onReviseOpeningBalance: () =>
                      widget.onReviseOpeningBalance(selectedItem),
                  onOpenBalanceCheck: widget.onOpenBalanceCheck,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Selected account quick-action section kept directly below the account header
/// (or inside standalone [FinanceAccountCarousel]).
class FinanceSelectedAccountActionsSection extends StatelessWidget {
  final FinanceAccountCarouselItem item;
  final VoidCallback onOpenDetails;
  final VoidCallback onEditAccount;
  final VoidCallback onReviseOpeningBalance;
  final VoidCallback? onOpenBalanceCheck;

  const FinanceSelectedAccountActionsSection({
    super.key,
    required this.item,
    required this.onOpenDetails,
    required this.onEditAccount,
    required this.onReviseOpeningBalance,
    this.onOpenBalanceCheck,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final EdgeInsetsGeometry rowPadding = EdgeInsets.symmetric(
      horizontal: metrics.spacingMd,
      vertical: metrics.spacingXs,
    );
    return DaywellGroupedSection(
      title: 'Selected Account · ${item.account.name}',
      subtitle: _selectedAccountRoleSubtitle(item),
      separatorIndent: DaywellGroupedSection.leadingIconSeparatorIndent(
        context,
      ),
      children: [
        DaywellListRow(
          leadingIcon: DaywellIcons.info,
          leadingIconColor: semantic.tint,
          title: 'View Details & Balance Check',
          subtitle: _buildDetailsRowSubtitle(item),
          contentPadding: rowPadding,
          minHeight: metrics.minTouchTarget,
          showChevron: true,
          onTap: onOpenDetails,
        ),
        DaywellListRow(
          leadingIcon: DaywellIcons.edit,
          leadingIconColor: semantic.labelSecondary,
          title: 'Edit / Starting Balance',
          subtitle: 'Rename account, adjust kind, or review opening date',
          contentPadding: rowPadding,
          minHeight: metrics.minTouchTarget,
          showChevron: true,
          onTap: onEditAccount,
        ),
        DaywellListRow(
          leadingIcon: DaywellIcons.balanceScale,
          leadingIconColor: semantic.labelSecondary,
          title: 'Adjust Starting Balance',
          subtitle: 'Post an auditable starting balance revision',
          contentPadding: rowPadding,
          minHeight: metrics.minTouchTarget,
          showChevron: true,
          onTap: onReviseOpeningBalance,
        ),
        if (onOpenBalanceCheck != null)
          DaywellListRow(
            leadingIcon: DaywellIcons.smsApproved,
            leadingIconColor: semantic.tint,
            title: 'Open Balance Check Workspace',
            subtitle: 'Compare recorded ledger vs latest SMS across accounts',
            contentPadding: rowPadding,
            minHeight: metrics.minTouchTarget,
            showChevron: true,
            onTap: onOpenBalanceCheck,
          ),
      ],
    );
  }

  String _selectedAccountRoleSubtitle(FinanceAccountCarouselItem item) {
    if (item.account.subType.isSavingsVault) {
      return 'Protected Savings Vault · Excluded from Available to Spend';
    }
    if (item.account.subType.isCreditCard) {
      if (item.balanceCents < 0) {
        return 'Credit Card with Prepaid Credit · '
            'Included in Available to Spend';
      }
      return 'Short-Term Credit Liability · Reduces Available to Spend';
    }
    return 'Everyday Liquid Account · Included in Available to Spend';
  }

  String _buildDetailsRowSubtitle(FinanceAccountCarouselItem item) {
    final summary = item.summary;
    if (summary == null) {
      return 'Recent activity and SMS balance comparison';
    }
    if (summary.isDiscrepancy && summary.differenceCents != null) {
      final diffText = FinanceUiFormatters.formatEtbCents(
        summary.differenceCents!,
        includePlusSign: true,
      );
      return 'Latest SMS differs by $diffText';
    }
    if (summary.pendingDraftCountForAccount > 0) {
      return '${summary.pendingDraftCountForAccount} SMS draft(s) awaiting '
          'review';
    }
    if (summary.reportedBalanceCents != null) {
      return 'Latest SMS matches recorded balance';
    }
    return 'Recent activity and SMS balance comparison';
  }
}

/// Compact pinned sticky account summary shown when vertically scrolling the
/// Accounts workspace past the expanded Daywell account card.
class FinanceAccountStickySummaryBar extends StatelessWidget {
  static const Key barKey = ValueKey<String>('finance_account_sticky_bar');
  static const Key switchButtonKey = ValueKey<String>(
    'finance_account_sticky_switch_btn',
  );
  static const Key actionsButtonKey = ValueKey<String>(
    'finance_account_sticky_actions_btn',
  );

  final FinanceAccountCarouselItem item;
  final int selectedIndex;
  final int totalCount;
  final VoidCallback onTapSummary;
  final VoidCallback? onPreviousAccount;
  final VoidCallback? onNextAccount;
  final VoidCallback? onOpenPicker;
  final ValueChanged<FinanceAccountCardAction> onActionSelected;

  const FinanceAccountStickySummaryBar({
    super.key,
    required this.item,
    required this.selectedIndex,
    required this.totalCount,
    required this.onTapSummary,
    this.onPreviousAccount,
    this.onNextAccount,
    this.onOpenPicker,
    required this.onActionSelected,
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

    final Widget actionsMenu =
        DaywellContextMenuButton<FinanceAccountCardAction>.finance(
      key: FinanceAccountStickySummaryBar.actionsButtonKey,
      tooltip: 'Selected account actions',
      semanticLabel: 'Actions for ${account.name}',
      actions: buildFinanceAccountMenuActions(item),
      onSelected: onActionSelected,
    );

    final Widget amountReadout = FinanceAmountText(
      text: displayBalance,
      tone: balanceTone,
      maxLines: 1,
      textAlign: TextAlign.end,
    );

    final Widget? switchButton = (totalCount > 1 && onOpenPicker != null)
        ? DaywellButton.finance(
            key: FinanceAccountStickySummaryBar.switchButtonKey,
            label: 'Switch',
            leadingIcon: DaywellIcons.sortOrder,
            variant: DaywellFinanceButtonVariant.tinted,
            size: DaywellFinanceButtonSize.small,
            semanticLabel: 'Switch selected account',
            onPressed: onOpenPicker,
          )
        : null;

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
                    constraints.maxWidth < 528.0 || textScale >= 1.45;
                if (compactStacked) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(child: summaryTrigger),
                          actionsMenu,
                        ],
                      ),
                      SizedBox(height: metrics.spacingXxs),
                      Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: amountReadout,
                            ),
                          ),
                          if (switchButton != null) ...[
                            SizedBox(width: metrics.spacingSm),
                            switchButton,
                          ],
                        ],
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
                    if (switchButton != null) ...[
                      SizedBox(width: metrics.spacingSm),
                      switchButton,
                    ],
                    actionsMenu,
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
  final ValueChanged<FinanceAccountCarouselItem> onEditAccount;
  final ValueChanged<FinanceAccountCarouselItem> onReviseOpeningBalance;
  final ValueChanged<FinanceAccountCarouselItem> onToggleArchiveAccount;
  final ValueChanged<FinanceAccountCarouselItem> onDeleteAccount;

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
    required this.onEditAccount,
    required this.onReviseOpeningBalance,
    required this.onToggleArchiveAccount,
    required this.onDeleteAccount,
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

    final Widget expandedCarousel = Padding(
      padding: EdgeInsets.symmetric(vertical: metrics.spacingXs),
      child: FinanceAccountCarousel(
        items: items,
        selectedAccountId: selectedItem.account.id,
        includeSelectedActionsSection: false,
        fixedCardHeight: cardHeight,
        edgeHorizontalPadding: EdgeInsets.symmetric(
          horizontal: metrics.screenMarginHorizontal,
        ),
        onSelectedAccountChanged: onSelectedAccountChanged,
        onOpenDetails: onOpenDetails,
        onEditAccount: onEditAccount,
        onReviseOpeningBalance: onReviseOpeningBalance,
        onToggleArchiveAccount: onToggleArchiveAccount,
        onDeleteAccount: onDeleteAccount,
      ),
    );

    final Widget stickySummary = FinanceAccountStickySummaryBar(
      item: selectedItem,
      selectedIndex: selectedIndex,
      totalCount: items.length,
      onTapSummary: () => onOpenDetails(selectedItem),
      onPreviousAccount: selectedIndex > 0
          ? () => onSelectedAccountChanged(items[selectedIndex - 1].account.id)
          : null,
      onNextAccount: selectedIndex < items.length - 1
          ? () => onSelectedAccountChanged(items[selectedIndex + 1].account.id)
          : null,
      onOpenPicker: items.length > 1
          ? () async {
              final pickedId = await showFinanceAccountSwitchPicker(
                context,
                items: items,
                selectedAccountId: selectedItem.account.id,
              );
              if (pickedId != null && pickedId != selectedItem.account.id) {
                onSelectedAccountChanged(pickedId);
              }
            }
          : null,
      onActionSelected: (FinanceAccountCardAction action) {
        switch (action) {
          case FinanceAccountCardAction.details:
            onOpenDetails(selectedItem);
          case FinanceAccountCardAction.edit:
            onEditAccount(selectedItem);
          case FinanceAccountCardAction.reviseOpeningBalance:
            onReviseOpeningBalance(selectedItem);
          case FinanceAccountCardAction.archive:
          case FinanceAccountCardAction.unarchive:
            onToggleArchiveAccount(selectedItem);
          case FinanceAccountCardAction.delete:
            onDeleteAccount(selectedItem);
        }
      },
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

class _CarouselNavigationStrip extends StatelessWidget {
  final int selectedIndex;
  final int totalCount;
  final String selectedAccountName;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback onOpenPicker;

  const _CarouselNavigationStrip({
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
    final hairline = context.daywellHairline;

    return DaywellCard(
      color: semantic.groupedSecondaryBackground,
      borderColor: semantic.separator,
      borderWidth: hairline,
      borderRadius: metrics.groupedSectionRadius,
      elevation: metrics.elevationNone,
      padding: EdgeInsets.symmetric(
        horizontal: metrics.spacingSm,
        vertical: metrics.spacingXxs,
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(1.0);
          final bool stackSwitch =
              constraints.maxWidth < 332.0 || textScale >= 1.5;

          final Widget pagerCluster = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DaywellIconButton(
                key: FinanceAccountCarousel.previousButtonKey,
                icon: DaywellIcons.chevronLeft,
                tooltip: 'Previous account',
                semanticLabel: 'Previous account',
                onPressed: onPrevious,
              ),
              Flexible(
                child: Semantics(
                  label: 'Account ${selectedIndex + 1} of $totalCount: '
                      '$selectedAccountName',
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        spacing: metrics.spacingXs,
                        runSpacing: metrics.spacingXs,
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (var i = 0; i < totalCount; i++)
                            _IndicatorDot(
                              key: FinanceAccountCarousel.indicatorKey(i),
                              isSelected: i == selectedIndex,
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
              DaywellIconButton(
                key: FinanceAccountCarousel.nextButtonKey,
                icon: DaywellIcons.chevronRight,
                tooltip: 'Next account',
                semanticLabel: 'Next account',
                onPressed: onNext,
              ),
            ],
          );

          if (stackSwitch) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: pagerCluster),
                SizedBox(height: metrics.spacingXs),
                DaywellButton.finance(
                  key: FinanceAccountCarousel.switchAccountButtonKey,
                  label: 'Switch Account ($totalCount)',
                  leadingIcon: DaywellIcons.sortOrder,
                  variant: DaywellFinanceButtonVariant.tinted,
                  size: DaywellFinanceButtonSize.medium,
                  fullWidth: true,
                  semanticLabel: 'Switch selected account',
                  onPressed: onOpenPicker,
                ),
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: pagerCluster),
              SizedBox(width: metrics.spacingSm),
              DaywellButton.finance(
                key: FinanceAccountCarousel.switchAccountButtonKey,
                label: 'Switch',
                leadingIcon: DaywellIcons.sortOrder,
                variant: DaywellFinanceButtonVariant.tinted,
                size: DaywellFinanceButtonSize.small,
                semanticLabel: 'Switch selected account',
                onPressed: onOpenPicker,
              ),
            ],
          );
        },
      ),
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

/// Prominent Daywell-branded Finance account card displaying account identity,
/// subtype, tabular balance/owed amount, Vault/liability/SMS status indicators,
/// and card actions menu.
class FinanceAccountCard extends StatelessWidget {
  final FinanceAccountCarouselItem item;
  final bool isSelected;
  final VoidCallback onTap;
  final ValueChanged<FinanceAccountCardAction> onActionSelected;

  const FinanceAccountCard({
    super.key,
    required this.item,
    required this.isSelected,
    required this.onTap,
    required this.onActionSelected,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final account = item.account;
    final summary = item.summary;
    final isLiability = account.type == AccountType.liability;
    final isVault = account.subType.isSavingsVault;
    final formattedBal = FinanceUiFormatters.formatEtbCents(item.balanceCents);
    final displayBalance = isLiability ? 'Owed: $formattedBal' : formattedBal;
    final accentColor = _resolveAccountAccentColor(
      semantic,
      account,
      item.balanceCents,
    );
    final balanceTone = _resolveAccountBalanceTone(account, item.balanceCents);

    final Color cardSurfaceColor = isSelected
        ? Color.alphaBlend(
            accentColor.withValues(alpha: isDark ? 0.14 : 0.05),
            semantic.groupedSecondaryBackground,
          )
        : semantic.groupedSecondaryBackground;

    final String balanceCaption;
    if (item.isArchivedView) {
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

    final badges = _buildStatusBadges(account, item.balanceCents, summary);
    final footerNote = _buildFooterNote(item);

    final String semanticCardLabel = [
      account.name,
      FinanceUiFormatters.accountSubTypeLabel(account.subType),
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

    final Widget bodyColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 36.0,
              height: 36.0,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(metrics.smallRadius),
              ),
              alignment: Alignment.center,
              child: Icon(
                FinanceUiFormatters.accountSubTypeIcon(account.subType),
                size: DaywellIconSize.compact,
                color: accentColor,
              ),
            ),
            SizedBox(width: metrics.spacingCompact),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: metrics.spacingXs,
                    runSpacing: metrics.spacingXxs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ExcludeSemantics(
                        child: Text(
                          'DAYWELL',
                          style: DaywellTypography.caption2(
                            color: accentColor,
                          ).copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      Text(
                        FinanceUiFormatters.accountSubTypeLabel(
                          account.subType,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DaywellTypography.caption1(
                          color: semantic.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: metrics.spacingXxs),
                  Text(
                    account.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: DaywellTypography.headline(
                      color: semantic.labelPrimary,
                    ),
                  ),
                ],
              ),
            ),
            DaywellContextMenuButton<FinanceAccountCardAction>.finance(
              tooltip: 'Account actions',
              semanticLabel: 'Actions for ${account.name}',
              actions: buildFinanceAccountMenuActions(item),
              onSelected: onActionSelected,
            ),
          ],
        ),
        SizedBox(height: metrics.spacingSm),
        Text(
          balanceCaption,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DaywellTypography.caption1(color: semantic.labelSecondary),
        ),
        SizedBox(height: metrics.spacingXxs),
        FinanceAmountText(
          text: displayBalance,
          tone: balanceTone,
          isProminent: true,
          maxLines: 2,
        ),
        if (badges.isNotEmpty) ...[
          SizedBox(height: metrics.spacingXs),
          Wrap(
            spacing: metrics.spacingXs,
            runSpacing: metrics.spacingXs,
            children: badges,
          ),
        ],
        SizedBox(height: metrics.spacingXs),
        Text(
          footerNote,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: DaywellTypography.caption1(color: semantic.labelSecondary),
        ),
      ],
    );

    return DaywellCard(
      color: cardSurfaceColor,
      borderColor: isSelected ? accentColor : semantic.separator,
      borderWidth: isSelected ? 1.5 : hairline,
      borderRadius: metrics.groupedSectionRadius,
      elevation: metrics.elevationNone,
      onTap: onTap,
      semanticLabel: semanticCardLabel,
      padding: EdgeInsets.symmetric(
        horizontal: metrics.spacingMd,
        vertical: metrics.spacingCompact,
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints cardConstraints) {
          if (cardConstraints.hasBoundedHeight) {
            return SingleChildScrollView(
              primary: false,
              physics: const ClampingScrollPhysics(),
              child: bodyColumn,
            );
          }
          return bodyColumn;
        },
      ),
    );
  }

  List<Widget> _buildStatusBadges(
    AccountModel account,
    int balanceCents,
    AccountReconciliationSummary? summary,
  ) {
    final badges = <Widget>[];
    if (account.subType.isCreditCard && balanceCents < 0) {
      badges.add(
        const DaywellStatusBadge.finance(
          label: 'Prepaid Credit',
          tone: DaywellStatusTone.success,
          icon: DaywellIcons.checkCircleOutline,
          compact: true,
        ),
      );
    } else if (account.subType.isCreditCard && balanceCents > 0) {
      badges.add(
        const DaywellStatusBadge.finance(
          label: 'Liability · Deducted',
          tone: DaywellStatusTone.warning,
          icon: DaywellIcons.card,
          compact: true,
        ),
      );
    }
    if (account.subType.isSavingsVault) {
      badges.add(
        const DaywellStatusBadge.finance(
          label: 'Vault · Protected',
          tone: DaywellStatusTone.info,
          icon: DaywellIcons.lock,
          compact: true,
        ),
      );
    }
    if (summary?.isDiscrepancy == true) {
      badges.add(
        const DaywellStatusBadge.finance(
          label: 'SMS differs',
          tone: DaywellStatusTone.warning,
          icon: DaywellIcons.warning,
          compact: true,
        ),
      );
    } else if (summary?.reportedBalanceCents != null) {
      badges.add(
        const DaywellStatusBadge.finance(
          label: 'SMS matched',
          tone: DaywellStatusTone.success,
          icon: DaywellIcons.checkCircleOutline,
          compact: true,
        ),
      );
    }
    if ((summary?.pendingDraftCountForAccount ?? 0) > 0) {
      badges.add(
        DaywellStatusBadge.finance(
          label: '${summary!.pendingDraftCountForAccount} SMS pending',
          tone: DaywellStatusTone.info,
          icon: DaywellIcons.sms,
          compact: true,
        ),
      );
    }
    return badges;
  }

  String _buildFooterNote(FinanceAccountCarouselItem item) {
    final account = item.account;
    final summary = item.summary;
    final formattedOpening = FinanceUiFormatters.formatEtbCents(
      account.openingBalanceCents,
    );
    if (summary?.isDiscrepancy == true &&
        summary?.reportedBalanceCents != null &&
        summary?.differenceCents != null) {
      final smsBal = FinanceUiFormatters.formatEtbCents(
        summary!.reportedBalanceCents!,
      );
      final diffBal = FinanceUiFormatters.formatEtbCents(
        summary.differenceCents!,
        includePlusSign: true,
      );
      return 'Latest SMS: $smsBal ($diffBal vs ledger)';
    }
    if (account.subType.isSavingsVault) {
      return 'Excluded from Available to Spend · Start $formattedOpening';
    }
    if (account.subType.isCreditCard && item.balanceCents > 0) {
      return 'Reduces Available to Spend · Start $formattedOpening';
    }
    if (summary?.latestProviderLabel != null &&
        summary?.latestReportedAtLabel != null) {
      return 'Latest ${summary!.latestProviderLabel} SMS · '
          '${summary.latestReportedAtLabel}';
    }
    return 'Starting balance: $formattedOpening '
        '(${account.openingBalanceDate})';
  }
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
