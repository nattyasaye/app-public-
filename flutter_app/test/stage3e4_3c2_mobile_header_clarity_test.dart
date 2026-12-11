import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/notes_folder_test_harness.dart';
import 'support/sqlite_test_helper.dart';

class _LegacyInMemoryNotesRepository implements INotesRepository {
  final Map<String, NoteEntity> store = <String, NoteEntity>{};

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
  Future<List<NoteEntity>> getNotes({
    String? category,
    String? projectId,
    String? goalId,
    String? linkedModule,
    String? linkedId,
    bool includeArchived = false,
    bool includeTrashed = false,
  }) async {
    return store.values.where((NoteEntity n) {
      if (category != null &&
          category != 'all' &&
          n.category != NoteEntity.normalizeCategory(category)) {
        return false;
      }
      if (!includeTrashed && n.isTrashed) return false;
      if (!includeArchived && n.isArchived) return false;
      return true;
    }).toList();
  }

  @override
  Future<List<NoteEntity>> getNotesByLink({
    required String linkedModule,
    required String linkedId,
    bool includeArchived = true,
    bool includeTrashed = false,
  }) async {
    return store.values
        .where(
          (NoteEntity n) =>
              n.linkedModule == linkedModule &&
              n.linkedId == linkedId &&
              (includeArchived || !n.isArchived) &&
              (includeTrashed || !n.isTrashed),
        )
        .toList();
  }

  @override
  Future<NoteEntity> updateNote(NoteEntity note) async {
    store[note.id] = note;
    return note;
  }

  @override
  Future<int> clearLinksForTarget({
    required String linkedModule,
    required String linkedId,
  }) async {
    return 0;
  }

  @override
  Future<void> deleteNote(String id) async {
    store.remove(id);
  }

  @override
  Future<List<NoteEntity>> searchNotes(String query) async {
    return store.values
        .where((NoteEntity n) => !n.isTrashed && n.matchesQuery(query))
        .toList();
  }
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.4.3C-2 — Pinned Notes Terminology & Mobile Header Clarity',
      () {
    Future<void> openNavDrawer(WidgetTester tester) async {
      await tester.tap(
        find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
      );
      await settleNotesUi(tester);
    }

    testWidgets(
      '1, 2 & 3. Pinned Notes chip uses clear note-pin terminology & icon, filters pinned notes, and keeps Pinned Folders distinct',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final work = await f.repo.createFolder(
          id: 'f-pin-work',
          name: 'Work',
          sortOrder: 10,
        );
        final unpinnedFolder = await f.repo.createFolder(
          id: 'f-unpinned',
          name: 'Reading',
          sortOrder: 20,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-pinned-note',
            title: 'Pinned Architecture Note',
            content: NoteDocumentCodec.fromPlainText('Important spec'),
            folderId: unpinnedFolder.id,
            isPinned: true,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-work-regular',
            title: 'Regular Work Note',
            content: NoteDocumentCodec.fromPlainText('Regular work body'),
            folderId: work.id,
            isPinned: false,
          ),
        );

        await f.controller.loadNotes();
        await f.controller.pinFolder(work.id);
        await f.pumpNotesView(tester);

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
        await settleNotesUi(tester);
        expect(f.controller.state.sectionFilter, 'pinned');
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
        await settleNotesUi(tester);
        expect(f.controller.state.sectionFilter, 'active');
        expect(f.controller.state.selectedFolderId, work.id);
        expect(find.text('Regular Work Note'), findsWidgets);
        expect(find.text('Pinned Architecture Note'), findsNothing);
      }),
    );

    testWidgets(
      '4, 5 & 6. Filters is permanently reachable beside search without horizontal scroll across 320/360/390/430dp and shows active filter count',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        for (final size in const <Size>[
          Size(320, 568),
          Size(360, 780),
          Size(390, 844),
          Size(430, 932),
        ]) {
          await setNotesViewport(tester, size);
          await f.repo.createNote(
            NoteEntity(
              id: 'n-mobile-${size.width.toInt()}',
              title: 'Mobile Sprint Checklist',
              content: NoteDocumentCodec.fromPlainText('Sprint body'),
              tags: const <String>['sprint'],
              createdAt: f.fakeNow,
              updatedAt: f.fakeNow,
            ),
          );
          await f.controller.loadNotes();
          f.controller.setTagFilter('all');
          f.controller.setDateFilter('all');
          await f.pumpNotesView(tester);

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
          await settleNotesUi(tester);
          expect(find.text('All Tags'), findsOneWidget);
          expect(find.text('Updated 7d'), findsOneWidget);

          // Selecting tag & date filters shows active filter count indicator.
          await tester.tap(find.widgetWithText(FilterChip, '#sprint'));
          await settleNotesUi(tester);
          expect(find.byKey(NotesView.filtersActiveCountKey), findsOneWidget);
          expect(
            find.descendant(
              of: find.byKey(NotesView.filtersActiveCountKey),
              matching: find.text('1'),
            ),
            findsOneWidget,
          );

          await tester.tap(find.widgetWithText(ChoiceChip, 'Updated 7d'));
          await settleNotesUi(tester);
          expect(
            find.descendant(
              of: find.byKey(NotesView.filtersActiveCountKey),
              matching: find.text('2'),
            ),
            findsOneWidget,
          );

          // Closing toggle keeps Filters active when refinements are active.
          await tester.tap(filtersFinder);
          await settleNotesUi(tester);
          expect(
            tester.widget<FilterChip>(filtersFinder).selected,
            isTrue,
          );

          // Clearing filters hides active count indicator cleanly.
          await tester.tap(find.text('Clear filters'));
          await settleNotesUi(tester);
          expect(find.byKey(NotesView.filtersActiveCountKey), findsNothing);
          expect(
            tester.widget<FilterChip>(filtersFinder).selected,
            isFalse,
          );
          expect(tester.takeException(), isNull);
          await unmountNotesTree(tester);
        }
      }),
    );

    testWidgets(
      '7, 8 & 9. Master header removes All Notes & Favorites, preserves Archive & Trash shortcuts, and stays identical across mobile, tablet, expanded, and collapsed sidebar states',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await f.repo.createNote(
          NoteEntity(
            id: 'n-fav-hdr',
            title: 'Favorite Design Doc',
            content: NoteDocumentCodec.fromPlainText('Fav body'),
            isFavorite: true,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-arch-hdr',
            title: 'Archived Charter',
            content: NoteDocumentCodec.fromPlainText('Arch body'),
            isArchived: true,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-trash-hdr',
            title: 'Trashed Scratch',
            content: NoteDocumentCodec.fromPlainText('Trash body'),
            isTrashed: true,
          ),
        );
        await f.controller.loadNotes();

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
        await setNotesViewport(tester, const Size(390, 844));
        await f.pumpNotesView(tester);
        expectSimplifiedMasterHeaderChips();

        await openNavDrawer(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.allNotesKey), findsOneWidget);
        expect(
          find.byKey(NotesWorkspaceNavPanel.favoritesKey),
          findsOneWidget,
        );
        await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
        await settleNotesUi(tester);
        expect(f.controller.state.sectionFilter, 'favorites');
        expect(find.text('Favorite Design Doc'), findsOneWidget);

        // Master-header Archive and Trash shortcuts work directly.
        await tester.tap(find.widgetWithText(ChoiceChip, 'Archive'));
        await settleNotesUi(tester);
        expect(f.controller.state.sectionFilter, 'archive');
        expect(find.text('Archived Charter'), findsOneWidget);

        final trashChip = find.widgetWithText(ChoiceChip, 'Trash');
        await tester.ensureVisible(trashChip);
        await settleNotesUi(tester);
        await tester.tap(trashChip);
        await settleNotesUi(tester);
        expect(f.controller.state.sectionFilter, 'trash');
        expect(find.text('Trashed Scratch'), findsOneWidget);

        await unmountNotesTree(tester);

        // Tablet (768x1024): defaults to collapsed sidebar; manual expand/collapse keeps chip set identical.
        await setNotesViewport(tester, const Size(768, 1024));
        f.controller.selectAllNotes();
        await f.pumpNotesView(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
        expectSimplifiedMasterHeaderChips();

        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
        expectSimplifiedMasterHeaderChips();

        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
        expectSimplifiedMasterHeaderChips();

        await unmountNotesTree(tester);

        // Wide (1280x800): defaults to expanded sidebar; collapse/expand keeps chip set identical.
        await setNotesViewport(tester, const Size(1280, 800));
        f.controller.selectAllNotes();
        await f.pumpNotesView(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
        expectSimplifiedMasterHeaderChips();

        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
        expectSimplifiedMasterHeaderChips();

        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
        expectSimplifiedMasterHeaderChips();
      }),
    );

    testWidgets(
      '10 & 11. Folder breadcrumbs and workspace sections do not show redundant active-summary or Clear filters, while real refinements show concise summary and Clear filters preserves destination',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(390, 844));
        final work = await f.repo.createFolder(
          id: 'f-sum-work',
          name: 'Work',
          sortOrder: 10,
        );
        final eng = await f.repo.createFolder(
          id: 'f-sum-eng',
          name: 'Engineering',
          parentId: work.id,
          sortOrder: 0,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-eng-1',
            title: 'Architecture Blueprint',
            content: NoteDocumentCodec.fromPlainText('Layered architecture'),
            folderId: eng.id,
            tags: const <String>['arch'],
            isPinned: true,
            isFavorite: true,
            createdAt: f.fakeNow,
            updatedAt: f.fakeNow,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-eng-2',
            title: 'Release Notes',
            content: NoteDocumentCodec.fromPlainText('Changelog summary'),
            folderId: eng.id,
            tags: const <String>['release'],
            createdAt: f.fakeNow,
            updatedAt: f.fakeNow,
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        // Select nested folder Work / Engineering -> breadcrumb bar shown, NO Clear filters or redundant summary.
        await openNavDrawer(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey(work.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(eng.id)),
        );
        await settleNotesUi(tester);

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
          await settleNotesUi(tester);
          expect(find.text('Clear filters'), findsNothing);
        }
        for (final label in const <String>[
          'Pinned Notes',
          'Archive',
          'Trash',
        ]) {
          final chipFinder = find.widgetWithText(ChoiceChip, label);
          await tester.ensureVisible(chipFinder);
          await settleNotesUi(tester);
          await tester.tap(chipFinder);
          await settleNotesUi(tester);
          expect(find.text('Clear filters'), findsNothing);
        }

        // Return to Work / Engineering and apply actual refinements (tag, date, search, sort).
        await openNavDrawer(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(eng.id)),
        );
        await settleNotesUi(tester);
        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);

        await tester.tap(find.byKey(NotesView.filtersButtonKey));
        await settleNotesUi(tester);
        await tester.tap(find.widgetWithText(FilterChip, '#arch'));
        await settleNotesUi(tester);
        expect(find.text('Clear filters'), findsOneWidget);
        expect(find.text('1 note · #arch'), findsOneWidget);
        // Does NOT repeat folder path already in breadcrumbs.
        expect(find.textContaining('Work / Engineering'), findsNothing);

        await tester.tap(find.widgetWithText(ChoiceChip, 'Updated 7d'));
        await settleNotesUi(tester);
        expect(find.text('1 note · #arch · Updated 7d'), findsOneWidget);

        // Changing workspace destination preserves active refinements!
        await tester.tap(find.widgetWithText(ChoiceChip, 'Pinned Notes'));
        await settleNotesUi(tester);
        expect(f.controller.state.tagFilter, 'arch');
        expect(f.controller.state.dateFilter, 'updated_7d');
        expect(
          find.text('1 note · Pinned Notes · #arch · Updated 7d'),
          findsOneWidget,
        );

        // Search + sort refinement summary also works and Clear filters keeps section.
        await tester.enterText(find.byType(DaywellSearchField), 'Blueprint');
        await settleNotesUi(tester);
        f.controller.setSortBy('alpha');
        await settleNotesUi(tester);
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
        await settleNotesUi(tester);
        expect(f.controller.state.selectedFolderId, eng.id);
        expect(find.text('Clear filters'), findsOneWidget);

        await tester.tap(find.text('Clear filters'));
        await settleNotesUi(tester);
        expect(f.controller.state.selectedFolderId, eng.id);
        expect(f.controller.state.searchQuery, isEmpty);
        expect(f.controller.state.tagFilter, 'all');
        expect(f.controller.state.dateFilter, 'all');
        expect(f.controller.state.sortBy, 'recent');
        expect(find.text('Clear filters'), findsNothing);
        expect(find.text('Architecture Blueprint'), findsOneWidget);
        expect(find.text('Release Notes'), findsOneWidget);
      }),
    );

    testWidgets(
      '12. Legacy hasFolderRepository == false controls remain intact without duplicating Filters',
      (tester) async {
        await setNotesViewport(tester, const Size(390, 844));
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

        try {
          await legacyController.loadNotes();
          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: NotesView(controller: legacyController),
            ),
          );
          await settleNotesUi(tester);

          // Legacy fallback preserves All Notes, Favorites, category chips, and New Folder.
          expect(find.widgetWithText(ChoiceChip, 'All Notes'), findsOneWidget);
          expect(
            find.widgetWithText(ChoiceChip, 'Pinned Notes'),
            findsOneWidget,
          );
          expect(find.widgetWithText(ChoiceChip, 'Favorites'), findsOneWidget);
          expect(find.widgetWithText(ChoiceChip, 'Archive'), findsOneWidget);
          expect(find.widgetWithText(ChoiceChip, 'Trash'), findsOneWidget);
          expect(
            find.widgetWithText(FilterChip, 'All Folders'),
            findsOneWidget,
          );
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
          final refChip = find.widgetWithText(FilterChip, 'Reference');
          await tester.ensureVisible(refChip);
          await settleNotesUi(tester);
          await tester.tap(refChip);
          await settleNotesUi(tester);
          expect(find.text('1 note · Reference'), findsOneWidget);
          expect(find.text('Clear filters'), findsOneWidget);

          await tester.tap(find.text('Clear filters'));
          await settleNotesUi(tester);
          expect(legacyController.state.categoryFilter, 'all');
          expect(find.text('Clear filters'), findsNothing);
        } finally {
          await unmountNotesTree(tester);
          legacyController.dispose();
        }
      },
    );

    testWidgets(
      '13 & 14. All 8 target viewports render with zero overflow and >=48dp master-header interactive targets',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        final work = await f.repo.createFolder(
          id: 'f-resp-work',
          name: 'Work',
          sortOrder: 10,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-resp-1',
            title: 'Responsive Workspace Note',
            content: NoteDocumentCodec.fromPlainText('Body content'),
            folderId: work.id,
            tags: const <String>['design'],
            isPinned: true,
          ),
        );
        await f.controller.loadNotes();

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
          await setNotesViewport(tester, size);
          f.controller.selectFolderDestination(work.id);
          await f.pumpNotesView(tester);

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

          await unmountNotesTree(tester);
        }
      }),
    );
  });
}
