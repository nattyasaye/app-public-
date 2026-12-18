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
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final cardBg = color ?? semantic.card;
    final effectiveBorderColor = borderColor ?? semantic.border;
    final effectiveBorderWidth = borderWidth ?? 1.0;
    final effectiveElevation = elevation ?? SharedDesignTokens.elevationNone;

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
