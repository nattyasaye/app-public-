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
import 'calendar_event_cards.dart';
import 'calendar_style_helpers.dart';

/// Week view supporting both wide (>=840dp) 7-column layout and compact week
/// strip + Selected Day schedule + Mon–Sun summary list.
class CalendarWeekView extends StatelessWidget {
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
    final selectedDayTasks = TaskCalendarEngine.occurrencesOnDate(
      weekOccurrences,
      selectedDate,
    );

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
                    Text(
                      'Week of $primarySpan',
                      style: textTheme.titleSmall?.copyWith(
                        color: semantic.textPrimary,
                        fontWeight: FontWeight.w700,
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
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final isWide =
                constraints.maxWidth >= SharedDesignTokens.breakpointExpanded;
            if (isWide) {
              return _buildWideWeekBoard(
                context: context,
                weekDates: weekDates,
                weekOccurrences: weekOccurrences,
                primarySystem: primarySystem,
              );
            }
            return _buildCompactWeekStrip(
              context: context,
              weekDates: weekDates,
              weekOccurrences: weekOccurrences,
              primarySystem: primarySystem,
            );
          },
        ),
        const SizedBox(height: SharedDesignTokens.spacingMd),
        DaywellSectionHeader(
          title:
              'Selected Day · ${SharedDateFormatter.formatDual(selectedDate)}',
          actionLabel: 'Add Event',
          onActionPressed: () => onAddEvent(selectedDate),
        ),
        const SizedBox(height: SharedDesignTokens.spacingSm),
        CalendarSplitDaySchedule(
          date: selectedDate,
          events: calendarState.events,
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
        const SizedBox(height: SharedDesignTokens.spacingMd),
        Text(
          'THIS WEEK (MON–SUN)',
          style: DaywellTypography.caption(color: semantic.textMuted)
              .copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.6),
        ),
        const SizedBox(height: SharedDesignTokens.spacingSm),
        for (final day in weekDates)
          _buildWeekSummaryRow(
            context: context,
            day: day,
            weekOccurrences: weekOccurrences,
            primarySystem: primarySystem,
          ),
      ],
    );
  }

  Widget _buildWideWeekBoard({
    required BuildContext context,
    required List<CalendarDate> weekDates,
    required List<TaskCalendarOccurrence> weekOccurrences,
    required CalendarSystem primarySystem,
  }) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return DaywellCard(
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
                    final split = CalendarViewHelpers.groupEventsForDaySplit(
                      calendarState.events,
                      day,
                      categoryFilter: effectiveCategoryFilter,
                    );
                    final dayTasks = TaskCalendarEngine.occurrencesOnDate(
                      weekOccurrences,
                      day,
                    );
                    final dayRhythm = rhythmSummary != null
                        ? DailyRhythmWorkflows.describeCalendarDay(
                            dateIso: day.toIsoString(),
                            timelineSummary: rhythmSummary!,
                          )
                        : null;
                    final showDayRhythmMarker = dayRhythm != null &&
                        DailyRhythmCalendarCellMarker.shouldDisplay(dayRhythm);

                    return Container(
                      margin: EdgeInsets.only(
                        right: i < weekDates.length - 1 ? 6 : 0,
                      ),
                      padding: const EdgeInsets.all(
                        SharedDesignTokens.spacingXs,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? colorScheme.primaryContainer
                            : isToday
                                ? semantic.surfaceSubtle
                                : semantic.card,
                        borderRadius: BorderRadius.circular(
                          SharedDesignTokens.radiusSm,
                        ),
                        border: Border.all(
                          color: isSelected
                              ? colorScheme.primary
                              : semantic.border,
                          width: isSelected ? 1.5 : 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(
                              SharedDesignTokens.radiusSm,
                            ),
                            onTap: () => onSelectDate(day),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                  horizontal: 2,
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          day.shortEnglishWeekdayName
                                              .toUpperCase(),
                                          style: textTheme.labelSmall?.copyWith(
                                            color: isSelected
                                                ? colorScheme.primary
                                                : semantic.textMuted,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        if (showDayRhythmMarker)
                                          DailyRhythmCalendarCellMarker(
                                            inspection: dayRhythm,
                                            isSelected: false,
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '$primaryDay',
                                      style: textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: isSelected
                                            ? colorScheme.onPrimaryContainer
                                            : semantic.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      secondaryCue,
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
                          Divider(height: 8, color: semantic.divider),
                          for (final ev in split.allDayEvents)
                            _buildWeekColumnEventChip(
                              context,
                              ev,
                              day: day,
                              isAllDayBucket: true,
                            ),
                          for (final ev in split.timedEvents)
                            _buildWeekColumnEventChip(
                              context,
                              ev,
                              day: day,
                              isAllDayBucket: false,
                            ),
                          for (final occ in dayTasks)
                            _buildWeekColumnTaskChip(context, occ),
                          if (split.allDayEvents.isEmpty &&
                              split.timedEvents.isEmpty &&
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
    required List<TaskCalendarOccurrence> weekOccurrences,
    required CalendarSystem primarySystem,
  }) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return DaywellCard(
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
                    calendarState.events,
                    day,
                    categoryFilter: effectiveCategoryFilter,
                  );
                  final dayTasks = TaskCalendarEngine.occurrencesOnDate(
                    weekOccurrences,
                    day,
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
                          ? colorScheme.primaryContainer
                          : semantic.card;
                  final fgColor = isSelected
                      ? colorScheme.onPrimary
                      : isToday
                          ? colorScheme.onPrimaryContainer
                          : semantic.textPrimary;

                  return Semantics(
                    label: '${day.englishWeekdayName} ${day.toIsoString()}',
                    selected: isSelected,
                    child: InkWell(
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
                          borderRadius: BorderRadius.circular(
                            SharedDesignTokens.radiusSm,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              day.shortEnglishWeekdayName.toUpperCase(),
                              style: textTheme.labelSmall?.copyWith(
                                fontSize: 10,
                                color: isSelected
                                    ? fgColor
                                    : semantic.textMuted,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$primaryDay',
                              style: textTheme.labelLarge?.copyWith(
                                color: fgColor,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '$secondaryDay',
                              style: textTheme.labelSmall?.copyWith(
                                fontSize: 10,
                                color: isSelected
                                    ? fgColor
                                    : semantic.textMuted,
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
    required List<TaskCalendarOccurrence> weekOccurrences,
    required CalendarSystem primarySystem,
  }) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isSelected = day == selectedDate;
    final isToday = day == today;
    final eth = day.toEthiopian();
    final split = CalendarViewHelpers.groupEventsForDaySplit(
      calendarState.events,
      day,
      categoryFilter: effectiveCategoryFilter,
    );
    final dayTasks = TaskCalendarEngine.occurrencesOnDate(weekOccurrences, day);
    final dayHeading = primarySystem == CalendarSystem.ethiopian
        ? '${day.shortEnglishWeekdayName}, ${eth.englishMonthName} ${eth.day}'
        : '${day.shortEnglishWeekdayName}, ${day.gregorianShortMonthName} ${day.day}';
    final secondaryHeading = primarySystem == CalendarSystem.ethiopian
        ? '${day.gregorianShortMonthName} ${day.day}'
        : '${eth.englishMonthName.substring(0, 3)} ${eth.day}';

    final bool hasItems = split.allDayEvents.isNotEmpty ||
        split.timedEvents.isNotEmpty ||
        dayTasks.isNotEmpty;

    if (!hasItems && !isSelected) {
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
                            color: semantic.textPrimary,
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
        color: isSelected ? semantic.surfaceSubtle : semantic.card,
        borderColor: isSelected ? colorScheme.primary : null,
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
                          color: isSelected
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
                DaywellIconButton(
                  icon: Icons.add,
                  iconSize: DaywellIconSize.sm,
                  tooltip: 'Add event on ${day.toIsoString()}',
                  onPressed: () => onAddEvent(day),
                ),
              ],
            ),
            if (!hasItems)
              Text(
                'No events or tasks',
                style: textTheme.bodySmall?.copyWith(
                  color: semantic.textMuted,
                ),
              )
            else ...[
              const SizedBox(height: SharedDesignTokens.spacingXs),
              for (final ev in [...split.allDayEvents, ...split.timedEvents])
                _buildCompactWeekEventRow(context, ev, day),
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
          ],
        ),
      ),
    );
  }

  Widget _buildCompactWeekEventRow(
    BuildContext context,
    CalendarEventEntity ev,
    CalendarDate day,
  ) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final accent = calendarCategoryAccentColor(context, ev.category);
    final multiDay = CalendarViewHelpers.describeMultiDayEvent(
      ev,
      targetDate: day,
    );

    return InkWell(
      onTap: () => onEditEvent(ev),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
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
    CalendarEventEntity ev, {
    required CalendarDate day,
    required bool isAllDayBucket,
  }) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final accent = calendarCategoryAccentColor(context, ev.category);
    final multiDay = CalendarViewHelpers.describeMultiDayEvent(
      ev,
      targetDate: day,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        onTap: () => onEditEvent(ev),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: isAllDayBucket
                  ? colorScheme.primaryContainer
                  : semantic.surfaceSubtle,
              borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
              border: Border(
                left: BorderSide(color: accent, width: 3),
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
                      ? (multiDay.dayProgressLabel ?? multiDay.contextTimeLabel)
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
            child: Text(
              occ.task.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelSmall?.copyWith(
                fontSize: 10,
                decoration: occ.completed ? TextDecoration.lineThrough : null,
                color: occ.completed
                    ? semantic.textDisabled
                    : semantic.onInfoContainer,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
