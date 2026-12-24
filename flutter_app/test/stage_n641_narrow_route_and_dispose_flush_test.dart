import 'dart:async';
import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/raw_database_recovery_exporter.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/main.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';

import 'support/appflowy_persistence_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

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
              notificationService: NoOpTestNotificationService(),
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
          var stateDisposed = false;
          Future<void> disposeState() async {
            if (stateDisposed) return;
            stateDisposed = true;
            await tester.runAsync(
              () => state.disposeAsync().timeout(const Duration(seconds: 10)),
            );
          }

          addTearDown(disposeState);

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
          await settleAppFlowyUi(tester);

          shellController.selectTab(DaywellTabId.notes);
          await settleAppFlowyUi(tester);

          // Open Note A in narrow layout (opens directly editable) and
          // navigate to Note B via internal link.
          await tester.tap(find.text(noteA.title).first);
          await settleAppFlowyUi(tester);
          await flushCrossZoneDrift(tester);
          expect(find.text('Edit text'), findsNothing);
          expect(find.text('Finish editing'), findsNothing);
          final noteAEditorState = tester
              .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
              .editorState;
          final noteANode = noteAEditorState.document.nodeAtPath(<int>[0])!;
          final noteBOffset =
              noteANode.delta!.toPlainText().indexOf('Note B') + 2;
          final selectNoteB = noteAEditorState.updateSelectionWithReason(
            Selection.collapsed(
              Position(path: <int>[0], offset: noteBOffset),
            ),
            reason: SelectionUpdateReason.uiEvent,
          );
          await tester.pump();
          await selectNoteB;
          await settleAppFlowyUi(tester);
          await tester.ensureVisible(find.text('Open Note B'));
          await tester.tap(find.text('Open Note B'));
          await settleAppFlowyUi(tester);
          await flushCrossZoneDrift(tester);

          expect(find.widgetWithText(TextField, noteB.title), findsOneWidget);

          // Edit Note B immediately without waiting for 600ms debounce, then
          // switch shell tab away.
          await replaceAppFlowyBody(
            tester,
            'Note B edited before shell tab switch',
          );

          shellController.selectTab(DaywellTabId.today);
          await flushCrossZoneDrift(tester);

          final persistedBAfterTab = await tester.runAsync(
            () => repo.getNoteById(noteB.id).timeout(
                  const Duration(seconds: 10),
                ),
          );
          final persistedAAfterTab = await tester.runAsync(
            () => repo.getNoteById(noteA.id).timeout(
                  const Duration(seconds: 10),
                ),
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

          // Edit Note B again while still visible and trigger explicit
          // pending-Notes flush.
          await replaceAppFlowyBody(
            tester,
            'Note B edited before explicit flush',
          );
          final explicitOk = await tester.runAsync(
            () => state.flushPendingNotesEdits().timeout(
                  const Duration(seconds: 10),
                ),
          );
          expect(explicitOk, isTrue);

          final persistedBAfterExplicit = await tester.runAsync(
            () => repo.getNoteById(noteB.id).timeout(
                  const Duration(seconds: 10),
                ),
          );
          expect(
            NoteDocumentCodec.toPlainText(persistedBAfterExplicit!.content),
            equals('Note B edited before explicit flush'),
          );

          // Switch back to Notes tab and pop Note B -> Note A is restored as
          // active.
          shellController.selectTab(DaywellTabId.notes);
          await settleAppFlowyUi(tester);
          await tester.binding.handlePopRoute();
          await settleAppFlowyUi(tester);

          expect(find.widgetWithText(TextField, noteA.title), findsOneWidget);

          // Verify Note A remains active and flushable.
          await flushCrossZoneDrift(tester);
          await replaceAppFlowyBody(tester, 'Note A restored and edited');
          final flushAOk = await tester.runAsync(
            () => state.flushPendingNotesEdits().timeout(
                  const Duration(seconds: 10),
                ),
          );
          expect(flushAOk, isTrue);

          final persistedAAfterReturn = await tester.runAsync(
            () => repo.getNoteById(noteA.id).timeout(
                  const Duration(seconds: 10),
                ),
          );
          expect(
            NoteDocumentCodec.toPlainText(persistedAAfterReturn!.content),
            equals('Note A restored and edited'),
          );
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox.shrink());
          await flushCrossZoneDrift(tester);
          await disposeState();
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
              notificationService: NoOpTestNotificationService(),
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
          var stateDisposed = false;
          Future<void> disposeState() async {
            if (stateDisposed) return;
            stateDisposed = true;
            await tester.runAsync(
              () => state.disposeAsync().timeout(const Duration(seconds: 10)),
            );
          }

          addTearDown(disposeState);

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
          await settleAppFlowyUi(tester);

          shellController.selectTab(DaywellTabId.notes);
          await settleAppFlowyUi(tester);

          // Depth 1: Open Nest A (directly editable) -> navigate to Nest B.
          await tester.tap(find.text(noteA.title).first);
          await settleAppFlowyUi(tester);
          await flushCrossZoneDrift(tester);
          final nestAEditor = tester
              .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
              .editorState;
          final nestANode = nestAEditor.document.nodeAtPath(<int>[0])!;
          final selectNestB = nestAEditor.updateSelectionWithReason(
            Selection.collapsed(
              Position(
                path: <int>[0],
                offset: nestANode.delta!.toPlainText().indexOf('Nest B') + 2,
              ),
            ),
            reason: SelectionUpdateReason.uiEvent,
          );
          await tester.pump();
          await selectNestB;
          await settleAppFlowyUi(tester);
          await tester.ensureVisible(find.text('Open Nest B'));
          await tester.tap(find.text('Open Nest B'));
          await settleAppFlowyUi(tester);
          await flushCrossZoneDrift(tester);

          // Depth 2: Open Nest B -> navigate to Nest C.
          expect(find.widgetWithText(TextField, noteB.title), findsOneWidget);
          final nestBEditor = tester
              .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
              .editorState;
          final nestBNode = nestBEditor.document.nodeAtPath(<int>[0])!;
          final selectNestC = nestBEditor.updateSelectionWithReason(
            Selection.collapsed(
              Position(
                path: <int>[0],
                offset: nestBNode.delta!.toPlainText().indexOf('Nest C') + 2,
              ),
            ),
            reason: SelectionUpdateReason.uiEvent,
          );
          await tester.pump();
          await selectNestC;
          await settleAppFlowyUi(tester);
          await tester.ensureVisible(find.text('Open Nest C'));
          await tester.tap(find.text('Open Nest C'));
          await settleAppFlowyUi(tester);

          // Depth 3: Edit Nest C and verify explicit flush persists Nest C.
          expect(find.widgetWithText(TextField, noteC.title), findsOneWidget);
          // Drain FakeAsync recordNoteOpened writes before Zone.root flushes.
          await flushCrossZoneDrift(tester);
          await replaceAppFlowyBody(tester, 'Nest C depth 3 saved');
          expect(
            await tester.runAsync(
              () => state.flushPendingNotesEdits().timeout(
                    const Duration(seconds: 10),
                  ),
            ),
            isTrue,
          );
          final storedC = await tester.runAsync(
            () => repo.getNoteById(noteC.id).timeout(
                  const Duration(seconds: 10),
                ),
          );
          expect(
            NoteDocumentCodec.toPlainText(storedC!.content),
            equals('Nest C depth 3 saved'),
          );

          // Pop back to Nest B, edit and flush -> Nest B is active editor.
          await tester.binding.handlePopRoute();
          await settleAppFlowyUi(tester);
          expect(find.widgetWithText(TextField, noteB.title), findsOneWidget);
          await flushCrossZoneDrift(tester);
          await replaceAppFlowyBody(tester, 'Nest B restored and saved');
          expect(
            await tester.runAsync(
              () => state.flushPendingNotesEdits().timeout(
                    const Duration(seconds: 10),
                  ),
            ),
            isTrue,
          );
          final storedB = await tester.runAsync(
            () => repo.getNoteById(noteB.id).timeout(
                  const Duration(seconds: 10),
                ),
          );
          expect(
            NoteDocumentCodec.toPlainText(storedB!.content),
            equals('Nest B restored and saved'),
          );

          // Pop back to Nest A, edit and flush -> Nest A is active editor.
          await tester.binding.handlePopRoute();
          await settleAppFlowyUi(tester);
          expect(find.widgetWithText(TextField, noteA.title), findsOneWidget);
          await flushCrossZoneDrift(tester);
          await replaceAppFlowyBody(tester, 'Nest A restored and saved');
          expect(
            await tester.runAsync(
              () => state.flushPendingNotesEdits().timeout(
                    const Duration(seconds: 10),
                  ),
            ),
            isTrue,
          );
          final storedA = await tester.runAsync(
            () => repo.getNoteById(noteA.id).timeout(
                  const Duration(seconds: 10),
                ),
          );
          expect(
            NoteDocumentCodec.toPlainText(storedA!.content),
            equals('Nest A restored and saved'),
          );
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox.shrink());
          await flushCrossZoneDrift(tester);
          await disposeState();
        },
      );

      testWidgets(
        '17. Disposal racing an explicit flush does not resolve true prematurely and awaits the final queued save',
        (WidgetTester tester) async {
          tester.view.physicalSize = const Size(420, 860);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final repo = ControllableNotesTestRepo();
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
          await settleAppFlowyUi(tester);

          await tester.tap(find.text('Dispose Race Note'));
          await settleAppFlowyUi(tester);

          // Gate write #1.
          final update1Gate = Completer<void>();
          final update1Started = Completer<void>();
          repo.nextUpdateGate = update1Gate;
          repo.updateStarted = update1Started;

          await replaceAppFlowyBody(tester, 'Revision 1 in flight');
          final flushFuture = registeredFlush!();
          var flushCompleted = false;
          unawaited(flushFuture.then((_) => flushCompleted = true));

          await tester.pump();
          await update1Started.future;
          await tester.pump();
          expect(flushCompleted, isFalse);

          // Queue a newer edit (v2) and dispose the editor while write #1 is
          // pending.
          await replaceAppFlowyBody(tester, 'Revision 2 final on dispose');
          final update2Gate = Completer<void>();
          final update2Started = Completer<void>();
          repo.nextUpdateGate = update2Gate;
          repo.updateStarted = update2Started;

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          expect(flushCompleted, isFalse);

          // Complete write #1: write #2 from dispose() begins and flush must
          // STILL wait.
          update1Gate.complete();
          await tester.pump();
          await update2Started.future;
          await tester.pump();
          expect(flushCompleted, isFalse);

          // Complete write #2: now explicit flush completes with true and v2 is
          // persisted.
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

          // 18a. Disposal racing explicit flush where final queued dispose
          // write fails -> flush returns false.
          final repo = ControllableNotesTestRepo();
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
          await settleAppFlowyUi(tester);

          await tester.tap(find.text('Fail Dispose Note'));
          await settleAppFlowyUi(tester);

          final update1Gate = Completer<void>();
          final update1Started = Completer<void>();
          repo.nextUpdateGate = update1Gate;
          repo.updateStarted = update1Started;

          await replaceAppFlowyBody(tester, 'Edit v1 succeeds');
          final flushFuture = registeredFlush!();
          await tester.pump();
          await update1Started.future;

          await replaceAppFlowyBody(tester, 'Edit v2 fails on dispose');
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

          // 18b. Failed final write while mounted returns false on explicit
          // flush and Retry persists latest content.
          final retryRepo = ControllableNotesTestRepo();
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
          await settleAppFlowyUi(tester);

          await tester.tap(find.text('Fail Retry Note'));
          await settleAppFlowyUi(tester);

          retryRepo.shouldThrowOnUpdate = true;
          await replaceAppFlowyBody(
            tester,
            'Latest content recovered on retry',
          );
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
          await settleAppFlowyUi(tester);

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

          final repo = ControllableNotesTestRepo();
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
          await settleAppFlowyUi(tester);

          // Open Note A in narrow layout and make unsaved edits.
          await tester.tap(find.text('Prog A'));
          await settleAppFlowyUi(tester);
          await replaceAppFlowyBody(
            tester,
            'Prog A edited before programmatic open',
          );

          // Programmatic _openNoteEditor() while flush fails -> aborts without
          // abandoning Note A.
          repo.shouldThrowOnUpdate = true;
          final coveredFab = tester.widget<FloatingActionButton>(
            find.byType(FloatingActionButton, skipOffstage: false),
          );
          coveredFab.onPressed!();
          await settleAppFlowyUi(tester);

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

          // Retry programmatic _openNoteEditor() with healthy repo -> flushes
          // Note A & pushes blank note.
          repo.shouldThrowOnUpdate = false;
          coveredFab.onPressed!();
          await settleAppFlowyUi(tester);

          expect(
            NoteDocumentCodec.toPlainText(repo.store['note-prog-a']!.content),
            equals('Prog A edited before programmatic open'),
          );
          expect(find.widgetWithText(TextField, 'Prog A'), findsNothing);

          // Edit the newly pushed draft and verify explicit flush saves the
          // new note as active route.
          await replaceAppFlowyBody(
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

          // Make another edit on the new note and trigger requestedNoteFocus
          // for Prog C.
          await replaceAppFlowyBody(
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
          await settleAppFlowyUi(tester);

          expect(
            NoteDocumentCodec.toPlainText(
              repo.store[createdNewNote.id]!.content,
            ),
            equals('New note flushed before requestedNoteFocus'),
          );
          expect(find.widgetWithText(TextField, 'Prog C'), findsOneWidget);

          // Edit Prog C and verify active-route flush saves Prog C.
          await replaceAppFlowyBody(
            tester,
            'Prog C edited after requestedNoteFocus',
          );
          expect(await registeredFlush!(), isTrue);
          await tester.pump();
          expect(
            NoteDocumentCodec.toPlainText(repo.store['note-prog-c']!.content),
            equals('Prog C edited after requestedNoteFocus'),
          );

          // Pop Prog C (replaced the new note route) -> restores Prog A
          // underneath as active editor.
          await tester.binding.handlePopRoute();
          await settleAppFlowyUi(tester);
          expect(find.widgetWithText(TextField, 'Prog A'), findsOneWidget);
          await replaceAppFlowyBody(tester, 'Prog A active after pop');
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
