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
      '1. Root folders display correctly with children collapsed',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final work = await f.repo.createFolder(
          id: 'f-work',
          name: 'Work',
          sortOrder: 10,
        );
        await f.repo.createFolder(
          id: 'f-work-child',
          name: 'Specs',
          parentId: work.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        for (final builtInId in BuiltInNoteFolderIds.allIds) {
          expect(
            find.byKey(NotesWorkspaceNavPanel.folderItemKey(builtInId)),
            findsOneWidget,
          );
        }
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-work')),
          findsOneWidget,
        );
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-work-child')),
          findsNothing,
        );
      }),
    );

    testWidgets(
      '2. Nested child folders render beneath their expanded parent',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final projects = await f.repo.createFolder(
          id: 'f-projects',
          name: 'Projects',
          sortOrder: 10,
        );
        await f.repo.createFolder(
          id: 'f-personal',
          name: 'Personal',
          sortOrder: 20,
        );
        await f.repo.createFolder(
          id: 'f-mobile',
          name: 'Mobile Apps',
          parentId: projects.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-mobile')),
          findsNothing,
        );

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-projects')),
        );
        await settleNotesUi(tester);

        final yProjects = tester.getTopLeft(find.text('Projects')).dy;
        final yMobile = tester.getTopLeft(find.text('Mobile Apps')).dy;
        final yPersonal = tester.getTopLeft(find.text('Personal')).dy;
        expect(yProjects, lessThan(yMobile));
        expect(yMobile, lessThan(yPersonal));

        final pKey = NotesWorkspaceNavPanel.folderToggleKey('f-projects');
        final mKey = NotesWorkspaceNavPanel.folderLeafSpacerKey('f-mobile');
        final leadProjects = tester.getTopLeft(find.byKey(pKey)).dx;
        final leadMobile = tester.getTopLeft(find.byKey(mKey)).dx;
        expect(leadMobile, greaterThan(leadProjects));

        final xPersonal = tester.getTopLeft(find.text('Personal')).dx;
        final xMobile = tester.getTopLeft(find.text('Mobile Apps')).dx;
        expect(xMobile, greaterThan(xPersonal));
      }),
    );

    testWidgets(
      '3. Three or more nesting levels render with clear depth',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final d0 = await f.repo.createFolder(
          id: 'f-d0',
          name: 'LevelZero',
          sortOrder: 10,
        );
        final d1 = await f.repo.createFolder(
          id: 'f-d1',
          name: 'LevelOne',
          parentId: d0.id,
          sortOrder: 0,
        );
        final d2 = await f.repo.createFolder(
          id: 'f-d2',
          name: 'LevelTwo',
          parentId: d1.id,
          sortOrder: 0,
        );
        await f.repo.createFolder(
          id: 'f-d3',
          name: 'LevelThree',
          parentId: d2.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-d0')),
        );
        await settleNotesUi(tester);
        expect(find.text('LevelOne'), findsOneWidget);
        expect(find.text('LevelTwo'), findsNothing);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-d1')),
        );
        await settleNotesUi(tester);
        expect(find.text('LevelTwo'), findsOneWidget);
        expect(find.text('LevelThree'), findsNothing);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-d2')),
        );
        await settleNotesUi(tester);
        expect(find.text('LevelThree'), findsOneWidget);

        final k0 = NotesWorkspaceNavPanel.folderToggleKey('f-d0');
        final k1 = NotesWorkspaceNavPanel.folderToggleKey('f-d1');
        final k2 = NotesWorkspaceNavPanel.folderToggleKey('f-d2');
        final k3 = NotesWorkspaceNavPanel.folderLeafSpacerKey('f-d3');
        final lead0 = tester.getTopLeft(find.byKey(k0)).dx;
        final lead1 = tester.getTopLeft(find.byKey(k1)).dx;
        final lead2 = tester.getTopLeft(find.byKey(k2)).dx;
        final lead3 = tester.getTopLeft(find.byKey(k3)).dx;
        expect(lead0, lessThan(lead1));
        expect(lead1, lessThan(lead2));
        expect(lead2, lessThan(lead3));

        final x0 = tester.getTopLeft(find.text('LevelZero')).dx;
        final x1 = tester.getTopLeft(find.text('LevelOne')).dx;
        final x2 = tester.getTopLeft(find.text('LevelTwo')).dx;
        expect(x0, lessThan(x1));
        expect(x1, lessThan(x2));
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-d3')),
          findsNothing,
        );
      }),
    );

    testWidgets(
      '4. Folders without children have no expansion control',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final parent = await f.repo.createFolder(
          id: 'f-parent',
          name: 'Parent',
          sortOrder: 10,
        );
        await f.repo.createFolder(
          id: 'f-leaf-child',
          name: 'LeafChild',
          parentId: parent.id,
          sortOrder: 0,
        );
        await f.repo.createFolder(
          id: 'f-leaf-root',
          name: 'LeafRoot',
          sortOrder: 11,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        expect(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-parent')),
          findsOneWidget,
        );
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-leaf-root')),
          findsNothing,
        );
        expect(
          find.byKey(
            NotesWorkspaceNavPanel.folderToggleKey(
              BuiltInNoteFolderIds.general,
            ),
          ),
          findsNothing,
        );

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-parent')),
        );
        await settleNotesUi(tester);
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-leaf-child')),
          findsNothing,
        );
        expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
      }),
    );

    testWidgets(
      '5. Tapping a chevron expands only its folder',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final p1 = await f.repo.createFolder(
          id: 'f-p1',
          name: 'Work',
          sortOrder: 10,
        );
        await f.repo.createFolder(
          id: 'f-c1',
          name: 'Q4 Roadmap',
          parentId: p1.id,
          sortOrder: 0,
        );
        final p2 = await f.repo.createFolder(
          id: 'f-p2',
          name: 'Home',
          sortOrder: 11,
        );
        await f.repo.createFolder(
          id: 'f-c2',
          name: 'Groceries',
          parentId: p2.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p1')),
        );
        await settleNotesUi(tester);

        expect(f.controller.state.isFolderExpanded('f-p1'), isTrue);
        expect(f.controller.state.isFolderExpanded('f-p2'), isFalse);
        expect(f.controller.state.selectedFolderId, isNull);
        expect(find.text('Q4 Roadmap'), findsOneWidget);
        expect(find.text('Groceries'), findsNothing);
      }),
    );

    testWidgets(
      '6. Tapping a chevron again collapses only its folder',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final p1 = await f.repo.createFolder(
          id: 'f-p1',
          name: 'Work',
          sortOrder: 10,
        );
        await f.repo.createFolder(
          id: 'f-c1',
          name: 'Q4 Roadmap',
          parentId: p1.id,
          sortOrder: 0,
        );
        final p2 = await f.repo.createFolder(
          id: 'f-p2',
          name: 'Home',
          sortOrder: 11,
        );
        await f.repo.createFolder(
          id: 'f-c2',
          name: 'Groceries',
          parentId: p2.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p1')),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p2')),
        );
        await settleNotesUi(tester);

        expect(find.text('Q4 Roadmap'), findsOneWidget);
        expect(find.text('Groceries'), findsOneWidget);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p1')),
        );
        await settleNotesUi(tester);

        expect(f.controller.state.isFolderExpanded('f-p1'), isFalse);
        expect(f.controller.state.isFolderExpanded('f-p2'), isTrue);
        expect(find.text('Q4 Roadmap'), findsNothing);
        expect(find.text('Groceries'), findsOneWidget);
      }),
    );

    testWidgets(
      '7. Multiple folders can remain expanded simultaneously',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final p1 = await f.repo.createFolder(
          id: 'f-a',
          name: 'Branch A',
          sortOrder: 10,
        );
        final p1c = await f.repo.createFolder(
          id: 'f-a1',
          name: 'Sub A1',
          parentId: p1.id,
          sortOrder: 0,
        );
        await f.repo.createFolder(
          id: 'f-a2',
          name: 'Leaf A2',
          parentId: p1c.id,
          sortOrder: 0,
        );
        final p2 = await f.repo.createFolder(
          id: 'f-b',
          name: 'Branch B',
          sortOrder: 11,
        );
        await f.repo.createFolder(
          id: 'f-b1',
          name: 'Sub B1',
          parentId: p2.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-a')),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-a1')),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-b')),
        );
        await settleNotesUi(tester);

        expect(
          f.controller.state.expandedFolderIds,
          <String>{'f-a', 'f-a1', 'f-b'},
        );
        expect(find.text('Sub A1'), findsOneWidget);
        expect(find.text('Leaf A2'), findsOneWidget);
        expect(find.text('Sub B1'), findsOneWidget);
      }),
    );

    test(
      'Pure flattenVisibleTree & deleted expanded folder reconciliation',
      () => withNotesUnitFixture((f) async {
        final d0 = await f.repo.createFolder(
          id: 'f-0',
          name: 'Root',
          sortOrder: 10,
        );
        final d1 = await f.repo.createFolder(
          id: 'f-1',
          name: 'Child',
          parentId: d0.id,
          sortOrder: 0,
        );
        await f.repo.createFolder(
          id: 'f-2',
          name: 'Grandchild',
          parentId: d1.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();

        // Grandchild hidden if parent d0 collapsed even if d1 is in set.
        final partial = NoteFolderTree.flattenVisibleTree(
          f.controller.state.folders,
          const <String>{'f-1'},
        );
        expect(partial.any((e) => e.folder.id == 'f-1'), isFalse);
        expect(partial.any((e) => e.folder.id == 'f-2'), isFalse);

        // Deleting an expanded folder prunes stale IDs cleanly.
        f.controller.selectFolderDestination('f-2');
        expect(
          f.controller.state.expandedFolderIds,
          containsAll(<String>['f-0', 'f-1']),
        );
        final delChild = await f.controller.deleteNestedFolder('f-2');
        expect(delChild.ok, isTrue);
        f.controller.selectFolderDestination('f-1');
        expect(f.controller.state.expandedFolderIds.contains('f-1'), isTrue);
        final delParent = await f.controller.deleteNestedFolder('f-1');
        expect(delParent.ok, isTrue);
        expect(f.controller.state.expandedFolderIds.contains('f-1'), isFalse);
        expect(f.controller.state.selectedFolderId, isNull);
      }),
    );
  });
}
