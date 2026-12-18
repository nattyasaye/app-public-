import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../buttons/daywell_button.dart';
import '../cards/daywell_grouped_section.dart';
import '../constants/daywell_icon_size.dart';
import '../constants/daywell_icons.dart';
import 'daywell_option_picker.dart';

/// Presentation styles for Stage 3.5 Finance-scoped picker fields.
enum DaywellFinancePickerStyle {
  borderless,
  filled,
}

/// Accessible date selector field preserving [CalendarDate] civil-day storage
/// (`YYYY-MM-DD`, Ethiopia `UTC+3`) and native Android [showDatePicker]
/// behavior while applying [DaywellFinanceTheme] when Finance-scoped.
class DaywellDatePickerField extends StatelessWidget {
  final CalendarDate? value;
  final ValueChanged<CalendarDate?>? onChanged;
  final VoidCallback? onTap;
  final CalendarDate? firstDate;
  final CalendarDate? lastDate;
  final CalendarDate? currentDate;
  final CalendarSystem calendarSystem;
  final bool showDualCalendar;
  final bool useAmharic;
  final String Function(CalendarDate date)? dateFormatter;
  final String? label;
  final String hintText;
  final String? helperText;
  final String? errorText;
  final String? helpText;
  final IconData? leadingIcon;
  final IconData? trailingIcon;
  final bool enabled;
  final bool isRequired;
  final bool allowClear;
  final VoidCallback? onCleared;
  final String clearTooltip;
  final String? semanticLabel;
  final String? semanticHint;
  final DaywellFinancePickerStyle? financeStyle;

  const DaywellDatePickerField({
    super.key,
    required this.value,
    this.onChanged,
    this.onTap,
    this.firstDate,
    this.lastDate,
    this.currentDate,
    this.calendarSystem = CalendarSystem.ethiopian,
    this.showDualCalendar = true,
    this.useAmharic = true,
    this.dateFormatter,
    this.label,
    this.hintText = 'Select date',
    this.helperText,
    this.errorText,
    this.helpText,
    this.leadingIcon = DaywellIcons.calendar,
    this.trailingIcon = DaywellIcons.calendarMonth,
    this.enabled = true,
    this.isRequired = false,
    this.allowClear = false,
    this.onCleared,
    this.clearTooltip = 'Clear date',
    this.semanticLabel,
    this.semanticHint,
  }) : financeStyle = null;

  /// Creates a Finance-scoped [DaywellDatePickerField] consuming
  /// [DaywellFinanceTheme] and presenting dual/Ethiopian civil dates clearly.
  const DaywellDatePickerField.finance({
    super.key,
    required this.value,
    this.onChanged,
    this.onTap,
    this.firstDate,
    this.lastDate,
    this.currentDate,
    this.calendarSystem = CalendarSystem.ethiopian,
    this.showDualCalendar = true,
    this.useAmharic = true,
    this.dateFormatter,
    this.label,
    this.hintText = 'Select date',
    this.helperText,
    this.errorText,
    this.helpText,
    this.leadingIcon = DaywellIcons.calendar,
    this.trailingIcon = DaywellIcons.chevronRight,
    this.enabled = true,
    this.isRequired = false,
    this.allowClear = false,
    this.onCleared,
    this.clearTooltip = 'Clear date',
    this.semanticLabel,
    this.semanticHint,
    DaywellFinancePickerStyle style = DaywellFinancePickerStyle.borderless,
  }) : financeStyle = style;

  String? _formatDate() {
    final current = value;
    if (current == null) return null;
    if (dateFormatter != null) {
      return dateFormatter!(current);
    }
    if (showDualCalendar) {
      return SharedDateFormatter.formatDual(current, useAmharic: useAmharic);
    }
    return SharedDateFormatter.formatForSystem(
      current,
      calendarSystem,
      useAmharic: useAmharic,
    );
  }

  Future<void> _openNativeDatePicker(
    BuildContext context, {
    required bool scopeToFinance,
  }) async {
    final first = firstDate ?? CalendarDate(year: 2015, month: 1, day: 1);
    final last = lastDate ?? CalendarDate(year: 2040, month: 12, day: 31);
    final today = currentDate ?? CalendarDate.today();
    final seed = value ?? today;
    final clampedInitial =
        seed.jdn < first.jdn ? first : (seed.jdn > last.jdn ? last : seed);
    final financeTheme =
        scopeToFinance ? DaywellFinanceTheme.fromContext(context) : null;

    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(
        clampedInitial.year,
        clampedInitial.month,
        clampedInitial.day,
      ),
      firstDate: DateTime(first.year, first.month, first.day),
      lastDate: DateTime(last.year, last.month, last.day),
      currentDate: DateTime(today.year, today.month, today.day),
      helpText: helpText,
      builder: financeTheme == null
          ? null
          : (BuildContext pickerContext, Widget? child) {
              return Theme(
                data: financeTheme,
                child: child ?? const SizedBox.shrink(),
              );
            },
    );
    if (picked == null) return;
    onChanged?.call(CalendarDate.fromDateComponents(picked));
  }

  void _handleClear() {
    if (!enabled) return;
    if (onCleared != null) {
      onCleared!();
    } else {
      onChanged?.call(null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool scopeToFinance =
        financeStyle != null || DaywellFinanceTheme.isActive(context);
    final String? displayText = _formatDate();
    final bool canInteract = enabled && (onTap != null || onChanged != null);
    final VoidCallback? handleTap = canInteract
        ? () {
            if (onTap != null) {
              onTap!();
            } else {
              unawaited(
                _openNativeDatePicker(
                  context,
                  scopeToFinance: scopeToFinance,
                ),
              );
            }
          }
        : null;

    return _DaywellPickerFieldShell(
      financeStyle: financeStyle,
      scopeToFinance: scopeToFinance,
      label: label,
      isRequired: isRequired,
      displayText: displayText,
      hintText: hintText,
      helperText: helperText,
      errorText: errorText,
      leadingIcon: leadingIcon,
      trailingIcon: trailingIcon,
      enabled: enabled,
      hasSelection: value != null,
      allowClear: allowClear && (onCleared != null || onChanged != null),
      onCleared: _handleClear,
      clearTooltip: clearTooltip,
      onTap: handleTap,
      useTabularFigures: false,
      semanticLabel: semanticLabel ?? label ?? hintText,
      semanticValue: displayText ?? hintText,
      semanticHint: semanticHint,
    );
  }
}

/// Accessible time-of-day selector field persisting [DayTimeOfDay] without
/// altering non-Finance [NotificationsSettingsScreen] time pickers.
class DaywellTimePickerField extends StatelessWidget {
  final DayTimeOfDay? value;
  final ValueChanged<DayTimeOfDay?>? onChanged;
  final VoidCallback? onTap;
  final bool use24HourFormat;
  final bool showEthiopiaTimeZone;
  final String Function(DayTimeOfDay time)? timeFormatter;
  final String? label;
  final String hintText;
  final String? helperText;
  final String? errorText;
  final String? helpText;
  final IconData? leadingIcon;
  final IconData? trailingIcon;
  final bool enabled;
  final bool isRequired;
  final bool allowClear;
  final VoidCallback? onCleared;
  final String clearTooltip;
  final String? semanticLabel;
  final String? semanticHint;
  final DaywellFinancePickerStyle? financeStyle;

  const DaywellTimePickerField({
    super.key,
    required this.value,
    this.onChanged,
    this.onTap,
    this.use24HourFormat = false,
    this.showEthiopiaTimeZone = false,
    this.timeFormatter,
    this.label,
    this.hintText = 'Select time',
    this.helperText,
    this.errorText,
    this.helpText,
    this.leadingIcon = DaywellIcons.time,
    this.trailingIcon = DaywellIcons.expandMore,
    this.enabled = true,
    this.isRequired = false,
    this.allowClear = false,
    this.onCleared,
    this.clearTooltip = 'Clear time',
    this.semanticLabel,
    this.semanticHint,
  }) : financeStyle = null;

  /// Creates a Finance-scoped [DaywellTimePickerField] consuming
  /// [DaywellFinanceTheme] and tabular figures.
  const DaywellTimePickerField.finance({
    super.key,
    required this.value,
    this.onChanged,
    this.onTap,
    this.use24HourFormat = false,
    this.showEthiopiaTimeZone = false,
    this.timeFormatter,
    this.label,
    this.hintText = 'Select time',
    this.helperText,
    this.errorText,
    this.helpText,
    this.leadingIcon = DaywellIcons.time,
    this.trailingIcon = DaywellIcons.chevronRight,
    this.enabled = true,
    this.isRequired = false,
    this.allowClear = false,
    this.onCleared,
    this.clearTooltip = 'Clear time',
    this.semanticLabel,
    this.semanticHint,
    DaywellFinancePickerStyle style = DaywellFinancePickerStyle.borderless,
  }) : financeStyle = style;

  String? _formatTime() {
    final current = value;
    if (current == null) return null;
    final String base = timeFormatter != null
        ? timeFormatter!(current)
        : (use24HourFormat ? current.toIsoString() : current.toDisplay12Hour());
    if (showEthiopiaTimeZone) {
      return '$base (${EthiopiaClock.timeZoneLabel})';
    }
    return base;
  }

  Future<void> _openNativeTimePicker(
    BuildContext context, {
    required bool scopeToFinance,
  }) async {
    final initial = value ?? DayTimeOfDay(hour: 9, minute: 0);
    final financeTheme =
        scopeToFinance ? DaywellFinanceTheme.fromContext(context) : null;

    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial.hour, minute: initial.minute),
      helpText: helpText,
      builder: (BuildContext pickerContext, Widget? child) {
        Widget result = MediaQuery(
          data: MediaQuery.of(pickerContext).copyWith(
            alwaysUse24HourFormat: use24HourFormat,
          ),
          child: child ?? const SizedBox.shrink(),
        );
        if (financeTheme != null) {
          result = Theme(data: financeTheme, child: result);
        }
        return result;
      },
    );
    if (picked == null) return;
    onChanged?.call(DayTimeOfDay(hour: picked.hour, minute: picked.minute));
  }

  void _handleClear() {
    if (!enabled) return;
    if (onCleared != null) {
      onCleared!();
    } else {
      onChanged?.call(null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool scopeToFinance =
        financeStyle != null || DaywellFinanceTheme.isActive(context);
    final String? displayText = _formatTime();
    final bool canInteract = enabled && (onTap != null || onChanged != null);
    final VoidCallback? handleTap = canInteract
        ? () {
            if (onTap != null) {
              onTap!();
            } else {
              unawaited(
                _openNativeTimePicker(
                  context,
                  scopeToFinance: scopeToFinance,
                ),
              );
            }
          }
        : null;

    return _DaywellPickerFieldShell(
      financeStyle: financeStyle,
      scopeToFinance: scopeToFinance,
      label: label,
      isRequired: isRequired,
      displayText: displayText,
      hintText: hintText,
      helperText: helperText,
      errorText: errorText,
      leadingIcon: leadingIcon,
      trailingIcon: trailingIcon,
      enabled: enabled,
      hasSelection: value != null,
      allowClear: allowClear && (onCleared != null || onChanged != null),
      onCleared: _handleClear,
      clearTooltip: clearTooltip,
      onTap: handleTap,
      useTabularFigures: true,
      semanticLabel: semanticLabel ?? label ?? hintText,
      semanticValue: displayText ?? hintText,
      semanticHint: semanticHint,
    );
  }
}

/// Reusable month & year selector preserving Ethiopian 13-month rules
/// (`12 x 30 days + Pagume 5/6 days`, leap years `year % 4 == 3`) and
/// Gregorian leap-year rules (`4/100/400`) via [CalendarDate] /
/// [EthiopianDate] without duplicating date calculations.
class DaywellCalendarMonthSelector extends StatelessWidget {
  final CalendarSystem system;
  final int year;
  final int month;
  final void Function(int year, int month)? onChanged;
  final bool showYearControls;
  final bool showSecondaryDateRange;
  final bool useAmharic;
  final bool enabled;
  final bool allowMonthJump;
  final String previousMonthTooltip;
  final String nextMonthTooltip;
  final String previousYearTooltip;
  final String nextYearTooltip;
  final String? semanticLabel;
  final bool _useFinanceStyle;

  const DaywellCalendarMonthSelector({
    super.key,
    required this.year,
    required this.month,
    required this.onChanged,
    this.system = CalendarSystem.ethiopian,
    this.showYearControls = false,
    this.showSecondaryDateRange = true,
    this.useAmharic = false,
    this.enabled = true,
    this.allowMonthJump = true,
    this.previousMonthTooltip = 'Previous month',
    this.nextMonthTooltip = 'Next month',
    this.previousYearTooltip = 'Previous year',
    this.nextYearTooltip = 'Next year',
    this.semanticLabel,
  }) : _useFinanceStyle = false;

  /// Creates a Finance-scoped [DaywellCalendarMonthSelector] wrapped in a
  /// calm inset-grouped card via [DaywellGroupedSection].
  const DaywellCalendarMonthSelector.finance({
    super.key,
    required this.year,
    required this.month,
    required this.onChanged,
    this.system = CalendarSystem.ethiopian,
    this.showYearControls = false,
    this.showSecondaryDateRange = true,
    this.useAmharic = false,
    this.enabled = true,
    this.allowMonthJump = true,
    this.previousMonthTooltip = 'Previous month',
    this.nextMonthTooltip = 'Next month',
    this.previousYearTooltip = 'Previous year',
    this.nextYearTooltip = 'Next year',
    this.semanticLabel,
  }) : _useFinanceStyle = true;

  void _stepMonth(int delta) {
    if (!enabled || onChanged == null) return;
    if (system == CalendarSystem.ethiopian) {
      final anchor = EthiopianDate(year: year, month: month, day: 1);
      final target = delta < 0 ? anchor.previousMonth() : anchor.nextMonth();
      onChanged!(target.year, target.month);
      return;
    }
    final anchor = CalendarDate(year: year, month: month, day: 1);
    final target = delta < 0
        ? anchor.previousGregorianMonth()
        : anchor.nextGregorianMonth();
    onChanged!(target.year, target.month);
  }

  void _stepYear(int delta) {
    if (!enabled || onChanged == null) return;
    if (system == CalendarSystem.ethiopian) {
      final anchor = EthiopianDate(year: year, month: month, day: 1);
      final target = delta < 0 ? anchor.previousYear() : anchor.nextYear();
      onChanged!(target.year, target.month);
      return;
    }
    final anchor = CalendarDate(year: year, month: month, day: 1);
    final target =
        delta < 0 ? anchor.previousGregorianYear() : anchor.nextGregorianYear();
    onChanged!(target.year, target.month);
  }

  String _primaryTitle() {
    if (system == CalendarSystem.ethiopian) {
      final name = useAmharic
          ? CalendarMetadata.ethiopianAmharicMonths[month - 1]
          : CalendarMetadata.ethiopianEnglishMonths[month - 1];
      return '$name $year';
    }
    return '${CalendarMetadata.gregorianFullMonths[month - 1]} $year';
  }

  String _secondarySummary() {
    final bounds = CalendarDate.monthBounds(system, year, month);
    final days = CalendarDate.daysInMonthFor(system, year, month);
    if (system == CalendarSystem.ethiopian) {
      final startStr = SharedDateFormatter.formatGregorianShort(bounds.start);
      final endStr = SharedDateFormatter.formatGregorianShort(bounds.end);
      final leapTag = month == 13 && CalendarDate.isLeapYearFor(system, year)
          ? ' · Leap'
          : '';
      return '$startStr – $endStr · $days days$leapTag';
    }
    final startEth = SharedDateFormatter.formatEthiopian(
      bounds.start.toEthiopian(),
      useAmharic: useAmharic,
      includeEra: false,
    );
    final endEth = SharedDateFormatter.formatEthiopian(
      bounds.end.toEthiopian(),
      useAmharic: useAmharic,
      includeEra: false,
    );
    final leapTag =
        month == 2 && CalendarDate.isLeapYearFor(system, year) ? ' · Leap' : '';
    return '$startEth – $endEth · $days days$leapTag';
  }

  Future<void> _openMonthPicker(
    BuildContext context, {
    required bool useFinanceTheme,
  }) async {
    if (!enabled || onChanged == null) return;
    final int monthCount = system == CalendarSystem.ethiopian ? 13 : 12;
    final options = List<DaywellOptionItem<int>>.generate(
      monthCount,
      (index) {
        final m = index + 1;
        final days = CalendarDate.daysInMonthFor(system, year, m);
        final String title = system == CalendarSystem.ethiopian
            ? (useAmharic
                ? CalendarMetadata.ethiopianAmharicMonths[index]
                : CalendarMetadata.ethiopianEnglishMonths[index])
            : CalendarMetadata.gregorianFullMonths[index];
        final String? secondaryTitle =
            system == CalendarSystem.ethiopian && !useAmharic
                ? CalendarMetadata.ethiopianAmharicMonths[index]
                : null;
        final bounds = CalendarDate.monthBounds(system, year, m);
        final String rangeText = system == CalendarSystem.ethiopian
            ? '${SharedDateFormatter.formatGregorianShort(bounds.start)} – '
                '${SharedDateFormatter.formatGregorianShort(bounds.end)}'
            : '$days days';
        return DaywellOptionItem<int>(
          value: m,
          title: secondaryTitle != null ? '$title ($secondaryTitle)' : title,
          subtitle: rangeText,
          trailingText: '$days d',
        );
      },
      growable: false,
    );

    final picked = await showDaywellOptionPicker<int>(
      context: context,
      title: system == CalendarSystem.ethiopian
          ? 'Select Ethiopian Month ($year)'
          : 'Select Month ($year)',
      options: options,
      selectedValue: month,
      useFinanceTheme: useFinanceTheme,
    );
    if (picked != null) {
      onChanged!(year, picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool useFinance =
        _useFinanceStyle || DaywellFinanceTheme.isActive(context);
    final ThemeData resolvedTheme = useFinance
        ? (DaywellFinanceTheme.isActive(context)
            ? Theme.of(context)
            : DaywellFinanceTheme.fromContext(context))
        : Theme.of(context);

    Widget buildBody(BuildContext themedContext) {
      final semantic = themedContext.daywellColors;
      final metrics = themedContext.daywellMetrics;
      final Color titleColor =
          enabled ? semantic.labelPrimary : semantic.labelQuaternary;
      final Color subtitleColor =
          enabled ? semantic.labelSecondary : semantic.labelQuaternary;
      final Color iconColor =
          enabled ? semantic.tint : semantic.labelQuaternary;

      final Widget prevYearButton = DaywellIconButton(
        icon: DaywellIcons.chevronLeft,
        tooltip: previousYearTooltip,
        semanticLabel: previousYearTooltip,
        iconSize: DaywellIconSize.sm,
        foregroundColor: iconColor,
        onPressed: enabled && onChanged != null ? () => _stepYear(-1) : null,
      );
      final Widget nextYearButton = DaywellIconButton(
        icon: DaywellIcons.chevronRight,
        tooltip: nextYearTooltip,
        semanticLabel: nextYearTooltip,
        iconSize: DaywellIconSize.sm,
        foregroundColor: iconColor,
        onPressed: enabled && onChanged != null ? () => _stepYear(1) : null,
      );
      final Widget prevMonthButton = DaywellIconButton(
        icon: DaywellIcons.chevronLeft,
        tooltip: previousMonthTooltip,
        semanticLabel: previousMonthTooltip,
        iconSize: DaywellIconSize.md,
        foregroundColor: iconColor,
        onPressed: enabled && onChanged != null ? () => _stepMonth(-1) : null,
      );
      final Widget nextMonthButton = DaywellIconButton(
        icon: DaywellIcons.chevronRight,
        tooltip: nextMonthTooltip,
        semanticLabel: nextMonthTooltip,
        iconSize: DaywellIconSize.md,
        foregroundColor: iconColor,
        onPressed: enabled && onChanged != null ? () => _stepMonth(1) : null,
      );

      final String titleText = _primaryTitle();
      final String secondaryText = _secondarySummary();
      final Widget centerCopy = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            titleText,
            textAlign: TextAlign.center,
            style: DaywellTypography.headline(color: titleColor),
          ),
          if (showSecondaryDateRange) ...[
            SizedBox(height: metrics.spacingXxs),
            Text(
              secondaryText,
              textAlign: TextAlign.center,
              style: DaywellTypography.caption1(color: subtitleColor),
            ),
          ],
        ],
      );

      final Widget centerWidget = allowMonthJump && enabled && onChanged != null
          ? Semantics(
              button: true,
              label: semanticLabel ?? titleText,
              value: showSecondaryDateRange ? secondaryText : titleText,
              hint: 'Select month',
              child: InkWell(
                borderRadius: BorderRadius.circular(metrics.smallRadius),
                onTap: () => unawaited(
                  _openMonthPicker(
                    themedContext,
                    useFinanceTheme: useFinance,
                  ),
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: metrics.minTouchTarget,
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: metrics.spacingSm,
                      vertical: metrics.spacingXs,
                    ),
                    child: Center(child: centerCopy),
                  ),
                ),
              ),
            )
          : Semantics(
              label: semanticLabel ?? titleText,
              value: showSecondaryDateRange ? secondaryText : titleText,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: metrics.spacingSm,
                    vertical: metrics.spacingXs,
                  ),
                  child: Center(child: centerCopy),
                ),
              ),
            );

      final Widget rowBody = LayoutBuilder(
        builder: (context, constraints) {
          if (!constraints.hasBoundedWidth) {
            return Padding(
              padding: EdgeInsets.symmetric(
                horizontal: metrics.spacingXs,
                vertical: metrics.spacingXs,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (showYearControls) prevYearButton,
                  prevMonthButton,
                  centerWidget,
                  nextMonthButton,
                  if (showYearControls) nextYearButton,
                ],
              ),
            );
          }

          final double textScale = MediaQuery.textScalerOf(context).scale(1.0);
          final bool stackControls = constraints.maxWidth < 260.0 ||
              (constraints.maxWidth < 340.0 && textScale >= 1.6);
          if (stackControls) {
            return Padding(
              padding: EdgeInsets.symmetric(
                horizontal: metrics.spacingCompact,
                vertical: metrics.spacingSm,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  centerWidget,
                  SizedBox(height: metrics.spacingXs),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: metrics.spacingSm,
                    children: [
                      if (showYearControls) prevYearButton,
                      prevMonthButton,
                      nextMonthButton,
                      if (showYearControls) nextYearButton,
                    ],
                  ),
                ],
              ),
            );
          }

          return Padding(
            padding: EdgeInsets.symmetric(
              horizontal: metrics.spacingXs,
              vertical: metrics.spacingXs,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (showYearControls) prevYearButton,
                prevMonthButton,
                Expanded(child: centerWidget),
                nextMonthButton,
                if (showYearControls) nextYearButton,
              ],
            ),
          );
        },
      );

      return DaywellGroupedSection(
        showSeparators: false,
        children: [rowBody],
      );
    }

    if (useFinance && !DaywellFinanceTheme.isActive(context)) {
      return Theme(
        data: resolvedTheme,
        child: Builder(builder: buildBody),
      );
    }
    return buildBody(context);
  }
}

class _DaywellPickerFieldShell extends StatelessWidget {
  final DaywellFinancePickerStyle? financeStyle;
  final bool scopeToFinance;
  final String? label;
  final bool isRequired;
  final String? displayText;
  final String hintText;
  final String? helperText;
  final String? errorText;
  final IconData? leadingIcon;
  final IconData? trailingIcon;
  final bool enabled;
  final bool hasSelection;
  final bool allowClear;
  final VoidCallback onCleared;
  final String clearTooltip;
  final VoidCallback? onTap;
  final bool useTabularFigures;
  final String semanticLabel;
  final String semanticValue;
  final String? semanticHint;

  const _DaywellPickerFieldShell({
    required this.financeStyle,
    required this.scopeToFinance,
    required this.label,
    required this.isRequired,
    required this.displayText,
    required this.hintText,
    required this.helperText,
    required this.errorText,
    required this.leadingIcon,
    required this.trailingIcon,
    required this.enabled,
    required this.hasSelection,
    required this.allowClear,
    required this.onCleared,
    required this.clearTooltip,
    required this.onTap,
    required this.useTabularFigures,
    required this.semanticLabel,
    required this.semanticValue,
    required this.semanticHint,
  });

  @override
  Widget build(BuildContext context) {
    final bool useFinanceTheme = scopeToFinance;
    final ThemeData resolvedTheme = useFinanceTheme
        ? (DaywellFinanceTheme.isActive(context)
            ? Theme.of(context)
            : DaywellFinanceTheme.fromContext(context))
        : Theme.of(context);
    final semantic = resolvedTheme.extension<DaywellSemanticColors>() ??
        context.daywellColors;
    final metrics = resolvedTheme.extension<DaywellLayoutMetrics>() ??
        context.daywellMetrics;
    final hairline = metrics.hairlineThickness(context);

    final bool isBorderless =
        financeStyle == DaywellFinancePickerStyle.borderless;
    final bool hasError = errorText != null && errorText!.trim().isNotEmpty;
    final bool hasHelper = helperText != null && helperText!.trim().isNotEmpty;
    final String? effectiveLabel =
        label != null && isRequired ? '$label *' : label;
    final bool hasLabel = effectiveLabel != null && effectiveLabel.isNotEmpty;
    final bool showClear = allowClear && hasSelection && enabled;

    final Color labelColor = !enabled
        ? (useFinanceTheme ? semantic.labelQuaternary : semantic.textDisabled)
        : (hasError
            ? (useFinanceTheme ? semantic.destructive : semantic.error)
            : (useFinanceTheme
                ? semantic.labelSecondary
                : semantic.textSecondary));
    final Color valueColor = !enabled
        ? (useFinanceTheme ? semantic.labelQuaternary : semantic.textDisabled)
        : (hasSelection
            ? (useFinanceTheme ? semantic.labelPrimary : semantic.textPrimary)
            : (useFinanceTheme ? semantic.labelTertiary : semantic.textMuted));
    final Color iconColor = !enabled
        ? (useFinanceTheme ? semantic.labelQuaternary : semantic.textDisabled)
        : (useFinanceTheme ? semantic.tint : resolvedTheme.colorScheme.primary);
    final Color trailingColor = !enabled
        ? (useFinanceTheme ? semantic.labelQuaternary : semantic.textDisabled)
        : (useFinanceTheme ? semantic.labelTertiary : semantic.textSecondary);

    TextStyle baseValueStyle = DaywellTypography.subhead(color: valueColor);
    if (useTabularFigures) {
      baseValueStyle = DaywellTypography.withTabularFigures(baseValueStyle);
    }

    final Widget valueWidget = Text(
      displayText ?? hintText,
      style: baseValueStyle.copyWith(
        color: valueColor,
        fontWeight: hasSelection ? FontWeight.w600 : FontWeight.w400,
      ),
    );

    final Widget? leadingWidget = leadingIcon != null
        ? Icon(leadingIcon, size: DaywellIconSize.md, color: iconColor)
        : null;

    final Widget? clearWidget = showClear
        ? DaywellIconButton(
            icon: DaywellIcons.clear,
            tooltip: clearTooltip,
            iconSize: DaywellIconSize.sm,
            foregroundColor: trailingColor,
            onPressed: onCleared,
          )
        : null;

    final Widget? trailingWidget = trailingIcon != null
        ? Icon(trailingIcon, size: DaywellIconSize.sm, color: trailingColor)
        : null;

    final Widget fieldBody = LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedWidth) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (leadingWidget != null) ...[
                leadingWidget,
                SizedBox(width: metrics.spacingCompact),
              ],
              if (hasLabel) ...[
                Text(
                  effectiveLabel,
                  style: DaywellTypography.subhead(color: labelColor),
                ),
                SizedBox(width: metrics.spacingSm),
              ],
              valueWidget,
              if (clearWidget != null) clearWidget,
              if (trailingWidget != null) ...[
                SizedBox(width: metrics.spacingXs),
                trailingWidget,
              ],
            ],
          );
        }

        final double textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final bool stackValue =
            hasLabel && (constraints.maxWidth < 260.0 || textScale >= 1.6);

        if (stackValue) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (leadingWidget != null) ...[
                leadingWidget,
                SizedBox(width: metrics.spacingCompact),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      effectiveLabel,
                      style: DaywellTypography.footnote(
                        color: labelColor,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                    SizedBox(height: metrics.spacingXxs),
                    valueWidget,
                  ],
                ),
              ),
              if (clearWidget != null) clearWidget,
              if (trailingWidget != null) ...[
                SizedBox(width: metrics.spacingXs),
                trailingWidget,
              ],
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (leadingWidget != null) ...[
              leadingWidget,
              SizedBox(width: metrics.spacingCompact),
            ],
            if (hasLabel) ...[
              Expanded(
                flex: 2,
                child: Text(
                  effectiveLabel,
                  style: DaywellTypography.subhead(color: labelColor),
                ),
              ),
              SizedBox(width: metrics.spacingSm),
            ],
            Expanded(
              flex: 3,
              child: Align(
                alignment: hasLabel
                    ? AlignmentDirectional.centerEnd
                    : AlignmentDirectional.centerStart,
                child: DefaultTextStyle.merge(
                  textAlign: hasLabel ? TextAlign.end : TextAlign.start,
                  child: valueWidget,
                ),
              ),
            ),
            if (clearWidget != null) clearWidget,
            if (trailingWidget != null) ...[
              SizedBox(width: metrics.spacingXs),
              trailingWidget,
            ],
          ],
        );
      },
    );

    final Color surfaceColor;
    final Border? surfaceBorder;
    final BorderRadius surfaceRadius;
    if (useFinanceTheme && isBorderless) {
      surfaceColor = Colors.transparent;
      surfaceBorder = null;
      surfaceRadius = BorderRadius.circular(metrics.groupedSectionRadius);
    } else if (useFinanceTheme) {
      surfaceColor =
          enabled ? semantic.groupedSecondaryBackground : semantic.fillTertiary;
      surfaceBorder = Border.all(
        color: hasError ? semantic.destructive : semantic.separator,
        width: hasError ? 1.0 : hairline,
      );
      surfaceRadius = BorderRadius.circular(metrics.cardRadius);
    } else {
      surfaceColor = enabled ? semantic.card : semantic.surfaceSubtle;
      surfaceBorder = Border.all(
        color: hasError ? semantic.error : semantic.border,
        width: 1.0,
      );
      surfaceRadius = BorderRadius.circular(SharedDesignTokens.radiusMd);
    }

    final Widget interactiveSurface = Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: semanticLabel,
      value: semanticValue,
      hint: semanticHint,
      child: Material(
        color: surfaceColor,
        borderRadius: surfaceRadius,
        child: InkWell(
          onTap: onTap,
          borderRadius: surfaceRadius,
          focusColor: iconColor.withValues(alpha: 0.12),
          hoverColor: iconColor.withValues(alpha: 0.06),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: surfaceRadius,
              border: surfaceBorder,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: metrics.minTouchTarget),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: metrics.spacingMd,
                  vertical: metrics.spacingCompact,
                ),
                child: fieldBody,
              ),
            ),
          ),
        ),
      ),
    );

    if (!hasHelper && !hasError) {
      return interactiveSurface;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        interactiveSurface,
        Padding(
          padding: EdgeInsets.only(
            left: metrics.spacingMd,
            right: metrics.spacingMd,
            top: metrics.spacingXs,
          ),
          child: Text(
            hasError ? errorText! : helperText!,
            style: DaywellTypography.caption1(
              color: hasError
                  ? (useFinanceTheme ? semantic.destructive : semantic.error)
                  : (useFinanceTheme
                      ? semantic.labelSecondary
                      : semantic.textMuted),
            ),
          ),
        ),
      ],
    );
  }
}
