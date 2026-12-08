import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_folder_models.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';

import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.1 — Workspace Navigation Layout and Quick Access', () {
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

    testWidgets('1. Quick Access displays all three destinations',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      await controller.loadNotes();
      await pumpNotesView(tester);

      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
      expect(find.text('QUICK ACCESS'), findsOneWidget);
      expect(find.text('FOLDERS'), findsOneWidget);
      expect(find.byKey(NotesWorkspaceNavPanel.allNotesKey), findsOneWidget);
      expect(find.byKey(NotesWorkspaceNavPanel.favoritesKey), findsOneWidget);
      expect(find.byKey(NotesWorkspaceNavPanel.recentKey), findsOneWidget);
      expect(find.text('All Notes'), findsOneWidget);
      expect(find.text('Favorites'), findsOneWidget);
      expect(find.text('Recently Opened'), findsOneWidget);
    });

    testWidgets('2. All Notes clears conflicting folder and category filters',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final work = await repo.createFolder(id: 'f-work', name: 'Work');
      await repo.createNote(
        NoteEntity(
          id: 'n-work',
          title: 'Work Spec',
          content: 'Spec body',
          category: 'general',
          folderId: work.id,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-gen',
          title: 'General Idea',
          content: 'Idea body',
          category: 'general',
          folderId: BuiltInNoteFolderIds.general,
        ),
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-work')),
      );
      await tester.pumpAndSettle();
      expect(controller.state.selectedFolderId, 'f-work');
      expect(find.text('Work Spec'), findsOneWidget);
      expect(find.text('General Idea'), findsNothing);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.allNotesKey));
      await tester.pumpAndSettle();
      expect(controller.state.selectedFolderId, isNull);
      expect(controller.state.sectionFilter, 'active');
      expect(controller.state.categoryFilter, 'all');
      expect(find.text('Work Spec'), findsOneWidget);
      expect(find.text('General Idea'), findsOneWidget);
    });

    testWidgets('3. Favorites displays only favorite active notes',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      await repo.createNote(
        NoteEntity(
          id: 'n-fav',
          title: 'Starred Note',
          content: 'Fav body',
          isFavorite: true,
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-plain',
          title: 'Regular Note',
          content: 'Plain body',
          isFavorite: false,
        ),
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
      await tester.pumpAndSettle();

      expect(controller.state.sectionFilter, 'favorites');
      expect(find.text('Starred Note'), findsOneWidget);
      expect(find.text('Regular Note'), findsNothing);
    });

    testWidgets('4. Recently Opened displays notes in exact stored open order',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      await repo.createNote(
        NoteEntity(
          id: 'n-a',
          title: 'Alpha First',
          content: 'A',
          updatedAt: DateTime.utc(2026, 1, 1),
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-b',
          title: 'Beta Second',
          content: 'B',
          updatedAt: DateTime.utc(2026, 6, 1),
        ),
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-c',
          title: 'Gamma Third',
          content: 'C',
          updatedAt: DateTime.utc(2026, 3, 1),
        ),
      );
      await controller.loadNotes();
      await controller.recordNoteOpened('n-b');
      await controller.recordNoteOpened('n-c');
      await controller.recordNoteOpened('n-a');
      await pumpNotesView(tester);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.recentKey));
      await tester.pumpAndSettle();

      expect(
        controller.state.filteredNotes.map((n) => n.id),
        ['n-a', 'n-c', 'n-b'],
      );
      final yAlpha = tester.getTopLeft(find.text('Alpha First')).dy;
      final yGamma = tester.getTopLeft(find.text('Gamma Third')).dy;
      final yBeta = tester.getTopLeft(find.text('Beta Second')).dy;
      expect(yAlpha, lessThan(yGamma));
      expect(yGamma, lessThan(yBeta));
    });

    testWidgets('5. Switching destinations updates visible note list cleanly',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      await repo.createNote(
        NoteEntity(
          id: 'n-1',
          title: 'Fav Only',
          content: 'A',
          isFavorite: true,
        ),
      );
      await repo.createNote(
        NoteEntity(id: 'n-2', title: 'Recent Only', content: 'B'),
      );
      await controller.loadNotes();
      await controller.recordNoteOpened('n-2');
      await pumpNotesView(tester);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
      await tester.pumpAndSettle();
      expect(find.text('Fav Only'), findsOneWidget);
      expect(find.text('Recent Only'), findsNothing);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.recentKey));
      await tester.pumpAndSettle();
      expect(find.text('Recent Only'), findsOneWidget);
      expect(find.text('Fav Only'), findsNothing);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.allNotesKey));
      await tester.pumpAndSettle();
      expect(find.text('Fav Only'), findsOneWidget);
      expect(find.text('Recent Only'), findsOneWidget);
    });

    testWidgets('6. Switching destinations flushes and preserves unsaved edits',
        (tester) async {
      await setViewport(tester, const Size(1280, 800));
      await repo.createNote(
        NoteEntity(
          id: 'n-edit',
          title: 'Initial Title',
          content: 'Body text',
          category: 'general',
        ),
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(find.text('Initial Title'));
      await tester.pumpAndSettle();

      // Edit title without waiting for debounce timer.
      final titleField = find.byType(TextField).last;
      await tester.enterText(titleField, 'Updated Before Nav Switch');
      await tester.pump(const Duration(milliseconds: 50));

      // Switch Quick Access destination immediately.
      await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
      await tester.pumpAndSettle();

      final persisted = await repo.getNoteById('n-edit');
      expect(persisted!.title, 'Updated Before Nav Switch');
      await teardownTree(tester);
    });

    testWidgets('7. Mobile navigation opens and closes via drawer controls',
        (tester) async {
      await setViewport(tester, const Size(360, 780));
      await controller.loadNotes();
      await pumpNotesView(tester);

      // Drawer is closed by default on phones (<600dp).
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
      expect(find.byKey(NotesWorkspaceNavPanel.closeButtonKey), findsOneWidget);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.closeButtonKey));
      await tester.pumpAndSettle();
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
    });

    testWidgets('8. Selecting a mobile destination closes the drawer',
        (tester) async {
      await setViewport(tester, const Size(360, 780));
      await repo.createNote(
        NoteEntity(
          id: 'n-fav',
          title: 'Mobile Favorite',
          content: 'Fav',
          isFavorite: true,
        ),
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(
        find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
      await tester.pumpAndSettle();

      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
      expect(controller.state.sectionFilter, 'favorites');
      expect(find.text('Mobile Favorite'), findsOneWidget);
    });

    testWidgets('9. Wide layout displays inline sidebar at ~248dp width',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      await controller.loadNotes();
      await pumpNotesView(tester);

      final panelFinder = find.byKey(NotesWorkspaceNavPanel.panelKey);
      expect(panelFinder, findsOneWidget);
      final width = tester.getSize(panelFinder).width;
      expect(width, greaterThanOrEqualTo(240.0));
      expect(width, lessThanOrEqualTo(260.0));
    });

    testWidgets('10. Wide sidebar collapses and expands on toggle tap',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      await controller.loadNotes();
      await pumpNotesView(tester);

      final toggle = find.byKey(const ValueKey<String>('notes_nav_toggle_btn'));
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsOneWidget);
    });

    testWidgets('11. Navigation state stays consistent after folder selection',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      final parent = await repo.createFolder(id: 'f-p', name: 'Projects');
      final child = await repo.createFolder(
        id: 'f-c',
        name: 'Android',
        parentId: parent.id,
      );
      await repo.createNote(
        NoteEntity(
          id: 'n-android',
          title: 'Compose Notes',
          content: 'Body',
          folderId: child.id,
        ),
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
      await tester.pumpAndSettle();
      expect(controller.state.sectionFilter, 'favorites');

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderToggleKey('f-p')),
      );
      await tester.pumpAndSettle();
      expect(controller.state.sectionFilter, 'favorites');

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-c')));
      await tester.pumpAndSettle();
      expect(controller.state.selectedFolderId, 'f-c');
      expect(controller.state.sectionFilter, 'active');
      expect(find.text('Compose Notes'), findsOneWidget);
    });

    testWidgets('12. Empty states show appropriate messages per destination',
        (tester) async {
      await setViewport(tester, const Size(1024, 768));
      await repo.createFolder(id: 'f-empty', name: 'Quiet Folder');
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
      await tester.pumpAndSettle();
      expect(find.text('No favorite notes yet'), findsOneWidget);

      await tester.tap(find.byKey(NotesWorkspaceNavPanel.recentKey));
      await tester.pumpAndSettle();
      expect(find.text('No recently opened notes yet'), findsOneWidget);

      await tester.tap(
        find.byKey(NotesWorkspaceNavPanel.folderItemKey('f-empty')),
      );
      await tester.pumpAndSettle();
      expect(find.text('No notes in Quiet Folder'), findsOneWidget);
    });

    testWidgets('13. Mobile note editor navigation & back remain intact',
        (tester) async {
      await setViewport(tester, const Size(360, 780));
      await repo.createNote(
        NoteEntity(
          id: 'n-mob',
          title: 'Full Width Note',
          content: 'Mobile body',
        ),
      );
      await controller.loadNotes();
      await pumpNotesView(tester);

      await tester.tap(find.text('Full Width Note'));
      await tester.pumpAndSettle();

      // Editor route opens full width (360dp) without sidebar consuming width.
      expect(find.byKey(NotesWorkspaceNavPanel.panelKey), findsNothing);
      final editorScaffoldWidth =
          tester.getSize(find.byType(Scaffold).last).width;
      expect(editorScaffoldWidth, 360.0);

      // Recorded into Stage 3D.1 Recently Opened history automatically.
      expect(controller.state.recentlyOpenedNoteIds, ['n-mob']);

      // Back returns cleanly to NotesView.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(NotesView), findsOneWidget);
      await teardownTree(tester);
    });

    testWidgets('14. Navigation rows and toggle satisfy 48dp touch targets',
        (tester) async {
      await setViewport(tester, const Size(360, 780));
      await controller.loadNotes();
      await pumpNotesView(tester);

      final toggleSize = tester.getSize(
        find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
      );
      expect(toggleSize.width, greaterThanOrEqualTo(48.0));
      expect(toggleSize.height, greaterThanOrEqualTo(48.0));

      await tester.tap(
        find.byKey(const ValueKey<String>('notes_nav_toggle_btn')),
      );
      await tester.pumpAndSettle();

      for (final key in [
        NotesWorkspaceNavPanel.closeButtonKey,
        NotesWorkspaceNavPanel.allNotesKey,
        NotesWorkspaceNavPanel.favoritesKey,
        NotesWorkspaceNavPanel.recentKey,
        NotesWorkspaceNavPanel.folderItemKey(BuiltInNoteFolderIds.general),
      ]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.height, greaterThanOrEqualTo(48.0));
      }
    });
  });
}
