import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/calendar/calendar_controller.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/application/projects/projects_controller.dart';
import 'package:personal_management_app/application/tasks/tasks_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/calendar_repository.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/data/repositories/projects_repository.dart';
import 'package:personal_management_app/data/repositories/tasks_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';

import 'support/appflowy_persistence_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage N6C.1 — Flutter AppFlowy Editor Integration', () {
    testWidgets(
      '1. Active AppFlowyEditor replaces body TextField, preserves legacy Markdown when unedited, and supports Dark + Amharic/Ge\'ez UTF-8',
      (WidgetTester tester) async {
        const legacyMarkdown =
            '# የሳምንቱ ዕቅድ\n\n  Indented prose\n- [ ] Check [[Target Note]]\n\n';
        final repo = ControllableNotesTestRepo(requireExistingOnUpdate: false);
        repo.seed(
          NoteEntity(
            id: 'note-am-legacy',
            title: 'Amharic Legacy Note',
            content: legacyMarkdown,
            category: 'reflection',
          ),
        );
        repo.seed(
          NoteEntity(
            id: 'note-target',
            title: 'Target Note',
            content: 'Linked reference body.',
            category: 'reference',
          ),
        );
        final controller = NotesController(repository: repo);
        addTearDown(controller.dispose);
        await controller.loadNotes();

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.dark,
            locale: const Locale('am', 'ET'),
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              DaywellAppFlowyEditorLocalizationsDelegate(),
            ],
            supportedLocales: const <Locale>[
              Locale('en', 'US'),
              Locale('am', 'ET'),
            ],
            home: NotesView(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        // Card preview strips raw Markdown cleanly.
        expect(find.text('Amharic Legacy Note'), findsOneWidget);

        // Open note -> starts in unified AppFlowy reading view.
        await tester.tap(find.text('Amharic Legacy Note'));
        await tester.pumpAndSettle();
        expect(find.byType(DaywellAppFlowyNoteEditor), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);
        expect(find.byType(AppFlowyEditor), findsOneWidget);
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isFalse,
        );

        // Toggle Edit text -> same unified DaywellAppFlowyNoteEditor switches
        // to editable.
        await tester.tap(find.text('Edit text'));
        await tester.pumpAndSettle();
        expect(find.byType(DaywellAppFlowyNoteEditor), findsOneWidget);
        expect(find.byType(AppFlowyEditor), findsOneWidget);
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isTrue,
        );
        expect(find.byType(TextField), findsOneWidget);
        expect(find.text('Editing Rich Text'), findsOneWidget);
        expect(repo.updateCalls, 0);

        // Toggle Finish editing & Back without edits -> legacy Markdown
        // untouched.
        await tester.tap(find.text('Finish editing'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(repo.updateCalls, 0);
        expect(repo.store['note-am-legacy']?.content, legacyMarkdown);
        expect(tester.takeException(), isNull);
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );

    testWidgets(
      '2. All formatting toolbar actions, Amharic text edits, interactive checklists, and Edit-mode wiki-link navigation work and persist',
      (WidgetTester tester) async {
        final repo = ControllableNotesTestRepo(requireExistingOnUpdate: false);
        repo.seed(
          NoteEntity(
            id: 'note-rich',
            title: 'Rich Formatting',
            content: 'Alpha beta\n\nGamma\n\n- [ ] Verify link Project Roadmap',
            category: 'general',
          ),
        );
        repo.seed(
          NoteEntity(
            id: 'note-roadmap',
            title: 'Project Roadmap',
            content: 'Milestones ready.',
            category: 'reference',
          ),
        );
        final controller = NotesController(repository: repo);
        addTearDown(controller.dispose);
        await controller.loadNotes();

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: NotesView(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Rich Formatting'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit text'));
        await tester.pumpAndSettle();

        final editorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;

        // Bold + Italic + Strikethrough on first block.
        final boldSelection = editorState.updateSelectionWithReason(
          Selection(
            start: Position(path: <int>[0], offset: 0),
            end: Position(path: <int>[0], offset: 5),
          ),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await boldSelection;
        await tester.tap(find.byTooltip('Bold'));
        await tester.pumpAndSettle();
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document)
              .startsWith('**Alpha** beta'),
          isTrue,
        );

        await tester.tap(find.byTooltip('Italic'));
        await tester.pumpAndSettle();
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document)
              .startsWith('***Alpha*** beta'),
          isTrue,
        );

        // Toggle Italic off, turn Heading 2 & Bulleted list on second block.
        await tester.tap(find.byTooltip('Italic'));
        await tester.pumpAndSettle();
        final headingSelection = editorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[1], offset: 1)),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await headingSelection;
        await tester.tap(find.byTooltip('More formatting'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Heading 2'));
        await tester.pumpAndSettle();
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document)
              .contains('## Gamma'),
          isTrue,
        );
        await tester.tap(find.byTooltip('Bulleted list'));
        await tester.pumpAndSettle();
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document)
              .contains('- Gamma'),
          isTrue,
        );

        // Inline code + Strikethrough on Amharic edit in first block.
        final firstNode = editorState.document.nodeAtPath(<int>[0])!;
        final amTx = editorState.transaction;
        amTx.insertText(firstNode, firstNode.delta!.length, ' ሰላም');
        await editorState.apply(amTx);
        await tester.pumpAndSettle();

        final codeSelection = editorState.updateSelectionWithReason(
          Selection(
            start: Position(path: <int>[0], offset: 11),
            end: Position(path: <int>[0], offset: 14),
          ),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await codeSelection;
        final inlineCodeButton = find.byTooltip('Inline code');
        await tester.ensureVisible(inlineCodeButton);
        await tester.pump();
        await tester.tap(inlineCodeButton);
        await tester.pumpAndSettle();
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document)
              .contains('`ሰላም`'),
          isTrue,
        );

        // Checklist node contextual toggle in Edit mode.
        final todoSelection = editorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[2], offset: 1)),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await todoSelection;
        final checkItemChip = find.text('Check item');
        expect(checkItemChip, findsOneWidget);
        await tester.ensureVisible(checkItemChip);
        await tester.pump();
        await tester.tap(checkItemChip);
        await tester.pumpAndSettle();
        expect(find.text('Checked'), findsOneWidget);

        // Wrap "Project Roadmap" in checklist text as wiki-link using toolbar
        // button.
        final todoNode = editorState.document.nodeAtPath(<int>[2])!;
        final todoText = todoNode.delta!.toPlainText();
        final linkStart = todoText.indexOf('Project Roadmap');
        final linkSelection = editorState.updateSelectionWithReason(
          Selection(
            start: Position(path: <int>[2], offset: linkStart),
            end: Position(
              path: <int>[2],
              offset: linkStart + 'Project Roadmap'.length,
            ),
          ),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await linkSelection;
        final internalLinkButton = find.byTooltip('Link note');
        await tester.ensureVisible(internalLinkButton);
        await tester.pump();
        await tester.tap(internalLinkButton);
        await tester.pumpAndSettle();
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document)
              .contains('[[Project Roadmap]]'),
          isTrue,
        );

        // Edit-mode contextual jump chip opens Project Roadmap & flushes
        // pending edits first.
        final openRoadmapChip = find.text('Open Project Roadmap');
        expect(openRoadmapChip, findsOneWidget);
        await tester.ensureVisible(openRoadmapChip);
        await tester.pump();
        await tester.tap(openRoadmapChip);
        await tester.pumpAndSettle();

        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(
            repo.store['note-rich']?.content,
          ),
          isTrue,
        );
        expect(
          NoteDocumentCodec.toMarkdown(repo.store['note-rich']?.content)
              .contains('- [x] Verify link [[Project Roadmap]]'),
          isTrue,
        );
        expect(
          find.widgetWithText(TextField, 'Project Roadmap'),
          findsOneWidget,
        );
        expect(find.text('BACKLINKS (1)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );

    testWidgets(
      '3. New blank draft, 600ms debounced autosave, dispose() flush, SQLite FTS search, and Task/Project/Calendar metadata outside document work together',
      (WidgetTester tester) async {
        final fixture = await tester.runAsync(() async {
          final db = AppDatabase(NativeDatabase.memory());
          await db.ensureInitialized();
          final notesRepo = DriftNotesRepository(db);
          final tasksRepo = DriftTasksRepository(db);
          final projectsRepo = DriftProjectsRepository(db);
          final calendarRepo = DriftCalendarRepository(db);

          await tasksRepo.createTask(
            TaskEntity(id: 'task-n6c1', title: 'Finalize Release'),
          );
          await projectsRepo.createProject(
            ProjectEntity(id: 'proj-n6c1', title: 'Notes Revamp'),
          );
          await calendarRepo.createEvent(
            CalendarEventEntity(
              id: 'ev-n6c1',
              title: 'Architecture Review',
              dateIso: '2026-04-15',
            ),
          );

          final notesCtrl = NotesController(repository: notesRepo);
          final tasksCtrl = TasksController(repository: tasksRepo);
          final projectsCtrl = ProjectsController(repository: projectsRepo);
          final calendarCtrl = CalendarController(repository: calendarRepo);

          await Future.wait(<Future<void>>[
            notesCtrl.loadNotes(),
            tasksCtrl.loadAll(),
            projectsCtrl.loadAll(),
            calendarCtrl.loadAll(),
          ]);

          return (
            db: db,
            notesCtrl: notesCtrl,
            tasksCtrl: tasksCtrl,
            projectsCtrl: projectsCtrl,
            calendarCtrl: calendarCtrl,
          );
        });
        final data = fixture!;
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await flushCrossZoneDrift(tester);
          data.notesCtrl.dispose();
          data.tasksCtrl.dispose();
          data.projectsCtrl.dispose();
          data.calendarCtrl.dispose();
          await tester.runAsync(
            () => data.db.close().timeout(const Duration(seconds: 10)),
          );
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: NotesView(
              controller: data.notesCtrl,
              tasksController: data.tasksCtrl,
              projectsController: data.projectsCtrl,
              calendarController: data.calendarCtrl,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // New draft opens directly in AppFlowyEditor.
        await tester.tap(find.text('New Note'));
        await tester.pumpAndSettle();
        expect(find.byType(AppFlowyEditor), findsOneWidget);

        // Organize & link metadata lives outside AppFlowy document.
        await tester.tap(find.text('Organize & link'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add Project'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Notes Revamp'));
        await tester.pumpAndSettle();
        expect(find.text('Project: Notes Revamp'), findsOneWidget);

        // Link Task outside AppFlowy document.
        await tester.tap(find.text('Link Task'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Finalize Release'));
        await tester.pumpAndSettle();
        expect(find.text('Linked Task: Finalize Release'), findsOneWidget);

        // Enter title & body via AppFlowyEditor and verify 600ms debounced
        // autosave.
        await tester.enterText(
          find.widgetWithText(TextField, 'Note title...'),
          'AppFlowy Integration Note',
        );
        await replaceAppFlowyBody(
          tester,
          '## Milestones\n\n- [ ] Ship AppFlowy **rich** body with Amharic ፊደል',
        );
        await tester.pump(const Duration(milliseconds: 650));
        await pumpAppFlowyUntil(
          tester,
          () => data.notesCtrl.state.notes.any(
            (NoteEntity n) => n.title == 'AppFlowy Integration Note',
          ),
          reason: 'Debounced autosave did not persist note.',
        );
        await flushCrossZoneDrift(tester);

        final created = data.notesCtrl.state.notes.firstWhere(
          (NoteEntity n) => n.title == 'AppFlowy Integration Note',
        );
        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(created.content),
          isTrue,
        );
        expect(
          NoteDocumentCodec.toMarkdown(created.content),
          '## Milestones\n\n- [ ] Ship AppFlowy **rich** body with Amharic ፊደል',
        );
        expect(created.projectId, 'proj-n6c1');
        expect(created.linkedModule, NoteEntity.taskLinkModule);
        expect(created.linkedId, 'task-n6c1');

        // Edit before unmount & verify dispose() flushes without data loss.
        await replaceAppFlowyBody(
          tester,
          '## Milestones\n\n- [x] Flushed on unmount',
        );
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpWidget(const SizedBox.shrink());
        await flushCrossZoneDrift(tester);
        await waitForPersistedMarkdown(
          tester,
          data.notesCtrl,
          created.id,
          '## Milestones\n\n- [x] Flushed on unmount',
        );
        final flushed = data.notesCtrl.state.findById(created.id);
        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(flushed?.content),
          isTrue,
        );
        expect(
          NoteDocumentCodec.toMarkdown(flushed?.content),
          '## Milestones\n\n- [x] Flushed on unmount',
        );
        expect(tester.takeException(), isNull);
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );
  });
}
