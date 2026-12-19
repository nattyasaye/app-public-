import 'package:flutter/material.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';

/// Standardized card container respecting theme brightness and Daywell design
/// tokens.
class DaywellCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? color;
  final Color? borderColor;
  final double? borderWidth;
  final double? elevation;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? semanticLabel;
  final double borderRadius;
  final Clip clipBehavior;
  final bool _useFinanceStyle;
  final bool _financeBordered;

  const DaywellCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.color,
    this.borderColor,
    this.borderWidth,
    this.elevation,
    this.onTap,
    this.onLongPress,
    this.semanticLabel,
    this.borderRadius = SharedDesignTokens.radiusMd,
    this.clipBehavior = Clip.antiAlias,
  })  : _useFinanceStyle = false,
        _financeBordered = false;

  /// Creates a Finance-scoped inset surface following the Quiet Ledger
  /// hierarchy: borderless [groupedSecondaryBackground] in light mode, subtle
  /// DPR-aware hairline edge in dark mode, and optional [bordered] opt-in for
  /// active selections or alerts. Leaves non-Finance [DaywellCard] defaults
  /// unchanged.
  const DaywellCard.finance({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.color,
    this.borderColor,
    this.borderWidth,
    this.elevation,
    this.onTap,
    this.onLongPress,
    this.semanticLabel,
    this.borderRadius = SharedDesignTokens.layoutGroupedSectionRadius,
    this.clipBehavior = Clip.antiAlias,
    bool bordered = false,
  })  : _useFinanceStyle = true,
        _financeBordered = bordered;

  @override
  Widget build(BuildContext context) {
    final bool resolveFinance = _useFinanceStyle;
    final ThemeData resolvedTheme = resolveFinance
        ? (DaywellFinanceTheme.isActive(context)
            ? Theme.of(context)
            : DaywellFinanceTheme.fromContext(context))
        : Theme.of(context);
    final semantic = resolvedTheme.extension<DaywellSemanticColors>() ??
        context.daywellColors;
    final metrics = resolvedTheme.extension<DaywellLayoutMetrics>() ??
        context.daywellMetrics;
    final bool isDark = resolvedTheme.brightness == Brightness.dark;
    final double hairline = metrics.hairlineThickness(context);

    final Color cardBg = color ??
        (resolveFinance ? semantic.groupedSecondaryBackground : semantic.card);
    final Color effectiveBorderColor = borderColor ??
        (resolveFinance
            ? (_financeBordered
                ? semantic.separator
                : semantic.separator.withValues(alpha: 0.55))
            : semantic.border);
    final double effectiveBorderWidth = borderWidth ??
        (resolveFinance
            ? (_financeBordered || isDark ? hairline : 0.0)
            : 1.0);
    final double effectiveElevation =
        elevation ?? SharedDesignTokens.elevationNone;

    final Widget paddedChild =
        padding != null ? Padding(padding: padding!, child: child) : child;

    final BorderSide borderSide = effectiveBorderWidth > 0
        ? BorderSide(color: effectiveBorderColor, width: effectiveBorderWidth)
        : BorderSide.none;

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(borderRadius),
      side: borderSide,
    );

    final colorScheme = Theme.of(context).colorScheme;
    final hasInteraction = onTap != null || onLongPress != null;

    Widget cardWidget = Material(
      color: cardBg,
      surfaceTintColor: Colors.transparent,
      elevation: effectiveElevation,
      shape: shape,
      clipBehavior: clipBehavior,
      child: hasInteraction
          ? InkWell(
              onTap: onTap,
              onLongPress: onLongPress,
              focusColor: colorScheme.primary.withValues(alpha: 0.12),
              hoverColor: colorScheme.primary.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(borderRadius),
              child: paddedChild,
            )
          : paddedChild,
    );

    if (semanticLabel != null && semanticLabel!.trim().isNotEmpty) {
      cardWidget = Semantics(
        container: true,
        button: hasInteraction,
        label: semanticLabel,
        child: cardWidget,
      );
    }

    if (margin != null) {
      return Padding(padding: margin!, child: cardWidget);
    }

    return cardWidget;
  }
}
