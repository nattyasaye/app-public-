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
  }) : _useFinanceStyle = false;

  /// Creates a Finance-scoped inline status banner using [DaywellFinanceTheme]
  /// typography, hairline borders, and [DaywellButton.finance] actions.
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
  }) : _useFinanceStyle = true;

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

    final bool emphasizeSurface =
        tone == DaywellStatusTone.error || tone == DaywellStatusTone.warning;
    final Color surfaceColor = emphasizeSurface
        ? palette.background
        : semantic.groupedSecondaryBackground;
    final Color borderColor =
        emphasizeSurface ? palette.border : semantic.separator;
    final Color titleColor =
        emphasizeSurface ? palette.foreground : semantic.labelPrimary;
    final Color bodyColor =
        emphasizeSurface ? palette.foreground : semantic.labelSecondary;
    final Color iconColor =
        tone == DaywellStatusTone.info ? semantic.tint : palette.foreground;
    final IconData effectiveIcon = icon ?? palette.defaultIcon;

    final String bannerDetail =
        title != null && title!.isNotEmpty ? '$title. $message' : message;
    final String effectiveMessageLabel =
        semanticLabel ?? '${palette.semanticPrefix}: $bannerDetail';

    final double? mediaWidth = MediaQuery.maybeSizeOf(context)?.width;
    final double maxFallbackWidth =
        (mediaWidth != null && mediaWidth > 0) ? mediaWidth : 360.0;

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
            border: Border.all(color: borderColor, width: hairline),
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
