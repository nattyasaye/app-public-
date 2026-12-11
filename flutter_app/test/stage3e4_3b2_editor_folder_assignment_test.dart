import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';

import 'support/legacy_notes_repository_stub.dart';
import 'support/notes_folder_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.4.3B-2 — Editor Folder Assignment & Draft Preservation', () {
    testWidgets(
      '6, 7, 8, 9 & 10. Editor folder chip is >=48dp interactive, shows nested folder path, opens picker without mutating, moves saved note, and leaves note unchanged on cancel',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(390, 844));
        final work = await f.repo.createFolder(
          id: 'f-work',
          name: 'Work',
          sortOrder: 10,
        );
        final eng = await f.repo.createFolder(
          id: 'f-eng',
          name: 'Engineering',
          parentId: work.id,
          sortOrder: 0,
        );
        final specs = await f.repo.createFolder(
          id: 'f-specs',
          name: 'Specs',
          parentId: eng.id,
          sortOrder: 0,
        );
        final personal = await f.repo.createFolder(
          id: 'f-personal',
          name: 'Personal',
          sortOrder: 20,
        );
        final personalSpecs = await f.repo.createFolder(
          id: 'f-personal-specs',
          name: 'Specs',
          parentId: personal.id,
          sortOrder: 0,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-nested-edit',
            title: 'Protocol Draft',
            content: NoteDocumentCodec.fromMarkdown('Detailed protocol'),
            folderId: specs.id,
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(find.text('Protocol Draft'));
        await settleNotesUi(tester);

        final folderChip = find.byKey(NotesView.noteEditorFolderChipKey);
        expect(folderChip, findsOneWidget);
        expect(tester.getSize(folderChip).height, greaterThanOrEqualTo(48.0));
        expect(tester.getSize(folderChip).width, greaterThanOrEqualTo(48.0));
        // Parent path separates Work / Engineering / Specs vs Personal / Specs.
        expect(find.text('Work / Engineering / Specs'), findsOneWidget);

        // Opening and canceling leaves folderId unchanged.
        await tester.tap(folderChip);
        await settleNotesUi(tester);
        expect(find.byKey(NotesView.noteMoveSheetKey), findsOneWidget);
        expect(
          (await f.repo.getNoteById('n-nested-edit'))?.folderId,
          specs.id,
        );

        await tester.tap(find.byKey(NotesView.noteMoveCancelKey));
        await settleNotesUi(tester);
        expect(find.byKey(NotesView.noteMoveSheetKey), findsNothing);
        expect(
          (await f.repo.getNoteById('n-nested-edit'))?.folderId,
          specs.id,
        );

        // Re-open, pick Personal / Specs, and confirm move.
        await tester.tap(folderChip);
        await settleNotesUi(tester);
        expect(find.byKey(NotesView.noteMoveSheetKey), findsOneWidget);
        final sheetListScrollable = find.descendant(
          of: find.descendant(
            of: find.byKey(NotesView.noteMoveSheetKey),
            matching: find.byType(ListView),
          ),
          matching: find.byType(Scrollable),
        );
        final destOpt = find.byKey(
          NotesView.noteMoveOptionKey(personalSpecs.id),
        );
        await tester.scrollUntilVisible(
          destOpt,
          80.0,
          scrollable: sheetListScrollable,
        );
        await settleNotesUi(tester);
        await tester.ensureVisible(destOpt);
        await settleNotesUi(tester);
        await tester.tap(destOpt);
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
        await settleNotesUi(tester);

        expect(
          (await f.repo.getNoteById('n-nested-edit'))?.folderId,
          personalSpecs.id,
        );
        expect(find.text('Personal / Specs'), findsOneWidget);
      }),
    );

    testWidgets(
      '11, 12 & 13. Unsaved blank draft can choose initial folder without premature save or duplicate notes, preserves default folder, and persists chosen folder on first normal save',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final defaultFolder = await f.repo.createFolder(
          id: 'f-draft-default',
          name: 'Inbox Drafts',
          sortOrder: 10,
        );
        final targetFolder = await f.repo.createFolder(
          id: 'f-draft-target',
          name: 'Archive Prep',
          sortOrder: 20,
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(defaultFolder.id);
        await f.pumpNotesView(tester);

        await tester.tap(find.text('New Note'));
        await settleNotesUi(tester);

        final folderChip = find.byKey(NotesView.noteEditorFolderChipKey);
        expect(folderChip, findsOneWidget);
        expect(find.text('Inbox Drafts'), findsAtLeastNWidgets(1));

        // Open draft picker: default folder is Current and note is not saved.
        await tester.tap(folderChip);
        await settleNotesUi(tester);
        expect(find.byKey(NotesView.noteMoveDialogKey), findsOneWidget);
        expect(find.text('Current location: Inbox Drafts'), findsOneWidget);
        expect(
          await f.repo.getNotes(includeArchived: true, includeTrashed: true),
          isEmpty,
        );

        // Select target folder and confirm. Still zero notes persisted.
        final dialogListScrollable = find.descendant(
          of: find.descendant(
            of: find.byKey(NotesView.noteMoveDialogKey),
            matching: find.byType(ListView),
          ),
          matching: find.byType(Scrollable),
        );
        final targetOpt = find.byKey(
          NotesView.noteMoveOptionKey(targetFolder.id),
        );
        await tester.scrollUntilVisible(
          targetOpt,
          80.0,
          scrollable: dialogListScrollable,
        );
        await settleNotesUi(tester);
        await tester.ensureVisible(targetOpt);
        await settleNotesUi(tester);
        await tester.tap(targetOpt);
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
        await settleNotesUi(tester);

        expect(find.byKey(NotesView.noteMoveDialogKey), findsNothing);
        expect(
          await f.repo.getNotes(includeArchived: true, includeTrashed: true),
          isEmpty,
        );
        expect(
          find.descendant(
            of: folderChip,
            matching: find.text('Archive Prep'),
          ),
          findsOneWidget,
        );

        // Enter title and allow autosave -> single note saved in chosen folder.
        await tester.enterText(
          notesEditorTitleFieldFinder(),
          'Draft With Chosen Folder',
        );
        await tester.pump(const Duration(milliseconds: 700));
        await settleNotesUi(tester);

        final allSaved = await f.repo.getNotes(
          includeArchived: true,
          includeTrashed: true,
        );
        expect(allSaved.length, 1);
        expect(allSaved.first.title, 'Draft With Chosen Folder');
        expect(allSaved.first.folderId, targetFolder.id);
      }),
    );

    testWidgets(
      '14. Editor keeps legacy DropdownButton folder selector when folderRepository is absent',
      (WidgetTester tester) async {
        await setNotesViewport(tester, const Size(390, 844));
        final legacyRepo = LegacyInMemoryNotesRepository();
        legacyRepo.seed(
          NoteEntity(
            id: 'legacy-editor-note',
            title: 'Legacy Editor Note',
            content: 'Body',
            category: 'general',
          ),
        );
        final legacyController = NotesController(repository: legacyRepo);
        addTearDown(legacyController.dispose);
        await legacyController.loadNotes();

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: NotesView(controller: legacyController),
          ),
        );
        await settleNotesUi(tester);
        await tester.tap(find.text('Legacy Editor Note'));
        await settleNotesUi(tester);

        expect(find.byKey(NotesView.noteEditorFolderChipKey), findsNothing);
        expect(find.byType(DropdownButton<String>), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 120));
      },
    );
  });
}
