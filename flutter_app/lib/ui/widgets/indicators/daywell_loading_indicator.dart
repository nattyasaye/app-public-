import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';

/// Presentation variants for Stage 3.7 [DaywellLoadingIndicator.finance].
enum DaywellFinanceLoadingPresentation {
  inline,
  section,
  fullContent,
}

/// Accessible themed loading indicator supporting inline, section-level, and
/// centered full-content layouts.
///
/// Use [DaywellLoadingIndicator.finance] for Stage 3.7 Finance-scoped loading
/// states consuming [DaywellFinanceTheme] tokens without altering non-Finance
/// defaults.
class DaywellLoadingIndicator extends StatelessWidget {
  final String? label;
  final String? subtitle;
  final double size;
  final double strokeWidth;
  final bool inline;
  final String? semanticLabel;
  final bool liveRegion;
  final DaywellFinanceLoadingPresentation? _financePresentation;
  final bool _groupedSection;

  const DaywellLoadingIndicator({
    super.key,
    this.label,
    this.size = 24.0,
    this.strokeWidth = 2.5,
    this.inline = false,
    this.semanticLabel,
    this.liveRegion = false,
  })  : subtitle = null,
        _financePresentation = null,
        _groupedSection = false;

  /// Creates a quiet Finance-scoped loading indicator supporting
  /// [DaywellFinanceLoadingPresentation.inline],
  /// [DaywellFinanceLoadingPresentation.section], and
  /// [DaywellFinanceLoadingPresentation.fullContent] presentations.
  const DaywellLoadingIndicator.finance({
    super.key,
    this.label,
    this.subtitle,
    double? size,
    double? strokeWidth,
    bool inline = false,
    DaywellFinanceLoadingPresentation? presentation,
    bool grouped = false,
    this.semanticLabel,
    this.liveRegion = false,
  })  : _financePresentation = presentation ??
            (inline
                ? DaywellFinanceLoadingPresentation.inline
                : DaywellFinanceLoadingPresentation.fullContent),
        _groupedSection = grouped,
        inline = presentation != null
            ? presentation == DaywellFinanceLoadingPresentation.inline
            : inline,
        size = size ??
            ((presentation == DaywellFinanceLoadingPresentation.inline ||
                    (presentation == null && inline))
                ? 18.0
                : (presentation == DaywellFinanceLoadingPresentation.section
                    ? 22.0
                    : 26.0)),
        strokeWidth = strokeWidth ??
            ((presentation == DaywellFinanceLoadingPresentation.inline ||
                    (presentation == null && inline))
                ? 2.0
                : 2.25);

  @override
  Widget build(BuildContext context) {
    if (_financePresentation != null) {
      return _buildFinanceIndicator(context);
    }
    return _buildStandardIndicator(context);
  }

  Widget _buildStandardIndicator(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final semantic = context.daywellColors;
    final textTheme = theme.textTheme;

    final spinner = SizedBox(
      width: size,
      height: size,
      child: CircularProgressIndicator(
        strokeWidth: strokeWidth,
        valueColor: AlwaysStoppedAnimation<Color>(colorScheme.primary),
      ),
    );

    final effectiveLabel = semanticLabel ?? label ?? 'Loading';

    final double? mediaWidth = MediaQuery.maybeSizeOf(context)?.width;
    final double maxFallbackWidth =
        (mediaWidth != null && mediaWidth > 0) ? mediaWidth : 360.0;

    if (inline) {
      return Semantics(
        label: effectiveLabel,
        liveRegion: liveRegion,
        excludeSemantics: true,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxFallbackWidth),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              spinner,
              if (label != null && label!.isNotEmpty) ...[
                const SizedBox(width: SharedDesignTokens.spacingCompact),
                Flexible(
                  child: Text(
                    label!,
                    style: textTheme.bodySmall?.copyWith(
                      color: semantic.textSecondary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Semantics(
      label: effectiveLabel,
      liveRegion: liveRegion,
      excludeSemantics: true,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            spinner,
            if (label != null && label!.isNotEmpty) ...[
              const SizedBox(height: SharedDesignTokens.spacingCompact),
              Text(
                label!,
                textAlign: TextAlign.center,
                style: textTheme.bodySmall?.copyWith(
                  color: semantic.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFinanceIndicator(BuildContext context) {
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

    final bool hasLabel = label != null && label!.trim().isNotEmpty;
    final bool hasSubtitle = subtitle != null && subtitle!.trim().isNotEmpty;
    final String effectiveSemanticLabel = semanticLabel ??
        [
          if (hasLabel) label!.trim(),
          if (hasSubtitle) subtitle!.trim(),
          if (!hasLabel && !hasSubtitle) 'Loading',
        ].join('. ');

    final Widget spinner = SizedBox(
      width: size,
      height: size,
      child: CircularProgressIndicator(
        strokeWidth: strokeWidth,
        valueColor: AlwaysStoppedAnimation<Color>(semantic.tint),
      ),
    );

    final double? mediaWidth = MediaQuery.maybeSizeOf(context)?.width;
    final double maxFallbackWidth =
        (mediaWidth != null && mediaWidth > 0) ? mediaWidth : 360.0;

    final Widget content;
    switch (_financePresentation!) {
      case DaywellFinanceLoadingPresentation.inline:
        content = ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxFallbackWidth),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              spinner,
              if (hasLabel) ...[
                SizedBox(width: metrics.spacingSm),
                Flexible(
                  child: Text(
                    label!.trim(),
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ).copyWith(inherit: false),
                  ),
                ),
              ],
            ],
          ),
        );
      case DaywellFinanceLoadingPresentation.section:
        final Widget sectionBody = Padding(
          padding: EdgeInsets.symmetric(
            horizontal: metrics.spacingMd,
            vertical: metrics.spacingComfortable,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              spinner,
              if (hasLabel || hasSubtitle) ...[
                SizedBox(width: metrics.spacingCompact),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (hasLabel)
                        Text(
                          label!.trim(),
                          style: DaywellTypography.subhead(
                            color: semantic.labelPrimary,
                          ).copyWith(inherit: false),
                        ),
                      if (hasSubtitle) ...[
                        if (hasLabel) SizedBox(height: metrics.spacingXxs),
                        Text(
                          subtitle!.trim(),
                          style: DaywellTypography.caption1(
                            color: semantic.labelSecondary,
                          ).copyWith(inherit: false),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
        content = _groupedSection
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
                child: sectionBody,
              )
            : Center(child: sectionBody);
      case DaywellFinanceLoadingPresentation.fullContent:
        content = Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360.0),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: metrics.spacingLg,
                vertical: metrics.spacingXl,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  spinner,
                  if (hasLabel) ...[
                    SizedBox(height: metrics.spacingCompact),
                    Text(
                      label!.trim(),
                      textAlign: TextAlign.center,
                      style: DaywellTypography.subhead(
                        color: semantic.labelSecondary,
                      ).copyWith(
                        fontWeight: FontWeight.w500,
                        inherit: false,
                      ),
                    ),
                  ],
                  if (hasSubtitle) ...[
                    SizedBox(height: metrics.spacingXs),
                    Text(
                      subtitle!.trim(),
                      textAlign: TextAlign.center,
                      style: DaywellTypography.footnote(
                        color: semantic.labelTertiary,
                      ).copyWith(inherit: false),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
    }

    final Widget result = Semantics(
      label: effectiveSemanticLabel,
      liveRegion: liveRegion,
      excludeSemantics: true,
      child: content,
    );

    return alreadyScoped ? result : Theme(data: financeTheme, child: result);
  }
}
