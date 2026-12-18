import 'package:flutter/material.dart';
import '../../../core/theme/daywell_theme.dart';
import '../buttons/daywell_button.dart';
import '../constants/daywell_icon_size.dart';
import '../constants/daywell_icons.dart';

/// Reusable search input with safe controller lifecycle, replacement handling,
/// non-duplicating clear behavior, and optional Cancel action.
///
/// Tapping the Cancel button strictly invokes [onCancelled] without mutating
/// controller text, firing [onChanged], or popping navigation routes so the
/// parent screen explicitly controls search cancellation.
class DaywellSearchField extends StatefulWidget {
  final TextEditingController? controller;
  final String hintText;
  final String? semanticLabel;
  final String? semanticHint;
  final bool enabled;
  final bool autofocus;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onCleared;
  final bool showCancelButton;
  final String cancelLabel;
  final VoidCallback? onCancelled;
  final String clearTooltip;
  final bool _useFinanceStyle;

  const DaywellSearchField({
    super.key,
    this.controller,
    this.hintText = 'Search...',
    this.semanticLabel,
    this.semanticHint,
    this.enabled = true,
    this.autofocus = false,
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
    this.onCleared,
    this.showCancelButton = false,
    this.cancelLabel = 'Cancel',
    this.onCancelled,
    this.clearTooltip = 'Clear search',
  }) : _useFinanceStyle = false;

  /// Creates a Finance-scoped search bar styled via [DaywellFinanceTheme] with
  /// an optional [DaywellButton.finance] Cancel action.
  const DaywellSearchField.finance({
    super.key,
    this.controller,
    this.hintText = 'Search...',
    this.semanticLabel,
    this.semanticHint,
    this.enabled = true,
    this.autofocus = false,
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
    this.onCleared,
    this.showCancelButton = false,
    this.cancelLabel = 'Cancel',
    this.onCancelled,
    this.clearTooltip = 'Clear search',
  }) : _useFinanceStyle = true;

  @override
  State<DaywellSearchField> createState() => _DaywellSearchFieldState();
}

class _DaywellSearchFieldState extends State<DaywellSearchField> {
  TextEditingController? _internalController;
  late TextEditingController _activeController;
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _attachController(widget.controller);
  }

  @override
  void didUpdateWidget(covariant DaywellSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      _detachController(oldWidget.controller);
      _attachController(widget.controller);
    }
  }

  @override
  void dispose() {
    _detachController(widget.controller);
    super.dispose();
  }

  void _attachController(TextEditingController? externalController) {
    if (externalController == null) {
      _internalController = TextEditingController();
      _activeController = _internalController!;
    } else {
      _internalController = null;
      _activeController = externalController;
    }
    _hasText = _activeController.text.isNotEmpty;
    _activeController.addListener(_handleControllerChanged);
  }

  void _detachController(TextEditingController? externalController) {
    _activeController.removeListener(_handleControllerChanged);
    if (externalController == null) {
      _internalController?.dispose();
      _internalController = null;
    }
  }

  void _handleControllerChanged() {
    final nowHasText = _activeController.text.isNotEmpty;
    if (nowHasText != _hasText && mounted) {
      setState(() => _hasText = nowHasText);
    }
  }

  void _handleClear() {
    if (!_activeController.text.isNotEmpty) return;
    _activeController.clear();
    widget.onChanged?.call('');
    widget.onCleared?.call();
  }

  Widget _wrapSemantics(Widget child) {
    final cleanLabel = widget.semanticLabel?.trim();
    final cleanHint = widget.semanticHint?.trim();
    final hasLabel = cleanLabel != null && cleanLabel.isNotEmpty;
    final hasHint = cleanHint != null && cleanHint.isNotEmpty;
    if (!hasLabel && !hasHint) {
      return child;
    }
    return Semantics(
      label: hasLabel ? cleanLabel : null,
      hint: hasHint ? cleanHint : null,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget._useFinanceStyle) {
      return _buildFinanceSearch(context);
    }
    return _buildStandardSearch(context);
  }

  Widget _buildFinanceSearch(BuildContext context) {
    final financeTheme = DaywellFinanceTheme.isActive(context)
        ? Theme.of(context)
        : DaywellFinanceTheme.fromContext(context);
    final semantic = financeTheme.extension<DaywellSemanticColors>() ??
        context.daywellColors;
    final metrics = financeTheme.extension<DaywellLayoutMetrics>() ??
        context.daywellMetrics;
    final hairline = metrics.hairlineThickness(context);

    final Color textColor =
        widget.enabled ? semantic.labelPrimary : semantic.labelQuaternary;
    final Color hintColor =
        widget.enabled ? semantic.labelTertiary : semantic.labelQuaternary;
    final BorderRadius fieldRadius = BorderRadius.circular(metrics.cardRadius);
    OutlineInputBorder buildBorder(Color color, double width) {
      return OutlineInputBorder(
        borderRadius: fieldRadius,
        borderSide: BorderSide(color: color, width: width),
      );
    }

    final Widget searchField = _wrapSemantics(
      TextField(
        controller: _activeController,
        focusNode: widget.focusNode,
        enabled: widget.enabled,
        autofocus: widget.autofocus,
        textInputAction: TextInputAction.search,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        cursorColor: semantic.tint,
        style: DaywellTypography.semanticBody(color: textColor).copyWith(
          inherit: false,
        ),
        decoration: InputDecoration(
          filled: true,
          fillColor: semantic.fillTertiary,
          isDense: true,
          constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
          contentPadding: EdgeInsets.symmetric(
            horizontal: metrics.spacingCompact,
            vertical: metrics.spacingSm,
          ),
          hintText: widget.hintText,
          hintStyle: DaywellTypography.semanticBody(color: hintColor).copyWith(
            inherit: false,
          ),
          prefixIcon: Icon(
            DaywellIcons.search,
            size: DaywellIconSize.md,
            color: hintColor,
          ),
          suffixIcon: _hasText && widget.enabled
              ? DaywellIconButton(
                  icon: DaywellIcons.clear,
                  tooltip: widget.clearTooltip,
                  iconSize: DaywellIconSize.md,
                  foregroundColor: semantic.labelSecondary,
                  onPressed: _handleClear,
                )
              : null,
          border: buildBorder(semantic.separator, hairline),
          enabledBorder: buildBorder(semantic.separator, hairline),
          disabledBorder: buildBorder(
            semantic.opaqueSeparator.withValues(alpha: 0.5),
            hairline,
          ),
          focusedBorder: buildBorder(semantic.tint, 1.5),
        ),
      ),
    );

    if (!widget.showCancelButton) {
      return searchField;
    }

    final Widget cancelButton = DaywellButton.finance(
      label: widget.cancelLabel,
      variant: DaywellFinanceButtonVariant.plain,
      size: DaywellFinanceButtonSize.small,
      enabled: widget.enabled,
      onPressed: widget.enabled ? widget.onCancelled : null,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final double textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final bool stackCancel = constraints.maxWidth < 220.0 ||
            (constraints.maxWidth < 270.0 && textScale >= 1.8);
        if (stackCancel) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              searchField,
              SizedBox(height: metrics.spacingXs),
              Align(
                alignment: Alignment.centerRight,
                child: cancelButton,
              ),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: searchField),
            SizedBox(width: metrics.spacingSm),
            cancelButton,
          ],
        );
      },
    );
  }

  Widget _buildStandardSearch(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;

    final Widget field = _wrapSemantics(
      TextField(
        controller: _activeController,
        focusNode: widget.focusNode,
        enabled: widget.enabled,
        autofocus: widget.autofocus,
        textInputAction: TextInputAction.search,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        style: textTheme.bodyMedium?.copyWith(
          color: widget.enabled ? semantic.textPrimary : semantic.textDisabled,
        ),
        decoration: InputDecoration(
          hintText: widget.hintText,
          prefixIcon: Icon(
            Icons.search,
            size: DaywellIconSize.md,
            color: widget.enabled ? semantic.textMuted : semantic.textDisabled,
          ),
          suffixIcon: _hasText && widget.enabled
              ? DaywellIconButton(
                  icon: Icons.clear,
                  tooltip: widget.clearTooltip,
                  iconSize: DaywellIconSize.md,
                  onPressed: _handleClear,
                )
              : null,
        ),
      ),
    );

    if (!widget.showCancelButton) {
      return field;
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: field),
        const SizedBox(width: 8.0),
        DaywellButton(
          label: widget.cancelLabel,
          variant: DaywellButtonVariant.text,
          size: DaywellButtonSize.compact,
          enabled: widget.enabled,
          onPressed: widget.enabled ? widget.onCancelled : null,
        ),
      ],
    );
  }
}
