import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../buttons/daywell_button.dart';
import '../constants/daywell_icon_size.dart';
import '../constants/daywell_icons.dart';

/// User choice resolved from [DaywellUnsavedChangesDialog].
enum DaywellUnsavedChangesAction {
  save,
  discard,
  cancel,
}

/// Shared 3-way prompt (Save / Discard / Cancel) protecting forms and editors
/// from accidental loss on Android Back or dismiss actions.
///
/// Use [DaywellUnsavedChangesDialog.finance] or [showFinance] for Stage 3.6
/// Finance-scoped presentation without changing global [DaywellTheme] dialogs.
class DaywellUnsavedChangesDialog extends StatelessWidget {
  final String title;
  final String message;
  final bool showSave;
  final String saveLabel;
  final String discardLabel;
  final String cancelLabel;
  final VoidCallback? onSave;
  final VoidCallback? onDiscard;
  final VoidCallback? onCancel;
  final bool _useFinanceStyle;

  const DaywellUnsavedChangesDialog({
    super.key,
    this.title = 'Unsaved Changes',
    this.message = 'You have unsaved changes. Save before leaving?',
    this.showSave = true,
    this.saveLabel = 'Save',
    this.discardLabel = 'Discard',
    this.cancelLabel = 'Cancel',
    this.onSave,
    this.onDiscard,
    this.onCancel,
  }) : _useFinanceStyle = false;

  /// Creates a Finance-scoped unsaved-changes dialog styled with
  /// [DaywellFinanceTheme] and [DaywellButton.finance] actions while preserving
  /// 3-way Save / Discard / Cancel return semantics.
  const DaywellUnsavedChangesDialog.finance({
    super.key,
    this.title = 'Unsaved Changes',
    this.message = 'You have unsaved changes. Save before leaving?',
    this.showSave = true,
    this.saveLabel = 'Save',
    this.discardLabel = 'Discard',
    this.cancelLabel = 'Cancel',
    this.onSave,
    this.onDiscard,
    this.onCancel,
  }) : _useFinanceStyle = true;

  /// Shows [DaywellUnsavedChangesDialog] and resolves to
  /// [DaywellUnsavedChangesAction.cancel] if dismissed via barrier tap or
  /// system back.
  static Future<DaywellUnsavedChangesAction> show(
    BuildContext context, {
    String title = 'Unsaved Changes',
    String message = 'You have unsaved changes. Save before leaving?',
    bool showSave = true,
    String saveLabel = 'Save',
    String discardLabel = 'Discard',
    String cancelLabel = 'Cancel',
    bool barrierDismissible = true,
  }) async {
    final result = await showDialog<DaywellUnsavedChangesAction>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (BuildContext dialogContext) => DaywellUnsavedChangesDialog(
        title: title,
        message: message,
        showSave: showSave,
        saveLabel: saveLabel,
        discardLabel: discardLabel,
        cancelLabel: cancelLabel,
        onSave: showSave
            ? () => Navigator.of(dialogContext).pop(
                  DaywellUnsavedChangesAction.save,
                )
            : null,
        onDiscard: () => Navigator.of(dialogContext).pop(
          DaywellUnsavedChangesAction.discard,
        ),
        onCancel: () => Navigator.of(dialogContext).pop(
          DaywellUnsavedChangesAction.cancel,
        ),
      ),
    );
    return result ?? DaywellUnsavedChangesAction.cancel;
  }

  /// Shows a Finance-scoped [DaywellUnsavedChangesDialog.finance] wrapped in
  /// [DaywellFinanceTheme] and resolves to [DaywellUnsavedChangesAction.cancel]
  /// if dismissed via barrier tap or Android Back.
  static Future<DaywellUnsavedChangesAction> showFinance(
    BuildContext context, {
    String title = 'Unsaved Changes',
    String message = 'You have unsaved changes. Save before leaving?',
    bool showSave = true,
    String saveLabel = 'Save',
    String discardLabel = 'Discard',
    String cancelLabel = 'Cancel',
    bool barrierDismissible = true,
  }) async {
    final financeTheme = DaywellFinanceTheme.fromContext(context);
    final result = await showDialog<DaywellUnsavedChangesAction>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (BuildContext dialogContext) => Theme(
        data: financeTheme,
        child: DaywellUnsavedChangesDialog.finance(
          title: title,
          message: message,
          showSave: showSave,
          saveLabel: saveLabel,
          discardLabel: discardLabel,
          cancelLabel: cancelLabel,
          onSave: showSave
              ? () => Navigator.of(dialogContext).pop(
                    DaywellUnsavedChangesAction.save,
                  )
              : null,
          onDiscard: () => Navigator.of(dialogContext).pop(
            DaywellUnsavedChangesAction.discard,
          ),
          onCancel: () => Navigator.of(dialogContext).pop(
            DaywellUnsavedChangesAction.cancel,
          ),
        ),
      ),
    );
    return result ?? DaywellUnsavedChangesAction.cancel;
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
                Icons.warning_amber_rounded,
                size: DaywellIconSize.lg,
                color: semantic.warning,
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
        style: textTheme.bodyMedium?.copyWith(
          color: semantic.textSecondary,
        ),
      ),
      actions: [
        DaywellButton(
          label: cancelLabel,
          variant: DaywellButtonVariant.text,
          size: DaywellButtonSize.compact,
          onPressed: onCancel ??
              () => Navigator.of(context).pop(
                    DaywellUnsavedChangesAction.cancel,
                  ),
        ),
        DaywellButton(
          label: discardLabel,
          variant: DaywellButtonVariant.destructive,
          size: DaywellButtonSize.compact,
          onPressed: onDiscard ??
              () => Navigator.of(context).pop(
                    DaywellUnsavedChangesAction.discard,
                  ),
        ),
        if (showSave)
          DaywellButton(
            label: saveLabel,
            variant: DaywellButtonVariant.primary,
            size: DaywellButtonSize.compact,
            onPressed: onSave ??
                () => Navigator.of(context).pop(
                      DaywellUnsavedChangesAction.save,
                    ),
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
                DaywellIcons.warning,
                size: DaywellIconSize.lg,
                color: semantic.warning,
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
        DaywellButton.finance(
          label: cancelLabel,
          variant: DaywellFinanceButtonVariant.plain,
          size: DaywellFinanceButtonSize.small,
          onPressed: onCancel ??
              () => Navigator.of(context).pop(
                    DaywellUnsavedChangesAction.cancel,
                  ),
        ),
        DaywellButton.finance(
          label: discardLabel,
          variant: DaywellFinanceButtonVariant.destructive,
          size: DaywellFinanceButtonSize.small,
          semanticLabel: 'Destructive action: $discardLabel',
          onPressed: onDiscard ??
              () => Navigator.of(context).pop(
                    DaywellUnsavedChangesAction.discard,
                  ),
        ),
        if (showSave)
          DaywellButton.finance(
            label: saveLabel,
            variant: DaywellFinanceButtonVariant.filled,
            size: DaywellFinanceButtonSize.small,
            onPressed: onSave ??
                () => Navigator.of(context).pop(
                      DaywellUnsavedChangesAction.save,
                    ),
          ),
      ],
    );

    return alreadyScoped ? dialog : Theme(data: financeTheme, child: dialog);
  }
}
