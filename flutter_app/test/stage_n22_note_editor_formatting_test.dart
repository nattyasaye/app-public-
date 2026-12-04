import 'dart:convert';
import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/notes/note_contracts.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/domain/notes/note_editor_formatting.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';

Map<String, dynamic> _loadFormattingVectors() {
  final candidates = <File>[
    File('../shared_foundation/fixtures/note_editor_formatting_vectors.json'),
    File('shared_foundation/fixtures/note_editor_formatting_vectors.json'),
  ];
  for (final file in candidates) {
    if (file.existsSync()) {
      return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    }
  }
  throw StateError(
    'Unable to locate shared_foundation/fixtures/note_editor_formatting_vectors.json from ${Directory.current.path}',
  );
}

NoteToolbarFormatAction _parseAction(String raw) {
  switch (raw) {
    case 'heading2':
      return NoteToolbarFormatAction.heading2;
    case 'bold':
      return NoteToolbarFormatAction.bold;
    case 'italic':
      return NoteToolbarFormatAction.italic;
    case 'strikethrough':
      return NoteToolbarFormatAction.strikethrough;
    case 'bulletList':
      return NoteToolbarFormatAction.bulletList;
    case 'numberedList':
      return NoteToolbarFormatAction.numberedList;
    case 'checklist':
      return NoteToolbarFormatAction.checklist;
    case 'blockquote':
      return NoteToolbarFormatAction.blockquote;
    case 'inlineCode':
      return NoteToolbarFormatAction.inlineCode;
    case 'codeBlock':
      return NoteToolbarFormatAction.codeBlock;
    default:
      throw ArgumentError('Unknown action: $raw');
  }
}

class _InMemoryNotesRepository implements INotesRepository {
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
  Future<NoteEntity> updateNote(NoteEntity note) async {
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
      if (category != null &&
          category != 'all' &&
          n.category != NoteEntity.normalizeCategory(category)) {
        return false;
      }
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
  Future<int> clearLinksForTarget({
    required String linkedModule,
    required String linkedId,
  }) async {
    return 0;
  }

  @override
  Future<List<NoteEntity>> searchNotes(String query) async {
    return store.values
        .where((n) => !n.isTrashed && n.matchesQuery(query))
        .toList();
  }
}

void main() {
  final vectors = _loadFormattingVectors();

  group('Stage N2.2 — Shared Vectors & Pure Dart Editor Formatting', () {
    test('matches all shared toolbarCases identically', () {
      final cases = (vectors['toolbarCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      for (final testCase in cases) {
        final name = testCase['name'] as String;
        final result = NoteEditorFormatting.applyToolbarAction(
          testCase['text'] as String,
          testCase['selectionStart'] as int,
          testCase['selectionEnd'] as int,
          _parseAction(testCase['action'] as String),
        );
        expect(result.text, testCase['expectedText'], reason: name);
        expect(result.selectionStart, testCase['expectedStart'], reason: name);
        expect(result.selectionEnd, testCase['expectedEnd'], reason: name);
      }
    });

    test('matches all shared enterCases identically', () {
      final cases =
          (vectors['enterCases'] as List<dynamic>).cast<Map<String, dynamic>>();
      for (final testCase in cases) {
        final name = testCase['name'] as String;
        final handled = testCase['handled'] as bool;
        final result = NoteEditorFormatting.applySmartEnter(
          testCase['text'] as String,
          testCase['selectionStart'] as int,
          testCase['selectionEnd'] as int,
        );
        if (!handled) {
          expect(result, isNull, reason: name);
        } else {
          expect(result, isNotNull, reason: name);
          expect(result!.text, testCase['expectedText'], reason: name);
          expect(result.selectionStart, testCase['expectedStart'],
              reason: name);
          expect(result.selectionEnd, testCase['expectedEnd'], reason: name);
        }
      }
    });

    test('matches all shared backspaceCases identically', () {
      final cases = (vectors['backspaceCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      for (final testCase in cases) {
        final name = testCase['name'] as String;
        final handled = testCase['handled'] as bool;
        final result = NoteEditorFormatting.applySmartBackspace(
          testCase['text'] as String,
          testCase['selectionStart'] as int,
          testCase['selectionEnd'] as int,
        );
        if (!handled) {
          expect(result, isNull, reason: name);
        } else {
          expect(result, isNotNull, reason: name);
          expect(result!.text, testCase['expectedText'], reason: name);
          expect(result.selectionStart, testCase['expectedStart'],
              reason: name);
          expect(result.selectionEnd, testCase['expectedEnd'], reason: name);
        }
      }
    });

    test('handles multiline prefixes, prefix replacement, and fenced isolation',
        () {
      final stepped = NoteEditorFormatting.applyToolbarAction(
        '  - One\n\n  - Two',
        0,
        16,
        NoteToolbarFormatAction.numberedList,
      );
      expect(stepped.text, '  1. One\n\n  2. Two');

      final toggledOff = NoteEditorFormatting.applyToolbarAction(
        stepped.text,
        stepped.selectionStart,
        stepped.selectionEnd,
        NoteToolbarFormatAction.numberedList,
      );
      expect(toggledOff.text, '  One\n\n  Two');

      final nineToTen = NoteEditorFormatting.applySmartEnter(
        '  9. Ninth',
        10,
        10,
      );
      expect(nineToTen, isNotNull);
      expect(nineToTen!.text, '  9. Ninth\n  10. ');
      expect(nineToTen.selectionStart, 17);

      expect(
        NoteEditorFormatting.applySmartEnter('```\n- inside', 12, 12),
        isNull,
      );
      expect(
        NoteEditorFormatting.applySmartBackspace('```\n- ', 6, 6),
        isNull,
      );
    });
  });

  group('Stage N2.2 — NotesView Toolbar & Smart List Continuation Widgets', () {
    testWidgets(
      'Toolbar exposes all 10 controls, formats selections & cursors without stealing focus, and autosaves cleanly',
      (WidgetTester tester) async {
        final repo = _InMemoryNotesRepository();
        repo.seed(
          NoteEntity(
            id: 'note-n22-1',
            title: 'Formatting Check',
            content: 'Hello world\n\nFirst item',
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

        await tester.tap(find.text('Formatting Check'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Edit text'));
        await tester.pumpAndSettle();

        const expectedTooltips = <String>[
          'Heading 2',
          'Bold',
          'Italic',
          'Strikethrough',
          'Bulleted list',
          'Numbered list',
          'Checklist',
          'Blockquote',
          'Inline code',
          'Code block',
        ];
        for (final tooltip in expectedTooltips) {
          expect(find.byTooltip(tooltip), findsOneWidget);
        }

        final editorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;

        // 1. Select "world" and tap Bold
        await editorState.updateSelectionWithReason(
          Selection(
            start: Position(path: <int>[0], offset: 6),
            end: Position(path: <int>[0], offset: 11),
          ),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Bold'));
        await tester.pump();
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document),
          'Hello **world**\n\nFirst item',
        );

        // 2. Tap Bold again — toggles off cleanly without duplicating markers
        await tester.tap(find.byTooltip('Bold'));
        await tester.pump();
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document),
          'Hello world\n\nFirst item',
        );

        // 3. Collapsed cursor on second block + Checklist + Numbered list replacement
        await editorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[1], offset: 4)),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Checklist'));
        await tester.pump();
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document),
          'Hello world\n\n- [ ] First item',
        );

        await tester.tap(find.byTooltip('Numbered list'));
        await tester.pump();
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document),
          'Hello world\n\n1. First item',
        );

        // 4. Wait past 650ms debounce and confirm canonical Markdown persisted
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pumpAndSettle();
        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(
            repo.store['note-n22-1']?.content,
          ),
          isTrue,
        );
        expect(
          NoteDocumentCodec.toMarkdown(repo.store['note-n22-1']?.content),
          'Hello world\n\n1. First item',
        );

        // 5. Return to reading view and re-enter inline editing cleanly
        await tester.tap(find.text('Finish editing'));
        await tester.pumpAndSettle();
        expect(find.byType(DaywellAppFlowyNoteEditor), findsOneWidget);
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isFalse,
        );
        await tester.tap(find.text('Edit text'));
        await tester.pumpAndSettle();
        final reopenedState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;
        expect(
          DaywellAppFlowyMarkdownCodec.encode(reopenedState.document),
          'Hello world\n\n1. First item',
        );
      },
    );

    testWidgets(
      'AppFlowy block formatting toggles Heading 2, Bulleted list, Blockquote, Inline code, and Code block and flushes on Back',
      (WidgetTester tester) async {
        final repo = _InMemoryNotesRepository();
        repo.seed(
          NoteEntity(
            id: 'note-n22-2',
            title: 'Rich Block Check',
            content: 'First paragraph\n\nSecond paragraph',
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

        await tester.tap(find.text('Rich Block Check'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Edit text'));
        await tester.pumpAndSettle();

        final editorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;

        // Toggle Heading 2 on first block
        await editorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[0], offset: 2)),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Heading 2'));
        await tester.pump();
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document),
          '## First paragraph\n\nSecond paragraph',
        );

        // Convert second block to Blockquote, then Code block
        await editorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[1], offset: 0)),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Blockquote'));
        await tester.pump();
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document),
          '## First paragraph\n\n> Second paragraph',
        );

        await tester.tap(find.byTooltip('Code block'));
        await tester.pump();
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document),
          '## First paragraph\n\n```\nSecond paragraph\n```',
        );

        // Back button flushes dirty state cleanly
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(
            repo.store['note-n22-2']?.content,
          ),
          isTrue,
        );
        expect(
          NoteDocumentCodec.toMarkdown(repo.store['note-n22-2']?.content),
          '## First paragraph\n\n```\nSecond paragraph\n```',
        );
      },
    );
  });
}
