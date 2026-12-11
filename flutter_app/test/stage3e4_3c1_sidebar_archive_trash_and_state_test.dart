import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/notes_folder_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group(
      'Stage 3E.4.3C-1 — Sidebar Archive/Trash Navigation & State Exclusivity',
      () {
    Future<void> pumpNotesWithShell(
      WidgetTester tester,
      NotesController controller, {
      required DaywellShellController shellController,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.light,
          home: PopScope<Object?>(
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
      await settleNotesUi(tester);
    }

    Future<void> openNavDrawer(WidgetTester tester) async {
      await tester.tap(
        find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
      );
      await settleNotesUi(tester);
    }

    Future<void> tapVisible(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await settleNotesUi(tester);
      await tester.tap(finder);
      await settleNotesUi(tester);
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

    testWidgets(
      '1, 2 & 10. Mobile drawer displays ARCHIVE & TRASH below FOLDERS with counts, navigates to Archive/Trash, and closes drawer',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(390, 844));
        final work = await f.repo.createFolder(
          id: 'f-mob-work',
          name: 'Work',
          sortOrder: 10,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-mob-active',
            title: 'Active Sprint',
            content: NoteDocumentCodec.fromPlainText('Active body'),
            folderId: work.id,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-mob-arch',
            title: 'Archived Charter',
            content: NoteDocumentCodec.fromPlainText('Archive body'),
            folderId: work.id,
            isArchived: true,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-mob-trash-1',
            title: 'Discarded Draft',
            content: NoteDocumentCodec.fromPlainText('Trash body 1'),
            folderId: work.id,
            isTrashed: true,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-mob-trash-2',
            title: 'Old Scratchpad',
            content: NoteDocumentCodec.fromPlainText('Trash body 2'),
            folderId: BuiltInNoteFolderIds.general,
            isTrashed: true,
          ),
        );

        await f.controller.loadNotes();
        await f.controller.pinFolder(work.id);
        await f.pumpNotesView(tester);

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
        final pinnedFoldersY =
            tester.getTopLeft(find.text('PINNED FOLDERS')).dy;
        final foldersY = tester.getTopLeft(find.text('FOLDERS')).dy;
        final archiveTrashY =
            tester.getTopLeft(find.text('ARCHIVE & TRASH')).dy;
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
        expect(f.controller.state.sectionFilter, 'archive');
        expect(f.controller.state.selectedFolderId, isNull);
        expect(find.text('Archived Charter'), findsOneWidget);
        expect(find.text('Active Sprint'), findsNothing);
        expect(find.text('Discarded Draft'), findsNothing);

        // Reopen drawer -> tapping already-active Archive closes drawer cleanly.
        await openNavDrawer(tester);
        expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.archiveKey),
          isTrue,
        );
        expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.trashKey),
          isFalse,
        );
        await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.archiveKey));
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);

        // Open drawer -> select Trash -> closes drawer and displays global trashed notes.
        await openNavDrawer(tester);
        await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.trashKey));
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
        expect(f.controller.state.sectionFilter, 'trash');
        expect(f.controller.state.selectedFolderId, isNull);
        expect(find.text('Discarded Draft'), findsOneWidget);
        expect(find.text('Old Scratchpad'), findsOneWidget);
        expect(find.text('Archived Charter'), findsNothing);
      }),
    );

    testWidgets(
      '3 & 4. Wide sidebar navigates to Archive and Trash with distinct mutually exclusive active states',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        await f.repo.createNote(
          NoteEntity(
            id: 'n-wide-active',
            title: 'Active Roadmap',
            content: NoteDocumentCodec.fromPlainText('Active'),
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-wide-arch',
            title: 'Archived Spec',
            content: NoteDocumentCodec.fromPlainText('Archive'),
            isArchived: true,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-wide-trash',
            title: 'Trashed Scratch',
            content: NoteDocumentCodec.fromPlainText('Trash'),
            isTrashed: true,
          ),
        );

        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.allNotesKey),
          isTrue,
        );
        expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.archiveKey),
          isFalse,
        );
        expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.trashKey),
          isFalse,
        );

        // Tap Archive in wide sidebar.
        await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.archiveKey));
        expect(f.controller.state.sectionFilter, 'archive');
        expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.archiveKey),
          isTrue,
        );
        expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.trashKey),
          isFalse,
        );
        expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.allNotesKey),
          isFalse,
        );
        expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.favoritesKey),
          isFalse,
        );
        expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.recentKey),
          isFalse,
        );
        expect(find.text('Archived Spec'), findsOneWidget);
        expect(find.text('Active Roadmap'), findsNothing);

        // Tap Trash in wide sidebar.
        await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.trashKey));
        expect(f.controller.state.sectionFilter, 'trash');
        expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.trashKey),
          isTrue,
        );
        expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.archiveKey),
          isFalse,
        );
        expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.allNotesKey),
          isFalse,
        );
        expect(find.text('Trashed Scratch'), findsOneWidget);
        expect(find.text('Archived Spec'), findsNothing);
      }),
    );

    testWidgets(
      '5, 6, 7 & 8. Archive/Trash clear folder selection for global results, suppress folder highlights during Archive/Trash/Pinned, and re-selecting folder restores active folder view',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final work = await f.repo.createFolder(
          id: 'f-scope-work',
          name: 'Work',
          sortOrder: 10,
        );
        final personal = await f.repo.createFolder(
          id: 'f-scope-personal',
          name: 'Personal',
          sortOrder: 20,
        );

        await f.repo.createNote(
          NoteEntity(
            id: 'n-work-act',
            title: 'Work Active Note',
            content: NoteDocumentCodec.fromPlainText('Work active'),
            folderId: work.id,
            isPinned: true,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-work-arch',
            title: 'Work Archived Note',
            content: NoteDocumentCodec.fromPlainText('Work arch'),
            folderId: work.id,
            isArchived: true,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-personal-arch',
            title: 'Personal Archived Note',
            content: NoteDocumentCodec.fromPlainText('Personal arch'),
            folderId: personal.id,
            isArchived: true,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-work-trash',
            title: 'Work Trashed Note',
            content: NoteDocumentCodec.fromPlainText('Work trash'),
            folderId: work.id,
            isTrashed: true,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-personal-trash',
            title: 'Personal Trashed Note',
            content: NoteDocumentCodec.fromPlainText('Personal trash'),
            folderId: personal.id,
            isTrashed: true,
          ),
        );

        await f.controller.loadNotes();
        await f.controller.pinFolder(work.id);
        await f.pumpNotesView(tester);

        // Select Work folder -> both canonical and pinned rows active, breadcrumbs shown.
        await tapVisible(
          tester,
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(work.id)),
        );
        expect(f.controller.state.selectedFolderId, work.id);
        expect(f.controller.state.sectionFilter, 'active');
        expect(
          isWidgetSelected(
            tester,
            NotesWorkspaceNavPanel.folderItemKey(work.id),
          ),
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
        await settleNotesUi(tester);
        expect(f.controller.state.sectionFilter, 'pinned');
        expect(f.controller.state.selectedFolderId, isNull);
        expect(
          isWidgetSelected(
            tester,
            NotesWorkspaceNavPanel.folderItemKey(work.id),
          ),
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
        expect(f.controller.state.selectedFolderId, work.id);
        f.controller.setCategoryFilter('reference');
        f.controller.setIncludeSubfolderNotes(true);

        await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.archiveKey));
        expect(f.controller.state.sectionFilter, 'archive');
        expect(f.controller.state.selectedFolderId, isNull);
        expect(f.controller.state.categoryFilter, 'all');
        expect(f.controller.state.includeSubfolderNotes, isFalse);
        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);
        expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.archiveKey),
          isTrue,
        );
        expect(
          isWidgetSelected(
            tester,
            NotesWorkspaceNavPanel.folderItemKey(work.id),
          ),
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
        expect(f.controller.state.sectionFilter, 'active');
        expect(f.controller.state.selectedFolderId, work.id);
        expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.archiveKey),
          isFalse,
        );
        expect(
          isWidgetSelected(
            tester,
            NotesWorkspaceNavPanel.folderItemKey(work.id),
          ),
          isTrue,
        );
        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);
        expect(find.text('Work Active Note'), findsOneWidget);
        expect(find.text('Personal Archived Note'), findsNothing);

        // Navigate to Trash from active Work folder -> clears folder selection & shows global Trash.
        await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.trashKey));
        expect(f.controller.state.sectionFilter, 'trash');
        expect(f.controller.state.selectedFolderId, isNull);
        expect(f.controller.state.categoryFilter, 'all');
        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);
        expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.trashKey),
          isTrue,
        );
        expect(
          isWidgetSelected(
            tester,
            NotesWorkspaceNavPanel.folderItemKey(work.id),
          ),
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
        expect(f.controller.state.sectionFilter, 'active');
        expect(f.controller.state.selectedFolderId, work.id);
        expect(
          isWidgetSelected(tester, NotesWorkspaceNavPanel.trashKey),
          isFalse,
        );
        expect(
          isWidgetSelected(
            tester,
            NotesWorkspaceNavPanel.pinnedFolderItemKey(work.id),
          ),
          isTrue,
        );
        expect(find.text('Work Active Note'), findsOneWidget);
      }),
    );

    testWidgets(
      '9. Folder expansion and pinned-folder state survive section navigation across All Notes, Favorites, Recently Opened, Archive, and Trash',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final parent = await f.repo.createFolder(
          id: 'f-parent-survive',
          name: 'Engineering',
          sortOrder: 10,
        );
        final child = await f.repo.createFolder(
          id: 'f-child-survive',
          name: 'Architecture',
          parentId: parent.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        f.controller.expandFolder(parent.id);
        await f.controller.pinFolder(child.id);
        await f.pumpNotesView(tester);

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
          expect(f.controller.state.isFolderExpanded(parent.id), isTrue);
          expect(f.controller.state.pinnedFolderIds, <String>[child.id]);
          expect(
            find.byKey(NotesWorkspaceNavPanel.folderItemKey(child.id)),
            findsOneWidget,
          );
          expect(
            find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(child.id)),
            findsOneWidget,
          );
        }
      }),
    );

    testWidgets(
      '11. Pending wide-editor changes are flushed before navigating to Archive or Trash',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final work = await f.repo.createFolder(
          id: 'f-flush-work',
          name: 'Specs',
          sortOrder: 10,
        );
        final noteA = await f.repo.createNote(
          NoteEntity(
            id: 'n-flush-archive',
            title: 'Original Draft Alpha',
            content: NoteDocumentCodec.fromPlainText('Draft body A'),
            folderId: work.id,
          ),
        );
        final noteB = await f.repo.createNote(
          NoteEntity(
            id: 'n-flush-trash',
            title: 'Original Draft Beta',
            content: NoteDocumentCodec.fromPlainText('Draft body B'),
            folderId: work.id,
          ),
        );

        await f.controller.loadNotes();
        f.controller.selectFolderDestination(work.id);
        await f.pumpNotesView(tester);

        // Edit Alpha and immediately tap Archive before debounce timer completes.
        await tester.tap(find.text('Original Draft Alpha').last);
        await settleNotesUi(tester);
        await tester.enterText(
          editorTitleFieldFinder(),
          'Flushed Before Archive Nav',
        );
        await tester.pump(const Duration(milliseconds: 50));

        await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.archiveKey));
        expect(f.controller.state.sectionFilter, 'archive');
        final persistedA = await f.repo.getNoteById(noteA.id);
        expect(persistedA?.title, 'Flushed Before Archive Nav');

        // Return to Specs, edit Beta, and immediately tap Trash before debounce completes.
        await tapVisible(
          tester,
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(work.id)),
        );
        await tester.tap(find.text('Original Draft Beta').last);
        await settleNotesUi(tester);
        await tester.enterText(
          editorTitleFieldFinder(),
          'Flushed Before Trash Nav',
        );
        await tester.pump(const Duration(milliseconds: 50));

        await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.trashKey));
        expect(f.controller.state.sectionFilter, 'trash');
        final persistedB = await f.repo.getNoteById(noteB.id);
        expect(persistedB?.title, 'Flushed Before Trash Nav');
      }),
    );

    testWidgets(
      '12. Android back navigation unwinds Archive/Trash/Pinned without restoring stale folder selection',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(390, 844));
        final work = await f.repo.createFolder(
          id: 'f-back-work',
          name: 'Work',
          sortOrder: 10,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-back-work',
            title: 'Work Spec Note',
            content: NoteDocumentCodec.fromPlainText('Work content'),
            folderId: work.id,
            isPinned: true,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-back-general',
            title: 'General Reference',
            content: NoteDocumentCodec.fromPlainText('General content'),
            folderId: BuiltInNoteFolderIds.general,
          ),
        );
        await f.controller.loadNotes();
        final shell = DaywellShellController(initialTab: DaywellTabId.notes);

        try {
          await pumpNotesWithShell(
            tester,
            f.controller,
            shellController: shell,
          );

          // Select Work folder from mobile drawer.
          await openNavDrawer(tester);
          await tapVisible(
            tester,
            find.byKey(NotesWorkspaceNavPanel.folderItemKey(work.id)),
          );
          expect(f.controller.state.selectedFolderId, work.id);

          // Switch to Archive, then Trash from mobile drawer.
          await openNavDrawer(tester);
          await tapVisible(
            tester,
            find.byKey(NotesWorkspaceNavPanel.archiveKey),
          );
          expect(f.controller.state.sectionFilter, 'archive');
          expect(f.controller.state.selectedFolderId, isNull);

          await openNavDrawer(tester);
          await tapVisible(tester, find.byKey(NotesWorkspaceNavPanel.trashKey));
          expect(f.controller.state.sectionFilter, 'trash');
          expect(f.controller.state.selectedFolderId, isNull);

          // Open drawer then press back -> closes drawer first.
          await openNavDrawer(tester);
          expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
          await tester.binding.handlePopRoute();
          await settleNotesUi(tester);
          expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
          expect(f.controller.state.sectionFilter, 'trash');

          // Back unwinds Trash -> Archive (no stale folder).
          await tester.binding.handlePopRoute();
          await settleNotesUi(tester);
          expect(f.controller.state.sectionFilter, 'archive');
          expect(f.controller.state.selectedFolderId, isNull);
          expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);

          // Back unwinds Archive -> All Notes (no stale Work folder restored).
          await tester.binding.handlePopRoute();
          await settleNotesUi(tester);
          expect(f.controller.state.sectionFilter, 'active');
          expect(f.controller.state.selectedFolderId, isNull);
          expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);
          expect(find.text('Work Spec Note'), findsOneWidget);
          expect(find.text('General Reference'), findsOneWidget);

          // Select Work again, switch to Pinned chip, press back -> lands on All Notes without stale Work folder.
          await openNavDrawer(tester);
          await tapVisible(
            tester,
            find.byKey(NotesWorkspaceNavPanel.folderItemKey(work.id)),
          );
          expect(f.controller.state.selectedFolderId, work.id);

          await tester.tap(find.widgetWithText(ChoiceChip, 'Pinned Notes'));
          await settleNotesUi(tester);
          expect(f.controller.state.sectionFilter, 'pinned');
          expect(f.controller.state.selectedFolderId, isNull);

          await tester.binding.handlePopRoute();
          await settleNotesUi(tester);
          expect(f.controller.state.sectionFilter, 'active');
          expect(f.controller.state.selectedFolderId, isNull);
          expect(find.text('General Reference'), findsOneWidget);
        } finally {
          await unmountNotesTree(tester);
          shell.dispose();
        }
      }),
    );
  });
}
