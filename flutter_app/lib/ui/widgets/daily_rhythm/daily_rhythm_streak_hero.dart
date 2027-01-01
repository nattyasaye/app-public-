import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../shared_ui_widgets.dart';

/// Hero overview for the dedicated Daily Rhythm screen.
///
/// Highlights the active streak as the primary visual focus, presents best
/// streak and freeze reserve as quiet supporting metadata, and preserves
/// provisional freeze protection communication.
class DailyRhythmStreakHero extends StatelessWidget {
  final DailyRhythmDashboardOverview overview;

  const DailyRhythmStreakHero({
    super.key,
    required this.overview,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hairline = context.daywellHairline;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final transitionDuration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 220);

    final DaywellStatusTone tone = overview.isDayQualified
        ? DaywellStatusTone.success
        : overview.financeNeedsReconfirmation
            ? DaywellStatusTone.warning
            : DaywellStatusTone.info;

    final double progress = (overview.completedResponsibilities /
            overview.totalResponsibilities.clamp(1, 3))
        .clamp(0.0, 1.0);

    final String dayWord = overview.currentStreak == 1 ? 'day' : 'days';
    final String bestLabel =
        overview.bestStreak == 1 ? '1 day' : '${overview.bestStreak} days';
    final String freezeLabel =
        '${overview.availableFreezes}/${overview.maxFreezes}';

    final String statusText = overview.isDayQualified
        ? 'Today is qualified'
        : overview.financeNeedsReconfirmation
            ? 'Finance needs reconfirmation today'
            : '${overview.completedResponsibilities} of '
                '${overview.totalResponsibilities} complete today';

    final String stateDescriptor = overview.isDayQualified
        ? 'Completed'
        : overview.provisionalFreezeActive
            ? 'Protected provisionally'
            : overview.currentStreak > 0
                ? 'Active streak'
                : 'Ready to start';

    final String heroSemanticSummary = [
      'Current streak: ${overview.currentStreak} $dayWord',
      stateDescriptor,
      statusText,
      'Best streak: $bestLabel',
      'Freezes available: ${overview.availableFreezes} of ${overview.maxFreezes}',
    ].join('. ');

    final Color accentColor = overview.isDayQualified
        ? semantic.success
        : overview.provisionalFreezeActive
            ? semantic.info
            : overview.currentStreak > 0
                ? colorScheme.primary
                : semantic.textMuted;

    final IconData statusIcon = overview.isDayQualified
        ? Icons.verified_rounded
        : overview.provisionalFreezeActive
            ? Icons.ac_unit_rounded
            : Icons.local_fire_department_outlined;

    final String statusIconKey = overview.isDayQualified
        ? 'qualified'
        : overview.provisionalFreezeActive
            ? 'protected'
            : 'active';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellCard(
          color: semantic.groupedSecondaryBackground,
          borderColor: semantic.separator.withValues(
            alpha: isDark ? 0.85 : 0.7,
          ),
          borderWidth: hairline,
          borderRadius: SharedDesignTokens.radiusXl,
          padding: const EdgeInsets.all(SharedDesignTokens.spacingLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                container: true,
                label: heroSemanticSummary,
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'CURRENT STREAK',
                                style: textTheme.labelSmall?.copyWith(
                                  color: semantic.textMuted,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.6,
                                ),
                              ),
                              const SizedBox(
                                height: SharedDesignTokens.spacingXs,
                              ),
                              Wrap(
                                crossAxisAlignment: WrapCrossAlignment.end,
                                spacing: SharedDesignTokens.spacingSm,
                                runSpacing: 2,
                                children: [
                                  Text(
                                    '${overview.currentStreak}',
                                    key: const ValueKey<String>(
                                      'daily_rhythm_hero_current_streak',
                                    ),
                                    style: DaywellTypography.withTabularFigures(
                                      (textTheme.displaySmall ??
                                              DaywellTypography.largeTitle(
                                                color: semantic.textPrimary,
                                              ))
                                          .copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: overview.currentStreak > 0
                                            ? accentColor
                                            : semantic.textPrimary,
                                        height: 1.05,
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Text(
                                      dayWord,
                                      style: textTheme.titleMedium?.copyWith(
                                        color: semantic.textSecondary,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: SharedDesignTokens.spacingSm),
                        AnimatedContainer(
                          duration: transitionDuration,
                          curve: Curves.easeOutCubic,
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: accentColor.withValues(
                              alpha: isDark ? 0.16 : 0.1,
                            ),
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: AnimatedSwitcher(
                              duration: transitionDuration,
                              child: Icon(
                                statusIcon,
                                key: ValueKey<String>(statusIconKey),
                                size: 26,
                                color: accentColor,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingMd),
                    DaywellProgressBar(
                      value: progress,
                      label: statusText,
                      valueText: '${overview.completedResponsibilities}/'
                          '${overview.totalResponsibilities}',
                      tone: tone,
                      minHeight: 7.0,
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingMd),
                    Divider(
                      height: hairline,
                      thickness: hairline,
                      color: semantic.separator,
                    ),
                    const SizedBox(height: SharedDesignTokens.spacingCompact),
                    Wrap(
                      spacing: SharedDesignTokens.spacingLg,
                      runSpacing: SharedDesignTokens.spacingSm,
                      children: [
                        _HeroMetric(
                          label: 'Best streak',
                          value: bestLabel,
                          valueKey: const ValueKey<String>(
                            'daily_rhythm_hero_best_streak',
                          ),
                        ),
                        _HeroMetric(
                          label: 'Freezes available',
                          value: freezeLabel,
                          icon: Icons.ac_unit_rounded,
                          iconColor: semantic.info,
                          valueKey: const ValueKey<String>(
                            'daily_rhythm_hero_freezes',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (overview.provisionalFreezeActive) ...[
          const SizedBox(height: SharedDesignTokens.spacingSm),
          DaywellStatusBanner(
            tone: DaywellStatusTone.info,
            icon: Icons.ac_unit_rounded,
            liveRegion: true,
            title: 'Provisional freeze active',
            message: overview.provisionalFreezeDateIso != null
                ? 'Yesterday (${overview.provisionalFreezeDateIso}) is '
                    'provisionally protected while today is in progress. '
                    'Qualify today to confirm the freeze and keep your streak.'
                : 'Complete today to confirm automatic freeze protection '
                    'and keep your streak.',
          ),
        ],
      ],
    );
  }
}

class _HeroMetric extends StatelessWidget {
  final String label;
  final String value;
  final IconData? icon;
  final Color? iconColor;
  final Key? valueKey;

  const _HeroMetric({
    required this.label,
    required this.value,
    this.icon,
    this.iconColor,
    this.valueKey,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: textTheme.labelSmall?.copyWith(
            color: semantic.textMuted,
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: DaywellIconSize.xs,
                color: iconColor ?? semantic.textSecondary,
              ),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                value,
                key: valueKey,
                style: DaywellTypography.withTabularFigures(
                  textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: semantic.textPrimary,
                      ) ??
                      DaywellTypography.subhead(color: semantic.textPrimary),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
