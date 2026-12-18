import 'package:flutter/material.dart';

import '../../../core/theme/daywell_theme.dart';
import '../constants/daywell_icon_size.dart';
import '../constants/daywell_icons.dart';

/// Reusable bounded integer stepper control for Finance numeric adjustments.
///
/// Preserves the caller's [value] as the sole source of truth without mutating
/// hidden internal state. Clamps emitted values strictly within `[min, max]`,
/// disables decrement at `value <= min`, and disables increment at
/// `value >= max`. When given an invalid configuration (`min > max` or
/// `step <= 0`), renders safely without throwing and disables both actions.
class DaywellStepper extends StatelessWidget {
  final int value;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int>? onChanged;
  final String? label;
  final String? supportingText;
  final String Function(int value)? valueFormatter;
  final bool enabled;
  final String? semanticLabel;
  final String? semanticHint;
  final String decrementTooltip;
  final String incrementTooltip;
  final bool _useFinanceStyle;

  const DaywellStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 100,
    this.step = 1,
    this.label,
    this.supportingText,
    this.valueFormatter,
    this.enabled = true,
    this.semanticLabel,
    this.semanticHint,
    this.decrementTooltip = 'Decrease',
    this.incrementTooltip = 'Increase',
  }) : _useFinanceStyle = false;

  /// Creates a Finance-scoped [DaywellStepper] bound to [DaywellFinanceTheme].
  const DaywellStepper.finance({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 100,
    this.step = 1,
    this.label,
    this.supportingText,
    this.valueFormatter,
    this.enabled = true,
    this.semanticLabel,
    this.semanticHint,
    this.decrementTooltip = 'Decrease',
    this.incrementTooltip = 'Increase',
  }) : _useFinanceStyle = true;

  bool get _hasValidConfig => min <= max && step > 0;

  bool get _canDecrement =>
      _hasValidConfig && enabled && onChanged != null && value > min;

  bool get _canIncrement =>
      _hasValidConfig && enabled && onChanged != null && value < max;

  void _handleDecrement() {
    if (!_canDecrement) return;
    final int nextValue = (value - step).clamp(min, max);
    if (nextValue != value) {
      onChanged!(nextValue);
    }
  }

  void _handleIncrement() {
    if (!_canIncrement) return;
    final int nextValue = (value + step).clamp(min, max);
    if (nextValue != value) {
      onChanged!(nextValue);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool resolveFinance =
        _useFinanceStyle || DaywellFinanceTheme.isActive(context);
    final ThemeData resolvedTheme = resolveFinance
        ? (DaywellFinanceTheme.isActive(context)
            ? Theme.of(context)
            : DaywellFinanceTheme.fromContext(context))
        : Theme.of(context);
    final semantic = resolvedTheme.extension<DaywellSemanticColors>() ??
        context.daywellColors;
    final metrics = resolvedTheme.extension<DaywellLayoutMetrics>() ??
        context.daywellMetrics;
    final hairline = metrics.hairlineThickness(context);

    final Color surfaceColor =
        resolveFinance ? semantic.fillTertiary : semantic.surfaceSubtle;
    final Color borderColor =
        resolveFinance ? semantic.separator : semantic.border;
    final Color primaryTextColor = enabled
        ? (resolveFinance ? semantic.labelPrimary : semantic.textPrimary)
        : (resolveFinance ? semantic.labelQuaternary : semantic.textDisabled);
    final Color secondaryTextColor = enabled
        ? (resolveFinance ? semantic.labelSecondary : semantic.textSecondary)
        : (resolveFinance ? semantic.labelQuaternary : semantic.textDisabled);
    final Color activeActionColor =
        resolveFinance ? semantic.tint : resolvedTheme.colorScheme.primary;
    final Color disabledActionColor =
        resolveFinance ? semantic.labelQuaternary : semantic.textDisabled;

    final String formattedValue = valueFormatter?.call(value) ?? '$value';
    final bool hasLabel = label != null && label!.trim().isNotEmpty;
    final bool hasSupporting =
        supportingText != null && supportingText!.trim().isNotEmpty;
    final String effectiveSemanticLabel =
        (semanticLabel != null && semanticLabel!.trim().isNotEmpty)
            ? semanticLabel!.trim()
            : (hasLabel ? label!.trim() : 'Value stepper');
    final String? trimmedHint =
        (semanticHint != null && semanticHint!.trim().isNotEmpty)
            ? semanticHint!.trim()
            : null;

    final Widget stepperPill = Material(
      color: surfaceColor,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(metrics.smallRadius),
        side: BorderSide(color: borderColor, width: hairline),
      ),
      child: IntrinsicHeight(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _StepperActionButton(
              icon: DaywellIcons.remove,
              tooltip: decrementTooltip,
              semanticLabel: hasLabel
                  ? '$decrementTooltip ${label!.trim()}'
                  : decrementTooltip,
              enabled: _canDecrement,
              minTargetSize: metrics.minTouchTarget,
              foregroundColor:
                  _canDecrement ? activeActionColor : disabledActionColor,
              onTap: _handleDecrement,
            ),
            SizedBox(width: hairline, child: ColoredBox(color: borderColor)),
            Semantics(
              label: effectiveSemanticLabel,
              value: formattedValue,
              hint: trimmedHint,
              child: ExcludeSemantics(
                child: Container(
                  constraints: BoxConstraints(
                    minWidth: metrics.minTouchTarget,
                    minHeight: metrics.minTouchTarget,
                  ),
                  alignment: Alignment.center,
                  padding: EdgeInsets.symmetric(
                    horizontal: metrics.spacingCompact,
                  ),
                  child: Text(
                    formattedValue,
                    style: DaywellTypography.withTabularFigures(
                      DaywellTypography.subhead(color: primaryTextColor),
                    ).copyWith(fontWeight: FontWeight.w600, inherit: false),
                  ),
                ),
              ),
            ),
            SizedBox(width: hairline, child: ColoredBox(color: borderColor)),
            _StepperActionButton(
              icon: DaywellIcons.add,
              tooltip: incrementTooltip,
              semanticLabel: hasLabel
                  ? '$incrementTooltip ${label!.trim()}'
                  : incrementTooltip,
              enabled: _canIncrement,
              minTargetSize: metrics.minTouchTarget,
              foregroundColor:
                  _canIncrement ? activeActionColor : disabledActionColor,
              onTap: _handleIncrement,
            ),
          ],
        ),
      ),
    );

    if (!hasLabel && !hasSupporting) {
      return Semantics(container: true, child: stepperPill);
    }

    final Widget labelColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasLabel)
          Text(
            label!,
            style: DaywellTypography.semanticBody(
              color: primaryTextColor,
            ).copyWith(inherit: false),
          ),
        if (hasSupporting) ...[
          if (hasLabel) SizedBox(height: metrics.spacingXxs),
          Text(
            supportingText!,
            style: DaywellTypography.footnote(
              color: secondaryTextColor,
            ).copyWith(inherit: false),
          ),
        ],
      ],
    );

    final Widget accessibleLabelColumn = hasLabel
        ? ExcludeSemantics(child: labelColumn)
        : labelColumn;

    return Semantics(
      container: true,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double textScale = MediaQuery.textScalerOf(context).scale(1.0);
          final bool stackVertically = !constraints.hasBoundedWidth ||
              constraints.maxWidth < 280.0 ||
              textScale >= 1.6;
          if (stackVertically) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                accessibleLabelColumn,
                SizedBox(height: metrics.spacingXs),
                stepperPill,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: accessibleLabelColumn),
              SizedBox(width: metrics.spacingCompact),
              stepperPill,
            ],
          );
        },
      ),
    );
  }
}

class _StepperActionButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final String semanticLabel;
  final bool enabled;
  final double minTargetSize;
  final Color foregroundColor;
  final VoidCallback onTap;

  const _StepperActionButton({
    required this.icon,
    required this.tooltip,
    required this.semanticLabel,
    required this.enabled,
    required this.minTargetSize,
    required this.foregroundColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: minTargetSize,
              minHeight: minTargetSize,
            ),
            child: Center(
              child: ExcludeSemantics(
                child: Icon(
                  icon,
                  size: DaywellIconSize.compact,
                  color: foregroundColor,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
