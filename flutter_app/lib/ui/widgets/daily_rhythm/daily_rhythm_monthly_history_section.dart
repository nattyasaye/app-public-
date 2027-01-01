import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/daily_rhythm/daily_rhythm_models.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../daily_rhythm_dashboard_widgets.dart';
import '../shared_ui_widgets.dart';

/// Conventional monthly history calendar supporting both Ethiopian (13 months,
/// Pagume 5/6 leap-accurate) and Gregorian calendars.
///
/// Past and future dates are strictly read-only inspection; unrecorded days
/// remain empty without fabricating historical records.
class DailyRhythmMonthlyHistorySection extends StatelessWidget {
  final DailyRhythmTimelineSummary timelineSummary;
  final CalendarSystem calendarSystem;
  final CalendarDate visibleMonthAnchor;
  final String selectedDateIso;
  final ValueChanged<CalendarSystem> onCalendarSystemChanged;
  final VoidCallback onPreviousMonth;
  final VoidCallback onNextMonth;
  final VoidCallback onJumpToToday;
  final ValueChanged<String> onSelectDate;
  final ValueChanged<CalendarDate> onOpenInCalendar;
  final Key? detailKey;

  const DailyRhythmMonthlyHistorySection({
    super.key,
    required this.timelineSummary,
    required this.calendarSystem,
    required this.visibleMonthAnchor,
    required this.selectedDateIso,
    required this.onCalendarSystemChanged,
    required this.onPreviousMonth,
    required this.onNextMonth,
    required this.onJumpToToday,
    required this.onSelectDate,
    required this.onOpenInCalendar,
    this.detailKey,
  });

  static const List<String> _weekdays = <String>[
    'M',
    'T',
    'W',
    'T',
    'F',
    'S',
    'S',
  ];

  static const List<String> _weekdayFullNames = <String>[
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  bool _isSameVisibleMonth(CalendarDate a, CalendarDate b) {
    if (calendarSystem == CalendarSystem.ethiopian) {
      final ea = a.toEthiopian();
      final eb = b.toEthiopian();
      return ea.year == eb.year && ea.month == eb.month;
    }
    return a.year == b.year && a.month == b.month;
  }

  String _monthTitle() {
    if (calendarSystem == CalendarSystem.ethiopian) {
      final eth = visibleMonthAnchor.toEthiopian();
      return '${eth.englishMonthName} ${eth.year} E.C.';
    }
    return '${visibleMonthAnchor.gregorianFullMonthName} '
        '${visibleMonthAnchor.year}';
  }

  List<CalendarDate> _visibleMonthDays() {
    if (calendarSystem == CalendarSystem.ethiopian) {
      final eth = visibleMonthAnchor.toEthiopian();
      return CalendarDate.monthDaysGrid(
        CalendarSystem.ethiopian,
        eth.year,
        eth.month,
      );
    }
    return CalendarDate.monthDaysGrid(
      CalendarSystem.gregorian,
      visibleMonthAnchor.year,
      visibleMonthAnchor.month,
    );
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hairline = context.daywellHairline;

    final today =
        CalendarDate.tryParse(timelineSummary.todayIso) ?? CalendarDate.today();
    final isViewingTodayMonth = _isSameVisibleMonth(visibleMonthAnchor, today);
    final monthDays = _visibleMonthDays();
    final leadingEmpty = monthDays.isEmpty ? 0 : monthDays.first.weekday - 1;
    final totalCells = leadingEmpty + monthDays.length;
    final rowCount = (totalCells / 7).ceil();

    final selectedDate = CalendarDate.tryParse(selectedDateIso) ?? today;
    final selectedInspection = DailyRhythmWorkflows.describeCalendarDay(
      dateIso: selectedDate.toIsoString(),
      timelineSummary: timelineSummary,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DaywellGroupedSection(
          title: 'HISTORY',
          actionLabel: 'Open in Calendar',
          actionKey: const ValueKey<String>(
            'daily_rhythm_open_in_calendar',
          ),
          onActionPressed: () => onOpenInCalendar(selectedDate),
          backgroundColor: semantic.groupedSecondaryBackground,
          borderColor: semantic.separator.withValues(
            alpha: isDark ? 0.85 : 0.7,
          ),
          borderWidth: hairline,
          separatorColor: semantic.separator,
          children: [
            Padding(
              padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DaywellSegmentedControl<CalendarSystem>(
                    compact: true,
                    semanticLabel: 'History calendar system',
                    selectedValue: calendarSystem,
                    onChanged: onCalendarSystemChanged,
                    options: const <DaywellSegmentOption<CalendarSystem>>[
                      DaywellSegmentOption<CalendarSystem>(
                        key: ValueKey<String>('daily_rhythm_cal_ethiopian'),
                        value: CalendarSystem.ethiopian,
                        label: 'Ethiopian',
                      ),
                      DaywellSegmentOption<CalendarSystem>(
                        key: ValueKey<String>('daily_rhythm_cal_gregorian'),
                        value: CalendarSystem.gregorian,
                        label: 'Gregorian',
                      ),
                    ],
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                  Row(
                    children: [
                      DaywellIconButton(
                        key: const ValueKey<String>(
                          'daily_rhythm_prev_month',
                        ),
                        icon: Icons.chevron_left_rounded,
                        tooltip: 'Previous month',
                        semanticLabel: 'Previous month',
                        onPressed: onPreviousMonth,
                      ),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Semantics(
                              header: true,
                              liveRegion: true,
                              child: Text(
                                _monthTitle(),
                                key: const ValueKey<String>(
                                  'daily_rhythm_month_title',
                                ),
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: semantic.textPrimary,
                                ),
                              ),
                            ),
                            if (!isViewingTodayMonth)
                              TextButton(
                                onPressed: onJumpToToday,
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(48, 48),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                ),
                                child: const Text('Today'),
                              ),
                          ],
                        ),
                      ),
                      DaywellIconButton(
                        key: const ValueKey<String>(
                          'daily_rhythm_next_month',
                        ),
                        icon: Icons.chevron_right_rounded,
                        tooltip: 'Next month',
                        semanticLabel: 'Next month',
                        onPressed: onNextMonth,
                      ),
                    ],
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  Row(
                    children: [
                      for (var i = 0; i < _weekdays.length; i++)
                        Expanded(
                          child: Semantics(
                            label: _weekdayFullNames[i],
                            excludeSemantics: true,
                            child: Center(
                              child: Text(
                                _weekdays[i],
                                maxLines: 1,
                                style: textTheme.labelSmall?.copyWith(
                                  color: semantic.textMuted,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  for (var row = 0; row < rowCount; row++) ...[
                    if (row > 0) const SizedBox(height: 4),
                    Row(
                      children: [
                        for (var col = 0; col < 7; col++)
                          Expanded(
                            child: _buildCell(
                              context: context,
                              index: row * 7 + col,
                              leadingEmpty: leadingEmpty,
                              monthDays: monthDays,
                              semantic: semantic,
                              colorScheme: colorScheme,
                              textTheme: textTheme,
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                  Divider(
                    height: hairline,
                    thickness: hairline,
                    color: semantic.separator,
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                  const DailyRhythmCalendarLegend(),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: SharedDesignTokens.spacingCompact),
        DailyRhythmCalendarDetailCard(
          key: detailKey,
          inspection: selectedInspection,
        ),
      ],
    );
  }

  Widget _buildCell({
    required BuildContext context,
    required int index,
    required int leadingEmpty,
    required List<CalendarDate> monthDays,
    required DaywellSemanticColors semantic,
    required ColorScheme colorScheme,
    required TextTheme textTheme,
  }) {
    final dayIdx = index - leadingEmpty;
    if (dayIdx < 0 || dayIdx >= monthDays.length) {
      return const SizedBox(height: 48);
    }

    final date = monthDays[dayIdx];
    final iso = date.toIsoString();
    final inspection = DailyRhythmWorkflows.describeCalendarDay(
      dateIso: iso,
      timelineSummary: timelineSummary,
    );
    final isSelected = iso == selectedDateIso;
    final dayNumber = calendarSystem == CalendarSystem.ethiopian
        ? '${date.toEthiopian().day}'
        : '${date.day}';
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final transitionDuration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 160);

    final Color bgColor = isSelected
        ? colorScheme.primary
        : inspection.isToday
            ? colorScheme.primaryContainer.withValues(alpha: 0.45)
            : Colors.transparent;

    final Border? border = !isSelected && inspection.isToday
        ? Border.all(
            color: colorScheme.primary.withValues(alpha: 0.55),
            width: 1.0,
          )
        : null;

    final Color numberColor = isSelected
        ? colorScheme.onPrimary
        : inspection.isFuture
            ? semantic.textMuted
            : semantic.textPrimary;

    return Semantics(
      button: true,
      selected: isSelected,
      label: inspection.accessibleLabel,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        child: InkWell(
          key: ValueKey<String>('daily_rhythm_month_cell_$iso'),
          onTap: () => onSelectDate(iso),
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: AnimatedContainer(
              duration: transitionDuration,
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 1),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius:
                    BorderRadius.circular(SharedDesignTokens.radiusSm),
                border: border,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    dayNumber,
                    maxLines: 1,
                    softWrap: false,
                    style: DaywellTypography.withTabularFigures(
                      textTheme.labelMedium?.copyWith(
                            color: numberColor,
                            fontWeight: isSelected || inspection.isToday
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ) ??
                          DaywellTypography.footnote(color: numberColor),
                    ),
                  ),
                  const SizedBox(height: 2),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 14),
                    child: Center(
                      child: DailyRhythmCalendarCellMarker(
                        inspection: inspection,
                        isSelected: isSelected,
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
