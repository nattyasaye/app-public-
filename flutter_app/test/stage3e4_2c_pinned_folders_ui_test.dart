import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/notes_folder_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.4.2C — Pinned Folders Sidebar UI & Actions', () {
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

    testWidgets(
      '1. Pinned section is hidden when no folders are pinned',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        await f.repo.createFolder(
          id: 'f-empty-check',
          name: 'Projects',
          sortOrder: 10,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        expect(
          find.byKey(NotesWorkspaceNavPanel.pinnedFoldersSectionKey),
          findsNothing,
        );
        expect(find.text('PINNED FOLDERS'), findsNothing);
        expect(find.text('QUICK ACCESS'), findsOneWidget);
        expect(find.text('FOLDERS'), findsOneWidget);
      }),
    );

    testWidgets(
      '2-3. Pinning a folder shows PINNED FOLDERS strictly between QUICK ACCESS and FOLDERS',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final work = await f.repo.createFolder(
          id: 'f-order-work',
          name: 'Work',
          sortOrder: 10,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        final pinRes = await f.controller.pinFolder(work.id);
        expect(pinRes.ok, isTrue);
        await settleNotesUi(tester);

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
        final double pinnedY =
            tester.getTopLeft(find.text('PINNED FOLDERS')).dy;
        final double foldersY = tester.getTopLeft(find.text('FOLDERS')).dy;

        expect(quickAccessY, lessThan(pinnedY));
        expect(pinnedY, lessThan(foldersY));
      }),
    );

    testWidgets(
      '4. Mobile drawer folder action menu pins a folder via bottom sheet',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(390, 844));
        final focus = await f.repo.createFolder(
          id: 'f-mob-pin',
          name: 'Focus',
          sortOrder: 10,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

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

        expect(f.controller.state.isFolderPinned(focus.id), isTrue);
        expect(
          find.byKey(NotesWorkspaceNavPanel.pinnedFoldersSectionKey),
          findsOneWidget,
        );
        expect(
          find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(focus.id)),
          findsOneWidget,
        );
      }),
    );

    testWidgets(
      '5. Wide sidebar folder action menu pins a folder via popup menu',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final roadmap = await f.repo.createFolder(
          id: 'f-wide-pin',
          name: 'Roadmap',
          sortOrder: 10,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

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
        await settleNotesUi(tester);

        expect(f.controller.state.isFolderPinned(roadmap.id), isTrue);
        expect(
          find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(roadmap.id)),
          findsOneWidget,
        );
      }),
    );

    testWidgets(
      '6-8. Unpinning works from both pinned shortcut and canonical folder menus, while canonical folder keeps tree presence and pin indicator',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final folder = await f.repo.createFolder(
          id: 'f-unpin-both',
          name: 'Quarterly',
          sortOrder: 10,
        );
        await f.controller.loadNotes();
        await f.controller.pinFolder(folder.id);
        await f.pumpNotesView(tester);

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
          find.byKey(
            NotesWorkspaceNavPanel.folderPinnedIndicatorKey(folder.id),
          ),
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
        await settleNotesUi(tester);

        expect(f.controller.state.isFolderPinned(folder.id), isFalse);
        expect(
          find.byKey(NotesWorkspaceNavPanel.pinnedFoldersSectionKey),
          findsNothing,
        );
        expect(
          find.byKey(
            NotesWorkspaceNavPanel.folderPinnedIndicatorKey(folder.id),
          ),
          findsNothing,
        );
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(folder.id)),
          findsOneWidget,
        );

        // Re-pin and unpin from the canonical FOLDERS popup menu.
        await f.controller.pinFolder(folder.id);
        await settleNotesUi(tester);
        expect(
          find.byKey(
            NotesWorkspaceNavPanel.folderPinnedIndicatorKey(folder.id),
          ),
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
        await settleNotesUi(tester);

        expect(f.controller.state.isFolderPinned(folder.id), isFalse);
        expect(
          find.byKey(NotesWorkspaceNavPanel.pinnedFoldersSectionKey),
          findsNothing,
        );
        expect(
          find.byKey(
            NotesWorkspaceNavPanel.folderPinnedIndicatorKey(folder.id),
          ),
          findsNothing,
        );
      }),
    );

    testWidgets(
      '9-11. Pinned nested folder stays visible while parent is collapsed, and selecting it expands ancestors and updates breadcrumbs',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final work = await f.repo.createFolder(
          id: 'f-col-work',
          name: 'Work',
          sortOrder: 10,
        );
        final projects = await f.repo.createFolder(
          id: 'f-col-proj',
          name: 'Projects',
          parentId: work.id,
          sortOrder: 0,
        );
        final backend = await f.repo.createFolder(
          id: 'f-col-back',
          name: 'Backend',
          parentId: projects.id,
          sortOrder: 0,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-col-backend',
            title: 'API Spec',
            content: NoteDocumentCodec.fromPlainText('Service spec'),
            folderId: backend.id,
          ),
        );

        await f.controller.loadNotes();
        await f.controller.pinFolder(backend.id);
        await f.pumpNotesView(tester);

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

        expect(f.controller.state.selectedFolderId, backend.id);
        expect(f.controller.state.isFolderExpanded(work.id), isTrue);
        expect(f.controller.state.isFolderExpanded(projects.id), isTrue);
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
      }),
    );

    testWidgets(
      '12-13. Nested pinned folders show derived parent-path subtitles and distinguish duplicate leaf names',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final work = await f.repo.createFolder(
          id: 'f-dup-work',
          name: 'Work',
          sortOrder: 10,
        );
        final workProjects = await f.repo.createFolder(
          id: 'f-dup-work-proj',
          name: 'Projects',
          parentId: work.id,
          sortOrder: 0,
        );
        final workBackend = await f.repo.createFolder(
          id: 'f-dup-work-back',
          name: 'Backend',
          parentId: workProjects.id,
          sortOrder: 0,
        );

        final personal = await f.repo.createFolder(
          id: 'f-dup-personal',
          name: 'Personal',
          sortOrder: 20,
        );
        final personalArchive = await f.repo.createFolder(
          id: 'f-dup-pers-arch',
          name: 'Archive',
          parentId: personal.id,
          sortOrder: 0,
        );
        final personalBackend = await f.repo.createFolder(
          id: 'f-dup-pers-back',
          name: 'Backend',
          parentId: personalArchive.id,
          sortOrder: 0,
        );

        await f.controller.loadNotes();
        await f.controller.pinFolder(workBackend.id);
        await f.controller.pinFolder(personalBackend.id);
        await f.pumpNotesView(tester);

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
          find.descendant(
            of: personalPinnedRow,
            matching: find.text('Backend'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: personalPinnedRow,
            matching: find.text('Personal / Archive'),
          ),
          findsOneWidget,
        );
      }),
    );

    testWidgets(
      '14-16. Rename updates pinned label, move updates parent-path subtitle, and delete removes stale shortcut',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final hubA = await f.repo.createFolder(
          id: 'f-life-huba',
          name: 'Studio',
          sortOrder: 10,
        );
        final hubB = await f.repo.createFolder(
          id: 'f-life-hubb',
          name: 'Archive Hub',
          sortOrder: 20,
        );
        final target = await f.repo.createFolder(
          id: 'f-life-target',
          name: 'Alpha',
          parentId: hubA.id,
          sortOrder: 0,
        );

        await f.controller.loadNotes();
        await f.controller.pinFolder(target.id);
        f.controller.selectFolderDestination(target.id);
        await f.pumpNotesView(tester);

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
        await settleNotesUi(tester);
        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
          'Alpha Updated',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
        );
        await settleNotesUi(tester);

        expect(
          find.descendant(
            of: pinnedFinder,
            matching: find.text('Alpha Updated'),
          ),
          findsOneWidget,
        );

        // Move to Archive Hub via canonical folder actions menu.
        await tapVisible(
          tester,
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(target.id)),
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey),
        );
        await settleNotesUi(tester);
        final dialogListScrollable = find.descendant(
          of: find.descendant(
            of: find.byKey(NotesWorkspaceNavPanel.folderMoveDialogKey),
            matching: find.byType(ListView),
          ),
          matching: find.byType(Scrollable),
        );
        final hubBOpt = find.byKey(
          NotesWorkspaceNavPanel.folderMoveOptionKey(hubB.id),
        );
        await tester.scrollUntilVisible(
          hubBOpt,
          80.0,
          scrollable: dialogListScrollable,
        );
        await settleNotesUi(tester);
        await tester.ensureVisible(hubBOpt);
        await settleNotesUi(tester);
        await tester.tap(hubBOpt);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
        );
        await settleNotesUi(tester);

        expect(
          find.descendant(of: pinnedFinder, matching: find.text('Archive Hub')),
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
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDeleteConfirmKey),
        );
        await settleNotesUi(tester);

        expect(pinnedFinder, findsNothing);
        expect(
          find.byKey(NotesWorkspaceNavPanel.pinnedFoldersSectionKey),
          findsNothing,
        );
        expect(f.controller.state.pinnedFolderIds, isEmpty);
      }),
    );

    testWidgets(
      '17. Pinning a sixth folder surfaces the 5-folder limit SnackBar without modifying existing pins',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final folders = <NoteFolderEntity>[];
        for (int i = 1; i <= 6; i++) {
          folders.add(
            await f.repo.createFolder(
              id: 'f-cap-$i',
              name: 'Folder $i',
              sortOrder: 10 + i,
            ),
          );
        }

        await f.controller.loadNotes();
        for (int i = 0; i < 5; i++) {
          final res = await f.controller.pinFolder(folders[i].id);
          expect(res.ok, isTrue);
        }
        await f.pumpNotesView(tester);

        expect(f.controller.state.pinnedFolderIds.length, 5);

        await tapVisible(
          tester,
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(folders[5].id)),
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionPinKey(folders[5].id)),
        );
        await settleNotesUi(tester);

        expect(
          find.text('You can pin up to 5 folders. Unpin one to add another.'),
          findsOneWidget,
        );
        expect(
          f.controller.state.pinnedFolderIds,
          folders.take(5).map((f) => f.id).toList(),
        );
        expect(
          find.byKey(
            NotesWorkspaceNavPanel.pinnedFolderItemKey(folders[5].id),
          ),
          findsNothing,
        );
      }),
    );

    testWidgets(
      '18. Built-in system folders can be pinned and unpinned without exposing rename, move, or delete',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        const String builtInId = BuiltInNoteFolderIds.general;
        await tapVisible(
          tester,
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(builtInId)),
        );
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderActionPinKey(builtInId)),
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

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionPinKey(builtInId)),
        );
        await settleNotesUi(tester);

        expect(f.controller.state.isFolderPinned(builtInId), isTrue);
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
            NotesWorkspaceNavPanel.pinnedFolderActionUnpinKey(builtInId),
          ),
        );
        await settleNotesUi(tester);

        expect(f.controller.state.isFolderPinned(builtInId), isFalse);
        expect(
          find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(builtInId)),
          findsNothing,
        );
      }),
    );

    testWidgets(
      '19. Selecting a pinned folder from mobile drawer navigates and closes the drawer',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(390, 844));
        final sprint = await f.repo.createFolder(
          id: 'f-mob-nav',
          name: 'Sprint Review',
          sortOrder: 10,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-mob-nav',
            title: 'Sprint Checklist',
            content: NoteDocumentCodec.fromPlainText('Review items'),
            folderId: sprint.id,
          ),
        );
        await f.controller.loadNotes();
        await f.controller.pinFolder(sprint.id);
        await f.pumpNotesView(tester);

        await openNavDrawer(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);

        await tapVisible(
          tester,
          find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(sprint.id)),
        );

        expect(f.controller.state.selectedFolderId, sprint.id);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);
        expect(find.text('Sprint Checklist'), findsWidgets);
      }),
    );

    testWidgets(
      '20. Wide navigation from pinned folder flushes pending editor saves and avoids no-op reset on active folder re-tap',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final activeFolder = await f.repo.createFolder(
          id: 'f-edit-active',
          name: 'Drafts',
          sortOrder: 10,
        );
        final pinnedTarget = await f.repo.createFolder(
          id: 'f-edit-pinned',
          name: 'Reference Target',
          sortOrder: 20,
        );
        final note = await f.repo.createNote(
          NoteEntity(
            id: 'n-edit-flush',
            title: 'Initial Draft',
            content: NoteDocumentCodec.fromPlainText('Some draft body'),
            folderId: activeFolder.id,
          ),
        );

        await f.controller.loadNotes();
        await f.controller.pinFolder(activeFolder.id);
        await f.controller.pinFolder(pinnedTarget.id);
        f.controller.selectFolderDestination(activeFolder.id);
        await f.pumpNotesView(tester);

        // Select note and enter unsaved title change before debounce finishes.
        await tester.tap(find.text('Initial Draft').last);
        await settleNotesUi(tester);
        await tester.enterText(
          editorTitleFieldFinder(),
          'Edited Before Pinned Switch',
        );
        await tester.pump(const Duration(milliseconds: 50));

        // Re-tapping already-active pinned shortcut preserves unsaved editor state.
        await tester.tap(
          find.byKey(
            NotesWorkspaceNavPanel.pinnedFolderItemKey(activeFolder.id),
          ),
        );
        await tester.pump();
        expect(
          tester.widget<TextField>(editorTitleFieldFinder()).controller?.text,
          'Edited Before Pinned Switch',
        );

        // Switching via another pinned shortcut flushes pending save to SQLite.
        await tester.tap(
          find.byKey(
            NotesWorkspaceNavPanel.pinnedFolderItemKey(pinnedTarget.id),
          ),
        );
        await settleNotesUi(tester);

        expect(f.controller.state.selectedFolderId, pinnedTarget.id);
        final persisted = await f.repo.getNoteById(note.id);
        expect(persisted?.title, 'Edited Before Pinned Switch');
      }),
    );

    testWidgets(
      '21-22. Duplicate-key freedom, >=48dp touch targets, semantics, and narrow/wide responsive sizing produce no overflow',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        final parent = await f.repo.createFolder(
          id: 'f-resp-parent',
          name: 'Operations and Strategy Long Name',
          sortOrder: 10,
        );
        final nested = await f.repo.createFolder(
          id: 'f-resp-child',
          name:
              'Extremely Long Nested Pinned Folder Name For Ellipsis Verification',
          parentId: parent.id,
          sortOrder: 0,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-resp-1',
            title: 'Ops Plan',
            content: NoteDocumentCodec.fromPlainText('Body'),
            folderId: nested.id,
          ),
        );

        await f.controller.loadNotes();
        await f.controller.pinFolder(nested.id);
        f.controller.selectFolderDestination(nested.id);

        // Wide verification: both pinned shortcut and expanded canonical row visible at once.
        await setNotesViewport(tester, const Size(1024, 768));
        await f.pumpNotesView(tester);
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

        final canonicalSemantics = tester
            .getSemantics(
              find.byKey(NotesWorkspaceNavPanel.folderItemKey(nested.id)),
            )
            .getSemanticsData();
        expect(canonicalSemantics.hint, contains('pinned'));
        expect(canonicalSemantics.hasFlag(SemanticsFlag.isSelected), isTrue);

        final pinnedSemantics = tester
            .getSemantics(
              find.byKey(
                NotesWorkspaceNavPanel.pinnedFolderItemKey(nested.id),
              ),
            )
            .getSemanticsData();
        expect(pinnedSemantics.hasFlag(SemanticsFlag.isSelected), isTrue);

        // Narrow drawer verification (320x640 and 390x844).
        for (final size in const <Size>[Size(320, 640), Size(390, 844)]) {
          await unmountNotesTree(tester);
          await setNotesViewport(tester, size);
          await f.pumpNotesView(tester);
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
          await settleNotesUi(tester);
        }
      }),
    );

    testWidgets(
      '23. Existing Favorites and Recently Opened Quick Access navigation remain unchanged',
      (tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final folder = await f.repo.createFolder(
          id: 'f-qa-unchanged',
          name: 'Journal',
          sortOrder: 10,
        );
        final fav = await f.repo.createNote(
          NoteEntity(
            id: 'n-qa-unchanged-fav',
            title: 'Pinned Note Entry',
            content: NoteDocumentCodec.fromPlainText('Important takeaways'),
            folderId: folder.id,
            isFavorite: true,
          ),
        );
        await f.controller.loadNotes();
        await f.controller.pinFolder(folder.id);
        await f.pumpNotesView(tester);

        await tapVisible(
          tester,
          find.byKey(NotesWorkspaceNavPanel.pinnedFolderItemKey(folder.id)),
        );
        await tester.tap(find.text('Pinned Note Entry').last);
        await settleNotesUi(tester);
        await f.controller.recordNoteOpened(fav.id);
        await settleNotesUi(tester);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
        await settleNotesUi(tester);
        expect(f.controller.state.selectedFolderId, isNull);
        expect(f.controller.state.sectionFilter, 'favorites');
        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);
        expect(find.text('Pinned Note Entry'), findsWidgets);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.recentKey));
        await settleNotesUi(tester);
        expect(f.controller.state.selectedFolderId, isNull);
        expect(f.controller.state.sectionFilter, 'recent');
        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);
        expect(find.text('Pinned Note Entry'), findsWidgets);
      }),
    );
  });
}
