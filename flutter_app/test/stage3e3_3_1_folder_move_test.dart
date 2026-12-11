import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/notes_folder_test_harness.dart';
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
    Finder editorTitleFieldFinder() {
      return find.byWidgetPredicate(
        (Widget w) =>
            w is TextField && w.decoration?.hintText == 'Note title...',
      );
    }

    Finder folderMoveListScrollable() {
      return find.descendant(
        of: find.descendant(
          of: find.byKey(NotesWorkspaceNavPanel.folderMoveDialogKey),
          matching: find.byType(ListView),
        ),
        matching: find.byType(Scrollable),
      );
    }

    Future<Finder> scrollToMoveOption(
      WidgetTester tester,
      Key key, {
      double delta = 80.0,
    }) async {
      final option = find.byKey(key);
      await tester.scrollUntilVisible(
        option,
        delta,
        scrollable: folderMoveListScrollable(),
      );
      await settleNotesUi(tester);
      await tester.ensureVisible(option);
      await settleNotesUi(tester);
      return option;
    }

    testWidgets(
      '1. Move Folder appears for custom folders in mobile bottom sheet with 48dp target',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(390, 844));
        final custom = await f.repo.createFolder(
          id: 'f-mob-move',
          name: 'Mobile Move',
          sortOrder: 10,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await settleNotesUi(tester);

        final actionsFinder = find.byKey(
          NotesWorkspaceNavPanel.folderActionsKey(custom.id),
        );
        await tester.ensureVisible(actionsFinder);
        await settleNotesUi(tester);
        await tester.tap(actionsFinder);
        await settleNotesUi(tester);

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
        expect(find.text('Move Folder'), findsOneWidget);
        expect(find.text('Delete Folder'), findsOneWidget);
        expect(find.text('Delete'), findsNothing);

        final moveTileSize = tester.getSize(
          find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
        );
        expect(moveTileSize.height, greaterThanOrEqualTo(48.0));
      }),
    );

    testWidgets(
      '2. Move Folder appears for custom folders in wide-screen popup menu',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final custom = await f.repo.createFolder(
          id: 'f-wide-move',
          name: 'Wide Move',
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
        expect(find.text('Move Folder'), findsOneWidget);
        expect(find.text('Delete'), findsNothing);
      }),
    );

    testWidgets(
      '3. Built-in protected system folders omit Move Folder and reject controller/repository moves',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final target = await f.repo.createFolder(
          id: 'f-dest-sys',
          name: 'Destination',
          sortOrder: 10,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        for (final sysId in BuiltInNoteFolderIds.allIds) {
          final actionsFinder = find.byKey(
            NotesWorkspaceNavPanel.folderActionsKey(sysId),
          );
          await tester.ensureVisible(actionsFinder);
          await settleNotesUi(tester);
          await tester.tap(actionsFinder);
          await settleNotesUi(tester);

          expect(
            find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
            findsNothing,
          );
          expect(find.text('Move Folder'), findsNothing);

          await tester.tapAt(const Offset(10, 10));
          await settleNotesUi(tester);

          final ctrlRes = await f.controller.moveNestedFolder(
            folderId: sysId,
            newParentId: target.id,
          );
          expect(ctrlRes.ok, isFalse);
          expect(ctrlRes.errorMessage, contains('cannot be moved'));
          expect((await f.repo.getFolderById(sysId))?.parentId, isNull);

          await expectLater(
            () => f.repo.moveFolder(folderId: sysId, newParentId: target.id),
            throwsStateError,
          );
        }
      }),
    );

    testWidgets(
      '4, 5 & 6. Destination picker displays Root & eligible hierarchy while excluding moved folder and descendants',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final parentA = await f.repo.createFolder(
          id: 'f-parent-a',
          name: 'Company',
          sortOrder: 10,
        );
        final target = await f.repo.createFolder(
          id: 'f-moving',
          name: 'Product',
          parentId: parentA.id,
          sortOrder: 0,
        );
        final child = await f.repo.createFolder(
          id: 'f-child',
          name: 'Specs',
          parentId: target.id,
          sortOrder: 0,
        );
        final grandchild = await f.repo.createFolder(
          id: 'f-grandchild',
          name: 'RFCs',
          parentId: child.id,
          sortOrder: 0,
        );
        final otherRoot = await f.repo.createFolder(
          id: 'f-other-root',
          name: 'Operations',
          sortOrder: 11,
        );
        final otherChild = await f.repo.createFolder(
          id: 'f-other-child',
          name: 'Playbooks',
          parentId: otherRoot.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        f.controller.setFolderExpanded(parentA.id, true);
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(target.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
        );
        await settleNotesUi(tester);

        expect(
          find.byKey(NotesWorkspaceNavPanel.folderMoveDialogKey),
          findsOneWidget,
        );
        expect(find.text('Current location: Company'), findsOneWidget);
        final rootOpt = find.byKey(
          NotesWorkspaceNavPanel.folderMoveRootOptionKey,
        );
        expect(rootOpt, findsOneWidget);
        final rootOptSize = tester.getSize(rootOpt);
        expect(rootOptSize.height, greaterThanOrEqualTo(48.0));

        final parentAOpt = await scrollToMoveOption(
          tester,
          NotesWorkspaceNavPanel.folderMoveOptionKey(parentA.id),
        );
        expect(parentAOpt, findsOneWidget);
        final otherRootOpt = await scrollToMoveOption(
          tester,
          NotesWorkspaceNavPanel.folderMoveOptionKey(otherRoot.id),
        );
        expect(otherRootOpt, findsOneWidget);
        final otherChildOpt = await scrollToMoveOption(
          tester,
          NotesWorkspaceNavPanel.folderMoveOptionKey(otherChild.id),
        );
        expect(otherChildOpt, findsOneWidget);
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
      }),
    );

    testWidgets(
      '7. Moving a nested folder to Root level succeeds cleanly',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final parent = await f.repo.createFolder(
          id: 'f-orig-parent',
          name: 'Projects',
          sortOrder: 10,
        );
        final child = await f.repo.createFolder(
          id: 'f-to-root',
          name: 'Independent',
          parentId: parent.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        f.controller.setFolderExpanded(parent.id, true);
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(child.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
        );
        await settleNotesUi(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderMoveRootOptionKey),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
        );
        await settleNotesUi(tester);

        expect(
          find.byKey(NotesWorkspaceNavPanel.folderMoveDialogKey),
          findsNothing,
        );
        final persisted = await f.repo.getFolderById(child.id);
        expect(persisted, isNotNull);
        expect(persisted!.parentId, isNull);
        expect(persisted.id, child.id);
        expect(persisted.name, 'Independent');
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(child.id)),
          findsOneWidget,
        );
      }),
    );

    testWidgets(
      '8. Moving a folder under another parent expands destination and ancestors',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final destRoot = await f.repo.createFolder(
          id: 'f-dest-root',
          name: 'Company',
          sortOrder: 10,
        );
        final destParent = await f.repo.createFolder(
          id: 'f-dest-nested',
          name: 'Engineering',
          parentId: destRoot.id,
          sortOrder: 0,
        );
        final moving = await f.repo.createFolder(
          id: 'f-moved-in',
          name: 'Architecture',
          sortOrder: 11,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        // Destination root & nested parent initially collapsed.
        expect(f.controller.state.isFolderExpanded(destRoot.id), isFalse);
        expect(f.controller.state.isFolderExpanded(destParent.id), isFalse);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(moving.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
        );
        await settleNotesUi(tester);

        final destOpt = await scrollToMoveOption(
          tester,
          NotesWorkspaceNavPanel.folderMoveOptionKey(destParent.id),
        );
        await tester.tap(destOpt);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
        );
        await settleNotesUi(tester);

        expect(
          (await f.repo.getFolderById(moving.id))?.parentId,
          destParent.id,
        );
        expect(f.controller.state.isFolderExpanded(destRoot.id), isTrue);
        expect(f.controller.state.isFolderExpanded(destParent.id), isTrue);
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(moving.id)),
          findsOneWidget,
        );
      }),
    );

    testWidgets(
      '9 & 10. Case-insensitive duplicate sibling destination is rejected while same name under different parent succeeds',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final p1 = await f.repo.createFolder(
          id: 'f-p1-dup',
          name: 'Workspace A',
          sortOrder: 10,
        );
        final p2 = await f.repo.createFolder(
          id: 'f-p2-clean',
          name: 'Workspace B',
          sortOrder: 11,
        );
        await f.repo.createFolder(
          id: 'f-p1-specs',
          name: 'SPECS',
          parentId: p1.id,
          sortOrder: 0,
        );
        final moving = await f.repo.createFolder(
          id: 'f-root-specs',
          name: 'specs',
          sortOrder: 12,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(moving.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
        );
        await settleNotesUi(tester);

        // Try moving 'specs' under Workspace A (already contains 'SPECS').
        final conflictOpt = await scrollToMoveOption(
          tester,
          NotesWorkspaceNavPanel.folderMoveOptionKey(p1.id),
        );
        await tester.tap(conflictOpt);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
        );
        await settleNotesUi(tester);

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
        expect(f.controller.state.errorMessage, isNull);
        expect((await f.repo.getFolderById(moving.id))?.parentId, isNull);

        // Select non-conflicting Workspace B -> succeeds cleanly.
        final validOpt = await scrollToMoveOption(
          tester,
          NotesWorkspaceNavPanel.folderMoveOptionKey(p2.id),
        );
        await tester.tap(validOpt);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
        );
        await settleNotesUi(tester);

        expect(
          find.byKey(NotesWorkspaceNavPanel.folderMoveDialogKey),
          findsNothing,
        );
        final moved = await f.repo.getFolderById(moving.id);
        expect(moved?.parentId, p2.id);
        expect(moved?.name, 'specs');
      }),
    );

    test(
      '11, 12 & 13. Move preserves stable ID, name, child folders, and active/archived/trashed notes',
      () => withNotesUnitFixture((f) async {
        final dest = await f.repo.createFolder(
          id: 'f-dest-rel',
          name: 'Target Area',
          sortOrder: 10,
        );
        final src = await f.repo.createFolder(
          id: 'f-src-rel',
          name: 'Source Area',
          sortOrder: 11,
        );
        final moving = await f.repo.createFolder(
          id: 'f-sub-rel',
          name: 'Core Docs',
          parentId: src.id,
          sortOrder: 0,
        );
        final child = await f.repo.createFolder(
          id: 'f-child-rel',
          name: 'Guides',
          parentId: moving.id,
          sortOrder: 0,
        );
        final ts = DateTime.utc(2026, 11, 5, 14, 0);
        await f.repo.createNote(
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
        await f.repo.createNote(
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
        await f.repo.createNote(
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

        await f.controller.loadNotes();
        final res = await f.controller.moveNestedFolder(
          folderId: moving.id,
          newParentId: dest.id,
        );
        expect(res.ok, isTrue);
        expect(res.folder?.id, moving.id);
        expect(res.folder?.name, 'Core Docs');
        expect(res.folder?.parentId, dest.id);

        // Child remains attached.
        expect((await f.repo.getFolderById(child.id))?.parentId, moving.id);

        // Active, archived, and trashed notes keep exact folderId, category, and timestamps.
        final movingNotes = await f.repo.getNotesInFolder(
          moving.id,
          includeArchived: true,
          includeTrashed: true,
        );
        expect(
          movingNotes.map((n) => n.id),
          unorderedEquals(<String>['n-act', 'n-arch']),
        );
        final childNotes = await f.repo.getNotesInFolder(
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
      }),
    );

    test(
      '14. Self-parent and descendant cycles are rejected by both controller and repository',
      () => withNotesUnitFixture((f) async {
        final root = await f.repo.createFolder(
          id: 'f-cyc-root',
          name: 'Root',
          sortOrder: 10,
        );
        final child = await f.repo.createFolder(
          id: 'f-cyc-child',
          name: 'Child',
          parentId: root.id,
          sortOrder: 0,
        );
        final grandchild = await f.repo.createFolder(
          id: 'f-cyc-grandchild',
          name: 'Grandchild',
          parentId: child.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();

        // Controller layer rejections.
        final selfCtrl = await f.controller.moveNestedFolder(
          folderId: root.id,
          newParentId: root.id,
        );
        expect(selfCtrl.ok, isFalse);
        expect(selfCtrl.errorMessage, contains('into itself or one of its'));

        final descCtrl = await f.controller.moveNestedFolder(
          folderId: root.id,
          newParentId: grandchild.id,
        );
        expect(descCtrl.ok, isFalse);
        expect(descCtrl.errorMessage, contains('into itself or one of its'));

        // Repository layer rejections.
        await expectLater(
          () => f.repo.moveFolder(folderId: root.id, newParentId: root.id),
          throwsStateError,
        );
        await expectLater(
          () => f.repo.moveFolder(
            folderId: root.id,
            newParentId: grandchild.id,
          ),
          throwsStateError,
        );
        expect((await f.repo.getFolderById(root.id))?.parentId, isNull);
      }),
    );

    testWidgets(
      '15. Missing destination, injected failure, and concurrent submit behave safely',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        final gate = Completer<void>();
        final spyRepo = _MoveFolderRepoSpy(f.repo)..moveFolderGate = gate;
        final spyController = NotesController(
          repository: f.repo,
          folderRepository: spyRepo,
          nowUtcProvider: () => f.fakeNow,
        );

        try {
          await setNotesViewport(tester, const Size(1280, 800));
          final moving = await f.repo.createFolder(
            id: 'f-race-move',
            name: 'Movable',
            sortOrder: 10,
          );
          final validDest = await f.repo.createFolder(
            id: 'f-race-dest',
            name: 'Safe Dest',
            sortOrder: 11,
          );
          final vanishingDest = await f.repo.createFolder(
            id: 'f-race-gone',
            name: 'Vanishing Dest',
            sortOrder: 12,
          );
          await spyController.loadNotes();
          await f.pumpNotesView(tester, customController: spyController);

          // Double submit while move is pending invokes repository only once.
          await tester.tap(
            find.byKey(NotesWorkspaceNavPanel.folderActionsKey(moving.id)),
          );
          await settleNotesUi(tester);
          await tester.tap(
            find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
          );
          await settleNotesUi(tester);
          final validOpt = await scrollToMoveOption(
            tester,
            NotesWorkspaceNavPanel.folderMoveOptionKey(validDest.id),
          );
          await tester.tap(validOpt);
          await settleNotesUi(tester);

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
          await settleNotesUi(tester);
          expect(spyRepo.moveFolderCallCount, 1);
          expect(
            (await f.repo.getFolderById(moving.id))?.parentId,
            validDest.id,
          );

          // Missing destination deleted externally before confirm fails cleanly.
          await tester.tap(
            find.byKey(NotesWorkspaceNavPanel.folderActionsKey(moving.id)),
          );
          await settleNotesUi(tester);
          await tester.tap(
            find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
          );
          await settleNotesUi(tester);

          final vanishOpt = await scrollToMoveOption(
            tester,
            NotesWorkspaceNavPanel.folderMoveOptionKey(vanishingDest.id),
          );
          await tester.tap(vanishOpt);
          await settleNotesUi(tester);
          await f.repo.deleteFolder(vanishingDest.id);

          await tester.tap(
            find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
          );
          await settleNotesUi(tester);
          expect(
            find.byKey(NotesWorkspaceNavPanel.folderMoveDialogKey),
            findsOneWidget,
          );
          expect(
            find.text(
              'Destination folder no longer exists. It may have been deleted.',
            ),
            findsOneWidget,
          );
          expect(
            (await f.repo.getFolderById(moving.id))?.parentId,
            validDest.id,
          );

          // Injected failure keeps dialog open and state intact.
          spyRepo.injectedMoveError = StateError('Injected move failure');
          final rootOpt = await scrollToMoveOption(
            tester,
            NotesWorkspaceNavPanel.folderMoveRootOptionKey,
            delta: -80.0,
          );
          await tester.tap(rootOpt);
          await settleNotesUi(tester);
          await tester.tap(
            find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
          );
          await settleNotesUi(tester);
          expect(
            find.byKey(NotesWorkspaceNavPanel.folderMoveDialogKey),
            findsOneWidget,
          );
          expect(
            find.textContaining('Injected move failure'),
            findsAtLeastNWidgets(1),
          );
          expect(
            (await f.repo.getFolderById(moving.id))?.parentId,
            validDest.id,
          );
        } finally {
          await unmountNotesTree(tester);
          spyController.dispose();
        }
      }),
    );

    testWidgets(
      '16 & 17. Selected subtree folder, updated breadcrumbs, moved state, and unrelated expansion stay intact',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final oldParent = await f.repo.createFolder(
          id: 'f-old-p',
          name: 'Old Root',
          sortOrder: 10,
        );
        final newParent = await f.repo.createFolder(
          id: 'f-new-p',
          name: 'New Root',
          sortOrder: 11,
        );
        final movedAncestor = await f.repo.createFolder(
          id: 'f-mid-anc',
          name: 'Middle',
          parentId: oldParent.id,
          sortOrder: 0,
        );
        final selectedChild = await f.repo.createFolder(
          id: 'f-sel-leaf',
          name: 'Leaf',
          parentId: movedAncestor.id,
          sortOrder: 0,
        );
        final unrelated = await f.repo.createFolder(
          id: 'f-unrelated',
          name: 'Personal',
          sortOrder: 12,
        );
        final unrelatedChild = await f.repo.createFolder(
          id: 'f-unrelated-c',
          name: 'Journal',
          parentId: unrelated.id,
          sortOrder: 0,
        );

        await f.controller.loadNotes();
        f.controller.setFolderExpanded(unrelated.id, true);
        f.controller.selectFolderDestination(selectedChild.id);
        await f.pumpNotesView(tester);

        expect(
          find.textContaining('Old Root / Middle / Leaf'),
          findsAtLeastNWidgets(1),
        );

        await tester.tap(
          find.byKey(
            NotesWorkspaceNavPanel.folderActionsKey(movedAncestor.id),
          ),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
        );
        await settleNotesUi(tester);

        final newParentOpt = await scrollToMoveOption(
          tester,
          NotesWorkspaceNavPanel.folderMoveOptionKey(newParent.id),
        );
        await tester.tap(newParentOpt);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
        );
        await settleNotesUi(tester);

        expect(f.controller.state.selectedFolderId, selectedChild.id);
        expect(f.controller.state.isFolderExpanded(newParent.id), isTrue);
        expect(f.controller.state.isFolderExpanded(movedAncestor.id), isTrue);
        expect(f.controller.state.isFolderExpanded(unrelated.id), isTrue);
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(unrelatedChild.id)),
          findsOneWidget,
        );
        expect(
          find.textContaining('New Root / Middle / Leaf'),
          findsAtLeastNWidgets(1),
        );
      }),
    );

    testWidgets(
      '18. Open note editor and unsaved edits remain intact after moving folder',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final dest = await f.repo.createFolder(
          id: 'f-edit-dest',
          name: 'Destination',
          sortOrder: 10,
        );
        final folder = await f.repo.createFolder(
          id: 'f-edit-src',
          name: 'Active Docs',
          sortOrder: 11,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'note-keep-open',
            title: 'Original Title',
            content: 'Draft body',
            folderId: folder.id,
          ),
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(folder.id);
        await f.pumpNotesView(tester);

        await tester.tap(find.text('Original Title'));
        await settleNotesUi(tester);
        await tester.enterText(
          editorTitleFieldFinder(),
          'Unsaved Edits Preserved',
        );
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(folder.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
        );
        await settleNotesUi(tester);

        final destOpt = await scrollToMoveOption(
          tester,
          NotesWorkspaceNavPanel.folderMoveOptionKey(dest.id),
        );
        await tester.tap(destOpt);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
        );
        await settleNotesUi(tester);

        expect((await f.repo.getFolderById(folder.id))?.parentId, dest.id);
        final titleField = tester.widget<TextField>(editorTitleFieldFinder());
        expect(titleField.controller?.text, 'Unsaved Edits Preserved');
        expect(
          find.textContaining('Destination / Active Docs'),
          findsAtLeastNWidgets(1),
        );
      }),
    );

    testWidgets(
      '19. Cancelling destination picker leaves hierarchy unchanged',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final parent = await f.repo.createFolder(
          id: 'f-cancel-p',
          name: 'Original Parent',
          sortOrder: 10,
        );
        final child = await f.repo.createFolder(
          id: 'f-cancel-c',
          name: 'Stay Put',
          parentId: parent.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        f.controller.setFolderExpanded(parent.id, true);
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(child.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
        );
        await settleNotesUi(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderMoveRootOptionKey),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderMoveDialogCancelKey),
        );
        await settleNotesUi(tester);

        expect(
          find.byKey(NotesWorkspaceNavPanel.folderMoveDialogKey),
          findsNothing,
        );
        expect((await f.repo.getFolderById(child.id))?.parentId, parent.id);
      }),
    );

    testWidgets(
      '20. Existing create, subfolder, rename, and New Note Here work alongside Move Folder',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(390, 844));
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        // Open drawer & create root folders.
        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey));
        await settleNotesUi(tester);
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
          'Parent Hub',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey),
        );
        await settleNotesUi(tester);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey));
        await settleNotesUi(tester);
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
          'Movable Leaf',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey),
        );
        await settleNotesUi(tester);

        final hub = (await f.repo.getFolders())
            .firstWhere((folder) => folder.name == 'Parent Hub');
        final leaf = (await f.repo.getFolders())
            .firstWhere((folder) => folder.name == 'Movable Leaf');

        // Move 'Movable Leaf' under 'Parent Hub' from mobile drawer.
        final leafActions = find.byKey(
          NotesWorkspaceNavPanel.folderActionsKey(leaf.id),
        );
        await tester.ensureVisible(leafActions);
        await settleNotesUi(tester);
        await tester.tap(leafActions);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
        );
        await settleNotesUi(tester);
        final hubOpt = await scrollToMoveOption(
          tester,
          NotesWorkspaceNavPanel.folderMoveOptionKey(hub.id),
        );
        await tester.tap(hubOpt);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
        );
        await settleNotesUi(tester);
        expect((await f.repo.getFolderById(leaf.id))?.parentId, hub.id);

        // Rename moved child inside drawer.
        await tester.ensureVisible(leafActions);
        await settleNotesUi(tester);
        await tester.tap(leafActions);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
        );
        await settleNotesUi(tester);
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
          'Moved & Renamed',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
        );
        await settleNotesUi(tester);
        expect((await f.repo.getFolderById(leaf.id))?.name, 'Moved & Renamed');

        // Create subfolder & note inside moved folder.
        await tester.ensureVisible(leafActions);
        await settleNotesUi(tester);
        await tester.tap(leafActions);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
        );
        await settleNotesUi(tester);
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
          'Deep Note Folder',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey),
        );
        await settleNotesUi(tester);

        final deep = (await f.repo.getFolders())
            .firstWhere((folder) => folder.name == 'Deep Note Folder');
        expect(deep.parentId, leaf.id);

        final deepActions = find.byKey(
          NotesWorkspaceNavPanel.folderActionsKey(deep.id),
        );
        await tester.ensureVisible(deepActions);
        await settleNotesUi(tester);
        await tester.tap(deepActions);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
        );
        await settleNotesUi(tester);
        await tester.enterText(editorTitleFieldFinder(), 'Mobile Moved Note');
        await tester.pump(const Duration(milliseconds: 650));
        await settleNotesUi(tester);

        final deepNotes = await f.repo.getNotesInFolder(deep.id);
        expect(deepNotes.any((n) => n.title == 'Mobile Moved Note'), isTrue);
      }),
    );
  });
}
