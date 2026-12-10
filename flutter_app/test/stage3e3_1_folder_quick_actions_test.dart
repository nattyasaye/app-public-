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

  group('Stage 3E.3.1 — Folder Quick Actions and Workflows', () {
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
  });
}
