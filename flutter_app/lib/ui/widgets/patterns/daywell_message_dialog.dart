import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../buttons/daywell_button.dart';
import '../constants/daywell_icon_size.dart';
import '../constants/daywell_icons.dart';
import '../feedback/daywell_status_tone.dart';

/// Calm acknowledgement dialog for informational notices, warnings, and errors
/// requiring explicit user acknowledgement.
///
/// Use [DaywellMessageDialog.finance], [showFinance], [showFinanceInfo], or
/// [showFinanceError] for Stage 3.6 Finance-scoped presentation without altering
/// global [DaywellTheme] dialogs.
class DaywellMessageDialog extends StatelessWidget {
  final String title;
  final String message;
  final DaywellStatusTone tone;
  final String acknowledgeLabel;
  final String? secondaryActionLabel;
  final IconData? icon;
  final VoidCallback? onAcknowledge;
  final VoidCallback? onSecondaryAction;
  final bool _useFinanceStyle;

  const DaywellMessageDialog({
    super.key,
    required this.title,
    required this.message,
    this.tone = DaywellStatusTone.info,
    String? acknowledgeLabel,
    this.secondaryActionLabel,
    this.icon,
    this.onAcknowledge,
    this.onSecondaryAction,
  })  : acknowledgeLabel = acknowledgeLabel ??
            (tone == DaywellStatusTone.error ||
                    tone == DaywellStatusTone.warning
                ? 'OK'
                : 'Got it'),
        _useFinanceStyle = false;

  /// Creates a Finance-scoped acknowledgement dialog styled with
  /// [DaywellFinanceTheme] and [DaywellButton.finance] actions.
  const DaywellMessageDialog.finance({
    super.key,
    required this.title,
    required this.message,
    this.tone = DaywellStatusTone.info,
    String? acknowledgeLabel,
    this.secondaryActionLabel,
    this.icon,
    this.onAcknowledge,
    this.onSecondaryAction,
  })  : acknowledgeLabel = acknowledgeLabel ??
            (tone == DaywellStatusTone.error ||
                    tone == DaywellStatusTone.warning
                ? 'OK'
                : 'Got it'),
        _useFinanceStyle = true;

  /// Shows a standard [DaywellMessageDialog] using the ambient theme.
  static Future<void> show(
    BuildContext context, {
    required String title,
    required String message,
    DaywellStatusTone tone = DaywellStatusTone.info,
    String? acknowledgeLabel,
    String? secondaryActionLabel,
    VoidCallback? onSecondaryAction,
    IconData? icon,
    bool barrierDismissible = true,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (BuildContext dialogContext) => DaywellMessageDialog(
        title: title,
        message: message,
        tone: tone,
        acknowledgeLabel: acknowledgeLabel,
        secondaryActionLabel: secondaryActionLabel,
        icon: icon,
        onSecondaryAction: secondaryActionLabel != null
            ? () {
                Navigator.of(dialogContext).pop();
                onSecondaryAction?.call();
              }
            : null,
        onAcknowledge: () => Navigator.of(dialogContext).pop(),
      ),
    );
  }

  /// Shows a Finance-scoped [DaywellMessageDialog.finance] wrapped in
  /// [DaywellFinanceTheme].
  static Future<void> showFinance(
    BuildContext context, {
    required String title,
    required String message,
    DaywellStatusTone tone = DaywellStatusTone.info,
    String? acknowledgeLabel,
    String? secondaryActionLabel,
    VoidCallback? onSecondaryAction,
    IconData? icon,
    bool barrierDismissible = true,
  }) {
    final financeTheme = DaywellFinanceTheme.fromContext(context);
    return showDialog<void>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (BuildContext dialogContext) => Theme(
        data: financeTheme,
        child: DaywellMessageDialog.finance(
          title: title,
          message: message,
          tone: tone,
          acknowledgeLabel: acknowledgeLabel,
          secondaryActionLabel: secondaryActionLabel,
          icon: icon,
          onSecondaryAction: secondaryActionLabel != null
              ? () {
                  Navigator.of(dialogContext).pop();
                  onSecondaryAction?.call();
                }
              : null,
          onAcknowledge: () => Navigator.of(dialogContext).pop(),
        ),
      ),
    );
  }

  /// Convenience helper for Finance informational notices (e.g. Safe Harbor and
  /// reconciliation explainers).
  static Future<void> showFinanceInfo(
    BuildContext context, {
    required String title,
    required String message,
    String acknowledgeLabel = 'Got it',
    IconData? icon,
    bool barrierDismissible = true,
  }) {
    return showFinance(
      context,
      title: title,
      message: message,
      tone: DaywellStatusTone.info,
      acknowledgeLabel: acknowledgeLabel,
      icon: icon ?? DaywellIcons.infoRounded,
      barrierDismissible: barrierDismissible,
    );
  }

  /// Convenience helper for Finance error notices requiring explicit user
  /// acknowledgement (`barrierDismissible` defaults to `false`).
  static Future<void> showFinanceError(
    BuildContext context, {
    required String title,
    required String message,
    String acknowledgeLabel = 'OK',
    String? secondaryActionLabel,
    VoidCallback? onSecondaryAction,
    IconData? icon,
    bool barrierDismissible = false,
  }) {
    return showFinance(
      context,
      title: title,
      message: message,
      tone: DaywellStatusTone.error,
      acknowledgeLabel: acknowledgeLabel,
      secondaryActionLabel: secondaryActionLabel,
      onSecondaryAction: onSecondaryAction,
      icon: icon ?? DaywellIcons.error,
      barrierDismissible: barrierDismissible,
    );
  }

  IconData _defaultIconForTone() {
    switch (tone) {
      case DaywellStatusTone.info:
        return DaywellIcons.infoRounded;
      case DaywellStatusTone.success:
        return DaywellIcons.checkCircleOutline;
      case DaywellStatusTone.warning:
        return DaywellIcons.warning;
      case DaywellStatusTone.error:
        return DaywellIcons.error;
    }
  }

  Color _accentColorForTone(
    DaywellSemanticColors semantic,
    ColorScheme colorScheme,
    bool useFinance,
  ) {
    switch (tone) {
      case DaywellStatusTone.info:
        return useFinance ? semantic.tint : colorScheme.primary;
      case DaywellStatusTone.success:
        return semantic.success;
      case DaywellStatusTone.warning:
        return semantic.warning;
      case DaywellStatusTone.error:
        return useFinance ? semantic.destructive : colorScheme.error;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_useFinanceStyle) {
      return _buildFinanceDialog(context);
    }
    return _buildStandardDialog(context);
  }

  Widget _buildStandardDialog(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.daywellColors;
    final textTheme = theme.textTheme;
    final Color accentColor = _accentColorForTone(
      semantic,
      theme.colorScheme,
      false,
    );

    return AlertDialog(
      scrollable: true,
      actionsOverflowButtonSpacing: SharedDesignTokens.spacingSm,
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: ExcludeSemantics(
              child: Icon(
                icon ?? _defaultIconForTone(),
                size: DaywellIconSize.lg,
                color: accentColor,
              ),
            ),
          ),
          const SizedBox(width: SharedDesignTokens.spacingCompact),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title),
            ),
          ),
        ],
      ),
      content: Text(
        message,
        style: textTheme.bodyMedium?.copyWith(color: semantic.textSecondary),
      ),
      actions: [
        if (secondaryActionLabel != null &&
            secondaryActionLabel!.trim().isNotEmpty &&
            onSecondaryAction != null)
          DaywellButton(
            label: secondaryActionLabel!,
            variant: DaywellButtonVariant.text,
            size: DaywellButtonSize.compact,
            onPressed: onSecondaryAction,
          ),
        DaywellButton(
          label: acknowledgeLabel,
          variant: tone == DaywellStatusTone.error
              ? DaywellButtonVariant.primary
              : DaywellButtonVariant.text,
          size: DaywellButtonSize.compact,
          onPressed: onAcknowledge ?? () => Navigator.of(context).maybePop(),
        ),
      ],
    );
  }

  Widget _buildFinanceDialog(BuildContext context) {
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
    final Color accentColor = _accentColorForTone(
      semantic,
      financeTheme.colorScheme,
      true,
    );
    final bool emphasizeAck =
        tone == DaywellStatusTone.error || tone == DaywellStatusTone.warning;

    final Widget dialog = AlertDialog(
      backgroundColor: semantic.groupedElevatedBackground,
      surfaceTintColor: Colors.transparent,
      elevation: metrics.elevationNone,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(metrics.sheetTopRadius),
        side: BorderSide(color: semantic.separator, width: hairline),
      ),
      scrollable: true,
      insetPadding: EdgeInsets.symmetric(
        horizontal: metrics.spacingComfortable,
        vertical: metrics.spacingLg,
      ),
      titlePadding: EdgeInsets.fromLTRB(
        metrics.spacingComfortable,
        metrics.spacingComfortable,
        metrics.spacingComfortable,
        metrics.spacingSm,
      ),
      contentPadding: EdgeInsets.fromLTRB(
        metrics.spacingComfortable,
        0.0,
        metrics.spacingComfortable,
        metrics.spacingMd,
      ),
      actionsPadding: EdgeInsets.fromLTRB(
        metrics.spacingMd,
        0.0,
        metrics.spacingMd,
        metrics.spacingMd,
      ),
      actionsOverflowButtonSpacing: metrics.spacingSm,
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: metrics.spacingXxs),
            child: ExcludeSemantics(
              child: Icon(
                icon ?? _defaultIconForTone(),
                size: DaywellIconSize.lg,
                color: accentColor,
              ),
            ),
          ),
          SizedBox(width: metrics.spacingCompact),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: DaywellTypography.headline(
                  color: semantic.labelPrimary,
                ).copyWith(inherit: false),
              ),
            ),
          ),
        ],
      ),
      content: Text(
        message,
        style: DaywellTypography.subhead(
          color: semantic.labelSecondary,
        ).copyWith(inherit: false),
      ),
      actions: [
        if (secondaryActionLabel != null &&
            secondaryActionLabel!.trim().isNotEmpty &&
            onSecondaryAction != null)
          DaywellButton.finance(
            label: secondaryActionLabel!,
            variant: DaywellFinanceButtonVariant.plain,
            size: DaywellFinanceButtonSize.small,
            onPressed: onSecondaryAction,
          ),
        DaywellButton.finance(
          label: acknowledgeLabel,
          variant: emphasizeAck
              ? DaywellFinanceButtonVariant.filled
              : DaywellFinanceButtonVariant.plain,
          size: DaywellFinanceButtonSize.small,
          onPressed: onAcknowledge ?? () => Navigator.of(context).maybePop(),
        ),
      ],
    );

    return alreadyScoped ? dialog : Theme(data: financeTheme, child: dialog);
  }
}
