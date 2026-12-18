import 'package:flutter/material.dart';

import '../../../core/theme/daywell_theme.dart';
import '../constants/daywell_icon_size.dart';
import '../constants/daywell_icons.dart';
import 'daywell_menu_action.dart';

/// Contextual popup/overflow menu built directly on Flutter's native
/// [PopupMenuButton] for Android-native anchor positioning, scrim dismissal, and
/// system Back handling without third-party menu dependencies.
///
/// Use [DaywellContextMenuButton.finance] for Stage 3.6 Finance-scoped surfaces
/// with hairline borders, semantic icons, destructive separator grouping, and
/// `>=48dp` targets while preserving global [DaywellTheme] popup menus elsewhere.
class DaywellContextMenuButton<T> extends StatelessWidget {
  final List<DaywellMenuAction<T>> actions;
  final ValueChanged<T> onSelected;
  final VoidCallback? onCancelled;
  final String tooltip;
  final IconData icon;
  final Widget? child;
  final String? semanticLabel;
  final bool enabled;
  final bool _useFinanceStyle;

  const DaywellContextMenuButton({
    super.key,
    required this.actions,
    required this.onSelected,
    this.onCancelled,
    this.tooltip = 'More options',
    this.icon = DaywellIcons.moreActions,
    this.child,
    this.semanticLabel,
    this.enabled = true,
  }) : _useFinanceStyle = false;

  /// Creates a Finance-scoped contextual popup menu styled with
  /// [DaywellFinanceTheme] tokens, destructive action separation, and
  /// `>=48dp` touch targets.
  const DaywellContextMenuButton.finance({
    super.key,
    required this.actions,
    required this.onSelected,
    this.onCancelled,
    this.tooltip = 'More options',
    this.icon = DaywellIcons.moreActions,
    this.child,
    this.semanticLabel,
    this.enabled = true,
  }) : _useFinanceStyle = true;

  @override
  Widget build(BuildContext context) {
    final bool useFinance =
        _useFinanceStyle || DaywellFinanceTheme.isActive(context);
    final ThemeData resolvedTheme = useFinance
        ? (DaywellFinanceTheme.isActive(context)
            ? Theme.of(context)
            : DaywellFinanceTheme.fromContext(context))
        : Theme.of(context);
    final DaywellSemanticColors semantic =
        resolvedTheme.extension<DaywellSemanticColors>() ??
            context.daywellColors;
    final DaywellLayoutMetrics metrics =
        resolvedTheme.extension<DaywellLayoutMetrics>() ??
            context.daywellMetrics;
    final double hairline = metrics.hairlineThickness(context);

    final Color triggerIconColor = enabled
        ? (useFinance ? semantic.labelSecondary : semantic.textSecondary)
        : (useFinance ? semantic.labelQuaternary : semantic.textDisabled);
    final Color surfaceColor =
        useFinance ? semantic.groupedElevatedBackground : semantic.elevated;
    final Color borderColor = useFinance ? semantic.separator : semantic.border;

    final List<DaywellMenuAction<T>> nonDestructive =
        actions.where((a) => !a.isDestructive).toList(growable: false);
    final List<DaywellMenuAction<T>> destructive =
        actions.where((a) => a.isDestructive).toList(growable: false);

    PopupMenuEntry<T> buildEntry(DaywellMenuAction<T> action) {
      final Color itemPrimaryColor;
      if (!action.enabled) {
        itemPrimaryColor =
            useFinance ? semantic.labelQuaternary : semantic.textDisabled;
      } else if (action.isDestructive) {
        itemPrimaryColor =
            useFinance ? semantic.destructive : resolvedTheme.colorScheme.error;
      } else if (action.selected) {
        itemPrimaryColor =
            useFinance ? semantic.tint : resolvedTheme.colorScheme.primary;
      } else {
        itemPrimaryColor =
            useFinance ? semantic.labelPrimary : semantic.textPrimary;
      }

      final Color itemSecondaryColor = action.enabled
          ? (useFinance ? semantic.labelSecondary : semantic.textSecondary)
          : (useFinance ? semantic.labelQuaternary : semantic.textDisabled);

      final Color iconColor;
      if (!action.enabled) {
        iconColor =
            useFinance ? semantic.labelQuaternary : semantic.textDisabled;
      } else if (action.isDestructive) {
        iconColor =
            useFinance ? semantic.destructive : resolvedTheme.colorScheme.error;
      } else if (action.selected) {
        iconColor =
            useFinance ? semantic.tint : resolvedTheme.colorScheme.primary;
      } else {
        iconColor =
            useFinance ? semantic.labelSecondary : semantic.textSecondary;
      }

      final String resolvedSemantic = action.semanticLabel ??
          (action.isDestructive
              ? 'Destructive action: ${action.label}'
              : action.label);

      return PopupMenuItem<T>(
        value: action.value,
        enabled: action.enabled,
        height: metrics.minTouchTarget,
        padding: EdgeInsets.symmetric(
          horizontal: metrics.spacingMd,
          vertical: metrics.spacingSm,
        ),
        child: Semantics(
          label: resolvedSemantic,
          enabled: action.enabled,
          selected: action.selected,
          excludeSemantics: true,
          child: Row(
            children: [
              if (action.icon != null) ...[
                Icon(
                  action.icon,
                  size: DaywellIconSize.compact,
                  color: iconColor,
                ),
                SizedBox(width: metrics.spacingCompact),
              ] else if (action.selected) ...[
                Icon(
                  DaywellIcons.check,
                  size: DaywellIconSize.compact,
                  color: iconColor,
                ),
                SizedBox(width: metrics.spacingCompact),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      action.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: DaywellTypography.subhead(
                        color: itemPrimaryColor,
                      ).copyWith(
                        fontWeight: action.selected || action.isDestructive
                            ? FontWeight.w600
                            : FontWeight.w400,
                        inherit: false,
                      ),
                    ),
                    if (action.subtitle != null &&
                        action.subtitle!.trim().isNotEmpty) ...[
                      SizedBox(height: metrics.spacingXxs),
                      Text(
                        action.subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: DaywellTypography.caption1(
                          color: itemSecondaryColor,
                        ).copyWith(inherit: false),
                      ),
                    ],
                  ],
                ),
              ),
              if (action.icon != null && action.selected) ...[
                SizedBox(width: metrics.spacingSm),
                Icon(
                  DaywellIcons.check,
                  size: DaywellIconSize.sm,
                  color: useFinance
                      ? semantic.tint
                      : resolvedTheme.colorScheme.primary,
                ),
              ],
            ],
          ),
        ),
      );
    }

    final Widget button = PopupMenuButton<T>(
      enabled: enabled && actions.isNotEmpty,
      tooltip: tooltip,
      color: surfaceColor,
      surfaceTintColor: Colors.transparent,
      elevation: useFinance ? metrics.elevationMedium : metrics.elevationLow,
      shadowColor: metrics.floatingShadow.isNotEmpty
          ? metrics.floatingShadow.first.color
          : semantic.separator,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(metrics.cardRadius),
        side: BorderSide(color: borderColor, width: hairline),
      ),
      constraints: BoxConstraints(
        minWidth: metrics.minTouchTarget,
        minHeight: metrics.minTouchTarget,
      ),
      onSelected: onSelected,
      onCanceled: onCancelled,
      icon: child == null
          ? Icon(
              icon,
              size: DaywellIconSize.md,
              color: triggerIconColor,
            )
          : null,
      itemBuilder: (BuildContext menuContext) {
        final entries = <PopupMenuEntry<T>>[
          for (final action in nonDestructive) buildEntry(action),
        ];
        if (nonDestructive.isNotEmpty && destructive.isNotEmpty) {
          entries.add(const PopupMenuDivider(height: 1.0));
        }
        for (final action in destructive) {
          entries.add(buildEntry(action));
        }
        return entries;
      },
      child: child,
    );

    final Widget wrapped = semanticLabel != null
        ? Semantics(
            button: true,
            enabled: enabled && actions.isNotEmpty,
            label: semanticLabel,
            child: button,
          )
        : button;

    return _useFinanceStyle && !DaywellFinanceTheme.isActive(context)
        ? Theme(data: resolvedTheme, child: wrapped)
        : wrapped;
  }
}
