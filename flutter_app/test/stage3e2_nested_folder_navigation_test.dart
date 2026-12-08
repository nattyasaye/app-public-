import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_folder_models.dart';
import 'package:personal_management_app/domain/notes/note_folder_tree.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.2 — Nested Folder Navigation and Expand/Collapse', () {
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

    testWidgets('1. Root folders display correctly with children collapsed',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final work = await repo.createFolder(
        id: 'f-work',
        name: 'Work',
        sortOrder: 10,
      );
      await repo.createFolder(
        id: 'f-work-child',
        name: 'Specs',
        parentId: work.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      for (final builtInId in BuiltInNoteFolderIds.allIds) {
        expect(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(builtInId)),
          findsOneWidget,
        );
      }
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-work')),
        findsOneWidget,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-work-child')),
        findsNothing,
      );
    });

    testWidgets('2. Nested child folders render beneath their expanded parent',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final projects = await repo.createFolder(
        id: 'f-projects',
        name: 'Projects',
        sortOrder: 10,
      );
      await repo.createFolder(
        id: 'f-personal',
        name: 'Personal',
        sortOrder: 20,
      );
      await repo.createFolder(
        id: 'f-mobile',
        name: 'Mobile Apps',
        parentId: projects.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-mobile')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-projects')),
      );
      await tester.pumpAndSettle();

      final yProjects = tester.getTopLeft(find.text('Projects')).dy;
      final yMobile = tester.getTopLeft(find.text('Mobile Apps')).dy;
      final yPersonal = tester.getTopLeft(find.text('Personal')).dy;
      expect(yProjects, lessThan(yMobile));
      expect(yMobile, lessThan(yPersonal));

      final xProjects = tester.getTopLeft(find.text('Projects')).dx;
      final xMobile = tester.getTopLeft(find.text('Mobile Apps')).dx;
      expect(xMobile, greaterThan(xProjects));
    });

    testWidgets('3. Three or more nesting levels render with clear depth',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final d0 = await repo.createFolder(
        id: 'f-d0',
        name: 'LevelZero',
        sortOrder: 10,
      );
      final d1 = await repo.createFolder(
        id: 'f-d1',
        name: 'LevelOne',
        parentId: d0.id,
        sortOrder: 0,
      );
      final d2 = await repo.createFolder(
        id: 'f-d2',
        name: 'LevelTwo',
        parentId: d1.id,
        sortOrder: 0,
      );
      await repo.createFolder(
        id: 'f-d3',
        name: 'LevelThree',
        parentId: d2.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-d0')),
      );
      await tester.pumpAndSettle();
      expect(find.text('LevelOne'), findsOneWidget);
      expect(find.text('LevelTwo'), findsNothing);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-d1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('LevelTwo'), findsOneWidget);
      expect(find.text('LevelThree'), findsNothing);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-d2')),
      );
      await tester.pumpAndSettle();
      expect(find.text('LevelThree'), findsOneWidget);

      final x0 = tester.getTopLeft(find.text('LevelZero')).dx;
      final x1 = tester.getTopLeft(find.text('LevelOne')).dx;
      final x2 = tester.getTopLeft(find.text('LevelTwo')).dx;
      final x3 = tester.getTopLeft(find.text('LevelThree')).dx;
      expect(x0, lessThan(x1));
      expect(x1, lessThan(x2));
      expect(x2, lessThan(x3));
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-d3')),
        findsNothing,
      );
    });

    testWidgets('4. Folders without children have no expansion control',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final parent = await repo.createFolder(
        id: 'f-parent',
        name: 'Parent',
        sortOrder: 10,
      );
      await repo.createFolder(
        id: 'f-leaf-child',
        name: 'LeafChild',
        parentId: parent.id,
        sortOrder: 0,
      );
      await repo.createFolder(
        id: 'f-leaf-root',
        name: 'LeafRoot',
        sortOrder: 11,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      expect(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-parent')),
        findsOneWidget,
      );
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-leaf-root')),
        findsNothing,
      );
      expect(
        find.byKey(
          NotesWorkspaceNavPanel.folderToggleKey(BuiltInNoteFolderIds.general),
        ),
        findsNothing,
      );

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-parent')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-leaf-child')),
        findsNothing,
      );
      expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
    });

    testWidgets('5. Tapping a chevron expands only its folder', (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final p1 = await repo.createFolder(
        id: 'f-p1',
        name: 'Work',
        sortOrder: 10,
      );
      await repo.createFolder(
        id: 'f-c1',
        name: 'Q4 Roadmap',
        parentId: p1.id,
        sortOrder: 0,
      );
      final p2 = await repo.createFolder(
        id: 'f-p2',
        name: 'Home',
        sortOrder: 11,
      );
      await repo.createFolder(
        id: 'f-c2',
        name: 'Groceries',
        parentId: p2.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p1')),
      );
      await tester.pumpAndSettle();

      expect(controller.state.isFolderExpanded('f-p1'), isTrue);
      expect(controller.state.isFolderExpanded('f-p2'), isFalse);
      expect(controller.state.selectedFolderId, isNull);
      expect(find.text('Q4 Roadmap'), findsOneWidget);
      expect(find.text('Groceries'), findsNothing);
    });

    testWidgets('6. Tapping a chevron again collapses only its folder',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final p1 = await repo.createFolder(
        id: 'f-p1',
        name: 'Work',
        sortOrder: 10,
      );
      await repo.createFolder(
        id: 'f-c1',
        name: 'Q4 Roadmap',
        parentId: p1.id,
        sortOrder: 0,
      );
      final p2 = await repo.createFolder(
        id: 'f-p2',
        name: 'Home',
        sortOrder: 11,
      );
      await repo.createFolder(
        id: 'f-c2',
        name: 'Groceries',
        parentId: p2.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p2')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Q4 Roadmap'), findsOneWidget);
      expect(find.text('Groceries'), findsOneWidget);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p1')),
      );
      await tester.pumpAndSettle();

      expect(controller.state.isFolderExpanded('f-p1'), isFalse);
      expect(controller.state.isFolderExpanded('f-p2'), isTrue);
      expect(find.text('Q4 Roadmap'), findsNothing);
      expect(find.text('Groceries'), findsOneWidget);
    });

    testWidgets('7. Multiple folders can remain expanded simultaneously',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final p1 = await repo.createFolder(
        id: 'f-a',
        name: 'Branch A',
        sortOrder: 10,
      );
      final p1c = await repo.createFolder(
        id: 'f-a1',
        name: 'Sub A1',
        parentId: p1.id,
        sortOrder: 0,
      );
      await repo.createFolder(
        id: 'f-a2',
        name: 'Leaf A2',
        parentId: p1c.id,
        sortOrder: 0,
      );
      final p2 = await repo.createFolder(
        id: 'f-b',
        name: 'Branch B',
        sortOrder: 11,
      );
      await repo.createFolder(
        id: 'f-b1',
        name: 'Sub B1',
        parentId: p2.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-a')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-a1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-b')),
      );
      await tester.pumpAndSettle();

      expect(controller.state.expandedFolderIds, {'f-a', 'f-a1', 'f-b'});
      expect(find.text('Sub A1'), findsOneWidget);
      expect(find.text('Leaf A2'), findsOneWidget);
      expect(find.text('Sub B1'), findsOneWidget);
    });

    testWidgets('8. Tapping a folder name selects it without toggling expansion',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final parent = await repo.createFolder(
        id: 'f-p',
        name: 'Engineering',
        sortOrder: 10,
      );
      await repo.createFolder(
        id: 'f-c',
        name: 'Architecture',
        parentId: parent.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      // Collapsed parent tapped on label -> selected, remains collapsed.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-p')),
      );
      await tester.pumpAndSettle();
      expect(controller.state.selectedFolderId, 'f-p');
      expect(controller.state.isFolderExpanded('f-p'), isFalse);
      expect(find.text('Architecture'), findsNothing);

      // Expand parent via chevron, then tap parent label -> remains expanded.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p')),
      );
      await tester.pumpAndSettle();
      expect(controller.state.isFolderExpanded('f-p'), isTrue);
      expect(find.text('Architecture'), findsOneWidget);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-p')),
      );
      await tester.pumpAndSettle();
      expect(controller.state.selectedFolderId, 'f-p');
      expect(controller.state.isFolderExpanded('f-p'), isTrue);
      expect(find.text('Architecture'), findsOneWidget);
    });

    testWidgets(
        '9. Selecting a nested folder programmatically expands its ancestors',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final d0 = await repo.createFolder(
        id: 'f-root',
        name: 'RootBranch',
        sortOrder: 10,
      );
      final d1 = await repo.createFolder(
        id: 'f-mid',
        name: 'MidBranch',
        parentId: d0.id,
        sortOrder: 0,
      );
      await repo.createFolder(
        id: 'f-deep',
        name: 'DeepLeaf',
        parentId: d1.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      expect(find.text('DeepLeaf'), findsNothing);

      controller.selectFolderDestination('f-deep');
      await tester.pumpAndSettle();

      expect(controller.state.selectedFolderId, 'f-deep');
      expect(
        controller.state.expandedFolderIds,
        containsAll(['f-root', 'f-mid']),
      );
      expect(find.text('MidBranch'), findsOneWidget);
      expect(find.text('DeepLeaf'), findsOneWidget);

      // Also verify setSelectedFolder expands ancestors from a collapsed state.
      controller.collapseFolder('f-root');
      controller.collapseFolder('f-mid');
      await tester.pumpAndSettle();
      expect(find.text('DeepLeaf'), findsNothing);

      controller.setSelectedFolder('f-deep');
      await tester.pumpAndSettle();
      expect(
        controller.state.expandedFolderIds,
        containsAll(['f-root', 'f-mid']),
      );
      expect(find.text('DeepLeaf'), findsOneWidget);
    });

    testWidgets(
        '10. Active folder highlighting and accessibility semantics update',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final semanticsHandle = tester.ensureSemantics();
      addTearDown(semanticsHandle.dispose);

      final parent = await repo.createFolder(
        id: 'f-p',
        name: 'Design',
        sortOrder: 10,
      );
      final child = await repo.createFolder(
        id: 'f-c',
        name: 'Tokens',
        parentId: parent.id,
        sortOrder: 0,
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-tok',
          title: 'Token Note',
          content: 'Body',
          folderId: child.id,
        ),
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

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
      await tester.pumpAndSettle();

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
      await tester.pumpAndSettle();

      final childSemantics = tester
          .getSemantics(find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-c')))
          .getSemanticsData();
      final parentSemantics = tester
          .getSemantics(find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-p')))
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
      await tester.pumpAndSettle();
      final childAfterAll = tester
          .getSemantics(find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-c')))
          .getSemanticsData();
      expect(childAfterAll.hasFlag(SemanticsFlag.isSelected), isFalse);
    });

    testWidgets(
        '11. Expansion state survives Quick Access destination changes',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final p = await repo.createFolder(
        id: 'f-p',
        name: 'Study',
        sortOrder: 10,
      );
      await repo.createFolder(
        id: 'f-c',
        name: 'History',
        parentId: p.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p')),
      );
      await tester.pumpAndSettle();
      expect(find.text('History'), findsOneWidget);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
      await tester.pumpAndSettle();
      expect(controller.state.isFolderExpanded('f-p'), isTrue);
      expect(find.text('History'), findsOneWidget);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.recentKey));
      await tester.pumpAndSettle();
      expect(controller.state.isFolderExpanded('f-p'), isTrue);
      expect(find.text('History'), findsOneWidget);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.allNotesKey));
      await tester.pumpAndSettle();
      expect(controller.state.isFolderExpanded('f-p'), isTrue);
      expect(find.text('History'), findsOneWidget);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-c')));
      await tester.pumpAndSettle();
      expect(controller.state.selectedFolderId, 'f-c');
      expect(controller.state.isFolderExpanded('f-p'), isTrue);
    });

    testWidgets(
        '12. Expansion state survives mobile drawer close and reopen',
        (tester) async {
      await setViewport(tester, const Size(360, 780));
      final p = await repo.createFolder(
        id: 'f-mob-p',
        name: 'Travel',
        sortOrder: 10,
      );
      await repo.createFolder(
        id: 'f-mob-c',
        name: 'Itinerary',
        parentId: p.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Itinerary'), findsNothing);

      // Tapping chevron inside drawer expands folder without closing drawer.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-mob-p')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
      expect(find.text('Itinerary'), findsOneWidget);

      // Close drawer explicitly and reopen.
      await tester.tap(find.byKey(NotesWorkspaceNavPanel.closeButtonKey));
      await tester.pumpAndSettle();
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
      );
      await tester.pumpAndSettle();
      expect(controller.state.isFolderExpanded('f-mob-p'), isTrue);
      expect(find.text('Itinerary'), findsOneWidget);

      // Select nested child -> closes drawer and updates destination.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-mob-c')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
      expect(controller.state.selectedFolderId, 'f-mob-c');

      // Reopen drawer -> expansion state still preserved.
      await tester.tap(
        find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Itinerary'), findsOneWidget);
    });

    testWidgets('13. Folder ordering preserves sibling sortOrder',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final parent = await repo.createFolder(
        id: 'f-p',
        name: 'BetaParent',
        sortOrder: 20,
      );
      await repo.createFolder(
        id: 'f-root-first',
        name: 'ZetaRootFirst',
        sortOrder: 10,
      );
      await repo.createFolder(
        id: 'f-c2',
        name: 'AlphaChildSecond',
        parentId: parent.id,
        sortOrder: 20,
      );
      await repo.createFolder(
        id: 'f-c1',
        name: 'ZuluChildFirst',
        parentId: parent.id,
        sortOrder: 10,
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p')),
      );
      await tester.pumpAndSettle();

      final yRootFirst = tester.getTopLeft(find.text('ZetaRootFirst')).dy;
      final yParent = tester.getTopLeft(find.text('BetaParent')).dy;
      final yChild1 = tester.getTopLeft(find.text('ZuluChildFirst')).dy;
      final yChild2 = tester.getTopLeft(find.text('AlphaChildSecond')).dy;
      expect(yRootFirst, lessThan(yParent));
      expect(yParent, lessThan(yChild1));
      expect(yChild1, lessThan(yChild2));
    });

    testWidgets(
        '14. Long folder names truncate cleanly without overflow on narrow or wide screens',
        (tester) async {
      for (final size in const <Size>[Size(360, 780), Size(1024, 768)]) {
        await setViewport(tester, size);
        final d0 = await repo.createFolder(
          id: 'f-long-0',
          name:
              'Extremely Long Top Level Folder Name That Should Ellipsize Gracefully',
          sortOrder: 10,
        );
        final d1 = await repo.createFolder(
          id: 'f-long-1',
          name:
              'Deeply Nested Second Level Subfolder Name Beyond Sidebar Width',
          parentId: d0.id,
          sortOrder: 0,
        );
        final d2 = await repo.createFolder(
          id: 'f-long-2',
          name:
              'Third Level Hierarchical Archive Collection Name With Count',
          parentId: d1.id,
          sortOrder: 0,
        );
        await repo.createNote(
          NoteEntity(
            id: 'n-long-${size.width.toInt()}',
            title: 'Long Folder Note',
            content: 'Body',
            folderId: d2.id,
          ),
        );
        await controller.loadNotes();
        controller.selectFolderDestination('f-long-2');
        await pumpNotesView(tester);

        if (size.width < 600) {
          await tester.tap(
            find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
          );
          await tester.pumpAndSettle();
        }

        expect(tester.takeException(), isNull);
        final labelFinder = find.descendant(
          of: find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-long-2')),
          matching: find.byType(Text),
        );
        final nameText = tester.widget<Text>(labelFinder.first);
        expect(nameText.overflow, TextOverflow.ellipsis);
        expect(nameText.maxLines, 1);

        // Clean folders/notes between viewport iterations.
        await teardownTree(tester);
        await db.close();
        controller.dispose();
        db = AppDatabase.forTesting(NativeDatabase.memory());
        await db.ensureInitialized();
        repo = DriftNotesRepository(db);
        controller = NotesController(
          repository: repo,
          folderRepository: repo,
          nowUtcProvider: () => fakeNow,
        );
      }
    });

    testWidgets(
        '15. Chevron and folder touch targets satisfy 48dp minimum size',
        (tester) async {
      await setViewport(tester, const Size(360, 780));
      final p = await repo.createFolder(
        id: 'f-p',
        name: 'TouchParent',
        sortOrder: 10,
      );
      final c1 = await repo.createFolder(
        id: 'f-c1',
        name: 'TouchChild',
        parentId: p.id,
        sortOrder: 0,
      );
      final c2 = await repo.createFolder(
        id: 'f-c2',
        name: 'TouchGrandChild',
        parentId: c1.id,
        sortOrder: 0,
      );
      await repo.createFolder(
        id: 'f-c3',
        name: 'TouchDepthThree',
        parentId: c2.id,
        sortOrder: 0,
      );
      await controller.loadNotes();
      controller.selectFolderDestination('f-c3');
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
      );
      await tester.pumpAndSettle();

      for (final toggleId in ['f-p', 'f-c1', 'f-c2']) {
        final size = tester.getSize(
          find.byKey(NotesWorkspaceNavPanel.folderToggleKey(toggleId)),
        );
        expect(size.width, greaterThanOrEqualTo(48.0));
        expect(size.height, greaterThanOrEqualTo(48.0));
      }
      for (final folderId in ['f-p', 'f-c1', 'f-c2', 'f-c3']) {
        final size = tester.getSize(
          find.byKey(NotesWorkspaceNavPanel.folderItemKey(folderId)),
        );
        expect(size.width, greaterThanOrEqualTo(48.0));
        expect(size.height, greaterThanOrEqualTo(48.0));
      }
    });

    testWidgets(
        '16. Quick Access and includeSubfolderNotes=false default remain intact',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final parent = await repo.createFolder(
        id: 'f-p',
        name: 'Course',
        sortOrder: 10,
      );
      final child = await repo.createFolder(
        id: 'f-c',
        name: 'Lecture 1',
        parentId: parent.id,
        sortOrder: 0,
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-parent',
          title: 'Course Syllabus',
          content: 'Parent note',
          folderId: parent.id,
          isFavorite: true,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-child',
          title: 'Lecture Notes',
          content: 'Child note',
          folderId: child.id,
          isFavorite: false,
        ),
      );
      await controller.loadNotes();
      await controller.recordNoteOpened('n-child');
      await pumpNotesView(tester);

      // Select parent folder -> shows only direct parent notes (includeSubfolderNotes=false).
      await tester.tap(find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-p')));
      await tester.pumpAndSettle();
      expect(controller.state.includeSubfolderNotes, isFalse);
      expect(find.text('Course Syllabus'), findsOneWidget);
      expect(find.text('Lecture Notes'), findsNothing);

      // Expand parent and select child -> shows only child note.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-c')));
      await tester.pumpAndSettle();
      expect(find.text('Lecture Notes'), findsOneWidget);
      expect(find.text('Course Syllabus'), findsNothing);

      // Favorites, Recently Opened, and All Notes remain intact.
      await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
      await tester.pumpAndSettle();
      expect(find.text('Course Syllabus'), findsOneWidget);
      expect(find.text('Lecture Notes'), findsNothing);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.recentKey));
      await tester.pumpAndSettle();
      expect(find.text('Lecture Notes'), findsOneWidget);
      expect(find.text('Course Syllabus'), findsNothing);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.allNotesKey));
      await tester.pumpAndSettle();
      expect(find.text('Course Syllabus'), findsOneWidget);
      expect(find.text('Lecture Notes'), findsOneWidget);
    });

    testWidgets(
        '17. Unsaved editor changes are preserved when navigating to nested folder',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      final parent = await repo.createFolder(
        id: 'f-p',
        name: 'Research',
        sortOrder: 10,
      );
      await repo.createFolder(
        id: 'f-c',
        name: 'Drafts',
        parentId: parent.id,
        sortOrder: 0,
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-unsaved',
          title: 'Initial Nested Test Title',
          content: 'Body',
          folderId: BuiltInNoteFolderIds.general,
        ),
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(find.text('Initial Nested Test Title'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextField).last,
        'Saved Before Nested Folder Switch',
      );
      await tester.pump(const Duration(milliseconds: 50));

      // Expand parent without losing selection or edits, then select nested child.
      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-c')));
      await tester.pumpAndSettle();

      final persisted = await repo.getNoteById('n-unsaved');
      expect(persisted!.title, 'Saved Before Nested Folder Switch');
      expect(controller.state.selectedFolderId, 'f-c');
      await teardownTree(tester);
    });

    test('Pure flattenVisibleTree & deleted expanded folder reconciliation',
        () async {
      final d0 = await repo.createFolder(
        id: 'f-0',
        name: 'Root',
        sortOrder: 10,
      );
      final d1 = await repo.createFolder(
        id: 'f-1',
        name: 'Child',
        parentId: d0.id,
        sortOrder: 0,
      );
      await repo.createFolder(
        id: 'f-2',
        name: 'Grandchild',
        parentId: d1.id,
        sortOrder: 0,
      );
      await controller.loadNotes();

      // Grandchild hidden if parent d0 collapsed even if d1 is in set.
      final partial = NoteFolderTree.flattenVisibleTree(
        controller.state.folders,
        const <String>{'f-1'},
      );
      expect(partial.any((e) => e.folder.id == 'f-1'), isFalse);
      expect(partial.any((e) => e.folder.id == 'f-2'), isFalse);

      // Deleting an expanded folder prunes stale IDs cleanly.
      controller.selectFolderDestination('f-2');
      expect(controller.state.expandedFolderIds, containsAll(['f-0', 'f-1']));
      await controller.deleteNestedFolder('f-1');
      expect(controller.state.expandedFolderIds.contains('f-1'), isFalse);
      expect(controller.state.selectedFolderId, isNull);
    });
  });
}
