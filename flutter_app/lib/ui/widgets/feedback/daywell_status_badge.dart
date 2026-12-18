import 'package:flutter/material.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../constants/daywell_icon_size.dart';
import '../constants/daywell_icons.dart';
import 'daywell_status_tone.dart';

/// Restrained semantic status categories for Stage 3.6 Finance badges matching
/// existing Daywell states without inventing new accounting states.
enum DaywellFinanceStatusKind {
  draft,
  needsReview,
  approved,
  pending,
  completed,
  warning,
  error,
  info,
  neutral,
}

/// Compact semantic status badge displaying both icon and label text for
/// accessible non-color-only status communication.
///
/// Use [DaywellStatusBadge.finance] or [DaywellStatusBadge.financeStatus] for
/// restrained Stage 3.6 Finance badges without altering non-Finance screens.
class DaywellStatusBadge extends StatelessWidget {
  final String label;
  final DaywellStatusTone tone;
  final IconData? icon;
  final bool showIcon;
  final String? semanticLabel;
  final bool compact;
  final bool _useFinanceStyle;
  final DaywellFinanceStatusKind? _financeKind;

  const DaywellStatusBadge({
    super.key,
    required this.label,
    this.tone = DaywellStatusTone.info,
    this.icon,
    this.showIcon = true,
    this.semanticLabel,
    this.compact = false,
  })  : _useFinanceStyle = false,
        _financeKind = null;

  /// Creates a restrained Finance-scoped status badge consuming
  /// [DaywellFinanceTheme] semantic tokens and DPR-aware hairlines.
  const DaywellStatusBadge.finance({
    super.key,
    required this.label,
    this.tone = DaywellStatusTone.info,
    this.icon,
    this.showIcon = true,
    this.semanticLabel,
    this.compact = false,
    bool neutral = false,
  })  : _useFinanceStyle = true,
        _financeKind = neutral ? DaywellFinanceStatusKind.neutral : null;

  /// Creates a restrained Finance-scoped status badge mapped to an existing
  /// Daywell [DaywellFinanceStatusKind] state.
  factory DaywellStatusBadge.financeStatus({
    Key? key,
    required DaywellFinanceStatusKind kind,
    String? label,
    IconData? icon,
    bool showIcon = true,
    bool compact = false,
    String? semanticLabel,
  }) {
    final DaywellStatusTone resolvedTone;
    final String defaultLabel;
    final IconData defaultIcon;
    switch (kind) {
      case DaywellFinanceStatusKind.draft:
        resolvedTone = DaywellStatusTone.info;
        defaultLabel = 'Draft';
        defaultIcon = DaywellIcons.editNote;
      case DaywellFinanceStatusKind.needsReview:
        resolvedTone = DaywellStatusTone.warning;
        defaultLabel = 'Needs review';
        defaultIcon = DaywellIcons.time;
      case DaywellFinanceStatusKind.approved:
        resolvedTone = DaywellStatusTone.success;
        defaultLabel = 'Approved';
        defaultIcon = DaywellIcons.checkCircleOutline;
      case DaywellFinanceStatusKind.pending:
        resolvedTone = DaywellStatusTone.warning;
        defaultLabel = 'Pending';
        defaultIcon = DaywellIcons.time;
      case DaywellFinanceStatusKind.completed:
        resolvedTone = DaywellStatusTone.success;
        defaultLabel = 'Completed';
        defaultIcon = DaywellIcons.checkCircleOutline;
      case DaywellFinanceStatusKind.warning:
        resolvedTone = DaywellStatusTone.warning;
        defaultLabel = 'Warning';
        defaultIcon = DaywellIcons.warning;
      case DaywellFinanceStatusKind.error:
        resolvedTone = DaywellStatusTone.error;
        defaultLabel = 'Error';
        defaultIcon = DaywellIcons.error;
      case DaywellFinanceStatusKind.info:
        resolvedTone = DaywellStatusTone.info;
        defaultLabel = 'Info';
        defaultIcon = DaywellIcons.info;
      case DaywellFinanceStatusKind.neutral:
        resolvedTone = DaywellStatusTone.info;
        defaultLabel = 'Status';
        defaultIcon = DaywellIcons.info;
    }

    return DaywellStatusBadge._financeInternal(
      key: key,
      label: label ?? defaultLabel,
      tone: resolvedTone,
      icon: icon ?? defaultIcon,
      showIcon: showIcon,
      compact: compact,
      semanticLabel: semanticLabel,
      financeKind: kind,
    );
  }

  const DaywellStatusBadge._financeInternal({
    super.key,
    required this.label,
    required this.tone,
    required this.icon,
    required this.showIcon,
    required this.compact,
    required this.semanticLabel,
    required DaywellFinanceStatusKind financeKind,
  })  : _useFinanceStyle = true,
        _financeKind = financeKind;

  @override
  Widget build(BuildContext context) {
    if (_useFinanceStyle) {
      return _buildFinanceBadge(context);
    }
    return _buildStandardBadge(context);
  }

  Widget _buildStandardBadge(BuildContext context) {
    final palette = DaywellStatusTonePalette.resolve(context, tone);
    final effectiveIcon = icon ?? palette.defaultIcon;

    final double? mediaWidth = MediaQuery.maybeSizeOf(context)?.width;
    final double maxFallbackWidth =
        (mediaWidth != null && mediaWidth > 0) ? mediaWidth : 360.0;

    return Semantics(
      label: semanticLabel ?? '${palette.semanticPrefix}: $label',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxFallbackWidth),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingSm,
            vertical: SharedDesignTokens.spacingXs,
          ),
          decoration: BoxDecoration(
            color: palette.background,
            borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
            border: Border.all(color: palette.border, width: 1.0),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showIcon) ...[
                ExcludeSemantics(
                  child: Icon(
                    effectiveIcon,
                    size: DaywellIconSize.xs,
                    color: palette.foreground,
                  ),
                ),
                const SizedBox(width: SharedDesignTokens.spacingXs),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: DaywellTypography.label(color: palette.foreground),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFinanceBadge(BuildContext context) {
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
    final bool isNeutralSurface =
        _financeKind == DaywellFinanceStatusKind.neutral ||
            _financeKind == DaywellFinanceStatusKind.draft;

    final Color background =
        isNeutralSurface ? semantic.fillTertiary : palette.background;
    final Color foreground =
        isNeutralSurface ? semantic.labelSecondary : palette.foreground;
    final Color borderColor =
        isNeutralSurface ? semantic.separator : palette.border;

    final IconData effectiveIcon = icon ?? palette.defaultIcon;
    final String semanticPrefix = switch (_financeKind) {
      DaywellFinanceStatusKind.draft => 'Draft',
      DaywellFinanceStatusKind.needsReview => 'Needs review',
      DaywellFinanceStatusKind.approved => 'Approved',
      DaywellFinanceStatusKind.pending => 'Pending',
      DaywellFinanceStatusKind.completed => 'Completed',
      DaywellFinanceStatusKind.neutral => 'Status',
      _ => palette.semanticPrefix,
    };

    final double? mediaWidth = MediaQuery.maybeSizeOf(context)?.width;
    final double maxFallbackWidth =
        (mediaWidth != null && mediaWidth > 0) ? mediaWidth : 360.0;

    final TextStyle labelStyle = (compact
            ? DaywellTypography.caption2(color: foreground)
            : DaywellTypography.caption1(color: foreground))
        .copyWith(fontWeight: FontWeight.w600, inherit: false);

    return Semantics(
      label: semanticLabel ?? '$semanticPrefix: $label',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxFallbackWidth),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: metrics.spacingSm,
            vertical: compact ? metrics.spacingXxs : metrics.spacingXs,
          ),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(metrics.smallRadius),
            border: Border.all(color: borderColor, width: hairline),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showIcon) ...[
                ExcludeSemantics(
                  child: Icon(
                    effectiveIcon,
                    size: DaywellIconSize.xs,
                    color: foreground,
                  ),
                ),
                SizedBox(width: metrics.spacingXs),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: labelStyle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
