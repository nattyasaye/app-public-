import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_view_helpers.dart';
import '../shared_ui_widgets.dart';

/// Stable keys for Stage 3.2 Month & Year jump dialog controls.
const ValueKey<String> calendarJumpDialogTitleKey =
    ValueKey<String>('calendar_jump_dialog_title');
const ValueKey<String> calendarJumpDialogCurrentLabelKey =
    ValueKey<String>('calendar_jump_dialog_current_label');
const ValueKey<String> calendarJumpDialogYearLabelKey =
    ValueKey<String>('calendar_jump_dialog_year_label');
const ValueKey<String> calendarJumpDialogYearCueKey =
    ValueKey<String>('calendar_jump_dialog_year_cue');
const ValueKey<String> calendarJumpDialogBoundsHintKey =
    ValueKey<String>('calendar_jump_dialog_bounds_hint');
const ValueKey<String> calendarJumpDialogPrevYearKey =
    ValueKey<String>('calendar_jump_dialog_prev_year');
const ValueKey<String> calendarJumpDialogNextYearKey =
    ValueKey<String>('calendar_jump_dialog_next_year');
const ValueKey<String> calendarJumpDialogTodayKey =
    ValueKey<String>('calendar_jump_dialog_today');
const ValueKey<String> calendarJumpDialogCloseKey =
    ValueKey<String>('calendar_jump_dialog_close');

/// Stable key for an individual month tile inside the Month & Year jump dialog.
ValueKey<String> calendarJumpDialogMonthTileKey(int month) =>
    ValueKey<String>('calendar_jump_dialog_month_$month');

String _formatJumpBoundDate(CalendarDate date, CalendarSystem system) {
  if (system == CalendarSystem.ethiopian) {
    return date.toEthiopian().toEnglishString();
  }
  return date.toIsoString();
}

String _buildJumpBoundsLabel({
  required CalendarSystem system,
  CalendarDate? minDate,
  CalendarDate? maxDate,
}) {
  if (minDate != null && maxDate != null) {
    final start = _formatJumpBoundDate(minDate, system);
    final end = _formatJumpBoundDate(maxDate, system);
    return 'Range: $start to $end';
  }
  if (minDate != null) {
    return 'From ${_formatJumpBoundDate(minDate, system)}';
  }
  if (maxDate != null) {
    return 'Through ${_formatJumpBoundDate(maxDate, system)}';
  }
  return '';
}

/// Opens the Ethiopian/Gregorian Month & Year Jump dialog and invokes
/// [onSelectDate] with the resolved date or [onJumpToToday] when Today is
/// tapped.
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
  final isEth = system == CalendarSystem.ethiopian;
  final activeMonthOptions = CalendarViewHelpers.buildMonthPickerOptions(
    system,
    currentYear,
  );
  final activeMonthName = activeMonthOptions
      .firstWhere((opt) => opt.month == currentMonth)
      .name;
  final currentSummary = isEth
      ? 'Current: $activeMonthName $currentYear E.C.'
      : 'Current: $activeMonthName $currentYear';
  final boundsLabel = _buildJumpBoundsLabel(
    system: system,
    minDate: minDate,
    maxDate: maxDate,
  );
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
        final textScale = MediaQuery.textScalerOf(ctx).scale(1.0);
        final options = CalendarViewHelpers.buildMonthPickerOptions(
          system,
          pickerYear,
        );
        final isLeap = CalendarDate.isLeapYearFor(system, pickerYear);
        final isViewingCurrentYear = pickerYear == currentYear;
        final prevYearBounds = CalendarDate.yearBounds(system, pickerYear - 1);
        final canGoPrevYear =
            minDate == null || !prevYearBounds.end.isBefore(minDate);
        final nextYearBounds = CalendarDate.yearBounds(system, pickerYear + 1);
        final canGoNextYear =
            maxDate == null || !nextYearBounds.start.isAfter(maxDate);
        final yearDisplay = isEth ? '$pickerYear E.C.' : '$pickerYear';

        return Dialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: SharedDesignTokens.spacingCompact,
            vertical: SharedDesignTokens.spacingMd,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(SharedDesignTokens.spacingMd),
              child: LayoutBuilder(
                builder: (layoutCtx, constraints) {
                  final crossAxisCount =
                      (constraints.maxWidth < 290 && textScale >= 1.35) ||
                              textScale >= 1.65
                          ? 2
                          : 3;
                  final tileExtent = math.max(
                    52.0,
                    (isEth ? 44.0 : 28.0) * textScale + 14.0,
                  );

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: SharedDesignTokens.spacingSm,
                        runSpacing: SharedDesignTokens.spacingXs,
                        children: [
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isEth
                                    ? 'Ethiopian Month & Year'
                                    : 'Gregorian Month & Year',
                                key: calendarJumpDialogTitleKey,
                                style: textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: semantic.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                currentSummary,
                                key: calendarJumpDialogCurrentLabelKey,
                                style: DaywellTypography.caption1(
                                  color: semantic.textMuted,
                                ),
                              ),
                            ],
                          ),
                          Semantics(
                            hint: canJumpToToday
                                ? null
                                : 'Today is outside the allowed date range',
                            child: DaywellButton(
                              key: calendarJumpDialogTodayKey,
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
                          ),
                        ],
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: SharedDesignTokens.spacingXs,
                          vertical: SharedDesignTokens.spacingXs,
                        ),
                        decoration: BoxDecoration(
                          color: semantic.surfaceSubtle,
                          borderRadius: BorderRadius.circular(
                            SharedDesignTokens.radiusMd,
                          ),
                          border: Border.all(
                            color: isViewingCurrentYear
                                ? colorScheme.primary.withValues(alpha: 0.45)
                                : semantic.border,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Semantics(
                              hint: canGoPrevYear
                                  ? null
                                  : 'Minimum allowed date reached',
                              child: DaywellIconButton(
                                key: calendarJumpDialogPrevYearKey,
                                icon: Icons.chevron_left,
                                tooltip: 'Previous Year',
                                onPressed: canGoPrevYear
                                    ? () => setDialogState(
                                          () => pickerYear -= 1,
                                        )
                                    : null,
                              ),
                            ),
                            Expanded(
                              child: Semantics(
                                header: true,
                                label: isViewingCurrentYear
                                    ? 'Viewing $yearDisplay, current year'
                                    : 'Viewing $yearDisplay',
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      yearDisplay,
                                      key: calendarJumpDialogYearLabelKey,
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
                                        style: DaywellTypography.caption2(
                                          color: semantic.textMuted,
                                        ),
                                      ),
                                    if (isViewingCurrentYear)
                                      Text(
                                        'Current year',
                                        key: calendarJumpDialogYearCueKey,
                                        textAlign: TextAlign.center,
                                        style: DaywellTypography.caption2(
                                          color: colorScheme.primary,
                                        ).copyWith(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            Semantics(
                              hint: canGoNextYear
                                  ? null
                                  : 'Maximum allowed date reached',
                              child: DaywellIconButton(
                                key: calendarJumpDialogNextYearKey,
                                icon: Icons.chevron_right,
                                tooltip: 'Next Year',
                                onPressed: canGoNextYear
                                    ? () => setDialogState(
                                          () => pickerYear += 1,
                                        )
                                    : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (boundsLabel.isNotEmpty) ...[
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        Text(
                          boundsLabel,
                          key: calendarJumpDialogBoundsHintKey,
                          textAlign: TextAlign.center,
                          style: DaywellTypography.caption2(
                            color: semantic.textMuted,
                          ),
                        ),
                      ],
                      const SizedBox(height: SharedDesignTokens.spacingCompact),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: options.length,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: crossAxisCount,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          mainAxisExtent: tileExtent,
                        ),
                        itemBuilder: (_, idx) {
                          final opt = options[idx];
                          final monthBounds = CalendarDate.monthBounds(
                            system,
                            pickerYear,
                            opt.month,
                          );
                          final isMonthEnabled = (minDate == null ||
                                  !monthBounds.end.isBefore(minDate)) &&
                              (maxDate == null ||
                                  !monthBounds.start.isAfter(maxDate));
                          final isSelectedOption = isMonthEnabled &&
                              isViewingCurrentYear &&
                              opt.month == currentMonth;
                          final tileLabel = <String>[
                            if (isEth)
                              '${opt.name} $pickerYear E.C.'
                            else
                              '${opt.name} $pickerYear',
                            if (opt.isPagume)
                              '13th month, ${opt.daysInMonth} days',
                            if (isSelectedOption) 'current selection',
                            if (!isMonthEnabled) 'out of range',
                          ].join(', ');
                          return Semantics(
                            button: true,
                            enabled: isMonthEnabled,
                            selected: isSelectedOption,
                            label: tileLabel,
                            excludeSemantics: true,
                            child: InkWell(
                              key: calendarJumpDialogMonthTileKey(opt.month),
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
                                          ? semantic.surfaceSubtle.withValues(
                                              alpha: 0.5,
                                            )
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
                                            ? semantic.border.withValues(
                                                alpha: 0.5,
                                              )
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
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: DaywellTypography.caption2(
                                          color: isSelectedOption
                                              ? colorScheme.onPrimary
                                              : !isMonthEnabled
                                                  ? semantic.textDisabled
                                                  : colorScheme.primary,
                                        ).copyWith(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      )
                                    else if (opt.amharicName != null)
                                      Text(
                                        opt.amharicName!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: DaywellTypography.caption2(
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
                          key: calendarJumpDialogCloseKey,
                          label: 'Close',
                          variant: DaywellButtonVariant.text,
                          size: DaywellButtonSize.compact,
                          onPressed: () => Navigator.pop(dialogContext),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    ),
  );
}
