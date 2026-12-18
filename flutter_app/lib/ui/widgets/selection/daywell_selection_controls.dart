import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../constants/daywell_icon_size.dart';

/// Labeled switch tile with accessible full-row touch interaction.
///
/// Preserves existing Material [SwitchListTile] rendering via the default
/// constructor and provides a Finance-scoped grouped row via
/// [DaywellSwitchTile.finance].
class DaywellSwitchTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? leading;
  final IconData? leadingIcon;
  final bool enabled;
  final String? semanticLabel;
  final String? semanticHint;
  final EdgeInsetsGeometry? contentPadding;
  final bool _useFinanceStyle;

  const DaywellSwitchTile({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.leading,
    this.leadingIcon,
    this.enabled = true,
    this.semanticLabel,
    this.semanticHint,
    this.contentPadding,
  }) : _useFinanceStyle = false;

  /// Creates a Finance-scoped switch row consuming [DaywellFinanceTheme].
  const DaywellSwitchTile.finance({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.leading,
    this.leadingIcon,
    this.enabled = true,
    this.semanticLabel,
    this.semanticHint,
    this.contentPadding,
  }) : _useFinanceStyle = true;

  @override
  Widget build(BuildContext context) {
    if (_useFinanceStyle) {
      return _buildFinanceSwitch(context);
    }
    return _buildStandardSwitch(context);
  }

  Widget _buildFinanceSwitch(BuildContext context) {
    final financeTheme = DaywellFinanceTheme.isActive(context)
        ? Theme.of(context)
        : DaywellFinanceTheme.fromContext(context);
    final colorScheme = financeTheme.colorScheme;
    final semantic = financeTheme.extension<DaywellSemanticColors>() ??
        context.daywellColors;
    final metrics = financeTheme.extension<DaywellLayoutMetrics>() ??
        context.daywellMetrics;
    final hairline = metrics.hairlineThickness(context);
    final isInteractive = enabled && onChanged != null;

    final cleanLabel = semanticLabel?.trim();
    final cleanHint = semanticHint?.trim();
    final hasCustomLabel = cleanLabel != null && cleanLabel.isNotEmpty;
    final hasCustomHint = cleanHint != null && cleanHint.isNotEmpty;
    final hasSubtitle = subtitle != null && subtitle!.isNotEmpty;

    final Widget? resolvedLeading = leading ??
        (leadingIcon != null
            ? Icon(
                leadingIcon,
                size: DaywellIconSize.md,
                color: isInteractive ? semantic.tint : semantic.labelQuaternary,
              )
            : null);

    final Widget titleWidget = Text(
      title,
      style: DaywellTypography.semanticBody(
        color: isInteractive ? semantic.labelPrimary : semantic.labelQuaternary,
      ).copyWith(inherit: false),
    );
    final Widget? subtitleWidget = hasSubtitle
        ? Text(
            subtitle!,
            style: DaywellTypography.footnote(
              color: isInteractive
                  ? semantic.labelSecondary
                  : semantic.labelQuaternary,
            ).copyWith(inherit: false),
          )
        : null;

    final Widget textColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        titleWidget,
        if (subtitleWidget != null) ...[
          SizedBox(height: metrics.spacingXxs),
          subtitleWidget,
        ],
      ],
    );

    final Widget switchControl = Switch(
      value: value,
      onChanged: isInteractive ? onChanged : null,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return semantic.labelQuaternary;
        }
        if (states.contains(WidgetState.selected)) {
          return colorScheme.onPrimary;
        }
        return semantic.groupedSecondaryBackground;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return semantic.fillTertiary;
        }
        if (states.contains(WidgetState.selected)) {
          return semantic.tint;
        }
        return semantic.fillPrimary;
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return Colors.transparent;
        }
        return semantic.opaqueSeparator;
      }),
      trackOutlineWidth: WidgetStatePropertyAll<double>(hairline),
    );

    final Widget rowContent = Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: isInteractive ? () => onChanged!(!value) : null,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
          child: Padding(
            padding: contentPadding ??
                EdgeInsets.symmetric(
                  horizontal: metrics.spacingMd,
                  vertical: metrics.spacingSm,
                ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (resolvedLeading != null) ...[
                  resolvedLeading,
                  SizedBox(width: metrics.spacingCompact),
                ],
                Expanded(
                  child: hasCustomLabel
                      ? ExcludeSemantics(child: textColumn)
                      : textColumn,
                ),
                SizedBox(width: metrics.spacingSm),
                switchControl,
              ],
            ),
          ),
        ),
      ),
    );

    final Widget semanticContent = (hasCustomLabel || hasCustomHint)
        ? Semantics(
            label: hasCustomLabel ? cleanLabel : null,
            hint: hasCustomHint ? cleanHint : null,
            child: rowContent,
          )
        : rowContent;

    return MergeSemantics(child: semanticContent);
  }

  Widget _buildStandardSwitch(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final semantic = context.daywellColors;
    final textTheme = theme.textTheme;
    final isInteractive = enabled && onChanged != null;
    final Widget? resolvedLeading = leading ??
        (leadingIcon != null
            ? Icon(
                leadingIcon,
                size: DaywellIconSize.md,
                color: isInteractive
                    ? semantic.textSecondary
                    : semantic.textDisabled,
              )
            : null);

    final Widget titleWidget = Text(
      title,
      style: textTheme.bodyMedium?.copyWith(
        color: isInteractive ? semantic.textPrimary : semantic.textDisabled,
        fontWeight: FontWeight.w500,
      ),
    );

    return SwitchListTile(
      value: value,
      onChanged: isInteractive ? onChanged : null,
      secondary: resolvedLeading,
      activeColor: colorScheme.onPrimary,
      activeTrackColor: colorScheme.primary,
      inactiveThumbColor: semantic.textSecondary,
      inactiveTrackColor: semantic.surfaceSubtle,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusMd),
      ),
      contentPadding: contentPadding ??
          const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingCompact,
            vertical: SharedDesignTokens.spacingXs,
          ),
      title: semanticLabel != null
          ? Semantics(
              label: semanticLabel,
              hint: semanticHint,
              excludeSemantics: true,
              child: titleWidget,
            )
          : titleWidget,
      subtitle: subtitle != null && subtitle!.isNotEmpty
          ? Text(
              subtitle!,
              style: textTheme.bodySmall?.copyWith(
                color: isInteractive
                    ? semantic.textSecondary
                    : semantic.textDisabled,
              ),
            )
          : null,
    );
  }
}

/// Labeled checkbox tile with accessible full-row touch interaction.
///
/// Preserves existing Material [CheckboxListTile] rendering via the default
/// constructor and provides a Finance-scoped grouped row via
/// [DaywellCheckboxTile.finance].
class DaywellCheckboxTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool? value;
  final bool tristate;
  final ValueChanged<bool?>? onChanged;
  final Widget? secondary;
  final IconData? leadingIcon;
  final ListTileControlAffinity controlAffinity;
  final bool enabled;
  final String? semanticLabel;
  final String? semanticHint;
  final EdgeInsetsGeometry? contentPadding;
  final bool _useFinanceStyle;

  const DaywellCheckboxTile({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.tristate = false,
    this.secondary,
    this.leadingIcon,
    this.controlAffinity = ListTileControlAffinity.leading,
    this.enabled = true,
    this.semanticLabel,
    this.semanticHint,
    this.contentPadding,
  }) : _useFinanceStyle = false;

  /// Creates a Finance-scoped checkbox row consuming [DaywellFinanceTheme].
  const DaywellCheckboxTile.finance({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.tristate = false,
    this.secondary,
    this.leadingIcon,
    this.controlAffinity = ListTileControlAffinity.leading,
    this.enabled = true,
    this.semanticLabel,
    this.semanticHint,
    this.contentPadding,
  }) : _useFinanceStyle = true;

  bool? _nextValue() {
    if (!tristate) {
      return !(value ?? false);
    }
    if (value == false) return true;
    if (value == true) return null;
    return false;
  }

  @override
  Widget build(BuildContext context) {
    if (_useFinanceStyle) {
      return _buildFinanceCheckbox(context);
    }
    return _buildStandardCheckbox(context);
  }

  Widget _buildFinanceCheckbox(BuildContext context) {
    final financeTheme = DaywellFinanceTheme.isActive(context)
        ? Theme.of(context)
        : DaywellFinanceTheme.fromContext(context);
    final colorScheme = financeTheme.colorScheme;
    final semantic = financeTheme.extension<DaywellSemanticColors>() ??
        context.daywellColors;
    final metrics = financeTheme.extension<DaywellLayoutMetrics>() ??
        context.daywellMetrics;
    final isInteractive = enabled && onChanged != null;

    final cleanLabel = semanticLabel?.trim();
    final cleanHint = semanticHint?.trim();
    final hasCustomLabel = cleanLabel != null && cleanLabel.isNotEmpty;
    final hasCustomHint = cleanHint != null && cleanHint.isNotEmpty;
    final hasSubtitle = subtitle != null && subtitle!.isNotEmpty;

    final Widget? resolvedAccessory = secondary ??
        (leadingIcon != null
            ? Icon(
                leadingIcon,
                size: DaywellIconSize.md,
                color: isInteractive
                    ? semantic.labelSecondary
                    : semantic.labelQuaternary,
              )
            : null);

    final Widget titleWidget = Text(
      title,
      style: DaywellTypography.semanticBody(
        color: isInteractive ? semantic.labelPrimary : semantic.labelQuaternary,
      ).copyWith(inherit: false),
    );
    final Widget? subtitleWidget = hasSubtitle
        ? Text(
            subtitle!,
            style: DaywellTypography.footnote(
              color: isInteractive
                  ? semantic.labelSecondary
                  : semantic.labelQuaternary,
            ).copyWith(inherit: false),
          )
        : null;

    final Widget textColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        titleWidget,
        if (subtitleWidget != null) ...[
          SizedBox(height: metrics.spacingXxs),
          subtitleWidget,
        ],
      ],
    );

    final bool isCheckedOrMixed = value == true || (tristate && value == null);
    final Widget checkbox = Checkbox(
      value: value,
      tristate: tristate,
      onChanged: isInteractive ? onChanged : null,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      checkColor:
          isInteractive ? colorScheme.onPrimary : semantic.labelQuaternary,
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return isCheckedOrMixed ? semantic.fillPrimary : Colors.transparent;
        }
        if (states.contains(WidgetState.selected)) {
          return semantic.tint;
        }
        return Colors.transparent;
      }),
      side: BorderSide(
        color: isInteractive
            ? (isCheckedOrMixed ? semantic.tint : semantic.labelTertiary)
            : semantic.labelQuaternary,
        width: 1.5,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(metrics.smallRadius / 2),
      ),
    );

    final bool controlLeading =
        controlAffinity == ListTileControlAffinity.leading ||
            controlAffinity == ListTileControlAffinity.platform;

    final Widget rowContent = Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: isInteractive ? () => onChanged!(_nextValue()) : null,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
          child: Padding(
            padding: contentPadding ??
                EdgeInsets.symmetric(
                  horizontal: metrics.spacingMd,
                  vertical: metrics.spacingSm,
                ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (controlLeading) ...[
                  checkbox,
                  SizedBox(width: metrics.spacingSm),
                ] else if (resolvedAccessory != null) ...[
                  resolvedAccessory,
                  SizedBox(width: metrics.spacingCompact),
                ],
                Expanded(
                  child: hasCustomLabel
                      ? ExcludeSemantics(child: textColumn)
                      : textColumn,
                ),
                if (controlLeading && resolvedAccessory != null) ...[
                  SizedBox(width: metrics.spacingCompact),
                  resolvedAccessory,
                ] else if (!controlLeading) ...[
                  SizedBox(width: metrics.spacingSm),
                  checkbox,
                ],
              ],
            ),
          ),
        ),
      ),
    );

    final Widget semanticContent = (hasCustomLabel || hasCustomHint)
        ? Semantics(
            label: hasCustomLabel ? cleanLabel : null,
            hint: hasCustomHint ? cleanHint : null,
            child: rowContent,
          )
        : rowContent;

    return MergeSemantics(child: semanticContent);
  }

  Widget _buildStandardCheckbox(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final semantic = context.daywellColors;
    final textTheme = theme.textTheme;
    final isInteractive = enabled && onChanged != null;

    final Widget titleWidget = Text(
      title,
      style: textTheme.bodyMedium?.copyWith(
        color: isInteractive ? semantic.textPrimary : semantic.textDisabled,
        fontWeight: FontWeight.w500,
      ),
    );

    return CheckboxListTile(
      value: value,
      tristate: tristate,
      onChanged: isInteractive ? onChanged : null,
      secondary: secondary,
      controlAffinity: controlAffinity,
      activeColor: colorScheme.primary,
      checkColor: colorScheme.onPrimary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusMd),
      ),
      contentPadding: contentPadding ??
          const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingCompact,
            vertical: SharedDesignTokens.spacingXs,
          ),
      title: semanticLabel != null
          ? Semantics(
              label: semanticLabel,
              hint: semanticHint,
              excludeSemantics: true,
              child: titleWidget,
            )
          : titleWidget,
      subtitle: subtitle != null && subtitle!.isNotEmpty
          ? Text(
              subtitle!,
              style: textTheme.bodySmall?.copyWith(
                color: isInteractive
                    ? semantic.textSecondary
                    : semantic.textDisabled,
              ),
            )
          : null,
    );
  }
}

/// Labeled radio tile with accessible full-row touch interaction.
///
/// Preserves existing Material [RadioListTile] rendering via the default
/// constructor and provides a Finance-scoped grouped row via
/// [DaywellRadioTile.finance].
class DaywellRadioTile<T> extends StatelessWidget {
  final String title;
  final String? subtitle;
  final T value;
  final T? groupValue;
  final ValueChanged<T?>? onChanged;
  final Widget? secondary;
  final IconData? leadingIcon;
  final ListTileControlAffinity controlAffinity;
  final bool enabled;
  final String? semanticLabel;
  final String? semanticHint;
  final EdgeInsetsGeometry? contentPadding;
  final bool _useFinanceStyle;

  const DaywellRadioTile({
    super.key,
    required this.title,
    required this.value,
    required this.groupValue,
    required this.onChanged,
    this.subtitle,
    this.secondary,
    this.leadingIcon,
    this.controlAffinity = ListTileControlAffinity.leading,
    this.enabled = true,
    this.semanticLabel,
    this.semanticHint,
    this.contentPadding,
  }) : _useFinanceStyle = false;

  /// Creates a Finance-scoped radio row consuming [DaywellFinanceTheme].
  const DaywellRadioTile.finance({
    super.key,
    required this.title,
    required this.value,
    required this.groupValue,
    required this.onChanged,
    this.subtitle,
    this.secondary,
    this.leadingIcon,
    this.controlAffinity = ListTileControlAffinity.leading,
    this.enabled = true,
    this.semanticLabel,
    this.semanticHint,
    this.contentPadding,
  }) : _useFinanceStyle = true;

  @override
  Widget build(BuildContext context) {
    if (_useFinanceStyle) {
      return _buildFinanceRadio(context);
    }
    return _buildStandardRadio(context);
  }

  Widget _buildFinanceRadio(BuildContext context) {
    final financeTheme = DaywellFinanceTheme.isActive(context)
        ? Theme.of(context)
        : DaywellFinanceTheme.fromContext(context);
    final semantic = financeTheme.extension<DaywellSemanticColors>() ??
        context.daywellColors;
    final metrics = financeTheme.extension<DaywellLayoutMetrics>() ??
        context.daywellMetrics;
    final isInteractive = enabled && onChanged != null;

    final cleanLabel = semanticLabel?.trim();
    final cleanHint = semanticHint?.trim();
    final hasCustomLabel = cleanLabel != null && cleanLabel.isNotEmpty;
    final hasCustomHint = cleanHint != null && cleanHint.isNotEmpty;
    final hasSubtitle = subtitle != null && subtitle!.isNotEmpty;

    final Widget? resolvedAccessory = secondary ??
        (leadingIcon != null
            ? Icon(
                leadingIcon,
                size: DaywellIconSize.md,
                color: isInteractive
                    ? semantic.labelSecondary
                    : semantic.labelQuaternary,
              )
            : null);

    final Widget titleWidget = Text(
      title,
      style: DaywellTypography.semanticBody(
        color: isInteractive ? semantic.labelPrimary : semantic.labelQuaternary,
      ).copyWith(inherit: false),
    );
    final Widget? subtitleWidget = hasSubtitle
        ? Text(
            subtitle!,
            style: DaywellTypography.footnote(
              color: isInteractive
                  ? semantic.labelSecondary
                  : semantic.labelQuaternary,
            ).copyWith(inherit: false),
          )
        : null;

    final Widget textColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        titleWidget,
        if (subtitleWidget != null) ...[
          SizedBox(height: metrics.spacingXxs),
          subtitleWidget,
        ],
      ],
    );

    final Widget radio = Radio<T>(
      value: value,
      groupValue: groupValue,
      onChanged: isInteractive ? onChanged : null,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return semantic.labelQuaternary;
        }
        if (states.contains(WidgetState.selected)) {
          return semantic.tint;
        }
        return semantic.labelTertiary;
      }),
    );

    final bool controlLeading =
        controlAffinity == ListTileControlAffinity.leading ||
            controlAffinity == ListTileControlAffinity.platform;

    final Widget rowContent = Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: isInteractive ? () => onChanged!(value) : null,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
          child: Padding(
            padding: contentPadding ??
                EdgeInsets.symmetric(
                  horizontal: metrics.spacingMd,
                  vertical: metrics.spacingSm,
                ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (controlLeading) ...[
                  radio,
                  SizedBox(width: metrics.spacingSm),
                ] else if (resolvedAccessory != null) ...[
                  resolvedAccessory,
                  SizedBox(width: metrics.spacingCompact),
                ],
                Expanded(
                  child: hasCustomLabel
                      ? ExcludeSemantics(child: textColumn)
                      : textColumn,
                ),
                if (controlLeading && resolvedAccessory != null) ...[
                  SizedBox(width: metrics.spacingCompact),
                  resolvedAccessory,
                ] else if (!controlLeading) ...[
                  SizedBox(width: metrics.spacingSm),
                  radio,
                ],
              ],
            ),
          ),
        ),
      ),
    );

    final Widget semanticContent = (hasCustomLabel || hasCustomHint)
        ? Semantics(
            label: hasCustomLabel ? cleanLabel : null,
            hint: hasCustomHint ? cleanHint : null,
            child: rowContent,
          )
        : rowContent;

    return MergeSemantics(child: semanticContent);
  }

  Widget _buildStandardRadio(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final semantic = context.daywellColors;
    final textTheme = theme.textTheme;
    final isInteractive = enabled && onChanged != null;
    final Widget titleWidget = Text(
      title,
      style: textTheme.bodyMedium?.copyWith(
        color: isInteractive ? semantic.textPrimary : semantic.textDisabled,
        fontWeight: FontWeight.w500,
      ),
    );

    return RadioListTile<T>(
      value: value,
      groupValue: groupValue,
      onChanged: isInteractive ? onChanged : null,
      secondary: secondary,
      controlAffinity: controlAffinity,
      activeColor: colorScheme.primary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusMd),
      ),
      contentPadding: contentPadding ??
          const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingCompact,
            vertical: SharedDesignTokens.spacingXs,
          ),
      title: semanticLabel != null
          ? Semantics(
              label: semanticLabel,
              hint: semanticHint,
              excludeSemantics: true,
              child: titleWidget,
            )
          : titleWidget,
      subtitle: subtitle != null && subtitle!.isNotEmpty
          ? Text(
              subtitle!,
              style: textTheme.bodySmall?.copyWith(
                color: isInteractive
                    ? semantic.textSecondary
                    : semantic.textDisabled,
              ),
            )
          : null,
    );
  }
}
