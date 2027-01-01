import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../shared_ui_widgets.dart';

/// Compact Dashboard entry summary card that opens the dedicated
/// [DailyRhythmScreen] on tap.
///
/// Displays today's progress, overall status, current streak, and a clear
/// navigation affordance without duplicating full check-in controls or history.
class DailyRhythmDashboardSummaryCard extends StatelessWidget {
  final DailyRhythmDashboardOverview? overview;
  final bool isLoading;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final VoidCallback onOpenDailyRhythm;

  const DailyRhythmDashboardSummaryCard({
    super.key,
    required this.overview,
    this.isLoading = false,
    this.errorMessage,
    this.onRetry,
    required this.onOpenDailyRhythm,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hairline = context.daywellHairline;
    final current = overview;
    final hasCachedError =
        errorMessage != null && errorMessage!.trim().isNotEmpty;

    if (isLoading && current == null) {
      return DaywellCard(
        color: semantic.groupedSecondaryBackground,
        borderColor: semantic.separator.withValues(alpha: isDark ? 0.85 : 0.7),
        borderWidth: hairline,
        borderRadius: SharedDesignTokens.radiusLg,
        padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
        child: const DaywellLoadingIndicator(label: 'Loading Daily Rhythm...'),
      );
    }

    if (errorMessage != null && current == null) {
      return DaywellCard(
        color: semantic.groupedSecondaryBackground,
        borderColor: semantic.separator.withValues(alpha: isDark ? 0.85 : 0.7),
        borderWidth: hairline,
        borderRadius: SharedDesignTokens.radiusLg,
        padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
        child: DaywellStatusBanner(
          tone: DaywellStatusTone.error,
          title: 'Unable to load Daily Rhythm',
          message: errorMessage!,
          actionLabel: onRetry != null ? 'Retry' : null,
          onActionPressed: onRetry,
        ),
      );
    }

    if (current == null) {
      return const SizedBox.shrink();
    }

    final DaywellStatusTone tone = current.isDayQualified
        ? DaywellStatusTone.success
        : current.financeNeedsReconfirmation
            ? DaywellStatusTone.warning
            : DaywellStatusTone.info;

    final bool hasPartialFaith = current.bibleStudyDone || current.prayerDone;
    final String statusLabel = current.isDayQualified
        ? 'Qualified'
        : current.financeNeedsReconfirmation
            ? 'Needs reconfirmation'
            : (current.completedResponsibilities == 0 && !hasPartialFaith)
                ? 'Not started'
                : 'In progress';

    final String streakText = current.currentStreak == 1
        ? '1-day streak'
        : '${current.currentStreak}-day streak';

    final double progress = (current.completedResponsibilities /
            current.totalResponsibilities.clamp(1, 3))
        .clamp(0.0, 1.0);

    final String semanticSummary = [
      'Daily Rhythm',
      statusLabel,
      '${current.completedResponsibilities} of '
          '${current.totalResponsibilities} complete today',
      streakText,
      if (current.provisionalFreezeActive) 'Provisional freeze active',
      'Open Daily Rhythm details',
    ].join('. ');

    final Color iconColor = current.isDayQualified
        ? semantic.success
        : current.financeNeedsReconfirmation
            ? semantic.warning
            : current.provisionalFreezeActive
                ? semantic.info
                : colorScheme.primary;

    final IconData leadingIcon = current.isDayQualified
        ? Icons.verified_rounded
        : current.provisionalFreezeActive
            ? Icons.ac_unit_rounded
            : Icons.local_fire_department_outlined;

    final Widget summaryBody = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: isDark ? 0.16 : 0.1),
                shape: BoxShape.circle,
              ),
              child: Center(
                child: Icon(
                  leadingIcon,
                  size: DaywellIconSize.md,
                  color: iconColor,
                ),
              ),
            ),
            const SizedBox(width: SharedDesignTokens.spacingCompact),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Daily Rhythm',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: semantic.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: SharedDesignTokens.spacingXs,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        streakText,
                        style: DaywellTypography.withTabularFigures(
                          textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: semantic.textSecondary,
                              ) ??
                              DaywellTypography.footnote(
                                color: semantic.textSecondary,
                              ),
                        ),
                      ),
                      Text(
                        '· $statusLabel',
                        style: textTheme.bodySmall?.copyWith(
                          color: current.isDayQualified
                              ? semantic.success
                              : current.financeNeedsReconfirmation
                                  ? semantic.warning
                                  : semantic.textMuted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (current.provisionalFreezeActive)
                        Text(
                          '· Provisional freeze active',
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.info,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: SharedDesignTokens.spacingSm),
            Text(
              '${current.completedResponsibilities}/'
              '${current.totalResponsibilities}',
              style: DaywellTypography.withTabularFigures(
                textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: current.isDayQualified
                          ? semantic.success
                          : semantic.textPrimary,
                    ) ??
                    DaywellTypography.subhead(
                      color: semantic.textPrimary,
                    ),
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.chevron_right_rounded,
              size: DaywellIconSize.md,
              color: semantic.textMuted,
            ),
          ],
        ),
        const SizedBox(height: SharedDesignTokens.spacingCompact),
        DaywellProgressBar(
          value: progress,
          tone: tone,
          minHeight: 5.0,
          semanticLabel: '${current.completedResponsibilities} of '
              '${current.totalResponsibilities} daily requirements done',
        ),
      ],
    );

    if (!hasCachedError) {
      return DaywellCard(
        key: const ValueKey<String>('daily_rhythm_dashboard_summary_card'),
        color: semantic.groupedSecondaryBackground,
        borderColor: semantic.separator.withValues(alpha: isDark ? 0.85 : 0.7),
        borderWidth: hairline,
        borderRadius: SharedDesignTokens.radiusLg,
        padding: const EdgeInsets.symmetric(
          horizontal: SharedDesignTokens.spacingMd,
          vertical: SharedDesignTokens.spacingCompact,
        ),
        semanticLabel: semanticSummary,
        onTap: onOpenDailyRhythm,
        child: ExcludeSemantics(child: summaryBody),
      );
    }

    return DaywellCard(
      key: const ValueKey<String>('daily_rhythm_dashboard_summary_card'),
      color: semantic.groupedSecondaryBackground,
      borderColor: semantic.separator.withValues(alpha: isDark ? 0.85 : 0.7),
      borderWidth: hairline,
      borderRadius: SharedDesignTokens.radiusLg,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            button: true,
            label: semanticSummary,
            excludeSemantics: true,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onOpenDailyRhythm,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    SharedDesignTokens.spacingMd,
                    SharedDesignTokens.spacingCompact,
                    SharedDesignTokens.spacingMd,
                    SharedDesignTokens.spacingSm,
                  ),
                  child: summaryBody,
                ),
              ),
            ),
          ),
          Divider(
            height: hairline,
            thickness: hairline,
            color: semantic.separator,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              SharedDesignTokens.spacingMd,
              SharedDesignTokens.spacingXxs,
              SharedDesignTokens.spacingSm,
              SharedDesignTokens.spacingXxs,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: DaywellIconSize.xs,
                  color: semantic.error,
                ),
                const SizedBox(width: SharedDesignTokens.spacingXs),
                Expanded(
                  child: Text(
                    errorMessage!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelSmall?.copyWith(
                      color: semantic.error,
                    ),
                  ),
                ),
                if (onRetry != null)
                  TextButton(
                    onPressed: onRetry,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: SharedDesignTokens.spacingSm,
                      ),
                    ),
                    child: const Text('Retry'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
