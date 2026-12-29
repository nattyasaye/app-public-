import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/tasks/tasks_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/calendar_repository.dart';
import 'package:personal_management_app/data/repositories/tasks_repository.dart';
import 'package:personal_management_app/domain/calendar/calendar_view_helpers.dart';
import 'package:personal_management_app/ui/screens/calendar_view.dart';

import 'support/sqlite_test_helper.dart';

void main() {
  configureSqliteForHostTests();

  group('Stage 3B — Week View, Ethiopian 13-Month Grid & Jump Nav', () {
    Future<
        ({
          AppDatabase db,
          CalendarController calendarCtrl,
          TasksController tasksCtrl,
        })> createWidgetHarness(
      WidgetTester tester, {
      Size surfaceSize = const Size(412, 915),
      Future<void> Function(
        CalendarController calendarCtrl,
        TasksController tasksCtrl,
      )? seed,
    }) async {
      await tester.binding.setSurfaceSize(surfaceSize);

      final fixture = await tester.runAsync(() async {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();

        final calCtrl = CalendarController(
          repository: DriftCalendarRepository(db),
        );
        final tasksCtrl = TasksController(
          repository: DriftTasksRepository(db),
        );

        await Future.wait([
          calCtrl.loadAll(),
          tasksCtrl.loadAll(),
        ]);

        if (seed != null) {
          await seed(calCtrl, tasksCtrl);
        }

        return (
          db: db,
          calendarCtrl: calCtrl,
          tasksCtrl: tasksCtrl,
        );
      });

      final harness = fixture!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 20));
        harness.calendarCtrl.dispose();
        harness.tasksCtrl.dispose();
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
      '1. CalendarViewHelpers builds Week ranges, All-Day/Timed splits, 13-month Ethiopian grids, and clamped jump dates',
      () {
        final pagume5 = CalendarDate.fromEthiopian(2018, 13, 5);
        final week = CalendarViewHelpers.buildWeekDates(pagume5);
        expect(week.length, 7);
        expect(week.first.weekday, 1);
        expect(week.last.weekday, 7);
        expect(week.last.toEthiopian().year, 2019);
        expect(week.last.toEthiopian().month, 1);

        final stepped = CalendarViewHelpers.stepWeekDate(pagume5, 1);
        expect(stepped.toIsoString(), '2026-09-17');

        final pagume2018 = CalendarViewHelpers.buildCalendarMonthGrid(
          CalendarDate.fromEthiopian(2018, 13, 1),
          CalendarSystem.ethiopian,
        );
        expect(pagume2018.month, 13);
        expect(pagume2018.daysInMonth, 5);
        expect(pagume2018.isLeapYear, isFalse);

        final pagume2019 = CalendarViewHelpers.buildCalendarMonthGrid(
          CalendarDate.fromEthiopian(2019, 13, 1),
          CalendarSystem.ethiopian,
        );
        expect(pagume2019.month, 13);
        expect(pagume2019.daysInMonth, 6);
        expect(pagume2019.isLeapYear, isTrue);

        final jan31 = CalendarDate(year: 2026, month: 1, day: 31);
        final febJump = CalendarViewHelpers.resolveDateForMonthJump(
          currentSelectedDate: jan31,
          system: CalendarSystem.gregorian,
          targetYear: 2026,
          targetMonth: 2,
        );
        expect(febJump.toIsoString(), '2026-02-28');

        final nehase30 = CalendarDate.fromEthiopian(2018, 12, 30);
        final pagumeJump = CalendarViewHelpers.resolveDateForMonthJump(
          currentSelectedDate: nehase30,
          system: CalendarSystem.ethiopian,
          targetYear: 2018,
          targetMonth: 13,
        );
        expect(pagumeJump.toEthiopian().day, 5);

        final split = CalendarViewHelpers.groupEventsForDaySplit(
          [
            CalendarEventEntity(
              id: 'all-1',
              title: 'All Day Event',
              dateIso: '2026-11-29',
              isAllDay: true,
              category: 'personal',
            ),
            CalendarEventEntity(
              id: 'timed-1',
              title: 'Clinic Visit',
              dateIso: '2026-11-29',
              startTime: '09:00',
              endTime: '10:00',
              category: 'health',
            ),
          ],
          CalendarDate(year: 2026, month: 11, day: 29),
          categoryFilter: 'all',
        );
        expect(split.allDayEvents.map((e) => e.id), ['all-1']);
        expect(split.timedEvents.map((e) => e.id), ['timed-1']);
      },
    );

    testWidgets(
      '2. Week view renders on compact layout, separates All-Day vs Timed events, navigates weeks, and adds events on selected day',
      (WidgetTester tester) async {
        final today = CalendarDate.today();
        final weekDates = CalendarViewHelpers.buildWeekDates(today);
        final targetDay = weekDates[2]; // Wednesday

        final harness = await createWidgetHarness(
          tester,
          surfaceSize: const Size(412, 915),
          seed: (calCtrl, tasksCtrl) async {
            await calCtrl.createEvent(
              title: 'Company Holiday',
              dateIso: targetDay.toIsoString(),
              isAllDay: true,
              category: 'work',
            );
            await calCtrl.createEvent(
              title: 'Dentist Visit',
              dateIso: targetDay.toIsoString(),
              startTime: '14:00',
              endTime: '15:00',
              category: 'health',
              hasReminder: true,
            );
            await tasksCtrl.createTask(
              title: 'Submit Expense Sheet',
              dueDate: targetDay,
            );
            calCtrl.setSelectedCalendarDate(targetDay);
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(
              calendarController: harness.calendarCtrl,
              tasksController: harness.tasksCtrl,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Week'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Week of '), findsOneWidget);
        expect(find.text('ALL-DAY & MULTI-DAY'), findsOneWidget);
        expect(find.text('TIMED SCHEDULE'), findsOneWidget);
        expect(find.text('Company Holiday'), findsWidgets);
        expect(find.text('Dentist Visit'), findsWidgets);
        expect(find.text('Submit Expense Sheet'), findsWidgets);

        // Next week moves selected date +7 days cleanly
        await tester.tap(find.byTooltip('Next Week'));
        await tester.pumpAndSettle();
        expect(
          harness.calendarCtrl.state.selectedCalendarDate,
          targetDay.addDays(7),
        );

        // Previous week returns to targetDay
        await tester.tap(find.byTooltip('Previous Week'));
        await tester.pumpAndSettle();
        expect(harness.calendarCtrl.state.selectedCalendarDate, targetDay);

        // Add Event from Selected Day header defaults to targetDay
        await tester.tap(find.widgetWithText(TextButton, 'Add Event'));
        await tester.pumpAndSettle();

        final titleField = find.widgetWithText(TextFormField, '');
        expect(titleField, findsWidgets);
        await tester.enterText(titleField.first, 'Week Sync');
        await tester.pumpAndSettle();

        final submitButton = find.widgetWithText(FilledButton, 'Add Event');
        await tester.ensureVisible(submitButton);
        await tester.pumpAndSettle();
        await tester.tap(submitButton);
        await pumpUntil(
          tester,
          () => harness.calendarCtrl.state.events
              .any((e) => e.title == 'Week Sync'),
          reason: 'Expected new event created from Week view',
        );
      },
    );

    testWidgets(
      '3. Switches between Gregorian and Ethiopian 13-month grid, navigates Pagume, and jumps via Month/Year dialog',
      (WidgetTester tester) async {
        final pagume5 = CalendarDate.fromEthiopian(2018, 13, 5);
        final harness = await createWidgetHarness(
          tester,
          surfaceSize: const Size(1000, 1200),
          seed: (calCtrl, _) async {
            await calCtrl.createEvent(
              title: 'New Year Eve Dinner',
              dateIso: pagume5.toIsoString(),
              isAllDay: true,
              category: 'family',
            );
            calCtrl.setSelectedCalendarDate(pagume5);
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: harness.calendarCtrl),
          ),
        );
        await tester.pumpAndSettle();

        // Switch primary grid to Ethiopian via Calendar options sheet
        await tester.tap(find.byTooltip('Calendar options & filters'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ethiopian'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close options'));
        await tester.pumpAndSettle();

        expect(
          harness.calendarCtrl.state.primaryCalendarSystem,
          CalendarSystem.ethiopian,
        );
        expect(find.text('Pagume 2018 E.C.'), findsOneWidget);
        expect(
          find.textContaining('Pagume 2018 E.C. · 13th month (5 days)'),
          findsOneWidget,
        );
        expect(find.text('New Year Eve Dinner'), findsOneWidget);

        // Open Month & Year Jump dialog and jump to 2019 leap year Pagume (6d)
        await tester.tap(find.text('Pagume 2018 E.C.'));
        await tester.pumpAndSettle();

        expect(find.text('Ethiopian Month & Year'), findsOneWidget);
        expect(find.text('Ordinary year (Pagume 5d)'), findsOneWidget);

        await tester.tap(find.byTooltip('Next Year'));
        await tester.pumpAndSettle();

        expect(find.text('2019 E.C.'), findsOneWidget);
        expect(find.text('Leap year (Pagume 6d)'), findsOneWidget);
        expect(find.text('13th · 6d'), findsOneWidget);

        await tester.tap(find.text('Pagume'));
        await tester.pumpAndSettle();

        expect(
          harness.calendarCtrl.state.selectedCalendarDate.toIsoString(),
          '2027-09-10',
        );
        expect(
          find.textContaining('Pagume 2019 E.C. · 13th month (6 days'),
          findsOneWidget,
        );

        // Switch back to Gregorian via Calendar options sheet and confirm canonical date preserved
        await tester.tap(find.byTooltip('Calendar options & filters'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Gregorian'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close options'));
        await tester.pumpAndSettle();
        expect(find.text('September 2027'), findsOneWidget);
        expect(
          harness.calendarCtrl.state.selectedCalendarDate.toIsoString(),
          '2027-09-10',
        );
      },
    );
  });
}
