import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/legacy_notes_repository_stub.dart';
import 'support/notes_folder_test_harness.dart';
import 'support/sqlite_test_helper.dart';

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.4.3B-1 — Workspace Filter Clarity & Sidebar Creation', () {
    testWidgets(
      '1, 2, 4 & 5. Folder repository hides duplicate legacy category & New Folder chips while preserving search, section filters, Filters, and sidebar nested folder creation',
      (WidgetTester tester) => withNotesWidgetFixture(tester, (f) async {
        await setNotesViewport(tester, const Size(1280, 800));
        await f.repo.createNote(
          NoteEntity(
            id: 'n-filter-1',
            title: 'Architecture Checklist',
            content: NoteDocumentCodec.fromMarkdown('Layer review'),
            folderId: BuiltInNoteFolderIds.reference,
            tags: const <String>['arch'],
          ),
        );
        await f.controller.loadNotes();
        await f.pumpNotesView(tester);

        // Legacy category filter-chip row & ActionChip('New Folder') hidden.
        expect(find.widgetWithText(FilterChip, 'All Folders'), findsNothing);
        expect(find.widgetWithText(FilterChip, 'Reflection'), findsNothing);
        expect(find.widgetWithText(FilterChip, 'Reference'), findsNothing);
        expect(find.widgetWithText(FilterChip, 'Learning'), findsNothing);
        expect(find.widgetWithText(FilterChip, 'General'), findsNothing);
        expect(find.widgetWithText(ActionChip, 'New Folder'), findsNothing);

        // Search, section filters, and Filters chip remain available.
        expect(find.byType(DaywellSearchField), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Pinned Notes'), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Archive'), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Trash'), findsOneWidget);
        final filtersChip = find.widgetWithText(FilterChip, 'Filters');
        expect(filtersChip, findsOneWidget);

        await tester.tap(filtersChip);
        await settleNotesUi(tester);
        expect(find.text('All Tags'), findsOneWidget);
        expect(find.text('Updated 7d'), findsOneWidget);

        // Sidebar New Folder button still creates a real nested folder.
        await tester.tap(find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey));
        await settleNotesUi(tester);
        await tester.enterText(find.byType(DaywellTextField), 'Research Lab');
        await tester.tap(find.text('Create'));
        await settleNotesUi(tester);

        final folders = await f.repo.getFolders();
        final hasResearchLab = folders.any(
          (NoteFolderEntity item) => item.name == 'Research Lab',
        );
        expect(hasResearchLab, isTrue);
      }),
    );

    testWidgets(
      '3. Legacy category chips, legacy New Folder workflow, and rename/delete controls remain intact when folderRepository is absent',
      (WidgetTester tester) async {
        await setNotesViewport(tester, const Size(390, 844));
        final legacyRepo = LegacyInMemoryNotesRepository();
        legacyRepo.seed(
          NoteEntity(
            id: 'legacy-1',
            title: 'Legacy Reflection',
            content: 'Legacy body',
            category: 'reflection',
          ),
        );
        final legacyController = NotesController(repository: legacyRepo);
        addTearDown(legacyController.dispose);
        await legacyController.loadNotes();

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: NotesView(controller: legacyController),
          ),
        );
        await settleNotesUi(tester);

        expect(find.widgetWithText(FilterChip, 'All Folders'), findsOneWidget);
        expect(find.widgetWithText(FilterChip, 'Reflection'), findsOneWidget);
        final newFolderChip = find.widgetWithText(ActionChip, 'New Folder');
        expect(newFolderChip, findsOneWidget);

        await tester.ensureVisible(newFolderChip);
        await settleNotesUi(tester);
        await tester.tap(newFolderChip);
        await settleNotesUi(tester);
        await tester.enterText(find.byType(DaywellTextField), 'Field Notes');
        await tester.tap(find.text('Create'));
        await settleNotesUi(tester);

        expect(legacyController.state.categoryFilter, 'field notes');
        expect(find.text('Folder: Field Notes'), findsOneWidget);
        expect(find.widgetWithText(DaywellButton, 'Rename'), findsOneWidget);
        expect(
          find.widgetWithText(DaywellButton, 'Delete Folder'),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 120));
      },
    );
  });
}
