import 'package:flutter/material.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../buttons/daywell_button.dart';
import '../constants/daywell_icon_size.dart';
import '../constants/daywell_icons.dart';

/// Presentation styles for Stage 3.3 Finance-scoped [DaywellDropdownField].
enum DaywellFinanceDropdownStyle {
  borderless,
  filled,
}

/// Accessible selection/dropdown field.
///
/// Preserves existing non-Finance [DropdownButtonFormField] rendering via the
/// default constructor and adds a Finance-scoped selection component via
/// [DaywellDropdownField.finance] supporting either native [items] dropdowns or
/// caller-supplied [onTap] selection sheets/pickers.
class DaywellDropdownField<T> extends StatelessWidget {
  final T? value;
  final List<DropdownMenuItem<T>>? items;
  final ValueChanged<T?>? onChanged;
  final VoidCallback? onTap;
  final String? selectedLabel;
  final String? label;
  final String? hintText;
  final String? helperText;
  final String? errorText;
  final IconData? leadingIcon;
  final Widget? prefixIcon;
  final IconData? trailingIcon;
  final bool enabled;
  final bool isRequired;
  final bool isExpanded;
  final bool allowClear;
  final VoidCallback? onCleared;
  final String clearTooltip;
  final FormFieldValidator<T>? validator;
  final String? semanticLabel;
  final String? semanticHint;
  final DaywellFinanceDropdownStyle? financeStyle;

  const DaywellDropdownField({
    super.key,
    required this.value,
    required List<DropdownMenuItem<T>> this.items,
    required this.onChanged,
    this.label,
    this.hintText,
    this.helperText,
    this.errorText,
    this.prefixIcon,
    this.enabled = true,
    this.isRequired = false,
    this.isExpanded = true,
    this.validator,
    this.semanticLabel,
    this.semanticHint,
  })  : onTap = null,
        selectedLabel = null,
        leadingIcon = null,
        trailingIcon = null,
        allowClear = false,
        onCleared = null,
        clearTooltip = 'Clear selection',
        financeStyle = null;

  /// Creates a Finance-scoped selection row or dropdown field consuming
  /// [DaywellFinanceTheme].
  ///
  /// Supply either [onTap] (for caller-managed pickers/sheets where cancelling
  /// the picker preserves [value]) or [items] + [onChanged] (for native
  /// Flutter dropdown selection). When [allowClear] is true and a value is
  /// selected, an explicit clear action invokes [onCleared] (or
  /// `onChanged(null)` when [onCleared] is omitted).
  const DaywellDropdownField.finance({
    super.key,
    this.value,
    this.items,
    this.onChanged,
    this.onTap,
    this.selectedLabel,
    this.label,
    this.hintText,
    this.helperText,
    this.errorText,
    this.leadingIcon,
    this.prefixIcon,
    this.trailingIcon,
    this.enabled = true,
    this.isRequired = false,
    this.isExpanded = true,
    this.allowClear = false,
    this.onCleared,
    this.clearTooltip = 'Clear selection',
    this.validator,
    this.semanticLabel,
    this.semanticHint,
    DaywellFinanceDropdownStyle style = DaywellFinanceDropdownStyle.borderless,
  }) : financeStyle = style;

  String? _resolveSelectedDisplayText() {
    final explicit = selectedLabel?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      return explicit;
    }
    final currentItems = items;
    if (value != null && currentItems != null) {
      for (final item in currentItems) {
        if (item.value == value) {
          final child = item.child;
          if (child is Text && child.data != null && child.data!.isNotEmpty) {
            return child.data!;
          }
        }
      }
      return value.toString();
    }
    return null;
  }

  void _handleClear() {
    if (!enabled) return;
    if (onCleared != null) {
      onCleared!();
    } else {
      onChanged?.call(null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (financeStyle != null) {
      return _buildFinanceField(context);
    }
    return _buildStandardField(context);
  }

  Widget _buildFinanceField(BuildContext context) {
    final financeTheme = DaywellFinanceTheme.isActive(context)
        ? Theme.of(context)
        : DaywellFinanceTheme.fromContext(context);
    final semantic = financeTheme.extension<DaywellSemanticColors>() ??
        context.daywellColors;
    final metrics = financeTheme.extension<DaywellLayoutMetrics>() ??
        context.daywellMetrics;
    final hairline = metrics.hairlineThickness(context);

    final isBorderless =
        financeStyle == DaywellFinanceDropdownStyle.borderless;
    final resolvedSelectedText = _resolveSelectedDisplayText();
    final hasSelection = value != null ||
        (resolvedSelectedText != null && resolvedSelectedText.isNotEmpty);
    final hasError = errorText != null && errorText!.trim().isNotEmpty;
    final hasHelper = helperText != null && helperText!.trim().isNotEmpty;
    final effectiveLabel = label != null && isRequired ? '$label *' : label;
    final hasLabel = effectiveLabel != null && effectiveLabel.isNotEmpty;
    final showClearButton = allowClear && hasSelection && enabled;

    final Color labelColor = !enabled
        ? semantic.labelQuaternary
        : (hasError ? semantic.destructive : semantic.labelSecondary);
    final Color valueColor = !enabled
        ? semantic.labelQuaternary
        : (hasSelection ? semantic.labelPrimary : semantic.labelTertiary);
    final Color iconColor =
        enabled ? semantic.labelSecondary : semantic.labelQuaternary;
    final Color trailingColor =
        enabled ? semantic.labelTertiary : semantic.labelQuaternary;

    final String effectiveSemanticLabel =
        (semanticLabel != null && semanticLabel!.trim().isNotEmpty)
            ? semanticLabel!.trim()
            : (label ?? hintText ?? 'Selection');
    final String effectiveSemanticValue =
        resolvedSelectedText ?? hintText ?? 'Not selected';
    final String? trimmedHint =
        (semanticHint != null && semanticHint!.trim().isNotEmpty)
            ? semanticHint!.trim()
            : null;

    if (onTap != null || items == null) {
      final Widget? leading = prefixIcon ??
          (leadingIcon != null
              ? Icon(
                  leadingIcon,
                  size: DaywellIconSize.md,
                  color: iconColor,
                )
              : null);
      final String displayText =
          resolvedSelectedText ?? hintText ?? 'Select...';

      final Widget rowTexts = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasLabel) ...[
            Text(
              effectiveLabel,
              style: DaywellTypography.footnote(color: labelColor).copyWith(
                fontWeight: FontWeight.w500,
                inherit: false,
              ),
            ),
            SizedBox(height: metrics.spacingXxs),
          ],
          Text(
            displayText,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: DaywellTypography.semanticBody(color: valueColor).copyWith(
              inherit: false,
            ),
          ),
        ],
      );

      final Widget selectionTapBody = InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: isBorderless
            ? BorderRadius.zero
            : BorderRadius.circular(metrics.cardRadius),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: metrics.spacingMd,
              vertical: metrics.spacingCompact,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (leading != null) ...[
                  leading,
                  SizedBox(width: metrics.spacingCompact),
                ],
                Expanded(child: rowTexts),
                SizedBox(width: metrics.spacingSm),
                Icon(
                  trailingIcon ?? DaywellIcons.chevronRight,
                  size: DaywellIconSize.compact,
                  color: trailingColor,
                ),
              ],
            ),
          ),
        ),
      );

      final Widget accessibleRow = Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Semantics(
              button: true,
              enabled: enabled && onTap != null,
              label: effectiveSemanticLabel,
              value: effectiveSemanticValue,
              hint: trimmedHint,
              child: ExcludeSemantics(child: selectionTapBody),
            ),
          ),
          if (showClearButton)
            DaywellIconButton(
              icon: DaywellIcons.clear,
              tooltip: clearTooltip,
              iconSize: DaywellIconSize.sm,
              foregroundColor: semantic.labelSecondary,
              onPressed: _handleClear,
            ),
        ],
      );

      final Widget surfacedRow = isBorderless
          ? Material(
              type: MaterialType.transparency,
              child: accessibleRow,
            )
          : Material(
              color: semantic.fillTertiary,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(metrics.cardRadius),
                side: BorderSide(
                  color: hasError
                      ? semantic.destructive
                      : (enabled
                          ? semantic.separator
                          : semantic.opaqueSeparator.withValues(alpha: 0.5)),
                  width: hasError ? 1.5 : hairline,
                ),
              ),
              child: accessibleRow,
            );

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          surfacedRow,
          if (hasError) ...[
            SizedBox(height: metrics.spacingXs),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: metrics.spacingMd),
              child: Text(
                errorText!,
                style: DaywellTypography.caption1(
                  color: semantic.destructive,
                ).copyWith(inherit: false),
              ),
            ),
          ] else if (hasHelper) ...[
            SizedBox(height: metrics.spacingXs),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: metrics.spacingMd),
              child: Text(
                helperText!,
                style: DaywellTypography.caption1(
                  color: enabled
                      ? semantic.labelSecondary
                      : semantic.labelQuaternary,
                ).copyWith(inherit: false),
              ),
            ),
          ],
        ],
      );
    }

    // Native Flutter DropdownButtonFormField path for Finance mode.
    final BorderRadius fieldRadius = BorderRadius.circular(metrics.cardRadius);
    OutlineInputBorder buildFilledBorder(Color color, double width) {
      return OutlineInputBorder(
        borderRadius: fieldRadius,
        borderSide: BorderSide(color: color, width: width),
      );
    }

    final Widget? leading = prefixIcon ??
        (leadingIcon != null
            ? Icon(
                leadingIcon,
                size: DaywellIconSize.md,
                color: iconColor,
              )
            : null);

    final TextStyle hintStyle = DaywellTypography.semanticBody(
      color: enabled ? semantic.labelTertiary : semantic.labelQuaternary,
    ).copyWith(inherit: false);
    final TextStyle helperStyle = DaywellTypography.caption1(
      color: enabled ? semantic.labelSecondary : semantic.labelQuaternary,
    ).copyWith(inherit: false);
    final TextStyle errorStyle = DaywellTypography.caption1(
      color: semantic.destructive,
    ).copyWith(inherit: false);

    final InputDecoration decoration = isBorderless
        ? InputDecoration(
            filled: false,
            fillColor: Colors.transparent,
            isDense: true,
            contentPadding: EdgeInsets.symmetric(vertical: metrics.spacingXs),
            hintText: hintText,
            hintStyle: hintStyle,
            helperText: helperText,
            helperStyle: helperStyle,
            helperMaxLines: 2,
            errorText: errorText,
            errorStyle: errorStyle,
            errorMaxLines: 2,
            prefixIcon: leading,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            errorBorder: InputBorder.none,
            focusedErrorBorder: InputBorder.none,
            disabledBorder: InputBorder.none,
          )
        : InputDecoration(
            filled: true,
            fillColor: semantic.fillTertiary,
            contentPadding: EdgeInsets.symmetric(
              horizontal: metrics.spacingMd,
              vertical: metrics.spacingCompact,
            ),
            constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
            hintText: hintText,
            hintStyle: hintStyle,
            helperText: helperText,
            helperStyle: helperStyle,
            helperMaxLines: 2,
            errorText: errorText,
            errorStyle: errorStyle,
            errorMaxLines: 2,
            prefixIcon: leading,
            border: buildFilledBorder(semantic.separator, hairline),
            enabledBorder: buildFilledBorder(semantic.separator, hairline),
            disabledBorder: buildFilledBorder(
              semantic.opaqueSeparator.withValues(alpha: 0.5),
              hairline,
            ),
            focusedBorder: buildFilledBorder(semantic.tint, 1.5),
            errorBorder: buildFilledBorder(semantic.destructive, 1.5),
            focusedErrorBorder: buildFilledBorder(semantic.destructive, 1.5),
          );

    final Widget dropdownFormField = DropdownButtonFormField<T>(
      value: value,
      items: items,
      isExpanded: isExpanded,
      validator: validator,
      onChanged: enabled ? onChanged : null,
      icon: Icon(
        trailingIcon ?? DaywellIcons.expandMore,
        size: DaywellIconSize.md,
        color: trailingColor,
      ),
      style: DaywellTypography.semanticBody(color: valueColor).copyWith(
        inherit: false,
      ),
      dropdownColor: semantic.groupedElevatedBackground,
      decoration: decoration,
    );

    final Widget semanticDropdown = Semantics(
      label: effectiveSemanticLabel,
      value: effectiveSemanticValue,
      hint: trimmedHint,
      child: dropdownFormField,
    );

    final Widget dropdownWithClear = showClearButton
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: semanticDropdown),
              SizedBox(width: metrics.spacingXs),
              DaywellIconButton(
                icon: DaywellIcons.clear,
                tooltip: clearTooltip,
                iconSize: DaywellIconSize.sm,
                foregroundColor: semantic.labelSecondary,
                onPressed: _handleClear,
              ),
            ],
          )
        : semanticDropdown;

    final Widget labelWidget = Text(
      effectiveLabel ?? '',
      style: DaywellTypography.footnote(color: labelColor).copyWith(
        fontWeight: FontWeight.w500,
        inherit: false,
      ),
    );

    final Widget column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasLabel) ...[
          ExcludeSemantics(child: labelWidget),
          SizedBox(
            height: isBorderless ? metrics.spacingXxs : metrics.spacingXs,
          ),
        ],
        dropdownWithClear,
      ],
    );

    if (!isBorderless) {
      return column;
    }
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: metrics.spacingMd,
          vertical: metrics.spacingCompact,
        ),
        child: column,
      ),
    );
  }

  Widget _buildStandardField(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.daywellColors;
    final textTheme = theme.textTheme;
    final effectiveLabel = label != null && isRequired ? '$label *' : label;
    final cleanSemanticLabel = semanticLabel?.trim();
    final cleanSemanticHint = semanticHint?.trim();
    final hasCustomSemanticLabel =
        cleanSemanticLabel != null && cleanSemanticLabel.isNotEmpty;
    final hasCustomSemanticHint =
        cleanSemanticHint != null && cleanSemanticHint.isNotEmpty;

    final Widget labelWidget = Text(
      effectiveLabel ?? '',
      style: textTheme.labelMedium?.copyWith(
        color: enabled ? semantic.textSecondary : semantic.textDisabled,
      ),
    );

    final Widget dropdownField = DropdownButtonFormField<T>(
      value: value,
      items: items,
      isExpanded: isExpanded,
      validator: validator,
      onChanged: enabled ? onChanged : null,
      style: textTheme.bodyMedium?.copyWith(
        color: enabled ? semantic.textPrimary : semantic.textDisabled,
      ),
      dropdownColor: semantic.elevated,
      decoration: InputDecoration(
        enabled: enabled,
        hintText: hintText,
        helperText: helperText,
        helperMaxLines: 2,
        errorText: errorText,
        errorMaxLines: 2,
        prefixIcon: prefixIcon,
      ),
    );

    final bool hasSemanticOverrides =
        hasCustomSemanticLabel || hasCustomSemanticHint;
    final Widget semanticField = hasSemanticOverrides
        ? Semantics(
            label: hasCustomSemanticLabel ? cleanSemanticLabel : null,
            hint: hasCustomSemanticHint ? cleanSemanticHint : null,
            child: dropdownField,
          )
        : dropdownField;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (effectiveLabel != null && effectiveLabel.isNotEmpty) ...[
          if (hasCustomSemanticLabel)
            ExcludeSemantics(child: labelWidget)
          else
            labelWidget,
          const SizedBox(height: SharedDesignTokens.spacingXs),
        ],
        semanticField,
      ],
    );
  }
}
