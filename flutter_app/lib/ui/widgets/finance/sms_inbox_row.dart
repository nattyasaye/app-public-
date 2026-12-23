import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/theme/daywell_theme.dart';
import '../constants/daywell_icon_size.dart';
import '../constants/daywell_icons.dart';
import 'finance_shared_widgets.dart';

/// Compact two-line row used inside [DaywellGroupedSection.finance] on the
/// canonical SMS Inbox (Stage 2B, ADR-021).
///
/// Strictly avoids nested cards, repeated action buttons, and pill soup:
/// - Line 1: merchant/sender title + trailing tabular signed amount.
/// - Line 2: concise metadata or attention phrase + short date + chevron.
class SmsInboxRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final String? amountText;
  final Color? amountColor;
  final String? dateLabel;
  final Color? subtitleColor;
  final bool needsAttention;
  final Color? attentionDotColor;
  final bool isMuted;
  final bool showChevron;
  final String? semanticLabel;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Map<CustomSemanticsAction, VoidCallback>? customSemanticsActions;

  const SmsInboxRow({
    super.key,
    required this.title,
    required this.subtitle,
    this.amountText,
    this.amountColor,
    this.dateLabel,
    this.subtitleColor,
    this.needsAttention = false,
    this.attentionDotColor,
    this.isMuted = false,
    this.showChevron = true,
    this.semanticLabel,
    this.onTap,
    this.onLongPress,
    this.customSemanticsActions,
  });

  /// Formats a calm relative date label (`Today`, `Yesterday`, or `MMM d`)
  /// for compact inbox rows while full dual dates stay inside Review.
  static String formatShortDateLabel(
    CalendarDate? date, {
    CalendarDate? today,
  }) {
    if (date == null) return '';
    final now = today ?? EthiopiaClock.todayCivilDate();
    if (date.year == now.year &&
        date.month == now.month &&
        date.day == now.day) {
      return 'Today';
    }
    final dateDt = DateTime.utc(date.year, date.month, date.day);
    final nowDt = DateTime.utc(now.year, now.month, now.day);
    final diffDays = nowDt.difference(dateDt).inDays;
    if (diffDays == 1) return 'Yesterday';
    const months = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final monthName = (date.month >= 1 && date.month <= 12)
        ? months[date.month - 1]
        : '${date.month}';
    if (date.year == now.year) {
      return '$monthName ${date.day}';
    }
    return '$monthName ${date.day}, ${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    final Color titleColor =
        isMuted ? semantic.labelSecondary : semantic.labelPrimary;
    final Color resolvedSubtitleColor = subtitleColor ??
        (isMuted ? semantic.labelTertiary : semantic.labelSecondary);
    final Color resolvedAmountColor = amountColor ??
        (isMuted ? semantic.labelSecondary : semantic.labelPrimary);
    final Color resolvedDotColor = attentionDotColor ?? semantic.warning;

    final String a11yLabel = semanticLabel ??
        [
          title,
          if (amountText != null && amountText!.isNotEmpty) amountText!,
          if (subtitle.isNotEmpty) subtitle,
          if (dateLabel != null && dateLabel!.isNotEmpty) dateLabel!,
          if (needsAttention) 'Needs attention',
        ].join(', ');

    final Widget titleWidget = Row(
      children: [
        if (needsAttention) ...[
          ExcludeSemantics(
            child: Container(
              width: 7.0,
              height: 7.0,
              decoration: BoxDecoration(
                color: resolvedDotColor,
                shape: BoxShape.circle,
              ),
            ),
          ),
          SizedBox(width: metrics.spacingXs + 2.0),
        ],
        Expanded(
          child: Text(
            title,
            maxLines: textScale >= 1.5 ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: DaywellTypography.subhead(color: titleColor).copyWith(
              fontWeight: FontWeight.w600,
              inherit: false,
            ),
          ),
        ),
      ],
    );

    final Widget? amountWidget =
        (amountText != null && amountText!.trim().isNotEmpty)
            ? FinanceAmountText(
                text: amountText!,
                color: resolvedAmountColor,
                isProminent: false,
                isMuted: isMuted,
                textAlign: TextAlign.end,
              )
            : null;

    final String line2Meta = [
      if (subtitle.trim().isNotEmpty) subtitle.trim(),
      if (dateLabel != null && dateLabel!.trim().isNotEmpty) dateLabel!.trim(),
    ].join(' · ');

    return Semantics(
      button: onTap != null || onLongPress != null,
      enabled: onTap != null || onLongPress != null,
      label: a11yLabel,
      customSemanticsActions: customSemanticsActions,
      child: ExcludeSemantics(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            focusColor: semantic.tint.withValues(alpha: 0.10),
            hoverColor: semantic.tint.withValues(alpha: 0.05),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: metrics.twoLineRowMinHeight,
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: metrics.spacingMd,
                  vertical: metrics.spacingCompact,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final bool stackAmount = amountWidget != null &&
                        (constraints.maxWidth < 250.0 || textScale >= 1.6);

                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (stackAmount) ...[
                                titleWidget,
                                SizedBox(height: metrics.spacingXxs),
                                amountWidget,
                              ] else
                                Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: [
                                    Expanded(child: titleWidget),
                                    if (amountWidget != null) ...[
                                      SizedBox(width: metrics.spacingSm),
                                      amountWidget,
                                    ],
                                  ],
                                ),
                              if (line2Meta.isNotEmpty) ...[
                                SizedBox(height: metrics.spacingXxs + 1.0),
                                Text(
                                  line2Meta,
                                  maxLines: textScale >= 1.5 ? 2 : 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: DaywellTypography.footnote(
                                    color: resolvedSubtitleColor,
                                  ).copyWith(inherit: false),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (showChevron) ...[
                          SizedBox(width: metrics.spacingXs),
                          Icon(
                            DaywellIcons.chevronRight,
                            size: DaywellIconSize.sm,
                            color: semantic.labelQuaternary,
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
