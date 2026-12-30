import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';

/// Presentation styles for Stage 3.3 Finance-scoped [DaywellTextField].
enum DaywellFinanceTextFieldStyle {
  borderless,
  filled,
}

/// Accessible, themed text field backed by [TextFormField].
///
/// Preserves existing non-Finance [InputDecorationTheme] rendering via the
/// default constructor and adds Finance-scoped borderless/filled presentation
/// via [DaywellTextField.finance].
class DaywellTextField extends StatefulWidget {
  final TextEditingController? controller;
  final String? initialValue;
  final String? label;
  final String? hintText;
  final String? helperText;
  final String? errorText;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final Widget? prefix;
  final Widget? suffix;
  final bool enabled;
  final bool readOnly;
  final bool isRequired;
  final bool obscureText;
  final bool autofocus;
  final int? maxLines;
  final int? minLines;
  final int? maxLength;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final List<TextInputFormatter>? inputFormatters;
  final FormFieldValidator<String>? validator;
  final AutovalidateMode? autovalidateMode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onFieldSubmitted;
  final FormFieldSetter<String>? onSaved;
  final VoidCallback? onTap;
  final FocusNode? focusNode;
  final String? semanticLabel;
  final String? semanticHint;
  final DaywellFinanceTextFieldStyle? financeStyle;
  final TextStyle? textStyle;
  final TextStyle? hintStyle;
  final TextAlign textAlign;
  final bool centerLabel;
  final EdgeInsetsGeometry? contentPadding;

  const DaywellTextField({
    super.key,
    this.controller,
    this.initialValue,
    this.label,
    this.hintText,
    this.helperText,
    this.errorText,
    this.prefixIcon,
    this.suffixIcon,
    this.prefix,
    this.suffix,
    this.enabled = true,
    this.readOnly = false,
    this.isRequired = false,
    this.obscureText = false,
    this.autofocus = false,
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
    this.keyboardType,
    this.textInputAction,
    this.inputFormatters,
    this.validator,
    this.autovalidateMode,
    this.onChanged,
    this.onFieldSubmitted,
    this.onSaved,
    this.onTap,
    this.focusNode,
    this.semanticLabel,
    this.semanticHint,
    this.textStyle,
    this.hintStyle,
    this.textAlign = TextAlign.start,
    this.centerLabel = false,
    this.contentPadding,
  }) : financeStyle = null;

  /// Creates a Finance-scoped [DaywellTextField] supporting [borderless] in-row
  /// and [filled] standalone presentation via [DaywellFinanceTheme].
  const DaywellTextField.finance({
    super.key,
    this.controller,
    this.initialValue,
    this.label,
    this.hintText,
    this.helperText,
    this.errorText,
    this.prefixIcon,
    this.suffixIcon,
    this.prefix,
    this.suffix,
    this.enabled = true,
    this.readOnly = false,
    this.isRequired = false,
    this.obscureText = false,
    this.autofocus = false,
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
    this.keyboardType,
    this.textInputAction,
    this.inputFormatters,
    this.validator,
    this.autovalidateMode,
    this.onChanged,
    this.onFieldSubmitted,
    this.onSaved,
    this.onTap,
    this.focusNode,
    this.semanticLabel,
    this.semanticHint,
    this.textStyle,
    this.hintStyle,
    this.textAlign = TextAlign.start,
    this.centerLabel = false,
    this.contentPadding,
    DaywellFinanceTextFieldStyle style = DaywellFinanceTextFieldStyle.filled,
  }) : financeStyle = style;

  @override
  State<DaywellTextField> createState() => _DaywellTextFieldState();
}

class _DaywellTextFieldState extends State<DaywellTextField> {
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    if (widget.financeStyle != null) {
      return _buildFinanceField(context);
    }
    return _buildStandardField(context);
  }

  Widget _wrapSemantics(Widget field) {
    final cleanLabel = widget.semanticLabel?.trim();
    final cleanHint = widget.semanticHint?.trim();
    final hasLabel = cleanLabel != null && cleanLabel.isNotEmpty;
    final hasHint = cleanHint != null && cleanHint.isNotEmpty;
    if (!hasLabel && !hasHint) {
      return field;
    }
    return Semantics(
      label: hasLabel ? cleanLabel : null,
      hint: hasHint ? cleanHint : null,
      child: field,
    );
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
        widget.financeStyle == DaywellFinanceTextFieldStyle.borderless;
    final hasError =
        widget.errorText != null && widget.errorText!.trim().isNotEmpty;
    final effectiveLabel = widget.label != null && widget.isRequired
        ? '${widget.label} *'
        : widget.label;
    final hasLabel = effectiveLabel != null && effectiveLabel.isNotEmpty;
    final hasCustomSemanticLabel =
        widget.semanticLabel != null && widget.semanticLabel!.trim().isNotEmpty;

    final Color labelColor = !widget.enabled
        ? semantic.labelQuaternary
        : (hasError
            ? semantic.destructive
            : (_isFocused && !widget.readOnly
                ? semantic.tint
                : semantic.labelSecondary));
    final Color inputColor =
        widget.enabled ? semantic.labelPrimary : semantic.labelQuaternary;
    final Color hintColor =
        widget.enabled ? semantic.labelTertiary : semantic.labelQuaternary;
    final Color helperColor =
        widget.enabled ? semantic.labelSecondary : semantic.labelQuaternary;

    final TextStyle labelStyle = DaywellTypography.footnote(
      color: labelColor,
    ).copyWith(
      fontWeight: FontWeight.w500,
      inherit: false,
    );
    final TextStyle inputStyle = (widget.textStyle != null
            ? widget.textStyle!.copyWith(color: inputColor)
            : DaywellTypography.semanticBody(color: inputColor))
        .copyWith(inherit: false);
    final TextStyle hintStyle = (widget.hintStyle != null
            ? widget.hintStyle!.copyWith(color: hintColor)
            : DaywellTypography.semanticBody(color: hintColor))
        .copyWith(inherit: false);
    final TextStyle helperStyle = DaywellTypography.caption1(
      color: helperColor,
    ).copyWith(inherit: false);
    final TextStyle errorStyle = DaywellTypography.caption1(
      color: semantic.destructive,
    ).copyWith(inherit: false);

    final BorderRadius fieldRadius = BorderRadius.circular(metrics.cardRadius);
    OutlineInputBorder buildFilledBorder(Color color, double width) {
      return OutlineInputBorder(
        borderRadius: fieldRadius,
        borderSide: BorderSide(color: color, width: width),
      );
    }

    final InputDecoration decoration = isBorderless
        ? InputDecoration(
            filled: false,
            fillColor: Colors.transparent,
            isDense: true,
            contentPadding: EdgeInsets.symmetric(vertical: metrics.spacingXs),
            hintText: widget.hintText,
            hintStyle: hintStyle,
            helperText: widget.helperText,
            helperStyle: helperStyle,
            helperMaxLines: 2,
            errorText: widget.errorText,
            errorStyle: errorStyle,
            errorMaxLines: 2,
            prefixIcon: widget.prefixIcon,
            suffixIcon: widget.suffixIcon,
            prefix: widget.prefix,
            suffix: widget.suffix,
            prefixIconConstraints: const BoxConstraints(
              minWidth: 32,
              minHeight: 24,
            ),
            suffixIconConstraints: const BoxConstraints(
              minWidth: 32,
              minHeight: 24,
            ),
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
            hintText: widget.hintText,
            hintStyle: hintStyle,
            helperText: widget.helperText,
            helperStyle: helperStyle,
            helperMaxLines: 2,
            errorText: widget.errorText,
            errorStyle: errorStyle,
            errorMaxLines: 2,
            prefixIcon: widget.prefixIcon,
            suffixIcon: widget.suffixIcon,
            prefix: widget.prefix,
            suffix: widget.suffix,
            border: buildFilledBorder(semantic.separator, hairline),
            enabledBorder: buildFilledBorder(semantic.separator, hairline),
            disabledBorder: buildFilledBorder(
              semantic.opaqueSeparator.withValues(alpha: 0.5),
              hairline,
            ),
            focusedBorder: buildFilledBorder(
              widget.readOnly ? semantic.separator : semantic.tint,
              widget.readOnly ? hairline : 1.5,
            ),
            errorBorder: buildFilledBorder(semantic.destructive, 1.5),
            focusedErrorBorder: buildFilledBorder(semantic.destructive, 1.5),
          );

    final Widget textFormField = TextFormField(
      controller: widget.controller,
      initialValue: widget.controller == null ? widget.initialValue : null,
      focusNode: widget.focusNode,
      enabled: widget.enabled,
      readOnly: widget.readOnly,
      obscureText: widget.obscureText,
      autofocus: widget.autofocus,
      maxLines: widget.obscureText ? 1 : widget.maxLines,
      minLines: widget.minLines,
      maxLength: widget.maxLength,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      inputFormatters: widget.inputFormatters,
      validator: widget.validator,
      autovalidateMode: widget.autovalidateMode,
      onChanged: widget.onChanged,
      onFieldSubmitted: widget.onFieldSubmitted,
      onSaved: widget.onSaved,
      onTap: widget.onTap,
      textAlign: widget.textAlign,
      cursorColor: semantic.tint,
      style: inputStyle,
      decoration: decoration,
    );

    final Widget labelWidget = Text(
      effectiveLabel ?? '',
      style: labelStyle,
      textAlign: widget.centerLabel ? TextAlign.center : TextAlign.start,
    );
    final Widget content = Column(
      crossAxisAlignment: widget.centerLabel
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasLabel) ...[
          if (hasCustomSemanticLabel)
            ExcludeSemantics(child: labelWidget)
          else
            labelWidget,
          SizedBox(
            height: isBorderless ? metrics.spacingXxs : metrics.spacingXs,
          ),
        ],
        _wrapSemantics(textFormField),
      ],
    );

    final Widget wrapped = isBorderless
        ? ConstrainedBox(
            constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
            child: Padding(
              padding: widget.contentPadding ??
                  EdgeInsets.symmetric(
                    horizontal: metrics.spacingMd,
                    vertical: metrics.spacingCompact,
                  ),
              child: content,
            ),
          )
        : content;

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (focused != _isFocused && mounted) {
          setState(() => _isFocused = focused);
        }
      },
      child: wrapped,
    );
  }

  Widget _buildStandardField(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.daywellColors;
    final textTheme = theme.textTheme;
    final effectiveLabel = widget.label != null && widget.isRequired
        ? '${widget.label} *'
        : widget.label;
    final hasCustomSemanticLabel =
        widget.semanticLabel != null && widget.semanticLabel!.trim().isNotEmpty;

    final Widget labelWidget = Text(
      effectiveLabel ?? '',
      style: textTheme.labelMedium?.copyWith(
        color: widget.enabled ? semantic.textSecondary : semantic.textDisabled,
      ),
    );

    final Widget textFormField = TextFormField(
      controller: widget.controller,
      initialValue: widget.controller == null ? widget.initialValue : null,
      focusNode: widget.focusNode,
      enabled: widget.enabled,
      readOnly: widget.readOnly,
      obscureText: widget.obscureText,
      autofocus: widget.autofocus,
      maxLines: widget.obscureText ? 1 : widget.maxLines,
      minLines: widget.minLines,
      maxLength: widget.maxLength,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      inputFormatters: widget.inputFormatters,
      validator: widget.validator,
      autovalidateMode: widget.autovalidateMode,
      onChanged: widget.onChanged,
      onFieldSubmitted: widget.onFieldSubmitted,
      onSaved: widget.onSaved,
      onTap: widget.onTap,
      style: textTheme.bodyMedium?.copyWith(
        color: widget.enabled ? semantic.textPrimary : semantic.textDisabled,
      ),
      decoration: InputDecoration(
        hintText: widget.hintText,
        helperText: widget.helperText,
        helperMaxLines: 2,
        errorText: widget.errorText,
        errorMaxLines: 2,
        prefixIcon: widget.prefixIcon,
        suffixIcon: widget.suffixIcon,
        prefix: widget.prefix,
        suffix: widget.suffix,
      ),
    );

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
        _wrapSemantics(textFormField),
      ],
    );
  }
}
