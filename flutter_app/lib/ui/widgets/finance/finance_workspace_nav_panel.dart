import 'package:flutter/material.dart';

import '../../../core/theme/daywell_theme.dart';
import '../../screens/finance/finance_navigation.dart';
import '../shared_ui_widgets.dart';

/// Isolated presentation sidebar panel for the Finance workspace (Stage F5).
///
/// Renders the 15 visible destinations defined in [kFinanceVisibleDestinations]
/// grouped by [FinanceNavGroup] using [DaywellWorkspaceNavSectionHeader] and
/// [DaywellWorkspaceNavRow], styled with Stage 4.1 [DaywellFinanceTheme]
/// grouped backgrounds and DPR-aware [DaywellHairline] separators.
/// Compatibility-only destinations without visible metadata (such as
/// [FinanceDestination.legacyMore]) are never rendered and simply leave all
/// visible rows unselected.
class FinanceWorkspaceNavPanel extends StatelessWidget {
  /// Default expanded sidebar width aligned with the Notes workspace panel.
  static const double sidebarWidth = 248.0;

  static const Key panelKey = ValueKey<String>('finance_workspace_nav_panel');
  static const Key scrollViewKey =
      ValueKey<String>('finance_workspace_nav_scroll');
  static const Key closeButtonKey = ValueKey<String>('finance_nav_close_btn');

  /// Returns the stable widget key for a navigation section container.
  static Key sectionKey(FinanceNavGroup group) =>
      ValueKey<String>('finance_nav_section_${group.name}');

  /// Returns the stable widget key for a destination row using its canonical ID.
  static Key itemKey(FinanceDestination destination) =>
      ValueKey<String>('finance_nav_item_${destination.id}');

  /// Currently active Finance destination. When set to a destination without
  /// visible sidebar metadata (e.g. [FinanceDestination.legacyMore]), no row is
  /// highlighted.
  final FinanceDestination selectedDestination;

  /// Invoked when the user taps a visible destination row.
  final ValueChanged<FinanceDestination> onDestinationSelected;

  /// Optional per-destination trailing counts (for example, pending SMS Drafts).
  /// Missing or non-positive entries default to `0` (no count rendered).
  final Map<FinanceDestination, int> counts;

  /// Controls whether the conditional [FinanceDestination.legacyArchive] item
  /// is shown under Review & Reconciliation. Defaults to `true` so standalone
  /// panel callers render all 15 metadata entries unless explicitly gated.
  final bool showLegacyArchive;

  /// Whether to render a compact navigation header with a close button (used
  /// inside mobile [Drawer] presentations).
  final bool showCloseButton;

  /// Callback invoked when the optional close button is pressed.
  final VoidCallback? onClose;

  const FinanceWorkspaceNavPanel({
    super.key,
    required this.selectedDestination,
    required this.onDestinationSelected,
    this.counts = const <FinanceDestination, int>{},
    this.showLegacyArchive = true,
    this.showCloseButton = false,
    this.onClose,
  });

  int _resolvedCount(FinanceDestination destination) {
    final value = counts[destination] ?? 0;
    return value > 0 ? value : 0;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = context.daywellHairline;
    final visibleSelection =
        financeDestinationSpecFor(selectedDestination)?.destination;

    final children = <Widget>[];
    for (final group in FinanceNavGroup.values) {
      final groupItems = financeDestinationsForGroup(group)
          .where(
            (spec) =>
                showLegacyArchive ||
                spec.destination != FinanceDestination.legacyArchive,
          )
          .toList(growable: false);
      if (groupItems.isEmpty) {
        continue;
      }
      if (children.isNotEmpty) {
        children.add(
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: metrics.spacingSm,
              vertical: metrics.spacingCompact,
            ),
            child: Divider(
              height: hairline,
              thickness: hairline,
              color: semantic.separator,
            ),
          ),
        );
      }
      children.add(
        Column(
          key: sectionKey(group),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DaywellWorkspaceNavSectionHeader(
              label: group.label.toUpperCase(),
              color: semantic.labelSecondary,
            ),
            SizedBox(height: metrics.spacingXs),
            for (final spec in groupItems)
              DaywellWorkspaceNavRow(
                itemKey: itemKey(spec.destination),
                label: spec.label,
                icon: spec.icon,
                count: _resolvedCount(spec.destination),
                isSelected: visibleSelection == spec.destination,
                colorScheme: colorScheme,
                semantic: semantic,
                textTheme: textTheme,
                onTap: () => onDestinationSelected(spec.destination),
              ),
          ],
        ),
      );
    }

    final Widget scrollBody = SingleChildScrollView(
      key: scrollViewKey,
      padding: EdgeInsets.fromLTRB(
        metrics.spacingSm,
        showCloseButton ? metrics.spacingXs : metrics.spacingCompact,
        metrics.spacingSm,
        metrics.spacingLg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );

    return ColoredBox(
      key: panelKey,
      color: semantic.groupedBackground,
      child: SafeArea(
        bottom: false,
        child: showCloseButton && onClose != null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      metrics.spacingMd,
                      metrics.spacingCompact,
                      metrics.spacingXs,
                      metrics.spacingXs,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Finance Navigation',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DaywellTypography.headline(
                              color: semantic.labelPrimary,
                            ).copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        DaywellIconButton(
                          key: closeButtonKey,
                          icon: DaywellIcons.closeRounded,
                          tooltip: 'Close navigation',
                          semanticLabel: 'Close workspace navigation',
                          onPressed: onClose,
                        ),
                      ],
                    ),
                  ),
                  Expanded(child: scrollBody),
                ],
              )
            : scrollBody,
      ),
    );
  }
}
