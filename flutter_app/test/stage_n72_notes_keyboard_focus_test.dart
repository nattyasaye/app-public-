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
  Completer<void>? nextUpdateBlocker;
  int updateCallCount = 0;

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
    updateCallCount++;
    final blocker = nextUpdateBlocker;
    if (blocker != null) {
      nextUpdateBlocker = null;
      await blocker.future;
    }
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
      '1. Existing note opens directly in editable WYSIWYG mode without mode buttons or auto-opening keyboard; tapping body focuses editor and Escape releases focus',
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

        expect(find.text('Edit text'), findsNothing);
        expect(find.text('Finish editing'), findsNothing);
        expect(find.text('Tap text to edit'), findsNothing);
        expect(find.text('Editing Rich Text'), findsNothing);
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isTrue,
        );
        expect(find.byType(DaywellNotesFormattingToolbar), findsOneWidget);
        expect(_editorHasFocus(tester), isFalse);
        expect(tester.testTextInput.hasAnyClients, isFalse);

        // Tap plain body paragraph directly to focus and open keyboard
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

        // Pressing Escape dismisses focus and soft keyboard while keeping WYSIWYG surface available
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isTrue,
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
        final editorBox =
            tester.getRect(find.byType(DaywellAppFlowyNoteEditor));
        final scrollBox =
            tester.getRect(find.byType(SingleChildScrollView).first);
        final visibleBottom = editorBox.bottom < scrollBox.bottom
            ? editorBox.bottom
            : scrollBox.bottom;
        // Tap blank area near bottom of the visible open writing surface
        await tester.tapAt(Offset(editorBox.center.dx, visibleBottom - 40));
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

        // Dismiss Android soft keyboard via hide() only (connection remains attached)
        tester.testTextInput.hide();
        await tester.pump();
        expect(tester.testTextInput.isVisible, isFalse);

        // Re-tapping document restores soft keyboard without exiting note
        await tester.tap(
          find.textContaining('First line typed', findRichText: true),
        );
        await tester.pumpAndSettle();
        expect(_editorHasFocus(tester), isTrue);
        expect(tester.testTextInput.hasAnyClients, isTrue);
        expect(tester.testTextInput.isVisible, isTrue);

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
        final wordSelection = Selection(
          start: Position(path: <int>[1], offset: 5),
          end: Position(path: <int>[1], offset: 14),
        );
        // In appflowy_editor 6.2.0, updateSelectionWithReason(uiEvent) completes
        // its returned Future inside WidgetsBinding.addPostFrameCallback, so a
        // frame must be pumped before awaiting it under FakeAsync.
        final selectionUpdate = editorState.updateSelectionWithReason(
          wordSelection,
          reason: SelectionUpdateReason.uiEvent,
        );
        tester.binding.scheduleFrame();
        await tester.pump();
        await selectionUpdate;

        await tester.tap(find.byTooltip('Bold'));
        await tester.pumpAndSettle();
        expect(editorState.selection, wordSelection);
        expect(_editorHasFocus(tester), isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document),
          contains('**paragraph**'),
        );

        // Toggle block formatting (Bulleted list) and verify active session stays focused
        await tester.tap(find.byTooltip('Bulleted list'));
        await tester.pumpAndSettle();
        expect(_editorHasFocus(tester), isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
        expect(
          editorState.document.nodeAtPath(<int>[1])?.type,
          BulletedListBlockKeys.type,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '4. Scrolling and Title <-> Body focus transfers preserve DaywellAppFlowyNoteEditor state; Escape releases focus without losing state',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final longLines = List<String>.generate(
          24,
          (int idx) =>
              'Paragraph line ${idx + 1} with enough content to scroll.',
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

        expect(tester.takeException(), isNull);
        final editorStateObj = tester.state(
          find.byType(DaywellAppFlowyNoteEditor),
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
          find.text(
            'Paragraph line 2 with enough content to scroll.',
            findRichText: true,
          ),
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
        expect(
          identical(
            tester.state(find.byType(DaywellAppFlowyNoteEditor)),
            editorStateObj,
          ),
          isTrue,
        );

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

        // Escape preserves State instance and releases focus
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(
          identical(
            tester.state(find.byType(DaywellAppFlowyNoteEditor)),
            editorStateObj,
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

        // Open Note A and tap body to focus
        await tester.tap(find.text('Alpha Focus Note'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(AppFlowyEditor),
            matching: find.textContaining(
              'Alpha initial body.',
              findRichText: true,
            ),
          ),
        );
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

        // Switch to Note B -> fresh EditorState, fresh FocusScope without stale focus, Note A saved
        await tester.tap(find.text('Beta Focus Note'));
        await tester.pumpAndSettle();

        expect(
          NoteDocumentCodec.toPlainText(repo.store['n-wide-a']?.content),
          contains('Updated Alpha initial body.'),
        );
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isTrue,
        );
        expect(_editorHasFocus(tester), isFalse);

        final betaWrapperState = tester.state(
          find.byType(DaywellAppFlowyNoteEditor),
        );
        expect(identical(alphaWrapperState, betaWrapperState), isFalse);

        // Return to Note A -> editable surface ready without stale focus
        await tester.tap(find.text('Alpha Focus Note'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isTrue,
        );
        expect(_editorHasFocus(tester), isFalse);

        // Tapping Note A text opens fresh focused session cleanly
        await tester.tap(
          find.descendant(
            of: find.byType(AppFlowyEditor),
            matching: find.textContaining(
              'Updated Alpha initial body.',
              findRichText: true,
            ),
          ),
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

    testWidgets(
      '6. Autosave while editing persists latest content without losing focus or reopening a dismissed keyboard; checklist checkbox tap does not reopen dismissed keyboard',
      (WidgetTester tester) async {
        final repo = _N72InMemoryNotesRepository()
          ..seed(
            NoteEntity(
              id: 'n-autosave',
              title: 'Autosave Focus Note',
              content: NoteDocumentCodec.fromMarkdown(
                'Initial text.\n\n- [ ] Check me quietly',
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

        await tester.tap(find.text('Autosave Focus Note'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.textContaining('Initial text.', findRichText: true),
        );
        await tester.pumpAndSettle();

        final editorBefore = tester.widget<AppFlowyEditor>(
          find.byType(AppFlowyEditor),
        );
        final editorState = editorBefore.editorState;
        expect(_editorHasFocus(tester), isTrue);
        expect(tester.testTextInput.isVisible, isTrue);

        // Edit body and let 600ms debounced autosave run while focused
        final tx = editorState.transaction;
        tx.insertText(
          editorState.document.nodeAtPath(<int>[0])!,
          0,
          'Live ',
        );
        await editorState.apply(tx);
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pumpAndSettle();

        expect(
          NoteDocumentCodec.toPlainText(repo.store['n-autosave']?.content),
          contains('Live Initial text.'),
        );
        expect(_editorHasFocus(tester), isTrue);
        expect(tester.testTextInput.isVisible, isTrue);

        // Cached blockComponentBuilders & editorStyle stay identical across autosave rebuilds
        final editorAfter = tester.widget<AppFlowyEditor>(
          find.byType(AppFlowyEditor),
        );
        expect(
          identical(
            editorBefore.blockComponentBuilders,
            editorAfter.blockComponentBuilders,
          ),
          isTrue,
        );
        expect(
          identical(editorBefore.editorStyle, editorAfter.editorStyle),
          isTrue,
        );

        // Edit text, then intentionally dismiss keyboard before 600ms debounced autosave fires -> autosave must NOT reopen keyboard
        final tx2 = editorState.transaction;
        tx2.insertText(
          editorState.document.nodeAtPath(<int>[0])!,
          0,
          'Quiet ',
        );
        await editorState.apply(tx2);
        tester.testTextInput.hide();
        await tester.pump();
        expect(tester.testTextInput.isVisible, isFalse);

        await tester.pump(const Duration(milliseconds: 700));
        await tester.pumpAndSettle();
        expect(
          NoteDocumentCodec.toPlainText(repo.store['n-autosave']?.content),
          contains('Quiet Live Initial text.'),
        );
        expect(tester.testTextInput.isVisible, isFalse);

        // Tapping a checklist checkbox while keyboard is dismissed toggles item without reopening keyboard
        await tester.tap(find.byTooltip('Mark item complete'));
        await tester.pumpAndSettle();
        expect(
          editorState.document
              .nodeAtPath(<int>[1])?.attributes[TodoListBlockKeys.checked],
          isTrue,
        );
        expect(tester.testTextInput.isVisible, isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '7. Disposing during a pending async save preserves latest edits; read-only empty surface is non-focusable; buildEndSelection targets last text block before trailing divider',
      (WidgetTester tester) async {
        // Pure helper check: trailing divider skipped in favor of last text block
        final docWithDivider = Document.blank()
          ..insert(<int>[
            0
          ], <Node>[
            paragraphNode(text: 'Final editable line'),
            dividerNode(),
          ]);
        final endSel = DaywellAppFlowyEditorCommands.buildEndSelection(
          docWithDivider,
        );
        expect(endSel, isNotNull);
        expect(endSel!.start.path, <int>[0]);
        expect(endSel.start.offset, 'Final editable line'.length);

        // Read-only empty note surface exposes no focusable target
        final emptyState = EditorState.blank(withInitialText: true);
        addTearDown(emptyState.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: DaywellAppFlowyNoteEditor(
                editorState: emptyState,
                editable: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final emptyScope = tester.widget<FocusScope>(
          find.descendant(
            of: find.byType(DaywellAppFlowyNoteEditor),
            matching: find.byType(FocusScope),
          ),
        );
        expect(emptyScope.canRequestFocus, isFalse);
        expect(emptyScope.descendantsAreFocusable, isFalse);

        // Pending async save during widget disposal preserves latest edits
        final repo = _N72InMemoryNotesRepository()
          ..seed(
            NoteEntity(
              id: 'n-pending-dispose',
              title: 'Pending Save Note',
              content: NoteDocumentCodec.fromMarkdown('Before edit.'),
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

        await tester.tap(find.text('Pending Save Note'));
        await tester.pumpAndSettle();

        final blocker = Completer<void>();
        repo.nextUpdateBlocker = blocker;

        final editorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;
        final tx1 = editorState.transaction;
        tx1.insertText(
          editorState.document.nodeAtPath(<int>[0])!,
          0,
          'First ',
        );
        await editorState.apply(tx1);
        // Trigger debounced autosave (now blocked on `blocker`)
        await tester.pump(const Duration(milliseconds: 650));

        // Make a second edit while first save is still in-flight
        final tx2 = editorState.transaction;
        tx2.insertText(
          editorState.document.nodeAtPath(<int>[0])!,
          0,
          'Latest ',
        );
        await editorState.apply(tx2);
        await tester.pump();

        // Dispose entire NotesView while save is still pending
        await tester.pumpWidget(const SizedBox.shrink());
        blocker.complete();
        await tester.pumpAndSettle();

        expect(
          NoteDocumentCodec.toPlainText(
            repo.store['n-pending-dispose']?.content,
          ),
          contains('Latest First Before edit.'),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '8. Narrow route navigation between notes preserves clean focus/controller ownership and edits',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 820));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _N72InMemoryNotesRepository()
          ..seed(
            NoteEntity(
              id: 'n-narrow-a',
              title: 'Narrow Alpha',
              content: NoteDocumentCodec.fromMarkdown('Alpha body.'),
              category: 'general',
            ),
          )
          ..seed(
            NoteEntity(
              id: 'n-narrow-b',
              title: 'Narrow Beta',
              content: NoteDocumentCodec.fromMarkdown('Beta body.'),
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

        // Open Alpha, edit, and return
        await tester.tap(find.text('Narrow Alpha'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.textContaining('Alpha body.', findRichText: true),
        );
        await tester.pumpAndSettle();
        expect(_editorHasFocus(tester), isTrue);

        final alphaState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;
        final tx = alphaState.transaction;
        tx.insertText(
          alphaState.document.nodeAtPath(<int>[0])!,
          0,
          'Edited ',
        );
        await alphaState.apply(tx);
        await tester.pump();

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        // Open Beta -> clean editable surface with no stale focus
        await tester.tap(find.text('Narrow Beta'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isTrue,
        );
        expect(_editorHasFocus(tester), isFalse);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        // Reopen Alpha -> latest edit preserved, tapping body starts fresh focus session
        await tester.tap(find.text('Narrow Alpha'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Edited Alpha body.', findRichText: true),
          findsOneWidget,
        );
        expect(_editorHasFocus(tester), isFalse);

        await tester.tap(
          find.textContaining('Edited Alpha body.', findRichText: true),
        );
        await tester.pumpAndSettle();
        expect(_editorHasFocus(tester), isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
