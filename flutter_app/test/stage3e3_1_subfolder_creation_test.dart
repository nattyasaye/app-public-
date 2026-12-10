import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/notes_folder_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.3.1 — Subfolder Creation and Parent Relationships', () {
    testWidgets(
      '4. Creating a subfolder links parentId, preserves sortOrder, expands parent, and selects child',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final parent = await f.repo.createFolder(
          id: 'f-eng',
          name: 'Engineering',
          sortOrder: 10,
        );
        final firstChild = await f.repo.createFolder(
          id: 'f-eng-api',
          name: 'API',
          parentId: parent.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        // Parent initially collapsed so API child is hidden.
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(firstChild.id)),
          findsNothing,
        );

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(parent.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
        );
        await settleNotesUi(tester);

        expect(find.text('Inside Engineering'), findsOneWidget);
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
          'Architecture',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey),
        );
        await settleNotesUi(tester);

        final folders = await f.repo.getFolders();
        final createdChild = folders
            .where((folder) => folder.name == 'Architecture')
            .firstOrNull;
        expect(createdChild, isNotNull);
        expect(createdChild!.parentId, parent.id);
        expect(createdChild.sortOrder, 1);

        expect(f.controller.state.isFolderExpanded(parent.id), isTrue);
        expect(f.controller.state.selectedFolderId, createdChild.id);
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(firstChild.id)),
          findsOneWidget,
        );
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(createdChild.id)),
          findsOneWidget,
        );
      }),
    );

    testWidgets(
      '5. Same subfolder name is allowed under different parents and rejected under same parent',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final alpha = await f.repo.createFolder(
          id: 'f-alpha',
          name: 'Alpha',
          sortOrder: 10,
        );
        final beta = await f.repo.createFolder(
          id: 'f-beta',
          name: 'Beta',
          sortOrder: 11,
        );
        await f.repo.createFolder(
          id: 'f-alpha-specs',
          name: 'Specs',
          parentId: alpha.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        // Duplicate 'specs' under Alpha fails inline.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(alpha.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
        );
        await settleNotesUi(tester);
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
          'specs',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey),
        );
        await settleNotesUi(tester);
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderDialogKey),
          findsOneWidget,
        );
        expect(
          find.text('A folder named "specs" already exists in this location.'),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDialogCancelKey),
        );
        await settleNotesUi(tester);

        // Same name 'Specs' under Beta succeeds.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(beta.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
        );
        await settleNotesUi(tester);
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
          'Specs',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey),
        );
        await settleNotesUi(tester);

        final folders = await f.repo.getFolders();
        final specsFolders =
            folders.where((folder) => folder.name == 'Specs').toList();
        expect(specsFolders.length, 2);
        expect(
          specsFolders.map((folder) => folder.parentId),
          containsAll(<String?>[alpha.id, beta.id]),
        );
      }),
    );

    testWidgets(
      '6. Creating a subfolder preserves other unrelated expanded folders',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final p1 = await f.repo.createFolder(
          id: 'f-p1',
          name: 'Home',
          sortOrder: 10,
        );
        final c1 = await f.repo.createFolder(
          id: 'f-c1',
          name: 'Repairs',
          parentId: p1.id,
          sortOrder: 0,
        );
        final p2 = await f.repo.createFolder(
          id: 'f-p2',
          name: 'Travel',
          sortOrder: 11,
        );
        await f.controller.loadNotes();
        f.controller.setFolderExpanded(p1.id, true);
        await f.pumpNotesView(tester);

        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(c1.id)),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(p2.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
        );
        await settleNotesUi(tester);
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
          'Flights',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey),
        );
        await settleNotesUi(tester);

        expect(f.controller.state.isFolderExpanded(p1.id), isTrue);
        expect(f.controller.state.isFolderExpanded(p2.id), isTrue);
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(c1.id)),
          findsOneWidget,
        );
      }),
    );

    testWidgets(
      '16. Missing parent deleted externally fails safely without creating orphan folders',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final staleParent = await f.repo.createFolder(
          id: 'f-stale',
          name: 'Ephemeral',
          sortOrder: 10,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(staleParent.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
        );
        await settleNotesUi(tester);

        // Simulate parent deleted externally while dialog is open.
        await f.repo.deleteFolder(staleParent.id);

        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
          'Orphan Candidate',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey),
        );
        await settleNotesUi(tester);

        // Dialog stays open showing clean error; controller resyncs without orphan.
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderDialogKey),
          findsOneWidget,
        );
        expect(
          find.text(
              'Parent folder no longer exists. It may have been deleted.'),
          findsOneWidget,
        );
        expect(f.controller.state.errorMessage, isNull);
        expect(
          (await f.repo.getFolders()).any(
            (folder) => folder.name == 'Orphan Candidate',
          ),
          isFalse,
        );
        expect(f.controller.getFolderById(staleParent.id), isNull);
      }),
    );

    test(
      'Controller rejects self-parent cycle and blank names safely',
      () => withNotesUnitFixture((f) async {
        await f.controller.loadNotes();
        final selfParent = await f.controller.createNestedFolder(
          id: 'f-cycle',
          name: 'Cycle',
          parentId: 'f-cycle',
        );
        expect(selfParent.ok, isFalse);
        expect(selfParent.errorMessage, 'A folder cannot be its own parent.');

        final blank = await f.controller.createNestedFolder(name: '   ');
        expect(blank.ok, isFalse);
        expect(blank.errorMessage, 'Folder name cannot be empty.');
        expect(
          NoteFolderTree.flattenTree(f.controller.state.folders)
              .any((e) => e.folder.id == 'f-cycle'),
          isFalse,
        );
      }),
    );
  });
}
