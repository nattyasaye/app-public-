import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/notes_folder_test_harness.dart';
import 'support/sqlite_test_helper.dart';

Finder _editorTitleFieldFinder() {
  return find.byWidgetPredicate(
    (Widget w) => w is TextField && w.decoration?.hintText == 'Note title...',
  );
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.4.1 — Folder Navigation Polish', () {
    testWidgets(
      '13. Mobile drawer navigation, folder breadcrumbs, and drawer reopen stay consistent',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(390, 844));
        final work = await f.repo.createFolder(
          id: 'f-mob-work',
          name: 'Client Work',
          sortOrder: 10,
        );
        final sub = await f.repo.createFolder(
          id: 'f-mob-sub',
          name: 'Deliverables',
          parentId: work.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(find.byTooltip('Open workspace navigation'));
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey(work.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(sub.id)),
        );
        await settleNotesUi(tester);

        // Drawer closes after selecting destination; breadcrumbs show full path.
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);
        expect(
          find.byKey(NotesView.folderBreadcrumbItemKey(work.id)),
          findsOneWidget,
        );
        expect(
          find.byKey(NotesView.folderBreadcrumbItemKey(sub.id)),
          findsOneWidget,
        );

        // Reopen drawer and verify active highlight & expansion stayed intact.
        await tester.tap(find.byTooltip('Open workspace navigation'));
        await settleNotesUi(tester);
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(sub.id)),
          findsOneWidget,
        );
        final subSemantics = tester
            .getSemantics(
              find.byKey(NotesWorkspaceNavPanel.folderItemKey(sub.id)),
            )
            .getSemanticsData();
        expect(subSemantics.hasFlag(SemanticsFlag.isSelected), isTrue);
      }),
    );

    testWidgets(
      '14. Wide-screen sidebar navigation, collapse/expand, and breadcrumbs remain consistent',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final p = await f.repo.createFolder(
          id: 'f-wide-p',
          name: 'Operations',
          sortOrder: 10,
        );
        final c = await f.repo.createFolder(
          id: 'f-wide-c',
          name: 'Checklists',
          parentId: p.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey(p.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(c.id)),
        );
        await settleNotesUi(tester);

        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);
        expect(
          find.byKey(NotesView.folderBreadcrumbItemKey(c.id)),
          findsOneWidget,
        );

        // Collapse sidebar and confirm breadcrumbs & destination stay visible.
        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);
        expect(find.text('No notes in Checklists'), findsOneWidget);

        // Expand sidebar again and confirm active state remains selected.
        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
        expect(f.controller.state.selectedFolderId, c.id);
      }),
    );

    testWidgets(
      '15. Folder rename updates visible navigation labels, empty state, and breadcrumbs',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final parent = await f.repo.createFolder(
          id: 'f-ren-parent',
          name: 'Quarter One',
          sortOrder: 10,
        );
        final child = await f.repo.createFolder(
          id: 'f-ren-child',
          name: 'Draft Plan',
          parentId: parent.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(child.id);
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(child.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
        );
        await settleNotesUi(tester);

        await tester.enterText(
          find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
          'Final Roadmap',
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
        );
        await settleNotesUi(tester);

        expect(find.text('No notes in Final Roadmap'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(NotesView.folderBreadcrumbItemKey(child.id)),
            matching: find.text('Final Roadmap'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(NotesWorkspaceNavPanel.folderItemKey(child.id)),
            matching: find.text('Final Roadmap'),
          ),
          findsOneWidget,
        );
      }),
    );

    testWidgets(
      '16. Folder move updates breadcrumbs and hierarchy without breaking selection',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final destParent = await f.repo.createFolder(
          id: 'f-mv-dest',
          name: 'Archive Hub',
          sortOrder: 10,
        );
        final moving = await f.repo.createFolder(
          id: 'f-mv-target',
          name: 'Sprint Notes',
          sortOrder: 11,
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(moving.id);
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(moving.id)),
        );
        await settleNotesUi(tester);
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
        final destOpt = find.byKey(
          NotesWorkspaceNavPanel.folderMoveOptionKey(destParent.id),
        );
        await tester.scrollUntilVisible(
          destOpt,
          80.0,
          scrollable: dialogListScrollable,
        );
        await settleNotesUi(tester);
        await tester.ensureVisible(destOpt);
        await settleNotesUi(tester);
        await tester.tap(destOpt);
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
        );
        await settleNotesUi(tester);

        expect(f.controller.state.selectedFolderId, moving.id);
        expect(
          find.byKey(NotesView.folderBreadcrumbItemKey(destParent.id)),
          findsOneWidget,
        );
        expect(
          find.byKey(NotesView.folderBreadcrumbItemKey(moving.id)),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'In Archive Hub. This folder currently contains no notes.',
          ),
          findsOneWidget,
        );
      }),
    );

    testWidgets(
      '17. Folder deletion updates selected folder and breadcrumbs cleanly without broken state',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final parent = await f.repo.createFolder(
          id: 'f-del-parent',
          name: 'Program',
          sortOrder: 10,
        );
        final child = await f.repo.createFolder(
          id: 'f-del-child',
          name: 'Old Track',
          parentId: parent.id,
          sortOrder: 0,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-del-move',
            title: 'Preserved Note',
            content: NoteDocumentCodec.fromPlainText('Keep safe'),
            folderId: child.id,
          ),
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(child.id);
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionsKey(child.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderDeleteConfirmKey),
        );
        await settleNotesUi(tester);

        expect(f.controller.state.selectedFolderId, parent.id);
        expect(
          find.byKey(NotesView.folderBreadcrumbItemKey(child.id)),
          findsNothing,
        );
        expect(
          find.byKey(NotesView.folderBreadcrumbItemKey(parent.id)),
          findsOneWidget,
        );
        expect(find.text('Preserved Note'), findsWidgets);
      }),
    );

    testWidgets(
      '18. Open wide editor and unsaved content stay protected across folder/breadcrumb navigation',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        final root = await f.repo.createFolder(
          id: 'f-unsaved-root',
          name: 'Workspace',
          sortOrder: 10,
        );
        final sub = await f.repo.createFolder(
          id: 'f-unsaved-sub',
          name: 'Drafts',
          parentId: root.id,
          sortOrder: 0,
        );
        final note = await f.repo.createNote(
          NoteEntity(
            id: 'n-unsaved-keep',
            title: 'Original Heading',
            content: NoteDocumentCodec.fromPlainText('Body content'),
            folderId: sub.id,
          ),
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(sub.id);
        await f.pumpNotesView(tester);

        // Select note in wide detail pane and type unsaved change before debounce fires.
        await tester.tap(find.text('Original Heading').last);
        await settleNotesUi(tester);
        await tester.enterText(
          _editorTitleFieldFinder(),
          'Updated Heading Before Switch',
        );
        await tester.pump(const Duration(milliseconds: 50));

        // Clicking already-active folder crumb does not wipe or disturb the pending editor.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(sub.id)),
        );
        await tester.pump();
        expect(
          tester.widget<TextField>(_editorTitleFieldFinder()).controller?.text,
          'Updated Heading Before Switch',
        );

        // Switching to ancestor breadcrumb flushes pending edits cleanly before changing destination.
        await tester.tap(
          find.byKey(NotesView.folderBreadcrumbItemKey(root.id)),
        );
        await settleNotesUi(tester);

        expect(f.controller.state.selectedFolderId, root.id);
        final persisted = await f.repo.getNoteById(note.id);
        expect(persisted?.title, 'Updated Heading Before Switch');
      }),
    );

    testWidgets(
      '20. Responsive breakpoints (320dp-1024dp), >=48dp touch targets, semantics, and keyboard activation work without overflow',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        final parent = await f.repo.createFolder(
          id: 'f-a11y-p',
          name: 'Projects',
          sortOrder: 10,
        );
        final child = await f.repo.createFolder(
          id: 'f-a11y-c',
          name: 'Daywell App',
          parentId: parent.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();

        // Test responsive mobile & wide sizes cleanly without layout exceptions.
        for (final size in const <Size>[
          Size(320, 640),
          Size(360, 780),
          Size(430, 932),
          Size(768, 1024),
          Size(1024, 768),
        ]) {
          await setNotesViewport(tester, size);
          f.controller.selectFolderDestination(parent.id);
          await f.pumpNotesView(tester);
          expect(tester.takeException(), isNull);
          expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);
          final rootFinder = find.byKey(NotesView.folderBreadcrumbRootKey);
          expect(
            tester.getSize(rootFinder).height,
            greaterThanOrEqualTo(48.0),
          );
          final childTileFinder = find.byKey(
            NotesView.folderEmptyChildFolderKey(child.id),
          );
          expect(
            tester.getSize(childTileFinder).height,
            greaterThanOrEqualTo(48.0),
          );
        }

        // Inspect breadcrumb + hierarchy semantics and keyboard Enter navigation on wide screen.
        await setNotesViewport(tester, const Size(1024, 768));
        f.controller.selectFolderDestination(child.id);
        await f.pumpNotesView(tester);

        final barSemantics = tester
            .getSemantics(find.byKey(NotesView.folderBreadcrumbsBarKey))
            .getSemanticsData();
        expect(
          barSemantics.label,
          'Folder path: All Notes / Projects / Daywell App',
        );

        final childNavSemantics = tester
            .getSemantics(
              find.byKey(NotesWorkspaceNavPanel.folderItemKey(child.id)),
            )
            .getSemanticsData();
        expect(childNavSemantics.hint, 'Level 2 folder');
        expect(childNavSemantics.hasFlag(SemanticsFlag.isSelected), isTrue);

        final parentNavSemantics = tester
            .getSemantics(
              find.byKey(NotesWorkspaceNavPanel.folderItemKey(parent.id)),
            )
            .getSemanticsData();
        expect(parentNavSemantics.hint, 'Level 1 folder, expanded');

        // Keyboard focus + Enter on ancestor breadcrumb navigates to parent folder.
        final crumbChildFinder = find.descendant(
          of: find.byKey(NotesView.folderBreadcrumbItemKey(parent.id)),
          matching: find.byType(ConstrainedBox),
        );
        Focus.of(tester.element(crumbChildFinder.first)).requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await settleNotesUi(tester);

        expect(f.controller.state.selectedFolderId, parent.id);
      }),
    );
  });
}
