import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';

Future<void> _replaceAppFlowyBody(
  WidgetTester tester,
  String markdown,
) async {
  final editor = tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor));
  final editorState = editor.editorState;
  final nextDoc = DaywellAppFlowyMarkdownCodec.decode(markdown);
  final tx = editorState.transaction;
  for (final node in editorState.document.root.children.toList().reversed) {
    tx.deleteNode(node);
  }
  final nodes = nextDoc.root.children.toList();
  for (var i = 0; i < nodes.length; i++) {
    tx.insertNode(<int>[i], nodes[i]);
  }
  await editorState.apply(tx);
  await tester.pump();
}

class _Stage5NotesMemoryRepository implements INotesRepository {
  final Map<String, NoteEntity> store = <String, NoteEntity>{};

  void seed(NoteEntity note) {
    store[note.id] = note;
  }

  @override
  Future<NoteEntity> createNote(NoteEntity note) async {
    store[note.id] = note;
    return note;
  }

  @override
  Future<void> deleteNote(String id) async {
    store.remove(id);
  }

  @override
  Future<NoteEntity?> getNoteById(String id) async => store[id];

  @override
  Future<List<NoteEntity>> getNotes({
    String? category,
    String? projectId,
    String? goalId,
    String? linkedModule,
    String? linkedId,
    bool includeArchived = false,
    bool includeTrashed = false,
  }) async {
    return store.values.where((n) {
      if (!includeArchived && n.isArchived) return false;
      if (!includeTrashed && n.isTrashed) return false;
      return true;
    }).toList();
  }

  @override
  Future<List<NoteEntity>> getNotesByLink({
    required String linkedModule,
    required String linkedId,
    bool includeArchived = true,
    bool includeTrashed = false,
  }) async {
    return store.values
        .where(
          (n) =>
              n.linkedModule == linkedModule &&
              n.linkedId == linkedId &&
              (includeArchived || !n.isArchived) &&
              (includeTrashed || !n.isTrashed),
        )
        .toList();
  }

  @override
  Future<List<NoteEntity>> searchNotes(String query) async {
    return store.values
        .where((n) => !n.isTrashed && n.matchesQuery(query))
        .toList();
  }

  @override
  Future<NoteEntity> updateNote(NoteEntity note) async {
    store[note.id] = note;
    return note;
  }

  @override
  Future<int> clearLinksForTarget({
    required String linkedModule,
    required String linkedId,
  }) async {
    return 0;
  }
}

void main() {
  group(
      'Stage 5B — Flutter Notes Continuous Reading/Editing & UI Simplification',
      () {
    testWidgets(
      '1. Non-empty note opens directly in comfortable reading layout without manual Write/Preview tabs and supports interactive checklist toggle + inline edit + autosave',
      (WidgetTester tester) async {
        final repo = _Stage5NotesMemoryRepository();
        repo.seed(
          NoteEntity(
            id: 'note-5b-1',
            title: 'Morning Study',
            content: '## Reading\n- [ ] Chapter 4 notes\n\nCalm focus.',
            category: 'learning',
          ),
        );
        final controller = NotesController(repository: repo);
        addTearDown(controller.dispose);
        await controller.loadNotes();

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: NotesView(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Morning Study'));
        await tester.pumpAndSettle();

        // No manual Write / Preview tabs
        expect(find.text('Write'), findsNothing);
        expect(find.text('Preview'), findsNothing);

        // Opens directly in unified AppFlowy reading mode with checklist interactive right away
        expect(find.byType(DaywellAppFlowyNoteEditor), findsOneWidget);
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isFalse,
        );
        expect(find.byType(TextField), findsOneWidget);
        expect(find.text('Organize & link'), findsOneWidget);
        expect(find.text('Add Tag'), findsNothing);

        await tester.tap(find.byTooltip('Mark item complete'));
        await tester.pump();
        expect(find.text('Saving...'), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 650));
        await tester.pumpAndSettle();
        expect(find.text('Saved'), findsOneWidget);
        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(
            repo.store['note-5b-1']?.content,
          ),
          isTrue,
        );
        expect(
          NoteDocumentCodec.toMarkdown(repo.store['note-5b-1']?.content),
          '## Reading\n\n- [x] Chapter 4 notes\n\nCalm focus.',
        );

        // Enter inline editing smoothly via Edit text -> contextual toolbar appears
        await tester.tap(find.text('Edit text'));
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsOneWidget);
        expect(find.byType(AppFlowyEditor), findsOneWidget);
        expect(find.byTooltip('Bold'), findsOneWidget);
        expect(find.text('Finish editing'), findsOneWidget);

        // Append text and verify autosave + return to reading layout preserves edits
        await _replaceAppFlowyBody(
          tester,
          '## Reading\n\n- [x] Chapter 4 notes\n\nCalm focus and summary.',
        );
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Finish editing'));
        await tester.pumpAndSettle();
        expect(find.byType(DaywellAppFlowyNoteEditor), findsOneWidget);
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isFalse,
        );
        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(
            repo.store['note-5b-1']?.content,
          ),
          isTrue,
        );
        expect(
          NoteDocumentCodec.toMarkdown(repo.store['note-5b-1']?.content),
          '## Reading\n\n- [x] Chapter 4 notes\n\nCalm focus and summary.',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. New note opens immediately ready to type and Organize & link progressively reveals folder/tag controls',
      (WidgetTester tester) async {
        final repo = _Stage5NotesMemoryRepository();
        final controller = NotesController(repository: repo);
        addTearDown(controller.dispose);
        await controller.loadNotes();

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.dark,
            home: NotesView(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('New Note'));
        await tester.pumpAndSettle();

        expect(find.byType(TextField), findsOneWidget);
        expect(find.byType(AppFlowyEditor), findsOneWidget);
        expect(find.text('Finish editing'), findsOneWidget);
        expect(find.text('Add Tag'), findsNothing);

        await tester.tap(find.text('Organize & link'));
        await tester.pumpAndSettle();
        expect(find.text('New folder'), findsOneWidget);
        expect(find.text('Add Tag'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. Disposing editor before 600ms autosave debounce expires still flushes pending edits without silent loss',
      (WidgetTester tester) async {
        final repo = _Stage5NotesMemoryRepository();
        repo.seed(
          NoteEntity(
            id: 'note-5b-dispose',
            title: 'Draft Note',
            content: 'Initial line',
            category: 'general',
          ),
        );
        final controller = NotesController(repository: repo);
        addTearDown(controller.dispose);
        await controller.loadNotes();

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: NotesView(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Draft Note'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit text'));
        await tester.pumpAndSettle();

        await _replaceAppFlowyBody(
          tester,
          'Initial line\n\nPending edit before exit',
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Saving...'), findsOneWidget);

        // Unmount NotesView before the 600ms debounce fires.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(
            repo.store['note-5b-dispose']?.content,
          ),
          isTrue,
        );
        expect(
          NoteDocumentCodec.toMarkdown(
            repo.store['note-5b-dispose']?.content,
          ),
          'Initial line\n\nPending edit before exit',
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
