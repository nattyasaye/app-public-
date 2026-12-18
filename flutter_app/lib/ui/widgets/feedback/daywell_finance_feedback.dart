import 'package:flutter/material.dart';

import '../../../core/theme/daywell_theme.dart';
import '../buttons/daywell_button.dart';
import '../constants/daywell_icon_size.dart';
import '../constants/daywell_icons.dart';
import 'daywell_status_tone.dart';

/// Restrained, Finance-scoped toast/snackbar card consuming [DaywellFinanceTheme]
/// semantic colors, DPR-aware hairlines, [DaywellLayoutMetrics.floatingShadow],
/// and accessible live-region semantics.
class DaywellFinanceFeedbackToast extends StatelessWidget {
  final String message;
  final DaywellStatusTone tone;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onDismiss;
  final String? semanticLabel;

  const DaywellFinanceFeedbackToast({
    super.key,
    required this.message,
    this.tone = DaywellStatusTone.info,
    this.icon,
    this.actionLabel,
    this.onAction,
    this.onDismiss,
    this.semanticLabel,
  });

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

  @override
  Widget build(BuildContext context) {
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
    final DaywellStatusTonePalette palette =
        DaywellStatusTonePalette.resolve(context, tone);

    final Color iconForeground = tone == DaywellStatusTone.error
        ? semantic.destructive
        : palette.foreground;
    final bool hasAction = actionLabel != null &&
        actionLabel!.trim().isNotEmpty &&
        onAction != null;
    final String effectiveAnnouncement =
        semanticLabel ?? '${palette.semanticPrefix}: $message';

    final Widget messageContent = Semantics(
      label: effectiveAnnouncement,
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 28.0,
            height: 28.0,
            decoration: BoxDecoration(
              color: palette.background,
              borderRadius: BorderRadius.circular(metrics.smallRadius),
              border: Border.all(color: palette.border, width: hairline),
            ),
            alignment: Alignment.center,
            child: Icon(
              icon ?? _defaultIconForTone(),
              size: DaywellIconSize.compact,
              color: iconForeground,
            ),
          ),
          SizedBox(width: metrics.spacingCompact),
          Expanded(
            child: Text(
              message,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: DaywellTypography.subhead(
                color: semantic.labelPrimary,
              ).copyWith(inherit: false),
            ),
          ),
        ],
      ),
    );

    final Widget? actionButton = hasAction
        ? DaywellButton.finance(
            label: actionLabel!,
            variant: DaywellFinanceButtonVariant.plain,
            size: DaywellFinanceButtonSize.small,
            onPressed: onAction,
          )
        : null;

    final Widget? dismissButton = onDismiss != null
        ? DaywellIconButton(
            icon: DaywellIcons.close,
            tooltip: 'Dismiss',
            iconSize: DaywellIconSize.sm,
            foregroundColor: semantic.labelSecondary,
            onPressed: onDismiss,
          )
        : null;

    final Widget body = LayoutBuilder(
      builder: (BuildContext layoutCtx, BoxConstraints constraints) {
        final double textScale = MediaQuery.textScalerOf(layoutCtx).scale(1.0);
        final bool compactStack = hasAction &&
            (!constraints.hasBoundedWidth ||
                constraints.maxWidth < 300.0 ||
                textScale >= 1.6);

        if (compactStack) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: messageContent),
                  if (dismissButton != null) dismissButton,
                ],
              ),
              SizedBox(height: metrics.spacingXs),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: actionButton,
              ),
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: messageContent),
            if (actionButton != null) ...[
              SizedBox(width: metrics.spacingSm),
              actionButton,
            ],
            if (dismissButton != null) dismissButton,
          ],
        );
      },
    );

    final Widget card = Semantics(
      liveRegion: true,
      container: true,
      explicitChildNodes: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: semantic.groupedElevatedBackground,
          borderRadius: BorderRadius.circular(metrics.cardRadius),
          border: Border.all(color: semantic.separator, width: hairline),
          boxShadow: metrics.floatingShadow,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            metrics.spacingCompact,
            metrics.spacingSm,
            (hasAction || onDismiss != null)
                ? metrics.spacingXs
                : metrics.spacingCompact,
            metrics.spacingSm,
          ),
          child: body,
        ),
      ),
    );

    return alreadyScoped ? card : Theme(data: financeTheme, child: card);
  }
}

/// Finance-scoped snackbar/toast presenter resolving the nearest
/// [ScaffoldMessenger] (preserving [FinanceView]'s Finance-local messenger or
/// root modal messenger) without modifying global [DaywellTheme] snackbars.
class DaywellFinanceFeedback {
  const DaywellFinanceFeedback._();

  /// Shows a semantic Finance feedback [SnackBar] and returns its
  /// [ScaffoldFeatureController] when a [ScaffoldMessenger] is available.
  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? show(
    BuildContext context, {
    required String message,
    DaywellStatusTone tone = DaywellStatusTone.info,
    IconData? icon,
    Duration duration = const Duration(seconds: 4),
    bool clearCurrent = false,
    bool hideCurrent = false,
    String? actionLabel,
    VoidCallback? onAction,
    bool showDismiss = false,
    String? semanticLabel,
  }) {
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return null;
    if (clearCurrent) {
      messenger.clearSnackBars();
    } else if (hideCurrent) {
      messenger.hideCurrentSnackBar();
    }

    final ThemeData financeTheme = DaywellFinanceTheme.fromContext(context);
    final DaywellLayoutMetrics metrics =
        financeTheme.extension<DaywellLayoutMetrics>() ??
            context.daywellMetrics;

    return messenger.showSnackBar(
      SnackBar(
        duration: duration,
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.transparent,
        elevation: 0.0,
        padding: EdgeInsets.zero,
        margin: EdgeInsets.fromLTRB(
          metrics.screenMarginHorizontal,
          metrics.spacingSm,
          metrics.screenMarginHorizontal,
          metrics.spacingMd,
        ),
        content: Theme(
          data: financeTheme,
          child: DaywellFinanceFeedbackToast(
            message: message,
            tone: tone,
            icon: icon,
            actionLabel: actionLabel,
            onAction: onAction != null
                ? () {
                    messenger.hideCurrentSnackBar(
                      reason: SnackBarClosedReason.action,
                    );
                    onAction();
                  }
                : null,
            onDismiss: showDismiss
                ? () => messenger.hideCurrentSnackBar(
                      reason: SnackBarClosedReason.dismiss,
                    )
                : null,
            semanticLabel: semanticLabel,
          ),
        ),
      ),
    );
  }

  /// Shows a success confirmation toast inside Finance.
  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? success(
    BuildContext context, {
    required String message,
    Duration duration = const Duration(seconds: 3),
    bool clearCurrent = false,
    bool hideCurrent = false,
    String? actionLabel,
    VoidCallback? onAction,
    bool showDismiss = false,
  }) {
    return show(
      context,
      message: message,
      tone: DaywellStatusTone.success,
      duration: duration,
      clearCurrent: clearCurrent,
      hideCurrent: hideCurrent,
      actionLabel: actionLabel,
      onAction: onAction,
      showDismiss: showDismiss,
    );
  }

  /// Shows an informational toast inside Finance.
  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? info(
    BuildContext context, {
    required String message,
    Duration duration = const Duration(seconds: 4),
    bool clearCurrent = false,
    bool hideCurrent = false,
    String? actionLabel,
    VoidCallback? onAction,
    bool showDismiss = false,
  }) {
    return show(
      context,
      message: message,
      tone: DaywellStatusTone.info,
      duration: duration,
      clearCurrent: clearCurrent,
      hideCurrent: hideCurrent,
      actionLabel: actionLabel,
      onAction: onAction,
      showDismiss: showDismiss,
    );
  }

  /// Shows a warning toast inside Finance.
  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? warning(
    BuildContext context, {
    required String message,
    Duration duration = const Duration(seconds: 4),
    bool clearCurrent = false,
    bool hideCurrent = false,
    String? actionLabel,
    VoidCallback? onAction,
    bool showDismiss = false,
  }) {
    return show(
      context,
      message: message,
      tone: DaywellStatusTone.warning,
      duration: duration,
      clearCurrent: clearCurrent,
      hideCurrent: hideCurrent,
      actionLabel: actionLabel,
      onAction: onAction,
      showDismiss: showDismiss,
    );
  }

  /// Shows an error toast inside Finance.
  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? error(
    BuildContext context, {
    required String message,
    Duration duration = const Duration(seconds: 5),
    bool clearCurrent = false,
    bool hideCurrent = false,
    String? actionLabel,
    VoidCallback? onAction,
    bool showDismiss = true,
  }) {
    return show(
      context,
      message: message,
      tone: DaywellStatusTone.error,
      duration: duration,
      clearCurrent: clearCurrent,
      hideCurrent: hideCurrent,
      actionLabel: actionLabel,
      onAction: onAction,
      showDismiss: showDismiss,
    );
  }
}
