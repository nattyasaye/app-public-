import 'package:flutter/material.dart';

import '../cards/daywell_empty_state.dart';
import '../constants/daywell_icons.dart';
import '../feedback/daywell_status_banner.dart';
import '../feedback/daywell_status_tone.dart';
import '../indicators/daywell_loading_indicator.dart';
import 'daywell_error_state.dart';

/// Explicit view states supported by [DaywellContentState].
enum DaywellContentStatus {
  loading,
  empty,
  error,
  content,
}

/// Composed content-state shell switching cleanly between loading, empty,
/// error-with-retry, and loaded content without owning async or domain state.
///
/// Use [DaywellContentState.finance] for Stage 3.7 Finance-scoped state
/// presentation built on [DaywellLoadingIndicator.finance],
/// [DaywellEmptyState.finance], and [DaywellErrorState.finance] while keeping
/// non-Finance defaults unchanged.
class DaywellContentState extends StatelessWidget {
  final DaywellContentStatus status;
  final Widget? child;
  final WidgetBuilder? contentBuilder;

  final String? loadingLabel;
  final String? loadingSubtitle;
  final bool inlineLoading;

  final IconData? emptyIcon;
  final String emptyMessage;
  final String? emptySubtitle;
  final String? emptyActionLabel;
  final VoidCallback? onEmptyAction;
  final IconData? emptyActionIcon;
  final String? emptySecondaryActionLabel;
  final VoidCallback? onEmptySecondaryAction;
  final bool compactEmpty;

  final String? errorTitle;
  final String errorMessage;
  final IconData? errorIcon;
  final bool showErrorIcon;
  final String retryLabel;
  final VoidCallback? onRetry;
  final String? errorSecondaryActionLabel;
  final VoidCallback? onErrorSecondaryAction;
  final bool compactError;

  final EdgeInsetsGeometry? statePadding;
  final bool _useFinanceStyle;

  const DaywellContentState({
    super.key,
    required this.status,
    this.child,
    this.contentBuilder,
    this.loadingLabel,
    this.inlineLoading = false,
    IconData this.emptyIcon = Icons.inbox_outlined,
    this.emptyMessage = 'Nothing to show yet',
    this.emptySubtitle,
    this.emptyActionLabel,
    this.onEmptyAction,
    this.errorTitle,
    this.errorMessage = 'Something went wrong.',
    this.retryLabel = 'Retry',
    this.onRetry,
    this.statePadding,
  })  : loadingSubtitle = null,
        emptyActionIcon = null,
        emptySecondaryActionLabel = null,
        onEmptySecondaryAction = null,
        compactEmpty = false,
        errorIcon = null,
        showErrorIcon = true,
        errorSecondaryActionLabel = null,
        onErrorSecondaryAction = null,
        compactError = false,
        _useFinanceStyle = false;

  /// Creates a Finance-scoped content-state shell using Stage 3.7
  /// [DaywellLoadingIndicator.finance], [DaywellEmptyState.finance], and
  /// [DaywellErrorState.finance].
  const DaywellContentState.finance({
    super.key,
    required this.status,
    this.child,
    this.contentBuilder,
    this.loadingLabel,
    this.loadingSubtitle,
    this.inlineLoading = false,
    this.emptyIcon,
    this.emptyMessage = 'Nothing to show yet',
    this.emptySubtitle,
    this.emptyActionLabel,
    this.onEmptyAction,
    this.emptyActionIcon,
    this.emptySecondaryActionLabel,
    this.onEmptySecondaryAction,
    this.compactEmpty = false,
    this.errorTitle,
    this.errorMessage = DaywellErrorState.defaultUserSafeMessage,
    this.errorIcon,
    this.showErrorIcon = true,
    this.retryLabel = 'Retry',
    this.onRetry,
    this.errorSecondaryActionLabel,
    this.onErrorSecondaryAction,
    this.compactError = false,
    this.statePadding,
  }) : _useFinanceStyle = true;

  Widget _wrapStatePadding(Widget widget) {
    if (statePadding == null) {
      return widget;
    }
    return Padding(padding: statePadding!, child: widget);
  }

  @override
  Widget build(BuildContext context) {
    if (_useFinanceStyle) {
      return _buildFinanceState(context);
    }
    return _buildStandardState(context);
  }

  Widget _buildStandardState(BuildContext context) {
    switch (status) {
      case DaywellContentStatus.loading:
        return _wrapStatePadding(
          DaywellLoadingIndicator(
            label: loadingLabel,
            inline: inlineLoading,
          ),
        );
      case DaywellContentStatus.empty:
        final hasEmptyAction = onEmptyAction != null &&
            emptyActionLabel != null &&
            emptyActionLabel!.trim().isNotEmpty;
        return _wrapStatePadding(
          DaywellEmptyState(
            icon: emptyIcon ?? Icons.inbox_outlined,
            message: emptyMessage,
            subtitle: emptySubtitle,
            actionLabel: hasEmptyAction ? emptyActionLabel : null,
            onActionPressed: hasEmptyAction ? onEmptyAction : null,
          ),
        );
      case DaywellContentStatus.error:
        final hasRetryAction = onRetry != null && retryLabel.trim().isNotEmpty;
        return _wrapStatePadding(
          DaywellStatusBanner(
            title: errorTitle,
            message: errorMessage,
            tone: DaywellStatusTone.error,
            actionLabel: hasRetryAction ? retryLabel : null,
            onActionPressed: hasRetryAction ? onRetry : null,
          ),
        );
      case DaywellContentStatus.content:
        if (contentBuilder != null) {
          return contentBuilder!(context);
        }
        return child ?? const SizedBox.shrink();
    }
  }

  Widget _buildFinanceState(BuildContext context) {
    switch (status) {
      case DaywellContentStatus.loading:
        return _wrapStatePadding(
          DaywellLoadingIndicator.finance(
            label: loadingLabel,
            subtitle: loadingSubtitle,
            presentation: inlineLoading
                ? DaywellFinanceLoadingPresentation.inline
                : DaywellFinanceLoadingPresentation.fullContent,
          ),
        );
      case DaywellContentStatus.empty:
        final bool hasEmptyAction = onEmptyAction != null &&
            emptyActionLabel != null &&
            emptyActionLabel!.trim().isNotEmpty;
        final bool hasSecondary = onEmptySecondaryAction != null &&
            emptySecondaryActionLabel != null &&
            emptySecondaryActionLabel!.trim().isNotEmpty;
        return _wrapStatePadding(
          DaywellEmptyState.finance(
            icon: emptyIcon,
            message: emptyMessage,
            subtitle: emptySubtitle,
            actionLabel: hasEmptyAction ? emptyActionLabel : null,
            onActionPressed: hasEmptyAction ? onEmptyAction : null,
            actionIcon: emptyActionIcon,
            secondaryActionLabel:
                hasSecondary ? emptySecondaryActionLabel : null,
            onSecondaryActionPressed:
                hasSecondary ? onEmptySecondaryAction : null,
            compact: compactEmpty,
          ),
        );
      case DaywellContentStatus.error:
        final bool hasRetryAction =
            onRetry != null && retryLabel.trim().isNotEmpty;
        final bool hasSecondary = onErrorSecondaryAction != null &&
            errorSecondaryActionLabel != null &&
            errorSecondaryActionLabel!.trim().isNotEmpty;
        return _wrapStatePadding(
          DaywellErrorState.finance(
            title: errorTitle ?? 'Unable to Load',
            message: errorMessage,
            icon: errorIcon ?? DaywellIcons.error,
            showIcon: showErrorIcon,
            retryLabel: hasRetryAction ? retryLabel : '',
            onRetry: hasRetryAction ? onRetry : null,
            secondaryActionLabel:
                hasSecondary ? errorSecondaryActionLabel : null,
            onSecondaryAction: hasSecondary ? onErrorSecondaryAction : null,
            compact: compactError,
          ),
        );
      case DaywellContentStatus.content:
        if (contentBuilder != null) {
          return contentBuilder!(context);
        }
        return child ?? const SizedBox.shrink();
    }
  }
}
