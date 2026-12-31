import 'package:flutter/material.dart';

import '../../../application/calendar/calendar_state.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/calendar/calendar_view_helpers.dart';
import '../../../domain/tasks/task_models.dart';
import '../daily_rhythm_dashboard_widgets.dart';
import '../shared_ui_widgets.dart';
import 'calendar_month_activity_helper.dart';
import 'calendar_style_helpers.dart';

/// Alpha opacity for the restrained Timepage-inspired activity tint ramp.
double calendarActivityTintAlpha({
  required CalendarDayActivityLevel level,
  required bool isDark,
  required bool isCurrentMonth,
}) {
  final base = switch (level) {
    CalendarDayActivityLevel.none => 0.0,
    CalendarDayActivityLevel.light => isDark ? 0.11 : 0.06,
    CalendarDayActivityLevel.moderate => isDark ? 0.19 : 0.12,
    CalendarDayActivityLevel.busy => isDark ? 0.28 : 0.19,
  };
  return isCurrentMonth ? base : base * 0.45;
}

/// Resolves the Month cell surface color preserving clear Selected and Today
/// hierarchy alongside restrained activity intensity tinting.
Color calendarActivityCellBackground({
  required BuildContext context,
  required CalendarDayActivityLevel level,
  required bool isSelected,
  required bool isToday,
  required bool isCurrentMonth,
}) {
  final semantic = context.daywellColors;
  final colorScheme = Theme.of(context).colorScheme;
  final isDark = Theme.of(context).brightness == Brightness.dark;
  if (isSelected) return colorScheme.primary;
  if (isToday) return colorScheme.primaryContainer;
  if (level == CalendarDayActivityLevel.none) return semantic.card;
  final alpha = calendarActivityTintAlpha(
    level: level,
    isDark: isDark,
    isCurrentMonth: isCurrentMonth,
  );
  return Color.alphaBlend(
    colorScheme.primary.withValues(alpha: alpha),
    semantic.card,
  );
}

/// Compact segmented selector for Month density modes bound directly to
/// `CalendarModuleState.monthDensityMode`.
class CalendarMonthDensitySelector extends StatelessWidget {
  static const ValueKey<String> controlKey =
      ValueKey<String>('calendar_month_density_control');

  final CalendarMonthDensityMode selectedMode;
  final ValueChanged<CalendarMonthDensityMode> onChanged;
  final Key? widgetKey;

  const CalendarMonthDensitySelector({
    super.key,
    required this.selectedMode,
    required this.onChanged,
    this.widgetKey,
  });

  @override
  Widget build(BuildContext context) {
    return DaywellSegmentedControl<CalendarMonthDensityMode>(
      key: widgetKey ?? controlKey,
      compact: true,
      semanticLabel: 'Month view density mode',
      options: const <DaywellSegmentOption<CalendarMonthDensityMode>>[
        DaywellSegmentOption<CalendarMonthDensityMode>(
          value: CalendarMonthDensityMode.compact,
          label: 'Compact',
        ),
        DaywellSegmentOption<CalendarMonthDensityMode>(
          value: CalendarMonthDensityMode.stacked,
          label: 'Stacked',
        ),
        DaywellSegmentOption<CalendarMonthDensityMode>(
          value: CalendarMonthDensityMode.list,
          label: 'List',
        ),
      ],
      selectedValue: selectedMode,
      onChanged: onChanged,
    );
  }
}

/// Restrained activity tint legend complementing the Month grid.
class CalendarActivityIntensityLegend extends StatelessWidget {
  const CalendarActivityIntensityLegend({super.key});

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Widget swatch(CalendarDayActivityLevel level) {
      final bg = level == CalendarDayActivityLevel.none
          ? semantic.card
          : Color.alphaBlend(
              colorScheme.primary.withValues(
                alpha: calendarActivityTintAlpha(
                  level: level,
                  isDark: isDark,
                  isCurrentMonth: true,
                ),
              ),
              semantic.card,
            );
      return Container(
        width: 11,
        height: 11,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(
            color: semantic.border,
            width: 0.75,
          ),
        ),
      );
    }

    return Semantics(
      label: 'Activity shading shows fewer to more scheduled items per day',
      excludeSemantics: true,
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Activity:',
            style: textTheme.labelSmall?.copyWith(color: semantic.textMuted),
          ),
          Text(
            'Less',
            style: textTheme.labelSmall?.copyWith(color: semantic.textMuted),
          ),
          swatch(CalendarDayActivityLevel.none),
          swatch(CalendarDayActivityLevel.light),
          swatch(CalendarDayActivityLevel.moderate),
          swatch(CalendarDayActivityLevel.busy),
          Text(
            'More',
            style: textTheme.labelSmall?.copyWith(color: semantic.textMuted),
          ),
        ],
      ),
    );
  }
}

/// Unified inset rhythm strip displayed beneath the Month view across Compact,
/// Stacked, and List density modes (Stage 3.3).
///
/// Consolidates the activity-type marker key (event, task, recurring task,
/// linked note), optional schedule intensity ramp, and optional Daily Rhythm
/// legend inside one quiet surface without duplicating labels.
class CalendarMonthRhythmStrip extends StatelessWidget {
  static const ValueKey<String> stripKey =
      ValueKey<String>('calendar_month_rhythm_strip');

  final bool showIntensityLegend;
  final bool showRhythmLegend;

  const CalendarMonthRhythmStrip({
    super.key,
    this.showIntensityLegend = true,
    this.showRhythmLegend = false,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final hairline = context.daywellHairline;

    Widget dotKey(Color color, String label) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: SharedDesignTokens.spacingXs),
          Text(
            label,
            style: textTheme.labelSmall?.copyWith(color: semantic.textMuted),
          ),
        ],
      );
    }

    Widget noteKey() {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(1.5),
              border: Border.all(
                color: semantic.textSecondary,
                width: 1.2,
              ),
            ),
          ),
          const SizedBox(width: SharedDesignTokens.spacingXs),
          Text(
            'Note',
            style: textTheme.labelSmall?.copyWith(color: semantic.textMuted),
          ),
        ],
      );
    }

    final semanticParts = <String>[
      'Month activity key: filled dot for event, info dot for task, '
          'teal dot for recurring task, outlined square for linked note',
      if (showIntensityLegend) 'shading shows fewer to more scheduled items',
      if (showRhythmLegend) 'Daily Rhythm markers show habit status',
    ];

    return Semantics(
      container: true,
      label: semanticParts.join('. '),
      child: Container(
        key: stripKey,
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
          horizontal: SharedDesignTokens.spacingCompact,
          vertical: SharedDesignTokens.spacingSm,
        ),
        decoration: BoxDecoration(
          color: semantic.surfaceSubtle,
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
          border: Border.all(
            color: semantic.separator.withValues(alpha: 0.45),
            width: hairline,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: SharedDesignTokens.spacingCompact,
              runSpacing: SharedDesignTokens.spacingXs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Key:',
                  style: textTheme.labelSmall?.copyWith(
                    color: semantic.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                dotKey(colorScheme.primary, 'Event'),
                dotKey(semantic.info, 'Task'),
                dotKey(semantic.transfer, 'Recurring'),
                noteKey(),
              ],
            ),
            if (showIntensityLegend) ...[
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: SharedDesignTokens.spacingXs,
                ),
                child: Divider(
                  height: hairline,
                  thickness: hairline,
                  color: semantic.separator.withValues(alpha: 0.6),
                ),
              ),
              const CalendarActivityIntensityLegend(),
            ],
            if (showRhythmLegend) ...[
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: SharedDesignTokens.spacingXs,
                ),
                child: Divider(
                  height: hairline,
                  thickness: hairline,
                  color: semantic.separator.withValues(alpha: 0.6),
                ),
              ),
              const DailyRhythmCalendarLegend(),
            ],
          ],
        ),
      ),
    );
  }
}

/// Richer Stacked Month day cell showing compact category-tinted event/task
/// pills, overflow count (`+N`), multi-day continuation cue, and Daily Rhythm
/// marker without sacrificing date readability.
class CalendarStackedMonthCell extends StatelessWidget {
  final CalendarMonthCell cell;
  final CalendarDayActivity activity;
  final bool isSelected;
  final bool isToday;
  final int maxVisiblePills;
  final bool isWideLayout;
  final double? availableWidth;
  final VoidCallback onTap;

  const CalendarStackedMonthCell({
    super.key,
    required this.cell,
    required this.activity,
    required this.isSelected,
    required this.isToday,
    required this.maxVisiblePills,
    required this.isWideLayout,
    this.availableWidth,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final bgColor = calendarActivityCellBackground(
      context: context,
      level: activity.level,
      isSelected: isSelected,
      isToday: isToday,
      isCurrentMonth: cell.isCurrentMonth,
    );
    final fgColor = isSelected
        ? colorScheme.onPrimary
        : isToday
            ? colorScheme.onPrimaryContainer
            : cell.isCurrentMonth
                ? semantic.textPrimary
                : semantic.textDisabled;
    final secondaryLabel = cell.secondaryDay == 1
        ? '${cell.secondaryShortMonth} ${cell.secondaryDay}'
        : '${cell.secondaryDay}';
    final rhythm = activity.rhythm;
    final showRhythm =
        rhythm != null && DailyRhythmCalendarCellMarker.shouldDisplay(rhythm);
    final slice = activity.sliceForStacked(maxVisiblePills);
    final activityLabel = activity.describeAccessibleActivity();
    final semanticParts = <String>[
      '${cell.date.toIsoString()} '
          '(${cell.ethiopian.toEnglishString(includeEra: false)})',
      if (isToday) 'Today',
      if (isSelected) 'Selected',
      activityLabel,
      if (rhythm != null) rhythm.accessibleLabel,
    ];
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final dayTextStyle = textTheme.labelSmall?.copyWith(
      color: fgColor,
      fontWeight: FontWeight.w700,
      height: 1.1,
    );
    final secondaryTextStyle = DaywellTypography.caption2(
      color: isSelected ? fgColor.withValues(alpha: 0.85) : semantic.textMuted,
    ).copyWith(height: 1.1);
    final dayFontSize = dayTextStyle?.fontSize ?? 11.0;
    final dayTracking = dayTextStyle?.letterSpacing ?? 0.2;
    final minRowWidth = (dayFontSize + dayTracking) * 2.1 * textScale +
        (showRhythm ? 12.0 * textScale : 0.0) +
        6.0;
    final effectiveWidth = availableWidth ??
        (isWideLayout ? 80.0 : MediaQuery.sizeOf(context).width / 7 - 12.0);
    final useStackedHeader = effectiveWidth < minRowWidth || textScale >= 1.35;

    return Semantics(
      button: true,
      selected: isSelected,
      label: semanticParts.join(', '),
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey<String>(
          'calendar_stacked_cell_${cell.date.toIsoString()}',
        ),
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(
            minHeight: isWideLayout ? 92 : 76,
          ),
          padding: EdgeInsets.fromLTRB(
            isWideLayout ? 5 : 3,
            4,
            isWideLayout ? 5 : 3,
            4,
          ),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
            border: isToday && !isSelected
                ? Border.all(
                    color: colorScheme.primary.withValues(alpha: 0.65),
                    width: 1.0,
                  )
                : Border.all(
                    color: semantic.divider.withValues(alpha: 0.5),
                    width: 0.5,
                  ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (useStackedHeader) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Flexible(
                      flex: 2,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${cell.systemDay}',
                          maxLines: 1,
                          style: dayTextStyle,
                        ),
                      ),
                    ),
                    if (showRhythm) ...[
                      const SizedBox(width: 2),
                      Flexible(
                        flex: 1,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: DailyRhythmCalendarCellMarker(
                            inspection: rhythm,
                            isSelected: isSelected,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  secondaryLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: secondaryTextStyle,
                ),
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      '${cell.systemDay}',
                      maxLines: 1,
                      style: dayTextStyle,
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      child: Text(
                        secondaryLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: secondaryTextStyle,
                      ),
                    ),
                    if (showRhythm)
                      DailyRhythmCalendarCellMarker(
                        inspection: rhythm,
                        isSelected: isSelected,
                      ),
                  ],
                ),
              if (activity.eventIndicators.hasMultiDayEvents) ...[
                const SizedBox(height: 2),
                Container(
                  height: 2.5,
                  decoration: BoxDecoration(
                    color: isSelected ? semantic.warning : colorScheme.primary,
                    borderRadius: BorderRadius.horizontal(
                      left: Radius.circular(
                        activity.eventIndicators.multiDayContinuesFromPrev
                            ? 0
                            : 2,
                      ),
                      right: Radius.circular(
                        activity.eventIndicators.multiDayContinuesToNext
                            ? 0
                            : 2,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 3),
              for (final item in slice.visible)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: _StackedItemPill(
                    item: item,
                    cellSelected: isSelected,
                    isWideLayout: isWideLayout,
                  ),
                ),
              if (slice.overflowCount > 0 || activity.hasLinkedNotes)
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Wrap(
                    spacing: SharedDesignTokens.spacingXs,
                    runSpacing: SharedDesignTokens.spacingXxs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (slice.overflowCount > 0)
                        Text(
                          '+${slice.overflowCount}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DaywellTypography.caption2(
                            color: isSelected
                                ? colorScheme.onPrimary
                                : colorScheme.primary,
                          ).copyWith(
                            height: 1.05,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      if (activity.hasLinkedNotes)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.note_alt_outlined,
                                size: DaywellIconSize.xs,
                                color: isSelected
                                    ? colorScheme.onPrimary
                                    : semantic.textSecondary,
                              ),
                              const SizedBox(width: 1),
                              Text(
                                '${activity.linkedNoteCount}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: DaywellTypography.caption2(
                                  color: isSelected
                                      ? colorScheme.onPrimary
                                      : semantic.textSecondary,
                                ).copyWith(
                                  height: 1.05,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StackedItemPill extends StatelessWidget {
  final CalendarMonthPillItem item;
  final bool cellSelected;
  final bool isWideLayout;

  const _StackedItemPill({
    required this.item,
    required this.cellSelected,
    required this.isWideLayout,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final accent = item.isEvent
        ? calendarCategoryAccentColor(
            context,
            item.category ?? SharedCalendarContracts.defaultCategory,
          )
        : item.isProjectedTask
            ? semantic.transfer
            : semantic.info;
    final pillBg = cellSelected
        ? colorScheme.onPrimary.withValues(alpha: 0.2)
        : accent.withValues(alpha: 0.14);
    final pillFg = cellSelected ? colorScheme.onPrimary : semantic.textPrimary;

    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: isWideLayout ? 140 : double.infinity,
        ),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1.5),
          decoration: BoxDecoration(
            color: pillBg,
            borderRadius: BorderRadius.circular(3),
            border: Border(
              left: BorderSide(
                color: cellSelected ? colorScheme.onPrimary : accent,
                width: 2,
              ),
            ),
          ),
          child: Text(
            item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DaywellTypography.caption2(color: pillFg).copyWith(
              height: 1.1,
              fontWeight: FontWeight.w600,
              decoration:
                  item.isCompletedTask ? TextDecoration.lineThrough : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// Month-scoped List density view rendering every civil day strictly belonging
/// to [monthGrid] (28/29/30/31 Gregorian days, 30 Ethiopian days, or 5/6
/// Pagume days) without switching away from Month mode.
class CalendarMonthListView extends StatelessWidget {
  final CalendarMonthGrid monthGrid;
  final CalendarSystem primarySystem;
  final CalendarDate selectedDate;
  final CalendarDate today;
  final Map<String, CalendarDayActivity> activityByDateIso;
  final ValueChanged<CalendarDate> onSelectDate;
  final void Function(CalendarEventEntity event)? onEditEvent;
  final void Function(String taskId)? onOpenTask;
  final void Function(TaskEntity task)? onToggleTask;

  const CalendarMonthListView({
    super.key,
    required this.monthGrid,
    required this.primarySystem,
    required this.selectedDate,
    required this.today,
    required this.activityByDateIso,
    required this.onSelectDate,
    this.onEditEvent,
    this.onOpenTask,
    this.onToggleTask,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final currentMonthCells =
        monthGrid.cells.where((c) => c.isCurrentMonth).toList(growable: false);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final isWide = constraints.maxWidth >= 600.0;
        final hairline = context.daywellHairline;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < currentMonthCells.length; i++) ...[
              if (i > 0)
                Divider(
                  height: hairline,
                  thickness: hairline,
                  indent: SharedDesignTokens.spacingCompact,
                  endIndent: SharedDesignTokens.spacingXs,
                  color: semantic.separator.withValues(alpha: 0.65),
                ),
              _MonthListDayRow(
                cell: currentMonthCells[i],
                primarySystem: primarySystem,
                isSelected: currentMonthCells[i].date == selectedDate,
                isToday: currentMonthCells[i].date == today,
                activity:
                    activityByDateIso[currentMonthCells[i].date.toIsoString()]!,
                isWide: isWide,
                onSelectDate: onSelectDate,
                onEditEvent: onEditEvent,
                onOpenTask: onOpenTask,
                onToggleTask: onToggleTask,
              ),
            ],
          ],
        );
      },
    );
  }
}

class _MonthListDayRow extends StatelessWidget {
  final CalendarMonthCell cell;
  final CalendarSystem primarySystem;
  final bool isSelected;
  final bool isToday;
  final CalendarDayActivity activity;
  final bool isWide;
  final ValueChanged<CalendarDate> onSelectDate;
  final void Function(CalendarEventEntity event)? onEditEvent;
  final void Function(String taskId)? onOpenTask;
  final void Function(TaskEntity task)? onToggleTask;

  const _MonthListDayRow({
    required this.cell,
    required this.primarySystem,
    required this.isSelected,
    required this.isToday,
    required this.activity,
    required this.isWide,
    required this.onSelectDate,
    this.onEditEvent,
    this.onOpenTask,
    this.onToggleTask,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final rhythm = activity.rhythm;
    final showRhythm =
        rhythm != null && DailyRhythmCalendarCellMarker.shouldDisplay(rhythm);
    final secondaryCue = primarySystem == CalendarSystem.ethiopian
        ? '${cell.secondaryShortMonth} ${cell.secondaryDay}'
        : '${cell.secondaryShortMonth} ${cell.secondaryDay} E.C.';
    final rowBg = isSelected
        ? colorScheme.primaryContainer.withValues(alpha: isDark ? 0.35 : 0.45)
        : activity.level == CalendarDayActivityLevel.none
            ? semantic.card
            : Color.alphaBlend(
                colorScheme.primary.withValues(
                  alpha: calendarActivityTintAlpha(
                        level: activity.level,
                        isDark: isDark,
                        isCurrentMonth: true,
                      ) *
                      0.55,
                ),
                semantic.card,
              );
    final dateBadgeBg = isSelected
        ? colorScheme.primary
        : isToday
            ? colorScheme.primaryContainer
            : semantic.surfaceSubtle;
    final dateBadgeFg = isSelected
        ? colorScheme.onPrimary
        : isToday
            ? colorScheme.onPrimaryContainer
            : semantic.textPrimary;

    final dateColumn = Semantics(
      button: true,
      selected: isSelected,
      label: '${cell.date.englishWeekdayName}, '
          '${cell.date.toIsoString()} '
          '(${cell.ethiopian.toEnglishString(includeEra: false)})'
          '${isToday ? ', Today' : ''}'
          '${isSelected ? ', Selected' : ''}, '
          '${activity.describeAccessibleActivity()}'
          '${rhythm != null ? ', ${rhythm.accessibleLabel}' : ''}',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey<String>(
          'calendar_list_day_${cell.date.toIsoString()}',
        ),
        borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        onTap: () => onSelectDate(cell.date),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: 48,
            minWidth: isWide ? 108 : 64,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: SharedDesignTokens.spacingXs,
              vertical: 6,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 4,
                  height: 30,
                  decoration: BoxDecoration(
                    color: activity.level == CalendarDayActivityLevel.none
                        ? semantic.divider.withValues(alpha: 0.35)
                        : colorScheme.primary.withValues(
                            alpha: switch (activity.level) {
                              CalendarDayActivityLevel.none => 0.0,
                              CalendarDayActivityLevel.light => 0.35,
                              CalendarDayActivityLevel.moderate => 0.65,
                              CalendarDayActivityLevel.busy => 1.0,
                            },
                          ),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  width: 36,
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  decoration: BoxDecoration(
                    color: dateBadgeBg,
                    borderRadius:
                        BorderRadius.circular(SharedDesignTokens.radiusSm),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        cell.date.shortEnglishWeekdayName.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DaywellTypography.caption2(
                          color: isSelected
                              ? dateBadgeFg.withValues(alpha: 0.9)
                              : semantic.textMuted,
                        ).copyWith(
                          height: 1.05,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${cell.systemDay}',
                        style: textTheme.titleSmall?.copyWith(
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                          color: dateBadgeFg,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isWide) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          secondaryCue,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelSmall?.copyWith(
                            color: semantic.textMuted,
                          ),
                        ),
                        if (isToday)
                          Text(
                            'Today',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.labelSmall?.copyWith(
                              color: colorScheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    final itemsColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!isWide ||
            showRhythm ||
            activity.hasLinkedNotes ||
            (!activity.hasAnyActivity && isToday))
          Padding(
            padding: const EdgeInsets.only(
              bottom: SharedDesignTokens.spacingXxs,
              top: SharedDesignTokens.spacingXxs,
            ),
            child: Row(
              children: [
                if (!isWide)
                  Expanded(
                    child: Text(
                      isToday ? 'Today · $secondaryCue' : secondaryCue,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelSmall?.copyWith(
                        color:
                            isToday ? colorScheme.primary : semantic.textMuted,
                        fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  )
                else
                  const Spacer(),
                if (activity.hasLinkedNotes) ...[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.note_alt_outlined,
                        size: DaywellIconSize.xs,
                        color: semantic.textSecondary,
                      ),
                      const SizedBox(width: SharedDesignTokens.spacingXxs),
                      Text(
                        activity.linkedNoteCount == 1
                            ? '1 note'
                            : '${activity.linkedNoteCount} notes',
                        style: textTheme.labelSmall?.copyWith(
                          color: semantic.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  if (showRhythm)
                    const SizedBox(width: SharedDesignTokens.spacingSm),
                ],
                if (showRhythm)
                  DailyRhythmCalendarCellMarker(
                    inspection: rhythm,
                    isSelected: false,
                  ),
              ],
            ),
          ),
        if (!activity.hasAnyActivity)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              'No events',
              style: textTheme.bodySmall?.copyWith(
                color: semantic.textDisabled,
              ),
            ),
          )
        else ...[
          for (final occ in activity.allDayEventOccurrences)
            _MonthListEventTile(
              event: occ.event,
              occurrence: occ,
              date: cell.date,
              isAllDay: true,
              onTap: onEditEvent != null
                  ? () => onEditEvent!(occ.event)
                  : () => onSelectDate(cell.date),
            ),
          for (final occ in activity.timedEventOccurrences)
            _MonthListEventTile(
              event: occ.event,
              occurrence: occ,
              date: cell.date,
              isAllDay: false,
              onTap: onEditEvent != null
                  ? () => onEditEvent!(occ.event)
                  : () => onSelectDate(cell.date),
            ),
          for (final occ in activity.storedTasks)
            _MonthListTaskTile(
              title: occ.task.title,
              completed: occ.completed,
              isProjected: false,
              scheduledTime: occ.scheduledTime,
              onTap: onOpenTask != null
                  ? () => onOpenTask!(occ.sourceTaskId)
                  : (!occ.completed && onToggleTask != null)
                      ? () => onToggleTask!(occ.task)
                      : () => onSelectDate(cell.date),
              onToggle:
                  onToggleTask != null ? () => onToggleTask!(occ.task) : null,
            ),
          for (final occ in activity.projectedTasks)
            _MonthListTaskTile(
              title: occ.task.title,
              completed: false,
              isProjected: true,
              scheduledTime: occ.scheduledTime,
              onTap: onOpenTask != null
                  ? () => onOpenTask!(occ.sourceTaskId)
                  : () => onSelectDate(cell.date),
              onToggle: null,
            ),
        ],
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: SharedDesignTokens.spacingXs,
        vertical: SharedDesignTokens.spacingXxs,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: rowBg,
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: SharedDesignTokens.spacingXs,
          vertical: SharedDesignTokens.spacingXs,
        ),
        child: isWide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 144, child: dateColumn),
                  const SizedBox(width: SharedDesignTokens.spacingSm),
                  Expanded(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: itemsColumn,
                    ),
                  ),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  dateColumn,
                  const SizedBox(width: SharedDesignTokens.spacingSm),
                  Expanded(child: itemsColumn),
                ],
              ),
      ),
    );
  }
}

class _MonthListEventTile extends StatelessWidget {
  final CalendarEventEntity event;
  final CalendarEventOccurrence? occurrence;
  final CalendarDate date;
  final bool isAllDay;
  final VoidCallback onTap;

  const _MonthListEventTile({
    required this.event,
    this.occurrence,
    required this.date,
    required this.isAllDay,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final accent = calendarCategoryAccentColor(context, event.category);
    final multi = CalendarViewHelpers.describeMultiDayEvent(
      event,
      targetDate: date,
      occurrenceRange: occurrence?.range,
    );

    return InkWell(
      borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
          child: Row(
            children: [
              Container(
                width: isAllDay ? 4 : 8,
                height: isAllDay ? 20 : 8,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(isAllDay ? 2 : 4),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      event.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyMedium?.copyWith(
                        color: semantic.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      multi.isMultiDay && multi.dayProgressLabel != null
                          ? '${multi.contextTimeLabel} · '
                              '${multi.dayProgressLabel}'
                          : multi.contextTimeLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelSmall?.copyWith(
                        color: semantic.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (event.hasReminder) ...[
                const SizedBox(width: 4),
                Icon(
                  Icons.notifications_active_outlined,
                  size: DaywellIconSize.xs,
                  color: accent,
                  semanticLabel: 'Reminder enabled',
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MonthListTaskTile extends StatelessWidget {
  final String title;
  final bool completed;
  final bool isProjected;
  final String? scheduledTime;
  final VoidCallback onTap;
  final VoidCallback? onToggle;

  const _MonthListTaskTile({
    required this.title,
    required this.completed,
    required this.isProjected,
    this.scheduledTime,
    required this.onTap,
    this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final textTheme = Theme.of(context).textTheme;
    final meta = isProjected
        ? (scheduledTime != null && scheduledTime!.isNotEmpty
            ? 'Upcoming · $scheduledTime'
            : 'Upcoming recurring task')
        : (scheduledTime != null && scheduledTime!.isNotEmpty
            ? 'Task · $scheduledTime'
            : 'Task');

    return Row(
      children: [
        if (!isProjected && onToggle != null)
          IconButton(
            icon: Icon(
              completed ? Icons.check_circle : Icons.radio_button_unchecked,
              size: DaywellIconSize.sm,
              color: semantic.info,
            ),
            tooltip: completed ? 'Reopen $title' : 'Complete $title',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: onToggle,
          )
        else
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 8),
            child: Icon(
              isProjected
                  ? Icons.repeat
                  : (completed
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked),
              size: DaywellIconSize.xs,
              color: isProjected ? semantic.transfer : semantic.info,
            ),
          ),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyMedium?.copyWith(
                        color: completed
                            ? semantic.textDisabled
                            : semantic.textPrimary,
                        decoration:
                            completed ? TextDecoration.lineThrough : null,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelSmall?.copyWith(
                        color: semantic.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
