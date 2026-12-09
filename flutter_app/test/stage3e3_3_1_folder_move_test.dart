import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_folder_models.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/sqlite_test_helper.dart';

class _MoveFolderRepoSpy implements INotesFolderRepository {
  final DriftNotesRepository _inner;
  Completer<void>? moveFolderGate;
  Object? injectedMoveError;
  int moveFolderCallCount = 0;

  _MoveFolderRepoSpy(this._inner);

  @override
  Future<NoteFolderEntity> moveFolder({
    required String folderId,
    required String? newParentId,
  }) async {
    moveFolderCallCount++;
    final gate = moveFolderGate;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    if (injectedMoveError != null) {
      throw injectedMoveError!;
    }
    return _inner.moveFolder(folderId: folderId, newParentId: newParentId);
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
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.3.3.1 — Move Folder Between Parents', () {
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
        '1. Move Folder appears for custom folders in mobile bottom sheet with 48dp target',
        (tester) async {
      await setViewport(tester, const Size(390, 844));
      final custom = await repo.createFolder(
        id: 'f-mob-move',
        name: 'Mobile Move',
        sortOrder: 10,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
      );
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
      expect(find.text('Move Folder'), findsOneWidget);
      expect(find.text('Delete'), findsNothing);
      expect(find.text('Delete Folder'), findsNothing);

      final moveTileSize = tester.getSize(
        find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
      );
      expect(moveTileSize.height, greaterThanOrEqualTo(48.0));
      await teardownTree(tester);
    });

    testWidgets(
        '2. Move Folder appears for custom folders in wide-screen popup menu',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final custom = await repo.createFolder(
        id: 'f-wide-move',
        name: 'Wide Move',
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
      expect(find.text('Move Folder'), findsOneWidget);
      expect(find.text('Delete'), findsNothing);
      await teardownTree(tester);
    });

    testWidgets(
        '3. Built-in protected system folders omit Move Folder and reject controller/repository moves',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final target = await repo.createFolder(
        id: 'f-dest-sys',
        name: 'Destination',
        sortOrder: 10,
      );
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
          find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
          findsNothing,
        );
        expect(find.text('Move Folder'), findsNothing);

        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        final ctrlRes = await controller.moveNestedFolder(
          folderId: sysId,
          newParentId: target.id,
        );
        expect(ctrlRes.ok, isFalse);
        expect(ctrlRes.errorMessage, contains('cannot be moved'));
        expect((await repo.getFolderById(sysId))?.parentId, isNull);

        await expectLater(
          () => repo.moveFolder(folderId: sysId, newParentId: target.id),
          throwsStateError,
        );
      }
      await teardownTree(tester);
    });

    testWidgets(
        '4, 5 & 6. Destination picker displays Root & eligible hierarchy while excluding moved folder and descendants',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final parentA = await repo.createFolder(
        id: 'f-parent-a',
        name: 'Company',
        sortOrder: 10,
      );
      final target = await repo.createFolder(
        id: 'f-moving',
        name: 'Product',
        parentId: parentA.id,
        sortOrder: 0,
      );
      final child = await repo.createFolder(
        id: 'f-child',
        name: 'Specs',
        parentId: target.id,
        sortOrder: 0,
      );
      final grandchild = await repo.createFolder(
        id: 'f-grandchild',
        name: 'RFCs',
        parentId: child.id,
        sortOrder: 0,
      );
      final otherRoot = await repo.createFolder(
        id: 'f-other-root',
        name: 'Operations',
        sortOrder: 11,
      );
      final otherChild = await repo.createFolder(
        id: 'f-other-child',
        name: 'Playbooks',
        parentId: otherRoot.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      controller.setFolderExpanded(parentA.id, true);
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(target.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogKey),
        findsOneWidget,
      );
      expect(find.text('Current location: Company'), findsOneWidget);
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderMoveRootOptionKey),
        findsOneWidget,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderMoveOptionKey(parentA.id)),
        findsOneWidget,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderMoveOptionKey(otherRoot.id)),
        findsOneWidget,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderMoveOptionKey(otherChild.id)),
        findsOneWidget,
      );
      expect(find.text('Operations / Playbooks'), findsOneWidget);

      // Self and all descendants are excluded.
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderMoveOptionKey(target.id)),
        findsNothing,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderMoveOptionKey(child.id)),
        findsNothing,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderMoveOptionKey(grandchild.id)),
        findsNothing,
      );

      // No creation or rename actions inside picker.
      expect(find.text('New Folder'), findsNothing);
      expect(find.text('New Subfolder'), findsNothing);
      expect(find.text('Rename Folder'), findsNothing);

      final rootOptSize = tester.getSize(
        find.byKey(NotesWorkspaceNavPanel.folderMoveRootOptionKey),
      );
      expect(rootOptSize.height, greaterThanOrEqualTo(48.0));
      await teardownTree(tester);
    });

    testWidgets('7. Moving a nested folder to Root level succeeds cleanly',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final parent = await repo.createFolder(
        id: 'f-orig-parent',
        name: 'Projects',
        sortOrder: 10,
      );
      final child = await repo.createFolder(
        id: 'f-to-root',
        name: 'Independent',
        parentId: parent.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      controller.setFolderExpanded(parent.id, true);
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(child.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveRootOptionKey),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogKey),
        findsNothing,
      );
      final persisted = await repo.getFolderById(child.id);
      expect(persisted, isNotNull);
      expect(persisted!.parentId, isNull);
      expect(persisted.id, child.id);
      expect(persisted.name, 'Independent');
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(child.id)),
        findsOneWidget,
      );
      await teardownTree(tester);
    });

    testWidgets(
        '8. Moving a folder under another parent expands destination and ancestors',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final destRoot = await repo.createFolder(
        id: 'f-dest-root',
        name: 'Company',
        sortOrder: 10,
      );
      final destParent = await repo.createFolder(
        id: 'f-dest-nested',
        name: 'Engineering',
        parentId: destRoot.id,
        sortOrder: 0,
      );
      final moving = await repo.createFolder(
        id: 'f-moved-in',
        name: 'Architecture',
        sortOrder: 11,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      // Destination root & nested parent initially collapsed.
      expect(controller.state.isFolderExpanded(destRoot.id), isFalse);
      expect(controller.state.isFolderExpanded(destParent.id), isFalse);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(moving.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
      );
      await tester.pumpAndSettle();

      final destOpt = find.byKey(
        NotesWorkspaceNavPanel.folderMoveOptionKey(destParent.id),
      );
      await tester.ensureVisible(destOpt);
      await tester.tap(destOpt);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect((await repo.getFolderById(moving.id))?.parentId, destParent.id);
      expect(controller.state.isFolderExpanded(destRoot.id), isTrue);
      expect(controller.state.isFolderExpanded(destParent.id), isTrue);
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(moving.id)),
        findsOneWidget,
      );
      await teardownTree(tester);
    });

    testWidgets(
        '9 & 10. Case-insensitive duplicate sibling destination is rejected while same name under different parent succeeds',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final p1 = await repo.createFolder(
        id: 'f-p1-dup',
        name: 'Workspace A',
        sortOrder: 10,
      );
      final p2 = await repo.createFolder(
        id: 'f-p2-clean',
        name: 'Workspace B',
        sortOrder: 11,
      );
      await repo.createFolder(
        id: 'f-p1-specs',
        name: 'SPECS',
        parentId: p1.id,
        sortOrder: 0,
      );
      final moving = await repo.createFolder(
        id: 'f-root-specs',
        name: 'specs',
        sortOrder: 12,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(moving.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
      );
      await tester.pumpAndSettle();

      // Try moving 'specs' under Workspace A (already contains 'SPECS').
      final conflictOpt = find.byKey(
        NotesWorkspaceNavPanel.folderMoveOptionKey(p1.id),
      );
      await tester.ensureVisible(conflictOpt);
      await tester.tap(conflictOpt);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogKey),
        findsOneWidget,
      );
      expect(
        find.text(
          'A folder named "specs" already exists in the destination.',
        ),
        findsOneWidget,
      );
      expect(controller.state.errorMessage, isNull);
      expect((await repo.getFolderById(moving.id))?.parentId, isNull);

      // Select non-conflicting Workspace B -> succeeds cleanly.
      final validOpt = find.byKey(
        NotesWorkspaceNavPanel.folderMoveOptionKey(p2.id),
      );
      await tester.ensureVisible(validOpt);
      await tester.tap(validOpt);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogKey),
        findsNothing,
      );
      final moved = await repo.getFolderById(moving.id);
      expect(moved?.parentId, p2.id);
      expect(moved?.name, 'specs');
      await teardownTree(tester);
    });

    test(
        '11, 12 & 13. Move preserves stable ID, name, child folders, and active/archived/trashed notes',
        () async {
      final dest = await repo.createFolder(
        id: 'f-dest-rel',
        name: 'Target Area',
        sortOrder: 10,
      );
      final src = await repo.createFolder(
        id: 'f-src-rel',
        name: 'Source Area',
        sortOrder: 11,
      );
      final moving = await repo.createFolder(
        id: 'f-sub-rel',
        name: 'Core Docs',
        parentId: src.id,
        sortOrder: 0,
      );
      final child = await repo.createFolder(
        id: 'f-child-rel',
        name: 'Guides',
        parentId: moving.id,
        sortOrder: 0,
      );
      final ts = DateTime.utc(2026, 11, 5, 14, 0);
      await repo.createNote(
        NoteEntity(
          id: 'n-act',
          title: 'Active Note',
          content: 'Active content',
          category: 'reference',
          folderId: moving.id,
          createdAt: ts,
          updatedAt: ts,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-arch',
          title: 'Archived Note',
          content: 'Archived content',
          category: 'reflection',
          folderId: moving.id,
          isArchived: true,
          createdAt: ts,
          updatedAt: ts,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-trash',
          title: 'Trashed Note',
          content: 'Trashed content',
          category: 'learning',
          folderId: child.id,
          isTrashed: true,
          createdAt: ts,
          updatedAt: ts,
        ),
      );

      await controller.loadNotes();
      final res = await controller.moveNestedFolder(
        folderId: moving.id,
        newParentId: dest.id,
      );
      expect(res.ok, isTrue);
      expect(res.folder?.id, moving.id);
      expect(res.folder?.name, 'Core Docs');
      expect(res.folder?.parentId, dest.id);

      // Child remains attached.
      expect((await repo.getFolderById(child.id))?.parentId, moving.id);

      // Active, archived, and trashed notes keep exact folderId, category, and timestamps.
      final movingNotes = await repo.getNotesInFolder(
        moving.id,
        includeArchived: true,
        includeTrashed: true,
      );
      expect(
        movingNotes.map((n) => n.id),
        unorderedEquals(<String>['n-act', 'n-arch']),
      );
      final childNotes = await repo.getNotesInFolder(
        child.id,
        includeArchived: true,
        includeTrashed: true,
      );
      expect(childNotes.map((n) => n.id), equals(<String>['n-trash']));
      for (final n in [...movingNotes, ...childNotes]) {
        expect(n.updatedAt, ts);
      }
      expect(
        movingNotes.firstWhere((n) => n.id == 'n-act').category,
        'reference',
      );
      expect(
        movingNotes.firstWhere((n) => n.id == 'n-arch').category,
        'reflection',
      );
      expect(childNotes.single.category, 'learning');
    });

    test(
        '14. Self-parent and descendant cycles are rejected by both controller and repository',
        () async {
      final root = await repo.createFolder(
        id: 'f-cyc-root',
        name: 'Root',
        sortOrder: 10,
      );
      final child = await repo.createFolder(
        id: 'f-cyc-child',
        name: 'Child',
        parentId: root.id,
        sortOrder: 0,
      );
      final grandchild = await repo.createFolder(
        id: 'f-cyc-grandchild',
        name: 'Grandchild',
        parentId: child.id,
        sortOrder: 0,
      );
      await controller.loadNotes();

      // Controller layer rejections.
      final selfCtrl = await controller.moveNestedFolder(
        folderId: root.id,
        newParentId: root.id,
      );
      expect(selfCtrl.ok, isFalse);
      expect(selfCtrl.errorMessage, contains('into itself or one of its'));

      final descCtrl = await controller.moveNestedFolder(
        folderId: root.id,
        newParentId: grandchild.id,
      );
      expect(descCtrl.ok, isFalse);
      expect(descCtrl.errorMessage, contains('into itself or one of its'));

      // Repository layer rejections.
      await expectLater(
        () => repo.moveFolder(folderId: root.id, newParentId: root.id),
        throwsStateError,
      );
      await expectLater(
        () => repo.moveFolder(folderId: root.id, newParentId: grandchild.id),
        throwsStateError,
      );
      expect((await repo.getFolderById(root.id))?.parentId, isNull);
    });

    testWidgets(
        '15. Missing destination, injected failure, and concurrent submit behave safely',
        (tester) async {
      final gate = Completer<void>();
      final spyRepo = _MoveFolderRepoSpy(repo)..moveFolderGate = gate;
      final spyController = NotesController(
        repository: repo,
        folderRepository: spyRepo,
        nowUtcProvider: () => fakeNow,
      );
      addTearDown(spyController.dispose);

      await setViewport(tester, const Size(1280, 800));
      final moving = await repo.createFolder(
        id: 'f-race-move',
        name: 'Movable',
        sortOrder: 10,
      );
      final validDest = await repo.createFolder(
        id: 'f-race-dest',
        name: 'Safe Dest',
        sortOrder: 11,
      );
      final vanishingDest = await repo.createFolder(
        id: 'f-race-gone',
        name: 'Vanishing Dest',
        sortOrder: 12,
      );
      await spyController.loadNotes();
      await pumpNotesView(tester, customController: spyController);

      // Double submit while move is pending invokes repository only once.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(moving.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
      );
      await tester.pumpAndSettle();
      final validOpt = find.byKey(
        NotesWorkspaceNavPanel.folderMoveOptionKey(validDest.id),
      );
      await tester.ensureVisible(validOpt);
      await tester.tap(validOpt);
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(spyRepo.moveFolderCallCount, 1);

      gate.complete();
      await tester.pumpAndSettle();
      expect(spyRepo.moveFolderCallCount, 1);
      expect((await repo.getFolderById(moving.id))?.parentId, validDest.id);

      // Missing destination deleted externally before confirm fails cleanly.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(moving.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
      );
      await tester.pumpAndSettle();

      final vanishOpt = find.byKey(
        NotesWorkspaceNavPanel.folderMoveOptionKey(vanishingDest.id),
      );
      await tester.ensureVisible(vanishOpt);
      await tester.tap(vanishOpt);
      await tester.pumpAndSettle();
      await repo.deleteFolder(vanishingDest.id);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogKey),
        findsOneWidget,
      );
      expect(
        find.text(
            'Destination folder no longer exists. It may have been deleted.'),
        findsOneWidget,
      );
      expect((await repo.getFolderById(moving.id))?.parentId, validDest.id);

      // Injected failure keeps dialog open and state intact.
      spyRepo.injectedMoveError = StateError('Injected move failure');
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveRootOptionKey),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogKey),
        findsOneWidget,
      );
      expect(
        find.textContaining('Injected move failure'),
        findsAtLeastNWidgets(1),
      );
      expect((await repo.getFolderById(moving.id))?.parentId, validDest.id);
      await teardownTree(tester);
    });

    testWidgets(
        '16 & 17. Selected subtree folder, updated breadcrumbs, moved state, and unrelated expansion stay intact',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final oldParent = await repo.createFolder(
        id: 'f-old-p',
        name: 'Old Root',
        sortOrder: 10,
      );
      final newParent = await repo.createFolder(
        id: 'f-new-p',
        name: 'New Root',
        sortOrder: 11,
      );
      final movedAncestor = await repo.createFolder(
        id: 'f-mid-anc',
        name: 'Middle',
        parentId: oldParent.id,
        sortOrder: 0,
      );
      final selectedChild = await repo.createFolder(
        id: 'f-sel-leaf',
        name: 'Leaf',
        parentId: movedAncestor.id,
        sortOrder: 0,
      );
      final unrelated = await repo.createFolder(
        id: 'f-unrelated',
        name: 'Personal',
        sortOrder: 12,
      );
      final unrelatedChild = await repo.createFolder(
        id: 'f-unrelated-c',
        name: 'Journal',
        parentId: unrelated.id,
        sortOrder: 0,
      );

      await controller.loadNotes();
      controller.setFolderExpanded(unrelated.id, true);
      controller.selectFolderDestination(selectedChild.id);
      await pumpNotesView(tester);

      expect(
        find.textContaining('Old Root / Middle / Leaf'),
        findsAtLeastNWidgets(1),
      );

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(movedAncestor.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
      );
      await tester.pumpAndSettle();

      final newParentOpt = find.byKey(
        NotesWorkspaceNavPanel.folderMoveOptionKey(newParent.id),
      );
      await tester.ensureVisible(newParentOpt);
      await tester.tap(newParentOpt);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect(controller.state.selectedFolderId, selectedChild.id);
      expect(controller.state.isFolderExpanded(newParent.id), isTrue);
      expect(controller.state.isFolderExpanded(movedAncestor.id), isTrue);
      expect(controller.state.isFolderExpanded(unrelated.id), isTrue);
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(unrelatedChild.id)),
        findsOneWidget,
      );
      expect(
        find.textContaining('New Root / Middle / Leaf'),
        findsAtLeastNWidgets(1),
      );
      await teardownTree(tester);
    });

    testWidgets(
        '18. Open note editor and unsaved edits remain intact after moving folder',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final dest = await repo.createFolder(
        id: 'f-edit-dest',
        name: 'Destination',
        sortOrder: 10,
      );
      final folder = await repo.createFolder(
        id: 'f-edit-src',
        name: 'Active Docs',
        sortOrder: 11,
      );
      await repo.createNote(
        NoteEntity(
          id: 'note-keep-open',
          title: 'Original Title',
          content: 'Draft body',
          folderId: folder.id,
        ),
      );
      await controller.loadNotes();
      controller.selectFolderDestination(folder.id);
      await pumpNotesView(tester);

      await tester.tap(find.text('Original Title'));
      await tester.pumpAndSettle();
      await tester.enterText(
        editorTitleFieldFinder(),
        'Unsaved Edits Preserved',
      );
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(folder.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
      );
      await tester.pumpAndSettle();

      final destOpt = find.byKey(
        NotesWorkspaceNavPanel.folderMoveOptionKey(dest.id),
      );
      await tester.ensureVisible(destOpt);
      await tester.tap(destOpt);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect((await repo.getFolderById(folder.id))?.parentId, dest.id);
      final titleField = tester.widget<TextField>(editorTitleFieldFinder());
      expect(titleField.controller?.text, 'Unsaved Edits Preserved');
      expect(
        find.textContaining('Destination / Active Docs'),
        findsAtLeastNWidgets(1),
      );
      await teardownTree(tester);
    });

    testWidgets('19. Cancelling destination picker leaves hierarchy unchanged',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final parent = await repo.createFolder(
        id: 'f-cancel-p',
        name: 'Original Parent',
        sortOrder: 10,
      );
      final child = await repo.createFolder(
        id: 'f-cancel-c',
        name: 'Stay Put',
        parentId: parent.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      controller.setFolderExpanded(parent.id, true);
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(child.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveRootOptionKey),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogCancelKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogKey),
        findsNothing,
      );
      expect((await repo.getFolderById(child.id))?.parentId, parent.id);
      await teardownTree(tester);
    });

    testWidgets(
        '20. Existing create, subfolder, rename, and New Note Here work alongside Move Folder',
        (tester) async {
      await setViewport(tester, const Size(390, 844));
      await controller.loadNotes();
      await pumpNotesView(tester);

      // Open drawer & create root folders.
      await tester.tap(
        find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        'Parent Hub',
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        'Movable Leaf',
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pumpAndSettle();

      final hub =
          (await repo.getFolders()).firstWhere((f) => f.name == 'Parent Hub');
      final leaf =
          (await repo.getFolders()).firstWhere((f) => f.name == 'Movable Leaf');

      // Move 'Movable Leaf' under 'Parent Hub' from mobile drawer.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(leaf.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
      );
      await tester.pumpAndSettle();
      final hubOpt = find.byKey(
        NotesWorkspaceNavPanel.folderMoveOptionKey(hub.id),
      );
      await tester.ensureVisible(hubOpt);
      await tester.tap(hubOpt);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
      );
      await tester.pumpAndSettle();
      expect((await repo.getFolderById(leaf.id))?.parentId, hub.id);

      // Rename moved child inside drawer.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(leaf.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        'Moved & Renamed',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pumpAndSettle();
      expect((await repo.getFolderById(leaf.id))?.name, 'Moved & Renamed');

      // Create subfolder & note inside moved folder.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(leaf.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        'Deep Note Folder',
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pumpAndSettle();

      final deep = (await repo.getFolders())
          .firstWhere((f) => f.name == 'Deep Note Folder');
      expect(deep.parentId, leaf.id);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(deep.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(editorTitleFieldFinder(), 'Mobile Moved Note');
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();

      final deepNotes = await repo.getNotesInFolder(deep.id);
      expect(deepNotes.any((n) => n.title == 'Mobile Moved Note'), isTrue);
      await teardownTree(tester);
    });
  });
}
