import 'package:flutter/material.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../constants/daywell_icon_size.dart';

enum DaywellButtonVariant {
  primary,
  secondary,
  outlined,
  text,
  destructive,
}

enum DaywellButtonSize {
  regular,
  compact,
}

/// Visual variants for Stage 3.2 Finance-scoped iOS 15–18 action buttons.
enum DaywellFinanceButtonVariant {
  filled,
  tinted,
  gray,
  plain,
  destructive,
}

/// Size tiers for Stage 3.2 Finance-scoped iOS 15–18 action buttons.
enum DaywellFinanceButtonSize {
  large,
  medium,
  small,
}

/// Unified Daywell button built on Material 3 button widgets and Stage 3.3 themes.
class DaywellButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final DaywellButtonVariant variant;
  final DaywellButtonSize size;
  final DaywellFinanceButtonVariant? financeVariant;
  final DaywellFinanceButtonSize? financeSize;
  final IconData? leadingIcon;
  final IconData? trailingIcon;
  final bool isLoading;
  final bool fullWidth;
  final bool enabled;
  final String? semanticLabel;
  final String? tooltip;

  const DaywellButton({
    super.key,
    required this.label,
    this.onPressed,
    this.variant = DaywellButtonVariant.primary,
    this.size = DaywellButtonSize.regular,
    this.leadingIcon,
    this.trailingIcon,
    this.isLoading = false,
    this.fullWidth = false,
    this.enabled = true,
    this.semanticLabel,
    this.tooltip,
  })  : financeVariant = null,
        financeSize = null;

  /// Creates a Finance-scoped iOS 15–18 style button consuming
  /// [DaywellFinanceTheme] semantic colors, layout metrics, and typography.
  const DaywellButton.finance({
    super.key,
    required this.label,
    this.onPressed,
    DaywellFinanceButtonVariant variant = DaywellFinanceButtonVariant.filled,
    DaywellFinanceButtonSize size = DaywellFinanceButtonSize.medium,
    this.leadingIcon,
    this.trailingIcon,
    this.isLoading = false,
    this.fullWidth = false,
    this.enabled = true,
    this.semanticLabel,
    this.tooltip,
  })  : financeVariant = variant,
        financeSize = size,
        variant = DaywellButtonVariant.primary,
        size = DaywellButtonSize.regular;

  @override
  Widget build(BuildContext context) {
    if (financeVariant != null) {
      return _buildFinanceButton(context);
    }
    return _buildStandardButton(context);
  }

  Widget _buildChildContent(
    BuildContext context, {
    required double iconSize,
    required Color spinnerColor,
    required double gap,
  }) {
    final String? overrideSemanticLabel =
        semanticLabel ?? (isLoading ? '$label, loading' : null);

    final double? mediaWidth = MediaQuery.maybeSizeOf(context)?.width;
    final double maxFallbackWidth =
        (mediaWidth != null && mediaWidth > 0) ? mediaWidth : 360.0;

    final Widget rawChildContent = Row(
      mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (isLoading) ...[
          SizedBox(
            width: iconSize,
            height: iconSize,
            child: CircularProgressIndicator(
              strokeWidth: 2.0,
              valueColor: AlwaysStoppedAnimation<Color>(spinnerColor),
            ),
          ),
          SizedBox(width: gap),
        ] else if (leadingIcon != null) ...[
          Icon(leadingIcon, size: iconSize),
          SizedBox(width: gap),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ),
        if (!isLoading && trailingIcon != null) ...[
          SizedBox(width: gap),
          Icon(trailingIcon, size: iconSize),
        ],
      ],
    );

    final Widget boundedChildContent = fullWidth
        ? rawChildContent
        : ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxFallbackWidth),
            child: rawChildContent,
          );

    return overrideSemanticLabel != null
        ? Semantics(
            label: overrideSemanticLabel,
            excludeSemantics: true,
            child: boundedChildContent,
          )
        : boundedChildContent;
  }

  Widget _wrapLayoutAndTooltip(Widget button) {
    Widget result =
        fullWidth ? SizedBox(width: double.infinity, child: button) : button;

    if (tooltip != null && tooltip!.isNotEmpty) {
      result = MergeSemantics(
        child: Tooltip(message: tooltip!, child: result),
      );
    }

    return result;
  }

  Widget _buildFinanceButton(BuildContext context) {
    final financeTheme = DaywellFinanceTheme.isActive(context)
        ? Theme.of(context)
        : DaywellFinanceTheme.fromContext(context);
    final colorScheme = financeTheme.colorScheme;
    final semantic = financeTheme.extension<DaywellSemanticColors>() ??
        context.daywellColors;
    final metrics = financeTheme.extension<DaywellLayoutMetrics>() ??
        context.daywellMetrics;
    final hairline = metrics.hairlineThickness(context);
    final isDark = financeTheme.brightness == Brightness.dark;

    final resolvedVariant = financeVariant!;
    final resolvedSize = financeSize ?? DaywellFinanceButtonSize.medium;
    final isInteractive = enabled && onPressed != null && !isLoading;
    final effectiveOnPressed = isInteractive ? onPressed : null;
    final isVisuallyDisabled = !enabled || (!isLoading && onPressed == null);

    final double minHeight;
    final EdgeInsetsGeometry padding;
    final double borderRadius;
    final double iconSize;
    final double iconGap;
    final TextStyle baseTextStyle;
    switch (resolvedSize) {
      case DaywellFinanceButtonSize.large:
        minHeight = 52.0;
        padding = EdgeInsets.symmetric(
          horizontal: metrics.spacingComfortable,
          vertical: metrics.spacingCompact,
        );
        borderRadius = metrics.cardRadius;
        iconSize = DaywellIconSize.md;
        iconGap = metrics.spacingSm;
        baseTextStyle = DaywellTypography.headline();
      case DaywellFinanceButtonSize.medium:
        minHeight = metrics.minTouchTarget;
        padding = EdgeInsets.symmetric(
          horizontal: metrics.spacingMd,
          vertical: metrics.spacingCompact,
        );
        borderRadius = metrics.cardRadius;
        iconSize = DaywellIconSize.compact;
        iconGap = metrics.spacingSm;
        baseTextStyle = DaywellTypography.subhead().copyWith(
          fontWeight: FontWeight.w600,
        );
      case DaywellFinanceButtonSize.small:
        minHeight = 32.0;
        padding = EdgeInsets.symmetric(
          horizontal: metrics.spacingCompact,
          vertical: metrics.spacingXxs,
        );
        borderRadius = metrics.smallRadius;
        iconSize = DaywellIconSize.sm;
        iconGap = metrics.spacingXs;
        baseTextStyle = DaywellTypography.footnote().copyWith(
          fontWeight: (resolvedVariant == DaywellFinanceButtonVariant.plain ||
                  resolvedVariant == DaywellFinanceButtonVariant.gray)
              ? FontWeight.w500
              : FontWeight.w600,
        );
    }

    final Color enabledBackground;
    final Color enabledForeground;
    final Color overlayBase;
    final BorderSide enabledSide;
    switch (resolvedVariant) {
      case DaywellFinanceButtonVariant.filled:
        enabledBackground = semantic.tint;
        enabledForeground = colorScheme.onPrimary;
        overlayBase = colorScheme.onPrimary;
        enabledSide = BorderSide.none;
      case DaywellFinanceButtonVariant.tinted:
        enabledBackground = colorScheme.primaryContainer;
        enabledForeground = semantic.tint;
        overlayBase = semantic.tint;
        enabledSide = BorderSide.none;
      case DaywellFinanceButtonVariant.gray:
        enabledBackground = isDark
            ? semantic.fillSecondary
            : semantic.fillSecondary.withValues(alpha: 0.78);
        enabledForeground = semantic.labelPrimary;
        overlayBase = semantic.labelPrimary;
        enabledSide = BorderSide.none;
      case DaywellFinanceButtonVariant.plain:
        enabledBackground = Colors.transparent;
        enabledForeground = semantic.tint;
        overlayBase = semantic.tint;
        enabledSide = BorderSide.none;
      case DaywellFinanceButtonVariant.destructive:
        enabledBackground = semantic.errorContainer;
        enabledForeground = semantic.onErrorContainer;
        overlayBase = semantic.onErrorContainer;
        enabledSide = isDark
            ? BorderSide(
                color: semantic.error.withValues(alpha: 0.35),
                width: hairline,
              )
            : BorderSide.none;
    }

    final Color backgroundColor = isVisuallyDisabled
        ? (resolvedVariant == DaywellFinanceButtonVariant.plain
            ? Colors.transparent
            : semantic.fillTertiary)
        : enabledBackground;
    final Color foregroundColor =
        isVisuallyDisabled ? semantic.labelQuaternary : enabledForeground;
    final BorderSide side = isVisuallyDisabled ? BorderSide.none : enabledSide;

    final TextStyle resolvedTextStyle = baseTextStyle.copyWith(
      inherit: false,
      color: foregroundColor,
    );

    final ButtonStyle style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll<Size>(
        Size(fullWidth ? double.infinity : metrics.minTouchTarget, minHeight),
      ),
      tapTargetSize: MaterialTapTargetSize.padded,
      padding: WidgetStatePropertyAll<EdgeInsetsGeometry>(padding),
      elevation: const WidgetStatePropertyAll<double>(0.0),
      shadowColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
      surfaceTintColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
      backgroundColor: WidgetStatePropertyAll<Color>(backgroundColor),
      foregroundColor: WidgetStatePropertyAll<Color>(foregroundColor),
      iconColor: WidgetStatePropertyAll<Color>(foregroundColor),
      iconSize: WidgetStatePropertyAll<double>(iconSize),
      overlayColor: WidgetStateProperty.resolveWith<Color?>((states) {
        if (!isInteractive) {
          return Colors.transparent;
        }
        if (states.contains(WidgetState.pressed)) {
          return overlayBase.withValues(alpha: 0.14);
        }
        if (states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.focused)) {
          return overlayBase.withValues(alpha: 0.06);
        }
        return null;
      }),
      side: WidgetStatePropertyAll<BorderSide>(side),
      shape: WidgetStatePropertyAll<OutlinedBorder>(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(borderRadius),
        ),
      ),
      textStyle: WidgetStatePropertyAll<TextStyle>(resolvedTextStyle),
    );

    final Widget childContent = _buildChildContent(
      context,
      iconSize: iconSize,
      spinnerColor: foregroundColor,
      gap: iconGap,
    );

    final Widget button = resolvedVariant == DaywellFinanceButtonVariant.plain
        ? TextButton(
            onPressed: effectiveOnPressed,
            style: style,
            child: childContent,
          )
        : FilledButton(
            onPressed: effectiveOnPressed,
            style: style,
            child: childContent,
          );

    return _wrapLayoutAndTooltip(button);
  }

  Widget _buildStandardButton(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final semantic = context.daywellColors;
    final isDark = theme.brightness == Brightness.dark;
    final isInteractive = enabled && onPressed != null && !isLoading;
    final effectiveOnPressed = isInteractive ? onPressed : null;

    final padding = size == DaywellButtonSize.compact
        ? const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingCompact,
            vertical: SharedDesignTokens.spacingSm,
          )
        : const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingMd,
            vertical: SharedDesignTokens.spacingCompact,
          );

    final minimumSize = fullWidth
        ? Size(double.infinity, size == DaywellButtonSize.compact ? 40 : 48)
        : Size(48, size == DaywellButtonSize.compact ? 40 : 48);

    final double iconSize = size == DaywellButtonSize.compact
        ? DaywellIconSize.sm
        : DaywellIconSize.md;

    final Color contentColor;
    switch (variant) {
      case DaywellButtonVariant.primary:
        contentColor =
            isInteractive ? colorScheme.onPrimary : semantic.textDisabled;
      case DaywellButtonVariant.secondary:
        contentColor = isInteractive
            ? colorScheme.onPrimaryContainer
            : semantic.textDisabled;
      case DaywellButtonVariant.outlined:
      case DaywellButtonVariant.text:
        contentColor =
            isInteractive ? colorScheme.primary : semantic.textDisabled;
      case DaywellButtonVariant.destructive:
        contentColor = isInteractive
            ? (isDark ? semantic.onErrorContainer : semantic.onError)
            : semantic.textDisabled;
    }

    final Widget childContent = _buildChildContent(
      context,
      iconSize: iconSize,
      spinnerColor: contentColor,
      gap: SharedDesignTokens.spacingSm,
    );

    final ButtonStyle baseStyle = ButtonStyle(
      minimumSize: WidgetStatePropertyAll<Size>(minimumSize),
      tapTargetSize: MaterialTapTargetSize.padded,
      padding: WidgetStatePropertyAll<EdgeInsetsGeometry>(padding),
    );

    final Widget button;
    switch (variant) {
      case DaywellButtonVariant.primary:
        button = FilledButton(
          onPressed: effectiveOnPressed,
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.primary,
            foregroundColor: colorScheme.onPrimary,
            disabledBackgroundColor:
                colorScheme.onSurface.withValues(alpha: 0.12),
            disabledForegroundColor: semantic.textDisabled,
          ).merge(baseStyle),
          child: childContent,
        );
      case DaywellButtonVariant.secondary:
        button = FilledButton.tonal(
          onPressed: effectiveOnPressed,
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.primaryContainer,
            foregroundColor: colorScheme.onPrimaryContainer,
            disabledBackgroundColor:
                colorScheme.onSurface.withValues(alpha: 0.12),
            disabledForegroundColor: semantic.textDisabled,
          ).merge(baseStyle),
          child: childContent,
        );
      case DaywellButtonVariant.outlined:
        button = OutlinedButton(
          onPressed: effectiveOnPressed,
          style: OutlinedButton.styleFrom(
            foregroundColor: colorScheme.primary,
            disabledForegroundColor: semantic.textDisabled,
            side: BorderSide(
              color: isInteractive ? colorScheme.outline : semantic.border,
              width: 1.0,
            ),
          ).merge(baseStyle),
          child: childContent,
        );
      case DaywellButtonVariant.text:
        button = TextButton(
          onPressed: effectiveOnPressed,
          style: TextButton.styleFrom(
            foregroundColor: colorScheme.primary,
            disabledForegroundColor: semantic.textDisabled,
          ).merge(baseStyle),
          child: childContent,
        );
      case DaywellButtonVariant.destructive:
        final bg = isDark ? semantic.errorContainer : semantic.error;
        final fg = isDark ? semantic.onErrorContainer : semantic.onError;
        button = FilledButton(
          onPressed: effectiveOnPressed,
          style: FilledButton.styleFrom(
            backgroundColor: bg,
            foregroundColor: fg,
            disabledBackgroundColor:
                colorScheme.onSurface.withValues(alpha: 0.12),
            disabledForegroundColor: semantic.textDisabled,
            side: isDark && isInteractive
                ? BorderSide(
                    color: semantic.onErrorContainer.withValues(alpha: 0.35),
                    width: 1.0,
                  )
                : BorderSide.none,
          ).merge(baseStyle),
          child: childContent,
        );
    }

    return _wrapLayoutAndTooltip(button);
  }
}

/// Accessible icon-only button enforcing minimum 48x48 touch targets and tooltips.
class DaywellIconButton extends StatelessWidget {
  final IconData icon;
  final IconData? selectedIcon;
  final String tooltip;
  final String? semanticLabel;
  final VoidCallback? onPressed;
  final bool isSelected;
  final bool isDestructive;
  final double iconSize;
  final Color? backgroundColor;
  final Color? foregroundColor;

  const DaywellIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selectedIcon,
    this.semanticLabel,
    this.isSelected = false,
    this.isDestructive = false,
    this.iconSize = DaywellIconSize.lg,
    this.backgroundColor,
    this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final semantic = context.daywellColors;

    final Color effectiveForeground = foregroundColor ??
        (isDestructive
            ? colorScheme.error
            : isSelected
                ? colorScheme.primary
                : semantic.textSecondary);

    final Color? effectiveBackground =
        backgroundColor ?? (isSelected ? colorScheme.primaryContainer : null);

    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      isSelected: isSelected,
      iconSize: iconSize,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        tapTargetSize: MaterialTapTargetSize.padded,
        backgroundColor: effectiveBackground,
        foregroundColor: effectiveForeground,
        disabledForegroundColor: semantic.textDisabled,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        ),
      ),
      icon: Icon(
        isSelected && selectedIcon != null ? selectedIcon : icon,
        semanticLabel: semanticLabel,
      ),
    );
  }
}
