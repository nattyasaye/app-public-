import 'package:flutter/material.dart';

import '../../../core/theme/daywell_theme.dart';
import '../constants/daywell_icon_size.dart';

/// Reusable inset-grouped section container presenting an optional header
/// (title, supporting description, and trailing action) above a rounded,
/// hairline-bordered grouped surface with subtle separators between [children].
///
/// Designed additively under ADR-021 Stage 3.1 for Finance list surfaces
/// without altering non-Finance modules or global [DaywellTheme] defaults.
class DaywellGroupedSection extends StatelessWidget {
  final String? title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onActionPressed;
  final Key? actionKey;
  final Widget? headerTrailing;
  final List<Widget> children;
  final String? footerText;
  final Widget? footer;
  final bool showSeparators;
  final double? separatorIndent;
  final double separatorEndIndent;
  final Color? separatorColor;
  final Color? backgroundColor;
  final Color? borderColor;
  final double? borderWidth;
  final double? borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry? headerPadding;
  final EdgeInsetsGeometry? footerPadding;
  final EdgeInsetsGeometry? cardPadding;
  final double? headerSpacing;
  final double? footerSpacing;
  final bool _useFinanceStyle;
  final bool _borderless;
  final bool _quietHeader;

  const DaywellGroupedSection({
    super.key,
    required this.children,
    this.title,
    this.subtitle,
    this.actionLabel,
    this.onActionPressed,
    this.actionKey,
    this.headerTrailing,
    this.footerText,
    this.footer,
    this.showSeparators = true,
    this.separatorIndent,
    this.separatorEndIndent = 0.0,
    this.separatorColor,
    this.backgroundColor,
    this.borderColor,
    this.borderWidth,
    this.borderRadius,
    this.padding,
    this.margin,
    this.headerPadding,
    this.footerPadding,
    this.cardPadding,
    this.headerSpacing,
    this.footerSpacing,
  })  : _useFinanceStyle = false,
        _borderless = false,
        _quietHeader = false;

  /// Creates a Finance-scoped inset grouped section following Quiet Ledger:
  /// borderless white surface in light mode, subtle hairline edge in dark mode,
  /// and restrained medium-weight secondary section header typography.
  const DaywellGroupedSection.finance({
    super.key,
    required this.children,
    this.title,
    this.subtitle,
    this.actionLabel,
    this.onActionPressed,
    this.actionKey,
    this.headerTrailing,
    this.footerText,
    this.footer,
    this.showSeparators = true,
    this.separatorIndent,
    this.separatorEndIndent = 0.0,
    this.separatorColor,
    this.backgroundColor,
    this.borderColor,
    this.borderWidth,
    this.borderRadius,
    this.padding,
    this.margin,
    this.headerPadding,
    this.footerPadding,
    this.cardPadding,
    this.headerSpacing,
    this.footerSpacing,
    bool bordered = false,
    bool quietHeader = true,
  })  : _useFinanceStyle = true,
        _borderless = !bordered,
        _quietHeader = quietHeader;

  /// Returns the standard leading-edge separator indent when all rows in this
  /// grouped section share a leading icon or fixed-width leading visual.
  static double leadingIconSeparatorIndent(
    BuildContext context, {
    double leadingWidth = DaywellIconSize.md,
    double? horizontalPadding,
    double? gap,
  }) {
    final metrics = context.daywellMetrics;
    return (horizontalPadding ?? metrics.spacingMd) +
        leadingWidth +
        (gap ?? metrics.spacingCompact);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData resolvedTheme = _useFinanceStyle
        ? (DaywellFinanceTheme.isActive(context)
            ? Theme.of(context)
            : DaywellFinanceTheme.fromContext(context))
        : Theme.of(context);
    final semantic = resolvedTheme.extension<DaywellSemanticColors>() ??
        context.daywellColors;
    final metrics = resolvedTheme.extension<DaywellLayoutMetrics>() ??
        context.daywellMetrics;
    final isDark = resolvedTheme.brightness == Brightness.dark;
    final hairline = metrics.hairlineThickness(context);

    final hasTitle = title != null && title!.trim().isNotEmpty;
    final hasSubtitle = subtitle != null && subtitle!.trim().isNotEmpty;
    final hasAction = actionLabel != null &&
        actionLabel!.trim().isNotEmpty &&
        onActionPressed != null;
    final hasFooterText = footerText != null && footerText!.trim().isNotEmpty;
    final hasHeader =
        hasTitle || hasSubtitle || hasAction || headerTrailing != null;

    final Widget? actionWidget = hasAction
        ? _GroupedSectionActionButton(
            key: actionKey,
            label: actionLabel!,
            onPressed: onActionPressed!,
          )
        : null;

    final Widget? trailingWidget;
    if (actionWidget != null && headerTrailing != null) {
      trailingWidget = Wrap(
        spacing: metrics.spacingXs,
        runSpacing: metrics.spacingXs,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.end,
        children: [actionWidget, headerTrailing!],
      );
    } else {
      trailingWidget = headerTrailing ?? actionWidget;
    }

    Widget? headerBlock;
    if (hasHeader) {
      Widget buildHeadingCopy() {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hasTitle)
              Semantics(
                header: true,
                child: Text(
                  title!,
                  style: DaywellTypography.footnote(
                    color: semantic.labelSecondary,
                  ).copyWith(
                    fontWeight:
                        _quietHeader ? FontWeight.w500 : FontWeight.w600,
                  ),
                ),
              ),
            if (hasSubtitle) ...[
              if (hasTitle) SizedBox(height: metrics.spacingXxs),
              Text(
                subtitle!,
                style: DaywellTypography.caption1(
                  color: semantic.labelSecondary,
                ),
              ),
            ],
          ],
        );
      }

      headerBlock = Padding(
        padding: headerPadding ??
            EdgeInsets.symmetric(horizontal: metrics.spacingXs),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isBounded = constraints.hasBoundedWidth;
            final textScale = MediaQuery.textScalerOf(context).scale(1.0);
            final shouldStack = isBounded &&
                trailingWidget != null &&
                (hasTitle || hasSubtitle) &&
                (constraints.maxWidth < 260 ||
                    (constraints.maxWidth < 360 && textScale >= 1.6));

            if (!isBounded) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (hasTitle || hasSubtitle) buildHeadingCopy(),
                  if (trailingWidget != null) ...[
                    if (hasTitle || hasSubtitle)
                      SizedBox(width: metrics.spacingSm),
                    trailingWidget,
                  ],
                ],
              );
            }

            if (shouldStack) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  buildHeadingCopy(),
                  SizedBox(height: metrics.spacingXs),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: trailingWidget,
                  ),
                ],
              );
            }

            if (!hasTitle && !hasSubtitle && trailingWidget != null) {
              return Align(
                alignment: AlignmentDirectional.centerEnd,
                child: trailingWidget,
              );
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (hasTitle || hasSubtitle)
                  Expanded(child: buildHeadingCopy()),
                if (trailingWidget != null) ...[
                  SizedBox(width: metrics.spacingSm),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * 0.45,
                    ),
                    child: trailingWidget,
                  ),
                ],
              ],
            );
          },
        ),
      );
    }

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool isBounded = constraints.hasBoundedWidth;
        final CrossAxisAlignment columnCrossAxis =
            isBounded ? CrossAxisAlignment.stretch : CrossAxisAlignment.start;

        Widget? groupedCard;
        if (children.isNotEmpty) {
          final effectiveRadius = borderRadius ?? metrics.groupedSectionRadius;
          final effectiveBorderWidth = borderWidth ??
              (_borderless ? (isDark ? hairline : 0.0) : hairline);
          final effectiveBorderColor = borderColor ??
              (_borderless
                  ? semantic.separator.withValues(alpha: 0.55)
                  : semantic.separator);
          final effectiveSeparatorColor = separatorColor ??
              (_useFinanceStyle
                  ? semantic.separator.withValues(alpha: 0.72)
                  : semantic.separator);
          final effectiveIndent = separatorIndent ?? metrics.spacingMd;

          Widget rowsColumn = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: columnCrossAxis,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0 && showSeparators)
                  Divider(
                    height: hairline,
                    thickness: hairline,
                    indent: effectiveIndent,
                    endIndent: separatorEndIndent,
                    color: effectiveSeparatorColor,
                  ),
                children[i],
              ],
            ],
          );

          if (cardPadding != null) {
            rowsColumn = Padding(padding: cardPadding!, child: rowsColumn);
          }

          groupedCard = Container(
            decoration: BoxDecoration(
              color: backgroundColor ?? semantic.groupedSecondaryBackground,
              borderRadius: BorderRadius.circular(effectiveRadius),
              border: effectiveBorderWidth > 0
                  ? Border.all(
                      color: effectiveBorderColor,
                      width: effectiveBorderWidth,
                    )
                  : null,
              boxShadow: metrics.flatShadow,
            ),
            clipBehavior: Clip.antiAlias,
            child: rowsColumn,
          );
        }

        Widget? footerBlock;
        if (footer != null || hasFooterText) {
          footerBlock = Padding(
            padding: footerPadding ??
                EdgeInsets.symmetric(horizontal: metrics.spacingXs),
            child: footer ??
                Text(
                  footerText!,
                  style: DaywellTypography.footnote(
                    color: semantic.labelSecondary,
                  ),
                ),
          );
        }

        Widget content = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: columnCrossAxis,
          children: [
            if (headerBlock != null) headerBlock,
            if (headerBlock != null && groupedCard != null)
              SizedBox(height: headerSpacing ?? metrics.spacingSm),
            if (groupedCard != null) groupedCard,
            if (footerBlock != null) ...[
              if (groupedCard != null || headerBlock != null)
                SizedBox(height: footerSpacing ?? metrics.spacingSm),
              footerBlock,
            ],
          ],
        );

        if (padding != null) {
          content = Padding(padding: padding!, child: content);
        }

        if (margin != null) {
          content = Padding(padding: margin!, child: content);
        }

        return content;
      },
    );
  }
}

class _GroupedSectionActionButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;

  const _GroupedSectionActionButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;

    return Semantics(
      button: true,
      enabled: true,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(metrics.smallRadius),
          focusColor: semantic.tint.withValues(alpha: 0.12),
          hoverColor: semantic.tint.withValues(alpha: 0.06),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: metrics.minTouchTarget,
              minHeight: metrics.minTouchTarget,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: metrics.spacingSm,
                vertical: metrics.spacingXs,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                widthFactor: 1.0,
                heightFactor: 1.0,
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: DaywellTypography.subhead(
                    color: semantic.tint,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
