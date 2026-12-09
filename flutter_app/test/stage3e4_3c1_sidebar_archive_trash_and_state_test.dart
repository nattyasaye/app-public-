import 'dart:async';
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
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group(
      'Stage 3E.4.3C-1 — Sidebar Archive/Trash Navigation & State Exclusivity',
      () {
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
      DaywellShellController? shellController,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.light,
          home: shellController == null
              ? NotesView(controller: controller)
              : PopScope<Object?>(
                  canPop: false,
                  onPopInvokedWithResult: (bool didPop, Object? _) {
                    if (!didPop) {
                      unawaited(shellController.handleSystemBack());
                    }
                  },
                  child: NotesView(
                    controller: controller,
                    shellController: shellController,
                  ),
                ),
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

    bool isWidgetSelected(WidgetTester tester, Key key) {
      final semantics = tester.getSemantics(find.byKey(key)).getSemanticsData();
      return semantics.hasFlag(SemanticsFlag.isSelected);
    }

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.ensureInitialized();
      repo = DriftNotesRepository(db);
      fakeNow = DateTime.utc(2026, 12, 9, 8, 0);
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

    testWidgets(
        '1, 2 & 10. Mobile drawer displays ARCHIVE & TRASH below FOLDERS with counts, navigates to Archive/Trash, and closes drawer',
        (tester) async {
      await setViewport(tester, const Size(390, 844));
      final work = await repo.createFolder(
        id: 'f-mob-work',
        name: 'Work',
        sortOrder: 10,
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-mob-active',
          title: 'Active Sprint',
          content: NoteDocumentCodec.fromPlainText('Active body'),
          folderId: work.id,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-mob-arch',
          title: 'Archived Charter',
          content: NoteDocumentCodec.fromPlainText('Archive body'),
          folderId: work.id,
          isArchived: true,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-mob-trash-1',
          title: 'Discarded Draft',
          content: NoteDocumentCodec.fromPlainText('Trash body 1'),
          folderId: work.id,
          isTrashed: true,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-mob-trash-2',
          title: 'Old Scratchpad',
          content: NoteDocumentCodec.fromPlainText('Trash body 2'),
          folderId: BuiltInNoteFolderIds.general,
          isTrashed: true,
        ),
      );

      await controller.loadNotes();
      await controller.pinFolder(work.id);
      await pumpNotesView(tester);

      await openNavDrawer(tester);
      expect(
        find.byKey(NotesWorkspaceNavPanel.archiveSectionKey),
        findsOneWidget,
      );
      expect(find.byKey(NotesWorkspaceNavPanel.archiveKey), findsOneWidget);
      expect(find.byKey(NotesWorkspaceNavPanel.trashKey), findsOneWidget);
      expect(find.text('ARCHIVE & TRASH'), findsOneWidget);

      // Verify strict order invariant: QUICK ACCESS -> PINNED FOLDERS -> FOLDERS -> ARCHIVE & TRASH
      final quickAccessY = tester.getTopLeft(find.text('QUICK ACCESS')).dy;
      final pinnedFoldersY = tester.getTopLeft(find.text('PINNED FOLDERS')).dy;
      final foldersY = tester.getTopLeft(find.text('FOLDERS')).dy;
      final archiveTrashY = tester.getTopLeft(find.text('ARCHIVE & TRASH')).dy;
      expect(quickAccessY, lessThan(pinnedFoldersY));
      expect(pinnedFoldersY, lessThan(foldersY));
      expect(foldersY, lessThan(archiveTrashY));

      // Verify >=48dp accessible touch targets and note counts.
      expect(
        tester.getSize(find.byKey(NotesWorkspaceNavPanel.archiveKey)).height,
        greaterThanOrEqualTo(48.0),
      );
      expect(
        tester.getSize(find.byKey(NotesWorkspaceNavPanel.trashKey)).height,
        greaterThanOrEqualTo(48.0),
      );
      expect(
        tester
            .getSemantics(find.byKey(NotesWorkspaceNavPanel.archiveKey))
            .getSemanticsData()
            .label,
        'Archive, 1',
      );
      expect(
        tester
            .getSemantics(find.byKey(NotesWorkspaceNavPanel.trashKey))
            .getSemanticsData()
            .label,
        'Trash, 2',
      );

      // Select Archive -> closes drawer and displays archived note.
      await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.archiveKey));
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
      expect(controller.state.sectionFilter, 'archive');
      expect(controller.state.selectedFolderId, isNull);
      expect(find.text('Archived Charter'), findsOneWidget);
      expect(find.text('Active Sprint'), findsNothing);
      expect(find.text('Discarded Draft'), findsNothing);

      // Reopen drawer -> tapping already-active Archive closes drawer cleanly.
      await openNavDrawer(tester);
      expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.archiveKey), isTrue);
      expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.trashKey), isFalse);
      await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.archiveKey));
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);

      // Open drawer -> select Trash -> closes drawer and displays global trashed notes.
      await openNavDrawer(tester);
      await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.trashKey));
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
      expect(controller.state.sectionFilter, 'trash');
      expect(controller.state.selectedFolderId, isNull);
      expect(find.text('Discarded Draft'), findsOneWidget);
      expect(find.text('Old Scratchpad'), findsOneWidget);
      expect(find.text('Archived Charter'), findsNothing);
    });

    testWidgets(
        '3 & 4. Wide sidebar navigates to Archive and Trash with distinct mutually exclusive active states',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      await repo.createNote(
        NoteEntity(
          id: 'n-wide-active',
          title: 'Active Roadmap',
          content: NoteDocumentCodec.fromPlainText('Active'),
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-wide-arch',
          title: 'Archived Spec',
          content: NoteDocumentCodec.fromPlainText('Archive'),
          isArchived: true,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-wide-trash',
          title: 'Trashed Scratch',
          content: NoteDocumentCodec.fromPlainText('Trash'),
          isTrashed: true,
        ),
      );

      await controller.loadNotes();
      await pumpNotesView(tester);

      expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.allNotesKey), isTrue);
      expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.archiveKey), isFalse);
      expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.trashKey), isFalse);

      // Tap Archive in wide sidebar.
      await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.archiveKey));
      expect(controller.state.sectionFilter, 'archive');
      expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.archiveKey), isTrue);
      expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.trashKey), isFalse);
      expect(isWidgetSelected(tester, NotesWorkspaceNavPanel.allNotesKey),
          isFalse);
      expect(
        isWidgetSelected(tester, NotesWorkspaceNavPanel.favoritesKey),
        isFalse,
      );
      expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.recentKey), isFalse);
      expect(find.text('Archived Spec'), findsOneWidget);
      expect(find.text('Active Roadmap'), findsNothing);

      // Tap Trash in wide sidebar.
      await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.trashKey));
      expect(controller.state.sectionFilter, 'trash');
      expect(isWidgetSelected(tester, NotesWorkspaceNavPanel.trashKey), isTrue);
      expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.archiveKey), isFalse);
      expect(isWidgetSelected(tester, NotesWorkspaceNavPanel.allNotesKey),
          isFalse);
      expect(find.text('Trashed Scratch'), findsOneWidget);
      expect(find.text('Archived Spec'), findsNothing);
    });

    testWidgets(
        '5, 6, 7 & 8. Archive/Trash clear folder selection for global results, suppress folder highlights during Archive/Trash/Pinned, and re-selecting folder restores active folder view',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final work = await repo.createFolder(
        id: 'f-scope-work',
        name: 'Work',
        sortOrder: 10,
      );
      final personal = await repo.createFolder(
        id: 'f-scope-personal',
        name: 'Personal',
        sortOrder: 20,
      );

      await repo.createNote(
        NoteEntity(
          id: 'n-work-act',
          title: 'Work Active Note',
          content: NoteDocumentCodec.fromPlainText('Work active'),
          folderId: work.id,
          isPinned: true,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-work-arch',
          title: 'Work Archived Note',
          content: NoteDocumentCodec.fromPlainText('Work arch'),
          folderId: work.id,
          isArchived: true,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-personal-arch',
          title: 'Personal Archived Note',
          content: NoteDocumentCodec.fromPlainText('Personal arch'),
          folderId: personal.id,
          isArchived: true,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-work-trash',
          title: 'Work Trashed Note',
          content: NoteDocumentCodec.fromPlainText('Work trash'),
          folderId: work.id,
          isTrashed: true,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-personal-trash',
          title: 'Personal Trashed Note',
          content: NoteDocumentCodec.fromPlainText('Personal trash'),
          folderId: personal.id,
          isTrashed: true,
        ),
      );

      await controller.loadNotes();
      await controller.pinFolder(work.id);
      await pumpNotesView(tester);

      // Select Work folder -> both canonical and pinned rows active, breadcrumbs shown.
      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(work.id)),
      );
      expect(controller.state.selectedFolderId, work.id);
      expect(controller.state.sectionFilter, 'active');
      expect(
        isWidgetSelected(tester, NotesWorkspaceNavPanel.folderItemKey(work.id)),
        isTrue,
      );
      expect(
        isWidgetSelected(
          tester,
          NotesWorkspaceNavPanel.pinnedFolderItemKey(work.id),
        ),
        isTrue,
      );
      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);
      expect(find.text('Work Active Note'), findsOneWidget);

      // Switch to Pinned Notes -> neither canonical nor pinned Work row highlighted.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Pinned Notes'));
      await tester.pumpAndSettle();
      expect(controller.state.sectionFilter, 'pinned');
      expect(controller.state.selectedFolderId, isNull);
      expect(
        isWidgetSelected(tester, NotesWorkspaceNavPanel.folderItemKey(work.id)),
        isFalse,
      );
      expect(
        isWidgetSelected(
          tester,
          NotesWorkspaceNavPanel.pinnedFolderItemKey(work.id),
        ),
        isFalse,
      );
      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);

      // Re-select Work folder, then navigate to Archive -> clears folder selection & shows global Archive.
      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(work.id)),
      );
      expect(controller.state.selectedFolderId, work.id);
      controller.setCategoryFilter('reference');
      controller.setIncludeSubfolderNotes(true);

      await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.archiveKey));
      expect(controller.state.sectionFilter, 'archive');
      expect(controller.state.selectedFolderId, isNull);
      expect(controller.state.categoryFilter, 'all');
      expect(controller.state.includeSubfolderNotes, isFalse);
      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);
      expect(
        isWidgetSelected(tester, NotesWorkspaceNavPanel.archiveKey),
        isTrue,
      );
      expect(
        isWidgetSelected(tester, NotesWorkspaceNavPanel.folderItemKey(work.id)),
        isFalse,
      );
      expect(
        isWidgetSelected(
          tester,
          NotesWorkspaceNavPanel.pinnedFolderItemKey(work.id),
        ),
        isFalse,
      );
      // Both Work and Personal archived notes appear.
      expect(find.text('Work Archived Note'), findsOneWidget);
      expect(find.text('Personal Archived Note'), findsOneWidget);

      // Select Work folder from Archive -> returns cleanly to active folder view.
      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(work.id)),
      );
      expect(controller.state.sectionFilter, 'active');
      expect(controller.state.selectedFolderId, work.id);
      expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.archiveKey), isFalse);
      expect(
        isWidgetSelected(tester, NotesWorkspaceNavPanel.folderItemKey(work.id)),
        isTrue,
      );
      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);
      expect(find.text('Work Active Note'), findsOneWidget);
      expect(find.text('Personal Archived Note'), findsNothing);

      // Navigate to Trash from active Work folder -> clears folder selection & shows global Trash.
      await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.trashKey));
      expect(controller.state.sectionFilter, 'trash');
      expect(controller.state.selectedFolderId, isNull);
      expect(controller.state.categoryFilter, 'all');
      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);
      expect(isWidgetSelected(tester, NotesWorkspaceNavPanel.trashKey), isTrue);
      expect(
        isWidgetSelected(tester, NotesWorkspaceNavPanel.folderItemKey(work.id)),
        isFalse,
      );
      expect(
        isWidgetSelected(
          tester,
          NotesWorkspaceNavPanel.pinnedFolderItemKey(work.id),
        ),
        isFalse,
      );
      expect(find.text('Work Trashed Note'), findsOneWidget);
      expect(find.text('Personal Trashed Note'), findsOneWidget);

      // Re-select Work folder via pinned folder shortcut after Trash -> returns to active folder view.
      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(work.id)),
      );
      expect(controller.state.sectionFilter, 'active');
      expect(controller.state.selectedFolderId, work.id);
      expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.trashKey), isFalse);
      expect(
        isWidgetSelected(
          tester,
          NotesWorkspaceNavPanel.pinnedFolderItemKey(work.id),
        ),
        isTrue,
      );
      expect(find.text('Work Active Note'), findsOneWidget);
    });

    testWidgets(
        '9. Folder expansion and pinned-folder state survive section navigation across All Notes, Favorites, Recently Opened, Archive, and Trash',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final parent = await repo.createFolder(
        id: 'f-parent-survive',
        name: 'Engineering',
        sortOrder: 10,
      );
      final child = await repo.createFolder(
        id: 'f-child-survive',
        name: 'Architecture',
        parentId: parent.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      controller.expandFolder(parent.id);
      await controller.pinFolder(child.id);
      await pumpNotesView(tester);

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(child.id)),
        findsOneWidget,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(child.id)),
        findsOneWidget,
      );

      for (final key in <Key>[
        NotesWorkspaceNavPanel.favoritesKey,
        NotesWorkspaceNavPanel.recentKey,
        NotesWorkspaceNavPanel.archiveKey,
        NotesWorkspaceNavPanel.trashKey,
        NotesWorkspaceNavPanel.allNotesKey,
      ]) {
        await tapVisible(tester, find.byKey(key));
        expect(controller.state.isFolderExpanded(parent.id), isTrue);
        expect(controller.state.pinnedFolderIds, <String>[child.id]);
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(child.id)),
          findsOneWidget,
        );
        expect(
          find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(child.id)),
          findsOneWidget,
        );
      }
    });

    testWidgets(
        '11. Pending wide-editor changes are flushed before navigating to Archive or Trash',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final work = await repo.createFolder(
        id: 'f-flush-work',
        name: 'Specs',
        sortOrder: 10,
      );
      final noteA = await repo.createNote(
        NoteEntity(
          id: 'n-flush-archive',
          title: 'Original Draft Alpha',
          content: NoteDocumentCodec.fromPlainText('Draft body A'),
          folderId: work.id,
        ),
      );
      final noteB = await repo.createNote(
        NoteEntity(
          id: 'n-flush-trash',
          title: 'Original Draft Beta',
          content: NoteDocumentCodec.fromPlainText('Draft body B'),
          folderId: work.id,
        ),
      );

      await controller.loadNotes();
      controller.selectFolderDestination(work.id);
      await pumpNotesView(tester);

      // Edit Alpha and immediately tap Archive before debounce timer completes.
      await tester.tap(find.text('Original Draft Alpha').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        editorTitleFieldFinder(),
        'Flushed Before Archive Nav',
      );
      await tester.pump(const Duration(milliseconds: 50));

      await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.archiveKey));
      expect(controller.state.sectionFilter, 'archive');
      final persistedA = await repo.getNoteById(noteA.id);
      expect(persistedA?.title, 'Flushed Before Archive Nav');

      // Return to Specs, edit Beta, and immediately tap Trash before debounce completes.
      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(work.id)),
      );
      await tester.tap(find.text('Original Draft Beta').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        editorTitleFieldFinder(),
        'Flushed Before Trash Nav',
      );
      await tester.pump(const Duration(milliseconds: 50));

      await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.trashKey));
      expect(controller.state.sectionFilter, 'trash');
      final persistedB = await repo.getNoteById(noteB.id);
      expect(persistedB?.title, 'Flushed Before Trash Nav');

      await teardownTree(tester);
    });

    testWidgets(
        '12. Android back navigation unwinds Archive/Trash/Pinned without restoring stale folder selection',
        (tester) async {
      await setViewport(tester, const Size(390, 844));
      final work = await repo.createFolder(
        id: 'f-back-work',
        name: 'Work',
        sortOrder: 10,
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-back-work',
          title: 'Work Spec Note',
          content: NoteDocumentCodec.fromPlainText('Work content'),
          folderId: work.id,
          isPinned: true,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-back-general',
          title: 'General Reference',
          content: NoteDocumentCodec.fromPlainText('General content'),
          folderId: BuiltInNoteFolderIds.general,
        ),
      );
      await controller.loadNotes();
      final shell = DaywellShellController(initialTab: DaywellTabId.notes);
      addTearDown(shell.dispose);

      await pumpNotesView(tester, shellController: shell);

      // Select Work folder from mobile drawer.
      await openNavDrawer(tester);
      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(work.id)),
      );
      expect(controller.state.selectedFolderId, work.id);

      // Switch to Archive, then Trash from mobile drawer.
      await openNavDrawer(tester);
      await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.archiveKey));
      expect(controller.state.sectionFilter, 'archive');
      expect(controller.state.selectedFolderId, isNull);

      await openNavDrawer(tester);
      await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.trashKey));
      expect(controller.state.sectionFilter, 'trash');
      expect(controller.state.selectedFolderId, isNull);

      // Open drawer then press back -> closes drawer first.
      await openNavDrawer(tester);
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
      expect(controller.state.sectionFilter, 'trash');

      // Back unwinds Trash -> Archive (no stale folder).
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(controller.state.sectionFilter, 'archive');
      expect(controller.state.selectedFolderId, isNull);
      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);

      // Back unwinds Archive -> All Notes (no stale Work folder restored).
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(controller.state.sectionFilter, 'active');
      expect(controller.state.selectedFolderId, isNull);
      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);
      expect(find.text('Work Spec Note'), findsOneWidget);
      expect(find.text('General Reference'), findsOneWidget);

      // Select Work again, switch to Pinned chip, press back -> lands on All Notes without stale Work folder.
      await openNavDrawer(tester);
      await tapVisible(
        tester,
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(work.id)),
      );
      expect(controller.state.selectedFolderId, work.id);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Pinned Notes'));
      await tester.pumpAndSettle();
      expect(controller.state.sectionFilter, 'pinned');
      expect(controller.state.selectedFolderId, isNull);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(controller.state.sectionFilter, 'active');
      expect(controller.state.selectedFolderId, isNull);
      expect(find.text('General Reference'), findsOneWidget);
    });
  });
}
