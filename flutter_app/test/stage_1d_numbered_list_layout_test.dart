import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';

import 'support/notes_block_layout_test_harness.dart';

void main() {
  group('Stage 1D — Numbered List Alignment & Mixed-List Nesting', () {
    testWidgets(
      '1. Single-digit, double-digit (10.), and triple-digit (100.) items align text columns with right-aligned periods and update live',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 1200);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          'Lead paragraph\n\n1. Item one\n2. Item two\n3. Item three\n4. Item four\n5. Item five\n6. Item six\n7. Item seven\n8. Item eight\n9. Item nine\n10. Item ten\n\n---\n\n98. Ninety-eight item\n99. Ninety-nine item\n100. Hundred item',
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

        final paraRect =
            tester.getRect(richTextFinderContaining('Lead paragraph'));
        final m1 = tester.getRect(find.text('1.'));
        final m9 = tester.getRect(find.text('9.'));
        final m10 = tester.getRect(find.text('10.'));
        final t1 = tester.getRect(richTextFinderContaining('Item one'));
        final t9 = tester.getRect(richTextFinderContaining('Item nine'));
        final t10 = tester.getRect(richTextFinderContaining('Item ten'));

        expect((t9.left - t1.left).abs(), lessThanOrEqualTo(0.5));
        expect((t10.left - t1.left).abs(), lessThanOrEqualTo(0.5));
        expect((m9.right - m1.right).abs(), lessThanOrEqualTo(0.5));
        expect((m10.right - m1.right).abs(), lessThanOrEqualTo(0.5));
        expect(m10.left, greaterThanOrEqualTo(paraRect.left - 1.0));
        expect(t1.left - m1.right, greaterThanOrEqualTo(6.0));
        expect(t10.left - m10.right, greaterThanOrEqualTo(6.0));

        final m98 = tester.getRect(find.text('98.'));
        final m100 = tester.getRect(find.text('100.'));
        final t98 =
            tester.getRect(richTextFinderContaining('Ninety-eight item'));
        final t100 = tester.getRect(richTextFinderContaining('Hundred item'));

        expect((t100.left - t98.left).abs(), lessThanOrEqualTo(0.5));
        expect((m100.right - m98.right).abs(), lessThanOrEqualTo(0.5));
        expect(t100.left - m100.right, greaterThanOrEqualTo(6.0));

        // Live transition from 1..9 to 1..10 updates sibling leading widths.
        final liveDoc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '1. Live one\n2. Live two\n3. Live three\n4. Live four\n5. Live five\n6. Live six\n7. Live seven\n8. Live eight\n9. Live nine',
        );
        final liveState = EditorState(document: liveDoc);
        addTearDown(liveState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: liveState,
            editable: true,
            viewportHeight: 900,
          ),
        );
        await tester.pumpAndSettle();

        final tx = liveState.transaction;
        tx.insertNode(
          <int>[liveDoc.root.children.length],
          numberedListNode(
            number: 10,
            delta: Delta()..insert('Live ten'),
          ),
        );
        await liveState.apply(tx);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final liveT1 = tester.getRect(richTextFinderContaining('Live one'));
        final liveT10 = tester.getRect(richTextFinderContaining('Live ten'));
        final liveM1 = tester.getRect(find.text('1.'));
        final liveM10 = tester.getRect(find.text('10.'));
        expect((liveT10.left - liveT1.left).abs(), lessThanOrEqualTo(0.5));
        expect((liveM10.right - liveM1.right).abs(), lessThanOrEqualTo(0.5));
      },
    );

    testWidgets(
      '2. Wrapped numbered-list items align continuation lines with list text and keep marker at first line',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(360, 800);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '1. Short item\n2. This is a deliberately long numbered list item that should wrap onto multiple lines cleanly without flowing underneath the number column\n3. Three\n4. Four\n5. Five\n6. Six\n7. Seven\n8. Eight\n9. Nine\n10. This tenth numbered item is also deliberately long so double-digit continuation lines stay aligned strictly with the text column',
        );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 900,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final shortText =
            tester.getRect(richTextFinderContaining('Short item'));
        final long2Text = tester.getRect(
          richTextFinderContaining('deliberately long numbered list item'),
        );
        final long10Text = tester.getRect(
          richTextFinderContaining('tenth numbered item is also deliberately'),
        );
        final m2 = tester.getRect(find.text('2.'));
        final m10 = tester.getRect(find.text('10.'));

        expect(long2Text.height, greaterThan(shortText.height * 1.8));
        expect(long10Text.height, greaterThan(shortText.height * 1.8));
        expect((long2Text.left - shortText.left).abs(), lessThanOrEqualTo(0.5));
        expect(
          (long10Text.left - shortText.left).abs(),
          lessThanOrEqualTo(0.5),
        );
        expect(long2Text.left, greaterThan(m2.right));
        expect(long10Text.left, greaterThan(m10.right));

        expect((m2.top - long2Text.top).abs(), lessThanOrEqualTo(2.5));
        expect(m2.center.dy, lessThan(long2Text.center.dy));
        expect((m10.top - long10Text.top).abs(), lessThanOrEqualTo(2.5));
        expect(m10.center.dy, lessThan(long10Text.center.dy));
      },
    );

    testWidgets(
      '3. Numbered lists, bullets, and checklists share consistent Daywell metrics and tabular figures',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          'Paragraph baseline\n\n- Bullet alpha\n- [ ] Checklist alpha\n1. Numbered alpha\n2. Numbered beta',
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
        expect(tester.takeException(), isNull);

        final paraRect =
            tester.getRect(richTextFinderContaining('Paragraph baseline'));
        final bulletRect =
            tester.getRect(richTextFinderContaining('Bullet alpha'));
        final todoRect =
            tester.getRect(richTextFinderContaining('Checklist alpha'));
        final num1Rect =
            tester.getRect(richTextFinderContaining('Numbered alpha'));
        final num1MarkerWidget = tester.widget<Text>(find.text('1.'));
        final num1MarkerRect = tester.getRect(find.text('1.'));

        expect((bulletRect.left - todoRect.left).abs(), lessThanOrEqualTo(1.0));
        expect(num1Rect.left, greaterThanOrEqualTo(bulletRect.left));
        expect(num1MarkerRect.left, greaterThanOrEqualTo(paraRect.left - 1.0));
        expect(
          (num1Rect.left - num1MarkerRect.right - SharedDesignTokens.spacingSm)
              .abs(),
          lessThanOrEqualTo(1.5),
        );
        expect(
          num1MarkerWidget.style?.fontFeatures,
          equals(const <FontFeature>[FontFeature.tabularFigures()]),
        );

        final BuildContext markerContext = tester.element(find.text('1.'));
        final baseStyle = editorState.editorStyle.textStyleConfiguration.text;
        final leadingWidth =
            DaywellNoteBlockMetrics.listLeadingWidth(markerContext, baseStyle);
        final numberedLeadingWidth =
            DaywellNoteBlockMetrics.numberedListLeadingWidth(
          markerContext,
          baseStyle,
          maxNumber: 2,
          numberTextStyle: num1MarkerWidget.style!,
        );
        expect(numberedLeadingWidth, greaterThanOrEqualTo(leadingWidth));
      },
    );

    testWidgets(
      '4. Nested numbered lists and mixed numbered/bullet/checklist nesting indent consistently and resolve bullet depth across types',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 1200);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '1. Num level zero\n   1. Num level one\n      1. Num level two\n\n1. Mix num root\n   - Bullet under num\n     - Bullet under bullet under num\n\n- Bullet root\n  1. Num under bullet\n     - Bullet under num under bullet\n\n- [ ] Todo root\n  1. Num under todo\n     - Bullet under num under todo',
        );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 1150,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final num0 = tester.getRect(richTextFinderContaining('Num level zero'));
        final num1 = tester.getRect(richTextFinderContaining('Num level one'));
        final num2 = tester.getRect(richTextFinderContaining('Num level two'));

        final numIndent1 = num1.left - num0.left;
        final numIndent2 = num2.left - num1.left;
        expect(numIndent1, greaterThanOrEqualTo(20.0));
        expect((numIndent2 - numIndent1).abs(), lessThanOrEqualTo(1.0));

        // Mixed Bullet -> Numbered -> Bullet & Checklist -> Numbered -> Bullet.
        final bulletRoot =
            tester.getRect(richTextFinderContaining('Bullet root'));
        final numUnderBullet =
            tester.getRect(richTextFinderContaining('Num under bullet'));
        final bulletUnderNumUnderBullet = tester.getRect(
          richTextFinderContaining('Bullet under num under bullet'),
        );
        expect(
          numUnderBullet.left - bulletRoot.left,
          greaterThanOrEqualTo(20.0),
        );
        expect(
          bulletUnderNumUnderBullet.left - bulletRoot.left,
          greaterThanOrEqualTo(40.0),
        );

        final todoRoot = tester.getRect(richTextFinderContaining('Todo root'));
        final numUnderTodo =
            tester.getRect(richTextFinderContaining('Num under todo'));
        final bulletUnderNumUnderTodo = tester.getRect(
          richTextFinderContaining('Bullet under num under todo'),
        );
        expect(numUnderTodo.left - todoRoot.left, greaterThanOrEqualTo(20.0));
        expect(
          bulletUnderNumUnderTodo.left - todoRoot.left,
          greaterThanOrEqualTo(40.0),
        );

        final decorations = bulletMarkerDecorations(tester);
        expect(decorations.length, equals(5));

        expect(decorations[0].shape, equals(BoxShape.circle));
        expect(decorations[0].color, isNull);
        expect(decorations[0].border, isNotNull);

        expect(decorations[1].shape, equals(BoxShape.rectangle));
        expect(decorations[1].borderRadius, isNotNull);

        expect(decorations[2].shape, equals(BoxShape.circle));
        expect(decorations[2].color, isNotNull);
        expect(decorations[2].border, isNull);

        expect(decorations[3].shape, equals(BoxShape.rectangle));
        expect(decorations[3].borderRadius, isNotNull);

        expect(decorations[4].shape, equals(BoxShape.rectangle));
        expect(decorations[4].borderRadius, isNotNull);
      },
    );

    testWidgets(
      '5. Accessibility scaling (1.0x, 1.3x, 1.5x, 2.0x), narrow widths (320dp, 360dp, 840dp), and Read/Edit transitions render cleanly with no overflow or clipping',
      (WidgetTester tester) async {
        final configs = <({Size size, double scale})>[
          (size: const Size(320, 900), scale: 1.0),
          (size: const Size(360, 900), scale: 1.3),
          (size: const Size(320, 980), scale: 1.5),
          (size: const Size(360, 1100), scale: 1.5),
          (size: const Size(320, 1280), scale: 2.0),
          (size: const Size(360, 1280), scale: 2.0),
          (size: const Size(840, 1000), scale: 2.0),
        ];

        const markdown =
            '1. Alpha\n2. Two\n3. Three\n4. Four\n5. Five\n6. Six\n7. Seven\n8. Eight\n9. Nine\n10. Wrapped numbered item at scale verifying narrow phone layout without clipping or horizontal overflow\n    - Nested mixed bullet\n    - [ ] Nested checklist';

        for (final cfg in configs) {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = cfg.size;

          final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(markdown);
          final editorState = EditorState(document: doc);

          await tester.pumpWidget(
            buildNotesBlockLayoutEditorHarness(
              editorState: editorState,
              editable: true,
              textScaleFactor: cfg.scale,
              viewportHeight: 2200,
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'Edit overflow/exception at ${cfg.size} scale=${cfg.scale}',
          );

          final editM1 = tester.getRect(find.text('1.'));
          final editM10 = tester.getRect(find.text('10.'));
          final editT1 = tester.getRect(richTextFinderContaining('Alpha'));
          final editT10 =
              tester.getRect(richTextFinderContaining('Wrapped numbered item'));
          final nestedBullet =
              tester.getRect(richTextFinderContaining('Nested mixed bullet'));
          final nestedTodo =
              tester.getRect(richTextFinderContaining('Nested checklist'));

          expect(
            (editT10.left - editT1.left).abs(),
            lessThanOrEqualTo(0.5),
            reason: 'Column drift at ${cfg.size} scale=${cfg.scale}',
          );
          expect(editM10.right, lessThan(editT10.left));
          expect(editM1.right, lessThan(editT1.left));
          expect((editM1.top - editT1.top).abs(), lessThanOrEqualTo(2.5));
          expect(editM1.left, greaterThanOrEqualTo(0.0));
          expect(editM10.left, greaterThanOrEqualTo(0.0));
          expect(editT1.right, lessThanOrEqualTo(cfg.size.width));
          expect(editT10.right, lessThanOrEqualTo(cfg.size.width));
          expect(nestedBullet.right, lessThanOrEqualTo(cfg.size.width));
          expect(nestedTodo.right, lessThanOrEqualTo(cfg.size.width));

          // Verify Read mode matches Edit mode geometry without shift.
          await tester.pumpWidget(
            buildNotesBlockLayoutEditorHarness(
              editorState: editorState,
              editable: false,
              textScaleFactor: cfg.scale,
              viewportHeight: cfg.size.height,
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'Read overflow/exception at ${cfg.size} scale=${cfg.scale}',
          );

          final readM10 = tester.getRect(find.text('10.'));
          final readT10 =
              tester.getRect(richTextFinderContaining('Wrapped numbered item'));
          expect((readM10.left - editM10.left).abs(), lessThanOrEqualTo(1.0));
          expect((readT10.left - editT10.left).abs(), lessThanOrEqualTo(1.0));

          editorState.dispose();
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );

    testWidgets(
      '6. Multi-digit parent numbered lists (10.) indent nested child lists at the parent text start column on narrow and wide viewports',
      (WidgetTester tester) async {
        const markdown =
            '1. One\n2. Two\n3. Three\n4. Four\n5. Five\n6. Six\n7. Seven\n8. Eight\n9. Nine\n10. Parent tenth item with wrapped continuation lines\n    1. Nested child item under ten\n       1. Grandchild under nested item';

        for (final size in <Size>[
          const Size(320, 1200),
          const Size(840, 1000),
        ]) {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = size;

          final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(markdown);
          final editorState = EditorState(document: doc);

          await tester.pumpWidget(
            buildNotesBlockLayoutEditorHarness(
              editorState: editorState,
              editable: true,
              viewportHeight: 1400,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final m10 = tester.getRect(find.text('10.'));
          final mChild1 = tester.getRect(find.text('1.').at(1));
          final mGrand1 = tester.getRect(find.text('1.').at(2));

          final t10 = tester.getRect(
            richTextFinderContaining('Parent tenth item'),
          );
          final tChild = tester.getRect(
            richTextFinderContaining('Nested child item under ten'),
          );
          final tGrand = tester.getRect(
            richTextFinderContaining('Grandchild under nested item'),
          );

          expect(
            (mChild1.left - t10.left).abs(),
            lessThanOrEqualTo(1.5),
            reason: 'Child marker should start at parent text column at $size',
          );
          expect(
            (mGrand1.left - tChild.left).abs(),
            lessThanOrEqualTo(1.5),
            reason:
                'Grandchild marker should start at child text column at $size',
          );
          expect(
            mChild1.left,
            greaterThanOrEqualTo(
                m10.right + SharedDesignTokens.spacingSm - 1.0),
          );
          expect(tChild.left - t10.left, greaterThanOrEqualTo(20.0));
          expect(tGrand.left - tChild.left, greaterThanOrEqualTo(20.0));
          expect(t10.right, lessThanOrEqualTo(size.width));
          expect(tChild.right, lessThanOrEqualTo(size.width));
          expect(tGrand.right, lessThanOrEqualTo(size.width));

          editorState.dispose();
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );
  });
}
