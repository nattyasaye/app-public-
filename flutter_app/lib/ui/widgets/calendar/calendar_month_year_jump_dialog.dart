import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_view_helpers.dart';
import '../shared_ui_widgets.dart';

/// Opens the Ethiopian/Gregorian Month & Year Jump dialog and invokes
/// [onSelectDate] with the resolved date or [onJumpToToday] when Today is tapped.
///
/// When [minDate] and/or [maxDate] are supplied, out-of-range year navigation,
/// month selections, and Today are disabled using [CalendarDate.yearBounds] and
/// [CalendarDate.monthBounds] so callers never lose bounds or close silently.
Future<void> showCalendarMonthYearJumpDialog({
  required BuildContext context,
  required CalendarDate displayedMonth,
  required CalendarDate selectedDate,
  required CalendarSystem system,
  CalendarDate? minDate,
  CalendarDate? maxDate,
  required VoidCallback onJumpToToday,
  required void Function(CalendarDate resolvedDate) onSelectDate,
}) async {
  if (minDate != null && maxDate != null && minDate.isAfter(maxDate)) {
    throw ArgumentError('minDate must not be after maxDate.');
  }
  final initialCoords = CalendarViewHelpers.getMonthCoordinatesForSystem(
    displayedMonth,
    system,
  );
  var pickerYear = initialCoords.year;
  final currentMonth = initialCoords.month;
  final currentYear = initialCoords.year;
  final today = CalendarDate.today();
  final canJumpToToday = (minDate == null || !today.isBefore(minDate)) &&
      (maxDate == null || !today.isAfter(maxDate));

  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final semantic = ctx.daywellColors;
        final colorScheme = Theme.of(ctx).colorScheme;
        final textTheme = Theme.of(ctx).textTheme;
        final options = CalendarViewHelpers.buildMonthPickerOptions(
          system,
          pickerYear,
        );
        final isEth = system == CalendarSystem.ethiopian;
        final isLeap = CalendarDate.isLeapYearFor(system, pickerYear);
        final prevYearBounds = CalendarDate.yearBounds(system, pickerYear - 1);
        final canGoPrevYear =
            minDate == null || !prevYearBounds.end.isBefore(minDate);
        final nextYearBounds = CalendarDate.yearBounds(system, pickerYear + 1);
        final canGoNextYear =
            maxDate == null || !nextYearBounds.start.isAfter(maxDate);

        return Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Padding(
              padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isEth
                              ? 'Ethiopian Month & Year'
                              : 'Gregorian Month & Year',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: semantic.textPrimary,
                          ),
                        ),
                      ),
                      DaywellButton(
                        label: 'Today',
                        variant: DaywellButtonVariant.secondary,
                        size: DaywellButtonSize.compact,
                        onPressed: canJumpToToday
                            ? () {
                                Navigator.pop(dialogContext);
                                onJumpToToday();
                              }
                            : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SharedDesignTokens.spacingSm,
                      vertical: SharedDesignTokens.spacingXs,
                    ),
                    decoration: BoxDecoration(
                      color: semantic.surfaceSubtle,
                      borderRadius: BorderRadius.circular(
                        SharedDesignTokens.radiusMd,
                      ),
                      border: Border.all(color: semantic.border),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        DaywellIconButton(
                          icon: Icons.chevron_left,
                          tooltip: 'Previous Year',
                          onPressed: canGoPrevYear
                              ? () => setDialogState(() => pickerYear -= 1)
                              : null,
                        ),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                isEth ? '$pickerYear E.C.' : '$pickerYear',
                                textAlign: TextAlign.center,
                                style: textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: semantic.textPrimary,
                                ),
                              ),
                              if (isEth)
                                Text(
                                  isLeap
                                      ? 'Leap year (Pagume 6d)'
                                      : 'Ordinary year (Pagume 5d)',
                                  textAlign: TextAlign.center,
                                  style: textTheme.labelSmall?.copyWith(
                                    color: semantic.textMuted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        DaywellIconButton(
                          icon: Icons.chevron_right,
                          tooltip: 'Next Year',
                          onPressed: canGoNextYear
                              ? () => setDialogState(() => pickerYear += 1)
                              : null,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingCompact),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: options.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      mainAxisExtent: 52,
                    ),
                    itemBuilder: (_, idx) {
                      final opt = options[idx];
                      final monthBounds = CalendarDate.monthBounds(
                        system,
                        pickerYear,
                        opt.month,
                      );
                      final isMonthEnabled =
                          (minDate == null ||
                                  !monthBounds.end.isBefore(minDate)) &&
                              (maxDate == null ||
                                  !monthBounds.start.isAfter(maxDate));
                      final sameYear = pickerYear == currentYear;
                      final isSelectedOption = isMonthEnabled &&
                          sameYear &&
                          opt.month == currentMonth;
                      return Semantics(
                        button: isMonthEnabled,
                        enabled: isMonthEnabled,
                        selected: isSelectedOption,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(
                            SharedDesignTokens.radiusSm,
                          ),
                          onTap: isMonthEnabled
                              ? () {
                                  var resolved = CalendarViewHelpers
                                      .resolveDateForMonthJump(
                                    currentSelectedDate: selectedDate,
                                    system: system,
                                    targetYear: pickerYear,
                                    targetMonth: opt.month,
                                  );
                                  if (minDate != null &&
                                      resolved.isBefore(minDate)) {
                                    resolved = minDate;
                                  } else if (maxDate != null &&
                                      resolved.isAfter(maxDate)) {
                                    resolved = maxDate;
                                  }
                                  Navigator.pop(dialogContext);
                                  onSelectDate(resolved);
                                }
                              : null,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: SharedDesignTokens.spacingXs,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: isSelectedOption
                                  ? colorScheme.primary
                                  : !isMonthEnabled
                                      ? semantic.surfaceSubtle
                                          .withValues(alpha: 0.5)
                                      : opt.isPagume
                                          ? colorScheme.primaryContainer
                                          : semantic.surfaceSubtle,
                              borderRadius: BorderRadius.circular(
                                SharedDesignTokens.radiusSm,
                              ),
                              border: Border.all(
                                color: isSelectedOption
                                    ? colorScheme.primary
                                    : !isMonthEnabled
                                        ? semantic.border
                                            .withValues(alpha: 0.5)
                                        : semantic.border,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  opt.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: isSelectedOption
                                        ? colorScheme.onPrimary
                                        : !isMonthEnabled
                                            ? semantic.textDisabled
                                            : semantic.textPrimary,
                                  ),
                                ),
                                if (opt.isPagume)
                                  Text(
                                    '13th · ${opt.daysInMonth}d',
                                    style: textTheme.labelSmall?.copyWith(
                                      fontSize: 10,
                                      color: isSelectedOption
                                          ? colorScheme.onPrimary
                                          : !isMonthEnabled
                                              ? semantic.textDisabled
                                              : colorScheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  )
                                else if (opt.amharicName != null)
                                  Text(
                                    opt.amharicName!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.labelSmall?.copyWith(
                                      fontSize: 10,
                                      color: isSelectedOption
                                          ? colorScheme.onPrimary
                                          : !isMonthEnabled
                                              ? semantic.textDisabled
                                              : semantic.textMuted,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: SharedDesignTokens.spacingSm),
                  Align(
                    alignment: Alignment.centerRight,
                    child: DaywellButton(
                      label: 'Close',
                      variant: DaywellButtonVariant.text,
                      size: DaywellButtonSize.compact,
                      onPressed: () => Navigator.pop(dialogContext),
                    ),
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
