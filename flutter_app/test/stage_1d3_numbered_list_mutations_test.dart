import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';

import 'support/notes_block_layout_test_harness.dart';

void main() {
  group('Stage 1D.3 — Numbered List Core Mutations', () {
    testWidgets(
      '1. Deleting item 2 (and item 1) from a 1-10 list updates stored attributes and rendered markers without gaps',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 1200);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '1. Item one\n2. Item two\n3. Item three\n4. Item four\n5. Item five\n6. Item six\n7. Item seven\n8. Item eight\n9. Item nine\n10. Item ten',
        );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 1100,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3, 4, 5, 6, 7, 8, 9, 10]),
        );

        // Delete item 2.
        final item2 = editorState.document.nodeAtPath(<int>[1])!;
        final deleteTwoTx = editorState.transaction..deleteNode(item2);
        await editorState.apply(deleteTwoTx);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(editorState.document.root.children.length, equals(9));
        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3, 4, 5, 6, 7, 8, 9]),
        );
        for (var n = 1; n <= 9; n++) {
          expect(find.text('$n.'), findsOneWidget);
        }
        expect(find.text('10.'), findsNothing);
        expect(richTextFinderContaining('Item two'), findsNothing);
        expect(
          DaywellAppFlowyDocumentAdapter.toMarkdown(editorState.document),
          contains('9. Item ten'),
        );

        // Deleting item 1 resets surviving head item ("Item three") to 1.
        final item1 = editorState.document.nodeAtPath(<int>[0])!;
        final deleteOneTx = editorState.transaction..deleteNode(item1);
        await editorState.apply(deleteOneTx);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3, 4, 5, 6, 7, 8]),
        );
        expect(find.text('1.'), findsOneWidget);
        expect(find.text('8.'), findsOneWidget);
        expect(find.text('9.'), findsNothing);
        expect(
          editorState.document.nodeAtPath(<int>[0])?.delta?.toPlainText(),
          equals('Item three'),
        );
      },
    );

    testWidgets(
      '2. Inserting an item between existing numbered items renumbers subsequent items consistently',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '1. Alpha\n2. Beta\n3. Gamma',
        );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 820,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final insertTx = editorState.transaction
          ..insertNode(
            <int>[1],
            numberedListNode(delta: Delta()..insert('Inserted middle')),
          );
        await editorState.apply(insertTx);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3, 4]),
        );
        expect(
          editorState.document.root.children
              .map((Node n) => n.delta?.toPlainText())
              .toList(),
          equals(<String>['Alpha', 'Inserted middle', 'Beta', 'Gamma']),
        );
        for (var n = 1; n <= 4; n++) {
          expect(find.text('$n.'), findsOneWidget);
        }
        expect(
          DaywellAppFlowyDocumentAdapter.toMarkdown(editorState.document),
          equals('1. Alpha\n2. Inserted middle\n3. Beta\n4. Gamma'),
        );
      },
    );

    testWidgets(
      '3. Splitting a numbered item with Enter and appending with Enter updates all following numbers',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '1. First\n2. AlphaBeta\n3. Third',
        );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 820,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await editorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[1], offset: 5)),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pumpAndSettle();

        expect(
          await dispatchEditorCharShortcut(tester, editorState, '\n'),
          isTrue,
        );
        expect(tester.takeException(), isNull);

        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3, 4]),
        );
        expect(
          editorState.document.root.children
              .map((Node n) => n.delta?.toPlainText())
              .toList(),
          equals(<String>['First', 'Alpha', 'Beta', 'Third']),
        );
        for (var n = 1; n <= 4; n++) {
          expect(find.text('$n.'), findsOneWidget);
        }

        // Appending from the last item via Enter produces item 5.
        final lastNode = editorState.document.nodeAtPath(<int>[3])!;
        await editorState.updateSelectionWithReason(
          Selection.collapsed(
            Position(path: <int>[3], offset: lastNode.delta?.length ?? 0),
          ),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pumpAndSettle();

        expect(
          await dispatchEditorCharShortcut(tester, editorState, '\n'),
          isTrue,
        );
        expect(tester.takeException(), isNull);
        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3, 4, 5]),
        );
        expect(find.text('5.'), findsOneWidget);
      },
    );

    testWidgets(
      '4. Exiting a numbered list with Enter on an empty item resets the split trailing list cleanly to 1',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = Document.blank()
          ..insert(
            <int>[0],
            <Node>[
              numberedListNode(number: 1, delta: Delta()..insert('Alpha')),
              numberedListNode(number: 2, delta: Delta()),
              numberedListNode(number: 3, delta: Delta()..insert('Gamma')),
              numberedListNode(number: 4, delta: Delta()..insert('Delta')),
            ],
          );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 820,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await editorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[1], offset: 0)),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pumpAndSettle();

        expect(
          await dispatchEditorCharShortcut(tester, editorState, '\n'),
          isTrue,
        );
        expect(tester.takeException(), isNull);

        final children = editorState.document.root.children;
        expect(children.length, equals(4));
        expect(children[0].type, equals(NumberedListBlockKeys.type));
        expect(
          children[0].attributes[NumberedListBlockKeys.number],
          equals(1),
        );
        expect(children[1].type, equals(ParagraphBlockKeys.type));
        expect(children[2].type, equals(NumberedListBlockKeys.type));
        expect(
          children[2].attributes[NumberedListBlockKeys.number],
          equals(1),
        );
        expect(children[3].type, equals(NumberedListBlockKeys.type));
        expect(
          children[3].attributes[NumberedListBlockKeys.number],
          equals(2),
        );

        expect(find.text('1.'), findsNWidgets(2));
        expect(find.text('2.'), findsOneWidget);
        expect(find.text('3.'), findsNothing);
        expect(find.text('4.'), findsNothing);
      },
    );

    testWidgets(
      '5. Merging numbered items with Backspace renumbers trailing items and resetting item 1 updates item 2 to 1',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '1. Alpha\n2. Beta\n3. Gamma',
        );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 820,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Merge "2. Beta" into "1. Alpha" via Backspace at offset 0.
        await editorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[1], offset: 0)),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pumpAndSettle();

        expect(
          await dispatchEditorCommandByKey(
            tester,
            editorState,
            backspaceCommand.key,
          ),
          equals(KeyEventResult.handled),
        );
        expect(tester.takeException(), isNull);

        expect(editorState.document.root.children.length, equals(2));
        expect(
          editorState.document.nodeAtPath(<int>[0])?.delta?.toPlainText(),
          equals('AlphaBeta'),
        );
        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2]),
        );
        expect(find.text('1.'), findsOneWidget);
        expect(find.text('2.'), findsOneWidget);
        expect(find.text('3.'), findsNothing);

        // Backspace at offset 0 of first item converts it & resets Gamma to 1.
        await editorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[0], offset: 0)),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pumpAndSettle();

        expect(
          await dispatchEditorCommandByKey(
            tester,
            editorState,
            backspaceCommand.key,
          ),
          equals(KeyEventResult.handled),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(
          editorState.document.nodeAtPath(<int>[0])?.type,
          equals(ParagraphBlockKeys.type),
        );
        expect(
          editorState.document
              .nodeAtPath(<int>[1])?.attributes[NumberedListBlockKeys.number],
          equals(1),
        );
        expect(find.text('1.'), findsOneWidget);
        expect(find.text('2.'), findsNothing);
      },
    );
  });
}
