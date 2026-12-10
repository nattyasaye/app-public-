import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/notes_folder_test_harness.dart';
import 'support/sqlite_test_helper.dart';

class _DelayedCreateFolderRepoSpy implements INotesFolderRepository {
  final DriftNotesRepository _inner;
  Completer<void>? createFolderGate;
  int createFolderCallCount = 0;

  _DelayedCreateFolderRepoSpy(this._inner);

  @override
  Future<NoteFolderEntity> createFolder({
    String? id,
    required String name,
    String? parentId,
    int? sortOrder,
  }) async {
    createFolderCallCount++;
    final gate = createFolderGate;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    return _inner.createFolder(
      id: id,
      name: name,
      parentId: parentId,
      sortOrder: sortOrder,
    );
  }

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

  @override
  Future<NoteFolderEntity> renameFolder({
    required String folderId,
    required String newName,
  }) =>
      _inner.renameFolder(folderId: folderId, newName: newName);
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.3.1 — Root Folder Creation and Validation', () {
    testWidgets(
      '1. Creating a root folder adds it, preserves system folders, and selects it',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey),
        );
        await settleNotesUi(tester);

        expect(
          find.byKey(NotesWorkspaceNavPanel.folderDialogKey),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
          '  Work Projects  ',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey),
        );
        await settleNotesUi(tester);

        expect(
          find.byKey(NotesWorkspaceNavPanel.folderDialogKey),
          findsNothing,
        );
        final persistedFolders = await f.repo.getFolders();
        final created = persistedFolders
            .where((folder) => folder.name == 'Work Projects')
            .firstOrNull;
        expect(created, isNotNull);
        expect(created!.parentId, isNull);
        expect(created.isSystem, isFalse);

        // System folders remain intact.
        for (final sysId in BuiltInNoteFolderIds.allIds) {
          expect(
            persistedFolders.any((folder) => folder.id == sysId),
            isTrue,
          );
          expect(
            find.byKey(NotesWorkspaceNavPanel.folderItemKey(sysId)),
            findsOneWidget,
          );
        }

        // Newly created folder is visible and selected.
        expect(f.controller.state.selectedFolderId, created.id);
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(created.id)),
          findsOneWidget,
        );
      }),
    );

    testWidgets(
      '2. Blank/whitespace root folder name shows validation error without closing dialog',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);
        final initialCount = (await f.repo.getFolders()).length;

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey),
        );
        await settleNotesUi(tester);

        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
          '   ',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey),
        );
        await settleNotesUi(tester);

        expect(
          find.byKey(NotesWorkspaceNavPanel.folderDialogKey),
          findsOneWidget,
        );
        expect(find.text('Folder name cannot be empty.'), findsOneWidget);
        expect((await f.repo.getFolders()).length, initialCount);
      }),
    );

    testWidgets(
      '3. Duplicate sibling and reserved root names are rejected inline without closing dialog',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        await f.repo.createFolder(id: 'f-work', name: 'Work', sortOrder: 10);
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey),
        );
        await settleNotesUi(tester);

        // Case-insensitive duplicate against custom root folder.
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
          'wOrK',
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
          find.text('A folder named "wOrK" already exists in this location.'),
          findsOneWidget,
        );
        expect(f.controller.state.errorMessage, isNull);

        // Reserved view name at root.
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
          'Favorites',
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
          find.text('"Favorites" is a reserved view name.'),
          findsOneWidget,
        );

        // Duplicate against built-in folder name (e.g. Learning).
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
          'learning',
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
          find.text(
            'A folder named "learning" already exists in this location.',
          ),
          findsOneWidget,
        );
      }),
    );

    testWidgets(
      '15. Repeated dialog submission while async create is in flight creates only one folder',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        final gate = Completer<void>();
        final spyRepo = _DelayedCreateFolderRepoSpy(f.repo)
          ..createFolderGate = gate;
        final spyController = NotesController(
          repository: f.repo,
          folderRepository: spyRepo,
          nowUtcProvider: () => f.fakeNow,
        );
        try {
          await setNotesViewport(tester, const Size(1280, 800));
          await spyController.loadNotes();
          await f.pumpNotesView(tester, customController: spyController);

          await tester.tap(
            find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey),
          );
          await settleNotesUi(tester);
          await tester.enterText(
            find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
            'Once Only',
          );

          // Tap submit twice while async folder creation is pending.
          await tester.tap(
            find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey),
          );
          await tester.pump();
          await tester.tap(
            find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey),
            warnIfMissed: false,
          );
          await tester.pump();

          expect(spyRepo.createFolderCallCount, 1);

          gate.complete();
          await settleNotesUi(tester);

          expect(spyRepo.createFolderCallCount, 1);
          final matches = (await f.repo.getFolders())
              .where((folder) => folder.name == 'Once Only')
              .toList();
          expect(matches.length, 1);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 120));
          spyController.dispose();
        }
      }),
    );
  });
}
