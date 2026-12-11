import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/shell/daywell_app_shell.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/notes_folder_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.4.3C-3 — Folder Navigation & Responsive Layout Balance', () {
    Future<void> pumpInShell(
      WidgetTester tester,
      NotesController controller, {
      required DaywellShellController shellController,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.light,
          home: DaywellAdaptiveScaffold(
            shellController: shellController,
            tabBuilder: (DaywellTabId tab) {
              if (tab == DaywellTabId.notes) {
                return NotesView(controller: controller);
              }
              return const SizedBox.shrink();
            },
            secondaryRouteBuilder: (_) => const SizedBox.shrink(),
          ),
        ),
      );
      await settleNotesUi(tester);
    }

    Finder wideMasterSizedBox() {
      final searchBar = find.byType(DaywellSearchFilterBar);
      return find
          .ancestor(
            of: searchBar,
            matching: find.byWidgetPredicate(
              (Widget w) =>
                  w is SizedBox && w.width != null && w.width! >= 200.0,
            ),
          )
          .first;
    }

    Rect wideMasterRect(WidgetTester tester) {
      return tester.getRect(wideMasterSizedBox());
    }

    Rect wideDetailRect(WidgetTester tester) {
      final masterSizedBox = wideMasterSizedBox();
      final notesContentRow = find
          .ancestor(
            of: masterSizedBox,
            matching: find.byType(Row),
          )
          .first;
      final detailContent =
          find.byType(DaywellAppFlowyNoteEditor).evaluate().isNotEmpty
              ? find.byType(DaywellAppFlowyNoteEditor)
              : find.byType(DaywellEmptyState);
      final rowDescendants = find.descendant(
        of: notesContentRow,
        matching: find.byType(Expanded),
      );
      final detailAncestors = find.ancestor(
        of: detailContent.first,
        matching: rowDescendants,
      );
      return tester.getRect(detailAncestors.last);
    }

    testWidgets(
      '1, 2, 3 & 4. Leaf folders use reduced 24dp spacer, parents retain >=48dp toggle & distinct selection semantics, and deep nested long folder names stay readable with pin, count & >=48dp actions',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));

        // Depth 0 parent vs Depth 0 leaf sibling
        final rootParent = await f.repo.createFolder(
          id: 'f-parent-root',
          name: 'Product Architecture Program',
          sortOrder: 0,
        );
        final rootLeaf = await f.repo.createFolder(
          id: 'f-leaf-root',
          name: 'Quarterly Strategy & Planning Handbook',
          sortOrder: 1,
        );
        // Depth 1 -> 2 -> 3 -> 4 deep nested long folder (pinned + note count)
        final d1 = await f.repo.createFolder(
          id: 'f-d1',
          name: 'Engineering Systems',
          parentId: rootParent.id,
          sortOrder: 0,
        );
        final d2 = await f.repo.createFolder(
          id: 'f-d2',
          name: 'Platform Core',
          parentId: d1.id,
          sortOrder: 0,
        );
        final d3 = await f.repo.createFolder(
          id: 'f-d3',
          name: 'Storage & Persistence Layer Spec',
          parentId: d2.id,
          sortOrder: 0,
        );
        final d4 = await f.repo.createFolder(
          id: 'f-d4',
          name: 'Deterministic Offline Migration & Sync Verification Notes',
          parentId: d3.id,
          sortOrder: 0,
        );

        await f.repo.createNote(
          NoteEntity(
            id: 'n-leaf-1',
            title: 'Strategy Overview',
            content: NoteDocumentCodec.fromPlainText('Overview'),
            folderId: rootLeaf.id,
            createdAt: f.fakeNow,
            updatedAt: f.fakeNow,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-d4-1',
            title: 'Migration Invariant Notes',
            content: NoteDocumentCodec.fromPlainText('Invariants'),
            folderId: d4.id,
            createdAt: f.fakeNow,
            updatedAt: f.fakeNow,
          ),
        );

        await f.controller.loadNotes();
        await f.controller.pinFolder(d3.id);
        await f.controller.pinFolder(d4.id);

        // Expand nested chain rootParent -> d1 -> d2 -> d3.
        for (final id in <String>[rootParent.id, d1.id, d2.id, d3.id]) {
          f.controller.toggleFolderExpanded(id);
        }

        await f.pumpNotesView(tester);

        // 1. Leaf spacer uses reduced 24dp width instead of 48dp.
        final leafSpacerFinder = find.byKey(
          NotesWorkspaceNavPanel.folderLeafSpacerKey(rootLeaf.id),
        );
        final parentToggleFinder = find.byKey(
          NotesWorkspaceNavPanel.folderToggleKey(rootParent.id),
        );
        expect(leafSpacerFinder, findsOneWidget);
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey(rootLeaf.id)),
          findsNothing,
        );
        final leafSpacerSize = tester.getSize(leafSpacerFinder);
        expect(leafSpacerSize.width, SharedDesignTokens.spacingLg); // 24.0dp
        expect(leafSpacerSize.width, lessThan(48.0));

        // 2. Parent toggle retains >= 48x48dp touch target & separate selection target.
        final parentToggleSize = tester.getSize(parentToggleFinder);
        expect(parentToggleSize.width, greaterThanOrEqualTo(48.0));
        expect(parentToggleSize.height, greaterThanOrEqualTo(48.0));

        final parentItemFinder = find.byKey(
          NotesWorkspaceNavPanel.folderItemKey(rootParent.id),
        );
        final leafItemFinder = find.byKey(
          NotesWorkspaceNavPanel.folderItemKey(rootLeaf.id),
        );
        expect(
          tester.getSemantics(parentToggleFinder).getSemanticsData().label,
          'Collapse ${rootParent.name}',
        );
        expect(
          tester.getSemantics(parentItemFinder).getSemanticsData().label,
          rootParent.name,
        );

        // Leaf folder gets noticeably wider label container than depth-0 parent.
        final parentLabelRect = tester.getRect(
          find.descendant(
            of: parentItemFinder,
            matching: find.text(rootParent.name),
          ),
        );
        final leafLabelRect = tester.getRect(
          find.descendant(
            of: leafItemFinder,
            matching: find.text(rootLeaf.name),
          ),
        );
        expect(leafLabelRect.width, greaterThan(parentLabelRect.width));

        // 4. Both parent and leaf rows maintain >=48dp vertical touch height and shared left alignment.
        expect(
          tester.getSize(parentItemFinder).height,
          greaterThanOrEqualTo(48.0),
        );
        expect(
          tester.getSize(leafItemFinder).height,
          greaterThanOrEqualTo(48.0),
        );
        expect(
          tester.getRect(leafSpacerFinder).left,
          closeTo(tester.getRect(parentToggleFinder).left, 0.5),
        );

        // Tapping parent toggle collapses children without changing folder selection.
        expect(f.controller.state.selectedFolderId, isNull);
        await tester.tap(parentToggleFinder);
        await settleNotesUi(tester);
        expect(f.controller.state.isFolderExpanded(rootParent.id), isFalse);
        expect(f.controller.state.selectedFolderId, isNull);

        // Re-expand rootParent to inspect depth 3 & 4 rows cleanly.
        await tester.tap(parentToggleFinder);
        await settleNotesUi(tester);
        expect(f.controller.state.isFolderExpanded(rootParent.id), isTrue);

        // 3. Depth 3 and depth 4 long folder names keep pin indicator, count, and >=48dp actions menu visible with zero overflow.
        for (final deepFolder in [d3, d4]) {
          final itemFinder = find.byKey(
            NotesWorkspaceNavPanel.folderItemKey(deepFolder.id),
          );
          await tester.ensureVisible(itemFinder);
          await settleNotesUi(tester);

          expect(itemFinder, findsOneWidget);
          expect(
            tester.getSize(itemFinder).height,
            greaterThanOrEqualTo(48.0),
          );
          expect(
            find.byKey(
              NotesWorkspaceNavPanel.folderPinnedIndicatorKey(deepFolder.id),
            ),
            findsOneWidget,
          );
          final actionsFinder = find.byKey(
            NotesWorkspaceNavPanel.folderActionsKey(deepFolder.id),
          );
          expect(actionsFinder, findsOneWidget);
          final actionsSize = tester.getSize(actionsFinder);
          expect(actionsSize.width, greaterThanOrEqualTo(48.0));
          expect(actionsSize.height, greaterThanOrEqualTo(48.0));
        }
        // Depth 4 leaf note count ('1') remains visible.
        expect(
          find.descendant(
            of: find.byKey(NotesWorkspaceNavPanel.folderItemKey(d4.id)),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        // Selecting depth-4 folder works distinctly.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(d4.id)),
        );
        await settleNotesUi(tester);
        expect(f.controller.state.selectedFolderId, d4.id);
        expect(tester.takeException(), isNull);
      }),
    );

    testWidgets(
      '5 & 6. Tablet widths (700x800, 768x1024, and shell-embedded 840x800) default sidebar collapsed, honor manual expand/collapse, and preserve override across rebuilds',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        final work = await f.repo.createFolder(
          id: 'f-tab-work',
          name: 'Work',
          sortOrder: 0,
        );
        await f.repo.createFolder(
          id: 'f-tab-sub',
          name: 'Roadmap',
          parentId: work.id,
          sortOrder: 0,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-tab-1',
            title: 'Tablet Master List Note',
            content: NoteDocumentCodec.fromPlainText('Comfortable reading'),
            folderId: work.id,
            createdAt: f.fakeNow,
            updatedAt: f.fakeNow,
          ),
        );
        await f.controller.loadNotes();

        for (final size in const <Size>[Size(700, 800), Size(768, 1024)]) {
          await setNotesViewport(tester, size);
          await f.pumpNotesView(tester);

          // 5. Starts collapsed by default on 600-839dp tablet available width.
          expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
          expect(
            tester.getSize(find.byType(DaywellSearchFilterBar)).width,
            greaterThan(size.width * 0.8),
          );

          // 6. Manual expand works via toggle button.
          await tester.tap(
            find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
          );
          await settleNotesUi(tester);
          expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);

          // Rebuilds / folder tree interaction inside expanded sidebar do NOT reset manual override.
          await tester.tap(
            find.byKey(NotesWorkspaceNavPanel.folderToggleKey(work.id)),
          );
          await settleNotesUi(tester);
          expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);

          await tester.tap(
            find.byKey(NotesWorkspaceNavPanel.folderItemKey(work.id)),
          );
          await settleNotesUi(tester);
          expect(f.controller.state.selectedFolderId, work.id);
          expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);

          // Manual collapse also persists across rebuilds.
          await tester.tap(
            find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
          );
          await settleNotesUi(tester);
          expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);

          f.controller.setSortBy('alpha');
          await settleNotesUi(tester);
          expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
          expect(tester.takeException(), isNull);

          await unmountNotesTree(tester);
        }

        // Inside DaywellAdaptiveScaffold at 840x800, NavigationRail consumes ~81dp so NotesView gets <840dp and defaults sidebar collapsed.
        await setNotesViewport(tester, const Size(840, 800));
        final shellController =
            DaywellShellController(initialTab: DaywellTabId.notes);
        try {
          await pumpInShell(
            tester,
            f.controller,
            shellController: shellController,
          );

          expect(find.byType(NavigationRail), findsOneWidget);
          expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
          expect(
            tester.getSize(find.byType(DaywellSearchFilterBar)).width,
            greaterThan(650.0),
          );
          expect(tester.takeException(), isNull);
        } finally {
          await unmountNotesTree(tester);
          shellController.dispose();
        }
      }),
    );

    testWidgets(
      '7 & 8. Narrow-wide (840x800, 900x800, 1024x768) rebalances master vs editor width and 1280x800 preserves comfortable three-pane balance',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        final work = await f.repo.createFolder(
          id: 'f-wide-work',
          name: 'Architecture',
          sortOrder: 0,
        );
        final note = NoteEntity(
          id: 'n-wide-1',
          title: 'Rich Editor Canvas Test',
          content: NoteDocumentCodec.fromPlainText(
            'Paragraph checking wide editor pane width across breakpoints.',
          ),
          folderId: work.id,
          createdAt: f.fakeNow,
          updatedAt: f.fakeNow,
        );
        await f.repo.createNote(note);
        await f.controller.loadNotes();

        final expectedLayouts = <Size, ({double master, double minEditor})>{
          const Size(840, 800): (master: 240.0, minEditor: 349.0),
          const Size(900, 800): (master: 240.0, minEditor: 409.0),
          const Size(1024, 768): (master: 279.0, minEditor: 494.0),
          const Size(1280, 800): (master: 340.0, minEditor: 689.0),
        };

        for (final entry in expectedLayouts.entries) {
          final size = entry.key;
          await setNotesViewport(tester, size);
          await f.pumpNotesView(tester);

          // Select note so live AppFlowy editor pane mounts in wide detail area.
          await tester.tap(
            find.byKey(ValueKey<String>('note-card-${note.id}')),
          );
          await settleNotesUi(tester);
          expect(find.byType(DaywellAppFlowyNoteEditor), findsOneWidget);

          // Sidebar defaults expanded at >= 840dp available width.
          expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
          expect(
            tester.getSize(find.byKey(NotesWorkspaceNavPanel.panelKey)).width,
            NotesWorkspaceNavPanel.sidebarWidth,
          );

          final master = wideMasterRect(tester);
          final editor = wideDetailRect(tester);
          expect(master.width, closeTo(entry.value.master, 0.5));
          expect(master.width, greaterThanOrEqualTo(240.0));
          expect(editor.width, greaterThanOrEqualTo(entry.value.minEditor));
          expect(editor.width, greaterThan(master.width));

          // Collapsing sidebar on 900x800 unlocks even wider editor space.
          if (size == const Size(900, 800)) {
            final expandedEditorWidth = editor.width;
            await tester.tap(
              find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
            );
            await settleNotesUi(tester);
            expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);

            final collapsedMaster = wideMasterRect(tester);
            final collapsedEditor = wideDetailRect(tester);
            expect(collapsedMaster.width, closeTo(306.0, 0.5));
            expect(collapsedEditor.width, greaterThan(expandedEditorWidth));
            expect(collapsedEditor.width, closeTo(593.0, 1.0));
          }

          expect(tester.takeException(), isNull);
          await unmountNotesTree(tester);
        }
      }),
    );

    testWidgets(
      '9 & 10. Phone widths use drawer navigation and resizing across phone, tablet, narrow-wide, and wide preserves navigation state',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        final work = await f.repo.createFolder(
          id: 'f-resize-work',
          name: 'Workspace',
          sortOrder: 0,
        );
        final docs = await f.repo.createFolder(
          id: 'f-resize-docs',
          name: 'Specs',
          parentId: work.id,
          sortOrder: 0,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-resize-1',
            title: 'Resize Continuity Note',
            content: NoteDocumentCodec.fromPlainText('Continuity body'),
            folderId: docs.id,
            createdAt: f.fakeNow,
            updatedAt: f.fakeNow,
          ),
        );
        await f.controller.loadNotes();

        // 10. Compact phones use drawer navigation instead of inline sidebar.
        for (final phoneSize in const <Size>[
          Size(320, 568),
          Size(360, 780),
          Size(430, 932),
        ]) {
          await setNotesViewport(tester, phoneSize);
          await f.pumpNotesView(tester);
          expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);

          await tester.tap(
            find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
          );
          await settleNotesUi(tester);
          expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
          expect(
            find.byKey(NotesWorkspaceNavPanel.closeButtonKey),
            findsOneWidget,
          );

          await tester.tap(
            find.byKey(NotesWorkspaceNavPanel.closeButtonKey),
          );
          await settleNotesUi(tester);
          expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
          expect(tester.takeException(), isNull);
          await unmountNotesTree(tester);
        }

        // 9. Mount once at phone width, navigate to nested folder, then resize across tablet -> narrow-wide -> wide.
        await setNotesViewport(tester, const Size(360, 780));
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey(work.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(docs.id)),
        );
        await settleNotesUi(tester);

        expect(f.controller.state.selectedFolderId, docs.id);
        expect(f.controller.state.isFolderExpanded(work.id), isTrue);

        // Resize same widget tree to tablet (768x1024): sidebar defaults collapsed, state preserved.
        tester.view.physicalSize = const Size(768, 1024);
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
        expect(f.controller.state.selectedFolderId, docs.id);
        expect(f.controller.state.isFolderExpanded(work.id), isTrue);
        expect(find.text('Resize Continuity Note'), findsOneWidget);

        // Resize same widget tree to narrow-wide (900x800): sidebar defaults expanded, expanded folder stays expanded.
        tester.view.physicalSize = const Size(900, 800);
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(docs.id)),
          findsOneWidget,
        );
        expect(f.controller.state.selectedFolderId, docs.id);
        expect(f.controller.state.isFolderExpanded(work.id), isTrue);

        // Resize same widget tree to wide (1280x800): state remains intact.
        tester.view.physicalSize = const Size(1280, 800);
        await settleNotesUi(tester);
        expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
        expect(f.controller.state.selectedFolderId, docs.id);
        expect(f.controller.state.isFolderExpanded(work.id), isTrue);
        expect(tester.takeException(), isNull);
      }),
    );

    testWidgets(
      '11. All 9 responsive viewport sizes render cleanly with zero layout or overflow exceptions',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        final work = await f.repo.createFolder(
          id: 'f-all-work',
          name: 'Workspaces & Research',
          sortOrder: 0,
        );
        final sub = await f.repo.createFolder(
          id: 'f-all-sub',
          name: 'Long Leaf Folder Label Without Truncation Issues',
          parentId: work.id,
          sortOrder: 0,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-all-1',
            title: 'Cross-Viewport Verification Note',
            content: NoteDocumentCodec.fromPlainText(
              'Zero overflow verification',
            ),
            folderId: sub.id,
            tags: const <String>['layout'],
            isPinned: true,
          ),
        );
        await f.controller.loadNotes();
        await f.controller.pinFolder(sub.id);
        f.controller.toggleFolderExpanded(work.id);
        f.controller.selectFolderDestination(sub.id);

        for (final size in const <Size>[
          Size(320, 568),
          Size(360, 780),
          Size(430, 932),
          Size(700, 800),
          Size(768, 1024),
          Size(840, 800),
          Size(900, 800),
          Size(1024, 768),
          Size(1280, 800),
        ]) {
          await setNotesViewport(tester, size);
          await f.pumpNotesView(tester);

          expect(
            tester.takeException(),
            isNull,
            reason: 'Unexpected layout/overflow exception at $size',
          );
          expect(find.byType(DaywellSearchFilterBar), findsOneWidget);
          expect(find.text('Cross-Viewport Verification Note'), findsWidgets);

          await unmountNotesTree(tester);
        }
      }),
    );
  });
}
