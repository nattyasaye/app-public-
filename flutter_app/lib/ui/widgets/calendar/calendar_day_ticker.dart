import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/daily_rhythm/daily_rhythm_models.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../../../domain/tasks/task_calendar_engine.dart';
import '../daily_rhythm_dashboard_widgets.dart';
import '../shared_ui_widgets.dart';
import 'calendar_agenda_range_helper.dart';

/// Compact interactive 5-day horizontal date strip inspired by Fantastical's
/// DayTicker, preserving Gregorian and 13-month Ethiopian (including Pagume)
/// calendars with strictly real-data activity indicators.
class CalendarDayTicker extends StatelessWidget {
  static const ValueKey<String> prevButtonKey =
      ValueKey<String>('calendar_day_ticker_prev');
  static const ValueKey<String> nextButtonKey =
      ValueKey<String>('calendar_day_ticker_next');

  static ValueKey<String> dayCellKey(CalendarDate date) =>
      ValueKey<String>('calendar_day_ticker_cell_${date.toIsoString()}');

  final CalendarDate windowStartDate;
  final CalendarDate selectedDate;
  final CalendarDate today;
  final CalendarSystem primarySystem;
  final List<CalendarEventEntity> events;
  final List<TaskCalendarOccurrence> projectedTasks;
  final String effectiveCategoryFilter;
  final DailyRhythmTimelineSummary? rhythmSummary;
  final ValueChanged<CalendarDate> onSelectDate;
  final ValueChanged<int> onStepWindow;

  const CalendarDayTicker({
    super.key,
    required this.windowStartDate,
    required this.selectedDate,
    required this.today,
    required this.primarySystem,
    required this.events,
    required this.projectedTasks,
    required this.effectiveCategoryFilter,
    this.rhythmSummary,
    required this.onSelectDate,
    required this.onStepWindow,
  });

  @override
  Widget build(BuildContext context) {
    final dates = CalendarAgendaRangeHelper.buildDayTickerDates(
      windowStartDate,
      visibleDays: CalendarAgendaRangeHelper.dayTickerVisibleDays,
    );
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final rangeLabel = CalendarAgendaRangeHelper.formatTickerRangeLabel(
      dates,
      primarySystem,
    );

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: semantic.divider,
            width: metrics.hairlineThickness(context),
          ),
        ),
      ),
      child: Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final showInlineChevrons = constraints.maxWidth >= 360.0;
              final dayRow = GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragEnd: (DragEndDetails details) {
                  final velocity = details.primaryVelocity ?? 0;
                  if (velocity < -180) {
                    onStepWindow(
                      CalendarAgendaRangeHelper.dayTickerVisibleDays,
                    );
                  } else if (velocity > 180) {
                    onStepWindow(
                      -CalendarAgendaRangeHelper.dayTickerVisibleDays,
                    );
                  }
                },
                child: Row(
                  children: [
                    for (final date in dates)
                      Expanded(
                        child: _DayTickerCell(
                          key: dayCellKey(date),
                          date: date,
                          isSelected: date == selectedDate,
                          isToday: date == today,
                          primarySystem: primarySystem,
                          activity:
                              CalendarAgendaRangeHelper.buildDayTickerActivity(
                            date: date,
                            events: events,
                            projectedTasks: projectedTasks,
                            categoryFilter: effectiveCategoryFilter,
                          ),
                          rhythmInspection: rhythmSummary != null
                              ? DailyRhythmWorkflows.describeCalendarDay(
                                  dateIso: date.toIsoString(),
                                  timelineSummary: rhythmSummary!,
                                )
                              : null,
                          onTap: () => onSelectDate(date),
                        ),
                      ),
                  ],
                ),
              );

              if (showInlineChevrons) {
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: SharedDesignTokens.spacingXs,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      DaywellIconButton(
                        key: prevButtonKey,
                        icon: DaywellIcons.chevronLeft,
                        tooltip: 'Previous dates',
                        semanticLabel: 'Show previous 5 days',
                        onPressed: () => onStepWindow(
                          -CalendarAgendaRangeHelper.dayTickerVisibleDays,
                        ),
                      ),
                      Expanded(child: dayRow),
                      DaywellIconButton(
                        key: nextButtonKey,
                        icon: DaywellIcons.chevronRight,
                        tooltip: 'Next dates',
                        semanticLabel: 'Show next 5 days',
                        onPressed: () => onStepWindow(
                          CalendarAgendaRangeHelper.dayTickerVisibleDays,
                        ),
                      ),
                    ],
                  ),
                );
              }

              // On very narrow screens (<360dp), give the 5 day cells full
              // width so every date remains >=48dp wide while keeping 48dp
              // previous/next controls accessible right above.
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: SharedDesignTokens.spacingXs,
                  vertical: 2,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        DaywellIconButton(
                          key: prevButtonKey,
                          icon: DaywellIcons.chevronLeft,
                          tooltip: 'Previous dates',
                          semanticLabel: 'Show previous 5 days',
                          onPressed: () => onStepWindow(
                            -CalendarAgendaRangeHelper.dayTickerVisibleDays,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            rangeLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: DaywellTypography.caption1(
                              color: semantic.textSecondary,
                            ).copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        DaywellIconButton(
                          key: nextButtonKey,
                          icon: DaywellIcons.chevronRight,
                          tooltip: 'Next dates',
                          semanticLabel: 'Show next 5 days',
                          onPressed: () => onStepWindow(
                            CalendarAgendaRangeHelper.dayTickerVisibleDays,
                          ),
                        ),
                      ],
                    ),
                    dayRow,
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _DayTickerCell extends StatelessWidget {
  final CalendarDate date;
  final bool isSelected;
  final bool isToday;
  final CalendarSystem primarySystem;
  final DayTickerActivity activity;
  final DailyRhythmCalendarDayInspection? rhythmInspection;
  final VoidCallback onTap;

  const _DayTickerCell({
    super.key,
    required this.date,
    required this.isSelected,
    required this.isToday,
    required this.primarySystem,
    required this.activity,
    required this.rhythmInspection,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final isEth = primarySystem == CalendarSystem.ethiopian;
    final eth = date.toEthiopian();
    final primaryDayText = isEth ? '${eth.day}' : '${date.day}';
    final weekdayText = date.shortEnglishWeekdayName.toUpperCase();
    final boundaryCue = CalendarAgendaRangeHelper.formatTickerMonthBoundaryCue(
      date,
      primarySystem,
    );

    final rhythm = rhythmInspection;
    final showRhythmDot =
        rhythm != null && DailyRhythmCalendarCellMarker.shouldDisplay(rhythm);

    final Color backgroundColor;
    final BoxBorder? border;
    final Color weekdayColor;
    final Color dayColor;

    if (isSelected) {
      backgroundColor = colorScheme.primary;
      border = null;
      weekdayColor = colorScheme.onPrimary.withValues(alpha: 0.85);
      dayColor = colorScheme.onPrimary;
    } else if (isToday) {
      backgroundColor = colorScheme.primaryContainer.withValues(alpha: 0.55);
      border = Border.all(
        color: colorScheme.primary,
        width: 1.25,
      );
      weekdayColor = colorScheme.primary;
      dayColor = colorScheme.primary;
    } else {
      backgroundColor = Colors.transparent;
      border = null;
      weekdayColor = semantic.textMuted;
      dayColor = semantic.textPrimary;
    }

    final semanticParts = <String>[
      date.englishWeekdayName,
      if (isEth)
        '${eth.englishMonthName} ${eth.day}, ${eth.year} E.C.'
      else
        '${date.gregorianFullMonthName} ${date.day}, ${date.year}',
      if (isToday) 'Today',
      if (isSelected) 'selected',
      if (activity.hasEvents) 'has events',
      if (activity.hasStoredTasks || activity.hasProjectedTasks) 'has tasks',
      if (showRhythmDot) rhythm.accessibleLabel,
    ];

    return Semantics(
      button: true,
      selected: isSelected,
      label: semanticParts.join(', '),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: InkWell(
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusMd),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 56, minWidth: 48),
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
            decoration: BoxDecoration(
              color: backgroundColor,
              border: border,
              borderRadius: BorderRadius.circular(SharedDesignTokens.radiusMd),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    weekdayText,
                    maxLines: 1,
                    style: DaywellTypography.caption2(color: weekdayColor)
                        .copyWith(
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.3,
                      height: 1.1,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      if (boundaryCue != null) ...[
                        Text(
                          boundaryCue,
                          maxLines: 1,
                          style: DaywellTypography.caption2(
                            color: isSelected
                                ? colorScheme.onPrimary.withValues(alpha: 0.85)
                                : colorScheme.primary,
                          ).copyWith(
                            fontWeight: FontWeight.w700,
                            height: 1.1,
                          ),
                        ),
                        const SizedBox(width: 2),
                      ],
                      Text(
                        primaryDayText,
                        maxLines: 1,
                        style: DaywellTypography.headline(color: dayColor)
                            .copyWith(
                          fontWeight: (isSelected || isToday)
                              ? FontWeight.w800
                              : FontWeight.w600,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 5,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (showRhythmDot)
                        _TickerDot(
                          color: _rhythmDotColor(
                            context,
                            rhythm.calendarStatus,
                            isSelected,
                          ),
                        ),
                      if (activity.hasEvents)
                        _TickerDot(
                          color: isSelected
                              ? semantic.warning
                              : colorScheme.primary,
                        ),
                      if (activity.hasStoredTasks)
                        _TickerDot(
                          color: isSelected
                              ? colorScheme.onPrimary
                              : semantic.info,
                        )
                      else if (activity.hasProjectedTasks)
                        _TickerDot(
                          color: isSelected
                              ? colorScheme.onPrimary
                              : semantic.transfer,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Color _rhythmDotColor(
    BuildContext context,
    DailyRhythmCalendarDisplayStatus status,
    bool isSelected,
  ) {
    if (isSelected) {
      return Theme.of(context).colorScheme.onPrimary;
    }
    final semantic = context.daywellColors;
    return switch (status) {
      DailyRhythmCalendarDisplayStatus.complete => semantic.success,
      DailyRhythmCalendarDisplayStatus.partial => semantic.warning,
      DailyRhythmCalendarDisplayStatus.freezeProtected => semantic.info,
      DailyRhythmCalendarDisplayStatus.missed ||
      DailyRhythmCalendarDisplayStatus.untouched =>
        semantic.error,
      DailyRhythmCalendarDisplayStatus.unrecorded => semantic.textMuted,
    };
  }
}

class _TickerDot extends StatelessWidget {
  final Color color;

  const _TickerDot({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 4,
      height: 4,
      margin: const EdgeInsets.symmetric(horizontal: 1.25),
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
      ),
    );
  }
}
