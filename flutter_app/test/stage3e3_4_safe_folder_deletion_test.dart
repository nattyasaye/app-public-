import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/notes_folder_test_harness.dart';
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
    Finder editorTitleFieldFinder() {
      return find.byWidgetPredicate(
        (Widget w) =>
            w is TextField && w.decoration?.hintText == 'Note title...',
      );
    }

    Future<Finder> scrollToDialogOption(
      WidgetTester tester, {
      required Key containerKey,
      required Key optionKey,
    }) async {
      final listScrollable = find.descendant(
        of: find.descendant(
          of: find.byKey(containerKey),
          matching: find.byType(ListView),
        ),
        matching: find.byType(Scrollable),
      );
      final optFinder = find.byKey(optionKey);
      await tester.scrollUntilVisible(
        optFinder,
        80.0,
        scrollable: listScrollable,
      );
      await settleNotesUi(tester);
      await tester.ensureVisible(optFinder);
      await settleNotesUi(tester);
      return optFinder;
    }

    testWidgets(
      '1. Delete Folder appears on custom folders in mobile bottom sheet '
      'with accessible touch target and existing quick actions intact',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(390, 844));
        final custom = await f.repo.createFolder(
          id: 'f-mobile-del',
          name: 'Mobile Folder',
          sortOrder: 10,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(find.byTooltip('Open workspace navigation'));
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
        expect(find.text('Delete Folder'), findsOneWidget);

        final deleteTileSize = tester.getSize(
          find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
        );
        expect(deleteTileSize.height, greaterThanOrEqualTo(48.0));
      }),
    );

    testWidgets(
      '2. Delete Folder appears on custom folders in wide-screen contextual '
      'menu while preserving existing folder actions',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final custom = await f.repo.createFolder(
          id: 'f-wide-del',
          name: 'Wide Folder',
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
        expect(find.text('Delete Folder'), findsOneWidget);

        final menuItemSize = tester.getSize(
          find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
        );
        expect(menuItemSize.height, greaterThanOrEqualTo(48.0));
      }),
    );

    testWidgets(
      '3. Built-in protected folders omit Delete Folder and reject deletion '
      'at controller and repository layers',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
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
            find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
            findsNothing,
          );
          expect(find.text('Delete Folder'), findsNothing);

          await tester.tapAt(const Offset(10, 10));
          await settleNotesUi(tester);

          final ctrlRes = await f.controller.deleteNestedFolder(sysId);
          expect(ctrlRes.ok, isFalse);
          expect(ctrlRes.errorMessage, contains('cannot be deleted'));
          expect(await f.repo.getFolderById(sysId), isNotNull);

          await expectLater(
            () => f.repo.deleteFolder(sysId),
            throwsStateError,
          );
        }
      }),
    );

    testWidgets(
      '4. Folder with one child blocks deletion, displays child count, '
      'offers convenient Move Child Folder action, and has no bypass',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final parent = await f.repo.createFolder(
          id: 'f-parent-single',
          name: 'ParentOne',
          sortOrder: 10,
        );
        final child = await f.repo.createFolder(
          id: 'f-child-single',
          name: 'ChildOne',
          parentId: parent.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(parent.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
        );
        await settleNotesUi(tester);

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
        await settleNotesUi(tester);

        expect(
          find.byKey(NotesWorkspaceNavPanel.folderMoveDialogKey),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderMoveRootOptionKey),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
        );
        await settleNotesUi(tester);

        expect((await f.repo.getFolderById(child.id))?.parentId, isNull);
        expect(await f.repo.getFolderById(parent.id), isNotNull);
      }),
    );

    testWidgets(
      '5. Folder with multiple children blocks deletion, shows count, and '
      'returns to hierarchy without modifying or reparenting children',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(390, 844));
        final parent = await f.repo.createFolder(
          id: 'f-parent-multi',
          name: 'Company',
          sortOrder: 10,
        );
        final c1 = await f.repo.createFolder(
          id: 'f-child-1',
          name: 'Engineering',
          parentId: parent.id,
          sortOrder: 0,
        );
        final c2 = await f.repo.createFolder(
          id: 'f-child-2',
          name: 'Design',
          parentId: parent.id,
          sortOrder: 1,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(find.byTooltip('Open workspace navigation'));
        await settleNotesUi(tester);
        final actionsFinder = find.byKey(
          NotesWorkspaceNavPanel.folderActionsKey(parent.id),
        );
        await tester.ensureVisible(actionsFinder);
        await settleNotesUi(tester);
        await tester.tap(actionsFinder);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
        );
        await settleNotesUi(tester);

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
        await settleNotesUi(tester);

        expect(f.controller.state.expandedFolderIds, contains(parent.id));
        expect((await f.repo.getFolderById(c1.id))?.parentId, parent.id);
        expect((await f.repo.getFolderById(c2.id))?.parentId, parent.id);
        expect(await f.repo.getFolderById(parent.id), isNotNull);

        final ctrlBlocked = await f.controller.deleteNestedFolder(parent.id);
        expect(ctrlBlocked.ok, isFalse);
        expect(ctrlBlocked.errorMessage, contains('2 child folders'));
      }),
    );

    testWidgets(
      '6, 7 & 10. Wide confirmation dialog defaults to parent folder, '
      'explains notes will not be deleted, and excludes deleted folder',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final parent = await f.repo.createFolder(
          id: 'f-parent-default',
          name: 'Projects',
          sortOrder: 10,
        );
        final leaf = await f.repo.createFolder(
          id: 'f-leaf-default',
          name: 'Sprint 9',
          parentId: parent.id,
          sortOrder: 0,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-parent-def',
            title: 'Sprint Notes',
            content: 'Retro items',
            folderId: leaf.id,
          ),
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(leaf.id);
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(leaf.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
        );
        await settleNotesUi(tester);

        expect(
          find.byKey(NotesWorkspaceNavPanel.folderDeleteDialogKey),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'Deleting this folder will not delete its notes.',
          ),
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
        await settleNotesUi(tester);

        expect(await f.repo.getFolderById(leaf.id), isNull);
        expect((await f.repo.getNoteById('n-parent-def'))?.folderId, parent.id);
        expect(f.controller.state.selectedFolderId, parent.id);
      }),
    );

    testWidgets(
      '8, 9 & 11. Custom root folder confirmation defaults to General, '
      'allows choosing nested folder, and cancel leaves everything unchanged',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(390, 844));
        final customRoot = await f.repo.createFolder(
          id: 'f-root-del',
          name: 'Temporary Root',
          sortOrder: 10,
        );
        final destRoot = await f.repo.createFolder(
          id: 'f-dest-root',
          name: 'Archive Hub',
          sortOrder: 11,
        );
        final destNested = await f.repo.createFolder(
          id: 'f-dest-nested',
          name: '2026 Records',
          parentId: destRoot.id,
          sortOrder: 0,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-cancel-check',
            title: 'Stay Put',
            content: 'Body',
            folderId: customRoot.id,
          ),
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(customRoot.id);
        await f.pumpNotesView(tester);

        await tester.tap(find.byTooltip('Open workspace navigation'));
        await settleNotesUi(tester);
        final actionsFinder = find.byKey(
          NotesWorkspaceNavPanel.folderActionsKey(customRoot.id),
        );
        await tester.ensureVisible(actionsFinder);
        await settleNotesUi(tester);
        await tester.tap(actionsFinder);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
        );
        await settleNotesUi(tester);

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
        await settleNotesUi(tester);

        expect(await f.repo.getFolderById(customRoot.id), isNotNull);
        expect(
          (await f.repo.getNoteById('n-cancel-check'))?.folderId,
          customRoot.id,
        );
        expect(f.controller.state.selectedFolderId, customRoot.id);

        // Reopen and choose nested destination folder.
        await tester.ensureVisible(actionsFinder);
        await settleNotesUi(tester);
        await tester.tap(actionsFinder);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
        );
        await settleNotesUi(tester);

        final nestedOpt = await scrollToDialogOption(
          tester,
          containerKey: NotesWorkspaceNavPanel.folderDeleteSheetKey,
          optionKey: NotesWorkspaceNavPanel.folderDeleteOptionKey(
            destNested.id,
          ),
        );
        await tester.tap(nestedOpt);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDeleteConfirmKey),
        );
        await settleNotesUi(tester);

        expect(await f.repo.getFolderById(customRoot.id), isNull);
        expect(
          (await f.repo.getNoteById('n-cancel-check'))?.folderId,
          destNested.id,
        );
        expect(f.controller.state.selectedFolderId, destNested.id);
        expect(f.controller.state.expandedFolderIds, contains(destRoot.id));
      }),
    );

    test(
      '10b, 12, 13, 14, 15 & 16. Safe deletion reassigns active, archived, '
      'and trashed notes while preserving all metadata, AppFlowy JSON, '
      'timestamps, and unrelated folders',
      () => withNotesUnitFixture((f) async {
        final emptyFolder = await f.repo.createFolder(
          id: 'f-empty',
          name: 'Empty',
          sortOrder: 10,
        );
        final targetFolder = await f.repo.createFolder(
          id: 'f-target-del',
          name: 'Source Vault',
          sortOrder: 11,
        );
        final destFolder = await f.repo.createFolder(
          id: 'f-dest-safe',
          name: 'Safe Vault',
          sortOrder: 12,
        );
        final unrelatedFolder = await f.repo.createFolder(
          id: 'f-unrelated',
          name: 'Keep Me',
          sortOrder: 13,
        );

        final createdAt = DateTime.utc(2026, 9, 10, 7, 45);
        final updatedAt = DateTime.utc(2026, 11, 20, 16, 20);
        await f.db.into(f.db.goals).insert(
              GoalsCompanion.insert(
                id: 'goal-12',
                title: 'Goal 12',
                createdAt: createdAt,
              ),
            );
        await f.db.into(f.db.projects).insert(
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

        await f.repo.createNote(activeNote);
        await f.repo.createNote(archivedNote);
        await f.repo.createNote(trashedNote);
        await f.repo.createNote(unrelatedNote);
        await f.controller.loadNotes();

        // Deleting an empty custom folder leaves unrelated folders & notes intact.
        final emptyRes = await f.controller.deleteNestedFolder(
          emptyFolder.id,
          reassignNotesToFolderId: BuiltInNoteFolderIds.general,
        );
        expect(emptyRes.ok, isTrue);
        expect(await f.repo.getFolderById(emptyFolder.id), isNull);
        expect(await f.repo.getFolderById(unrelatedFolder.id), isNotNull);

        // Self-reassignment rejected at both controller and repository layers.
        final selfCtrlRes = await f.controller.deleteNestedFolder(
          targetFolder.id,
          reassignNotesToFolderId: targetFolder.id,
        );
        expect(selfCtrlRes.ok, isFalse);
        await expectLater(
          () => f.repo.deleteFolder(
            targetFolder.id,
            reassignNotesToFolderId: targetFolder.id,
          ),
          throwsStateError,
        );

        // Delete targetFolder -> destFolder.
        final delRes = await f.controller.deleteNestedFolder(
          targetFolder.id,
          reassignNotesToFolderId: destFolder.id,
        );
        expect(delRes.ok, isTrue);
        expect(await f.repo.getFolderById(targetFolder.id), isNull);

        final persistedActive = await f.repo.getNoteById(activeNote.id);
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

        final persistedArchived = await f.repo.getNoteById(archivedNote.id);
        expect(persistedArchived, isNotNull);
        expect(persistedArchived!.folderId, destFolder.id);
        expect(persistedArchived.isArchived, isTrue);
        expect(persistedArchived.isTrashed, isFalse);
        expect(persistedArchived.category, 'reference');
        expect(persistedArchived.updatedAt, updatedAt);

        final persistedTrashed = await f.repo.getNoteById(trashedNote.id);
        expect(persistedTrashed, isNotNull);
        expect(persistedTrashed!.folderId, destFolder.id);
        expect(persistedTrashed.isTrashed, isTrue);
        expect(persistedTrashed.category, 'reflection');
        expect(persistedTrashed.updatedAt, updatedAt);

        expect(
          (await f.repo.getNoteById(unrelatedNote.id))?.folderId,
          unrelatedFolder.id,
        );
        expect(f.controller.state.notes.length, 4);
      }),
    );

    testWidgets(
      '17, 18, 19 & 20. Workspace breadcrumbs, note list, open editor with '
      'unsaved edits, Favorites, and Recently Opened stay consistent',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final parent = await f.repo.createFolder(
          id: 'f-ws-parent',
          name: 'Workspace Root',
          sortOrder: 10,
        );
        final target = await f.repo.createFolder(
          id: 'f-ws-target',
          name: 'Active Sprint',
          parentId: parent.id,
          sortOrder: 0,
        );
        final dest = await f.repo.createFolder(
          id: 'f-ws-dest',
          name: 'Long Term',
          sortOrder: 11,
        );
        final openNote = await f.repo.createNote(
          NoteEntity(
            id: 'n-open-unsaved',
            title: 'Open Draft',
            content: NoteDocumentCodec.fromPlainText('Initial body'),
            folderId: target.id,
            isFavorite: true,
          ),
        );

        await f.controller.loadNotes();
        f.controller.setSearchQuery('');
        f.controller.selectFolderDestination(target.id);
        await f.pumpNotesView(tester);

        // Select note into wide editor and make an unsaved title edit.
        await tester.tap(find.text('Open Draft').last);
        await settleNotesUi(tester);
        await f.controller.recordNoteOpened(openNote.id);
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
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
        );
        await settleNotesUi(tester);

        final destOption = await scrollToDialogOption(
          tester,
          containerKey: NotesWorkspaceNavPanel.folderDeleteDialogKey,
          optionKey: NotesWorkspaceNavPanel.folderDeleteOptionKey(dest.id),
        );
        await tester.tap(destOption);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDeleteConfirmKey),
        );
        await settleNotesUi(tester);

        // Deleted folder removed from nav, selected destination & breadcrumb updated.
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(target.id)),
          findsNothing,
        );
        expect(f.controller.state.selectedFolderId, dest.id);
        expect(
          f.controller.state.expandedFolderIds.contains(target.id),
          isFalse,
        );
        expect(find.textContaining('Long Term'), findsWidgets);

        // Open editor remains mounted with unsaved edit preserved, then flushes cleanly.
        final titleField = tester.widget<TextField>(editorTitleFieldFinder());
        expect(titleField.controller?.text, 'Unsaved Edits Preserved');

        // Wait for autosave flush and verify saved under new destination folder.
        await tester.pump(const Duration(milliseconds: 700));
        await settleNotesUi(tester);
        final saved = await f.repo.getNoteById(openNote.id);
        expect(saved?.title, 'Unsaved Edits Preserved');
        expect(saved?.folderId, dest.id);
        expect(saved?.isFavorite, isTrue);

        // Favorites and Recently Opened continue working cleanly.
        await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
        await settleNotesUi(tester);
        expect(find.text('Unsaved Edits Preserved'), findsWidgets);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.recentKey));
        await settleNotesUi(tester);
        expect(find.text('Unsaved Edits Preserved'), findsWidgets);
      }),
    );

    test(
      '18b. Orphaned descendant selection falls back safely to destination '
      'and preserves unrelated filter state',
      () => withNotesUnitFixture((f) async {
        final parent = await f.repo.createFolder(
          id: 'f-orphan-parent',
          name: 'OrphanParent',
          sortOrder: 10,
        );
        final dest = await f.repo.createFolder(
          id: 'f-orphan-dest',
          name: 'FallbackDest',
          sortOrder: 11,
        );
        await f.controller.loadNotes();
        f.controller.setSortBy('title');
        f.controller.setTagFilter('roadmap');
        // Simulate an orphaned/non-existent descendant folder selection.
        f.controller.setSelectedFolder('non-existent-descendant');

        final res = await f.controller.deleteNestedFolder(
          parent.id,
          reassignNotesToFolderId: dest.id,
        );
        expect(res.ok, isTrue);
        expect(f.controller.state.selectedFolderId, dest.id);
        expect(f.controller.state.sortBy, 'title');
        expect(f.controller.state.tagFilter, 'roadmap');
      }),
    );

    testWidgets(
      '21 & 23. Validation error preserves selected destination choice, '
      'prevents double submission, and handles vanished folder/destination',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final spy = _DeleteFolderRepoSpy(f.repo);
        final spyController = NotesController(
          repository: f.repo,
          folderRepository: spy,
          nowUtcProvider: () => f.fakeNow,
        );

        try {
          final target = await f.repo.createFolder(
            id: 'f-val-target',
            name: 'Source',
            sortOrder: 10,
          );
          final vanishingDest = await f.repo.createFolder(
            id: 'f-val-dest',
            name: 'VanishingDest',
            sortOrder: 11,
          );
          final validDest = await f.repo.createFolder(
            id: 'f-val-valid',
            name: 'StableDest',
            sortOrder: 12,
          );
          await spyController.loadNotes();
          await f.pumpNotesView(tester, customController: spyController);

          await tester.tap(
            find.byKey(NotesWorkspaceNavPanel.folderActionsKey(target.id)),
          );
          await settleNotesUi(tester);
          await tester.tap(
            find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
          );
          await settleNotesUi(tester);

          // User selects vanishingDest, which disappears externally before submit.
          final vanishingOpt = await scrollToDialogOption(
            tester,
            containerKey: NotesWorkspaceNavPanel.folderDeleteDialogKey,
            optionKey: NotesWorkspaceNavPanel.folderDeleteOptionKey(
              vanishingDest.id,
            ),
          );
          await tester.tap(vanishingOpt);
          await settleNotesUi(tester);
          await f.repo.deleteFolder(vanishingDest.id);

          await tester.tap(
            find.byKey(NotesWorkspaceNavPanel.folderDeleteConfirmKey),
          );
          await settleNotesUi(tester);

          // Validation error surfaced inline; selected destination preserved until corrected.
          expect(find.textContaining('no longer exists'), findsWidgets);
          expect(
            find.byKey(NotesWorkspaceNavPanel.folderDeleteDialogKey),
            findsOneWidget,
          );

          // Select validDest with gated repository to assert double-submit guard.
          final validOpt = await scrollToDialogOption(
            tester,
            containerKey: NotesWorkspaceNavPanel.folderDeleteDialogKey,
            optionKey: NotesWorkspaceNavPanel.folderDeleteOptionKey(
              validDest.id,
            ),
          );
          await tester.tap(validOpt);
          await settleNotesUi(tester);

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
          await settleNotesUi(tester);

          expect(await f.repo.getFolderById(target.id), isNull);

          // Missing folder & missing destination controller checks.
          final missingFolderRes =
              await spyController.deleteNestedFolder('missing-folder-id');
          expect(missingFolderRes.ok, isFalse);
          expect(missingFolderRes.errorMessage, contains('no longer exists'));

          final another = await f.repo.createFolder(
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
          expect(await f.repo.getFolderById(another.id), isNotNull);
        } finally {
          await unmountNotesTree(tester);
          spyController.dispose();
        }
      }),
    );

    test(
      '22. SQLite failure during folder deletion rolls back note '
      'reassignment atomically without leaving partial state',
      () => withNotesUnitFixture((f) async {
        final source = await f.repo.createFolder(
          id: 'f-atomic-src',
          name: 'AtomicSrc',
          sortOrder: 10,
        );
        final dest = await f.repo.createFolder(
          id: 'f-atomic-dest',
          name: 'AtomicDest',
          sortOrder: 11,
        );
        final noteA = await f.repo.createNote(
          NoteEntity(
            id: 'n-atomic-a',
            title: 'Atomic A',
            content: NoteDocumentCodec.fromPlainText('A'),
            folderId: source.id,
          ),
        );
        final noteB = await f.repo.createNote(
          NoteEntity(
            id: 'n-atomic-b',
            title: 'Atomic B',
            content: NoteDocumentCodec.fromPlainText('B'),
            folderId: source.id,
            isArchived: true,
          ),
        );
        await f.controller.loadNotes();

        await f.db.customStatement('''
          CREATE TRIGGER block_folder_delete_once
          BEFORE DELETE ON notes_folders
          WHEN OLD.id = 'f-atomic-src'
          BEGIN
            SELECT RAISE(ABORT, 'injected_delete_abort');
          END;
        ''');

        try {
          final failedRes = await f.controller.deleteNestedFolder(
            source.id,
            reassignNotesToFolderId: dest.id,
          );
          expect(failedRes.ok, isFalse);

          // Both DB notes and controller state rolled back cleanly to source.id.
          expect(await f.repo.getFolderById(source.id), isNotNull);
          expect((await f.repo.getNoteById(noteA.id))?.folderId, source.id);
          expect((await f.repo.getNoteById(noteB.id))?.folderId, source.id);
          expect(f.controller.getFolderById(source.id), isNotNull);
          expect(f.controller.state.findById(noteA.id)?.folderId, source.id);
          expect(f.controller.state.findById(noteB.id)?.folderId, source.id);
        } finally {
          await f.db.customStatement(
            'DROP TRIGGER IF EXISTS block_folder_delete_once;',
          );
        }

        // Now deletion succeeds cleanly after failure clears.
        final retryRes = await f.controller.deleteNestedFolder(
          source.id,
          reassignNotesToFolderId: dest.id,
        );
        expect(retryRes.ok, isTrue);
        expect(await f.repo.getFolderById(source.id), isNull);
        expect((await f.repo.getNoteById(noteA.id))?.folderId, dest.id);
        expect((await f.repo.getNoteById(noteB.id))?.folderId, dest.id);
      }),
    );

    testWidgets(
      '24. No regression in New Note Here, New Subfolder, Rename Folder, '
      'Move Folder, or Move Note workflows',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final base = await f.repo.createFolder(
          id: 'f-reg-base',
          name: 'Regression Base',
          sortOrder: 10,
        );
        await f.repo.createFolder(
          id: 'f-reg-other',
          name: 'Other Target',
          sortOrder: 11,
        );
        final note = await f.repo.createNote(
          NoteEntity(
            id: 'n-reg-1',
            title: 'Regression Note',
            content: NoteDocumentCodec.fromPlainText('Body'),
            folderId: base.id,
          ),
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(base.id);
        await f.pumpNotesView(tester);

        // Move Note via controller works seamlessly alongside new deletion support.
        final moveNoteRes = await f.controller.moveNoteBetweenFolders(
          noteId: note.id,
          targetFolderId: 'f-reg-other',
        );
        expect(moveNoteRes.saved, isTrue);

        // Rename Folder via menu works cleanly.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(base.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
        );
        await settleNotesUi(tester);
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
          'Regression Renamed',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
        );
        await settleNotesUi(tester);
        expect(
          (await f.repo.getFolderById(base.id))?.name,
          'Regression Renamed',
        );

        // New Subfolder works cleanly.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(base.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
        );
        await settleNotesUi(tester);
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
          'Child Folder',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey),
        );
        await settleNotesUi(tester);

        final createdChild = f.controller.state.folders
            .where((f) => f.parentId == base.id && f.name == 'Child Folder')
            .firstOrNull;
        expect(createdChild, isNotNull);

        // Move Folder works cleanly.
        await tester.tap(
          find.byKey(
            NotesWorkspaceNavPanel.folderActionsKey(createdChild!.id),
          ),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
        );
        await settleNotesUi(tester);
        final moveOtherOpt = await scrollToDialogOption(
          tester,
          containerKey: NotesWorkspaceNavPanel.folderMoveDialogKey,
          optionKey: NotesWorkspaceNavPanel.folderMoveOptionKey('f-reg-other'),
        );
        await tester.tap(moveOtherOpt);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
        );
        await settleNotesUi(tester);
        expect(
          (await f.repo.getFolderById(createdChild.id))?.parentId,
          'f-reg-other',
        );

        // New Note Here creates note inside target folder cleanly.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(base.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
        );
        await settleNotesUi(tester);
        expect(f.controller.state.selectedFolderId, base.id);
      }),
    );
  });
}
