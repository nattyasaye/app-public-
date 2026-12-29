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
        final occ =
            CalendarViewHelpers.buildPersistedOccurrence(matches.single);
        expect(occ.identity,
            ('evt-weekly', CalendarDate(year: 2026, month: 1, day: 5)));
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
        final cancelButton = find.text('Cancel').last;
        await tester.ensureVisible(cancelButton);
        await tester.pumpAndSettle();
        await tester.tap(cancelButton);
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
        final textField =
            tester.widget<TextField>(find.byType(TextField).first);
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
        try {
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

          for (final theme in <ThemeData>[
            DaywellTheme.light,
            DaywellTheme.dark
          ]) {
            await tester.pumpWidget(
              _wrapCalendar(
                calendarController: calCtrl,
                theme: theme,
                textScale: 1.5,
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            final searchBtnSize = tester
                .getSize(find.byKey(CalendarMonthHeaderBar.searchButtonKey));
            expect(searchBtnSize.width, greaterThanOrEqualTo(48.0));
            expect(searchBtnSize.height, greaterThanOrEqualTo(48.0));

            await tester
                .tap(find.byKey(CalendarMonthHeaderBar.searchButtonKey));
            await tester.pumpAndSettle();
            await tester.enterText(find.byType(TextField).first, 'budget');
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            final cardFinder =
                find.byKey(CalendarSearchResultsView.eventCardKey('evt-a11y'));
            expect(cardFinder, findsOneWidget);
            expect(
                tester.getSize(cardFinder).height, greaterThanOrEqualTo(48.0));

            final cardSemantics = tester.getSemantics(cardFinder);
            expect(cardSemantics.label, contains('Community Budget Planning'));
            expect(cardSemantics.label, contains('3-day span'));
            expect(cardSemantics.label, contains('Tap to view on Calendar'));

            await tester.tap(find.text('Cancel'));
            await tester.pumpAndSettle();
          }
        } finally {
          handle.dispose();
        }
      },
    );
  });

  group('Stage 2.4 Regression Tests — Search Reliability (F1, F2, F3)', () {
    testWidgets(
      'F1. Event-list refresh immediately clears prior results, shows loading, ignores stale responses, and handles disposal safely',
      (WidgetTester tester) async {
        final anchor = CalendarDate(year: 2026, month: 6, day: 15);
        final repo = _ControllableCalendarRepository(<CalendarEventEntity>[
          CalendarEventEntity(
            id: 'evt-old',
            title: 'Sprint Review Old',
            dateIso: anchor.addDays(90).toIsoString(),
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
        await tester.enterText(find.byType(TextField).first, 'Sprint Review');
        await tester.pumpAndSettle();
        expect(find.text('Sprint Review Old'), findsOneWidget);

        // Hold async searches triggered by repository event changes.
        repo.holdNextGetEvents = true;
        final createdEvent = CalendarEventEntity(
          id: 'evt-new',
          title: 'Sprint Review New',
          dateIso: anchor.addDays(91).toIsoString(),
        );
        // Trigger createEvent -> updates state.events -> triggers search refresh.
        // Note: createEvent calls _finalizeSavedEventState which also calls
        // getEvents(), so capture completers cleanly by updating state via loadAll.
        repo.events.add(createdEvent);
        final refreshFuture = calCtrl.loadAll();
        await tester.pump();

        // While loadAll is pending, prior search results remain until events change;
        // once loadAll completes, search refresh enters loading and hides stale results.
        repo.pendingCompleters.first.complete(
          List<CalendarEventEntity>.from(repo.events),
        );
        await refreshFuture;
        await tester.pump();

        expect(find.text('Searching calendar...'), findsOneWidget);
        expect(find.text('Sprint Review Old'), findsNothing);
        expect(repo.pendingCompleters.length, 2);

        // Trigger a second event refresh so completers[1] becomes stale.
        repo.events.add(
          CalendarEventEntity(
            id: 'evt-latest',
            title: 'Sprint Review Latest',
            dateIso: anchor.addDays(92).toIsoString(),
          ),
        );
        final refreshFuture2 = calCtrl.loadAll();
        await tester.pump();
        repo.pendingCompleters[2].complete(
          List<CalendarEventEntity>.from(repo.events),
        );
        await refreshFuture2;
        await tester.pump();
        expect(repo.pendingCompleters.length, 4);

        // Complete latest search first.
        repo.pendingCompleters[3].complete(
          List<CalendarEventEntity>.from(repo.events),
        );
        await tester.pumpAndSettle();
        expect(find.text('Sprint Review Latest'), findsOneWidget);

        // Completing stale refresh must NOT overwrite latest results.
        repo.pendingCompleters[1].complete(<CalendarEventEntity>[
          CalendarEventEntity(
            id: 'evt-stale',
            title: 'Sprint Review Stale',
            dateIso: anchor.addDays(93).toIsoString(),
          ),
        ]);
        await tester.pumpAndSettle();
        expect(find.text('Sprint Review Latest'), findsOneWidget);
        expect(find.text('Sprint Review Stale'), findsNothing);

        // Disposal while a refresh is in flight must not throw.
        final refreshFuture3 = calCtrl.loadAll();
        await tester.pump();
        repo.pendingCompleters[4].complete(
          List<CalendarEventEntity>.from(repo.events),
        );
        await refreshFuture3;
        await tester.pump();
        final pendingAfterMount = repo.pendingCompleters.last;
        await tester.pumpWidget(const SizedBox.shrink());
        pendingAfterMount.complete(List<CalendarEventEntity>.from(repo.events));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'F1. Controller replacement immediately hides old results, shows loading, ignores old controller completion, and publishes new controller results',
      (WidgetTester tester) async {
        final anchor = CalendarDate(year: 2026, month: 6, day: 15);
        final oldRepo = _ControllableCalendarRepository(<CalendarEventEntity>[
          CalendarEventEntity(
            id: 'evt-ctrl-old',
            title: 'Board Sync Alpha',
            dateIso: anchor.addDays(40).toIsoString(),
          ),
        ]);
        final newRepo = _ControllableCalendarRepository(<CalendarEventEntity>[
          CalendarEventEntity(
            id: 'evt-ctrl-new',
            title: 'Board Sync Beta',
            dateIso: anchor.addDays(45).toIsoString(),
          ),
        ]);
        final oldCtrl = CalendarController(
          repository: oldRepo,
          initialState: CalendarModuleState(
            selectedCalendarDate: anchor,
            viewMode: 'month',
          ),
        );
        final newCtrl = CalendarController(
          repository: newRepo,
          initialState: CalendarModuleState(
            selectedCalendarDate: anchor,
            viewMode: 'month',
          ),
        );
        await Future.wait([oldCtrl.loadAll(), newCtrl.loadAll()]);
        addTearDown(() {
          oldCtrl.dispose();
          newCtrl.dispose();
        });

        await tester.pumpWidget(_wrapCalendar(calendarController: oldCtrl));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(CalendarMonthHeaderBar.searchButtonKey));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, 'Board Sync');
        await tester.pumpAndSettle();
        expect(find.text('Board Sync Alpha'), findsOneWidget);

        // Start a slow search on oldCtrl, then swap to newCtrl while pending.
        oldRepo.holdNextGetEvents = true;
        newRepo.holdNextGetEvents = true;
        await tester.enterText(find.byType(TextField).first, 'Board Sync ');
        await tester.pump();
        final staleOldCompleter = oldRepo.pendingCompleters.single;

        await tester.pumpWidget(_wrapCalendar(calendarController: newCtrl));
        await tester.pump();

        // Must immediately show loading and hide oldCtrl's result.
        expect(find.text('Searching calendar...'), findsOneWidget);
        expect(find.text('Board Sync Alpha'), findsNothing);
        expect(newRepo.pendingCompleters.length, 1);

        // Resolve newCtrl first, then stale oldCtrl.
        newRepo.pendingCompleters.single.complete(
          List<CalendarEventEntity>.from(newRepo.events),
        );
        await tester.pumpAndSettle();
        expect(find.text('Board Sync Beta'), findsOneWidget);
        expect(find.text('Board Sync Alpha'), findsNothing);

        staleOldCompleter.complete(
          List<CalendarEventEntity>.from(oldRepo.events),
        );
        await tester.pumpAndSettle();
        expect(find.text('Board Sync Beta'), findsOneWidget);
        expect(find.text('Board Sync Alpha'), findsNothing);
      },
    );

    testWidgets(
      'F2. Search failure clears obsolete results in view state and Retry supersedes stale requests',
      (WidgetTester tester) async {
        final anchor = CalendarDate(year: 2026, month: 6, day: 15);
        final repo = _ControllableCalendarRepository(<CalendarEventEntity>[
          CalendarEventEntity(
            id: 'evt-f2-one',
            title: 'Design Review',
            dateIso: anchor.addDays(15).toIsoString(),
          ),
          CalendarEventEntity(
            id: 'evt-f2-two',
            title: 'Design Workshop',
            dateIso: anchor.addDays(16).toIsoString(),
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

        Finder resultText(String text) => find.descendant(
              of: find.byType(CalendarSearchResultsView),
              matching: find.text(text),
            );

        // Initial search succeeds and populates results.
        await tester.enterText(find.byType(TextField).first, 'Design Review');
        await tester.pumpAndSettle();
        expect(resultText('Design Review'), findsOneWidget);

        // Subsequent search fails -> obsolete results cleared from widget props.
        repo.nextError = StateError('search read failure');
        await tester.enterText(find.byType(TextField).first, 'Design Workshop');
        await tester.pumpAndSettle();

        expect(find.text('Could not search calendar'), findsOneWidget);
        final errorView = tester.widget<CalendarSearchResultsView>(
          find.byType(CalendarSearchResultsView),
        );
        expect(errorView.events, isEmpty);

        // Start a held query, then retry -> stale held query must not overwrite retry.
        repo.holdNextGetEvents = true;
        await tester.enterText(find.byType(TextField).first, 'Design Work');
        await tester.pump();
        final staleCompleter = repo.pendingCompleters.single;

        repo.holdNextGetEvents = false;
        await tester.enterText(find.byType(TextField).first, 'Design Workshop');
        await tester.pumpAndSettle();
        expect(resultText('Design Workshop'), findsOneWidget);
        expect(resultText('Design Review'), findsNothing);

        // Stale completer resolves with obsolete data -> ignored.
        staleCompleter.complete(<CalendarEventEntity>[
          CalendarEventEntity(
            id: 'evt-f2-stale',
            title: 'Design Work Stale',
            dateIso: anchor.addDays(17).toIsoString(),
          ),
        ]);
        await tester.pumpAndSettle();
        expect(resultText('Design Workshop'), findsOneWidget);
        expect(resultText('Design Work Stale'), findsNothing);

        // Fail again, tap Retry, verify success.
        repo.nextError = StateError('transient error');
        await tester.enterText(find.byType(TextField).first, 'Design Review');
        await tester.pumpAndSettle();
        expect(find.text('Could not search calendar'), findsOneWidget);

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(resultText('Design Review'), findsOneWidget);
        expect(resultText('Design Workshop'), findsNothing);
      },
    );

    testWidgets(
      'F3. Deleting last custom-category event clears invisible filter and refreshes search, while valid custom and built-in filters remain active',
      (WidgetTester tester) async {
        final anchor = CalendarDate(year: 2026, month: 6, day: 15);
        final repo = _InMemoryCalendarRepository(<CalendarEventEntity>[
          CalendarEventEntity(
            id: 'evt-errand-only',
            title: 'Market Run Milk',
            dateIso: anchor.addDays(50).toIsoString(),
            category: 'errands',
          ),
          CalendarEventEntity(
            id: 'evt-personal-milk',
            title: 'Home Grocery Milk',
            dateIso: anchor.addDays(55).toIsoString(),
            category: 'personal',
          ),
          CalendarEventEntity(
            id: 'evt-work-only',
            title: 'Quarterly Deck Milk',
            dateIso: anchor.addDays(60).toIsoString(),
            category: 'work',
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

        // Select custom category 'errands'.
        await tester.tap(find.byKey(CalendarMonthHeaderBar.optionsButtonKey));
        await tester.pumpAndSettle();
        final errandsRow = find.byKey(
          const ValueKey<String>('calendar_options_category_errands'),
        );
        await tester.ensureVisible(errandsRow);
        await tester.pumpAndSettle();
        await tester.tap(errandsRow);
        await tester.pumpAndSettle();
        expect(find.text('Category: Errands'), findsOneWidget);

        // Search 'milk' -> only the 'errands' event matches initially.
        await tester.tap(find.byKey(CalendarMonthHeaderBar.searchButtonKey));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, 'milk');
        await tester.pumpAndSettle();
        expect(find.text('Market Run Milk'), findsOneWidget);
        expect(find.text('Home Grocery Milk'), findsNothing);
        expect(find.text('Quarterly Deck Milk'), findsNothing);

        // Delete the last 'errands' event -> obsolete filter clears automatically
        // and search refreshes to include remaining 'milk' events.
        await calCtrl.deleteEvent('evt-errand-only');
        await tester.pumpAndSettle();
        expect(find.text('Category: Errands'), findsNothing);
        expect(find.text('Market Run Milk'), findsNothing);
        expect(find.text('Home Grocery Milk'), findsOneWidget);
        expect(find.text('Quarterly Deck Milk'), findsOneWidget);

        // Built-in category 'work' remains active even after its last event is deleted.
        await tester.tap(find.byKey(CalendarMonthHeaderBar.optionsButtonKey));
        await tester.pumpAndSettle();
        final workRow = find.byKey(
          const ValueKey<String>('calendar_options_category_work'),
        );
        await tester.ensureVisible(workRow);
        await tester.pumpAndSettle();
        await tester.tap(workRow);
        await tester.pumpAndSettle();
        expect(find.text('Category: Work'), findsOneWidget);
        expect(find.text('Quarterly Deck Milk'), findsOneWidget);
        expect(find.text('Home Grocery Milk'), findsNothing);

        await calCtrl.deleteEvent('evt-work-only');
        await tester.pumpAndSettle();
        expect(find.text('Category: Work'), findsOneWidget);
        expect(find.text('No matching events or tasks'), findsOneWidget);
        expect(find.text('Home Grocery Milk'), findsNothing);

        // Still-valid custom category filter stays active when another event in it exists.
        final extraA = CalendarEventEntity(
          id: 'evt-study-a',
          title: 'Study Milk A',
          dateIso: anchor.addDays(70).toIsoString(),
          category: 'study',
        );
        final extraB = CalendarEventEntity(
          id: 'evt-study-b',
          title: 'Study Milk B',
          dateIso: anchor.addDays(71).toIsoString(),
          category: 'study',
        );
        repo.events.addAll(<CalendarEventEntity>[extraA, extraB]);
        await calCtrl.loadAll();
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(CalendarMonthHeaderBar.optionsButtonKey));
        await tester.pumpAndSettle();
        final studyRow = find.byKey(
          const ValueKey<String>('calendar_options_category_study'),
        );
        await tester.ensureVisible(studyRow);
        await tester.pumpAndSettle();
        await tester.tap(studyRow);
        await tester.pumpAndSettle();
        expect(find.text('Category: Study'), findsOneWidget);
        expect(find.text('Study Milk A'), findsOneWidget);
        expect(find.text('Study Milk B'), findsOneWidget);

        await calCtrl.deleteEvent('evt-study-a');
        await tester.pumpAndSettle();
        expect(find.text('Category: Study'), findsOneWidget);
        expect(find.text('Study Milk A'), findsNothing);
        expect(find.text('Study Milk B'), findsOneWidget);
        expect(find.text('Home Grocery Milk'), findsNothing);
      },
    );
  });
}
