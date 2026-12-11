import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/notes_folder_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.1 — Workspace Navigation Layout and Quick Access', () {
    testWidgets(
      '1. Quick Access displays all three destinations',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
        expect(find.text('QUICK ACCESS'), findsOneWidget);
        expect(find.text('FOLDERS'), findsOneWidget);
        expect(find.byKey(NotesWorkspaceNavPanel.allNotesKey), findsOneWidget);
        expect(
          find.byKey(NotesWorkspaceNavPanel.favoritesKey),
          findsOneWidget,
        );
        expect(find.byKey(NotesWorkspaceNavPanel.recentKey), findsOneWidget);
        expect(find.text('All Notes'), findsOneWidget);
        expect(find.text('Favorites'), findsOneWidget);
        expect(find.text('Recently Opened'), findsOneWidget);
      }),
    );

    testWidgets(
      '2. All Notes clears conflicting folder and category filters',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final work = await f.repo.createFolder(id: 'f-work', name: 'Work');
        await f.repo.createNote(
          NoteEntity(
            id: 'n-work',
            title: 'Work Spec',
            content: 'Spec body',
            category: 'general',
            folderId: work.id,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-gen',
            title: 'General Idea',
            content: 'Idea body',
            category: 'general',
            folderId: BuiltInNoteFolderIds.general,
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-work')),
        );
        await settleNotesUi(tester);
        expect(f.controller.state.selectedFolderId, 'f-work');
        expect(find.text('Work Spec'), findsOneWidget);
        expect(find.text('General Idea'), findsNothing);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.allNotesKey));
        await settleNotesUi(tester);
        expect(f.controller.state.selectedFolderId, isNull);
        expect(f.controller.state.sectionFilter, 'active');
        expect(f.controller.state.categoryFilter, 'all');
        expect(find.text('Work Spec'), findsOneWidget);
        expect(find.text('General Idea'), findsOneWidget);
      }),
    );

    testWidgets(
      '3. Favorites displays only favorite active notes',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        await f.repo.createNote(
          NoteEntity(
            id: 'n-fav',
            title: 'Starred Note',
            content: 'Fav body',
            isFavorite: true,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-plain',
            title: 'Regular Note',
            content: 'Plain body',
            isFavorite: false,
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
        await settleNotesUi(tester);

        expect(f.controller.state.sectionFilter, 'favorites');
        expect(find.text('Starred Note'), findsOneWidget);
        expect(find.text('Regular Note'), findsNothing);
      }),
    );

    testWidgets(
      '4. Recently Opened displays notes in exact stored open order',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        await f.repo.createNote(
          NoteEntity(
            id: 'n-a',
            title: 'Alpha First',
            content: 'A',
            updatedAt: DateTime.utc(2026, 1, 1),
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-b',
            title: 'Beta Second',
            content: 'B',
            updatedAt: DateTime.utc(2026, 6, 1),
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-c',
            title: 'Gamma Third',
            content: 'C',
            updatedAt: DateTime.utc(2026, 3, 1),
          ),
        );
        await f.controller.loadNotes();
        await f.controller.recordNoteOpened('n-b');
        await f.controller.recordNoteOpened('n-c');
        await f.controller.recordNoteOpened('n-a');
        await f.pumpNotesView(tester);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.recentKey));
        await settleNotesUi(tester);

        expect(
          f.controller.state.filteredNotes.map((n) => n.id),
          ['n-a', 'n-c', 'n-b'],
        );
        final yAlpha = tester.getTopLeft(find.text('Alpha First')).dy;
        final yGamma = tester.getTopLeft(find.text('Gamma Third')).dy;
        final yBeta = tester.getTopLeft(find.text('Beta Second')).dy;
        expect(yAlpha, lessThan(yGamma));
        expect(yGamma, lessThan(yBeta));
      }),
    );

    testWidgets(
      '5. Switching destinations updates visible note list cleanly',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        await f.repo.createNote(
          NoteEntity(
            id: 'n-1',
            title: 'Fav Only',
            content: 'A',
            isFavorite: true,
          ),
        );
        await f.repo.createNote(
          NoteEntity(id: 'n-2', title: 'Recent Only', content: 'B'),
        );
        await f.controller.loadNotes();
        await f.controller.recordNoteOpened('n-2');
        await f.pumpNotesView(tester);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
        await settleNotesUi(tester);
        expect(find.text('Fav Only'), findsOneWidget);
        expect(find.text('Recent Only'), findsNothing);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.recentKey));
        await settleNotesUi(tester);
        expect(find.text('Recent Only'), findsOneWidget);
        expect(find.text('Fav Only'), findsNothing);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.allNotesKey));
        await settleNotesUi(tester);
        expect(find.text('Fav Only'), findsOneWidget);
        expect(find.text('Recent Only'), findsOneWidget);
      }),
    );

    testWidgets(
      '6. Switching destinations flushes and preserves unsaved edits',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        await f.repo.createNote(
          NoteEntity(
            id: 'n-edit',
            title: 'Initial Title',
            content: 'Body text',
            category: 'general',
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(find.text('Initial Title'));
        await settleNotesUi(tester);

        // Edit title without waiting for debounce timer.
        final titleField = find.byType(TextField).last;
        await tester.enterText(titleField, 'Updated Before Nav Switch');
        await tester.pump(const Duration(milliseconds: 50));

        // Switch Quick Access destination immediately.
        await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
        await settleNotesUi(tester);

        final persisted = await f.repo.getNoteById('n-edit');
        expect(persisted!.title, 'Updated Before Nav Switch');
      }),
    );

    testWidgets(
      '7. Mobile navigation opens and closes via drawer controls',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(360, 780));
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        // Drawer is closed by default on phones (<600dp).
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
        expect(
          find.byKey(NotesWorkspaceNavPanel.closeButtonKey),
          findsOneWidget,
        );

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.closeButtonKey));
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
      }),
    );

    testWidgets(
      '8. Selecting a mobile destination closes the drawer',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(360, 780));
        await f.repo.createNote(
          NoteEntity(
            id: 'n-fav',
            title: 'Mobile Favorite',
            content: 'Fav',
            isFavorite: true,
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
        await settleNotesUi(tester);

        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
        expect(f.controller.state.sectionFilter, 'favorites');
        expect(find.text('Mobile Favorite'), findsOneWidget);
      }),
    );

    testWidgets(
      '9. Wide layout displays inline sidebar at ~248dp width',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        final panelFinder = find.byKey(NotesWorkspaceNavPanel.panelKey);
        expect(panelFinder, findsOneWidget);
        final width = tester.getSize(panelFinder).width;
        expect(width, greaterThanOrEqualTo(240.0));
        expect(width, lessThanOrEqualTo(260.0));
      }),
    );

    testWidgets(
      '10. Wide sidebar collapses and expands on toggle tap',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        final toggle = find.byKey(
          const ValueKey<String>('notes_nav_toggle_btn'),
        );
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);

        await tester.tap(toggle);
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);

        await tester.tap(toggle);
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
      }),
    );

    testWidgets(
      '11. Navigation state stays consistent after folder selection',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final parent = await f.repo.createFolder(id: 'f-p', name: 'Projects');
        final child = await f.repo.createFolder(
          id: 'f-c',
          name: 'Android',
          parentId: parent.id,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-android',
            title: 'Compose Notes',
            content: 'Body',
            folderId: child.id,
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
        await settleNotesUi(tester);
        expect(f.controller.state.sectionFilter, 'favorites');

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p')),
        );
        await settleNotesUi(tester);
        expect(f.controller.state.sectionFilter, 'favorites');

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-c')),
        );
        await settleNotesUi(tester);
        expect(f.controller.state.selectedFolderId, 'f-c');
        expect(f.controller.state.sectionFilter, 'active');
        expect(find.text('Compose Notes'), findsOneWidget);
      }),
    );

    testWidgets(
      '12. Empty states show appropriate messages per destination',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        await f.repo.createFolder(id: 'f-empty', name: 'Quiet Folder');
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
        await settleNotesUi(tester);
        expect(find.text('No favorite notes yet'), findsOneWidget);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.recentKey));
        await settleNotesUi(tester);
        expect(find.text('No recently opened notes yet'), findsOneWidget);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-empty')),
        );
        await settleNotesUi(tester);
        expect(find.text('No notes in Quiet Folder'), findsOneWidget);
      }),
    );

    testWidgets(
      '13. Mobile note editor navigation & back remain intact',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(360, 780));
        await f.repo.createNote(
          NoteEntity(
            id: 'n-mob',
            title: 'Full Width Note',
            content: 'Mobile body',
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(find.text('Full Width Note'));
        await settleNotesUi(tester);

        // Editor route opens full width (360dp) without sidebar consuming width.
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
        final editorScaffoldWidth =
            tester.getSize(find.byType(Scaffold).last).width;
        expect(editorScaffoldWidth, 360.0);

        // Recorded into Stage 3D.1 Recently Opened history automatically.
        expect(f.controller.state.recentlyOpenedNoteIds, ['n-mob']);

        // Back returns cleanly to NotesView.
        await tester.pageBack();
        await settleNotesUi(tester);
        expect(find.byType(NotesView), findsOneWidget);
      }),
    );

    testWidgets(
      '14. Navigation rows and toggle satisfy 48dp touch targets',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(360, 780));
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        final toggleSize = tester.getSize(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        expect(toggleSize.width, greaterThanOrEqualTo(48.0));
        expect(toggleSize.height, greaterThanOrEqualTo(48.0));

        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await settleNotesUi(tester);

        for (final key in [
          NotesWorkspaceNavPanel.closeButtonKey,
          NotesWorkspaceNavPanel.allNotesKey,
          NotesWorkspaceNavPanel.favoritesKey,
          NotesWorkspaceNavPanel.recentKey,
          NotesWorkspaceNavPanel.folderItemKey(BuiltInNoteFolderIds.general),
        ]) {
          final size = tester.getSize(find.byKey(key));
          expect(size.height, greaterThanOrEqualTo(48.0));
        }
      }),
    );
  });
}
