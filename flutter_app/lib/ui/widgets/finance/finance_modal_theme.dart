import 'package:flutter/material.dart';

import '../../../core/theme/daywell_theme.dart';
import '../shared_ui_widgets.dart';

/// Shows a modal bottom sheet scoped cleanly with [DaywellFinanceTheme],
/// including when launched from external callers on root [Navigator] such as
/// [DashboardView] or [QuickCaptureDialog].
Future<T?> showFinanceModalBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useSafeArea = true,
  bool isDismissible = true,
  bool enableDrag = true,
  bool showDragHandle = false,
}) {
  final financeTheme = DaywellFinanceTheme.fromContext(context);
  final semantic = financeTheme.extension<DaywellSemanticColors>()!;
  final metrics = financeTheme.extension<DaywellLayoutMetrics>()!;

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    showDragHandle: showDragHandle,
    backgroundColor: semantic.groupedElevatedBackground,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(metrics.sheetTopRadius),
      ),
    ),
    builder: (BuildContext sheetContext) => Theme(
      data: financeTheme,
      child: Builder(builder: builder),
    ),
  );
}

/// Shows a dialog wrapped in [DaywellFinanceTheme] across root [Navigator].
Future<T?> showFinanceDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final financeTheme = DaywellFinanceTheme.fromContext(context);
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (BuildContext dialogContext) => Theme(
      data: financeTheme,
      child: Builder(builder: builder),
    ),
  );
}

/// Shows [DaywellConfirmationDialog] wrapped in [DaywellFinanceTheme] without
/// altering shared non-Finance dialogs.
Future<bool> showFinanceConfirmationDialog(
  BuildContext context, {
  required String title,
  required String message,
  String cancelLabel = 'Cancel',
  String confirmLabel = 'Confirm',
  bool isDestructive = false,
  IconData? icon,
  bool barrierDismissible = true,
}) async {
  final result = await showFinanceDialog<bool>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (BuildContext dialogContext) => DaywellConfirmationDialog(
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

/// Shows [DaywellUnsavedChangesDialog] wrapped in [DaywellFinanceTheme] without
/// altering shared non-Finance dialogs.
Future<DaywellUnsavedChangesAction> showFinanceUnsavedChangesDialog(
  BuildContext context, {
  String title = 'Unsaved Changes',
  String message = 'You have unsaved changes. Save before leaving?',
  bool showSave = true,
  String saveLabel = 'Save',
  String discardLabel = 'Discard',
  String cancelLabel = 'Cancel',
  bool barrierDismissible = true,
}) async {
  final result = await showFinanceDialog<DaywellUnsavedChangesAction>(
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

/// Pushes a Finance-scoped [MaterialPageRoute] that retains
/// [DaywellFinanceTheme] above root [Navigator].
Future<T?> pushFinanceRoute<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final financeTheme = DaywellFinanceTheme.fromContext(context);
  return Navigator.of(context).push<T>(
    MaterialPageRoute<T>(
      builder: (BuildContext routeContext) => Theme(
        data: financeTheme,
        child: Builder(builder: builder),
      ),
    ),
  );
}

/// Shows a Finance-styled [SnackBar] cleanly, even when invoked from root
/// [Navigator] modals or dialogs where [ScaffoldMessenger.of] resolves above
/// [FinanceView]'s scoped messenger.
void showFinanceSnackBar(
  BuildContext context, {
  required String message,
  Duration duration = const Duration(seconds: 4),
  bool clearCurrent = false,
  SnackBarAction? action,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  if (clearCurrent) {
    messenger.clearSnackBars();
  }
  final financeTheme = DaywellFinanceTheme.fromContext(context);
  final snackTheme = financeTheme.snackBarTheme;
  messenger.showSnackBar(
    SnackBar(
      content: Text(message, style: snackTheme.contentTextStyle),
      duration: duration,
      behavior: snackTheme.behavior,
      elevation: snackTheme.elevation,
      backgroundColor: snackTheme.backgroundColor,
      shape: snackTheme.shape,
      action: action,
    ),
  );
}
