import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/notes_folder_test_harness.dart';
import 'support/sqlite_test_helper.dart';

Finder _editorTitleFieldFinder() {
  return find.byWidgetPredicate(
    (Widget w) => w is TextField && w.decoration?.hintText == 'Note title...',
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.4.1 — Folder Navigation Polish', () {
    testWidgets(
      '8. Long nested folder names do not push folder context actions outside available width',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final l1 = await f.repo.createFolder(
          id: 'f-long-1',
          name: 'Level One Long Name',
          sortOrder: 10,
        );
        final l2 = await f.repo.createFolder(
          id: 'f-long-2',
          name: 'Level Two Long Name',
          parentId: l1.id,
          sortOrder: 0,
        );
        final l3 = await f.repo.createFolder(
          id: 'f-long-3',
          name:
              'Extremely Long Nested Folder Name Designed To Test Ellipsis And Action Trigger Visibility',
          parentId: l2.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(l3.id);
        await f.pumpNotesView(tester);

        expect(tester.takeException(), isNull);
        final panelRect = tester.getRect(
          find.byKey(NotesWorkspaceNavPanel.panelKey),
        );
        final actionsFinder = find.byKey(
          NotesWorkspaceNavPanel.folderActionsKey(l3.id),
        );
        expect(actionsFinder, findsOneWidget);
        final actionsRect = tester.getRect(actionsFinder);
        expect(actionsRect.right, lessThanOrEqualTo(panelRect.right));
        expect(actionsRect.width, greaterThanOrEqualTo(48.0));
        expect(actionsRect.height, greaterThanOrEqualTo(48.0));

        await tester.tap(actionsFinder);
        await settleNotesUi(tester);
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
          findsOneWidget,
        );
      }),
    );

    testWidgets(
      '9 & 10. Empty folder clearly identifies destination, parent context, and Create First Note saves inside it',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final parent = await f.repo.createFolder(
          id: 'f-empty-parent',
          name: 'Research Hub',
          sortOrder: 10,
        );
        final leaf = await f.repo.createFolder(
          id: 'f-empty-leaf',
          name: 'Field Notes',
          parentId: parent.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(leaf.id);
        await f.pumpNotesView(tester);

        expect(find.byKey(NotesView.folderEmptyStateKey), findsOneWidget);
        expect(find.text('No notes in Field Notes'), findsOneWidget);
        expect(
          find.textContaining(
            'In Research Hub. This folder currently contains no notes.',
          ),
          findsOneWidget,
        );

        final createFirstNote = find.descendant(
          of: find.byKey(NotesView.folderEmptyStateKey),
          matching: find.text('Create First Note'),
        );
        expect(createFirstNote, findsOneWidget);
        await tester.tap(createFirstNote);
        await settleNotesUi(tester);

        await tester.enterText(_editorTitleFieldFinder(), 'First Field Note');
        await tester.pump(const Duration(milliseconds: 700));
        await settleNotesUi(tester);

        final saved = f.controller.state.notes
            .where((n) => n.title == 'First Field Note')
            .toList();
        expect(saved.length, 1);
        expect(saved.single.folderId, leaf.id);
      }),
    );

    testWidgets(
      '11. Child folders remain discoverable and directly navigable inside an empty parent folder',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final parent = await f.repo.createFolder(
          id: 'f-disc-parent',
          name: 'Design System',
          sortOrder: 10,
        );
        final child = await f.repo.createFolder(
          id: 'f-disc-child',
          name: 'Typography',
          parentId: parent.id,
          sortOrder: 0,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-disc-typo',
            title: 'Type Scale Spec',
            content: NoteDocumentCodec.fromPlainText('Scale body'),
            folderId: child.id,
          ),
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(parent.id);
        await f.pumpNotesView(tester);

        expect(find.byKey(NotesView.folderEmptyStateKey), findsOneWidget);
        expect(find.text('No notes in Design System'), findsOneWidget);
        expect(find.text('Subfolders in Design System (1)'), findsOneWidget);

        final childCardFinder = find.byKey(
          NotesView.folderEmptyChildFolderKey(child.id),
        );
        expect(childCardFinder, findsOneWidget);
        expect(find.text('1 note'), findsWidgets);

        await tester.ensureVisible(childCardFinder);
        await settleNotesUi(tester);
        await tester.tap(childCardFinder);
        await settleNotesUi(tester);
        expect(f.controller.state.selectedFolderId, child.id);
        expect(find.text('Type Scale Spec'), findsWidgets);
      }),
    );

    testWidgets(
      '12. Empty search/filter results remain distinguishable from empty folder state',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final folder = await f.repo.createFolder(
          id: 'f-search-empty',
          name: 'Guides',
          sortOrder: 10,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-guide-1',
            title: 'Onboarding Checklist',
            content: NoteDocumentCodec.fromPlainText('Steps here'),
            folderId: folder.id,
          ),
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(folder.id);
        await f.pumpNotesView(tester);

        f.controller.setSearchQuery('nonexistent-xyz');
        await settleNotesUi(tester);

        expect(find.byKey(NotesView.folderEmptyStateKey), findsNothing);
        expect(find.text('No notes match "nonexistent-xyz"'), findsOneWidget);
        expect(
          find.textContaining('No matching notes in "Guides"'),
          findsOneWidget,
        );
        expect(find.text('Clear filters'), findsWidgets);

        await tester.tap(find.text('Clear filters').last);
        await settleNotesUi(tester);
        expect(f.controller.state.searchQuery, '');
        expect(f.controller.state.selectedFolderId, folder.id);
        expect(find.text('Onboarding Checklist'), findsWidgets);
      }),
    );

    testWidgets(
      '19. Recently Opened and Favorites continue working alongside folder and breadcrumb navigation',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final folder = await f.repo.createFolder(
          id: 'f-qa-folder',
          name: 'Journal',
          sortOrder: 10,
        );
        final favNote = await f.repo.createNote(
          NoteEntity(
            id: 'n-qa-fav',
            title: 'Key Takeaways',
            content: NoteDocumentCodec.fromPlainText('Important points'),
            folderId: folder.id,
            isFavorite: true,
          ),
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(folder.id);
        await f.pumpNotesView(tester);

        await tester.tap(find.text('Key Takeaways').last);
        await settleNotesUi(tester);
        await f.controller.recordNoteOpened(favNote.id);
        await settleNotesUi(tester);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
        await settleNotesUi(tester);
        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);
        expect(find.text('Key Takeaways'), findsWidgets);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.recentKey));
        await settleNotesUi(tester);
        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);
        expect(find.text('Key Takeaways'), findsWidgets);

        // Returning to folder restores breadcrumbs cleanly.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(folder.id)),
        );
        await settleNotesUi(tester);
        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);
      }),
    );
  });
}
