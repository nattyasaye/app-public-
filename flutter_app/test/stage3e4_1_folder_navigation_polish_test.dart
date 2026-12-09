import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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

  group('Stage 3E.4.1 — Folder Navigation Polish', () {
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
      fakeNow = DateTime.utc(2026, 12, 8, 12, 0);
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
        nowUtcProvider: () => fakeNow,
      );
    });

    tearDown(() async {
      controller.dispose();
      await db.close();
    });

    testWidgets(
        '1. Breadcrumb path renders accurately for root and multi-level nested folders',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final root = await repo.createFolder(
        id: 'f-root',
        name: 'Engineering',
        sortOrder: 10,
      );
      final mid = await repo.createFolder(
        id: 'f-mid',
        name: 'Backend',
        parentId: root.id,
        sortOrder: 0,
      );
      final leaf = await repo.createFolder(
        id: 'f-leaf',
        name: 'Migrations',
        parentId: mid.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      // Root All Notes view has no folder breadcrumb bar.
      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);

      // Root folder shows All Notes > Engineering.
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderItemKey(root.id)));
      await tester.pumpAndSettle();
      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);
      expect(find.byKey(NotesView.folderBreadcrumbRootKey), findsOneWidget);
      expect(
        find.byKey(NotesView.folderBreadcrumbItemKey(root.id)),
        findsOneWidget,
      );

      // Nested folder shows full path All Notes > Engineering > Backend > Migrations.
      controller.selectFolderDestination(leaf.id);
      await tester.pumpAndSettle();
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
    });

    testWidgets(
        '2. Selecting ancestor breadcrumbs and All Notes navigates cleanly via controller',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final root = await repo.createFolder(
        id: 'f-anc-root',
        name: 'Study',
        sortOrder: 10,
      );
      final child = await repo.createFolder(
        id: 'f-anc-child',
        name: 'Algorithms',
        parentId: root.id,
        sortOrder: 0,
      );
      final grand = await repo.createFolder(
        id: 'f-anc-grand',
        name: 'Graphs',
        parentId: child.id,
        sortOrder: 0,
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-study-root',
          title: 'Study Syllabus',
          content: NoteDocumentCodec.fromPlainText('Root note'),
          folderId: root.id,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-graph-leaf',
          title: 'Dijkstra Notes',
          content: NoteDocumentCodec.fromPlainText('Leaf note'),
          folderId: grand.id,
        ),
      );
      await controller.loadNotes();
      controller.selectFolderDestination(grand.id);
      await pumpNotesView(tester);

      expect(controller.state.selectedFolderId, grand.id);
      expect(find.text('Dijkstra Notes'), findsWidgets);

      // Navigate back up to Study ancestor breadcrumb.
      await tester.tap(find.byKey(NotesView.folderBreadcrumbItemKey(root.id)));
      await tester.pumpAndSettle();
      expect(controller.state.selectedFolderId, root.id);
      expect(find.text('Study Syllabus'), findsWidgets);
      expect(find.byKey(NotesView.folderBreadcrumbItemKey(grand.id)),
          findsNothing);

      // Navigate back to All Notes root breadcrumb.
      await tester.tap(find.byKey(NotesView.folderBreadcrumbRootKey));
      await tester.pumpAndSettle();
      expect(controller.state.selectedFolderId, isNull);
      expect(controller.state.sectionFilter, 'active');
      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);
    });

    testWidgets(
        '3. Current folder breadcrumb is visually and semantically distinguished from ancestors',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final root = await repo.createFolder(
        id: 'f-dist-root',
        name: 'Product',
        sortOrder: 10,
      );
      final leaf = await repo.createFolder(
        id: 'f-dist-leaf',
        name: 'Roadmap',
        parentId: root.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      controller.selectFolderDestination(leaf.id);
      await pumpNotesView(tester);

      final rootCrumbSemantics = tester
          .getSemantics(find.byKey(NotesView.folderBreadcrumbRootKey))
          .getSemanticsData();
      final ancestorSemantics = tester
          .getSemantics(find.byKey(NotesView.folderBreadcrumbItemKey(root.id)))
          .getSemanticsData();
      final currentSemantics = tester
          .getSemantics(find.byKey(NotesView.folderBreadcrumbItemKey(leaf.id)))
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
    });

    testWidgets(
        '4. Long folder names and deep breadcrumb paths do not overflow the screen',
        (tester) async {
      await setViewport(tester, const Size(320, 640));
      final f1 = await repo.createFolder(
        id: 'f-deep-1',
        name:
            'Very Long Level One Organization Folder Name That Should Truncate',
        sortOrder: 10,
      );
      final f2 = await repo.createFolder(
        id: 'f-deep-2',
        name: 'Sub-Department Planning And Quarterly Coordination Workspace',
        parentId: f1.id,
        sortOrder: 0,
      );
      final f3 = await repo.createFolder(
        id: 'f-deep-3',
        name: 'Third Level Operational Architecture Reviews Archive',
        parentId: f2.id,
        sortOrder: 0,
      );
      final f4 = await repo.createFolder(
        id: 'f-deep-4',
        name: 'Fourth Level Current Working Destination Folder Name',
        parentId: f3.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      controller.selectFolderDestination(f4.id);
      await pumpNotesView(tester);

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
    });

    testWidgets(
        '5. Active folder highlight styling in navigation panel is clearly distinct',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final active = await repo.createFolder(
        id: 'f-style-active',
        name: 'Active Focus',
        sortOrder: 10,
      );
      final inactive = await repo.createFolder(
        id: 'f-style-inactive',
        name: 'Backlog Pool',
        sortOrder: 11,
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-style-1',
          title: 'Active Item',
          content: NoteDocumentCodec.fromPlainText('Body'),
          folderId: active.id,
        ),
      );
      await controller.loadNotes();
      controller.selectFolderDestination(active.id);
      await pumpNotesView(tester);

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
              of: find.byKey(NotesWorkspaceNavPanel.folderItemKey(inactive.id)),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(activeMaterial.color, isNot(equals(inactiveMaterial.color)));
      expect(activeMaterial.shape, isA<RoundedRectangleBorder>());
      final activeShape = activeMaterial.shape! as RoundedRectangleBorder;
      expect(activeShape.side, isNot(equals(BorderSide.none)));
    });

    testWidgets(
        '6. Expand/collapse chevron and folder selection remain separate interactions',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final p = await repo.createFolder(
        id: 'f-sep-p',
        name: 'Parent Area',
        sortOrder: 10,
      );
      await repo.createFolder(
        id: 'f-sep-c',
        name: 'Nested Area',
        parentId: p.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      controller.selectFolderDestination(BuiltInNoteFolderIds.general);
      await pumpNotesView(tester);

      // Tapping chevron expands without changing selectedFolderId from General.
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderToggleKey(p.id)));
      await tester.pumpAndSettle();
      expect(controller.state.isFolderExpanded(p.id), isTrue);
      expect(controller.state.selectedFolderId, BuiltInNoteFolderIds.general);
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-sep-c')),
        findsOneWidget,
      );

      // Tapping parent label selects it while leaving it expanded.
      await tester.tap(find.byKey(NotesWorkspaceNavPanel.folderItemKey(p.id)));
      await tester.pumpAndSettle();
      expect(controller.state.selectedFolderId, p.id);
      expect(controller.state.isFolderExpanded(p.id), isTrue);
    });

    testWidgets(
        '7. Multiple expanded branches stay intact across folder and Quick Access switches',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final b1 = await repo.createFolder(
        id: 'f-branch-1',
        name: 'Branch One',
        sortOrder: 10,
      );
      await repo.createFolder(
        id: 'f-branch-1-child',
        name: 'Child One',
        parentId: b1.id,
        sortOrder: 0,
      );
      final b2 = await repo.createFolder(
        id: 'f-branch-2',
        name: 'Branch Two',
        sortOrder: 11,
      );
      await repo.createFolder(
        id: 'f-branch-2-child',
        name: 'Child Two',
        parentId: b2.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderToggleKey(b1.id)));
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderToggleKey(b2.id)));
      await tester.pumpAndSettle();
      expect(find.text('Child One'), findsOneWidget);
      expect(find.text('Child Two'), findsOneWidget);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-branch-1-child')),
      );
      await tester.pumpAndSettle();

      expect(controller.state.isFolderExpanded(b1.id), isTrue);
      expect(controller.state.isFolderExpanded(b2.id), isTrue);
      expect(find.text('Child Two'), findsOneWidget);
    });

    testWidgets(
        '8. Long nested folder names do not push folder context actions outside available width',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final l1 = await repo.createFolder(
        id: 'f-long-1',
        name: 'Level One Long Name',
        sortOrder: 10,
      );
      final l2 = await repo.createFolder(
        id: 'f-long-2',
        name: 'Level Two Long Name',
        parentId: l1.id,
        sortOrder: 0,
      );
      final l3 = await repo.createFolder(
        id: 'f-long-3',
        name:
            'Extremely Long Nested Folder Name Designed To Test Ellipsis And Action Trigger Visibility',
        parentId: l2.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      controller.selectFolderDestination(l3.id);
      await pumpNotesView(tester);

      expect(tester.takeException(), isNull);
      final panelRect =
          tester.getRect(find.byKey(NotesWorkspaceNavPanel.panelKey));
      final actionsFinder = find.byKey(
        NotesWorkspaceNavPanel.folderActionsKey(l3.id),
      );
      expect(actionsFinder, findsOneWidget);
      final actionsRect = tester.getRect(actionsFinder);
      expect(actionsRect.right, lessThanOrEqualTo(panelRect.right));
      expect(actionsRect.width, greaterThanOrEqualTo(48.0));
      expect(actionsRect.height, greaterThanOrEqualTo(48.0));

      await tester.tap(actionsFinder);
      await tester.pumpAndSettle();
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
        findsOneWidget,
      );
    });

    testWidgets(
        '9 & 10. Empty folder clearly identifies destination, parent context, and Create First Note saves inside it',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final parent = await repo.createFolder(
        id: 'f-empty-parent',
        name: 'Research Hub',
        sortOrder: 10,
      );
      final leaf = await repo.createFolder(
        id: 'f-empty-leaf',
        name: 'Field Notes',
        parentId: parent.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      controller.selectFolderDestination(leaf.id);
      await pumpNotesView(tester);

      expect(find.byKey(NotesView.folderEmptyStateKey), findsOneWidget);
      expect(find.text('No notes in Field Notes'), findsOneWidget);
      expect(
        find.textContaining(
            'In Research Hub. This folder currently contains no notes.'),
        findsOneWidget,
      );

      final createFirstNote = find.descendant(
        of: find.byKey(NotesView.folderEmptyStateKey),
        matching: find.text('Create First Note'),
      );
      expect(createFirstNote, findsOneWidget);
      await tester.tap(createFirstNote);
      await tester.pumpAndSettle();

      await tester.enterText(editorTitleFieldFinder(), 'First Field Note');
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();

      final saved = controller.state.notes
          .where((n) => n.title == 'First Field Note')
          .toList();
      expect(saved.length, 1);
      expect(saved.single.folderId, leaf.id);

      await teardownTree(tester);
    });

    testWidgets(
        '11. Child folders remain discoverable and directly navigable inside an empty parent folder',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final parent = await repo.createFolder(
        id: 'f-disc-parent',
        name: 'Design System',
        sortOrder: 10,
      );
      final child = await repo.createFolder(
        id: 'f-disc-child',
        name: 'Typography',
        parentId: parent.id,
        sortOrder: 0,
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-disc-typo',
          title: 'Type Scale Spec',
          content: NoteDocumentCodec.fromPlainText('Scale body'),
          folderId: child.id,
        ),
      );
      await controller.loadNotes();
      controller.selectFolderDestination(parent.id);
      await pumpNotesView(tester);

      expect(find.byKey(NotesView.folderEmptyStateKey), findsOneWidget);
      expect(find.text('No notes in Design System'), findsOneWidget);
      expect(find.text('Subfolders in Design System (1)'), findsOneWidget);

      final childCardFinder = find.byKey(
        NotesView.folderEmptyChildFolderKey(child.id),
      );
      expect(childCardFinder, findsOneWidget);
      expect(find.text('1 note'), findsWidgets);

      await tester.tap(childCardFinder);
      await tester.pumpAndSettle();
      expect(controller.state.selectedFolderId, child.id);
      expect(find.text('Type Scale Spec'), findsWidgets);
    });

    testWidgets(
        '12. Empty search/filter results remain distinguishable from empty folder state',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final folder = await repo.createFolder(
        id: 'f-search-empty',
        name: 'Guides',
        sortOrder: 10,
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-guide-1',
          title: 'Onboarding Checklist',
          content: NoteDocumentCodec.fromPlainText('Steps here'),
          folderId: folder.id,
        ),
      );
      await controller.loadNotes();
      controller.selectFolderDestination(folder.id);
      await pumpNotesView(tester);

      controller.setSearchQuery('nonexistent-xyz');
      await tester.pumpAndSettle();

      expect(find.byKey(NotesView.folderEmptyStateKey), findsNothing);
      expect(find.text('No notes match "nonexistent-xyz"'), findsOneWidget);
      expect(
        find.textContaining('No matching notes in "Guides"'),
        findsOneWidget,
      );
      expect(find.text('Clear filters'), findsWidgets);

      await tester.tap(find.text('Clear filters').last);
      await tester.pumpAndSettle();
      expect(controller.state.searchQuery, '');
      expect(controller.state.selectedFolderId, folder.id);
      expect(find.text('Onboarding Checklist'), findsWidgets);
    });

    testWidgets(
        '13. Mobile drawer navigation, folder breadcrumbs, and drawer reopen stay consistent',
        (tester) async {
      await setViewport(tester, const Size(390, 844));
      final work = await repo.createFolder(
        id: 'f-mob-work',
        name: 'Client Work',
        sortOrder: 10,
      );
      final sub = await repo.createFolder(
        id: 'f-mob-sub',
        name: 'Deliverables',
        parentId: work.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(find.byTooltip('Open workspace navigation'));
      await tester.pumpAndSettle();
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);

      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderToggleKey(work.id)));
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderItemKey(sub.id)));
      await tester.pumpAndSettle();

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
      await tester.pumpAndSettle();
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey(sub.id)),
        findsOneWidget,
      );
      final subSemantics = tester
          .getSemantics(
              find.byKey(NotesWorkspaceNavPanel.folderItemKey(sub.id)))
          .getSemanticsData();
      expect(subSemantics.hasFlag(SemanticsFlag.isSelected), isTrue);
    });

    testWidgets(
        '14. Wide-screen sidebar navigation, collapse/expand, and breadcrumbs remain consistent',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final p = await repo.createFolder(
        id: 'f-wide-p',
        name: 'Operations',
        sortOrder: 10,
      );
      final c = await repo.createFolder(
        id: 'f-wide-c',
        name: 'Checklists',
        parentId: p.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderToggleKey(p.id)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesWorkspaceNavPanel.folderItemKey(c.id)));
      await tester.pumpAndSettle();

      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);
      expect(
        find.byKey(NotesView.folderBreadcrumbItemKey(c.id)),
        findsOneWidget,
      );

      // Collapse sidebar and confirm breadcrumbs & destination stay visible.
      await tester
          .tap(find.byKey(const ValueKey<String>('notes_nav_toggle_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);
      expect(find.text('No notes in Checklists'), findsOneWidget);

      // Expand sidebar again and confirm active state remains selected.
      await tester
          .tap(find.byKey(const ValueKey<String>('notes_nav_toggle_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
      expect(controller.state.selectedFolderId, c.id);
    });

    testWidgets(
        '15. Folder rename updates visible navigation labels, empty state, and breadcrumbs',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final parent = await repo.createFolder(
        id: 'f-ren-parent',
        name: 'Quarter One',
        sortOrder: 10,
      );
      final child = await repo.createFolder(
        id: 'f-ren-child',
        name: 'Draft Plan',
        parentId: parent.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      controller.selectFolderDestination(child.id);
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(child.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionRenameKey),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogInputKey),
        'Final Roadmap',
      );
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderRenameDialogSubmitKey),
      );
      await tester.pumpAndSettle();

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
    });

    testWidgets(
        '16. Folder move updates breadcrumbs and hierarchy without breaking selection',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final destParent = await repo.createFolder(
        id: 'f-mv-dest',
        name: 'Archive Hub',
        sortOrder: 10,
      );
      final moving = await repo.createFolder(
        id: 'f-mv-target',
        name: 'Sprint Notes',
        sortOrder: 11,
      );
      await controller.loadNotes();
      controller.selectFolderDestination(moving.id);
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(moving.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesWorkspaceNavPanel.folderActionMoveKey));
      await tester.pumpAndSettle();

      final destOpt = find.byKey(
        NotesWorkspaceNavPanel.folderMoveOptionKey(destParent.id),
      );
      await tester.ensureVisible(destOpt);
      await tester.tap(destOpt);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderMoveDialogSubmitKey),
      );
      await tester.pumpAndSettle();

      expect(controller.state.selectedFolderId, moving.id);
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
            'In Archive Hub. This folder currently contains no notes.'),
        findsOneWidget,
      );
    });

    testWidgets(
        '17. Folder deletion updates selected folder and breadcrumbs cleanly without broken state',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final parent = await repo.createFolder(
        id: 'f-del-parent',
        name: 'Program',
        sortOrder: 10,
      );
      final child = await repo.createFolder(
        id: 'f-del-child',
        name: 'Old Track',
        parentId: parent.id,
        sortOrder: 0,
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-del-move',
          title: 'Preserved Note',
          content: NoteDocumentCodec.fromPlainText('Keep safe'),
          folderId: child.id,
        ),
      );
      await controller.loadNotes();
      controller.selectFolderDestination(child.id);
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionsKey(child.id)),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderActionDeleteKey),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderDeleteConfirmKey),
      );
      await tester.pumpAndSettle();

      expect(controller.state.selectedFolderId, parent.id);
      expect(find.byKey(NotesView.folderBreadcrumbItemKey(child.id)),
          findsNothing);
      expect(
        find.byKey(NotesView.folderBreadcrumbItemKey(parent.id)),
        findsOneWidget,
      );
      expect(find.text('Preserved Note'), findsWidgets);
    });

    testWidgets(
        '18. Open wide editor and unsaved content stay protected across folder/breadcrumb navigation',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final root = await repo.createFolder(
        id: 'f-unsaved-root',
        name: 'Workspace',
        sortOrder: 10,
      );
      final sub = await repo.createFolder(
        id: 'f-unsaved-sub',
        name: 'Drafts',
        parentId: root.id,
        sortOrder: 0,
      );
      final note = await repo.createNote(
        NoteEntity(
          id: 'n-unsaved-keep',
          title: 'Original Heading',
          content: NoteDocumentCodec.fromPlainText('Body content'),
          folderId: sub.id,
        ),
      );
      await controller.loadNotes();
      controller.selectFolderDestination(sub.id);
      await pumpNotesView(tester);

      // Select note in wide detail pane and type unsaved change before debounce fires.
      await tester.tap(find.text('Original Heading').last);
      await tester.pumpAndSettle();
      await tester.enterText(
          editorTitleFieldFinder(), 'Updated Heading Before Switch');
      await tester.pump(const Duration(milliseconds: 50));

      // Clicking already-active folder crumb does not wipe or disturb the pending editor.
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderItemKey(sub.id)));
      await tester.pump();
      expect(
        tester.widget<TextField>(editorTitleFieldFinder()).controller?.text,
        'Updated Heading Before Switch',
      );

      // Switching to ancestor breadcrumb flushes pending edits cleanly before changing destination.
      await tester.tap(find.byKey(NotesView.folderBreadcrumbItemKey(root.id)));
      await tester.pumpAndSettle();

      expect(controller.state.selectedFolderId, root.id);
      final persisted = await repo.getNoteById(note.id);
      expect(persisted?.title, 'Updated Heading Before Switch');

      await teardownTree(tester);
    });

    testWidgets(
        '19. Recently Opened and Favorites continue working alongside folder and breadcrumb navigation',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final folder = await repo.createFolder(
        id: 'f-qa-folder',
        name: 'Journal',
        sortOrder: 10,
      );
      final favNote = await repo.createNote(
        NoteEntity(
          id: 'n-qa-fav',
          title: 'Key Takeaways',
          content: NoteDocumentCodec.fromPlainText('Important points'),
          folderId: folder.id,
          isFavorite: true,
        ),
      );
      await controller.loadNotes();
      controller.selectFolderDestination(folder.id);
      await pumpNotesView(tester);

      await tester.tap(find.text('Key Takeaways').last);
      await tester.pumpAndSettle();
      await controller.recordNoteOpened(favNote.id);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
      await tester.pumpAndSettle();
      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);
      expect(find.text('Key Takeaways'), findsWidgets);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.recentKey));
      await tester.pumpAndSettle();
      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsNothing);
      expect(find.text('Key Takeaways'), findsWidgets);

      // Returning to folder restores breadcrumbs cleanly.
      await tester
          .tap(find.byKey(NotesWorkspaceNavPanel.folderItemKey(folder.id)));
      await tester.pumpAndSettle();
      expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);

      await teardownTree(tester);
    });

    testWidgets(
        '20. Responsive breakpoints (320dp-1024dp), >=48dp touch targets, semantics, and keyboard activation work without overflow',
        (tester) async {
      final parent = await repo.createFolder(
        id: 'f-a11y-p',
        name: 'Projects',
        sortOrder: 10,
      );
      final child = await repo.createFolder(
        id: 'f-a11y-c',
        name: 'Daywell App',
        parentId: parent.id,
        sortOrder: 0,
      );
      await controller.loadNotes();

      // Test responsive mobile & wide sizes cleanly without layout exceptions.
      for (final size in const <Size>[
        Size(320, 640),
        Size(360, 780),
        Size(430, 932),
        Size(768, 1024),
        Size(1024, 768),
      ]) {
        await setViewport(tester, size);
        controller.selectFolderDestination(parent.id);
        await pumpNotesView(tester);
        expect(tester.takeException(), isNull);
        expect(find.byKey(NotesView.folderBreadcrumbsBarKey), findsOneWidget);
        expect(
          tester.getSize(find.byKey(NotesView.folderBreadcrumbRootKey)).height,
          greaterThanOrEqualTo(48.0),
        );
        expect(
          tester
              .getSize(
                  find.byKey(NotesView.folderEmptyChildFolderKey(child.id)))
              .height,
          greaterThanOrEqualTo(48.0),
        );
      }

      // Inspect breadcrumb + hierarchy semantics and keyboard Enter navigation on wide screen.
      await setViewport(tester, const Size(1024, 768));
      controller.selectFolderDestination(child.id);
      await pumpNotesView(tester);

      final barSemantics = tester
          .getSemantics(find.byKey(NotesView.folderBreadcrumbsBarKey))
          .getSemanticsData();
      expect(barSemantics.label,
          'Folder path: All Notes / Projects / Daywell App');

      final childNavSemantics = tester
          .getSemantics(
              find.byKey(NotesWorkspaceNavPanel.folderItemKey(child.id)))
          .getSemanticsData();
      expect(childNavSemantics.hint, 'Level 2 folder');
      expect(childNavSemantics.hasFlag(SemanticsFlag.isSelected), isTrue);

      final parentNavSemantics = tester
          .getSemantics(
              find.byKey(NotesWorkspaceNavPanel.folderItemKey(parent.id)))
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
      await tester.pumpAndSettle();

      expect(controller.state.selectedFolderId, parent.id);
    });
  });
}
