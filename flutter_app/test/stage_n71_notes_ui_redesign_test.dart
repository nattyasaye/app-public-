import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/application/tasks/tasks_controller.dart';
import 'package:personal_management_app/core/date/shared_date.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/notes/note_contracts.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';
import 'package:personal_management_app/domain/tasks/task_contracts.dart';
import 'package:personal_management_app/domain/tasks/task_models.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_notes_formatting_toolbar.dart';

class _N71InMemoryNotesRepository implements INotesRepository {
  final Map<String, NoteEntity> store = <String, NoteEntity>{};

  void seed(NoteEntity note) {
    store[note.id] = note;
  }

  @override
  Future<NoteEntity> createNote(NoteEntity note) async {
    store[note.id] = note;
    return note;
  }

  @override
  Future<void> deleteNote(String id) async {
    store.remove(id);
  }

  @override
  Future<NoteEntity?> getNoteById(String id) async => store[id];

  @override
  Future<List<NoteEntity>> getNotes({
    String? category,
    String? projectId,
    String? goalId,
    String? linkedModule,
    String? linkedId,
    bool includeArchived = false,
    bool includeTrashed = false,
  }) async {
    return store.values.where((NoteEntity n) {
      if (!includeArchived && n.isArchived) return false;
      if (!includeTrashed && n.isTrashed) return false;
      if (category != null &&
          category != 'all' &&
          n.category != NoteEntity.normalizeCategory(category)) {
        return false;
      }
      if (projectId != null && n.projectId != projectId) return false;
      if (linkedModule != null && n.linkedModule != linkedModule) return false;
      if (linkedId != null && n.linkedId != linkedId) return false;
      return true;
    }).toList();
  }

  @override
  Future<List<NoteEntity>> getNotesByLink({
    required String linkedModule,
    required String linkedId,
    bool includeArchived = true,
    bool includeTrashed = false,
  }) async {
    return store.values
        .where(
          (NoteEntity n) =>
              n.linkedModule == linkedModule &&
              n.linkedId == linkedId &&
              (includeArchived || !n.isArchived) &&
              (includeTrashed || !n.isTrashed),
        )
        .toList();
  }

  @override
  Future<int> clearLinksForTarget({
    required String linkedModule,
    required String linkedId,
  }) async =>
      0;

  @override
  Future<List<NoteEntity>> searchNotes(String query) async {
    return store.values
        .where((NoteEntity n) => !n.isTrashed && n.matchesQuery(query))
        .toList();
  }

  @override
  Future<NoteEntity> updateNote(NoteEntity note) async {
    store[note.id] = note;
    return note;
  }
}

class _N71InMemoryTasksRepository implements ITasksRepository {
  final List<TaskEntity> store = <TaskEntity>[];

  @override
  Future<TaskEntity> createTask(TaskEntity task) async {
    store.add(task);
    return task;
  }

  @override
  Future<void> deleteTask(String id) async {
    store.removeWhere((TaskEntity t) => t.id == id);
  }

  @override
  Future<List<TaskEntity>> getTasks({
    String? status,
    String? priority,
    String? projectId,
    bool? isOverdue,
  }) async =>
      List<TaskEntity>.from(store);

  @override
  Future<TaskEntity?> getTaskById(String id) async {
    for (final t in store) {
      if (t.id == id) return t;
    }
    return null;
  }

  @override
  Future<TaskEntity> updateTask(TaskEntity task) async => task;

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

void main() {
  group('Stage N7.1 — Flutter Notes UI Redesign', () {
    testWidgets(
      'mobile list, display title hierarchy, empty paper canvas, and dark theme render without overflow',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final notesRepo = _N71InMemoryNotesRepository()
          ..seed(
            NoteEntity(
              id: 'n-editorial',
              title: 'Weekly Editorial Notes & Architecture Check',
              content:
                  '# Heading\n\nCalm paragraph for **reading** comfort.\n\n- [ ] Review spacing',
              category: 'reference',
              tags: const <String>['design', 'notes', 'extra'],
              isPinned: true,
              linkedModule: NoteEntity.taskLinkModule,
              linkedId: 'task-n71',
            ),
          )
          ..seed(
            NoteEntity(
              id: 'n-blank',
              title: 'Quiet Blank Canvas',
              content: '',
              category: 'general',
            ),
          );
        final tasksRepo = _N71InMemoryTasksRepository();
        tasksRepo.store.add(
          TaskEntity(
            id: 'task-n71',
            title: 'Verify reading layout',
            priority: 'medium',
            status: 'todo',
          ),
        );

        final notesController = NotesController(repository: notesRepo);
        final tasksController = TasksController(repository: tasksRepo);
        addTearDown(notesController.dispose);
        addTearDown(tasksController.dispose);
        await notesController.loadNotes();
        await tasksController.loadAll();

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            darkTheme: DaywellTheme.dark,
            themeMode: ThemeMode.dark,
            home: NotesView(
              controller: notesController,
              tasksController: tasksController,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Weekly Editorial Notes & Architecture Check'),
          findsOneWidget,
        );
        expect(find.text('Task: Verify reading layout'), findsOneWidget);
        expect(find.text('#design'), findsOneWidget);
        expect(find.text('+1'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Open empty note and confirm blank canvas opens ready for writing
        await tester.tap(find.text('Quiet Blank Canvas'));
        await tester.pumpAndSettle();

        expect(find.byType(DaywellAppFlowyNoteEditor), findsOneWidget);
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isTrue,
        );
        expect(find.byType(DaywellNotesFormattingToolbar), findsOneWidget);

        final titleField = tester.widget<TextField>(find.byType(TextField));
        expect(
          titleField.style?.fontSize,
          SharedDesignTokens.typeDisplay.fontSize,
        );
        expect(tester.takeException(), isNull);

        // Exiting edit mode on blank note displays the empty reading guidance,
        // and tapping it re-enters edit mode cleanly.
        await tester.tap(find.text('Finish editing'));
        await tester.pumpAndSettle();
        expect(
          find.text('Nothing written yet. Tap Edit text to start writing.'),
          findsOneWidget,
        );
        await tester.tap(
          find.text('Nothing written yet. Tap Edit text to start writing.'),
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isTrue,
        );
        expect(find.byType(DaywellNotesFormattingToolbar), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'compact 320px screen with 1.5x text scale and expandable More formatting drawer preserve zero overflow and focus',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final notesRepo = _N71InMemoryNotesRepository()
          ..seed(
            NoteEntity(
              id: 'n-primary',
              title: 'Toolbar Ergonomics Note',
              content: 'Select target word for formatting.\n\nSecond block.',
              category: 'general',
            ),
          )
          ..seed(
            NoteEntity(
              id: 'n-target',
              title: 'Daily Focus',
              content: 'Target content.',
              category: 'general',
            ),
          );

        final notesController = NotesController(repository: notesRepo);
        addTearDown(notesController.dispose);
        await notesController.loadNotes();

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 720),
                textScaler: TextScaler.linear(1.5),
              ),
              child: NotesView(controller: notesController),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Toolbar Ergonomics Note'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit text'));
        await tester.pumpAndSettle();

        // Consolidated toolbar omits legacy duplicate link buttons
        expect(find.byTooltip('Internal note link'), findsNothing);
        expect(find.byTooltip('Link existing note'), findsNothing);
        expect(find.byTooltip('Link note'), findsOneWidget);
        expect(find.byTooltip('More formatting'), findsOneWidget);
        expect(find.byTooltip('Heading 1'), findsNothing);

        final editorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;
        final selection = Selection(
          start: Position(path: <int>[0], offset: 7),
          end: Position(path: <int>[0], offset: 13),
        );
        unawaited(
          editorState.updateSelectionWithReason(
            selection,
            reason: SelectionUpdateReason.uiEvent,
          ),
        );
        await tester.pump();

        // Expanding drawer and tapping secondary format actions does not steal selection
        final moreFormattingButton = find.byTooltip('More formatting');
        await tester.ensureVisible(moreFormattingButton);
        await tester.pumpAndSettle();
        await tester.tap(moreFormattingButton);
        await tester.pumpAndSettle();
        expect(find.byTooltip('Heading 1'), findsOneWidget);
        expect(find.byTooltip('Strikethrough'), findsOneWidget);
        expect(find.byTooltip('Insert table'), findsOneWidget);
        expect(editorState.selection, selection);

        await tester.tap(find.byTooltip('Strikethrough'));
        await tester.pump();
        expect(editorState.selection, selection);
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document),
          contains('~~target~~'),
        );

        // Smart Link note button wraps non-collapsed selection in [[target]]
        final linkNoteButton = find.byTooltip('Link note');
        await tester.ensureVisible(linkNoteButton);
        await tester.pumpAndSettle();
        await tester.tap(linkNoteButton);
        await tester.pumpAndSettle();
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document),
          contains('[[target]]'),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'wide master-detail layout separates list hierarchy from live editor and opens Link picker on collapsed cursor',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(960, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final notesRepo = _N71InMemoryNotesRepository()
          ..seed(
            NoteEntity(
              id: 'n-wide-1',
              title: 'Wide Workspace Draft',
              content: 'Initial line in workspace.',
              category: 'learning',
            ),
          )
          ..seed(
            NoteEntity(
              id: 'n-wide-2',
              title: 'Reading Companion',
              content: 'Companion content.',
              category: 'reference',
            ),
          );

        final notesController = NotesController(repository: notesRepo);
        addTearDown(notesController.dispose);
        await notesController.loadNotes();

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: NotesView(controller: notesController),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Wide Workspace Draft'));
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.arrow_right_rounded), findsOneWidget);
        expect(find.text('Edit text'), findsOneWidget);

        await tester.tap(find.text('Edit text'));
        await tester.pumpAndSettle();

        final editorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;
        unawaited(
          editorState.updateSelectionWithReason(
            Selection.collapsed(Position(path: <int>[0], offset: 0)),
            reason: SelectionUpdateReason.uiEvent,
          ),
        );
        await tester.pump();

        // Smart Link note opens Link Existing Note picker when selection is collapsed
        final linkNoteButton = find.byTooltip('Link note');
        await tester.ensureVisible(linkNoteButton);
        await tester.pumpAndSettle();
        await tester.tap(linkNoteButton);
        await tester.pumpAndSettle();
        expect(find.text('Link Existing Note'), findsOneWidget);

        await tester.tap(find.text('Reading Companion').last);
        await tester.pumpAndSettle();
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document),
          contains('[[Reading Companion]]'),
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
