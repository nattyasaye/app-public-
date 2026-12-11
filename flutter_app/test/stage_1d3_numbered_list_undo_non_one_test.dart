import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';

import 'support/notes_block_layout_test_harness.dart';

void main() {
  group('Stage 1D.3 — Numbered List Undo, Nesting & Conversion', () {
    testWidgets(
      '6. Undo and redo after insertion and deletion restore exact stored '
      'attributes and rendered numbers',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '1. One\n2. Two\n3. Three',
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
        await settleEditorUi(tester);
        expect(tester.takeException(), isNull);

        // Step 1: Insert between One and Two.
        final insertTx = editorState.transaction
          ..insertNode(
            <int>[1],
            numberedListNode(delta: Delta()..insert('Inserted')),
          );
        await editorState.apply(insertTx);
        await settleEditorUi(tester);
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3, 4]),
        );
        expect(find.text('4.'), findsOneWidget);

        // Step 2: Delete Two at path [2].
        final twoNode = editorState.document.nodeAtPath(<int>[2])!;
        final deleteTx = editorState.transaction..deleteNode(twoNode);
        await editorState.apply(deleteTx);
        await settleEditorUi(tester);
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3]),
        );
        expect(
          editorState.document.root.children
              .map((Node n) => n.delta?.toPlainText())
              .toList(),
          equals(<String>['One', 'Inserted', 'Three']),
        );
        expect(find.text('3.'), findsOneWidget);
        expect(find.text('4.'), findsNothing);

        // Undo deletion -> restores Two and [1, 2, 3, 4].
        expect(DaywellAppFlowyEditorCommands.undo(editorState), isTrue);
        await settleEditorUi(tester);
        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3, 4]),
        );
        expect(
          editorState.document.root.children
              .map((Node n) => n.delta?.toPlainText())
              .toList(),
          equals(<String>['One', 'Inserted', 'Two', 'Three']),
        );
        expect(find.text('4.'), findsOneWidget);

        // Undo insertion -> restores [1, 2, 3].
        expect(DaywellAppFlowyEditorCommands.undo(editorState), isTrue);
        await settleEditorUi(tester);
        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3]),
        );
        expect(
          editorState.document.root.children
              .map((Node n) => n.delta?.toPlainText())
              .toList(),
          equals(<String>['One', 'Two', 'Three']),
        );
        expect(find.text('3.'), findsOneWidget);
        expect(find.text('4.'), findsNothing);

        // Redo insertion -> restores [1, 2, 3, 4].
        expect(DaywellAppFlowyEditorCommands.redo(editorState), isTrue);
        await settleEditorUi(tester);
        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3, 4]),
        );
        expect(find.text('4.'), findsOneWidget);

        // Redo deletion -> restores [1, 2, 3].
        expect(DaywellAppFlowyEditorCommands.redo(editorState), isTrue);
        await settleEditorUi(tester);
        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3]),
        );
        expect(
          editorState.document.root.children
              .map((Node n) => n.delta?.toPlainText())
              .toList(),
          equals(<String>['One', 'Inserted', 'Three']),
        );
        expect(find.text('4.'), findsNothing);
        await unmountEditorHarness(tester);
      },
    );

    testWidgets(
      '7. Explicit non-1 starts (3, 4, 5) are preserved across insertions, '
      'deletions, appends, and round-trip export',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '3. Three\n4. Four\n5. Five',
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
        await settleEditorUi(tester);
        expect(tester.takeException(), isNull);
        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[3, 4, 5]),
        );
        expect(find.text('3.'), findsOneWidget);
        expect(find.text('4.'), findsOneWidget);
        expect(find.text('5.'), findsOneWidget);
        expect(find.text('1.'), findsNothing);

        // Insert item between 3. Three and 4. Four -> explicit start 3 stays 3.
        final insertTx = editorState.transaction
          ..insertNode(
            <int>[1],
            numberedListNode(delta: Delta()..insert('Inserted')),
          );
        await editorState.apply(insertTx);
        await settleEditorUi(tester);
        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[3, 4, 5, 6]),
        );
        expect(find.text('3.'), findsOneWidget);
        expect(find.text('6.'), findsOneWidget);

        // Delete inserted item [1] -> back to [3, 4, 5].
        final inserted = editorState.document.nodeAtPath(<int>[1])!;
        final deleteTx = editorState.transaction..deleteNode(inserted);
        await editorState.apply(deleteTx);
        await settleEditorUi(tester);
        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[3, 4, 5]),
        );
        expect(find.text('6.'), findsNothing);

        // Append with Enter on 5. Five -> [3, 4, 5, 6].
        final fiveNode = editorState.document.nodeAtPath(<int>[2])!;
        await setEditorSelection(
          tester,
          editorState,
          Selection.collapsed(
            Position(path: <int>[2], offset: fiveNode.delta?.length ?? 0),
          ),
        );
        expect(
          await dispatchEditorCharShortcut(tester, editorState, '\n'),
          isTrue,
        );
        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[3, 4, 5, 6]),
        );
        expect(find.text('3.'), findsOneWidget);
        expect(find.text('6.'), findsOneWidget);
        expect(
          DaywellAppFlowyDocumentAdapter.toMarkdown(editorState.document),
          startsWith('3. Three\n4. Four\n5. Five\n6.'),
        );
        await unmountEditorHarness(tester);
      },
    );
  });
}
