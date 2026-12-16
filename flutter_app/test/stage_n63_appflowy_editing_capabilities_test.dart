import 'dart:convert';
import 'dart:io' show Platform;

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/domain/notes/note_links.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';

import 'support/sqlite_test_helper.dart';

class _N63InMemoryNotesRepository implements INotesRepository {
  final Map<String, NoteEntity> store = <String, NoteEntity>{};
  int updateCalls = 0;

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
    return store.values.where((NoteEntity n) {
      if (n.linkedModule != linkedModule || n.linkedId != linkedId) {
        return false;
      }
      if (!includeArchived && n.isArchived) return false;
      if (!includeTrashed && n.isTrashed) return false;
      return true;
    }).toList();
  }

  @override
  Future<List<NoteEntity>> searchNotes(String query) async {
    return store.values
        .where((NoteEntity n) => !n.isTrashed && n.matchesQuery(query))
        .toList();
  }

  @override
  Future<NoteEntity> updateNote(NoteEntity note) async {
    updateCalls++;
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

Future<void> _pumpFrame(WidgetTester tester) async {
  tester.binding.scheduleFrame();
  await tester.pump();
}

void main() {
  setUpAll(configureSqliteForHostTests);

  group('Stage N6.3 — Complete AppFlowy Document Editing Capabilities', () {
    testWidgets(
      '1. Formatting operations, H1-H3 levels, cursor clamping, and Undo/Redo work reliably',
      (WidgetTester tester) async {
        final doc = DaywellAppFlowyMarkdownCodec.decode('Hello world');
        final editorState = EditorState(document: doc);
        try {
          // Select "Hello" (0..5) and apply Bold, Italic, Underline, Strikethrough, Inline Code
          final wordSelection = Selection(
            start: Position(path: <int>[0], offset: 0),
            end: Position(path: <int>[0], offset: 5),
          );
          final selectionUpdate = editorState.updateSelectionWithReason(
            wordSelection,
            reason: SelectionUpdateReason.uiEvent,
          );
          await _pumpFrame(tester);
          await selectionUpdate;

          await DaywellAppFlowyEditorCommands.applyAction(
            editorState,
            NoteToolbarFormatAction.bold,
          );
          expect(editorState.selection, wordSelection);
          await DaywellAppFlowyEditorCommands.applyAction(
            editorState,
            NoteToolbarFormatAction.italic,
          );
          await DaywellAppFlowyEditorCommands.toggleUnderline(editorState);
          await DaywellAppFlowyEditorCommands.applyAction(
            editorState,
            NoteToolbarFormatAction.strikethrough,
          );
          expect(editorState.selection, wordSelection);

          var snap = DaywellAppFlowyEditorCommands.inspectSelection(
            editorState,
          );
          expect(snap.bold, isTrue);
          expect(snap.italic, isTrue);
          expect(snap.underline, isTrue);
          expect(snap.strikethrough, isTrue);
          expect(snap.canUndo, isTrue);

          await DaywellAppFlowyEditorCommands.applyAction(
            editorState,
            NoteToolbarFormatAction.inlineCode,
          );
          expect(
            DaywellAppFlowyEditorCommands.inspectSelection(editorState)
                .inlineCode,
            isTrue,
          );

          // Undo inline code & strikethrough, then redo strikethrough
          expect(DaywellAppFlowyEditorCommands.undo(editorState), isTrue);
          expect(DaywellAppFlowyEditorCommands.undo(editorState), isTrue);
          snap = DaywellAppFlowyEditorCommands.inspectSelection(editorState);
          expect(snap.inlineCode, isFalse);
          expect(snap.strikethrough, isFalse);
          expect(snap.canRedo, isTrue);
          expect(DaywellAppFlowyEditorCommands.redo(editorState), isTrue);
          expect(
            DaywellAppFlowyEditorCommands.inspectSelection(editorState)
                .strikethrough,
            isTrue,
          );

          // Heading levels 1 -> 2 -> 3 -> paragraph toggle
          await DaywellAppFlowyEditorCommands.toggleHeadingLevel(
            editorState,
            1,
          );
          expect(
            DaywellAppFlowyEditorCommands.inspectSelection(editorState)
                .heading1,
            isTrue,
          );
          await DaywellAppFlowyEditorCommands.applyAction(
            editorState,
            NoteToolbarFormatAction.heading2,
          );
          expect(
            DaywellAppFlowyEditorCommands.inspectSelection(editorState)
                .heading2,
            isTrue,
          );
          await DaywellAppFlowyEditorCommands.toggleHeadingLevel(
            editorState,
            3,
          );
          expect(
            DaywellAppFlowyEditorCommands.inspectSelection(editorState)
                .heading3,
            isTrue,
          );
          await DaywellAppFlowyEditorCommands.toggleHeadingLevel(
            editorState,
            3,
          );
          expect(
            editorState.document.nodeAtPath(<int>[0])?.type,
            ParagraphBlockKeys.type,
          );

          // Blockquote -> Code block (clamps selection cleanly) -> Divider
          await DaywellAppFlowyEditorCommands.applyAction(
            editorState,
            NoteToolbarFormatAction.blockquote,
          );
          expect(
            DaywellAppFlowyEditorCommands.inspectSelection(editorState)
                .blockquote,
            isTrue,
          );
          await DaywellAppFlowyEditorCommands.applyAction(
            editorState,
            NoteToolbarFormatAction.codeBlock,
          );
          expect(
            DaywellAppFlowyEditorCommands.inspectSelection(editorState)
                .codeBlock,
            isTrue,
          );
          expect(editorState.selection, isNotNull);
          expect(
            editorState.selection!.end.offset,
            lessThanOrEqualTo(
              editorState.document.nodeAtPath(<int>[0])!.delta!.length,
            ),
          );

          final insertedDivider =
              await DaywellAppFlowyEditorCommands.insertDivider(editorState);
          expect(insertedDivider, isTrue);
          expect(
            editorState.document.root.children.any(
              (Node n) => n.type == NoteDocumentCodec.dividerType,
            ),
            isTrue,
          );
        } finally {
          editorState.dispose();
        }
      },
    );

    testWidgets(
      '2. Nested lists, numbering continuity, child promotion on non-list conversion, and checklists work cleanly',
      (WidgetTester tester) async {
        final doc = DaywellAppFlowyMarkdownCodec.decode(
          [
            '1. First',
            '2. Second',
            '   1. Nested A',
            '   2. Nested B',
            '3. Third',
          ].join('\n'),
        );
        final editorState = EditorState(document: doc);
        try {
          // Outdent Nested A under Second (numbered) -> Nested A becomes sibling numbered #3, Third renumbers to #4, Nested B nests under Nested A as #1
          final outdentSelection = editorState.updateSelectionWithReason(
            Selection.collapsed(Position(path: <int>[1, 0], offset: 2)),
            reason: SelectionUpdateReason.uiEvent,
          );
          await _pumpFrame(tester);
          await outdentSelection;
          final outdented =
              await DaywellAppFlowyEditorCommands.outdentSelection(editorState);
          expect(outdented, isTrue);

          final mdAfterOutdent = DaywellAppFlowyMarkdownCodec.encode(
            editorState.document,
          );
          expect(mdAfterOutdent, contains('1. First'));
          expect(mdAfterOutdent, contains('2. Second'));
          expect(mdAfterOutdent, contains('3. Nested A'));
          expect(mdAfterOutdent, contains('1. Nested B'));
          expect(mdAfterOutdent, contains('4. Third'));

          // Indent Third back under Nested A
          final indentSelection = editorState.updateSelectionWithReason(
            Selection.collapsed(Position(path: <int>[3], offset: 0)),
            reason: SelectionUpdateReason.uiEvent,
          );
          await _pumpFrame(tester);
          await indentSelection;
          expect(
            await DaywellAppFlowyEditorCommands.indentSelection(editorState),
            isTrue,
          );
          expect(
            editorState.document.nodeAtPath(<int>[2])?.children.length,
            2,
          );

          // Convert parent list item "2. Second" to Paragraph -> following numbered items reset cleanly
          final parentSelection = editorState.updateSelectionWithReason(
            Selection.collapsed(Position(path: <int>[1], offset: 1)),
            reason: SelectionUpdateReason.uiEvent,
          );
          await _pumpFrame(tester);
          await parentSelection;
          await DaywellAppFlowyEditorCommands.applyAction(
            editorState,
            NoteToolbarFormatAction.numberedList,
          );
          expect(
            editorState.document.nodeAtPath(<int>[1])?.type,
            ParagraphBlockKeys.type,
          );
          expect(
            editorState.document
                .nodeAtPath(<int>[2])?.attributes[NumberedListBlockKeys.number],
            1,
          );

          // Converting a parent list item WITH nested children into Heading 2 must promote children as siblings (never trap inside heading)
          final headingSelection = editorState.updateSelectionWithReason(
            Selection.collapsed(Position(path: <int>[2], offset: 1)),
            reason: SelectionUpdateReason.uiEvent,
          );
          await _pumpFrame(tester);
          await headingSelection;
          await DaywellAppFlowyEditorCommands.applyAction(
            editorState,
            NoteToolbarFormatAction.heading2,
          );
          final promotedHeading = editorState.document.nodeAtPath(<int>[2])!;
          expect(promotedHeading.type, HeadingBlockKeys.type);
          expect(promotedHeading.children, isEmpty);
          expect(
            editorState.document.nodeAtPath(<int>[3])?.delta?.toPlainText(),
            'Nested B',
          );

          // Convert sibling to checklist and toggle it interactively
          final checklistSelection = editorState.updateSelectionWithReason(
            Selection.collapsed(Position(path: <int>[3], offset: 1)),
            reason: SelectionUpdateReason.uiEvent,
          );
          await _pumpFrame(tester);
          await checklistSelection;
          await DaywellAppFlowyEditorCommands.applyAction(
            editorState,
            NoteToolbarFormatAction.checklist,
          );
          expect(
            DaywellAppFlowyEditorCommands.inspectSelection(editorState)
                .activeChecklist
                ?.checked,
            isFalse,
          );
          expect(
            await DaywellAppFlowyEditorCommands.toggleActiveChecklist(
              editorState,
            ),
            isTrue,
          );
          expect(
            DaywellAppFlowyEditorCommands.inspectSelection(editorState)
                .activeChecklist
                ?.checked,
            isTrue,
          );
        } finally {
          editorState.dispose();
        }
      },
    );

    testWidgets(
      '3. Tables support creation, inline formatting in cells, row/column edits, cell navigation, canonical JSON, and Markdown export',
      (WidgetTester tester) async {
        final doc = DaywellAppFlowyMarkdownCodec.decode('Summary');
        final editorState = EditorState(document: doc);
        try {
          final tableInsertSelection = editorState.updateSelectionWithReason(
            Selection.collapsed(Position(path: <int>[0], offset: 7)),
            reason: SelectionUpdateReason.uiEvent,
          );
          await _pumpFrame(tester);
          await tableInsertSelection;

          expect(
            await DaywellAppFlowyEditorCommands.insertTable(
              editorState,
              rows: 2,
              cols: 2,
            ),
            isTrue,
          );

          // Cursor starts at cell (0, 0)
          var snap = DaywellAppFlowyEditorCommands.inspectSelection(
            editorState,
          );
          expect(snap.inTable, isTrue);
          expect(snap.tableRowIndex, 0);
          expect(snap.tableColIndex, 0);
          expect(snap.tableRowsLen, 2);
          expect(snap.tableColsLen, 2);

          // Write formatted text in cell (0,0) and navigate forward to (0,1)
          final cell00Node = editorState.document
              .nodeAtPath(editorState.selection!.start.path)!;
          final editTx = editorState.transaction;
          editTx.insertText(
            cell00Node,
            0,
            'Task',
            attributes: <String, dynamic>{BuiltInAttributeKey.bold: true},
          );
          await editorState.apply(editTx);

          final nextCell = DaywellAppFlowyEditorCommands.navigateTableCell(
            editorState,
            forward: true,
          );
          await _pumpFrame(tester);
          expect(await nextCell, isTrue);
          snap = DaywellAppFlowyEditorCommands.inspectSelection(editorState);
          expect(snap.tableRowIndex, 0);
          expect(snap.tableColIndex, 1);

          final cell01Node = editorState.document
              .nodeAtPath(editorState.selection!.start.path)!;
          final editTx2 = editorState.transaction;
          editTx2.insertText(cell01Node, 0, 'Status');
          await editorState.apply(editTx2);

          // Add a row and a column
          expect(
            await DaywellAppFlowyEditorCommands.insertTableRow(editorState),
            isTrue,
          );
          expect(
            await DaywellAppFlowyEditorCommands.insertTableColumn(editorState),
            isTrue,
          );
          snap = DaywellAppFlowyEditorCommands.inspectSelection(editorState);
          expect(snap.tableRowsLen, 3);
          expect(snap.tableColsLen, 3);

          // Remove added row & column -> back to 2x2 with formatted **Task** preserved
          expect(
            await DaywellAppFlowyEditorCommands.removeTableColumn(editorState),
            isTrue,
          );
          expect(
            await DaywellAppFlowyEditorCommands.removeTableRow(editorState),
            isTrue,
          );
          snap = DaywellAppFlowyEditorCommands.inspectSelection(editorState);
          expect(snap.tableRowsLen, 2);
          expect(snap.tableColsLen, 2);

          final canonicalJson =
              DaywellAppFlowyDocumentAdapter.encodeDocumentJson(
            editorState.document,
          );
          expect(
            NoteDocumentCodec.isCanonicalDocumentJson(canonicalJson),
            isTrue,
          );

          final exportedMd = DaywellAppFlowyMarkdownCodec.encode(
            editorState.document,
          );
          expect(exportedMd, contains('| **Task** | Status |'));
          expect(exportedMd, contains('| --- | --- |'));
          expect(
            NoteDocumentCodec.toPlainText(canonicalJson),
            contains('Task Status'),
          );

          // After removing the inserted row/col, cursor sits at (1,1);
          // step backward to (0,0), then exit cleanly to preceding paragraph.
          for (var step = 0; step < 3; step++) {
            final prevCell = DaywellAppFlowyEditorCommands.navigateTableCell(
              editorState,
              forward: false,
            );
            await _pumpFrame(tester);
            expect(await prevCell, isTrue);
          }
          snap = DaywellAppFlowyEditorCommands.inspectSelection(editorState);
          expect(snap.inTable, isTrue);
          expect(snap.tableRowIndex, 0);
          expect(snap.tableColIndex, 0);
          final exitTable = DaywellAppFlowyEditorCommands.navigateTableCell(
            editorState,
            forward: false,
          );
          await _pumpFrame(tester);
          expect(await exitTable, isTrue);
          expect(
            DaywellAppFlowyEditorCommands.inspectSelection(editorState).inTable,
            isFalse,
          );
        } finally {
          editorState.dispose();
        }
      },
    );

    testWidgets(
      '4. External URL sanitization preserves inline styling on edit and strips unsafe schemes in Markdown export',
      (WidgetTester tester) async {
        final doc = DaywellAppFlowyMarkdownCodec.decode('**Read Docs** now');
        final editorState = EditorState(document: doc);
        try {
          final linkSelection = editorState.updateSelectionWithReason(
            Selection(
              start: Position(path: <int>[0], offset: 0),
              end: Position(path: <int>[0], offset: 9),
            ),
            reason: SelectionUpdateReason.uiEvent,
          );
          await _pumpFrame(tester);
          await linkSelection;

          // Unsafe scheme is rejected cleanly
          expect(
            await DaywellAppFlowyEditorCommands.setOrUpdateExternalLink(
              editorState,
              rawUrl: 'javascript:alert(1)',
              label: 'Bad',
            ),
            isFalse,
          );

          // Valid HTTPS URL updates label while preserving existing bold attribute
          expect(
            await DaywellAppFlowyEditorCommands.setOrUpdateExternalLink(
              editorState,
              rawUrl: 'https://daywell.example/guide',
              label: 'Daywell Guide',
            ),
            isTrue,
          );
          final exportedMd = DaywellAppFlowyMarkdownCodec.encode(
            editorState.document,
          );
          expect(
            exportedMd,
            contains('**[Daywell Guide](https://daywell.example/guide)** now'),
          );

          // Raw canonical JSON containing unsafe href must NEVER export as [text](javascript:...)
          final unsafeRawJson = jsonEncode(<String, dynamic>{
            'document': <String, dynamic>{
              'type': 'page',
              'children': <Map<String, dynamic>>[
                <String, dynamic>{
                  'type': 'paragraph',
                  'data': <String, dynamic>{
                    'delta': <Map<String, dynamic>>[
                      <String, dynamic>{
                        'insert': 'Malicious',
                        'attributes': <String, dynamic>{
                          'href': 'javascript:evil()',
                        },
                      },
                    ],
                  },
                },
              ],
            },
          });
          expect(NoteDocumentCodec.toMarkdown(unsafeRawJson), 'Malicious');
          expect(
            DaywellAppFlowyMarkdownCodec.encode(
              DaywellAppFlowyDocumentAdapter.decodeDocument(unsafeRawJson),
            ),
            'Malicious',
          );
        } finally {
          editorState.dispose();
        }
      },
    );

    test(
      '5. Markdown round-trips, plain-text extraction, and unsupported block preservation stay lossless',
      () {
        final unsupportedJson = jsonEncode(<String, dynamic>{
          'document': <String, dynamic>{
            'type': 'page',
            'children': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'paragraph',
                'data': <String, dynamic>{
                  'delta': <Map<String, dynamic>>[
                    <String, dynamic>{'insert': 'Intro '},
                    <String, dynamic>{
                      'insert': 'Target Note',
                      'attributes': <String, dynamic>{
                        NoteDocumentCodec.internalLinkAttributeKey:
                            'Target Note',
                      },
                    },
                  ],
                },
              },
              <String, dynamic>{
                'type': 'callout',
                'data': <String, dynamic>{
                  'icon': 'info',
                  'delta': <Map<String, dynamic>>[
                    <String, dynamic>{'insert': 'Custom callout text'},
                  ],
                },
              },
            ],
          },
        });

        final inspection = NoteDocumentCodec.inspectContent(unsupportedJson);
        expect(inspection.hasUnsupportedContent, isTrue);
        expect(inspection.unsupportedNodeTypes, contains('callout'));

        // AppFlowy decode -> edit first paragraph -> re-encode preserves unsupported callout node intact
        final doc =
            DaywellAppFlowyDocumentAdapter.decodeDocument(unsupportedJson);
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);
        final p = editorState.document.nodeAtPath(<int>[0])!;
        p.updateAttributes(<String, dynamic>{
          blockComponentDelta: (Delta()..insert('Edited ')).toJson(),
        });
        final reEncoded = jsonDecode(
          DaywellAppFlowyDocumentAdapter.encodeDocumentJson(
              editorState.document),
        ) as Map<String, dynamic>;
        final children = (reEncoded['document']['children'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
        expect(children[1]['type'], 'callout');
        expect((children[1]['data'] as Map<String, dynamic>)['icon'], 'info');

        // Plain-text extraction stays clean (no JSON keys leaked)
        final plain = NoteDocumentCodec.toPlainText(unsupportedJson);
        expect(plain, contains('Intro Target Note'));
        expect(plain, contains('Custom callout text'));
        expect(plain, isNot(contains('"document"')));
      },
    );

    testWidgets(
      '6. Internal link diagnostics distinguish archived, trashed, renamed/missing targets safely; checklist toggles in read mode; keyboard shortcuts and autosave work end-to-end',
      (WidgetTester tester) async {
        final repo = _N63InMemoryNotesRepository();
        repo.seed(
          NoteEntity(
            id: 'note-host',
            title: 'N6.3 Host Note',
            content: NoteDocumentCodec.fromMarkdown(
              [
                '- [ ] Read mode todo',
                '',
                'Links: [[Active Target]], [[Archived Spec]], [[Trashed Draft]], [[Renamed Old Title]].',
              ].join('\n'),
            ),
            category: 'reference',
          ),
        );
        repo.seed(
          NoteEntity(
            id: 'note-active',
            title: 'Active Target',
            content: NoteDocumentCodec.fromMarkdown('Active target content.'),
            category: 'general',
          ),
        );
        repo.seed(
          NoteEntity(
            id: 'note-archived',
            title: 'Archived Spec',
            content: NoteDocumentCodec.fromMarkdown('Archived content.'),
            category: 'general',
            isArchived: true,
          ),
        );
        repo.seed(
          NoteEntity(
            id: 'note-trashed',
            title: 'Trashed Draft',
            content: NoteDocumentCodec.fromMarkdown('Trashed content.'),
            category: 'general',
            isTrashed: true,
          ),
        );

        final controller = NotesController(repository: repo);
        addTearDown(controller.dispose);
        await controller.loadNotes();

        // Active-only domain resolution rejects archived/trashed/missing while diagnostic helper classifies them
        expect(
          NoteLinksDomain.resolveInternalLink(
            'Archived Spec',
            controller.state.notes,
          ).status,
          NoteInternalLinkResolutionStatus.missing,
        );
        final diagArchived = NoteLinksDomain.findNonActiveInternalLinkMatches(
          'Archived Spec',
          controller.state.notes,
        );
        expect(diagArchived.hasArchived, isTrue);
        final diagTrashed = NoteLinksDomain.findNonActiveInternalLinkMatches(
          'Trashed Draft',
          controller.state.notes,
        );
        expect(diagTrashed.hasTrashed, isTrue);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: NotesView(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('N6.3 Host Note'));
        await tester.pumpAndSettle();

        // Opens directly in editable WYSIWYG surface without mode-switch chrome.
        expect(find.text('Edit text'), findsNothing);
        expect(find.text('Finish editing'), findsNothing);
        final editorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isTrue,
        );

        // Selecting archived link exposes Open chip with non-mutating archived guidance
        final linksNode = editorState.document.nodeAtPath(<int>[1])!;
        final linksText = linksNode.delta!.toPlainText();
        final selectArchived = editorState.updateSelectionWithReason(
          Selection.collapsed(
            Position(
              path: <int>[1],
              offset: linksText.indexOf('Archived Spec') + 2,
            ),
          ),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await selectArchived;
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Open Archived Spec'));
        await tester.tap(find.text('Open Archived Spec'));
        await tester.pump();
        expect(
          find.textContaining(
              'is archived. Open it from Archive or restore it first.'),
          findsOneWidget,
        );
        ScaffoldMessenger.of(
          tester.element(find.byType(AppFlowyEditor)),
        ).clearSnackBars();
        await tester.pumpAndSettle();

        // Selecting trashed link exposes Open chip with non-mutating Trash guidance
        final selectTrashed = editorState.updateSelectionWithReason(
          Selection.collapsed(
            Position(
              path: <int>[1],
              offset: linksText.indexOf('Trashed Draft') + 2,
            ),
          ),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await selectTrashed;
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Open Trashed Draft'));
        await tester.tap(find.text('Open Trashed Draft'));
        await tester.pump();
        expect(
          find.textContaining('is in Trash. Restore it from Trash first.'),
          findsOneWidget,
        );
        ScaffoldMessenger.of(
          tester.element(find.byType(AppFlowyEditor)),
        ).clearSnackBars();
        await tester.pumpAndSettle();

        // Interactive checklist toggles directly and persists via autosave
        final completeTodoButton = find.byTooltip('Mark item complete');
        expect(completeTodoButton, findsOneWidget);
        await tester.tap(completeTodoButton);
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pumpAndSettle();
        expect(
          NoteDocumentCodec.toMarkdown(repo.store['note-host']?.content),
          contains('- [x] Read mode todo'),
        );

        // Cursor on "Active Target" shows Open + contextual Change/Remove buttons
        final activeOffset = linksText.indexOf('Active Target') + 2;
        final activeSelection = editorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[1], offset: activeOffset)),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await activeSelection;
        expect(find.text('Open Active Target'), findsOneWidget);
        expect(find.byTooltip('Change internal link'), findsOneWidget);
        expect(find.byTooltip('Remove internal link'), findsOneWidget);

        // Unlink and Undo back to preserve target link, then navigate directly to Active Target
        final removeLinkButton = find.byTooltip('Remove internal link');
        await tester.ensureVisible(removeLinkButton);
        await tester.pump();
        await tester.tap(removeLinkButton);
        await tester.pumpAndSettle();
        expect(find.text('Open Active Target'), findsNothing);
        final undoButton = find.byTooltip('Undo');
        await tester.ensureVisible(undoButton);
        await tester.pump();
        await tester.tap(undoButton);
        await tester.pumpAndSettle();
        expect(find.text('Open Active Target'), findsOneWidget);

        // Structural edit (insert table) preserves existing internal links and autosaves after 600ms
        final tableSelection = editorState.updateSelectionWithReason(
          Selection.collapsed(
            Position(path: <int>[1], offset: linksNode.delta!.length),
          ),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await tableSelection;
        final moreFormattingButton = find.byTooltip('More formatting');
        await tester.ensureVisible(moreFormattingButton);
        await tester.pump();
        await tester.tap(moreFormattingButton);
        await tester.pumpAndSettle();
        final insertTableButton = find.byTooltip('Insert table');
        await tester.ensureVisible(insertTableButton);
        await tester.pump();
        await tester.tap(insertTableButton);
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pumpAndSettle();

        final savedContent = repo.store['note-host']?.content;
        expect(NoteDocumentCodec.isCanonicalDocumentJson(savedContent), isTrue);
        final savedLinks = NoteDocumentCodec.extractInternalLinks(savedContent);
        expect(
          savedLinks.map((ParsedNoteInternalLink l) => l.targetTitle),
          containsAll(<String>[
            'Active Target',
            'Archived Spec',
            'Trashed Draft',
            'Renamed Old Title',
          ]),
        );

        // Escape dismisses body selection/focus while keeping WYSIWYG surface editable
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isTrue,
        );
        expect(editorState.selection, isNull);

        // Placing cursor back on Active Target and tapping Open navigates cleanly
        final reselectActive = editorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[1], offset: activeOffset)),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await reselectActive;
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Open Active Target'));
        await tester.tap(find.text('Open Active Target'));
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(TextField, 'Active Target'),
          findsOneWidget,
        );
        expect(find.text('BACKLINKS (1)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '8. Heading keyboard shortcuts (H1-H3, Body, #..######) are consistent with toolbar, preserve text/selection, clamp H4-H6 to H3, and avoid duplicate handlers',
      (WidgetTester tester) async {
        final doc = Document.blank()
          ..insert(<int>[
            0
          ], <Node>[
            paragraphNode(text: 'Target heading line'),
            paragraphNode(text: 'Ordinary sibling paragraph'),
          ]);
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: DaywellAppFlowyNoteEditor(
                editorState: editorState,
                editable: true,
                viewportHeight: 420,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final editorFirst = tester.widget<AppFlowyEditor>(
          find.byType(AppFlowyEditor),
        );
        final cmdEvents = editorFirst.commandShortcutEvents;
        final charEvents = editorFirst.characterShortcutEvents;

        // No duplicate heading command handlers or formatSignToHeading entries.
        for (final key in const <String>[
          'toggle into Heading 1',
          'toggle into Heading 2',
          'toggle into Heading 3',
          'toggle Body',
        ]) {
          expect(
            cmdEvents.where((CommandShortcutEvent e) => e.key == key).length,
            1,
            reason: 'Expected exactly one handler for "$key"',
          );
        }
        expect(
          charEvents
              .where(
                (CharacterShortcutEvent e) => e.key == formatSignToHeading.key,
              )
              .length,
          1,
        );

        // Existing standard commands (undo/redo and all other non-replaced
        // commands) remain registered.
        expect(
          cmdEvents.any((CommandShortcutEvent e) => e.key == undoCommand.key),
          isTrue,
        );
        expect(
          cmdEvents.any((CommandShortcutEvent e) => e.key == redoCommand.key),
          isTrue,
        );
        final replacedKeys = <String>{
          'toggle into Heading 1',
          'toggle into Heading 2',
          'toggle into Heading 3',
          'toggle Body',
          showLinkMenuCommand.key,
        };
        for (final std in standardCommandShortcutEvents) {
          if (replacedKeys.contains(std.key)) continue;
          expect(
            cmdEvents.any((CommandShortcutEvent e) => e.key == std.key),
            isTrue,
            reason:
                'Expected standard command "${std.key}" to remain registered',
          );
        }

        // Conflicting legacy Shift-based aliases must NOT be registered.
        List<String> splitTokens(String? raw) => (raw ?? '')
            .split(',')
            .map((String s) => s.trim().toLowerCase())
            .where((String s) => s.isNotEmpty)
            .toList();

        final allTokens = cmdEvents
            .expand((CommandShortcutEvent e) => splitTokens(e.command))
            .toList();
        final mod = Platform.isMacOS ? 'cmd' : 'ctrl';
        for (final suffix in const <String>['t', 'g', 'j', 'b']) {
          final forbidden = '$mod+shift+$suffix';
          expect(
            allTokens,
            isNot(contains(forbidden)),
            reason: 'Conflicting legacy alias "$forbidden" must be removed',
          );
        }

        // Each primary shortcut has exactly one active handler.
        for (final digit in const <String>['1', '2', '3', '0']) {
          final token = '$mod+alt+$digit';
          expect(
            allTokens.where((String t) => t == token).length,
            1,
            reason: 'Expected exactly one active handler for "$token"',
          );
        }

        // Rebuilding editor reuses identical unmodifiable shortcut lists.
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: DaywellAppFlowyNoteEditor(
                editorState: editorState,
                editable: true,
                viewportHeight: 460,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final editorSecond = tester.widget<AppFlowyEditor>(
          find.byType(AppFlowyEditor),
        );
        expect(
          identical(
            editorFirst.commandShortcutEvents,
            editorSecond.commandShortcutEvents,
          ),
          isTrue,
        );
        expect(
          identical(
            editorFirst.characterShortcutEvents,
            editorSecond.characterShortcutEvents,
          ),
          isTrue,
        );

        CommandShortcutEvent findCmd(String key) =>
            cmdEvents.firstWhere((CommandShortcutEvent e) => e.key == key);

        // No selection -> returns ignored without mutating ordinary text.
        editorState.selection = null;
        expect(
          findCmd('toggle into Heading 1').handler(editorState),
          KeyEventResult.ignored,
        );
        expect(
          editorState.document.nodeAtPath(<int>[0])?.type,
          ParagraphBlockKeys.type,
        );

        // Verify H1, H2, H3 exact bindings & behavior preserve text, selection, and sibling.
        final midSelection = Selection.collapsed(
          Position(path: <int>[0], offset: 6),
        );
        editorState.selection = midSelection;

        for (final entry in const <(String, int, String, String)>[
          ('toggle into Heading 1', 1, 'ctrl+alt+1', 'cmd+alt+1'),
          ('toggle into Heading 2', 2, 'ctrl+alt+2', 'cmd+alt+2'),
          ('toggle into Heading 3', 3, 'ctrl+alt+3', 'cmd+alt+3'),
        ]) {
          final cmd = findCmd(entry.$1);
          expect(cmd.command, Platform.isMacOS ? entry.$4 : entry.$3);
          expect(cmd.handler(editorState), KeyEventResult.handled);
          await tester.pumpAndSettle();

          final node = editorState.document.nodeAtPath(<int>[0])!;
          expect(node.type, HeadingBlockKeys.type);
          expect(node.attributes[HeadingBlockKeys.level], entry.$2);
          expect(node.delta?.toPlainText(), 'Target heading line');
          expect(editorState.selection, midSelection);

          final snap = DaywellAppFlowyEditorCommands.inspectSelection(
            editorState,
          );
          expect(snap.heading1, entry.$2 == 1);
          expect(snap.heading2, entry.$2 == 2);
          expect(snap.heading3, entry.$2 == 3);
        }

        // Body shortcut (Ctrl/Cmd+Alt+0) converts back to paragraph with no stale level attr.
        final bodyCmd = findCmd('toggle Body');
        expect(bodyCmd.command, '$mod+alt+0');
        expect(bodyCmd.handler(editorState), KeyEventResult.handled);
        await tester.pumpAndSettle();

        final reverted = editorState.document.nodeAtPath(<int>[0])!;
        expect(reverted.type, ParagraphBlockKeys.type);
        expect(
            reverted.attributes.containsKey(HeadingBlockKeys.level), isFalse);
        expect(reverted.delta?.toPlainText(), 'Target heading line');
        expect(editorState.selection, midSelection);
        expect(
          editorState.document.nodeAtPath(<int>[1])?.delta?.toPlainText(),
          'Ordinary sibling paragraph',
        );

        // Calling Body on an already plain paragraph leaves text untouched.
        expect(bodyCmd.handler(editorState), KeyEventResult.handled);
        await tester.pumpAndSettle();
        expect(
          editorState.document.nodeAtPath(<int>[0])?.delta?.toPlainText(),
          'Target heading line',
        );

        // Typing `#### ` character shortcut clamps H4-H6 to H3 cleanly.
        final signEvent = charEvents.firstWhere(
          (CharacterShortcutEvent e) => e.key == formatSignToHeading.key,
        );
        final tx = editorState.transaction;
        tx.insertNode(<int>[2], paragraphNode(text: '####'));
        tx.afterSelection = Selection.collapsed(
          Position(path: <int>[2], offset: 4),
        );
        await editorState.apply(tx);

        final handled = await signEvent.handler(editorState);
        expect(handled, isTrue);
        await tester.pumpAndSettle();
        final clampedHeading = editorState.document.nodeAtPath(<int>[2])!;
        expect(clampedHeading.type, HeadingBlockKeys.type);
        expect(clampedHeading.attributes[HeadingBlockKeys.level], 3);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '9. Body shortcut (convertSelectionToParagraph) converts H1-H3 headings only and leaves all other block types unchanged',
      (WidgetTester tester) async {
        final headingsDoc = Document.blank()
          ..insert(<int>[
            0
          ], <Node>[
            headingNode(level: 1, delta: Delta()..insert('Heading One')),
            headingNode(level: 2, delta: Delta()..insert('Heading Two')),
            headingNode(level: 3, delta: Delta()..insert('Heading Three')),
            paragraphNode(text: 'Surrounding sibling'),
          ]);
        final headingsState = EditorState(document: headingsDoc);
        addTearDown(headingsState.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: DaywellAppFlowyNoteEditor(
                editorState: headingsState,
                editable: true,
                viewportHeight: 420,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final bodyCmd = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .commandShortcutEvents
            .firstWhere((CommandShortcutEvent e) => e.key == 'toggle Body');

        // 1. H1, H2, and H3 each convert cleanly to plain paragraph, removing
        //    stale level attributes while preserving text, cursor offset, and
        //    surrounding document content.
        for (final entry in const <(int, String, int)>[
          (0, 'Heading One', 4),
          (1, 'Heading Two', 5),
          (2, 'Heading Three', 6),
        ]) {
          final sel = Selection.collapsed(
            Position(path: <int>[entry.$1], offset: entry.$3),
          );
          headingsState.selection = sel;
          expect(bodyCmd.handler(headingsState), KeyEventResult.handled);
          await tester.pumpAndSettle();

          final node = headingsState.document.nodeAtPath(<int>[entry.$1])!;
          expect(node.type, ParagraphBlockKeys.type);
          expect(node.attributes.containsKey(HeadingBlockKeys.level), isFalse);
          expect(node.delta?.toPlainText(), entry.$2);
          expect(headingsState.selection, sel);
        }
        expect(
          headingsState.document.nodeAtPath(<int>[3])?.delta?.toPlainText(),
          'Surrounding sibling',
        );

        // 2. Non-heading block types (and table / table cell contents) remain
        //    completely unchanged with no spurious undo entries.
        final tableGrid = List<List<Node>>.generate(
          2,
          (_) => List<Node>.generate(2, (_) => paragraphNode()),
        );
        final nonHeadingDoc = Document.blank()
          ..insert(<int>[
            0
          ], <Node>[
            paragraphNode(text: 'Plain paragraph'),
            bulletedListNode(delta: Delta()..insert('Bullet item')),
            numberedListNode(delta: Delta()..insert('Numbered item')),
            todoListNode(checked: true, delta: Delta()..insert('Todo item')),
            quoteNode(delta: Delta()..insert('Quoted thought')),
            Node(
              type: 'code',
              attributes: <String, dynamic>{
                blockComponentDelta: (Delta()..insert('final x = 1;')).toJson(),
              },
            ),
            dividerNode(),
            Node(
              type: 'callout',
              attributes: <String, dynamic>{
                'icon': 'info',
                blockComponentDelta: (Delta()..insert('Callout note')).toJson(),
              },
            ),
            paragraphNode(text: 'Anchor for table'),
            TableNode.fromList<Node>(tableGrid).node,
          ]);
        final nonHeadingState = EditorState(document: nonHeadingDoc);
        addTearDown(nonHeadingState.dispose);
        expect(nonHeadingState.undoManager.undoStack.isNonEmpty, isFalse);

        final nonHeadingChecks = <(List<int>, String, String?)>[
          (<int>[0], ParagraphBlockKeys.type, 'Plain paragraph'),
          (<int>[1], BulletedListBlockKeys.type, 'Bullet item'),
          (<int>[2], NumberedListBlockKeys.type, 'Numbered item'),
          (<int>[3], TodoListBlockKeys.type, 'Todo item'),
          (<int>[4], QuoteBlockKeys.type, 'Quoted thought'),
          (<int>[5], 'code', 'final x = 1;'),
          (<int>[6], DividerBlockKeys.type, null),
          (<int>[7], 'callout', 'Callout note'),
          (<int>[9], TableBlockKeys.type, null),
        ];

        for (final check in nonHeadingChecks) {
          final path = check.$1;
          final expectedType = check.$2;
          final expectedText = check.$3;
          nonHeadingState.selection = Selection.collapsed(
            Position(path: path, offset: 0),
          );
          expect(bodyCmd.handler(nonHeadingState), KeyEventResult.handled);
          await _pumpFrame(tester);

          final after = nonHeadingState.document.nodeAtPath(path)!;
          expect(
            after.type,
            expectedType,
            reason: 'Body shortcut must not convert "$expectedType" block',
          );
          if (expectedText != null) {
            expect(after.delta?.toPlainText(), expectedText);
          }
        }
        // Todo checked attribute preserved and no undo entry pushed.
        expect(
          nonHeadingState.document
              .nodeAtPath(<int>[3])!.attributes[TodoListBlockKeys.checked],
          isTrue,
        );

        // Table cell and its inner paragraph remain unchanged.
        final tableNode = nonHeadingState.document.nodeAtPath(<int>[9])!;
        expect(tableNode.type, TableBlockKeys.type);
        final firstCell = tableNode.children.first;
        expect(firstCell.type, TableCellBlockKeys.type);
        final firstCellParagraph = firstCell.children.first;

        for (final targetPath in <List<int>>[
          firstCell.path,
          firstCellParagraph.path,
        ]) {
          nonHeadingState.selection = Selection.collapsed(
            Position(path: targetPath, offset: 0),
          );
          expect(bodyCmd.handler(nonHeadingState), KeyEventResult.handled);
          await _pumpFrame(tester);
        }
        expect(
          nonHeadingState.document.nodeAtPath(<int>[9])?.type,
          TableBlockKeys.type,
        );
        expect(
          nonHeadingState.document.nodeAtPath(firstCell.path)?.type,
          TableCellBlockKeys.type,
        );
        expect(
          nonHeadingState.document.nodeAtPath(firstCellParagraph.path)?.type,
          ParagraphBlockKeys.type,
        );
        expect(nonHeadingState.undoManager.undoStack.isNonEmpty, isFalse);

        // 3. Mixed multi-block selection converts only headings and leaves
        //    interleaved bulleted list and quote blocks intact.
        final mixedDoc = Document.blank()
          ..insert(<int>[
            0
          ], <Node>[
            headingNode(level: 1, delta: Delta()..insert('Top H1')),
            bulletedListNode(delta: Delta()..insert('Keep bullet')),
            headingNode(level: 2, delta: Delta()..insert('Mid H2')),
            quoteNode(delta: Delta()..insert('Keep quote')),
          ]);
        final mixedState = EditorState(document: mixedDoc);
        try {
          mixedState.selection = Selection(
            start: Position(path: <int>[0], offset: 0),
            end: Position(path: <int>[3], offset: 4),
          );
          await DaywellAppFlowyEditorCommands.convertSelectionToParagraph(
            mixedState,
          );
          await tester.pump(const Duration(milliseconds: 100));
          expect(
            mixedState.document.nodeAtPath(<int>[0])?.type,
            ParagraphBlockKeys.type,
          );
          expect(
            mixedState.document
                .nodeAtPath(<int>[0])
                ?.attributes
                .containsKey(HeadingBlockKeys.level),
            isFalse,
          );
          expect(
            mixedState.document.nodeAtPath(<int>[1])?.type,
            BulletedListBlockKeys.type,
          );
          expect(
            mixedState.document.nodeAtPath(<int>[2])?.type,
            ParagraphBlockKeys.type,
          );
          expect(
            mixedState.document
                .nodeAtPath(<int>[2])
                ?.attributes
                .containsKey(HeadingBlockKeys.level),
            isFalse,
          );
          expect(
            mixedState.document.nodeAtPath(<int>[3])?.type,
            QuoteBlockKeys.type,
          );
        } finally {
          mixedState.dispose();
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '10. External link safety enforces URL parsing on insertion and activation, blocks unsafe canonical docs and shortcuts, preserves internal links, and never crashes on rejected/failing activation',
      (WidgetTester tester) async {
        // 1. Valid HTTP, HTTPS, and mailto URLs pass validation.
        for (final valid in const <String>[
          'https://daywell.example/docs?q=1#top',
          'http://example.com:8080/path',
          '  https://example.org/trimmed  ',
          'mailto:support@daywell.example',
        ]) {
          expect(
            NoteDocumentCodec.sanitizeUrl(valid),
            valid.trim(),
            reason: 'Expected valid URL "$valid" to pass sanitizeUrl',
          );
        }

        // 2. Dangerous schemes, malformed authorities/ports, and relative URLs fail closed.
        for (final unsafe in const <String>[
          'javascript:alert(1)',
          'JaVaScRiPt:alert(1)',
          'data:text/html,<script>alert(1)</script>',
          'file:///etc/passwd',
          'vbscript:msgbox(1)',
          'tel:+251911000000',
          'intent://scan/#Intent;end',
          'ftp://example.com/archive.zip',
          'blob:https://example.com/1234',
          '/relative/path',
          './local.html',
          '../parent',
          'example.com/no-scheme',
          '//protocol-relative.example/phish',
          'https://',
          'https://:80',
          'https://user@',
          'https://user:pass@',
          'https://example.com:notaport',
          'https://example.com:99999',
          'https://[invalid',
          'https://example.com\\backslash',
          'https://example.com"quote',
          'https://example.com<tag>',
          'mailto:',
          'mailto:bad<x>@example.com',
          '',
          '   ',
        ]) {
          expect(
            NoteDocumentCodec.sanitizeUrl(unsafe),
            isNull,
            reason: 'Expected unsafe/malformed URL "$unsafe" to be rejected',
          );
        }

        // 3. Canonical document containing pre-existing unsafe, relative, malformed,
        //    valid external links, and an internal note link.
        final canonicalJson = jsonEncode(<String, dynamic>{
          'document': <String, dynamic>{
            'type': 'page',
            'children': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'paragraph',
                'data': <String, dynamic>{
                  'delta': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'insert': 'Safe HTTPS',
                      'attributes': <String, dynamic>{
                        'href': 'https://daywell.example/safe',
                      },
                    },
                    <String, dynamic>{'insert': ' | '},
                    <String, dynamic>{
                      'insert': 'Bad JS',
                      'attributes': <String, dynamic>{
                        'href': 'javascript:alert(1)',
                      },
                    },
                    <String, dynamic>{'insert': ' | '},
                    <String, dynamic>{
                      'insert': 'Bad File',
                      'attributes': <String, dynamic>{
                        'href': 'file:///etc/passwd',
                      },
                    },
                    <String, dynamic>{'insert': ' | '},
                    <String, dynamic>{
                      'insert': 'Bad Rel',
                      'attributes': <String, dynamic>{
                        'href': '/relative/secret',
                      },
                    },
                    <String, dynamic>{'insert': ' | '},
                    <String, dynamic>{
                      'insert': 'Bad Port',
                      'attributes': <String, dynamic>{
                        'href': 'https://example.com:99999',
                      },
                    },
                    <String, dynamic>{'insert': ' | '},
                    <String, dynamic>{
                      'insert': 'Internal Target',
                      'attributes': <String, dynamic>{
                        NoteDocumentCodec.internalLinkAttributeKey:
                            'Internal Target',
                      },
                    },
                  ],
                },
              },
              <String, dynamic>{
                'type': 'paragraph',
                'data': <String, dynamic>{
                  'delta': <Map<String, dynamic>>[
                    <String, dynamic>{'insert': 'Surrounding body text'},
                  ],
                },
              },
            ],
          },
        });

        final doc =
            DaywellAppFlowyDocumentAdapter.decodeDocument(canonicalJson);
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        final openedUrls = <String>[];
        var shouldThrowOnOpen = false;
        final openedInternalTargets = <String>[];

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: DaywellAppFlowyNoteEditor(
                editorState: editorState,
                editable: true,
                viewportHeight: 420,
                onOpenExternalUrl: (String url) {
                  if (shouldThrowOnOpen) {
                    throw StateError('Simulated launcher failure');
                  }
                  openedUrls.add(url);
                },
                onOpenInternalNote: (NoteEntity note) {
                  openedInternalTargets.add(note.title);
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final appFlowyWidget = tester.widget<AppFlowyEditor>(
          find.byType(AppFlowyEditor),
        );
        final cmdEvents = appFlowyWidget.commandShortcutEvents;
        final charEvents = appFlowyWidget.characterShortcutEvents;

        // AppFlowy's unsanitized built-in showLinkMenuCommand must be removed.
        expect(
          cmdEvents.any(
            (CommandShortcutEvent e) => e.key == showLinkMenuCommand.key,
          ),
          isFalse,
        );

        // openInlineLinkCommand and openLinksCommand must be replaced with
        // Daywell's validated handlers (not calling AppFlowy's unsafe launcher).
        final inlineOpenCmd = cmdEvents.firstWhere(
          (CommandShortcutEvent e) => e.key == openInlineLinkCommand.key,
        );
        final multiOpenCmd = cmdEvents.firstWhere(
          (CommandShortcutEvent e) => e.key == openLinksCommand.key,
        );
        expect(identical(inlineOpenCmd, openInlineLinkCommand), isFalse);
        expect(identical(multiOpenCmd, openLinksCommand), isFalse);

        final firstLineText =
            editorState.document.nodeAtPath(<int>[0])!.delta!.toPlainText();

        // Triggering openLinks across the entire paragraph activates ONLY the
        // valid HTTPS link and ignores javascript:, file:, relative, and bad-port links.
        editorState.selection = Selection(
          start: Position(path: <int>[0], offset: 0),
          end: Position(path: <int>[0], offset: firstLineText.length),
        );
        expect(multiOpenCmd.handler(editorState), KeyEventResult.handled);
        expect(openedUrls, <String>['https://daywell.example/safe']);

        // Triggering openInlineLink directly on an unsafe link activates nothing.
        openedUrls.clear();
        final badJsStart = firstLineText.indexOf('Bad JS');
        editorState.selection = Selection(
          start: Position(path: <int>[0], offset: badJsStart),
          end: Position(path: <int>[0], offset: badJsStart + 'Bad JS'.length),
        );
        expect(inlineOpenCmd.handler(editorState), KeyEventResult.handled);
        expect(openedUrls, isEmpty);

        // A throwing external URL handler must not crash the editor.
        shouldThrowOnOpen = true;
        editorState.selection = Selection(
          start: Position(path: <int>[0], offset: 0),
          end: Position(path: <int>[0], offset: 'Safe HTTPS'.length),
        );
        expect(inlineOpenCmd.handler(editorState), KeyEventResult.handled);
        expect(tester.takeException(), isNull);
        shouldThrowOnOpen = false;

        // Markdown link character shortcut `)` must NOT be AppFlowy's raw handler.
        expect(
          charEvents.any(
            (CharacterShortcutEvent e) =>
                identical(e, formatMarkdownLinkToLink),
          ),
          isFalse,
        );
        final linkCharEvent = charEvents.firstWhere(
          (CharacterShortcutEvent e) =>
              e.key == 'daywell_format_markdown_link_to_link',
        );

        // Typing `[Evil](javascript:alert(1)` + `)` is rejected; text stays plain.
        final txUnsafe = editorState.transaction;
        txUnsafe.insertNode(
          <int>[2],
          paragraphNode(text: '[Evil](javascript:alert(1)'),
        );
        txUnsafe.afterSelection = Selection.collapsed(
          Position(path: <int>[2], offset: '[Evil](javascript:alert(1)'.length),
        );
        await editorState.apply(txUnsafe);
        expect(await linkCharEvent.handler(editorState), isFalse);
        final unsafeOps = editorState.document
            .nodeAtPath(<int>[2])!
            .delta!
            .whereType<TextInsert>()
            .toList();
        expect(
          unsafeOps.any(
            (TextInsert op) => op.attributes?[BuiltInAttributeKey.href] != null,
          ),
          isFalse,
        );

        // Typing `[Good](https://daywell.example/ok` + `)` creates safe href and preserves label.
        final txSafe = editorState.transaction;
        txSafe.insertNode(
          <int>[3],
          paragraphNode(text: '[Good](https://daywell.example/ok'),
        );
        txSafe.afterSelection = Selection.collapsed(
          Position(
            path: <int>[3],
            offset: '[Good](https://daywell.example/ok'.length,
          ),
        );
        await editorState.apply(txSafe);
        expect(await linkCharEvent.handler(editorState), isTrue);
        final safeNode = editorState.document.nodeAtPath(<int>[3])!;
        expect(safeNode.delta!.toPlainText(), 'Good');
        expect(
          safeNode.delta!
              .whereType<TextInsert>()
              .first
              .attributes?[BuiltInAttributeKey.href],
          'https://daywell.example/ok',
        );

        // setOrUpdateExternalLink rejects malformed/relative/unsafe URLs without mutating text.
        editorState.selection = Selection(
          start: Position(path: <int>[1], offset: 0),
          end: Position(path: <int>[1], offset: 'Surrounding'.length),
        );
        expect(
          await DaywellAppFlowyEditorCommands.setOrUpdateExternalLink(
            editorState,
            rawUrl: '/relative/path',
            label: 'Changed',
          ),
          isFalse,
        );
        expect(
          await DaywellAppFlowyEditorCommands.setOrUpdateExternalLink(
            editorState,
            rawUrl: 'https://:80',
            label: 'Changed',
          ),
          isFalse,
        );
        expect(
          editorState.document.nodeAtPath(<int>[1])?.delta?.toPlainText(),
          'Surrounding body text',
        );

        // Switch to read mode: internal link still routes via onOpenInternalLink
        // and is never treated as an external URL; unsafe links render plain text.
        final targetNote = NoteEntity(
          id: 'note-internal-1c',
          title: 'Internal Target',
          content: NoteDocumentCodec.fromMarkdown('Target content'),
          category: 'general',
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: DaywellAppFlowyNoteEditor(
                editorState: editorState,
                editable: false,
                viewportHeight: 420,
                notes: <NoteEntity>[targetNote],
                onOpenExternalUrl: (String url) => openedUrls.add(url),
                onOpenInternalNote: (NoteEntity note) =>
                    openedInternalTargets.add(note.title),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        openedUrls.clear();
        await tester.tap(find.byTooltip('Open "Internal Target"'));
        await tester.pump();
        expect(openedInternalTargets, <String>['Internal Target']);
        expect(openedUrls, isEmpty);

        // Link text and surrounding document content remain preserved.
        expect(firstLineText, contains('Bad JS'));
        expect(firstLineText, contains('Bad File'));
        expect(firstLineText, contains('Bad Rel'));
        expect(firstLineText, contains('Bad Port'));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '11. Table command shortcuts are registered once without duplicates, stay stable across rebuilds, and preserve table operations plus undo/redo/heading/link shortcuts',
      (WidgetTester tester) async {
        final doc = Document.blank()
          ..insert(<int>[0], <Node>[paragraphNode(text: 'Before table')]);
        final editorState = EditorState(document: doc);
        var editorDisposed = false;
        addTearDown(() {
          if (!editorDisposed) {
            editorState.dispose();
          }
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: DaywellAppFlowyNoteEditor(
                editorState: editorState,
                editable: true,
                viewportHeight: 420,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final firstEditor = tester.widget<AppFlowyEditor>(
          find.byType(AppFlowyEditor),
        );
        final cmdEvents = firstEditor.commandShortcutEvents;

        // Every table command from AppFlowy's tableCommands must be registered
        // exactly once (by key and instance identity).
        expect(tableCommands, isNotEmpty);
        for (final tableCmd in tableCommands) {
          expect(
            cmdEvents
                .where((CommandShortcutEvent e) => e.key == tableCmd.key)
                .length,
            1,
            reason:
                'Expected exactly one registration for table command "${tableCmd.key}"',
          );
          expect(
            cmdEvents
                .where((CommandShortcutEvent e) => identical(e, tableCmd))
                .length,
            1,
            reason:
                'Expected identical instance once for table command "${tableCmd.key}"',
          );
        }

        // Rebuilding editor preserves identical shortcut list without multiplying handlers.
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: DaywellAppFlowyNoteEditor(
                editorState: editorState,
                editable: true,
                viewportHeight: 480,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final rebuiltEditor = tester.widget<AppFlowyEditor>(
          find.byType(AppFlowyEditor),
        );
        expect(
          identical(
            firstEditor.commandShortcutEvents,
            rebuiltEditor.commandShortcutEvents,
          ),
          isTrue,
        );

        // Existing undo/redo, heading/Body, and safe link shortcuts remain registered once.
        for (final requiredKey in <String>[
          undoCommand.key,
          redoCommand.key,
          'toggle into Heading 1',
          'toggle into Heading 2',
          'toggle into Heading 3',
          'toggle Body',
          openInlineLinkCommand.key,
          openLinksCommand.key,
        ]) {
          expect(
            rebuiltEditor.commandShortcutEvents
                .where((CommandShortcutEvent e) => e.key == requiredKey)
                .length,
            1,
            reason: 'Expected exactly one handler for "$requiredKey"',
          );
        }
        expect(
          rebuiltEditor.commandShortcutEvents.any(
            (CommandShortcutEvent e) => e.key == showLinkMenuCommand.key,
          ),
          isFalse,
        );

        // Table insertion, row/column operations, cell editing, and navigation continue working.
        final initSel = editorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[0], offset: 12)),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await initSel;

        expect(
          await DaywellAppFlowyEditorCommands.insertTable(
            editorState,
            rows: 2,
            cols: 2,
          ),
          isTrue,
        );
        await tester.pumpAndSettle();

        var snap = DaywellAppFlowyEditorCommands.inspectSelection(editorState);
        expect(snap.inTable, isTrue);
        expect(snap.tableRowsLen, 2);
        expect(snap.tableColsLen, 2);
        expect(snap.tableRowIndex, 0);
        expect(snap.tableColIndex, 0);

        final cellNode =
            editorState.document.nodeAtPath(editorState.selection!.start.path)!;
        final editTx = editorState.transaction..insertText(cellNode, 0, 'Cell');
        await editorState.apply(editTx);
        await tester.pumpAndSettle();
        expect(cellNode.delta?.toPlainText(), 'Cell');

        final forwardNav = DaywellAppFlowyEditorCommands.navigateTableCell(
          editorState,
          forward: true,
        );
        await tester.pump();
        expect(await forwardNav, isTrue);
        snap = DaywellAppFlowyEditorCommands.inspectSelection(editorState);
        expect(snap.tableRowIndex, 0);
        expect(snap.tableColIndex, 1);

        expect(
          await DaywellAppFlowyEditorCommands.insertTableRow(editorState),
          isTrue,
        );
        expect(
          await DaywellAppFlowyEditorCommands.insertTableColumn(editorState),
          isTrue,
        );
        snap = DaywellAppFlowyEditorCommands.inspectSelection(editorState);
        expect(snap.tableRowsLen, 3);
        expect(snap.tableColsLen, 3);

        expect(
          await DaywellAppFlowyEditorCommands.removeTableColumn(editorState),
          isTrue,
        );
        expect(
          await DaywellAppFlowyEditorCommands.removeTableRow(editorState),
          isTrue,
        );
        snap = DaywellAppFlowyEditorCommands.inspectSelection(editorState);
        expect(snap.tableRowsLen, 2);
        expect(snap.tableColsLen, 2);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
        editorState.dispose();
        editorDisposed = true;
      },
    );
  });
}
