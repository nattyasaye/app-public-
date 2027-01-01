import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../shared_ui_widgets.dart';

/// Freeze protection summary with progressive disclosure of automatic rules.
///
/// Never exposes manual freeze activation — streak freezes are earned and
/// applied automatically by the Daily Rhythm domain engine.
class DailyRhythmFreezeDisclosure extends StatefulWidget {
  final DailyRhythmDashboardOverview overview;

  const DailyRhythmFreezeDisclosure({
    super.key,
    required this.overview,
  });

  @override
  State<DailyRhythmFreezeDisclosure> createState() =>
      _DailyRhythmFreezeDisclosureState();
}

class _DailyRhythmFreezeDisclosureState
    extends State<DailyRhythmFreezeDisclosure> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hairline = context.daywellHairline;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final rotationDuration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 180);
    final sizeDuration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 200);
    final overview = widget.overview;

    final bool atCap = overview.availableFreezes >= overview.maxFreezes;
    final String progressLabel = atCap
        ? 'Freeze reserve full (${overview.availableFreezes}/'
            '${overview.maxFreezes})'
        : 'Next freeze progress';
    final String progressValue = atCap
        ? 'Max ${overview.maxFreezes}'
        : '${overview.daysTowardNextFreeze}/'
            '${overview.qualifyingDaysPerFreeze} days';

    final String countsLabel = '${overview.availableFreezes} available · '
        '${overview.finalizedFreezesUsed} used';

    return DaywellGroupedSection(
      title: 'STREAK FREEZES',
      backgroundColor: semantic.groupedSecondaryBackground,
      borderColor: semantic.separator.withValues(alpha: isDark ? 0.85 : 0.7),
      borderWidth: hairline,
      separatorColor: semantic.separator,
      children: [
        Padding(
          padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final textScale = MediaQuery.textScalerOf(context).scale(1.0);
                  final stackCounts =
                      constraints.maxWidth < 310 || textScale >= 1.35;

                  final countsText = Text(
                    countsLabel,
                    key: const ValueKey<String>('daily_rhythm_freeze_counts'),
                    style: DaywellTypography.withTabularFigures(
                      textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                            fontWeight: FontWeight.w600,
                          ) ??
                          DaywellTypography.footnote(
                            color: semantic.textSecondary,
                          ),
                    ),
                  );

                  final headingRow = Row(
                    children: [
                      Icon(
                        Icons.ac_unit_rounded,
                        size: DaywellIconSize.md,
                        color: semantic.info,
                      ),
                      const SizedBox(width: SharedDesignTokens.spacingCompact),
                      Expanded(
                        child: Text(
                          'Automatic protection',
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: semantic.textPrimary,
                          ),
                        ),
                      ),
                      if (!stackCounts) ...[
                        const SizedBox(width: SharedDesignTokens.spacingSm),
                        countsText,
                      ],
                    ],
                  );

                  if (stackCounts) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        headingRow,
                        Padding(
                          padding: const EdgeInsets.only(
                            left: DaywellIconSize.md +
                                SharedDesignTokens.spacingCompact,
                            top: 2,
                          ),
                          child: countsText,
                        ),
                      ],
                    );
                  }

                  return headingRow;
                },
              ),
              const SizedBox(height: SharedDesignTokens.spacingCompact),
              DaywellProgressBar(
                value: atCap ? 1.0 : overview.nextFreezeProgressFraction,
                label: progressLabel,
                valueText: progressValue,
                tone: DaywellStatusTone.info,
                minHeight: 6.0,
              ),
              const SizedBox(height: SharedDesignTokens.spacingXs),
              Text(
                overview.provisionalFreezeActive
                    ? 'Provisional freeze active — complete today to finalize '
                        'automatic protection.'
                    : overview.freezeStatusSummary,
                style: textTheme.bodySmall?.copyWith(
                  color: overview.provisionalFreezeActive
                      ? semantic.info
                      : semantic.textMuted,
                  fontWeight: overview.provisionalFreezeActive
                      ? FontWeight.w500
                      : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
        Semantics(
          button: true,
          expanded: _expanded,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: const ValueKey<String>('daily_rhythm_freeze_rules_toggle'),
              onTap: () => setState(() => _expanded = !_expanded),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: SharedDesignTokens.spacingMd,
                    vertical: SharedDesignTokens.spacingCompact,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'How automatic freezes work',
                              style: textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: semantic.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: SharedDesignTokens.spacingSm),
                          AnimatedRotation(
                            turns: _expanded ? 0.5 : 0.0,
                            duration: rotationDuration,
                            child: ExcludeSemantics(
                              child: Icon(
                                Icons.expand_more_rounded,
                                size: DaywellIconSize.md,
                                color: semantic.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      AnimatedSize(
                        duration: sizeDuration,
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: _expanded
                            ? Padding(
                                padding: const EdgeInsets.only(
                                  top: SharedDesignTokens.spacingCompact,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (final rule in overview.freezeRules)
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 6),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            ExcludeSemantics(
                                              child: Text(
                                                '• ',
                                                style: textTheme.bodySmall
                                                    ?.copyWith(
                                                  color: semantic.textSecondary,
                                                ),
                                              ),
                                            ),
                                            Expanded(
                                              child: Text(
                                                rule,
                                                style: textTheme.bodySmall
                                                    ?.copyWith(
                                                  color: semantic.textSecondary,
                                                  height: 1.35,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Freezes apply automatically. They '
                                      'cannot be activated manually.',
                                      style: textTheme.labelSmall?.copyWith(
                                        color: semantic.textMuted,
                                        fontStyle: FontStyle.italic,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
