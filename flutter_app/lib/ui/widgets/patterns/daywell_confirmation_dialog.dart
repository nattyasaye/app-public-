import 'package:flutter/material.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../buttons/daywell_button.dart';
import '../constants/daywell_icon_size.dart';
import '../constants/daywell_icons.dart';

/// Composed confirmation dialog built on [AlertDialog] (styled via centralized
/// [DialogTheme]) and [DaywellButton] actions for safe/destructive confirmation flows.
///
/// Use [DaywellConfirmationDialog.finance] or [showFinance] for Stage 3.6
/// Finance-scoped presentation without changing global [DaywellTheme] dialogs.
class DaywellConfirmationDialog extends StatelessWidget {
  final String title;
  final String message;
  final String cancelLabel;
  final String confirmLabel;
  final bool isDestructive;
  final IconData? icon;
  final VoidCallback? onCancel;
  final VoidCallback? onConfirm;
  final bool _useFinanceStyle;

  const DaywellConfirmationDialog({
    super.key,
    required this.title,
    required this.message,
    this.cancelLabel = 'Cancel',
    this.confirmLabel = 'Confirm',
    this.isDestructive = false,
    this.icon,
    this.onCancel,
    this.onConfirm,
  }) : _useFinanceStyle = false;

  /// Creates a Finance-scoped confirmation dialog styled with
  /// [DaywellFinanceTheme] and [DaywellButton.finance] actions while preserving
  /// destructive-action safeguards and [Future<bool>] return semantics.
  const DaywellConfirmationDialog.finance({
    super.key,
    required this.title,
    required this.message,
    this.cancelLabel = 'Cancel',
    this.confirmLabel = 'Confirm',
    this.isDestructive = false,
    this.icon,
    this.onCancel,
    this.onConfirm,
  }) : _useFinanceStyle = true;

  /// Displays a [DaywellConfirmationDialog] and resolves to `true` when
  /// confirmed or `false` when cancelled or barrier-dismissed.
  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String message,
    String cancelLabel = 'Cancel',
    String confirmLabel = 'Confirm',
    bool isDestructive = false,
    IconData? icon,
    bool barrierDismissible = true,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (dialogContext) => DaywellConfirmationDialog(
        title: title,
        message: message,
        cancelLabel: cancelLabel,
        confirmLabel: confirmLabel,
        isDestructive: isDestructive,
        icon: icon,
        onCancel: () => Navigator.of(dialogContext).pop(false),
        onConfirm: () => Navigator.of(dialogContext).pop(true),
      ),
    );
    return result ?? false;
  }

  /// Displays a Finance-scoped [DaywellConfirmationDialog.finance] wrapped in
  /// [DaywellFinanceTheme] and resolves to `true` when confirmed or `false`
  /// when cancelled, back-dismissed, or barrier-dismissed.
  static Future<bool> showFinance(
    BuildContext context, {
    required String title,
    required String message,
    String cancelLabel = 'Cancel',
    String confirmLabel = 'Confirm',
    bool isDestructive = false,
    IconData? icon,
    bool barrierDismissible = true,
  }) async {
    final financeTheme = DaywellFinanceTheme.fromContext(context);
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (dialogContext) => Theme(
        data: financeTheme,
        child: DaywellConfirmationDialog.finance(
          title: title,
          message: message,
          cancelLabel: cancelLabel,
          confirmLabel: confirmLabel,
          isDestructive: isDestructive,
          icon: icon,
          onCancel: () => Navigator.of(dialogContext).pop(false),
          onConfirm: () => Navigator.of(dialogContext).pop(true),
        ),
      ),
    );
    return result ?? false;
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
    final colorScheme = theme.colorScheme;
    final semantic = context.daywellColors;
    final textTheme = theme.textTheme;

    final Color effectiveIconColor =
        isDestructive ? colorScheme.error : colorScheme.primary;

    return AlertDialog(
      scrollable: true,
      actionsOverflowButtonSpacing: SharedDesignTokens.spacingSm,
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: ExcludeSemantics(
                child: Icon(
                  icon,
                  size: DaywellIconSize.lg,
                  color: effectiveIconColor,
                ),
              ),
            ),
            const SizedBox(width: SharedDesignTokens.spacingCompact),
          ],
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
        style: textTheme.bodyMedium?.copyWith(
          color: semantic.textSecondary,
        ),
      ),
      actions: [
        DaywellButton(
          label: cancelLabel,
          variant: DaywellButtonVariant.text,
          size: DaywellButtonSize.compact,
          onPressed: onCancel ?? () => Navigator.of(context).maybePop(false),
        ),
        DaywellButton(
          label: confirmLabel,
          variant: isDestructive
              ? DaywellButtonVariant.destructive
              : DaywellButtonVariant.primary,
          size: DaywellButtonSize.compact,
          onPressed: onConfirm ?? () => Navigator.of(context).maybePop(true),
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

    final Color effectiveIconColor =
        isDestructive ? semantic.destructive : semantic.tint;
    final IconData? resolvedIcon =
        icon ?? (isDestructive ? DaywellIcons.warning : null);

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
          if (resolvedIcon != null) ...[
            Padding(
              padding: EdgeInsets.only(top: metrics.spacingXxs),
              child: ExcludeSemantics(
                child: Icon(
                  resolvedIcon,
                  size: DaywellIconSize.lg,
                  color: effectiveIconColor,
                ),
              ),
            ),
            SizedBox(width: metrics.spacingCompact),
          ],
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
        DaywellButton.finance(
          label: cancelLabel,
          variant: DaywellFinanceButtonVariant.plain,
          size: DaywellFinanceButtonSize.small,
          onPressed: onCancel ?? () => Navigator.of(context).maybePop(false),
        ),
        DaywellButton.finance(
          label: confirmLabel,
          variant: isDestructive
              ? DaywellFinanceButtonVariant.destructive
              : DaywellFinanceButtonVariant.filled,
          size: DaywellFinanceButtonSize.small,
          semanticLabel: isDestructive
              ? 'Destructive action: $confirmLabel'
              : confirmLabel,
          onPressed: onConfirm ?? () => Navigator.of(context).maybePop(true),
        ),
      ],
    );

    return alreadyScoped ? dialog : Theme(data: financeTheme, child: dialog);
  }
}
