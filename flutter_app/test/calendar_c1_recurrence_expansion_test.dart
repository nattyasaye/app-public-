import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/calendar_repository.dart';
import 'package:personal_management_app/domain/calendar/calendar_reminder_engine.dart';
import 'package:personal_management_app/domain/calendar/calendar_view_helpers.dart';
import 'package:personal_management_app/domain/tasks/task_calendar_engine.dart';
import 'package:personal_management_app/ui/screens/calendar_view.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_agenda_range_helper.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_day_timeline_helper.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_event_cards.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_activity_helper.dart';

import 'support/sqlite_test_helper.dart';

void main() {
  configureSqliteForHostTests();

  group('Stage 1.1 — Calendar UI Recurrence Expansion (Domain)', () {
    test(
      '1. Expands daily, weekly, monthly, and yearly recurrences strictly '
      'within requested range and respects start/none boundaries',
      () {
        final daily = CalendarEventEntity(
          id: 'evt-daily',
          title: 'Standup',
          dateIso: '2026-12-28',
          startTime: '09:00',
          recurrence: 'daily',
        );
        expect(daily.occursOn(CalendarDate(year: 2026, month: 12, day: 27)),
            isFalse);
        expect(daily.occursOn(CalendarDate(year: 2026, month: 12, day: 28)),
            isTrue);
        expect(
            daily.occursOn(CalendarDate(year: 2027, month: 1, day: 2)), isTrue);

        final dailyRange = daily.occurrenceRangesInRange(
          DateRange(
            start: CalendarDate(year: 2026, month: 12, day: 26),
            end: CalendarDate(year: 2027, month: 1, day: 2),
          ),
        );
        expect(
          dailyRange.map((r) => r.start.toIsoString()).toList(),
          <String>[
            '2026-12-28',
            '2026-12-29',
            '2026-12-30',
            '2026-12-31',
            '2027-01-01',
            '2027-01-02',
          ],
        );

        final weekly = CalendarEventEntity(
          id: 'evt-weekly',
          title: 'Weekly Review',
          dateIso: '2026-11-20', // Friday
          startTime: '15:00',
          recurrence: 'WEEKLY',
        );
        final weeklyRange = weekly.occurrenceRangesInRange(
          DateRange(
            start: CalendarDate(year: 2026, month: 11, day: 27),
            end: CalendarDate(year: 2026, month: 12, day: 18),
          ),
        );
        expect(
          weeklyRange.map((r) => r.start.toIsoString()).toList(),
          <String>[
            '2026-11-27',
            '2026-12-04',
            '2026-12-11',
            '2026-12-18',
          ],
        );
        expect(
          weekly.occursOn(CalendarDate(year: 2026, month: 11, day: 13)),
          isFalse,
        );
        expect(
          weekly.occursOn(CalendarDate(year: 2026, month: 12, day: 10)),
          isFalse,
        );

        final nonRecurringNone = CalendarEventEntity(
          id: 'evt-none',
          title: 'One-off',
          dateIso: '2026-12-01',
          recurrence: 'none',
        );
        expect(nonRecurringNone.isRecurring, isFalse);
        expect(
          nonRecurringNone.occurrenceRangesInRange(
            DateRange(
              start: CalendarDate(year: 2026, month: 12, day: 2),
              end: CalendarDate(year: 2026, month: 12, day: 31),
            ),
          ),
          isEmpty,
        );

        final nonRecurringNull = CalendarEventEntity(
          id: 'evt-null',
          title: 'One-off Null',
          dateIso: '2026-12-01',
        );
        expect(nonRecurringNull.isRecurring, isFalse);
        expect(
          nonRecurringNull.occursOn(
            CalendarDate(year: 2026, month: 12, day: 2),
          ),
          isFalse,
        );
      },
    );

    test(
      '2. Handles month-end clamping, leap-year Feb 29, century non-leap 2100, '
      'and matches CalendarReminderEngine exactly',
      () {
        final monthly31 = CalendarEventEntity(
          id: 'evt-m31',
          title: 'Month-end Close',
          dateIso: '2026-01-31',
          startTime: '09:00',
          hasReminder: true,
          recurrence: 'monthly',
        );
        final projectedMonthly = monthly31.occurrenceRangesInRange(
          DateRange(
            start: CalendarDate(year: 2026, month: 1, day: 1),
            end: CalendarDate(year: 2026, month: 6, day: 30),
          ),
        );
        final reminderMonthly =
            CalendarReminderEngine.upcomingOccurrenceDatesForEvent(
          monthly31,
          nowUtc: DateTime.utc(2026, 1, 15, 6, 0),
          maxCount: 6,
        );
        expect(
          projectedMonthly.map((r) => r.start.toIsoString()).toList(),
          reminderMonthly.map((d) => d.toIsoString()).toList(),
        );
        expect(
          projectedMonthly.map((r) => r.start.toIsoString()).toList(),
          <String>[
            '2026-01-31',
            '2026-02-28',
            '2026-03-31',
            '2026-04-30',
            '2026-05-31',
            '2026-06-30',
          ],
        );

        // Leap year 2028 preserves Feb 29 for monthly-31 anchor.
        expect(
          monthly31.occursOn(CalendarDate(year: 2028, month: 2, day: 29)),
          isTrue,
        );
        expect(
          monthly31.occursOn(CalendarDate(year: 2028, month: 2, day: 28)),
          isFalse,
        );

        // Yearly Feb 29 matches CalendarReminderEngine across leap/non-leap.
        final yearlyLeap = CalendarEventEntity(
          id: 'evt-leap',
          title: 'Leap Day Review',
          dateIso: '2024-02-29',
          isAllDay: true,
          hasReminder: true,
          recurrence: 'yearly',
        );
        final projectedYearly = yearlyLeap.occurrenceRangesInRange(
          DateRange(
            start: CalendarDate(year: 2027, month: 1, day: 1),
            end: CalendarDate(year: 2029, month: 12, day: 31),
          ),
        );
        final reminderYearly =
            CalendarReminderEngine.upcomingOccurrenceDatesForEvent(
          yearlyLeap,
          nowUtc: DateTime.utc(2026, 12, 5, 6, 0),
          maxCount: 3,
        );
        expect(
          projectedYearly.map((r) => r.start.toIsoString()).toList(),
          reminderYearly.map((d) => d.toIsoString()).toList(),
        );
        expect(
          projectedYearly.map((r) => r.start.toIsoString()).toList(),
          <String>[
            '2027-02-28',
            '2028-02-29',
            '2029-02-28',
          ],
        );
        expect(
          yearlyLeap.occursOn(CalendarDate(year: 2028, month: 2, day: 28)),
          isFalse,
        );
        expect(
          yearlyLeap.occursOn(CalendarDate(year: 2025, month: 3, day: 1)),
          isFalse,
        );

        // Century non-leap year 2100 clamps Feb 29 -> Feb 28; 2104 restores 29.
        expect(
          yearlyLeap.occursOn(CalendarDate(year: 2100, month: 2, day: 28)),
          isTrue,
        );
        expect(
          yearlyLeap.occursOn(CalendarDate(year: 2104, month: 2, day: 29)),
          isTrue,
        );
      },
    );

    test(
      '3. Preserves multi-day duration across month-end, year-end, and leap '
      'boundaries and preserves all overlapping daily multi-day recurrences',
      () {
        final monthlySpan = CalendarEventEntity(
          id: 'evt-mspan',
          title: 'Closeout Sprint',
          dateIso: '2026-01-31',
          endDateIso: '2026-02-02', // 3-day span
          startTime: '09:00',
          endTime: '17:00',
          recurrence: 'monthly',
        );
        expect(monthlySpan.spanInDays, 3);

        final feb28Info = CalendarViewHelpers.describeMultiDayEvent(
          monthlySpan,
          targetDate: CalendarDate(year: 2026, month: 2, day: 28),
        );
        expect(feb28Info.startDate.toIsoString(), '2026-02-28');
        expect(feb28Info.endDate.toIsoString(), '2026-03-02');
        expect(feb28Info.spanDays, 3);
        expect(feb28Info.dayIndex, 1);
        expect(feb28Info.dayProgressLabel, 'Day 1 of 3');
        expect(feb28Info.position, MultiDayEventPosition.start);

        final mar01Info = CalendarViewHelpers.describeMultiDayEvent(
          monthlySpan,
          targetDate: CalendarDate(year: 2026, month: 3, day: 1),
        );
        expect(mar01Info.dayIndex, 2);
        expect(mar01Info.dayProgressLabel, 'Day 2 of 3');
        expect(mar01Info.position, MultiDayEventPosition.middle);
        expect(mar01Info.contextTimeLabel, 'Continues all day');

        final mar02Info = CalendarViewHelpers.describeMultiDayEvent(
          monthlySpan,
          targetDate: CalendarDate(year: 2026, month: 3, day: 2),
        );
        expect(mar02Info.dayIndex, 3);
        expect(mar02Info.dayProgressLabel, 'Day 3 of 3');
        expect(mar02Info.position, MultiDayEventPosition.end);

        // Year-boundary multi-day yearly event (4 days).
        final yearBoundary = CalendarEventEntity(
          id: 'evt-ybound',
          title: 'Year-End Retreat',
          dateIso: '2026-12-30',
          endDateIso: '2027-01-02',
          isAllDay: true,
          recurrence: 'yearly',
        );
        expect(
          yearBoundary.occursOn(CalendarDate(year: 2028, month: 1, day: 2)),
          isTrue,
        );
        expect(
          yearBoundary.occursOn(CalendarDate(year: 2028, month: 1, day: 3)),
          isFalse,
        );

        // Leap-year multi-day yearly event preserves 3-day duration.
        final leapSpan = CalendarEventEntity(
          id: 'evt-lspan',
          title: 'Leap Summit',
          dateIso: '2024-02-28',
          endDateIso: '2024-03-01', // 3 days in 2024
          isAllDay: true,
          recurrence: 'yearly',
        );
        final nonLeapOcc = leapSpan.occurrenceRangeOn(
          CalendarDate(year: 2025, month: 3, day: 2),
        );
        expect(nonLeapOcc, isNotNull);
        expect(nonLeapOcc!.start.toIsoString(), '2025-02-28');
        expect(nonLeapOcc.end.toIsoString(), '2025-03-02');
        expect(nonLeapOcc.lengthInDays, 3);

        // Overlapping daily 3-day event preserves all distinct occurrences
        // covering the agenda window (A: Jan 3-5, B: Jan 4-6, C: Jan 5-7,
        // D: Jan 6-8, E: Jan 7-9).
        final overlappingDaily = CalendarEventEntity(
          id: 'evt-overlap',
          title: 'Rolling Shift',
          dateIso: '2026-01-01',
          endDateIso: '2026-01-03',
          isAllDay: true,
          recurrence: 'daily',
        );
        final agendaRes = CalendarViewHelpers.filterEventsForAgenda(
          events: <CalendarEventEntity>[overlappingDaily],
          range: DateRange(
            start: CalendarDate(year: 2026, month: 1, day: 5),
            end: CalendarDate(year: 2026, month: 1, day: 7),
          ),
          categoryFilter: 'all',
        );
        expect(
          agendaRes.inRange.map((e) => e.occurrenceKey).toList(),
          <String>[
            'evt-overlap@2026-01-03',
            'evt-overlap@2026-01-04',
            'evt-overlap@2026-01-05',
            'evt-overlap@2026-01-06',
            'evt-overlap@2026-01-07',
          ],
        );
        expect(
          agendaRes.inRange.map((e) => e.effectiveSortDateIso).toList(),
          <String>[
            '2026-01-05',
            '2026-01-05',
            '2026-01-05',
            '2026-01-06',
            '2026-01-07',
          ],
        );
        expect(
          agendaRes.inRange
              .map(
                (e) => '${e.resolvedOccurrenceStart.toIsoString()}..'
                    '${e.resolvedOccurrenceEnd.toIsoString()}',
              )
              .toList(),
          <String>[
            '2026-01-03..2026-01-05',
            '2026-01-04..2026-01-06',
            '2026-01-05..2026-01-07',
            '2026-01-06..2026-01-08',
            '2026-01-07..2026-01-09',
          ],
        );
        expect(
          agendaRes.inRange.map((e) => e.continuesFromBeforeWindow).toList(),
          <bool>[true, true, false, false, false],
        );
        expect(
          agendaRes.inRange.every((e) => identical(e.event, overlappingDaily)),
          isTrue,
        );
      },
    );

    test(
      '4. Projects consistently across Month, Week, Day, DayTicker, and Agenda '
      'while handling out-of-window counts, ongoing spans, and extreme bounds',
      () {
        final weeklySpan = CalendarEventEntity(
          id: 'evt-wspan',
          title: 'Field Sprint',
          dateIso: '2026-01-01',
          endDateIso: '2026-01-03',
          isAllDay: true,
          recurrence: 'weekly',
        );
        final targetDay = CalendarDate(year: 2026, month: 1, day: 9);

        // Month cell indicators
        final monthCell = CalendarViewHelpers.filterEventsForMonthCell(
          <CalendarEventEntity>[weeklySpan],
          targetDay,
          categoryFilter: 'all',
        );
        expect(monthCell.hasEvents, isTrue);
        expect(monthCell.hasMultiDayEvents, isTrue);
        expect(monthCell.multiDayContinuesFromPrev, isTrue);
        expect(monthCell.multiDayContinuesToNext, isTrue);
        expect(identical(monthCell.events.single, weeklySpan), isTrue);

        // Month activity helper (Compact/Stacked/List)
        final monthActivity = CalendarMonthActivityHelper.buildDayActivity(
          date: targetDay,
          events: <CalendarEventEntity>[weeklySpan],
          monthOccurrences: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
        );
        expect(monthActivity.uniqueEventCount, 1);
        expect(monthActivity.eventIndicators.multiDayContinuesFromPrev, isTrue);
        expect(monthActivity.eventIndicators.multiDayContinuesToNext, isTrue);
        expect(monthActivity.items.single.timeLabel, 'All Day · Continues');
        expect(identical(monthActivity.items.single.event, weeklySpan), isTrue);

        // Week split & Day view
        final weekSplit = CalendarViewHelpers.groupEventsForDaySplit(
          <CalendarEventEntity>[weeklySpan],
          targetDay,
          categoryFilter: 'all',
        );
        final dayEvents = CalendarViewHelpers.filterEventsForDay(
          <CalendarEventEntity>[weeklySpan],
          targetDay,
          categoryFilter: 'all',
        );
        expect(weekSplit.allDayEvents.map((e) => e.id), <String>['evt-wspan']);
        expect(dayEvents.map((e) => e.id), <String>['evt-wspan']);

        // DayTicker activity
        final tickerActivity = CalendarAgendaRangeHelper.buildDayTickerActivity(
          date: targetDay,
          events: <CalendarEventEntity>[weeklySpan],
          projectedTasks: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
        );
        expect(tickerActivity.hasEvents, isTrue);

        // Agenda includes ongoing-before-window occurrence + next occurrence
        final agenda = CalendarAgendaRangeHelper.buildContinuousAgendaSections(
          range: DateRange(
            start: CalendarDate(year: 2026, month: 1, day: 9),
            end: CalendarDate(year: 2026, month: 1, day: 20),
          ),
          events: <CalendarEventEntity>[weeklySpan],
          projectedTasks: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
          searchQuery: '',
          today: targetDay,
          selectedDate: targetDay,
        );
        expect(
          agenda.sections.map((s) => s.dateIso).toList(),
          <String>['2026-01-09', '2026-01-15'],
        );
        expect(
          agenda.sections.first.ongoingBeforeRangeEventIds
              .contains('evt-wspan'),
          isTrue,
        );
        expect(
          agenda.sections.last.ongoingBeforeRangeEventIds.contains('evt-wspan'),
          isFalse,
        );
        expect(agenda.earlierEventCount, 0);
        expect(agenda.laterEventCount, 0);
        expect(weeklySpan.dateIso, '2026-01-01');
        expect(weeklySpan.endDateIso, '2026-01-03');

        // Yearly event outside mid-year window reports both earlier & later.
        final yearly = CalendarEventEntity(
          id: 'evt-ann',
          title: 'Anniversary',
          dateIso: '2026-01-10',
          recurrence: 'yearly',
        );
        final midYear = CalendarViewHelpers.filterEventsForAgenda(
          events: <CalendarEventEntity>[yearly],
          range: DateRange(
            start: CalendarDate(year: 2026, month: 6, day: 1),
            end: CalendarDate(year: 2026, month: 8, day: 1),
          ),
          categoryFilter: 'all',
        );
        expect(midYear.inRange, isEmpty);
        expect(midYear.earlierCount, 1);
        expect(midYear.laterCount, 1);
        expect(midYear.latestEarlierDate?.toIsoString(), '2026-01-10');
        expect(midYear.earliestLaterDate?.toIsoString(), '2027-01-10');

        // Future-start recurring event only reports laterCount.
        final futureMonthly = CalendarEventEntity(
          id: 'evt-fut',
          title: 'Future Billing',
          dateIso: '2027-06-01',
          recurrence: 'monthly',
        );
        final futureRes = CalendarViewHelpers.filterEventsForAgenda(
          events: <CalendarEventEntity>[futureMonthly],
          range: DateRange(
            start: CalendarDate(year: 2026, month: 6, day: 1),
            end: CalendarDate(year: 2026, month: 8, day: 1),
          ),
          categoryFilter: 'all',
        );
        expect(futureRes.earlierCount, 0);
        expect(futureRes.laterCount, 1);
        expect(futureRes.earliestLaterDate?.toIsoString(), '2027-06-01');

        // Extreme year-9999 upper bound does not throw.
        final extreme = CalendarEventEntity(
          id: 'evt-max',
          title: 'Far Future',
          dateIso: '9999-12-30',
          recurrence: 'daily',
        );
        expect(
          () => extreme.occurrenceRangesInRange(
            DateRange(
              start: CalendarDate(year: 9999, month: 12, day: 29),
              end: CalendarDate(year: 9999, month: 12, day: 31),
            ),
          ),
          returnsNormally,
        );
        expect(
          extreme.nextOccurrenceStartAfter(
            CalendarDate(year: 9999, month: 12, day: 31),
          ),
          isNull,
        );

        // Ethiopian/Gregorian JDN equivalence remains intact on projected date.
        final projected = CalendarDate(year: 2026, month: 9, day: 11);
        final eth = projected.toEthiopian();
        expect(CalendarDate.fromEthiopian(eth.year, eth.month, eth.day),
            projected);
      },
    );
  });

  group('Stage 1.1 — Calendar UI Recurrence Expansion (Persistence & UI)', () {
    test(
      '5. Repository returns projected occurrences by date without duplicating '
      'or mutating stored SQLite rows',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        addTearDown(db.close);

        final repo = DriftCalendarRepository(db);
        final created = await repo.createEvent(
          CalendarEventEntity(
            id: 'evt-db-rec',
            title: 'Weekly Sync',
            dateIso: '2026-12-01',
            startTime: '10:00',
            endTime: '11:00',
            recurrence: 'weekly',
          ),
        );

        final onAnchor = await repo.getEvents(dateIso: '2026-12-01');
        final onNextWeek = await repo.getEvents(dateIso: '2026-12-08');
        final onOffDay = await repo.getEvents(dateIso: '2026-12-09');
        final allRows = await repo.getEvents();

        expect(onAnchor.map((e) => e.id), <String>[created.id]);
        expect(onNextWeek.map((e) => e.id), <String>[created.id]);
        expect(onNextWeek.single.dateIso, '2026-12-01');
        expect(onOffDay, isEmpty);
        expect(allRows.length, 1);
      },
    );

    testWidgets(
      '6. Recurring event displays on projected date across Month, Week, Day, '
      'and Agenda and preserves original dateIso when tapped to edit',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 915));
        final today = CalendarDate.today();
        final anchorDate =
            today.subtractDays(7); // Weekly occurrence lands today

        final fixture = await tester.runAsync(() async {
          final db = AppDatabase(NativeDatabase.memory());
          await db.ensureInitialized();
          final calCtrl = CalendarController(
            repository: DriftCalendarRepository(db),
          );
          await calCtrl.loadAll();
          await calCtrl.createEvent(
            title: 'Weekly Planning',
            dateIso: anchorDate.toIsoString(),
            startTime: '10:00',
            endTime: '11:00',
            recurrence: 'weekly',
          );
          calCtrl.setSelectedCalendarDate(today);
          return (db: db, calCtrl: calCtrl);
        });

        final harness = fixture!;
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 20));
          harness.calCtrl.dispose();
          await tester.runAsync(harness.db.close);
          await tester.binding.setSurfaceSize(null);
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: harness.calCtrl),
          ),
        );
        await tester.pumpAndSettle();

        // Month view displays projected occurrence for today.
        expect(find.text('Weekly Planning'), findsOneWidget);

        // Week view displays projected occurrence.
        await tester.tap(find.text('Week'));
        await tester.pumpAndSettle();
        expect(find.text('Weekly Planning'), findsWidgets);

        // Day view displays projected occurrence.
        await tester.tap(find.text('Day'));
        await tester.pumpAndSettle();
        expect(find.text('Weekly Planning'), findsOneWidget);

        // Agenda view displays projected occurrence and preserves original ID.
        await tester.tap(find.text('Agenda'));
        await tester.pumpAndSettle();
        expect(find.text('Weekly Planning'), findsWidgets);

        // Tapping the occurrence opens Edit Event with original stored dateIso.
        final occurrenceFinder = find.text('Weekly Planning').first;
        await tester.ensureVisible(occurrenceFinder);
        await tester.pumpAndSettle();
        await tester.tap(occurrenceFinder);
        await tester.pumpAndSettle();
        expect(find.text('Edit Event'), findsOneWidget);
        expect(
          find.text('Date: ${anchorDate.toIsoString()}'),
          findsOneWidget,
        );

        // Still exactly one stored row in SQLite.
        final storedRows = await tester.runAsync(
          () => DriftCalendarRepository(harness.db).getEvents(),
        );
        expect(storedRows!.length, 1);
        expect(storedRows.single.dateIso, anchorDate.toIsoString());
      },
    );

    testWidgets(
      '7. CalendarEventCard with showDateChip renders projected occurrence '
      'date instead of series anchor date',
      (WidgetTester tester) async {
        final monthly = CalendarEventEntity(
          id: 'evt-chip',
          title: 'Rent Due',
          dateIso: '2026-01-31',
          endDateIso: '2026-02-02',
          isAllDay: true,
          recurrence: 'monthly',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: CalendarEventCard(
                event: monthly,
                forDate: CalendarDate(year: 2026, month: 2, day: 28),
                showDateChip: true,
                onTap: () {},
              ),
            ),
          ),
        );

        expect(find.text('FEB'), findsOneWidget);
        expect(find.text('28'), findsOneWidget);
        expect(find.text('→ Mar 2'), findsOneWidget);
        expect(find.text('Day 1 of 3'), findsOneWidget);
        expect(find.text('JAN'), findsNothing);
      },
    );

    test(
      '8. Three-day daily recurrence preserves A/B/C identities, ranges, '
      'continuation flags, and duplicate suppression across Month, Week, Day, '
      'and Agenda',
      () {
        // Mon 2026-01-05..Wed 2026-01-07 (A)
        // Tue 2026-01-06..Thu 2026-01-08 (B)
        // Wed 2026-01-07..Fri 2026-01-09 (C)
        final rolling = CalendarEventEntity(
          id: 'evt-3d-daily',
          title: 'Three-Day Shift',
          dateIso: '2026-01-05',
          endDateIso: '2026-01-07',
          isAllDay: true,
          recurrence: 'daily',
        );
        final wed = CalendarDate(year: 2026, month: 1, day: 7);
        const expectedKeys = <String>[
          'evt-3d-daily@2026-01-05',
          'evt-3d-daily@2026-01-06',
          'evt-3d-daily@2026-01-07',
        ];
        const expectedRanges = <String>[
          '2026-01-05..2026-01-07',
          '2026-01-06..2026-01-08',
          '2026-01-07..2026-01-09',
        ];

        // Pass duplicate copies of the exact same stored entity to confirm
        // duplicate suppression removes true duplicates without collapsing A/B/C.
        final duplicatedInput = <CalendarEventEntity>[rolling, rolling];

        // Month cell + activity helper
        final monthCell = CalendarViewHelpers.filterEventsForMonthCell(
          duplicatedInput,
          wed,
          categoryFilter: 'all',
        );
        expect(
          monthCell.occurrences.map((o) => o.occurrenceKey).toList(),
          expectedKeys,
        );
        expect(monthCell.multiDayContinuesFromPrev, isTrue);
        expect(monthCell.multiDayContinuesToNext, isTrue);

        final monthActivity = CalendarMonthActivityHelper.buildDayActivity(
          date: wed,
          events: duplicatedInput,
          monthOccurrences: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
        );
        expect(monthActivity.uniqueEventCount, 3);
        expect(
          monthActivity.allDayEventOccurrences
              .map((o) => o.occurrenceKey)
              .toList(),
          expectedKeys,
        );
        expect(
          monthActivity.allDayEventOccurrences
              .map((o) =>
                  '${o.startDate.toIsoString()}..${o.endDate.toIsoString()}')
              .toList(),
          expectedRanges,
        );
        expect(
          monthActivity.items.map((i) => i.id).toList(),
          expectedKeys.map((k) => 'evt:$k').toList(),
        );
        expect(
          monthActivity.eventIndicators.multiDayContinuesFromPrev,
          isTrue,
        );
        expect(
          monthActivity.eventIndicators.multiDayContinuesToNext,
          isTrue,
        );
        expect(
          monthActivity.allDayEventOccurrences
              .every((o) => identical(o.event, rolling)),
          isTrue,
        );

        // Week split
        final weekSplit = CalendarViewHelpers.groupEventOccurrencesForDaySplit(
          duplicatedInput,
          wed,
          categoryFilter: 'all',
        );
        expect(
          weekSplit.allDayOccurrences.map((o) => o.occurrenceKey).toList(),
          expectedKeys,
        );

        // Day projection + timeline
        final dayOccurrences = CalendarViewHelpers.filterEventOccurrencesForDay(
          duplicatedInput,
          wed,
          categoryFilter: 'all',
        );
        expect(
          dayOccurrences.map((o) => o.occurrenceKey).toList(),
          expectedKeys,
        );
        final dayTimeline =
            CalendarDayTimelineHelper.buildDayTimelineForOccurrences(
          dayOccurrences: [...dayOccurrences, ...dayOccurrences],
          date: wed,
        );
        expect(dayTimeline.totalEventCount, 3);
        expect(
          dayTimeline.allDayOccurrences.map((o) => o.occurrenceKey).toList(),
          expectedKeys,
        );

        // Multi-day descriptions match each exact occurrence range on Wed.
        final descriptions = dayOccurrences
            .map(
              (occ) => CalendarViewHelpers.describeMultiDayEvent(
                occ.event,
                targetDate: wed,
                occurrenceRange: occ.range,
              ),
            )
            .toList();
        expect(
          descriptions.map((d) => d.dayProgressLabel).toList(),
          <String>['Day 3 of 3', 'Day 2 of 3', 'Day 1 of 3'],
        );
        expect(
          descriptions.map((d) => d.position).toList(),
          <MultiDayEventPosition>[
            MultiDayEventPosition.end,
            MultiDayEventPosition.middle,
            MultiDayEventPosition.start,
          ],
        );

        // Timed 3-day daily event keeps A (end timed), B (middle all-day),
        // and C (start timed) distinct in Day timeline overlap clusters.
        final timedRolling = CalendarEventEntity(
          id: 'evt-3d-timed',
          title: 'Timed Shift',
          dateIso: '2026-01-05',
          endDateIso: '2026-01-07',
          startTime: '09:00',
          endTime: '17:00',
          recurrence: 'daily',
        );
        final timedTimeline = CalendarDayTimelineHelper.buildDayTimeline(
          dayEvents: <CalendarEventEntity>[timedRolling, timedRolling],
          date: wed,
        );
        expect(timedTimeline.totalEventCount, 3);
        expect(
          timedTimeline.allDayOccurrences.map((o) => o.occurrenceKey).toList(),
          <String>['evt-3d-timed@2026-01-06'],
        );
        final timedBlocks = timedTimeline.timedClusters.single.blocks;
        expect(
          timedBlocks.map((b) => b.occurrence?.occurrenceKey).toList(),
          <String>['evt-3d-timed@2026-01-05', 'evt-3d-timed@2026-01-07'],
        );

        // Agenda continuous sections
        final agenda = CalendarAgendaRangeHelper.buildContinuousAgendaSections(
          range: DateRange(
            start: wed,
            end: CalendarDate(year: 2026, month: 1, day: 9),
          ),
          events: duplicatedInput,
          projectedTasks: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
          searchQuery: '',
          today: wed,
          selectedDate: wed,
        );
        final wedSection = agenda.sections.firstWhere(
          (s) => s.dateIso == '2026-01-07',
        );
        expect(
          wedSection.allDayEventOccurrences
              .map((o) => o.occurrenceKey)
              .toList(),
          expectedKeys,
        );
        expect(
          wedSection.allDayEventOccurrences
              .map((o) =>
                  '${o.startDate.toIsoString()}..${o.endDate.toIsoString()}')
              .toList(),
          expectedRanges,
        );
        // Only A and B started before Wednesday (window start); C starts on Wed.
        expect(
          wedSection.ongoingBeforeRangeOccurrenceKeys,
          <String>{
            'evt-3d-daily@2026-01-05',
            'evt-3d-daily@2026-01-06',
          },
        );
        expect(
          wedSection.ongoingBeforeRangeOccurrenceKeys
              .contains('evt-3d-daily@2026-01-07'),
          isFalse,
        );
        expect(
          wedSection.allDayEventOccurrences
              .every((o) => identical(o.event, rolling)),
          isTrue,
        );
      },
    );

    test(
      '9. Ten-day weekly recurrence preserves overlapping occurrences across '
      'Month, Week, Day, and Agenda without duplicates',
      () {
        // Occ 1: Jan 1..Jan 10
        // Occ 2: Jan 8..Jan 17
        // Occ 3: Jan 15..Jan 24
        final tenDayWeekly = CalendarEventEntity(
          id: 'evt-10d-weekly',
          title: 'Ten-Day Rotation',
          dateIso: '2026-01-01',
          endDateIso: '2026-01-10',
          isAllDay: true,
          recurrence: 'weekly',
        );
        final jan09 = CalendarDate(year: 2026, month: 1, day: 9);
        final jan16 = CalendarDate(year: 2026, month: 1, day: 16);

        final duplicated = <CalendarEventEntity>[tenDayWeekly, tenDayWeekly];

        // On Jan 9: Occ 1 (Day 9 of 10) and Occ 2 (Day 2 of 10) overlap.
        const jan09Keys = <String>[
          'evt-10d-weekly@2026-01-01',
          'evt-10d-weekly@2026-01-08',
        ];
        final month09 = CalendarMonthActivityHelper.buildDayActivity(
          date: jan09,
          events: duplicated,
          monthOccurrences: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
        );
        expect(
          month09.allDayEventOccurrences.map((o) => o.occurrenceKey).toList(),
          jan09Keys,
        );
        final week09 = CalendarViewHelpers.groupEventOccurrencesForDaySplit(
          duplicated,
          jan09,
          categoryFilter: 'all',
        );
        expect(
          week09.allDayOccurrences.map((o) => o.occurrenceKey).toList(),
          jan09Keys,
        );
        final day09 = CalendarViewHelpers.filterEventOccurrencesForDay(
          duplicated,
          jan09,
          categoryFilter: 'all',
        );
        expect(
          day09.map((o) => o.occurrenceKey).toList(),
          jan09Keys,
        );
        expect(
          day09
              .map(
                (occ) => CalendarViewHelpers.describeMultiDayEvent(
                  occ.event,
                  targetDate: jan09,
                  occurrenceRange: occ.range,
                ).dayProgressLabel,
              )
              .toList(),
          <String>['Day 9 of 10', 'Day 2 of 10'],
        );

        // Agenda starting Jan 16: Occ 2 (ongoing from before window) and
        // Occ 3 (ongoing from before window) both land on Jan 16.
        final agenda = CalendarAgendaRangeHelper.buildContinuousAgendaSections(
          range: DateRange(
            start: jan16,
            end: CalendarDate(year: 2026, month: 1, day: 20),
          ),
          events: duplicated,
          projectedTasks: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
          searchQuery: '',
          today: jan16,
          selectedDate: jan16,
        );
        final sec16 = agenda.sections.firstWhere(
          (s) => s.dateIso == '2026-01-16',
        );
        expect(
          sec16.allDayEventOccurrences.map((o) => o.occurrenceKey).toList(),
          <String>[
            'evt-10d-weekly@2026-01-08',
            'evt-10d-weekly@2026-01-15',
          ],
        );
        expect(
          sec16.allDayEventOccurrences
              .map((o) =>
                  '${o.startDate.toIsoString()}..${o.endDate.toIsoString()}')
              .toList(),
          <String>[
            '2026-01-08..2026-01-17',
            '2026-01-15..2026-01-24',
          ],
        );
        expect(
          sec16.ongoingBeforeRangeOccurrenceKeys,
          <String>{
            'evt-10d-weekly@2026-01-08',
            'evt-10d-weekly@2026-01-15',
          },
        );
      },
    );

    testWidgets(
      '10. Overlapping 3-day daily recurrence renders all three distinct '
      'occurrences in Month, Week, Day, and Agenda, keeps one SQLite row, and '
      'tapping any occurrence opens the original stored series',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 915));
        final today = CalendarDate.today();
        final anchorDate = today.subtractDays(2); // A starts 2d ago, ends today

        final fixture = await tester.runAsync(() async {
          final db = AppDatabase(NativeDatabase.memory());
          await db.ensureInitialized();
          final calCtrl = CalendarController(
            repository: DriftCalendarRepository(db),
          );
          await calCtrl.loadAll();
          await calCtrl.createEvent(
            title: 'Rolling Three-Day',
            dateIso: anchorDate.toIsoString(),
            endDateIso: today.toIsoString(),
            isAllDay: true,
            recurrence: 'daily',
          );
          calCtrl.setSelectedCalendarDate(today);
          return (db: db, calCtrl: calCtrl);
        });

        final harness = fixture!;
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 20));
          harness.calCtrl.dispose();
          await tester.runAsync(harness.db.close);
          await tester.binding.setSurfaceSize(null);
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: harness.calCtrl),
          ),
        );
        await tester.pumpAndSettle();

        // Month selected-day schedule shows all 3 overlapping occurrences.
        expect(find.text('Rolling Three-Day'), findsNWidgets(3));
        expect(find.text('Day 3 of 3'), findsOneWidget);
        expect(find.text('Day 2 of 3'), findsOneWidget);
        expect(find.text('Day 1 of 3'), findsOneWidget);

        // Day view timeline also preserves all 3 overlapping occurrences.
        await tester.tap(find.text('Day'));
        await tester.pumpAndSettle();
        expect(find.text('Rolling Three-Day'), findsNWidgets(3));
        expect(find.text('Day 3 of 3'), findsOneWidget);
        expect(find.text('Day 2 of 3'), findsOneWidget);
        expect(find.text('Day 1 of 3'), findsOneWidget);

        // Week view shows all 3 occurrences on today.
        await tester.tap(find.text('Week'));
        await tester.pumpAndSettle();
        expect(find.text('Rolling Three-Day'), findsAtLeastNWidgets(3));

        // Agenda view renders all 3 overlapping occurrences on today.
        await tester.tap(find.text('Agenda'));
        await tester.pumpAndSettle();
        expect(find.text('Rolling Three-Day'), findsAtLeastNWidgets(3));

        // Tapping an occurrence opens Edit Event with original stored dateIso.
        final occurrenceFinder = find.text('Rolling Three-Day').first;
        await tester.ensureVisible(occurrenceFinder);
        await tester.pumpAndSettle();
        await tester.tap(occurrenceFinder);
        await tester.pumpAndSettle();
        expect(find.text('Edit Event'), findsOneWidget);
        expect(
          find.text('Date: ${anchorDate.toIsoString()}'),
          findsOneWidget,
        );

        // Original single stored row in SQLite remains unmutated.
        final storedRows = await tester.runAsync(
          () => DriftCalendarRepository(harness.db).getEvents(),
        );
        expect(storedRows!.length, 1);
        expect(storedRows.single.dateIso, anchorDate.toIsoString());
        expect(storedRows.single.endDateIso, today.toIsoString());
      },
    );

    testWidgets(
      '11. CalendarEventCard renders distinct date chips and multi-day labels '
      'for overlapping occurrences A/B/C on the same date',
      (WidgetTester tester) async {
        final rolling = CalendarEventEntity(
          id: 'evt-card-overlap',
          title: 'Rolling Card',
          dateIso: '2026-01-05',
          endDateIso: '2026-01-07',
          isAllDay: true,
          recurrence: 'daily',
        );
        final wed = CalendarDate(year: 2026, month: 1, day: 7);
        final occurrences = rolling.occurrencesOn(wed);
        expect(occurrences.length, 3);

        final tappedEvents = <CalendarEventEntity>[];
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Column(
                children: [
                  for (final occ in occurrences)
                    CalendarEventCard(
                      event: occ.event,
                      occurrence: occ,
                      forDate: wed,
                      showDateChip: true,
                      onTap: () => tappedEvents.add(occ.event),
                    ),
                ],
              ),
            ),
          ),
        );

        expect(find.text('5'), findsOneWidget);
        expect(find.text('→ 7'), findsOneWidget);
        expect(find.text('Day 3 of 3'), findsOneWidget);

        expect(find.text('6'), findsOneWidget);
        expect(find.text('→ 8'), findsOneWidget);
        expect(find.text('Day 2 of 3'), findsOneWidget);

        expect(find.text('7'), findsOneWidget);
        expect(find.text('→ 9'), findsOneWidget);
        expect(find.text('Day 1 of 3'), findsOneWidget);

        // Tapping any occurrence card delivers the original stored event.
        await tester.tap(find.text('Day 3 of 3'));
        await tester.tap(find.text('Day 1 of 3'));
        expect(tappedEvents.length, 2);
        expect(tappedEvents.every((e) => identical(e, rolling)), isTrue);
      },
    );
  });
}
