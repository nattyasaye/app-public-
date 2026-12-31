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
import 'package:personal_management_app/domain/calendar/calendar_view_helpers.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_contracts.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_models.dart';
import 'package:personal_management_app/domain/tasks/task_calendar_engine.dart';
import 'package:personal_management_app/domain/tasks/task_contracts.dart';
import 'package:personal_management_app/domain/tasks/task_models.dart';
import 'package:personal_management_app/ui/screens/calendar_view.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_day_ticker.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_header_controls.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_activity_helper.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_density_widgets.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_grid.dart';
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

CalendarEventEntity _event({
  required String id,
  required String title,
  required String dateIso,
  String? endDateIso,
  String? startTime,
  String? endTime,
  bool isAllDay = false,
  String category = 'work',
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
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );
}

TaskEntity _task({
  required String id,
  required String title,
  CalendarDate? dueDate,
  CalendarDate? scheduledDate,
  String? scheduledTime,
  bool isArchived = false,
  String status = 'todo',
}) {
  return TaskEntity(
    id: id,
    title: title,
    dueDate: dueDate,
    scheduledDate: scheduledDate,
    scheduledTime: scheduledTime,
    isArchived: isArchived,
    status: status,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: DateTime.utc(2026, 1, 1),
  );
}

void main() {
  group('Calendar C2.2 — Month Density Modes & Activity Visualization', () {
    test(
      '1. Activity helper deduplicates events/tasks, excludes '
      'archived/cancelled, and respects category filter',
      () {
        final day = CalendarDate(year: 2026, month: 5, day: 12);
        final iso = day.toIsoString();
        final dupEventA = _event(
          id: 'e-1',
          title: 'Sprint Review',
          dateIso: iso,
          startTime: '10:00',
          category: 'work',
        );
        final dupEventB = _event(
          id: 'e-1',
          title: 'Sprint Review',
          dateIso: iso,
          startTime: '10:00',
          category: 'work',
        );
        final blankEvent = _event(
          id: '   ',
          title: 'Ignored',
          dateIso: iso,
          isAllDay: true,
        );
        final personalEvent = _event(
          id: 'e-2',
          title: 'Clinic Visit',
          dateIso: iso,
          isAllDay: true,
          category: 'health',
        );
        final activeTask = _task(
          id: 't-1',
          title: 'Send Invoice',
          dueDate: day,
          scheduledDate: day,
        );
        final archivedTask = _task(
          id: 't-2',
          title: 'Old Task',
          dueDate: day,
          isArchived: true,
        );
        final cancelledTask = _task(
          id: 't-3',
          title: 'Dropped Task',
          scheduledDate: day,
          status: 'cancelled',
        );

        final range = DateRange(start: day, end: day);
        final projected = TaskCalendarEngine.projectTasksForDateRange(
          <TaskEntity>[activeTask, archivedTask, cancelledTask],
          range,
        );
        // Inject duplicate stored occurrence + matching preview defensively.
        final dupOccurrence = TaskCalendarOccurrence(
          id: 't-1::preview::$iso',
          sourceTaskId: 't-1',
          task: activeTask,
          occurrenceDate: day,
          kind: TaskCalendarOccurrenceKind.recurringPreview,
          isProjectedOccurrence: true,
          priority: 'medium',
          completed: false,
          isCompletionBasedRecurrence: false,
        );

        final allActivity = CalendarMonthActivityHelper.buildDayActivity(
          date: day,
          events: <CalendarEventEntity>[
            dupEventA,
            dupEventB,
            blankEvent,
            personalEvent,
          ],
          monthOccurrences: <TaskCalendarOccurrence>[
            ...projected,
            ...projected,
            dupOccurrence,
          ],
          categoryFilter: 'all',
        );
        expect(allActivity.uniqueEventCount, 2);
        expect(allActivity.uniqueStoredTaskCount, 1);
        expect(allActivity.uniqueProjectedTaskCount, 0);
        expect(allActivity.totalUniqueItems, 3);
        expect(allActivity.level, CalendarDayActivityLevel.moderate);

        final filteredWork = CalendarMonthActivityHelper.buildDayActivity(
          date: day,
          events: <CalendarEventEntity>[dupEventA, dupEventB, personalEvent],
          monthOccurrences: projected,
          categoryFilter: 'work',
        );
        expect(filteredWork.uniqueEventCount, 1);
        expect(filteredWork.totalUniqueItems, 2);

        final emptyDay = CalendarMonthActivityHelper.buildDayActivity(
          date: day.addDays(1),
          events: <CalendarEventEntity>[dupEventA, personalEvent],
          monthOccurrences: projected,
          categoryFilter: 'all',
        );
        expect(emptyDay.totalUniqueItems, 0);
        expect(emptyDay.level, CalendarDayActivityLevel.none);
        expect(
          emptyDay.describeAccessibleActivity(),
          'No scheduled events or tasks',
        );
      },
    );

    test(
      '2. Intensity levels, stacked slicing, and responsive pill caps',
      () {
        expect(
          CalendarMonthActivityHelper.levelForCount(0),
          CalendarDayActivityLevel.none,
        );
        expect(
          CalendarMonthActivityHelper.levelForCount(1),
          CalendarDayActivityLevel.light,
        );
        expect(
          CalendarMonthActivityHelper.levelForCount(2),
          CalendarDayActivityLevel.moderate,
        );
        expect(
          CalendarMonthActivityHelper.levelForCount(3),
          CalendarDayActivityLevel.moderate,
        );
        expect(
          CalendarMonthActivityHelper.levelForCount(4),
          CalendarDayActivityLevel.busy,
        );
        expect(
          CalendarMonthActivityHelper.maxStackedPillsForLayout(
            width: 320,
            textScale: 1.0,
          ),
          1,
        );
        expect(
          CalendarMonthActivityHelper.maxStackedPillsForLayout(
            width: 400,
            textScale: 1.5,
          ),
          1,
        );
        expect(
          CalendarMonthActivityHelper.maxStackedPillsForLayout(
            width: 400,
            textScale: 1.0,
          ),
          2,
        );
        expect(
          CalendarMonthActivityHelper.maxStackedPillsForLayout(
            width: 720,
            textScale: 1.0,
          ),
          3,
        );

        final day = CalendarDate(year: 2026, month: 6, day: 15);
        final iso = day.toIsoString();
        final activity = CalendarMonthActivityHelper.buildDayActivity(
          date: day,
          events: <CalendarEventEntity>[
            _event(id: 'e1', title: 'One', dateIso: iso, isAllDay: true),
            _event(id: 'e2', title: 'Two', dateIso: iso, startTime: '09:00'),
            _event(id: 'e3', title: 'Three', dateIso: iso, startTime: '11:00'),
            _event(id: 'e4', title: 'Four', dateIso: iso, startTime: '14:00'),
          ],
          monthOccurrences: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
        );
        expect(activity.level, CalendarDayActivityLevel.busy);
        final slice = activity.sliceForStacked(2);
        expect(slice.visible.length, 2);
        expect(slice.overflowCount, 2);
        expect(
          activity.describeAccessibleActivity(),
          '4 events, busy activity',
        );
      },
    );

    test(
      '3. Controller setMonthDensityMode preserves date and calendar system',
      () async {
        final target = CalendarDate.fromEthiopian(2018, 13, 4);
        final calCtrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: target,
            primaryCalendarSystem: CalendarSystem.ethiopian,
          ),
        );
        await calCtrl.loadAll();

        calCtrl.setMonthDensityMode(CalendarMonthDensityMode.stacked);
        expect(
          calCtrl.state.monthDensityMode,
          CalendarMonthDensityMode.stacked,
        );
        expect(calCtrl.state.selectedCalendarDate, target);
        expect(calCtrl.state.primaryCalendarSystem, CalendarSystem.ethiopian);

        calCtrl.setMonthDensityMode(CalendarMonthDensityMode.list);
        expect(calCtrl.state.monthDensityMode, CalendarMonthDensityMode.list);
        expect(calCtrl.state.selectedCalendarDate, target);
        expect(calCtrl.state.primaryCalendarSystem, CalendarSystem.ethiopian);
      },
    );

    testWidgets(
      '4. Compact, Stacked, and List modes render accurately, preserve '
      'Daily Rhythm, and stay in Month mode',
      (WidgetTester tester) async {
        final today = CalendarDate(year: 2026, month: 5, day: 10);
        final iso = today.toIsoString();
        final calCtrl = CalendarController(
          repository: _InMemoryCalendarRepository(<CalendarEventEntity>[
            _event(
              id: 'e-all',
              title: 'Board Retreat',
              dateIso: iso,
              isAllDay: true,
              category: 'work',
            ),
            _event(
              id: 'e-t1',
              title: 'Design Sync',
              dateIso: iso,
              startTime: '09:00',
              endTime: '10:00',
              category: 'work',
            ),
            _event(
              id: 'e-t2',
              title: 'Budget Check',
              dateIso: iso,
              startTime: '11:30',
              category: 'finance',
            ),
            _event(
              id: 'e-t3',
              title: 'Evening Run',
              dateIso: iso,
              startTime: '18:00',
              category: 'health',
            ),
          ]),
          initialState: CalendarModuleState(
            selectedCalendarDate: today,
            primaryCalendarSystem: CalendarSystem.gregorian,
            viewMode: 'month',
          ),
        );
        final tasksCtrl = TasksController(
          repository: _InMemoryTasksRepository(<TaskEntity>[
            _task(
              id: 'task-1',
              title: 'Submit Quarterly Tax',
              scheduledDate: today,
              scheduledTime: '15:00',
            ),
          ]),
        );
        final rhythmCtrl = DailyRhythmController(
          repository: _InMemoryDailyRhythmRepository(<DailyRhythmDayEntity>[
            DailyRhythmDayEntity(
              dateIso: iso,
              bibleStudyDone: true,
              prayerDone: true,
              taskReviewConfirmed: true,
              financeCloseStatus:
                  DailyRhythmFinanceCloseStatuses.closedNoTransactions,
              updatedAt: '2026-05-10T08:00:00.000Z',
            ),
          ]),
        );
        await Future.wait([
          calCtrl.loadAll(),
          tasksCtrl.loadAll(),
          rhythmCtrl.loadAll(today: today),
        ]);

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

        // Compact is default: Month card, activity legend, rhythm legend,
        // no event title pills inside grid cells, and density control is
        // consolidated inside Calendar Options (not duplicated inline).
        expect(find.byType(CalendarMonthGridCard), findsOneWidget);
        expect(find.byType(CalendarActivityIntensityLegend), findsOneWidget);
        expect(find.byType(DailyRhythmCalendarLegend), findsOneWidget);
        expect(find.byType(CalendarStackedMonthCell), findsNothing);
        expect(find.byType(CalendarMonthListView), findsNothing);
        expect(
          find.byKey(CalendarMonthDensitySelector.controlKey),
          findsNothing,
        );

        // Switch to Stacked via consolidated Options sheet density selector.
        await tester.tap(find.byKey(CalendarMonthHeaderBar.optionsButtonKey));
        await tester.pumpAndSettle();
        final stackedDensityControl = find.byKey(
          const ValueKey<String>('calendar_options_density_control'),
        );
        await tester.tap(
          find.descendant(
            of: stackedDensityControl,
            matching: find.text('Stacked'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close options'));
        await tester.pumpAndSettle();

        expect(
          calCtrl.state.monthDensityMode,
          CalendarMonthDensityMode.stacked,
        );
        expect(calCtrl.state.viewMode, 'month');
        expect(calCtrl.state.selectedCalendarDate, today);
        expect(find.byType(CalendarStackedMonthCell), findsWidgets);
        // 5 unique items on today -> capped with +N overflow pill.
        final stackedCell = find.byKey(
          ValueKey<String>('calendar_stacked_cell_$iso'),
        );
        expect(stackedCell, findsOneWidget);
        expect(
          find.descendant(
            of: stackedCell,
            matching: find.textContaining('+'),
          ),
          findsOneWidget,
        );

        // Switch to List mode inside Month view (must NOT switch to Agenda).
        await tester.tap(find.byKey(CalendarMonthHeaderBar.optionsButtonKey));
        await tester.pumpAndSettle();
        final listDensityControl = find.byKey(
          const ValueKey<String>('calendar_options_density_control'),
        );
        await tester.tap(
          find.descendant(
            of: listDensityControl,
            matching: find.text('List'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close options'));
        await tester.pumpAndSettle();

        expect(calCtrl.state.monthDensityMode, CalendarMonthDensityMode.list);
        expect(calCtrl.state.viewMode, 'month');
        expect(calCtrl.state.selectedCalendarDate, today);
        expect(find.byType(CalendarMonthListView), findsOneWidget);
        expect(find.byKey(ValueKey<String>('calendar_list_day_$iso')),
            findsOneWidget);
        // All-day event, timed event, task, and quiet empty day shown.
        expect(find.text('Board Retreat'), findsWidgets);
        expect(find.text('Design Sync'), findsWidgets);
        expect(find.text('Submit Quarterly Tax'), findsWidgets);
        expect(find.text('No events'), findsWidgets);
      },
    );

    testWidgets(
      '5. Ethiopian Pagume 5-day (2018 E.C.) and 6-day (2019 E.C.) List rows '
      'and Gregorian leap-year February boundaries render accurately',
      (WidgetTester tester) async {
        // 2018 E.C. Pagume (non-leap): 5 days.
        final pagume2018 = CalendarDate.fromEthiopian(2018, 13, 1);
        final grid2018 = CalendarViewHelpers.buildCalendarMonthGrid(
          pagume2018,
          CalendarSystem.ethiopian,
        );
        expect(grid2018.daysInMonth, 5);
        expect(grid2018.isLeapYear, isFalse);

        // 2019 E.C. Pagume (leap: 2019 % 4 == 3): 6 days.
        final pagume2019 = CalendarDate.fromEthiopian(2019, 13, 1);
        final grid2019 = CalendarViewHelpers.buildCalendarMonthGrid(
          pagume2019,
          CalendarSystem.ethiopian,
        );
        expect(grid2019.daysInMonth, 6);
        expect(grid2019.isLeapYear, isTrue);

        // Gregorian leap-year Feb 2024 vs non-leap Feb 2026.
        final feb2024 = CalendarViewHelpers.buildCalendarMonthGrid(
          CalendarDate(year: 2024, month: 2, day: 1),
          CalendarSystem.gregorian,
        );
        final feb2026 = CalendarViewHelpers.buildCalendarMonthGrid(
          CalendarDate(year: 2026, month: 2, day: 1),
          CalendarSystem.gregorian,
        );
        expect(feb2024.daysInMonth, 29);
        expect(feb2026.daysInMonth, 28);

        await tester.binding.setSurfaceSize(const Size(800, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final calCtrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: pagume2019,
            primaryCalendarSystem: CalendarSystem.ethiopian,
            viewMode: 'month',
            monthDensityMode: CalendarMonthDensityMode.list,
          ),
        );
        await calCtrl.loadAll();

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(calendarController: calCtrl),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byType(CalendarMonthGridCard),
            matching: find.textContaining('Pagume 2019 E.C.'),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('6 days'), findsOneWidget);
        for (var d = 1; d <= 6; d++) {
          final iso = CalendarDate.fromEthiopian(2019, 13, d).toIsoString();
          expect(
            find.byKey(ValueKey<String>('calendar_list_day_$iso')),
            findsOneWidget,
          );
        }
      },
    );

    testWidgets(
      '6. C2.1 DayTicker/Agenda sync preserves selected date and density mode '
      'across Month -> Agenda -> Month, Options sheet, dark theme, and 320px',
      (WidgetTester tester) async {
        final initial = CalendarDate(year: 2026, month: 5, day: 12);
        final target = CalendarDate(year: 2026, month: 5, day: 14);
        final calCtrl = CalendarController(
          repository: _InMemoryCalendarRepository(<CalendarEventEntity>[
            _event(
              id: 'evt-sync',
              title: 'Field Visit',
              dateIso: target.toIsoString(),
              startTime: '14:00',
              category: 'work',
            ),
          ]),
          initialState: CalendarModuleState(
            selectedCalendarDate: initial,
            primaryCalendarSystem: CalendarSystem.gregorian,
            viewMode: 'month',
            monthDensityMode: CalendarMonthDensityMode.compact,
          ),
        );
        await calCtrl.loadAll();

        await tester.binding.setSurfaceSize(const Size(320, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.dark,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 760),
                textScaler: TextScaler.linear(1.6),
              ),
              child: CalendarView(calendarController: calCtrl),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open Options sheet and switch density mode to Stacked.
        await tester.tap(find.byKey(CalendarMonthHeaderBar.optionsButtonKey));
        await tester.pumpAndSettle();
        final optionsDensity = find.byKey(
          const ValueKey<String>('calendar_options_density_control'),
        );
        expect(optionsDensity, findsOneWidget);
        await tester.tap(
          find.descendant(
            of: optionsDensity,
            matching: find.text('Stacked'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close options'));
        await tester.pumpAndSettle();

        expect(
          calCtrl.state.monthDensityMode,
          CalendarMonthDensityMode.stacked,
        );

        // Select target date in Stacked mode.
        final targetCell = find.byKey(
          ValueKey<String>('calendar_stacked_cell_${target.toIsoString()}'),
        );
        await tester.ensureVisible(targetCell);
        await tester.pumpAndSettle();
        await tester.tap(targetCell);
        await tester.pumpAndSettle();
        expect(calCtrl.state.selectedCalendarDate, target);

        // Switch Month -> Agenda: selected date preserved, DayTicker active.
        await tester.tap(find.text('Agenda'));
        await tester.pumpAndSettle();
        expect(calCtrl.state.viewMode, 'agenda');
        expect(calCtrl.state.selectedCalendarDate, target);
        expect(find.byType(CalendarDayTicker), findsOneWidget);

        // Return to Month: chosen density mode and selected date preserved.
        await tester.tap(find.text('Month'));
        await tester.pumpAndSettle();
        expect(calCtrl.state.viewMode, 'month');
        expect(calCtrl.state.selectedCalendarDate, target);
        expect(
          calCtrl.state.monthDensityMode,
          CalendarMonthDensityMode.stacked,
        );
        expect(find.byType(CalendarStackedMonthCell), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
