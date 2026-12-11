import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_management_app/core/shared_foundation_bridge.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/database/raw_database_recovery_exporter.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/main.dart';
import 'package:personal_management_app/ui/app_state.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';

import 'support/appflowy_persistence_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group(
    'Stage N6.4 — AppFlowy Persistence, Autosave & Lifecycle Integrity',
    () {
      testWidgets(
        '8. Leaving Notes tab, internal link navigation, and PopScope back navigation flush pending edits cleanly',
        (WidgetTester tester) async {
          final tempDir =
              Directory.systemTemp.createTempSync('daywell_n64_nav_');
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
          await settleAppFlowyUi(tester);

          shellController.selectTab(DaywellTabId.notes);
          await settleAppFlowyUi(tester);

          // Open source note in narrow route, edit, tap Android Back
          // (PopScope).
          await tester.tap(find.text(source.title).first);
          await settleAppFlowyUi(tester);
          await tester.tap(find.text('Edit text'));
          await settleAppFlowyUi(tester);
          await replaceAppFlowyBody(
            tester,
            'Edited before back & [[Destination Note]]',
          );

          await tester.binding.handlePopRoute();
          await flushCrossZoneDrift(tester);

          final repo = DriftNotesRepository(db);
          final persistedAfterBack =
              await tester.runAsync(() => repo.getNoteById(source.id));
          expect(persistedAfterBack, isNotNull);
          expect(
            NoteDocumentCodec.toPlainText(persistedAfterBack!.content),
            contains('Edited before back'),
          );

          // Re-open source, edit, navigate via [[Destination Note]] internal
          // link.
          await tester.tap(find.text(source.title).first);
          await settleAppFlowyUi(tester);
          await tester.tap(find.text('Edit text'));
          await settleAppFlowyUi(tester);
          await replaceAppFlowyBody(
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
          await settleAppFlowyUi(tester);
          await tester.tap(openDestinationChip);
          await flushCrossZoneDrift(tester);

          final afterLink = state.notesController.state.findById(source.id);
          expect(
            NoteDocumentCodec.toPlainText(afterLink!.content),
            contains('Edited before internal link'),
          );
          expect(
            find.widgetWithText(TextField, target.title),
            findsOneWidget,
          );

          // Edit Destination Note, switch shell tab away from Notes -> flushes
          // automatically.
          await tester.tap(find.text('Edit text'));
          await settleAppFlowyUi(tester);
          await replaceAppFlowyBody(tester, 'Target edited before leaving tab');

          shellController.selectTab(DaywellTabId.today);
          await flushCrossZoneDrift(tester);

          final persistedTarget =
              await tester.runAsync(() => repo.getNoteById(target.id));
          expect(
            NoteDocumentCodec.toPlainText(persistedTarget!.content),
            equals('Target edited before leaving tab'),
          );
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox.shrink());
          await flushCrossZoneDrift(tester);
          await tester.runAsync(() => state.disposeAsync());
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
              notificationService: NoOpTestNotificationService(),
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
          await settleAppFlowyUi(tester);

          shellController.selectTab(DaywellTabId.notes);
          await settleAppFlowyUi(tester);
          await tester.tap(find.text('Pre-Backup Draft').first);
          await settleAppFlowyUi(tester);
          await tester.tap(find.text('Edit text'));
          await settleAppFlowyUi(tester);
          // Drain the FakeAsync writeAppSetting triggered by recordNoteOpened
          // before crossing into Zone.root for snapshot/backup exports.
          await flushCrossZoneDrift(tester);

          // Edit without waiting 600ms debounce, then immediately export
          // canonical snapshot & encrypted .daywell backup.
          await replaceAppFlowyBody(
            tester,
            'Fresh unsaved edit captured in backup',
          );

          final canonicalJson = await tester.runAsync(
            () => SharedFoundationBridge.exportCanonicalSnapshotJson(state),
          );
          expect(
            canonicalJson,
            contains('Fresh unsaved edit captured in backup'),
          );
          await settleAppFlowyUi(tester);
          await flushCrossZoneDrift(tester);

          await replaceAppFlowyBody(
            tester,
            'Fresh edit #2 in encrypted .daywell',
          );
          final encrypted = await tester.runAsync(
            () => state.exportEncryptedBackup('StrongBackupPass#123'),
          );
          expect(encrypted, isNotNull);

          // Verify inside fresh in-memory DB that the encrypted backup holds
          // Fresh edit #2.
          final verifySetup = await tester.runAsync(() async {
            final verifyDb = AppDatabase(NativeDatabase.memory());
            await verifyDb.ensureInitialized();
            final verifyState = AppStateManager(
              db: verifyDb,
              recoveryExporter: RawDatabaseRecoveryExporter(
                documentsDirProvider: () async => docsDir,
                supportDirProvider: () async => supportDir,
              ),
              notificationService: NoOpTestNotificationService(),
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
          await flushCrossZoneDrift(tester);
          await tester.runAsync(() async {
            await state.disposeAsync().timeout(const Duration(seconds: 10));
            await verifyState
                .disposeAsync()
                .timeout(const Duration(seconds: 10));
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
              notificationService: NoOpTestNotificationService(),
            );
            await manager.initialize();
            return manager;
          }))!;
          final shellController = DaywellShellController();
          addTearDown(shellController.dispose);

          // Seed initial note v1 + extra note, export backup A.
          await tester.runAsync(() async {
            await state.notesController.createNote(
              id: 'note-shared',
              title: 'Shared Note',
              content: NoteDocumentCodec.fromMarkdown(
                'Version 1 from Backup A',
              ),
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

          // Mutate live DB to v2 and add note-local-only.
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
          await settleAppFlowyUi(tester);

          shellController.selectTab(DaywellTabId.notes);
          await settleAppFlowyUi(tester);

          // Open Shared Note & make a pre-restore dirty edit.
          await tester.tap(find.text('Shared Note').first);
          await settleAppFlowyUi(tester);
          await tester.tap(find.text('Edit text'));
          await settleAppFlowyUi(tester);
          await flushCrossZoneDrift(tester);
          await replaceAppFlowyBody(tester, 'Stale pre-restore unsaved draft');

          // Run quarantine recovery restore -> rebinds DB & creates fresh
          // NotesController!
          final restoreResult = await tester.runAsync(
            () => state.restoreFromEncryptedBackupDetailed(
              backupA!,
              'SecretRestore#2026',
            ),
          );
          expect(restoreResult!.success, isTrue);
          await settleAppFlowyUi(tester);

          // Open editor must display restored Backup A text (NOT stale
          // pre-restore draft or v2). Scope to DaywellAppFlowyNoteEditor
          // because wide layout (1280x820) also displays the restored note's
          // truncated preview snippet in the left-pane list card.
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

          // Now create an encrypted backup without note-local-only, select
          // note-local-only via snapshot, then restore backup missing it.
          final withLocal = await tester.runAsync(
            () => state.exportSnapshot(),
          );
          // Add note-local-only via snapshot, open it, then restore backupA.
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
          await settleAppFlowyUi(tester);

          await tester.tap(find.text('Ephemeral Note').first);
          await settleAppFlowyUi(tester);
          await tester.tap(find.text('Edit text'));
          await settleAppFlowyUi(tester);
          await flushCrossZoneDrift(tester);
          await replaceAppFlowyBody(tester, 'Dirty edit on deleted note');

          final restoreRes2 = await tester.runAsync(
            () => state.restoreFromEncryptedBackupDetailed(
              backupA!,
              'SecretRestore#2026',
            ),
          );
          expect(restoreRes2!.success, isTrue);
          await settleAppFlowyUi(tester);

          // Deleted note cleared cleanly from wide detail pane and NOT
          // resurrected.
          expect(find.text('Select a note to read or edit'), findsOneWidget);
          expect(
            state.notesController.state.findById('note-ephemeral'),
            isNull,
          );
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox.shrink());
          await flushCrossZoneDrift(tester);
          await tester.runAsync(
            () => state.disposeAsync().timeout(const Duration(seconds: 10)),
          );
        },
      );
    },
  );
}
