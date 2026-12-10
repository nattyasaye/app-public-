import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/sqlite_test_helper.dart';

class _RenameFolderRepoSpy implements INotesFolderRepository {
  final DriftNotesRepository _inner;
  Completer<void>? renameFolderGate;
  Object? injectedRenameError;
  int renameFolderCallCount = 0;

  _RenameFolderRepoSpy(this._inner);

  @override
  Future<NoteFolderEntity> renameFolder({
    required String folderId,
    required String newName,
  }) async {
    renameFolderCallCount++;
    final gate = renameFolderGate;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    if (injectedRenameError != null) {
      throw injectedRenameError!;
    }
    return _inner.renameFolder(folderId: folderId, newName: newName);
  }

  @override
  Future<NoteFolderEntity> createFolder({
    String? id,
    required String name,
    String? parentId,
    int? sortOrder,
  }) =>
      _inner.createFolder(
        id: id,
        name: name,
        parentId: parentId,
        sortOrder: sortOrder,
      );

  @override
  Future<NoteEntity> assignNoteToFolder({
    required String noteId,
    required String folderId,
  }) =>
      _inner.assignNoteToFolder(noteId: noteId, folderId: folderId);

  @override
  Future<void> deleteFolder(
    String folderId, {
    String? reassignNotesToFolderId,
  }) =>
      _inner.deleteFolder(
        folderId,
        reassignNotesToFolderId: reassignNotesToFolderId,
      );

  @override
  Future<NoteFolderEntity?> getFolderById(String id) =>
      _inner.getFolderById(id);

  @override
  Future<List<NoteFolderEntity>> getFolders() => _inner.getFolders();

  @override
  Future<List<NoteEntity>> getNotesInFolder(
    String folderId, {
    bool includeSubfolders = false,
    bool includeArchived = false,
    bool includeTrashed = false,
  }) =>
      _inner.getNotesInFolder(
        folderId,
        includeSubfolders: includeSubfolders,
        includeArchived: includeArchived,
        includeTrashed: includeTrashed,
      );

  @override
  Future<NoteFolderEntity> moveFolder({
    required String folderId,
    required String? newParentId,
  }) =>
      _inner.moveFolder(folderId: folderId, newParentId: newParentId);
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.3.2 — Folder Rename Workflow', () {
    late AppDatabase db;
    late DriftNotesRepository repo;
    late NotesController controller;
    late DateTime fakeNow;

    Future<void> setViewport(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    Future<void> pumpNotesView(
      WidgetTester tester, {
      NotesController? customController,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.light,
          home: NotesView(controller: customController ?? controller),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> teardownTree(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 120));
    }

    Finder editorTitleFieldFinder() {
      return find.byWidgetPredicate(
        (Widget w) =>
            w is TextField && w.decoration?.hintText == 'Note title...',
      );
    }

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.ensureInitialized();
      repo = DriftNotesRepository(db);
      fakeNow = DateTime.utc(2026, 12, 8, 12, 0);
      controller = NotesController(
        repository: repo,
        folderRepository: repo,
        loadRecentOpenedIds: () async {
          final raw = await db.readAppSetting(
            NotesController.recentOpenedIdsCacheKey,
          );
          if (raw == null || raw.trim().isEmpty) return const <String>[];
          final decoded = jsonDecode(raw);
          if (decoded is! List) return const <String>[];
          return decoded.whereType<String>().toList(growable: false);
        },
        saveRecentOpenedIds: (ids) async {
          await db.writeAppSetting(
            NotesController.recentOpenedIdsCacheKey,
            jsonEncode(ids),
          );
        },
        nowUtcProvider: () => fakeNow,
      );
    });

    tearDown(() async {
      controller.dispose();
      await db.close();
    });

    testWidgets(
        '1. Mobile bottom sheet exposes Rename Folder alongside quick actions',
        (tester) async {
      await setViewport(tester, const Size(390, 844));
      final custom = await repo.createFolder(
        id: 'f-mobile',
        name: 'Mobile Folder',
        sortOrder: 10,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
      );
      await tester.pumpAndSettle();

      final actionsFinder = find.byKey(
        NotesWorkspaceNavPanel.folderActionsKey(custom.id),
      );
      await tester.ensureVisible(actionsFinder);
      await tester.pumpAndSettle();
      await tester.tap(actionsFinder);
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderActionsSheetKey),
        findsOneWidget,
      );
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

      final renameTileSize = tester.getSize(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      expect(renameTileSize.height, greaterThanOrEqualTo(48.0));
      await teardownTree(tester);
    });

    testWidgets(
        '2. Wide-screen popup menu exposes Rename Folder and Move Folder alongside quick actions',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final custom = await repo.createFolder(
        id: 'f-wide',
        name: 'Wide Folder',
        sortOrder: 10,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(custom.id)),
      );
      await tester.pumpAndSettle();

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
      await teardownTree(tester);
    });

    testWidgets('3. Rename dialog prepopulates current folder name',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final custom = await repo.createFolder(
        id: 'f-prepop',
        name: 'Roadmap Q4',
        sortOrder: 10,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(custom.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogKey),
        findsOneWidget,
      );
      final field = tester.widget<TextFormField>(
        find.descendant(
          of: find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
          matching: find.byType(TextFormField),
        ),
      );
      expect(field.controller?.text, 'Roadmap Q4');
      await teardownTree(tester);
    });

    testWidgets(
        '4. Successful rename trims whitespace, refreshes UI, and preserves open editor state',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final custom = await repo.createFolder(
        id: 'f-open-edit',
        name: 'Drafts',
        sortOrder: 10,
      );
      await repo.createNote(
        NoteEntity(
          id: 'note-open',
          title: 'Active Draft',
          content: 'Original body text',
          folderId: custom.id,
        ),
      );
      await controller.loadNotes();
      controller.selectFolderDestination(custom.id);
      await pumpNotesView(tester);

      // Open note and make an unsaved in-memory edit before renaming folder.
      await tester.tap(find.text('Active Draft'));
      await tester.pumpAndSettle();
      await tester.enterText(
        editorTitleFieldFinder(),
        'Unsaved Edited Title',
      );
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(custom.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        '  Active Specs  ',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogKey),
        findsNothing,
      );
      expect(controller.getFolderById(custom.id)?.name, 'Active Specs');
      expect(find.text('Active Specs'), findsAtLeastNWidgets(2));
      expect(
        find.textContaining('1 note · Active Specs'),
        findsAtLeastNWidgets(1),
      );
      // Unsaved editor title remains intact across the folder rename.
      final titleField = tester.widget<TextField>(editorTitleFieldFinder());
      expect(titleField.controller?.text, 'Unsaved Edited Title');
      await teardownTree(tester);
    });

    testWidgets(
        '5 & 6. Rename preserves stable folder ID, parentId, and sibling sortOrder',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final parent = await repo.createFolder(
        id: 'f-parent-keep',
        name: 'Company',
        sortOrder: 10,
      );
      final firstChild = await repo.createFolder(
        id: 'f-child-1',
        name: 'Alpha',
        parentId: parent.id,
        sortOrder: 0,
      );
      final secondChild = await repo.createFolder(
        id: 'f-child-2',
        name: 'Bravo',
        parentId: parent.id,
        sortOrder: 1,
      );
      final thirdChild = await repo.createFolder(
        id: 'f-child-3',
        name: 'Charlie',
        parentId: parent.id,
        sortOrder: 2,
      );
      await controller.loadNotes();
      controller.setFolderExpanded(parent.id, true);
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(secondChild.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        'Zulu',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      final persisted = await repo.getFolderById(secondChild.id);
      expect(persisted, isNotNull);
      expect(persisted!.id, secondChild.id);
      expect(persisted.name, 'Zulu');
      expect(persisted.parentId, parent.id);
      expect(persisted.sortOrder, 1);

      final visibleIds = controller.state.visibleFlattenedFolders
          .map((e) => e.folder.id)
          .toList();
      final idx1 = visibleIds.indexOf(firstChild.id);
      final idx2 = visibleIds.indexOf(secondChild.id);
      final idx3 = visibleIds.indexOf(thirdChild.id);
      expect(idx1, lessThan(idx2));
      expect(idx2, lessThan(idx3));
      await teardownTree(tester);
    });

    testWidgets(
        '7. Child folders remain attached to renamed parent and stay visible',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final parent = await repo.createFolder(
        id: 'f-p-attach',
        name: 'Engineering',
        sortOrder: 10,
      );
      final child = await repo.createFolder(
        id: 'f-c-attach',
        name: 'Backend',
        parentId: parent.id,
        sortOrder: 0,
      );
      final grandchild = await repo.createFolder(
        id: 'f-gc-attach',
        name: 'Migrations',
        parentId: child.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      controller.setFolderExpanded(parent.id, true);
      controller.setFolderExpanded(child.id, true);
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(parent.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        'Platform Eng',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect(controller.getFolderById(child.id)?.parentId, parent.id);
      expect(controller.getFolderById(grandchild.id)?.parentId, child.id);
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(child.id)),
        findsOneWidget,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(grandchild.id)),
        findsOneWidget,
      );
      await teardownTree(tester);
    });

    test('8. Assigned notes (active, archived, trashed) remain intact',
        () async {
      final folder = await repo.createFolder(
        id: 'f-notes-keep',
        name: 'Archive Bucket',
        sortOrder: 10,
      );
      final ts = DateTime.utc(2026, 11, 1, 9, 30);
      await repo.createNote(
        NoteEntity(
          id: 'n-active',
          title: 'Active Note',
          content: 'Active content',
          category: 'reflection',
          folderId: folder.id,
          createdAt: ts,
          updatedAt: ts,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-archived',
          title: 'Archived Note',
          content: 'Archived content',
          category: 'reference',
          folderId: folder.id,
          isArchived: true,
          createdAt: ts,
          updatedAt: ts,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-trashed',
          title: 'Trashed Note',
          content: 'Trashed content',
          category: 'learning',
          folderId: folder.id,
          isTrashed: true,
          createdAt: ts,
          updatedAt: ts,
        ),
      );

      await controller.loadNotes();
      final res = await controller.renameNestedFolder(
        folderId: folder.id,
        newName: 'Permanent Records',
      );
      expect(res.ok, isTrue);

      final allInFolder = await repo.getNotesInFolder(
        folder.id,
        includeArchived: true,
        includeTrashed: true,
      );
      expect(
        allInFolder.map((n) => n.id),
        unorderedEquals(<String>['n-active', 'n-archived', 'n-trashed']),
      );
      for (final n in allInFolder) {
        expect(n.folderId, folder.id);
        expect(n.updatedAt, ts);
      }
      expect(
        allInFolder.firstWhere((n) => n.id == 'n-active').category,
        'reflection',
      );
      expect(
        allInFolder.firstWhere((n) => n.id == 'n-archived').category,
        'reference',
      );
      expect(
        allInFolder.firstWhere((n) => n.id == 'n-trashed').category,
        'learning',
      );
    });

    testWidgets(
        '9. Blank and whitespace names are rejected inline without closing dialog',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final folder = await repo.createFolder(
        id: 'f-blank-guard',
        name: 'Valid Name',
        sortOrder: 10,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(folder.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        '   ',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogKey),
        findsOneWidget,
      );
      expect(find.text('Folder name cannot be empty.'), findsOneWidget);
      final field = tester.widget<TextFormField>(
        find.descendant(
          of: find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
          matching: find.byType(TextFormField),
        ),
      );
      expect(field.controller?.text, '   ');
      expect((await repo.getFolderById(folder.id))?.name, 'Valid Name');
      await teardownTree(tester);
    });

    testWidgets(
        '10. Duplicate sibling and reserved root names are rejected inline without losing input',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final first = await repo.createFolder(
        id: 'f-dup-1',
        name: 'Projects',
        sortOrder: 10,
      );
      final second = await repo.createFolder(
        id: 'f-dup-2',
        name: 'Journal',
        sortOrder: 11,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(second.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        'pRoJeCtS',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogKey),
        findsOneWidget,
      );
      expect(
        find.text('A folder named "pRoJeCtS" already exists in this location.'),
        findsOneWidget,
      );
      expect(controller.state.errorMessage, isNull);

      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        'Favorites',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogKey),
        findsOneWidget,
      );
      expect(
        find.text('"Favorites" is a reserved view name.'),
        findsOneWidget,
      );
      expect((await repo.getFolderById(first.id))?.name, 'Projects');
      expect((await repo.getFolderById(second.id))?.name, 'Journal');
      await teardownTree(tester);
    });

    testWidgets(
        '11. Identical names allowed under different parents and case-only rename succeeds',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final p1 = await repo.createFolder(id: 'f-p1', name: 'P1', sortOrder: 10);
      final p2 = await repo.createFolder(id: 'f-p2', name: 'P2', sortOrder: 11);
      await repo.createFolder(
        id: 'f-p1-specs',
        name: 'Specs',
        parentId: p1.id,
        sortOrder: 0,
      );
      final p2Child = await repo.createFolder(
        id: 'f-p2-notes',
        name: 'notes',
        parentId: p2.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      controller.setFolderExpanded(p2.id, true);
      await pumpNotesView(tester);

      // Rename 'notes' under P2 -> 'Specs' (same name as child under P1).
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(p2Child.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        'Specs',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect((await repo.getFolderById(p2Child.id))?.name, 'Specs');

      // Case-only capitalization change 'Specs' -> 'SPECS' on same folder works.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(p2Child.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        'SPECS',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect((await repo.getFolderById(p2Child.id))?.name, 'SPECS');
      await teardownTree(tester);
    });

    testWidgets('12. Unchanged trimmed name completes safely as a clean no-op',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final folder = await repo.createFolder(
        id: 'f-noop',
        name: 'Research',
        sortOrder: 10,
      );
      final before = (await repo.getFolderById(folder.id))!;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );

      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(folder.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        '  Research  ',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogKey),
        findsNothing,
      );
      final after = (await repo.getFolderById(folder.id))!;
      expect(after.name, 'Research');
      expect(after.updatedAt, before.updatedAt);
      expect(controller.state.errorMessage, isNull);
      await teardownTree(tester);
    });

    testWidgets(
        '13. Built-in system folders omit Rename Folder and block direct rename attempts',
        (tester) async {
      await setViewport(tester, const Size(390, 844));
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
      );
      await tester.pumpAndSettle();

      for (final sysId in BuiltInNoteFolderIds.allIds) {
        final actionsFinder = find.byKey(
          NotesWorkspaceNavPanel.folderActionsKey(sysId),
        );
        await tester.ensureVisible(actionsFinder);
        await tester.tap(actionsFinder);
        await tester.pumpAndSettle();

        expect(
          find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
          findsNothing,
        );
        expect(find.text('Rename Folder'), findsNothing);
        expect(find.text('Built-in folder · protected'), findsOneWidget);

        // Dismiss modal bottom sheet.
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
      }

      final ctrlBlocked = await controller.renameNestedFolder(
        folderId: BuiltInNoteFolderIds.general,
        newName: 'Hijacked',
      );
      expect(ctrlBlocked.ok, isFalse);
      expect(
        ctrlBlocked.errorMessage,
        'Built-in system folder "General" cannot be renamed.',
      );
      expect(
        (await repo.getFolderById(BuiltInNoteFolderIds.general))?.name,
        'General',
      );

      await expectLater(
        () => repo.renameFolder(
          folderId: BuiltInNoteFolderIds.reference,
          newName: 'Changed Ref',
        ),
        throwsStateError,
      );
      expect(
        (await repo.getFolderById(BuiltInNoteFolderIds.reference))?.name,
        'Reference',
      );
      await teardownTree(tester);
    });

    testWidgets(
        '14. Missing folder, injected error, and concurrent submit double-tap behave safely',
        (tester) async {
      final gate = Completer<void>();
      final spyRepo = _RenameFolderRepoSpy(repo)..renameFolderGate = gate;
      final spyController = NotesController(
        repository: repo,
        folderRepository: spyRepo,
        nowUtcProvider: () => fakeNow,
      );
      addTearDown(spyController.dispose);

      await setViewport(tester, const Size(1280, 800));
      final target = await repo.createFolder(
        id: 'f-race',
        name: 'Initial Race',
        sortOrder: 10,
      );
      final missing = await repo.createFolder(
        id: 'f-vanish',
        name: 'Ephemeral',
        sortOrder: 11,
      );
      await spyController.loadNotes();
      await pumpNotesView(tester, customController: spyController);

      // 14a. Concurrent double submit runs renameFolder only once.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(target.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        'Settled Name',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(spyRepo.renameFolderCallCount, 1);

      gate.complete();
      await tester.pumpAndSettle();
      expect(spyRepo.renameFolderCallCount, 1);
      expect((await repo.getFolderById(target.id))?.name, 'Settled Name');

      // 14b. External deletion while dialog is open displays friendly error.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(missing.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      await tester.pumpAndSettle();

      await repo.deleteFolder(missing.id);
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        'Still Trying',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogKey),
        findsOneWidget,
      );
      expect(
        find.text('Folder no longer exists. It may have been deleted.'),
        findsOneWidget,
      );
      expect(spyController.getFolderById(missing.id), isNull);
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogCancelKey),
      );
      await tester.pumpAndSettle();

      // 14c. Injected repository failure displays error cleanly in dialog.
      spyRepo.injectedRenameError = StateError('Injected rename failure');
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(target.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        'Failed Attempt',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogKey),
        findsOneWidget,
      );
      expect(find.textContaining('Injected rename failure'),
          findsAtLeastNWidgets(1));
      expect((await repo.getFolderById(target.id))?.name, 'Settled Name');
      await teardownTree(tester);
    });

    testWidgets(
        '15 & 16. Selection, breadcrumbs, and unrelated expanded folders remain intact',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final p1 = await repo.createFolder(
        id: 'f-p1-tree',
        name: 'Work',
        sortOrder: 10,
      );
      final c1 = await repo.createFolder(
        id: 'f-c1-tree',
        name: 'Quarterly',
        parentId: p1.id,
        sortOrder: 0,
      );
      final unrelated = await repo.createFolder(
        id: 'f-u-parent',
        name: 'Personal',
        sortOrder: 11,
      );
      final unrelatedChild = await repo.createFolder(
        id: 'f-u-child',
        name: 'Reading',
        parentId: unrelated.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      controller.setFolderExpanded(p1.id, true);
      controller.setFolderExpanded(unrelated.id, true);
      controller.selectFolderDestination(c1.id);
      await pumpNotesView(tester);

      expect(find.textContaining('Work / Quarterly'), findsAtLeastNWidgets(1));

      // Rename parent 'Work' -> 'Company' while child 'Quarterly' is selected.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(p1.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        'Company',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect(controller.state.selectedFolderId, c1.id);
      expect(controller.state.isFolderExpanded(p1.id), isTrue);
      expect(controller.state.isFolderExpanded(unrelated.id), isTrue);
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(unrelatedChild.id)),
        findsOneWidget,
      );
      expect(
        find.textContaining('Company / Quarterly'),
        findsAtLeastNWidgets(1),
      );
      await teardownTree(tester);
    });

    testWidgets(
        '17. Root creation, subfolder creation, and New Note Here work alongside Rename Folder',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      await controller.loadNotes();
      await pumpNotesView(tester);

      // Create root folder.
      await tester.tap(find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        'Origin',
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pumpAndSettle();

      final root =
          (await repo.getFolders()).firstWhere((f) => f.name == 'Origin');

      // Rename root folder.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(root.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        'Renamed Root',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      // Create subfolder inside renamed root.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(root.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        'Nested Child',
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pumpAndSettle();

      final child =
          (await repo.getFolders()).firstWhere((f) => f.name == 'Nested Child');
      expect(child.parentId, root.id);

      // Create note inside subfolder via New Note Here.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(child.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(editorTitleFieldFinder(), 'Note After Rename');
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();

      final childNotes = await repo.getNotesInFolder(child.id);
      expect(childNotes.any((n) => n.title == 'Note After Rename'), isTrue);
      await teardownTree(tester);
    });
  });
}
