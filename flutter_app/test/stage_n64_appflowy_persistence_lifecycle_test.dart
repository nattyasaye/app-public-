import 'dart:async';
import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/interfaces/platform_service_interfaces.dart';
import 'package:personal_management_app/core/shared_foundation_bridge.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/raw_database_recovery_exporter.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/main.dart';
import 'package:personal_management_app/services/export/note_markdown_io_service.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';

import 'support/sqlite_test_helper.dart';

class _NoOpNotificationService implements INotificationService {
  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestPermissions() async => true;

  @override
  Future<void> scheduleReminder({
    required String id,
    required String title,
    required String body,
    required DateTime scheduledDateUtc,
    String? payload,
  }) async {}

  @override
  Future<void> cancelReminder(String id) async {}

  @override
  Future<void> cancelAllReminders() async {}
}

class _ControllableNotesRepo implements INotesRepository {
  final Map<String, NoteEntity> store = <String, NoteEntity>{};
  Completer<void>? nextCreateGate;
  Completer<void>? nextUpdateGate;
  Completer<void>? createStarted;
  Completer<void>? updateStarted;
  bool shouldThrowOnCreate = false;
  bool shouldThrowOnUpdate = false;
  int createCalls = 0;
  int updateCalls = 0;
  int deleteCalls = 0;

  void seed(NoteEntity note) {
    store[note.id] = note;
  }

  @override
  Future<NoteEntity> createNote(NoteEntity note) async {
    createCalls++;
    createStarted?.complete();
    createStarted = null;
    final gate = nextCreateGate;
    if (gate != null) {
      nextCreateGate = null;
      await gate.future;
    }
    if (shouldThrowOnCreate) {
      throw StateError('Simulated SQLite create failure');
    }
    store[note.id] = note;
    return note;
  }

  @override
  Future<NoteEntity> updateNote(NoteEntity note) async {
    updateCalls++;
    updateStarted?.complete();
    updateStarted = null;
    final gate = nextUpdateGate;
    if (gate != null) {
      nextUpdateGate = null;
      await gate.future;
    }
    if (shouldThrowOnUpdate) {
      throw StateError('Simulated SQLite update failure');
    }
    if (!store.containsKey(note.id)) {
      throw StateError('Missing note ${note.id}');
    }
    store[note.id] = note;
    return note;
  }

  @override
  Future<void> deleteNote(String id) async {
    deleteCalls++;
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
    return store.values.where((n) {
      if (category != null &&
          category != 'all' &&
          n.category != NoteEntity.normalizeCategory(category)) {
        return false;
      }
      if (!includeArchived && n.isArchived) return false;
      if (!includeTrashed && n.isTrashed) return false;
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
          (n) =>
              n.linkedModule == linkedModule &&
              n.linkedId == linkedId &&
              (includeArchived || !n.isArchived) &&
              (includeTrashed || !n.isTrashed),
        )
        .toList();
  }

  @override
  Future<List<NoteEntity>> searchNotes(String query) async {
    return store.values
        .where((n) => !n.isTrashed && n.matchesQuery(query))
        .toList();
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
  String markdown,
) async {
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
  // Drift 2.16.x Lock.synchronized retains its last completed Future without
  // clearing _last when idle. When setup runs inside tester.runAsync (Zone.root)
  // and a subsequent UI save runs in FakeAsync, awaiting a Drift query directly
  // inside tester.runAsync deadlocks: Zone.root waits on the FakeAsync write's
  // lock Completer while the write's continuation is queued on paused FakeAsync.
  // Yielding Zone.root without acquiring the lock then pumping FakeAsync lets
  // the in-flight write complete cleanly before any Zone.root read/dispose.
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await _settle(tester);
  }
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage N6.4 — AppFlowy Persistence, Autosave & Lifecycle Integrity',
      () {
    testWidgets(
      '1. Editing AppFlowy document triggers 600ms debounced autosave and persists canonical AppFlowy JSON into Drift across restart',
      (WidgetTester tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final repo = DriftNotesRepository(db);
        final controller = NotesController(repository: repo);
        await controller.createNote(
          id: 'note-autosave',
          title: 'Initial Title',
          content: NoteDocumentCodec.fromMarkdown('Opening line'),
        );
        await controller.loadNotes();

        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: NotesView(controller: controller),
            ),
          );
          await _settle(tester);

          await tester.tap(find.text('Initial Title'));
          await _settle(tester);

          await tester.tap(find.text('Edit text'));
          await _settle(tester);

          await _replaceAppFlowyBody(
            tester,
            '# Updated Heading\n\nDebounced **AppFlowy** body paragraph.',
          );

          // Immediately after edit: status is Saving..., DB not yet updated before 600ms
          expect(find.text('Saving...'), findsOneWidget);
          final preDebounceRow = await repo.getNoteById('note-autosave');
          expect(
            NoteDocumentCodec.toPlainText(preDebounceRow!.content),
            equals('Opening line'),
          );

          // Wait past 600ms debounce
          await tester.pump(const Duration(milliseconds: 700));
          await _settle(tester);

          expect(find.text('Saved'), findsOneWidget);

          // Verify persisted canonical AppFlowy JSON directly in Drift via fresh controller
          final freshController = NotesController(repository: repo);
          addTearDown(freshController.dispose);
          await freshController.loadNotes();
          final persisted = freshController.state.findById('note-autosave');
          expect(persisted, isNotNull);
          expect(
            NoteDocumentCodec.isCanonicalDocumentJson(persisted!.content),
            isTrue,
          );
          final md = NoteDocumentCodec.toMarkdown(persisted.content);
          expect(md, contains('# Updated Heading'));
          expect(md, contains('**AppFlowy**'));
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 20));
          controller.dispose();
          await db.close();
        }
      },
    );

    testWidgets(
      '2. Rapid consecutive document edits coalesce cleanly and persist only the latest canonical AppFlowy document',
      (WidgetTester tester) async {
        final repo = _ControllableNotesRepo();
        repo.seed(
          NoteEntity(
            id: 'note-coalesce',
            title: 'Rapid Draft',
            content: NoteDocumentCodec.fromMarkdown('v0'),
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
        await _settle(tester);

        await tester.tap(find.text('Rapid Draft'));
        await _settle(tester);
        await tester.tap(find.text('Edit text'));
        await _settle(tester);

        await _replaceAppFlowyBody(tester, 'Edit revision one');
        await tester.pump(const Duration(milliseconds: 150));
        await _replaceAppFlowyBody(tester, 'Edit revision two');
        await tester.pump(const Duration(milliseconds: 150));
        await _replaceAppFlowyBody(tester, 'Edit revision three final');

        // Still inside debounce window after last edit -> zero writes yet
        expect(repo.updateCalls, 0);

        await tester.pump(const Duration(milliseconds: 650));
        await _settle(tester);

        expect(repo.updateCalls, 1);
        expect(
          NoteDocumentCodec.toPlainText(repo.store['note-coalesce']!.content),
          equals('Edit revision three final'),
        );
        expect(find.text('Saved'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. Slow async save #1 followed by newer edit #2 never lets older save overwrite newer edit or falsely mark Saved',
      (WidgetTester tester) async {
        final repo = _ControllableNotesRepo();
        repo.seed(
          NoteEntity(
            id: 'note-race',
            title: 'Concurrency Test',
            content: NoteDocumentCodec.fromMarkdown('Initial body'),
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
        await _settle(tester);

        await tester.tap(find.text('Concurrency Test'));
        await _settle(tester);
        await tester.tap(find.text('Edit text'));
        await _settle(tester);

        // Hold async update #1 in flight
        final update1Gate = Completer<void>();
        final update1Started = Completer<void>();
        repo.nextUpdateGate = update1Gate;
        repo.updateStarted = update1Started;

        await _replaceAppFlowyBody(tester, 'Older snapshot v1');
        await tester.pump(const Duration(milliseconds: 650));
        await update1Started.future;

        // While save #1 is in flight, make edit #2
        await _replaceAppFlowyBody(tester, 'Newer winning snapshot v2');
        expect(find.text('Saving...'), findsOneWidget);

        // Complete slow save #1
        update1Gate.complete();
        await tester.pump();
        await tester.pump();

        // Must NOT show Saved while v2 is still pending!
        expect(find.text('Saving...'), findsOneWidget);
        expect(find.text('Saved'), findsNothing);

        // Flush / debounce finishes v2
        await tester.pump(const Duration(milliseconds: 700));
        await _settle(tester);

        expect(find.text('Saved'), findsOneWidget);
        expect(
          NoteDocumentCodec.toPlainText(repo.store['note-race']!.content),
          equals('Newer winning snapshot v2'),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '4. Simulated write failure marks UI Save failed, preserves unsaved editor state in memory, and Retry persists cleanly',
      (WidgetTester tester) async {
        final repo = _ControllableNotesRepo();
        repo.seed(
          NoteEntity(
            id: 'note-fail',
            title: 'Failure Recovery',
            content: NoteDocumentCodec.fromMarkdown('Original saved text'),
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
        await _settle(tester);

        await tester.tap(find.text('Failure Recovery'));
        await _settle(tester);
        await tester.tap(find.text('Edit text'));
        await _settle(tester);

        repo.shouldThrowOnUpdate = true;
        await _replaceAppFlowyBody(tester, 'Unsaved precious edit');
        await tester.pump(const Duration(milliseconds: 650));
        await _settle(tester);

        expect(find.text('Save failed'), findsOneWidget);
        expect(find.text('Unable to save note'), findsOneWidget);
        expect(find.text('Saved'), findsNothing);
        // Original stored content untouched while failed edit remains in editor
        expect(
          NoteDocumentCodec.toPlainText(repo.store['note-fail']!.content),
          equals('Original saved text'),
        );
        expect(
          find.textContaining('Unsaved precious edit', findRichText: true),
          findsOneWidget,
        );

        // Recover repository & tap Retry
        repo.shouldThrowOnUpdate = false;
        await tester.tap(find.text('Retry'));
        await _settle(tester);

        expect(find.text('Saved'), findsOneWidget);
        expect(find.text('Save failed'), findsNothing);
        expect(
          NoteDocumentCodec.toPlainText(repo.store['note-fail']!.content),
          equals('Unsaved precious edit'),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '5. Unchanged content (read<->edit toggles and edit-then-revert before debounce) avoids unnecessary Drift writes',
      (WidgetTester tester) async {
        final repo = _ControllableNotesRepo();
        repo.seed(
          NoteEntity(
            id: 'note-noop',
            title: 'Unchanged Note',
            content: NoteDocumentCodec.fromMarkdown('Exact initial body'),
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
        await _settle(tester);

        await tester.tap(find.text('Unchanged Note'));
        await _settle(tester);
        await tester.tap(find.text('Edit text'));
        await _settle(tester);
        await tester.tap(find.text('Finish editing'));
        await _settle(tester);
        expect(repo.updateCalls, 0);

        // Edit and immediately revert back to exact saved body before 600ms fires
        await tester.tap(find.text('Edit text'));
        await _settle(tester);
        await _replaceAppFlowyBody(tester, 'Temporary change');
        await _replaceAppFlowyBody(tester, 'Exact initial body');
        await tester.pump(const Duration(milliseconds: 700));
        await _settle(tester);

        expect(repo.updateCalls, 0);
        expect(find.text('Saved'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '6 & 7. Switching notes and starting a new note in wide layout flush pending edits before loading target',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = _ControllableNotesRepo();
        repo.seed(
          NoteEntity(
            id: 'note-a',
            title: 'Note Alpha',
            content: NoteDocumentCodec.fromMarkdown('Alpha v1'),
          ),
        );
        repo.seed(
          NoteEntity(
            id: 'note-b',
            title: 'Note Beta',
            content: NoteDocumentCodec.fromMarkdown('Beta v1'),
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
        await _settle(tester);

        // Select Note Alpha, edit without waiting 600ms, immediately tap Note Beta
        await tester.tap(find.text('Note Alpha').first);
        await _settle(tester);
        await tester.tap(find.text('Edit text'));
        await _settle(tester);
        await _replaceAppFlowyBody(tester, 'Alpha flushed before switch');

        await tester.tap(find.text('Note Beta').first);
        await _settle(tester);

        expect(
          NoteDocumentCodec.toPlainText(repo.store['note-a']!.content),
          equals('Alpha flushed before switch'),
        );

        // Now edit Note Beta without waiting 600ms and tap New Note
        await tester.tap(find.text('Edit text'));
        await _settle(tester);
        await _replaceAppFlowyBody(tester, 'Beta flushed before new note');

        await tester.tap(find.text('New Note'));
        await _settle(tester);

        expect(
          NoteDocumentCodec.toPlainText(repo.store['note-b']!.content),
          equals('Beta flushed before new note'),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '8. Leaving Notes tab, internal link navigation, and PopScope back navigation flush pending edits cleanly',
      (WidgetTester tester) async {
        final tempDir = Directory.systemTemp.createTempSync('daywell_n64_nav_');
        final docsDir = Directory(p.join(tempDir.path, 'docs'))..createSync();
        final supportDir = Directory(p.join(tempDir.path, 'support'))
          ..createSync();
        addTearDown(() {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });
        final setup = await tester.runAsync(() async {
          final db = AppDatabase(NativeDatabase.memory());
          await db.ensureInitialized();
          final state = AppStateManager(
            db: db,
            recoveryExporter: RawDatabaseRecoveryExporter(
              documentsDirProvider: () async => docsDir,
              supportDirProvider: () async => supportDir,
            ),
            notificationService: _NoOpNotificationService(),
          );
          await state.initialize();
          final target = await state.notesController.createNote(
            id: 'note-link-target',
            title: 'Destination Note',
            content: NoteDocumentCodec.fromMarkdown('Target content'),
          );
          final source = await state.notesController.createNote(
            id: 'note-link-source',
            title: 'Source Note',
            content: NoteDocumentCodec.fromMarkdown(
              'Jump to [[Destination Note]]',
            ),
          );
          await state.notesController.loadNotes();
          return (db: db, state: state, target: target, source: source);
        });
        final db = setup!.db;
        final state = setup.state;
        final target = setup.target;
        final source = setup.source;
        final shellController = DaywellShellController();
        addTearDown(shellController.dispose);

        tester.view.physicalSize = const Size(420, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: MainDaywellScreen(
              stateManager: state,
              shellController: shellController,
            ),
          ),
        );
        await _settle(tester);

        shellController.selectTab(DaywellTabId.notes);
        await _settle(tester);

        // Open source note in narrow route, edit, tap Android Back (PopScope)
        await tester.tap(find.text(source.title).first);
        await _settle(tester);
        await tester.tap(find.text('Edit text'));
        await _settle(tester);
        await _replaceAppFlowyBody(
          tester,
          'Edited before back & [[Destination Note]]',
        );

        await tester.binding.handlePopRoute();
        await _flushCrossZoneDrift(tester);

        final repo = DriftNotesRepository(db);
        final persistedAfterBack =
            await tester.runAsync(() => repo.getNoteById(source.id));
        expect(persistedAfterBack, isNotNull);
        expect(
          NoteDocumentCodec.toPlainText(persistedAfterBack!.content),
          contains('Edited before back'),
        );

        // Re-open source, edit, navigate via [[Destination Note]] internal link
        await tester.tap(find.text(source.title).first);
        await _settle(tester);
        await tester.tap(find.text('Edit text'));
        await _settle(tester);
        await _replaceAppFlowyBody(
          tester,
          'Edited before internal link [[Destination Note]]',
        );
        final sourceEditorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;
        final linkSelection = sourceEditorState.updateSelectionWithReason(
          DaywellAppFlowyEditorCommands.buildEndSelection(
            sourceEditorState.document,
          ),
          reason: SelectionUpdateReason.uiEvent,
        );
        tester.binding.scheduleFrame();
        await tester.pump();
        await linkSelection;

        final openDestinationChip = find.text('Open Destination Note');
        await tester.ensureVisible(openDestinationChip);
        await _settle(tester);
        await tester.tap(openDestinationChip);
        await _flushCrossZoneDrift(tester);

        final afterLink = state.notesController.state.findById(source.id);
        expect(
          NoteDocumentCodec.toPlainText(afterLink!.content),
          contains('Edited before internal link'),
        );
        expect(
          find.widgetWithText(TextField, target.title),
          findsOneWidget,
        );

        // Edit Destination Note, switch shell tab away from Notes -> flushes automatically
        await tester.tap(find.text('Edit text'));
        await _settle(tester);
        await _replaceAppFlowyBody(tester, 'Target edited before leaving tab');

        shellController.selectTab(DaywellTabId.today);
        await _flushCrossZoneDrift(tester);

        final persistedTarget =
            await tester.runAsync(() => repo.getNoteById(target.id));
        expect(
          NoteDocumentCodec.toPlainText(persistedTarget!.content),
          equals('Target edited before leaving tab'),
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await _flushCrossZoneDrift(tester);
        await tester.runAsync(() => state.disposeAsync());
      },
    );

    testWidgets(
      '9. Archive, Trash, Export/Share .md flush pending edits first, and Permanent Delete clears without dead writes',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        NoteEntity? exportedNote;
        NoteMarkdownIoService.debugExportOverride = (NoteEntity note) async {
          exportedNote = note;
          return NoteMarkdownShareOutcome(
            ok: true,
            filename: '${note.displayTitle}.md',
            markdownContent: NoteDocumentCodec.toMarkdown(note.content),
            usedTextFallback: false,
          );
        };
        addTearDown(() {
          NoteMarkdownIoService.debugExportOverride = null;
        });

        final repo = _ControllableNotesRepo();
        repo.seed(
          NoteEntity(
            id: 'note-ops',
            title: 'Actions Note',
            content: NoteDocumentCodec.fromMarkdown('Base content'),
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
        await _settle(tester);

        await tester.tap(find.text('Actions Note').first);
        await _settle(tester);
        await tester.tap(find.text('Edit text'));
        await _settle(tester);

        // 9a. Edit and export Markdown immediately -> exported share contains latest text
        await _replaceAppFlowyBody(tester, 'Exported latest paragraph');
        await tester.tap(find.byTooltip('Export / Share Markdown (.md)'));
        await _settle(tester);
        expect(exportedNote, isNotNull);
        expect(
          NoteDocumentCodec.toPlainText(exportedNote!.content),
          equals('Exported latest paragraph'),
        );
        expect(
          NoteDocumentCodec.toPlainText(repo.store['note-ops']!.content),
          equals('Exported latest paragraph'),
        );

        // 9b. Edit and Archive -> pending edit persisted before moving to archive
        await _replaceAppFlowyBody(tester, 'Archived with latest paragraph');
        await tester.tap(find.byTooltip('Archive note'));
        await _settle(tester);
        expect(repo.store['note-ops']!.isArchived, isTrue);
        expect(
          NoteDocumentCodec.toPlainText(repo.store['note-ops']!.content),
          equals('Archived with latest paragraph'),
        );

        // Unarchive & re-open, edit and Trash -> pending edit preserved in Trash
        await controller.toggleArchive('note-ops');
        await _settle(tester);
        await tester.tap(find.text('Actions Note').first);
        await _settle(tester);
        await tester.tap(find.text('Edit text'));
        await _settle(tester);
        await _replaceAppFlowyBody(tester, 'Trashed with latest paragraph');
        await tester.tap(find.byTooltip('Move to Trash'));
        await _settle(tester);
        expect(repo.store['note-ops']!.isTrashed, isTrue);
        expect(
          NoteDocumentCodec.toPlainText(repo.store['note-ops']!.content),
          equals('Trashed with latest paragraph'),
        );

        // Switch to Trash and delete permanently -> zero resurrection / errors
        final trashChip = find.text('Trash').first;
        await tester.ensureVisible(trashChip);
        await _settle(tester);
        await tester.tap(trashChip);
        await _settle(tester);
        await tester.tap(find.text('Empty Trash'));
        await _settle(tester);
        await tester.tap(find.widgetWithText(FilledButton, 'Empty Trash'));
        await _settle(tester);
        expect(repo.store.containsKey('note-ops'), isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '10. AppLifecycleState transitions (inactive, hidden, paused, detached) and dispose flush pending edits cleanly',
      (WidgetTester tester) async {
        final repo = _ControllableNotesRepo();
        repo.seed(
          NoteEntity(
            id: 'note-lifecycle',
            title: 'Lifecycle Note',
            content: NoteDocumentCodec.fromMarkdown('Start'),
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
        await _settle(tester);

        await tester.tap(find.text('Lifecycle Note'));
        await _settle(tester);
        await tester.tap(find.text('Edit text'));
        await _settle(tester);

        addTearDown(
          () => tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          ),
        );

        for (final lifecycle in const [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.detached,
        ]) {
          final targetText = 'Saved on ${lifecycle.name}';
          await _replaceAppFlowyBody(tester, targetText);
          tester.binding.handleAppLifecycleStateChanged(lifecycle);
          await _settle(tester);
          expect(
            NoteDocumentCodec.toPlainText(
                repo.store['note-lifecycle']!.content),
            equals(targetText),
          );
        }

        // Re-enable frame scheduling after `detached` so pumpWidget unmounts
        // the tree and runs dispose(). `resumed` does not flush pending edits.
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();

        // Finally edit and dispose widget tree without waiting 600ms -> dispose flushes
        await _replaceAppFlowyBody(tester, 'Saved on widget dispose');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          NoteDocumentCodec.toPlainText(repo.store['note-lifecycle']!.content),
          equals('Saved on widget dispose'),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '11. Repeated note switching cleans up EditorState & listeners cleanly without duplicate saves, and read<->edit preserves scroll & body',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = _ControllableNotesRepo();
        final longBody = List<String>.generate(
          20,
          (i) => 'Line $i: consistent AppFlowy document line.',
        ).join('\n\n');
        repo.seed(
          NoteEntity(
            id: 'note-1',
            title: 'First Long Note',
            content: NoteDocumentCodec.fromMarkdown(longBody),
          ),
        );
        repo.seed(
          NoteEntity(
            id: 'note-2',
            title: 'Second Note',
            content: NoteDocumentCodec.fromMarkdown('Second body'),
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
        await _settle(tester);

        // Switch repeatedly across notes
        for (var i = 0; i < 4; i++) {
          await tester.tap(find.text('First Long Note').first);
          await _settle(tester);
          await tester.tap(find.text('Second Note').first);
          await _settle(tester);
        }
        await tester.tap(find.text('First Long Note').first);
        await _settle(tester);

        // Scroll in read mode, switch to edit, make 1 edit -> should write once (no duplicate listeners)
        final scrollable = tester.widget<SingleChildScrollView>(
          find
              .byWidgetPredicate(
                (w) =>
                    w is SingleChildScrollView &&
                    w.scrollDirection == Axis.vertical &&
                    w.controller != null,
              )
              .first,
        );
        scrollable.controller!.jumpTo(40);
        await tester.pump();
        expect(scrollable.controller!.offset, closeTo(40, 1));

        await tester.tap(find.text('Edit text'));
        await _settle(tester);
        expect(scrollable.controller!.offset, closeTo(40, 1));

        await _replaceAppFlowyBody(tester, 'Single clean write after switches');
        await tester.pump(const Duration(milliseconds: 700));
        await _settle(tester);

        expect(repo.updateCalls, 1);
        expect(
          NoteDocumentCodec.toPlainText(repo.store['note-1']!.content),
          equals('Single clean write after switches'),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '12. Encrypted .daywell backup & canonical snapshot export flush pending Notes edits before reading SQLite',
      (WidgetTester tester) async {
        final tempDir =
            Directory.systemTemp.createTempSync('daywell_n64_backup_');
        final docsDir = Directory(p.join(tempDir.path, 'docs'))..createSync();
        final supportDir = Directory(p.join(tempDir.path, 'support'))
          ..createSync();
        addTearDown(() {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });
        final setup = await tester.runAsync(() async {
          final db = AppDatabase(NativeDatabase.memory());
          await db.ensureInitialized();
          final state = AppStateManager(
            db: db,
            recoveryExporter: RawDatabaseRecoveryExporter(
              documentsDirProvider: () async => docsDir,
              supportDirProvider: () async => supportDir,
            ),
            notificationService: _NoOpNotificationService(),
          );
          await state.initialize();
          final note = await state.notesController.createNote(
            id: 'note-backup-flush',
            title: 'Pre-Backup Draft',
            content: NoteDocumentCodec.fromMarkdown('Stale DB content'),
          );
          await state.notesController.loadNotes();
          return (state: state, note: note);
        });
        final state = setup!.state;
        final note = setup.note;
        final shellController = DaywellShellController();
        addTearDown(shellController.dispose);

        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: MainDaywellScreen(
              stateManager: state,
              shellController: shellController,
            ),
          ),
        );
        await _settle(tester);

        shellController.selectTab(DaywellTabId.notes);
        await _settle(tester);
        await tester.tap(find.text('Pre-Backup Draft').first);
        await _settle(tester);
        await tester.tap(find.text('Edit text'));
        await _settle(tester);

        // Edit without waiting 600ms debounce, then immediately export canonical snapshot & encrypted .daywell backup
        await _replaceAppFlowyBody(
            tester, 'Fresh unsaved edit captured in backup');

        final canonicalJson = await tester.runAsync(
          () => SharedFoundationBridge.exportCanonicalSnapshotJson(state),
        );
        expect(
            canonicalJson, contains('Fresh unsaved edit captured in backup'));

        await _replaceAppFlowyBody(
            tester, 'Fresh edit #2 in encrypted .daywell');
        final encrypted = await tester.runAsync(
          () => state.exportEncryptedBackup('StrongBackupPass#123'),
        );
        expect(encrypted, isNotNull);

        // Verify inside fresh in-memory DB that the encrypted backup holds Fresh edit #2
        final verifySetup = await tester.runAsync(() async {
          final verifyDb = AppDatabase(NativeDatabase.memory());
          await verifyDb.ensureInitialized();
          final verifyState = AppStateManager(
            db: verifyDb,
            recoveryExporter: RawDatabaseRecoveryExporter(
              documentsDirProvider: () async => docsDir,
              supportDirProvider: () async => supportDir,
            ),
            notificationService: _NoOpNotificationService(),
          );
          await verifyState.initialize();
          final res = await verifyState.restoreFromEncryptedBackupDetailed(
            encrypted!,
            'StrongBackupPass#123',
          );
          return (verifyState: verifyState, res: res);
        });
        final verifyState = verifySetup!.verifyState;
        final res = verifySetup.res;
        expect(res.success, isTrue);
        final restoredNote =
            verifyState.notesController.state.findById(note.id);
        expect(
          NoteDocumentCodec.toPlainText(restoredNote!.content),
          equals('Fresh edit #2 in encrypted .daywell'),
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.runAsync(() async {
          await state.disposeAsync();
          await verifyState.disposeAsync();
        });
      },
    );

    testWidgets(
      '13. Quarantine backup restore updates MainDaywellScreen controllers, refreshes matching open note from Drift, and clears removed notes safely',
      (WidgetTester tester) async {
        final tempDir =
            Directory.systemTemp.createTempSync('daywell_n64_restore_');
        final docsDir = Directory(p.join(tempDir.path, 'docs'))..createSync();
        final supportDir = Directory(p.join(tempDir.path, 'support'))
          ..createSync();
        final dbFile = File(p.join(docsDir.path, 'daywell_n64.sqlite'));
        addTearDown(() {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });

        final state = (await tester.runAsync(() async {
          final manager = AppStateManager(
            databaseBuilder: () => AppDatabase(NativeDatabase(dbFile)),
            recoveryExporter: RawDatabaseRecoveryExporter(
              documentsDirProvider: () async => docsDir,
              supportDirProvider: () async => supportDir,
              dbFileName: 'daywell_n64.sqlite',
            ),
            notificationService: _NoOpNotificationService(),
          );
          await manager.initialize();
          return manager;
        }))!;
        final shellController = DaywellShellController();
        addTearDown(shellController.dispose);

        // Seed initial note v1 + extra note, export backup A
        await tester.runAsync(() async {
          await state.notesController.createNote(
            id: 'note-shared',
            title: 'Shared Note',
            content: NoteDocumentCodec.fromMarkdown('Version 1 from Backup A'),
          );
          await state.notesController.createNote(
            id: 'note-backup-only',
            title: 'Backup Only',
            content: NoteDocumentCodec.fromMarkdown('Only in backup'),
          );
        });
        final backupA = await tester.runAsync(
          () => state.exportEncryptedBackup('SecretRestore#2026'),
        );

        // Mutate live DB to v2 and add note-local-only
        await tester.runAsync(() async {
          await state.notesController.updateNote(
            id: 'note-shared',
            title: 'Shared Note',
            content: NoteDocumentCodec.fromMarkdown('Version 2 live mutated'),
          );
          await state.notesController.createNote(
            id: 'note-local-only',
            title: 'Local Only Note',
            content: NoteDocumentCodec.fromMarkdown('Will vanish on restore'),
          );
        });

        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: MainDaywellScreen(
              stateManager: state,
              shellController: shellController,
            ),
          ),
        );
        await _settle(tester);

        shellController.selectTab(DaywellTabId.notes);
        await _settle(tester);

        // Open Shared Note & make a pre-restore dirty edit
        await tester.tap(find.text('Shared Note').first);
        await _settle(tester);
        await tester.tap(find.text('Edit text'));
        await _settle(tester);
        await _replaceAppFlowyBody(tester, 'Stale pre-restore unsaved draft');

        // Run quarantine recovery restore -> rebinds DB & creates fresh NotesController!
        final restoreResult = await tester.runAsync(
          () => state.restoreFromEncryptedBackupDetailed(
            backupA!,
            'SecretRestore#2026',
          ),
        );
        expect(restoreResult!.success, isTrue);
        await _settle(tester);

        // Open editor must display restored Backup A text (NOT stale pre-restore draft or v2).
        // Scope to DaywellAppFlowyNoteEditor because wide layout (1280x820) also displays
        // the restored note's truncated preview snippet in the left-pane list card.
        expect(
          find.descendant(
            of: find.byType(DaywellAppFlowyNoteEditor),
            matching: find.textContaining(
              'Version 1 from Backup A',
              findRichText: true,
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'Stale pre-restore unsaved draft',
            findRichText: true,
          ),
          findsNothing,
        );
        expect(
          NoteDocumentCodec.toPlainText(
            state.notesController.state.findById('note-shared')!.content,
          ),
          equals('Version 1 from Backup A'),
        );

        // Now create an encrypted backup without note-local-only, select note-local-only via snapshot, then restore backup missing it
        final withLocal = await tester.runAsync(
          () => state.exportSnapshot(),
        );
        // Add note-local-only via snapshot, open it, then restore backupA
        final mutatedMap = Map<String, dynamic>.from(withLocal!);
        mutatedMap['notes'] = [
          ...((mutatedMap['notes'] as List<dynamic>)),
          NoteEntity(
            id: 'note-ephemeral',
            title: 'Ephemeral Note',
            content: NoteDocumentCodec.fromMarkdown('Gone after restore'),
          ).toJson(),
        ];
        await tester.runAsync(
          () => state.importCanonicalSnapshotDetailed(mutatedMap),
        );
        await _settle(tester);

        await tester.tap(find.text('Ephemeral Note').first);
        await _settle(tester);
        await tester.tap(find.text('Edit text'));
        await _settle(tester);
        await _replaceAppFlowyBody(tester, 'Dirty edit on deleted note');

        final restoreRes2 = await tester.runAsync(
          () => state.restoreFromEncryptedBackupDetailed(
            backupA!,
            'SecretRestore#2026',
          ),
        );
        expect(restoreRes2!.success, isTrue);
        await _settle(tester);

        // Deleted note cleared cleanly from wide detail pane and NOT resurrected
        expect(find.text('Select a note to read or edit'), findsOneWidget);
        expect(
          state.notesController.state.findById('note-ephemeral'),
          isNull,
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.runAsync(
          () => state.disposeAsync().timeout(const Duration(seconds: 10)),
        );
      },
    );

    testWidgets(
      '14. Editing note body preserves tags, folder category, projectId, primary link, pin, favorite, archive, and trash metadata in Drift',
      (WidgetTester tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        await db.into(db.projects).insert(
              ProjectsCompanion.insert(
                id: 'proj-42',
                title: 'Metadata Test Project',
                createdAt: DateTime.utc(2026, 1, 1),
              ),
            );
        final repo = DriftNotesRepository(db);
        final controller = NotesController(repository: repo);

        final seeded = await controller.createNote(
          id: 'note-preserve-meta',
          title: 'Metadata Shield',
          content: NoteDocumentCodec.fromMarkdown('Initial body'),
          category: 'research',
          projectId: 'proj-42',
          linkedModule: NoteEntity.taskLinkModule,
          linkedId: 'task-99',
          tags: const <String>['alpha', 'beta'],
          isPinned: true,
          isFavorite: true,
        );
        await controller.toggleArchive(seeded.id);
        await controller.loadNotes();
        controller.setSectionFilter('archive');

        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: NotesView(controller: controller),
            ),
          );
          await _settle(tester);

          await tester.tap(find.text('Metadata Shield'));
          await _settle(tester);
          await tester.tap(find.text('Edit text'));
          await _settle(tester);
          await _replaceAppFlowyBody(tester, 'Updated body keeping metadata');
          await tester.pump(const Duration(milliseconds: 700));
          await _settle(tester);

          final stored = await repo.getNoteById('note-preserve-meta');
          expect(stored, isNotNull);
          expect(
            NoteDocumentCodec.toPlainText(stored!.content),
            equals('Updated body keeping metadata'),
          );
          expect(stored.category, equals('research'));
          expect(stored.projectId, equals('proj-42'));
          expect(stored.linkedModule, equals(NoteEntity.taskLinkModule));
          expect(stored.linkedId, equals('task-99'));
          expect(stored.tags, equals(<String>['alpha', 'beta']));
          expect(stored.isPinned, isTrue);
          expect(stored.isFavorite, isTrue);
          expect(stored.isArchived, isTrue);
          expect(stored.isTrashed, isFalse);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 20));
          controller.dispose();
          await db.close();
        }
      },
    );
  });

  group(
    'Stage N6.4.1 — Narrow Route Tracking & Disposal Flush Guarantees',
    () {
      testWidgets(
        '15. Narrow internal-link route tracking flushes the visible linked editor (Note B) via shell tab change and explicit flush, then restores Note A on back',
        (WidgetTester tester) async {
          final tempDir =
              Directory.systemTemp.createTempSync('daywell_n641_link_');
          final docsDir = Directory(p.join(tempDir.path, 'docs'))..createSync();
          final supportDir = Directory(p.join(tempDir.path, 'support'))
            ..createSync();
          addTearDown(() {
            if (tempDir.existsSync()) {
              tempDir.deleteSync(recursive: true);
            }
          });

          final setup = await tester.runAsync(() async {
            final db = AppDatabase(NativeDatabase.memory());
            await db.ensureInitialized();
            final state = AppStateManager(
              db: db,
              recoveryExporter: RawDatabaseRecoveryExporter(
                documentsDirProvider: () async => docsDir,
                supportDirProvider: () async => supportDir,
              ),
              notificationService: _NoOpNotificationService(),
            );
            await state.initialize();
            final noteB = await state.notesController.createNote(
              id: 'note-n641-b',
              title: 'Note B',
              content: NoteDocumentCodec.fromMarkdown('Note B initial'),
            );
            final noteA = await state.notesController.createNote(
              id: 'note-n641-a',
              title: 'Note A',
              content: NoteDocumentCodec.fromMarkdown('Jump to [[Note B]]'),
            );
            await state.notesController.loadNotes();
            return (db: db, state: state, noteA: noteA, noteB: noteB);
          });

          final db = setup!.db;
          final state = setup.state;
          final noteA = setup.noteA;
          final noteB = setup.noteB;
          final repo = DriftNotesRepository(db);
          final shellController = DaywellShellController();
          addTearDown(shellController.dispose);

          tester.view.physicalSize = const Size(420, 860);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: MainDaywellScreen(
                stateManager: state,
                shellController: shellController,
              ),
            ),
          );
          await _settle(tester);

          shellController.selectTab(DaywellTabId.notes);
          await _settle(tester);

          // Open Note A in narrow layout and navigate to Note B via internal link
          await tester.tap(find.text(noteA.title).first);
          await _settle(tester);
          await tester.tap(find.text('Edit text'));
          await _settle(tester);
          await tester.ensureVisible(find.text('Open Note B'));
          await tester.tap(find.text('Open Note B'));
          await _settle(tester);

          expect(find.widgetWithText(TextField, noteB.title), findsOneWidget);

          // Edit Note B without waiting for 600ms debounce, then switch shell tab away
          await tester.tap(find.text('Edit text'));
          await _settle(tester);
          await _replaceAppFlowyBody(
            tester,
            'Note B edited before shell tab switch',
          );

          shellController.selectTab(DaywellTabId.today);
          await _flushCrossZoneDrift(tester);

          final persistedBAfterTab = await tester.runAsync(
            () => repo.getNoteById(noteB.id),
          );
          final persistedAAfterTab = await tester.runAsync(
            () => repo.getNoteById(noteA.id),
          );
          expect(
            NoteDocumentCodec.toPlainText(persistedBAfterTab!.content),
            equals('Note B edited before shell tab switch'),
          );
          final noteAContent = persistedAAfterTab!.content;
          expect(
            NoteDocumentCodec.toMarkdown(noteAContent),
            equals('Jump to [[Note B]]'),
          );
          expect(
            NoteDocumentCodec.toPlainText(noteAContent),
            equals('Jump to Note B'),
          );

          // Edit Note B again while still visible and trigger explicit pending-Notes flush
          await _replaceAppFlowyBody(
            tester,
            'Note B edited before explicit flush',
          );
          final explicitOk = await tester.runAsync(
            () => state.flushPendingNotesEdits(),
          );
          expect(explicitOk, isTrue);

          final persistedBAfterExplicit = await tester.runAsync(
            () => repo.getNoteById(noteB.id),
          );
          expect(
            NoteDocumentCodec.toPlainText(persistedBAfterExplicit!.content),
            equals('Note B edited before explicit flush'),
          );

          // Switch back to Notes tab and pop Note B -> Note A is restored as active
          shellController.selectTab(DaywellTabId.notes);
          await _settle(tester);
          await tester.binding.handlePopRoute();
          await _settle(tester);

          expect(find.widgetWithText(TextField, noteA.title), findsOneWidget);

          // Verify Note A remains active and flushable
          if (find.text('Edit text').evaluate().isNotEmpty) {
            await tester.tap(find.text('Edit text'));
            await _settle(tester);
          }
          await _replaceAppFlowyBody(tester, 'Note A restored and edited');
          final flushAOk = await tester.runAsync(
            () => state.flushPendingNotesEdits(),
          );
          expect(flushAOk, isTrue);

          final persistedAAfterReturn = await tester.runAsync(
            () => repo.getNoteById(noteA.id),
          );
          expect(
            NoteDocumentCodec.toPlainText(persistedAAfterReturn!.content),
            equals('Note A restored and edited'),
          );
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox.shrink());
          await _flushCrossZoneDrift(tester);
          await tester.runAsync(() => state.disposeAsync());
        },
      );

      testWidgets(
        '16. Nested narrow internal-link stack (A -> B -> C) tracks active editor at every depth and restores prior editors on pop',
        (WidgetTester tester) async {
          final tempDir =
              Directory.systemTemp.createTempSync('daywell_n641_nested_');
          final docsDir = Directory(p.join(tempDir.path, 'docs'))..createSync();
          final supportDir = Directory(p.join(tempDir.path, 'support'))
            ..createSync();
          addTearDown(() {
            if (tempDir.existsSync()) {
              tempDir.deleteSync(recursive: true);
            }
          });

          final setup = await tester.runAsync(() async {
            final db = AppDatabase(NativeDatabase.memory());
            await db.ensureInitialized();
            final state = AppStateManager(
              db: db,
              recoveryExporter: RawDatabaseRecoveryExporter(
                documentsDirProvider: () async => docsDir,
                supportDirProvider: () async => supportDir,
              ),
              notificationService: _NoOpNotificationService(),
            );
            await state.initialize();
            final noteC = await state.notesController.createNote(
              id: 'note-nest-c',
              title: 'Nest C',
              content: NoteDocumentCodec.fromMarkdown('Nest C initial'),
            );
            final noteB = await state.notesController.createNote(
              id: 'note-nest-b',
              title: 'Nest B',
              content: NoteDocumentCodec.fromMarkdown('Link to [[Nest C]]'),
            );
            final noteA = await state.notesController.createNote(
              id: 'note-nest-a',
              title: 'Nest A',
              content: NoteDocumentCodec.fromMarkdown('Link to [[Nest B]]'),
            );
            await state.notesController.loadNotes();
            return (
              db: db,
              state: state,
              noteA: noteA,
              noteB: noteB,
              noteC: noteC,
            );
          });

          final db = setup!.db;
          final state = setup.state;
          final noteA = setup.noteA;
          final noteB = setup.noteB;
          final noteC = setup.noteC;
          final repo = DriftNotesRepository(db);
          final shellController = DaywellShellController();
          addTearDown(shellController.dispose);

          tester.view.physicalSize = const Size(420, 860);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: MainDaywellScreen(
                stateManager: state,
                shellController: shellController,
              ),
            ),
          );
          await _settle(tester);

          shellController.selectTab(DaywellTabId.notes);
          await _settle(tester);

          // Depth 1: Open Nest A
          await tester.tap(find.text(noteA.title).first);
          await _settle(tester);
          await tester.tap(find.text('Edit text'));
          await _settle(tester);
          await tester.ensureVisible(find.text('Open Nest B'));
          await tester.tap(find.text('Open Nest B'));
          await _settle(tester);

          // Depth 2: Open Nest B -> navigate to Nest C
          expect(find.widgetWithText(TextField, noteB.title), findsOneWidget);
          await tester.tap(find.text('Edit text'));
          await _settle(tester);
          await tester.ensureVisible(find.text('Open Nest C'));
          await tester.tap(find.text('Open Nest C'));
          await _settle(tester);

          // Depth 3: Edit Nest C and verify explicit flush persists Nest C
          expect(find.widgetWithText(TextField, noteC.title), findsOneWidget);
          await tester.tap(find.text('Edit text'));
          await _settle(tester);
          await _replaceAppFlowyBody(tester, 'Nest C depth 3 saved');
          expect(
            await tester.runAsync(() => state.flushPendingNotesEdits()),
            isTrue,
          );
          final storedC =
              await tester.runAsync(() => repo.getNoteById(noteC.id));
          expect(
            NoteDocumentCodec.toPlainText(storedC!.content),
            equals('Nest C depth 3 saved'),
          );

          // Pop back to Nest B, edit and flush -> Nest B is active editor
          await tester.binding.handlePopRoute();
          await _settle(tester);
          expect(find.widgetWithText(TextField, noteB.title), findsOneWidget);
          if (find.text('Edit text').evaluate().isNotEmpty) {
            await tester.tap(find.text('Edit text'));
            await _settle(tester);
          }
          await _replaceAppFlowyBody(tester, 'Nest B restored and saved');
          expect(
            await tester.runAsync(() => state.flushPendingNotesEdits()),
            isTrue,
          );
          final storedB =
              await tester.runAsync(() => repo.getNoteById(noteB.id));
          expect(
            NoteDocumentCodec.toPlainText(storedB!.content),
            equals('Nest B restored and saved'),
          );

          // Pop back to Nest A, edit and flush -> Nest A is active editor
          await tester.binding.handlePopRoute();
          await _settle(tester);
          expect(find.widgetWithText(TextField, noteA.title), findsOneWidget);
          if (find.text('Edit text').evaluate().isNotEmpty) {
            await tester.tap(find.text('Edit text'));
            await _settle(tester);
          }
          await _replaceAppFlowyBody(tester, 'Nest A restored and saved');
          expect(
            await tester.runAsync(() => state.flushPendingNotesEdits()),
            isTrue,
          );
          final storedA =
              await tester.runAsync(() => repo.getNoteById(noteA.id));
          expect(
            NoteDocumentCodec.toPlainText(storedA!.content),
            equals('Nest A restored and saved'),
          );
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          await tester.runAsync(() => state.disposeAsync());
        },
      );

      testWidgets(
        '17. Disposal racing an explicit flush does not resolve true prematurely and awaits the final queued save',
        (WidgetTester tester) async {
          tester.view.physicalSize = const Size(420, 860);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final repo = _ControllableNotesRepo();
          repo.seed(
            NoteEntity(
              id: 'note-dispose-race',
              title: 'Dispose Race Note',
              content: NoteDocumentCodec.fromMarkdown('v0'),
            ),
          );
          final controller = NotesController(repository: repo);
          addTearDown(controller.dispose);
          await controller.loadNotes();

          Future<bool> Function()? registeredFlush;
          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: NotesView(
                controller: controller,
                onRegisterPendingSaveFlush: (handler) {
                  registeredFlush = handler;
                },
              ),
            ),
          );
          await _settle(tester);

          await tester.tap(find.text('Dispose Race Note'));
          await _settle(tester);
          await tester.tap(find.text('Edit text'));
          await _settle(tester);

          // Gate write #1
          final update1Gate = Completer<void>();
          final update1Started = Completer<void>();
          repo.nextUpdateGate = update1Gate;
          repo.updateStarted = update1Started;

          await _replaceAppFlowyBody(tester, 'Revision 1 in flight');
          final flushFuture = registeredFlush!();
          var flushCompleted = false;
          unawaited(flushFuture.then((_) => flushCompleted = true));

          await tester.pump();
          await update1Started.future;
          await tester.pump();
          expect(flushCompleted, isFalse);

          // Queue a newer edit (v2) and dispose the editor while write #1 is pending
          await _replaceAppFlowyBody(tester, 'Revision 2 final on dispose');
          final update2Gate = Completer<void>();
          final update2Started = Completer<void>();
          repo.nextUpdateGate = update2Gate;
          repo.updateStarted = update2Started;

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          expect(flushCompleted, isFalse);

          // Complete write #1: write #2 from dispose() begins and flush must STILL wait
          update1Gate.complete();
          await tester.pump();
          await update2Started.future;
          await tester.pump();
          expect(flushCompleted, isFalse);

          // Complete write #2: now explicit flush completes with true and v2 is persisted
          update2Gate.complete();
          await tester.pump();
          final flushOk = await flushFuture;
          expect(flushCompleted, isTrue);
          expect(flushOk, isTrue);
          expect(repo.updateCalls, 2);
          expect(
            NoteDocumentCodec.toPlainText(
              repo.store['note-dispose-race']!.content,
            ),
            equals('Revision 2 final on dispose'),
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        '18. Failed final write reports failure from explicit flush (even across disposal) and retry persists latest content',
        (WidgetTester tester) async {
          tester.view.physicalSize = const Size(420, 860);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          // 18a. Disposal racing explicit flush where final queued dispose write fails -> flush returns false
          final repo = _ControllableNotesRepo();
          repo.seed(
            NoteEntity(
              id: 'note-fail-dispose',
              title: 'Fail Dispose Note',
              content: NoteDocumentCodec.fromMarkdown('Initial'),
            ),
          );
          final controller = NotesController(repository: repo);
          addTearDown(controller.dispose);
          await controller.loadNotes();

          Future<bool> Function()? registeredFlush;
          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: NotesView(
                controller: controller,
                onRegisterPendingSaveFlush: (handler) {
                  registeredFlush = handler;
                },
              ),
            ),
          );
          await _settle(tester);

          await tester.tap(find.text('Fail Dispose Note'));
          await _settle(tester);
          await tester.tap(find.text('Edit text'));
          await _settle(tester);

          final update1Gate = Completer<void>();
          final update1Started = Completer<void>();
          repo.nextUpdateGate = update1Gate;
          repo.updateStarted = update1Started;

          await _replaceAppFlowyBody(tester, 'Edit v1 succeeds');
          final flushFuture = registeredFlush!();
          await tester.pump();
          await update1Started.future;

          await _replaceAppFlowyBody(tester, 'Edit v2 fails on dispose');
          final update2Gate = Completer<void>();
          final update2Started = Completer<void>();
          repo.nextUpdateGate = update2Gate;
          repo.updateStarted = update2Started;

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();

          update1Gate.complete();
          await tester.pump();
          await update2Started.future;
          repo.shouldThrowOnUpdate = true;
          update2Gate.complete();
          await tester.pump();

          final disposeRaceOk = await flushFuture;
          expect(disposeRaceOk, isFalse);
          expect(
            NoteDocumentCodec.toPlainText(
              repo.store['note-fail-dispose']!.content,
            ),
            equals('Edit v1 succeeds'),
          );
          expect(tester.takeException(), isNull);

          // 18b. Failed final write while mounted returns false on explicit flush and Retry persists latest content
          final retryRepo = _ControllableNotesRepo();
          retryRepo.seed(
            NoteEntity(
              id: 'note-fail-retry',
              title: 'Fail Retry Note',
              content: NoteDocumentCodec.fromMarkdown('Saved before error'),
            ),
          );
          final retryController = NotesController(repository: retryRepo);
          addTearDown(retryController.dispose);
          await retryController.loadNotes();

          Future<bool> Function()? retryFlush;
          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: NotesView(
                controller: retryController,
                onRegisterPendingSaveFlush: (handler) {
                  retryFlush = handler;
                },
              ),
            ),
          );
          await _settle(tester);

          await tester.tap(find.text('Fail Retry Note'));
          await _settle(tester);
          await tester.tap(find.text('Edit text'));
          await _settle(tester);

          retryRepo.shouldThrowOnUpdate = true;
          await _replaceAppFlowyBody(
              tester, 'Latest content recovered on retry');
          final failedFlushOk = await retryFlush!();
          await tester.pump();

          expect(failedFlushOk, isFalse);
          expect(find.text('Save failed'), findsOneWidget);
          expect(find.text('Retry'), findsOneWidget);
          expect(
            NoteDocumentCodec.toPlainText(
              retryRepo.store['note-fail-retry']!.content,
            ),
            equals('Saved before error'),
          );

          retryRepo.shouldThrowOnUpdate = false;
          await tester.tap(find.text('Retry'));
          await _settle(tester);

          expect(find.text('Saved'), findsOneWidget);
          expect(find.text('Save failed'), findsNothing);
          expect(
            NoteDocumentCodec.toPlainText(
              retryRepo.store['note-fail-retry']!.content,
            ),
            equals('Latest content recovered on retry'),
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        '19. Programmatic narrow-layout navigation (_openNoteEditor & requestedNoteFocus) protects pending edits and tracks active routes',
        (WidgetTester tester) async {
          tester.view.physicalSize = const Size(420, 860);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final repo = _ControllableNotesRepo();
          repo.seed(
            NoteEntity(
              id: 'note-prog-a',
              title: 'Prog A',
              content: NoteDocumentCodec.fromMarkdown('Prog A initial'),
            ),
          );
          repo.seed(
            NoteEntity(
              id: 'note-prog-c',
              title: 'Prog C',
              content: NoteDocumentCodec.fromMarkdown('Prog C initial'),
            ),
          );
          final controller = NotesController(repository: repo);
          addTearDown(controller.dispose);
          await controller.loadNotes();

          Future<bool> Function()? registeredFlush;
          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: NotesView(
                controller: controller,
                onRegisterPendingSaveFlush: (handler) {
                  registeredFlush = handler;
                },
              ),
            ),
          );
          await _settle(tester);

          // Open Note A in narrow layout and make unsaved edits
          await tester.tap(find.text('Prog A'));
          await _settle(tester);
          await tester.tap(find.text('Edit text'));
          await _settle(tester);
          await _replaceAppFlowyBody(
            tester,
            'Prog A edited before programmatic open',
          );

          // Programmatic _openNoteEditor() while flush fails -> aborts without abandoning Note A
          repo.shouldThrowOnUpdate = true;
          final coveredFab = tester.widget<FloatingActionButton>(
            find.byType(FloatingActionButton, skipOffstage: false),
          );
          coveredFab.onPressed!();
          await _settle(tester);

          expect(find.widgetWithText(TextField, 'Prog A'), findsOneWidget);
          expect(
            find.text(
              'Could not save current note changes. Retry before switching notes.',
            ),
            findsOneWidget,
          );
          expect(
            NoteDocumentCodec.toPlainText(repo.store['note-prog-a']!.content),
            equals('Prog A initial'),
          );

          // Retry programmatic _openNoteEditor() with healthy repo -> flushes Note A & pushes blank note
          repo.shouldThrowOnUpdate = false;
          coveredFab.onPressed!();
          await _settle(tester);

          expect(
            NoteDocumentCodec.toPlainText(repo.store['note-prog-a']!.content),
            equals('Prog A edited before programmatic open'),
          );
          expect(find.widgetWithText(TextField, 'Prog A'), findsNothing);

          // Edit the newly pushed draft and verify explicit flush saves the new note as active route
          await _replaceAppFlowyBody(
            tester,
            'New note created after programmatic open',
          );
          expect(await registeredFlush!(), isTrue);
          await tester.pump();

          final createdNewNote = repo.store.values.firstWhere(
            (n) => n.id != 'note-prog-a' && n.id != 'note-prog-c',
          );
          expect(
            NoteDocumentCodec.toPlainText(createdNewNote.content),
            equals('New note created after programmatic open'),
          );

          // Make another edit on the new note and trigger requestedNoteFocus for Prog C
          await _replaceAppFlowyBody(
            tester,
            'New note flushed before requestedNoteFocus',
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: NotesView(
                controller: controller,
                requestedNoteFocus: (noteId: 'note-prog-c', nonce: 1),
                onRegisterPendingSaveFlush: (handler) {
                  registeredFlush = handler;
                },
              ),
            ),
          );
          await _settle(tester);

          expect(
            NoteDocumentCodec.toPlainText(
              repo.store[createdNewNote.id]!.content,
            ),
            equals('New note flushed before requestedNoteFocus'),
          );
          expect(find.widgetWithText(TextField, 'Prog C'), findsOneWidget);

          // Edit Prog C and verify active-route flush saves Prog C
          await tester.tap(find.text('Edit text'));
          await _settle(tester);
          await _replaceAppFlowyBody(
            tester,
            'Prog C edited after requestedNoteFocus',
          );
          expect(await registeredFlush!(), isTrue);
          await tester.pump();
          expect(
            NoteDocumentCodec.toPlainText(repo.store['note-prog-c']!.content),
            equals('Prog C edited after requestedNoteFocus'),
          );

          // Pop Prog C (replaced the new note route) -> restores Prog A underneath as active editor
          await tester.binding.handlePopRoute();
          await _settle(tester);
          expect(find.widgetWithText(TextField, 'Prog A'), findsOneWidget);
          if (find.text('Edit text').evaluate().isNotEmpty) {
            await tester.tap(find.text('Edit text'));
            await _settle(tester);
          }
          await _replaceAppFlowyBody(tester, 'Prog A active after pop');
          expect(await registeredFlush!(), isTrue);
          await tester.pump();
          expect(
            NoteDocumentCodec.toPlainText(repo.store['note-prog-a']!.content),
            equals('Prog A active after pop'),
          );
          expect(tester.takeException(), isNull);
        },
      );
    },
  );
}
