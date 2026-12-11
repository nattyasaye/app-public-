import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/notes_folder_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.2 — Nested Folder Navigation and Expand/Collapse', () {
    testWidgets(
      '11. Expansion state survives Quick Access destination changes',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final p = await f.repo.createFolder(
          id: 'f-p',
          name: 'Study',
          sortOrder: 10,
        );
        await f.repo.createFolder(
          id: 'f-c',
          name: 'History',
          parentId: p.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p')),
        );
        await settleNotesUi(tester);
        expect(find.text('History'), findsOneWidget);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
        await settleNotesUi(tester);
        expect(f.controller.state.isFolderExpanded('f-p'), isTrue);
        expect(find.text('History'), findsOneWidget);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.recentKey));
        await settleNotesUi(tester);
        expect(f.controller.state.isFolderExpanded('f-p'), isTrue);
        expect(find.text('History'), findsOneWidget);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.allNotesKey));
        await settleNotesUi(tester);
        expect(f.controller.state.isFolderExpanded('f-p'), isTrue);
        expect(find.text('History'), findsOneWidget);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-c')),
        );
        await settleNotesUi(tester);
        expect(f.controller.state.selectedFolderId, 'f-c');
        expect(f.controller.state.isFolderExpanded('f-p'), isTrue);
      }),
    );

    testWidgets(
      '12. Expansion state survives mobile drawer close and reopen',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(360, 780));
        final p = await f.repo.createFolder(
          id: 'f-mob-p',
          name: 'Travel',
          sortOrder: 10,
        );
        await f.repo.createFolder(
          id: 'f-mob-c',
          name: 'Itinerary',
          parentId: p.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        final navItinerary = find.descendant(
          of: find.byKey(NotesWorkspaceNavPanel.panelKey),
          matching: find.text('Itinerary'),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await settleNotesUi(tester);
        expect(navItinerary, findsNothing);

        // Tapping chevron inside drawer expands folder without closing drawer.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-mob-p')),
        );
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
        expect(navItinerary, findsOneWidget);

        // Close drawer explicitly and reopen.
        await tester.tap(find.byKey(NotesWorkspaceNavPanel.closeButtonKey));
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await settleNotesUi(tester);
        expect(f.controller.state.isFolderExpanded('f-mob-p'), isTrue);
        expect(navItinerary, findsOneWidget);

        // Select nested child -> closes drawer and updates destination.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-mob-c')),
        );
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
        expect(f.controller.state.selectedFolderId, 'f-mob-c');

        // Reopen drawer -> expansion state still preserved.
        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await settleNotesUi(tester);
        expect(navItinerary, findsOneWidget);
      }),
    );

    testWidgets(
      '13. Folder ordering preserves sibling sortOrder',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final parent = await f.repo.createFolder(
          id: 'f-p',
          name: 'BetaParent',
          sortOrder: 20,
        );
        await f.repo.createFolder(
          id: 'f-root-first',
          name: 'ZetaRootFirst',
          sortOrder: 10,
        );
        await f.repo.createFolder(
          id: 'f-c2',
          name: 'AlphaChildSecond',
          parentId: parent.id,
          sortOrder: 20,
        );
        await f.repo.createFolder(
          id: 'f-c1',
          name: 'ZuluChildFirst',
          parentId: parent.id,
          sortOrder: 10,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p')),
        );
        await settleNotesUi(tester);

        final yRootFirst = tester.getTopLeft(find.text('ZetaRootFirst')).dy;
        final yParent = tester.getTopLeft(find.text('BetaParent')).dy;
        final yChild1 = tester.getTopLeft(find.text('ZuluChildFirst')).dy;
        final yChild2 = tester.getTopLeft(find.text('AlphaChildSecond')).dy;
        expect(yRootFirst, lessThan(yParent));
        expect(yParent, lessThan(yChild1));
        expect(yChild1, lessThan(yChild2));
      }),
    );

    testWidgets(
      '16. Quick Access and includeSubfolderNotes=false default remain intact',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final parent = await f.repo.createFolder(
          id: 'f-p',
          name: 'Course',
          sortOrder: 10,
        );
        final child = await f.repo.createFolder(
          id: 'f-c',
          name: 'Lecture 1',
          parentId: parent.id,
          sortOrder: 0,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-parent',
            title: 'Course Syllabus',
            content: 'Parent note',
            folderId: parent.id,
            isFavorite: true,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-child',
            title: 'Lecture Notes',
            content: 'Child note',
            folderId: child.id,
            isFavorite: false,
          ),
        );
        await f.controller.loadNotes();
        await f.controller.recordNoteOpened('n-child');
        await f.pumpNotesView(tester);

        // Select parent -> shows direct parent notes only.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-p')),
        );
        await settleNotesUi(tester);
        expect(f.controller.state.includeSubfolderNotes, isFalse);
        expect(find.text('Course Syllabus'), findsOneWidget);
        expect(find.text('Lecture Notes'), findsNothing);

        // Expand parent and select child -> shows only child note.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p')),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-c')),
        );
        await settleNotesUi(tester);
        expect(find.text('Lecture Notes'), findsOneWidget);
        expect(find.text('Course Syllabus'), findsNothing);

        // Favorites, Recently Opened, and All Notes remain intact.
        await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
        await settleNotesUi(tester);
        expect(find.text('Course Syllabus'), findsOneWidget);
        expect(find.text('Lecture Notes'), findsNothing);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.recentKey));
        await settleNotesUi(tester);
        expect(find.text('Lecture Notes'), findsOneWidget);
        expect(find.text('Course Syllabus'), findsNothing);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.allNotesKey));
        await settleNotesUi(tester);
        expect(find.text('Course Syllabus'), findsOneWidget);
        expect(find.text('Lecture Notes'), findsOneWidget);
      }),
    );

    testWidgets(
      '17. Unsaved editor changes are preserved when navigating to nested '
      'folder',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final parent = await f.repo.createFolder(
          id: 'f-p',
          name: 'Research',
          sortOrder: 10,
        );
        await f.repo.createFolder(
          id: 'f-c',
          name: 'Drafts',
          parentId: parent.id,
          sortOrder: 0,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-unsaved',
            title: 'Initial Nested Test Title',
            content: 'Body',
            folderId: BuiltInNoteFolderIds.general,
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(find.text('Initial Nested Test Title'));
        await settleNotesUi(tester);

        await tester.enterText(
          find.byType(TextField).last,
          'Saved Before Nested Folder Switch',
        );
        await tester.pump(const Duration(milliseconds: 50));

        // Expand parent without losing edits, then select nested child.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p')),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-c')),
        );
        await settleNotesUi(tester);

        final persisted = await f.repo.getNoteById('n-unsaved');
        expect(persisted!.title, 'Saved Before Nested Folder Switch');
        expect(f.controller.state.selectedFolderId, 'f-c');
      }),
    );
  });
}
