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
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_agenda_view.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_day_schedule_section.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_day_ticker.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_day_timeline_helper.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_header_controls.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_density_widgets.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_grid.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_week_view.dart';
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
  Future<void> updateTaskStatus(String id, String newStatus) async {
    final idx = _tasks.indexWhere((t) => t.id == id);
    if (idx >= 0) {
      _tasks[idx] = _tasks[idx].copyWith(status: newStatus);
    }
  }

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
  final bool shouldThrow;

  _InMemoryDailyRhythmRepository({
    List<DailyRhythmDayEntity> seed = const [],
    this.shouldThrow = false,
  }) {
    for (final item in seed) {
      _store[item.dateIso] = item;
    }
  }

  @override
  Future<DailyRhythmDayEntity?> getByDate(String dateIso) async {
    if (shouldThrow) throw StateError('Rhythm load failed');
    return _store[dateIso];
  }

  @override
  Future<List<DailyRhythmDayEntity>> listDays({
    String? fromDateIso,
    String? toDateIso,
  }) async {
    if (shouldThrow) throw StateError('Rhythm load failed');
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
  String? location,
  String? notes,
  bool hasReminder = false,
  String? recurrence,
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
    notes: notes,
    hasReminder: hasReminder,
    recurrence: recurrence,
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

TaskCalendarOccurrence _occ({
  required String id,
  required TaskEntity task,
  required CalendarDate date,
  bool projected = false,
}) {
  return TaskCalendarOccurrence(
    id: id,
    sourceTaskId: task.id,
    task: task,
    occurrenceDate: date,
    kind: projected
        ? TaskCalendarOccurrenceKind.recurringPreview
        : TaskCalendarOccurrenceKind.due,
    isProjectedOccurrence: projected,
    priority: task.priority,
    completed: task.isCompleted,
    isCompletionBasedRecurrence: false,
  );
}

void main() {
  group('Calendar C2.3 — Timeline Helper Unit Tests', () {
    test(
      '1. Formats singular/plural summaries and deduplicates events/tasks',
      () {
        expect(
          CalendarDayTimelineHelper.formatItemCountSummary(
            eventCount: 0,
            taskCount: 0,
          ),
          'No events or tasks',
        );
        expect(
          CalendarDayTimelineHelper.formatItemCountSummary(
            eventCount: 1,
            taskCount: 1,
          ),
          '1 event · 1 task',
        );
        expect(
          CalendarDayTimelineHelper.formatItemCountSummary(
            eventCount: 3,
            taskCount: 2,
          ),
          '3 events · 2 tasks',
        );

        final day = CalendarDate(year: 2026, month: 5, day: 12);
        final dupEvents = CalendarDayTimelineHelper.deduplicateEvents([
          _event(id: 'e1', title: 'Standup', dateIso: day.toIsoString()),
          _event(id: 'e1', title: 'Standup', dateIso: day.toIsoString()),
          _event(id: 'e2', title: 'Review', dateIso: day.toIsoString()),
        ]);
        expect(dupEvents.length, 2);

        final activeTask = _task(id: 't1', title: 'Ship C2.3', dueDate: day);
        final archived = _task(
          id: 't2',
          title: 'Old Task',
          dueDate: day,
          isArchived: true,
        );
        final cancelled = _task(
          id: 't3',
          title: 'Dropped Task',
          dueDate: day,
          status: 'cancelled',
        );
        final dedupTasks = CalendarDayTimelineHelper.deduplicateTasks([
          _occ(id: 'o1', task: activeTask, date: day),
          _occ(id: 'o1-dup', task: activeTask, date: day),
          _occ(id: 'o1-proj', task: activeTask, date: day, projected: true),
          _occ(id: 'o2', task: archived, date: day),
          _occ(id: 'o3', task: cancelled, date: day),
        ]);
        expect(dedupTasks.length, 1);
        expect(dedupTasks.single.sourceTaskId, 't1');
      },
    );

    test(
      '2. Splits multi-day spans and builds overlap clusters accurately',
      () {
        final start = CalendarDate(year: 2026, month: 5, day: 11);
        final mid = CalendarDate(year: 2026, month: 5, day: 12);
        final end = CalendarDate(year: 2026, month: 5, day: 13);

        final multiTimed = _event(
          id: 'multi-1',
          title: 'Summit',
          dateIso: start.toIsoString(),
          endDateIso: end.toIsoString(),
          startTime: '09:00',
          endTime: '14:00',
        );
        final multiNoEndTime = _event(
          id: 'multi-2',
          title: 'Retreat',
          dateIso: start.toIsoString(),
          endDateIso: end.toIsoString(),
          startTime: '10:00',
        );

        final startTl = CalendarDayTimelineHelper.buildDayTimeline(
          dayEvents: [multiTimed],
          date: start,
        );
        expect(startTl.allDayEvents, isEmpty);
        expect(startTl.timedClusters.single.blocks.single.startLabel, '09:00');
        expect(startTl.timedClusters.single.blocks.single.endLabel, 'Cont.');

        final midTl = CalendarDayTimelineHelper.buildDayTimeline(
          dayEvents: [multiTimed],
          date: mid,
        );
        expect(midTl.allDayEvents.length, 1);
        expect(midTl.timedClusters, isEmpty);

        final endTl = CalendarDayTimelineHelper.buildDayTimeline(
          dayEvents: [multiTimed, multiNoEndTime],
          date: end,
        );
        expect(endTl.allDayEvents.map((e) => e.id), ['multi-2']);
        expect(endTl.timedClusters.single.blocks.single.startLabel, '00:00');
        expect(endTl.timedClusters.single.blocks.single.endLabel, '14:00');

        // Overlap cluster tests: back-to-back is non-overlapping; 2-way &
        // 3-way overlaps assign greedy lanes; zero-duration events at same
        // minute still cluster.
        final day = CalendarDate(year: 2026, month: 5, day: 15);
        final iso = day.toIsoString();
        final tl = CalendarDayTimelineHelper.buildDayTimeline(
          dayEvents: [
            _event(
              id: 'b2b-1',
              title: 'Morning',
              dateIso: iso,
              startTime: '08:00',
              endTime: '09:00',
            ),
            _event(
              id: 'b2b-2',
              title: 'Follow-up',
              dateIso: iso,
              startTime: '09:00',
              endTime: '09:30',
            ),
            _event(
              id: 'ov-1',
              title: 'Design Sync',
              dateIso: iso,
              startTime: '10:00',
              endTime: '11:30',
            ),
            _event(
              id: 'ov-2',
              title: 'Client Call',
              dateIso: iso,
              startTime: '10:30',
              endTime: '12:00',
            ),
            _event(
              id: 'ov-3',
              title: 'Quick Ping',
              dateIso: iso,
              startTime: '11:00',
              endTime: '11:15',
            ),
            _event(
              id: 'zd-1',
              title: 'Bell A',
              dateIso: iso,
              startTime: '15:00',
              endTime: '15:00',
            ),
            _event(
              id: 'zd-2',
              title: 'Bell B',
              dateIso: iso,
              startTime: '15:00',
              endTime: '15:00',
            ),
          ],
          date: day,
        );

        expect(tl.timedClusters.length, 4);
        expect(tl.timedClusters[0].hasOverlap, isFalse);
        expect(tl.timedClusters[1].hasOverlap, isFalse);
        expect(tl.timedClusters[2].hasOverlap, isTrue);
        expect(tl.timedClusters[2].laneCount, 3);
        expect(tl.timedClusters[2].blocks.length, 3);
        expect(tl.timedClusters[3].hasOverlap, isTrue);
        expect(tl.timedClusters[3].laneCount, 2);
      },
    );
  });

  group('Calendar C2.3 — Week & Day View Widget Tests', () {
    testWidgets(
      '3. Compact Week view avoids duplicating selected day and steps weeks',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 920));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final selected = CalendarDate(year: 2026, month: 5, day: 15);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository([
            _event(
              id: 'ev-sel',
              title: 'Selected Day Deep Work',
              dateIso: selected.toIsoString(),
              startTime: '09:00',
              endTime: '10:30',
            ),
            _event(
              id: 'ev-other',
              title: 'Other Day Sync',
              dateIso:
                  CalendarDate(year: 2026, month: 5, day: 12).toIsoString(),
              startTime: '14:00',
            ),
          ]),
          initialState: CalendarModuleState(
            selectedCalendarDate: selected,
            primaryCalendarSystem: CalendarSystem.gregorian,
            viewMode: 'week',
          ),
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(body: CalendarView(calendarController: ctrl)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(CalendarWeekView.compactStripKey), findsOneWidget);
        expect(find.byKey(CalendarWeekView.wideBoardKey), findsNothing);
        expect(
          find.byKey(CalendarWeekView.otherDaysSectionKey),
          findsOneWidget,
        );
        expect(find.text('OTHER DAYS THIS WEEK'), findsOneWidget);
        expect(find.text('Selected Day Deep Work'), findsOneWidget);
        expect(find.text('Other Day Sync'), findsOneWidget);
        expect(find.text('Free'), findsWidgets);

        await tester.tap(find.byTooltip('Next Week'));
        await tester.pumpAndSettle();
        expect(ctrl.state.selectedCalendarDate, selected.addDays(7));

        await tester.tap(find.byTooltip('Previous Week'));
        await tester.pumpAndSettle();
        expect(ctrl.state.selectedCalendarDate, selected);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '4. Wide Week view shows 7-column board, multi-day spans, tasks, and '
      'Daily Rhythm detail sheet without redundant Other Days list',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final selected = CalendarDate(year: 2026, month: 5, day: 12);
        final rhythmDate = CalendarDate(year: 2026, month: 5, day: 14);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository([
            _event(
              id: 'ev-span',
              title: 'Design Sprint',
              dateIso:
                  CalendarDate(year: 2026, month: 5, day: 11).toIsoString(),
              endDateIso:
                  CalendarDate(year: 2026, month: 5, day: 13).toIsoString(),
              isAllDay: true,
            ),
          ]),
          initialState: CalendarModuleState(
            selectedCalendarDate: selected,
            primaryCalendarSystem: CalendarSystem.gregorian,
            viewMode: 'week',
          ),
        );
        final tasksCtrl = TasksController(
          repository: _InMemoryTasksRepository([
            _task(
              id: 't-week',
              title: 'Finalize Spec',
              dueDate: rhythmDate,
            ),
          ]),
        );
        final rhythmCtrl = DailyRhythmController(
          repository: _InMemoryDailyRhythmRepository(
            seed: [
              DailyRhythmDayEntity(
                dateIso: rhythmDate.toIsoString(),
                bibleStudyDone: true,
                prayerDone: true,
                taskReviewConfirmed: true,
                financeCloseStatus:
                    DailyRhythmFinanceCloseStatuses.closedNoTransactions,
                updatedAt: '2026-05-14T18:00:00.000Z',
              ),
            ],
          ),
        );
        await Future.wait([
          ctrl.loadAll(),
          tasksCtrl.loadAll(),
          rhythmCtrl.loadAll(today: rhythmDate),
        ]);
        addTearDown(ctrl.dispose);
        addTearDown(tasksCtrl.dispose);
        addTearDown(rhythmCtrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: CalendarView(
                calendarController: ctrl,
                tasksController: tasksCtrl,
                dailyRhythmController: rhythmCtrl,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(CalendarWeekView.wideBoardKey), findsOneWidget);
        expect(find.byKey(CalendarWeekView.otherDaysSectionKey), findsNothing);
        expect(find.text('Finalize Spec'), findsOneWidget);
        expect(find.text('Design Sprint'), findsWidgets);

        final rhythmButton = find.byTooltip('View Daily Rhythm');
        expect(rhythmButton, findsOneWidget);
        await tester.tap(rhythmButton);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(DailyRhythmCalendarDetailCard),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip('Close Daily Rhythm'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '5. Week Open Day preserves date, unwinds via Back, and leaves Month '
      'density and Agenda DayTicker intact',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 920));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final target = CalendarDate(year: 2026, month: 5, day: 14);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: target,
            primaryCalendarSystem: CalendarSystem.gregorian,
            viewMode: 'week',
            monthDensityMode: CalendarMonthDensityMode.stacked,
          ),
        );
        final shell = DaywellShellController(
          initialTab: DaywellTabId.calendar,
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);
        addTearDown(shell.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: CalendarView(
                calendarController: ctrl,
                shellController: shell,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(CalendarWeekView.openDayButtonKey));
        await tester.pumpAndSettle();
        expect(ctrl.state.viewMode, 'day');
        expect(ctrl.state.selectedCalendarDate, target);
        expect(
          find.byKey(CalendarDayScheduleSection.dayTimelineKey),
          findsOneWidget,
        );

        final handled = await shell.handleSystemBack();
        await tester.pumpAndSettle();
        expect(handled, DaywellShellBackOutcome.handledByModule);
        expect(ctrl.state.viewMode, 'week');
        expect(ctrl.state.selectedCalendarDate, target);

        await tester.tap(find.text('Month'));
        await tester.pumpAndSettle();
        expect(find.byType(CalendarMonthGridCard), findsOneWidget);
        expect(find.byType(CalendarStackedMonthCell), findsWidgets);

        await tester.tap(find.text('Agenda'));
        await tester.pumpAndSettle();
        expect(find.byType(CalendarDayTicker), findsOneWidget);
        expect(find.byType(CalendarAgendaView), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '6. Day timeline separates sections, renders overlaps on phone and wide '
      'layouts, and keeps quiet empty state',
      (WidgetTester tester) async {
        final day = CalendarDate(year: 2026, month: 5, day: 15);
        final iso = day.toIsoString();
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository([
            _event(
              id: 'all-1',
              title: 'Company Offsite',
              dateIso: iso,
              isAllDay: true,
            ),
            _event(
              id: 'tm-1',
              title: 'Budget Review',
              dateIso: iso,
              startTime: '10:00',
              endTime: '11:30',
              location: 'Boardroom',
              hasReminder: true,
            ),
            _event(
              id: 'tm-2',
              title: 'Vendor Call',
              dateIso: iso,
              startTime: '10:30',
              endTime: '11:15',
            ),
            _event(
              id: 'tm-3',
              title: 'Evening Wrap',
              dateIso: iso,
              startTime: '17:00',
              endTime: '17:30',
            ),
          ]),
          initialState: CalendarModuleState(
            selectedCalendarDate: day,
            primaryCalendarSystem: CalendarSystem.gregorian,
            viewMode: 'day',
          ),
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);

        await tester.binding.setSurfaceSize(const Size(390, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(body: CalendarView(calendarController: ctrl)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CalendarDayBanner), findsOneWidget);
        expect(find.textContaining('Schedule for '), findsNothing);
        expect(find.text('ALL-DAY & MULTI-DAY'), findsOneWidget);
        expect(find.text('TIMED SCHEDULE'), findsOneWidget);
        expect(find.byKey(CalendarDayScheduleSection.overlapClusterKey(0)),
            findsOneWidget);
        expect(find.text('1 overlap'), findsOneWidget);
        expect(find.text('Budget Review'), findsOneWidget);
        expect(find.text('Vendor Call'), findsOneWidget);
        expect(find.text('Evening Wrap'), findsOneWidget);

        // Overlapping events occupy distinct horizontal columns on narrow phones.
        expect(
          tester.getTopLeft(find.text('Budget Review')).dx <
              tester.getTopLeft(find.text('Vendor Call')).dx,
          isTrue,
        );

        // Wide layout keeps the same side-by-side hour-grid columns cleanly.
        await tester.binding.setSurfaceSize(const Size(800, 900));
        await tester.pumpAndSettle();
        expect(find.text('1 overlap'), findsOneWidget);
        expect(find.text('Budget Review'), findsOneWidget);
        expect(find.text('Vendor Call'), findsOneWidget);

        // Step to next empty day -> quiet open state.
        await tester.tap(find.byTooltip('Next Day'));
        await tester.pumpAndSettle();
        expect(find.text('Your day is open'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '7. Day view supports task completion with Undo and shows Daily Rhythm '
      'error banner when loading fails',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final day = CalendarDate(year: 2026, month: 5, day: 18);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: day,
            primaryCalendarSystem: CalendarSystem.gregorian,
            viewMode: 'day',
          ),
        );
        final tasksCtrl = TasksController(
          repository: _InMemoryTasksRepository([
            _task(id: 't-day', title: 'Send Invoices', dueDate: day),
          ]),
        );
        final failingRhythm = DailyRhythmController(
          repository: _InMemoryDailyRhythmRepository(shouldThrow: true),
        );
        await Future.wait([
          ctrl.loadAll(),
          tasksCtrl.loadAll(),
          failingRhythm.loadAll(today: day),
        ]);
        addTearDown(ctrl.dispose);
        addTearDown(tasksCtrl.dispose);
        addTearDown(failingRhythm.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: CalendarView(
                calendarController: ctrl,
                tasksController: tasksCtrl,
                dailyRhythmController: failingRhythm,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('TASKS (1)'), findsOneWidget);
        expect(find.text('Send Invoices'), findsOneWidget);
        expect(
          find.text('Unable to load Daily Rhythm history'),
          findsOneWidget,
        );

        await tester.tap(find.text('Send Invoices'));
        await tester.pumpAndSettle();
        expect(find.text('Undo'), findsOneWidget);
        expect(tasksCtrl.state.tasks.single.isCompleted, isTrue);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(tasksCtrl.state.tasks.single.isCompleted, isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '8. Ethiopian Pagume boundary, dark theme, and 320dp + 1.5x textScale '
      'render cleanly in Week and Day views',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final pagume5 = CalendarDate.fromEthiopian(2018, 13, 5);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository([
            _event(
              id: 'eth-1',
              title: 'Enkutatash Prep',
              dateIso: pagume5.toIsoString(),
              startTime: '09:30',
              endTime: '11:00',
            ),
          ]),
          initialState: CalendarModuleState(
            selectedCalendarDate: pagume5,
            primaryCalendarSystem: CalendarSystem.ethiopian,
            viewMode: 'week',
          ),
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.dark,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 740),
                textScaler: TextScaler.linear(1.5),
              ),
              child: Scaffold(body: CalendarView(calendarController: ctrl)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Pagume'), findsWidgets);
        expect(find.textContaining('Meskerem'), findsWidgets);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Day'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Pagume 5, 2018 E.C.'), findsWidgets);
        expect(find.text('Enkutatash Prep'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
