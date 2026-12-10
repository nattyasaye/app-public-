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

  group('Stage 3E.3.1 — Folder Creation and Quick Actions', () {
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
        '1. Creating a root folder adds it, preserves system folders, and selects it',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey));
      await tester.pumpAndSettle();

      expect(
          find.byKey(NotesWorkspaceNavPanel.folderDialogKey), findsOneWidget);
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        '  Work Projects  ',
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pumpAndSettle();

      expect(find.byKey(NotesWorkspaceNavPanel.folderDialogKey), findsNothing);
      final persistedFolders = await repo.getFolders();
      final created =
          persistedFolders.where((f) => f.name == 'Work Projects').firstOrNull;
      expect(created, isNotNull);
      expect(created!.parentId, isNull);
      expect(created.isSystem, isFalse);

      // System folders remain intact.
      for (final sysId in BuiltInNoteFolderIds.allIds) {
        expect(persistedFolders.any((f) => f.id == sysId), isTrue);
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(sysId)),
          findsOneWidget,
        );
      }

      // Newly created folder is visible and selected.
      expect(controller.state.selectedFolderId, created.id);
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(created.id)),
        findsOneWidget,
      );
      await teardownTree(tester);
    });

    testWidgets(
        '2. Blank/whitespace root folder name shows validation error without closing dialog',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      await controller.loadNotes();
      await pumpNotesView(tester);
      final initialCount = (await repo.getFolders()).length;

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        '   ',
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pumpAndSettle();

      expect(
          find.byKey(NotesWorkspaceNavPanel.folderDialogKey), findsOneWidget);
      expect(find.text('Folder name cannot be empty.'), findsOneWidget);
      expect((await repo.getFolders()).length, initialCount);
      await teardownTree(tester);
    });

    testWidgets(
        '3. Duplicate sibling and reserved root names are rejected inline without closing dialog',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      await repo.createFolder(id: 'f-work', name: 'Work', sortOrder: 10);
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey));
      await tester.pumpAndSettle();

      // Case-insensitive duplicate against custom root folder.
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        'wOrK',
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pumpAndSettle();

      expect(
          find.byKey(NotesWorkspaceNavPanel.folderDialogKey), findsOneWidget);
      expect(
        find.text('A folder named "wOrK" already exists in this location.'),
        findsOneWidget,
      );
      expect(controller.state.errorMessage, isNull);

      // Reserved view name at root.
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        'Favorites',
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pumpAndSettle();

      expect(
          find.byKey(NotesWorkspaceNavPanel.folderDialogKey), findsOneWidget);
      expect(
        find.text('"Favorites" is a reserved view name.'),
        findsOneWidget,
      );

      // Duplicate against built-in folder name (e.g. Learning).
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        'learning',
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pumpAndSettle();

      expect(
          find.byKey(NotesWorkspaceNavPanel.folderDialogKey), findsOneWidget);
      expect(
        find.text('A folder named "learning" already exists in this location.'),
        findsOneWidget,
      );
      await teardownTree(tester);
    });

    testWidgets(
        '4. Creating a subfolder links parentId, preserves sortOrder, expands parent, and selects child',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final parent = await repo.createFolder(
        id: 'f-eng',
        name: 'Engineering',
        sortOrder: 10,
      );
      final firstChild = await repo.createFolder(
        id: 'f-eng-api',
        name: 'API',
        parentId: parent.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      // Parent initially collapsed so API child is hidden.
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(firstChild.id)),
        findsNothing,
      );

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(parent.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
      );
      await tester.pumpAndSettle();

      expect(find.text('Inside Engineering'), findsOneWidget);
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        'Architecture',
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pumpAndSettle();

      final folders = await repo.getFolders();
      final createdChild =
          folders.where((f) => f.name == 'Architecture').firstOrNull;
      expect(createdChild, isNotNull);
      expect(createdChild!.parentId, parent.id);
      expect(createdChild.sortOrder, 1);

      expect(controller.state.isFolderExpanded(parent.id), isTrue);
      expect(controller.state.selectedFolderId, createdChild.id);
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(firstChild.id)),
        findsOneWidget,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(createdChild.id)),
        findsOneWidget,
      );
      await teardownTree(tester);
    });

    testWidgets(
        '5. Same subfolder name is allowed under different parents and rejected under same parent',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final alpha = await repo.createFolder(
        id: 'f-alpha',
        name: 'Alpha',
        sortOrder: 10,
      );
      final beta = await repo.createFolder(
        id: 'f-beta',
        name: 'Beta',
        sortOrder: 11,
      );
      await repo.createFolder(
        id: 'f-alpha-specs',
        name: 'Specs',
        parentId: alpha.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      // Duplicate 'specs' under Alpha fails inline.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(alpha.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        'specs',
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pumpAndSettle();
      expect(
          find.byKey(NotesWorkspaceNavPanel.folderDialogKey), findsOneWidget);
      expect(
        find.text('A folder named "specs" already exists in this location.'),
        findsOneWidget,
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogCancelKey));
      await tester.pumpAndSettle();

      // Same name 'Specs' under Beta succeeds.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(beta.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        'Specs',
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pumpAndSettle();

      final folders = await repo.getFolders();
      final specsFolders = folders.where((f) => f.name == 'Specs').toList();
      expect(specsFolders.length, 2);
      expect(
        specsFolders.map((f) => f.parentId),
        containsAll(<String?>[alpha.id, beta.id]),
      );
      await teardownTree(tester);
    });

    testWidgets(
        '6. Creating a subfolder preserves other unrelated expanded folders',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final p1 =
          await repo.createFolder(id: 'f-p1', name: 'Home', sortOrder: 10);
      final c1 = await repo.createFolder(
        id: 'f-c1',
        name: 'Repairs',
        parentId: p1.id,
        sortOrder: 0,
      );
      final p2 = await repo.createFolder(
        id: 'f-p2',
        name: 'Travel',
        sortOrder: 11,
      );
      await controller.loadNotes();
      controller.setFolderExpanded(p1.id, true);
      await pumpNotesView(tester);

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(c1.id)),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(p2.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        'Flights',
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pumpAndSettle();

      expect(controller.state.isFolderExpanded(p1.id), isTrue);
      expect(controller.state.isFolderExpanded(p2.id), isTrue);
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(c1.id)),
        findsOneWidget,
      );
      await teardownTree(tester);
    });

    testWidgets(
        '7. New Note Here assigns target folderId and displays note inside folder',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final work = await repo.createFolder(
        id: 'f-work',
        name: 'Work',
        sortOrder: 10,
      );
      final specs = await repo.createFolder(
        id: 'f-specs',
        name: 'Specs',
        parentId: work.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      controller.setFolderExpanded(work.id, true);
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(specs.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
      );
      await tester.pumpAndSettle();

      expect(controller.state.selectedFolderId, specs.id);

      await tester.enterText(editorTitleFieldFinder(), 'API Spec Draft');
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();

      final allNotes = await repo.getNotes(
        includeArchived: true,
        includeTrashed: true,
      );
      final saved = allNotes.where((n) => n.title == 'API Spec Draft').toList();
      expect(saved.length, 1);
      expect(saved.first.folderId, specs.id);
      expect(find.text('API Spec Draft'), findsAtLeastNWidgets(1));
      await teardownTree(tester);
    });

    testWidgets(
        '8. Header New Note and empty-state Create First Note honor selected folderId',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final custom = await repo.createFolder(
        id: 'f-journal',
        name: 'Daily Log',
        sortOrder: 10,
      );
      await controller.loadNotes();
      controller.selectFolderDestination(custom.id);
      await pumpNotesView(tester);

      expect(find.text('No notes in Daily Log'), findsOneWidget);
      await tester.tap(find.text('Create First Note'));
      await tester.pumpAndSettle();

      await tester.enterText(editorTitleFieldFinder(), 'Morning Entry');
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();

      // Create second note via wide header 'New Note' while still in Daily Log.
      await tester.tap(find.text('New Note'));
      await tester.pumpAndSettle();
      await tester.enterText(editorTitleFieldFinder(), 'Evening Entry');
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();

      final inFolder = await repo.getNotesInFolder(custom.id);
      expect(
        inFolder.map((n) => n.title),
        unorderedEquals(<String>['Morning Entry', 'Evening Entry']),
      );
      await teardownTree(tester);
    });

    testWidgets(
        '9. Blank-note workflow and autosave do not create duplicate notes on repeated New Note Here',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final target = await repo.createFolder(
        id: 'f-ideas',
        name: 'Ideas',
        sortOrder: 10,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      // Trigger New Note Here twice without typing anything.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(target.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(target.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
      );
      await tester.pumpAndSettle();

      expect((await repo.getNotes()).length, 0);

      // Type title and trigger another New Note Here; should update/save cleanly once.
      await tester.enterText(editorTitleFieldFinder(), 'Single Idea');
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();

      final notes = await repo.getNotes();
      expect(notes.length, 1);
      expect(notes.first.title, 'Single Idea');
      expect(notes.first.folderId, target.id);
      await teardownTree(tester);
    });

    testWidgets(
        '10. Unsaved editor changes flush cleanly before New Note Here changes destination',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final folderA = await repo.createFolder(
        id: 'f-a',
        name: 'Folder A',
        sortOrder: 10,
      );
      final folderB = await repo.createFolder(
        id: 'f-b',
        name: 'Folder B',
        sortOrder: 11,
      );
      await repo.createNote(
        NoteEntity(
          id: 'note-a',
          title: 'Original In A',
          content: 'Body',
          folderId: folderA.id,
        ),
      );
      await controller.loadNotes();
      controller.selectFolderDestination(folderA.id);
      await pumpNotesView(tester);

      await tester.tap(find.text('Original In A'));
      await tester.pumpAndSettle();

      // Edit title without waiting for the 600ms debounce timer.
      await tester.enterText(editorTitleFieldFinder(), 'Flushed Before B');
      await tester.pump(const Duration(milliseconds: 50));

      // Trigger New Note Here on Folder B immediately.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(folderB.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
      );
      await tester.pumpAndSettle();

      final persistedA = await repo.getNoteById('note-a');
      expect(persistedA!.title, 'Flushed Before B');
      expect(persistedA.folderId, folderA.id);
      expect(controller.state.selectedFolderId, folderB.id);
      await teardownTree(tester);
    });

    testWidgets(
        '11. System folders remain protected while supporting New Note Here and New Subfolder',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      await controller.loadNotes();
      await pumpNotesView(tester);

      // System folder allows creating a subfolder under it.
      await tester.tap(
        find.byKey(
          NotesWorkspaceNavPanel.folderActionsKey(BuiltInNoteFolderIds.general),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        'Inbox Child',
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pumpAndSettle();

      final folders = await repo.getFolders();
      final child = folders.where((f) => f.name == 'Inbox Child').first;
      expect(child.parentId, BuiltInNoteFolderIds.general);
      expect(child.isSystem, isFalse);

      // System folder also supports New Note Here assigning built-in folderId.
      await tester.tap(
        find.byKey(
          NotesWorkspaceNavPanel.folderActionsKey(
              BuiltInNoteFolderIds.learning),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(editorTitleFieldFinder(), 'Study Topic');
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();

      final notes = await repo.getNotesInFolder(BuiltInNoteFolderIds.learning);
      expect(notes.any((n) => n.title == 'Study Topic'), isTrue);

      // Protected system folder still cannot be renamed or deleted.
      final renameResult = await controller.renameNestedFolder(
        folderId: BuiltInNoteFolderIds.general,
        newName: 'Renamed General',
      );
      expect(renameResult.ok, isFalse);
      final deleteResult = await controller.deleteNestedFolder(
        BuiltInNoteFolderIds.general,
      );
      expect(deleteResult.ok, isFalse);
      await teardownTree(tester);
    });

    testWidgets(
        '12. Quick actions expose creation, rename, move, and delete on custom folders',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final custom = await repo.createFolder(
        id: 'f-scope',
        name: 'Scoped Folder',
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

      // Dismiss popup menu, then check built-in protected folder omits Rename,
      // Move, and Delete.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          NotesWorkspaceNavPanel.folderActionsKey(BuiltInNoteFolderIds.general),
        ),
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
        findsNothing,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
        findsNothing,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
        findsNothing,
      );
      await teardownTree(tester);
    });

    testWidgets(
        '13. Mobile drawer bottom sheet and dialog keep drawer usable and complete workflows cleanly',
        (tester) async {
      await setViewport(tester, const Size(390, 844));
      await controller.loadNotes();
      await pumpNotesView(tester);

      // Open mobile workspace drawer.
      await tester.tap(
        find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);

      // Create root folder from drawer -> dialog closes without breaking drawer.
      await tester.tap(find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        'Mobile Root',
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pumpAndSettle();

      final mobileRoot =
          (await repo.getFolders()).where((f) => f.name == 'Mobile Root').first;
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(mobileRoot.id)),
        findsOneWidget,
      );

      // Open folder quick actions bottom sheet on mobile.
      final actionsFinder = find.byKey(
        NotesWorkspaceNavPanel.folderActionsKey(mobileRoot.id),
      );
      await tester.ensureVisible(actionsFinder);
      await tester.pumpAndSettle();
      await tester.tap(actionsFinder);
      await tester.pumpAndSettle();
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderActionsSheetKey),
        findsOneWidget,
      );
      expect(find.text('New Note Here'), findsOneWidget);
      expect(find.text('New Subfolder'), findsOneWidget);
      expect(find.text('Rename Folder'), findsOneWidget);
      expect(find.text('Move Folder'), findsOneWidget);
      expect(find.text('Delete Folder'), findsOneWidget);

      // Tap New Note Here -> closes drawer and opens narrow editor inside folder.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
      );
      await tester.pumpAndSettle();

      await tester.enterText(editorTitleFieldFinder(), 'Mobile Folder Note');
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();

      final inMobileRoot = await repo.getNotesInFolder(mobileRoot.id);
      expect(inMobileRoot.length, 1);
      expect(inMobileRoot.first.title, 'Mobile Folder Note');
      await teardownTree(tester);
    });

    testWidgets(
        '14. Creation trigger, quick-actions button, and action tiles meet 48dp touch targets',
        (tester) async {
      await setViewport(tester, const Size(360, 780));
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
      );
      await tester.pumpAndSettle();

      final newFolderSize = tester.getSize(
        find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey),
      );
      expect(newFolderSize.width, greaterThanOrEqualTo(48.0));
      expect(newFolderSize.height, greaterThanOrEqualTo(48.0));

      final actionsBtnFinder = find.byKey(
        NotesWorkspaceNavPanel.folderActionsKey(BuiltInNoteFolderIds.general),
      );
      final actionsBtnSize = tester.getSize(actionsBtnFinder);
      expect(actionsBtnSize.width, greaterThanOrEqualTo(48.0));
      expect(actionsBtnSize.height, greaterThanOrEqualTo(48.0));

      await tester.tap(actionsBtnFinder);
      await tester.pumpAndSettle();

      final newNoteTileSize = tester.getSize(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewNoteKey),
      );
      final newSubfolderTileSize = tester.getSize(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
      );
      expect(newNoteTileSize.height, greaterThanOrEqualTo(48.0));
      expect(newSubfolderTileSize.height, greaterThanOrEqualTo(48.0));
      await teardownTree(tester);
    });

    testWidgets(
        '15. Repeated dialog submission while async create is in flight creates only one folder',
        (tester) async {
      final gate = Completer<void>();
      final spyRepo = _DelayedCreateFolderRepoSpy(repo)
        ..createFolderGate = gate;
      final spyController = NotesController(
        repository: repo,
        folderRepository: spyRepo,
        nowUtcProvider: () => fakeNow,
      );
      addTearDown(spyController.dispose);

      await setViewport(tester, const Size(1280, 800));
      await spyController.loadNotes();
      await pumpNotesView(tester, customController: spyController);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        'Once Only',
      );

      // Tap submit twice while async folder creation is pending.
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pump();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey),
        warnIfMissed: false,
      );
      await tester.pump();

      expect(spyRepo.createFolderCallCount, 1);

      gate.complete();
      await tester.pumpAndSettle();

      expect(spyRepo.createFolderCallCount, 1);
      final matches = (await repo.getFolders())
          .where((f) => f.name == 'Once Only')
          .toList();
      expect(matches.length, 1);
      await teardownTree(tester);
    });

    testWidgets(
        '16. Missing parent deleted externally fails safely without creating orphan folders',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final staleParent = await repo.createFolder(
        id: 'f-stale',
        name: 'Ephemeral',
        sortOrder: 10,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(staleParent.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionNewSubfolderKey),
      );
      await tester.pumpAndSettle();

      // Simulate parent deleted externally while dialog is open.
      await repo.deleteFolder(staleParent.id);

      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderDialogInputKey),
        'Orphan Candidate',
      );
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderDialogSubmitKey));
      await tester.pumpAndSettle();

      // Dialog stays open showing clean error; controller resyncs without orphan.
      expect(
          find.byKey(NotesWorkspaceNavPanel.folderDialogKey), findsOneWidget);
      expect(
        find.text('Parent folder no longer exists. It may have been deleted.'),
        findsOneWidget,
      );
      expect(controller.state.errorMessage, isNull);
      expect(
        (await repo.getFolders()).any((f) => f.name == 'Orphan Candidate'),
        isFalse,
      );
      expect(controller.getFolderById(staleParent.id), isNull);
      await teardownTree(tester);
    });

    test('Controller rejects self-parent cycle and blank names safely',
        () async {
      await controller.loadNotes();
      final selfParent = await controller.createNestedFolder(
        id: 'f-cycle',
        name: 'Cycle',
        parentId: 'f-cycle',
      );
      expect(selfParent.ok, isFalse);
      expect(selfParent.errorMessage, 'A folder cannot be its own parent.');

      final blank = await controller.createNestedFolder(name: '   ');
      expect(blank.ok, isFalse);
      expect(blank.errorMessage, 'Folder name cannot be empty.');
      expect(
        NoteFolderTree.flattenTree(controller.state.folders)
            .any((e) => e.folder.id == 'f-cycle'),
        isFalse,
      );
    });
  });
}
