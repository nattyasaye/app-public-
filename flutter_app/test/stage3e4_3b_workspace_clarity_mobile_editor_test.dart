import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_contracts.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/domain/notes/note_folder_models.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

class _LegacyInMemoryNotesRepository implements INotesRepository {
  final Map<String, NoteEntity> store = <String, NoteEntity>{};
  final Set<String> customFolders = <String>{};

  void seed(NoteEntity note) {
    store[note.id] = note;
  }

  @override
  Future<NoteEntity> createNote(NoteEntity note) async {
    store[note.id] = note;
    return note;
  }

  @override
  Future<NoteEntity?> getNoteById(String id) async => store[id];

  @override
  Future<List<NoteEntity>> getAllNotes() async => store.values.toList();

  @override
  Future<List<NoteEntity>> getNotes({bool includeArchived = false}) async {
    return store.values.where((NoteEntity n) {
      if (n.isTrashed) return false;
      if (!includeArchived && n.isArchived) return false;
      return true;
    }).toList();
  }

  @override
  Future<List<NoteEntity>> getNotesForTask(String taskId) async => store.values
      .where(
        (NoteEntity n) =>
            !n.isTrashed &&
            n.linkedModule == NoteEntity.taskLinkModule &&
            n.linkedId == taskId,
      )
      .toList();

  @override
  Future<List<NoteEntity>> getNotesForProject(String projectId) async =>
      store.values
          .where((NoteEntity n) => !n.isTrashed && n.projectId == projectId)
          .toList();

  @override
  Future<void> updateNote(NoteEntity note) async {
    store[note.id] = note;
  }

  @override
  Future<void> deleteNote(String id) async {
    final existing = store[id];
    if (existing != null) {
      store[id] = existing.copyWith(isTrashed: true, isPinned: false);
    }
  }

  @override
  Future<void> restoreNote(String id) async {
    final existing = store[id];
    if (existing != null) {
      store[id] = existing.copyWith(isTrashed: false);
    }
  }

  @override
  Future<void> permanentlyDeleteNote(String id) async {
    store.remove(id);
  }

  @override
  Future<void> emptyTrash() async {
    store.removeWhere((_, NoteEntity n) => n.isTrashed);
  }

  @override
  Future<List<String>> loadCustomFolders() async =>
      customFolders.toList()..sort();

  @override
  Future<void> saveCustomFolders(List<String> folders) async {
    customFolders
      ..clear()
      ..addAll(folders);
  }
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage 3E.4.3B — Workspace Clarity & Mobile Editor Parity', () {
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

    Future<void> pumpNotesView(
      WidgetTester tester, {
      NotesController? customController,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.light,
          home: NotesView(controller: customController ?? controller),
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
        saveRecentOpenedIds: (List<String> ids) async {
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
      '1, 2, 4 & 5. Folder repository hides duplicate legacy category & New Folder chips while preserving search, section filters, Filters, and sidebar nested folder creation',
      (tester) async {
        await setViewport(tester, const Size(1280, 800));
        await repo.createNote(
          NoteEntity(
            id: 'n-filter-1',
            title: 'Architecture Checklist',
            content: NoteDocumentCodec.fromMarkdown('Layer review'),
            folderId: BuiltInNoteFolderIds.reference,
            tags: const <String>['arch'],
          ),
        );
        await controller.loadNotes();
        await pumpNotesView(tester);

        // Legacy category filter-chip row & legacy master ActionChip('New Folder') hidden.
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
        await tester.pumpAndSettle();
        expect(find.text('All Tags'), findsOneWidget);
        expect(find.text('Updated 7d'), findsOneWidget);

        // Sidebar New Folder button still creates a real nested folder.
        await tester.tap(find.byKey(NotesWorkspaceNavPanel.newFolderButtonKey));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(DaywellTextField), 'Research Lab');
        await tester.tap(find.text('Create'));
        await tester.pumpAndSettle();

        final folders = await repo.getFolders();
        expect(
          folders.any((NoteFolderEntity f) => f.name == 'Research Lab'),
          isTrue,
        );
        await teardownTree(tester);
      },
    );

    testWidgets(
      '3. Legacy category chips, legacy New Folder workflow, and rename/delete controls remain intact when folderRepository is absent',
      (tester) async {
        await setViewport(tester, const Size(390, 844));
        final legacyRepo = _LegacyInMemoryNotesRepository();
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

        await pumpNotesView(tester, customController: legacyController);

        expect(find.widgetWithText(FilterChip, 'All Folders'), findsOneWidget);
        expect(find.widgetWithText(FilterChip, 'Reflection'), findsOneWidget);
        final newFolderChip = find.widgetWithText(ActionChip, 'New Folder');
        expect(newFolderChip, findsOneWidget);

        await tester.ensureVisible(newFolderChip);
        await tester.tap(newFolderChip);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(DaywellTextField), 'Field Notes');
        await tester.tap(find.text('Create'));
        await tester.pumpAndSettle();

        expect(legacyController.state.categoryFilter, 'field notes');
        expect(find.text('Folder: Field Notes'), findsOneWidget);
        expect(find.widgetWithText(DaywellButton, 'Rename'), findsOneWidget);
        expect(
          find.widgetWithText(DaywellButton, 'Delete Folder'),
          findsOneWidget,
        );
        await teardownTree(tester);
      },
    );

    testWidgets(
      '6, 7, 8, 9 & 10. Editor folder chip is >=48dp interactive, shows nested folder path, opens picker without mutating, moves saved note, and leaves note unchanged on cancel',
      (tester) async {
        await setViewport(tester, const Size(390, 844));
        final work = await repo.createFolder(
          id: 'f-work',
          name: 'Work',
          sortOrder: 10,
        );
        final eng = await repo.createFolder(
          id: 'f-eng',
          name: 'Engineering',
          parentId: work.id,
          sortOrder: 0,
        );
        final specs = await repo.createFolder(
          id: 'f-specs',
          name: 'Specs',
          parentId: eng.id,
          sortOrder: 0,
        );
        final personal = await repo.createFolder(
          id: 'f-personal',
          name: 'Personal',
          sortOrder: 20,
        );
        final personalSpecs = await repo.createFolder(
          id: 'f-personal-specs',
          name: 'Specs',
          parentId: personal.id,
          sortOrder: 0,
        );
        await repo.createNote(
          NoteEntity(
            id: 'n-nested-edit',
            title: 'Protocol Draft',
            content: NoteDocumentCodec.fromMarkdown('Detailed protocol'),
            folderId: specs.id,
          ),
        );
        await controller.loadNotes();
        await pumpNotesView(tester);

        await tester.tap(find.text('Protocol Draft'));
        await tester.pumpAndSettle();

        final folderChip = find.byKey(NotesView.noteEditorFolderChipKey);
        expect(folderChip, findsOneWidget);
        expect(tester.getSize(folderChip).height, greaterThanOrEqualTo(48.0));
        expect(tester.getSize(folderChip).width, greaterThanOrEqualTo(48.0));
        // Parent path context distinguishes Work / Engineering / Specs from Personal / Specs.
        expect(find.text('Work / Engineering / Specs'), findsOneWidget);

        // Opening and canceling leaves folderId unchanged.
        await tester.tap(folderChip);
        await tester.pumpAndSettle();
        expect(find.byKey(NotesView.noteMoveSheetKey), findsOneWidget);
        expect((await repo.getNoteById('n-nested-edit'))?.folderId, specs.id);

        await tester.tap(find.byKey(NotesView.noteMoveCancelKey));
        await tester.pumpAndSettle();
        expect(find.byKey(NotesView.noteMoveSheetKey), findsNothing);
        expect((await repo.getNoteById('n-nested-edit'))?.folderId, specs.id);

        // Re-open, pick Personal / Specs, and confirm move.
        await tester.tap(folderChip);
        await tester.pumpAndSettle();
        final destOpt = find.byKey(
          NotesView.noteMoveOptionKey(personalSpecs.id),
        );
        await tester.ensureVisible(destOpt);
        await tester.tap(destOpt);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
        await tester.pumpAndSettle();

        expect(
          (await repo.getNoteById('n-nested-edit'))?.folderId,
          personalSpecs.id,
        );
        expect(find.text('Personal / Specs'), findsOneWidget);
        await teardownTree(tester);
      },
    );

    testWidgets(
      '11, 12 & 13. Unsaved blank draft can choose initial folder without premature save or duplicate notes, preserves default folder, and persists chosen folder on first normal save',
      (tester) async {
        await setViewport(tester, const Size(1280, 800));
        final defaultFolder = await repo.createFolder(
          id: 'f-draft-default',
          name: 'Inbox Drafts',
          sortOrder: 10,
        );
        final targetFolder = await repo.createFolder(
          id: 'f-draft-target',
          name: 'Archive Prep',
          sortOrder: 20,
        );
        await controller.loadNotes();
        controller.selectFolderDestination(defaultFolder.id);
        await pumpNotesView(tester);

        await tester.tap(find.text('New Note'));
        await tester.pumpAndSettle();

        final folderChip = find.byKey(NotesView.noteEditorFolderChipKey);
        expect(folderChip, findsOneWidget);
        expect(find.text('Inbox Drafts'), findsAtLeastNWidgets(1));

        // Open draft picker: default folder is pre-marked Current and note is not saved yet.
        await tester.tap(folderChip);
        await tester.pumpAndSettle();
        expect(find.byKey(NotesView.noteMoveDialogKey), findsOneWidget);
        expect(find.text('Current location: Inbox Drafts'), findsOneWidget);
        expect((await repo.getAllNotes()), isEmpty);

        // Select target folder and confirm. Still zero notes persisted until content is entered.
        final targetOpt =
            find.byKey(NotesView.noteMoveOptionKey(targetFolder.id));
        await tester.ensureVisible(targetOpt);
        await tester.tap(targetOpt);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(NotesView.noteMoveSubmitKey));
        await tester.pumpAndSettle();

        expect(find.byKey(NotesView.noteMoveDialogKey), findsNothing);
        expect((await repo.getAllNotes()), isEmpty);
        expect(
          find.descendant(
            of: folderChip,
            matching: find.text('Archive Prep'),
          ),
          findsOneWidget,
        );

        // Enter title and allow normal debounced autosave -> single note persisted in chosen folder.
        await tester.enterText(
          editorTitleFieldFinder(),
          'Draft With Chosen Folder',
        );
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pumpAndSettle();

        final allSaved = await repo.getAllNotes();
        expect(allSaved.length, 1);
        expect(allSaved.first.title, 'Draft With Chosen Folder');
        expect(allSaved.first.folderId, targetFolder.id);
        await teardownTree(tester);
      },
    );

    testWidgets(
      '14. Editor keeps legacy DropdownButton folder selector when folderRepository is absent',
      (tester) async {
        await setViewport(tester, const Size(390, 844));
        final legacyRepo = _LegacyInMemoryNotesRepository();
        legacyRepo.seed(
          NoteEntity(
            id: 'legacy-editor-note',
            title: 'Legacy Editor Note',
            content: 'Body',
            category: 'general',
          ),
        );
        final legacyController = NotesController(repository: legacyRepo);
        addTearDown(legacyController.dispose);
        await legacyController.loadNotes();

        await pumpNotesView(tester, customController: legacyController);
        await tester.tap(find.text('Legacy Editor Note'));
        await tester.pumpAndSettle();

        expect(find.byKey(NotesView.noteEditorFolderChipKey), findsNothing);
        expect(find.byType(DropdownButton<String>), findsOneWidget);
        await teardownTree(tester);
      },
    );

    testWidgets(
      '15, 16, 17, 18, 19, 20 & 21. Narrow editor exposes Archive/Unarchive and Move to Trash (with confirmation, route stay/close, and draft exclusion) while keeping Move to Folder',
      (tester) async {
        await setViewport(tester, const Size(390, 844));
        await repo.createNote(
          NoteEntity(
            id: 'n-narrow-life',
            title: 'Mobile Lifecycle Note',
            content: NoteDocumentCodec.fromMarkdown('Mobile body'),
            folderId: BuiltInNoteFolderIds.general,
          ),
        );
        await controller.loadNotes();
        await pumpNotesView(tester);

        // 20. Unsaved blank draft does not expose saved-note lifecycle overflow actions.
        await tester.tap(find.text('New Note'));
        await tester.pumpAndSettle();
        expect(find.byKey(NotesView.noteEditorOverflowMenuKey), findsNothing);
        expect(find.byKey(NotesView.noteEditorArchiveActionKey), findsNothing);
        expect(find.byKey(NotesView.noteEditorTrashActionKey), findsNothing);

        // Pop blank draft back to list.
        await tester.pageBack();
        await tester.pumpAndSettle();

        // Open saved active note on mobile.
        await tester.tap(find.text('Mobile Lifecycle Note'));
        await tester.pumpAndSettle();

        // 15, 17 & 21. Active saved note shows Move to Folder, Archive note, and Move to Trash.
        await tester.tap(find.byKey(NotesView.noteEditorOverflowMenuKey));
        await tester.pumpAndSettle();
        expect(
          find.byKey(NotesView.noteEditorMoveToFolderActionKey),
          findsOneWidget,
        );
        expect(
          find.byKey(NotesView.noteEditorArchiveActionKey),
          findsOneWidget,
        );
        expect(find.text('Archive note'), findsOneWidget);
        expect(find.byKey(NotesView.noteEditorTrashActionKey), findsOneWidget);
        expect(find.text('Move to Trash'), findsOneWidget);

        // Archive note -> updates state and keeps narrow editor route open.
        await tester.tap(find.byKey(NotesView.noteEditorArchiveActionKey));
        await tester.pumpAndSettle();
        expect((await repo.getNoteById('n-narrow-life'))?.isArchived, isTrue);
        expect(editorTitleFieldFinder(), findsOneWidget);
        expect(find.text('Archived'), findsOneWidget);

        // 16. Archived saved note exposes Unarchive note and Move to Trash (not Move to Folder).
        await tester.tap(find.byKey(NotesView.noteEditorOverflowMenuKey));
        await tester.pumpAndSettle();
        expect(
          find.byKey(NotesView.noteEditorMoveToFolderActionKey),
          findsNothing,
        );
        expect(find.text('Unarchive note'), findsOneWidget);
        expect(find.text('Move to Trash'), findsOneWidget);

        await tester.tap(find.byKey(NotesView.noteEditorArchiveActionKey));
        await tester.pumpAndSettle();
        expect((await repo.getNoteById('n-narrow-life'))?.isArchived, isFalse);
        expect(editorTitleFieldFinder(), findsOneWidget);

        // 18. Trash confirmation cancellation leaves note unchanged and editor open.
        await tester.tap(find.byKey(NotesView.noteEditorOverflowMenuKey));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(NotesView.noteEditorTrashActionKey));
        await tester.pumpAndSettle();
        expect(find.byType(DaywellConfirmationDialog), findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byType(DaywellConfirmationDialog),
            matching: find.widgetWithText(DaywellButton, 'Cancel'),
          ),
        );
        await tester.pumpAndSettle();
        expect((await repo.getNoteById('n-narrow-life'))?.isTrashed, isFalse);
        expect(editorTitleFieldFinder(), findsOneWidget);

        // 19. Confirming Trash trashes note and closes narrow editor route back to list.
        await tester.tap(find.byKey(NotesView.noteEditorOverflowMenuKey));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(NotesView.noteEditorTrashActionKey));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(DaywellConfirmationDialog),
            matching: find.widgetWithText(DaywellButton, 'Move to Trash'),
          ),
        );
        await tester.pumpAndSettle();

        expect((await repo.getNoteById('n-narrow-life'))?.isTrashed, isTrue);
        expect(editorTitleFieldFinder(), findsNothing);
        expect(find.text('Notes & Knowledge'), findsOneWidget);
        await teardownTree(tester);
      },
    );

    testWidgets(
      '22. Wide embedded editor retains direct Archive/Trash icon buttons and Move to Folder-only overflow menu',
      (tester) async {
        await setViewport(tester, const Size(1280, 800));
        await repo.createNote(
          NoteEntity(
            id: 'n-wide-unchanged',
            title: 'Wide Actions Check',
            content: NoteDocumentCodec.fromMarkdown('Wide body'),
            folderId: BuiltInNoteFolderIds.general,
          ),
        );
        await controller.loadNotes();
        await pumpNotesView(tester);

        await tester.tap(find.text('Wide Actions Check'));
        await tester.pumpAndSettle();

        expect(find.byTooltip('Archive note'), findsOneWidget);
        expect(find.byTooltip('Move to Trash'), findsOneWidget);

        await tester.tap(find.byKey(NotesView.noteEditorOverflowMenuKey));
        await tester.pumpAndSettle();
        expect(
          find.byKey(NotesView.noteEditorMoveToFolderActionKey),
          findsOneWidget,
        );
        expect(find.byKey(NotesView.noteEditorArchiveActionKey), findsNothing);
        expect(find.byKey(NotesView.noteEditorTrashActionKey), findsNothing);
        await teardownTree(tester);
      },
    );
  });
}
