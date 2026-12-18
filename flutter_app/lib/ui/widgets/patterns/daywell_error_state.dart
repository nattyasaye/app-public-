import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../buttons/daywell_button.dart';
import '../constants/daywell_icon_size.dart';
import '../constants/daywell_icons.dart';
import '../feedback/daywell_status_tone.dart';

/// Reusable recoverable/non-recoverable error-state component cleanly separated
/// from empty states.
///
/// Use [DaywellErrorState.finance] for Stage 3.7 Finance-scoped inline/section
/// or full-content error views consuming [DaywellFinanceTheme] tokens,
/// DPR-aware hairlines, and [DaywellButton.finance] actions while keeping
/// internal exceptions, SQL details, and stack traces out of user-facing copy.
class DaywellErrorState extends StatelessWidget {
  static const String defaultUserSafeMessage =
      'Something went wrong while loading this view. Please try again.';

  final String title;
  final String? message;
  final IconData? icon;
  final bool showIcon;
  final String retryLabel;
  final VoidCallback? onRetry;
  final IconData? retryIcon;
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;
  final VoidCallback? onDismiss;
  final bool compact;
  final bool grouped;
  final bool sanitizeMessage;
  final String? semanticLabel;
  final bool _useFinanceStyle;

  const DaywellErrorState({
    super.key,
    this.title = 'Unable to Load',
    this.message,
    this.icon,
    this.showIcon = true,
    this.retryLabel = 'Retry',
    this.onRetry,
    this.retryIcon,
    this.secondaryActionLabel,
    this.onSecondaryAction,
    this.onDismiss,
    this.compact = false,
    this.grouped = true,
    this.sanitizeMessage = true,
    this.semanticLabel,
  }) : _useFinanceStyle = false;

  /// Creates a Finance-scoped error state styled via [DaywellFinanceTheme]
  /// with optional Retry (only rendered when [onRetry] is provided), optional
  /// secondary action or dismiss button, compact/full-content variants, and
  /// safe internal-error sanitization.
  const DaywellErrorState.finance({
    super.key,
    this.title = 'Unable to Load',
    this.message,
    this.icon,
    this.showIcon = true,
    this.retryLabel = 'Retry',
    this.onRetry,
    this.retryIcon,
    this.secondaryActionLabel,
    this.onSecondaryAction,
    this.onDismiss,
    this.compact = false,
    this.grouped = true,
    this.sanitizeMessage = true,
    this.semanticLabel,
  }) : _useFinanceStyle = true;

  static final RegExp _stackFramePattern = RegExp(r'#\d+\s+\S');
  static final RegExp _fileLocationPattern = RegExp(
    r'(?:package:[^\s]+|dart:[a-z_]+|[^\s]+\.dart:\d+|file:///\S+|/(?:data|storage)/[^\s]+)',
    caseSensitive: false,
  );
  static final RegExp _sqlOrInternalPattern = RegExp(
    r'(?:SqliteException|SQLITE_|DatabaseException|DriftWrappedException|PlatformException\(|Null check operator|LateInitializationError|RangeError|NoSuchMethodError|AssertionError|TypeError|StateError|FileSystemException|SocketException|no such table|constraint failed|FOREIGN KEY|SELECT\s+.+\s+FROM\s+|INSERT\s+INTO\s+|UPDATE\s+.+\s+SET\s+|DELETE\s+FROM\s+|CREATE\s+TABLE\s+|Instance of )',
    caseSensitive: false,
  );

  /// Filters internal exceptions, stack traces, SQL fragments, and device
  /// paths into calm user-safe copy while preserving domain validation strings.
  static String sanitizeDisplayMessage(
    String? raw, {
    String fallback = defaultUserSafeMessage,
  }) {
    if (raw == null) {
      return fallback;
    }
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return fallback;
    }
    if (_stackFramePattern.hasMatch(trimmed) ||
        _fileLocationPattern.hasMatch(trimmed) ||
        _sqlOrInternalPattern.hasMatch(trimmed) ||
        trimmed.contains('\n#') ||
        trimmed.contains('Stack trace')) {
      return fallback;
    }

    String cleaned = trimmed;
    const List<String> wrapperPrefixes = <String>[
      'Bad state: ',
      'FormatException: ',
      'Exception: ',
    ];
    for (final String prefix in wrapperPrefixes) {
      if (cleaned.startsWith(prefix)) {
        cleaned = cleaned.substring(prefix.length).trim();
        break;
      }
    }

    if (cleaned.isEmpty ||
        _stackFramePattern.hasMatch(cleaned) ||
        _fileLocationPattern.hasMatch(cleaned) ||
        _sqlOrInternalPattern.hasMatch(cleaned)) {
      return fallback;
    }

    if (cleaned.length > 260) {
      return '${cleaned.substring(0, 257).trimRight()}...';
    }
    return cleaned;
  }

  @override
  Widget build(BuildContext context) {
    if (_useFinanceStyle) {
      return _buildFinanceErrorState(context);
    }
    return _buildStandardErrorState(context);
  }

  String? _resolvedMessage() {
    if (message == null || message!.trim().isEmpty) {
      return null;
    }
    if (!sanitizeMessage) {
      return message!.trim();
    }
    return sanitizeDisplayMessage(message);
  }

  Widget _buildStandardErrorState(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final palette = DaywellStatusTonePalette.resolve(
      context,
      DaywellStatusTone.error,
    );
    final String? displayMessage = _resolvedMessage();
    final bool hasRetry = onRetry != null && retryLabel.trim().isNotEmpty;
    final bool hasSecondary = onSecondaryAction != null &&
        secondaryActionLabel != null &&
        secondaryActionLabel!.trim().isNotEmpty;
    final IconData effectiveIcon = icon ?? DaywellIcons.error;
    final String effectiveSemantic = semanticLabel ??
        'Error: $title${displayMessage != null ? '. $displayMessage' : ''}';

    final Widget actions = (hasRetry || hasSecondary)
        ? Wrap(
            alignment: compact ? WrapAlignment.start : WrapAlignment.center,
            spacing: SharedDesignTokens.spacingSm,
            runSpacing: SharedDesignTokens.spacingSm,
            children: [
              if (hasRetry)
                DaywellButton(
                  label: retryLabel.trim(),
                  leadingIcon: retryIcon ?? DaywellIcons.refresh,
                  variant: DaywellButtonVariant.primary,
                  size: compact
                      ? DaywellButtonSize.compact
                      : DaywellButtonSize.regular,
                  onPressed: onRetry,
                ),
              if (hasSecondary)
                DaywellButton(
                  label: secondaryActionLabel!.trim(),
                  variant: DaywellButtonVariant.text,
                  size: compact
                      ? DaywellButtonSize.compact
                      : DaywellButtonSize.regular,
                  onPressed: onSecondaryAction,
                ),
            ],
          )
        : const SizedBox.shrink();

    if (compact) {
      return Semantics(
        container: true,
        explicitChildNodes: true,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
          decoration: BoxDecoration(
            color: palette.background,
            borderRadius: BorderRadius.circular(SharedDesignTokens.radiusMd),
            border: Border.all(color: palette.border, width: 1.0),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showIcon) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: ExcludeSemantics(
                    child: Icon(
                      effectiveIcon,
                      size: DaywellIconSize.md,
                      color: palette.foreground,
                    ),
                  ),
                ),
                const SizedBox(width: SharedDesignTokens.spacingCompact),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      label: effectiveSemantic,
                      excludeSemantics: true,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title.trim(),
                            style: textTheme.titleSmall?.copyWith(
                              color: palette.foreground,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (displayMessage != null) ...[
                            const SizedBox(
                              height: SharedDesignTokens.spacingXs,
                            ),
                            Text(
                              displayMessage,
                              style: textTheme.bodySmall?.copyWith(
                                color: palette.foreground,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (hasRetry || hasSecondary) ...[
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      actions,
                    ],
                  ],
                ),
              ),
              if (onDismiss != null)
                DaywellIconButton(
                  icon: DaywellIcons.close,
                  tooltip: 'Dismiss',
                  iconSize: DaywellIconSize.md,
                  foregroundColor: palette.foreground,
                  onPressed: onDismiss,
                ),
            ],
          ),
        ),
      );
    }

    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420.0),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SharedDesignTokens.spacingLg,
                vertical: SharedDesignTokens.spacingXl,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    label: effectiveSemantic,
                    excludeSemantics: true,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (showIcon) ...[
                          Icon(
                            effectiveIcon,
                            size: DaywellIconSize.xl,
                            color: palette.foreground,
                          ),
                          const SizedBox(
                            height: SharedDesignTokens.spacingCompact,
                          ),
                        ],
                        Text(
                          title.trim(),
                          textAlign: TextAlign.center,
                          style: textTheme.titleMedium?.copyWith(
                            color: semantic.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (displayMessage != null) ...[
                          const SizedBox(height: SharedDesignTokens.spacingSm),
                          Text(
                            displayMessage,
                            textAlign: TextAlign.center,
                            style: textTheme.bodySmall?.copyWith(
                              color: semantic.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (hasRetry || hasSecondary) ...[
                    const SizedBox(height: SharedDesignTokens.spacingMd),
                    actions,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFinanceErrorState(BuildContext context) {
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
        DaywellStatusTonePalette.resolveFromSemantic(
      semantic,
      DaywellStatusTone.error,
    );

    final String? displayMessage = _resolvedMessage();
    final bool hasRetry = onRetry != null && retryLabel.trim().isNotEmpty;
    final bool hasSecondary = onSecondaryAction != null &&
        secondaryActionLabel != null &&
        secondaryActionLabel!.trim().isNotEmpty;
    final IconData effectiveIcon = icon ?? DaywellIcons.error;
    final String effectiveSemantic = semanticLabel ??
        'Error: ${title.trim()}'
            '${displayMessage != null ? '. $displayMessage' : ''}';

    final DaywellFinanceButtonSize buttonSize = compact
        ? DaywellFinanceButtonSize.small
        : DaywellFinanceButtonSize.medium;

    final Widget? actions = (hasRetry || hasSecondary)
        ? Wrap(
            alignment: compact ? WrapAlignment.start : WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: metrics.spacingSm,
            runSpacing: metrics.spacingSm,
            children: [
              if (hasRetry)
                DaywellButton.finance(
                  label: retryLabel.trim(),
                  leadingIcon: retryIcon ?? DaywellIcons.refresh,
                  variant: DaywellFinanceButtonVariant.tinted,
                  size: buttonSize,
                  onPressed: onRetry,
                ),
              if (hasSecondary)
                DaywellButton.finance(
                  label: secondaryActionLabel!.trim(),
                  variant: DaywellFinanceButtonVariant.plain,
                  size: buttonSize,
                  onPressed: onSecondaryAction,
                ),
            ],
          )
        : null;

    Widget result;
    if (compact) {
      final Widget compactBody = Padding(
        padding: EdgeInsets.all(metrics.spacingCompact),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showIcon) ...[
              Padding(
                padding: EdgeInsets.only(top: metrics.spacingXxs),
                child: ExcludeSemantics(
                  child: Icon(
                    effectiveIcon,
                    size: DaywellIconSize.md,
                    color: palette.foreground,
                  ),
                ),
              ),
              SizedBox(width: metrics.spacingCompact),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    label: effectiveSemantic,
                    excludeSemantics: true,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title.trim(),
                          style: DaywellTypography.subhead(
                            color: palette.foreground,
                          ).copyWith(
                            fontWeight: FontWeight.w600,
                            inherit: false,
                          ),
                        ),
                        if (displayMessage != null) ...[
                          SizedBox(height: metrics.spacingXs),
                          Text(
                            displayMessage,
                            style: DaywellTypography.footnote(
                              color: palette.foreground,
                            ).copyWith(inherit: false),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (actions != null) ...[
                    SizedBox(height: metrics.spacingSm),
                    actions,
                  ],
                ],
              ),
            ),
            if (onDismiss != null)
              DaywellIconButton(
                icon: DaywellIcons.close,
                tooltip: 'Dismiss',
                iconSize: DaywellIconSize.md,
                foregroundColor: palette.foreground,
                onPressed: onDismiss,
              ),
          ],
        ),
      );

      result = Semantics(
        container: true,
        explicitChildNodes: true,
        child: grouped
            ? Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: palette.background,
                  borderRadius: BorderRadius.circular(metrics.cardRadius),
                  border: Border.all(
                    color: palette.border,
                    width: hairline,
                  ),
                ),
                child: compactBody,
              )
            : SizedBox(width: double.infinity, child: compactBody),
      );
    } else {
      final Widget innerColumn = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Semantics(
            label: effectiveSemantic,
            excludeSemantics: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (showIcon) ...[
                  Container(
                    width: DaywellIconSize.hero,
                    height: DaywellIconSize.hero,
                    decoration: BoxDecoration(
                      color: palette.background,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: palette.border,
                        width: hairline,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      effectiveIcon,
                      size: DaywellIconSize.lg,
                      color: palette.foreground,
                    ),
                  ),
                  SizedBox(height: metrics.spacingCompact),
                ],
                Text(
                  title.trim(),
                  textAlign: TextAlign.center,
                  style: DaywellTypography.headline(
                    color: semantic.labelPrimary,
                  ).copyWith(fontWeight: FontWeight.w600, inherit: false),
                ),
                if (displayMessage != null) ...[
                  SizedBox(height: metrics.spacingXs),
                  Text(
                    displayMessage,
                    textAlign: TextAlign.center,
                    style: DaywellTypography.footnote(
                      color: semantic.labelSecondary,
                    ).copyWith(inherit: false),
                  ),
                ],
              ],
            ),
          ),
          if (actions != null) ...[
            SizedBox(height: metrics.spacingMd),
            actions,
          ],
        ],
      );

      final Widget padded = Padding(
        padding: EdgeInsets.symmetric(
          horizontal: metrics.spacingLg,
          vertical: metrics.spacingXl,
        ),
        child: innerColumn,
      );

      result = Semantics(
        container: true,
        explicitChildNodes: true,
        child: Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420.0),
              child: grouped
                  ? Padding(
                      padding: EdgeInsets.all(metrics.spacingMd),
                      child: Container(
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: semantic.groupedSecondaryBackground,
                          borderRadius: BorderRadius.circular(
                            metrics.groupedSectionRadius,
                          ),
                          border: Border.all(
                            color: palette.border,
                            width: hairline,
                          ),
                        ),
                        child: padded,
                      ),
                    )
                  : padded,
            ),
          ),
        ),
      );
    }

    return alreadyScoped ? result : Theme(data: financeTheme, child: result);
  }
}
