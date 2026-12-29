import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_table_block.dart';

import 'support/notes_block_layout_test_harness.dart';

Node _buildTable({
  required List<List<String>> rows,
  List<double>? colWidths,
}) {
  final rowCount = rows.length;
  final colCount = rows.first.length;
  final cols = List<List<Node>>.generate(
    colCount,
    (int c) => List<Node>.generate(
      rowCount,
      (int r) => paragraphNode(text: rows[r][c]),
    ),
  );
  final node = TableNode.fromList<Node>(cols).node;
  if (colWidths != null) {
    final attrs = Map<String, dynamic>.from(node.attributes)
      ..[NoteDocumentCodec.tableColWidthsKey] = colWidths;
    return Node(type: node.type, attributes: attrs, children: node.children);
  }
  return node;
}

Node _cellNode(Node tableNode, int row, int col) {
  return tableNode.children.firstWhere(
    (Node n) =>
        n.attributes[TableCellBlockKeys.rowPosition] == row &&
        n.attributes[TableCellBlockKeys.colPosition] == col,
  );
}

Node _cellParagraph(Node tableNode, int row, int col) {
  return _cellNode(tableNode, row, col).children.first;
}

String _cellText(EditorState editorState, int row, int col) {
  final table = editorState.document.root.children.first;
  return _cellParagraph(table, row, col).delta?.toPlainText() ?? '';
}

List<double> _storedWidths(Node tableNode) {
  final raw = tableNode.attributes[NoteDocumentCodec.tableColWidthsKey];
  final colsLen = tableNode.attributes[TableBlockKeys.colsLen] as int? ?? 0;
  return NoteDocumentCodec.normalizeTableColumnWidths(raw, colsLen: colsLen);
}

bool _editorHasFocus(WidgetTester tester) {
  final primary = FocusManager.instance.primaryFocus;
  if (primary == null) return false;
  final editorFinder = find.byType(AppFlowyEditor);
  if (editorFinder.evaluate().isEmpty) return false;
  final editorElement = tester.element(editorFinder);
  return FocusScope.of(editorElement).hasFocus;
}

Finder _cellFinder(int row, int col) {
  return find.byKey(ValueKey<String>('daywell_table_cell_0_${row}_$col'));
}

Finder _handleFinder(int boundaryIndex) {
  return find.byKey(
    ValueKey<String>('daywell_table_resize_handle_0_$boundaryIndex'),
  );
}

Future<void> _insertAtSelection(EditorState editorState, String text) async {
  final sel = editorState.selection!;
  final node = editorState.document.nodeAtPath(sel.start.path)!;
  final tx = editorState.transaction;
  tx.insertText(node, sel.start.offset, text);
  await editorState.apply(tx);
}

Future<void> _replaceSelection(EditorState editorState, String text) async {
  final sel = editorState.selection!.normalized;
  final node = editorState.document.nodeAtPath(sel.start.path)!;
  final tx = editorState.transaction;
  final len = sel.end.offset - sel.start.offset;
  if (len > 0) {
    tx.deleteText(node, sel.start.offset, len);
  }
  tx.insertText(node, sel.start.offset, text);
  await editorState.apply(tx);
}

void main() {
  group('Stage 3 — Notes Table Cell Editing & Interaction', () {
    testWidgets(
      '1-5. Tapping a cell selects it, focuses editor, opens keyboard, '
      'types into only that cell, and switches cleanly to a second cell',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(480, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = Document.blank()
          ..insert(
            <int>[0],
            <Node>[
              _buildTable(
                rows: const <List<String>>[
                  <String>['Alpha', 'Beta'],
                  <String>['Gamma', 'Delta'],
                ],
                colWidths: const <double>[140.0, 140.0],
              ),
              paragraphNode(text: 'Trailing paragraph'),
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

        expect(_editorHasFocus(tester), isFalse);
        expect(tester.testTextInput.hasAnyClients, isFalse);

        // Tap cell (0, 1) -> selects exact cell paragraph, not doc end.
        await tester.tap(_cellFinder(0, 1));
        await tester.pumpAndSettle();

        final table = editorState.document.root.children.first;
        final betaPara = _cellParagraph(table, 0, 1);
        expect(editorState.selection, isNotNull);
        expect(editorState.selection!.isCollapsed, isTrue);
        expect(editorState.selection!.start.path, equals(betaPara.path));
        expect(_editorHasFocus(tester), isTrue);
        expect(tester.testTextInput.hasAnyClients, isTrue);
        expect(tester.testTextInput.isVisible, isTrue);

        // Type into cell (0, 1) and verify other cells stay unchanged.
        await _insertAtSelection(editorState, '!');
        await tester.pumpAndSettle();
        expect(_cellText(editorState, 0, 1), equals('Beta!'));
        expect(_cellText(editorState, 0, 0), equals('Alpha'));
        expect(_cellText(editorState, 1, 0), equals('Gamma'));
        expect(_cellText(editorState, 1, 1), equals('Delta'));

        // Switch to cell (1, 0), tap past its text (clear of the handle),
        // and edit it independently.
        final cell10Rect = tester.getRect(_cellFinder(1, 0));
        await tester.tapAt(
          Offset(cell10Rect.right - 20.0, cell10Rect.center.dy),
        );
        await tester.pumpAndSettle();
        final gammaPara = _cellParagraph(table, 1, 0);
        expect(editorState.selection!.start.path, equals(gammaPara.path));
        await _insertAtSelection(editorState, '2');
        await tester.pumpAndSettle();
        expect(_cellText(editorState, 1, 0), equals('Gamma2'));
        expect(_cellText(editorState, 0, 1), equals('Beta!'));
      },
    );

    testWidgets(
      '6-9. Beginning/middle/end editing, empty cell editing, '
      'select-and-replace, and deletion inside table cells',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(600, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final tableWithEmpty = _buildTable(
          rows: const <List<String>>[
            <String>['0123456789', ''],
            <String>['ReplaceMe', 'NoChildren'],
          ],
          colWidths: const <double>[220.0, 180.0],
        );
        // Simulate a malformed/empty table cell with zero child nodes.
        final cell11 = _cellNode(tableWithEmpty, 1, 1);
        final rebuiltChildren = tableWithEmpty.children.map((Node child) {
          if (identical(child, cell11)) {
            return Node(
              type: child.type,
              attributes: Map<String, dynamic>.from(child.attributes),
              children: const <Node>[],
            );
          }
          return child;
        }).toList();
        final doc = Document.blank()
          ..insert(
            <int>[0],
            <Node>[
              Node(
                type: tableWithEmpty.type,
                attributes: Map<String, dynamic>.from(
                  tableWithEmpty.attributes,
                ),
                children: rebuiltChildren,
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

        final textRect = tester.getRect(richTextFinderContaining('0123456789'));

        // Tap start of cell text.
        await tester.tapAt(Offset(textRect.left + 2.0, textRect.center.dy));
        await tester.pumpAndSettle();
        expect(editorState.selection!.start.offset, equals(0));
        await _insertAtSelection(editorState, 'S');
        await tester.pumpAndSettle();
        expect(_cellText(editorState, 0, 0), equals('S0123456789'));

        // Tap middle of cell text.
        await tester.tapAt(Offset(textRect.left + 45.0, textRect.center.dy));
        await tester.pumpAndSettle();
        final midOffset = editorState.selection!.start.offset;
        expect(midOffset, greaterThan(0));
        expect(midOffset, lessThan('S0123456789'.length));
        await _insertAtSelection(editorState, 'M');
        await tester.pumpAndSettle();
        expect(_cellText(editorState, 0, 0), contains('M'));

        // Tap end of cell text.
        await tester.tapAt(Offset(textRect.right - 2.0, textRect.center.dy));
        await tester.pumpAndSettle();
        expect(
          editorState.selection!.start.offset,
          equals(_cellText(editorState, 0, 0).length),
        );
        await _insertAtSelection(editorState, 'E');
        await tester.pumpAndSettle();
        expect(_cellText(editorState, 0, 0), endsWith('E'));

        // Delete the trailing character.
        final table = editorState.document.root.children.first;
        final para00 = _cellParagraph(table, 0, 0);
        final delTx = editorState.transaction;
        final len = para00.delta!.length;
        delTx.deleteText(para00, len - 1, 1);
        await editorState.apply(delTx);
        await tester.pumpAndSettle();
        expect(_cellText(editorState, 0, 0), isNot(endsWith('E')));

        // Tap empty cell (0, 1) with empty paragraph.
        await tester.tap(_cellFinder(0, 1));
        await tester.pumpAndSettle();
        final para01 = _cellParagraph(table, 0, 1);
        expect(editorState.selection!.start.path, equals(para01.path));
        expect(editorState.selection!.start.offset, equals(0));
        await _insertAtSelection(editorState, 'Filled');
        await tester.pumpAndSettle();
        expect(_cellText(editorState, 0, 1), equals('Filled'));

        // Tap childless empty cell (1, 1) -> inserts paragraph and edits.
        await tester.tap(_cellFinder(1, 1));
        await tester.pumpAndSettle();
        expect(editorState.selection, isNotNull);
        expect(editorState.selection!.start.offset, equals(0));
        await _insertAtSelection(editorState, 'Created');
        await tester.pumpAndSettle();
        expect(_cellText(editorState, 1, 1), equals('Created'));

        // Select and replace text inside cell (1, 0).
        await tester.tap(_cellFinder(1, 0));
        await tester.pumpAndSettle();
        final para10 = _cellParagraph(table, 1, 0);
        await setEditorSelection(
          tester,
          editorState,
          Selection(
            start: Position(path: List<int>.from(para10.path), offset: 0),
            end: Position(path: List<int>.from(para10.path), offset: 7),
          ),
        );
        await _replaceSelection(editorState, 'Updated');
        await tester.pumpAndSettle();
        expect(_cellText(editorState, 1, 0), equals('UpdatedMe'));
      },
    );

    testWidgets(
      '10-12. Resize handle drag does not activate cursor/keyboard, '
      'tapping near boundary selects cell, and editing works after resize',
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
              _buildTable(
                rows: const <List<String>>[
                  <String>['Left', 'Right'],
                  <String>['Row1L', 'Row1R'],
                ],
                colWidths: const <double>[120.0, 120.0],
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

        // Handle width stays in the padding gutter (24dp) and within 24-48dp.
        expect(
          tester.getRect(_handleFinder(0)).width,
          equals(DaywellTableMetrics.resizeHandleTouchWidth),
        );

        // Dragging resize handle must NOT select a cell or open the keyboard.
        await tester.drag(_handleFinder(0), const Offset(30.0, 0.0));
        await tester.pumpAndSettle();
        expect(
          _storedWidths(editorState.document.root.children.first),
          equals(<double>[150.0, 90.0]),
        );
        expect(editorState.selection, isNull);
        expect(tester.testTextInput.hasAnyClients, isFalse);

        // Tapping inside the boundary padding gutter selects cell (0, 0).
        final cell00Rect = tester.getRect(_cellFinder(0, 0));
        await tester.tapAt(
          Offset(cell00Rect.right - 6.0, cell00Rect.center.dy),
        );
        await tester.pumpAndSettle();
        final table = editorState.document.root.children.first;
        expect(
          editorState.selection!.start.path,
          equals(_cellParagraph(table, 0, 0).path),
        );
        expect(tester.testTextInput.isVisible, isTrue);
        expect(
          _storedWidths(editorState.document.root.children.first),
          equals(<double>[150.0, 90.0]),
        );

        // Editing works normally after resize.
        await _insertAtSelection(editorState, '!');
        await tester.pumpAndSettle();
        expect(_cellText(editorState, 0, 0), equals('Left!'));
      },
    );

    testWidgets(
      '13-16. Horizontal scroll works on wide tables, undo/redo covers text '
      'and widths, JSON round-trip persists both, and RTL cell taps work',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(360, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = Document.blank()
          ..insert(
            <int>[0],
            <Node>[
              _buildTable(
                rows: const <List<String>>[
                  <String>['C0', 'C1', 'C2', 'C3'],
                  <String>['مرحبا', '2026', 'Hello', 'End'],
                ],
                colWidths: const <double>[140.0, 140.0, 140.0, 140.0],
              ),
            ],
          );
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

        final hScrollFinder = find.byWidgetPredicate(
          (Widget w) =>
              w is SingleChildScrollView &&
              w.scrollDirection == Axis.horizontal,
        );
        final hScrollable = tester.state<ScrollableState>(
          find.descendant(
            of: hScrollFinder,
            matching: find.byType(Scrollable),
          ),
        );
        expect(hScrollable.position.pixels, equals(0.0));

        // Horizontal drag outside handles scrolls table without selecting cell.
        final cell01Center = tester.getCenter(_cellFinder(0, 1));
        await tester.dragFrom(cell01Center, const Offset(-220.0, 0.0));
        await tester.pumpAndSettle();
        expect(hScrollable.position.pixels, greaterThan(0.0));
        expect(editorState.selection, isNull);
        expect(
          _storedWidths(editorState.document.root.children.first),
          equals(<double>[140.0, 140.0, 140.0, 140.0]),
        );

        // Tap scrolled-into-view last cell (1, 3) and type.
        await tester.tap(_cellFinder(1, 3));
        await tester.pumpAndSettle();
        final table = editorState.document.root.children.first;
        expect(
          editorState.selection!.start.path,
          equals(_cellParagraph(table, 1, 3).path),
        );
        await _insertAtSelection(editorState, 'X');
        await tester.pumpAndSettle();
        expect(_cellText(editorState, 1, 3), equals('EndX'));

        // Resize boundary 0 and verify undo/redo for widths then text.
        expect(
          await DaywellAppFlowyEditorCommands.resizeTableColumnBoundary(
            editorState,
            editorState.document.root.children.first,
            boundaryIndex: 0,
            delta: 24.0,
          ),
          isTrue,
        );
        await tester.pumpAndSettle();
        expect(
          _storedWidths(editorState.document.root.children.first),
          equals(<double>[164.0, 116.0, 140.0, 140.0]),
        );

        expect(DaywellAppFlowyEditorCommands.undo(editorState), isTrue);
        await tester.pumpAndSettle();
        expect(
          _storedWidths(editorState.document.root.children.first),
          equals(<double>[140.0, 140.0, 140.0, 140.0]),
        );

        expect(DaywellAppFlowyEditorCommands.undo(editorState), isTrue);
        await tester.pumpAndSettle();
        expect(_cellText(editorState, 1, 3), equals('End'));

        expect(DaywellAppFlowyEditorCommands.redo(editorState), isTrue);
        await tester.pumpAndSettle();
        expect(_cellText(editorState, 1, 3), equals('EndX'));

        expect(DaywellAppFlowyEditorCommands.redo(editorState), isTrue);
        await tester.pumpAndSettle();
        expect(
          _storedWidths(editorState.document.root.children.first),
          equals(<double>[164.0, 116.0, 140.0, 140.0]),
        );

        // Save/reopen round-trip preserves both edited cell text and widths.
        final savedJson = DaywellAppFlowyDocumentAdapter.encodeDocumentJson(
          editorState.document,
        );
        final reopened =
            DaywellAppFlowyDocumentAdapter.decodeDocument(savedJson);
        final reopenedTable = reopened.root.children.first;
        expect(
          _storedWidths(reopenedTable),
          equals(<double>[164.0, 116.0, 140.0, 140.0]),
        );
        expect(
          _cellParagraph(reopenedTable, 1, 3).delta?.toPlainText(),
          equals('EndX'),
        );

        // Scroll back to origin and verify RTL cell tap selects exact cell.
        hScrollable.position.jumpTo(0.0);
        await tester.pumpAndSettle();
        await tester.tap(_cellFinder(1, 0));
        await tester.pumpAndSettle();
        expect(
          editorState.selection!.start.path,
          equals(
            _cellParagraph(editorState.document.root.children.first, 1, 0).path,
          ),
        );
        expect(
          tester
              .widget<AppFlowyRichText>(richTextFinderContaining('مرحبا'))
              .textDirection,
          equals(TextDirection.rtl),
        );
      },
    );

    testWidgets(
      '17. Table at top of viewport followed by content resolves visible cell, '
      'Read-to-Edit tap positions inside tapped cell, and multi-cell lookup '
      'switches cleanly with surrounding paragraphs',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(480, 700);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = Document.blank()
          ..insert(
            <int>[0],
            <Node>[
              _buildTable(
                rows: const <List<String>>[
                  <String>['HeaderA', 'HeaderB'],
                  <String>['BodyA1', 'BodyB1'],
                ],
                colWidths: const <double>[160.0, 160.0],
              ),
              paragraphNode(text: 'Normal paragraph below table'),
            ],
          );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        var isEditable = false;
        late StateSetter hostSetState;
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: StatefulBuilder(
                builder: (BuildContext context, StateSetter setState) {
                  hostSetState = setState;
                  return SingleChildScrollView(
                    child: DaywellAppFlowyNoteEditor(
                      editorState: editorState,
                      editable: isEditable,
                      viewportHeight: 700.0,
                      onTapBodyToEdit: () => hostSetState(() {
                        isEditable = true;
                      }),
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Read-to-Edit tap directly on cell (1, 1) selects that cell in Edit.
        final cell11Center = tester.getCenter(_cellFinder(1, 1));
        await tester.tapAt(cell11Center);
        await tester.pumpAndSettle();
        expect(isEditable, isTrue);

        final table = editorState.document.root.children.first;
        expect(
          editorState.selection?.start.path,
          equals(_cellParagraph(table, 1, 1).path),
        );

        // Multi-cell native position lookup helper resolves each cell accurately.
        for (final coords in const <(int, int)>[
          (0, 0),
          (0, 1),
          (1, 0),
          (1, 1),
        ]) {
          final center = tester.getCenter(_cellFinder(coords.$1, coords.$2));
          final resolved =
              DaywellTableBlockComponentBuilder.resolvePositionAtGlobalOffset(
            table,
            center,
          );
          expect(resolved, isNotNull);
          expect(
            resolved!.path,
            equals(_cellParagraph(table, coords.$1, coords.$2).path),
          );
        }

        // First visible position helper picks row 0, col 0 at viewport top.
        final visibleTop =
            DaywellTableBlockComponentBuilder.resolveFirstVisiblePosition(
          table,
          const Rect.fromLTWH(0, 0, 480, 700),
        );
        expect(visibleTop?.path, equals(_cellParagraph(table, 0, 0).path));

        // Tap transition: table cell -> normal paragraph -> back to table cell.
        // (Note: native teardrop cursor-handle dragging across table boundaries
        // requires SelectableMixin on the table block in a Flutter-enabled SDK.)
        await tester.tap(richTextFinderContaining('Normal paragraph below'));
        await tester.pumpAndSettle();
        expect(editorState.selection?.start.path, equals(<int>[1]));

        await tester.tap(_cellFinder(0, 0));
        await tester.pumpAndSettle();
        expect(
          editorState.selection?.start.path,
          equals(_cellParagraph(table, 0, 0).path),
        );
      },
    );

    testWidgets(
      '18. Inline wiki-link inside a table cell maps taps before and after '
      'the link to exact UTF-16 document offsets for editing',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(600, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const cellText = 'Go [[Plan]] now';
        final doc = Document.blank()
          ..insert(
            <int>[0],
            <Node>[
              _buildTable(
                rows: const <List<String>>[
                  <String>[cellText, 'Other'],
                ],
                colWidths: const <double>[280.0, 140.0],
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

        final textRect = tester.getRect(richTextFinderContaining('[[Plan]]'));
        final table = editorState.document.root.children.first;
        final para00 = _cellParagraph(table, 0, 0);

        // Tap before the wiki-link (start of cell).
        await tester.tapAt(Offset(textRect.left + 2.0, textRect.center.dy));
        await tester.pumpAndSettle();
        expect(editorState.selection?.start.path, equals(para00.path));
        expect(editorState.selection?.start.offset, equals(0));
        await _insertAtSelection(editorState, '>');
        await tester.pumpAndSettle();
        expect(_cellText(editorState, 0, 0), equals('>$cellText'));

        // Tap after the wiki-link (end of cell).
        await tester.tapAt(Offset(textRect.right - 2.0, textRect.center.dy));
        await tester.pumpAndSettle();
        expect(editorState.selection?.start.path, equals(para00.path));
        expect(
          editorState.selection?.start.offset,
          equals('>$cellText'.length),
        );
        await _insertAtSelection(editorState, '!');
        await tester.pumpAndSettle();
        expect(_cellText(editorState, 0, 0), equals('>$cellText!'));
        expect(_cellText(editorState, 0, 0), contains('[[Plan]]'));
      },
    );
  });
}
