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

  group('Stage 3E.4.1 — Folder Navigation Polish', () {
    testWidgets(
      '1. Breadcrumb path renders accurately for root and multi-level nested folders',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final root = await f.repo.createFolder(
          id: 'f-root',
          name: 'Engineering',
          sortOrder: 10,
        );
        final mid = await f.repo.createFolder(
          id: 'f-mid',
          name: 'Backend',
          parentId: root.id,
          sortOrder: 0,
        );
        final leaf = await f.repo.createFolder(
          id: 'f-leaf',
          name: 'Migrations',
          parentId: mid.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        // Root All Notes view has no folder breadcrumb bar.
        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);

        // Root folder shows All Notes > Engineering.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(root.id)),
        );
        await settleNotesUi(tester);
        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);
        expect(find.byKey(NotesView.folderBreadcrumbRootKey), findsOneWidget);
        expect(
          find.byKey(NotesView.folderBreadcrumbItemKey(root.id)),
          findsOneWidget,
        );

        // Nested folder shows full path All Notes > Engineering > Backend > Migrations.
        f.controller.selectFolderDestination(leaf.id);
        await settleNotesUi(tester);
        expect(
          find.byKey(NotesView.folderBreadcrumbItemKey(root.id)),
          findsOneWidget,
        );
        expect(
          find.byKey(NotesView.folderBreadcrumbItemKey(mid.id)),
          findsOneWidget,
        );
        expect(
          find.byKey(NotesView.folderBreadcrumbItemKey(leaf.id)),
          findsOneWidget,
        );
      }),
    );

    testWidgets(
      '2. Selecting ancestor breadcrumbs and All Notes navigates cleanly via controller',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final root = await f.repo.createFolder(
          id: 'f-anc-root',
          name: 'Study',
          sortOrder: 10,
        );
        final child = await f.repo.createFolder(
          id: 'f-anc-child',
          name: 'Algorithms',
          parentId: root.id,
          sortOrder: 0,
        );
        final grand = await f.repo.createFolder(
          id: 'f-anc-grand',
          name: 'Graphs',
          parentId: child.id,
          sortOrder: 0,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-study-root',
            title: 'Study Syllabus',
            content: NoteDocumentCodec.fromPlainText('Root note'),
            folderId: root.id,
          ),
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-graph-leaf',
            title: 'Dijkstra Notes',
            content: NoteDocumentCodec.fromPlainText('Leaf note'),
            folderId: grand.id,
          ),
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(grand.id);
        await f.pumpNotesView(tester);

        expect(f.controller.state.selectedFolderId, grand.id);
        expect(find.text('Dijkstra Notes'), findsWidgets);

        // Navigate back up to Study ancestor breadcrumb.
        final rootBreadcrumb = find.byKey(
          NotesView.folderBreadcrumbItemKey(root.id),
        );
        await tester.ensureVisible(rootBreadcrumb);
        await settleNotesUi(tester);
        await tester.tap(rootBreadcrumb);
        await settleNotesUi(tester);
        expect(f.controller.state.selectedFolderId, root.id);
        expect(find.text('Study Syllabus'), findsWidgets);
        expect(
          find.byKey(NotesView.folderBreadcrumbItemKey(grand.id)),
          findsNothing,
        );

        // Navigate back to All Notes root breadcrumb.
        final allNotesCrumb = find.byKey(NotesView.folderBreadcrumbRootKey);
        await tester.ensureVisible(allNotesCrumb);
        await settleNotesUi(tester);
        await tester.tap(allNotesCrumb);
        await settleNotesUi(tester);
        expect(f.controller.state.selectedFolderId, isNull);
        expect(f.controller.state.sectionFilter, 'active');
        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);
      }),
    );

    testWidgets(
      '3. Current folder breadcrumb is visually and semantically distinguished from ancestors',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final root = await f.repo.createFolder(
          id: 'f-dist-root',
          name: 'Product',
          sortOrder: 10,
        );
        final leaf = await f.repo.createFolder(
          id: 'f-dist-leaf',
          name: 'Roadmap',
          parentId: root.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(leaf.id);
        await f.pumpNotesView(tester);

        final rootCrumbSemantics = tester
            .getSemantics(find.byKey(NotesView.folderBreadcrumbRootKey))
            .getSemanticsData();
        final ancestorSemantics = tester
            .getSemantics(
              find.byKey(NotesView.folderBreadcrumbItemKey(root.id)),
            )
            .getSemanticsData();
        final currentSemantics = tester
            .getSemantics(
              find.byKey(NotesView.folderBreadcrumbItemKey(leaf.id)),
            )
            .getSemanticsData();

        expect(rootCrumbSemantics.hasFlag(SemanticsFlag.isButton), isTrue);
        expect(rootCrumbSemantics.hasFlag(SemanticsFlag.isSelected), isFalse);
        expect(ancestorSemantics.hasFlag(SemanticsFlag.isButton), isTrue);
        expect(ancestorSemantics.hasFlag(SemanticsFlag.isSelected), isFalse);
        expect(ancestorSemantics.label, 'Open folder Product');
        expect(currentSemantics.hasFlag(SemanticsFlag.isSelected), isTrue);
        expect(currentSemantics.label, 'Current folder: Roadmap');

        final currentText = tester.widget<Text>(
          find.descendant(
            of: find.byKey(NotesView.folderBreadcrumbItemKey(leaf.id)),
            matching: find.text('Roadmap'),
          ),
        );
        final ancestorText = tester.widget<Text>(
          find.descendant(
            of: find.byKey(NotesView.folderBreadcrumbItemKey(root.id)),
            matching: find.text('Product'),
          ),
        );
        expect(currentText.style?.fontWeight, FontWeight.w700);
        expect(ancestorText.style?.fontWeight, FontWeight.w500);
      }),
    );

    testWidgets(
      '4. Long folder names and deep breadcrumb paths do not overflow the screen',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(320, 640));
        final f1 = await f.repo.createFolder(
          id: 'f-deep-1',
          name:
              'Very Long Level One Organization Folder Name That Should Truncate',
          sortOrder: 10,
        );
        final f2 = await f.repo.createFolder(
          id: 'f-deep-2',
          name: 'Sub-Department Planning And Quarterly Coordination Workspace',
          parentId: f1.id,
          sortOrder: 0,
        );
        final f3 = await f.repo.createFolder(
          id: 'f-deep-3',
          name: 'Third Level Operational Architecture Reviews Archive',
          parentId: f2.id,
          sortOrder: 0,
        );
        final f4 = await f.repo.createFolder(
          id: 'f-deep-4',
          name: 'Fourth Level Current Working Destination Folder Name',
          parentId: f3.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(f4.id);
        await f.pumpNotesView(tester);

        expect(tester.takeException(), isNull);
        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);
        expect(
          find.byKey(NotesView.folderBreadcrumbItemKey(f4.id)),
          findsOneWidget,
        );
        final barRect = tester.getRect(
          find.byKey(NotesView.folderBreadcrumbsBarKey),
        );
        expect(barRect.right, lessThanOrEqualTo(320.0));
      }),
    );

    testWidgets(
      '5. Active folder highlight styling in navigation panel is clearly distinct',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final active = await f.repo.createFolder(
          id: 'f-style-active',
          name: 'Active Focus',
          sortOrder: 10,
        );
        final inactive = await f.repo.createFolder(
          id: 'f-style-inactive',
          name: 'Backlog Pool',
          sortOrder: 11,
        );
        await f.repo.createNote(
          NoteEntity(
            id: 'n-style-1',
            title: 'Active Item',
            content: NoteDocumentCodec.fromPlainText('Body'),
            folderId: active.id,
          ),
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(active.id);
        await f.pumpNotesView(tester);

        final activeText = tester.widget<Text>(
          find.descendant(
            of: find.byKey(NotesWorkspaceNavPanel.folderItemKey(active.id)),
            matching: find.text('Active Focus'),
          ),
        );
        final inactiveText = tester.widget<Text>(
          find.descendant(
            of: find.byKey(NotesWorkspaceNavPanel.folderItemKey(inactive.id)),
            matching: find.text('Backlog Pool'),
          ),
        );
        expect(activeText.style?.fontWeight, FontWeight.w700);
        expect(inactiveText.style?.fontWeight, FontWeight.w500);

        final activeMaterial = tester.widget<Material>(
          find
              .ancestor(
                of: find.byKey(NotesWorkspaceNavPanel.folderItemKey(active.id)),
                matching: find.byType(Material),
              )
              .first,
        );
        final inactiveMaterial = tester.widget<Material>(
          find
              .ancestor(
                of: find.byKey(
                  NotesWorkspaceNavPanel.folderItemKey(inactive.id),
                ),
                matching: find.byType(Material),
              )
              .first,
        );
        expect(activeMaterial.color, isNot(equals(inactiveMaterial.color)));
        expect(activeMaterial.shape, isA<RoundedRectangleBorder>());
        final activeShape = activeMaterial.shape! as RoundedRectangleBorder;
        expect(activeShape.side, isNot(equals(BorderSide.none)));
      }),
    );

    testWidgets(
      '6. Expand/collapse chevron and folder selection remain separate interactions',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final p = await f.repo.createFolder(
          id: 'f-sep-p',
          name: 'Parent Area',
          sortOrder: 10,
        );
        await f.repo.createFolder(
          id: 'f-sep-c',
          name: 'Nested Area',
          parentId: p.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        f.controller.selectFolderDestination(BuiltInNoteFolderIds.general);
        await f.pumpNotesView(tester);

        // Tapping chevron expands without changing selectedFolderId from General.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey(p.id)),
        );
        await settleNotesUi(tester);
        expect(f.controller.state.isFolderExpanded(p.id), isTrue);
        expect(
          f.controller.state.selectedFolderId,
          BuiltInNoteFolderIds.general,
        );
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-sep-c')),
          findsOneWidget,
        );

        // Tapping parent label selects it while leaving it expanded.
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(p.id)),
        );
        await settleNotesUi(tester);
        expect(f.controller.state.selectedFolderId, p.id);
        expect(f.controller.state.isFolderExpanded(p.id), isTrue);
      }),
    );

    testWidgets(
      '7. Multiple expanded branches stay intact across folder and Quick Access switches',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1024, 768));
        final b1 = await f.repo.createFolder(
          id: 'f-branch-1',
          name: 'Branch One',
          sortOrder: 10,
        );
        await f.repo.createFolder(
          id: 'f-branch-1-child',
          name: 'Child One',
          parentId: b1.id,
          sortOrder: 0,
        );
        final b2 = await f.repo.createFolder(
          id: 'f-branch-2',
          name: 'Branch Two',
          sortOrder: 11,
        );
        await f.repo.createFolder(
          id: 'f-branch-2-child',
          name: 'Child Two',
          parentId: b2.id,
          sortOrder: 0,
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey(b1.id)),
        );
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey(b2.id)),
        );
        await settleNotesUi(tester);
        expect(find.text('Child One'), findsOneWidget);
        expect(find.text('Child Two'), findsOneWidget);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
        await settleNotesUi(tester);
        await tester.tap(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-branch-1-child')),
        );
        await settleNotesUi(tester);

        expect(f.controller.state.isFolderExpanded(b1.id), isTrue);
        expect(f.controller.state.isFolderExpanded(b2.id), isTrue);
        expect(find.text('Child Two'), findsOneWidget);
      }),
    );
  });
}
