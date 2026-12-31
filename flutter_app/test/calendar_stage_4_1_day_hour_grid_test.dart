import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/calendar/calendar_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/calendar/calendar_contracts.dart';
import 'package:personal_management_app/domain/calendar/calendar_models.dart';
import 'package:personal_management_app/ui/screens/calendar_view.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_day_hour_grid.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_day_timeline_helper.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_workspace_content.dart';

class _InMemoryCalendarRepository implements ICalendarRepository {
  final List<CalendarEventEntity> _events;

  _InMemoryCalendarRepository([List<CalendarEventEntity>? seed])
      : _events = List<CalendarEventEntity>.from(seed ?? const []);

  @override
  Future<List<CalendarEventEntity>> getEvents({
    String? dateIso,
    String? category,
  }) async {
    return List<CalendarEventEntity>.from(_events);
  }

  @override
  Future<CalendarEventEntity?> getEventById(String id) async {
    for (final evt in _events) {
      if (evt.id == id) return evt;
    }
    return null;
  }

  @override
  Future<CalendarEventEntity> createEvent(CalendarEventEntity event) async {
    _events.add(event);
    return event;
  }

  @override
  Future<CalendarEventEntity> updateEvent(CalendarEventEntity event) async {
    final idx = _events.indexWhere((e) => e.id == event.id);
    if (idx >= 0) {
      _events[idx] = event;
    } else {
      _events.add(event);
    }
    return event;
  }

  @override
  Future<void> deleteEvent(String id) async {
    _events.removeWhere((e) => e.id == id);
  }
}

CalendarEventEntity _evt({
  required String id,
  required String title,
  required String dateIso,
  String? endDateIso,
  String? startTime,
  String? endTime,
  bool isAllDay = false,
  String category = 'work',
  String? location,
  String? recurrence,
  bool hasReminder = false,
}) {
  return CalendarEventEntity(
    id: id,
    title: title,
    dateIso: dateIso,
    endDateIso: endDateIso,
    startTime: startTime,
    endTime: endTime,
    isAllDay: isAllDay,
    category: category,
    location: location,
    recurrence: recurrence,
    hasReminder: hasReminder,
  );
}

void main() {
  group('Stage 4.1 — Group A: Time positioning & multi-day geometry', () {
    test(
      '1. Maps on-hour, off-hour, durations, short events, and late-night events proportionally within 24h bounds',
      () {
        final day = CalendarDate(year: 2026, month: 6, day: 15);
        final iso = day.toIsoString();
        final timeline = CalendarDayTimelineHelper.buildDayTimeline(
          dayEvents: [
            _evt(
              id: 'on-hour',
              title: 'On Hour',
              dateIso: iso,
              startTime: '09:00',
              endTime: '10:00',
            ),
            _evt(
              id: 'off-hour',
              title: 'Off Hour',
              dateIso: iso,
              startTime: '11:30',
              endTime: '13:00',
            ),
            _evt(
              id: 'short',
              title: 'Quick Ping',
              dateIso: iso,
              startTime: '15:00',
              endTime: '15:15',
            ),
            _evt(
              id: 'late',
              title: 'Late Check',
              dateIso: iso,
              startTime: '23:45',
              endTime: '23:59',
            ),
          ],
          date: day,
        );
        final layout = CalendarDayHourGridLayout.fromTimeline(timeline);
        expect(layout.totalHeight,
            24 * CalendarDayHourGridLayout.defaultHourHeight);
        expect(layout.blocks.length, 4);

        final onHour = layout.blocks[0];
        expect(onHour.top, closeTo(9 * layout.hourHeight, 0.001));
        expect(onHour.height, closeTo(layout.hourHeight, 0.001));
        expect(onHour.hitHeight, greaterThanOrEqualTo(48.0));

        final offHour = layout.blocks[1];
        expect(offHour.top, closeTo(11.5 * layout.hourHeight, 0.001));
        expect(offHour.height, closeTo(1.5 * layout.hourHeight, 0.001));

        final short = layout.blocks[2];
        expect(short.isShort, isTrue);
        expect(
          short.height,
          closeTo(CalendarDayHourGridLayout.minVisualBlockHeight, 0.001),
        );
        expect(
          short.hitHeight,
          closeTo(CalendarDayHourGridLayout.minTouchTargetHeight, 0.001),
        );

        final late = layout.blocks[3];
        expect(late.top + late.height, lessThanOrEqualTo(layout.totalHeight));
        expect(late.hitTop + late.hitHeight,
            lessThanOrEqualTo(layout.totalHeight));
      },
    );

    test(
      '2. Handles midnight-crossing multi-day events, all-day/date-only events, and Ethiopian date identity without shifting',
      () {
        final pagume5 = CalendarDate.fromEthiopian(2018, 13, 5);
        final meskerem1 = pagume5.addDays(1);
        final endDay = meskerem1.addDays(1);

        final overnight = _evt(
          id: 'overnight',
          title: 'Overnight Deploy',
          dateIso: pagume5.toIsoString(),
          endDateIso: meskerem1.toIsoString(),
          startTime: '22:30',
          endTime: '02:00',
        );
        final multiMiddle = _evt(
          id: 'multi-3',
          title: 'Conference',
          dateIso: pagume5.toIsoString(),
          endDateIso: endDay.toIsoString(),
          startTime: '09:00',
          endTime: '17:00',
        );
        final dateOnly = _evt(
          id: 'date-only',
          title: 'Holiday Prep',
          dateIso: pagume5.toIsoString(),
        );
        final explicitAllDay = _evt(
          id: 'all-day',
          title: 'Enkutatash Eve',
          dateIso: pagume5.toIsoString(),
          isAllDay: true,
        );

        // Start day: overnight starts at 22:30 and spans to midnight;
        // date-only and all-day stay in All-Day section (never midnight timed).
        final startLayout = CalendarDayHourGridLayout.fromTimeline(
          CalendarDayTimelineHelper.buildDayTimeline(
            dayEvents: [overnight, dateOnly, explicitAllDay],
            date: pagume5,
          ),
        );
        expect(startLayout.blocks.length, 1);
        expect(startLayout.blocks.single.spansToMidnight, isTrue);
        expect(startLayout.blocks.single.startsAtMidnight, isFalse);
        expect(
          startLayout.blocks.single.top,
          closeTo(22.5 * startLayout.hourHeight, 0.001),
        );
        expect(
          startLayout.blocks.single.top + startLayout.blocks.single.height,
          closeTo(startLayout.totalHeight, 0.001),
        );

        // End day of overnight: starts flush at 00:00 and ends at 02:00.
        // Middle day of 3-day event stays in All-Day section.
        final midTl = CalendarDayTimelineHelper.buildDayTimeline(
          dayEvents: [overnight, multiMiddle],
          date: meskerem1,
        );
        expect(midTl.allDayEvents.map((e) => e.id), ['multi-3']);
        final midLayout = CalendarDayHourGridLayout.fromTimeline(midTl);
        expect(midLayout.blocks.single.startsAtMidnight, isTrue);
        expect(midLayout.blocks.single.spansToMidnight, isFalse);
        expect(midLayout.blocks.single.top, 0.0);
        expect(
          midLayout.blocks.single.height,
          closeTo(2.0 * midLayout.hourHeight, 0.001),
        );

        // Initial scroll offset never uses current time for non-current dates.
        final emptyLayout = CalendarDayHourGridLayout.fromTimeline(
          CalendarDayTimelineHelper.buildDayTimeline(
            dayEvents: const [],
            date: pagume5,
          ),
        );
        expect(
          emptyLayout.resolveInitialScrollOffset(
            selectedDate: pagume5,
            today: meskerem1,
            hasAllDayEvents: false,
            currentTimeMinutes: 20 * 60,
          ),
          closeTo(
            CalendarDayHourGridLayout.defaultFocusHour *
                    emptyLayout.hourHeight -
                36.0,
            0.001,
          ),
        );
        // When all-day events exist, stay at top so they remain visible.
        expect(
          startLayout.resolveInitialScrollOffset(
            selectedDate: pagume5,
            today: pagume5,
            hasAllDayEvents: true,
            currentTimeMinutes: 14 * 60,
          ),
          0.0,
        );
      },
    );
  });

  group('Stage 4.1 — Group B: Deterministic overlap column allocation', () {
    test(
      '3. Packs 2-way, 3-way, nested, partial, adjacent, and non-overlapping intervals stably',
      () {
        final day = CalendarDate(year: 2026, month: 6, day: 15);
        final iso = day.toIsoString();
        final timeline = CalendarDayTimelineHelper.buildDayTimeline(
          dayEvents: [
            // Adjacent touching boundaries -> must NOT overlap.
            _evt(
              id: 'adj-1',
              title: 'Alpha',
              dateIso: iso,
              startTime: '08:00',
              endTime: '09:00',
            ),
            _evt(
              id: 'adj-2',
              title: 'Beta',
              dateIso: iso,
              startTime: '09:00',
              endTime: '10:00',
            ),
            // Nested intervals: 10:00-13:00 wraps 10:30-11:30 and 12:00-12:30.
            // Reuses lane 1 -> laneCount == 2 (not 3).
            _evt(
              id: 'nest-outer',
              title: 'Outer',
              dateIso: iso,
              startTime: '10:00',
              endTime: '13:00',
            ),
            _evt(
              id: 'nest-inner-a',
              title: 'Inner A',
              dateIso: iso,
              startTime: '10:30',
              endTime: '11:30',
            ),
            _evt(
              id: 'nest-inner-b',
              title: 'Inner B',
              dateIso: iso,
              startTime: '12:00',
              endTime: '12:30',
            ),
            // 3 simultaneous overlapping events -> laneCount == 3.
            _evt(
              id: 'tri-1',
              title: 'Tri 1',
              dateIso: iso,
              startTime: '15:00',
              endTime: '16:30',
            ),
            _evt(
              id: 'tri-2',
              title: 'Tri 2',
              dateIso: iso,
              startTime: '15:15',
              endTime: '16:00',
            ),
            _evt(
              id: 'tri-3',
              title: 'Tri 3',
              dateIso: iso,
              startTime: '15:30',
              endTime: '17:00',
            ),
          ],
          date: day,
        );

        final layout = CalendarDayHourGridLayout.fromTimeline(timeline);
        expect(layout.overlapClusterCount, 2);

        // Adjacent non-overlapping events receive full 100% width.
        expect(layout.blocks[0].widthFraction, 1.0);
        expect(layout.blocks[1].widthFraction, 1.0);

        // Nested cluster reuses lane 1 cleanly.
        final nestedOuter = layout.blocks[2];
        final nestedA = layout.blocks[3];
        final nestedB = layout.blocks[4];
        expect(nestedOuter.laneCount, 2);
        expect(nestedOuter.laneIndex, 0);
        expect(nestedA.laneIndex, 1);
        expect(nestedB.laneIndex, 1);

        // 3 simultaneous events use 3 distinct equal columns.
        final tri1 = layout.blocks[5];
        final tri2 = layout.blocks[6];
        final tri3 = layout.blocks[7];
        expect(tri1.laneCount, 3);
        expect({tri1.laneIndex, tri2.laneIndex, tri3.laneIndex}, {0, 1, 2});
        expect(tri1.widthFraction, closeTo(1.0 / 3.0, 0.0001));
      },
    );
  });

  group('Stage 4.1 — Group C: Recurrence projection', () {
    test(
      '4. Projects recurring single-day and multi-day occurrences onto the selected day without duplicates',
      () {
        final anchor = CalendarDate(year: 2026, month: 6, day: 1);
        final selected = CalendarDate(year: 2026, month: 6, day: 15);
        final weekly = _evt(
          id: 'rec-weekly',
          title: 'Weekly Standup',
          dateIso: anchor.toIsoString(),
          startTime: '09:30',
          endTime: '10:00',
          recurrence: 'weekly',
        );
        final multiDaily = _evt(
          id: 'rec-multi-daily',
          title: 'On-Call Shift',
          dateIso: CalendarDate(year: 2026, month: 6, day: 14).toIsoString(),
          endDateIso: CalendarDate(year: 2026, month: 6, day: 15).toIsoString(),
          startTime: '20:00',
          endTime: '06:00',
          recurrence: 'daily',
        );

        final occurrences = <CalendarEventOccurrence>[
          ...weekly.occurrencesOn(selected),
          ...multiDaily.occurrencesOn(selected),
        ];
        final timeline =
            CalendarDayTimelineHelper.buildDayTimelineForOccurrences(
          dayOccurrences: occurrences,
          date: selected,
        );
        final layout = CalendarDayHourGridLayout.fromTimeline(timeline);

        // Weekly standup at 09:30-10:00, plus both overlapping on-call shifts
        // (ending 06:00 today from June 14, and starting 20:00 today).
        expect(layout.blocks.length, 3);
        expect(
          layout.blocks.map((b) => b.block.event.id).toSet(),
          {'rec-weekly', 'rec-multi-daily'},
        );
        expect(layout.blocks.any((b) => b.startsAtMidnight), isTrue);
        expect(layout.blocks.any((b) => b.spansToMidnight), isTrue);
      },
    );
  });

  group(
      'Stage 4.1 — Group D & E: Widget, interaction, current time & accessibility',
      () {
    testWidgets(
      '5. Renders current-time line on today only, handles event taps, and supports vertical scroll without accidental swipe paging',
      (WidgetTester tester) async {
        final today = CalendarDate(year: 2026, month: 6, day: 15);
        final otherDay = today.addDays(1);
        final iso = today.toIsoString();
        CalendarEventEntity? tapped;

        final ev = _evt(
          id: 'tap-1',
          title: 'Architecture Review',
          dateIso: iso,
          startTime: '10:00',
          endTime: '11:30',
          location: 'Room A',
          hasReminder: true,
        );
        final layout = CalendarDayHourGridLayout.fromTimeline(
          CalendarDayTimelineHelper.buildDayTimeline(
            dayEvents: [ev],
            date: today,
          ),
        );

        // Viewing today shows the current-time indicator.
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: SingleChildScrollView(
                child: CalendarDayHourGrid(
                  selectedDate: today,
                  today: today,
                  layout: layout,
                  currentTimeOverride: LocalDateTime(
                    date: today,
                    hour: 11,
                    minute: 15,
                  ),
                  onEditEvent: (event) => tapped = event,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(CalendarDayHourGrid.currentTimeIndicatorKey),
          findsOneWidget,
        );

        // Tapping event block opens the edit callback.
        await tester.tap(find.text('Architecture Review'));
        await tester.pumpAndSettle();
        expect(tapped?.id, 'tap-1');

        // Viewing a non-current day hides the current-time indicator.
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: SingleChildScrollView(
                child: CalendarDayHourGrid(
                  selectedDate: otherDay,
                  today: today,
                  layout: layout,
                  currentTimeOverride: LocalDateTime(
                    date: today,
                    hour: 11,
                    minute: 15,
                  ),
                  onEditEvent: (event) => tapped = event,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(CalendarDayHourGrid.currentTimeIndicatorKey),
          findsNothing,
        );

        // Inside full CalendarView, vertical scrolling does not trigger day swipe.
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository([ev]),
          initialState: CalendarModuleState(
            selectedCalendarDate: today,
            viewMode: 'day',
          ),
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 800),
                disableAnimations: true,
              ),
              child: CalendarView(calendarController: ctrl),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final gridScroll = find.byType(Scrollable).first;
        await tester.drag(gridScroll, const Offset(0, -260));
        await tester.pumpAndSettle();
        expect(ctrl.state.selectedCalendarDate, today);

        // Horizontal swipe still steps the Day view forward cleanly.
        await tester.fling(
          find.byKey(CalendarWorkspaceContent.bodySwipePagerKey),
          const Offset(-280, 0),
          900,
        );
        await tester.pumpAndSettle();
        expect(ctrl.state.selectedCalendarDate, today.addDays(1));
      },
    );

    testWidgets(
      '6. Renders 3 overlapping events cleanly at 320dp & 360dp with 1.8x textScale across Light and Dark themes with >=48dp targets',
      (WidgetTester tester) async {
        final handle = tester.ensureSemantics();
        addTearDown(() => tester.binding.setSurfaceSize(null));
        try {
          final day = CalendarDate(year: 2026, month: 6, day: 15);
          final iso = day.toIsoString();
          final events = [
            _evt(
              id: 'e1',
              title: 'Sprint Planning',
              dateIso: iso,
              startTime: '09:00',
              endTime: '10:30',
            ),
            _evt(
              id: 'e2',
              title: 'Design Critique',
              dateIso: iso,
              startTime: '09:15',
              endTime: '10:15',
              category: 'personal',
            ),
            _evt(
              id: 'e3',
              title: 'Quick Sync',
              dateIso: iso,
              startTime: '09:30',
              endTime: '09:45',
              category: 'finance',
            ),
          ];
          final layout = CalendarDayHourGridLayout.fromTimeline(
            CalendarDayTimelineHelper.buildDayTimeline(
              dayEvents: events,
              date: day,
            ),
          );

          for (final width in <double>[320.0, 360.0]) {
            for (final theme in <ThemeData>[
              DaywellTheme.light,
              DaywellTheme.dark,
            ]) {
              await tester.binding.setSurfaceSize(Size(width, 820));
              await tester.pumpWidget(
                MaterialApp(
                  theme: theme,
                  home: MediaQuery(
                    data: MediaQueryData(
                      size: Size(width, 820),
                      textScaler: const TextScaler.linear(1.8),
                    ),
                    child: Scaffold(
                      body: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: CalendarDayHourGrid(
                          selectedDate: day,
                          today: day.addDays(2),
                          layout: layout,
                          onEditEvent: (_) {},
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pumpAndSettle();

              expect(tester.takeException(), isNull);
              for (final b in layout.blocks) {
                final occKey =
                    b.block.occurrence?.occurrenceKey ?? b.block.event.id;
                final blockSize = tester.getSize(
                  find.byKey(CalendarDayHourGrid.eventBlockKey(occKey)),
                );
                expect(blockSize.height, greaterThanOrEqualTo(48.0));
              }
            }
          }
        } finally {
          handle.dispose();
        }
      },
    );
  });
}
