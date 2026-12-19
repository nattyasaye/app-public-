import 'package:flutter/material.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../buttons/daywell_button.dart';
import '../constants/daywell_icon_size.dart';
import '../constants/daywell_icons.dart';
import 'daywell_status_tone.dart';

/// Semantic inline status banner with icon, optional title, message, optional
/// action button, and optional dismiss control.
///
/// Use [DaywellStatusBanner.finance] for restrained Stage 3.6 Finance-scoped
/// banners consuming [DaywellFinanceTheme], DPR-aware hairlines, and
/// [DaywellButton.finance] actions while preserving non-Finance screens.
class DaywellStatusBanner extends StatelessWidget {
  final String message;
  final String? title;
  final DaywellStatusTone tone;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onActionPressed;
  final VoidCallback? onDismiss;
  final String? semanticLabel;
  final bool liveRegion;
  final bool _useFinanceStyle;
  final bool _compactFinance;

  const DaywellStatusBanner({
    super.key,
    required this.message,
    this.title,
    this.tone = DaywellStatusTone.info,
    this.icon,
    this.actionLabel,
    this.onActionPressed,
    this.onDismiss,
    this.semanticLabel,
    this.liveRegion = false,
  })  : _useFinanceStyle = false,
        _compactFinance = false;

  /// Creates a Finance-scoped inline status banner using [DaywellFinanceTheme]
  /// typography, hairline borders, and [DaywellButton.finance] actions.
  ///
  /// Pass [compact]: `true` (or use [DaywellStatusBanner.financeCompact]) for
  /// a slim single-row strip with an inline trailing action.
  const DaywellStatusBanner.finance({
    super.key,
    required this.message,
    this.title,
    this.tone = DaywellStatusTone.info,
    this.icon,
    this.actionLabel,
    this.onActionPressed,
    this.onDismiss,
    this.semanticLabel,
    this.liveRegion = false,
    bool compact = false,
  })  : _useFinanceStyle = true,
        _compactFinance = compact;

  /// Creates a slim Finance-scoped status strip with a small leading icon,
  /// concise message, and optional inline trailing action without stacking a
  /// separate 48dp button row beneath the text.
  const DaywellStatusBanner.financeCompact({
    super.key,
    required this.message,
    this.title,
    this.tone = DaywellStatusTone.info,
    this.icon,
    this.actionLabel,
    this.onActionPressed,
    this.onDismiss,
    this.semanticLabel,
    this.liveRegion = false,
  })  : _useFinanceStyle = true,
        _compactFinance = true;

  @override
  Widget build(BuildContext context) {
    if (_useFinanceStyle) {
      return _buildFinanceBanner(context);
    }
    return _buildStandardBanner(context);
  }

  Widget _buildStandardBanner(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final palette = DaywellStatusTonePalette.resolve(context, tone);
    final effectiveIcon = icon ?? palette.defaultIcon;
    final effectiveMessageLabel = semanticLabel ??
        '${palette.semanticPrefix}: ${title != null && title!.isNotEmpty ? '$title. $message' : message}';

    final double? mediaWidth = MediaQuery.maybeSizeOf(context)?.width;
    final double maxFallbackWidth =
        (mediaWidth != null && mediaWidth > 0) ? mediaWidth : 360.0;

    return Semantics(
      container: true,
      explicitChildNodes: true,
      liveRegion: liveRegion,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxFallbackWidth),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
          decoration: BoxDecoration(
            color: palette.background,
            borderRadius: BorderRadius.circular(SharedDesignTokens.radiusMd),
            border: Border.all(color: palette.border, width: 1.0),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: ExcludeSemantics(
                  child: Icon(
                    effectiveIcon,
                    size: DaywellIconSize.md,
                    color: palette.foreground,
                  ),
                ),
              ),
              const SizedBox(width: SharedDesignTokens.spacingCompact),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Semantics(
                      label: effectiveMessageLabel,
                      excludeSemantics: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (title != null && title!.isNotEmpty) ...[
                            Text(
                              title!,
                              style: textTheme.titleSmall?.copyWith(
                                color: palette.foreground,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(
                              height: SharedDesignTokens.spacingXs,
                            ),
                          ],
                          Text(
                            message,
                            style: textTheme.bodySmall?.copyWith(
                              color: palette.foreground,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (actionLabel != null &&
                        actionLabel!.trim().isNotEmpty &&
                        onActionPressed != null) ...[
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      TextButton(
                        onPressed: onActionPressed,
                        style: TextButton.styleFrom(
                          foregroundColor: palette.foreground,
                          minimumSize: const Size(48, 48),
                          tapTargetSize: MaterialTapTargetSize.padded,
                          padding: const EdgeInsets.symmetric(
                            horizontal: SharedDesignTokens.spacingSm,
                            vertical: SharedDesignTokens.spacingXs,
                          ),
                        ),
                        child: Text(
                          actionLabel!,
                          style: textTheme.labelLarge?.copyWith(
                            color: palette.foreground,
                            decoration: TextDecoration.underline,
                            decorationColor: palette.foreground,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onDismiss != null)
                DaywellIconButton(
                  icon: Icons.close,
                  tooltip: 'Dismiss',
                  iconSize: DaywellIconSize.md,
                  foregroundColor: palette.foreground,
                  onPressed: onDismiss,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFinanceBanner(BuildContext context) {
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
    final DaywellStatusTonePalette palette =
        DaywellStatusTonePalette.resolveFromSemantic(semantic, tone);

    final bool isDark = financeTheme.brightness == Brightness.dark;
    final bool emphasizeSurface =
        tone == DaywellStatusTone.error || tone == DaywellStatusTone.warning;
    final Color surfaceColor = emphasizeSurface
        ? palette.background
        : semantic.groupedSecondaryBackground;
    final Color borderColor = emphasizeSurface
        ? palette.border.withValues(alpha: isDark ? 0.55 : 0.45)
        : semantic.separator.withValues(alpha: 0.55);
    final bool showBorder = emphasizeSurface || isDark;
    final Color titleColor =
        emphasizeSurface ? palette.foreground : semantic.labelPrimary;
    final Color bodyColor =
        emphasizeSurface ? palette.foreground : semantic.labelSecondary;
    final Color iconColor =
        tone == DaywellStatusTone.info ? semantic.tint : palette.foreground;
    final IconData effectiveIcon = icon ?? palette.defaultIcon;
    final bool hasAction = actionLabel != null &&
        actionLabel!.trim().isNotEmpty &&
        onActionPressed != null;

    final String bannerDetail =
        title != null && title!.isNotEmpty ? '$title. $message' : message;
    final String effectiveMessageLabel =
        semanticLabel ?? '${palette.semanticPrefix}: $bannerDetail';

    final double? mediaWidth = MediaQuery.maybeSizeOf(context)?.width;
    final double maxFallbackWidth =
        (mediaWidth != null && mediaWidth > 0) ? mediaWidth : 360.0;

    if (_compactFinance) {
      final Widget inlineAction = hasAction
          ? DaywellButton.finance(
              label: actionLabel!,
              variant: DaywellFinanceButtonVariant.plain,
              size: DaywellFinanceButtonSize.small,
              onPressed: onActionPressed,
            )
          : const SizedBox.shrink();

      final Widget compactBanner = Semantics(
        container: true,
        explicitChildNodes: true,
        liveRegion: liveRegion,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxFallbackWidth,
            minHeight: metrics.minTouchTarget,
          ),
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(
              metrics.spacingCompact,
              metrics.spacingXxs,
              (onDismiss != null || hasAction)
                  ? metrics.spacingXs
                  : metrics.spacingCompact,
              metrics.spacingXxs,
            ),
            decoration: BoxDecoration(
              color: surfaceColor,
              borderRadius: BorderRadius.circular(metrics.cardRadius),
              border: showBorder
                  ? Border.all(color: borderColor, width: hairline)
                  : null,
            ),
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final TextScaler textScaler = MediaQuery.textScalerOf(context);
                final double textScale = textScaler.scale(1.0);
                bool inlineActionExceedsRow = false;
                if (hasAction) {
                  final TextPainter actionPainter = TextPainter(
                    text: TextSpan(
                      text: actionLabel!,
                      style: DaywellTypography.footnote().copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    maxLines: 1,
                    textScaler: textScaler,
                    textDirection: Directionality.of(context),
                  )..layout();
                  final double paddedActionWidth =
                      actionPainter.width + (metrics.spacingCompact * 2);
                  actionPainter.dispose();
                  final double estimatedActionWidth =
                      paddedActionWidth > metrics.minTouchTarget
                          ? paddedActionWidth
                          : metrics.minTouchTarget;
                  final double dismissWidth =
                      onDismiss != null ? metrics.minTouchTarget : 0.0;
                  final double reservedWidth = DaywellIconSize.sm +
                      metrics.spacingSm +
                      metrics.spacingXs +
                      dismissWidth +
                      110.0;
                  final double requiredWidth =
                      estimatedActionWidth + reservedWidth;
                  inlineActionExceedsRow = requiredWidth > constraints.maxWidth;
                }
                final bool wrapAction = hasAction &&
                    (constraints.maxWidth < 260.0 ||
                        textScale >= 1.6 ||
                        inlineActionExceedsRow);

                final Widget copyBlock = Semantics(
                  label: effectiveMessageLabel,
                  excludeSemantics: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (title != null && title!.isNotEmpty)
                        Text(
                          title!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: DaywellTypography.footnote(
                            color: titleColor,
                          ).copyWith(
                            fontWeight: FontWeight.w600,
                            inherit: false,
                          ),
                        ),
                      Text(
                        message,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: DaywellTypography.footnote(
                          color: bodyColor,
                        ).copyWith(inherit: false),
                      ),
                    ],
                  ),
                );

                final Widget leadingIcon = ExcludeSemantics(
                  child: Icon(
                    effectiveIcon,
                    size: DaywellIconSize.sm,
                    color: iconColor,
                  ),
                );

                final Widget? dismissButton = onDismiss != null
                    ? DaywellIconButton(
                        icon: DaywellIcons.close,
                        tooltip: 'Dismiss',
                        iconSize: DaywellIconSize.sm,
                        foregroundColor: bodyColor,
                        onPressed: onDismiss,
                      )
                    : null;

                if (wrapAction) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          leadingIcon,
                          SizedBox(width: metrics.spacingSm),
                          Expanded(child: copyBlock),
                          if (dismissButton != null) dismissButton,
                        ],
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: inlineAction,
                      ),
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    leadingIcon,
                    SizedBox(width: metrics.spacingSm),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: metrics.spacingXs,
                        ),
                        child: copyBlock,
                      ),
                    ),
                    if (hasAction) ...[
                      SizedBox(width: metrics.spacingXs),
                      inlineAction,
                    ],
                    if (dismissButton != null) dismissButton,
                  ],
                );
              },
            ),
          ),
        ),
      );

      return alreadyScoped
          ? compactBanner
          : Theme(data: financeTheme, child: compactBanner);
    }

    final Widget banner = Semantics(
      container: true,
      explicitChildNodes: true,
      liveRegion: liveRegion,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxFallbackWidth),
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.all(metrics.spacingCompact),
          decoration: BoxDecoration(
            color: surfaceColor,
            borderRadius: BorderRadius.circular(metrics.cardRadius),
            border: showBorder
                ? Border.all(color: borderColor, width: hairline)
                : null,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(top: metrics.spacingXxs),
                child: ExcludeSemantics(
                  child: Icon(
                    effectiveIcon,
                    size: DaywellIconSize.md,
                    color: iconColor,
                  ),
                ),
              ),
              SizedBox(width: metrics.spacingCompact),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Semantics(
                      label: effectiveMessageLabel,
                      excludeSemantics: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (title != null && title!.isNotEmpty) ...[
                            Text(
                              title!,
                              style: DaywellTypography.subhead(
                                color: titleColor,
                              ).copyWith(
                                fontWeight: FontWeight.w600,
                                inherit: false,
                              ),
                            ),
                            SizedBox(height: metrics.spacingXs),
                          ],
                          Text(
                            message,
                            style: DaywellTypography.footnote(
                              color: bodyColor,
                            ).copyWith(inherit: false),
                          ),
                        ],
                      ),
                    ),
                    if (actionLabel != null &&
                        actionLabel!.trim().isNotEmpty &&
                        onActionPressed != null) ...[
                      SizedBox(height: metrics.spacingSm),
                      DaywellButton.finance(
                        label: actionLabel!,
                        variant: DaywellFinanceButtonVariant.plain,
                        size: DaywellFinanceButtonSize.small,
                        onPressed: onActionPressed,
                      ),
                    ],
                  ],
                ),
              ),
              if (onDismiss != null)
                DaywellIconButton(
                  icon: DaywellIcons.close,
                  tooltip: 'Dismiss',
                  iconSize: DaywellIconSize.md,
                  foregroundColor: bodyColor,
                  onPressed: onDismiss,
                ),
            ],
          ),
        ),
      ),
    );

    return alreadyScoped ? banner : Theme(data: financeTheme, child: banner);
  }
}
