import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/daily_rhythm/daily_rhythm_models.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../shared_ui_widgets.dart';

/// Compact rolling 7-day progress strip ending on [timelineSummary.todayIso]
/// under Ethiopia UTC+3 civil dates.
class DailyRhythmSevenDayStrip extends StatelessWidget {
  final DailyRhythmTimelineSummary timelineSummary;
  final CalendarSystem calendarSystem;
  final String selectedDateIso;
  final ValueChanged<String> onSelectDate;

  const DailyRhythmSevenDayStrip({
    super.key,
    required this.timelineSummary,
    required this.calendarSystem,
    required this.selectedDateIso,
    required this.onSelectDate,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final today = CalendarDate.tryParse(timelineSummary.todayIso) ??
        CalendarDate.today();
    final dates = List<CalendarDate>.generate(
      7,
      (int i) => today.addDays(i - 6),
      growable: false,
    );

    return DaywellGroupedSection(
      title: 'LAST 7 DAYS',
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingSm,
            vertical: SharedDesignTokens.spacingCompact,
          ),
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1.0);
              final useScroll = constraints.maxWidth < 300 || textScale >= 1.5;

              final cells = <Widget>[
                for (final date in dates)
                  _SevenDayCell(
                    date: date,
                    calendarSystem: calendarSystem,
                    inspection: DailyRhythmWorkflows.describeCalendarDay(
                      dateIso: date.toIsoString(),
                      timelineSummary: timelineSummary,
                    ),
                    isSelected: date.toIsoString() == selectedDateIso,
                    onTap: () => onSelectDate(date.toIsoString()),
                    semantic: semantic,
                    colorScheme: colorScheme,
                    textTheme: textTheme,
                  ),
              ];

              if (useScroll) {
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < cells.length; i++) ...[
                        if (i > 0)
                          const SizedBox(width: SharedDesignTokens.spacingXs),
                        SizedBox(width: 48, child: cells[i]),
                      ],
                    ],
                  ),
                );
              }

              return Row(
                children: [
                  for (var i = 0; i < cells.length; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Expanded(child: cells[i]),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SevenDayCell extends StatelessWidget {
  final CalendarDate date;
  final CalendarSystem calendarSystem;
  final DailyRhythmCalendarDayInspection inspection;
  final bool isSelected;
  final VoidCallback onTap;
  final DaywellSemanticColors semantic;
  final ColorScheme colorScheme;
  final TextTheme textTheme;

  const _SevenDayCell({
    required this.date,
    required this.calendarSystem,
    required this.inspection,
    required this.isSelected,
    required this.onTap,
    required this.semantic,
    required this.colorScheme,
    required this.textTheme,
  });

  @override
  Widget build(BuildContext context) {
    final String dayLabel = calendarSystem == CalendarSystem.ethiopian
        ? '${date.toEthiopian().day}'
        : '${date.day}';
    final String weekday = date.shortEnglishWeekdayName.substring(0, 1);
    final String glyph = inspection.shortMarkerGlyph.isNotEmpty
        ? inspection.shortMarkerGlyph
        : '·';

    final Color indicatorColor = switch (inspection.calendarStatus) {
      DailyRhythmCalendarDisplayStatus.complete => semantic.success,
      DailyRhythmCalendarDisplayStatus.partial => semantic.warning,
      DailyRhythmCalendarDisplayStatus.freezeProtected => semantic.info,
      DailyRhythmCalendarDisplayStatus.missed => semantic.error,
      DailyRhythmCalendarDisplayStatus.untouched ||
      DailyRhythmCalendarDisplayStatus.unrecorded =>
        semantic.textMuted,
    };

    final Color bgColor = isSelected
        ? colorScheme.primaryContainer
        : inspection.isToday
            ? semantic.surfaceSubtle
            : indicatorColor.withValues(alpha: 0.08);

    return Semantics(
      button: true,
      selected: isSelected,
      label: inspection.accessibleLabel,
      child: Material(
        color: bgColor,
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusMd),
        child: InkWell(
          key: ValueKey<String>(
            'daily_rhythm_7day_${date.toIsoString()}',
          ),
          onTap: onTap,
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusMd),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
              decoration: BoxDecoration(
                borderRadius:
                    BorderRadius.circular(SharedDesignTokens.radiusMd),
                border: isSelected || inspection.isToday
                    ? Border.all(
                        color: isSelected
                            ? colorScheme.primary
                            : semantic.border,
                        width: isSelected ? 1.5 : 1.0,
                      )
                    : null,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    weekday,
                    maxLines: 1,
                    style: textTheme.labelSmall?.copyWith(
                      color: isSelected
                          ? colorScheme.primary
                          : semantic.textMuted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    dayLabel,
                    maxLines: 1,
                    style: DaywellTypography.withTabularFigures(
                      textTheme.labelMedium?.copyWith(
                            color: isSelected
                                ? colorScheme.onPrimaryContainer
                                : semantic.textPrimary,
                            fontWeight: inspection.isToday || isSelected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ) ??
                          DaywellTypography.footnote(
                            color: semantic.textPrimary,
                          ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    glyph,
                    maxLines: 1,
                    style: textTheme.labelSmall?.copyWith(
                      color: indicatorColor,
                      fontWeight: FontWeight.w800,
                      height: 1.0,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
