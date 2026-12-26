import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../shared_ui_widgets.dart';

/// Compact bottom-left pill trigger for the in-app Daily Finance review
/// reminder (Stage C8.1). Remains visible and immediately tappable while the
/// 2-hour snooze is active so users can reopen the popover on demand.
class DailyFinanceReviewReminderPill extends StatelessWidget {
  static const Key pillKey = ValueKey<String>('tx_daily_review_pill');

  final bool isOpen;
  final bool isSnoozed;
  final bool needsReconfirmation;
  final DateTime? snoozedUntilUtc;
  final VoidCallback onPressed;

  const DailyFinanceReviewReminderPill({
    super.key,
    required this.isOpen,
    required this.isSnoozed,
    required this.needsReconfirmation,
    required this.onPressed,
    this.snoozedUntilUtc,
  });

  static String formatAddisTime(DateTime utcInstant) {
    final local = LocalDateTime.fromUtcInstant(utcInstant.toUtc());
    return local.timeOfDay.toIsoString();
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = DaywellHairline.of(context);
    final warningPalette = DaywellStatusTonePalette.resolveFromSemantic(
      semantic,
      DaywellStatusTone.warning,
    );

    final Color background = needsReconfirmation && !isSnoozed
        ? warningPalette.background
        : semantic.groupedElevatedBackground;
    final Color borderColor = isOpen
        ? semantic.tint
        : (needsReconfirmation && !isSnoozed
            ? warningPalette.border
            : semantic.separator);
    final Color foreground = needsReconfirmation && !isSnoozed
        ? warningPalette.foreground
        : (isSnoozed ? semantic.labelSecondary : semantic.labelPrimary);
    final Color iconColor = needsReconfirmation && !isSnoozed
        ? warningPalette.foreground
        : (isSnoozed ? semantic.labelSecondary : semantic.tint);

    final String label = needsReconfirmation ? 'Reconfirm' : 'Daily review';
    final String? snoozeTime =
        snoozedUntilUtc != null ? formatAddisTime(snoozedUntilUtc!) : null;
    final String semanticText = needsReconfirmation
        ? (isSnoozed && snoozeTime != null
            ? 'Daily Finance review needs reconfirmation, snoozed until '
                '$snoozeTime EAT. Double tap to open.'
            : 'Daily Finance review needs reconfirmation. Double tap to open.')
        : (isSnoozed && snoozeTime != null
            ? 'Daily Finance review snoozed until $snoozeTime EAT. '
                'Double tap to open.'
            : 'Daily Finance review ready. Double tap to open.');

    return Semantics(
      button: true,
      expanded: isOpen,
      label: semanticText,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: metrics.minTouchTarget,
          minWidth: metrics.minTouchTarget,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(metrics.pillRadius),
            border: Border.all(
              color: borderColor,
              width: isOpen ? 1.5 : hairline,
            ),
            boxShadow: metrics.floatingShadow,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: pillKey,
              onTap: onPressed,
              borderRadius: BorderRadius.circular(metrics.pillRadius),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: metrics.spacingCompact,
                  vertical: metrics.spacingSm,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      needsReconfirmation
                          ? DaywellIcons.warning
                          : DaywellIcons.eventAvailable,
                      size: DaywellIconSize.sm,
                      color: iconColor,
                    ),
                    SizedBox(width: metrics.spacingXs),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DaywellTypography.subhead(
                          color: foreground,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (!isSnoozed) ...[
                      SizedBox(width: metrics.spacingXs),
                      Container(
                        width: 6.0,
                        height: 6.0,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: needsReconfirmation
                              ? warningPalette.foreground
                              : semantic.tint,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Anchored popover presenting the Daily Finance review summary, keeping
/// pending SMS drafts strictly separate from posted transaction counts.
///
/// Confirming never approves SMS drafts, posts entries, or changes balances.
class DailyFinanceReviewPopover extends StatelessWidget {
  static const Key popoverKey = ValueKey<String>('tx_daily_review_popover');
  static const Key confirmButtonKey =
      ValueKey<String>('tx_daily_review_confirm_btn');
  static const Key remindLaterButtonKey =
      ValueKey<String>('tx_daily_review_remind_later_btn');
  static const Key viewTodayButtonKey =
      ValueKey<String>('tx_daily_review_view_today_btn');
  static const Key openSmsButtonKey =
      ValueKey<String>('tx_daily_review_open_sms_btn');
  static const Key closeButtonKey =
      ValueKey<String>('tx_daily_review_close_btn');

  final int postedTransactionCount;
  final int pendingSmsCount;
  final bool needsReconfirmation;
  final bool isSnoozed;
  final DateTime? snoozedUntilUtc;
  final bool isSaving;
  final bool isShowingTodayFilter;
  final String? errorMessage;
  final VoidCallback onConfirm;
  final VoidCallback onRemindLater;
  final VoidCallback onClose;
  final VoidCallback? onFilterToday;
  final VoidCallback? onOpenSmsDrafts;

  const DailyFinanceReviewPopover({
    super.key,
    required this.postedTransactionCount,
    required this.pendingSmsCount,
    required this.needsReconfirmation,
    required this.isSnoozed,
    required this.isSaving,
    required this.isShowingTodayFilter,
    required this.onConfirm,
    required this.onRemindLater,
    required this.onClose,
    this.snoozedUntilUtc,
    this.errorMessage,
    this.onFilterToday,
    this.onOpenSmsDrafts,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = DaywellHairline.of(context);
    final warningPalette = DaywellStatusTonePalette.resolveFromSemantic(
      semantic,
      DaywellStatusTone.warning,
    );

    final String title = needsReconfirmation
        ? 'Ledger changed today'
        : 'Daily Finance review';
    final String postedSummary = postedTransactionCount == 0
        ? 'No posted transactions today'
        : (postedTransactionCount == 1
            ? '1 posted transaction today'
            : '$postedTransactionCount posted transactions today');
    final String guidance = needsReconfirmation
        ? 'Today changed after your last confirmation. Review and confirm '
            'again; balances stay unchanged.'
        : (postedTransactionCount == 0
            ? 'Confirm when today had no posted activity. '
                'Balances stay unchanged.'
            : 'Confirm after reviewing posted activity. '
                'Balances stay unchanged.');
    final String confirmLabel = needsReconfirmation
        ? 'Reconfirm'
        : (postedTransactionCount == 0 ? 'Confirm none' : 'Confirm');
    final String? snoozeTimeLabel = isSnoozed && snoozedUntilUtc != null
        ? DailyFinanceReviewReminderPill.formatAddisTime(snoozedUntilUtc!)
        : null;
    final String? snoozeCaption = snoozeTimeLabel != null
        ? 'Snoozed until $snoozeTimeLabel · Africa/Addis_Ababa'
        : null;

    return Semantics(
      container: true,
      liveRegion: false,
      label: title,
      child: DecoratedBox(
        key: popoverKey,
        decoration: BoxDecoration(
          color: semantic.groupedElevatedBackground,
          borderRadius: BorderRadius.circular(metrics.cardRadius),
          border: Border.all(
            color: needsReconfirmation
                ? warningPalette.border
                : semantic.separator,
            width: hairline,
          ),
          boxShadow: metrics.floatingShadow,
        ),
        child: Padding(
          padding: EdgeInsets.all(metrics.spacingMd),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.only(top: metrics.spacingXxs),
                    child: Icon(
                      needsReconfirmation
                          ? DaywellIcons.warning
                          : DaywellIcons.eventAvailable,
                      size: DaywellIconSize.md,
                      color: needsReconfirmation
                          ? warningPalette.foreground
                          : semantic.tint,
                    ),
                  ),
                  SizedBox(width: metrics.spacingSm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: DaywellTypography.headline(
                            color: semantic.labelPrimary,
                          ).copyWith(fontWeight: FontWeight.w600),
                        ),
                        SizedBox(height: metrics.spacingXxs),
                        Text(
                          postedSummary,
                          style: DaywellTypography.subhead(
                            color: semantic.labelPrimary,
                          ).copyWith(fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                  DaywellIconButton(
                    key: closeButtonKey,
                    icon: DaywellIcons.close,
                    tooltip: 'Close review popover',
                    semanticLabel: 'Close Daily Finance review popover',
                    iconSize: DaywellIconSize.sm,
                    foregroundColor: semantic.labelSecondary,
                    onPressed: onClose,
                  ),
                ],
              ),
              SizedBox(height: metrics.spacingXs),
              Text(
                guidance,
                style: DaywellTypography.footnote(
                  color: semantic.labelSecondary,
                ),
              ),
              if (snoozeCaption != null) ...[
                SizedBox(height: metrics.spacingXs),
                Row(
                  children: [
                    Icon(
                      DaywellIcons.time,
                      size: DaywellIconSize.xs,
                      color: semantic.labelTertiary,
                    ),
                    SizedBox(width: metrics.spacingXxs),
                    Expanded(
                      child: Text(
                        snoozeCaption,
                        style: DaywellTypography.caption1(
                          color: semantic.labelTertiary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (pendingSmsCount > 0) ...[
                SizedBox(height: metrics.spacingSm),
                ColoredBox(
                  color: semantic.separator.withValues(alpha: 0.72),
                  child: SizedBox(
                    height: hairline,
                    width: double.infinity,
                  ),
                ),
                SizedBox(height: metrics.spacingXs),
                _PendingSmsNoticeRow(
                  pendingSmsCount: pendingSmsCount,
                  onOpenSmsDrafts: onOpenSmsDrafts,
                ),
              ],
              if (errorMessage != null && errorMessage!.trim().isNotEmpty) ...[
                SizedBox(height: metrics.spacingSm),
                DaywellStatusBanner.financeCompact(
                  tone: DaywellStatusTone.error,
                  message: errorMessage!,
                ),
              ],
              SizedBox(height: metrics.spacingCompact),
              Wrap(
                spacing: metrics.spacingSm,
                runSpacing: metrics.spacingXs,
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (!isShowingTodayFilter && onFilterToday != null)
                    DaywellButton.finance(
                      key: viewTodayButtonKey,
                      label: 'Today',
                      variant: DaywellFinanceButtonVariant.plain,
                      size: DaywellFinanceButtonSize.small,
                      enabled: !isSaving,
                      onPressed: onFilterToday,
                    ),
                  DaywellButton.finance(
                    key: remindLaterButtonKey,
                    label: 'Remind later',
                    variant: DaywellFinanceButtonVariant.gray,
                    size: DaywellFinanceButtonSize.small,
                    enabled: !isSaving,
                    onPressed: onRemindLater,
                  ),
                  DaywellButton.finance(
                    key: confirmButtonKey,
                    label: confirmLabel,
                    variant: DaywellFinanceButtonVariant.filled,
                    size: DaywellFinanceButtonSize.small,
                    isLoading: isSaving,
                    enabled: !isSaving,
                    onPressed: onConfirm,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PendingSmsNoticeRow extends StatelessWidget {
  final int pendingSmsCount;
  final VoidCallback? onOpenSmsDrafts;

  const _PendingSmsNoticeRow({
    required this.pendingSmsCount,
    this.onOpenSmsDrafts,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final String headline = '$pendingSmsCount SMS awaiting review';
    const String subtitle = 'Not posted · excluded from balance';

    final Widget rowContent = Row(
      children: [
        Icon(
          DaywellIcons.sms,
          size: DaywellIconSize.sm,
          color: semantic.labelSecondary,
        ),
        SizedBox(width: metrics.spacingSm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                headline,
                style: DaywellTypography.footnote(
                  color: semantic.labelPrimary,
                ).copyWith(fontWeight: FontWeight.w600),
              ),
              Text(
                subtitle,
                style: DaywellTypography.caption1(
                  color: semantic.labelSecondary,
                ),
              ),
            ],
          ),
        ),
        if (onOpenSmsDrafts != null) ...[
          SizedBox(width: metrics.spacingXs),
          Icon(
            DaywellIcons.chevronRight,
            size: DaywellIconSize.sm,
            color: semantic.labelTertiary,
          ),
        ],
      ],
    );

    if (onOpenSmsDrafts == null) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: metrics.spacingXxs),
        child: rowContent,
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: DailyFinanceReviewPopover.openSmsButtonKey,
          onTap: onOpenSmsDrafts,
          borderRadius: BorderRadius.circular(metrics.smallRadius),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: metrics.spacingXxs,
              vertical: metrics.spacingXs,
            ),
            child: rowContent,
          ),
        ),
      ),
    );
  }
}
