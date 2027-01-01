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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hairline = context.daywellHairline;

    final today =
        CalendarDate.tryParse(timelineSummary.todayIso) ?? CalendarDate.today();
    final dates = List<CalendarDate>.generate(
      7,
      (int i) => today.addDays(i - 6),
      growable: false,
    );

    return DaywellGroupedSection(
      title: 'LAST 7 DAYS',
      backgroundColor: semantic.groupedSecondaryBackground,
      borderColor: semantic.separator.withValues(alpha: isDark ? 0.85 : 0.7),
      borderWidth: hairline,
      separatorColor: semantic.separator,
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
                final double cellWidth = textScale >= 1.5
                    ? (48.0 * textScale.clamp(1.0, 1.45))
                    : 48.0;
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < cells.length; i++) ...[
                        if (i > 0)
                          const SizedBox(width: SharedDesignTokens.spacingXs),
                        SizedBox(width: cellWidth, child: cells[i]),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final transitionDuration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 180);

    final String dayLabel = calendarSystem == CalendarSystem.ethiopian
        ? '${date.toEthiopian().day}'
        : '${date.day}';
    final String weekday = date.shortEnglishWeekdayName.substring(0, 1);
    final String glyph = inspection.shortMarkerGlyph.isNotEmpty
        ? inspection.shortMarkerGlyph
        : inspection.isToday
            ? '·'
            : '–';

    final Color indicatorColor = switch (inspection.calendarStatus) {
      DailyRhythmCalendarDisplayStatus.complete => semantic.success,
      DailyRhythmCalendarDisplayStatus.partial => semantic.warning,
      DailyRhythmCalendarDisplayStatus.freezeProtected => semantic.info,
      DailyRhythmCalendarDisplayStatus.missed => semantic.error,
      DailyRhythmCalendarDisplayStatus.untouched ||
      DailyRhythmCalendarDisplayStatus.unrecorded =>
        semantic.textMuted,
    };

    final bool hasStatusFill = inspection.calendarStatus !=
            DailyRhythmCalendarDisplayStatus.unrecorded &&
        inspection.calendarStatus != DailyRhythmCalendarDisplayStatus.untouched;

    final Color bgColor = isSelected
        ? colorScheme.primaryContainer
        : inspection.isToday
            ? semantic.surfaceSubtle
            : hasStatusFill
                ? indicatorColor.withValues(alpha: isDark ? 0.14 : 0.08)
                : Colors.transparent;

    final Border? cellBorder = isSelected
        ? Border.all(
            color: colorScheme.primary,
            width: 1.5,
          )
        : inspection.isToday
            ? Border.all(
                color: colorScheme.primary.withValues(alpha: 0.45),
                width: 1.0,
              )
            : null;

    return Semantics(
      button: true,
      selected: isSelected,
      label: inspection.accessibleLabel,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusMd),
        child: InkWell(
          key: ValueKey<String>(
            'daily_rhythm_7day_${date.toIsoString()}',
          ),
          onTap: onTap,
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusMd),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: AnimatedContainer(
              duration: transitionDuration,
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius:
                    BorderRadius.circular(SharedDesignTokens.radiusMd),
                border: cellBorder,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    weekday,
                    maxLines: 1,
                    style: textTheme.labelSmall?.copyWith(
                      color:
                          isSelected ? colorScheme.primary : semantic.textMuted,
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
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      glyph,
                      maxLines: 1,
                      softWrap: false,
                      style: textTheme.labelSmall?.copyWith(
                        color: indicatorColor,
                        fontWeight: FontWeight.w800,
                        height: 1.0,
                      ),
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
