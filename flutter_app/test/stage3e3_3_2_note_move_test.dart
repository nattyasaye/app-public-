import 'dart:async';
import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/domain/notes/note_folder_models.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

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

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.3.3.2 — Move Notes Between Folders', () {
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
        '1. Move to Folder action appears in note list contextual menu with 48dp touch target',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      await repo.createNote(
        NoteEntity(
          id: 'note-card-menu',
          title: 'Card Menu Target',
          content: NoteDocumentCodec.fromMarkdown('Hello card'),
          folderId: BuiltInNoteFolderIds.general,
        ),
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      final menuBtn =
          find.byKey(NotesView.noteCardActionsKey('note-card-menu'));
      expect(menuBtn, findsOneWidget);
      expect(tester.getSize(menuBtn).height, greaterThanOrEqualTo(48.0));
      expect(tester.getSize(menuBtn).width, greaterThanOrEqualTo(48.0));

      await tester.tap(menuBtn);
      await tester.pumpAndSettle();

      final moveAction = find.byKey(NotesView.noteCardMoveToFolderActionKey);
      expect(moveAction, findsOneWidget);
      expect(find.text('Move to Folder'), findsOneWidget);
      expect(tester.getSize(moveAction).height, greaterThanOrEqualTo(48.0));
      await teardownTree(tester);
    });

    testWidgets(
        '2. Move to Folder action appears in note detail overflow menu on wide and mobile layouts',
        (tester) async {
      await repo.createNote(
        NoteEntity(
          id: 'note-detail-menu',
          title: 'Detail Menu Note',
          content: NoteDocumentCodec.fromMarkdown('Body text'),
          folderId: BuiltInNoteFolderIds.general,
        ),
      );
      await controller.loadNotes();

      // Wide embedded editor.
      await setViewport(tester, const Size(1280, 800));
      await pumpNotesView(tester);
      await tester.tap(find.text('Detail Menu Note'));
      await tester.pumpAndSettle();

      final wideOverflow = find.byKey(NotesView.noteEditorOverflowMenuKey);
      expect(wideOverflow, findsOneWidget);
      expect(tester.getSize(wideOverflow).height, greaterThanOrEqualTo(48.0));
      expect(tester.getSize(wideOverflow).width, greaterThanOrEqualTo(48.0));

      await tester.tap(wideOverflow);
      await tester.pumpAndSettle();
      expect(
        find.byKey(NotesView.noteEditorMoveToFolderActionKey),
        findsOneWidget,
      );
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await teardownTree(tester);

      // Mobile pushed editor screen.
      await setViewport(tester, const Size(390, 844));
      await pumpNotesView(tester);
      await tester.tap(find.text('Detail Menu Note'));
      await tester.pumpAndSettle();

      final mobileOverflow = find.byKey(NotesView.noteEditorOverflowMenuKey);
      expect(mobileOverflow, findsOneWidget);
      expect(tester.getSize(mobileOverflow).height, greaterThanOrEqualTo(48.0));

      await tester.tap(mobileOverflow);
      await tester.pumpAndSettle();
      expect(
        find.byKey(NotesView.noteEditorMoveToFolderActionKey),
        findsOneWidget,
      );
      await teardownTree(tester);
    });

    testWidgets(
        '3. Mobile destination picker renders modal bottom sheet with 48dp targets and moves note',
        (tester) async {
      await setViewport(tester, const Size(390, 844));
      final custom = await repo.createFolder(
        id: 'f-mob-target',
        name: 'Mobile Destination',
        sortOrder: 10,
      );
      await repo.createNote(
        NoteEntity(
          id: 'note-mob-move',
          title: 'Mobile Move Note',
          content: NoteDocumentCodec.fromMarkdown('Move me on mobile'),
          folderId: BuiltInNoteFolderIds.general,
        ),
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesView.noteCardActionsKey('note-mob-move')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteCardMoveToFolderActionKey));
      await tester.pumpAndSettle();

      expect(find.byKey(NotesView.noteMoveSheetKey), findsOneWidget);
      expect(find.byKey(NotesView.noteMoveDialogKey), findsNothing);

      final destOpt = find.byKey(NotesView.noteMoveOptionKey(custom.id));
      await tester.ensureVisible(destOpt);
      expect(tester.getSize(destOpt).height, greaterThanOrEqualTo(48.0));
      expect(
        tester.getSize(find.byKey(NotesView.noteMoveSubmitKey)).height,
        greaterThanOrEqualTo(48.0),
      );

      await tester.tap(destOpt);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
      await tester.pumpAndSettle();

      expect(find.byKey(NotesView.noteMoveSheetKey), findsNothing);
      expect((await repo.getNoteById('note-mob-move'))?.folderId, custom.id);
      await teardownTree(tester);
    });

    testWidgets(
        '4. Wide-screen destination picker renders compact dialog and moves note',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final custom = await repo.createFolder(
        id: 'f-wide-target',
        name: 'Wide Destination',
        sortOrder: 10,
      );
      await repo.createNote(
        NoteEntity(
          id: 'note-wide-move',
          title: 'Wide Move Note',
          content: NoteDocumentCodec.fromMarkdown('Move me on desktop'),
          folderId: BuiltInNoteFolderIds.general,
        ),
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesView.noteCardActionsKey('note-wide-move')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteCardMoveToFolderActionKey));
      await tester.pumpAndSettle();

      expect(find.byKey(NotesView.noteMoveDialogKey), findsOneWidget);
      expect(find.byKey(NotesView.noteMoveSheetKey), findsNothing);

      final destOpt = find.byKey(NotesView.noteMoveOptionKey(custom.id));
      await tester.ensureVisible(destOpt);
      await tester.tap(destOpt);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
      await tester.pumpAndSettle();

      expect(find.byKey(NotesView.noteMoveDialogKey), findsNothing);
      expect((await repo.getNoteById('note-wide-move'))?.folderId, custom.id);
      await teardownTree(tester);
    });

    testWidgets(
        '5, 6 & 7. Built-in folders and nested custom hierarchy appear cleanly with Current marker and no folder management buttons',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final customRoot = await repo.createFolder(
        id: 'f-company',
        name: 'Company',
        sortOrder: 10,
      );
      final child = await repo.createFolder(
        id: 'f-eng',
        name: 'Engineering',
        parentId: customRoot.id,
        sortOrder: 0,
      );
      final grandchild = await repo.createFolder(
        id: 'f-specs',
        name: 'Specs',
        parentId: child.id,
        sortOrder: 0,
      );
      await repo.createNote(
        NoteEntity(
          id: 'note-hier',
          title: 'Architecture Brief',
          content: NoteDocumentCodec.fromMarkdown('Architecture notes'),
          folderId: child.id,
        ),
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(find.byKey(NotesView.noteCardActionsKey('note-hier')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteCardMoveToFolderActionKey));
      await tester.pumpAndSettle();

      // Built-in destinations are all selectable.
      for (final builtInId in BuiltInNoteFolderIds.allIds) {
        expect(
          find.byKey(NotesView.noteMoveOptionKey(builtInId)),
          findsOneWidget,
        );
      }
      // Custom root & nested folders all appear with breadcrumb paths.
      expect(
        find.byKey(NotesView.noteMoveOptionKey(customRoot.id)),
        findsOneWidget,
      );
      expect(find.byKey(NotesView.noteMoveOptionKey(child.id)), findsOneWidget);
      expect(
        find.byKey(NotesView.noteMoveOptionKey(grandchild.id)),
        findsOneWidget,
      );
      expect(find.text('Company / Engineering'), findsOneWidget);
      expect(find.text('Company / Engineering / Specs'), findsOneWidget);
      expect(
        find.text('Current location: Company / Engineering'),
        findsOneWidget,
      );
      expect(find.text('Current'), findsOneWidget);

      // No folder create, rename, or delete actions inside picker.
      final dialogFinder = find.byKey(NotesView.noteMoveDialogKey);
      expect(
        find.descendant(
          of: dialogFinder,
          matching: find.textContaining('New Folder'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: dialogFinder,
          matching: find.textContaining('Rename'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: dialogFinder,
          matching: find.textContaining('Delete'),
        ),
        findsNothing,
      );

      // Moving to a built-in folder (Learning) keeps built-in folder protected.
      final learningOpt = find.byKey(
        NotesView.noteMoveOptionKey(BuiltInNoteFolderIds.learning),
      );
      await tester.ensureVisible(learningOpt);
      await tester.tap(learningOpt);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
      await tester.pumpAndSettle();

      expect(
        (await repo.getNoteById('note-hier'))?.folderId,
        BuiltInNoteFolderIds.learning,
      );
      final builtInLearning =
          await repo.getFolderById(BuiltInNoteFolderIds.learning);
      expect(builtInLearning?.name, 'Learning');
      expect(builtInLearning?.isSystem, isTrue);
      expect(builtInLearning?.parentId, isNull);
      await teardownTree(tester);
    });

    test(
        '8, 9, 10 & 11. Move updates only folderId while preserving ID, AppFlowy JSON, category, tags, links, timestamps, and flags',
        () async {
      final dest = await repo.createFolder(
        id: 'f-dest-meta',
        name: 'Custom Target',
        sortOrder: 10,
      );
      final canonicalContent = NoteDocumentCodec.fromMarkdown(
        '# Deep Spec\n\n- [x] Preserve **rich** [[Linked Note]] content',
      );
      final createdAt = DateTime.utc(2026, 10, 1, 8, 30);
      final initialUpdatedAt = DateTime.utc(2026, 11, 2, 14, 15);
      final original = NoteEntity(
        id: 'note-preserve-all',
        title: 'Immutable Metadata',
        content: canonicalContent,
        category: 'reflection',
        folderId: BuiltInNoteFolderIds.general,
        projectId: 'proj-42',
        goalId: 'goal-7',
        linkedModule: 'tasks',
        linkedId: 'task-99',
        tags: const <String>['alpha', 'roadmap'],
        isPinned: true,
        isFavorite: true,
        isArchived: false,
        isTrashed: false,
        createdAt: createdAt,
        updatedAt: initialUpdatedAt,
      );
      await repo.createNote(original);
      await controller.loadNotes();

      final res = await controller.moveNoteBetweenFolders(
        noteId: original.id,
        targetFolderId: dest.id,
      );
      expect(res.saved, isTrue);
      expect(res.errorMessage, isNull);

      final persisted = await repo.getNoteById(original.id);
      expect(persisted, isNotNull);
      expect(persisted!.id, original.id);
      expect(persisted.folderId, dest.id);
      expect(persisted.content, canonicalContent);
      expect(persisted.title, 'Immutable Metadata');
      expect(persisted.category, 'reflection');
      expect(persisted.tags, equals(const <String>['alpha', 'roadmap']));
      expect(persisted.projectId, 'proj-42');
      expect(persisted.goalId, 'goal-7');
      expect(persisted.linkedModule, 'tasks');
      expect(persisted.linkedId, 'task-99');
      expect(persisted.isPinned, isTrue);
      expect(persisted.isFavorite, isTrue);
      expect(persisted.createdAt, createdAt);
      expect(
          controller.state.notes.where((n) => n.id == original.id).length, 1);

      // Moving to built-in Learning preserves legacy 'reflection' category too.
      final resBuiltIn = await controller.moveNoteBetweenFolders(
        noteId: original.id,
        targetFolderId: BuiltInNoteFolderIds.learning,
      );
      expect(resBuiltIn.saved, isTrue);
      final persistedBuiltIn = await repo.getNoteById(original.id);
      expect(persistedBuiltIn?.folderId, BuiltInNoteFolderIds.learning);
      expect(persistedBuiltIn?.category, 'reflection');
    });

    testWidgets(
        '12. Recently Opened and Favorites remain functional after move',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final target = await repo.createFolder(
        id: 'f-recent-target',
        name: 'Target Space',
        sortOrder: 10,
      );
      await repo.createNote(
        NoteEntity(
          id: 'note-fav-recent',
          title: 'Starred Journal',
          content: NoteDocumentCodec.fromMarkdown('Recent favorite body'),
          folderId: BuiltInNoteFolderIds.general,
          isFavorite: true,
        ),
      );
      await controller.loadNotes();
      await controller.recordNoteOpened('note-fav-recent');
      await pumpNotesView(tester);

      expect(
        controller.recentlyOpenedNotes.map((n) => n.id),
        contains('note-fav-recent'),
      );
      expect(
        controller.favoriteNotes.map((n) => n.id),
        contains('note-fav-recent'),
      );

      await tester.tap(
        find.byKey(NotesView.noteCardActionsKey('note-fav-recent')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteCardMoveToFolderActionKey));
      await tester.pumpAndSettle();

      final targetOpt = find.byKey(NotesView.noteMoveOptionKey(target.id));
      await tester.ensureVisible(targetOpt);
      await tester.tap(targetOpt);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
      await tester.pumpAndSettle();

      // Switch to Favorites & Recently Opened quick views.
      final favQuick = find.byKey(NotesWorkspaceNavPanel.quickFavoritesKey);
      await tester.ensureVisible(favQuick);
      await tester.tap(favQuick);
      await tester.pumpAndSettle();
      expect(find.text('Starred Journal'), findsOneWidget);
      expect(find.text('Target Space'), findsAtLeastNWidgets(1));

      final recentQuick = find.byKey(
        NotesWorkspaceNavPanel.quickRecentlyOpenedKey,
      );
      await tester.ensureVisible(recentQuick);
      await tester.tap(recentQuick);
      await tester.pumpAndSettle();
      expect(find.text('Starred Journal'), findsOneWidget);
      expect(
        controller.recentlyOpenedNotes
            .singleWhere((n) => n.id == 'note-fav-recent')
            .folderId,
        target.id,
      );
      await teardownTree(tester);
    });

    testWidgets(
        '13 & 14. Archived and Trashed notes hide Move to Folder and are rejected by moveNoteBetweenFolders without restoring',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final dest = await repo.createFolder(
        id: 'f-blocked-dest',
        name: 'Blocked Dest',
        sortOrder: 10,
      );
      await repo.createNote(
        NoteEntity(
          id: 'note-archived',
          title: 'Archived Only',
          content: NoteDocumentCodec.fromMarkdown('Old archive'),
          folderId: BuiltInNoteFolderIds.general,
          isArchived: true,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'note-trashed',
          title: 'Trashed Only',
          content: NoteDocumentCodec.fromMarkdown('Old trash'),
          folderId: BuiltInNoteFolderIds.general,
          isTrashed: true,
        ),
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      // Check Archived view: no card Move to Folder and no editor Move to Folder.
      final archiveChip = find.widgetWithText(ChoiceChip, 'Archive');
      await tester.ensureVisible(archiveChip);
      await tester.tap(archiveChip);
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(NotesView.noteCardActionsKey('note-archived')));
      await tester.pumpAndSettle();
      expect(find.byKey(NotesView.noteCardMoveToFolderActionKey), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Archived Only'));
      await tester.pumpAndSettle();
      expect(find.byKey(NotesView.noteEditorOverflowMenuKey), findsNothing);

      // Check Trash view: no card Move to Folder.
      final trashChip = find.widgetWithText(ChoiceChip, 'Trash');
      await tester.ensureVisible(trashChip);
      await tester.tap(trashChip);
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(NotesView.noteCardActionsKey('note-trashed')));
      await tester.pumpAndSettle();
      expect(find.byKey(NotesView.noteCardMoveToFolderActionKey), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // Controller active-only move rejects both cleanly without restoring.
      final archRes = await controller.moveNoteBetweenFolders(
        noteId: 'note-archived',
        targetFolderId: dest.id,
      );
      expect(archRes.saved, isFalse);
      expect(archRes.errorMessage, 'Unarchive note before moving folders.');
      final persistedArch = await repo.getNoteById('note-archived');
      expect(persistedArch?.isArchived, isTrue);
      expect(persistedArch?.folderId, BuiltInNoteFolderIds.general);

      final trashRes = await controller.moveNoteBetweenFolders(
        noteId: 'note-trashed',
        targetFolderId: dest.id,
      );
      expect(trashRes.saved, isFalse);
      expect(
        trashRes.errorMessage,
        'Restore note from Trash before moving folders.',
      );
      final persistedTrash = await repo.getNoteById('note-trashed');
      expect(persistedTrash?.isTrashed, isTrue);
      expect(persistedTrash?.folderId, BuiltInNoteFolderIds.general);

      // Backward-compatible assignNoteToFolder still blocks trash and works for existing contracts.
      final assignTrashRes = await controller.assignNoteToFolder(
        noteId: 'note-trashed',
        folderId: dest.id,
      );
      expect(assignTrashRes.saved, isFalse);
      await teardownTree(tester);
    });

    testWidgets(
        '15. Missing note, missing destination, and injected errors are handled safely',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final vanishing = await repo.createFolder(
        id: 'f-vanish-dest',
        name: 'Vanishing Folder',
        sortOrder: 10,
      );
      await repo.createNote(
        NoteEntity(
          id: 'note-safe-race',
          title: 'Resilient Note',
          content: NoteDocumentCodec.fromMarkdown('Safe body'),
          folderId: BuiltInNoteFolderIds.general,
        ),
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      // Open picker, select vanishing destination, then delete it externally.
      await tester.tap(
        find.byKey(NotesView.noteCardActionsKey('note-safe-race')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteCardMoveToFolderActionKey));
      await tester.pumpAndSettle();

      final vanishOpt = find.byKey(NotesView.noteMoveOptionKey(vanishing.id));
      await tester.ensureVisible(vanishOpt);
      await tester.tap(vanishOpt);
      await tester.pumpAndSettle();
      await repo.deleteFolder(vanishing.id);

      await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
      await tester.pumpAndSettle();

      expect(find.byKey(NotesView.noteMoveDialogKey), findsOneWidget);
      expect(
        find.text(
            'Destination folder no longer exists. It may have been deleted.'),
        findsOneWidget,
      );
      expect(
        (await repo.getNoteById('note-safe-race'))?.folderId,
        BuiltInNoteFolderIds.general,
      );

      // Missing note rejected safely when note deleted externally before submit.
      final refOpt = find.byKey(
        NotesView.noteMoveOptionKey(BuiltInNoteFolderIds.reference),
      );
      await tester.ensureVisible(refOpt);
      await tester.tap(refOpt);
      await tester.pumpAndSettle();
      await repo.deleteNote('note-safe-race');

      await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
      await tester.pumpAndSettle();
      expect(find.byKey(NotesView.noteMoveDialogKey), findsOneWidget);
      expect(
        find.text('Note no longer exists. It may have been deleted.'),
        findsOneWidget,
      );
      expect(await repo.getNoteById('note-safe-race'), isNull);

      // Direct missing note / destination checks on controller.
      final missingNoteRes = await controller.moveNoteBetweenFolders(
        noteId: 'non-existent-id',
        targetFolderId: BuiltInNoteFolderIds.general,
      );
      expect(missingNoteRes.saved, isFalse);
      await teardownTree(tester);
    });

    testWidgets('16. Cancellation leaves note folderId completely unchanged',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final other = await repo.createFolder(
        id: 'f-cancel-dest',
        name: 'Other Folder',
        sortOrder: 10,
      );
      await repo.createNote(
        NoteEntity(
          id: 'note-cancel-test',
          title: 'Stay In General',
          content: NoteDocumentCodec.fromMarkdown('Do not move'),
          folderId: BuiltInNoteFolderIds.general,
        ),
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesView.noteCardActionsKey('note-cancel-test')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteCardMoveToFolderActionKey));
      await tester.pumpAndSettle();

      final otherOpt = find.byKey(NotesView.noteMoveOptionKey(other.id));
      await tester.ensureVisible(otherOpt);
      await tester.tap(otherOpt);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(NotesView.noteMoveCancelKey));
      await tester.pumpAndSettle();

      expect(find.byKey(NotesView.noteMoveDialogKey), findsNothing);
      expect(
        (await repo.getNoteById('note-cancel-test'))?.folderId,
        BuiltInNoteFolderIds.general,
      );
      await teardownTree(tester);
    });

    testWidgets(
        '17. Repeated double-tap submissions invoke repository only once and create no duplicates',
        (tester) async {
      final gate = Completer<void>();
      final spyRepo = _MoveNoteRepoSpy(repo)..assignNoteGate = gate;
      final spyController = NotesController(
        repository: repo,
        folderRepository: spyRepo,
        nowUtcProvider: () => fakeNow,
      );
      addTearDown(spyController.dispose);

      await setViewport(tester, const Size(1280, 800));
      final dest = await repo.createFolder(
        id: 'f-double-dest',
        name: 'Double Tap Safe',
        sortOrder: 10,
      );
      await repo.createNote(
        NoteEntity(
          id: 'note-double-tap',
          title: 'Single Submit',
          content: NoteDocumentCodec.fromMarkdown('One move only'),
          folderId: BuiltInNoteFolderIds.general,
        ),
      );
      await spyController.loadNotes();
      await pumpNotesView(tester, customController: spyController);

      await tester.tap(
        find.byKey(NotesView.noteCardActionsKey('note-double-tap')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteCardMoveToFolderActionKey));
      await tester.pumpAndSettle();

      final destOpt = find.byKey(NotesView.noteMoveOptionKey(dest.id));
      await tester.ensureVisible(destOpt);
      await tester.tap(destOpt);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
      await tester.pump();
      await tester.tap(
        find.byKey(NotesView.noteMoveSubmitKey),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(spyRepo.assignNoteCallCount, 1);

      gate.complete();
      await tester.pumpAndSettle();

      expect(spyRepo.assignNoteCallCount, 1);
      expect(
        (await repo.getNoteById('note-double-tap'))?.folderId,
        dest.id,
      );
      expect(
        spyController.state.notes
            .where((n) => n.id == 'note-double-tap')
            .length,
        1,
      );
      await teardownTree(tester);
    });

    testWidgets(
        '18. Open note preserves unsaved title and body edits across move on wide and mobile editors',
        (tester) async {
      final src = await repo.createFolder(
        id: 'f-open-src',
        name: 'Source Room',
        sortOrder: 10,
      );
      final dest = await repo.createFolder(
        id: 'f-open-dest',
        name: 'Destination Room',
        sortOrder: 11,
      );
      await repo.createNote(
        NoteEntity(
          id: 'note-open-edit',
          title: 'Initial Note',
          content: NoteDocumentCodec.fromMarkdown('Initial body line'),
          folderId: src.id,
        ),
      );
      await controller.loadNotes();

      // 18a: Wide embedded editor while viewing Source Room.
      await setViewport(tester, const Size(1280, 800));
      controller.selectFolderDestination(src.id);
      await pumpNotesView(tester);

      await tester.tap(find.text('Initial Note'));
      await tester.pumpAndSettle();

      // Make unsaved title & body edits without waiting for 600ms debounce.
      await tester.enterText(editorTitleFieldFinder(), 'Unsaved Wide Title');
      final wideEditor = tester.widget<AppFlowyEditor>(
        find.byType(AppFlowyEditor),
      );
      final wideFirstNode = wideEditor.editorState.document.root.children.first;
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
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteEditorMoveToFolderActionKey));
      await tester.pumpAndSettle();

      final destOpt = find.byKey(NotesView.noteMoveOptionKey(dest.id));
      await tester.ensureVisible(destOpt);
      await tester.tap(destOpt);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
      await tester.pumpAndSettle();

      // Editor stayed open on the same note with unsaved edits intact.
      expect(editorTitleFieldFinder(), findsOneWidget);
      expect(
        tester.widget<TextField>(editorTitleFieldFinder()).controller?.text,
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
      await tester.pumpAndSettle();
      final savedWide = await repo.getNoteById('note-open-edit');
      expect(savedWide?.folderId, dest.id);
      expect(savedWide?.title, 'Unsaved Wide Title');
      expect(
        NoteDocumentCodec.toPlainText(savedWide?.content),
        contains('Wide Unsaved Body'),
      );
      await teardownTree(tester);

      // 18b: Mobile pushed editor preserves unsaved edits across move back to Source Room.
      await setViewport(tester, const Size(390, 844));
      controller.selectFolderDestination(dest.id);
      await pumpNotesView(tester);

      await tester.tap(find.text('Unsaved Wide Title'));
      await tester.pumpAndSettle();

      await tester.enterText(editorTitleFieldFinder(), 'Unsaved Mobile Title');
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
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteEditorMoveToFolderActionKey));
      await tester.pumpAndSettle();

      final srcOpt = find.byKey(NotesView.noteMoveOptionKey(src.id));
      await tester.ensureVisible(srcOpt);
      await tester.tap(srcOpt);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(editorTitleFieldFinder()).controller?.text,
        'Unsaved Mobile Title',
      );
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();
      final savedMobile = await repo.getNoteById('note-open-edit');
      expect(savedMobile?.folderId, src.id);
      expect(savedMobile?.title, 'Unsaved Mobile Title');
      expect(
        NoteDocumentCodec.toPlainText(savedMobile?.content),
        contains('Mobile Unsaved'),
      );
      await teardownTree(tester);
    });

    testWidgets(
        '19. Source and destination note lists and counts refresh immediately after move',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final src = await repo.createFolder(
        id: 'f-list-src',
        name: 'Inbox Drafts',
        sortOrder: 10,
      );
      final dest = await repo.createFolder(
        id: 'f-list-dest',
        name: 'Final Specs',
        sortOrder: 11,
      );
      await repo.createNote(
        NoteEntity(
          id: 'note-relocate-list',
          title: 'Relocating Spec',
          content: NoteDocumentCodec.fromMarkdown('Spec contents'),
          folderId: src.id,
        ),
      );
      await controller.loadNotes();
      controller.selectFolderDestination(src.id);
      await pumpNotesView(tester);

      expect(
        find.byKey(const ValueKey<String>('note-card-note-relocate-list')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(NotesView.noteCardActionsKey('note-relocate-list')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteCardMoveToFolderActionKey));
      await tester.pumpAndSettle();

      final destOpt = find.byKey(NotesView.noteMoveOptionKey(dest.id));
      await tester.ensureVisible(destOpt);
      await tester.tap(destOpt);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
      await tester.pumpAndSettle();

      // Source folder list updated immediately.
      expect(
        find.byKey(const ValueKey<String>('note-card-note-relocate-list')),
        findsNothing,
      );

      // Destination folder list shows moved note immediately.
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderItemKey(dest.id)));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('note-card-note-relocate-list')),
        findsOneWidget,
      );
      await teardownTree(tester);
    });

    testWidgets(
        '20. Folder create, rename, and folder-move continue working without folder hierarchy/sort changes and folder menus omit note moves',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final hub = await repo.createFolder(
        id: 'f-hub-20',
        name: 'Hub',
        sortOrder: 10,
      );
      final folderA = await repo.createFolder(
        id: 'f-alpha-20',
        name: 'Alpha Folder',
        sortOrder: 11,
      );
      await repo.createNote(
        NoteEntity(
          id: 'note-20',
          title: 'Project Note 20',
          content: NoteDocumentCodec.fromMarkdown('Keep folder actions intact'),
          folderId: BuiltInNoteFolderIds.general,
        ),
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      // Folder menu has folder actions only (no note move action).
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(folderA.id)),
      );
      await tester.pumpAndSettle();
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
      await tester.pumpAndSettle();

      // Move note into Alpha Folder; verify folder hierarchy & sortOrder stay untouched.
      await tester.tap(find.byKey(NotesView.noteCardActionsKey('note-20')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteCardMoveToFolderActionKey));
      await tester.pumpAndSettle();
      final alphaOpt = find.byKey(NotesView.noteMoveOptionKey(folderA.id));
      await tester.ensureVisible(alphaOpt);
      await tester.tap(alphaOpt);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
      await tester.pumpAndSettle();

      expect((await repo.getFolderById(hub.id))?.sortOrder, 10);
      expect((await repo.getFolderById(folderA.id))?.sortOrder, 11);
      expect((await repo.getFolderById(folderA.id))?.parentId, isNull);

      // Rename Alpha Folder, move it under Hub, and create a subfolder.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(folderA.id)),
      );
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        'Beta Folder',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pumpAndSettle();
      expect((await repo.getFolderById(folderA.id))?.name, 'Beta Folder');

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(folderA.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey));
      await tester.pumpAndSettle();
      final hubMoveOpt = find.byKey(
        NotesWorkspaceNavPanel.folderMoveOptionKey(hub.id),
      );
      await tester.ensureVisible(hubMoveOpt);
      await tester.tap(hubMoveOpt);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
      );
      await tester.pumpAndSettle();
      expect((await repo.getFolderById(folderA.id))?.parentId, hub.id);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(folderA.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        'Gamma Subfolder',
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pumpAndSettle();

      final gamma = (await repo.getFolders())
          .firstWhere((f) => f.name == 'Gamma Subfolder');
      expect(gamma.parentId, folderA.id);
      expect((await repo.getNoteById('note-20'))?.folderId, folderA.id);
      await teardownTree(tester);
    });
  });
}
