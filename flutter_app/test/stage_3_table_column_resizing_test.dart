import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_table_block.dart';

import 'support/notes_block_layout_test_harness.dart';

Node _makeTable({
  required int cols,
  required int rows,
  List<double>? colWidths,
  String prefix = 'C',
}) {
  final grid = List<List<Node>>.generate(
    cols,
    (int c) => List<Node>.generate(
      rows,
      (int r) => paragraphNode(text: '$prefix$r$c'),
    ),
  );
  final node = TableNode.fromList<Node>(grid).node;
  if (colWidths != null) {
    final attrs = Map<String, dynamic>.from(node.attributes)
      ..[NoteDocumentCodec.tableColWidthsKey] = colWidths;
    return Node(type: node.type, attributes: attrs, children: node.children);
  }
  return node;
}

double _sumWidths(List<double> widths) {
  return widths.fold<double>(0.0, (double acc, double w) => acc + w);
}

List<double> _storedWidths(Node tableNode) {
  final raw = tableNode.attributes[NoteDocumentCodec.tableColWidthsKey];
  final colsLen = tableNode.attributes[TableBlockKeys.colsLen] as int? ?? 0;
  return NoteDocumentCodec.normalizeTableColumnWidths(raw, colsLen: colsLen);
}

void main() {
  group('Stage 3 — Notes Table Column Resizing', () {
    test(
      '1. Pure width math clamps min/max, preserves total width on internal boundaries, resizes last column, and handles malformed input',
      () {
        final defaults = NoteDocumentCodec.normalizeTableColumnWidths(
          null,
          colsLen: 3,
        );
        expect(defaults, equals(<double>[120.0, 120.0, 120.0]));

        // First/middle boundary resize preserves total width (360.0).
        final afterFirst = NoteDocumentCodec.resizeTableColumnsForBoundary(
          defaults,
          boundaryIndex: 0,
          delta: 30.0,
        );
        expect(afterFirst, equals(<double>[150.0, 90.0, 120.0]));
        expect(_sumWidths(afterFirst), closeTo(360.0, 0.001));

        // Middle boundary respects minimum width (72.0).
        final clampedMin = NoteDocumentCodec.resizeTableColumnsForBoundary(
          defaults,
          boundaryIndex: 1,
          delta: 200.0,
        );
        expect(clampedMin[1], closeTo(168.0, 0.001));
        expect(
            clampedMin[2], closeTo(NoteDocumentCodec.minTableColWidth, 0.001));
        expect(_sumWidths(clampedMin), closeTo(360.0, 0.001));

        // Last-column trailing edge clamps to max (600.0) and min (72.0).
        final lastMax = NoteDocumentCodec.resizeTableColumnsForBoundary(
          defaults,
          boundaryIndex: 2,
          delta: 999.0,
        );
        expect(lastMax[2], closeTo(NoteDocumentCodec.maxTableColWidth, 0.001));
        final lastMin = NoteDocumentCodec.resizeTableColumnsForBoundary(
          defaults,
          boundaryIndex: 2,
          delta: -999.0,
        );
        expect(lastMin[2], closeTo(NoteDocumentCodec.minTableColWidth, 0.001));

        // Malformed entries safely fall back to default / clamped bounds.
        final sanitized = NoteDocumentCodec.normalizeTableColumnWidths(
          <dynamic>[-10, double.nan, 'bad', 9999],
          colsLen: 4,
        );
        expect(
          sanitized,
          equals(<double>[
            NoteDocumentCodec.minTableColWidth,
            NoteDocumentCodec.defaultTableColWidth,
            NoteDocumentCodec.defaultTableColWidth,
            NoteDocumentCodec.maxTableColWidth,
          ]),
        );

        // Insert & remove column helpers keep metadata aligned.
        final inserted = NoteDocumentCodec.insertTableColumnWidth(
          <double>[200.0, 96.0],
          currentColsLen: 2,
          insertIndex: 1,
        );
        expect(inserted, equals(<double>[200.0, 120.0, 96.0]));

        final removed = NoteDocumentCodec.removeTableColumnWidth(
          inserted,
          currentColsLen: 3,
          removeIndex: 0,
        );
        expect(removed, equals(<double>[120.0, 96.0]));
      },
    );

    test(
      '2. Canonical JSON serialization round-trips widths, preserves legacy width-less tables, omits widths in Markdown/GFM export, and excludes width metadata from plain text',
      () {
        final doc = Document.blank()
          ..insert(
            <int>[0],
            <Node>[
              _makeTable(
                cols: 3,
                rows: 2,
                colWidths: <double>[180.0, 96.0, 210.0],
                prefix: 'A',
              ),
              _makeTable(cols: 2, rows: 2, prefix: 'B'),
            ],
          );

        final jsonStr = DaywellAppFlowyDocumentAdapter.encodeDocumentJson(doc);
        expect(NoteDocumentCodec.isCanonicalDocumentJson(jsonStr), isTrue);

        final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
        final children =
            (decoded['document'] as Map<String, dynamic>)['children'] as List;
        final table0Data = (children[0] as Map<String, dynamic>)['data'] as Map;
        final table1Data = (children[1] as Map<String, dynamic>)['data'] as Map;
        expect(
          table0Data[NoteDocumentCodec.tableColWidthsKey],
          equals(<double>[180.0, 96.0, 210.0]),
        );
        expect(
          table1Data.containsKey(NoteDocumentCodec.tableColWidthsKey),
          isFalse,
        );

        // Round-trip back into Document keeps widths independent per table.
        final restored = DaywellAppFlowyDocumentAdapter.decodeDocument(jsonStr);
        expect(_storedWidths(restored.root.children[0]),
            equals(<double>[180.0, 96.0, 210.0]));
        expect(_storedWidths(restored.root.children[1]),
            equals(<double>[120.0, 120.0]));

        // Markdown/GFM export omits width metadata cleanly.
        final mdFromAdapter =
            DaywellAppFlowyDocumentAdapter.toMarkdown(restored);
        final mdFromCodec = NoteDocumentCodec.toMarkdown(jsonStr);
        for (final md in <String>[mdFromAdapter, mdFromCodec]) {
          expect(md, isNot(contains(NoteDocumentCodec.tableColWidthsKey)));
          expect(md, isNot(contains('180')));
          expect(md, isNot(contains('210')));
          expect(md, contains('| A00 | A01 | A02 |'));
          expect(md, contains('| B00 | B01 |'));
        }

        // Plain-text extraction excludes width numbers.
        final plainText = NoteDocumentCodec.toPlainText(jsonStr);
        expect(plainText, isNot(contains('180')));
        expect(plainText, isNot(contains('210')));
        expect(plainText, contains('A00'));

        // Importing Markdown table yields default widths (no metadata key).
        final reimported =
            DaywellAppFlowyDocumentAdapter.fromMarkdown(mdFromCodec);
        expect(
          reimported.root.children[0].attributes
              .containsKey(NoteDocumentCodec.tableColWidthsKey),
          isFalse,
        );
        expect(
          _storedWidths(reimported.root.children[0]),
          equals(<double>[120.0, 120.0, 120.0]),
        );
      },
    );

    testWidgets(
      '3. Dragging first, middle, and last column handles previews live, commits once on drag end, preserves total width on internal boundaries, and hides handles in Read mode',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(600, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = Document.blank()
          ..insert(
            <int>[0],
            <Node>[_makeTable(cols: 3, rows: 2)],
          );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        var transactionCount = 0;
        final sub = editorState.transactionStream.listen((event) {
          if (event.$1 == TransactionTime.after) {
            transactionCount++;
          }
        });
        addTearDown(sub.cancel);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Handles have generous touch targets (24-48dp).
        final handle0 = find
            .byKey(const ValueKey<String>('daywell_table_resize_handle_0_0'));
        final handle1 = find
            .byKey(const ValueKey<String>('daywell_table_resize_handle_0_1'));
        final handle2 = find
            .byKey(const ValueKey<String>('daywell_table_resize_handle_0_2'));
        expect(handle0, findsOneWidget);
        expect(handle1, findsOneWidget);
        expect(handle2, findsOneWidget);
        expect(
          tester.getRect(handle0).width,
          inInclusiveRange(24.0, 48.0),
        );

        // Drag boundary 0 right in two increments: preview updates, 1 commit on end.
        final gesture = await tester.startGesture(tester.getCenter(handle0));
        await gesture.moveBy(const Offset(22.0, 0.0));
        await tester.pump();
        await gesture.moveBy(const Offset(8.0, 0.0));
        await tester.pump();
        expect(transactionCount, equals(0));
        final previewCell0 = tester.getRect(
          find.byKey(const ValueKey<String>('daywell_table_cell_0_0_0')),
        );
        expect(previewCell0.width, closeTo(150.0, 1.5));

        await gesture.up();
        await tester.pumpAndSettle();
        expect(transactionCount, equals(1));
        expect(
          _storedWidths(editorState.document.root.children[0]),
          equals(<double>[150.0, 90.0, 120.0]),
        );

        // Drag middle boundary (1) left by 20px.
        await tester.drag(handle1, const Offset(-20.0, 0.0));
        await tester.pumpAndSettle();
        expect(
          _storedWidths(editorState.document.root.children[0]),
          equals(<double>[150.0, 72.0, 138.0]),
        );
        expect(
          _sumWidths(_storedWidths(editorState.document.root.children[0])),
          closeTo(360.0, 0.01),
        );

        // Drag trailing handle (2) right by 40px to widen last column.
        await tester.drag(handle2, const Offset(40.0, 0.0));
        await tester.pumpAndSettle();
        expect(
          _storedWidths(editorState.document.root.children[0]),
          equals(<double>[150.0, 72.0, 178.0]),
        );

        // Read mode hides resize handles while rendering persisted widths.
        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: false,
          ),
        );
        await tester.pumpAndSettle();
        expect(handle0, findsNothing);
        expect(handle1, findsNothing);
        expect(handle2, findsNothing);
        expect(
          tester
              .getRect(
                find.byKey(const ValueKey<String>('daywell_table_cell_0_0_0')),
              )
              .width,
          closeTo(150.0, 1.5),
        );
        expect(
          tester
              .getRect(
                find.byKey(const ValueKey<String>('daywell_table_cell_0_0_2')),
              )
              .width,
          closeTo(178.0, 1.5),
        );
      },
    );

    testWidgets(
      '4. Accessible custom semantics actions resize columns without dragging, and multiple tables keep independent widths',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(600, 1000);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = Document.blank()
          ..insert(
            <int>[0],
            <Node>[
              _makeTable(cols: 2, rows: 2, prefix: 'T1_'),
              paragraphNode(text: 'Between tables'),
              _makeTable(
                cols: 2,
                rows: 2,
                colWidths: <double>[200.0, 100.0],
                prefix: 'T2_',
              ),
            ],
          );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            buildNotesBlockLayoutEditorHarness(
              editorState: editorState,
              editable: true,
            ),
          );
          await tester.pumpAndSettle();

          final handle0Finder = find.byKey(
            const ValueKey<String>('daywell_table_resize_handle_0_0'),
          );
          final handleSemantics = tester.widget<Semantics>(
            find.descendant(
              of: handle0Finder,
              matching: find.byType(Semantics),
            ),
          );
          expect(
            handleSemantics.properties.label,
            equals('Resize column 1 and column 2 boundary'),
          );
          final customActions =
              handleSemantics.properties.customSemanticsActions;
          expect(customActions, isNotNull);

          CustomSemanticsAction? widenAction;
          CustomSemanticsAction? narrowAction;
          for (final action in customActions!.keys) {
            if (action.label == 'Widen column 1') widenAction = action;
            if (action.label == 'Narrow column 1') narrowAction = action;
          }
          expect(widenAction, isNotNull);
          expect(narrowAction, isNotNull);

          customActions[widenAction!]!.call();
          await tester.pumpAndSettle();
          expect(
            _storedWidths(editorState.document.root.children[0]),
            equals(<double>[
              120.0 + DaywellTableMetrics.accessibleResizeStep,
              120.0 - DaywellTableMetrics.accessibleResizeStep,
            ]),
          );
          // Second table remains completely untouched.
          expect(
            _storedWidths(editorState.document.root.children[2]),
            equals(<double>[200.0, 100.0]),
          );
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      '5. Insert column, remove column, undo/redo, and cell editing keep column width metadata aligned',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(600, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = Document.blank()
          ..insert(
            <int>[0],
            <Node>[
              _makeTable(
                cols: 2,
                rows: 2,
                colWidths: <double>[168.0, 96.0],
                prefix: 'E',
              ),
            ],
          );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
          ),
        );
        await tester.pumpAndSettle();

        // Focus cell (0, 0) and edit text inside the cell.
        final cell00Para =
            editorState.document.root.children[0].children[0].children.first;
        await setEditorSelection(
          tester,
          editorState,
          Selection.collapsed(
            Position(path: List<int>.from(cell00Para.path), offset: 0),
          ),
        );
        final editTx = editorState.transaction;
        editTx.insertText(cell00Para, 0, 'Hi ');
        await editorState.apply(editTx);
        await tester.pumpAndSettle();
        expect(
          editorState.document.root.children[0].children[0].children.first.delta
              ?.toPlainText(),
          equals('Hi E00'),
        );

        // Resize boundary 0 and verify undo/redo restores exact widths.
        final tableNode = editorState.document.root.children[0];
        expect(
          await DaywellAppFlowyEditorCommands.resizeTableColumnBoundary(
            editorState,
            tableNode,
            boundaryIndex: 0,
            delta: 24.0,
          ),
          isTrue,
        );
        await tester.pumpAndSettle();
        expect(
          _storedWidths(editorState.document.root.children[0]),
          equals(<double>[192.0, 72.0]),
        );

        expect(DaywellAppFlowyEditorCommands.undo(editorState), isTrue);
        await tester.pumpAndSettle();
        expect(
          _storedWidths(editorState.document.root.children[0]),
          equals(<double>[168.0, 96.0]),
        );

        expect(DaywellAppFlowyEditorCommands.redo(editorState), isTrue);
        await tester.pumpAndSettle();
        expect(
          _storedWidths(editorState.document.root.children[0]),
          equals(<double>[192.0, 72.0]),
        );

        // Insert column to the right of col 0 -> inserts default 120.0 at index 1.
        final liveCell00 =
            editorState.document.root.children[0].children[0].children.first;
        await setEditorSelection(
          tester,
          editorState,
          Selection.collapsed(
            Position(path: List<int>.from(liveCell00.path), offset: 0),
          ),
        );
        expect(
          await DaywellAppFlowyEditorCommands.insertTableColumn(editorState),
          isTrue,
        );
        await tester.pumpAndSettle();
        expect(
          _storedWidths(editorState.document.root.children[0]),
          equals(<double>[192.0, 120.0, 72.0]),
        );

        // Remove the newly focused inserted column (index 1) -> restores [192, 72].
        expect(
          await DaywellAppFlowyEditorCommands.removeTableColumn(editorState),
          isTrue,
        );
        await tester.pumpAndSettle();
        expect(
          _storedWidths(editorState.document.root.children[0]),
          equals(<double>[192.0, 72.0]),
        );

        // Undo remove restores [192, 120, 72].
        expect(DaywellAppFlowyEditorCommands.undo(editorState), isTrue);
        await tester.pumpAndSettle();
        expect(
          _storedWidths(editorState.document.root.children[0]),
          equals(<double>[192.0, 120.0, 72.0]),
        );
      },
    );

    testWidgets(
      '6. RTL note preserves host RTL direction for neutral cells, mixed cell directions, logical column order, resizing deltas, and clears preview on Edit-to-Read switch',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(600, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final grid = <List<Node>>[
          <Node>[
            paragraphNode(text: 'مرحبا'),
            paragraphNode(text: '2026'),
          ],
          <Node>[
            paragraphNode(text: 'Hello'),
            paragraphNode(text: ''),
          ],
        ];
        final doc = Document.blank()
          ..insert(<int>[0], <Node>[TableNode.fromList<Node>(grid).node]);
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
            textDirection: TextDirection.rtl,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Logical column order remains col 0 on the left, col 1 on the right.
        final cell00 = tester.getRect(
          find.byKey(const ValueKey<String>('daywell_table_cell_0_0_0')),
        );
        final cell01 = tester.getRect(
          find.byKey(const ValueKey<String>('daywell_table_cell_0_0_1')),
        );
        expect(cell00.left, lessThan(cell01.left));

        // Strong RTL cell resolves RTL, strong LTR cell resolves LTR, and
        // neutral numeric cell inherits the surrounding RTL note direction.
        expect(
          tester
              .widget<AppFlowyRichText>(richTextFinderContaining('مرحبا'))
              .textDirection,
          equals(TextDirection.rtl),
        );
        expect(
          tester
              .widget<AppFlowyRichText>(richTextFinderContaining('2026'))
              .textDirection,
          equals(TextDirection.rtl),
        );
        expect(
          tester
              .widget<AppFlowyRichText>(richTextFinderContaining('Hello'))
              .textDirection,
          equals(TextDirection.ltr),
        );

        // Dragging boundary 0 right widens col 0 and shrinks col 1.
        final handle0 = find
            .byKey(const ValueKey<String>('daywell_table_resize_handle_0_0'));
        await tester.drag(handle0, const Offset(24.0, 0.0));
        await tester.pumpAndSettle();
        expect(
          _storedWidths(editorState.document.root.children[0]),
          equals(<double>[144.0, 96.0]),
        );

        // Switching Edit -> Read mid-drag clears preview without committing.
        final gesture = await tester.startGesture(tester.getCenter(handle0));
        await gesture.moveBy(const Offset(24.0, 0.0));
        await tester.pump();
        expect(
          tester
              .getRect(
                find.byKey(const ValueKey<String>('daywell_table_cell_0_0_0')),
              )
              .width,
          closeTo(168.0, 1.5),
        );

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: false,
            textDirection: TextDirection.rtl,
          ),
        );
        await gesture.up();
        await tester.pumpAndSettle();
        expect(
          _storedWidths(editorState.document.root.children[0]),
          equals(<double>[144.0, 96.0]),
        );
        expect(
          tester
              .getRect(
                find.byKey(const ValueKey<String>('daywell_table_cell_0_0_0')),
              )
              .width,
          closeTo(144.0, 1.5),
        );
      },
    );
  });
}
