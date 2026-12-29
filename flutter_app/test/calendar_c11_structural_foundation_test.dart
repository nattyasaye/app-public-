import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/calendar/calendar_state.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/calendar/calendar_contracts.dart';
import 'package:personal_management_app/domain/calendar/calendar_models.dart';
import 'package:personal_management_app/domain/calendar/calendar_view_helpers.dart';
import 'package:personal_management_app/domain/tasks/task_calendar_engine.dart';
import 'package:personal_management_app/domain/tasks/task_models.dart';
import 'package:personal_management_app/ui/screens/calendar_view.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_agenda_view.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_event_cards.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_header_controls.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_grid.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_week_view.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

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

void main() {
  group('Calendar C1.1 — Structural Foundation', () {
    testWidgets(
      '1. Initial render reflects authoritative controller viewMode',
      (WidgetTester tester) async {
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 6, day: 15),
            viewMode: 'week',
          ),
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: ctrl),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CalendarWeekView), findsOneWidget);
        expect(find.byType(CalendarMonthGridCard), findsNothing);
        expect(find.textContaining('Week of '), findsOneWidget);
      },
    );

    testWidgets(
      '2. Switching view modes calls controller setViewMode and keeps UI synced',
      (WidgetTester tester) async {
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 6, day: 15),
            viewMode: 'month',
          ),
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: ctrl),
          ),
        );
        await tester.pumpAndSettle();

        expect(ctrl.state.viewMode, 'month');
        expect(find.byType(CalendarMonthGridCard), findsOneWidget);

        await tester.tap(find.text('Week'));
        await tester.pumpAndSettle();
        expect(ctrl.state.viewMode, 'week');
        expect(find.byType(CalendarWeekView), findsOneWidget);

        await tester.tap(find.text('Day'));
        await tester.pumpAndSettle();
        expect(ctrl.state.viewMode, 'day');
        expect(find.byType(CalendarDayBanner), findsOneWidget);

        await tester.tap(find.text('Agenda'));
        await tester.pumpAndSettle();
        expect(ctrl.state.viewMode, 'agenda');
        expect(find.byType(CalendarAgendaView), findsOneWidget);
      },
    );

    testWidgets(
      '3. External controller setViewMode updates displayed view immediately',
      (WidgetTester tester) async {
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 6, day: 15),
            viewMode: 'month',
          ),
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: ctrl),
          ),
        );
        await tester.pumpAndSettle();

        ctrl.setViewMode('agenda');
        await tester.pumpAndSettle();
        expect(find.byType(CalendarAgendaView), findsOneWidget);

        ctrl.setViewMode('day');
        await tester.pumpAndSettle();
        expect(find.byType(CalendarDayBanner), findsOneWidget);

        ctrl.setViewMode('week');
        await tester.pumpAndSettle();
        expect(find.byType(CalendarWeekView), findsOneWidget);

        ctrl.setViewMode('month');
        await tester.pumpAndSettle();
        expect(find.byType(CalendarMonthGridCard), findsOneWidget);
      },
    );

    testWidgets(
      '4. Swapping calendarController syncs displayed view mode and date',
      (WidgetTester tester) async {
        final ctrlA = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 6, day: 15),
            viewMode: 'month',
          ),
        );
        final ctrlB = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 8, day: 20),
            viewMode: 'agenda',
          ),
        );
        addTearDown(ctrlA.dispose);
        addTearDown(ctrlB.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: ctrlA),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(CalendarMonthGridCard), findsOneWidget);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: ctrlB),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CalendarAgendaView), findsOneWidget);
        expect(find.textContaining('August 2026'), findsOneWidget);
      },
    );

    testWidgets(
      '5. openDateFromNavigation exits agenda mode into month mode on controller and UI',
      (WidgetTester tester) async {
        final target = CalendarDate(year: 2026, month: 9, day: 12);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 6, day: 15),
            viewMode: 'agenda',
          ),
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: ctrl),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(CalendarAgendaView), findsOneWidget);

        ctrl.openDateFromNavigation(target);
        await tester.pumpAndSettle();

        expect(ctrl.state.viewMode, 'month');
        expect(ctrl.state.selectedCalendarDate, target);
        expect(find.byType(CalendarMonthGridCard), findsOneWidget);
        expect(find.textContaining('September 2026'), findsOneWidget);
      },
    );

    testWidgets(
      '6. Module back navigation unwinds both UI and controller viewMode',
      (WidgetTester tester) async {
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 6, day: 15),
            viewMode: 'month',
          ),
        );
        final shell = DaywellShellController(
          initialTab: DaywellTabId.calendar,
        );
        addTearDown(ctrl.dispose);
        addTearDown(shell.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(
              calendarController: ctrl,
              shellController: shell,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Day'));
        await tester.pumpAndSettle();
        expect(ctrl.state.viewMode, 'day');

        await tester.tap(find.text('Agenda'));
        await tester.pumpAndSettle();
        expect(ctrl.state.viewMode, 'agenda');

        final firstBack = await shell.handleSystemBack();
        await tester.pumpAndSettle();
        expect(firstBack, DaywellShellBackOutcome.handledByModule);
        expect(ctrl.state.viewMode, 'day');
        expect(find.byType(CalendarDayBanner), findsOneWidget);

        final secondBack = await shell.handleSystemBack();
        await tester.pumpAndSettle();
        expect(secondBack, DaywellShellBackOutcome.handledByModule);
        expect(ctrl.state.viewMode, 'month');
        expect(find.byType(CalendarMonthGridCard), findsOneWidget);
      },
    );

    testWidgets(
      '7. Event form Notes input uses corrected hint and grouped fields meet 48dp height',
      (WidgetTester tester) async {
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: CalendarDate(year: 2026, month: 6, day: 15),
          ),
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: ctrl),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Add Event'));
        await tester.pumpAndSettle();

        expect(find.text('More details (Multi-day, Notes)'), findsNothing);
        expect(find.text('Add notes or details...'), findsOneWidget);
        expect(find.text('Location or details...'), findsNothing);

        final locationField = find.descendant(
          of: find.widgetWithText(DaywellTextField, 'Location (optional)'),
          matching: find.byType(TextFormField),
        );
        await tester.ensureVisible(locationField);
        expect(tester.getSize(locationField).height, greaterThanOrEqualTo(48));

        final recurrenceField = find.descendant(
          of: find.widgetWithText(DaywellDropdownField<String>, 'Recurrence'),
          matching: find.byType(DropdownButtonFormField<String>),
        );
        await tester.ensureVisible(recurrenceField);
        expect(
          tester.getSize(recurrenceField).height,
          greaterThanOrEqualTo(48),
        );
      },
    );

    testWidgets(
      '8. Header controls and task checkbox enforce >=48dp touch targets',
      (WidgetTester tester) async {
        final date = CalendarDate(year: 2026, month: 6, day: 15);
        final sampleTask = TaskEntity(
          id: 'task-c11-1',
          title: 'Review budget',
          dueDate: date,
        );
        final occ = TaskCalendarOccurrence(
          id: 'occ-c11-1',
          sourceTaskId: sampleTask.id,
          task: sampleTask,
          occurrenceDate: date,
          kind: TaskCalendarOccurrenceKind.due,
          isProjectedOccurrence: false,
          priority: sampleTask.priority,
          completed: false,
          isCompletionBasedRecurrence: false,
        );
        var toggled = false;

        final monthGrid = CalendarViewHelpers.buildCalendarMonthGrid(
          date,
          CalendarSystem.gregorian,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Column(
                children: [
                  CalendarMonthHeaderBar(
                    monthGrid: monthGrid,
                    primarySystem: CalendarSystem.gregorian,
                    onOpenMonthYearJump: () {},
                    onOpenToday: () {},
                    onToggleSearch: () {},
                    onOpenOptions: () {},
                  ),
                  CalendarTaskOccurrenceCard(
                    occurrence: occ,
                    onToggleTask: (_) => toggled = true,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final jumpInkWell = find.byKey(
          CalendarMonthHeaderBar.monthJumpButtonKey,
        );
        expect(tester.getSize(jumpInkWell).height, greaterThanOrEqualTo(48));

        final todayTrigger = find.byKey(CalendarMonthHeaderBar.todayButtonKey);
        expect(tester.getSize(todayTrigger).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(todayTrigger).width, greaterThanOrEqualTo(48));

        final searchTrigger =
            find.byKey(CalendarMonthHeaderBar.searchButtonKey);
        expect(tester.getSize(searchTrigger).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(searchTrigger).width, greaterThanOrEqualTo(48));

        final optionsTrigger = find.byKey(
          CalendarMonthHeaderBar.optionsButtonKey,
        );
        expect(tester.getSize(optionsTrigger).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(optionsTrigger).width, greaterThanOrEqualTo(48));

        final taskCheckbox = find.byType(IconButton).last;
        expect(tester.getSize(taskCheckbox).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(taskCheckbox).width, greaterThanOrEqualTo(48));

        await tester.tap(taskCheckbox);
        expect(toggled, isTrue);
      },
    );

    testWidgets(
      '9. Extracted CalendarEventCard and CalendarViewModeSwitcher fire callbacks',
      (WidgetTester tester) async {
        final date = CalendarDate(year: 2026, month: 6, day: 15);
        final evt = CalendarEventEntity(
          id: 'evt-c11-1',
          title: 'Design Review',
          dateIso: date.toIsoString(),
          startTime: '09:30',
          endTime: '10:30',
          category: 'work',
        );
        var eventTapped = false;
        String? pickedMode;

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Column(
                children: [
                  CalendarViewModeSwitcher(
                    viewMode: 'month',
                    onSelectViewMode: (m) => pickedMode = m,
                  ),
                  CalendarEventCard(
                    event: evt,
                    forDate: date,
                    onTap: () => eventTapped = true,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Week'));
        expect(pickedMode, 'week');

        await tester.tap(find.text('Design Review'));
        expect(eventTapped, isTrue);
      },
    );
  });
}
