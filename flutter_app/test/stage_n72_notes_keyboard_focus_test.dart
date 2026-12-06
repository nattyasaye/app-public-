import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/notes/note_contracts.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_notes_formatting_toolbar.dart';

class _N72InMemoryNotesRepository implements INotesRepository {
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
    return store.values.where((NoteEntity n) {
      if (!includeArchived && n.isArchived) return false;
      if (!includeTrashed && n.isTrashed) return false;
      if (category != null &&
          category != 'all' &&
          n.category != NoteEntity.normalizeCategory(category)) {
        return false;
      }
      if (projectId != null && n.projectId != projectId) return false;
      if (linkedModule != null && n.linkedModule != linkedModule) return false;
      if (linkedId != null && n.linkedId != linkedId) return false;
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
          (NoteEntity n) =>
              n.linkedModule == linkedModule &&
              n.linkedId == linkedId &&
              (includeArchived || !n.isArchived) &&
              (includeTrashed || !n.isTrashed),
        )
        .toList();
  }

  @override
  Future<int> clearLinksForTarget({
    required String linkedModule,
    required String linkedId,
  }) async =>
      0;

  @override
  Future<List<NoteEntity>> searchNotes(String query) async {
    return store.values
        .where((NoteEntity n) => !n.isTrashed && n.matchesQuery(query))
        .toList();
  }

  @override
  Future<NoteEntity> updateNote(NoteEntity note) async {
    store[note.id] = note;
    return note;
  }
}

bool _editorHasFocus(WidgetTester tester) {
  final primary = FocusManager.instance.primaryFocus;
  if (primary == null) return false;
  final editorFinder = find.byType(AppFlowyEditor);
  if (editorFinder.evaluate().isEmpty) return false;
  final editorElement = tester.element(editorFinder);
  final focusScope = FocusScope.of(editorElement);
  return focusScope.hasFocus;
}

void main() {
  group('Stage N7.2 — AppFlowy Keyboard, Focus & Editing Reliability', () {
    testWidgets(
      '1. Tapping existing note body text enters edit mode, focuses editor, and opens keyboard; Read mode retains no active editable focus',
      (WidgetTester tester) async {
        final repo = _N72InMemoryNotesRepository()
          ..seed(
            NoteEntity(
              id: 'n-read-tap',
              title: 'Existing Note',
              content: NoteDocumentCodec.fromMarkdown(
                '# Section Heading\n\nTap this body paragraph to edit.\n\n- [ ] Task item',
              ),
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

        await tester.tap(find.text('Existing Note'));
        await tester.pumpAndSettle();

        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isFalse,
        );
        expect(_editorHasFocus(tester), isFalse);
        expect(tester.testTextInput.hasAnyClients, isFalse);

        // Tap plain body paragraph directly in Read mode
        await tester.tap(
          find.textContaining(
            'Tap this body paragraph to edit.',
            findRichText: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isTrue,
        );
        expect(find.byType(DaywellNotesFormattingToolbar), findsOneWidget);
        expect(_editorHasFocus(tester), isTrue);
        expect(tester.testTextInput.hasAnyClients, isTrue);
        expect(tester.testTextInput.isVisible, isTrue);

        // Return to Read mode via Finish editing -> no active editable focus target
        await tester.tap(find.text('Finish editing'));
        await tester.pumpAndSettle();

        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isFalse,
        );
        expect(_editorHasFocus(tester), isFalse);
        expect(tester.testTextInput.isVisible, isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. Tapping blank writing surface on empty note focuses editor, places selection, and accepts typing; dismissing keyboard and re-tapping restores keyboard without exiting note',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 820));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _N72InMemoryNotesRepository()
          ..seed(
            NoteEntity(
              id: 'n-empty',
              title: 'Blank Surface Note',
              content: '',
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

        await tester.tap(find.text('Blank Surface Note'));
        await tester.pumpAndSettle();

        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isTrue,
        );
        final editorBox = tester.getRect(find.byType(DaywellAppFlowyNoteEditor));
        // Tap blank area near bottom of the open writing surface
        await tester.tapAt(Offset(editorBox.center.dx, editorBox.bottom - 40));
        await tester.pumpAndSettle();

        final editorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;
        expect(editorState.selection, isNotNull);
        expect(_editorHasFocus(tester), isTrue);
        expect(tester.testTextInput.hasAnyClients, isTrue);
        expect(tester.testTextInput.isVisible, isTrue);

        // Simulate typing into empty note via AppFlowy transaction/text input
        final tx = editorState.transaction;
        tx.insertText(
          editorState.document.nodeAtPath(<int>[0])!,
          0,
          'First line typed',
        );
        await editorState.apply(tx);
        await tester.pump();

        // Dismiss Android soft keyboard (hide + connection closed)
        tester.testTextInput.hide();
        tester.testTextInput.closeConnection();
        await tester.pump();
        expect(tester.testTextInput.isVisible, isFalse);

        // Tap document again without exiting note -> keyboard and focus restore
        await tester.tap(
          find.textContaining('First line typed', findRichText: true),
        );
        await tester.pumpAndSettle();

        expect(_editorHasFocus(tester), isTrue);
        expect(tester.testTextInput.hasAnyClients, isTrue);
        expect(tester.testTextInput.isVisible, isTrue);

        // Navigating away flushes latest edits cleanly
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(
          NoteDocumentCodec.toPlainText(repo.store['n-empty']?.content),
          contains('First line typed'),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. Tapping across heading, paragraph, and checklist text moves cursor while preserving keyboard session; formatting controls preserve selection and focus',
      (WidgetTester tester) async {
        final repo = _N72InMemoryNotesRepository()
          ..seed(
            NoteEntity(
              id: 'n-blocks',
              title: 'Mixed Blocks',
              content: NoteDocumentCodec.fromMarkdown(
                '# Plan Heading\n\nBody paragraph text.\n\n- [ ] Checklist text item',
              ),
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

        await tester.tap(find.text('Mixed Blocks'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit text'));
        await tester.pumpAndSettle();

        final editorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;

        // Tap heading block
        await tester.tap(
          find.textContaining('Plan Heading', findRichText: true),
        );
        await tester.pumpAndSettle();
        expect(editorState.selection?.start.path, <int>[0]);
        expect(_editorHasFocus(tester), isTrue);
        expect(tester.testTextInput.isVisible, isTrue);

        // Tap paragraph block
        await tester.tap(
          find.textContaining('Body paragraph text.', findRichText: true),
        );
        await tester.pumpAndSettle();
        expect(editorState.selection?.start.path, <int>[1]);
        expect(_editorHasFocus(tester), isTrue);
        expect(tester.testTextInput.isVisible, isTrue);

        // Tap checklist text (not checkbox icon)
        await tester.tap(
          find.textContaining('Checklist text item', findRichText: true),
        );
        await tester.pumpAndSettle();
        expect(editorState.selection?.start.path, <int>[2]);
        expect(_editorHasFocus(tester), isTrue);
        expect(tester.testTextInput.isVisible, isTrue);

        // Apply Bold formatting on a word range and verify selection & focus remain intact
        const wordSelection = Selection(
          start: Position(path: <int>[1], offset: 5),
          end: Position(path: <int>[1], offset: 14),
        );
        await editorState.updateSelectionWithReason(
          wordSelection,
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();

        await tester.tap(find.byTooltip('Bold'));
        await tester.pumpAndSettle();
        expect(editorState.selection, wordSelection);
        expect(_editorHasFocus(tester), isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document),
          contains('**paragraph**'),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '4. Read/Edit toggle preserves DaywellAppFlowyNoteEditor state; scrolling while editing keeps session active; Title <-> Body focus transfers cleanly',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final longLines = List<String>.generate(
          24,
          (int idx) => 'Paragraph line ${idx + 1} with enough content to scroll.',
        ).join('\n\n');

        final repo = _N72InMemoryNotesRepository()
          ..seed(
            NoteEntity(
              id: 'n-scroll',
              title: 'Scrollable Note',
              content: NoteDocumentCodec.fromMarkdown(longLines),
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

        await tester.tap(find.text('Scrollable Note'));
        await tester.pumpAndSettle();

        final readEditorStateObj = tester.state(
          find.byType(DaywellAppFlowyNoteEditor),
        );

        await tester.tap(find.text('Edit text'));
        await tester.pumpAndSettle();

        // DaywellAppFlowyNoteEditor State preserved across Read -> Edit
        expect(
          identical(
            tester.state(find.byType(DaywellAppFlowyNoteEditor)),
            readEditorStateObj,
          ),
          isTrue,
        );

        // Focus Title field, then tap body text -> focus transfers cleanly to body
        await tester.tap(find.widgetWithText(TextField, 'Scrollable Note'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(
                find.widgetWithText(TextField, 'Scrollable Note'),
              )
              .focusNode
              ?.hasFocus,
          isTrue,
        );

        await tester.tap(
          find.textContaining('Paragraph line 2', findRichText: true),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(
                find.widgetWithText(TextField, 'Scrollable Note'),
              )
              .focusNode
              ?.hasFocus,
          isFalse,
        );
        expect(_editorHasFocus(tester), isTrue);

        // Scroll down while editing -> does not terminate editing session or drop focus
        await tester.drag(
          find.byType(SingleChildScrollView).first,
          const Offset(0, -240),
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isTrue,
        );
        expect(_editorHasFocus(tester), isTrue);
        expect(tester.testTextInput.hasAnyClients, isTrue);

        // Escape / Finish editing preserves State instance and releases focus
        await tester.tap(find.text('Finish editing'));
        await tester.pumpAndSettle();
        expect(
          identical(
            tester.state(find.byType(DaywellAppFlowyNoteEditor)),
            readEditorStateObj,
          ),
          isTrue,
        );
        expect(_editorHasFocus(tester), isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '5. Switching notes in wide layout does not reuse stale FocusScopeNode or EditorState and preserves autosaved edits',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _N72InMemoryNotesRepository()
          ..seed(
            NoteEntity(
              id: 'n-wide-a',
              title: 'Alpha Focus Note',
              content: NoteDocumentCodec.fromMarkdown('Alpha initial body.'),
              category: 'general',
              updatedAt: DateTime.utc(2026, 4, 2),
            ),
          )
          ..seed(
            NoteEntity(
              id: 'n-wide-b',
              title: 'Beta Focus Note',
              content: NoteDocumentCodec.fromMarkdown('Beta initial body.'),
              category: 'general',
              updatedAt: DateTime.utc(2026, 4, 1),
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

        // Open Note A and enter editing
        await tester.tap(find.text('Alpha Focus Note'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit text'));
        await tester.pumpAndSettle();

        final alphaEditorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;
        final alphaWrapperState = tester.state(
          find.byType(DaywellAppFlowyNoteEditor),
        );
        expect(_editorHasFocus(tester), isTrue);

        final tx = alphaEditorState.transaction;
        tx.insertText(
          alphaEditorState.document.nodeAtPath(<int>[0])!,
          0,
          'Updated ',
        );
        await alphaEditorState.apply(tx);
        await tester.pump();

        // Switch to Note B -> fresh EditorState, fresh FocusScope, Note A saved
        await tester.tap(find.text('Beta Focus Note'));
        await tester.pumpAndSettle();

        expect(
          NoteDocumentCodec.toPlainText(repo.store['n-wide-a']?.content),
          contains('Updated Alpha initial body.'),
        );
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isFalse,
        );
        expect(_editorHasFocus(tester), isFalse);

        final betaWrapperState = tester.state(
          find.byType(DaywellAppFlowyNoteEditor),
        );
        expect(identical(alphaWrapperState, betaWrapperState), isFalse);

        // Return to Note A -> starts cleanly in Read mode without stale focus
        await tester.tap(find.text('Alpha Focus Note'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isFalse,
        );
        expect(_editorHasFocus(tester), isFalse);

        // Tapping Note A text opens fresh editable session cleanly
        await tester.tap(
          find.textContaining('Updated Alpha initial body.', findRichText: true),
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isTrue,
        );
        expect(_editorHasFocus(tester), isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
