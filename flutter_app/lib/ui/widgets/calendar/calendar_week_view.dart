import 'package:flutter/material.dart';

import '../../../application/calendar/calendar_state.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/calendar/calendar_view_helpers.dart';
import '../../../domain/daily_rhythm/daily_rhythm_models.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../../../domain/notes/note_models.dart';
import '../../../domain/tasks/task_calendar_engine.dart';
import '../../../domain/tasks/task_models.dart';
import '../daily_rhythm_dashboard_widgets.dart';
import '../shared_ui_widgets.dart';
import 'calendar_cell_indicators.dart';
import 'calendar_day_timeline_helper.dart';
import 'calendar_event_cards.dart';
import 'calendar_style_helpers.dart';

/// Refined Stage C2.3 Week view supporting a wide (>=840dp) 7-column board
/// and a compact phone week strip + focused Selected Day + de-duplicated
/// Other Days overview.
class CalendarWeekView extends StatelessWidget {
  static const ValueKey<String> openDayButtonKey =
      ValueKey<String>('calendar_week_open_day_button');
  static const ValueKey<String> wideBoardKey =
      ValueKey<String>('calendar_week_wide_board');
  static const ValueKey<String> compactStripKey =
      ValueKey<String>('calendar_week_compact_strip');
  static const ValueKey<String> otherDaysSectionKey =
      ValueKey<String>('calendar_week_other_days_section');

  static ValueKey<String> dayStripCellKey(CalendarDate date) =>
      ValueKey<String>('calendar_week_day_${date.toIsoString()}');

  final CalendarModuleState calendarState;
  final CalendarDate selectedDate;
  final CalendarDate today;
  final List<TaskEntity> allTasks;
  final List<NoteEntity>? notes;
  final String effectiveCategoryFilter;
  final DailyRhythmTimelineSummary? rhythmSummary;
  final DailyRhythmCalendarDayInspection? selectedRhythmInspection;
  final ValueChanged<int> onStepWeek;
  final ValueChanged<CalendarDate> onSelectDate;
  final VoidCallback? onOpenDay;
  final void Function(CalendarEventEntity event) onEditEvent;
  final void Function(CalendarDate date) onAddEvent;
  final void Function(String taskId)? onOpenTask;
  final void Function(TaskEntity task)? onToggleTask;

  const CalendarWeekView({
    super.key,
    required this.calendarState,
    required this.selectedDate,
    required this.today,
    required this.allTasks,
    this.notes,
    required this.effectiveCategoryFilter,
    required this.rhythmSummary,
    required this.selectedRhythmInspection,
    required this.onStepWeek,
    required this.onSelectDate,
    this.onOpenDay,
    required this.onEditEvent,
    required this.onAddEvent,
    this.onOpenTask,
    this.onToggleTask,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final primarySystem = calendarState.primaryCalendarSystem;
    final secondarySystem = primarySystem == CalendarSystem.gregorian
        ? CalendarSystem.ethiopian
        : CalendarSystem.gregorian;
    final weekDates = CalendarViewHelpers.buildWeekDates(selectedDate);
    final weekRange = DateRange(start: weekDates.first, end: weekDates.last);
    final weekOccurrences = TaskCalendarEngine.projectTasksForDateRange(
      allTasks,
      weekRange,
    );
    final dedupedEvents = CalendarDayTimelineHelper.deduplicateEvents(
      calendarState.events,
    );
    final selectedDayTasks = CalendarDayTimelineHelper.deduplicateTasks(
      TaskCalendarEngine.occurrencesOnDate(weekOccurrences, selectedDate),
    );
    final otherWeekDays =
        weekDates.where((day) => day != selectedDate).toList(growable: false);

    final primarySpan = CalendarViewHelpers.formatShortDateSpanForSystem(
      weekDates.first,
      weekDates.last,
      primarySystem,
    );
    final secondarySpan = CalendarViewHelpers.formatShortDateSpanForSystem(
      weekDates.first,
      weekDates.last,
      secondarySystem,
    );

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final isWide =
            constraints.maxWidth >= SharedDesignTokens.breakpointExpanded;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DaywellCard(
              color: semantic.surfaceSubtle,
              padding: const EdgeInsets.symmetric(
                horizontal: SharedDesignTokens.spacingCompact,
                vertical: SharedDesignTokens.spacingSm,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.view_week_outlined,
                    size: DaywellIconSize.sm,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingSm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            'Week of $primarySpan',
                            style: textTheme.titleSmall?.copyWith(
                              color: semantic.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          secondarySpan,
                          style: textTheme.labelSmall?.copyWith(
                            color: semantic.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  DaywellIconButton(
                    icon: Icons.chevron_left,
                    tooltip: 'Previous Week',
                    onPressed: () => onStepWeek(-1),
                  ),
                  DaywellIconButton(
                    icon: Icons.chevron_right,
                    tooltip: 'Next Week',
                    onPressed: () => onStepWeek(1),
                  ),
                ],
              ),
            ),
            const SizedBox(height: SharedDesignTokens.spacingCompact),
            if (isWide)
              _buildWideWeekBoard(
                context: context,
                weekDates: weekDates,
                dedupedEvents: dedupedEvents,
                weekOccurrences: weekOccurrences,
                primarySystem: primarySystem,
              )
            else
              _buildCompactWeekStrip(
                context: context,
                weekDates: weekDates,
                dedupedEvents: dedupedEvents,
                weekOccurrences: weekOccurrences,
                primarySystem: primarySystem,
              ),
            const SizedBox(height: SharedDesignTokens.spacingMd),
            _buildSelectedDayHeader(
              context: context,
              primarySystem: primarySystem,
            ),
            const SizedBox(height: SharedDesignTokens.spacingSm),
            CalendarSplitDaySchedule(
              date: selectedDate,
              events: dedupedEvents,
              dayTasks: selectedDayTasks,
              notes: notes,
              categoryFilter: effectiveCategoryFilter,
              onEditEvent: onEditEvent,
              onAddEvent: onAddEvent,
              onOpenTask: onOpenTask,
              onToggleTask: onToggleTask,
            ),
            if (selectedRhythmInspection case final inspection?) ...[
              const SizedBox(height: SharedDesignTokens.spacingCompact),
              DailyRhythmCalendarDetailCard(inspection: inspection),
            ],
            // On wide layouts the 7-column board already presents all 7 days
            // side by side; on compact layouts list only the other 6 days so
            // the selected day's events and tasks are never duplicated.
            if (!isWide) ...[
              const SizedBox(height: SharedDesignTokens.spacingMd),
              Semantics(
                header: true,
                child: Text(
                  'OTHER DAYS THIS WEEK',
                  key: otherDaysSectionKey,
                  style: DaywellTypography.caption(color: semantic.textMuted)
                      .copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              for (final day in otherWeekDays)
                _buildWeekSummaryRow(
                  context: context,
                  day: day,
                  dedupedEvents: dedupedEvents,
                  weekOccurrences: weekOccurrences,
                  primarySystem: primarySystem,
                ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildSelectedDayHeader({
    required BuildContext context,
    required CalendarSystem primarySystem,
  }) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final isToday = selectedDate == today;
    final eth = selectedDate.toEthiopian();
    final primaryLabel = primarySystem == CalendarSystem.ethiopian
        ? '${selectedDate.shortEnglishWeekdayName}, '
            '${eth.englishMonthName} ${eth.day}, ${eth.year} E.C.'
        : '${selectedDate.shortEnglishWeekdayName}, '
            '${selectedDate.gregorianShortMonthName} '
            '${selectedDate.day}, ${selectedDate.year}';
    final secondaryLabel = primarySystem == CalendarSystem.ethiopian
        ? '${selectedDate.gregorianShortMonthName} '
            '${selectedDate.day}, ${selectedDate.year}'
        : '${eth.englishMonthName} ${eth.day}, ${eth.year} E.C.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: SharedDesignTokens.spacingXs,
          runSpacing: SharedDesignTokens.spacingXs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Selected Day · $primaryLabel',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: semantic.textPrimary,
                ),
              ),
            ),
            if (isToday)
              const DaywellStatusBadge(
                label: 'Today',
                tone: DaywellStatusTone.info,
                showIcon: false,
              ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          secondaryLabel,
          style: textTheme.labelSmall?.copyWith(color: semantic.textMuted),
        ),
        const SizedBox(height: SharedDesignTokens.spacingXs),
        Wrap(
          spacing: SharedDesignTokens.spacingSm,
          runSpacing: SharedDesignTokens.spacingXs,
          alignment: WrapAlignment.end,
          children: [
            if (onOpenDay != null)
              DaywellButton(
                key: openDayButtonKey,
                label: 'Open Day',
                variant: DaywellButtonVariant.text,
                size: DaywellButtonSize.compact,
                trailingIcon: Icons.chevron_right,
                onPressed: onOpenDay,
              ),
            DaywellButton(
              label: 'Add Event',
              variant: DaywellButtonVariant.text,
              size: DaywellButtonSize.compact,
              onPressed: () => onAddEvent(selectedDate),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _openRhythmDetailSheet(
    BuildContext context,
    DailyRhythmCalendarDayInspection inspection,
  ) {
    return showDaywellSheet<void>(
      context: context,
      detent: DaywellSheetDetent.fit,
      useFinanceTheme: false,
      builder: (BuildContext sheetContext) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            SharedDesignTokens.spacingMd,
            SharedDesignTokens.spacingXs,
            SharedDesignTokens.spacingMd,
            SharedDesignTokens.spacingLg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Daily Rhythm',
                        style: DaywellTypography.title3(
                          color: sheetContext.daywellColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  DaywellIconButton(
                    icon: DaywellIcons.close,
                    tooltip: 'Close Daily Rhythm',
                    onPressed: () => Navigator.of(sheetContext).pop(),
                  ),
                ],
              ),
              const SizedBox(height: SharedDesignTokens.spacingSm),
              DailyRhythmCalendarDetailCard(inspection: inspection),
            ],
          ),
        );
      },
    );
  }

  Widget _buildWideWeekBoard({
    required BuildContext context,
    required List<CalendarDate> weekDates,
    required List<CalendarEventEntity> dedupedEvents,
    required List<TaskCalendarOccurrence> weekOccurrences,
    required CalendarSystem primarySystem,
  }) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return DaywellCard(
      key: wideBoardKey,
      padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < weekDates.length; i++)
              Expanded(
                child: Builder(
                  builder: (_) {
                    final day = weekDates[i];
                    final isSelected = day == selectedDate;
                    final isToday = day == today;
                    final eth = day.toEthiopian();
                    final primaryDay = primarySystem == CalendarSystem.ethiopian
                        ? eth.day
                        : day.day;
                    final secondaryCue = primarySystem ==
                            CalendarSystem.ethiopian
                        ? '${day.gregorianShortMonthName} ${day.day}'
                        : '${eth.englishMonthName.substring(0, 3)} ${eth.day}';
                    final split =
                        CalendarViewHelpers.groupEventOccurrencesForDaySplit(
                      dedupedEvents,
                      day,
                      categoryFilter: effectiveCategoryFilter,
                    );
                    final dayTasks = CalendarDayTimelineHelper.deduplicateTasks(
                      TaskCalendarEngine.occurrencesOnDate(
                        weekOccurrences,
                        day,
                      ),
                    );
                    final dayRhythm = rhythmSummary != null
                        ? DailyRhythmWorkflows.describeCalendarDay(
                            dateIso: day.toIsoString(),
                            timelineSummary: rhythmSummary!,
                          )
                        : null;
                    final showDayRhythmMarker = dayRhythm != null &&
                        DailyRhythmCalendarCellMarker.shouldDisplay(dayRhythm);

                    final Color columnBg = isSelected
                        ? colorScheme.primaryContainer.withValues(alpha: 0.55)
                        : isToday
                            ? colorScheme.primaryContainer
                                .withValues(alpha: 0.25)
                            : semantic.card;
                    final Color borderColor = isSelected
                        ? colorScheme.primary
                        : isToday
                            ? colorScheme.primary.withValues(alpha: 0.65)
                            : semantic.border;
                    final double borderWidth =
                        isSelected ? 1.5 : (isToday ? 1.25 : 1.0);

                    return Container(
                      margin: EdgeInsets.only(
                        right: i < weekDates.length - 1 ? 6 : 0,
                      ),
                      padding: const EdgeInsets.all(
                        SharedDesignTokens.spacingXs,
                      ),
                      decoration: BoxDecoration(
                        color: columnBg,
                        borderRadius: BorderRadius.circular(
                          SharedDesignTokens.radiusSm,
                        ),
                        border: Border.all(
                          color: borderColor,
                          width: borderWidth,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Semantics(
                                  button: true,
                                  selected: isSelected,
                                  label: '${day.englishWeekdayName} '
                                      '${day.toIsoString()}'
                                      '${isToday ? ', Today' : ''}'
                                      '${isSelected ? ', selected' : ''}',
                                  excludeSemantics: true,
                                  child: InkWell(
                                    key: dayStripCellKey(day),
                                    borderRadius: BorderRadius.circular(
                                      SharedDesignTokens.radiusSm,
                                    ),
                                    onTap: () => onSelectDate(day),
                                    child: ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(minHeight: 48),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 4,
                                          horizontal: 2,
                                        ),
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Text(
                                              day.shortEnglishWeekdayName
                                                  .toUpperCase(),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: textTheme.labelSmall
                                                  ?.copyWith(
                                                color: (isSelected || isToday)
                                                    ? colorScheme.primary
                                                    : semantic.textMuted,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '$primaryDay',
                                              style: textTheme.titleMedium
                                                  ?.copyWith(
                                                fontWeight: FontWeight.w800,
                                                color: isSelected
                                                    ? colorScheme
                                                        .onPrimaryContainer
                                                    : isToday
                                                        ? colorScheme.primary
                                                        : semantic.textPrimary,
                                              ),
                                            ),
                                            Text(
                                              secondaryCue,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: textTheme.labelSmall
                                                  ?.copyWith(
                                                fontSize: 10,
                                                color: semantic.textMuted,
                                              ),
                                            ),
                                            if (isToday) ...[
                                              const SizedBox(height: 2),
                                              Text(
                                                'TODAY',
                                                style: textTheme.labelSmall
                                                    ?.copyWith(
                                                  fontSize: 9,
                                                  letterSpacing: 0.4,
                                                  fontWeight: FontWeight.w800,
                                                  color: colorScheme.primary,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (showDayRhythmMarker)
                                Semantics(
                                  button: true,
                                  label:
                                      'Daily Rhythm for ${day.toIsoString()}',
                                  excludeSemantics: true,
                                  child: Tooltip(
                                    message: 'View Daily Rhythm',
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(
                                        SharedDesignTokens.radiusSm,
                                      ),
                                      onTap: () => _openRhythmDetailSheet(
                                        context,
                                        dayRhythm,
                                      ),
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          minWidth: 48,
                                          minHeight: 48,
                                        ),
                                        child: Center(
                                          child: DailyRhythmCalendarCellMarker(
                                            inspection: dayRhythm,
                                            isSelected: false,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          Divider(height: 8, color: semantic.divider),
                          for (final occ in split.allDayOccurrences)
                            _buildWeekColumnEventChip(
                              context,
                              occ,
                              day: day,
                              isAllDayBucket: true,
                            ),
                          for (final occ in split.timedOccurrences)
                            _buildWeekColumnEventChip(
                              context,
                              occ,
                              day: day,
                              isAllDayBucket: false,
                            ),
                          for (final occ in dayTasks)
                            _buildWeekColumnTaskChip(context, occ),
                          if (split.allDayOccurrences.isEmpty &&
                              split.timedOccurrences.isEmpty &&
                              dayTasks.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Text(
                                'Free',
                                textAlign: TextAlign.center,
                                style: textTheme.labelSmall?.copyWith(
                                  color: semantic.textDisabled,
                                ),
                              ),
                            ),
                          const Spacer(),
                          Align(
                            alignment: Alignment.center,
                            child: DaywellIconButton(
                              icon: Icons.add,
                              iconSize: DaywellIconSize.sm,
                              tooltip: 'Add event on ${day.toIsoString()}',
                              onPressed: () => onAddEvent(day),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactWeekStrip({
    required BuildContext context,
    required List<CalendarDate> weekDates,
    required List<CalendarEventEntity> dedupedEvents,
    required List<TaskCalendarOccurrence> weekOccurrences,
    required CalendarSystem primarySystem,
  }) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return DaywellCard(
      key: compactStripKey,
      padding: const EdgeInsets.all(SharedDesignTokens.spacingSm),
      child: Row(
        children: [
          for (final day in weekDates)
            Expanded(
              child: Builder(
                builder: (_) {
                  final isSelected = day == selectedDate;
                  final isToday = day == today;
                  final eth = day.toEthiopian();
                  final primaryDay = primarySystem == CalendarSystem.ethiopian
                      ? eth.day
                      : day.day;
                  final secondaryDay = primarySystem == CalendarSystem.ethiopian
                      ? day.day
                      : eth.day;
                  final indicators =
                      CalendarViewHelpers.filterEventsForMonthCell(
                    dedupedEvents,
                    day,
                    categoryFilter: effectiveCategoryFilter,
                  );
                  final dayTasks = CalendarDayTimelineHelper.deduplicateTasks(
                    TaskCalendarEngine.occurrencesOnDate(weekOccurrences, day),
                  );
                  final hasStoredTasks =
                      dayTasks.any((t) => !t.isProjectedOccurrence);
                  final hasProjectedTasks =
                      dayTasks.any((t) => t.isProjectedOccurrence);
                  final dayRhythm = rhythmSummary != null
                      ? DailyRhythmWorkflows.describeCalendarDay(
                          dateIso: day.toIsoString(),
                          timelineSummary: rhythmSummary!,
                        )
                      : null;

                  final bgColor = isSelected
                      ? colorScheme.primary
                      : isToday
                          ? colorScheme.primaryContainer.withValues(alpha: 0.55)
                          : semantic.card;
                  final fgColor = isSelected
                      ? colorScheme.onPrimary
                      : isToday
                          ? colorScheme.primary
                          : semantic.textPrimary;
                  final border = (!isSelected && isToday)
                      ? Border.all(color: colorScheme.primary, width: 1.25)
                      : null;

                  return Semantics(
                    button: true,
                    label: '${day.englishWeekdayName} ${day.toIsoString()}'
                        '${isToday ? ', Today' : ''}'
                        '${isSelected ? ', selected' : ''}',
                    selected: isSelected,
                    excludeSemantics: true,
                    child: InkWell(
                      key: dayStripCellKey(day),
                      borderRadius: BorderRadius.circular(
                        SharedDesignTokens.radiusSm,
                      ),
                      onTap: () => onSelectDate(day),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 62),
                        padding: const EdgeInsets.symmetric(
                          vertical: 4,
                          horizontal: 2,
                        ),
                        decoration: BoxDecoration(
                          color: bgColor,
                          border: border,
                          borderRadius: BorderRadius.circular(
                            SharedDesignTokens.radiusSm,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                day.shortEnglishWeekdayName.toUpperCase(),
                                maxLines: 1,
                                style: textTheme.labelSmall?.copyWith(
                                  fontSize: 10,
                                  color: isSelected
                                      ? fgColor.withValues(alpha: 0.85)
                                      : isToday
                                          ? colorScheme.primary
                                          : semantic.textMuted,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(height: 2),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '$primaryDay',
                                maxLines: 1,
                                style: textTheme.labelLarge?.copyWith(
                                  color: fgColor,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (isSelected && isToday)
                              Container(
                                width: 14,
                                height: 2,
                                margin: const EdgeInsets.only(top: 1),
                                decoration: BoxDecoration(
                                  color: colorScheme.onPrimary,
                                  borderRadius: BorderRadius.circular(1),
                                ),
                              ),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '$secondaryDay',
                                maxLines: 1,
                                style: textTheme.labelSmall?.copyWith(
                                  fontSize: 10,
                                  color: isSelected
                                      ? fgColor.withValues(alpha: 0.85)
                                      : semantic.textMuted,
                                ),
                              ),
                            ),
                            const SizedBox(height: 2),
                            CalendarCellIndicators(
                              cellRhythm: dayRhythm,
                              isSelected: isSelected,
                              eventIndicators: indicators,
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
    );
  }

  Widget _buildWeekSummaryRow({
    required BuildContext context,
    required CalendarDate day,
    required List<CalendarEventEntity> dedupedEvents,
    required List<TaskCalendarOccurrence> weekOccurrences,
    required CalendarSystem primarySystem,
  }) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isToday = day == today;
    final eth = day.toEthiopian();
    final split = CalendarViewHelpers.groupEventOccurrencesForDaySplit(
      dedupedEvents,
      day,
      categoryFilter: effectiveCategoryFilter,
    );
    final dayTasks = CalendarDayTimelineHelper.deduplicateTasks(
      TaskCalendarEngine.occurrencesOnDate(weekOccurrences, day),
    );
    final dayRhythm = rhythmSummary != null
        ? DailyRhythmWorkflows.describeCalendarDay(
            dateIso: day.toIsoString(),
            timelineSummary: rhythmSummary!,
          )
        : null;
    final showRhythmMarker = dayRhythm != null &&
        DailyRhythmCalendarCellMarker.shouldDisplay(dayRhythm);

    final dayHeading = primarySystem == CalendarSystem.ethiopian
        ? '${day.shortEnglishWeekdayName}, ${eth.englishMonthName} ${eth.day}'
        : '${day.shortEnglishWeekdayName}, '
            '${day.gregorianShortMonthName} ${day.day}';
    final secondaryHeading = primarySystem == CalendarSystem.ethiopian
        ? '${day.gregorianShortMonthName} ${day.day}'
        : '${eth.englishMonthName.substring(0, 3)} ${eth.day}';

    final bool hasItems = split.allDayOccurrences.isNotEmpty ||
        split.timedOccurrences.isNotEmpty ||
        dayTasks.isNotEmpty;

    if (!hasItems) {
      return Container(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: semantic.divider),
          ),
        ),
        child: InkWell(
          onTap: () => onSelectDate(day),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SharedDesignTokens.spacingXs,
                vertical: SharedDesignTokens.spacingXs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: SharedDesignTokens.spacingXs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          dayHeading,
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: isToday
                                ? colorScheme.primary
                                : semantic.textPrimary,
                          ),
                        ),
                        Text(
                          secondaryHeading,
                          style: textTheme.labelSmall?.copyWith(
                            color: semantic.textMuted,
                          ),
                        ),
                        if (isToday)
                          const DaywellStatusBadge(
                            label: 'Today',
                            tone: DaywellStatusTone.info,
                            showIcon: false,
                          ),
                      ],
                    ),
                  ),
                  if (showRhythmMarker) ...[
                    Semantics(
                      button: true,
                      label: 'Daily Rhythm for ${day.toIsoString()}',
                      excludeSemantics: true,
                      child: Tooltip(
                        message: 'View Daily Rhythm',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(
                            SharedDesignTokens.radiusSm,
                          ),
                          onTap: () =>
                              _openRhythmDetailSheet(context, dayRhythm),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            child: Center(
                              child: DailyRhythmCalendarCellMarker(
                                inspection: dayRhythm,
                                isSelected: false,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  Text(
                    'Free',
                    style: textTheme.labelSmall?.copyWith(
                      color: semantic.textMuted,
                    ),
                  ),
                  const SizedBox(width: SharedDesignTokens.spacingXs),
                  DaywellIconButton(
                    icon: Icons.add,
                    iconSize: DaywellIconSize.sm,
                    tooltip: 'Add event on ${day.toIsoString()}',
                    onPressed: () => onAddEvent(day),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: SharedDesignTokens.spacingSm),
      child: DaywellCard(
        color: semantic.card,
        borderColor:
            isToday ? colorScheme.primary.withValues(alpha: 0.65) : null,
        padding: const EdgeInsets.all(SharedDesignTokens.spacingCompact),
        onTap: () => onSelectDate(day),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: SharedDesignTokens.spacingXs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        dayHeading,
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: isToday
                              ? colorScheme.primary
                              : semantic.textPrimary,
                        ),
                      ),
                      Text(
                        secondaryHeading,
                        style: textTheme.labelSmall?.copyWith(
                          color: semantic.textMuted,
                        ),
                      ),
                      if (isToday)
                        const DaywellStatusBadge(
                          label: 'Today',
                          tone: DaywellStatusTone.info,
                          showIcon: false,
                        ),
                    ],
                  ),
                ),
                if (showRhythmMarker)
                  Semantics(
                    button: true,
                    label: 'Daily Rhythm for ${day.toIsoString()}',
                    excludeSemantics: true,
                    child: Tooltip(
                      message: 'View Daily Rhythm',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(
                          SharedDesignTokens.radiusSm,
                        ),
                        onTap: () => _openRhythmDetailSheet(context, dayRhythm),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          child: Center(
                            child: DailyRhythmCalendarCellMarker(
                              inspection: dayRhythm,
                              isSelected: false,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                DaywellIconButton(
                  icon: Icons.add,
                  iconSize: DaywellIconSize.sm,
                  tooltip: 'Add event on ${day.toIsoString()}',
                  onPressed: () => onAddEvent(day),
                ),
              ],
            ),
            const SizedBox(height: SharedDesignTokens.spacingXs),
            for (final occ in [
              ...split.allDayOccurrences,
              ...split.timedOccurrences,
            ])
              _buildCompactWeekEventRow(context, occ, day),
            for (final occ in dayTasks)
              InkWell(
                onTap: onOpenTask != null
                    ? () => onOpenTask!(occ.sourceTaskId)
                    : (!occ.isProjectedOccurrence && onToggleTask != null)
                        ? () => onToggleTask!(occ.task)
                        : null,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Icon(
                          occ.isProjectedOccurrence
                              ? Icons.repeat
                              : occ.completed
                                  ? Icons.check_circle
                                  : Icons.radio_button_unchecked,
                          size: DaywellIconSize.xs,
                          color: occ.isProjectedOccurrence
                              ? semantic.transfer
                              : semantic.info,
                        ),
                        const SizedBox(width: SharedDesignTokens.spacingXs),
                        Expanded(
                          child: Text(
                            occ.task.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall?.copyWith(
                              decoration: occ.completed
                                  ? TextDecoration.lineThrough
                                  : null,
                              color: occ.completed
                                  ? semantic.textDisabled
                                  : semantic.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactWeekEventRow(
    BuildContext context,
    CalendarEventOccurrence occ,
    CalendarDate day,
  ) {
    final ev = occ.event;
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final accent = calendarCategoryAccentColor(context, ev.category);
    final multiDay = CalendarViewHelpers.describeMultiDayEvent(
      ev,
      targetDate: day,
      occurrenceRange: occ.range,
    );

    return InkWell(
      onTap: () => onEditEvent(ev),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              if (multiDay.isMultiDay)
                Container(
                  width: 3,
                  height: 18,
                  decoration: BoxDecoration(
                    color: colorScheme.primary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                )
              else
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                ),
              const SizedBox(width: SharedDesignTokens.spacingXs),
              Text(
                multiDay.contextTimeLabel,
                style: textTheme.labelSmall?.copyWith(
                  color: semantic.textMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: SharedDesignTokens.spacingXs),
              Expanded(
                child: Text(
                  ev.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: semantic.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (ev.hasReminder)
                Icon(
                  Icons.notifications_active_outlined,
                  size: DaywellIconSize.xs,
                  color: colorScheme.primary,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWeekColumnEventChip(
    BuildContext context,
    CalendarEventOccurrence occ, {
    required CalendarDate day,
    required bool isAllDayBucket,
  }) {
    final ev = occ.event;
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final accent = calendarCategoryAccentColor(context, ev.category);
    final multiDay = CalendarViewHelpers.describeMultiDayEvent(
      ev,
      targetDate: day,
      occurrenceRange: occ.range,
    );
    final continuesFromPrev =
        multiDay.isMultiDay && multiDay.startDate.isBefore(day);
    final continuesToNext =
        multiDay.isMultiDay && multiDay.endDate.isAfter(day);
    final chipRadius = BorderRadius.horizontal(
      left: Radius.circular(
        continuesFromPrev ? 0 : SharedDesignTokens.radiusSm,
      ),
      right: Radius.circular(
        continuesToNext ? 0 : SharedDesignTokens.radiusSm,
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        borderRadius: chipRadius,
        onTap: () => onEditEvent(ev),
        child: ClipRRect(
          borderRadius: chipRadius,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                color: isAllDayBucket
                    ? colorScheme.primaryContainer
                    : semantic.surfaceSubtle,
                border: Border(
                  left: BorderSide(
                    color: continuesFromPrev ? colorScheme.primary : accent,
                    width: continuesFromPrev ? 1.5 : 3,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          ev.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: isAllDayBucket
                                ? colorScheme.onPrimaryContainer
                                : semantic.textPrimary,
                          ),
                        ),
                      ),
                      if (ev.hasReminder)
                        Icon(
                          Icons.notifications_active_outlined,
                          size: 11,
                          color: colorScheme.primary,
                        ),
                    ],
                  ),
                  Text(
                    multiDay.isMultiDay
                        ? (multiDay.dayProgressLabel ??
                            multiDay.contextTimeLabel)
                        : (ev.startTime ?? 'All Day'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelSmall?.copyWith(
                      fontSize: 10,
                      color: semantic.textMuted,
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

  Widget _buildWeekColumnTaskChip(
    BuildContext context,
    TaskCalendarOccurrence occ,
  ) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        onTap: onOpenTask != null
            ? () => onOpenTask!(occ.sourceTaskId)
            : (!occ.isProjectedOccurrence && onToggleTask != null)
                ? () => onToggleTask!(occ.task)
                : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: occ.isProjectedOccurrence
                  ? semantic.surfaceSubtle
                  : semantic.infoContainer,
              borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
            ),
            child: Row(
              children: [
                Icon(
                  occ.isProjectedOccurrence
                      ? Icons.repeat
                      : occ.completed
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                  size: 12,
                  color: occ.isProjectedOccurrence
                      ? semantic.transfer
                      : semantic.info,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    occ.task.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelSmall?.copyWith(
                      fontSize: 10,
                      decoration:
                          occ.completed ? TextDecoration.lineThrough : null,
                      color: occ.completed
                          ? semantic.textDisabled
                          : semantic.onInfoContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
