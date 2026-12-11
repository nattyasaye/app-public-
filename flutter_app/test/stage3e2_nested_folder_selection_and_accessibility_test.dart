import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/notes_folder_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.2 — Nested Folder Navigation and Expand/Collapse', () {
    testWidgets(
      '8. Tapping a folder name selects it without toggling expansion',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final parent = await f.repo.createFolder(
          id: 'f-p',
          name: 'Engineering',
          sortOrder: 10,
        );
        await f.repo.createFolder(
          id: 'f-c',
          name: 'Architecture',
          parentId: parent.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        // Collapsed parent tapped on label -> selected, remains collapsed.
        final navChild = find.descendant(
          of: find.byKey(NotesWorkspaceNavPanel.panelKey),
          matching: find.text('Architecture'),
        );
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-p')),
        );
        await settleNotesUi(tester);
        expect(f.controller.state.selectedFolderId, 'f-p');
        expect(f.controller.state.isFolderExpanded('f-p'), isFalse);
        expect(navChild, findsNothing);

        // Expand parent via chevron, then tap label -> remains expanded.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p')),
        );
        await settleNotesUi(tester);
        expect(f.controller.state.isFolderExpanded('f-p'), isTrue);
        expect(navChild, findsOneWidget);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-p')),
        );
        await settleNotesUi(tester);
        expect(f.controller.state.selectedFolderId, 'f-p');
        expect(f.controller.state.isFolderExpanded('f-p'), isTrue);
        expect(navChild, findsOneWidget);
      }),
    );

    testWidgets(
      '9. Selecting a nested folder programmatically expands its ancestors',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final d0 = await f.repo.createFolder(
          id: 'f-root',
          name: 'RootBranch',
          sortOrder: 10,
        );
        final d1 = await f.repo.createFolder(
          id: 'f-mid',
          name: 'MidBranch',
          parentId: d0.id,
          sortOrder: 0,
        );
        await f.repo.createFolder(
          id: 'f-deep',
          name: 'DeepLeaf',
          parentId: d1.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        final navPanel = find.byKey(NotesWorkspaceNavPanel.panelKey);
        final midInNav = find.descendant(
          of: navPanel,
          matching: find.text('MidBranch'),
        );
        final deepInNav = find.descendant(
          of: navPanel,
          matching: find.text('DeepLeaf'),
        );

        expect(deepInNav, findsNothing);

        f.controller.selectFolderDestination('f-deep');
        await settleNotesUi(tester);

        expect(f.controller.state.selectedFolderId, 'f-deep');
        expect(
          f.controller.state.expandedFolderIds,
          containsAll(<String>['f-root', 'f-mid']),
        );
        expect(midInNav, findsOneWidget);
        expect(deepInNav, findsOneWidget);

        // Also verify setSelectedFolder expands ancestors from collapsed state.
        f.controller.collapseFolder('f-root');
        f.controller.collapseFolder('f-mid');
        await settleNotesUi(tester);
        expect(deepInNav, findsNothing);

        f.controller.setSelectedFolder('f-deep');
        await settleNotesUi(tester);
        expect(
          f.controller.state.expandedFolderIds,
          containsAll(<String>['f-root', 'f-mid']),
        );
        expect(deepInNav, findsOneWidget);
      }),
    );

    testWidgets(
      '10. Active folder highlighting and accessibility semantics update',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final semanticsHandle = tester.ensureSemantics();
        try {
          final parent = await f.repo.createFolder(
            id: 'f-p',
            name: 'Design',
            sortOrder: 10,
          );
          final child = await f.repo.createFolder(
            id: 'f-c',
            name: 'Tokens',
            parentId: parent.id,
            sortOrder: 0,
          );
          await f.repo.createNote(
            NoteEntity(
              id: 'n-tok',
              title: 'Token Note',
              content: 'Body',
              folderId: child.id,
            ),
          );
          await f.controller.loadNotes();
          await f.pumpNotesView(tester);

          final toggleBefore = tester
              .getSemantics(
                find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p')),
              )
              .getSemanticsData();
          expect(toggleBefore.hasFlag(SemanticsFlag.isButton), isTrue);
          expect(toggleBefore.hasFlag(SemanticsFlag.hasToggledState), isTrue);
          expect(toggleBefore.hasFlag(SemanticsFlag.isToggled), isFalse);
          expect(toggleBefore.hasAction(SemanticsAction.tap), isTrue);
          expect(toggleBefore.label, 'Expand Design');

          await tester.tap(
            find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p')),
          );
          await settleNotesUi(tester);

          final toggleAfter = tester
              .getSemantics(
                find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p')),
              )
              .getSemanticsData();
          expect(toggleAfter.hasFlag(SemanticsFlag.isToggled), isTrue);
          expect(toggleAfter.label, 'Collapse Design');

          await tester.tap(
            find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-c')),
          );
          await settleNotesUi(tester);

          final childSemantics = tester
              .getSemantics(
                find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-c')),
              )
              .getSemanticsData();
          final parentSemantics = tester
              .getSemantics(
                find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-p')),
              )
              .getSemanticsData();
          expect(childSemantics.hasFlag(SemanticsFlag.isSelected), isTrue);
          expect(childSemantics.hasFlag(SemanticsFlag.isButton), isTrue);
          expect(childSemantics.hasAction(SemanticsAction.tap), isTrue);
          expect(childSemantics.label, 'Tokens, 1');
          expect(parentSemantics.hasFlag(SemanticsFlag.isSelected), isFalse);

          // Verify animated rotation state on expanded chevron.
          final rotation = tester.widget<AnimatedRotation>(
            find.descendant(
              of: find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p')),
              matching: find.byType(AnimatedRotation),
            ),
          );
          expect(rotation.turns, 0.25);

          // Switching to All Notes clears folder active state cleanly.
          await tester.tap(find.byKey(NotesWorkspaceNavPanel.allNotesKey));
          await settleNotesUi(tester);
          final childAfterAll = tester
              .getSemantics(
                find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-c')),
              )
              .getSemanticsData();
          expect(childAfterAll.hasFlag(SemanticsFlag.isSelected), isFalse);
        } finally {
          semanticsHandle.dispose();
        }
      }),
    );

    testWidgets(
      '14. Long folder names truncate cleanly without overflow on narrow or '
      'wide screens',
      (WidgetTester tester) async {
        for (final size in const <Size>[Size(360, 780), Size(1024, 768)]) {
          await withNotesWidgetFixture(tester, (f) async {
            await setNotesViewport(tester, size);
            final d0 = await f.repo.createFolder(
              id: 'f-long-0',
              name:
                  'Extremely Long Top Level Folder Name That Should Ellipsize '
                  'Gracefully',
              sortOrder: 10,
            );
            final d1 = await f.repo.createFolder(
              id: 'f-long-1',
              name: 'Deeply Nested Second Level Subfolder Name Beyond Sidebar '
                  'Width',
              parentId: d0.id,
              sortOrder: 0,
            );
            final d2 = await f.repo.createFolder(
              id: 'f-long-2',
              name:
                  'Third Level Hierarchical Archive Collection Name With Count',
              parentId: d1.id,
              sortOrder: 0,
            );
            await f.repo.createNote(
              NoteEntity(
                id: 'n-long-${size.width.toInt()}',
                title: 'Long Folder Note',
                content: 'Body',
                folderId: d2.id,
              ),
            );
            await f.controller.loadNotes();
            f.controller.selectFolderDestination('f-long-2');
            await f.pumpNotesView(tester);

            if (size.width < 600) {
              await tester.tap(
                find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
              );
              await settleNotesUi(tester);
            }

            expect(tester.takeException(), isNull);
            final labelFinder = find.descendant(
              of: find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-long-2')),
              matching: find.byType(Text),
            );
            final nameText = tester.widget<Text>(labelFinder.first);
            expect(nameText.overflow, TextOverflow.ellipsis);
            expect(nameText.maxLines, 1);
          });
        }
      },
    );

    testWidgets(
      '15. Chevron and folder touch targets satisfy 48dp minimum size',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(360, 780));
        final p = await f.repo.createFolder(
          id: 'f-p',
          name: 'TouchParent',
          sortOrder: 10,
        );
        final c1 = await f.repo.createFolder(
          id: 'f-c1',
          name: 'TouchChild',
          parentId: p.id,
          sortOrder: 0,
        );
        final c2 = await f.repo.createFolder(
          id: 'f-c2',
          name: 'TouchGrandChild',
          parentId: c1.id,
          sortOrder: 0,
        );
        await f.repo.createFolder(
          id: 'f-c3',
          name: 'TouchDepthThree',
          parentId: c2.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination('f-c3');
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
        );
        await settleNotesUi(tester);

        for (final toggleId in const <String>['f-p', 'f-c1', 'f-c2']) {
          final size = tester.getSize(
            find.byKey(NotesWorkspaceNavPanel.folderToggleKey(toggleId)),
          );
          expect(size.width, greaterThanOrEqualTo(48.0));
          expect(size.height, greaterThanOrEqualTo(48.0));
        }
        for (final folderId in const <String>['f-p', 'f-c1', 'f-c2', 'f-c3']) {
          final size = tester.getSize(
            find.byKey(NotesWorkspaceNavPanel.folderItemKey(folderId)),
          );
          expect(size.width, greaterThanOrEqualTo(48.0));
          expect(size.height, greaterThanOrEqualTo(48.0));
        }
      }),
    );
  });
}
