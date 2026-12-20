import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_view_helpers.dart';
import '../shared_ui_widgets.dart';

/// Opens the Ethiopian/Gregorian Month & Year Jump dialog and invokes
/// [onSelectDate] with the resolved date or [onJumpToToday] when Today is tapped.
Future<void> showCalendarMonthYearJumpDialog({
  required BuildContext context,
  required CalendarDate displayedMonth,
  required CalendarDate selectedDate,
  required CalendarSystem system,
  required VoidCallback onJumpToToday,
  required void Function(CalendarDate resolvedDate) onSelectDate,
}) async {
  final initialCoords = CalendarViewHelpers.getMonthCoordinatesForSystem(
    displayedMonth,
    system,
  );
  var pickerYear = initialCoords.year;
  final currentMonth = initialCoords.month;
  final currentYear = initialCoords.year;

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
                        onPressed: () {
                          Navigator.pop(dialogContext);
                          onJumpToToday();
                        },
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
                          onPressed: () =>
                              setDialogState(() => pickerYear -= 1),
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
                          onPressed: () =>
                              setDialogState(() => pickerYear += 1),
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
                      final sameYear = pickerYear == currentYear;
                      final isSelectedOption =
                          sameYear && opt.month == currentMonth;
                      return InkWell(
                        borderRadius: BorderRadius.circular(
                          SharedDesignTokens.radiusSm,
                        ),
                        onTap: () {
                          final resolved =
                              CalendarViewHelpers.resolveDateForMonthJump(
                            currentSelectedDate: selectedDate,
                            system: system,
                            targetYear: pickerYear,
                            targetMonth: opt.month,
                          );
                          Navigator.pop(dialogContext);
                          onSelectDate(resolved);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: SharedDesignTokens.spacingXs,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: isSelectedOption
                                ? colorScheme.primary
                                : opt.isPagume
                                    ? colorScheme.primaryContainer
                                    : semantic.surfaceSubtle,
                            borderRadius: BorderRadius.circular(
                              SharedDesignTokens.radiusSm,
                            ),
                            border: Border.all(
                              color: isSelectedOption
                                  ? colorScheme.primary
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
                                        : semantic.textMuted,
                                  ),
                                ),
                            ],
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
