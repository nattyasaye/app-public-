import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/projects/projects_controller.dart';
import 'package:personal_management_app/application/tasks/tasks_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/calendar_repository.dart';
import 'package:personal_management_app/data/repositories/projects_repository.dart';
import 'package:personal_management_app/data/repositories/tasks_repository.dart';
import 'package:personal_management_app/domain/calendar/calendar_view_helpers.dart';
import 'package:personal_management_app/ui/screens/calendar_view.dart';
import 'package:personal_management_app/ui/screens/tasks_view.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_agenda_view.dart';

import 'support/sqlite_test_helper.dart';

void main() {
  configureSqliteForHostTests();

  group('Stage 2B — Calendar Existing Bugs and Usability Fixes (Flutter)', () {
    Future<
        ({
          AppDatabase db,
          CalendarController calendarCtrl,
          TasksController tasksCtrl,
          ProjectsController projectsCtrl,
        })> createWidgetHarness(
      WidgetTester tester, {
      Future<void> Function(
        CalendarController calendarCtrl,
        TasksController tasksCtrl,
        ProjectsController projectsCtrl,
      )? seed,
    }) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1400));

      final fixture = await tester.runAsync(() async {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();

        final calCtrl = CalendarController(
          repository: DriftCalendarRepository(db),
        );
        final tasksCtrl = TasksController(
          repository: DriftTasksRepository(db),
        );
        final projectsCtrl = ProjectsController(
          repository: DriftProjectsRepository(db),
        );

        await Future.wait([
          calCtrl.loadAll(),
          tasksCtrl.loadAll(),
          projectsCtrl.loadAll(),
        ]);

        if (seed != null) {
          await seed(calCtrl, tasksCtrl, projectsCtrl);
        }

        return (
          db: db,
          calendarCtrl: calCtrl,
          tasksCtrl: tasksCtrl,
          projectsCtrl: projectsCtrl,
        );
      });

      final harness = fixture!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 20));
        harness.calendarCtrl.dispose();
        harness.tasksCtrl.dispose();
        harness.projectsCtrl.dispose();
        var closed = false;
        final closeFuture = harness.db.close().whenComplete(() {
          closed = true;
        });
        final closeWatch = Stopwatch()..start();
        while (!closed && closeWatch.elapsed < const Duration(seconds: 10)) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
        }
        if (closed) {
          await closeFuture;
        } else {
          await tester.runAsync(
            () => closeFuture.timeout(const Duration(seconds: 5)),
          );
        }
        await tester.binding.setSurfaceSize(null);
      });

      return harness;
    }

    Future<void> pumpUntil(
      WidgetTester tester,
      bool Function() condition, {
      required String reason,
    }) async {
      final watch = Stopwatch()..start();
      while (!condition()) {
        if (watch.elapsed > const Duration(seconds: 10)) {
          fail(reason);
        }
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
      }
      await tester.pumpAndSettle();
    }

    test(
      '1. CalendarViewHelpers enforces 30-day Agenda bounds, category normalization, and multi-day progress metadata',
      () {
        final anchor = CalendarDate(year: 2026, month: 11, day: 28);
        final range = CalendarViewHelpers.buildAgendaWindowRange(anchor);
        expect(range.start.toIsoString(), '2026-11-28');
        expect(range.end.toIsoString(), '2026-12-28');

        final pastEvent = CalendarEventEntity(
          id: 'past-1',
          title: 'Old Meeting',
          dateIso: '2026-10-10',
          category: 'work',
        );
        final spanningEvent = CalendarEventEntity(
          id: 'span-1',
          title: 'Multi-day Conference',
          dateIso: '2026-11-26',
          endDateIso: '2026-11-30',
          startTime: '09:00',
          endTime: '17:00',
          category: 'general',
          location: 'Skylight Hotel',
        );
        final farEvent = CalendarEventEntity(
          id: 'far-1',
          title: 'Future Retreat',
          dateIso: '2027-02-01',
          category: 'personal',
        );

        final agenda = CalendarViewHelpers.filterEventsForAgenda(
          events: [pastEvent, spanningEvent, farEvent],
          range: range,
          categoryFilter: 'all',
        );
        expect(agenda.inRange.map((e) => e.event.id), ['span-1']);
        expect(agenda.inRange.first.continuesFromBeforeWindow, isTrue);
        expect(agenda.inRange.first.effectiveSortDateIso, '2026-11-28');
        expect(agenda.earlierCount, 1);
        expect(agenda.laterCount, 1);
        expect(agenda.latestEarlierDate?.toIsoString(), '2026-10-10');
        expect(agenda.earliestLaterDate?.toIsoString(), '2027-02-01');

        final options = CalendarViewHelpers.buildCategoryFilterOptions(
          [pastEvent, spanningEvent, farEvent],
        );
        expect(
          options.any((o) => o.key == 'general' && o.label == 'General'),
          isTrue,
        );
        expect(
          CalendarViewHelpers.filterEventsForMonthCell(
            [spanningEvent],
            CalendarDate(year: 2026, month: 11, day: 29),
            categoryFilter: 'work',
          ).hasEvents,
          isFalse,
        );
        expect(
          CalendarViewHelpers.filterEventsForMonthCell(
            [spanningEvent],
            CalendarDate(year: 2026, month: 11, day: 29),
            categoryFilter: 'general',
          ).hasMultiDayEvents,
          isTrue,
        );

        final day2 = CalendarViewHelpers.describeMultiDayEvent(
          spanningEvent,
          targetDate: CalendarDate(year: 2026, month: 11, day: 27),
        );
        expect(day2.dayProgressLabel, 'Day 2 of 5');
        expect(day2.contextTimeLabel, 'Continues all day');
        expect(day2.dateSpanLabel, 'Nov 26 – 30');
      },
    );

    testWidgets(
      '2. Clearing notes in Edit Event modal persists null without losing location, recurrence, or general category',
      (WidgetTester tester) async {
        final today = CalendarDate.today();
        final harness = await createWidgetHarness(
          tester,
          seed: (calCtrl, _, __) async {
            await calCtrl.createEvent(
              title: 'Board Prep',
              dateIso: today.toIsoString(),
              startTime: '09:00',
              endTime: '10:30',
              category: 'general',
              notes: 'Initial prep notes',
              location: 'HQ Room 2',
              recurrence: 'weekly',
            );
            calCtrl.setSelectedCalendarDate(today);
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: harness.calendarCtrl),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Board Prep'), findsOneWidget);
        expect(find.text('General'), findsOneWidget);
        expect(find.text('HQ Room 2'), findsOneWidget);

        await tester.tap(find.text('Board Prep'));
        await tester.pumpAndSettle();

        expect(find.text('Edit Event'), findsOneWidget);
        expect(find.text('General'), findsWidgets);

        final notesField = find.widgetWithText(
          TextFormField,
          'Initial prep notes',
        );
        expect(notesField, findsOneWidget);
        await tester.enterText(notesField, '');
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await pumpUntil(
          tester,
          () =>
              harness.calendarCtrl.state.events.isNotEmpty &&
              harness.calendarCtrl.state.events.first.notes == null,
          reason: 'Expected cleared event notes to persist as null',
        );

        final updated = harness.calendarCtrl.state.events.first;
        expect(updated.notes, isNull);
        expect(updated.category, 'general');
        expect(updated.location, 'HQ Room 2');
        expect(updated.recurrence, 'weekly');
      },
    );

    testWidgets(
      '3. Agenda bounds historical/future events to 30-day window with jump controls and renders multi-day span metadata',
      (WidgetTester tester) async {
        final today = CalendarDate.today();
        final historical = today.subtractDays(45);
        final spanStart = today.addDays(1);
        final spanEnd = today.addDays(3);

        final harness = await createWidgetHarness(
          tester,
          seed: (calCtrl, _, __) async {
            await calCtrl.createEvent(
              title: 'Old Archived Meeting',
              dateIso: historical.toIsoString(),
              category: 'work',
            );
            await calCtrl.createEvent(
              title: 'Field Workshop',
              dateIso: spanStart.toIsoString(),
              endDateIso: spanEnd.toIsoString(),
              isAllDay: true,
              category: 'personal',
            );
            calCtrl.setSelectedCalendarDate(spanStart);
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: harness.calendarCtrl),
          ),
        );
        await tester.pumpAndSettle();

        // Day/Selected view shows Day 1 of 3 for multi-day event
        expect(find.text('Field Workshop'), findsOneWidget);
        expect(find.text('Day 1 of 3'), findsOneWidget);

        // Switch to Agenda view (Stage 4.2 lazy continuous agenda expands
        // multi-day spans across each active day inside -30d..+60d).
        await tester.tap(find.text('Agenda'));
        await tester.pumpAndSettle();

        expect(find.text('Field Workshop'), findsNWidgets(3));
        expect(find.text('Day 1 of 3'), findsOneWidget);
        expect(find.text('Day 2 of 3'), findsOneWidget);
        expect(find.text('Day 3 of 3'), findsOneWidget);
        expect(
          find.text('Old Archived Meeting', skipOffstage: false),
          findsNothing,
        );
        // Stage 4.2 anchors selectedDate (spanStart) at center offset 0, so
        // today and the Load earlier bar sit in the leading reverse sliver
        // above the viewport (built in cache, initially offstage).
        expect(
          find.text('Load earlier (1 earlier)', skipOffstage: false),
          findsOneWidget,
        );

        // Scroll upward into the earlier sliver; auto-boundary expansion
        // (or tapping Load earlier if still visible) reveals the historical event.
        final agendaScroll = find.byKey(CalendarAgendaView.scrollViewKey);
        await tester.drag(agendaScroll, const Offset(0, 260));
        await tester.pumpAndSettle();
        final visibleLoadEarlier = find.text('Load earlier (1 earlier)');
        if (visibleLoadEarlier.evaluate().isNotEmpty) {
          await tester.tap(visibleLoadEarlier);
          await tester.pumpAndSettle();
        }
        expect(
          find.text('Old Archived Meeting', skipOffstage: false),
          findsOneWidget,
        );

        // openDateFromNavigation switches out of Agenda back to Month on target date
        harness.calendarCtrl.openDateFromNavigation(today);
        await tester.pumpAndSettle();
        expect(find.text('MON'), findsOneWidget);
        expect(
          find.text('Selected: ${SharedDateFormatter.formatDual(today)}'),
          findsOneWidget,
        );
        expect(
          find.text('Schedule for ${SharedDateFormatter.formatDual(today)}'),
          findsOneWidget,
        );
        expect(find.text('Old Archived Meeting'), findsNothing);
      },
    );

    testWidgets(
      '4. Category filter updates Month indicators and TasksView details modal exposes clickable Scheduled & Due dates',
      (WidgetTester tester) async {
        final today = CalendarDate.today();
        final dueDay = today.addDays(2);
        CalendarDate? openedCalendarDate;

        final harness = await createWidgetHarness(
          tester,
          seed: (calCtrl, tasksCtrl, _) async {
            await calCtrl.createEvent(
              title: 'Finance Audit',
              dateIso: today.toIsoString(),
              category: 'finance',
            );
            await tasksCtrl.createTask(
              id: 'task-nav-1',
              title: 'Prepare Budget Sheet',
              scheduledDate: today,
              dueDate: dueDay,
              priority: 'high',
            );
            calCtrl.setSelectedCalendarDate(today);
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: harness.calendarCtrl),
          ),
        );
        await tester.pumpAndSettle();

        // Month view shows Finance Audit in Day details and indicator on cell
        expect(find.text('Finance Audit'), findsOneWidget);

        // Filter to Work via options sheet -> Finance Audit disappears from Day view & Month indicators
        await tester.tap(find.byTooltip('Calendar options & filters'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Work').last);
        await tester.pumpAndSettle();
        expect(find.text('Finance Audit'), findsNothing);

        // Verify TasksView clickable Scheduled date navigation
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: TasksView(
              controller: harness.tasksCtrl,
              onOpenCalendarDate: (d) => openedCalendarDate = d,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Prepare Budget Sheet'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Due Date: ${SharedDateFormatter.formatDual(dueDay, useAmharic: false)}',
          ),
          findsOneWidget,
        );
        final scheduledLink = find.text(
          'Scheduled: ${SharedDateFormatter.formatDual(today, useAmharic: false)}',
        );
        await tester.ensureVisible(scheduledLink);
        await tester.pumpAndSettle();
        await tester.tap(scheduledLink);
        await tester.pumpAndSettle();
        expect(openedCalendarDate, today);
      },
    );
  });
}
