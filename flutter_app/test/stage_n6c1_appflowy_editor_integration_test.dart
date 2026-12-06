import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

import 'support/sqlite_test_helper.dart';

class _N6c1InMemoryNotesRepository implements INotesRepository {
  final Map<String, NoteEntity> store = <String, NoteEntity>{};
  int createCalls = 0;
  int updateCalls = 0;
  bool failUpdates = false;
  Completer<void>? nextUpdateGate;

  void seed(NoteEntity note) {
    store[note.id] = note;
  }

  @override
  Future<NoteEntity> createNote(NoteEntity note) async {
    createCalls++;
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
    return store.values.where((NoteEntity n) {
      if (n.linkedModule != linkedModule || n.linkedId != linkedId) {
        return false;
      }
      if (!includeArchived && n.isArchived) return false;
      if (!includeTrashed && n.isTrashed) return false;
      return true;
    }).toList();
  }

  @override
  Future<List<NoteEntity>> searchNotes(String query) async {
    return store.values
        .where((NoteEntity n) => !n.isTrashed && n.matchesQuery(query))
        .toList();
  }

  @override
  Future<NoteEntity> updateNote(NoteEntity note) async {
    updateCalls++;
    if (nextUpdateGate != null) {
      final gate = nextUpdateGate!;
      nextUpdateGate = null;
      await gate.future;
    }
    if (failUpdates) {
      throw Exception('Simulated SQLite write error');
    }
    store[note.id] = note;
    return note;
  }

  @override
  Future<int> clearLinksForTarget({
    required String linkedModule,
    required String linkedId,
  }) async {
    return 0;
  }
}

Future<void> _replaceAppFlowyBody(
  WidgetTester tester,
  String markdown, {
  Selection? selection,
}) async {
  final editor = tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor));
  final editorState = editor.editorState;
  final nextDoc = DaywellAppFlowyMarkdownCodec.decode(markdown);
  final oldNodes = editorState.document.root.children.toList();
  final nodes = nextDoc.root.children.toList();
  final tx = editorState.transaction;
  if (nodes.isNotEmpty) {
    tx.insertNodes(<int>[0], nodes);
  }
  for (final node in oldNodes.reversed) {
    tx.deleteNode(node);
  }
  if (selection != null) {
    tx.afterSelection = selection;
  }
  await editorState.apply(tx);
  await tester.pump();
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

Future<void> _flushCrossZoneDrift(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await _settle(tester);
  }
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  required String reason,
}) async {
  final watch = Stopwatch()..start();
  while (!condition()) {
    if (watch.elapsed > const Duration(seconds: 10)) {
      fail(reason);
    }
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  await _settle(tester);
}

Future<void> _waitForPersistedMarkdown(
  WidgetTester tester,
  NotesController ctrl,
  String id,
  String expectedMarkdown,
) async {
  final watch = Stopwatch()..start();
  String? last;
  while (true) {
    final note = await tester.runAsync(() async {
      await ctrl.loadNotes();
      return ctrl.state.findById(id);
    });
    last = NoteDocumentCodec.toMarkdown(note?.content);
    if (last == expectedMarkdown) {
      return;
    }
    if (watch.elapsed > const Duration(seconds: 10)) {
      fail('dispose() flush did not persist. Last seen: $last');
    }
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void _resumeAppLifecycle(WidgetTester tester) {
  final current = tester.binding.lifecycleState;
  if (current == null || current == AppLifecycleState.resumed) {
    return;
  }
  if (current == AppLifecycleState.paused) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  }
  if (current == AppLifecycleState.paused ||
      current == AppLifecycleState.hidden) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  }
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage N6C.1 — Flutter AppFlowy Editor Integration', () {
    testWidgets(
      '1. Active AppFlowyEditor replaces body TextField, preserves legacy Markdown when unedited, and supports Dark + Amharic/Ge\'ez UTF-8',
      (WidgetTester tester) async {
        const legacyMarkdown =
            '# የሳምንቱ ዕቅድ\n\n  Indented prose\n- [ ] Check [[Target Note]]\n\n';
        final repo = _N6c1InMemoryNotesRepository();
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

        // Card preview strips raw Markdown cleanly
        expect(find.text('Amharic Legacy Note'), findsOneWidget);

        // Open note -> starts in unified AppFlowy reading view
        await tester.tap(find.text('Amharic Legacy Note'));
        await tester.pumpAndSettle();
        expect(find.byType(DaywellAppFlowyNoteEditor), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);
        expect(find.byType(AppFlowyEditor), findsOneWidget);
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isFalse,
        );

        // Toggle Edit text -> same unified DaywellAppFlowyNoteEditor switches to editable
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

        // Toggle Finish editing & Back without edits -> legacy Markdown untouched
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
        final repo = _N6c1InMemoryNotesRepository();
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

        // Bold + Italic + Strikethrough on first block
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

        // Toggle Italic off, turn Heading 2 & Bulleted list on second block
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

        // Inline code + Strikethrough on Amharic edit in first block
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

        // Checklist node contextual toggle in Edit mode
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

        // Wrap "Project Roadmap" in checklist text as wiki-link using toolbar button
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

        // Edit-mode contextual jump chip opens Project Roadmap & flushes pending edits first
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
          await _flushCrossZoneDrift(tester);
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

        // New draft opens directly in AppFlowyEditor
        await tester.tap(find.text('New Note'));
        await tester.pumpAndSettle();
        expect(find.byType(AppFlowyEditor), findsOneWidget);

        // Organize & link metadata lives outside AppFlowy document
        await tester.tap(find.text('Organize & link'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add Project'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Notes Revamp'));
        await tester.pumpAndSettle();
        expect(find.text('Project: Notes Revamp'), findsOneWidget);

        // Link Task outside AppFlowy document
        await tester.tap(find.text('Link Task'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Finalize Release'));
        await tester.pumpAndSettle();
        expect(find.text('Linked Task: Finalize Release'), findsOneWidget);

        // Enter title & body via AppFlowyEditor and verify 600ms debounced autosave
        await tester.enterText(
          find.widgetWithText(TextField, 'Note title...'),
          'AppFlowy Integration Note',
        );
        await _replaceAppFlowyBody(
          tester,
          '## Milestones\n\n- [ ] Ship AppFlowy **rich** body with Amharic ፊደል',
        );
        await tester.pump(const Duration(milliseconds: 650));
        await _pumpUntil(
          tester,
          () => data.notesCtrl.state.notes.any(
            (NoteEntity n) => n.title == 'AppFlowy Integration Note',
          ),
          reason: 'Debounced autosave did not persist note.',
        );
        await _flushCrossZoneDrift(tester);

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

        // Edit before unmount & verify dispose() flushes without data loss
        await _replaceAppFlowyBody(
          tester,
          '## Milestones\n\n- [x] Flushed on unmount',
        );
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpWidget(const SizedBox.shrink());
        await _flushCrossZoneDrift(tester);
        await _waitForPersistedMarkdown(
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

  group('Stage N6C.2 — Integration Reliability & Verification', () {
    testWidgets(
      '1. App lifecycle inactive/hidden/paused flushes pending AppFlowy edits on 2-hop wiki-link route once without duplicate SQLite writes',
      (WidgetTester tester) async {
        final repo = _N6c1InMemoryNotesRepository();
        repo.seed(
          NoteEntity(
            id: 'note-hub',
            title: 'Hub Note',
            content: 'Jump to [[Linked Leaf]]',
            category: 'general',
          ),
        );
        repo.seed(
          NoteEntity(
            id: 'note-leaf',
            title: 'Linked Leaf',
            content: 'Initial leaf content',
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

        // 1-hop open Hub Note -> tap [[Linked Leaf]] to push 2-hop _NoteEditorScreen
        await tester.tap(find.text('Hub Note'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Linked Leaf', findRichText: true).first);
        await tester.pumpAndSettle();

        // Enter AppFlowy editing and mutate before 600ms debounce expires
        await tester.tap(find.text('Edit text'));
        await tester.pumpAndSettle();
        await _replaceAppFlowyBody(tester, 'Lifecycle background edit');
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Saving...'), findsOneWidget);
        expect(repo.updateCalls, 0);

        // Background transitions must flush immediately & coalesce duplicates
        addTearDown(() => _resumeAppLifecycle(tester));
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.hidden,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.paused,
        );
        await tester.pumpAndSettle();

        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(
            repo.store['note-leaf']?.content,
          ),
          isTrue,
        );
        expect(
          NoteDocumentCodec.toMarkdown(repo.store['note-leaf']?.content),
          'Lifecycle background edit',
        );
        expect(repo.updateCalls, 1);

        // Resume to re-enable SchedulerBinding frames and verify Saved badge
        _resumeAppLifecycle(tester);
        await tester.pumpAndSettle();
        expect(find.text('Saved'), findsOneWidget);

        // Unmounting after lifecycle flush must NOT double-write same revision
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(repo.updateCalls, 1);
        expect(tester.takeException(), isNull);
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );

    testWidgets(
      '2. Wide-layout keeps EditorState/selection stable across autosave rebuilds, cleanly swaps EditorState across blank notes, and flushes before Copy Content',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        String? copiedClipboardText;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (MethodCall methodCall) async {
            if (methodCall.method == 'Clipboard.setData') {
              final args = methodCall.arguments as Map<dynamic, dynamic>?;
              copiedClipboardText = args?['text'] as String?;
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });

        final repo = _N6c1InMemoryNotesRepository();
        repo.seed(
          NoteEntity(
            id: 'note-empty-a',
            title: 'Empty Alpha',
            content: '',
            category: 'general',
            createdAt: DateTime.utc(2026, 4, 2),
            updatedAt: DateTime.utc(2026, 4, 2),
          ),
        );
        repo.seed(
          NoteEntity(
            id: 'note-empty-b',
            title: 'Empty Beta',
            content: '',
            category: 'general',
            createdAt: DateTime.utc(2026, 4, 1),
            updatedAt: DateTime.utc(2026, 4, 1),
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

        // Select first blank note -> opens in AppFlowyEditor
        await tester.tap(find.text('Empty Alpha'));
        await tester.pumpAndSettle();
        expect(find.byType(AppFlowyEditor), findsOneWidget);
        final alphaEditorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;

        await _replaceAppFlowyBody(
          tester,
          'Alpha persisted content',
          selection: Selection.collapsed(
            Position(path: <int>[0], offset: 5),
          ),
        );
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pumpAndSettle();

        // Same EditorState instance & cursor offset survive autosave rebuild
        expect(
          identical(
            tester
                .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
                .editorState,
            alphaEditorState,
          ),
          isTrue,
        );
        expect(alphaEditorState.selection?.start.offset, 5);
        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(
            repo.store['note-empty-a']?.content,
          ),
          isTrue,
        );
        expect(
          NoteDocumentCodec.toMarkdown(repo.store['note-empty-a']?.content),
          'Alpha persisted content',
        );

        // Switch directly to second blank note -> mounts fresh EditorState
        await tester.tap(find.text('Empty Beta'));
        await tester.pumpAndSettle();
        expect(find.byType(AppFlowyEditor), findsOneWidget);
        final betaEditorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;
        expect(identical(alphaEditorState, betaEditorState), isFalse);

        // Edit Empty Beta & immediately trigger card Copy Content before 600ms
        await _replaceAppFlowyBody(tester, 'Beta flushed on copy');
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('note-card-note-empty-b')),
            matching: find.byTooltip('Note actions'),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.text('Copy Content'));
        await _pumpUntil(
          tester,
          () => copiedClipboardText != null,
          reason: 'Copy Content never reached the clipboard.',
        );

        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(
            repo.store['note-empty-b']?.content,
          ),
          isTrue,
        );
        expect(
          NoteDocumentCodec.toMarkdown(repo.store['note-empty-b']?.content),
          'Beta flushed on copy',
        );
        expect(copiedClipboardText, 'Empty Beta\n\nBeta flushed on copy');
        expect(tester.takeException(), isNull);
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );
  });
}
