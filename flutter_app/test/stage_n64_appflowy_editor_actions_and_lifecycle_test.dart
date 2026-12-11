import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/services/export/note_markdown_io_service.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';

import 'support/appflowy_persistence_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group(
    'Stage N6.4 — AppFlowy Persistence, Autosave & Lifecycle Integrity',
    () {
      testWidgets(
        '6 & 7. Switching notes and starting a new note in wide layout flush pending edits before loading target',
        (WidgetTester tester) async {
          tester.view.physicalSize = const Size(1280, 820);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final repo = ControllableNotesTestRepo();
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
          await settleAppFlowyUi(tester);

          // Select Note Alpha, edit without waiting 600ms, immediately tap
          // Note Beta.
          await tester.tap(find.text('Note Alpha').first);
          await settleAppFlowyUi(tester);
          await tester.tap(find.text('Edit text'));
          await settleAppFlowyUi(tester);
          await replaceAppFlowyBody(tester, 'Alpha flushed before switch');

          await tester.tap(find.text('Note Beta').first);
          await settleAppFlowyUi(tester);

          expect(
            NoteDocumentCodec.toPlainText(repo.store['note-a']!.content),
            equals('Alpha flushed before switch'),
          );

          // Now edit Note Beta without waiting 600ms and tap New Note.
          await tester.tap(find.text('Edit text'));
          await settleAppFlowyUi(tester);
          await replaceAppFlowyBody(tester, 'Beta flushed before new note');

          await tester.tap(find.text('New Note'));
          await settleAppFlowyUi(tester);

          expect(
            NoteDocumentCodec.toPlainText(repo.store['note-b']!.content),
            equals('Beta flushed before new note'),
          );
          expect(tester.takeException(), isNull);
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

          final repo = ControllableNotesTestRepo();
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
          await settleAppFlowyUi(tester);

          await tester.tap(find.text('Actions Note').first);
          await settleAppFlowyUi(tester);
          await tester.tap(find.text('Edit text'));
          await settleAppFlowyUi(tester);

          // 9a. Edit and export Markdown immediately -> exported share contains
          // latest text.
          await replaceAppFlowyBody(tester, 'Exported latest paragraph');
          await tester.tap(find.byTooltip('Export / Share Markdown (.md)'));
          await settleAppFlowyUi(tester);
          expect(exportedNote, isNotNull);
          expect(
            NoteDocumentCodec.toPlainText(exportedNote!.content),
            equals('Exported latest paragraph'),
          );
          expect(
            NoteDocumentCodec.toPlainText(repo.store['note-ops']!.content),
            equals('Exported latest paragraph'),
          );

          // 9b. Edit and Archive -> pending edit persisted before moving to
          // archive.
          await replaceAppFlowyBody(tester, 'Archived with latest paragraph');
          await tester.tap(find.byTooltip('Archive note'));
          await settleAppFlowyUi(tester);
          expect(repo.store['note-ops']!.isArchived, isTrue);
          expect(
            NoteDocumentCodec.toPlainText(repo.store['note-ops']!.content),
            equals('Archived with latest paragraph'),
          );

          // Unarchive & re-open, edit and Trash -> pending edit preserved in
          // Trash.
          await controller.toggleArchive('note-ops');
          await settleAppFlowyUi(tester);
          await tester.tap(find.text('Actions Note').first);
          await settleAppFlowyUi(tester);
          await tester.tap(find.text('Edit text'));
          await settleAppFlowyUi(tester);
          await replaceAppFlowyBody(tester, 'Trashed with latest paragraph');
          await tester.tap(find.byTooltip('Move to Trash'));
          await settleAppFlowyUi(tester);
          expect(repo.store['note-ops']!.isTrashed, isTrue);
          expect(
            NoteDocumentCodec.toPlainText(repo.store['note-ops']!.content),
            equals('Trashed with latest paragraph'),
          );

          // Switch to Trash and delete permanently -> zero resurrection /
          // errors.
          final trashChip = find.text('Trash').first;
          await tester.ensureVisible(trashChip);
          await settleAppFlowyUi(tester);
          await tester.tap(trashChip);
          await settleAppFlowyUi(tester);
          await tester.tap(find.text('Empty Trash'));
          await settleAppFlowyUi(tester);
          await tester.tap(find.widgetWithText(FilledButton, 'Empty Trash'));
          await settleAppFlowyUi(tester);
          expect(repo.store.containsKey('note-ops'), isFalse);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        '10. AppLifecycleState transitions (inactive, hidden, paused, detached) and dispose flush pending edits cleanly',
        (WidgetTester tester) async {
          final repo = ControllableNotesTestRepo();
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
          await settleAppFlowyUi(tester);

          await tester.tap(find.text('Lifecycle Note'));
          await settleAppFlowyUi(tester);
          await tester.tap(find.text('Edit text'));
          await settleAppFlowyUi(tester);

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
            await replaceAppFlowyBody(tester, targetText);
            tester.binding.handleAppLifecycleStateChanged(lifecycle);
            await settleAppFlowyUi(tester);
            expect(
              NoteDocumentCodec.toPlainText(
                repo.store['note-lifecycle']!.content,
              ),
              equals(targetText),
            );
          }

          // Re-enable frame scheduling after `detached` so pumpWidget unmounts
          // the tree and runs dispose(). `resumed` does not flush pending
          // edits.
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pump();

          // Finally edit and dispose widget tree without waiting 600ms ->
          // dispose flushes.
          await replaceAppFlowyBody(tester, 'Saved on widget dispose');
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 50));

          expect(
            NoteDocumentCodec.toPlainText(
              repo.store['note-lifecycle']!.content,
            ),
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

          final repo = ControllableNotesTestRepo();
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
          await settleAppFlowyUi(tester);

          // Switch repeatedly across notes.
          for (var i = 0; i < 4; i++) {
            await tester.tap(find.text('First Long Note').first);
            await settleAppFlowyUi(tester);
            await tester.tap(find.text('Second Note').first);
            await settleAppFlowyUi(tester);
          }
          await tester.tap(find.text('First Long Note').first);
          await settleAppFlowyUi(tester);

          // Scroll in read mode, switch to edit, make 1 edit -> should write
          // once (no duplicate listeners).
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
          await settleAppFlowyUi(tester);
          expect(scrollable.controller!.offset, closeTo(40, 1));

          await replaceAppFlowyBody(
            tester,
            'Single clean write after switches',
          );
          await tester.pump(const Duration(milliseconds: 700));
          await settleAppFlowyUi(tester);

          expect(repo.updateCalls, 1);
          expect(
            NoteDocumentCodec.toPlainText(repo.store['note-1']!.content),
            equals('Single clean write after switches'),
          );
          expect(tester.takeException(), isNull);
        },
      );
    },
  );
}
