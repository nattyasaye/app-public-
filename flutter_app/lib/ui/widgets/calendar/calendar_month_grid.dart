import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/calendar/calendar_view_helpers.dart';
import '../../../domain/daily_rhythm/daily_rhythm_models.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../../../domain/tasks/task_calendar_engine.dart';
import '../daily_rhythm_dashboard_widgets.dart';
import '../shared_ui_widgets.dart';
import 'calendar_cell_indicators.dart';
import 'calendar_style_helpers.dart';

/// Dual Ethiopian-Gregorian Month grid card including the Pagume 13th-month
/// banner, weekday headers, day cells with event/task/Daily Rhythm indicators,
/// and the Daily Rhythm legend.
class CalendarMonthGridCard extends StatelessWidget {
  final CalendarMonthGrid monthGrid;
  final CalendarSystem primarySystem;
  final CalendarDate selectedDate;
  final CalendarDate today;
  final List<CalendarEventEntity> events;
  final List<TaskCalendarOccurrence> monthOccurrences;
  final String effectiveCategoryFilter;
  final DailyRhythmTimelineSummary? rhythmSummary;
  final ValueChanged<CalendarDate> onSelectDate;
  final ValueChanged<int>? onNavigateMonth;

  const CalendarMonthGridCard({
    super.key,
    required this.monthGrid,
    required this.primarySystem,
    required this.selectedDate,
    required this.today,
    required this.events,
    required this.monthOccurrences,
    required this.effectiveCategoryFilter,
    required this.rhythmSummary,
    required this.onSelectDate,
    this.onNavigateMonth,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final monthCells = monthGrid.cells;

    return DaywellCard(
      padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
      child: Column(
        children: [
          if (onNavigateMonth != null) ...[
            Row(
              children: [
                DaywellIconButton(
                  icon: DaywellIcons.chevronLeft,
                  tooltip: 'Previous Month',
                  onPressed: () => onNavigateMonth!(-1),
                ),
                Expanded(
                  child: Text(
                    'Selected: ${SharedDateFormatter.formatDual(selectedDate)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: DaywellTypography.caption1(
                      color: colorScheme.primary,
                    ).copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                DaywellIconButton(
                  icon: DaywellIcons.chevronRight,
                  tooltip: 'Next Month',
                  onPressed: () => onNavigateMonth!(1),
                ),
              ],
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
          ],
          if (primarySystem == CalendarSystem.ethiopian &&
              monthGrid.month == 13) ...[
            Builder(
              builder: (_) {
                final leapNote =
                    monthGrid.isLeapYear ? ', Ethiopian leap year' : '';
                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(
                    bottom: SharedDesignTokens.spacingSm,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: SharedDesignTokens.spacingSm,
                    vertical: SharedDesignTokens.spacingXs,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(
                      SharedDesignTokens.radiusSm,
                    ),
                  ),
                  child: Text(
                    'Pagume ${monthGrid.year} E.C. · 13th month '
                    '(${monthGrid.daysInMonth} days$leapNote)',
                    textAlign: TextAlign.center,
                    style: textTheme.labelSmall?.copyWith(
                      color: colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                );
              },
            ),
          ],
          Row(
            children: [
              for (final header in calendarWeekdayHeaders)
                Expanded(
                  child: Center(
                    child: Text(
                      header.toUpperCase(),
                      style: textTheme.labelSmall?.copyWith(
                        color: semantic.textMuted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: SharedDesignTokens.spacingSm),
          for (var weekStart = 0; weekStart < monthCells.length; weekStart += 7)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  for (var col = 0; col < 7; col++)
                    Expanded(
                      child: Builder(
                        builder: (BuildContext context) {
                          final cell = monthCells[weekStart + col];
                          final cellDate = cell.date;
                          final isSelected = cellDate == selectedDate;
                          final isToday = cellDate == today;
                          final secondaryLabel = cell.secondaryDay == 1
                              ? '${cell.secondaryShortMonth} ${cell.secondaryDay}'
                              : '${cell.secondaryDay}';
                          final cellEventIndicators =
                              CalendarViewHelpers.filterEventsForMonthCell(
                            events,
                            cellDate,
                            categoryFilter: effectiveCategoryFilter,
                          );
                          final cellTasks =
                              TaskCalendarEngine.occurrencesOnDate(
                            monthOccurrences,
                            cellDate,
                          );
                          final hasStoredTasks =
                              cellTasks.any((t) => !t.isProjectedOccurrence);
                          final hasProjectedTasks =
                              cellTasks.any((t) => t.isProjectedOccurrence);
                          final DailyRhythmCalendarDayInspection? cellRhythm =
                              rhythmSummary != null
                                  ? DailyRhythmWorkflows.describeCalendarDay(
                                      dateIso: cellDate.toIsoString(),
                                      timelineSummary: rhythmSummary!,
                                    )
                                  : null;

                          final Color bgColor = isSelected
                              ? colorScheme.primary
                              : isToday
                                  ? colorScheme.primaryContainer
                                  : semantic.card;
                          final Color fgColor = isSelected
                              ? colorScheme.onPrimary
                              : isToday
                                  ? colorScheme.onPrimaryContainer
                                  : cell.isCurrentMonth
                                      ? semantic.textPrimary
                                      : semantic.textDisabled;

                          return Semantics(
                            label:
                                '${cellDate.toIsoString()} (${cell.ethiopian.toEnglishString(includeEra: false)})',
                            hint: cellRhythm?.accessibleLabel,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(
                                SharedDesignTokens.radiusSm,
                              ),
                              onTap: () => onSelectDate(cellDate),
                              child: Container(
                                constraints:
                                    const BoxConstraints(minHeight: 48),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: bgColor,
                                  borderRadius: BorderRadius.circular(
                                    SharedDesignTokens.radiusSm,
                                  ),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      '${cell.systemDay}',
                                      style: textTheme.labelMedium?.copyWith(
                                        color: fgColor,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      secondaryLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.labelSmall?.copyWith(
                                        fontSize: 10,
                                        color: isSelected
                                            ? fgColor
                                            : semantic.textMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    CalendarCellIndicators(
                                      cellRhythm: cellRhythm,
                                      isSelected: isSelected,
                                      eventIndicators: cellEventIndicators,
                                      hasStoredTasks: hasStoredTasks,
                                      hasProjectedTasks: hasProjectedTasks,
                                      fgColor: fgColor,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          if (rhythmSummary != null) ...[
            Divider(height: 16, color: semantic.divider),
            const Align(
              alignment: Alignment.centerLeft,
              child: DailyRhythmCalendarLegend(),
            ),
          ],
        ],
      ),
    );
  }
}
