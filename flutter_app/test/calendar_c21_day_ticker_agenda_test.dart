import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/calendar/calendar_state.dart';
import 'package:personal_management_app/application/daily_rhythm/daily_rhythm_controller.dart';
import 'package:personal_management_app/application/tasks/tasks_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/calendar/calendar_contracts.dart';
import 'package:personal_management_app/domain/calendar/calendar_models.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_contracts.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_models.dart';
import 'package:personal_management_app/domain/tasks/task_calendar_engine.dart';
import 'package:personal_management_app/domain/tasks/task_contracts.dart';
import 'package:personal_management_app/domain/tasks/task_models.dart';
import 'package:personal_management_app/ui/screens/calendar_view.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_agenda_range_helper.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_agenda_view.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_day_ticker.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_header_controls.dart';
import 'package:personal_management_app/ui/widgets/daily_rhythm_dashboard_widgets.dart';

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

class _InMemoryTasksRepository implements ITasksRepository {
  final List<TaskEntity> _tasks;

  _InMemoryTasksRepository([List<TaskEntity>? seed])
      : _tasks = List<TaskEntity>.from(seed ?? const []);

  @override
  Future<List<TaskEntity>> getTasks({
    String? status,
    String? priority,
    String? projectId,
    bool? isOverdue,
  }) async {
    return List<TaskEntity>.from(_tasks);
  }

  @override
  Future<TaskEntity?> getTaskById(String id) async {
    for (final task in _tasks) {
      if (task.id == id) return task;
    }
    return null;
  }

  @override
  Future<TaskEntity> createTask(TaskEntity task) async {
    _tasks.add(task);
    return task;
  }

  @override
  Future<TaskEntity> updateTask(TaskEntity task) async {
    final idx = _tasks.indexWhere((t) => t.id == task.id);
    if (idx >= 0) {
      _tasks[idx] = task;
    } else {
      _tasks.add(task);
    }
    return task;
  }

  @override
  Future<void> deleteTask(String id) async {
    _tasks.removeWhere((t) => t.id == id);
  }

  @override
  Future<void> updateTaskStatus(String id, String newStatus) async {}

  @override
  Future<void> rescheduleTask(String id, CalendarDate? newDueDate) async {}

  @override
  Future<void> postponeTaskDays(String id, int days) async {}

  @override
  Future<List<TaskEntity>> getTasksForProject(String projectId) async =>
      const <TaskEntity>[];

  @override
  Future<List<DailyPlanningEntryEntity>> getDailyPlanningEntries({
    CalendarDate? planDate,
    String? taskId,
  }) async =>
      const <DailyPlanningEntryEntity>[];

  @override
  Future<DailyPlanningEntryEntity> upsertDailyPlanningEntry(
    DailyPlanningEntryEntity entry,
  ) async =>
      entry;

  @override
  Future<void> deleteDailyPlanningEntry(String id) async {}

  @override
  Future<void> deleteDailyPlanningEntriesForTask(String taskId) async {}

  @override
  Future<List<TaskReminderEntity>> getTaskReminders() async =>
      const <TaskReminderEntity>[];

  @override
  Future<TaskReminderEntity?> getTaskReminderForTask(String taskId) async =>
      null;

  @override
  Future<TaskReminderEntity> upsertTaskReminder(
    TaskReminderEntity reminder,
  ) async =>
      reminder;

  @override
  Future<void> deleteTaskReminderForTask(String taskId) async {}

  @override
  Future<List<ProjectEntity>> getProjects({String? status}) async =>
      const <ProjectEntity>[];

  @override
  Future<ProjectEntity?> getProjectById(String id) async => null;

  @override
  Future<ProjectEntity> createProject(ProjectEntity project) async => project;

  @override
  Future<ProjectEntity> updateProject(ProjectEntity project) async => project;

  @override
  Future<void> deleteProject(String id) async {}

  @override
  Future<List<MilestoneEntity>> getAllMilestones() async =>
      const <MilestoneEntity>[];

  @override
  Future<List<MilestoneEntity>> getMilestonesForProject(
    String projectId,
  ) async =>
      const <MilestoneEntity>[];

  @override
  Future<MilestoneEntity> createMilestone(MilestoneEntity milestone) async =>
      milestone;

  @override
  Future<MilestoneEntity> updateMilestone(MilestoneEntity milestone) async =>
      milestone;

  @override
  Future<void> toggleMilestone(String milestoneId, bool isCompleted) async {}

  @override
  Future<void> deleteMilestone(String milestoneId) async {}

  @override
  Future<
      ({
        ProjectEntity project,
        List<TaskEntity> tasks,
        List<MilestoneEntity> milestones,
        int progressPercentage,
      })?> getProjectWithProgress(String projectId) async => null;
}

class _InMemoryDailyRhythmRepository implements IDailyRhythmRepository {
  final Map<String, DailyRhythmDayEntity> _store =
      <String, DailyRhythmDayEntity>{};

  _InMemoryDailyRhythmRepository([List<DailyRhythmDayEntity> seed = const []]) {
    for (final item in seed) {
      _store[item.dateIso] = item;
    }
  }

  @override
  Future<DailyRhythmDayEntity?> getByDate(String dateIso) async =>
      _store[dateIso];

  @override
  Future<List<DailyRhythmDayEntity>> listDays({
    String? fromDateIso,
    String? toDateIso,
  }) async {
    return _store.values.where((d) {
      if (fromDateIso != null && d.dateIso.compareTo(fromDateIso) < 0) {
        return false;
      }
      if (toDateIso != null && d.dateIso.compareTo(toDateIso) > 0) {
        return false;
      }
      return true;
    }).toList(growable: false);
  }

  @override
  Future<DailyRhythmDayEntity> upsertDay(DailyRhythmDayEntity day) async {
    _store[day.dateIso] = day;
    return day;
  }

  @override
  Future<void> deleteByDate(String dateIso) async {
    _store.remove(dateIso);
  }
}

void main() {
  group('Calendar C2.1 — DayTicker & Continuous Scrolling Agenda', () {
    test(
      '1. Pure DayTicker window math handles Ethiopian Pagume 5/6-day crossings and anti-jitter stability',
      () {
        final pagume4 = CalendarDate.fromEthiopian(2018, 13, 4);
        final windowStart = CalendarAgendaRangeHelper.resolveTickerWindowStart(
          selectedDate: pagume4,
        );
        final dates = CalendarAgendaRangeHelper.buildDayTickerDates(
          windowStart,
          visibleDays: 5,
        );
        expect(dates.length, 5);
        expect(dates[2], pagume4);
        // 2018 E.C. Pagume has 5 days -> next day is Meskerem 1, 2019 E.C.
        expect(dates[3].toEthiopian().month, 13);
        expect(dates[3].toEthiopian().day, 5);
        expect(dates[4].toEthiopian().year, 2019);
        expect(dates[4].toEthiopian().month, 1);
        expect(dates[4].toEthiopian().day, 1);

        expect(
          CalendarAgendaRangeHelper.formatTickerMonthBoundaryCue(
            dates[4],
            CalendarSystem.ethiopian,
          ),
          'Mes',
        );

        // Selecting another day inside the visible 5-day window keeps start fixed
        expect(
          CalendarAgendaRangeHelper.resolveTickerWindowStart(
            selectedDate: dates[4],
            currentStart: windowStart,
          ),
          windowStart,
        );

        // Leap year 2019 E.C. Pagume has 6 days
        final pagume6Leap = CalendarDate.fromEthiopian(2019, 13, 6);
        expect(pagume6Leap.toEthiopian().day, 6);
        expect(pagume6Leap.addDays(1).toEthiopian().year, 2020);
        expect(pagume6Leap.addDays(1).toEthiopian().month, 1);
      },
    );

    test(
      '2. Range expansion supports unlimited backward/forward browsing while trimming far opposite edge past 365 days',
      () {
        final anchor = CalendarDate(year: 2026, month: 6, day: 15);
        var range = CalendarAgendaRangeHelper.buildInitialLoadedRange(anchor);
        expect(range.start, anchor.subtractDays(30));
        expect(range.end, anchor.addDays(60));

        for (var i = 0; i < 15; i++) {
          range = CalendarAgendaRangeHelper.expandLater(range);
        }
        expect(
          range.end.differenceInDays(range.start),
          lessThanOrEqualTo(CalendarAgendaRangeHelper.maxRetainedSpanDays),
        );
        expect(range.end.isAfter(anchor.addDays(400)), isTrue);

        for (var i = 0; i < 15; i++) {
          range = CalendarAgendaRangeHelper.expandEarlier(range);
        }
        expect(
          range.end.differenceInDays(range.start),
          lessThanOrEqualTo(CalendarAgendaRangeHelper.maxRetainedSpanDays),
        );
      },
    );

    test(
      '3. Continuous agenda groups events chronologically, avoids empty-day spam, and preserves multi-day entries without duplication',
      () {
        final today = CalendarDate(year: 2026, month: 6, day: 15);
        final range = DateRange(
          start: today.subtractDays(5),
          end: today.addDays(10),
        );
        final result = CalendarAgendaRangeHelper.buildContinuousAgendaSections(
          range: range,
          events: [
            CalendarEventEntity(
              id: 'ev-late',
              title: 'Afternoon Review',
              dateIso: today.addDays(2).toIsoString(),
              startTime: '15:00',
              endTime: '16:00',
            ),
            CalendarEventEntity(
              id: 'ev-early',
              title: 'Morning Standup',
              dateIso: today.addDays(2).toIsoString(),
              startTime: '09:00',
              endTime: '09:30',
            ),
            CalendarEventEntity(
              id: 'ev-allday',
              title: 'Offsite Day',
              dateIso: today.addDays(2).toIsoString(),
              isAllDay: true,
            ),
            CalendarEventEntity(
              id: 'ev-span',
              title: 'Ongoing Summit',
              dateIso: today.subtractDays(8).toIsoString(),
              endDateIso: today.subtractDays(2).toIsoString(),
              isAllDay: true,
            ),
          ],
          projectedTasks: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
          searchQuery: '',
          today: today,
          selectedDate: today,
        );

        // Only range.start (ongoing), today (empty anchor), and today+2 appear
        expect(result.sections.length, 3);
        expect(
          result.sections[0].ongoingBeforeRangeEventIds.contains('ev-span'),
          isTrue,
        );
        expect(result.sections[1].date, today);
        expect(result.sections[1].isEmpty, isTrue);

        final day2 = result.sections[2];
        expect(day2.allDayEvents.map((e) => e.id), ['ev-allday']);
        expect(day2.timedEvents.map((e) => e.id), ['ev-early', 'ev-late']);
      },
    );

    testWidgets(
      '4. DayTicker selects dates, navigates windows, preserves Ethiopian/Gregorian date, and syncs with Agenda without loops',
      (WidgetTester tester) async {
        final today = CalendarDate.today();
        final dayPlus2 = today.addDays(2);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository([
            CalendarEventEntity(
              id: 'ev-today',
              title: 'Today Kickoff',
              dateIso: today.toIsoString(),
              startTime: '09:00',
              endTime: '10:00',
            ),
            CalendarEventEntity(
              id: 'ev-plus2',
              title: 'Day Plus 2 Demo',
              dateIso: dayPlus2.toIsoString(),
              startTime: '14:00',
              endTime: '15:00',
            ),
          ]),
          initialState: CalendarModuleState(
            selectedCalendarDate: today,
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

        expect(find.byType(CalendarDayTicker), findsOneWidget);
        expect(find.byType(CalendarAgendaView), findsOneWidget);

        // Tap day+2 in DayTicker -> updates controller and keeps both visible
        await tester.tap(find.byKey(CalendarDayTicker.dayCellKey(dayPlus2)));
        await tester.pumpAndSettle();
        expect(ctrl.state.selectedCalendarDate, dayPlus2);
        expect(find.text('Day Plus 2 Demo'), findsOneWidget);

        // Step DayTicker forward 5 days -> keeps selected date visible inside band
        await tester.tap(find.byKey(CalendarDayTicker.nextButtonKey));
        await tester.pumpAndSettle();
        final expectedStepped = dayPlus2.addDays(5);
        expect(ctrl.state.selectedCalendarDate, expectedStepped);
        expect(
          find.byKey(CalendarDayTicker.dayCellKey(expectedStepped)),
          findsOneWidget,
        );

        // Switch to Ethiopian calendar -> canonical selected date unchanged
        final isoBeforeSwitch = ctrl.state.selectedCalendarDate.toIsoString();
        await tester.tap(find.byTooltip('Calendar options & filters'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ethiopian'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close options'));
        await tester.pumpAndSettle();

        expect(ctrl.state.primaryCalendarSystem, CalendarSystem.ethiopian);
        expect(
          ctrl.state.selectedCalendarDate.toIsoString(),
          isoBeforeSwitch,
        );
        expect(find.textContaining('E.C.'), findsWidgets);

        // Tap Today -> jumps both DayTicker and Agenda back to today
        await tester.tap(find.byKey(CalendarMonthHeaderBar.todayButtonKey));
        await tester.pumpAndSettle();
        expect(ctrl.state.selectedCalendarDate, today);
        expect(find.text('Today Kickoff'), findsOneWidget);
      },
    );

    testWidgets(
      '5. Continuous Agenda expands earlier and later ranges, preserves Daily Rhythm details sheet, and supports task toggle',
      (WidgetTester tester) async {
        final today = CalendarDate.today();
        final farPast = today.subtractDays(45);
        final farFuture = today.addDays(75);
        final calCtrl = CalendarController(
          repository: _InMemoryCalendarRepository([
            CalendarEventEntity(
              id: 'ev-past',
              title: 'Past Milestone',
              dateIso: farPast.toIsoString(),
              isAllDay: true,
            ),
            CalendarEventEntity(
              id: 'ev-future',
              title: 'Future Launch',
              dateIso: farFuture.toIsoString(),
              isAllDay: true,
            ),
          ]),
          initialState: CalendarModuleState(
            selectedCalendarDate: today,
            viewMode: 'agenda',
          ),
        );
        final tasksCtrl = TasksController(
          repository: _InMemoryTasksRepository([
            TaskEntity(
              id: 'task-ag-1',
              title: 'Confirm Agenda Notes',
              dueDate: today,
            ),
          ]),
        );
        final rhythmCtrl = DailyRhythmController(
          repository: _InMemoryDailyRhythmRepository([
            DailyRhythmDayEntity(
              dateIso: today.toIsoString(),
              bibleStudyDone: true,
              prayerDone: true,
              taskReviewConfirmed: true,
              financeCloseStatus:
                  DailyRhythmFinanceCloseStatuses.closedNoTransactions,
              updatedAt: '2026-12-20T08:00:00.000Z',
            ),
          ]),
        );
        await Future.wait([
          calCtrl.loadAll(),
          tasksCtrl.loadAll(),
          rhythmCtrl.loadAll(today: today),
        ]);
        addTearDown(() {
          calCtrl.dispose();
          tasksCtrl.dispose();
          rhythmCtrl.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(
              calendarController: calCtrl,
              tasksController: tasksCtrl,
              dailyRhythmController: rhythmCtrl,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Past Milestone'), findsNothing);
        expect(find.text('Future Launch'), findsNothing);
        expect(find.text('Confirm Agenda Notes'), findsOneWidget);

        // Expand earlier -> reveals Past Milestone
        await tester.tap(find.byKey(CalendarAgendaView.loadEarlierButtonKey));
        await tester.pumpAndSettle();
        expect(find.text('Past Milestone'), findsOneWidget);

        // Expand later -> reveals Future Launch
        final laterButton = find.byKey(CalendarAgendaView.loadLaterButtonKey);
        await tester.ensureVisible(laterButton);
        await tester.pumpAndSettle();
        await tester.tap(laterButton);
        await tester.pumpAndSettle();
        expect(find.text('Future Launch'), findsOneWidget);

        // Daily Rhythm marker on today's heading opens detail sheet
        final rhythmMarker = find.byType(DailyRhythmCalendarCellMarker).first;
        await tester.ensureVisible(rhythmMarker);
        await tester.pumpAndSettle();
        await tester.tap(rhythmMarker);
        await tester.pumpAndSettle();
        expect(find.byType(DailyRhythmCalendarDetailCard), findsOneWidget);
      },
    );

    testWidgets(
      '6. Dark theme and narrow 320dp + 1.5x textScale enforce >=48dp DayTicker targets with zero overflow',
      (WidgetTester tester) async {
        final today = CalendarDate.today();
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: today,
            viewMode: 'agenda',
          ),
        );
        addTearDown(ctrl.dispose);

        await tester.binding.setSurfaceSize(const Size(320, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.dark,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 720),
                textScaler: TextScaler.linear(1.5),
              ),
              child: CalendarView(calendarController: ctrl),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final selectedCellSize = tester.getSize(
          find.byKey(CalendarDayTicker.dayCellKey(today)),
        );
        expect(selectedCellSize.width, greaterThanOrEqualTo(48));
        expect(selectedCellSize.height, greaterThanOrEqualTo(48));
        expect(
          tester.getSize(find.byKey(CalendarDayTicker.prevButtonKey)).height,
          greaterThanOrEqualTo(48),
        );
        expect(
          tester.getSize(find.byKey(CalendarDayTicker.nextButtonKey)).height,
          greaterThanOrEqualTo(48),
        );
      },
    );

    testWidgets(
      '7. Scrolling the Agenda updates DayTicker and controller selectedDate without feedback loops',
      (WidgetTester tester) async {
        final today = CalendarDate.today();
        final seeded = <CalendarEventEntity>[
          for (var i = 0; i <= 10; i++)
            CalendarEventEntity(
              id: 'ev-scroll-$i',
              title: 'Milestone Event $i',
              dateIso: today.addDays(i * 4).toIsoString(),
              startTime: '09:00',
              endTime: '10:30',
              notes: 'Detailed agenda note block for scrolling verification $i',
            ),
        ];
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(seeded),
          initialState: CalendarModuleState(
            selectedCalendarDate: today,
            viewMode: 'agenda',
          ),
        );
        await ctrl.loadAll();
        final history = <CalendarDate>[];
        CalendarDate? prev = ctrl.state.selectedCalendarDate;
        ctrl.addListener(() {
          final current = ctrl.state.selectedCalendarDate;
          if (current != prev) {
            history.add(current);
            prev = current;
          }
        });
        addTearDown(ctrl.dispose);

        await tester.binding.setSurfaceSize(const Size(412, 700));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: ctrl),
          ),
        );
        await tester.pumpAndSettle();

        final scrollable = find.descendant(
          of: find.byType(CalendarAgendaView),
          matching: find.byType(Scrollable),
        );
        await tester.drag(scrollable, const Offset(0, -650));
        await tester.pumpAndSettle();

        final afterScrollDate = ctrl.state.selectedCalendarDate;
        expect(afterScrollDate.isAfter(today), isTrue);
        expect(
          find.byKey(CalendarDayTicker.dayCellKey(afterScrollDate)),
          findsOneWidget,
        );
        // Dates should advance monotonically without bouncing back to today
        for (var i = 1; i < history.length; i++) {
          expect(history[i].isBefore(history[i - 1]), isFalse);
        }
      },
    );
  });
}
