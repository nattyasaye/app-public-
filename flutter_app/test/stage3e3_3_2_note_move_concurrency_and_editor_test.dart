import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/notes_folder_test_harness.dart';
import 'support/sqlite_test_helper.dart';

class _MoveNoteRepoSpy implements INotesFolderRepository {
  final DriftNotesRepository _inner;
  Completer<void>? assignNoteGate;
  Object? injectedAssignError;
  int assignNoteCallCount = 0;

  _MoveNoteRepoSpy(this._inner);

  @override
  Future<NoteEntity> assignNoteToFolder({
    required String noteId,
    required String folderId,
  }) async {
    assignNoteCallCount++;
    final gate = assignNoteGate;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    if (injectedAssignError != null) {
      throw injectedAssignError!;
    }
    return _inner.assignNoteToFolder(noteId: noteId, folderId: folderId);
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

Finder _editorTitleFieldFinder() {
  return find.byWidgetPredicate(
    (Widget w) => w is TextField && w.decoration?.hintText == 'Note title...',
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.3.3.2 — Move Notes Between Folders', () {
    testWidgets(
      '17. Repeated double-tap submissions invoke repository only once and create no duplicates',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        final gate = Completer<void>();
        final spyRepo = _MoveNoteRepoSpy(f.repo)..assignNoteGate = gate;
        final spyController = NotesController(
          repository: f.repo,
          folderRepository: spyRepo,
          nowUtcProvider: () => f.fakeNow,
        );

        try {
          await setNotesViewport(tester, const Size(1280, 800));
          final dest = await f.repo.createFolder(
            id: 'f-double-dest',
            name: 'Double Tap Safe',
            sortOrder: 10,
          );
          await f.repo.createNote(
            NoteEntity(
              id: 'note-double-tap',
              title: 'Single Submit',
              content: NoteDocumentCodec.fromMarkdown('One move only'),
              folderId: BuiltInNoteFolderIds.general,
            ),
          );
          await spyController.loadNotes();
          await f.pumpNotesView(tester, customController: spyController);

          await tester.tap(
            find.byKey(NotesView.noteCardActionsKey('note-double-tap')),
          );
          await settleNotesUi(tester);
          await tester.tap(find.byKey(NotesView.noteCardMoveToFolderActionKey));
          await settleNotesUi(tester);

          final destOpt = find.byKey(NotesView.noteMoveOptionKey(dest.id));
          await tester.ensureVisible(destOpt);
          await settleNotesUi(tester);
          await tester.tap(destOpt);
          await settleNotesUi(tester);

          await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
          await tester.pump();
          await tester.tap(
            find.byKey(NotesView.noteMoveSubmitKey),
            warnIfMissed: false,
          );
          await tester.pump();
          expect(spyRepo.assignNoteCallCount, 1);

          gate.complete();
          await settleNotesUi(tester);

          expect(spyRepo.assignNoteCallCount, 1);
          expect(
            (await f.repo.getNoteById('note-double-tap'))?.folderId,
            dest.id,
          );
          expect(
            spyController.state.notes
                .where((n) => n.id == 'note-double-tap')
                .length,
            1,
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 120));
          spyController.dispose();
        }
      }),
    );

    testWidgets(
      '18. Open note preserves unsaved title and body edits across move on wide and mobile editors',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        final src = await f.repo.createFolder(
          id: 'f-open-src',
          name: 'Source Room',
          sortOrder: 10,
        );
        final dest = await f.repo.createFolder(
          id: 'f-open-dest',
          name: 'Destination Room',
          sortOrder: 11,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'note-open-edit',
            title: 'Initial Note',
            content: NoteDocumentCodec.fromMarkdown('Initial body line'),
            folderId: src.id,
          ),
        );
        await f.controller.loadNotes();

        // 18a: Wide embedded editor while viewing Source Room.
        await setNotesViewport(tester, const Size(1280, 800));
        f.controller.selectFolderDestination(src.id);
        await f.pumpNotesView(tester);

        await tester.tap(find.text('Initial Note'));
        await settleNotesUi(tester);

        // Enter edit mode before making unsaved title & body edits.
        await tester.tap(find.text('Edit text'));
        await settleNotesUi(tester);
        await tester.enterText(
          _editorTitleFieldFinder(),
          'Unsaved Wide Title',
        );
        final wideEditor = tester.widget<AppFlowyEditor>(
          find.byType(AppFlowyEditor),
        );
        final wideFirstNode =
            wideEditor.editorState.document.root.children.first;
        final wideTx = wideEditor.editorState.transaction
          ..insertText(
            wideFirstNode,
            wideFirstNode.delta?.length ?? 0,
            ' + Wide Unsaved Body',
          );
        await wideEditor.editorState.apply(wideTx);
        await tester.pump(const Duration(milliseconds: 50));

        // Move from editor overflow menu.
        await tester.tap(find.byKey(NotesView.noteEditorOverflowMenuKey));
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesView.noteEditorMoveToFolderActionKey),
        );
        await settleNotesUi(tester);

        final destOpt = find.byKey(NotesView.noteMoveOptionKey(dest.id));
        await tester.ensureVisible(destOpt);
        await settleNotesUi(tester);
        await tester.tap(destOpt);
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
        await settleNotesUi(tester);

        // Editor stayed open on the same note with unsaved edits intact.
        expect(_editorTitleFieldFinder(), findsOneWidget);
        expect(
          tester.widget<TextField>(_editorTitleFieldFinder()).controller?.text,
          'Unsaved Wide Title',
        );
        final afterMoveEditor = tester.widget<AppFlowyEditor>(
          find.byType(AppFlowyEditor),
        );
        expect(
          afterMoveEditor.editorState.document.root.children.first.delta
              ?.toPlainText(),
          contains('Wide Unsaved Body'),
        );
        expect(find.text('Destination Room'), findsAtLeastNWidgets(1));

        // Let debounced autosave flush and confirm saved edits keep new folderId.
        await tester.pump(const Duration(milliseconds: 650));
        await settleNotesUi(tester);
        final savedWide = await f.repo.getNoteById('note-open-edit');
        expect(savedWide?.folderId, dest.id);
        expect(savedWide?.title, 'Unsaved Wide Title');
        expect(
          NoteDocumentCodec.toPlainText(savedWide?.content),
          contains('Wide Unsaved Body'),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 120));

        // 18b: Mobile pushed editor preserves unsaved edits across move back to Source Room.
        await setNotesViewport(tester, const Size(390, 844));
        f.controller.selectFolderDestination(dest.id);
        await f.pumpNotesView(tester);

        await tester.tap(find.text('Unsaved Wide Title'));
        await settleNotesUi(tester);

        await tester.tap(find.text('Edit text'));
        await settleNotesUi(tester);
        await tester.enterText(
          _editorTitleFieldFinder(),
          'Unsaved Mobile Title',
        );
        final mobEditor = tester.widget<AppFlowyEditor>(
          find.byType(AppFlowyEditor),
        );
        final mobFirstNode = mobEditor.editorState.document.root.children.first;
        final mobTx = mobEditor.editorState.transaction
          ..insertText(
            mobFirstNode,
            mobFirstNode.delta?.length ?? 0,
            ' + Mobile Unsaved',
          );
        await mobEditor.editorState.apply(mobTx);
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tap(find.byKey(NotesView.noteEditorOverflowMenuKey));
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesView.noteEditorMoveToFolderActionKey),
        );
        await settleNotesUi(tester);

        final srcOpt = find.byKey(NotesView.noteMoveOptionKey(src.id));
        await tester.ensureVisible(srcOpt);
        await settleNotesUi(tester);
        await tester.tap(srcOpt);
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
        await settleNotesUi(tester);

        expect(
          tester.widget<TextField>(_editorTitleFieldFinder()).controller?.text,
          'Unsaved Mobile Title',
        );
        await tester.pump(const Duration(milliseconds: 650));
        await settleNotesUi(tester);
        final savedMobile = await f.repo.getNoteById('note-open-edit');
        expect(savedMobile?.folderId, src.id);
        expect(savedMobile?.title, 'Unsaved Mobile Title');
        expect(
          NoteDocumentCodec.toPlainText(savedMobile?.content),
          contains('Mobile Unsaved'),
        );
      }),
    );

    testWidgets(
      '19. Source and destination note lists and counts refresh immediately after move',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final src = await f.repo.createFolder(
          id: 'f-list-src',
          name: 'Inbox Drafts',
          sortOrder: 10,
        );
        final dest = await f.repo.createFolder(
          id: 'f-list-dest',
          name: 'Final Specs',
          sortOrder: 11,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'note-relocate-list',
            title: 'Relocating Spec',
            content: NoteDocumentCodec.fromMarkdown('Spec contents'),
            folderId: src.id,
          ),
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(src.id);
        await f.pumpNotesView(tester);

        expect(
          find.byKey(const ValueKey<String>('note-card-note-relocate-list')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(NotesView.noteCardActionsKey('note-relocate-list')),
        );
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteCardMoveToFolderActionKey));
        await settleNotesUi(tester);

        final destOpt = find.byKey(NotesView.noteMoveOptionKey(dest.id));
        await tester.ensureVisible(destOpt);
        await settleNotesUi(tester);
        await tester.tap(destOpt);
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
        await settleNotesUi(tester);

        // Source folder list updated immediately.
        expect(
          find.byKey(const ValueKey<String>('note-card-note-relocate-list')),
          findsNothing,
        );

        // Destination folder list shows moved note immediately.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(dest.id)),
        );
        await settleNotesUi(tester);
        expect(
          find.byKey(const ValueKey<String>('note-card-note-relocate-list')),
          findsOneWidget,
        );
      }),
    );

    testWidgets(
      '20. Folder create, rename, and folder-move continue working without folder hierarchy/sort changes and folder menus omit note moves',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final hub = await f.repo.createFolder(
          id: 'f-hub-20',
          name: 'Hub',
          sortOrder: 10,
        );
        final folderA = await f.repo.createFolder(
          id: 'f-alpha-20',
          name: 'Alpha Folder',
          sortOrder: 11,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'note-20',
            title: 'Project Note 20',
            content: NoteDocumentCodec.fromMarkdown(
              'Keep folder actions intact',
            ),
            folderId: BuiltInNoteFolderIds.general,
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        // Folder menu has folder actions only (no note move action).
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(folderA.id)),
        );
        await settleNotesUi(tester);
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
          find.byKey(NotesView.noteCardMoveToFolderActionKey),
          findsNothing,
        );
        await tester.tapAt(const Offset(10, 10));
        await settleNotesUi(tester);

        // Move note into Alpha Folder; verify folder hierarchy & sortOrder stay untouched.
        await tester.tap(find.byKey(NotesView.noteCardActionsKey('note-20')));
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteCardMoveToFolderActionKey));
        await settleNotesUi(tester);
        final alphaOpt = find.byKey(NotesView.noteMoveOptionKey(folderA.id));
        await tester.ensureVisible(alphaOpt);
        await settleNotesUi(tester);
        await tester.tap(alphaOpt);
        await settleNotesUi(tester);
        await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
        await settleNotesUi(tester);

        expect((await f.repo.getFolderById(hub.id))?.sortOrder, 10);
        expect((await f.repo.getFolderById(folderA.id))?.sortOrder, 11);
        expect((await f.repo.getFolderById(folderA.id))?.parentId, isNull);

        // Rename Alpha Folder, move it under Hub, and create a subfolder.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(folderA.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
        );
        await settleNotesUi(tester);
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
          'Beta Folder',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
        );
        await settleNotesUi(tester);
        expect((await f.repo.getFolderById(folderA.id))?.name, 'Beta Folder');

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(folderA.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
        );
        await settleNotesUi(tester);
        final hubMoveOpt = find.byKey(
          NotesWorkspaceNavPanel.folderMoveOptionKey(hub.id),
        );
        final dialogListScrollable = find.descendant(
          of: find.descendant(
            of: find.byKey(NotesWorkspaceNavPanel.folderMoveDialogKey),
            matching: find.byType(ListView),
          ),
          matching: find.byType(Scrollable),
        );
        await tester.drag(dialogListScrollable, const Offset(0, -120));
        await settleNotesUi(tester);
        await tester.ensureVisible(hubMoveOpt);
        await settleNotesUi(tester);
        await tester.tap(hubMoveOpt);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
        );
        await settleNotesUi(tester);
        expect((await f.repo.getFolderById(folderA.id))?.parentId, hub.id);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(folderA.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
        );
        await settleNotesUi(tester);
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
          'Gamma Subfolder',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey),
        );
        await settleNotesUi(tester);

        final gamma = (await f.repo.getFolders())
            .firstWhere((folder) => folder.name == 'Gamma Subfolder');
        expect(gamma.parentId, folderA.id);
        expect((await f.repo.getNoteById('note-20'))?.folderId, folderA.id);
      }),
    );
  });
}
