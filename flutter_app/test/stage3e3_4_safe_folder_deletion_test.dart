import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/sqlite_test_helper.dart';

class _DeleteFolderRepoSpy implements INotesFolderRepository {
  final DriftNotesRepository _inner;
  Completer<void>? deleteFolderGate;
  Object? injectedDeleteError;
  int deleteFolderCallCount = 0;

  _DeleteFolderRepoSpy(this._inner);

  @override
  Future<void> deleteFolder(
    String folderId, {
    String? reassignNotesToFolderId,
  }) async {
    deleteFolderCallCount++;
    final gate = deleteFolderGate;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    if (injectedDeleteError != null) {
      throw injectedDeleteError!;
    }
    await _inner.deleteFolder(
      folderId,
      reassignNotesToFolderId: reassignNotesToFolderId,
    );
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
  Future<NoteFolderEntity> renameFolder({
    required String folderId,
    required String newName,
  }) =>
      _inner.renameFolder(folderId: folderId, newName: newName);

  @override
  Future<NoteFolderEntity> moveFolder({
    required String folderId,
    required String? newParentId,
  }) =>
      _inner.moveFolder(folderId: folderId, newParentId: newParentId);

  @override
  Future<NoteEntity> assignNoteToFolder({
    required String noteId,
    required String folderId,
  }) =>
      _inner.assignNoteToFolder(noteId: noteId, folderId: folderId);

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
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.3.4 — Safe Folder Deletion', () {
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
        '1. Delete Folder appears on custom folders in mobile bottom sheet '
        'with accessible touch target and existing quick actions intact',
        (tester) async {
      await setViewport(tester, const Size(390, 844));
      final custom = await repo.createFolder(
        id: 'f-mobile-del',
        name: 'Mobile Folder',
        sortOrder: 10,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(find.byTooltip('Open workspace navigation'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(custom.id)),
      );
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
      expect(find.text('Delete Folder'), findsOneWidget);

      final deleteTileSize = tester.getSize(
        find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
      );
      expect(deleteTileSize.height, greaterThanOrEqualTo(48.0));

      await teardownTree(tester);
    });

    testWidgets(
        '2. Delete Folder appears on custom folders in wide-screen contextual '
        'menu while preserving existing folder actions', (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final custom = await repo.createFolder(
        id: 'f-wide-del',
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
      expect(find.text('Delete Folder'), findsOneWidget);

      final menuItemSize = tester.getSize(
        find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
      );
      expect(menuItemSize.height, greaterThanOrEqualTo(48.0));

      await teardownTree(tester);
    });

    testWidgets(
        '3. Built-in protected folders omit Delete Folder and reject deletion '
        'at controller and repository layers', (tester) async {
      await setViewport(tester, const Size(1280, 800));
      await controller.loadNotes();
      await pumpNotesView(tester);

      for (final sysId in BuiltInNoteFolderIds.allIds) {
        final actionsFinder = find.byKey(
          NotesWorkspaceNavPanel.folderActionsKey(sysId),
        );
        await tester.ensureVisible(actionsFinder);
        await tester.tap(actionsFinder);
        await tester.pumpAndSettle();

        expect(
          find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
          findsNothing,
        );
        expect(find.text('Delete Folder'), findsNothing);

        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        final ctrlRes = await controller.deleteNestedFolder(sysId);
        expect(ctrlRes.ok, isFalse);
        expect(ctrlRes.errorMessage, contains('cannot be deleted'));
        expect(await repo.getFolderById(sysId), isNotNull);

        await expectLater(
          () => repo.deleteFolder(sysId),
          throwsStateError,
        );
      }
      await teardownTree(tester);
    });

    testWidgets(
        '4. Folder with one child blocks deletion, displays child count, '
        'offers convenient Move Child Folder action, and has no bypass',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final parent = await repo.createFolder(
        id: 'f-parent-single',
        name: 'ParentOne',
        sortOrder: 10,
      );
      final child = await repo.createFolder(
        id: 'f-child-single',
        name: 'ChildOne',
        parentId: parent.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(parent.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteBlockedDialogKey),
        findsOneWidget,
      );
      expect(find.textContaining('1 child folder'), findsOneWidget);
      expect(find.textContaining('ChildOne'), findsWidgets);
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteConfirmKey),
        findsNothing,
      );
      expect(find.textContaining('Force'), findsNothing);

      // Convenient "Move Child Folder" opens Move Folder dialog for ChildOne.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteBlockedMoveChildKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogKey),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveRootOptionKey),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect((await repo.getFolderById(child.id))?.parentId, isNull);
      expect(await repo.getFolderById(parent.id), isNotNull);
      await teardownTree(tester);
    });

    testWidgets(
        '5. Folder with multiple children blocks deletion, shows count, and '
        'returns to hierarchy without modifying or reparenting children',
        (tester) async {
      await setViewport(tester, const Size(390, 844));
      final parent = await repo.createFolder(
        id: 'f-parent-multi',
        name: 'Company',
        sortOrder: 10,
      );
      final c1 = await repo.createFolder(
        id: 'f-child-1',
        name: 'Engineering',
        parentId: parent.id,
        sortOrder: 0,
      );
      final c2 = await repo.createFolder(
        id: 'f-child-2',
        name: 'Design',
        parentId: parent.id,
        sortOrder: 1,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(find.byTooltip('Open workspace navigation'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(parent.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteBlockedSheetKey),
        findsOneWidget,
      );
      expect(find.textContaining('2 child folders'), findsOneWidget);
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteConfirmKey),
        findsNothing,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteBlockedMoveChildKey),
        findsNothing,
      );

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteBlockedBackKey),
      );
      await tester.pumpAndSettle();

      expect(controller.state.expandedFolderIds, contains(parent.id));
      expect((await repo.getFolderById(c1.id))?.parentId, parent.id);
      expect((await repo.getFolderById(c2.id))?.parentId, parent.id);
      expect(await repo.getFolderById(parent.id), isNotNull);

      final ctrlBlocked = await controller.deleteNestedFolder(parent.id);
      expect(ctrlBlocked.ok, isFalse);
      expect(ctrlBlocked.errorMessage, contains('2 child folders'));
      await teardownTree(tester);
    });

    testWidgets(
        '6, 7 & 10. Wide confirmation dialog defaults to parent folder, '
        'explains notes will not be deleted, and excludes deleted folder',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final parent = await repo.createFolder(
        id: 'f-parent-default',
        name: 'Projects',
        sortOrder: 10,
      );
      final leaf = await repo.createFolder(
        id: 'f-leaf-default',
        name: 'Sprint 9',
        parentId: parent.id,
        sortOrder: 0,
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-parent-def',
          title: 'Sprint Notes',
          content: 'Retro items',
          folderId: leaf.id,
        ),
      );
      await controller.loadNotes();
      controller.selectFolderDestination(leaf.id);
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(leaf.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteDialogKey),
        findsOneWidget,
      );
      expect(
        find.textContaining('Deleting this folder will not delete its notes.'),
        findsOneWidget,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteOptionKey(leaf.id)),
        findsNothing,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteOptionKey(parent.id)),
        findsOneWidget,
      );
      expect(
        find.byKey(
          NotesWorkspaceNavPanel.folderDeleteOptionKey(
            BuiltInNoteFolderIds.general,
          ),
        ),
        findsOneWidget,
      );
      // Picker has no folder creation/rename/move controls inside.
      expect(find.text('Rename Folder'), findsNothing);
      expect(find.text('New Folder'), findsNothing);

      // Confirm using default destination (parent).
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteConfirmKey),
      );
      await tester.pumpAndSettle();

      expect(await repo.getFolderById(leaf.id), isNull);
      expect((await repo.getNoteById('n-parent-def'))?.folderId, parent.id);
      expect(controller.state.selectedFolderId, parent.id);
      await teardownTree(tester);
    });

    testWidgets(
        '8, 9 & 11. Custom root folder confirmation defaults to General, '
        'allows choosing nested folder, and cancel leaves everything unchanged',
        (tester) async {
      await setViewport(tester, const Size(390, 844));
      final customRoot = await repo.createFolder(
        id: 'f-root-del',
        name: 'Temporary Root',
        sortOrder: 10,
      );
      final destRoot = await repo.createFolder(
        id: 'f-dest-root',
        name: 'Archive Hub',
        sortOrder: 11,
      );
      final destNested = await repo.createFolder(
        id: 'f-dest-nested',
        name: '2026 Records',
        parentId: destRoot.id,
        sortOrder: 0,
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-cancel-check',
          title: 'Stay Put',
          content: 'Body',
          folderId: customRoot.id,
        ),
      );
      await controller.loadNotes();
      controller.selectFolderDestination(customRoot.id);
      await pumpNotesView(tester);

      await tester.tap(find.byTooltip('Open workspace navigation'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(customRoot.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteSheetKey),
        findsOneWidget,
      );
      // Default for custom root folder mentions "General".
      expect(find.textContaining('"General"'), findsWidgets);
      expect(
        find.byKey(
          NotesWorkspaceNavPanel.folderDeleteOptionKey(destNested.id),
        ),
        findsOneWidget,
      );

      // Cancel without deleting.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteCancelKey),
      );
      await tester.pumpAndSettle();

      expect(await repo.getFolderById(customRoot.id), isNotNull);
      expect(
          (await repo.getNoteById('n-cancel-check'))?.folderId, customRoot.id);
      expect(controller.state.selectedFolderId, customRoot.id);

      // Reopen and choose nested destination folder.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(customRoot.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
      );
      await tester.pumpAndSettle();

      final nestedOpt = find.byKey(
        NotesWorkspaceNavPanel.folderDeleteOptionKey(destNested.id),
      );
      await tester.ensureVisible(nestedOpt);
      await tester.tap(nestedOpt);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteConfirmKey),
      );
      await tester.pumpAndSettle();

      expect(await repo.getFolderById(customRoot.id), isNull);
      expect(
        (await repo.getNoteById('n-cancel-check'))?.folderId,
        destNested.id,
      );
      expect(controller.state.selectedFolderId, destNested.id);
      expect(controller.state.expandedFolderIds, contains(destRoot.id));
      await teardownTree(tester);
    });

    test(
        '10b, 12, 13, 14, 15 & 16. Safe deletion reassigns active, archived, '
        'and trashed notes while preserving all metadata, AppFlowy JSON, '
        'timestamps, and unrelated folders', () async {
      final emptyFolder = await repo.createFolder(
        id: 'f-empty',
        name: 'Empty',
        sortOrder: 10,
      );
      final targetFolder = await repo.createFolder(
        id: 'f-target-del',
        name: 'Source Vault',
        sortOrder: 11,
      );
      final destFolder = await repo.createFolder(
        id: 'f-dest-safe',
        name: 'Safe Vault',
        sortOrder: 12,
      );
      final unrelatedFolder = await repo.createFolder(
        id: 'f-unrelated',
        name: 'Keep Me',
        sortOrder: 13,
      );

      final createdAt = DateTime.utc(2026, 9, 10, 7, 45);
      final updatedAt = DateTime.utc(2026, 11, 20, 16, 20);
      await db.into(db.goals).insert(
            GoalsCompanion.insert(
              id: 'goal-12',
              title: 'Goal 12',
              createdAt: createdAt,
            ),
          );
      await db.into(db.projects).insert(
            ProjectsCompanion.insert(
              id: 'proj-99',
              title: 'Project 99',
              createdAt: createdAt,
            ),
          );
      final richJson = NoteDocumentCodec.fromMarkdown(
        '# Architecture\n\n- [x] Verify **atomic** reassignment',
      );

      final activeNote = NoteEntity(
        id: 'n-del-active',
        title: 'Active Spec',
        content: richJson,
        category: 'learning',
        folderId: targetFolder.id,
        projectId: 'proj-99',
        goalId: 'goal-12',
        linkedModule: 'tasks',
        linkedId: 'task-44',
        tags: const <String>['core', 'v7'],
        isPinned: true,
        isFavorite: true,
        isArchived: false,
        isTrashed: false,
        createdAt: createdAt,
        updatedAt: updatedAt,
      );
      final archivedNote = NoteEntity(
        id: 'n-del-archived',
        title: 'Old Memo',
        content: NoteDocumentCodec.fromPlainText('Archived body'),
        category: 'reference',
        folderId: targetFolder.id,
        isArchived: true,
        isTrashed: false,
        createdAt: createdAt,
        updatedAt: updatedAt,
      );
      final trashedNote = NoteEntity(
        id: 'n-del-trashed',
        title: 'Discard Draft',
        content: NoteDocumentCodec.fromPlainText('Trashed body'),
        category: 'reflection',
        folderId: targetFolder.id,
        isArchived: false,
        isTrashed: true,
        createdAt: createdAt,
        updatedAt: updatedAt,
      );
      final unrelatedNote = NoteEntity(
        id: 'n-unrelated',
        title: 'Unrelated Note',
        content: NoteDocumentCodec.fromPlainText('Stay in unrelated'),
        folderId: unrelatedFolder.id,
      );

      await repo.createNote(activeNote);
      await repo.createNote(archivedNote);
      await repo.createNote(trashedNote);
      await repo.createNote(unrelatedNote);
      await controller.loadNotes();

      // Deleting an empty custom folder leaves unrelated folders & notes intact.
      final emptyRes = await controller.deleteNestedFolder(
        emptyFolder.id,
        reassignNotesToFolderId: BuiltInNoteFolderIds.general,
      );
      expect(emptyRes.ok, isTrue);
      expect(await repo.getFolderById(emptyFolder.id), isNull);
      expect(await repo.getFolderById(unrelatedFolder.id), isNotNull);

      // Self-reassignment rejected at both controller and repository layers.
      final selfCtrlRes = await controller.deleteNestedFolder(
        targetFolder.id,
        reassignNotesToFolderId: targetFolder.id,
      );
      expect(selfCtrlRes.ok, isFalse);
      await expectLater(
        () => repo.deleteFolder(
          targetFolder.id,
          reassignNotesToFolderId: targetFolder.id,
        ),
        throwsStateError,
      );

      // Delete targetFolder -> destFolder.
      final delRes = await controller.deleteNestedFolder(
        targetFolder.id,
        reassignNotesToFolderId: destFolder.id,
      );
      expect(delRes.ok, isTrue);
      expect(await repo.getFolderById(targetFolder.id), isNull);

      final persistedActive = await repo.getNoteById(activeNote.id);
      expect(persistedActive, isNotNull);
      expect(persistedActive!.id, activeNote.id);
      expect(persistedActive.title, 'Active Spec');
      expect(persistedActive.content, richJson);
      expect(persistedActive.folderId, destFolder.id);
      expect(persistedActive.category, 'learning');
      expect(persistedActive.projectId, 'proj-99');
      expect(persistedActive.goalId, 'goal-12');
      expect(persistedActive.linkedModule, 'tasks');
      expect(persistedActive.linkedId, 'task-44');
      expect(persistedActive.tags, equals(const <String>['core', 'v7']));
      expect(persistedActive.isPinned, isTrue);
      expect(persistedActive.isFavorite, isTrue);
      expect(persistedActive.isArchived, isFalse);
      expect(persistedActive.isTrashed, isFalse);
      expect(persistedActive.createdAt, createdAt);
      expect(persistedActive.updatedAt, updatedAt);

      final persistedArchived = await repo.getNoteById(archivedNote.id);
      expect(persistedArchived, isNotNull);
      expect(persistedArchived!.folderId, destFolder.id);
      expect(persistedArchived.isArchived, isTrue);
      expect(persistedArchived.isTrashed, isFalse);
      expect(persistedArchived.category, 'reference');
      expect(persistedArchived.updatedAt, updatedAt);

      final persistedTrashed = await repo.getNoteById(trashedNote.id);
      expect(persistedTrashed, isNotNull);
      expect(persistedTrashed!.folderId, destFolder.id);
      expect(persistedTrashed.isTrashed, isTrue);
      expect(persistedTrashed.category, 'reflection');
      expect(persistedTrashed.updatedAt, updatedAt);

      expect(
        (await repo.getNoteById(unrelatedNote.id))?.folderId,
        unrelatedFolder.id,
      );
      expect(controller.state.notes.length, 4);
    });

    testWidgets(
        '17, 18, 19 & 20. Workspace breadcrumbs, note list, open editor with '
        'unsaved edits, Favorites, and Recently Opened stay consistent',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final parent = await repo.createFolder(
        id: 'f-ws-parent',
        name: 'Workspace Root',
        sortOrder: 10,
      );
      final target = await repo.createFolder(
        id: 'f-ws-target',
        name: 'Active Sprint',
        parentId: parent.id,
        sortOrder: 0,
      );
      final dest = await repo.createFolder(
        id: 'f-ws-dest',
        name: 'Long Term',
        sortOrder: 11,
      );
      final openNote = await repo.createNote(
        NoteEntity(
          id: 'n-open-unsaved',
          title: 'Open Draft',
          content: NoteDocumentCodec.fromPlainText('Initial body'),
          folderId: target.id,
          isFavorite: true,
        ),
      );

      await controller.loadNotes();
      controller.setSearchQuery('');
      controller.selectFolderDestination(target.id);
      await pumpNotesView(tester);

      // Select note into wide editor and make an unsaved title edit.
      await tester.tap(find.text('Open Draft').last);
      await tester.pumpAndSettle();
      await controller.recordNoteOpened(openNote.id);
      await tester.pump();

      await tester.enterText(
        editorTitleFieldFinder(),
        'Unsaved Edits Preserved',
      );
      // Do not wait 600ms debounce so edits are still pending when deleting.
      await tester.pump(const Duration(milliseconds: 50));

      // Delete target folder and move notes to dest.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(target.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
      );
      await tester.pumpAndSettle();

      final destOption = find.byKey(
        NotesWorkspaceNavPanel.folderDeleteOptionKey(dest.id),
      );
      await tester.ensureVisible(destOption);
      await tester.tap(destOption);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteConfirmKey),
      );
      await tester.pumpAndSettle();

      // Deleted folder removed from nav, selected destination & breadcrumb updated.
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(target.id)),
        findsNothing,
      );
      expect(controller.state.selectedFolderId, dest.id);
      expect(controller.state.expandedFolderIds.contains(target.id), isFalse);
      expect(find.textContaining('Long Term'), findsWidgets);

      // Open editor remains mounted with unsaved edit preserved, then flushes cleanly.
      final titleField = tester.widget<TextField>(editorTitleFieldFinder());
      expect(titleField.controller?.text, 'Unsaved Edits Preserved');

      // Wait for autosave flush and verify saved under new destination folder.
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      final saved = await repo.getNoteById(openNote.id);
      expect(saved?.title, 'Unsaved Edits Preserved');
      expect(saved?.folderId, dest.id);
      expect(saved?.isFavorite, isTrue);

      // Favorites and Recently Opened continue working cleanly.
      await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
      await tester.pumpAndSettle();
      expect(find.text('Unsaved Edits Preserved'), findsWidgets);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.recentKey));
      await tester.pumpAndSettle();
      expect(find.text('Unsaved Edits Preserved'), findsWidgets);

      await teardownTree(tester);
    });

    test(
        '18b. Orphaned descendant selection falls back safely to destination '
        'and preserves unrelated filter state', () async {
      final parent = await repo.createFolder(
        id: 'f-orphan-parent',
        name: 'OrphanParent',
        sortOrder: 10,
      );
      final dest = await repo.createFolder(
        id: 'f-orphan-dest',
        name: 'FallbackDest',
        sortOrder: 11,
      );
      await controller.loadNotes();
      controller.setSortBy('title');
      controller.setTagFilter('roadmap');
      // Simulate an orphaned/non-existent descendant folder selection.
      controller.setSelectedFolder('non-existent-descendant');

      final res = await controller.deleteNestedFolder(
        parent.id,
        reassignNotesToFolderId: dest.id,
      );
      expect(res.ok, isTrue);
      expect(controller.state.selectedFolderId, dest.id);
      expect(controller.state.sortBy, 'title');
      expect(controller.state.tagFilter, 'roadmap');
    });

    testWidgets(
        '21 & 23. Validation error preserves selected destination choice, '
        'prevents double submission, and handles vanished folder/destination',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final spy = _DeleteFolderRepoSpy(repo);
      final spyController = NotesController(
        repository: repo,
        folderRepository: spy,
        nowUtcProvider: () => fakeNow,
      );
      addTearDown(spyController.dispose);

      final target = await repo.createFolder(
        id: 'f-val-target',
        name: 'Source',
        sortOrder: 10,
      );
      final vanishingDest = await repo.createFolder(
        id: 'f-val-dest',
        name: 'VanishingDest',
        sortOrder: 11,
      );
      final validDest = await repo.createFolder(
        id: 'f-val-valid',
        name: 'StableDest',
        sortOrder: 12,
      );
      await spyController.loadNotes();
      await pumpNotesView(tester, customController: spyController);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(target.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
      );
      await tester.pumpAndSettle();

      // User selects vanishingDest, which disappears externally before submit.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteOptionKey(
          vanishingDest.id,
        )),
      );
      await tester.pumpAndSettle();
      await repo.deleteFolder(vanishingDest.id);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteConfirmKey),
      );
      await tester.pumpAndSettle();

      // Validation error surfaced inline; selected destination preserved until corrected.
      expect(find.textContaining('no longer exists'), findsWidgets);
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteDialogKey),
        findsOneWidget,
      );

      // Select validDest with gated repository to assert double-submit guard.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteOptionKey(validDest.id)),
      );
      await tester.pumpAndSettle();

      spy.deleteFolderGate = Completer<void>();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteConfirmKey),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteConfirmKey),
      );
      await tester.pump();
      expect(spy.deleteFolderCallCount, 1);

      spy.deleteFolderGate!.complete();
      await tester.pumpAndSettle();

      expect(await repo.getFolderById(target.id), isNull);

      // Missing folder & missing destination controller checks.
      final missingFolderRes =
          await spyController.deleteNestedFolder('missing-folder-id');
      expect(missingFolderRes.ok, isFalse);
      expect(missingFolderRes.errorMessage, contains('no longer exists'));

      final another = await repo.createFolder(
        id: 'f-another',
        name: 'Another',
        sortOrder: 15,
      );
      await spyController.loadNotes();
      final missingDestRes = await spyController.deleteNestedFolder(
        another.id,
        reassignNotesToFolderId: 'missing-dest-id',
      );
      expect(missingDestRes.ok, isFalse);
      expect(missingDestRes.errorMessage, contains('no longer exists'));
      expect(await repo.getFolderById(another.id), isNotNull);

      await teardownTree(tester);
    });

    test(
        '22. SQLite failure during folder deletion rolls back note '
        'reassignment atomically without leaving partial state', () async {
      final source = await repo.createFolder(
        id: 'f-atomic-src',
        name: 'AtomicSrc',
        sortOrder: 10,
      );
      final dest = await repo.createFolder(
        id: 'f-atomic-dest',
        name: 'AtomicDest',
        sortOrder: 11,
      );
      final noteA = await repo.createNote(
        NoteEntity(
          id: 'n-atomic-a',
          title: 'Atomic A',
          content: NoteDocumentCodec.fromPlainText('A'),
          folderId: source.id,
        ),
      );
      final noteB = await repo.createNote(
        NoteEntity(
          id: 'n-atomic-b',
          title: 'Atomic B',
          content: NoteDocumentCodec.fromPlainText('B'),
          folderId: source.id,
          isArchived: true,
        ),
      );
      await controller.loadNotes();

      await db.customStatement('''
        CREATE TRIGGER block_folder_delete_once
        BEFORE DELETE ON notes_folders
        WHEN OLD.id = 'f-atomic-src'
        BEGIN
          SELECT RAISE(ABORT, 'injected_delete_abort');
        END;
      ''');

      try {
        final failedRes = await controller.deleteNestedFolder(
          source.id,
          reassignNotesToFolderId: dest.id,
        );
        expect(failedRes.ok, isFalse);

        // Both DB notes and controller state rolled back cleanly to source.id.
        expect(await repo.getFolderById(source.id), isNotNull);
        expect((await repo.getNoteById(noteA.id))?.folderId, source.id);
        expect((await repo.getNoteById(noteB.id))?.folderId, source.id);
        expect(controller.getFolderById(source.id), isNotNull);
        expect(controller.state.findById(noteA.id)?.folderId, source.id);
        expect(controller.state.findById(noteB.id)?.folderId, source.id);
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS block_folder_delete_once;',
        );
      }

      // Now deletion succeeds cleanly after failure clears.
      final retryRes = await controller.deleteNestedFolder(
        source.id,
        reassignNotesToFolderId: dest.id,
      );
      expect(retryRes.ok, isTrue);
      expect(await repo.getFolderById(source.id), isNull);
      expect((await repo.getNoteById(noteA.id))?.folderId, dest.id);
      expect((await repo.getNoteById(noteB.id))?.folderId, dest.id);
    });

    testWidgets(
        '24. No regression in New Note Here, New Subfolder, Rename Folder, '
        'Move Folder, or Move Note workflows', (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final base = await repo.createFolder(
        id: 'f-reg-base',
        name: 'Regression Base',
        sortOrder: 10,
      );
      await repo.createFolder(
        id: 'f-reg-other',
        name: 'Other Target',
        sortOrder: 11,
      );
      final note = await repo.createNote(
        NoteEntity(
          id: 'n-reg-1',
          title: 'Regression Note',
          content: NoteDocumentCodec.fromPlainText('Body'),
          folderId: base.id,
        ),
      );
      await controller.loadNotes();
      controller.selectFolderDestination(base.id);
      await pumpNotesView(tester);

      // Move Note via controller works seamlessly alongside new deletion support.
      final moveNoteRes = await controller.moveNoteBetweenFolders(
        noteId: note.id,
        targetFolderId: 'f-reg-other',
      );
      expect(moveNoteRes.saved, isTrue);

      // Rename Folder via menu works cleanly.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(base.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        'Regression Renamed',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pumpAndSettle();
      expect((await repo.getFolderById(base.id))?.name, 'Regression Renamed');

      // New Subfolder works cleanly.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(base.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        'Child Folder',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      final createdChild = controller.state.folders
          .where((f) => f.parentId == base.id && f.name == 'Child Folder')
          .firstOrNull;
      expect(createdChild, isNotNull);

      // Move Folder works cleanly.
      await tester.tap(
        find.byKey(
          NotesWorkspaceNavPanel.folderActionsKey(createdChild!.id),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveOptionKey('f-reg-other')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
      );
      await tester.pumpAndSettle();
      expect(
        (await repo.getFolderById(createdChild.id))?.parentId,
        'f-reg-other',
      );

      // New Note Here creates note inside target folder cleanly.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(base.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
      );
      await tester.pumpAndSettle();
      expect(controller.state.selectedFolderId, base.id);

      await teardownTree(tester);
    });
  });
}
