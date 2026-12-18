import 'package:flutter/material.dart';

import '../../../core/theme/daywell_theme.dart';
import '../buttons/daywell_button.dart';
import '../cards/daywell_grouped_section.dart';
import '../cards/daywell_list_row.dart';
import '../constants/daywell_icons.dart';
import '../patterns/daywell_sheet.dart';
import 'daywell_menu_action.dart';

/// Displays a calm, grouped modal action sheet built over [showDaywellSheet],
/// [DaywellGroupedSection], [DaywellListRow], and [DaywellButton.finance].
///
/// Destructive actions are separated cleanly into their own grouped block above
/// an explicit Cancel action. Tapping Cancel, tapping the barrier scrim, or
/// pressing Android system Back returns `null`. Disabled actions cannot be
/// activated.
Future<T?> showDaywellActionSheet<T>({
  required BuildContext context,
  String? title,
  String? message,
  required List<DaywellMenuAction<T>> actions,
  String cancelLabel = 'Cancel',
  bool isDismissible = true,
  bool? useFinanceTheme,
}) {
  final bool resolvedFinance =
      useFinanceTheme ?? DaywellFinanceTheme.isActive(context);

  return showDaywellSheet<T>(
    context: context,
    useFinanceTheme: resolvedFinance,
    isDismissible: isDismissible,
    detent: DaywellSheetDetent.fit,
    builder: (BuildContext sheetContext) {
      return resolvedFinance
          ? DaywellActionSheet<T>.finance(
              title: title,
              message: message,
              actions: actions,
              cancelLabel: cancelLabel,
              onSelected: (T value) => Navigator.of(sheetContext).pop(value),
              onCancelled: () => Navigator.of(sheetContext).pop(null),
            )
          : DaywellActionSheet<T>(
              title: title,
              message: message,
              actions: actions,
              cancelLabel: cancelLabel,
              onSelected: (T value) => Navigator.of(sheetContext).pop(value),
              onCancelled: () => Navigator.of(sheetContext).pop(null),
            );
    },
  );
}

/// Action-sheet content widget grouping standard and destructive actions cleanly
/// inside inset-grouped cards with an explicit Cancel button.
class DaywellActionSheet<T> extends StatelessWidget {
  final String? title;
  final String? message;
  final List<DaywellMenuAction<T>> actions;
  final ValueChanged<T> onSelected;
  final VoidCallback? onCancelled;
  final String cancelLabel;
  final bool _useFinanceStyle;

  const DaywellActionSheet({
    super.key,
    required this.actions,
    required this.onSelected,
    this.title,
    this.message,
    this.onCancelled,
    this.cancelLabel = 'Cancel',
  }) : _useFinanceStyle = false;

  /// Creates a Finance-scoped action sheet consuming [DaywellFinanceTheme]
  /// surfaces, [DaywellGroupedSection], and [DaywellButton.finance].
  const DaywellActionSheet.finance({
    super.key,
    required this.actions,
    required this.onSelected,
    this.title,
    this.message,
    this.onCancelled,
    this.cancelLabel = 'Cancel',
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

    final bool hasTitle = title != null && title!.trim().isNotEmpty;
    final bool hasMessage = message != null && message!.trim().isNotEmpty;

    final List<DaywellMenuAction<T>> standardActions = actions
        .where((a) => !a.isDestructive)
        .toList(growable: false);
    final List<DaywellMenuAction<T>> destructiveActions = actions
        .where((a) => a.isDestructive)
        .toList(growable: false);

    Widget buildActionRow(DaywellMenuAction<T> action) {
      final Color labelColor;
      if (!action.enabled) {
        labelColor =
            useFinance ? semantic.labelQuaternary : semantic.textDisabled;
      } else if (action.isDestructive) {
        labelColor =
            useFinance ? semantic.destructive : resolvedTheme.colorScheme.error;
      } else if (action.selected) {
        labelColor =
            useFinance ? semantic.tint : resolvedTheme.colorScheme.primary;
      } else {
        labelColor = useFinance ? semantic.labelPrimary : semantic.textPrimary;
      }

      final Color? leadingColor;
      if (!action.enabled) {
        leadingColor =
            useFinance ? semantic.labelQuaternary : semantic.textDisabled;
      } else if (action.isDestructive) {
        leadingColor =
            useFinance ? semantic.destructive : resolvedTheme.colorScheme.error;
      } else if (action.selected) {
        leadingColor =
            useFinance ? semantic.tint : resolvedTheme.colorScheme.primary;
      } else {
        leadingColor =
            useFinance ? semantic.labelSecondary : semantic.textSecondary;
      }

      return DaywellListRow(
        leadingIcon: action.icon,
        leadingIconColor: leadingColor,
        title: action.label,
        titleStyle: DaywellTypography.semanticBody(color: labelColor).copyWith(
          fontWeight: action.selected || action.isDestructive
              ? FontWeight.w600
              : FontWeight.w400,
          inherit: false,
        ),
        subtitle: action.subtitle,
        trailingAccessory: action.selected
            ? Icon(
                DaywellIcons.check,
                color: useFinance
                    ? semantic.tint
                    : resolvedTheme.colorScheme.primary,
              )
            : null,
        enabled: action.enabled,
        selected: action.selected,
        semanticLabel: action.semanticLabel ??
            (action.isDestructive
                ? 'Destructive action: ${action.label}'
                : action.label),
        onTap: action.enabled ? () => onSelected(action.value) : null,
      );
    }

    Widget buildGroupedCard(
      List<DaywellMenuAction<T>> items, {
      bool destructiveGroup = false,
    }) {
      final bool allHaveLeadingIcon = items.every((a) => a.icon != null);
      final Color cardBg = useFinance
          ? semantic.groupedSecondaryBackground
          : semantic.card;
      final Color cardBorder = destructiveGroup
          ? (useFinance
              ? semantic.destructive.withValues(alpha: 0.25)
              : resolvedTheme.colorScheme.error.withValues(alpha: 0.25))
          : (useFinance ? semantic.separator : semantic.border);

      return DaywellGroupedSection(
        margin: EdgeInsets.zero,
        backgroundColor: cardBg,
        borderColor: cardBorder,
        borderWidth: hairline,
        separatorColor: useFinance ? semantic.separator : semantic.divider,
        separatorIndent: allHaveLeadingIcon
            ? DaywellGroupedSection.leadingIconSeparatorIndent(context)
            : metrics.spacingMd,
        children: [for (final item in items) buildActionRow(item)],
      );
    }

    final Widget cancelButton = useFinance
        ? DaywellButton.finance(
            label: cancelLabel,
            variant: DaywellFinanceButtonVariant.gray,
            size: DaywellFinanceButtonSize.large,
            fullWidth: true,
            onPressed: onCancelled ?? () => Navigator.of(context).maybePop(),
          )
        : DaywellButton(
            label: cancelLabel,
            variant: DaywellButtonVariant.outlined,
            size: DaywellButtonSize.regular,
            fullWidth: true,
            onPressed: onCancelled ?? () => Navigator.of(context).maybePop(),
          );

    final Widget content = SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        metrics.screenMarginHorizontal,
        metrics.spacingSm,
        metrics.screenMarginHorizontal,
        metrics.spacingMd,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasTitle || hasMessage) ...[
            Padding(
              padding: EdgeInsets.symmetric(horizontal: metrics.spacingXs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (hasTitle)
                    Semantics(
                      header: true,
                      child: Text(
                        title!,
                        style: DaywellTypography.headline(
                          color: useFinance
                              ? semantic.labelPrimary
                              : semantic.textPrimary,
                        ).copyWith(inherit: false),
                      ),
                    ),
                  if (hasMessage) ...[
                    if (hasTitle) SizedBox(height: metrics.spacingXs),
                    Text(
                      message!,
                      style: DaywellTypography.footnote(
                        color: useFinance
                            ? semantic.labelSecondary
                            : semantic.textSecondary,
                      ).copyWith(inherit: false),
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(height: metrics.spacingCompact),
          ],
          if (standardActions.isNotEmpty) buildGroupedCard(standardActions),
          if (standardActions.isNotEmpty && destructiveActions.isNotEmpty)
            SizedBox(height: metrics.spacingCompact),
          if (destructiveActions.isNotEmpty)
            buildGroupedCard(destructiveActions, destructiveGroup: true),
          SizedBox(height: metrics.spacingCompact),
          cancelButton,
        ],
      ),
    );

    return _useFinanceStyle && !DaywellFinanceTheme.isActive(context)
        ? Theme(data: resolvedTheme, child: content)
        : content;
  }
}
