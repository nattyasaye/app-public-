import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_view_helpers.dart';
import '../shared_ui_widgets.dart';
import 'calendar_month_year_jump_dialog.dart';
import 'calendar_style_helpers.dart';

/// Opens Daywell's dual Ethiopian/Gregorian civil-date picker dialog.
///
/// Uses [CalendarDate], [CalendarViewHelpers], and [SharedDateFormatter]
/// directly so all JDN identity, Ethiopian leap-year (`year % 4 == 3`),
/// Pagume 5/6, and conversion semantics stay authoritative.
///
/// Never mutates the caller's persisted [primarySystem] preference.
/// Returns `null` when dismissed or cancelled.
Future<CalendarDate?> showCalendarDualDatePicker({
  required BuildContext context,
  required CalendarDate initialDate,
  required CalendarSystem primarySystem,
  CalendarDate? firstDate,
  CalendarDate? lastDate,
  String? title,
}) async {
  final defaultMin = CalendarDate(year: 2000, month: 1, day: 1);
  final defaultMax = CalendarDate(year: 2100, month: 12, day: 31);
  final initialCoords = CalendarViewHelpers.getMonthCoordinatesForSystem(
    initialDate,
    primarySystem,
  );
  final initialYearBounds = CalendarDate.yearBounds(
    primarySystem,
    initialCoords.year,
  );
  final minDate = firstDate ??
      (initialDate.isBefore(defaultMin) ? initialYearBounds.start : defaultMin);
  final maxDate = lastDate ??
      (initialDate.isAfter(defaultMax) ? initialYearBounds.end : defaultMax);
  if (minDate.isAfter(maxDate)) {
    throw ArgumentError('firstDate must not be after lastDate.');
  }

  CalendarDate clampToBounds(CalendarDate date) {
    if (date.isBefore(minDate)) return minDate;
    if (date.isAfter(maxDate)) return maxDate;
    return date;
  }

  var selectedDate = clampToBounds(initialDate);
  var displayedMonthAnchor = CalendarViewHelpers.normalizeMonthAnchor(
    selectedDate,
    primarySystem,
  );
  final today = CalendarDate.today();
  final resolvedTitle = title ?? 'Select date';

  return showDialog<CalendarDate>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final semantic = ctx.daywellColors;
        final colorScheme = Theme.of(ctx).colorScheme;
        final textTheme = Theme.of(ctx).textTheme;
        final textScale = MediaQuery.textScalerOf(ctx).scale(1.0);
        final isEth = primarySystem == CalendarSystem.ethiopian;
        final grid = CalendarViewHelpers.buildCalendarMonthGrid(
          displayedMonthAnchor,
          primarySystem,
        );
        final selectedEth = selectedDate.toEthiopian();
        final primaryDateLabel = _formatDateForSystem(
          selectedDate,
          selectedEth,
          primarySystem,
        );
        final secondarySystem =
            isEth ? CalendarSystem.gregorian : CalendarSystem.ethiopian;
        final secondaryDateLabel = _formatDateForSystem(
          selectedDate,
          selectedEth,
          secondarySystem,
        );
        final monthPrimaryLabel =
            CalendarViewHelpers.formatMonthHeaderPrimary(grid);
        final monthSecondaryLabel =
            CalendarViewHelpers.formatMonthHeaderSecondaryBadge(grid);

        final prevAnchor = CalendarViewHelpers.stepMonthAnchor(
          displayedMonthAnchor,
          primarySystem,
          -1,
        );
        final prevCoords = CalendarViewHelpers.getMonthCoordinatesForSystem(
          prevAnchor,
          primarySystem,
        );
        final prevBounds = CalendarDate.monthBounds(
          primarySystem,
          prevCoords.year,
          prevCoords.month,
        );
        final canGoPrev = !prevBounds.end.isBefore(minDate);

        final nextAnchor = CalendarViewHelpers.stepMonthAnchor(
          displayedMonthAnchor,
          primarySystem,
          1,
        );
        final nextCoords = CalendarViewHelpers.getMonthCoordinatesForSystem(
          nextAnchor,
          primarySystem,
        );
        final nextBounds = CalendarDate.monthBounds(
          primarySystem,
          nextCoords.year,
          nextCoords.month,
        );
        final canGoNext = !nextBounds.start.isAfter(maxDate);

        void applySelectedDate(CalendarDate candidate) {
          final clamped = clampToBounds(candidate);
          setDialogState(() {
            selectedDate = clamped;
            displayedMonthAnchor = CalendarViewHelpers.normalizeMonthAnchor(
              clamped,
              primarySystem,
            );
          });
        }

        Future<void> openMonthYearJump() async {
          await showCalendarMonthYearJumpDialog(
            context: ctx,
            displayedMonth: displayedMonthAnchor,
            selectedDate: selectedDate,
            system: primarySystem,
            minDate: minDate,
            maxDate: maxDate,
            onJumpToToday: () {
              if (!today.isBefore(minDate) && !today.isAfter(maxDate)) {
                applySelectedDate(today);
              }
            },
            onSelectDate: applySelectedDate,
          );
        }

        return Dialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingCompact,
            vertical: SharedDesignTokens.spacingMd,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      resolvedTitle,
                      style: textTheme.labelLarge?.copyWith(
                        color: semantic.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingXs),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SharedDesignTokens.spacingCompact,
                      vertical: SharedDesignTokens.spacingSm,
                    ),
                    decoration: BoxDecoration(
                      color: semantic.surfaceSubtle,
                      borderRadius: BorderRadius.circular(
                        SharedDesignTokens.radiusMd,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          primaryDateLabel,
                          style: textTheme.titleMedium?.copyWith(
                            color: semantic.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          secondaryDateLabel,
                          style: textTheme.bodySmall?.copyWith(
                            color: semantic.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  Row(
                    children: [
                      DaywellIconButton(
                        icon: Icons.chevron_left,
                        tooltip: 'Previous Month',
                        onPressed: canGoPrev
                            ? () => setDialogState(
                                  () => displayedMonthAnchor = prevAnchor,
                                )
                            : null,
                      ),
                      Expanded(
                        child: Semantics(
                          button: true,
                          label: '$monthPrimaryLabel, $monthSecondaryLabel. '
                              'Choose month and year',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(
                              SharedDesignTokens.radiusSm,
                            ),
                            onTap: openMonthYearJump,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: SharedDesignTokens.spacingXs,
                                  vertical: 4,
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      monthPrimaryLabel,
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.titleSmall?.copyWith(
                                        color: semantic.textPrimary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      monthSecondaryLabel,
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.labelSmall?.copyWith(
                                        color: colorScheme.primary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      DaywellIconButton(
                        icon: Icons.chevron_right,
                        tooltip: 'Next Month',
                        onPressed: canGoNext
                            ? () => setDialogState(
                                  () => displayedMonthAnchor = nextAnchor,
                                )
                            : null,
                      ),
                    ],
                  ),
                  if (isEth && grid.month == 13) ...[
                    const SizedBox(height: SharedDesignTokens.spacingXs),
                    Builder(
                      builder: (_) {
                        final leapNote =
                            grid.isLeapYear ? ', Ethiopian leap year' : '';
                        return Container(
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
                            'Pagume ${grid.year} E.C. · 13th month '
                            '(${grid.daysInMonth} days$leapNote)',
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
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  LayoutBuilder(
                    builder: (gridCtx, constraints) {
                      final cellWidth = constraints.maxWidth / 7;
                      final showCellSecondary =
                          cellWidth >= 36 && textScale < 1.35;
                      return Column(
                        children: [
                          Row(
                            children: [
                              for (final header in calendarWeekdayHeaders)
                                Expanded(
                                  child: Center(
                                    child: Text(
                                      header.substring(0, 1).toUpperCase(),
                                      style: textTheme.labelSmall?.copyWith(
                                        color: semantic.textMuted,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: SharedDesignTokens.spacingXs),
                          for (var weekStart = 0;
                              weekStart < grid.cells.length;
                              weekStart += 7)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: Row(
                                children: [
                                  for (var col = 0; col < 7; col++)
                                    Expanded(
                                      child: _DualPickerDayCell(
                                        cell: grid.cells[weekStart + col],
                                        primarySystem: primarySystem,
                                        isSelected:
                                            grid.cells[weekStart + col].date ==
                                                selectedDate,
                                        isToday:
                                            grid.cells[weekStart + col].date ==
                                                today,
                                        isEnabled: !grid
                                                .cells[weekStart + col].date
                                                .isBefore(minDate) &&
                                            !grid.cells[weekStart + col].date
                                                .isAfter(maxDate),
                                        showSecondary: showCellSecondary,
                                        onTap: () => applySelectedDate(
                                          grid.cells[weekStart + col].date,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: SharedDesignTokens.spacingSm,
                    runSpacing: SharedDesignTokens.spacingSm,
                    children: [
                      DaywellButton(
                        label: 'Cancel',
                        variant: DaywellButtonVariant.text,
                        size: DaywellButtonSize.compact,
                        onPressed: () => Navigator.pop(dialogContext),
                      ),
                      DaywellButton(
                        label: 'OK',
                        variant: DaywellButtonVariant.primary,
                        size: DaywellButtonSize.compact,
                        onPressed: () =>
                            Navigator.pop(dialogContext, selectedDate),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

String _formatDateForSystem(
  CalendarDate date,
  EthiopianDate eth,
  CalendarSystem system,
) {
  return switch (system) {
    CalendarSystem.ethiopian =>
      SharedDateFormatter.formatEthiopian(eth, useAmharic: false),
    CalendarSystem.gregorian => SharedDateFormatter.formatGregorianLong(date),
  };
}

class _DualPickerDayCell extends StatelessWidget {
  final CalendarMonthCell cell;
  final CalendarSystem primarySystem;
  final bool isSelected;
  final bool isToday;
  final bool isEnabled;
  final bool showSecondary;
  final VoidCallback onTap;

  const _DualPickerDayCell({
    required this.cell,
    required this.primarySystem,
    required this.isSelected,
    required this.isToday,
    required this.isEnabled,
    required this.showSecondary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isEth = primarySystem == CalendarSystem.ethiopian;
    final secondarySystem =
        isEth ? CalendarSystem.gregorian : CalendarSystem.ethiopian;
    final primaryLabel = _formatDateForSystem(
      cell.date,
      cell.ethiopian,
      primarySystem,
    );
    final secondaryLabel = _formatDateForSystem(
      cell.date,
      cell.ethiopian,
      secondarySystem,
    );
    final semanticParts = <String>[
      '${cell.date.toIsoString()}, $primaryLabel, $secondaryLabel',
      if (isToday) 'Today',
      if (isSelected) 'Selected',
      if (!isEnabled) 'Unavailable',
    ];
    final bgColor = isSelected
        ? colorScheme.primary
        : isToday && isEnabled
            ? colorScheme.primaryContainer.withValues(alpha: 0.45)
            : Colors.transparent;
    final fgColor = isSelected
        ? colorScheme.onPrimary
        : !isEnabled
            ? semantic.textDisabled
            : isToday
                ? colorScheme.onPrimaryContainer
                : cell.isCurrentMonth
                    ? semantic.textPrimary
                    : semantic.textMuted;
    final secondaryFgColor = isSelected
        ? colorScheme.onPrimary.withValues(alpha: 0.85)
        : !isEnabled
            ? semantic.textDisabled
            : semantic.textMuted;
    final secondaryText = cell.secondaryDay == 1
        ? '${cell.secondaryShortMonth} ${cell.secondaryDay}'
        : '${cell.secondaryDay}';

    return Semantics(
      button: isEnabled,
      enabled: isEnabled,
      selected: isSelected,
      label: semanticParts.join(', '),
      child: ExcludeSemantics(
        child: InkWell(
          borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
          onTap: isEnabled ? onTap : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(SharedDesignTokens.radiusSm),
              border: isToday && !isSelected && isEnabled
                  ? Border.all(
                      color: colorScheme.primary.withValues(alpha: 0.55),
                      width: 1.0,
                    )
                  : null,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${cell.systemDay}',
                  style: textTheme.bodySmall?.copyWith(
                    color: fgColor,
                    fontWeight: isSelected || isToday
                        ? FontWeight.w700
                        : cell.isCurrentMonth
                            ? FontWeight.w600
                            : FontWeight.w400,
                  ),
                ),
                if (showSecondary)
                  Text(
                    secondaryText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DaywellTypography.caption2(
                      color: secondaryFgColor,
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
