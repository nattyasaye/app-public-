import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_contracts.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/domain/notes/note_folder_models.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

class _LegacyInMemoryNotesRepository implements INotesRepository {
  final Map<String, NoteEntity> store = <String, NoteEntity>{};
  final Set<String> customFolders = <String>{};

  void seed(NoteEntity note) {
    store[note.id] = note;
  }

  @override
  Future<NoteEntity> createNote(NoteEntity note) async {
    store[note.id] = note;
    return note;
  }

  @override
  Future<NoteEntity?> getNoteById(String id) async => store[id];

  @override
  Future<List<NoteEntity>> getAllNotes() async => store.values.toList();

  @override
  Future<List<NoteEntity>> getNotes({bool includeArchived = false}) async {
    return store.values.where((NoteEntity n) {
      if (n.isTrashed) return false;
      if (!includeArchived && n.isArchived) return false;
      return true;
    }).toList();
  }

  @override
  Future<List<NoteEntity>> getNotesForTask(String taskId) async => store.values
      .where(
        (NoteEntity n) =>
            !n.isTrashed &&
            n.linkedModule == NoteEntity.taskLinkModule &&
            n.linkedId == taskId,
      )
      .toList();

  @override
  Future<List<NoteEntity>> getNotesForProject(String projectId) async =>
      store.values
          .where((NoteEntity n) => !n.isTrashed && n.projectId == projectId)
          .toList();

  @override
  Future<void> updateNote(NoteEntity note) async {
    store[note.id] = note;
  }

  @override
  Future<void> deleteNote(String id) async {
    final existing = store[id];
    if (existing != null) {
      store[id] = existing.copyWith(isTrashed: true, isPinned: false);
    }
  }

  @override
  Future<void> restoreNote(String id) async {
    final existing = store[id];
    if (existing != null) {
      store[id] = existing.copyWith(isTrashed: false);
    }
  }

  @override
  Future<void> permanentlyDeleteNote(String id) async {
    store.remove(id);
  }

  @override
  Future<void> emptyTrash() async {
    store.removeWhere((_, NoteEntity n) => n.isTrashed);
  }

  @override
  Future<List<String>> loadCustomFolders() async =>
      customFolders.toList()..sort();

  @override
  Future<void> saveCustomFolders(List<String> folders) async {
    customFolders
      ..clear()
      ..addAll(folders);
  }
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.4.3C-2 — Pinned Notes Terminology & Mobile Header Clarity',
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

    Future<void> openNavDrawer(WidgetTester tester) async {
      await tester.tap(
        find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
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
      '1, 2 & 3. Pinned Notes chip uses clear note-pin terminology & icon, filters pinned notes, and keeps Pinned Folders distinct',
      (tester) async {
        await setViewport(tester, const Size(1280, 800));
        final work = await repo.createFolder(
          id: 'f-pin-work',
          name: 'Work',
          sortOrder: 10,
        );
        final unpinnedFolder = await repo.createFolder(
          id: 'f-unpinned',
          name: 'Reading',
          sortOrder: 20,
        );
        await repo.createNote(
          NoteEntity(
            id: 'n-pinned-note',
            title: 'Pinned Architecture Note',
            content: NoteDocumentCodec.fromPlainText('Important spec'),
            folderId: unpinnedFolder.id,
            isPinned: true,
          ),
        );
        await repo.createNote(
          NoteEntity(
            id: 'n-work-regular',
            title: 'Regular Work Note',
            content: NoteDocumentCodec.fromPlainText('Regular work body'),
            folderId: work.id,
            isPinned: false,
          ),
        );

        await controller.loadNotes();
        await controller.pinFolder(work.id);
        await pumpNotesView(tester);

        // Old bare 'Pinned' ChoiceChip is replaced by 'Pinned Notes' with a pin icon.
        expect(find.widgetWithText(ChoiceChip, 'Pinned'), findsNothing);
        final pinnedNotesChip = find.widgetWithText(ChoiceChip, 'Pinned Notes');
        expect(pinnedNotesChip, findsOneWidget);
        expect(
          find.descendant(
            of: pinnedNotesChip,
            matching: find.byIcon(Icons.push_pin_outlined),
          ),
          findsOneWidget,
        );

        // Distinct PINNED FOLDERS sidebar section stays intact.
        expect(
          find.byKey(NotesWorkspaceNavPanel.pinnedFoldersSectionKey),
          findsOneWidget,
        );
        expect(find.text('PINNED FOLDERS'), findsOneWidget);
        expect(
          find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(work.id)),
          findsOneWidget,
        );

        // Selecting Pinned Notes filters individual pinned notes, not pinned folders.
        await tester.tap(pinnedNotesChip);
        await tester.pumpAndSettle();
        expect(controller.state.sectionFilter, 'pinned');
        expect(
          find.descendant(
            of: pinnedNotesChip,
            matching: find.byIcon(Icons.push_pin_rounded),
          ),
          findsOneWidget,
        );
        expect(find.text('Pinned Architecture Note'), findsWidgets);
        expect(find.text('Regular Work Note'), findsNothing);
        // Wide master header reflects updated _sectionDisplayLabel('pinned').
        expect(find.textContaining('Pinned Notes'), findsWidgets);

        // Pinned Folders shortcut still opens the Work folder independently.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(work.id)),
        );
        await tester.pumpAndSettle();
        expect(controller.state.sectionFilter, 'active');
        expect(controller.state.selectedFolderId, work.id);
        expect(find.text('Regular Work Note'), findsWidgets);
        expect(find.text('Pinned Architecture Note'), findsNothing);
      },
    );

    testWidgets(
      '4, 5 & 6. Filters is permanently reachable beside search without horizontal scroll across 320/360/390/430dp and shows active filter count',
      (tester) async {
        for (final size in const <Size>[
          Size(320, 568),
          Size(360, 780),
          Size(390, 844),
          Size(430, 932),
        ]) {
          await setViewport(tester, size);
          await repo.createNote(
            NoteEntity(
              id: 'n-mobile-${size.width.toInt()}',
              title: 'Mobile Sprint Checklist',
              content: NoteDocumentCodec.fromPlainText('Sprint body'),
              tags: const <String>['sprint'],
              createdAt: fakeNow,
              updatedAt: fakeNow,
            ),
          );
          await controller.loadNotes();
          controller.setTagFilter('all');
          controller.setDateFilter('all');
          await pumpNotesView(tester);

          final searchBarFinder = find.byType(DaywellSearchFilterBar);
          final filtersFinder = find.byKey(NotesView.filtersButtonKey);
          expect(searchBarFinder, findsOneWidget);
          expect(filtersFinder, findsOneWidget);
          expect(find.widgetWithText(FilterChip, 'Filters'), findsOneWidget);
          expect(
            find.descendant(of: searchBarFinder, matching: filtersFinder),
            findsOneWidget,
          );

          // Visible directly within viewport bounds without scrolling.
          final Rect filtersRect = tester.getRect(filtersFinder);
          expect(filtersRect.left, greaterThanOrEqualTo(0.0));
          expect(filtersRect.right, lessThanOrEqualTo(size.width));
          expect(
            tester.getRect(find.byType(DaywellSearchField)).right,
            lessThanOrEqualTo(filtersRect.left),
          );

          // Tappable immediately without horizontal ensureVisible scrolling.
          await tester.tap(filtersFinder);
          await tester.pumpAndSettle();
          expect(find.text('All Tags'), findsOneWidget);
          expect(find.text('Updated 7d'), findsOneWidget);

          // Selecting tag & date filters shows active filter count indicator.
          await tester.tap(find.widgetWithText(FilterChip, '#sprint'));
          await tester.pumpAndSettle();
          expect(find.byKey(NotesView.filtersActiveCountKey), findsOneWidget);
          expect(
            find.descendant(
              of: find.byKey(NotesView.filtersActiveCountKey),
              matching: find.text('1'),
            ),
            findsOneWidget,
          );

          await tester.tap(find.widgetWithText(ChoiceChip, 'Updated 7d'));
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: find.byKey(NotesView.filtersActiveCountKey),
              matching: find.text('2'),
            ),
            findsOneWidget,
          );

          // Closing toggle keeps Filters active when refinements are active.
          await tester.tap(filtersFinder);
          await tester.pumpAndSettle();
          expect(
            tester.widget<FilterChip>(filtersFinder).selected,
            isTrue,
          );

          // Clearing filters hides active count indicator cleanly.
          await tester.tap(find.text('Clear filters'));
          await tester.pumpAndSettle();
          expect(find.byKey(NotesView.filtersActiveCountKey), findsNothing);
          expect(
            tester.widget<FilterChip>(filtersFinder).selected,
            isFalse,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      '7, 8 & 9. Master header removes All Notes & Favorites, preserves Archive & Trash shortcuts, and stays identical across mobile, tablet, expanded, and collapsed sidebar states',
      (tester) async {
        await repo.createNote(
          NoteEntity(
            id: 'n-fav-hdr',
            title: 'Favorite Design Doc',
            content: NoteDocumentCodec.fromPlainText('Fav body'),
            isFavorite: true,
          ),
        );
        await repo.createNote(
          NoteEntity(
            id: 'n-arch-hdr',
            title: 'Archived Charter',
            content: NoteDocumentCodec.fromPlainText('Arch body'),
            isArchived: true,
          ),
        );
        await repo.createNote(
          NoteEntity(
            id: 'n-trash-hdr',
            title: 'Trashed Scratch',
            content: NoteDocumentCodec.fromPlainText('Trash body'),
            isTrashed: true,
          ),
        );
        await controller.loadNotes();

        void expectSimplifiedMasterHeaderChips() {
          expect(find.widgetWithText(ChoiceChip, 'All Notes'), findsNothing);
          expect(find.widgetWithText(ChoiceChip, 'Favorites'), findsNothing);
          expect(find.widgetWithText(ChoiceChip, 'Pinned'), findsNothing);
          expect(
            find.widgetWithText(ChoiceChip, 'Pinned Notes'),
            findsOneWidget,
          );
          expect(find.widgetWithText(ChoiceChip, 'Archive'), findsOneWidget);
          expect(find.widgetWithText(ChoiceChip, 'Trash'), findsOneWidget);
        }

        // Mobile (390x844): All Notes & Favorites absent from header, present in drawer.
        await setViewport(tester, const Size(390, 844));
        await pumpNotesView(tester);
        expectSimplifiedMasterHeaderChips();

        await openNavDrawer(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.allNotesKey), findsOneWidget);
        expect(find.byKey(NotesWorkspaceNavPanel.favoritesKey), findsOneWidget);
        await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
        await tester.pumpAndSettle();
        expect(controller.state.sectionFilter, 'favorites');
        expect(find.text('Favorite Design Doc'), findsOneWidget);

        // Master-header Archive and Trash shortcuts work directly.
        await tester.tap(find.widgetWithText(ChoiceChip, 'Archive'));
        await tester.pumpAndSettle();
        expect(controller.state.sectionFilter, 'archive');
        expect(find.text('Archived Charter'), findsOneWidget);

        await tester.tap(find.widgetWithText(ChoiceChip, 'Trash'));
        await tester.pumpAndSettle();
        expect(controller.state.sectionFilter, 'trash');
        expect(find.text('Trashed Scratch'), findsOneWidget);

        // Tablet (768x1024): defaults to collapsed sidebar; manual expand/collapse keeps chip set identical.
        await setViewport(tester, const Size(768, 1024));
        controller.selectAllNotes();
        await pumpNotesView(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
        expectSimplifiedMasterHeaderChips();

        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
        expectSimplifiedMasterHeaderChips();

        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
        expectSimplifiedMasterHeaderChips();

        await teardownTree(tester);

        // Wide (1280x800): defaults to expanded sidebar; collapse/expand keeps chip set identical.
        await setViewport(tester, const Size(1280, 800));
        controller.selectAllNotes();
        await pumpNotesView(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
        expectSimplifiedMasterHeaderChips();

        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
        expectSimplifiedMasterHeaderChips();

        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
        expectSimplifiedMasterHeaderChips();
      },
    );

    testWidgets(
      '10 & 11. Folder breadcrumbs and workspace sections do not show redundant active-summary or Clear filters, while real refinements show concise summary and Clear filters preserves destination',
      (tester) async {
        await setViewport(tester, const Size(390, 844));
        final work = await repo.createFolder(
          id: 'f-sum-work',
          name: 'Work',
          sortOrder: 10,
        );
        final eng = await repo.createFolder(
          id: 'f-sum-eng',
          name: 'Engineering',
          parentId: work.id,
          sortOrder: 0,
        );
        await repo.createNote(
          NoteEntity(
            id: 'n-eng-1',
            title: 'Architecture Blueprint',
            content: NoteDocumentCodec.fromPlainText('Layered architecture'),
            folderId: eng.id,
            tags: const <String>['arch'],
            isPinned: true,
            isFavorite: true,
            createdAt: fakeNow,
            updatedAt: fakeNow,
          ),
        );
        await repo.createNote(
          NoteEntity(
            id: 'n-eng-2',
            title: 'Release Notes',
            content: NoteDocumentCodec.fromPlainText('Changelog summary'),
            folderId: eng.id,
            tags: const <String>['release'],
            createdAt: fakeNow,
            updatedAt: fakeNow,
          ),
        );
        await controller.loadNotes();
        await pumpNotesView(tester);

        // Select nested folder Work / Engineering -> breadcrumb bar shown, NO Clear filters or redundant summary.
        await openNavDrawer(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey(work.id)),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(eng.id)),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);
        expect(find.text('Clear filters'), findsNothing);
        expect(find.textContaining('notes · Work'), findsNothing);
        expect(find.textContaining('note · Work'), findsNothing);

        // Switching to Favorites / Recently Opened / Pinned Notes / Archive / Trash alone shows NO Clear filters.
        for (final key in const <Key>[
          NotesWorkspaceNavPanel.favoritesKey,
          NotesWorkspaceNavPanel.recentKey,
        ]) {
          await openNavDrawer(tester);
          await tester.tap(find.byKey(key));
          await tester.pumpAndSettle();
          expect(find.text('Clear filters'), findsNothing);
        }
        for (final label in const <String>[
          'Pinned Notes',
          'Archive',
          'Trash',
        ]) {
          await tester.tap(find.widgetWithText(ChoiceChip, label));
          await tester.pumpAndSettle();
          expect(find.text('Clear filters'), findsNothing);
        }

        // Return to Work / Engineering and apply actual refinements (tag, date, search, sort).
        await openNavDrawer(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(eng.id)),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);

        await tester.tap(find.byKey(NotesView.filtersButtonKey));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilterChip, '#arch'));
        await tester.pumpAndSettle();
        expect(find.text('Clear filters'), findsOneWidget);
        expect(find.text('1 note · #arch'), findsOneWidget);
        // Does NOT repeat folder path already in breadcrumbs.
        expect(find.textContaining('Work / Engineering'), findsNothing);

        await tester.tap(find.widgetWithText(ChoiceChip, 'Updated 7d'));
        await tester.pumpAndSettle();
        expect(find.text('1 note · #arch · Updated 7d'), findsOneWidget);

        // Changing workspace destination preserves active refinements!
        await tester.tap(find.widgetWithText(ChoiceChip, 'Pinned Notes'));
        await tester.pumpAndSettle();
        expect(controller.state.tagFilter, 'arch');
        expect(controller.state.dateFilter, 'updated_7d');
        expect(
          find.text('1 note · Pinned Notes · #arch · Updated 7d'),
          findsOneWidget,
        );

        // Search + sort refinement summary also works and Clear filters keeps section.
        await tester.enterText(find.byType(DaywellSearchField), 'Blueprint');
        await tester.pumpAndSettle();
        controller.setSortBy('alpha');
        await tester.pumpAndSettle();
        expect(
          find.text(
            '1 note · Pinned Notes · "Blueprint" · #arch · Updated 7d · A–Z',
          ),
          findsOneWidget,
        );

        // Return to Engineering folder, tap Clear filters -> clears refinements while staying in Engineering.
        await openNavDrawer(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(eng.id)),
        );
        await tester.pumpAndSettle();
        expect(controller.state.selectedFolderId, eng.id);
        expect(find.text('Clear filters'), findsOneWidget);

        await tester.tap(find.text('Clear filters'));
        await tester.pumpAndSettle();
        expect(controller.state.selectedFolderId, eng.id);
        expect(controller.state.searchQuery, isEmpty);
        expect(controller.state.tagFilter, 'all');
        expect(controller.state.dateFilter, 'all');
        expect(controller.state.sortBy, 'recent');
        expect(find.text('Clear filters'), findsNothing);
        expect(find.text('Architecture Blueprint'), findsOneWidget);
        expect(find.text('Release Notes'), findsOneWidget);
      },
    );

    testWidgets(
      '12. Legacy hasFolderRepository == false controls remain intact without duplicating Filters',
      (tester) async {
        await setViewport(tester, const Size(390, 844));
        final legacyRepo = _LegacyInMemoryNotesRepository();
        legacyRepo.seed(
          NoteEntity(
            id: 'legacy-note-1',
            title: 'Legacy Field Note',
            content: 'Legacy content',
            category: 'reference',
            isPinned: true,
          ),
        );
        final legacyController = NotesController(repository: legacyRepo);
        addTearDown(legacyController.dispose);
        await legacyController.loadNotes();

        await pumpNotesView(tester, customController: legacyController);

        // Legacy fallback preserves All Notes, Favorites, category chips, and New Folder.
        expect(find.widgetWithText(ChoiceChip, 'All Notes'), findsOneWidget);
        expect(
          find.widgetWithText(ChoiceChip, 'Pinned Notes'),
          findsOneWidget,
        );
        expect(find.widgetWithText(ChoiceChip, 'Favorites'), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Archive'), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Trash'), findsOneWidget);
        expect(find.widgetWithText(FilterChip, 'All Folders'), findsOneWidget);
        expect(find.widgetWithText(FilterChip, 'Reference'), findsOneWidget);
        expect(find.widgetWithText(ActionChip, 'New Folder'), findsOneWidget);

        // Filters exists once, inside DaywellSearchFilterBar.
        expect(find.widgetWithText(FilterChip, 'Filters'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(DaywellSearchFilterBar),
            matching: find.byKey(NotesView.filtersButtonKey),
          ),
          findsOneWidget,
        );

        // Selecting a legacy category shows active summary & Clear filters.
        await tester.tap(find.widgetWithText(FilterChip, 'Reference'));
        await tester.pumpAndSettle();
        expect(find.text('1 note · Reference'), findsOneWidget);
        expect(find.text('Clear filters'), findsOneWidget);

        await tester.tap(find.text('Clear filters'));
        await tester.pumpAndSettle();
        expect(legacyController.state.categoryFilter, 'all');
        expect(find.text('Clear filters'), findsNothing);
      },
    );

    testWidgets(
      '13 & 14. All 8 target viewports render with zero overflow and >=48dp master-header interactive targets',
      (tester) async {
        final work = await repo.createFolder(
          id: 'f-resp-work',
          name: 'Work',
          sortOrder: 10,
        );
        await repo.createNote(
          NoteEntity(
            id: 'n-resp-1',
            title: 'Responsive Workspace Note',
            content: NoteDocumentCodec.fromPlainText('Body content'),
            folderId: work.id,
            tags: const <String>['design'],
            isPinned: true,
          ),
        );
        await controller.loadNotes();

        for (final size in const <Size>[
          Size(320, 568),
          Size(360, 780),
          Size(390, 844),
          Size(430, 932),
          Size(700, 800),
          Size(768, 1024),
          Size(900, 800),
          Size(1280, 800),
        ]) {
          await setViewport(tester, size);
          controller.selectFolderDestination(work.id);
          await pumpNotesView(tester);

          expect(
            tester.takeException(),
            isNull,
            reason: 'Unexpected layout/overflow exception at $size',
          );

          final navToggleSize = tester.getSize(
            find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
          );
          expect(navToggleSize.width, greaterThanOrEqualTo(48.0));
          expect(navToggleSize.height, greaterThanOrEqualTo(48.0));

          final filtersSize = tester.getSize(
            find.byKey(NotesView.filtersButtonKey),
          );
          expect(filtersSize.width, greaterThanOrEqualTo(48.0));
          expect(filtersSize.height, greaterThanOrEqualTo(48.0));

          for (final chipLabel in const <String>[
            'Pinned Notes',
            'Archive',
            'Trash',
          ]) {
            final chipSize = tester.getSize(
              find.widgetWithText(ChoiceChip, chipLabel),
            );
            expect(
              chipSize.width,
              greaterThanOrEqualTo(48.0),
              reason: '$chipLabel chip width below 48dp at $size',
            );
            expect(
              chipSize.height,
              greaterThanOrEqualTo(48.0),
              reason: '$chipLabel chip height below 48dp at $size',
            );
          }

          await teardownTree(tester);
        }
      },
    );
  });
}
