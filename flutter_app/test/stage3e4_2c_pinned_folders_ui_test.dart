import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.4.2C — Pinned Folders Sidebar UI & Actions', () {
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

    Future<void> openNavDrawer(WidgetTester tester) async {
      await tester
          .tap(find.byKey(const ValueKey<String>('notes_nav_toggle_btn')));
      await tester.pumpAndSettle();
    }

    Future<void> tapVisible(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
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
      fakeNow = DateTime.utc(2026, 12, 8, 15, 0);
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
        loadPinnedFolderIds: () async {
          final raw = await db.readAppSetting(
            NotesController.pinnedFolderIdsCacheKey,
          );
          if (raw == null || raw.trim().isEmpty) return const <String>[];
          final decoded = jsonDecode(raw);
          if (decoded is! List) return const <String>[];
          return decoded.whereType<String>().toList(growable: false);
        },
        savePinnedFolderIds: (ids) async {
          await db.writeAppSetting(
            NotesController.pinnedFolderIdsCacheKey,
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

    testWidgets('1. Pinned section is hidden when no folders are pinned',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      await repo.createFolder(
          id: 'f-empty-check', name: 'Projects', sortOrder: 10);
      await controller.loadNotes();
      await pumpNotesView(tester);

      expect(
        find.byKey(NotesWorkspaceNavPanel.pinnedFoldersSectionKey),
        findsNothing,
      );
      expect(find.text('PINNED FOLDERS'), findsNothing);
      expect(find.text('QUICK ACCESS'), findsOneWidget);
      expect(find.text('FOLDERS'), findsOneWidget);
    });

    testWidgets(
        '2-3. Pinning a folder shows PINNED FOLDERS strictly between QUICK ACCESS and FOLDERS',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final work = await repo.createFolder(
        id: 'f-order-work',
        name: 'Work',
        sortOrder: 10,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      final pinRes = await controller.pinFolder(work.id);
      expect(pinRes.ok, isTrue);
      await tester.pumpAndSettle();

      expect(
        find.byKey(NotesWorkspaceNavPanel.pinnedFoldersSectionKey),
        findsOneWidget,
      );
      expect(find.text('PINNED FOLDERS'), findsOneWidget);
      expect(
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(work.id)),
        findsOneWidget,
      );

      final double quickAccessY =
          tester.getTopLeft(find.text('QUICK ACCESS')).dy;
      final double pinnedY = tester.getTopLeft(find.text('PINNED FOLDERS')).dy;
      final double foldersY = tester.getTopLeft(find.text('FOLDERS')).dy;

      expect(quickAccessY, lessThan(pinnedY));
      expect(pinnedY, lessThan(foldersY));
    });

    testWidgets(
        '4. Mobile drawer folder action menu pins a folder via bottom sheet',
        (tester) async {
      await setViewport(tester, const Size(390, 844));
      final focus = await repo.createFolder(
        id: 'f-mob-pin',
        name: 'Focus',
        sortOrder: 10,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await openNavDrawer(tester);
      expect(
        find.byKey(NotesWorkspaceNavPanel.pinnedFoldersSectionKey),
        findsNothing,
      );

      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(focus.id)),
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderActionsSheetKey),
        findsOneWidget,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderActionPinKey(focus.id)),
        findsOneWidget,
      );

      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.folderActionPinKey(focus.id)),
      );

      expect(controller.state.isFolderPinned(focus.id), isTrue);
      expect(
        find.byKey(NotesWorkspaceNavPanel.pinnedFoldersSectionKey),
        findsOneWidget,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(focus.id)),
        findsOneWidget,
      );
    });

    testWidgets(
        '5. Wide sidebar folder action menu pins a folder via popup menu',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final roadmap = await repo.createFolder(
        id: 'f-wide-pin',
        name: 'Roadmap',
        sortOrder: 10,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(roadmap.id)),
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderActionPinKey(roadmap.id)),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionPinKey(roadmap.id)),
      );
      await tester.pumpAndSettle();

      expect(controller.state.isFolderPinned(roadmap.id), isTrue);
      expect(
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(roadmap.id)),
        findsOneWidget,
      );
    });

    testWidgets(
        '6-8. Unpinning works from both pinned shortcut and canonical folder menus, while canonical folder keeps tree presence and pin indicator',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final folder = await repo.createFolder(
        id: 'f-unpin-both',
        name: 'Quarterly',
        sortOrder: 10,
      );
      await controller.loadNotes();
      await controller.pinFolder(folder.id);
      await pumpNotesView(tester);

      // Canonical folder remains in FOLDERS and displays subtle pin indicator.
      expect(
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(folder.id)),
        findsOneWidget,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(folder.id)),
        findsOneWidget,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderPinnedIndicatorKey(folder.id)),
        findsOneWidget,
      );

      // Unpin directly from the pinned shortcut action menu.
      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderActionsKey(folder.id)),
      );
      await tester.tap(
        find.byKey(
          NotesWorkspaceNavPanel.pinnedFolderActionUnpinKey(folder.id),
        ),
      );
      await tester.pumpAndSettle();

      expect(controller.state.isFolderPinned(folder.id), isFalse);
      expect(
        find.byKey(NotesWorkspaceNavPanel.pinnedFoldersSectionKey),
        findsNothing,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderPinnedIndicatorKey(folder.id)),
        findsNothing,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(folder.id)),
        findsOneWidget,
      );

      // Re-pin and unpin from the canonical FOLDERS popup menu.
      await controller.pinFolder(folder.id);
      await tester.pumpAndSettle();
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderPinnedIndicatorKey(folder.id)),
        findsOneWidget,
      );

      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(folder.id)),
      );
      expect(find.text('Unpin Folder'), findsOneWidget);
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionPinKey(folder.id)),
      );
      await tester.pumpAndSettle();

      expect(controller.state.isFolderPinned(folder.id), isFalse);
      expect(
        find.byKey(NotesWorkspaceNavPanel.pinnedFoldersSectionKey),
        findsNothing,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderPinnedIndicatorKey(folder.id)),
        findsNothing,
      );
    });

    testWidgets(
        '9-11. Pinned nested folder stays visible while parent is collapsed, and selecting it expands ancestors and updates breadcrumbs',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final work = await repo.createFolder(
        id: 'f-col-work',
        name: 'Work',
        sortOrder: 10,
      );
      final projects = await repo.createFolder(
        id: 'f-col-proj',
        name: 'Projects',
        parentId: work.id,
        sortOrder: 0,
      );
      final backend = await repo.createFolder(
        id: 'f-col-back',
        name: 'Backend',
        parentId: projects.id,
        sortOrder: 0,
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-col-backend',
          title: 'API Spec',
          content: NoteDocumentCodec.fromPlainText('Service spec'),
          folderId: backend.id,
        ),
      );

      await controller.loadNotes();
      await controller.pinFolder(backend.id);
      await pumpNotesView(tester);

      // Parent folders start collapsed: nested row hidden in FOLDERS, visible in PINNED FOLDERS.
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(backend.id)),
        findsNothing,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(backend.id)),
        findsOneWidget,
      );

      // Select pinned nested folder.
      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(backend.id)),
      );

      expect(controller.state.selectedFolderId, backend.id);
      expect(controller.state.isFolderExpanded(work.id), isTrue);
      expect(controller.state.isFolderExpanded(projects.id), isTrue);
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(backend.id)),
        findsOneWidget,
      );

      // Breadcrumbs show All Notes / Work / Projects / Backend.
      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);
      expect(
        find.byKey(NotesView.folderBreadcrumbItemKey(work.id)),
        findsOneWidget,
      );
      expect(
        find.byKey(NotesView.folderBreadcrumbItemKey(projects.id)),
        findsOneWidget,
      );
      expect(
        find.byKey(NotesView.folderBreadcrumbItemKey(backend.id)),
        findsOneWidget,
      );
    });

    testWidgets(
        '12-13. Nested pinned folders show derived parent-path subtitles and distinguish duplicate leaf names',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final work = await repo.createFolder(
        id: 'f-dup-work',
        name: 'Work',
        sortOrder: 10,
      );
      final workProjects = await repo.createFolder(
        id: 'f-dup-work-proj',
        name: 'Projects',
        parentId: work.id,
        sortOrder: 0,
      );
      final workBackend = await repo.createFolder(
        id: 'f-dup-work-back',
        name: 'Backend',
        parentId: workProjects.id,
        sortOrder: 0,
      );

      final personal = await repo.createFolder(
        id: 'f-dup-personal',
        name: 'Personal',
        sortOrder: 20,
      );
      final personalArchive = await repo.createFolder(
        id: 'f-dup-pers-arch',
        name: 'Archive',
        parentId: personal.id,
        sortOrder: 0,
      );
      final personalBackend = await repo.createFolder(
        id: 'f-dup-pers-back',
        name: 'Backend',
        parentId: personalArchive.id,
        sortOrder: 0,
      );

      await controller.loadNotes();
      await controller.pinFolder(workBackend.id);
      await controller.pinFolder(personalBackend.id);
      await pumpNotesView(tester);

      final workPinnedRow = find.byKey(
        NotesWorkspaceNavPanel.pinnedFolderItemKey(workBackend.id),
      );
      final personalPinnedRow = find.byKey(
        NotesWorkspaceNavPanel.pinnedFolderItemKey(personalBackend.id),
      );

      expect(
        find.descendant(of: workPinnedRow, matching: find.text('Backend')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: workPinnedRow,
          matching: find.text('Work / Projects'),
        ),
        findsOneWidget,
      );

      expect(
        find.descendant(of: personalPinnedRow, matching: find.text('Backend')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: personalPinnedRow,
          matching: find.text('Personal / Archive'),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
        '14-16. Rename updates pinned label, move updates parent-path subtitle, and delete removes stale shortcut',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final hubA = await repo.createFolder(
        id: 'f-life-huba',
        name: 'Studio',
        sortOrder: 10,
      );
      final hubB = await repo.createFolder(
        id: 'f-life-hubb',
        name: 'Archive',
        sortOrder: 20,
      );
      final target = await repo.createFolder(
        id: 'f-life-target',
        name: 'Alpha',
        parentId: hubA.id,
        sortOrder: 0,
      );

      await controller.loadNotes();
      await controller.pinFolder(target.id);
      controller.selectFolderDestination(target.id);
      await pumpNotesView(tester);

      final pinnedFinder = find.byKey(
        NotesWorkspaceNavPanel.pinnedFolderItemKey(target.id),
      );
      expect(
        find.descendant(of: pinnedFinder, matching: find.text('Alpha')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: pinnedFinder, matching: find.text('Studio')),
        findsOneWidget,
      );

      // Rename via canonical folder actions menu.
      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(target.id)),
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        'Alpha Updated',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: pinnedFinder,
          matching: find.text('Alpha Updated'),
        ),
        findsOneWidget,
      );

      // Move to Archive via canonical folder actions menu.
      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(target.id)),
      );
      await tester.tap(find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey));
      await tester.pumpAndSettle();
      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.folderMoveOptionKey(hubB.id)),
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: pinnedFinder, matching: find.text('Archive')),
        findsOneWidget,
      );

      // Delete folder and confirm pinned shortcut disappears cleanly.
      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(target.id)),
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteConfirmKey),
      );
      await tester.pumpAndSettle();

      expect(pinnedFinder, findsNothing);
      expect(
        find.byKey(NotesWorkspaceNavPanel.pinnedFoldersSectionKey),
        findsNothing,
      );
      expect(controller.state.pinnedFolderIds, isEmpty);
    });

    testWidgets(
        '17. Pinning a sixth folder surfaces the 5-folder limit SnackBar without modifying existing pins',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final folders = <NoteFolderEntity>[];
      for (int i = 1; i <= 6; i++) {
        folders.add(
          await repo.createFolder(
            id: 'f-cap-$i',
            name: 'Folder $i',
            sortOrder: 10 + i,
          ),
        );
      }

      await controller.loadNotes();
      for (int i = 0; i < 5; i++) {
        final res = await controller.pinFolder(folders[i].id);
        expect(res.ok, isTrue);
      }
      await pumpNotesView(tester);

      expect(controller.state.pinnedFolderIds.length, 5);

      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(folders[5].id)),
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionPinKey(folders[5].id)),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('You can pin up to 5 folders. Unpin one to add another.'),
        findsOneWidget,
      );
      expect(
        controller.state.pinnedFolderIds,
        folders.take(5).map((f) => f.id).toList(),
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(folders[5].id)),
        findsNothing,
      );
    });

    testWidgets(
        '18. Built-in system folders can be pinned and unpinned without exposing rename, move, or delete',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      await controller.loadNotes();
      await pumpNotesView(tester);

      const String builtInId = BuiltInNoteFolderIds.general;
      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(builtInId)),
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderActionPinKey(builtInId)),
        findsOneWidget,
      );
      expect(find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
          findsNothing);
      expect(
          find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey), findsNothing);
      expect(find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
          findsNothing);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionPinKey(builtInId)),
      );
      await tester.pumpAndSettle();

      expect(controller.state.isFolderPinned(builtInId), isTrue);
      expect(
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(builtInId)),
        findsOneWidget,
      );

      // Unpin from pinned shortcut menu.
      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderActionsKey(builtInId)),
      );
      await tester.tap(
        find.byKey(
            NotesWorkspaceNavPanel.pinnedFolderActionUnpinKey(builtInId)),
      );
      await tester.pumpAndSettle();

      expect(controller.state.isFolderPinned(builtInId), isFalse);
      expect(
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(builtInId)),
        findsNothing,
      );
    });

    testWidgets(
        '19. Selecting a pinned folder from mobile drawer navigates and closes the drawer',
        (tester) async {
      await setViewport(tester, const Size(390, 844));
      final sprint = await repo.createFolder(
        id: 'f-mob-nav',
        name: 'Sprint Review',
        sortOrder: 10,
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-mob-nav',
          title: 'Sprint Checklist',
          content: NoteDocumentCodec.fromPlainText('Review items'),
          folderId: sprint.id,
        ),
      );
      await controller.loadNotes();
      await controller.pinFolder(sprint.id);
      await pumpNotesView(tester);

      await openNavDrawer(tester);
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);

      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(sprint.id)),
      );

      expect(controller.state.selectedFolderId, sprint.id);
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);
      expect(find.text('Sprint Checklist'), findsWidgets);
    });

    testWidgets(
        '20. Wide navigation from pinned folder flushes pending editor saves and avoids no-op reset on active folder re-tap',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final activeFolder = await repo.createFolder(
        id: 'f-edit-active',
        name: 'Drafts',
        sortOrder: 10,
      );
      final pinnedTarget = await repo.createFolder(
        id: 'f-edit-pinned',
        name: 'Reference Target',
        sortOrder: 20,
      );
      final note = await repo.createNote(
        NoteEntity(
          id: 'n-edit-flush',
          title: 'Initial Draft',
          content: NoteDocumentCodec.fromPlainText('Some draft body'),
          folderId: activeFolder.id,
        ),
      );

      await controller.loadNotes();
      await controller.pinFolder(activeFolder.id);
      await controller.pinFolder(pinnedTarget.id);
      controller.selectFolderDestination(activeFolder.id);
      await pumpNotesView(tester);

      // Select note and enter unsaved title change before debounce finishes.
      await tester.tap(find.text('Initial Draft').last);
      await tester.pumpAndSettle();
      await tester.enterText(
          editorTitleFieldFinder(), 'Edited Before Pinned Switch');
      await tester.pump(const Duration(milliseconds: 50));

      // Re-tapping already-active pinned shortcut preserves unsaved editor state.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(activeFolder.id)),
      );
      await tester.pump();
      expect(
        tester.widget<TextField>(editorTitleFieldFinder()).controller?.text,
        'Edited Before Pinned Switch',
      );

      // Switching via another pinned shortcut flushes pending save to SQLite.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(pinnedTarget.id)),
      );
      await tester.pumpAndSettle();

      expect(controller.state.selectedFolderId, pinnedTarget.id);
      final persisted = await repo.getNoteById(note.id);
      expect(persisted?.title, 'Edited Before Pinned Switch');

      await teardownTree(tester);
    });

    testWidgets(
        '21-22. Duplicate-key freedom, >=48dp touch targets, semantics, and narrow/wide responsive sizing produce no overflow',
        (tester) async {
      final parent = await repo.createFolder(
        id: 'f-resp-parent',
        name: 'Operations and Strategy Long Name',
        sortOrder: 10,
      );
      final nested = await repo.createFolder(
        id: 'f-resp-child',
        name:
            'Extremely Long Nested Pinned Folder Name For Ellipsis Verification',
        parentId: parent.id,
        sortOrder: 0,
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-resp-1',
          title: 'Ops Plan',
          content: NoteDocumentCodec.fromPlainText('Body'),
          folderId: nested.id,
        ),
      );

      await controller.loadNotes();
      await controller.pinFolder(nested.id);
      controller.selectFolderDestination(nested.id);

      // Wide verification: both pinned shortcut and expanded canonical row visible at once.
      await setViewport(tester, const Size(1024, 768));
      await pumpNotesView(tester);
      expect(tester.takeException(), isNull);

      expect(
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(nested.id)),
        findsOneWidget,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(nested.id)),
        findsOneWidget,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderActionsKey(nested.id)),
        findsOneWidget,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(nested.id)),
        findsOneWidget,
      );

      expect(
        tester
            .getSize(
              find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(nested.id)),
            )
            .height,
        greaterThanOrEqualTo(48.0),
      );
      expect(
        tester
            .getSize(
              find.byKey(
                NotesWorkspaceNavPanel.pinnedFolderActionsKey(nested.id),
              ),
            )
            .height,
        greaterThanOrEqualTo(48.0),
      );

      final canonicalSemantics = tester
          .getSemantics(
              find.byKey(NotesWorkspaceNavPanel.folderItemKey(nested.id)))
          .getSemanticsData();
      expect(canonicalSemantics.hint, contains('pinned'));
      expect(canonicalSemantics.hasFlag(SemanticsFlag.isSelected), isTrue);

      final pinnedSemantics = tester
          .getSemantics(
            find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(nested.id)),
          )
          .getSemanticsData();
      expect(pinnedSemantics.hasFlag(SemanticsFlag.isSelected), isTrue);

      // Narrow drawer verification (320x640 and 390x844).
      for (final size in const <Size>[Size(320, 640), Size(390, 844)]) {
        await setViewport(tester, size);
        await pumpNotesView(tester);
        expect(tester.takeException(), isNull);

        await openNavDrawer(tester);
        expect(tester.takeException(), isNull);
        expect(
          tester
              .getSize(
                find.byKey(
                  NotesWorkspaceNavPanel.pinnedFolderItemKey(nested.id),
                ),
              )
              .height,
          greaterThanOrEqualTo(48.0),
        );
        expect(
          tester
              .getSize(
                find.byKey(
                  NotesWorkspaceNavPanel.pinnedFolderActionsKey(nested.id),
                ),
              )
              .height,
          greaterThanOrEqualTo(48.0),
        );

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.closeButtonKey));
        await tester.pumpAndSettle();
      }
    });

    testWidgets(
        '23. Existing Favorites and Recently Opened Quick Access navigation remain unchanged',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final folder = await repo.createFolder(
        id: 'f-qa-unchanged',
        name: 'Journal',
        sortOrder: 10,
      );
      final fav = await repo.createNote(
        NoteEntity(
          id: 'n-qa-unchanged-fav',
          title: 'Pinned Note Entry',
          content: NoteDocumentCodec.fromPlainText('Important takeaways'),
          folderId: folder.id,
          isFavorite: true,
        ),
      );
      await controller.loadNotes();
      await controller.pinFolder(folder.id);
      await pumpNotesView(tester);

      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(folder.id)),
      );
      await tester.tap(find.text('Pinned Note Entry').last);
      await tester.pumpAndSettle();
      await controller.recordNoteOpened(fav.id);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
      await tester.pumpAndSettle();
      expect(controller.state.selectedFolderId, isNull);
      expect(controller.state.sectionFilter, 'favorites');
      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);
      expect(find.text('Pinned Note Entry'), findsWidgets);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.recentKey));
      await tester.pumpAndSettle();
      expect(controller.state.selectedFolderId, isNull);
      expect(controller.state.sectionFilter, 'recent');
      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);
      expect(find.text('Pinned Note Entry'), findsWidgets);

      await teardownTree(tester);
    });
  });
}
