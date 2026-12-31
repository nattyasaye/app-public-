import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/notes/calendar_notes_helpers.dart';
import '../../../domain/notes/note_models.dart';
import 'calendar_day_schedule_section.dart';
import 'calendar_day_timeline_helper.dart';
import 'calendar_style_helpers.dart';

/// Vertical 24-hour interactive Day schedule grid (Stage 4.1).
///
/// Renders a synchronized hourly axis (`00:00`–`23:00`) alongside a single
/// proportional event canvas. Overlapping events are placed in deterministic
/// side-by-side columns via [CalendarDayHourGridLayout]. Short events preserve
/// proportional visual height while maintaining `>= 48dp` tappable hit areas.
///
/// Contains no nested vertical scrollable so Day view's outer [ListView] and
/// horizontal [CalendarSwipePager] work together without gesture conflicts.
class CalendarDayHourGrid extends StatefulWidget {
  static const ValueKey<String> gridKey =
      ValueKey<String>('calendar_day_hour_grid');
  static const ValueKey<String> currentTimeIndicatorKey =
      ValueKey<String>('calendar_day_current_time_indicator');

  static ValueKey<String> hourLabelKey(int hour) =>
      ValueKey<String>('calendar_day_hour_label_$hour');

  static ValueKey<String> eventBlockKey(String occurrenceKey) =>
      ValueKey<String>('calendar_day_event_block_$occurrenceKey');

  final CalendarDate selectedDate;
  final CalendarDate today;
  final CalendarDayHourGridLayout layout;
  final List<NoteEntity>? notes;
  final CalendarEventNoteIndex? eventNoteIndex;
  final void Function(CalendarEventEntity event) onEditEvent;

  /// Optional override for deterministic current-time indicator tests.
  /// Must represent local civil time in Africa/Addis_Ababa (`UTC+3`).
  final LocalDateTime? currentTimeOverride;

  const CalendarDayHourGrid({
    super.key,
    required this.selectedDate,
    required this.today,
    required this.layout,
    this.notes,
    this.eventNoteIndex,
    required this.onEditEvent,
    this.currentTimeOverride,
  });

  @override
  State<CalendarDayHourGrid> createState() => _CalendarDayHourGridState();
}

class _CalendarDayHourGridState extends State<CalendarDayHourGrid> {
  Timer? _minuteTimer;
  late LocalDateTime _now;

  bool get _isViewingToday => widget.selectedDate == widget.today;

  @override
  void initState() {
    super.initState();
    _now = widget.currentTimeOverride ?? LocalDateTime.now();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant CalendarDayHourGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentTimeOverride != widget.currentTimeOverride) {
      _now = widget.currentTimeOverride ?? LocalDateTime.now();
    } else if (_isViewingToday && oldWidget.selectedDate != widget.selectedDate) {
      _now = LocalDateTime.now();
    }
    _syncTimer();
  }

  @override
  void dispose() {
    _cancelTimer();
    super.dispose();
  }

  void _cancelTimer() {
    _minuteTimer?.cancel();
    _minuteTimer = null;
  }

  void _syncTimer() {
    if (!_isViewingToday || widget.currentTimeOverride != null) {
      _cancelTimer();
      return;
    }
    _scheduleNextMinuteTick();
  }

  void _scheduleNextMinuteTick() {
    _cancelTimer();
    final current = LocalDateTime.now();
    final secondsUntilNextMinute = math.max(1, 60 - current.second);
    _minuteTimer = Timer(Duration(seconds: secondsUntilNextMinute), () {
      if (!mounted || !_isViewingToday || widget.currentTimeOverride != null) {
        return;
      }
      setState(() {
        _now = LocalDateTime.now();
      });
      _scheduleNextMinuteTick();
    });
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final metrics = context.daywellMetrics;
    final hairline = metrics.hairlineThickness(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final axisWidth = (44.0 * textScale.clamp(1.0, 1.35)).clamp(44.0, 62.0);
    final layout = widget.layout;
    final hourHeight = layout.hourHeight;
    final totalHeight = layout.totalHeight;
    final showCurrentTime = _isViewingToday && _now.date == widget.today;
    final currentMinutes = _now.hour * 60 + _now.minute;
    final currentTimeTop = layout.yForMinutes(currentMinutes);

    return LayoutBuilder(
      key: CalendarDayHourGrid.gridKey,
      builder: (BuildContext context, BoxConstraints constraints) {
        final canvasWidth = math.max(0.0, constraints.maxWidth - axisWidth);

        return SizedBox(
          height: totalHeight + 8.0,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Hour labels (left axis) and quiet hairline grid rules.
              for (var hour = CalendarDayHourGridLayout.startHour;
                  hour <= CalendarDayHourGridLayout.endHour;
                  hour++)
                Positioned(
                  left: 0,
                  right: 0,
                  top: hour * hourHeight,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: axisWidth,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 8.0),
                          child: Transform.translate(
                            offset: const Offset(0, -7),
                            child: Semantics(
                              label: hour == 24
                                  ? 'Midnight, end of day'
                                  : '${hour.toString().padLeft(2, '0')} hundred hours',
                              excludeSemantics: true,
                              child: Text(
                                '${hour.toString().padLeft(2, '0')}:00',
                                key: CalendarDayHourGrid.hourLabelKey(hour),
                                maxLines: 1,
                                textAlign: TextAlign.right,
                                style: DaywellTypography.caption2(
                                  color: semantic.textMuted,
                                ).copyWith(
                                  fontWeight: FontWeight.w500,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Container(
                          height: hairline,
                          color: semantic.divider.withValues(
                            alpha: hour == 0 || hour == 24 ? 0.8 : 0.55,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // Quiet vertical seam separating the time axis from event canvas.
              Positioned(
                left: axisWidth,
                top: 0,
                height: totalHeight,
                child: Container(
                  width: hairline,
                  color: semantic.divider.withValues(alpha: 0.65),
                ),
              ),

              // Non-interactive overlap cluster markers preserving existing keys.
              for (var i = 0; i < layout.clusters.length; i++)
                if (layout.clusters[i].hasOverlap)
                  Positioned(
                    key: CalendarDayScheduleSection.overlapClusterKey(i),
                    left: axisWidth,
                    width: canvasWidth,
                    top: layout.yForMinutes(layout.clusters[i].startMinutes),
                    height: math.max(
                      1.0,
                      layout.yForMinutes(layout.clusters[i].endMinutes) -
                          layout.yForMinutes(layout.clusters[i].startMinutes),
                    ),
                    child: const IgnorePointer(
                      child: SizedBox.expand(),
                    ),
                  ),

              // Event blocks positioned by exact civil start/end time & column.
              for (final gridBlock in layout.blocks)
                _buildPositionedEventBlock(
                  context: context,
                  axisWidth: axisWidth,
                  canvasWidth: canvasWidth,
                  gridBlock: gridBlock,
                  textScale: textScale,
                ),

              // Current local civil time line (today only, non-interactive).
              if (showCurrentTime)
                Positioned(
                  key: CalendarDayHourGrid.currentTimeIndicatorKey,
                  left: axisWidth - 4.0,
                  right: 0,
                  top: math.max(0.0, currentTimeTop - 4.0),
                  child: IgnorePointer(
                    child: Semantics(
                      label:
                          'Current time ${_now.hour.toString().padLeft(2, '0')}:'
                          '${_now.minute.toString().padLeft(2, '0')}',
                      excludeSemantics: true,
                      child: Row(
                        children: [
                          Container(
                            width: 8.0,
                            height: 8.0,
                            decoration: BoxDecoration(
                              color: semantic.error,
                              shape: BoxShape.circle,
                            ),
                          ),
                          Expanded(
                            child: Container(
                              height: 1.5,
                              color: semantic.error,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPositionedEventBlock({
    required BuildContext context,
    required double axisWidth,
    required double canvasWidth,
    required CalendarDayHourGridBlock gridBlock,
    required double textScale,
  }) {
    const double horizontalOuterInset = 4.0;
    const double laneGap = 2.0;

    final laneCount = gridBlock.laneCount;
    final laneIndex = gridBlock.laneIndex;
    final usableWidth = math.max(0.0, canvasWidth - (horizontalOuterInset * 2));
    final totalGaps = laneGap * (laneCount - 1);
    final rawLaneWidth = laneCount > 0
        ? math.max(0.0, (usableWidth - totalGaps) / laneCount)
        : usableWidth;
    final left = axisWidth +
        horizontalOuterInset +
        (laneIndex * (rawLaneWidth + laneGap));

    final event = gridBlock.block.event;
    final occKey = gridBlock.block.occurrence?.occurrenceKey ?? event.id;
    final visualOffset = math.max(0.0, gridBlock.top - gridBlock.hitTop);
    final linkedNotesCount = widget.eventNoteIndex != null
        ? widget.eventNoteIndex!.countForEvent(event.id)
        : (widget.notes != null
            ? CalendarNotesHelper.countNotesForEvent(widget.notes!, event.id)
            : 0);

    final borderRadius = BorderRadius.vertical(
      top: Radius.circular(
        gridBlock.startsAtMidnight ? 0 : SharedDesignTokens.radiusSm,
      ),
      bottom: Radius.circular(
        gridBlock.spansToMidnight ? 0 : SharedDesignTokens.radiusSm,
      ),
    );

    final timeLabel = _formatTimeLabel(gridBlock);
    final hasRecurrence = event.recurrence != null &&
        event.recurrence!.trim().isNotEmpty &&
        event.recurrence!.trim().toLowerCase() != 'none';
    final hasLocation =
        event.location != null && event.location!.trim().isNotEmpty;

    final semanticParts = <String>[
      event.title,
      timeLabel,
      calendarCategoryLabel(event.category),
      if (gridBlock.block.multiDay.isMultiDay &&
          gridBlock.block.multiDay.dayProgressLabel != null)
        gridBlock.block.multiDay.dayProgressLabel!,
      if (gridBlock.overlaps) 'Overlaps with ${gridBlock.laneCount - 1} other '
          '${gridBlock.laneCount - 1 == 1 ? 'event' : 'events'}',
      if (hasLocation) 'Location ${event.location!.trim()}',
      if (hasRecurrence) 'Repeats ${event.recurrence!.trim()}',
      if (event.hasReminder) 'Reminder enabled',
      if (linkedNotesCount > 0)
        '$linkedNotesCount linked ${linkedNotesCount == 1 ? 'note' : 'notes'}',
    ];

    return Positioned(
      key: CalendarDayHourGrid.eventBlockKey(occKey),
      left: left,
      width: rawLaneWidth,
      top: gridBlock.hitTop,
      height: gridBlock.hitHeight,
      child: Semantics(
        button: true,
        label: semanticParts.join(', '),
        excludeSemantics: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: borderRadius,
            onTap: () => widget.onEditEvent(event),
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: EdgeInsets.only(top: visualOffset),
                child: SizedBox(
                  height: gridBlock.height,
                  width: double.infinity,
                  child: _DayHourGridEventVisual(
                    gridBlock: gridBlock,
                    laneWidth: rawLaneWidth,
                    timeLabel: timeLabel,
                    borderRadius: borderRadius,
                    textScale: textScale,
                    hasRecurrence: hasRecurrence,
                    hasLocation: hasLocation,
                    linkedNotesCount: linkedNotesCount,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _formatTimeLabel(CalendarDayHourGridBlock gridBlock) {
    final block = gridBlock.block;
    final multiDay = block.multiDay;
    if (multiDay.isMultiDay) {
      if (gridBlock.spansToMidnight) {
        return 'Starts ${block.startLabel} · Cont.';
      }
      if (gridBlock.startsAtMidnight) {
        return '00:00 – ${block.endLabel ?? ''}';
      }
      return multiDay.contextTimeLabel;
    }
    if (block.endLabel != null) {
      return '${block.startLabel} – ${block.endLabel}';
    }
    return block.startLabel;
  }
}

class _DayHourGridEventVisual extends StatelessWidget {
  final CalendarDayHourGridBlock gridBlock;
  final double laneWidth;
  final String timeLabel;
  final BorderRadius borderRadius;
  final double textScale;
  final bool hasRecurrence;
  final bool hasLocation;
  final int linkedNotesCount;

  const _DayHourGridEventVisual({
    required this.gridBlock,
    required this.laneWidth,
    required this.timeLabel,
    required this.borderRadius,
    required this.textScale,
    required this.hasRecurrence,
    required this.hasLocation,
    required this.linkedNotesCount,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final event = gridBlock.block.event;
    final accent = calendarCategoryAccentColor(context, event.category);
    final multiDay = gridBlock.block.multiDay;
    final compactWidth = laneWidth < 104.0;
    final clampedScale = textScale.clamp(1.0, 2.0);
    final showSecondLine =
        gridBlock.height >= (32.0 * clampedScale) + 8.0 && laneWidth >= 60.0;
    final showMetaLine =
        gridBlock.height >= (54.0 * clampedScale) + 10.0 &&
            laneWidth >= 104.0 &&
            (hasLocation ||
                hasRecurrence ||
                event.hasReminder ||
                linkedNotesCount > 0 ||
                multiDay.isMultiDay);

    final bgColor = accent.withValues(alpha: isDark ? 0.24 : 0.13);
    final borderColor = gridBlock.overlaps
        ? semantic.warning.withValues(alpha: isDark ? 0.65 : 0.55)
        : accent.withValues(alpha: isDark ? 0.5 : 0.32);

    return ClipRRect(
      borderRadius: borderRadius,
      child: Container(
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: borderRadius,
          border: Border.all(color: borderColor, width: 0.75),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 3.5, color: accent),
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compactWidth ? 4.0 : 6.0,
                  vertical: gridBlock.isShort ? 2.0 : 4.0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: gridBlock.isShort
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  mainAxisSize: MainAxisSize.max,
                  children: [
                    if (showSecondLine) ...[
                      Flexible(
                        child: Text(
                          event.title,
                          maxLines:
                              gridBlock.height >= (52.0 * clampedScale) + 28.0
                                  ? 2
                                  : 1,
                          overflow: TextOverflow.ellipsis,
                          style: DaywellTypography.caption1(
                            color: semantic.textPrimary,
                          ).copyWith(
                            fontWeight: FontWeight.w700,
                            height: 1.15,
                          ),
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        timeLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DaywellTypography.caption2(
                          color: semantic.textSecondary,
                        ).copyWith(
                          fontWeight: FontWeight.w600,
                          height: 1.1,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ] else
                      Flexible(
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                event.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: DaywellTypography.caption2(
                                  color: semantic.textPrimary,
                                ).copyWith(
                                  fontWeight: FontWeight.w700,
                                  height: 1.1,
                                ),
                              ),
                            ),
                            if (!compactWidth && laneWidth >= 140.0) ...[
                              const SizedBox(width: 4),
                              Text(
                                gridBlock.block.startLabel,
                                maxLines: 1,
                                style: DaywellTypography.caption2(
                                  color: semantic.textSecondary,
                                ).copyWith(
                                  fontWeight: FontWeight.w500,
                                  height: 1.1,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    if (showMetaLine) ...[
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: 6,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (multiDay.isMultiDay &&
                              multiDay.dayProgressLabel != null)
                            Text(
                              multiDay.dayProgressLabel!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DaywellTypography.caption2(
                                color: semantic.textSecondary,
                              ),
                            ),
                          if (hasLocation)
                            Icon(
                              Icons.location_on_outlined,
                              size: 12,
                              color: semantic.textMuted,
                            ),
                          if (hasRecurrence)
                            Icon(
                              Icons.repeat,
                              size: 12,
                              color: semantic.success,
                            ),
                          if (event.hasReminder)
                            Icon(
                              Icons.notifications_active_outlined,
                              size: 12,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          if (linkedNotesCount > 0)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.note_alt_outlined,
                                  size: 12,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  '$linkedNotesCount',
                                  style: DaywellTypography.caption2(
                                    color:
                                        Theme.of(context).colorScheme.primary,
                                  ).copyWith(fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
