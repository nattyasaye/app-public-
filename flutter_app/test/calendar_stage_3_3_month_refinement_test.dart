import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/calendar/calendar_state.dart';
import 'package:personal_management_app/application/daily_rhythm/daily_rhythm_controller.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/application/tasks/tasks_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/calendar/calendar_contracts.dart';
import 'package:personal_management_app/domain/calendar/calendar_models.dart';
import 'package:personal_management_app/domain/calendar/calendar_view_helpers.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_contracts.dart';
import 'package:personal_management_app/domain/daily_rhythm/daily_rhythm_models.dart';
import 'package:personal_management_app/domain/notes/calendar_notes_helpers.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';
import 'package:personal_management_app/domain/tasks/task_calendar_engine.dart';
import 'package:personal_management_app/domain/tasks/task_contracts.dart';
import 'package:personal_management_app/domain/tasks/task_models.dart';
import 'package:personal_management_app/ui/screens/calendar_view.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_cell_indicators.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_activity_helper.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_density_widgets.dart';
import 'package:personal_management_app/ui/widgets/calendar/calendar_month_grid.dart';
import 'package:personal_management_app/ui/widgets/daily_rhythm_dashboard_widgets.dart';

import 'support/legacy_notes_repository_stub.dart';

class _CountingCalendarRepository implements ICalendarRepository {
  final List<CalendarEventEntity> _events;
  int getEventsCallCount = 0;

  _CountingCalendarRepository([List<CalendarEventEntity>? seed])
      : _events = List<CalendarEventEntity>.from(seed ?? const []);

  @override
  Future<List<CalendarEventEntity>> getEvents({
    String? dateIso,
    String? category,
  }) async {
    getEventsCallCount++;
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

class _Stage33NotesRepository extends LegacyInMemoryNotesRepository {
  @override
  Future<int> clearLinksForTarget({
    required String linkedModule,
    required String linkedId,
  }) async {
    var cleared = 0;
    final keys = store.keys.toList(growable: false);
    for (final key in keys) {
      final note = store[key]!;
      if (note.linkedModule == linkedModule && note.linkedId == linkedId) {
        store[key] = note.copyWith(clearLink: true);
        cleared++;
      }
    }
    return cleared;
  }
}

class _MinimalTasksRepository implements ITasksRepository {
  final List<TaskEntity> _tasks;

  _MinimalTasksRepository([List<TaskEntity>? seed])
      : _tasks = List<TaskEntity>.from(seed ?? const []);

  @override
  Future<List<TaskEntity>> getTasks({
    String? status,
    String? priority,
    String? projectId,
    bool? isOverdue,
  }) async =>
      List<TaskEntity>.from(_tasks);

  @override
  Future<TaskEntity?> getTaskById(String id) async => null;

  @override
  Future<TaskEntity> createTask(TaskEntity task) async => task;

  @override
  Future<TaskEntity> updateTask(TaskEntity task) async => task;

  @override
  Future<void> deleteTask(String id) async {}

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
  }) async =>
      _store.values.toList(growable: false);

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

/// Wrapper iterable tracking how many times its iterator is requested.
class _CountingIterable<T> extends Iterable<T> {
  final List<T> _items;
  int iteratorCalls = 0;

  _CountingIterable(this._items);

  @override
  Iterator<T> get iterator {
    iteratorCalls++;
    return _items.iterator;
  }
}

CalendarEventEntity _event({
  required String id,
  required String title,
  required String dateIso,
  String? endDateIso,
  String? startTime,
  String? recurrence,
  bool isAllDay = false,
  String category = 'work',
}) {
  return CalendarEventEntity(
    id: id,
    title: title,
    dateIso: dateIso,
    endDateIso: endDateIso,
    startTime: startTime,
    recurrence: recurrence,
    isAllDay: isAllDay,
    category: category,
  );
}

void main() {
  group('Stage 3.3 — Note indexing & JDN equivalence', () {
    test(
      '1. buildEventNoteIndex & buildDateNoteIndex handle multiple notes, '
      'empty content, unlinked/other-module notes, archived, trashed, and '
      'deduplication deterministically',
      () {
        final day1 = CalendarDate(year: 2026, month: 5, day: 10);
        final day2 = CalendarDate(year: 2026, month: 5, day: 12);
        final events = <CalendarEventEntity>[
          _event(
              id: 'evt-1', title: 'Design Review', dateIso: day1.toIsoString()),
          _event(
              id: 'evt-2', title: 'Budget Sync', dateIso: day1.toIsoString()),
          _event(id: 'evt-3', title: 'Site Visit', dateIso: day2.toIsoString()),
        ];

        final noteActive = NoteEntity(
          id: 'n-1',
          title: 'Minutes',
          content: 'Key decisions',
          linkedModule: NoteEntity.calendarLinkModule,
          linkedId: 'evt-1',
        );
        final noteEmptyContent = NoteEntity(
          id: 'n-2',
          title: 'Quick Scratch',
          content: '',
          linkedModule: NoteEntity.calendarLinkModule,
          linkedId: 'evt-1',
        );
        final noteArchived = NoteEntity(
          id: 'n-3',
          title: 'Archived Follow-up',
          content: 'Old draft',
          linkedModule: NoteEntity.calendarLinkModule,
          linkedId: 'evt-2',
          isArchived: true,
        );
        final noteTrashed = NoteEntity(
          id: 'n-4',
          title: 'Trashed Note',
          content: 'Ignore me',
          linkedModule: NoteEntity.calendarLinkModule,
          linkedId: 'evt-1',
          isTrashed: true,
        );
        final noteTask = NoteEntity(
          id: 'n-5',
          title: 'Task Note',
          content: 'Different module',
          linkedModule: NoteEntity.taskLinkModule,
          linkedId: 'task-1',
        );
        final noteUnlinked = NoteEntity(
          id: 'n-6',
          title: 'Standalone Note',
          content: 'Not linked to calendar',
        );
        final noteDay2 = NoteEntity(
          id: 'n-7',
          title: 'Checklist',
          content: 'Camera + tape',
          linkedModule: NoteEntity.calendarLinkModule,
          linkedId: 'evt-3',
        );

        final notesA = <NoteEntity>[
          noteActive,
          noteActive, // duplicate reference must not double-count
          noteEmptyContent,
          noteArchived,
          noteTrashed,
          noteTask,
          noteUnlinked,
          noteDay2,
        ];
        final notesB = notesA.reversed.toList();

        final indexA = CalendarNotesHelper.buildEventNoteIndex(notesA);
        final indexB = CalendarNotesHelper.buildEventNoteIndex(notesB);

        expect(indexA.countsByEventId, equals(indexB.countsByEventId));
        expect(indexA.noteIdsByEventId, equals(indexB.noteIdsByEventId));
        expect(indexA.countForEvent('evt-1'), 2);
        expect(indexA.countForEvent(' evt-2 '), 1);
        expect(indexA.countForEvent('evt-3'), 1);
        expect(indexA.countForEvent('missing'), 0);
        expect(indexA.totalIndexedNotes, 4);

        final activeOnlyIndex = CalendarNotesHelper.buildEventNoteIndex(
          notesA,
          includeArchived: false,
        );
        expect(activeOnlyIndex.countForEvent('evt-2'), 0);
        expect(activeOnlyIndex.totalIndexedNotes, 3);

        final range = DateRange(
          start: CalendarDate(year: 2026, month: 5, day: 1),
          end: CalendarDate(year: 2026, month: 5, day: 31),
        );
        final dateIndex = CalendarNotesHelper.buildDateNoteIndex(
          eventNoteIndex: indexA,
          events: events,
          range: range,
        );
        expect(dateIndex.countForDate(day1), 3); // n-1, n-2, n-3
        expect(dateIndex.countForDate(day2), 1); // n-7
        expect(
          dateIndex.countForDate(CalendarDate(year: 2026, month: 5, day: 15)),
          0,
        );
        // Same note set across duplicate event ID lookup does not double-count.
        expect(indexA.countUniqueNotesForEvents(['evt-1', 'evt-1']), 2);
      },
    );

    test(
      '2. JDN-based date index resolves Ethiopian, Gregorian, and Pagume 5/6 '
      'equivalently and spans multi-day/recurring events without double-counting',
      () {
        // 2018 E.C. Pagume 5 (non-leap) and 2019 E.C. Pagume 6 (leap)
        final pagume5Eth = CalendarDate.fromEthiopian(2018, 13, 5);
        final pagume5Greg = CalendarDate(
            year: pagume5Eth.year,
            month: pagume5Eth.month,
            day: pagume5Eth.day);
        final pagume6Eth = CalendarDate.fromEthiopian(2019, 13, 6);
        final pagume6Greg = CalendarDate(
            year: pagume6Eth.year,
            month: pagume6Eth.month,
            day: pagume6Eth.day);

        expect(pagume5Eth.jdn, equals(pagume5Greg.jdn));
        expect(pagume6Eth.jdn, equals(pagume6Greg.jdn));

        final events = <CalendarEventEntity>[
          _event(
            id: 'evt-p5',
            title: 'Pagume 5 Retreat',
            dateIso: pagume5Greg.toIsoString(),
          ),
          _event(
            id: 'evt-p6',
            title: 'Leap Pagume 6 Dinner',
            dateIso: pagume6Greg.toIsoString(),
          ),
          _event(
            id: 'evt-span',
            title: 'Multi-day Workshop',
            dateIso: CalendarDate.fromEthiopian(2018, 13, 1).toIsoString(),
            endDateIso: CalendarDate.fromEthiopian(2018, 13, 3).toIsoString(),
          ),
        ];
        final notes = <NoteEntity>[
          NoteEntity(
            id: 'n-p5',
            title: 'Retreat Prep',
            content: 'Slides',
            linkedModule: NoteEntity.calendarLinkModule,
            linkedId: 'evt-p5',
          ),
          NoteEntity(
            id: 'n-p6',
            title: 'Menu',
            content: 'Injera + doro',
            linkedModule: NoteEntity.calendarLinkModule,
            linkedId: 'evt-p6',
          ),
          NoteEntity(
            id: 'n-span',
            title: 'Workshop Notes',
            content: 'Agenda',
            linkedModule: NoteEntity.calendarLinkModule,
            linkedId: 'evt-span',
          ),
        ];
        final eventIndex = CalendarNotesHelper.buildEventNoteIndex(notes);

        final pagume2018Range = DateRange(
          start: CalendarDate.fromEthiopian(2018, 13, 1),
          end: CalendarDate.fromEthiopian(2018, 13, 5),
        );
        final dateIndex2018 = CalendarNotesHelper.buildDateNoteIndex(
          eventNoteIndex: eventIndex,
          events: events,
          range: pagume2018Range,
        );
        expect(dateIndex2018.countForDate(pagume5Eth), 1);
        expect(dateIndex2018.countForDate(pagume5Greg), 1);
        expect(dateIndex2018.countForJdn(pagume5Eth.jdn), 1);
        for (var d = 1; d <= 3; d++) {
          expect(
            dateIndex2018.countForDate(CalendarDate.fromEthiopian(2018, 13, d)),
            1,
          );
        }

        final pagume2019Range = DateRange(
          start: CalendarDate.fromEthiopian(2019, 13, 1),
          end: CalendarDate.fromEthiopian(2019, 13, 6),
        );
        final dateIndex2019 = CalendarNotesHelper.buildDateNoteIndex(
          eventNoteIndex: eventIndex,
          events: events,
          range: pagume2019Range,
        );
        expect(dateIndex2019.countForDate(pagume6Eth), 1);
        expect(dateIndex2019.countForDate(pagume6Greg), 1);
      },
    );

    test(
      '3. buildMonthActivityMap indexes notes at most once per month build '
      'and zero times when dateNoteIndex is pre-supplied',
      () {
        final anchor = CalendarDate(year: 2026, month: 5, day: 10);
        final grid = CalendarViewHelpers.buildCalendarMonthGrid(
          anchor,
          CalendarSystem.gregorian,
        );
        final events = <CalendarEventEntity>[
          _event(
            id: 'evt-perf',
            title: 'Sprint Planning',
            dateIso: anchor.toIsoString(),
          ),
        ];
        final countingNotes = _CountingIterable<NoteEntity>(<NoteEntity>[
          NoteEntity(
            id: 'n-perf-1',
            title: 'Notes',
            content: 'Items',
            linkedModule: NoteEntity.calendarLinkModule,
            linkedId: 'evt-perf',
          ),
        ]);

        final map1 = CalendarMonthActivityHelper.buildMonthActivityMap(
          monthCells: grid.cells,
          events: events,
          monthOccurrences: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
          notes: countingNotes,
        );
        expect(countingNotes.iteratorCalls, 1);
        expect(map1[anchor.toIsoString()]!.linkedNoteCount, 1);

        final prebuiltEventIndex =
            CalendarNotesHelper.buildEventNoteIndex(countingNotes);
        countingNotes.iteratorCalls = 0;
        final prebuiltDateIndex = CalendarNotesHelper.buildDateNoteIndex(
          eventNoteIndex: prebuiltEventIndex,
          events: events,
          range: DateRange(
            start: grid.cells.first.date,
            end: grid.cells.last.date,
          ),
        );
        final map2 = CalendarMonthActivityHelper.buildMonthActivityMap(
          monthCells: grid.cells,
          events: events,
          monthOccurrences: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
          notes: countingNotes,
          dateNoteIndex: prebuiltDateIndex,
        );
        expect(countingNotes.iteratorCalls, 0);
        expect(map2[anchor.toIsoString()]!.linkedNoteCount, 1);
      },
    );

    test(
      '4. CalendarDayActivity keeps schedule intensity independent of note '
      'counts while describing notes accurately for accessibility',
      () {
        final date = CalendarDate(year: 2026, month: 5, day: 11);
        final empty = CalendarMonthActivityHelper.buildDayActivity(
          date: date,
          events: const <CalendarEventEntity>[],
          monthOccurrences: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
        );
        expect(empty.level, CalendarDayActivityLevel.none);
        expect(empty.hasLinkedNotes, isFalse);
        expect(
            empty.describeAccessibleActivity(), 'No scheduled events or tasks');

        final noteOnly = CalendarMonthActivityHelper.buildDayActivity(
          date: date,
          events: const <CalendarEventEntity>[],
          monthOccurrences: const <TaskCalendarOccurrence>[],
          categoryFilter: 'all',
          linkedNoteCount: 2,
        );
        expect(noteOnly.level, CalendarDayActivityLevel.none);
        expect(noteOnly.hasLinkedNotes, isTrue);
        expect(
          noteOnly.describeAccessibleActivity(),
          '2 notes, no activity',
        );

        final combined = CalendarMonthActivityHelper.buildDayActivity(
          date: date,
          events: <CalendarEventEntity>[
            _event(id: 'e1', title: 'Meeting', dateIso: date.toIsoString()),
          ],
          monthOccurrences: <TaskCalendarOccurrence>[
            TaskCalendarOccurrence(
              id: 't1',
              sourceTaskId: 't1',
              task: TaskEntity(
                id: 't1',
                title: 'Send Recap',
                scheduledDate: date,
              ),
              occurrenceDate: date,
              kind: TaskCalendarOccurrenceKind.scheduled,
              isProjectedOccurrence: false,
              priority: 'medium',
              completed: false,
              isCompletionBasedRecurrence: false,
            ),
          ],
          categoryFilter: 'all',
          linkedNoteCount: 1,
        );
        expect(combined.level, CalendarDayActivityLevel.moderate);
        expect(
          combined.describeAccessibleActivity(),
          '1 event, 1 task, 1 note, moderate activity',
        );
      },
    );
  });

  group('Stage 3.3 — Inset rows, unified rhythm strip & live updates', () {
    testWidgets(
      '5. Unified rhythm strip and note indicators render across Compact, '
      'Stacked, and List density modes without per-cell repo queries and '
      'refresh cleanly across note create, edit, link, unlink, and delete',
      (WidgetTester tester) async {
        final day = CalendarDate(year: 2026, month: 5, day: 12);
        final taskOnlyDay = CalendarDate(year: 2026, month: 5, day: 13);
        final calRepo = _CountingCalendarRepository(<CalendarEventEntity>[
          _event(
            id: 'evt-live',
            title: 'Client Sync',
            dateIso: day.toIsoString(),
            startTime: '10:00',
          ),
        ]);
        final calCtrl = CalendarController(
          repository: calRepo,
          initialState: CalendarModuleState(
            selectedCalendarDate: day,
            primaryCalendarSystem: CalendarSystem.gregorian,
            viewMode: 'month',
            monthDensityMode: CalendarMonthDensityMode.compact,
          ),
        );
        final tasksCtrl = TasksController(
          repository: _MinimalTasksRepository(<TaskEntity>[
            TaskEntity(
              id: 'task-only',
              title: 'Pay Electricity',
              scheduledDate: taskOnlyDay,
            ),
          ]),
        );
        final notesRepo = _Stage33NotesRepository();
        final notesCtrl = NotesController(repository: notesRepo);
        final rhythmCtrl = DailyRhythmController(
          repository: _InMemoryDailyRhythmRepository(<DailyRhythmDayEntity>[
            DailyRhythmDayEntity(
              dateIso: day.toIsoString(),
              bibleStudyDone: true,
              prayerDone: true,
              taskReviewConfirmed: true,
              financeCloseStatus:
                  DailyRhythmFinanceCloseStatuses.closedNoTransactions,
              updatedAt: '2026-05-12T08:00:00.000Z',
            ),
          ]),
        );

        await Future.wait([
          calCtrl.loadAll(),
          tasksCtrl.loadAll(),
          notesCtrl.loadNotes(),
          rhythmCtrl.loadAll(today: day),
        ]);
        final initialGetEventsCalls = calRepo.getEventsCallCount;

        addTearDown(calCtrl.dispose);
        addTearDown(tasksCtrl.dispose);
        addTearDown(notesCtrl.dispose);
        addTearDown(rhythmCtrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(
              calendarController: calCtrl,
              tasksController: tasksCtrl,
              dailyRhythmController: rhythmCtrl,
              notesController: notesCtrl,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Unified rhythm strip present in Compact mode with legends preserved.
        expect(find.byKey(CalendarMonthRhythmStrip.stripKey), findsOneWidget);
        expect(find.byType(CalendarActivityIntensityLegend), findsOneWidget);
        expect(find.byType(DailyRhythmCalendarLegend), findsOneWidget);
        expect(find.byType(CalendarCellIndicators), findsWidgets);
        expect(
          find.byKey(const ValueKey<String>('calendar_cell_note_indicator')),
          findsNothing,
        );

        // Create a linked note -> Compact indicator appears.
        final created = await notesCtrl.createNote(
          title: 'Sync Agenda',
          content: 'Item 1',
          linkedModule: NoteEntity.calendarLinkModule,
          linkedId: 'evt-live',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('calendar_cell_note_indicator')),
          findsOneWidget,
        );

        // Edit linked note -> count remains 1 (no duplicate).
        await notesCtrl.updateNote(
          id: created.id,
          title: 'Sync Agenda Updated',
          content: 'Item 1 & 2',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('calendar_cell_note_indicator')),
          findsOneWidget,
        );

        // Switch to Stacked mode -> strip + note cue visible.
        calCtrl.setMonthDensityMode(CalendarMonthDensityMode.stacked);
        await tester.pumpAndSettle();
        expect(find.byKey(CalendarMonthRhythmStrip.stripKey), findsOneWidget);
        final stackedCell = find.byKey(
          ValueKey<String>('calendar_stacked_cell_${day.toIsoString()}'),
        );
        expect(
          find.descendant(
            of: stackedCell,
            matching: find.byIcon(Icons.note_alt_outlined),
          ),
          findsOneWidget,
        );

        // Switch to List mode -> inset rows, strip (no redundant intensity ramp),
        // and "1 note" metadata cue visible.
        calCtrl.setMonthDensityMode(CalendarMonthDensityMode.list);
        await tester.pumpAndSettle();
        expect(find.byKey(CalendarMonthRhythmStrip.stripKey), findsOneWidget);
        expect(find.byType(CalendarActivityIntensityLegend), findsNothing);
        expect(find.byType(DailyRhythmCalendarLegend), findsOneWidget);
        expect(find.text('1 note'), findsWidgets);

        // Unlink note -> indicator clears across Month view.
        await notesCtrl.unlinkNote(created.id);
        await tester.pumpAndSettle();
        expect(find.text('1 note'), findsNothing);

        // Re-link then delete (trash) -> indicator appears then clears.
        await notesCtrl.linkNoteToEntity(
          created.id,
          module: NoteEntity.calendarLinkModule,
          entityId: 'evt-live',
        );
        await tester.pumpAndSettle();
        expect(find.text('1 note'), findsWidgets);

        await notesCtrl.deleteNote(created.id);
        await tester.pumpAndSettle();
        expect(find.text('1 note'), findsNothing);

        // Confirm no per-cell repository getEvents calls occurred during rebuilds.
        expect(calRepo.getEventsCallCount, equals(initialGetEventsCalls));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '6. Compact (>=48dp at 390dp), Stacked, and List inset rows stay '
      'overflow-free on narrow 320dp dark theme at 1.6x text scale',
      (WidgetTester tester) async {
        final day = CalendarDate(year: 2026, month: 5, day: 14);
        final calCtrl = CalendarController(
          repository: _CountingCalendarRepository(<CalendarEventEntity>[
            _event(
              id: 'evt-dark',
              title: 'Quarterly Review',
              dateIso: day.toIsoString(),
              startTime: '14:00',
            ),
          ]),
          initialState: CalendarModuleState(
            selectedCalendarDate: day,
            primaryCalendarSystem: CalendarSystem.gregorian,
            viewMode: 'month',
            monthDensityMode: CalendarMonthDensityMode.compact,
          ),
        );
        final notesCtrl =
            NotesController(repository: _Stage33NotesRepository());
        await calCtrl.loadAll();
        await notesCtrl.loadNotes();
        await notesCtrl.createNote(
          title: 'Review Notes',
          content: 'Highlights',
          linkedModule: NoteEntity.calendarLinkModule,
          linkedId: 'evt-dark',
        );
        addTearDown(calCtrl.dispose);
        addTearDown(notesCtrl.dispose);

        // Check >=48dp Compact cell width at 390dp light theme.
        await tester.binding.setSurfaceSize(const Size(390, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: CalendarView(
              calendarController: calCtrl,
              notesController: notesCtrl,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final compactDay = find.descendant(
          of: find.byType(CalendarMonthGridCard),
          matching: find.ancestor(
            of: find.text('14'),
            matching: find.byType(InkWell),
          ),
        );
        final compactRect = tester.getRect(compactDay.first);
        expect(compactRect.width, greaterThanOrEqualTo(48.0));
        expect(compactRect.height, greaterThanOrEqualTo(48.0));

        // Now verify 320dp dark theme at 1.6x text scaling across all 3 modes.
        await tester.binding.setSurfaceSize(const Size(320, 760));
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.dark,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 760),
                textScaler: TextScaler.linear(1.6),
              ),
              child: CalendarView(
                calendarController: calCtrl,
                notesController: notesCtrl,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(CalendarMonthRhythmStrip.stripKey), findsOneWidget);
        expect(tester.takeException(), isNull);

        calCtrl.setMonthDensityMode(CalendarMonthDensityMode.stacked);
        await tester.pumpAndSettle();
        expect(find.byKey(CalendarMonthRhythmStrip.stripKey), findsOneWidget);
        expect(tester.takeException(), isNull);

        calCtrl.setMonthDensityMode(CalendarMonthDensityMode.list);
        await tester.pumpAndSettle();
        expect(find.byKey(CalendarMonthRhythmStrip.stripKey), findsOneWidget);
        final listDayFinder = find.byKey(
          ValueKey<String>('calendar_list_day_${day.toIsoString()}'),
        );
        expect(listDayFinder, findsOneWidget);
        expect(tester.takeException(), isNull);

        // Verify List inset rows use canonical horizontal inset spacing.
        final rowContainer = find.descendant(
          of: find.byType(CalendarMonthListView),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Padding &&
                w.padding ==
                    const EdgeInsets.symmetric(
                      horizontal: SharedDesignTokens.spacingXs,
                      vertical: SharedDesignTokens.spacingXxs,
                    ),
          ),
        );
        expect(rowContainer, findsWidgets);
      },
    );
  });
}
