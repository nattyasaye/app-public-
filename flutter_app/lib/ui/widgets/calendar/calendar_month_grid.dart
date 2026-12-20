import 'package:flutter/material.dart';

import '../../../application/calendar/calendar_state.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/calendar/calendar_view_helpers.dart';
import '../../../domain/daily_rhythm/daily_rhythm_models.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../../../domain/tasks/task_calendar_engine.dart';
import '../../../domain/tasks/task_models.dart';
import '../daily_rhythm_dashboard_widgets.dart';
import '../shared_ui_widgets.dart';
import 'calendar_cell_indicators.dart';
import 'calendar_month_activity_helper.dart';
import 'calendar_month_density_widgets.dart';
import 'calendar_style_helpers.dart';

/// Dual Ethiopian-Gregorian Month card supporting Compact, Stacked, and List
/// density modes (Stage C2.2), restrained activity visualization, Pagume
/// 13th-month banner, weekday headers, and the Daily Rhythm legend.
class CalendarMonthGridCard extends StatelessWidget {
  final CalendarMonthGrid monthGrid;
  final CalendarSystem primarySystem;
  final CalendarDate selectedDate;
  final CalendarDate today;
  final List<CalendarEventEntity> events;
  final List<TaskCalendarOccurrence> monthOccurrences;
  final String effectiveCategoryFilter;
  final DailyRhythmTimelineSummary? rhythmSummary;
  final CalendarMonthDensityMode densityMode;
  final ValueChanged<CalendarMonthDensityMode>? onSelectDensityMode;
  final ValueChanged<CalendarDate> onSelectDate;
  final ValueChanged<int>? onNavigateMonth;
  final void Function(CalendarEventEntity event)? onEditEvent;
  final void Function(String taskId)? onOpenTask;
  final void Function(TaskEntity task)? onToggleTask;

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
    this.densityMode = CalendarMonthDensityMode.compact,
    this.onSelectDensityMode,
    required this.onSelectDate,
    this.onNavigateMonth,
    this.onEditEvent,
    this.onOpenTask,
    this.onToggleTask,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final monthCells = monthGrid.cells;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    final activityByDateIso = <String, CalendarDayActivity>{};
    for (final cell in monthCells) {
      final cellDate = cell.date;
      final dateIso = cellDate.toIsoString();
      if (activityByDateIso.containsKey(dateIso)) continue;
      final DailyRhythmCalendarDayInspection? cellRhythm = rhythmSummary != null
          ? DailyRhythmWorkflows.describeCalendarDay(
              dateIso: dateIso,
              timelineSummary: rhythmSummary!,
            )
          : null;
      activityByDateIso[dateIso] = CalendarMonthActivityHelper.buildDayActivity(
        date: cellDate,
        events: events,
        monthOccurrences: monthOccurrences,
        categoryFilter: effectiveCategoryFilter,
        rhythm: cellRhythm,
      );
    }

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
          if (onSelectDensityMode != null) ...[
            CalendarMonthDensitySelector(
              selectedMode: densityMode,
              onChanged: onSelectDensityMode!,
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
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
          if (densityMode == CalendarMonthDensityMode.list)
            CalendarMonthListView(
              monthGrid: monthGrid,
              primarySystem: primarySystem,
              selectedDate: selectedDate,
              today: today,
              activityByDateIso: activityByDateIso,
              onSelectDate: onSelectDate,
              onEditEvent: onEditEvent,
              onOpenTask: onOpenTask,
              onToggleTask: onToggleTask,
            )
          else ...[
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
            if (densityMode == CalendarMonthDensityMode.stacked)
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final isWide = constraints.maxWidth >= 600.0;
                  final horizontalInset = isWide ? 14.0 : 10.0;
                  final cellContentWidth =
                      (constraints.maxWidth / 7) - horizontalInset;
                  final maxPills =
                      CalendarMonthActivityHelper.maxStackedPillsForLayout(
                    width: constraints.maxWidth,
                    textScale: textScale,
                  );
                  return Column(
                    children: [
                      for (var weekStart = 0;
                          weekStart < monthCells.length;
                          weekStart += 7)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (var col = 0; col < 7; col++)
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 1,
                                      ),
                                      child: Builder(
                                        builder: (BuildContext context) {
                                          final cell =
                                              monthCells[weekStart + col];
                                          final cellDate = cell.date;
                                          final activity = activityByDateIso[
                                              cellDate.toIsoString()]!;
                                          return CalendarStackedMonthCell(
                                            cell: cell,
                                            activity: activity,
                                            isSelected:
                                                cellDate == selectedDate,
                                            isToday: cellDate == today,
                                            maxVisiblePills: maxPills,
                                            isWideLayout: isWide,
                                            availableWidth: cellContentWidth,
                                            onTap: () => onSelectDate(cellDate),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              )
            else
              for (var weekStart = 0;
                  weekStart < monthCells.length;
                  weekStart += 7)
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
                                  ? '${cell.secondaryShortMonth} '
                                      '${cell.secondaryDay}'
                                  : '${cell.secondaryDay}';
                              final activity =
                                  activityByDateIso[cellDate.toIsoString()]!;
                              final bgColor = calendarActivityCellBackground(
                                context: context,
                                level: activity.level,
                                isSelected: isSelected,
                                isToday: isToday,
                                isCurrentMonth: cell.isCurrentMonth,
                              );
                              final Color fgColor = isSelected
                                  ? colorScheme.onPrimary
                                  : isToday
                                      ? colorScheme.onPrimaryContainer
                                      : cell.isCurrentMonth
                                          ? semantic.textPrimary
                                          : semantic.textDisabled;
                              final semanticLabel = [
                                '${cellDate.toIsoString()} '
                                    '(${cell.ethiopian.toEnglishString(includeEra: false)})',
                                if (isToday) 'Today',
                                if (isSelected) 'Selected',
                                activity.describeAccessibleActivity(),
                              ].join(', ');

                              return Semantics(
                                label: semanticLabel,
                                hint: activity.rhythm?.accessibleLabel,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(
                                    SharedDesignTokens.radiusSm,
                                  ),
                                  onTap: () => onSelectDate(cellDate),
                                  child: Container(
                                    constraints: const BoxConstraints(
                                      minHeight: 48,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: bgColor,
                                      borderRadius: BorderRadius.circular(
                                        SharedDesignTokens.radiusSm,
                                      ),
                                      border: isToday && !isSelected
                                          ? Border.all(
                                              color: colorScheme.primary
                                                  .withValues(alpha: 0.55),
                                              width: 1.0,
                                            )
                                          : null,
                                    ),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          '${cell.systemDay}',
                                          style:
                                              textTheme.labelMedium?.copyWith(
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
                                          cellRhythm: activity.rhythm,
                                          isSelected: isSelected,
                                          eventIndicators:
                                              activity.eventIndicators,
                                          hasStoredTasks:
                                              activity.hasStoredTasks,
                                          hasProjectedTasks:
                                              activity.hasProjectedTasks,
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
            Divider(height: 16, color: semantic.divider),
            const Align(
              alignment: Alignment.centerLeft,
              child: CalendarActivityIntensityLegend(),
            ),
          ],
          if (rhythmSummary != null) ...[
            if (densityMode == CalendarMonthDensityMode.list)
              Divider(height: 16, color: semantic.divider)
            else
              const SizedBox(height: SharedDesignTokens.spacingXs),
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
