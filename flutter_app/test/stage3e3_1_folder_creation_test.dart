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

  group('Stage 3E.3.1 — Root Folder Creation and Validation', () {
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
  });
}
