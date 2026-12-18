import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/daywell_theme.dart';
import '../../../domain/finance/double_entry_engine.dart';
import '../../../domain/finance/finance_reconciliation.dart';
import '../../screens/finance/finance_formatters.dart';
import '../shared_ui_widgets.dart';
import 'finance_shared_widgets.dart';

/// Menu actions supported on an individual Finance account card.
enum FinanceAccountCardAction {
  details,
  edit,
  reviseOpeningBalance,
  archive,
  unarchive,
  delete,
}

/// Immutable display bundle for an account card in [FinanceAccountCarousel] or
/// archived-account lists.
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
  });

  @override
  State<FinanceAccountCarousel> createState() => _FinanceAccountCarouselState();
}

class _FinanceAccountCarouselState extends State<FinanceAccountCarousel> {
  PageController? _pageController;
  final List<PageController> _retiredControllers = <PageController>[];
  double _currentViewportFraction = 1.0;
  int? _programmaticTargetPage;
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
      if (currentPage != null && currentPage != nextIndex) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final active = _pageController;
          if (!mounted || active == null || !active.hasClients) return;
          final desired = _resolvedIndex;
          final livePage = active.page?.round();
          if (livePage == desired) return;
          _programmaticTargetPage = desired;
          if (MediaQuery.disableAnimationsOf(context)) {
            active.jumpToPage(desired);
            _programmaticTargetPage = null;
          } else {
            unawaited(
              active
                  .animateToPage(
                    desired,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                  )
                  .whenComplete(() {
                if (mounted && _programmaticTargetPage == desired) {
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
        _programmaticTargetPage = index;
        if (MediaQuery.disableAnimationsOf(context)) {
          controller.jumpToPage(index);
          _programmaticTargetPage = null;
        } else {
          unawaited(
            controller
                .animateToPage(
                  index,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                )
                .whenComplete(() {
              if (mounted && _programmaticTargetPage == index) {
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
    final semantic = context.daywellColors;
    final options = <DaywellOptionItem<String>>[
      for (final item in widget.items)
        DaywellOptionItem<String>(
          value: item.account.id,
          title: item.account.name,
          subtitle: _buildPickerSubtitle(item),
          trailingText: item.account.type == AccountType.liability
              ? 'Owed: ${FinanceUiFormatters.formatEtbCents(item.balanceCents)}'
              : FinanceUiFormatters.formatEtbCents(item.balanceCents),
          leadingIcon: FinanceUiFormatters.accountSubTypeIcon(
            item.account.subType,
          ),
          leadingIconColor: _resolveAccountAccentColor(semantic, item.account),
        ),
    ];

    final pickedId = await showDaywellOptionPicker<String>(
      context: context,
      title: 'Switch Account',
      subtitle: 'Jump directly to any active ETB account.',
      options: options,
      selectedValue: widget.items[selectedIndex].account.id,
      enableSearch: widget.items.length > 6,
      searchHintText: 'Search accounts...',
      useFinanceTheme: true,
    );
    if (pickedId == null || !mounted) return;
    final targetIdx =
        widget.items.indexWhere((item) => item.account.id == pickedId);
    if (targetIdx >= 0) {
      _selectIndex(targetIdx);
    }
  }

  String _buildPickerSubtitle(FinanceAccountCarouselItem item) {
    final typeLabel =
        FinanceUiFormatters.accountSubTypeLabel(item.account.subType);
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
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final selectedIndex = _resolvedIndex;
    final selectedItem = widget.items[selectedIndex];
    final hasMultiple = widget.items.length > 1;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final availableWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final viewportFraction = _resolveViewportFraction(
          availableWidth,
          widget.items.length,
        );
        final pageController = _ensurePageController(
          viewportFraction,
          selectedIndex,
        );
        final bool isNarrowScaled = availableWidth < 340.0 && textScale >= 1.5;
        final double scaleFactor = isNarrowScaled ? 250.0 : 210.0;
        final double extraScaled =
            (textScale - 1.0).clamp(0.0, 1.5) * scaleFactor;
        final double cardHeight = math.max(252.0, 252.0 + extraScaled);

        return Column(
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
                  final horizontalGap = hasMultiple
                      ? (index == 0
                          ? EdgeInsets.only(right: metrics.spacingSm)
                          : index == widget.items.length - 1
                              ? EdgeInsets.only(left: metrics.spacingSm)
                              : EdgeInsets.symmetric(
                                  horizontal: metrics.spacingXs,
                                ))
                      : EdgeInsets.zero;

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
              SizedBox(height: metrics.spacingSm),
              _CarouselNavigationStrip(
                selectedIndex: selectedIndex,
                totalCount: widget.items.length,
                selectedAccountName: selectedItem.account.name,
                onPrevious: selectedIndex > 0
                    ? () => _selectIndex(selectedIndex - 1)
                    : null,
                onNext: selectedIndex < widget.items.length - 1
                    ? () => _selectIndex(selectedIndex + 1)
                    : null,
                onOpenPicker: () => _openAccountPicker(context, selectedIndex),
              ),
            ],
            SizedBox(height: metrics.spacingCompact),
            DaywellGroupedSection(
              title: 'Selected Account · ${selectedItem.account.name}',
              subtitle: _selectedAccountRoleSubtitle(selectedItem),
              separatorIndent: DaywellGroupedSection.leadingIconSeparatorIndent(
                context,
              ),
              children: [
                DaywellListRow(
                  leadingIcon: DaywellIcons.info,
                  leadingIconColor: semantic.tint,
                  title: 'View Details & Balance Check',
                  subtitle: _buildDetailsRowSubtitle(selectedItem),
                  showChevron: true,
                  onTap: () => widget.onOpenDetails(selectedItem),
                ),
                DaywellListRow(
                  leadingIcon: DaywellIcons.edit,
                  leadingIconColor: semantic.labelSecondary,
                  title: 'Edit / Starting Balance',
                  subtitle:
                      'Rename account, adjust kind, or review opening date',
                  showChevron: true,
                  onTap: () => widget.onEditAccount(selectedItem),
                ),
                DaywellListRow(
                  leadingIcon: DaywellIcons.balanceScale,
                  leadingIconColor: semantic.labelSecondary,
                  title: 'Adjust Starting Balance',
                  subtitle: 'Post an auditable starting balance revision',
                  showChevron: true,
                  onTap: () => widget.onReviseOpeningBalance(selectedItem),
                ),
                if (widget.onOpenBalanceCheck != null)
                  DaywellListRow(
                    leadingIcon: DaywellIcons.smsApproved,
                    leadingIconColor: semantic.tint,
                    title: 'Open Balance Check Workspace',
                    subtitle: 'Compare recorded ledger vs latest SMS across '
                        'accounts',
                    showChevron: true,
                    onTap: widget.onOpenBalanceCheck,
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  String _selectedAccountRoleSubtitle(FinanceAccountCarouselItem item) {
    if (item.account.subType.isSavingsVault) {
      return 'Protected Savings Vault · Excluded from Available to Spend';
    }
    if (item.account.subType.isCreditCard) {
      if (item.balanceCents < 0) {
        return 'Credit Card with Prepaid Credit · Included in Available to Spend';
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
        vertical: metrics.spacingXs,
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(1.0);
          final bool stackSwitch =
              constraints.maxWidth < 340.0 || textScale >= 1.5;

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
                size: DaywellFinanceButtonSize.medium,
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

/// Restyled Finance account card displaying account identity, subtype, tabular
/// balance/owed amount, Vault/liability/SMS status indicators, and card menu.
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
    final account = item.account;
    final summary = item.summary;
    final isLiability = account.type == AccountType.liability;
    final isVault = account.subType.isSavingsVault;
    final formattedBal = FinanceUiFormatters.formatEtbCents(item.balanceCents);
    final displayBalance = isLiability ? 'Owed: $formattedBal' : formattedBal;
    final accentColor = _resolveAccountAccentColor(semantic, account);

    final FinanceAmountTone balanceTone;
    if (isLiability && item.balanceCents > 0) {
      balanceTone = FinanceAmountTone.expense;
    } else if (account.subType.isCreditCard && item.balanceCents < 0) {
      balanceTone = FinanceAmountTone.income;
    } else {
      balanceTone = FinanceAmountTone.neutral;
    }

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
              width: 40.0,
              height: 40.0,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(metrics.smallRadius),
              ),
              alignment: Alignment.center,
              child: Icon(
                FinanceUiFormatters.accountSubTypeIcon(account.subType),
                size: DaywellIconSize.md,
                color: accentColor,
              ),
            ),
            SizedBox(width: metrics.spacingCompact),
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
                      color: semantic.labelPrimary,
                    ),
                  ),
                  SizedBox(height: metrics.spacingXxs),
                  Text(
                    FinanceUiFormatters.accountSubTypeLabel(account.subType),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ),
                  ),
                ],
              ),
            ),
            DaywellContextMenuButton<FinanceAccountCardAction>.finance(
              tooltip: 'Account actions',
              semanticLabel: 'Actions for ${account.name}',
              actions: [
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
                  icon: item.isArchivedView
                      ? DaywellIcons.unarchive
                      : DaywellIcons.archive,
                ),
                const DaywellMenuAction<FinanceAccountCardAction>(
                  value: FinanceAccountCardAction.delete,
                  label: 'Delete',
                  icon: DaywellIcons.delete,
                  isDestructive: true,
                ),
              ],
              onSelected: onActionSelected,
            ),
          ],
        ),
        SizedBox(height: metrics.spacingCompact),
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
          SizedBox(height: metrics.spacingSm),
          Wrap(
            spacing: metrics.spacingXs,
            runSpacing: metrics.spacingXs,
            children: badges,
          ),
        ],
        SizedBox(height: metrics.spacingSm),
        Text(
          footerNote,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: DaywellTypography.caption1(color: semantic.labelSecondary),
        ),
      ],
    );

    return DaywellCard(
      color: semantic.groupedSecondaryBackground,
      borderColor: isSelected ? semantic.tint : semantic.separator,
      borderWidth: isSelected ? 1.5 : hairline,
      borderRadius: metrics.groupedSectionRadius,
      elevation: metrics.elevationNone,
      onTap: onTap,
      semanticLabel: semanticCardLabel,
      padding: EdgeInsets.all(metrics.spacingMd),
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
    final formattedOpening =
        FinanceUiFormatters.formatEtbCents(account.openingBalanceCents);
    if (summary?.isDiscrepancy == true &&
        summary?.reportedBalanceCents != null &&
        summary?.differenceCents != null) {
      final smsBal =
          FinanceUiFormatters.formatEtbCents(summary!.reportedBalanceCents!);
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
    return 'Starting balance: $formattedOpening (${account.openingBalanceDate})';
  }
}

Color _resolveAccountAccentColor(
  DaywellSemanticColors semantic,
  AccountModel account,
) {
  if (account.type == AccountType.liability) {
    return semantic.expense;
  }
  if (account.subType.isSavingsVault) {
    return semantic.transfer;
  }
  return semantic.tint;
}
