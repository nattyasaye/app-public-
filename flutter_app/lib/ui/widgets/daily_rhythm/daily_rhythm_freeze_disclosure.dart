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

    return DaywellGroupedSection(
      title: 'STREAK FREEZES',
      children: [
        Padding(
          padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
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
                  Text(
                    '${overview.availableFreezes} available · '
                    '${overview.finalizedFreezesUsed} used',
                    key: const ValueKey<String>(
                      'daily_rhythm_freeze_counts',
                    ),
                    style: DaywellTypography.withTabularFigures(
                      textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                            fontWeight: FontWeight.w600,
                          ) ??
                          DaywellTypography.footnote(
                            color: semantic.textSecondary,
                          ),
                    ),
                  ),
                ],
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
                  color: semantic.textMuted,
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
                          AnimatedRotation(
                            turns: _expanded ? 0.5 : 0.0,
                            duration: const Duration(milliseconds: 180),
                            child: Icon(
                              Icons.expand_more_rounded,
                              size: DaywellIconSize.md,
                              color: semantic.textMuted,
                            ),
                          ),
                        ],
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: _expanded
                            ? Padding(
                                padding: const EdgeInsets.only(
                                  top: SharedDesignTokens.spacingSm,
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
                                            Text(
                                              '• ',
                                              style:
                                                  textTheme.bodySmall?.copyWith(
                                                color: semantic.textSecondary,
                                              ),
                                            ),
                                            Expanded(
                                              child: Text(
                                                rule,
                                                style: textTheme.bodySmall
                                                    ?.copyWith(
                                                  color: semantic.textSecondary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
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
