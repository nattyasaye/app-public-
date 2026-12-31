import 'package:flutter/material.dart';

import '../../../domain/calendar/calendar_view_helpers.dart';
import '../../../domain/daily_rhythm/daily_rhythm_workflows.dart';
import '../daily_rhythm_dashboard_widgets.dart';
import '../../../core/theme/daywell_theme.dart';

/// Compact dot and multi-day bar indicators rendered inside Month grid cells
/// and compact Week strip cells.
class CalendarCellIndicators extends StatelessWidget {
  final DailyRhythmCalendarDayInspection? cellRhythm;
  final bool isSelected;
  final MonthCellEventIndicators eventIndicators;
  final bool hasStoredTasks;
  final bool hasProjectedTasks;
  final bool hasLinkedNotes;
  final Color fgColor;

  const CalendarCellIndicators({
    super.key,
    required this.cellRhythm,
    required this.isSelected,
    required this.eventIndicators,
    required this.hasStoredTasks,
    required this.hasProjectedTasks,
    this.hasLinkedNotes = false,
    required this.fgColor,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    final colorScheme = Theme.of(context).colorScheme;
    final rhythm = cellRhythm;
    DailyRhythmCalendarDayInspection? visibleRhythm;
    if (rhythm != null && DailyRhythmCalendarCellMarker.shouldDisplay(rhythm)) {
      visibleRhythm = rhythm;
    }
    final bool hasDots = eventIndicators.hasSingleDayEvents ||
        hasStoredTasks ||
        hasProjectedTasks ||
        hasLinkedNotes;
    final bool hasIndicators =
        visibleRhythm != null || eventIndicators.hasMultiDayEvents || hasDots;

    if (!hasIndicators) {
      return const SizedBox(height: 10);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (eventIndicators.hasMultiDayEvents)
          Container(
            height: 3,
            margin: EdgeInsets.only(
              left: eventIndicators.multiDayContinuesFromPrev ? 0 : 4,
              right: eventIndicators.multiDayContinuesToNext ? 0 : 4,
              bottom: 2,
            ),
            decoration: BoxDecoration(
              color: isSelected ? semantic.warning : colorScheme.primary,
              borderRadius: BorderRadius.horizontal(
                left: Radius.circular(
                  eventIndicators.multiDayContinuesFromPrev ? 0 : 2,
                ),
                right: Radius.circular(
                  eventIndicators.multiDayContinuesToNext ? 0 : 2,
                ),
              ),
            ),
          ),
        if (visibleRhythm != null || hasDots)
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (visibleRhythm != null) ...[
                  DailyRhythmCalendarCellMarker(
                    inspection: visibleRhythm,
                    isSelected: isSelected,
                  ),
                  if (hasDots) const SizedBox(width: 2),
                ],
                if (eventIndicators.hasSingleDayEvents)
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(
                      color:
                          isSelected ? semantic.warning : colorScheme.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                if (hasStoredTasks)
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(
                      color: isSelected ? fgColor : semantic.info,
                      shape: BoxShape.circle,
                    ),
                  )
                else if (hasProjectedTasks)
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(
                      color: isSelected ? fgColor : semantic.transfer,
                      shape: BoxShape.circle,
                    ),
                  ),
                if (hasLinkedNotes)
                  Container(
                    key: const ValueKey<String>('calendar_cell_note_indicator'),
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(1.5),
                      border: Border.all(
                        color: isSelected ? fgColor : semantic.textSecondary,
                        width: 1.2,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
