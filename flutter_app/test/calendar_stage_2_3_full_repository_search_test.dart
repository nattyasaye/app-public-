import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/calendar/calendar_state.dart';
import 'package:personal_management_app/application/tasks/tasks_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/calendar/calendar_contracts.dart';
import 'package:personal_management_app/domain/calendar/calendar_models.dart';
import 'package:personal_management_app/domain/calendar/calendar_view_helpers.dart';
import 'package:personal_management_app/domain/tasks/task_calendar_engine.dart';
import 'package:personal_management_app/domain/tasks/task_contracts.dart';
import 'package:personal_management_app/domain/tasks/task_models.dart';
import 'package:personal_management_app/ui/screens/calendar_view.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_header_controls.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_search_results_view.dart';

class _InMemoryCalendarRepository implements ICalendarRepository {
  final List<CalendarEventEntity> events;

  _InMemoryCalendarRepository([List<CalendarEventEntity>? seed])
      : events = List<CalendarEventEntity>.from(seed ?? const []);

  @override
  Future<List<CalendarEventEntity>> getEvents({
    String? dateIso,
    String? category,
  }) async {
    return List<CalendarEventEntity>.from(events);
  }

  @override
  Future<CalendarEventEntity?> getEventById(String id) async {
    for (final evt in events) {
      if (evt.id == id) return evt;
    }
    return null;
  }

  @override
  Future<CalendarEventEntity> createEvent(CalendarEventEntity event) async {
    events.add(event);
    return event;
  }

  @override
  Future<CalendarEventEntity> updateEvent(CalendarEventEntity event) async {
    final idx = events.indexWhere((e) => e.id == event.id);
    if (idx >= 0) {
      events[idx] = event;
    } else {
      events.add(event);
    }
    return event;
  }

  @override
  Future<void> deleteEvent(String id) async {
    events.removeWhere((e) => e.id == id);
  }
}

class _ControllableCalendarRepository implements ICalendarRepository {
  final List<CalendarEventEntity> events;
  int getEventsCallCount = 0;
  final List<Completer<List<CalendarEventEntity>>> pendingCompleters =
      <Completer<List<CalendarEventEntity>>>[];
  bool holdNextGetEvents = false;
  Object? nextError;

  _ControllableCalendarRepository([List<CalendarEventEntity>? seed])
      : events = List<CalendarEventEntity>.from(seed ?? const []);

  @override
  Future<List<CalendarEventEntity>> getEvents({
    String? dateIso,
    String? category,
  }) async {
    getEventsCallCount += 1;
    final error = nextError;
    if (error != null) {
      nextError = null;
      throw error;
    }
    if (holdNextGetEvents) {
      final completer = Completer<List<CalendarEventEntity>>();
      pendingCompleters.add(completer);
      return completer.future;
    }
    return List<CalendarEventEntity>.from(events);
  }

  @override
  Future<CalendarEventEntity?> getEventById(String id) async {
    for (final evt in events) {
      if (evt.id == id) return evt;
    }
    return null;
  }

  @override
  Future<CalendarEventEntity> createEvent(CalendarEventEntity event) async {
    events.add(event);
    return event;
  }

  @override
  Future<CalendarEventEntity> updateEvent(CalendarEventEntity event) async {
    final idx = events.indexWhere((e) => e.id == event.id);
    if (idx >= 0) {
      events[idx] = event;
    } else {
      events.add(event);
    }
    return event;
  }

  @override
  Future<void> deleteEvent(String id) async {
    events.removeWhere((e) => e.id == id);
  }
}

class _InMemoryTasksRepository implements ITasksRepository {
  final List<TaskEntity> tasks;

  _InMemoryTasksRepository([List<TaskEntity>? seed])
      : tasks = List<TaskEntity>.from(seed ?? const []);

  @override
  Future<List<TaskEntity>> getTasks({
    String? status,
    String? priority,
    String? projectId,
    bool? isOverdue,
  }) async {
    return List<TaskEntity>.from(tasks);
  }

  @override
  Future<TaskEntity?> getTaskById(String id) async {
    for (final task in tasks) {
      if (task.id == id) return task;
    }
    return null;
  }

  @override
  Future<TaskEntity> createTask(TaskEntity task) async {
    tasks.add(task);
    return task;
  }

  @override
  Future<TaskEntity> updateTask(TaskEntity task) async {
    final idx = tasks.indexWhere((t) => t.id == task.id);
    if (idx >= 0) {
      tasks[idx] = task;
    } else {
      tasks.add(task);
    }
    return task;
  }

  @override
  Future<void> deleteTask(String id) async {
    tasks.removeWhere((t) => t.id == id);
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

Widget _wrapCalendar({
  required CalendarController calendarController,
  TasksController? tasksController,
  void Function(String taskId)? onOpenTask,
  ThemeData? theme,
  double textScale = 1.0,
  bool disableAnimations = false,
}) {
  return MaterialApp(
    theme: theme ?? DaywellTheme.light,
    builder: (BuildContext context, Widget? child) {
      final media = MediaQuery.of(context);
      return MediaQuery(
        data: media.copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: disableAnimations,
        ),
        child: child!,
      );
    },
    home: CalendarView(
      calendarController: calendarController,
      tasksController: tasksController,
      onOpenTask: onOpenTask,
    ),
  );
}

void main() {
  group('Stage 2.3 Domain & Controller — Full-Repository Calendar Search', () {
    test(
      '1-7 & 9. Matches title, notes, location case-insensitively with trimming, empty handling, deduplication, and deterministic sorting',
      () async {
        final anchor = CalendarDate(year: 2026, month: 6, day: 15);
        final farPast = anchor.addDays(-220);
        final farFuture = anchor.addDays(380);
        final dupA = CalendarEventEntity(
          id: 'evt-dup',
          title: 'Summit Planning',
          dateIso: farPast.toIsoString(),
          isAllDay: true,
          category: 'work',
        );
        final events = <CalendarEventEntity>[
          CalendarEventEntity(
            id: 'evt-loc',
            title: 'Client Dinner',
            dateIso: farFuture.toIsoString(),
            startTime: '19:00',
            endTime: '21:00',
            location: 'Bole SUMMIT Hotel',
            category: 'personal',
          ),
          CalendarEventEntity(
            id: 'evt-notes',
            title: 'Quarterly Prep',
            dateIso: farPast.toIsoString(),
            startTime: '09:30',
            endTime: '10:30',
            notes: 'Bring summit deck slides',
            category: 'work',
          ),
          dupA,
          CalendarEventEntity(
            id: 'evt-dup',
            title: 'Summit Planning Duplicate',
            dateIso: farPast.toIsoString(),
            isAllDay: true,
            category: 'work',
          ),
          CalendarEventEntity(
            id: 'evt-other',
            title: 'Dental Checkup',
            dateIso: anchor.toIsoString(),
            startTime: '11:00',
            endTime: '12:00',
            category: 'health',
          ),
        ];

        final controller = CalendarController(
          repository: _InMemoryCalendarRepository(events),
        );
        addTearDown(controller.dispose);

        expect(await controller.searchEvents(''), isEmpty);
        expect(await controller.searchEvents('   \t  '), isEmpty);

        final results = await controller.searchEvents('  SuMmIt  ');
        expect(
          results.map((e) => e.id).toList(),
          <String>['evt-dup', 'evt-notes', 'evt-loc'],
        );

        final workOnly = await controller.searchEvents(
          'summit',
          categoryFilter: 'work',
        );
        expect(
          workOnly.map((e) => e.id).toList(),
          <String>['evt-dup', 'evt-notes'],
        );
      },
    );

    test(
      '12-14. Preserves Ethiopian/Pagume 5 & 6 dual-date spans and single persisted occurrence identity',
      () {
        final pagume5 = CalendarDate(year: 2023, month: 9, day: 10);
        final pagume6 = CalendarDate(year: 2023, month: 9, day: 11);
        final span = CalendarViewHelpers.formatDualDateSpanForSystem(
          pagume5,
          pagume6,
          CalendarSystem.ethiopian,
        );
        expect(span.primary, 'Pagume 5–6, 2015 E.C.');
        expect(span.secondary, 'Sep 10–11, 2023');

        final singleLeap = CalendarViewHelpers.formatDualDateSpanForSystem(
          CalendarDate(year: 2027, month: 9, day: 11),
          CalendarDate(year: 2027, month: 9, day: 11),
          CalendarSystem.gregorian,
        );
        expect(singleLeap.primary, 'Sep 11, 2027');
        expect(singleLeap.secondary, 'Pagume 6, 2019 E.C.');

        final recurring = CalendarEventEntity(
          id: 'evt-weekly',
          title: 'Team Sync',
          dateIso: '2026-01-05',
          endDateIso: '2026-01-06',
          isAllDay: true,
          recurrence: 'weekly',
        );
        final matches = CalendarViewHelpers.searchEvents(
          <CalendarEventEntity>[recurring],
          'team',
        );
        expect(matches, hasLength(1));
        final occ = CalendarViewHelpers.buildPersistedOccurrence(matches.single);
        expect(occ.identity, ('evt-weekly', CalendarDate(year: 2026, month: 1, day: 5)));
        expect(occ.startDate, CalendarDate(year: 2026, month: 1, day: 5));
        expect(occ.endDate, CalendarDate(year: 2026, month: 1, day: 6));
      },
    );

    test(
      'Searches active Calendar-linked tasks once per persisted task without unscheduled, archived, or cancelled tasks',
      () {
        final anchor = CalendarDate(year: 2026, month: 6, day: 15);
        final tasks = <TaskEntity>[
          TaskEntity(
            id: 'task-scheduled',
            title: 'Ledger Review',
            description: 'Check monthly balances',
            scheduledDate: anchor.addDays(150),
            scheduledTime: '08:30',
            recurrenceRule: 'weekly',
          ),
          TaskEntity(
            id: 'task-due',
            title: 'Submit Tax Form',
            description: 'Annual ledger filing',
            dueDate: anchor.addDays(-120),
          ),
          TaskEntity(
            id: 'task-unscheduled',
            title: 'Unscheduled Ledger Idea',
          ),
          TaskEntity(
            id: 'task-archived',
            title: 'Archived Ledger Item',
            dueDate: anchor,
            isArchived: true,
          ),
          TaskEntity(
            id: 'task-cancelled',
            title: 'Cancelled Ledger Item',
            dueDate: anchor,
            status: 'cancelled',
          ),
        ];

        final ledgerMatches =
            TaskCalendarEngine.searchCalendarTasks(tasks, '  ledger ');
        expect(
          ledgerMatches.map((t) => t.id).toList(),
          <String>['task-due', 'task-scheduled'],
        );

        final recurrenceMatches =
            TaskCalendarEngine.searchCalendarTasks(tasks, 'weekly');
        expect(
          recurrenceMatches.map((t) => t.id).toList(),
          <String>['task-scheduled'],
        );
      },
    );

    test('Returns empty list when disposed before async search resolves',
        () async {
      final repo = _ControllableCalendarRepository(<CalendarEventEntity>[
        CalendarEventEntity(
          id: 'evt-late',
          title: 'Late Result',
          dateIso: '2026-08-01',
        ),
      ])
        ..holdNextGetEvents = true;
      final controller = CalendarController(repository: repo);

      final future = controller.searchEvents('Late');
      controller.dispose();
      repo.pendingCompleters.single.complete(repo.events);

      expect(await future, isEmpty);
    });
  });

  group('Stage 2.3 Widget Tests — Search UI, Navigation, Reveal & A11y', () {
    testWidgets(
      '1, 2, 3, 4, 8 & 11. Finds events far outside loaded window, shows empty/clear state, and navigates to event/task',
      (WidgetTester tester) async {
        final anchor = CalendarDate(year: 2026, month: 6, day: 15);
        final farPast = anchor.addDays(-220);
        final farFuture = anchor.addDays(365);
        String? openedTaskId;

        final calCtrl = CalendarController(
          repository: _InMemoryCalendarRepository(<CalendarEventEntity>[
            CalendarEventEntity(
              id: 'evt-past-title',
              title: 'Far Past Gala',
              dateIso: farPast.toIsoString(),
              isAllDay: true,
              notes: 'Black tie celebration',
              location: 'Addis Hall',
              category: 'family',
            ),
            CalendarEventEntity(
              id: 'evt-future-loc',
              title: 'Regional Retreat',
              dateIso: farFuture.toIsoString(),
              startTime: '09:00',
              endTime: '17:00',
              location: 'Hawassa Lakeside',
              category: 'work',
            ),
          ]),
          initialState: CalendarModuleState(
            selectedCalendarDate: anchor,
            viewMode: 'month',
          ),
        );
        final tasksCtrl = TasksController(
          repository: _InMemoryTasksRepository(<TaskEntity>[
            TaskEntity(
              id: 'task-far-gala',
              title: 'Confirm Gala Seating',
              description: 'Send list before evening',
              dueDate: farFuture,
            ),
          ]),
        );
        await Future.wait([calCtrl.loadAll(), tasksCtrl.loadAll()]);
        addTearDown(() {
          calCtrl.dispose();
          tasksCtrl.dispose();
        });

        await tester.pumpWidget(
          _wrapCalendar(
            calendarController: calCtrl,
            tasksController: tasksCtrl,
            onOpenTask: (id) => openedTaskId = id,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(CalendarMonthHeaderBar.searchButtonKey));
        await tester.pumpAndSettle();

        // Empty query shows no results view yet
        expect(find.byType(CalendarSearchResultsView), findsNothing);

        // No-match state + Clear search
        await tester.enterText(find.byType(TextField).first, 'zzzz-nomatch');
        await tester.pumpAndSettle();
        expect(find.text('No matching events or tasks'), findsOneWidget);
        expect(find.text('Clear search'), findsOneWidget);

        await tester.tap(find.text('Clear search'));
        await tester.pumpAndSettle();
        expect(find.byType(CalendarSearchResultsView), findsNothing);

        // Match by location outside loaded window
        await tester.enterText(find.byType(TextField).first, 'hawassa');
        await tester.pumpAndSettle();
        expect(find.text('Regional Retreat'), findsOneWidget);
        expect(find.text('Hawassa Lakeside'), findsOneWidget);

        // Match by title across event and linked task outside window
        await tester.enterText(find.byType(TextField).first, '  gala  ');
        await tester.pumpAndSettle();
        expect(find.text('Far Past Gala'), findsOneWidget);
        expect(find.text('Confirm Gala Seating'), findsOneWidget);
        expect(find.text('EVENTS (1)'), findsOneWidget);
        expect(find.text('TASKS (1)'), findsOneWidget);

        // Selecting event closes search, navigates to date, opens Edit Event
        await tester.tap(
          find.byKey(CalendarSearchResultsView.eventCardKey('evt-past-title')),
        );
        await tester.pumpAndSettle();
        expect(calCtrl.state.selectedCalendarDate, farPast);
        expect(find.byType(CalendarSearchBar), findsNothing);
        expect(find.text('Edit Event'), findsOneWidget);
        await tester.tap(find.text('Cancel').last);
        await tester.pumpAndSettle();

        // Reopen search and select task result
        await tester.tap(find.byKey(CalendarMonthHeaderBar.searchButtonKey));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, 'gala');
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(CalendarSearchResultsView.taskCardKey('task-far-gala')),
        );
        await tester.pumpAndSettle();
        expect(calCtrl.state.selectedCalendarDate, farFuture);
        expect(openedTaskId, 'task-far-gala');
        expect(find.byType(CalendarSearchBar), findsNothing);
      },
    );

    testWidgets(
      '10. Lazily renders long result collections with ListView.builder',
      (WidgetTester tester) async {
        final anchor = CalendarDate(year: 2026, month: 6, day: 15);
        final manyEvents = List<CalendarEventEntity>.generate(
          120,
          (int i) => CalendarEventEntity(
            id: 'evt-bulk-$i',
            title: 'Bulk Review #$i',
            dateIso: anchor.addDays(i).toIsoString(),
            isAllDay: true,
          ),
        );
        final calCtrl = CalendarController(
          repository: _InMemoryCalendarRepository(manyEvents),
          initialState: CalendarModuleState(
            selectedCalendarDate: anchor,
            viewMode: 'month',
          ),
        );
        await calCtrl.loadAll();
        addTearDown(calCtrl.dispose);

        await tester.pumpWidget(_wrapCalendar(calendarController: calCtrl));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(CalendarMonthHeaderBar.searchButtonKey));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, 'Bulk Review');
        await tester.pumpAndSettle();

        expect(find.text('EVENTS (120)'), findsOneWidget);
        expect(
          find.byKey(CalendarSearchResultsView.listKey),
          findsOneWidget,
        );
        expect(find.text('Bulk Review #0'), findsOneWidget);
        expect(find.text('Bulk Review #119'), findsNothing);

        await tester.scrollUntilVisible(
          find.text('Bulk Review #119'),
          500,
          scrollable: find.descendant(
            of: find.byKey(CalendarSearchResultsView.listKey),
            matching: find.byType(Scrollable),
          ),
        );
        expect(find.text('Bulk Review #119'), findsOneWidget);
      },
    );

    testWidgets(
      '12, 13, 14 & 15. Multi-day span, recurring single card, Ethiopian preference preserved, and close/reopen clears stale results',
      (WidgetTester tester) async {
        final anchor = CalendarDate(year: 2026, month: 6, day: 15);
        final calCtrl = CalendarController(
          repository: _InMemoryCalendarRepository(<CalendarEventEntity>[
            CalendarEventEntity(
              id: 'evt-span',
              title: 'Annual Camp',
              dateIso: '2026-09-10',
              endDateIso: '2026-09-12',
              isAllDay: true,
              recurrence: 'yearly',
            ),
          ]),
          initialState: CalendarModuleState(
            selectedCalendarDate: anchor,
            primaryCalendarSystem: CalendarSystem.ethiopian,
            viewMode: 'month',
          ),
        );
        await calCtrl.loadAll();
        addTearDown(calCtrl.dispose);

        await tester.pumpWidget(_wrapCalendar(calendarController: calCtrl));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(CalendarMonthHeaderBar.searchButtonKey));
        await tester.pumpAndSettle();

        // Opening search preserves date and calendar preference
        expect(calCtrl.state.selectedCalendarDate, anchor);
        expect(calCtrl.state.primaryCalendarSystem, CalendarSystem.ethiopian);

        await tester.enterText(find.byType(TextField).first, 'camp');
        await tester.pumpAndSettle();

        // Single persisted entry for recurring series + multi-day span badge
        expect(find.text('EVENTS (1)'), findsOneWidget);
        expect(find.text('3-day span'), findsOneWidget);
        expect(find.text('Repeats yearly'), findsOneWidget);
        expect(find.textContaining('E.C.'), findsWidgets);

        // Close and reopen clears transient state
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.byType(CalendarSearchBar), findsNothing);
        expect(calCtrl.state.selectedCalendarDate, anchor);
        expect(calCtrl.state.primaryCalendarSystem, CalendarSystem.ethiopian);

        await tester.tap(find.byKey(CalendarMonthHeaderBar.searchButtonKey));
        await tester.pumpAndSettle();
        final textField = tester.widget<TextField>(find.byType(TextField).first);
        expect(textField.controller?.text, isEmpty);
        expect(find.byType(CalendarSearchResultsView), findsNothing);
      },
    );

    testWidgets(
      '16. Rapid typing ignores stale out-of-order asynchronous responses and handles error + retry',
      (WidgetTester tester) async {
        final anchor = CalendarDate(year: 2026, month: 6, day: 15);
        final repo = _ControllableCalendarRepository(<CalendarEventEntity>[
          CalendarEventEntity(
            id: 'evt-alpha',
            title: 'Alpha Session',
            dateIso: '2026-07-01',
          ),
          CalendarEventEntity(
            id: 'evt-abacus',
            title: 'Abacus Lab',
            dateIso: '2026-07-02',
          ),
        ]);
        final calCtrl = CalendarController(
          repository: repo,
          initialState: CalendarModuleState(
            selectedCalendarDate: anchor,
            viewMode: 'month',
          ),
        );
        await calCtrl.loadAll();
        addTearDown(calCtrl.dispose);

        await tester.pumpWidget(_wrapCalendar(calendarController: calCtrl));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(CalendarMonthHeaderBar.searchButtonKey));
        await tester.pumpAndSettle();

        repo.holdNextGetEvents = true;
        await tester.enterText(find.byType(TextField).first, 'a');
        await tester.pump();
        await tester.enterText(find.byType(TextField).first, 'ab');
        await tester.pump();
        expect(repo.pendingCompleters.length, 2);

        // Newer query ('ab') resolves first
        repo.pendingCompleters[1].complete(repo.events);
        await tester.pumpAndSettle();
        expect(find.text('Abacus Lab'), findsOneWidget);
        expect(find.text('Alpha Session'), findsNothing);

        // Stale query ('a') resolves later and must NOT overwrite results
        repo.pendingCompleters[0].complete(repo.events);
        await tester.pumpAndSettle();
        expect(find.text('Abacus Lab'), findsOneWidget);
        expect(find.text('Alpha Session'), findsNothing);

        // Error state + Retry
        repo.holdNextGetEvents = false;
        repo.nextError = StateError('disk busy');
        await tester.enterText(find.byType(TextField).first, 'alpha');
        await tester.pumpAndSettle();
        expect(find.text('Could not search calendar'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(find.text('Alpha Session'), findsOneWidget);
      },
    );

    testWidgets(
      '17 & 20. Animated reveal mounts/unmounts smoothly and honors reduced-motion preference',
      (WidgetTester tester) async {
        final anchor = CalendarDate(year: 2026, month: 6, day: 15);
        final calCtrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: anchor,
            viewMode: 'month',
          ),
        );
        await calCtrl.loadAll();
        addTearDown(calCtrl.dispose);

        await tester.pumpWidget(
          _wrapCalendar(
            calendarController: calCtrl,
            disableAnimations: false,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AnimatedSize), findsOneWidget);
        expect(find.byType(CalendarSearchBar), findsNothing);

        await tester.tap(find.byKey(CalendarMonthHeaderBar.searchButtonKey));
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(CalendarSearchBar), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('calendar_search_reveal_fade')),
          findsOneWidget,
        );
        await tester.pumpAndSettle();

        // Reduced motion skips AnimatedSize and fade wrapper
        await tester.pumpWidget(
          _wrapCalendar(
            calendarController: calCtrl,
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AnimatedSize), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('calendar_search_reveal_fade')),
          findsNothing,
        );
        expect(find.byType(CalendarSearchBar), findsOneWidget);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.byType(CalendarSearchBar), findsNothing);
      },
    );

    testWidgets(
      '18 & 19. Renders without overflow at 320dp and 1.5x text scale (light/dark) with >=48dp touch targets and semantics',
      (WidgetTester tester) async {
        final handle = tester.ensureSemantics();
        addTearDown(handle.dispose);

        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final anchor = CalendarDate(year: 2026, month: 6, day: 15);
        final calCtrl = CalendarController(
          repository: _InMemoryCalendarRepository(<CalendarEventEntity>[
            CalendarEventEntity(
              id: 'evt-a11y',
              title: 'Community Budget Planning Review Meeting',
              dateIso: anchor.addDays(90).toIsoString(),
              endDateIso: anchor.addDays(92).toIsoString(),
              location: 'Main Conference Hall Downtown Addis Ababa',
              notes: 'Bring printed quarterly financial summaries for review',
              hasReminder: true,
              recurrence: 'monthly',
              category: 'finance',
            ),
          ]),
          initialState: CalendarModuleState(
            selectedCalendarDate: anchor,
            viewMode: 'month',
          ),
        );
        await calCtrl.loadAll();
        addTearDown(calCtrl.dispose);

        for (final theme in <ThemeData>[DaywellTheme.light, DaywellTheme.dark]) {
          await tester.pumpWidget(
            _wrapCalendar(
              calendarController: calCtrl,
              theme: theme,
              textScale: 1.5,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final searchBtnSize =
              tester.getSize(find.byKey(CalendarMonthHeaderBar.searchButtonKey));
          expect(searchBtnSize.width, greaterThanOrEqualTo(48.0));
          expect(searchBtnSize.height, greaterThanOrEqualTo(48.0));

          await tester.tap(find.byKey(CalendarMonthHeaderBar.searchButtonKey));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField).first, 'budget');
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final cardFinder =
              find.byKey(CalendarSearchResultsView.eventCardKey('evt-a11y'));
          expect(cardFinder, findsOneWidget);
          expect(tester.getSize(cardFinder).height, greaterThanOrEqualTo(48.0));

          final cardSemantics = tester.getSemantics(cardFinder);
          expect(cardSemantics.label, contains('Community Budget Planning'));
          expect(cardSemantics.label, contains('3-day span'));
          expect(cardSemantics.label, contains('Tap to view on Calendar'));

          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
        }
      },
    );
  });
}
