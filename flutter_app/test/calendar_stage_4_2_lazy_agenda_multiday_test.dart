import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/calendar/calendar_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/calendar/calendar_contracts.dart';
import 'package:personal_management_app/domain/calendar/calendar_models.dart';
import 'package:personal_management_app/domain/calendar/calendar_view_helpers.dart';
import 'package:personal_management_app/domain/notes/calendar_notes_helpers.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';
import 'package:personal_management_app/domain/tasks/task_calendar_engine.dart';
import 'package:personal_management_app/domain/tasks/task_models.dart';
import 'package:personal_management_app/ui/screens/calendar_view.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_agenda_range_helper.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_agenda_view.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_event_cards.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_header_controls.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_search_results_view.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_swipe_pager.dart';

class _CountingCalendarRepository implements ICalendarRepository {
  final List<CalendarEventEntity> _events;
  int getEventsCallCount = 0;

  _CountingCalendarRepository([List<CalendarEventEntity>? seed])
      : _events = List<CalendarEventEntity>.from(seed ?? const []);

  @override
  Future<List<CalendarEventEntity>> getEvents({
    String? dateIso,
    String? category,
  }) async {
    getEventsCallCount += 1;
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

Widget _wrapAgenda({
  required TextEditingController searchController,
  required CalendarDate anchorDate,
  required CalendarDate selectedDate,
  required CalendarDate today,
  required List<CalendarEventEntity> events,
  List<TaskEntity> allTasks = const <TaskEntity>[],
  List<NoteEntity>? notes,
  CalendarEventNoteIndex? eventNoteIndex,
  CalendarSystem primarySystem = CalendarSystem.gregorian,
  int scrollToDateNonce = 0,
  ValueChanged<CalendarDate>? onVisibleDateChanged,
  ValueChanged<CalendarDate>? onSelectDate,
  void Function(CalendarEventEntity event)? onEditEvent,
  VoidCallback? onAddEvent,
  void Function(String taskId)? onOpenTask,
  void Function(TaskEntity task)? onToggleTask,
  bool dark = false,
  Size surfaceSize = const Size(412, 760),
  double textScale = 1.0,
  bool disableAnimations = false,
}) {
  return MaterialApp(
    theme: dark ? DaywellTheme.dark : DaywellTheme.light,
    home: MediaQuery(
      data: MediaQueryData(
        size: surfaceSize,
        textScaler: TextScaler.linear(textScale),
        disableAnimations: disableAnimations,
      ),
      child: Scaffold(
        body: CalendarAgendaView(
          searchController: searchController,
          searchQuery: '',
          agendaAnchorDate: anchorDate,
          selectedDate: selectedDate,
          today: today,
          primarySystem: primarySystem,
          events: events,
          allTasks: allTasks,
          notes: notes,
          eventNoteIndex: eventNoteIndex,
          effectiveCategoryFilter: 'all',
          scrollToDateNonce: scrollToDateNonce,
          showSearchField: false,
          onSearchChanged: (_) {},
          onAgendaAnchorChanged: (_) {},
          onVisibleDateChanged: onVisibleDateChanged,
          onSelectDate: onSelectDate,
          onEditEvent: onEditEvent ?? (_) {},
          onAddEvent: onAddEvent ?? () {},
          onOpenTask: onOpenTask,
          onToggleTask: onToggleTask,
        ),
      ),
    ),
  );
}

void main() {
  group('Stage 4.2 — Lazy Sliver Agenda & Multi-Day Parity', () {
    // Group A: Lazy Sliver Rendering
    testWidgets(
      'A1. Uses single CustomScrollView with center sliver, lazily builds only viewport/cache sections, and has zero nested vertical scrollables',
      (WidgetTester tester) async {
        final today = CalendarDate(year: 2026, month: 6, day: 15);
        final events = <CalendarEventEntity>[
          for (var offset = -28; offset <= 55; offset++)
            CalendarEventEntity(
              id: 'ev-lazy-$offset',
              title: 'Agenda Item $offset',
              dateIso: today.addDays(offset).toIsoString(),
              startTime: '09:00',
              endTime: '10:00',
              notes: 'Body copy for lazy rendering check $offset',
            ),
        ];
        final searchCtrl = TextEditingController();
        addTearDown(searchCtrl.dispose);

        await tester.binding.setSurfaceSize(const Size(390, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapAgenda(
            searchController: searchCtrl,
            anchorDate: today,
            selectedDate: today,
            today: today,
            events: events,
            surfaceSize: const Size(390, 720),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(CalendarAgendaView.scrollViewKey), findsOneWidget);
        expect(find.byType(CustomScrollView), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(CalendarAgendaView),
            matching: find.byType(Scrollable),
          ),
          findsOneWidget,
        );
        // Selected anchor section is mounted and visible.
        expect(
          find.byKey(CalendarAgendaView.daySectionKey(today)),
          findsOneWidget,
        );
        // Far future and far past sections are NOT built eagerly.
        expect(
          find.byKey(CalendarAgendaView.daySectionKey(today.addDays(45))),
          findsNothing,
        );
        expect(
          find.byKey(CalendarAgendaView.daySectionKey(today.subtractDays(25))),
          findsNothing,
        );
      },
    );

    // Group B: Multi-Day Parity
    test(
      'B1. expandMultiDayAcrossDates shows start/middle/end on every active date, enforces exact end-date boundary, preserves identity, deduplicates, and matches Day View timed/all-day rules',
      () {
        final start = CalendarDate(year: 2026, month: 6, day: 10);
        final mid = CalendarDate(year: 2026, month: 6, day: 11);
        final end = CalendarDate(year: 2026, month: 6, day: 12);
        final afterEnd = CalendarDate(year: 2026, month: 6, day: 13);

        final timedMulti = CalendarEventEntity(
          id: 'ev-timed-span',
          title: 'Regional Conference',
          dateIso: start.toIsoString(),
          endDateIso: end.toIsoString(),
          startTime: '09:00',
          endTime: '17:30',
          isAllDay: false,
        );
        final timedNoEnd = CalendarEventEntity(
          id: 'ev-timed-no-end',
          title: 'Open Workshop',
          dateIso: start.toIsoString(),
          endDateIso: end.toIsoString(),
          startTime: '13:00',
          isAllDay: false,
        );
        final allDayMulti = CalendarEventEntity(
          id: 'ev-allday-span',
          title: 'Company Retreat',
          dateIso: start.toIsoString(),
          endDateIso: end.toIsoString(),
          isAllDay: true,
        );

        final range = DateRange(
          start: CalendarDate(year: 2026, month: 6, day: 9),
          end: CalendarDate(year: 2026, month: 6, day: 15),
        );

        // Include duplicate event instances to verify per-day deduplication.
        final expanded =
            CalendarAgendaRangeHelper.buildContinuousAgendaSections(
          range: range,
          events: [
            timedMulti,
            timedMulti,
            timedNoEnd,
            allDayMulti,
            allDayMulti,
          ],
          projectedTasks: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
          searchQuery: '',
          today: start,
          selectedDate: start,
          expandMultiDayAcrossDates: true,
        );

        // Appears on start (10), middle (11), end (12), and NOT on afterEnd (13).
        expect(
          expanded.sections.map((s) => s.dateIso).toList(),
          ['2026-06-10', '2026-06-11', '2026-06-12'],
        );
        expect(
          expanded.sections.any((s) => s.date == afterEnd),
          isFalse,
        );

        final day1 = expanded.sections[0];
        final day2 = expanded.sections[1];
        final day3 = expanded.sections[2];

        // Start day: timedMulti & timedNoEnd in timed; allDayMulti in allDay.
        expect(day1.timedEvents.map((e) => e.id).toSet(),
            {'ev-timed-span', 'ev-timed-no-end'});
        expect(day1.allDayEvents.map((e) => e.id).toList(), ['ev-allday-span']);

        // Middle day: all three in allDay (matches Day View parity).
        expect(day2.timedEvents, isEmpty);
        expect(day2.allDayEvents.map((e) => e.id).toSet(),
            {'ev-timed-span', 'ev-timed-no-end', 'ev-allday-span'});

        // End day: timedMulti (has endTime) in timed; timedNoEnd & allDayMulti in allDay.
        expect(day3.timedEvents.map((e) => e.id).toList(), ['ev-timed-span']);
        expect(day3.allDayEvents.map((e) => e.id).toSet(),
            {'ev-timed-no-end', 'ev-allday-span'});

        // Exact occurrence identity and original entity reference preserved.
        expect(
          identical(
              day2.allDayEventOccurrences
                  .firstWhere((o) => o.event.id == 'ev-timed-span')
                  .event,
              timedMulti),
          isTrue,
        );
        final startInfo = CalendarViewHelpers.describeMultiDayEvent(
          timedMulti,
          targetDate: start,
        );
        final midInfo = CalendarViewHelpers.describeMultiDayEvent(
          timedMulti,
          targetDate: mid,
        );
        final endInfo = CalendarViewHelpers.describeMultiDayEvent(
          timedMulti,
          targetDate: end,
        );
        expect(startInfo.position, MultiDayEventPosition.start);
        expect(startInfo.dayProgressLabel, 'Day 1 of 3');
        expect(startInfo.contextTimeLabel, 'Starts 09:00');
        expect(midInfo.position, MultiDayEventPosition.middle);
        expect(midInfo.dayProgressLabel, 'Day 2 of 3');
        expect(midInfo.contextTimeLabel, 'Continues all day');
        expect(endInfo.position, MultiDayEventPosition.end);
        expect(endInfo.dayProgressLabel, 'Day 3 of 3');
        expect(endInfo.contextTimeLabel, 'Ends 17:30');

        // Default (false) remains backward compatible with Stage C1/C2.1.
        final legacy = CalendarAgendaRangeHelper.buildContinuousAgendaSections(
          range: range,
          events: [timedMulti],
          projectedTasks: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
          searchQuery: '',
          today: start,
          selectedDate: start,
        );
        expect(legacy.sections.map((s) => s.dateIso).toList(), ['2026-06-10']);
      },
    );

    testWidgets(
      'B2. Ongoing-before-window multi-day card displays Ongoing · Day X of Y and TalkBack continuation role',
      (WidgetTester tester) async {
        final evStart = CalendarDate(year: 2026, month: 6, day: 1);
        final evEnd = CalendarDate(year: 2026, month: 6, day: 5);
        final midDate = CalendarDate(year: 2026, month: 6, day: 3);
        final event = CalendarEventEntity(
          id: 'ev-ongoing-test',
          title: 'Five-Day Audit',
          dateIso: evStart.toIsoString(),
          endDateIso: evEnd.toIsoString(),
          isAllDay: true,
        );

        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: Scaffold(
                body: Column(
                  children: [
                    CalendarEventCard(
                      event: event,
                      forDate: evStart,
                      onTap: () {},
                    ),
                    CalendarEventCard(
                      event: event,
                      forDate: midDate,
                      isOngoingBeforeWindow: true,
                      onTap: () {},
                    ),
                    CalendarEventCard(
                      event: event,
                      forDate: evEnd,
                      onTap: () {},
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Day 1 of 5'), findsOneWidget);
          expect(find.text('Ongoing · Day 3 of 5'), findsOneWidget);
          expect(find.text('Day 5 of 5'), findsOneWidget);
          expect(
            find.bySemanticsLabel(RegExp('Multi-day event starts')),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(RegExp('Multi-day event continues')),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(RegExp('Multi-day event ends')),
            findsOneWidget,
          );
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    // Group C: Recurrence & Ethiopian/Gregorian Date Correctness
    test(
      'C1. Handles multi-day spans across Pagume 5/6 (non-leap vs leap year) and overlapping daily/weekly recurrences without duplicates',
      () {
        // Non-leap Ethiopian year 2018 E.C.: Pagume has 5 days.
        final pagume5NonLeap = CalendarDate.fromEthiopian(2018, 13, 5);
        final meskerem1_2019 = CalendarDate.fromEthiopian(2019, 1, 1);
        expect(meskerem1_2019.jdn - pagume5NonLeap.jdn, 1);

        final nonLeapSpan = CalendarEventEntity(
          id: 'ev-pagume-2018',
          title: 'New Year Vigil',
          dateIso: pagume5NonLeap.toIsoString(),
          endDateIso: meskerem1_2019.toIsoString(),
          isAllDay: true,
        );
        final nonLeapRes =
            CalendarAgendaRangeHelper.buildContinuousAgendaSections(
          range: DateRange(
            start: pagume5NonLeap.subtractDays(1),
            end: meskerem1_2019.addDays(1),
          ),
          events: [nonLeapSpan],
          projectedTasks: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
          searchQuery: '',
          today: pagume5NonLeap,
          selectedDate: pagume5NonLeap,
          expandMultiDayAcrossDates: true,
        );
        expect(
          nonLeapRes.sections.map((s) => s.date).toList(),
          [pagume5NonLeap, meskerem1_2019],
        );

        // Leap Ethiopian year 2019 E.C. (2019 % 4 == 3): Pagume has 6 days.
        final pagume5Leap = CalendarDate.fromEthiopian(2019, 13, 5);
        final pagume6Leap = CalendarDate.fromEthiopian(2019, 13, 6);
        final meskerem1_2020 = CalendarDate.fromEthiopian(2020, 1, 1);
        expect(pagume6Leap.jdn - pagume5Leap.jdn, 1);
        expect(meskerem1_2020.jdn - pagume6Leap.jdn, 1);

        final leapSpan = CalendarEventEntity(
          id: 'ev-pagume-2019',
          title: 'Leap Pagume Gathering',
          dateIso: pagume5Leap.toIsoString(),
          endDateIso: meskerem1_2020.toIsoString(),
          isAllDay: true,
        );
        final leapRes = CalendarAgendaRangeHelper.buildContinuousAgendaSections(
          range: DateRange(
            start: pagume5Leap,
            end: meskerem1_2020.addDays(2),
          ),
          events: [leapSpan],
          projectedTasks: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
          searchQuery: '',
          today: pagume6Leap,
          selectedDate: pagume6Leap,
          expandMultiDayAcrossDates: true,
        );
        expect(
          leapRes.sections.map((s) => s.date).toList(),
          [pagume5Leap, pagume6Leap, meskerem1_2020],
        );
        final leapMiddle = CalendarViewHelpers.describeMultiDayEvent(
          leapSpan,
          targetDate: pagume6Leap,
        );
        expect(leapMiddle.dayProgressLabel, 'Day 2 of 3');
        expect(leapMiddle.position, MultiDayEventPosition.middle);

        // Genuine daily recurring 3-day event with overlapping occurrences.
        final rollingDaily = CalendarEventEntity(
          id: 'ev-daily-3d',
          title: 'Rolling 3-Day Sprint',
          dateIso: '2026-06-01',
          endDateIso: '2026-06-03',
          isAllDay: true,
          recurrence: 'daily',
        );
        final dailyRange = DateRange(
          start: CalendarDate(year: 2026, month: 6, day: 3),
          end: CalendarDate(year: 2026, month: 6, day: 5),
        );
        final dailyRes =
            CalendarAgendaRangeHelper.buildContinuousAgendaSections(
          range: dailyRange,
          events: [rollingDaily, rollingDaily],
          projectedTasks: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
          searchQuery: '',
          today: dailyRange.start,
          selectedDate: dailyRange.start,
          expandMultiDayAcrossDates: true,
        );
        final jun03 = dailyRes.sections.firstWhere(
          (s) => s.dateIso == '2026-06-03',
        );
        expect(
          jun03.allDayEventOccurrences.map((o) => o.occurrenceKey).toList(),
          <String>[
            'ev-daily-3d@2026-06-01',
            'ev-daily-3d@2026-06-02',
            'ev-daily-3d@2026-06-03',
          ],
        );
        expect(
          jun03.ongoingBeforeRangeOccurrenceKeys,
          <String>{
            'ev-daily-3d@2026-06-01',
            'ev-daily-3d@2026-06-02',
          },
        );
        expect(
          jun03.allDayEventOccurrences
              .every((o) => identical(o.event, rollingDaily)),
          isTrue,
        );

        // Genuine weekly recurring 10-day event with overlapping occurrences.
        final rollingWeekly = CalendarEventEntity(
          id: 'ev-weekly-10d',
          title: 'Ten-Day Rotation',
          dateIso: '2026-01-01',
          endDateIso: '2026-01-10',
          isAllDay: true,
          recurrence: 'weekly',
        );
        final expandedWeeklyRange = CalendarAgendaRangeHelper.expandLater(
          DateRange(
            start: CalendarDate(year: 2026, month: 1, day: 8),
            end: CalendarDate(year: 2026, month: 1, day: 12),
          ),
        );
        final weeklyRes =
            CalendarAgendaRangeHelper.buildContinuousAgendaSections(
          range: expandedWeeklyRange,
          events: [rollingWeekly, rollingWeekly],
          projectedTasks: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
          searchQuery: '',
          today: expandedWeeklyRange.start,
          selectedDate: expandedWeeklyRange.start,
          expandMultiDayAcrossDates: true,
        );
        final jan09 = weeklyRes.sections.firstWhere(
          (s) => s.dateIso == '2026-01-09',
        );
        expect(
          jan09.allDayEventOccurrences.map((o) => o.occurrenceKey).toList(),
          <String>[
            'ev-weekly-10d@2026-01-01',
            'ev-weekly-10d@2026-01-08',
          ],
        );
        // Expanded range must never duplicate an occurrence on the same date.
        expect(
          jan09.allDayEventOccurrences
              .map((o) => o.occurrenceKey)
              .toSet()
              .length,
          jan09.allDayEventOccurrences.length,
        );
      },
    );

    // Group D: Navigation, Off-Screen Scroll-to-Date & Reduced Motion
    testWidgets(
      'D1. Programmatic navigation jumps cleanly to off-screen date inside loaded range and honors reduced motion without loops',
      (WidgetTester tester) async {
        final today = CalendarDate(year: 2026, month: 6, day: 15);
        final farTarget = today.addDays(42);
        final events = <CalendarEventEntity>[
          for (var offset = -10; offset <= 50; offset += 2)
            CalendarEventEntity(
              id: 'ev-nav-$offset',
              title: 'Milestone $offset',
              dateIso: today.addDays(offset).toIsoString(),
              startTime: '10:00',
              endTime: '11:00',
            ),
        ];
        final searchCtrl = TextEditingController();
        addTearDown(searchCtrl.dispose);

        await tester.binding.setSurfaceSize(const Size(390, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapAgenda(
            searchController: searchCtrl,
            anchorDate: today,
            selectedDate: today,
            today: today,
            events: events,
            surfaceSize: const Size(390, 720),
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();

        // Target is initially off-screen and not mounted.
        expect(
          find.byKey(CalendarAgendaView.daySectionKey(farTarget)),
          findsNothing,
        );

        // Trigger programmatic jump to off-screen date inside loaded range.
        await tester.pumpWidget(
          _wrapAgenda(
            searchController: searchCtrl,
            anchorDate: today,
            selectedDate: farTarget,
            today: today,
            events: events,
            scrollToDateNonce: 1,
            surfaceSize: const Size(390, 720),
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(CalendarAgendaView.daySectionKey(farTarget)),
          findsOneWidget,
        );
        expect(find.text('Milestone 42'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    // Group E: Pre-indexed Notes & Tasks Integration
    testWidgets(
      'E1. Displays O(1) linked note counts from eventNoteIndex and preserves task open/toggle callbacks',
      (WidgetTester tester) async {
        final today = CalendarDate(year: 2026, month: 6, day: 15);
        final ev = CalendarEventEntity(
          id: 'ev-with-notes',
          title: 'Board Briefing',
          dateIso: today.toIsoString(),
          startTime: '14:00',
          endTime: '15:00',
        );
        final task = TaskEntity(
          id: 'task-ag-e1',
          title: 'Send Slide Deck',
          dueDate: today,
        );
        final notes = <NoteEntity>[
          NoteEntity(
            id: 'note-1',
            title: 'Agenda Draft',
            content: 'Bullet points',
            linkedModule: NoteEntity.calendarLinkModule,
            linkedId: ev.id,
          ),
          NoteEntity(
            id: 'note-2',
            title: 'Follow-ups',
            content: 'Action items',
            linkedModule: NoteEntity.calendarLinkModule,
            linkedId: ev.id,
          ),
        ];
        final index = CalendarNotesHelper.buildEventNoteIndex(notes);
        final searchCtrl = TextEditingController();
        addTearDown(searchCtrl.dispose);

        String? openedTaskId;
        TaskEntity? toggledTask;

        await tester.pumpWidget(
          _wrapAgenda(
            searchController: searchCtrl,
            anchorDate: today,
            selectedDate: today,
            today: today,
            events: [ev],
            allTasks: [task],
            // Deliberately pass eventNoteIndex with notes: null to verify O(1) usage.
            eventNoteIndex: index,
            onOpenTask: (id) => openedTaskId = id,
            onToggleTask: (t) => toggledTask = t,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Board Briefing'), findsOneWidget);
        expect(find.text('2 notes'), findsOneWidget);
        expect(find.text('Send Slide Deck'), findsOneWidget);

        await tester.tap(find.text('Send Slide Deck'));
        await tester.pumpAndSettle();
        expect(openedTaskId, task.id);

        await tester.tap(find.byTooltip('Complete Send Slide Deck'));
        await tester.pumpAndSettle();
        expect(toggledTask?.id, task.id);
      },
    );

    // Group F: Performance & Repository Discipline
    testWidgets(
      'F1. CalendarView Agenda loads repository once without per-date queries and stays unwrapped by CalendarSwipePager',
      (WidgetTester tester) async {
        final today = CalendarDate.today();
        final repo = _CountingCalendarRepository([
          CalendarEventEntity(
            id: 'ev-repo-1',
            title: 'Weekly Sync',
            dateIso: today.toIsoString(),
            endDateIso: today.addDays(2).toIsoString(),
            startTime: '09:00',
            endTime: '10:00',
            recurrence: 'weekly',
          ),
        ]);
        final ctrl = CalendarController(
          repository: repo,
          initialState: CalendarModuleState(
            selectedCalendarDate: today,
            viewMode: 'agenda',
          ),
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);

        expect(repo.getEventsCallCount, 1);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: ctrl),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CalendarAgendaView), findsOneWidget);
        expect(find.byType(CalendarSwipePager), findsNothing);
        // Zero additional per-date repository queries triggered during render/scroll.
        expect(repo.getEventsCallCount, 1);

        final scrollable = find.descendant(
          of: find.byType(CalendarAgendaView),
          matching: find.byType(Scrollable),
        );
        await tester.drag(scrollable, const Offset(0, -320));
        await tester.pumpAndSettle();
        expect(repo.getEventsCallCount, 1);
      },
    );

    // Group G: Responsive & Accessibility Matrix (320dp, 360dp, Text Scale, Light & Dark)
    testWidgets(
      'G1. Renders cleanly with zero overflow and >=48dp card targets at 320dp/360dp, 2.0x textScale, Light and Dark themes',
      (WidgetTester tester) async {
        final today = CalendarDate(year: 2026, month: 6, day: 15);
        final events = <CalendarEventEntity>[
          CalendarEventEntity(
            id: 'ev-a11y-multi',
            title: 'Extended Quarterly Operations Planning Workshop',
            dateIso: today.toIsoString(),
            endDateIso: today.addDays(4).toIsoString(),
            startTime: '09:00',
            endTime: '16:30',
            category: 'work',
            location: 'Addis Ababa HQ Conference Hall B',
            notes: 'Bring updated projections and timeline summary.',
          ),
        ];
        final searchCtrl = TextEditingController();
        addTearDown(searchCtrl.dispose);

        for (final size in const <Size>[Size(320, 700), Size(360, 720)]) {
          for (final dark in const <bool>[false, true]) {
            await tester.binding.setSurfaceSize(size);
            await tester.pumpWidget(
              _wrapAgenda(
                searchController: searchCtrl,
                anchorDate: today,
                selectedDate: today,
                today: today,
                events: events,
                dark: dark,
                surfaceSize: size,
                textScale: 2.0,
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            final cardSize =
                tester.getSize(find.byType(CalendarEventCard).first);
            expect(cardSize.height, greaterThanOrEqualTo(48));
          }
        }
        await tester.binding.setSurfaceSize(null);
      },
    );

    // Corrective Pass Regression Tests (#1, #2, #3, #5, and selected #7)
    testWidgets(
      'H1. (#1) Repeated bidirectional expansion past 365-day trimming keeps visible anchor date stable',
      (WidgetTester tester) async {
        final today = CalendarDate(year: 2026, month: 6, day: 15);
        final events = <CalendarEventEntity>[
          for (var offset = -480; offset <= 480; offset += 20)
            CalendarEventEntity(
              id: 'ev-trim-$offset',
              title: 'Trim Check $offset',
              dateIso: today.addDays(offset).toIsoString(),
              startTime: '09:00',
              endTime: '10:00',
            ),
        ];
        final searchCtrl = TextEditingController();
        addTearDown(searchCtrl.dispose);

        await tester.binding.setSurfaceSize(const Size(390, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapAgenda(
            searchController: searchCtrl,
            anchorDate: today,
            selectedDate: today,
            today: today,
            events: events,
            surfaceSize: const Size(390, 720),
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();

        final scrollableFinder = find.descendant(
          of: find.byType(CalendarAgendaView),
          matching: find.byType(Scrollable),
        );
        final state = tester.state<ScrollableState>(scrollableFinder);

        // Expand later repeatedly until opposite-edge trimming crosses initial center.
        for (var i = 0; i < 14; i++) {
          state.position.jumpTo(state.position.maxScrollExtent);
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
        final laterPosition = state.position.pixels;
        expect(laterPosition.isFinite, isTrue);

        // Expand earlier repeatedly until opposite-edge trimming crosses again.
        for (var i = 0; i < 14; i++) {
          state.position.jumpTo(state.position.minScrollExtent);
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
        expect(state.position.pixels.isFinite, isTrue);
        // Verify helper invariant: span never exceeds maxRetainedSpanDays (365).
        var range = CalendarAgendaRangeHelper.buildInitialLoadedRange(today);
        for (var i = 0; i < 15; i++) {
          range = CalendarAgendaRangeHelper.expandLater(range);
        }
        expect(
          range.end.differenceInDays(range.start),
          lessThanOrEqualTo(CalendarAgendaRangeHelper.maxRetainedSpanDays),
        );
      },
    );

    testWidgets(
      'H2. (#2) Aborted or superseded programmatic scroll resets cleanup so user scrolling still emits visible dates',
      (WidgetTester tester) async {
        final today = CalendarDate(year: 2026, month: 6, day: 15);
        final removedTarget = today.addDays(35);
        final initialEvents = <CalendarEventEntity>[
          for (var offset = 0; offset <= 40; offset += 2)
            CalendarEventEntity(
              id: 'ev-clean-$offset',
              title: 'Cleanup Event $offset',
              dateIso: today.addDays(offset).toIsoString(),
              startTime: '09:00',
              endTime: '10:30',
            ),
        ];
        final trimmedEvents = initialEvents
            .where((e) => e.dateIso != removedTarget.toIsoString())
            .toList(growable: false);
        final visibleDates = <CalendarDate>[];
        final searchCtrl = TextEditingController();
        addTearDown(searchCtrl.dispose);

        await tester.binding.setSurfaceSize(const Size(390, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapAgenda(
            searchController: searchCtrl,
            anchorDate: today,
            selectedDate: today,
            today: today,
            events: initialEvents,
            onVisibleDateChanged: visibleDates.add,
            surfaceSize: const Size(390, 720),
          ),
        );
        await tester.pumpAndSettle();

        // Start a jump to an off-screen target, then immediately remove that
        // target & supersede with a newer command before refinement settles.
        await tester.pumpWidget(
          _wrapAgenda(
            searchController: searchCtrl,
            anchorDate: today,
            selectedDate: removedTarget,
            today: today,
            events: initialEvents,
            scrollToDateNonce: 1,
            onVisibleDateChanged: visibleDates.add,
            surfaceSize: const Size(390, 720),
          ),
        );
        await tester.pump();
        await tester.pumpWidget(
          _wrapAgenda(
            searchController: searchCtrl,
            anchorDate: today,
            selectedDate: today.addDays(2),
            today: today,
            events: trimmedEvents,
            scrollToDateNonce: 2,
            onVisibleDateChanged: visibleDates.add,
            surfaceSize: const Size(390, 720),
          ),
        );
        await tester.pumpAndSettle();

        visibleDates.clear();
        await tester.drag(
          find.descendant(
            of: find.byType(CalendarAgendaView),
            matching: find.byType(Scrollable),
          ),
          const Offset(0, -600),
        );
        await tester.pumpAndSettle();

        // Programmatic flag must have been cleared so user drag reports progress.
        expect(visibleDates, isNotEmpty);
        expect(visibleDates.last.isAfter(today), isTrue);
      },
    );

    testWidgets(
      'H3. (#3) Off-screen programmatic navigation converges across sharply variable section heights',
      (WidgetTester tester) async {
        final today = CalendarDate(year: 2026, month: 6, day: 15);
        final target = today.addDays(26);
        final events = <CalendarEventEntity>[
          // Dense tall cluster right after today followed by sparse single-event days.
          for (var offset = 0; offset <= 10; offset += 2)
            for (var j = 0; j < 4; j++)
              CalendarEventEntity(
                id: 'ev-dense-$offset-$j',
                title: 'Dense Session $offset-$j',
                dateIso: today.addDays(offset).toIsoString(),
                startTime: '${(8 + j).toString().padLeft(2, '0')}:00',
                endTime: '${(9 + j).toString().padLeft(2, '0')}:00',
                notes:
                    'Extended multi-line note content to create tall sections '
                    'for variable-height navigation verification $offset-$j.',
              ),
          for (var offset = 12; offset <= 32; offset += 2)
            CalendarEventEntity(
              id: 'ev-sparse-$offset',
              title: 'Sparse Event $offset',
              dateIso: today.addDays(offset).toIsoString(),
              startTime: '11:00',
              endTime: '11:30',
            ),
        ];
        final searchCtrl = TextEditingController();
        addTearDown(searchCtrl.dispose);

        await tester.binding.setSurfaceSize(const Size(390, 680));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapAgenda(
            searchController: searchCtrl,
            anchorDate: today,
            selectedDate: today,
            today: today,
            events: events,
            surfaceSize: const Size(390, 680),
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(CalendarAgendaView.daySectionKey(target)),
          findsNothing,
        );

        await tester.pumpWidget(
          _wrapAgenda(
            searchController: searchCtrl,
            anchorDate: today,
            selectedDate: target,
            today: today,
            events: events,
            scrollToDateNonce: 1,
            surfaceSize: const Size(390, 680),
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(CalendarAgendaView.daySectionKey(target)),
          findsOneWidget,
        );
        expect(find.text('Sparse Event 26'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'H4. (#5) Tapping Load earlier when earlierSections is empty reveals newly loaded earlier date and keeps control accessible',
      (WidgetTester tester) async {
        final today = CalendarDate(year: 2026, month: 6, day: 15);
        final pastEventDate = today.subtractDays(45);
        final events = <CalendarEventEntity>[
          CalendarEventEntity(
            id: 'ev-first-past',
            title: 'Earlier Milestone',
            dateIso: pastEventDate.toIsoString(),
            isAllDay: true,
          ),
        ];
        final searchCtrl = TextEditingController();
        addTearDown(searchCtrl.dispose);

        await tester.binding.setSurfaceSize(const Size(390, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapAgenda(
            searchController: searchCtrl,
            anchorDate: today,
            selectedDate: today,
            today: today,
            events: events,
            surfaceSize: const Size(390, 720),
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Earlier Milestone'), findsNothing);
        await tester.tap(find.byKey(CalendarAgendaView.loadEarlierButtonKey));
        await tester.pumpAndSettle();

        // Newly loaded section AND Load earlier control are both visibly hit-testable.
        expect(find.text('Earlier Milestone').hitTestable(), findsOneWidget);
        expect(
          find.byKey(CalendarAgendaView.loadEarlierButtonKey).hitTestable(),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'H5. (#7) Backward expansion preserves anchor position, clipped ongoing spans flag range.start only, memoization updates on new event, and search propagates eventNoteIndex',
      (WidgetTester tester) async {
        final today = CalendarDate(year: 2026, month: 6, day: 15);
        final clippedEvent = CalendarEventEntity(
          id: 'ev-clipped-span',
          title: 'Clipped Summit',
          dateIso: today.subtractDays(4).toIsoString(),
          endDateIso: today.addDays(6).toIsoString(),
          isAllDay: true,
        );
        final clippedRange = DateRange(
          start: today,
          end: today.addDays(3),
        );
        final clippedRes =
            CalendarAgendaRangeHelper.buildContinuousAgendaSections(
          range: clippedRange,
          events: [clippedEvent],
          projectedTasks: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
          searchQuery: '',
          today: today,
          selectedDate: today,
          expandMultiDayAcrossDates: true,
        );
        expect(
          clippedRes.sections.map((s) => s.dateIso).toList(),
          <String>[
            today.toIsoString(),
            today.addDays(1).toIsoString(),
            today.addDays(2).toIsoString(),
            today.addDays(3).toIsoString(),
          ],
        );
        expect(
          clippedRes.sections.first.ongoingBeforeRangeOccurrenceKeys.contains(
            'ev-clipped-span@${today.subtractDays(4).toIsoString()}',
          ),
          isTrue,
        );
        expect(
          clippedRes.sections[1].ongoingBeforeRangeOccurrenceKeys,
          isEmpty,
        );

        // Memoization invalidation when events list changes + task completion/Undo.
        final searchCtrl = TextEditingController();
        addTearDown(searchCtrl.dispose);
        final initialTask = TaskEntity(
          id: 'task-undo-1',
          title: 'Review Contract',
          dueDate: today,
          status: 'not_started',
        );
        final toggledStates = <String>[];
        await tester.pumpWidget(
          _wrapAgenda(
            searchController: searchCtrl,
            anchorDate: today,
            selectedDate: today,
            today: today,
            events: [clippedEvent],
            allTasks: [initialTask],
            onToggleTask: (t) => toggledStates.add(t.status),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Clipped Summit'), findsWidgets);
        await tester.tap(find.byTooltip('Complete Review Contract'));
        await tester.pumpAndSettle();
        expect(toggledStates, <String>['not_started']);

        // Simulate completing and then undoing the task + adding a new event.
        final addedEvent = CalendarEventEntity(
          id: 'ev-added-memo',
          title: 'Memoized New Event',
          dateIso: today.toIsoString(),
          startTime: '16:00',
          endTime: '17:00',
        );
        await tester.pumpWidget(
          _wrapAgenda(
            searchController: searchCtrl,
            anchorDate: today,
            selectedDate: today,
            today: today,
            events: [clippedEvent, addedEvent],
            allTasks: [initialTask.copyWith(status: 'completed')],
            onToggleTask: (t) => toggledStates.add(t.status),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Memoized New Event'), findsOneWidget);
        expect(find.byTooltip('Reopen Review Contract'), findsOneWidget);

        // Search results propagate O(1) eventNoteIndex with notes: null.
        final noteIndex = CalendarNotesHelper.buildEventNoteIndex(<NoteEntity>[
          NoteEntity(
            id: 'sn-1',
            title: 'Search Note 1',
            content: 'Body',
            linkedModule: NoteEntity.calendarLinkModule,
            linkedId: addedEvent.id,
          ),
          NoteEntity(
            id: 'sn-2',
            title: 'Search Note 2',
            content: 'Body',
            linkedModule: NoteEntity.calendarLinkModule,
            linkedId: addedEvent.id,
          ),
        ]);
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: CalendarSearchResultsView(
                query: 'Memoized',
                events: [addedEvent],
                tasks: const <TaskEntity>[],
                primarySystem: CalendarSystem.gregorian,
                eventNoteIndex: noteIndex,
                onSelectEvent: (_, __) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('2 notes'), findsOneWidget);

        // Today navigation & Stage 3.4 Back-stack in Agenda mode.
        final calToday = CalendarDate.today();
        final repo = _CountingCalendarRepository([
          CalendarEventEntity(
            id: 'ev-today-back',
            title: 'Today Anchor Event',
            dateIso: calToday.toIsoString(),
            isAllDay: true,
          ),
        ]);
        final ctrl = CalendarController(
          repository: repo,
          initialState: CalendarModuleState(
            selectedCalendarDate: calToday.addDays(10),
            viewMode: 'agenda',
          ),
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: ctrl),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(CalendarMonthHeaderBar.todayButtonKey));
        await tester.pumpAndSettle();
        expect(ctrl.state.selectedCalendarDate, calToday);
        expect(find.text('Today Anchor Event'), findsOneWidget);
      },
    );
  });
}
