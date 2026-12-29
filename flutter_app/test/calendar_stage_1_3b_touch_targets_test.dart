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
import 'package:personal_management_app/ui/widgets/calendar/calendar_day_ticker.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_event_cards.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_event_form_sheet.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_header_controls.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_grid.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_year_jump_dialog.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_options_sheet.dart';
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
  String? notes,
  bool hasReminder = false,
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
    notes: notes,
    hasReminder: hasReminder,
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
}) {
  return TaskEntity(
    id: id,
    title: title,
    dueDate: dueDate,
    scheduledDate: scheduledDate,
    scheduledTime: scheduledTime,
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

Finder _inkWellWrappingText(String label) => find
    .ancestor(
      of: find.text(label),
      matching: find.byType(InkWell),
    )
    .first;

void _expectMinTouchTarget(WidgetTester tester, Finder finder, String label) {
  expect(finder, findsWidgets, reason: 'Expected finder for $label');
  final size = tester.getSize(finder.first);
  expect(
    size.width,
    greaterThanOrEqualTo(48.0),
    reason: '$label width (${size.width}) must be >= 48dp',
  );
  expect(
    size.height,
    greaterThanOrEqualTo(48.0),
    reason: '$label height (${size.height}) must be >= 48dp',
  );
}

void main() {
  group('Calendar Stage 1.3B — Touch-Target Accessibility (N1)', () {
    testWidgets(
      '1. Header controls and view-mode segments meet 48dp minimum on 360dp and 320dp phones',
      (WidgetTester tester) async {
        final selected = CalendarDate(year: 2026, month: 5, day: 12);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: selected,
            primaryCalendarSystem: CalendarSystem.gregorian,
            viewMode: 'month',
          ),
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);

        for (final width in <double>[360, 320]) {
          await tester.binding.setSurfaceSize(Size(width, 800));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: Scaffold(
                body: CalendarView(calendarController: ctrl),
              ),
            ),
          );
          await tester.pumpAndSettle();

          _expectMinTouchTarget(
            tester,
            find.byKey(CalendarMonthHeaderBar.monthJumpButtonKey),
            'monthJump@$width',
          );
          _expectMinTouchTarget(
            tester,
            find.byKey(CalendarMonthHeaderBar.todayButtonKey),
            'today@$width',
          );
          _expectMinTouchTarget(
            tester,
            find.byKey(CalendarMonthHeaderBar.searchButtonKey),
            'search@$width',
          );
          _expectMinTouchTarget(
            tester,
            find.byKey(CalendarMonthHeaderBar.optionsButtonKey),
            'options@$width',
          );

          for (final mode in const <String>['Month', 'Week', 'Day', 'Agenda']) {
            final segmentFinder = _inkWellWrappingText(mode);
            final size = tester.getSize(segmentFinder);
            expect(
              size.height,
              greaterThanOrEqualTo(48.0),
              reason: '$mode segment height (${size.height}) must be >= 48dp',
            );
          }

          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      '2. Month List event and task tiles and day selector meet 48dp minimum height and remain interactive',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final selected = CalendarDate(year: 2026, month: 5, day: 12);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository([
            _event(
              id: 'ev-list',
              title: 'Standup',
              dateIso: selected.toIsoString(),
              startTime: '09:00',
              endTime: '09:30',
            ),
          ]),
          initialState: CalendarModuleState(
            selectedCalendarDate: selected,
            primaryCalendarSystem: CalendarSystem.gregorian,
            viewMode: 'month',
            monthDensityMode: CalendarMonthDensityMode.list,
          ),
        );
        final tasksCtrl = TasksController(
          repository: _InMemoryTasksRepository([
            _task(
              id: 't-list',
              title: 'Send Notes',
              dueDate: selected,
            ),
          ]),
        );
        await Future.wait([ctrl.loadAll(), tasksCtrl.loadAll()]);
        addTearDown(ctrl.dispose);
        addTearDown(tasksCtrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: CalendarView(
                calendarController: ctrl,
                tasksController: tasksCtrl,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final dayCell = find.byKey(
          ValueKey<String>('calendar_list_day_${selected.toIsoString()}'),
        );
        await tester.ensureVisible(dayCell);
        await tester.pumpAndSettle();
        _expectMinTouchTarget(tester, dayCell, 'listDayCell');

        final eventTile = _inkWellWrappingText('Standup');
        final eventSize = tester.getSize(eventTile);
        expect(eventSize.height, greaterThanOrEqualTo(48.0));

        final taskTile = _inkWellWrappingText('Send Notes');
        final taskSize = tester.getSize(taskTile);
        expect(taskSize.height, greaterThanOrEqualTo(48.0));

        final taskToggle = find.byTooltip('Complete Send Notes');
        _expectMinTouchTarget(tester, taskToggle, 'listTaskToggle');

        // Confirm tapping the event tile still opens the Edit Event sheet.
        await tester.tap(eventTile);
        await tester.pumpAndSettle();
        expect(find.text('Save'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. Month Compact and Stacked day cells preserve >=48dp height (and >=48dp width in Compact at 390dp)',
      (WidgetTester tester) async {
        final selected = CalendarDate(year: 2026, month: 5, day: 12);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: selected,
            primaryCalendarSystem: CalendarSystem.gregorian,
            viewMode: 'month',
            monthDensityMode: CalendarMonthDensityMode.compact,
          ),
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);

        await tester.binding.setSurfaceSize(const Size(390, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: CalendarView(calendarController: ctrl),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final compactDay = find.descendant(
          of: find.byType(CalendarMonthGridCard),
          matching: _inkWellWrappingText('12'),
        );
        _expectMinTouchTarget(tester, compactDay, 'compactDay@390');

        ctrl.setMonthDensityMode(CalendarMonthDensityMode.stacked);
        await tester.pumpAndSettle();

        final stackedDay = find.byKey(
          ValueKey<String>('calendar_stacked_cell_${selected.toIsoString()}'),
        );
        final stackedSize = tester.getSize(stackedDay);
        expect(stackedSize.height, greaterThanOrEqualTo(48.0));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '4. CalendarDayTicker stacks chevrons at 360dp and uses inline chevrons at 368dp and 412dp with all targets >=48x48',
      (WidgetTester tester) async {
        final start = CalendarDate(year: 2026, month: 5, day: 10);
        final selected = CalendarDate(year: 2026, month: 5, day: 12);
        final visibleDates = List<CalendarDate>.generate(
          5,
          (i) => start.addDays(i),
        );

        Future<void> pumpTickerAtWidth(double width) async {
          await tester.binding.setSurfaceSize(Size(width, 400));
          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: Scaffold(
                body: CalendarDayTicker(
                  windowStartDate: start,
                  selectedDate: selected,
                  today: selected,
                  primarySystem: CalendarSystem.gregorian,
                  events: const <CalendarEventEntity>[],
                  projectedTasks: const <TaskCalendarOccurrence>[],
                  effectiveCategoryFilter: 'all',
                  onSelectDate: (_) {},
                  onStepWindow: (_) {},
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        addTearDown(() => tester.binding.setSurfaceSize(null));

        // 360dp: stacked chevrons keep every day cell >= 48x48.
        await pumpTickerAtWidth(360);
        final prev360 = find.byKey(CalendarDayTicker.prevButtonKey);
        final next360 = find.byKey(CalendarDayTicker.nextButtonKey);
        _expectMinTouchTarget(tester, prev360, 'prev@360');
        _expectMinTouchTarget(tester, next360, 'next@360');
        for (final date in visibleDates) {
          _expectMinTouchTarget(
            tester,
            find.byKey(CalendarDayTicker.dayCellKey(date)),
            'tickerCell(${date.toIsoString()})@360',
          );
        }
        // Chevrons sit above the day strip at 360dp.
        expect(
          tester.getCenter(prev360).dy,
          lessThan(
            tester
                .getCenter(
                  find.byKey(CalendarDayTicker.dayCellKey(selected)),
                )
                .dy,
          ),
        );

        // 368dp and 412dp: inline chevrons keep every day cell >= 48x48.
        for (final width in <double>[368, 412]) {
          await pumpTickerAtWidth(width);
          final prev = find.byKey(CalendarDayTicker.prevButtonKey);
          final next = find.byKey(CalendarDayTicker.nextButtonKey);
          _expectMinTouchTarget(tester, prev, 'prev@$width');
          _expectMinTouchTarget(tester, next, 'next@$width');
          for (final date in visibleDates) {
            _expectMinTouchTarget(
              tester,
              find.byKey(CalendarDayTicker.dayCellKey(date)),
              'tickerCell(${date.toIsoString()})@$width',
            );
          }
          expect(
            (tester.getCenter(prev).dy -
                    tester
                        .getCenter(
                          find.byKey(CalendarDayTicker.dayCellKey(selected)),
                        )
                        .dy)
                .abs(),
            lessThan(16.0),
            reason: 'Expected inline chevrons at ${width}dp',
          );
        }

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '5. Wide Week board Daily Rhythm marker, day header, and add button meet 48x48 at 872dp (840dp board) and 1000dp',
      (WidgetTester tester) async {
        final selected = CalendarDate(year: 2026, month: 5, day: 12);
        final rhythmDate = CalendarDate(year: 2026, month: 5, day: 14);
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository(),
          initialState: CalendarModuleState(
            selectedCalendarDate: selected,
            primaryCalendarSystem: CalendarSystem.gregorian,
            viewMode: 'week',
          ),
        );
        final tasksCtrl = TasksController(
          repository: _InMemoryTasksRepository(),
        );
        final rhythmCtrl = DailyRhythmController(
          repository: _InMemoryDailyRhythmRepository([
            DailyRhythmDayEntity(
              dateIso: rhythmDate.toIsoString(),
              bibleStudyDone: true,
              prayerDone: true,
              taskReviewConfirmed: true,
              financeCloseStatus:
                  DailyRhythmFinanceCloseStatuses.closedNoTransactions,
              updatedAt: '2026-05-14T18:00:00.000Z',
            ),
          ]),
        );
        await Future.wait([
          ctrl.loadAll(),
          tasksCtrl.loadAll(),
          rhythmCtrl.loadAll(today: rhythmDate),
        ]);
        addTearDown(ctrl.dispose);
        addTearDown(tasksCtrl.dispose);
        addTearDown(rhythmCtrl.dispose);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final width in <double>[872, 1000]) {
          await tester.binding.setSurfaceSize(Size(width, 900));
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

          final rhythmButton = find.byTooltip('View Daily Rhythm');
          _expectMinTouchTarget(
            tester,
            rhythmButton,
            'weekDailyRhythm@$width',
          );
          _expectMinTouchTarget(
            tester,
            find.byKey(CalendarWeekView.dayStripCellKey(rhythmDate)),
            'weekDayHeader@$width',
          );
          _expectMinTouchTarget(
            tester,
            find.byTooltip('Add event on ${rhythmDate.toIsoString()}'),
            'weekAddEvent@$width',
          );

          await tester.ensureVisible(rhythmButton);
          await tester.pumpAndSettle();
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
        }
      },
    );

    testWidgets(
      '6. Minimal CalendarEventCard and CalendarTaskOccurrenceCard maintain >=48dp touch target height',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final date = CalendarDate(year: 2026, month: 5, day: 12);
        var eventTapped = false;
        var taskTapped = false;
        final minimalEvent = _event(
          id: 'ev-min',
          title: 'Ping',
          dateIso: date.toIsoString(),
          isAllDay: true,
        );
        final minimalTask = _task(id: 't-min', title: 'Check');

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Column(
                children: [
                  CalendarEventCard(
                    event: minimalEvent,
                    forDate: date,
                    onTap: () => eventTapped = true,
                  ),
                  CalendarTaskOccurrenceCard(
                    occurrence: _occ(
                      id: 'occ-min',
                      task: minimalTask,
                      date: date,
                      projected: true,
                    ),
                    onOpenTask: (_) => taskTapped = true,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final eventCardInk = _inkWellWrappingText('Ping');
        final taskCardInk = _inkWellWrappingText('Check');
        expect(tester.getSize(eventCardInk).height, greaterThanOrEqualTo(48.0));
        expect(tester.getSize(taskCardInk).height, greaterThanOrEqualTo(48.0));

        await tester.tap(eventCardInk);
        await tester.tap(taskCardInk);
        await tester.pumpAndSettle();
        expect(eventTapped, isTrue);
        expect(taskTapped, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '7. Event form sheet, Month/Year jump dialog, and Options sheet controls meet 48dp hit targets',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final date = CalendarDate(year: 2026, month: 5, day: 12);
        final existing = _event(
          id: 'ev-edit',
          title: 'Planning',
          dateIso: date.toIsoString(),
          endDateIso: date.addDays(1).toIsoString(),
          startTime: '10:00',
          endTime: '11:00',
        );
        final ctrl = CalendarController(
          repository: _InMemoryCalendarRepository([existing]),
          initialState: CalendarModuleState(
            selectedCalendarDate: date,
            primaryCalendarSystem: CalendarSystem.gregorian,
            viewMode: 'month',
          ),
        );
        await ctrl.loadAll();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    TextButton(
                      onPressed: () => showCalendarEventFormSheet(
                        context: context,
                        calendarController: ctrl,
                        existing: existing,
                      ),
                      child: const Text('Open Form'),
                    ),
                    TextButton(
                      onPressed: () => showCalendarMonthYearJumpDialog(
                        context: context,
                        displayedMonth: date,
                        selectedDate: date,
                        system: CalendarSystem.gregorian,
                        onJumpToToday: () {},
                        onSelectDate: (_) {},
                      ),
                      child: const Text('Open Jump'),
                    ),
                    TextButton(
                      onPressed: () => showCalendarOptionsSheet(
                        context: context,
                        calendarController: ctrl,
                        categoryFilter: 'all',
                        onSelectCategoryFilter: (_) {},
                      ),
                      child: const Text('Open Options'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Event Form Sheet
        await tester.tap(find.text('Open Form'));
        await tester.pumpAndSettle();

        for (final label in <String>[
          'Date: ${date.toIsoString()}',
          'Start: 10:00',
          'End: 11:00',
          'Delete',
          'Cancel',
          'Save',
        ]) {
          final button = find.ancestor(
            of: find.text(label),
            matching: find.bySubtype<ButtonStyleButton>(),
          );
          _expectMinTouchTarget(tester, button, 'form($label)');
        }
        _expectMinTouchTarget(
          tester,
          find.byTooltip('Clear end date'),
          'clearEndDate',
        );
        final cancelButton = find.text('Cancel');
        await tester.ensureVisible(cancelButton);
        await tester.pumpAndSettle();
        await tester.tap(cancelButton);
        await tester.pumpAndSettle();

        // Month/Year Jump Dialog
        await tester.tap(find.text('Open Jump'));
        await tester.pumpAndSettle();
        _expectMinTouchTarget(
          tester,
          find.byTooltip('Previous Year'),
          'jumpPrevYear',
        );
        _expectMinTouchTarget(
          tester,
          find.byTooltip('Next Year'),
          'jumpNextYear',
        );
        _expectMinTouchTarget(
          tester,
          _inkWellWrappingText('May'),
          'jumpMonthMay',
        );
        _expectMinTouchTarget(
          tester,
          find.ancestor(
            of: find.text('Today'),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
          'jumpToday',
        );
        _expectMinTouchTarget(
          tester,
          find.ancestor(
            of: find.text('Close'),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
          'jumpClose',
        );
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        // Options Sheet
        await tester.tap(find.text('Open Options'));
        await tester.pumpAndSettle();
        _expectMinTouchTarget(
          tester,
          find.byTooltip('Close options'),
          'optionsClose',
        );
        for (final seg in const <String>[
          'Gregorian',
          'Ethiopian',
          'Compact',
          'Stacked',
          'List',
        ]) {
          final size = tester.getSize(_inkWellWrappingText(seg));
          expect(
            size.height,
            greaterThanOrEqualTo(48.0),
            reason:
                'Options segment $seg height (${size.height}) must be >= 48dp',
          );
        }
        await tester.tap(find.byTooltip('Close options'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
