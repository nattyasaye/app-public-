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

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.3.1 — Subfolder Creation and Parent Relationships', () {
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

    Future<void> pumpNotesView(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.light,
          home: NotesView(controller: controller),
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
