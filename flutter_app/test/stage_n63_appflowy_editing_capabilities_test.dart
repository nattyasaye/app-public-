import 'dart:convert';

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

        // Read-mode tooltips distinguish archived, trashed, and missing links
        expect(find.byTooltip('Archived note: Archived Spec'), findsOneWidget);
        expect(find.byTooltip('Trashed note: Trashed Draft'), findsOneWidget);
        expect(
          find.byTooltip('Note not found: Renamed Old Title'),
          findsOneWidget,
        );

        // Tapping archived link shows non-mutating archived guidance
        await tester.tap(find.byTooltip('Archived note: Archived Spec'));
        await tester.pump();
        expect(
          find.textContaining(
              'is archived. Open it from Archive or restore it first.'),
          findsOneWidget,
        );

        // Tapping trashed link shows non-mutating Trash guidance
        await tester.tap(find.byTooltip('Trashed note: Trashed Draft'));
        await tester.pump();
        expect(
          find.textContaining('is in Trash. Restore it from Trash first.'),
          findsOneWidget,
        );
        ScaffoldMessenger.of(
          tester.element(find.byType(AppFlowyEditor)),
        ).clearSnackBars();
        await tester.pumpAndSettle();

        // Interactive checklist toggles in Read mode and persists via autosave
        final completeTodoButton = find.byTooltip('Mark item complete');
        expect(completeTodoButton, findsOneWidget);
        await tester.tap(completeTodoButton);
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pumpAndSettle();
        expect(
          NoteDocumentCodec.toMarkdown(repo.store['note-host']?.content),
          contains('- [x] Read mode todo'),
        );

        // Enter edit mode -> target preservation & structural table/formatting edits autosave cleanly
        await tester.tap(find.text('Edit text'));
        await tester.pumpAndSettle();
        final editorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;

        // Cursor on "Active Target" shows Open + contextual Change/Remove buttons
        final linksNode = editorState.document.nodeAtPath(<int>[1])!;
        final activeOffset =
            linksNode.delta!.toPlainText().indexOf('Active Target') + 2;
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

        // Escape exits edit mode cleanly back to read mode
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isFalse,
        );

        // Tapping Active Target opens target note and shows backlink from N6.3 Host Note
        await tester.tap(find.byTooltip('Open "Active Target"'));
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(TextField, 'Active Target'),
          findsOneWidget,
        );
        expect(find.text('BACKLINKS (1)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
