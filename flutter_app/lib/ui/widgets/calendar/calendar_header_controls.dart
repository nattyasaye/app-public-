import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_view_helpers.dart';
import '../shared_ui_widgets.dart';

/// Unified Stage 3.1 Calendar top bar featuring a tappable Month/Year jump
/// title, active calendar-system cue, Today shortcut, Search toggle, Add Event
/// action, distinct Options trigger, and wide-layout-only workspace shortcuts.
class CalendarMonthHeaderBar extends StatelessWidget {
  static const double wideViewportBreakpoint = 600.0;
  static const double compactTodayInnerWidth = 328.0;

  static const ValueKey<String> monthJumpButtonKey =
      ValueKey<String>('calendar_header_month_jump_button');
  static const ValueKey<String> todayButtonKey =
      ValueKey<String>('calendar_header_today_button');
  static const ValueKey<String> searchButtonKey =
      ValueKey<String>('calendar_header_search_button');
  static const ValueKey<String> addEventButtonKey =
      ValueKey<String>('calendar_header_add_event_button');
  static const ValueKey<String> optionsButtonKey =
      ValueKey<String>('calendar_header_options_button');
  static const ValueKey<String> quickCaptureButtonKey =
      ValueKey<String>('calendar_header_quick_capture_button');
  static const ValueKey<String> moreButtonKey =
      ValueKey<String>('calendar_header_more_button');

  final CalendarMonthGrid monthGrid;
  final CalendarSystem primarySystem;
  final bool isSearchActive;
  final bool hasActiveCategoryFilter;
  final bool showInlineWorkspaceActions;
  final VoidCallback onOpenMonthYearJump;
  final VoidCallback onOpenToday;
  final VoidCallback onToggleSearch;
  final VoidCallback? onAddEvent;
  final VoidCallback onOpenOptions;
  final VoidCallback? onOpenQuickCapture;
  final VoidCallback? onOpenMore;

  const CalendarMonthHeaderBar({
    super.key,
    required this.monthGrid,
    required this.primarySystem,
    this.isSearchActive = false,
    this.hasActiveCategoryFilter = false,
    this.showInlineWorkspaceActions = false,
    required this.onOpenMonthYearJump,
    required this.onOpenToday,
    required this.onToggleSearch,
    this.onAddEvent,
    required this.onOpenOptions,
    this.onOpenQuickCapture,
    this.onOpenMore,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final isEth = primarySystem == CalendarSystem.ethiopian;
    final secondaryCue = CalendarViewHelpers.formatMonthHeaderSecondaryBadge(
      monthGrid,
    );
    final systemCue = isEth ? 'E.C. · $secondaryCue' : secondaryCue;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // CalendarWorkspaceContent applies 12dp left / 4dp right padding,
        // so 320dp viewport yields 304dp inner width (compact Today icon) and
        // 360dp viewport yields 344dp inner width (text Today button at 1.0x).
        final useCompactTodayIcon =
            constraints.maxWidth < compactTodayInnerWidth || textScale >= 1.4;
        final monthTitle = CalendarViewHelpers.formatMonthHeaderPrimary(
          monthGrid,
        );

        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Semantics(
                button: true,
                label: '$monthTitle, $systemCue. Tap to change month or year.',
                excludeSemantics: true,
                child: InkWell(
                  key: monthJumpButtonKey,
                  borderRadius: BorderRadius.circular(
                    SharedDesignTokens.radiusSm,
                  ),
                  onTap: onOpenMonthYearJump,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: 48,
                      minWidth: 48,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 4,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  monthTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: DaywellTypography.title2(
                                    color: semantic.textPrimary,
                                  ).copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                              const SizedBox(width: 2),
                              Icon(
                                Icons.arrow_drop_down,
                                size: DaywellIconSize.sm,
                                color: colorScheme.primary,
                              ),
                            ],
                          ),
                          Text(
                            systemCue,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DaywellTypography.caption1(
                              color: isEth
                                  ? colorScheme.primary
                                  : semantic.textMuted,
                            ).copyWith(
                              fontWeight:
                                  isEth ? FontWeight.w600 : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: SharedDesignTokens.spacingXs),
            if (useCompactTodayIcon)
              DaywellIconButton(
                key: todayButtonKey,
                icon: Icons.today_outlined,
                tooltip: 'Today',
                semanticLabel: 'Jump to Today',
                foregroundColor: colorScheme.primary,
                onPressed: onOpenToday,
              )
            else
              DaywellButton(
                key: todayButtonKey,
                label: 'Today',
                variant: DaywellButtonVariant.text,
                size: DaywellButtonSize.compact,
                onPressed: onOpenToday,
              ),
            DaywellIconButton(
              key: searchButtonKey,
              icon: isSearchActive ? DaywellIcons.close : DaywellIcons.search,
              tooltip: isSearchActive ? 'Close search' : 'Search Calendar',
              semanticLabel:
                  isSearchActive ? 'Close Calendar search' : 'Search Calendar',
              foregroundColor:
                  isSearchActive ? colorScheme.primary : semantic.textSecondary,
              onPressed: onToggleSearch,
            ),
            if (onAddEvent != null)
              DaywellIconButton(
                key: addEventButtonKey,
                icon: DaywellIcons.add,
                tooltip: 'Add Event',
                semanticLabel: 'Add Calendar Event',
                foregroundColor: colorScheme.primary,
                onPressed: onAddEvent,
              ),
            Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                DaywellIconButton(
                  key: optionsButtonKey,
                  icon: DaywellIcons.moreActions,
                  tooltip: 'Calendar options & filters',
                  semanticLabel: hasActiveCategoryFilter
                      ? 'Calendar options and filters (filter active)'
                      : 'Calendar options and filters',
                  foregroundColor: hasActiveCategoryFilter
                      ? colorScheme.primary
                      : semantic.textSecondary,
                  onPressed: onOpenOptions,
                ),
                if (hasActiveCategoryFilter)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: IgnorePointer(
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: colorScheme.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (showInlineWorkspaceActions && onOpenQuickCapture != null)
              DaywellIconButton(
                key: quickCaptureButtonKey,
                icon: DaywellIcons.quickCapture,
                tooltip: 'Quick Capture',
                semanticLabel: 'Open Quick Capture',
                foregroundColor: colorScheme.primary,
                onPressed: onOpenQuickCapture,
              ),
            if (showInlineWorkspaceActions && onOpenMore != null)
              DaywellIconButton(
                key: moreButtonKey,
                icon: DaywellIcons.navMoreSelected,
                tooltip: 'More & Settings',
                semanticLabel: 'Open More and Settings',
                onPressed: onOpenMore,
              ),
          ],
        );
      },
    );
  }
}

/// Collapsible Calendar search input reused across Month, Week, Day, and Agenda
/// views so search behaves consistently without duplicating search widgets.
class CalendarSearchBar extends StatelessWidget {
  static const ValueKey<String> fieldKey =
      ValueKey<String>('calendar_header_search_field');

  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool autofocus;
  final ValueChanged<String> onChanged;
  final VoidCallback onCleared;
  final VoidCallback onCancelled;

  const CalendarSearchBar({
    super.key,
    required this.controller,
    this.focusNode,
    this.autofocus = false,
    required this.onChanged,
    required this.onCleared,
    required this.onCancelled,
  });

  @override
  Widget build(BuildContext context) {
    return DaywellSearchField(
      key: fieldKey,
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      hintText: 'Search events & tasks...',
      semanticLabel: 'Search Calendar events and tasks',
      showCancelButton: true,
      onChanged: onChanged,
      onCleared: onCleared,
      onCancelled: onCancelled,
    );
  }
}

/// Smooth, restrained animated reveal container for the Calendar search bar.
///
/// Mirrors Daywell's existing `AnimatedSize` search reveal pattern while adding
/// a subtle fade-in on open, clipping during resize, unmounting [child] when
/// collapsed, and respecting `MediaQuery.disableAnimationsOf(context)`.
class CalendarAnimatedSearchReveal extends StatelessWidget {
  static const Duration revealDuration = Duration(milliseconds: 200);
  static const Duration fadeDuration = Duration(milliseconds: 160);
  static const Curve revealCurve = Curves.easeOutCubic;

  final bool isVisible;
  final Widget child;

  const CalendarAnimatedSearchReveal({
    super.key,
    required this.isVisible,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final Widget content = isVisible
        ? (disableAnimations
            ? child
            : TweenAnimationBuilder<double>(
                key: const ValueKey<String>('calendar_search_reveal_fade'),
                tween: Tween<double>(begin: 0.0, end: 1.0),
                duration: fadeDuration,
                curve: revealCurve,
                builder: (BuildContext context, double value, Widget? inner) {
                  return Opacity(opacity: value, child: inner);
                },
                child: child,
              ))
        : const SizedBox.shrink();

    if (disableAnimations) {
      return content;
    }

    return ClipRect(
      child: AnimatedSize(
        duration: revealDuration,
        curve: revealCurve,
        alignment: Alignment.topCenter,
        child: content,
      ),
    );
  }
}

/// Quiet inline reminder strip shown only when a category filter is active.
class CalendarActiveFilterStrip extends StatelessWidget {
  final String categoryLabel;
  final VoidCallback onClear;

  const CalendarActiveFilterStrip({
    super.key,
    required this.categoryLabel,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;

    return Row(
      children: [
        Icon(
          DaywellIcons.filter,
          size: DaywellIconSize.xs,
          color: colorScheme.primary,
        ),
        const SizedBox(width: SharedDesignTokens.spacingXs),
        Expanded(
          child: Text(
            'Category: $categoryLabel',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DaywellTypography.footnote(color: semantic.textSecondary)
                .copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        DaywellButton(
          label: 'Clear',
          variant: DaywellButtonVariant.text,
          size: DaywellButtonSize.compact,
          onPressed: onClear,
        ),
      ],
    );
  }
}

/// Slim Calendar view-mode selector bound directly to the authoritative
/// controller [viewMode] (`'month'`, `'week'`, `'day'`, `'agenda'`).
class CalendarViewModeSwitcher extends StatelessWidget {
  final String viewMode;
  final ValueChanged<String> onSelectViewMode;

  const CalendarViewModeSwitcher({
    super.key,
    required this.viewMode,
    required this.onSelectViewMode,
  });

  @override
  Widget build(BuildContext context) {
    return DaywellSegmentedControl<String>(
      compact: true,
      semanticLabel: 'Calendar view mode',
      options: const <DaywellSegmentOption<String>>[
        DaywellSegmentOption<String>(
          value: 'month',
          label: 'Month',
        ),
        DaywellSegmentOption<String>(
          value: 'week',
          label: 'Week',
        ),
        DaywellSegmentOption<String>(
          value: 'day',
          label: 'Day',
        ),
        DaywellSegmentOption<String>(
          value: 'agenda',
          label: 'Agenda',
        ),
      ],
      selectedValue: viewMode,
      onChanged: onSelectViewMode,
    );
  }
}

/// Compact dual-calendar header card shown at the top of Day view.
class CalendarDayBanner extends StatelessWidget {
  final CalendarDate selectedDate;
  final CalendarDate today;
  final CalendarSystem primarySystem;
  final ValueChanged<int> onStepDay;
  final String? itemSummary;
  final VoidCallback? onOpenTasks;
  final VoidCallback? onAddEvent;

  const CalendarDayBanner({
    super.key,
    required this.selectedDate,
    required this.today,
    required this.primarySystem,
    required this.onStepDay,
    this.itemSummary,
    this.onOpenTasks,
    this.onAddEvent,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final eth = selectedDate.toEthiopian();
    final isDayToday = selectedDate == today;
    final primaryDateLabel = primarySystem == CalendarSystem.ethiopian
        ? '${selectedDate.englishWeekdayName}, '
            '${eth.englishMonthName} ${eth.day}, ${eth.year} E.C.'
        : '${selectedDate.englishWeekdayName}, '
            '${selectedDate.gregorianShortMonthName} '
            '${selectedDate.day}, ${selectedDate.year}';
    final secondaryDateLabel = primarySystem == CalendarSystem.ethiopian
        ? '${selectedDate.gregorianShortMonthName} '
            '${selectedDate.day}, ${selectedDate.year}'
        : '${eth.englishMonthName} ${eth.day}, ${eth.year} E.C.';
    final hasSummary = itemSummary != null && itemSummary!.trim().isNotEmpty;
    final metaLine = hasSummary
        ? '$secondaryDateLabel · ${itemSummary!.trim()}'
        : secondaryDateLabel;

    return DaywellCard(
      color: semantic.surfaceSubtle,
      padding: const EdgeInsets.symmetric(
        horizontal: SharedDesignTokens.spacingCompact,
        vertical: SharedDesignTokens.spacingSm,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.today_outlined,
                size: DaywellIconSize.sm,
                color: colorScheme.primary,
              ),
              const SizedBox(width: SharedDesignTokens.spacingSm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: SharedDesignTokens.spacingXs,
                      runSpacing: SharedDesignTokens.spacingXs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            primaryDateLabel,
                            style: textTheme.titleSmall?.copyWith(
                              color: semantic.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (isDayToday)
                          const DaywellStatusBadge(
                            label: 'Today',
                            tone: DaywellStatusTone.info,
                            showIcon: false,
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      metaLine,
                      style: textTheme.labelSmall?.copyWith(
                        color: semantic.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              DaywellIconButton(
                icon: Icons.chevron_left,
                tooltip: 'Previous Day',
                onPressed: () => onStepDay(-1),
              ),
              DaywellIconButton(
                icon: Icons.chevron_right,
                tooltip: 'Next Day',
                onPressed: () => onStepDay(1),
              ),
            ],
          ),
          if (onOpenTasks != null || onAddEvent != null) ...[
            const SizedBox(height: SharedDesignTokens.spacingXs),
            Wrap(
              spacing: SharedDesignTokens.spacingSm,
              runSpacing: SharedDesignTokens.spacingXs,
              alignment: WrapAlignment.end,
              children: [
                if (onOpenTasks != null)
                  DaywellButton(
                    label: 'Open Tasks',
                    variant: DaywellButtonVariant.text,
                    size: DaywellButtonSize.compact,
                    onPressed: onOpenTasks,
                  ),
                if (onAddEvent != null)
                  DaywellButton(
                    label: 'Add Event',
                    variant: DaywellButtonVariant.text,
                    size: DaywellButtonSize.compact,
                    onPressed: onAddEvent,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
