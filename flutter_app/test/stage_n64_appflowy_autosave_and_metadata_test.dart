import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';

import 'support/appflowy_persistence_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group(
    'Stage N6.4 — AppFlowy Persistence, Autosave & Lifecycle Integrity',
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
            await settleAppFlowyUi(tester);

            await tester.tap(find.text('Initial Title'));
            await settleAppFlowyUi(tester);

            await tester.tap(find.text('Edit text'));
            await settleAppFlowyUi(tester);

            await replaceAppFlowyBody(
              tester,
              '# Updated Heading\n\nDebounced **AppFlowy** body paragraph.',
            );

            // Immediately after edit: status is Saving..., DB not yet updated
            // before 600ms.
            expect(find.text('Saving...'), findsOneWidget);
            final preDebounceRow = await repo.getNoteById('note-autosave');
            expect(
              NoteDocumentCodec.toPlainText(preDebounceRow!.content),
              equals('Opening line'),
            );

            // Wait past 600ms debounce.
            await tester.pump(const Duration(milliseconds: 700));
            await settleAppFlowyUi(tester);

            expect(find.text('Saved'), findsOneWidget);

            // Verify persisted canonical AppFlowy JSON directly in Drift via
            // fresh controller.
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
          final repo = ControllableNotesTestRepo();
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
          await settleAppFlowyUi(tester);

          await tester.tap(find.text('Rapid Draft'));
          await settleAppFlowyUi(tester);
          await tester.tap(find.text('Edit text'));
          await settleAppFlowyUi(tester);

          await replaceAppFlowyBody(tester, 'Edit revision one');
          await tester.pump(const Duration(milliseconds: 150));
          await replaceAppFlowyBody(tester, 'Edit revision two');
          await tester.pump(const Duration(milliseconds: 150));
          await replaceAppFlowyBody(tester, 'Edit revision three final');

          // Still inside debounce window after last edit -> zero writes yet.
          expect(repo.updateCalls, 0);

          await tester.pump(const Duration(milliseconds: 650));
          await settleAppFlowyUi(tester);

          expect(repo.updateCalls, 1);
          expect(
            NoteDocumentCodec.toPlainText(
              repo.store['note-coalesce']!.content,
            ),
            equals('Edit revision three final'),
          );
          expect(find.text('Saved'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        '3. Slow async save #1 followed by newer edit #2 never lets older save overwrite newer edit or falsely mark Saved',
        (WidgetTester tester) async {
          final repo = ControllableNotesTestRepo();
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
          await settleAppFlowyUi(tester);

          await tester.tap(find.text('Concurrency Test'));
          await settleAppFlowyUi(tester);
          await tester.tap(find.text('Edit text'));
          await settleAppFlowyUi(tester);

          // Hold async update #1 in flight.
          final update1Gate = Completer<void>();
          final update1Started = Completer<void>();
          repo.nextUpdateGate = update1Gate;
          repo.updateStarted = update1Started;

          await replaceAppFlowyBody(tester, 'Older snapshot v1');
          await tester.pump(const Duration(milliseconds: 650));
          await update1Started.future;

          // While save #1 is in flight, make edit #2.
          await replaceAppFlowyBody(tester, 'Newer winning snapshot v2');
          expect(find.text('Saving...'), findsOneWidget);

          // Complete slow save #1.
          update1Gate.complete();
          await tester.pump();
          await tester.pump();

          // Must NOT show Saved while v2 is still pending!
          expect(find.text('Saving...'), findsOneWidget);
          expect(find.text('Saved'), findsNothing);

          // Flush / debounce finishes v2.
          await tester.pump(const Duration(milliseconds: 700));
          await settleAppFlowyUi(tester);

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
          final repo = ControllableNotesTestRepo();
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
          await settleAppFlowyUi(tester);

          await tester.tap(find.text('Failure Recovery'));
          await settleAppFlowyUi(tester);
          await tester.tap(find.text('Edit text'));
          await settleAppFlowyUi(tester);

          repo.shouldThrowOnUpdate = true;
          await replaceAppFlowyBody(tester, 'Unsaved precious edit');
          await tester.pump(const Duration(milliseconds: 650));
          await settleAppFlowyUi(tester);

          expect(find.text('Save failed'), findsOneWidget);
          expect(find.text('Unable to save note'), findsOneWidget);
          expect(find.text('Saved'), findsNothing);
          // Original stored content untouched while failed edit remains in
          // editor.
          expect(
            NoteDocumentCodec.toPlainText(repo.store['note-fail']!.content),
            equals('Original saved text'),
          );
          expect(
            find.textContaining('Unsaved precious edit', findRichText: true),
            findsOneWidget,
          );

          // Recover repository & tap Retry.
          repo.shouldThrowOnUpdate = false;
          await tester.tap(find.text('Retry'));
          await settleAppFlowyUi(tester);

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
          final repo = ControllableNotesTestRepo();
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
          await settleAppFlowyUi(tester);

          await tester.tap(find.text('Unchanged Note'));
          await settleAppFlowyUi(tester);
          await tester.tap(find.text('Edit text'));
          await settleAppFlowyUi(tester);
          await tester.tap(find.text('Finish editing'));
          await settleAppFlowyUi(tester);
          expect(repo.updateCalls, 0);

          // Edit and immediately revert back to exact saved body before 600ms
          // fires.
          await tester.tap(find.text('Edit text'));
          await settleAppFlowyUi(tester);
          await replaceAppFlowyBody(tester, 'Temporary change');
          await replaceAppFlowyBody(tester, 'Exact initial body');
          await tester.pump(const Duration(milliseconds: 700));
          await settleAppFlowyUi(tester);

          expect(repo.updateCalls, 0);
          expect(find.text('Saved'), findsOneWidget);
          expect(tester.takeException(), isNull);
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
            await settleAppFlowyUi(tester);

            await tester.tap(find.text('Metadata Shield'));
            await settleAppFlowyUi(tester);
            await tester.tap(find.text('Edit text'));
            await settleAppFlowyUi(tester);
            await replaceAppFlowyBody(tester, 'Updated body keeping metadata');
            await tester.pump(const Duration(milliseconds: 700));
            await settleAppFlowyUi(tester);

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
    },
  );
}
