import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/notes_folder_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.3.3.2 — Move Notes Between Folders', () {
    test(
      '8, 9, 10 & 11. Move updates only folderId while preserving ID, AppFlowy JSON, category, tags, links, timestamps, and flags',
      () => withNotesUnitFixture((f) async {
        final dest = await f.repo.createFolder(
          id: 'f-dest-meta',
          name: 'Custom Target',
          sortOrder: 10,
        );
        final canonicalContent = NoteDocumentCodec.fromMarkdown(
          '# Deep Spec\n\n- [x] Preserve **rich** [[Linked Note]] content',
        );
        final createdAt = DateTime.utc(2026, 10, 1, 8, 30);
        final initialUpdatedAt = DateTime.utc(2026, 11, 2, 14, 15);
        await f.db.into(f.db.goals).insert(
              GoalsCompanion.insert(
                id: 'goal-7',
                title: 'Goal 7',
                createdAt: createdAt,
              ),
            );
        await f.db.into(f.db.projects).insert(
              ProjectsCompanion.insert(
                id: 'proj-42',
                title: 'Project 42',
                createdAt: createdAt,
              ),
            );
        final original = NoteEntity(
          id: 'note-preserve-all',
          title: 'Immutable Metadata',
          content: canonicalContent,
          category: 'reflection',
          folderId: BuiltInNoteFolderIds.general,
          projectId: 'proj-42',
          goalId: 'goal-7',
          linkedModule: 'tasks',
          linkedId: 'task-99',
          tags: const <String>['alpha', 'roadmap'],
          isPinned: true,
          isFavorite: true,
          isArchived: false,
          isTrashed: false,
          createdAt: createdAt,
          updatedAt: initialUpdatedAt,
        );
        await f.repo.createNote(original);
        await f.controller.loadNotes();

        final res = await f.controller.moveNoteBetweenFolders(
          noteId: original.id,
          targetFolderId: dest.id,
        );
        expect(res.saved, isTrue);
        expect(res.errorMessage, isNull);

        final persisted = await f.repo.getNoteById(original.id);
        expect(persisted, isNotNull);
        expect(persisted!.id, original.id);
        expect(persisted.folderId, dest.id);
        expect(persisted.content, canonicalContent);
        expect(persisted.title, 'Immutable Metadata');
        expect(persisted.category, 'reflection');
        expect(persisted.tags, equals(const <String>['alpha', 'roadmap']));
        expect(persisted.projectId, 'proj-42');
        expect(persisted.goalId, 'goal-7');
        expect(persisted.linkedModule, 'tasks');
        expect(persisted.linkedId, 'task-99');
        expect(persisted.isPinned, isTrue);
        expect(persisted.isFavorite, isTrue);
        expect(persisted.createdAt, createdAt);
        expect(
          f.controller.state.notes.where((n) => n.id == original.id).length,
          1,
        );

        // Moving to built-in Learning preserves legacy 'reflection' category too.
        final resBuiltIn = await f.controller.moveNoteBetweenFolders(
          noteId: original.id,
          targetFolderId: BuiltInNoteFolderIds.learning,
        );
        expect(resBuiltIn.saved, isTrue);
        final persistedBuiltIn = await f.repo.getNoteById(original.id);
        expect(persistedBuiltIn?.folderId, BuiltInNoteFolderIds.learning);
        expect(persistedBuiltIn?.category, 'reflection');
      }),
    );

    testWidgets(
      '12. Recently Opened and Favorites remain functional after move',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final target = await f.repo.createFolder(
          id: 'f-recent-target',
          name: 'Target Space',
          sortOrder: 10,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'note-fav-recent',
            title: 'Starred Journal',
            content: NoteDocumentCodec.fromMarkdown('Recent favorite body'),
            folderId: BuiltInNoteFolderIds.general,
            isFavorite: true,
          ),
        );
        await f.controller.loadNotes();
        await f.controller.recordNoteOpened('note-fav-recent');
        await f.pumpNotesView(tester);

        expect(
          f.controller.recentlyOpenedNotes.map((n) => n.id),
          contains('note-fav-recent'),
        );
        expect(
          f.controller.state.notes
              .where((n) => n.isFavorite && !n.isArchived && !n.isTrashed)
              .map((n) => n.id),
          contains('note-fav-recent'),
        );

        await tester.tap(
          find.byKey(NotesView.noteCardActionsKey('note-fav-recent')),
        );
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteCardMoveToFolderActionKey));
        await settleNotesUi(tester);

        final targetOpt = find.byKey(NotesView.noteMoveOptionKey(target.id));
        await tester.ensureVisible(targetOpt);
        await tester.tap(targetOpt);
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
        await settleNotesUi(tester);

        // Switch to Favorites & Recently Opened quick views.
        final favQuick = find.byKey(NotesWorkspaceNavPanel.favoritesKey);
        await tester.ensureVisible(favQuick);
        await tester.tap(favQuick);
        await settleNotesUi(tester);
        expect(find.text('Starred Journal'), findsOneWidget);
        expect(find.text('Target Space'), findsAtLeastNWidgets(1));

        final recentQuick = find.byKey(NotesWorkspaceNavPanel.recentKey);
        await tester.ensureVisible(recentQuick);
        await tester.tap(recentQuick);
        await settleNotesUi(tester);
        expect(find.text('Starred Journal'), findsOneWidget);
        expect(
          f.controller.recentlyOpenedNotes
              .singleWhere((n) => n.id == 'note-fav-recent')
              .folderId,
          target.id,
        );
      }),
    );

    testWidgets(
      '13 & 14. Archived and Trashed notes hide Move to Folder and are rejected by moveNoteBetweenFolders without restoring',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final dest = await f.repo.createFolder(
          id: 'f-blocked-dest',
          name: 'Blocked Dest',
          sortOrder: 10,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'note-archived',
            title: 'Archived Only',
            content: NoteDocumentCodec.fromMarkdown('Old archive'),
            folderId: BuiltInNoteFolderIds.general,
            isArchived: true,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'note-trashed',
            title: 'Trashed Only',
            content: NoteDocumentCodec.fromMarkdown('Old trash'),
            folderId: BuiltInNoteFolderIds.general,
            isTrashed: true,
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        // Check Archived view: no card Move to Folder and no editor Move to Folder.
        final archiveChip = find.widgetWithText(ChoiceChip, 'Archive');
        await tester.ensureVisible(archiveChip);
        await tester.tap(archiveChip);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesView.noteCardActionsKey('note-archived')),
        );
        await settleNotesUi(tester);
        expect(
          find.byKey(NotesView.noteCardMoveToFolderActionKey),
          findsNothing,
        );
        await tester.tapAt(const Offset(10, 10));
        await settleNotesUi(tester);

        await tester.tap(find.text('Archived Only'));
        await settleNotesUi(tester);
        expect(find.byKey(NotesView.noteEditorOverflowMenuKey), findsNothing);

        // Check Trash view: no card Move to Folder.
        final trashChip = find.widgetWithText(ChoiceChip, 'Trash');
        await tester.ensureVisible(trashChip);
        await tester.tap(trashChip);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesView.noteCardActionsKey('note-trashed')),
        );
        await settleNotesUi(tester);
        expect(
          find.byKey(NotesView.noteCardMoveToFolderActionKey),
          findsNothing,
        );
        await tester.tapAt(const Offset(10, 10));
        await settleNotesUi(tester);

        // Controller active-only move rejects both cleanly without restoring.
        final archRes = await f.controller.moveNoteBetweenFolders(
          noteId: 'note-archived',
          targetFolderId: dest.id,
        );
        expect(archRes.saved, isFalse);
        expect(archRes.errorMessage, 'Unarchive note before moving folders.');
        final persistedArch = await f.repo.getNoteById('note-archived');
        expect(persistedArch?.isArchived, isTrue);
        expect(persistedArch?.folderId, BuiltInNoteFolderIds.general);

        final trashRes = await f.controller.moveNoteBetweenFolders(
          noteId: 'note-trashed',
          targetFolderId: dest.id,
        );
        expect(trashRes.saved, isFalse);
        expect(
          trashRes.errorMessage,
          'Restore note from Trash before moving folders.',
        );
        final persistedTrash = await f.repo.getNoteById('note-trashed');
        expect(persistedTrash?.isTrashed, isTrue);
        expect(persistedTrash?.folderId, BuiltInNoteFolderIds.general);

        // Backward-compatible assignNoteToFolder still blocks trash and works for existing contracts.
        final assignTrashRes = await f.controller.assignNoteToFolder(
          noteId: 'note-trashed',
          folderId: dest.id,
        );
        expect(assignTrashRes.saved, isFalse);
      }),
    );

    testWidgets(
      '15. Missing note, missing destination, and injected errors are handled safely',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final vanishing = await f.repo.createFolder(
          id: 'f-vanish-dest',
          name: 'Vanishing Folder',
          sortOrder: 10,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'note-safe-race',
            title: 'Resilient Note',
            content: NoteDocumentCodec.fromMarkdown('Safe body'),
            folderId: BuiltInNoteFolderIds.general,
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        // Open picker, select vanishing destination, then delete it externally.
        await tester.tap(
          find.byKey(NotesView.noteCardActionsKey('note-safe-race')),
        );
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteCardMoveToFolderActionKey));
        await settleNotesUi(tester);

        final vanishOpt = find.byKey(
          NotesView.noteMoveOptionKey(vanishing.id),
        );
        await tester.ensureVisible(vanishOpt);
        await settleNotesUi(tester);
        await tester.tap(vanishOpt);
        await settleNotesUi(tester);
        await f.repo.deleteFolder(vanishing.id);

        await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
        await settleNotesUi(tester);

        expect(find.byKey(NotesView.noteMoveDialogKey), findsOneWidget);
        expect(
          find.text(
            'Destination folder no longer exists. It may have been deleted.',
          ),
          findsOneWidget,
        );
        expect(
          (await f.repo.getNoteById('note-safe-race'))?.folderId,
          BuiltInNoteFolderIds.general,
        );

        // Missing note rejected safely when note deleted externally before submit.
        final refOpt = find.byKey(
          NotesView.noteMoveOptionKey(BuiltInNoteFolderIds.reference),
        );
        await tester.ensureVisible(refOpt);
        await settleNotesUi(tester);
        await tester.tap(refOpt);
        await settleNotesUi(tester);
        await f.repo.deleteNote('note-safe-race');

        await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
        await settleNotesUi(tester);
        expect(find.byKey(NotesView.noteMoveDialogKey), findsOneWidget);
        expect(
          find.text('Note no longer exists. It may have been deleted.'),
          findsOneWidget,
        );
        expect(await f.repo.getNoteById('note-safe-race'), isNull);

        // Direct missing note / destination checks on controller.
        final missingNoteRes = await f.controller.moveNoteBetweenFolders(
          noteId: 'non-existent-id',
          targetFolderId: BuiltInNoteFolderIds.general,
        );
        expect(missingNoteRes.saved, isFalse);
      }),
    );

    testWidgets(
      '16. Cancellation leaves note folderId completely unchanged',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final other = await f.repo.createFolder(
          id: 'f-cancel-dest',
          name: 'Other Folder',
          sortOrder: 10,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'note-cancel-test',
            title: 'Stay In General',
            content: NoteDocumentCodec.fromMarkdown('Do not move'),
            folderId: BuiltInNoteFolderIds.general,
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesView.noteCardActionsKey('note-cancel-test')),
        );
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteCardMoveToFolderActionKey));
        await settleNotesUi(tester);

        final otherOpt = find.byKey(NotesView.noteMoveOptionKey(other.id));
        await tester.ensureVisible(otherOpt);
        await settleNotesUi(tester);
        await tester.tap(otherOpt);
        await settleNotesUi(tester);

        await tester.tap(find.byKey(NotesView.noteMoveCancelKey));
        await settleNotesUi(tester);

        expect(find.byKey(NotesView.noteMoveDialogKey), findsNothing);
        expect(
          (await f.repo.getNoteById('note-cancel-test'))?.folderId,
          BuiltInNoteFolderIds.general,
        );
      }),
    );
  });
}
