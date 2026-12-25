import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../../core/theme/daywell_theme.dart';
import '../constants/daywell_icon_size.dart';
import '../constants/daywell_icons.dart';

/// Reusable Finance-ready list row supporting optional leading visuals, primary
/// title, secondary subtitle, supporting metadata, trailing value/widget,
/// status indicator, trailing accessory/chevron, tap callbacks, and disabled
/// state handling.
///
/// Designed additively under ADR-021 Stage 3.1 as a domain-agnostic
/// composition primitive without introducing SMS-specific models or workflows.
class DaywellListRow extends StatelessWidget {
  final Widget? leading;
  final IconData? leadingIcon;
  final Color? leadingIconColor;
  final double? leadingIconSize;
  final String? title;
  final Widget? titleWidget;
  final TextStyle? titleStyle;
  final int? titleMaxLines;
  final String? subtitle;
  final Widget? subtitleWidget;
  final TextStyle? subtitleStyle;
  final String? supportingText;
  final Widget? supportingWidget;
  final String? trailingValue;
  final Color? trailingValueColor;
  final TextStyle? trailingValueStyle;
  final String? trailingSubtitle;
  final Widget? trailing;
  final Widget? statusIndicator;
  final Widget? trailingAccessory;
  final bool showChevron;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool enabled;
  final bool selected;
  final EdgeInsetsGeometry? contentPadding;
  final double? minHeight;
  final String? semanticLabel;
  final String? semanticHint;
  final Map<CustomSemanticsAction, VoidCallback>? customSemanticsActions;
  final double? trailingSpacing;

  const DaywellListRow({
    super.key,
    this.leading,
    this.leadingIcon,
    this.leadingIconColor,
    this.leadingIconSize,
    this.title,
    this.titleWidget,
    this.titleStyle,
    this.titleMaxLines,
    this.subtitle,
    this.subtitleWidget,
    this.subtitleStyle,
    this.supportingText,
    this.supportingWidget,
    this.trailingValue,
    this.trailingValueColor,
    this.trailingValueStyle,
    this.trailingSubtitle,
    this.trailing,
    this.statusIndicator,
    this.trailingAccessory,
    this.showChevron = false,
    this.onTap,
    this.onLongPress,
    this.enabled = true,
    this.selected = false,
    this.contentPadding,
    this.minHeight,
    this.semanticLabel,
    this.semanticHint,
    this.customSemanticsActions,
    this.trailingSpacing,
  }) : assert(
          title != null || titleWidget != null,
          'DaywellListRow requires either title or titleWidget.',
        );

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;

    final hasInteraction = onTap != null || onLongPress != null;
    final isInteractive = enabled && hasInteraction;

    final hasSubtitle =
        subtitleWidget != null || (subtitle != null && subtitle!.isNotEmpty);
    final hasSupporting = supportingWidget != null ||
        (supportingText != null && supportingText!.isNotEmpty);
    final hasTrailingValue =
        trailingValue != null && trailingValue!.trim().isNotEmpty;
    final hasTrailingSub =
        trailingSubtitle != null && trailingSubtitle!.trim().isNotEmpty;
    final hasTrailingCluster = trailing != null ||
        hasTrailingValue ||
        hasTrailingSub ||
        statusIndicator != null;

    final effectiveMinHeight = minHeight ??
        (hasInteraction
            ? metrics.minTouchTarget
            : (hasSubtitle || hasSupporting
                ? metrics.twoLineRowMinHeight
                : metrics.standardRowMinHeight));

    final effectivePadding = contentPadding ??
        EdgeInsets.symmetric(
          horizontal: metrics.spacingMd,
          vertical: metrics.spacingCompact,
        );

    final Color titleColor =
        enabled ? semantic.labelPrimary : semantic.labelQuaternary;
    final Color secondaryColor =
        enabled ? semantic.labelSecondary : semantic.labelQuaternary;
    final Color resolvedLeadingColor = leadingIconColor != null
        ? (enabled ? leadingIconColor! : semantic.labelQuaternary)
        : (enabled ? semantic.tint : semantic.labelQuaternary);
    final Color resolvedValueColor = trailingValueColor != null
        ? (enabled ? trailingValueColor! : semantic.labelQuaternary)
        : (enabled ? semantic.labelPrimary : semantic.labelQuaternary);
    final Color chevronColor =
        enabled ? semantic.labelTertiary : semantic.labelQuaternary;

    Widget? leadingWidget;
    if (leading != null) {
      leadingWidget = enabled
          ? leading
          : ExcludeFocus(
              child: Opacity(opacity: 0.55, child: leading),
            );
    } else if (leadingIcon != null) {
      leadingWidget = Icon(
        leadingIcon,
        size: leadingIconSize ?? DaywellIconSize.md,
        color: resolvedLeadingColor,
      );
    }

    final baseTitleStyle = titleStyle ??
        DaywellTypography.subhead(color: titleColor).copyWith(
          fontWeight: FontWeight.w600,
        );
    final resolvedTitleStyle = (!enabled || baseTitleStyle.color == null)
        ? baseTitleStyle.copyWith(color: titleColor)
        : baseTitleStyle;

    final baseSubtitleStyle =
        subtitleStyle ?? DaywellTypography.footnote(color: secondaryColor);
    final resolvedSubtitleStyle = (!enabled || baseSubtitleStyle.color == null)
        ? baseSubtitleStyle.copyWith(color: secondaryColor)
        : baseSubtitleStyle;

    final resolvedSupportingStyle = DaywellTypography.caption1(
      color: secondaryColor,
    );

    final Widget titleNode = titleWidget ??
        Text(
          title!,
          maxLines: titleMaxLines,
          overflow: titleMaxLines != null ? TextOverflow.ellipsis : null,
          style: resolvedTitleStyle,
        );

    final Widget? subtitleNode = subtitleWidget ??
        (subtitle != null && subtitle!.isNotEmpty
            ? Text(subtitle!, style: resolvedSubtitleStyle)
            : null);

    final Widget? supportingNode = supportingWidget ??
        (supportingText != null && supportingText!.isNotEmpty
            ? Text(supportingText!, style: resolvedSupportingStyle)
            : null);

    final Widget bodyColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        titleNode,
        if (subtitleNode != null) ...[
          SizedBox(height: metrics.spacingXxs),
          subtitleNode,
        ],
        if (supportingNode != null) ...[
          SizedBox(height: metrics.spacingXxs),
          supportingNode,
        ],
      ],
    );

    Widget? buildTrailingPrimary({required TextAlign align}) {
      if (trailing != null) {
        return enabled
            ? trailing
            : ExcludeFocus(child: Opacity(opacity: 0.55, child: trailing));
      }
      if (!hasTrailingValue) return null;
      final baseValueStyle = DaywellTypography.withTabularFigures(
        trailingValueStyle ??
            DaywellTypography.subhead(color: resolvedValueColor).copyWith(
              fontWeight: FontWeight.w600,
            ),
      );
      final resolvedStyle = (!enabled || baseValueStyle.color == null)
          ? baseValueStyle.copyWith(color: resolvedValueColor)
          : baseValueStyle;
      return Text(
        trailingValue!,
        textAlign: align,
        style: resolvedStyle,
      );
    }

    Widget? buildTrailingSub({required TextAlign align}) {
      if (!hasTrailingSub) return null;
      return Text(
        trailingSubtitle!,
        textAlign: align,
        style: DaywellTypography.caption1(color: secondaryColor),
      );
    }

    Widget? buildStatusNode() {
      if (statusIndicator == null) return null;
      return enabled
          ? statusIndicator
          : ExcludeFocus(
              child: Opacity(opacity: 0.55, child: statusIndicator),
            );
    }

    Widget? accessoryWidget;
    if (trailingAccessory != null) {
      accessoryWidget = enabled
          ? trailingAccessory
          : ExcludeFocus(
              child: Opacity(opacity: 0.55, child: trailingAccessory),
            );
    } else if (showChevron) {
      accessoryWidget = Icon(
        DaywellIcons.chevronRight,
        size: DaywellIconSize.sm,
        color: chevronColor,
      );
    }

    final Widget rowLayout = LayoutBuilder(
      builder: (context, constraints) {
        final isBounded = constraints.hasBoundedWidth;
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final shouldStackTrailing = isBounded &&
            hasTrailingCluster &&
            (constraints.maxWidth < 260 || textScale >= 1.6);

        if (!isBounded) {
          final trailingPrimary = buildTrailingPrimary(align: TextAlign.end);
          final trailingSub = buildTrailingSub(align: TextAlign.end);
          final statusNode = buildStatusNode();
          return Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (leadingWidget != null) ...[
                leadingWidget,
                SizedBox(width: metrics.spacingCompact),
              ],
              bodyColumn,
              if (hasTrailingCluster) ...[
                SizedBox(width: trailingSpacing ?? metrics.spacingSm),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (trailingPrimary != null) trailingPrimary,
                    if (trailingSub != null) ...[
                      if (trailingPrimary != null)
                        SizedBox(height: metrics.spacingXxs),
                      trailingSub,
                    ],
                    if (statusNode != null) ...[
                      if (trailingPrimary != null || trailingSub != null)
                        SizedBox(height: metrics.spacingXs),
                      statusNode,
                    ],
                  ],
                ),
              ],
              if (accessoryWidget != null) ...[
                SizedBox(width: metrics.spacingXs),
                accessoryWidget,
              ],
            ],
          );
        }

        if (shouldStackTrailing) {
          final trailingPrimary = buildTrailingPrimary(align: TextAlign.start);
          final trailingSub = buildTrailingSub(align: TextAlign.start);
          final statusNode = buildStatusNode();
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (leadingWidget != null) ...[
                leadingWidget,
                SizedBox(width: metrics.spacingCompact),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    bodyColumn,
                    SizedBox(height: metrics.spacingXs),
                    Wrap(
                      spacing: metrics.spacingSm,
                      runSpacing: metrics.spacingXs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (trailingPrimary != null) trailingPrimary,
                        if (trailingSub != null) trailingSub,
                        if (statusNode != null) statusNode,
                      ],
                    ),
                  ],
                ),
              ),
              if (accessoryWidget != null) ...[
                SizedBox(width: metrics.spacingXs),
                accessoryWidget,
              ],
            ],
          );
        }

        final trailingPrimary = buildTrailingPrimary(align: TextAlign.end);
        final trailingSub = buildTrailingSub(align: TextAlign.end);
        final statusNode = buildStatusNode();

        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (leadingWidget != null) ...[
              leadingWidget,
              SizedBox(width: metrics.spacingCompact),
            ],
            Expanded(child: bodyColumn),
            if (hasTrailingCluster) ...[
              SizedBox(width: trailingSpacing ?? metrics.spacingSm),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * 0.45,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (trailingPrimary != null) trailingPrimary,
                    if (trailingSub != null) ...[
                      if (trailingPrimary != null)
                        SizedBox(height: metrics.spacingXxs),
                      trailingSub,
                    ],
                    if (statusNode != null) ...[
                      if (trailingPrimary != null || trailingSub != null)
                        SizedBox(height: metrics.spacingXs),
                      statusNode,
                    ],
                  ],
                ),
              ),
            ],
            if (accessoryWidget != null) ...[
              SizedBox(width: metrics.spacingXs),
              accessoryWidget,
            ],
          ],
        );
      },
    );

    final Widget interactiveBody = Material(
      color: selected ? semantic.fillTertiary : Colors.transparent,
      child: InkWell(
        onTap: isInteractive ? onTap : null,
        onLongPress: isInteractive ? onLongPress : null,
        focusColor: semantic.tint.withValues(alpha: 0.12),
        hoverColor: semantic.tint.withValues(alpha: 0.06),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: effectiveMinHeight),
          child: Padding(
            padding: effectivePadding,
            child: rowLayout,
          ),
        ),
      ),
    );

    return Semantics(
      container: true,
      button: hasInteraction,
      enabled: enabled,
      selected: selected,
      label: semanticLabel,
      hint: semanticHint,
      customSemanticsActions: enabled ? customSemanticsActions : null,
      child: interactiveBody,
    );
  }
}
