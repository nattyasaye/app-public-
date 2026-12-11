import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';

import 'support/notes_block_layout_test_harness.dart';

void main() {
  group('Stage 1D.3 — Numbered List Undo, Nesting & Conversion', () {
    testWidgets(
      '8. Nested numbered lists preserve independent numbering across '
      'deletions, insertions, indent, and outdent',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '1. Parent one\n   1. Child one\n   2. Child two\n'
          '2. Parent two\n   1. Second child one',
        );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 860,
          ),
        );
        await settleEditorUi(tester);
        expect(tester.takeException(), isNull);

        // Delete Child one [0, 0] -> Child two becomes 1, root stays [1, 2].
        final childOne = editorState.document.nodeAtPath(<int>[0, 0])!;
        final deleteChildTx = editorState.transaction..deleteNode(childOne);
        await editorState.apply(deleteChildTx);
        await settleEditorUi(tester);

        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2]),
        );
        expect(
          storedNumberedListNumbers(
            editorState.document.nodeAtPath(<int>[0])!.children,
          ),
          equals(<int>[1]),
        );
        expect(
          storedNumberedListNumbers(
            editorState.document.nodeAtPath(<int>[1])!.children,
          ),
          equals(<int>[1]),
        );
        expect(find.text('1.'), findsNWidgets(3));
        expect(find.text('2.'), findsOneWidget);

        // Insert nested item at [0, 1] -> Parent one children become [1, 2].
        final insertChildTx = editorState.transaction
          ..insertNode(
            <int>[0, 1],
            numberedListNode(delta: Delta()..insert('Child added')),
          );
        await editorState.apply(insertChildTx);
        await settleEditorUi(tester);

        expect(
          storedNumberedListNumbers(
            editorState.document.nodeAtPath(<int>[0])!.children,
          ),
          equals(<int>[1, 2]),
        );
        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2]),
        );

        // Indent Parent two via Tab -> becomes child 3 of Parent one.
        await setEditorSelection(
          tester,
          editorState,
          Selection.collapsed(Position(path: <int>[1], offset: 0)),
        );
        expect(
          await dispatchEditorCommandByKey(
            tester,
            editorState,
            indentCommand.key,
          ),
          equals(KeyEventResult.handled),
        );

        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1]),
        );
        expect(
          storedNumberedListNumbers(
            editorState.document.nodeAtPath(<int>[0])!.children,
          ),
          equals(<int>[1, 2, 3]),
        );
        expect(find.text('3.'), findsOneWidget);

        // Outdent Parent two back via Shift+Tab -> restores root [1, 2].
        await setEditorSelection(
          tester,
          editorState,
          Selection.collapsed(Position(path: <int>[0, 2], offset: 0)),
        );
        expect(
          await dispatchEditorCommandByKey(
            tester,
            editorState,
            outdentCommand.key,
          ),
          equals(KeyEventResult.handled),
        );

        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2]),
        );
        expect(
          storedNumberedListNumbers(
            editorState.document.nodeAtPath(<int>[0])!.children,
          ),
          equals(<int>[1, 2]),
        );
        expect(
          storedNumberedListNumbers(
            editorState.document.nodeAtPath(<int>[1])!.children,
          ),
          equals(<int>[1]),
        );
        await unmountEditorHarness(tester);
      },
    );

    testWidgets(
      '9. Converting between numbered, bulleted, checklist, paragraph, and '
      'promoting nested children preserves valid numbering',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 900);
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
            viewportHeight: 860,
          ),
        );
        await settleEditorUi(tester);
        expect(tester.takeException(), isNull);

        // Numbered -> Bulleted on middle item resets Three to 1.
        await setEditorSelection(
          tester,
          editorState,
          Selection.collapsed(Position(path: <int>[1], offset: 1)),
        );
        await DaywellAppFlowyEditorCommands.applyAction(
          editorState,
          NoteToolbarFormatAction.bulletList,
        );
        await settleEditorUi(tester);

        expect(
          editorState.document.nodeAtPath(<int>[1])?.type,
          equals(BulletedListBlockKeys.type),
        );
        expect(
          editorState.document
              .nodeAtPath(<int>[0])?.attributes[NumberedListBlockKeys.number],
          equals(1),
        );
        expect(
          editorState.document
              .nodeAtPath(<int>[2])?.attributes[NumberedListBlockKeys.number],
          equals(1),
        );
        expect(find.text('1.'), findsNWidgets(2));
        expect(find.text('3.'), findsNothing);

        // Bulleted -> Checklist keeps Three at 1.
        await DaywellAppFlowyEditorCommands.applyAction(
          editorState,
          NoteToolbarFormatAction.checklist,
        );
        await settleEditorUi(tester);
        expect(
          editorState.document.nodeAtPath(<int>[1])?.type,
          equals(TodoListBlockKeys.type),
        );
        expect(
          editorState.document
              .nodeAtPath(<int>[2])?.attributes[NumberedListBlockKeys.number],
          equals(1),
        );

        // Checklist -> Numbered rejoins into [1, 2, 3].
        await DaywellAppFlowyEditorCommands.applyAction(
          editorState,
          NoteToolbarFormatAction.numberedList,
        );
        await settleEditorUi(tester);
        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3]),
        );
        expect(find.text('1.'), findsOneWidget);
        expect(find.text('2.'), findsOneWidget);
        expect(find.text('3.'), findsOneWidget);

        // Numbered -> Paragraph resets Three back to 1.
        await DaywellAppFlowyEditorCommands.applyAction(
          editorState,
          NoteToolbarFormatAction.numberedList,
        );
        await settleEditorUi(tester);
        expect(
          editorState.document.nodeAtPath(<int>[1])?.type,
          equals(ParagraphBlockKeys.type),
        );
        expect(
          editorState.document
              .nodeAtPath(<int>[2])?.attributes[NumberedListBlockKeys.number],
          equals(1),
        );
        expect(find.text('1.'), findsNWidgets(2));

        // Unmount first editor session before mounting second nested session.
        await unmountEditorHarness(tester);

        // Converting numbered parent with nested children into Paragraph
        // continues numbering from promoted children into trailing sibling.
        final nestedDoc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '1. Parent\n   1. Nested A\n   2. Nested B\n2. Following',
        );
        final nestedState = EditorState(document: nestedDoc);
        addTearDown(nestedState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: nestedState,
            editable: true,
            viewportHeight: 860,
          ),
        );
        await settleEditorUi(tester);
        await setEditorSelection(
          tester,
          nestedState,
          Selection.collapsed(Position(path: <int>[0], offset: 1)),
        );
        await DaywellAppFlowyEditorCommands.applyAction(
          nestedState,
          NoteToolbarFormatAction.numberedList,
        );
        await settleEditorUi(tester);

        expect(
          nestedState.document.nodeAtPath(<int>[0])?.type,
          equals(ParagraphBlockKeys.type),
        );
        expect(
          storedNumberedListNumbers(nestedState.document.root.children),
          equals(<int>[1, 2, 3]),
        );
        expect(find.text('1.'), findsOneWidget);
        expect(find.text('2.'), findsOneWidget);
        expect(find.text('3.'), findsOneWidget);
        await unmountEditorHarness(tester);
      },
    );

    testWidgets(
      '10. Programmatic reordering via Transaction.moveNode normalizes '
      'numbering and supports single-step undo',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '1. Alpha\n2. Beta\n3. Gamma\n4. Delta',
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

        // Move "3. Gamma" to the top of the list.
        final gamma = editorState.document.nodeAtPath(<int>[2])!;
        final moveUpTx = editorState.transaction..moveNode(<int>[0], gamma);
        await editorState.apply(moveUpTx);
        await settleEditorUi(tester);
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          editorState.document.root.children
              .map((Node n) => n.delta?.toPlainText())
              .toList(),
          equals(<String>['Gamma', 'Alpha', 'Beta', 'Delta']),
        );
        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3, 4]),
        );
        for (var n = 1; n <= 4; n++) {
          expect(find.text('$n.'), findsOneWidget);
        }

        // Move "4. Delta" to position 1 (between Gamma and Alpha).
        final delta = editorState.document.nodeAtPath(<int>[3])!;
        final moveMidTx = editorState.transaction..moveNode(<int>[1], delta);
        await editorState.apply(moveMidTx);
        await settleEditorUi(tester);
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          editorState.document.root.children
              .map((Node n) => n.delta?.toPlainText())
              .toList(),
          equals(<String>['Gamma', 'Delta', 'Alpha', 'Beta']),
        );
        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3, 4]),
        );

        // Single undo restores [Gamma, Alpha, Beta, Delta] with [1, 2, 3, 4].
        expect(DaywellAppFlowyEditorCommands.undo(editorState), isTrue);
        await settleEditorUi(tester);
        expect(
          editorState.document.root.children
              .map((Node n) => n.delta?.toPlainText())
              .toList(),
          equals(<String>['Gamma', 'Alpha', 'Beta', 'Delta']),
        );
        expect(
          storedNumberedListNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3, 4]),
        );
        await unmountEditorHarness(tester);
      },
    );
  });
}
