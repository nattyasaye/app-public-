import 'package:flutter/material.dart';

import '../../../application/calendar/calendar_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_view_helpers.dart';
import '../shared_ui_widgets.dart';
import 'calendar_month_density_widgets.dart';

/// Opens the consolidated Calendar options & filters bottom sheet grouping
/// calendar system selection, Month view density, category filters, and
/// (when moved off the compact top bar) workspace shortcuts.
Future<void> showCalendarOptionsSheet({
  required BuildContext context,
  required CalendarController calendarController,
  required String categoryFilter,
  required ValueChanged<String> onSelectCategoryFilter,
  VoidCallback? onOpenQuickCapture,
  VoidCallback? onOpenMore,
}) async {
  await showDaywellSheet<void>(
    context: context,
    detent: DaywellSheetDetent.fit,
    useFinanceTheme: false,
    builder: (BuildContext sheetContext) {
      return ListenableBuilder(
        listenable: calendarController,
        builder: (BuildContext context, Widget? _) {
          final semantic = context.daywellColors;
          final colorScheme = Theme.of(context).colorScheme;
          final state = calendarController.state;
          final primarySystem = state.primaryCalendarSystem;
          final categoryOptions =
              CalendarViewHelpers.buildCategoryFilterOptions(state.events);
          final effectiveFilter = (categoryFilter == 'all' ||
                  categoryOptions.any((opt) => opt.key == categoryFilter))
              ? categoryFilter
              : 'all';
          final isEth = primarySystem == CalendarSystem.ethiopian;
          final hasWorkspaceShortcuts =
              onOpenQuickCapture != null || onOpenMore != null;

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
                          'Calendar Options',
                          style: DaywellTypography.title3(
                            color: semantic.textPrimary,
                          ),
                        ),
                      ),
                    ),
                    DaywellIconButton(
                      icon: DaywellIcons.close,
                      tooltip: 'Close options',
                      onPressed: () => Navigator.of(sheetContext).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: SharedDesignTokens.spacingCompact),
                DaywellGroupedSection(
                  title: 'Calendar System',
                  footerText: isEth
                      ? 'Ethiopian 13-month calendar (Pagume 5/6 days) is active with Gregorian dates shown alongside.'
                      : 'Gregorian calendar is active with Ethiopian dates shown alongside.',
                  cardPadding: const EdgeInsets.all(
                    SharedDesignTokens.spacingSm,
                  ),
                  children: [
                    DaywellSegmentedControl<CalendarSystem>(
                      key: const ValueKey<String>(
                        'calendar_options_system_control',
                      ),
                      compact: true,
                      semanticLabel: 'Primary calendar system',
                      options: const <DaywellSegmentOption<CalendarSystem>>[
                        DaywellSegmentOption<CalendarSystem>(
                          value: CalendarSystem.gregorian,
                          label: 'Gregorian',
                        ),
                        DaywellSegmentOption<CalendarSystem>(
                          value: CalendarSystem.ethiopian,
                          label: 'Ethiopian',
                        ),
                      ],
                      selectedValue: primarySystem,
                      onChanged: calendarController.setPrimaryCalendarSystem,
                    ),
                  ],
                ),
                const SizedBox(height: SharedDesignTokens.spacingMd),
                DaywellGroupedSection(
                  title: 'Month View Density',
                  footerText:
                      'Choose how much detail appears per day in Month view.',
                  cardPadding: const EdgeInsets.all(
                    SharedDesignTokens.spacingSm,
                  ),
                  children: [
                    CalendarMonthDensitySelector(
                      widgetKey: const ValueKey<String>(
                        'calendar_options_density_control',
                      ),
                      selectedMode: state.monthDensityMode,
                      onChanged: calendarController.setMonthDensityMode,
                    ),
                  ],
                ),
                const SizedBox(height: SharedDesignTokens.spacingMd),
                DaywellGroupedSection(
                  title: 'Category Filter',
                  actionLabel: effectiveFilter != 'all' ? 'Reset' : null,
                  onActionPressed: effectiveFilter != 'all'
                      ? () {
                          onSelectCategoryFilter('all');
                          Navigator.of(sheetContext).pop();
                        }
                      : null,
                  children: [
                    DaywellListRow(
                      key: const ValueKey<String>(
                        'calendar_options_category_all',
                      ),
                      title: 'All Categories',
                      selected: effectiveFilter == 'all',
                      trailing: effectiveFilter == 'all'
                          ? Icon(
                              DaywellIcons.check,
                              size: DaywellIconSize.sm,
                              color: colorScheme.primary,
                            )
                          : null,
                      onTap: () {
                        onSelectCategoryFilter('all');
                        Navigator.of(sheetContext).pop();
                      },
                    ),
                    for (final opt in categoryOptions)
                      DaywellListRow(
                        key: ValueKey<String>(
                          'calendar_options_category_${opt.key}',
                        ),
                        title: opt.label,
                        selected: effectiveFilter == opt.key,
                        trailing: effectiveFilter == opt.key
                            ? Icon(
                                DaywellIcons.check,
                                size: DaywellIconSize.sm,
                                color: colorScheme.primary,
                              )
                            : null,
                        onTap: () {
                          onSelectCategoryFilter(opt.key);
                          Navigator.of(sheetContext).pop();
                        },
                      ),
                  ],
                ),
                if (hasWorkspaceShortcuts) ...[
                  const SizedBox(height: SharedDesignTokens.spacingMd),
                  DaywellGroupedSection(
                    title: 'Workspace',
                    children: [
                      if (onOpenQuickCapture != null)
                        DaywellListRow(
                          key: const ValueKey<String>(
                            'calendar_options_quick_capture',
                          ),
                          leadingIcon: DaywellIcons.quickCapture,
                          leadingIconColor: colorScheme.primary,
                          title: 'Quick Capture',
                          subtitle: 'Capture a task, note, or expense',
                          semanticLabel: 'Open Quick Capture',
                          showChevron: true,
                          onTap: () {
                            Navigator.of(sheetContext).pop();
                            onOpenQuickCapture.call();
                          },
                        ),
                      if (onOpenMore != null)
                        DaywellListRow(
                          key: const ValueKey<String>(
                            'calendar_options_more_settings',
                          ),
                          leadingIcon: DaywellIcons.navMoreSelected,
                          leadingIconColor: semantic.textSecondary,
                          title: 'More & Settings',
                          subtitle: 'Appearance, backup, and app settings',
                          semanticLabel: 'Open More and Settings',
                          showChevron: true,
                          onTap: () {
                            Navigator.of(sheetContext).pop();
                            onOpenMore.call();
                          },
                        ),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      );
    },
  );
}
