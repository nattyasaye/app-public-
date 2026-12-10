import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/notes_folder_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.3.1 — Folder Quick Actions and Workflows', () {
    Finder editorTitleFieldFinder() {
      return find.byWidgetPredicate(
        (Widget w) =>
            w is TextField && w.decoration?.hintText == 'Note title...',
      );
    }

    testWidgets(
      '7. New Note Here assigns target folderId and displays note inside folder',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final work = await f.repo.createFolder(
          id: 'f-work',
          name: 'Work',
          sortOrder: 10,
        );
        final specs = await f.repo.createFolder(
          id: 'f-specs',
          name: 'Specs',
          parentId: work.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        f.controller.setFolderExpanded(work.id, true);
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(specs.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
        );
        await settleNotesUi(tester);

        expect(f.controller.state.selectedFolderId, specs.id);

        await tester.enterText(editorTitleFieldFinder(), 'API Spec Draft');
        await tester.pump(const Duration(milliseconds: 650));
        await settleNotesUi(tester);

        final allNotes = await f.repo.getNotes(
          includeArchived: true,
          includeTrashed: true,
        );
        final saved =
            allNotes.where((n) => n.title == 'API Spec Draft').toList();
        expect(saved.length, 1);
        expect(saved.first.folderId, specs.id);
        expect(find.text('API Spec Draft'), findsAtLeastNWidgets(1));
      }),
    );

    testWidgets(
      '8. Header New Note and empty-state Create First Note honor selected folderId',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final custom = await f.repo.createFolder(
          id: 'f-journal',
          name: 'Daily Log',
          sortOrder: 10,
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(custom.id);
        await f.pumpNotesView(tester);

        expect(find.text('No notes in Daily Log'), findsOneWidget);
        await tester.tap(find.text('Create First Note'));
        await settleNotesUi(tester);

        await tester.enterText(editorTitleFieldFinder(), 'Morning Entry');
        await tester.pump(const Duration(milliseconds: 650));
        await settleNotesUi(tester);

        // Create second note via wide header 'New Note' while still in Daily Log.
        await tester.tap(find.text('New Note'));
        await settleNotesUi(tester);
        await tester.enterText(editorTitleFieldFinder(), 'Evening Entry');
        await tester.pump(const Duration(milliseconds: 650));
        await settleNotesUi(tester);

        final inFolder = await f.repo.getNotesInFolder(custom.id);
        expect(
          inFolder.map((n) => n.title),
          unorderedEquals(<String>['Morning Entry', 'Evening Entry']),
        );
      }),
    );

    testWidgets(
      '9. Blank-note workflow and autosave do not create duplicate notes on repeated New Note Here',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final target = await f.repo.createFolder(
          id: 'f-ideas',
          name: 'Ideas',
          sortOrder: 10,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        // Trigger New Note Here twice without typing anything.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(target.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
        );
        await settleNotesUi(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(target.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
        );
        await settleNotesUi(tester);

        expect((await f.repo.getNotes()).length, 0);

        // Type title and trigger another New Note Here; should update/save cleanly once.
        await tester.enterText(editorTitleFieldFinder(), 'Single Idea');
        await tester.pump(const Duration(milliseconds: 650));
        await settleNotesUi(tester);

        final notes = await f.repo.getNotes();
        expect(notes.length, 1);
        expect(notes.first.title, 'Single Idea');
        expect(notes.first.folderId, target.id);
      }),
    );

    testWidgets(
      '10. Unsaved editor changes flush cleanly before New Note Here changes destination',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final folderA = await f.repo.createFolder(
          id: 'f-a',
          name: 'Folder A',
          sortOrder: 10,
        );
        final folderB = await f.repo.createFolder(
          id: 'f-b',
          name: 'Folder B',
          sortOrder: 11,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'note-a',
            title: 'Original In A',
            content: 'Body',
            folderId: folderA.id,
          ),
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(folderA.id);
        await f.pumpNotesView(tester);

        await tester.tap(find.text('Original In A'));
        await settleNotesUi(tester);

        // Edit title without waiting for the 600ms debounce timer.
        await tester.enterText(editorTitleFieldFinder(), 'Flushed Before B');
        await tester.pump(const Duration(milliseconds: 50));

        // Trigger New Note Here on Folder B immediately.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(folderB.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
        );
        await settleNotesUi(tester);

        final persistedA = await f.repo.getNoteById('note-a');
        expect(persistedA!.title, 'Flushed Before B');
        expect(persistedA.folderId, folderA.id);
        expect(f.controller.state.selectedFolderId, folderB.id);
      }),
    );

    testWidgets(
      '11. System folders remain protected while supporting New Note Here and New Subfolder',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        // System folder allows creating a subfolder under it.
        await tester.tap(
          find.byKey(
            NotesWorkspaceNavPanel.folderActionsKey(
              BuiltInNoteFolderIds.general,
            ),
          ),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
        );
        await settleNotesUi(tester);
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
          'Inbox Child',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey),
        );
        await settleNotesUi(tester);

        final folders = await f.repo.getFolders();
        final child =
            folders.where((folder) => folder.name == 'Inbox Child').first;
        expect(child.parentId, BuiltInNoteFolderIds.general);
        expect(child.isSystem, isFalse);

        // System folder also supports New Note Here assigning built-in folderId.
        await tester.tap(
          find.byKey(
            NotesWorkspaceNavPanel.folderActionsKey(
              BuiltInNoteFolderIds.learning,
            ),
          ),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
        );
        await settleNotesUi(tester);
        await tester.enterText(editorTitleFieldFinder(), 'Study Topic');
        await tester.pump(const Duration(milliseconds: 650));
        await settleNotesUi(tester);

        final notes = await f.repo.getNotesInFolder(
          BuiltInNoteFolderIds.learning,
        );
        expect(notes.any((n) => n.title == 'Study Topic'), isTrue);

        // Protected system folder still cannot be renamed or deleted.
        final renameResult = await f.controller.renameNestedFolder(
          folderId: BuiltInNoteFolderIds.general,
          newName: 'Renamed General',
        );
        expect(renameResult.ok, isFalse);
        final deleteResult = await f.controller.deleteNestedFolder(
          BuiltInNoteFolderIds.general,
        );
        expect(deleteResult.ok, isFalse);
      }),
    );

    testWidgets(
      '12. Quick actions expose creation, rename, move, and delete on custom folders',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final custom = await f.repo.createFolder(
          id: 'f-scope',
          name: 'Scoped Folder',
          sortOrder: 10,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(custom.id)),
        );
        await settleNotesUi(tester);

        expect(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
          findsOneWidget,
        );
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
          findsOneWidget,
        );
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
          findsOneWidget,
        );
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
          findsOneWidget,
        );
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
          findsOneWidget,
        );
        expect(find.text('Rename Folder'), findsOneWidget);
        expect(find.text('Move Folder'), findsOneWidget);
        expect(find.text('Delete Folder'), findsOneWidget);
        expect(find.text('Delete'), findsNothing);

        // Dismiss popup menu, then check built-in protected folder omits Rename,
        // Move, and Delete.
        await tester.tapAt(const Offset(10, 10));
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(
            NotesWorkspaceNavPanel.folderActionsKey(
              BuiltInNoteFolderIds.general,
            ),
          ),
        );
        await settleNotesUi(tester);
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
          findsOneWidget,
        );
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
          findsOneWidget,
        );
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
          findsNothing,
        );
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
          findsNothing,
        );
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
          findsNothing,
        );
      }),
    );

    testWidgets(
      '13. Mobile drawer bottom sheet and dialog keep drawer usable and complete workflows cleanly',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(390, 844));
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        // Open mobile workspace drawer.
        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);

        // Create root folder from drawer -> dialog closes without breaking drawer.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey),
        );
        await settleNotesUi(tester);
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
          'Mobile Root',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey),
        );
        await settleNotesUi(tester);

        final mobileRoot = (await f.repo.getFolders())
            .where((folder) => folder.name == 'Mobile Root')
            .first;
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(mobileRoot.id)),
          findsOneWidget,
        );

        // Open folder quick actions bottom sheet on mobile.
        final actionsFinder = find.byKey(
          NotesWorkspaceNavPanel.folderActionsKey(mobileRoot.id),
        );
        await tester.ensureVisible(actionsFinder);
        await settleNotesUi(tester);
        await tester.tap(actionsFinder);
        await settleNotesUi(tester);
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderActionsSheetKey),
          findsOneWidget,
        );
        expect(find.text('New Note Here'), findsOneWidget);
        expect(find.text('New Subfolder'), findsOneWidget);
        expect(find.text('Rename Folder'), findsOneWidget);
        expect(find.text('Move Folder'), findsOneWidget);
        expect(find.text('Delete Folder'), findsOneWidget);

        // Tap New Note Here -> closes drawer and opens narrow editor inside folder.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
        );
        await settleNotesUi(tester);

        await tester.enterText(editorTitleFieldFinder(), 'Mobile Folder Note');
        await tester.pump(const Duration(milliseconds: 650));
        await settleNotesUi(tester);

        final inMobileRoot = await f.repo.getNotesInFolder(mobileRoot.id);
        expect(inMobileRoot.length, 1);
        expect(inMobileRoot.first.title, 'Mobile Folder Note');
      }),
    );

    testWidgets(
      '14. Creation trigger, quick-actions button, and action tiles meet 48dp touch targets',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(360, 780));
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await settleNotesUi(tester);

        final newFolderSize = tester.getSize(
          find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey),
        );
        expect(newFolderSize.width, greaterThanOrEqualTo(48.0));
        expect(newFolderSize.height, greaterThanOrEqualTo(48.0));

        final actionsBtnFinder = find.byKey(
          NotesWorkspaceNavPanel.folderActionsKey(BuiltInNoteFolderIds.general),
        );
        final actionsBtnSize = tester.getSize(actionsBtnFinder);
        expect(actionsBtnSize.width, greaterThanOrEqualTo(48.0));
        expect(actionsBtnSize.height, greaterThanOrEqualTo(48.0));

        await tester.tap(actionsBtnFinder);
        await settleNotesUi(tester);

        final newNoteTileSize = tester.getSize(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
        );
        final newSubfolderTileSize = tester.getSize(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
        );
        expect(newNoteTileSize.height, greaterThanOrEqualTo(48.0));
        expect(newSubfolderTileSize.height, greaterThanOrEqualTo(48.0));
      }),
    );
  });
}
