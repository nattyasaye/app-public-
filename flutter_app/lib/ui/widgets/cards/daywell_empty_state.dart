import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../buttons/daywell_button.dart';
import '../constants/daywell_icon_size.dart';

/// Reusable zero-state widget providing uniform typography, spacing, and CTA layout
/// across Daywell modules without forcing identical imagery or copy.
///
/// Use [DaywellEmptyState.finance] for Stage 3.7 calm Finance-scoped empty
/// states supporting optional icons, concise descriptions, primary and secondary
/// [DaywellButton.finance] actions, and compact vs full-content variants without
/// modifying non-Finance modules.
class DaywellEmptyState extends StatelessWidget {
  final IconData? icon;
  final String message;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onActionPressed;
  final IconData? actionIcon;
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryActionPressed;
  final IconData? secondaryActionIcon;
  final double iconSize;
  final bool compact;
  final bool grouped;
  final bool _useFinanceStyle;

  const DaywellEmptyState({
    super.key,
    required IconData this.icon,
    required this.message,
    this.subtitle,
    this.actionLabel,
    this.onActionPressed,
    this.iconSize = DaywellIconSize.hero,
  })  : actionIcon = Icons.add,
        secondaryActionLabel = null,
        onSecondaryActionPressed = null,
        secondaryActionIcon = null,
        compact = false,
        grouped = false,
        _useFinanceStyle = false;

  /// Creates a Finance-scoped empty state styled via [DaywellFinanceTheme]
  /// with optional icon, compact/full presentation, optional primary and
  /// secondary [DaywellButton.finance] actions, and narrow/2.0x text-scale
  /// safety.
  const DaywellEmptyState.finance({
    super.key,
    this.icon,
    required this.message,
    this.subtitle,
    this.actionLabel,
    this.onActionPressed,
    this.actionIcon,
    this.secondaryActionLabel,
    this.onSecondaryActionPressed,
    this.secondaryActionIcon,
    double? iconSize,
    this.compact = false,
    this.grouped = false,
  })  : iconSize =
            iconSize ?? (compact ? DaywellIconSize.lg : DaywellIconSize.xl),
        _useFinanceStyle = true;

  @override
  Widget build(BuildContext context) {
    if (_useFinanceStyle) {
      return _buildFinanceEmptyState(context);
    }
    return _buildStandardEmptyState(context);
  }

  Widget _buildStandardEmptyState(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingLg,
            vertical: SharedDesignTokens.spacingXl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                ExcludeSemantics(
                  child: Icon(
                    icon,
                    size: iconSize,
                    color: semantic.textMuted,
                  ),
                ),
                const SizedBox(height: SharedDesignTokens.spacingCompact),
              ],
              Text(
                message,
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: semantic.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: SharedDesignTokens.spacingSm),
                Text(
                  subtitle!,
                  textAlign: TextAlign.center,
                  style: textTheme.bodySmall?.copyWith(
                    color: semantic.textMuted,
                  ),
                ),
              ],
              if (actionLabel != null &&
                  actionLabel!.trim().isNotEmpty &&
                  onActionPressed != null) ...[
                const SizedBox(height: SharedDesignTokens.spacingMd),
                DaywellButton(
                  label: actionLabel!,
                  leadingIcon: actionIcon ?? Icons.add,
                  onPressed: onActionPressed,
                  variant: DaywellButtonVariant.primary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFinanceEmptyState(BuildContext context) {
    final bool alreadyScoped = DaywellFinanceTheme.isActive(context);
    final ThemeData financeTheme = alreadyScoped
        ? Theme.of(context)
        : DaywellFinanceTheme.fromContext(context);
    final DaywellSemanticColors semantic =
        financeTheme.extension<DaywellSemanticColors>() ??
            context.daywellColors;
    final DaywellLayoutMetrics metrics =
        financeTheme.extension<DaywellLayoutMetrics>() ??
            context.daywellMetrics;
    final double hairline = metrics.hairlineThickness(context);

    final bool hasSubtitle = subtitle != null && subtitle!.trim().isNotEmpty;
    final bool hasPrimary = actionLabel != null &&
        actionLabel!.trim().isNotEmpty &&
        onActionPressed != null;
    final bool hasSecondary = secondaryActionLabel != null &&
        secondaryActionLabel!.trim().isNotEmpty &&
        onSecondaryActionPressed != null;

    final DaywellFinanceButtonSize buttonSize = compact
        ? DaywellFinanceButtonSize.small
        : DaywellFinanceButtonSize.medium;

    final Widget? actionsRow = (hasPrimary || hasSecondary)
        ? Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: metrics.spacingSm,
            runSpacing: metrics.spacingSm,
            children: [
              if (hasPrimary)
                DaywellButton.finance(
                  label: actionLabel!.trim(),
                  leadingIcon: actionIcon,
                  variant: DaywellFinanceButtonVariant.tinted,
                  size: buttonSize,
                  onPressed: onActionPressed,
                ),
              if (hasSecondary)
                DaywellButton.finance(
                  label: secondaryActionLabel!.trim(),
                  leadingIcon: secondaryActionIcon,
                  variant: DaywellFinanceButtonVariant.plain,
                  size: buttonSize,
                  onPressed: onSecondaryActionPressed,
                ),
            ],
          )
        : null;

    final TextStyle titleStyle = (compact
            ? DaywellTypography.subhead(color: semantic.labelPrimary)
            : DaywellTypography.headline(color: semantic.labelPrimary))
        .copyWith(fontWeight: FontWeight.w600, inherit: false);

    final TextStyle descriptionStyle = DaywellTypography.footnote(
      color: semantic.labelSecondary,
    ).copyWith(inherit: false);

    final Widget innerColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (icon != null) ...[
          ExcludeSemantics(
            child: Icon(
              icon,
              size: iconSize,
              color: semantic.labelTertiary,
            ),
          ),
          SizedBox(
            height: compact ? metrics.spacingSm : metrics.spacingCompact,
          ),
        ],
        Text(
          message.trim(),
          textAlign: TextAlign.center,
          style: titleStyle,
        ),
        if (hasSubtitle) ...[
          SizedBox(height: metrics.spacingXs),
          Text(
            subtitle!.trim(),
            textAlign: TextAlign.center,
            style: descriptionStyle,
          ),
        ],
        if (actionsRow != null) ...[
          SizedBox(
            height: compact ? metrics.spacingCompact : metrics.spacingMd,
          ),
          actionsRow,
        ],
      ],
    );

    final EdgeInsetsGeometry padding = compact
        ? EdgeInsets.symmetric(
            horizontal: metrics.spacingMd,
            vertical: metrics.spacingComfortable,
          )
        : EdgeInsets.symmetric(
            horizontal: metrics.spacingLg,
            vertical: metrics.spacingXl,
          );

    Widget result;
    if (compact) {
      final Widget padded = Padding(padding: padding, child: innerColumn);
      result = grouped
          ? Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: semantic.groupedSecondaryBackground,
                borderRadius: BorderRadius.circular(
                  metrics.groupedSectionRadius,
                ),
                border: Border.all(
                  color: semantic.separator,
                  width: hairline,
                ),
              ),
              child: padded,
            )
          : SizedBox(width: double.infinity, child: padded);
    } else {
      final Widget content = Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420.0),
            child: Padding(padding: padding, child: innerColumn),
          ),
        ),
      );
      if (grouped) {
        result = Center(
          child: SingleChildScrollView(
            child: Padding(
              padding: EdgeInsets.all(metrics.spacingMd),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420.0),
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: semantic.groupedSecondaryBackground,
                    borderRadius: BorderRadius.circular(
                      metrics.groupedSectionRadius,
                    ),
                    border: Border.all(
                      color: semantic.separator,
                      width: hairline,
                    ),
                  ),
                  child: Padding(padding: padding, child: innerColumn),
                ),
              ),
            ),
          ),
        );
      } else {
        result = content;
      }
    }

    return alreadyScoped ? result : Theme(data: financeTheme, child: result);
  }
}
