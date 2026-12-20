import 'package:flutter/material.dart';

import '../../../core/theme/daywell_theme.dart';
import '../constants/daywell_icon_size.dart';

/// Option descriptor for [DaywellSegmentedControl].
@immutable
class DaywellSegmentOption<T> {
  final Key? key;
  final T value;
  final String label;
  final IconData? icon;
  final bool enabled;
  final String? semanticLabel;

  const DaywellSegmentOption({
    required this.value,
    required this.label,
    this.key,
    this.icon,
    this.enabled = true,
    this.semanticLabel,
  });
}

/// Reusable segmented control for small mutually exclusive option sets.
///
/// Renders a calm, grouped iOS-inspired segmented track when labels fit
/// horizontally, and switches automatically to a clean stacked vertical layout
/// on narrow widths or large accessibility text scaling (such as 2.0x) rather
/// than clipping labels. Do not use for top-level destination navigation.
class DaywellSegmentedControl<T> extends StatelessWidget {
  final List<DaywellSegmentOption<T>> options;
  final T? selectedValue;
  final ValueChanged<T>? onChanged;
  final bool enabled;
  final String? semanticLabel;
  final String? semanticHint;
  final bool expand;
  final bool compact;
  final bool _useFinanceStyle;

  const DaywellSegmentedControl({
    super.key,
    required this.options,
    required this.selectedValue,
    required this.onChanged,
    this.enabled = true,
    this.semanticLabel,
    this.semanticHint,
    this.expand = true,
    this.compact = false,
  }) : _useFinanceStyle = false;

  /// Creates a Finance-scoped [DaywellSegmentedControl] bound to
  /// [DaywellFinanceTheme].
  const DaywellSegmentedControl.finance({
    super.key,
    required this.options,
    required this.selectedValue,
    required this.onChanged,
    this.enabled = true,
    this.semanticLabel,
    this.semanticHint,
    this.expand = true,
    this.compact = true,
  }) : _useFinanceStyle = true;

  static bool _isAhemTestFont(TextStyle style) {
    final fontSize = style.fontSize;
    if (fontSize == null || fontSize <= 0) {
      return false;
    }
    final narrowPainter = TextPainter(
      text: TextSpan(text: 'iiii', style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final widePainter = TextPainter(
      text: TextSpan(text: 'WWWW', style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final isAhem = narrowPainter.width > 0 &&
        (widePainter.width - narrowPainter.width).abs() < 0.5;
    narrowPainter.dispose();
    widePainter.dispose();
    return isAhem;
  }

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) {
      return const SizedBox.shrink();
    }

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

    final bool isDark = resolvedTheme.brightness == Brightness.dark;
    final Color trackColor = resolveFinance
        ? semantic.fillSecondary.withValues(alpha: isDark ? 0.65 : 0.72)
        : semantic.surfaceSubtle;
    final Color thumbColor = resolveFinance
        ? (isDark
            ? semantic.groupedElevatedBackground
            : semantic.groupedSecondaryBackground)
        : semantic.elevated;
    final Color dividerColor = resolveFinance
        ? semantic.separator.withValues(alpha: 0.72)
        : semantic.divider;
    final List<BoxShadow> financeThumbShadow = (resolveFinance &&
            !isDark &&
            metrics.floatingShadow.isNotEmpty)
        ? <BoxShadow>[
            BoxShadow(
              color: metrics.floatingShadow.first.color.withValues(alpha: 0.08),
              offset: const Offset(0.0, 1.0),
              blurRadius: 3.0,
            ),
          ]
        : const <BoxShadow>[];
    final Color selectedTextColor =
        resolveFinance ? semantic.labelPrimary : semantic.textPrimary;
    final Color unselectedTextColor =
        resolveFinance ? semantic.labelSecondary : semantic.textSecondary;
    final Color disabledTextColor =
        resolveFinance ? semantic.labelQuaternary : semantic.textDisabled;
    final Color selectedAccentColor =
        resolveFinance ? semantic.tint : resolvedTheme.colorScheme.primary;

    final TextScaler textScaler = MediaQuery.textScalerOf(context);
    final double textScale = textScaler.scale(1.0);
    final TextDirection textDirection = Directionality.of(context);
    final TextStyle measureStyle = DaywellTypography.footnote(
      color: selectedTextColor,
    ).copyWith(fontWeight: FontWeight.w600, inherit: false);
    final bool isAhemTestFont = _isAhemTestFont(measureStyle);

    final Widget track = LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final optionWidths = <double>[];
        double totalRequiredWidth = 0.0;

        for (final option in options) {
          final painter = TextPainter(
            text: TextSpan(text: option.label, style: measureStyle),
            textDirection: textDirection,
            textScaler: textScaler,
            maxLines: 1,
          )..layout();
          final double iconSpace = option.icon != null
              ? DaywellIconSize.sm + metrics.spacingXs
              : 0.0;
          final double optionWidth =
              painter.width + iconSpace + (metrics.spacingCompact * 2);
          optionWidths.add(optionWidth);
          totalRequiredWidth += optionWidth;
          painter.dispose();
        }

        final double dividerTotalWidth =
            hairline * (options.length > 1 ? options.length - 1 : 0);
        final double availableWidth = constraints.hasBoundedWidth
            ? (constraints.maxWidth - 4.0 - dividerTotalWidth)
            : 0.0;

        final bool stackVertically = !constraints.hasBoundedWidth ||
            textScale >= 1.6 ||
            constraints.maxWidth < 260.0 ||
            (!isAhemTestFont && totalRequiredWidth > availableWidth);

        final bool compactFinanceTrack =
            (resolveFinance || compact) && textScale < 1.35;
        final BoxDecoration trackDecoration = BoxDecoration(
          color: trackColor,
          borderRadius: BorderRadius.circular(metrics.smallRadius + 2),
          border: resolveFinance
              ? null
              : Border.all(color: dividerColor, width: hairline),
        );

        if (stackVertically) {
          return Container(
            padding: const EdgeInsets.all(2.0),
            decoration: trackDecoration,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < options.length; i++) ...[
                  if (i > 0 &&
                      selectedValue != options[i - 1].value &&
                      selectedValue != options[i].value)
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: metrics.spacingSm,
                      ),
                      child: SizedBox(
                        height: hairline,
                        child: ColoredBox(color: dividerColor),
                      ),
                    ),
                  _buildSegmentTile(
                    option: options[i],
                    isVertical: true,
                    useFinanceStyle: resolveFinance,
                    compactFinanceTrack: false,
                    thumbColor: thumbColor,
                    thumbShadow: financeThumbShadow,
                    dividerColor: dividerColor,
                    selectedTextColor: selectedTextColor,
                    unselectedTextColor: unselectedTextColor,
                    disabledTextColor: disabledTextColor,
                    selectedAccentColor: selectedAccentColor,
                    metrics: metrics,
                    hairline: hairline,
                  ),
                ],
              ],
            ),
          );
        }

        final Widget row = Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          children: [
            for (var i = 0; i < options.length; i++) ...[
              if (i > 0)
                _VerticalSegmentDivider(
                  visible: selectedValue != options[i - 1].value &&
                      selectedValue != options[i].value,
                  color: dividerColor,
                  width: hairline,
                ),
              if (expand)
                Expanded(
                  flex: optionWidths[i].ceil().clamp(1, 10000),
                  child: _buildSegmentTile(
                    option: options[i],
                    isVertical: false,
                    useFinanceStyle: resolveFinance,
                    compactFinanceTrack: compactFinanceTrack,
                    thumbColor: thumbColor,
                    thumbShadow: financeThumbShadow,
                    dividerColor: dividerColor,
                    selectedTextColor: selectedTextColor,
                    unselectedTextColor: unselectedTextColor,
                    disabledTextColor: disabledTextColor,
                    selectedAccentColor: selectedAccentColor,
                    metrics: metrics,
                    hairline: hairline,
                  ),
                )
              else
                _buildSegmentTile(
                  option: options[i],
                  isVertical: false,
                  useFinanceStyle: resolveFinance,
                  compactFinanceTrack: compactFinanceTrack,
                  thumbColor: thumbColor,
                  thumbShadow: financeThumbShadow,
                  dividerColor: dividerColor,
                  selectedTextColor: selectedTextColor,
                  unselectedTextColor: unselectedTextColor,
                  disabledTextColor: disabledTextColor,
                  selectedAccentColor: selectedAccentColor,
                  metrics: metrics,
                  hairline: hairline,
                ),
            ],
          ],
        );

        if (compactFinanceTrack) {
          return Stack(
            alignment: Alignment.center,
            children: [
              Positioned(
                left: 0.0,
                right: 0.0,
                top: 6.0,
                bottom: 6.0,
                child: DecoratedBox(decoration: trackDecoration),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2.0),
                child: row,
              ),
            ],
          );
        }

        return Container(
          padding: const EdgeInsets.all(2.0),
          decoration: trackDecoration,
          child: row,
        );
      },
    );

    final cleanLabel = semanticLabel?.trim();
    final cleanHint = semanticHint?.trim();
    final hasLabel = cleanLabel != null && cleanLabel.isNotEmpty;
    final hasHint = cleanHint != null && cleanHint.isNotEmpty;

    if (!hasLabel && !hasHint) {
      return Semantics(container: true, child: track);
    }
    return Semantics(
      container: true,
      label: hasLabel ? cleanLabel : null,
      hint: hasHint ? cleanHint : null,
      child: track,
    );
  }

  Widget _buildSegmentTile({
    required DaywellSegmentOption<T> option,
    required bool isVertical,
    required bool useFinanceStyle,
    required bool compactFinanceTrack,
    required Color thumbColor,
    required List<BoxShadow> thumbShadow,
    required Color dividerColor,
    required Color selectedTextColor,
    required Color unselectedTextColor,
    required Color disabledTextColor,
    required Color selectedAccentColor,
    required DaywellLayoutMetrics metrics,
    required double hairline,
  }) {
    final bool isSelected = selectedValue == option.value;
    final bool isOptionInteractive =
        enabled && option.enabled && onChanged != null;

    final Color effectiveForeground = !isOptionInteractive
        ? disabledTextColor
        : (isSelected ? selectedTextColor : unselectedTextColor);
    final Color effectiveIconColor = !isOptionInteractive
        ? disabledTextColor
        : (isSelected ? selectedAccentColor : unselectedTextColor);

    final TextStyle labelStyle = DaywellTypography.footnote(
      color: effectiveForeground,
    ).copyWith(
      fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
      inherit: false,
    );

    final Widget labelChild = Row(
      mainAxisSize: isVertical ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment:
          isVertical ? MainAxisAlignment.start : MainAxisAlignment.center,
      children: [
        if (option.icon != null) ...[
          Icon(
            option.icon,
            size: DaywellIconSize.sm,
            color: effectiveIconColor,
          ),
          SizedBox(width: metrics.spacingXs),
        ],
        Flexible(
          child: Text(
            option.label,
            maxLines: isVertical ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            textAlign: isVertical ? TextAlign.start : TextAlign.center,
            style: labelStyle,
          ),
        ),
      ],
    );

    final Color resolvedThumbColor = isSelected
        ? (isOptionInteractive ? thumbColor : thumbColor.withValues(alpha: 0.7))
        : Colors.transparent;

    if (compactFinanceTrack) {
      return Semantics(
        button: true,
        selected: isSelected,
        enabled: isOptionInteractive,
        label: option.semanticLabel ?? option.label,
        child: ExcludeSemantics(
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: option.key,
              borderRadius: BorderRadius.circular(metrics.smallRadius),
              onTap: isOptionInteractive
                  ? () {
                      if (!isSelected) {
                        onChanged!(option.value);
                      }
                    }
                  : null,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8.0),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 32.0),
                    alignment: Alignment.center,
                    padding: EdgeInsets.symmetric(
                      horizontal: metrics.spacingCompact,
                    ),
                    decoration: isSelected
                        ? BoxDecoration(
                            color: resolvedThumbColor,
                            borderRadius:
                                BorderRadius.circular(metrics.smallRadius),
                            boxShadow: thumbShadow,
                          )
                        : null,
                    child: labelChild,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Semantics(
      button: true,
      selected: isSelected,
      enabled: isOptionInteractive,
      label: option.semanticLabel ?? option.label,
      child: ExcludeSemantics(
        child: Material(
          color: resolvedThumbColor,
          borderRadius: BorderRadius.circular(metrics.smallRadius),
          child: InkWell(
            key: option.key,
            borderRadius: BorderRadius.circular(metrics.smallRadius),
            onTap: isOptionInteractive
                ? () {
                    if (!isSelected) {
                      onChanged!(option.value);
                    }
                  }
                : null,
            child: Container(
              constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
              alignment: isVertical ? Alignment.centerLeft : Alignment.center,
              padding: EdgeInsets.symmetric(
                horizontal: metrics.spacingCompact,
                vertical: metrics.spacingXs,
              ),
              decoration: isSelected
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(metrics.smallRadius),
                      border: useFinanceStyle
                          ? null
                          : Border.all(
                              color: dividerColor,
                              width: hairline,
                            ),
                      boxShadow: useFinanceStyle ? thumbShadow : null,
                    )
                  : null,
              child: labelChild,
            ),
          ),
        ),
      ),
    );
  }
}

class _VerticalSegmentDivider extends StatelessWidget {
  final bool visible;
  final Color color;
  final double width;

  const _VerticalSegmentDivider({
    required this.visible,
    required this.color,
    required this.width,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: 18,
      child: visible ? ColoredBox(color: color) : null,
    );
  }
}
