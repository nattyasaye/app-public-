import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';

import 'support/notes_block_layout_test_harness.dart';

void main() {
  group('Stage 1D.2 — Mixed-Direction RTL Numbered List Alignment', () {
    testWidgets(
      '1. LTR numbered list in an LTR document preserves LTR marker, Row, and text alignment',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          'Lead LTR paragraph\n\n1. First LTR item\n2. Second LTR item',
        );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
            textDirection: TextDirection.ltr,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(
          numberedRowForMarker(tester, '1.').textDirection,
          equals(TextDirection.ltr),
        );
        expect(
          tester.widget<Text>(find.text('1.')).textDirection,
          equals(TextDirection.ltr),
        );
        expect(
          tester
              .widget<AppFlowyRichText>(
                richTextFinderContaining('First LTR item'),
              )
              .textDirection,
          equals(TextDirection.ltr),
        );

        final paraRect =
            tester.getRect(richTextFinderContaining('Lead LTR paragraph'));
        final m1 = tester.getRect(find.text('1.'));
        final m2 = tester.getRect(find.text('2.'));
        final t1 = tester.getRect(richTextFinderContaining('First LTR item'));
        final t2 = tester.getRect(richTextFinderContaining('Second LTR item'));

        expect(m1.left, greaterThanOrEqualTo(paraRect.left - 1.0));
        expect(t1.left, greaterThan(m1.right));
        expect(
          (t1.left - m1.right - SharedDesignTokens.spacingSm).abs(),
          lessThanOrEqualTo(1.5),
        );
        expect((m2.right - m1.right).abs(), lessThanOrEqualTo(0.5));
        expect((t2.left - t1.left).abs(), lessThanOrEqualTo(0.5));
        expect((m1.top - t1.top).abs(), lessThanOrEqualTo(2.5));
      },
    );

    testWidgets(
      '2. RTL numbered list in an RTL document aligns markers on the right with consistent RTL direction and spacing',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          'فقرة تمهيدية عربية\n\n1. العنصر الأول\n2. العنصر الثاني',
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
        expect(tester.takeException(), isNull);

        expect(
          numberedRowForMarker(tester, '1.').textDirection,
          equals(TextDirection.rtl),
        );
        expect(
          numberedRowForMarker(tester, '2.').textDirection,
          equals(TextDirection.rtl),
        );
        final m1Widget = tester.widget<Text>(find.text('1.'));
        expect(m1Widget.textDirection, equals(TextDirection.rtl));
        expect(
          tester
              .widget<AppFlowyRichText>(
                richTextFinderContaining('العنصر الأول'),
              )
              .textDirection,
          equals(TextDirection.rtl),
        );

        final paraRect =
            tester.getRect(richTextFinderContaining('فقرة تمهيدية عربية'));
        final m1 = tester.getRect(find.text('1.'));
        final m2 = tester.getRect(find.text('2.'));
        final t1 = tester.getRect(richTextFinderContaining('العنصر الأول'));
        final t2 = tester.getRect(richTextFinderContaining('العنصر الثاني'));

        expect(m1.left, greaterThan(t1.right));
        expect(m2.left, greaterThan(t2.right));
        expect(
          (m1.left - t1.right - SharedDesignTokens.spacingSm).abs(),
          lessThanOrEqualTo(1.5),
        );
        expect(
          (m2.left - t2.right - SharedDesignTokens.spacingSm).abs(),
          lessThanOrEqualTo(1.5),
        );
        expect(m1.right, lessThanOrEqualTo(paraRect.right + 1.0));
        expect((m2.left - m1.left).abs(), lessThanOrEqualTo(0.5));
        expect((t2.right - t1.right).abs(), lessThanOrEqualTo(0.5));
        expect((m1.top - t1.top).abs(), lessThanOrEqualTo(2.5));

        final BuildContext markerContext = tester.element(find.text('1.'));
        final baseStyle = editorState.editorStyle.textStyleConfiguration.text;
        final rtlMeasuredWidth =
            DaywellNoteBlockMetrics.measureNumberedMarkerWidth(
          markerContext,
          maxNumber: 2,
          numberTextStyle: m1Widget.style!,
          textDirection: TextDirection.rtl,
        );
        final rtlSlotWidth = DaywellNoteBlockMetrics.numberedListSlotWidth(
          markerContext,
          baseStyle,
          maxNumber: 2,
          numberTextStyle: m1Widget.style!,
          textDirection: TextDirection.rtl,
        );
        expect(rtlMeasuredWidth, greaterThan(0.0));
        expect(rtlSlotWidth, greaterThanOrEqualTo(m1.width));
      },
    );

    testWidgets(
      '3. RTL numbered item inside an otherwise LTR document moves marker to the right side matching RTL text without global RTL',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          'Leading English paragraph\n\n1. English item one\n2. عنصر عربي داخل مستند إنجليزي\n3. Another English item',
        );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
            textDirection: TextDirection.ltr,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(
          numberedRowForMarker(tester, '1.').textDirection,
          equals(TextDirection.ltr),
        );
        expect(
          numberedRowForMarker(tester, '2.').textDirection,
          equals(TextDirection.rtl),
        );
        expect(
          numberedRowForMarker(tester, '3.').textDirection,
          equals(TextDirection.ltr),
        );
        expect(
          tester.widget<Text>(find.text('2.')).textDirection,
          equals(TextDirection.rtl),
        );
        expect(
          tester
              .widget<AppFlowyRichText>(
                richTextFinderContaining('عنصر عربي داخل مستند إنجليزي'),
              )
              .textDirection,
          equals(TextDirection.rtl),
        );

        final paraRect = tester
            .getRect(richTextFinderContaining('Leading English paragraph'));
        final m1 = tester.getRect(find.text('1.'));
        final m2 = tester.getRect(find.text('2.'));
        final m3 = tester.getRect(find.text('3.'));
        final t1 = tester.getRect(richTextFinderContaining('English item one'));
        final t2 = tester.getRect(
          richTextFinderContaining('عنصر عربي داخل مستند إنجليزي'),
        );
        final t3 =
            tester.getRect(richTextFinderContaining('Another English item'));

        // LTR siblings remain left-aligned with markers on the left.
        expect(t1.left, greaterThan(m1.right));
        expect(
          (t1.left - m1.right - SharedDesignTokens.spacingSm).abs(),
          lessThanOrEqualTo(1.5),
        );
        expect((m3.right - m1.right).abs(), lessThanOrEqualTo(0.5));
        expect((t3.left - t1.left).abs(), lessThanOrEqualTo(0.5));

        // RTL item inside LTR doc places marker on the right side of text.
        expect(m2.left, greaterThan(t2.right));
        expect(m2.left, greaterThan(m1.right));
        expect(
          (m2.left - t2.right - SharedDesignTokens.spacingSm).abs(),
          lessThanOrEqualTo(1.5),
        );
        expect(m2.right, lessThanOrEqualTo(paraRect.right + 1.0));
        expect((m2.top - t2.top).abs(), lessThanOrEqualTo(2.5));
      },
    );

    testWidgets(
      '4. Mixed-direction numbered items with LTR digits and RTL text keep marker, Row, and text direction synchronized',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // Case A: RTL item with embedded LTR digits inside an LTR document.
        final mixedDoc = Document.blank()
          ..insert(
            <int>[0],
            <Node>[
              paragraphNode(delta: Delta()..insert('Mixed direction note')),
              numberedListNode(
                number: 1,
                delta: Delta()..insert('المرحلة 2026 للتقرير العربي'),
              ),
              numberedListNode(
                number: 2,
                delta: Delta()..insert('2026 مرحبا بالعالم'),
              ),
            ],
          );
        final mixedState = EditorState(document: mixedDoc);
        addTearDown(mixedState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: mixedState,
            editable: true,
            textDirection: TextDirection.ltr,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(
          numberedRowForMarker(tester, '1.').textDirection,
          equals(TextDirection.rtl),
        );
        expect(
          tester.widget<Text>(find.text('1.')).textDirection,
          equals(TextDirection.rtl),
        );
        expect(
          tester
              .widget<AppFlowyRichText>(
                richTextFinderContaining('المرحلة 2026 للتقرير العربي'),
              )
              .textDirection,
          equals(TextDirection.rtl),
        );
        final m1 = tester.getRect(find.text('1.'));
        final t1 = tester.getRect(
          richTextFinderContaining('المرحلة 2026 للتقرير العربي'),
        );
        expect(m1.left, greaterThan(t1.right));
        expect(
          (m1.left - t1.right - SharedDesignTokens.spacingSm).abs(),
          lessThanOrEqualTo(1.5),
        );

        // Item 2 keeps Row, marker Text, and RichText synchronized.
        final row2Dir = numberedRowForMarker(tester, '2.').textDirection;
        final text2Dir = tester.widget<Text>(find.text('2.')).textDirection;
        final rich2Dir = tester
            .widget<AppFlowyRichText>(
              richTextFinderContaining('2026 مرحبا بالعالم'),
            )
            .textDirection;
        expect(row2Dir, equals(rich2Dir));
        expect(text2Dir, equals(rich2Dir));
        final m2 = tester.getRect(find.text('2.'));
        final t2 =
            tester.getRect(richTextFinderContaining('2026 مرحبا بالعالم'));
        if (rich2Dir == TextDirection.rtl) {
          expect(m2.left, greaterThan(t2.right));
          expect(
            (m2.left - t2.right - SharedDesignTokens.spacingSm).abs(),
            lessThanOrEqualTo(1.5),
          );
        } else {
          expect(t2.left, greaterThan(m2.right));
          expect(
            (t2.left - m2.right - SharedDesignTokens.spacingSm).abs(),
            lessThanOrEqualTo(1.5),
          );
        }

        // Case B: Leading LTR digits + RTL text in an RTL doc resolves RTL.
        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: mixedState,
            editable: true,
            textDirection: TextDirection.rtl,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(
          numberedRowForMarker(tester, '2.').textDirection,
          equals(TextDirection.rtl),
        );
        expect(
          tester.widget<Text>(find.text('2.')).textDirection,
          equals(TextDirection.rtl),
        );
        final rtlM2 = tester.getRect(find.text('2.'));
        final rtlT2 =
            tester.getRect(richTextFinderContaining('2026 مرحبا بالعالم'));
        expect(rtlM2.left, greaterThan(rtlT2.right));
        expect(
          (rtlM2.left - rtlT2.right - SharedDesignTokens.spacingSm).abs(),
          lessThanOrEqualTo(1.5),
        );
      },
    );

    testWidgets(
      '5. Multi-digit numbered markers in RTL align shared inner-end edge and text start column',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 1200);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          'فقرة مرجعية عربية\n\n1. البند الأول\n2. البند الثاني\n3. البند الثالث\n4. البند الرابع\n5. البند الخامس\n6. البند السادس\n7. البند السابع\n8. البند الثامن\n9. البند التاسع\n10. البند العاشر\n\n---\n\n98. البند ثمانية وتسعون\n99. البند تسعة وتسعون\n100. البند مئة',
        );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 1100,
            textDirection: TextDirection.rtl,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final paraRect =
            tester.getRect(richTextFinderContaining('فقرة مرجعية عربية'));
        final m1 = tester.getRect(find.text('1.'));
        final m9 = tester.getRect(find.text('9.'));
        final m10 = tester.getRect(find.text('10.'));
        final t1 = tester.getRect(richTextFinderContaining('البند الأول'));
        final t9 = tester.getRect(richTextFinderContaining('البند التاسع'));
        final t10 = tester.getRect(richTextFinderContaining('البند العاشر'));

        expect((t9.right - t1.right).abs(), lessThanOrEqualTo(0.5));
        expect((t10.right - t1.right).abs(), lessThanOrEqualTo(0.5));
        expect((m9.left - m1.left).abs(), lessThanOrEqualTo(0.5));
        expect((m10.left - m1.left).abs(), lessThanOrEqualTo(0.5));
        expect(m1.right, lessThanOrEqualTo(paraRect.right + 1.0));
        expect(m10.right, lessThanOrEqualTo(paraRect.right + 1.0));
        expect(
          (m1.left - t1.right - SharedDesignTokens.spacingSm).abs(),
          lessThanOrEqualTo(1.5),
        );
        expect(
          (m10.left - t10.right - SharedDesignTokens.spacingSm).abs(),
          lessThanOrEqualTo(1.5),
        );

        final m98 = tester.getRect(find.text('98.'));
        final m100 = tester.getRect(find.text('100.'));
        final t98 =
            tester.getRect(richTextFinderContaining('البند ثمانية وتسعون'));
        final t100 = tester.getRect(richTextFinderContaining('البند مئة'));

        expect((t100.right - t98.right).abs(), lessThanOrEqualTo(0.5));
        expect((m100.left - m98.left).abs(), lessThanOrEqualTo(0.5));
        expect(m100.right, lessThanOrEqualTo(paraRect.right + 1.0));
        expect(
          (m100.left - t100.right - SharedDesignTokens.spacingSm).abs(),
          lessThanOrEqualTo(1.5),
        );

        final BuildContext markerContext = tester.element(find.text('100.'));
        final baseStyle = editorState.editorStyle.textStyleConfiguration.text;
        final m100Style = tester.widget<Text>(find.text('100.')).style!;
        final rtlSlot100 = DaywellNoteBlockMetrics.numberedListSlotWidth(
          markerContext,
          baseStyle,
          maxNumber: 100,
          numberTextStyle: m100Style,
          textDirection: TextDirection.rtl,
        );
        expect(rtlSlot100, greaterThanOrEqualTo(m100.width));
      },
    );

    testWidgets(
      '6. Wrapped RTL text preserves hanging indentation without flowing under the marker column',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(360, 800);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '1. عنصر قصير\n2. هذا عنصر طويل جدا في القائمة المرقمة باللغة العربية ويجب ان يلتف على عدة اسطر مع الحفاظ على المسافة البادئة المعلقة بشكل صحيح دون ان ينزل النص تحت رقم القائمة\n3. عنصر ثالث\n4. رابع\n5. خامس\n6. سادس\n7. سابع\n8. ثامن\n9. تاسع\n10. هذا البند العاشر طويل ايضا باللغة العربية للتحقق من التفاف السطور المتعددة مع الارقام المزدوجة دون تداخل',
        );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 900,
            textDirection: TextDirection.rtl,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final shortText = tester.getRect(richTextFinderContaining('عنصر قصير'));
        final long2Text = tester.getRect(
          richTextFinderContaining('هذا عنصر طويل جدا في القائمة المرقمة'),
        );
        final long10Text = tester.getRect(
          richTextFinderContaining(
            'هذا البند العاشر طويل ايضا باللغة العربية',
          ),
        );
        final m2 = tester.getRect(find.text('2.'));
        final m10 = tester.getRect(find.text('10.'));

        expect(long2Text.height, greaterThan(shortText.height * 1.8));
        expect(long10Text.height, greaterThan(shortText.height * 1.8));
        expect(
          (long2Text.right - shortText.right).abs(),
          lessThanOrEqualTo(0.5),
        );
        expect(
          (long10Text.right - shortText.right).abs(),
          lessThanOrEqualTo(0.5),
        );
        expect(m2.left, greaterThan(long2Text.right));
        expect(m10.left, greaterThan(long10Text.right));
        expect((m2.top - long2Text.top).abs(), lessThanOrEqualTo(2.5));
        expect(m2.center.dy, lessThan(long2Text.center.dy));
        expect((m10.top - long10Text.top).abs(), lessThanOrEqualTo(2.5));
        expect(m10.center.dy, lessThan(long10Text.center.dy));
      },
    );

    testWidgets(
      '7. Read and Edit modes preserve identical RTL and mixed-direction numbered list alignment',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '1. English item stable\n2. عنصر عربي ثابت في القراءة والتحرير\n3. Third English item',
        );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: false,
            textDirection: TextDirection.ltr,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final readM1 = tester.getRect(find.text('1.'));
        final readM2 = tester.getRect(find.text('2.'));
        final readT1 =
            tester.getRect(richTextFinderContaining('English item stable'));
        final readT2 = tester.getRect(
          richTextFinderContaining('عنصر عربي ثابت في القراءة والتحرير'),
        );

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
            textDirection: TextDirection.ltr,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final editM1 = tester.getRect(find.text('1.'));
        final editM2 = tester.getRect(find.text('2.'));
        final editT1 =
            tester.getRect(richTextFinderContaining('English item stable'));
        final editT2 = tester.getRect(
          richTextFinderContaining('عنصر عربي ثابت في القراءة والتحرير'),
        );

        expect((editM1.left - readM1.left).abs(), lessThanOrEqualTo(1.0));
        expect((editM1.top - readM1.top).abs(), lessThanOrEqualTo(1.0));
        expect((editT1.left - readT1.left).abs(), lessThanOrEqualTo(1.0));
        expect((editT1.top - readT1.top).abs(), lessThanOrEqualTo(1.0));
        expect((editM2.left - readM2.left).abs(), lessThanOrEqualTo(1.0));
        expect((editM2.top - readM2.top).abs(), lessThanOrEqualTo(1.0));
        expect((editT2.right - readT2.right).abs(), lessThanOrEqualTo(1.0));
        expect((editT2.top - readT2.top).abs(), lessThanOrEqualTo(1.0));
        expect(editM2.left, greaterThan(editT2.right));
      },
    );

    testWidgets(
      '8. Nested RTL numbered lists indent leftward from the parent RTL text start column',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '1. العنصر الأول الرئيسي\n   1. العنصر الفرعي الأول\n      1. العنصر الفرعي الثاني',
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
        expect(tester.takeException(), isNull);

        final mRoot = tester.getRect(find.text('1.').at(0));
        final mChild = tester.getRect(find.text('1.').at(1));
        final mGrand = tester.getRect(find.text('1.').at(2));

        final tRoot = tester.getRect(
          richTextFinderContaining('العنصر الأول الرئيسي'),
        );
        final tChild = tester.getRect(
          richTextFinderContaining('العنصر الفرعي الأول'),
        );
        final tGrand = tester.getRect(
          richTextFinderContaining('العنصر الفرعي الثاني'),
        );

        expect(
          mRoot.left - mChild.right,
          greaterThanOrEqualTo(SharedDesignTokens.spacingSm - 1.0),
        );
        expect((mChild.right - tRoot.right).abs(), lessThanOrEqualTo(1.5));
        expect((mGrand.right - tChild.right).abs(), lessThanOrEqualTo(1.5));
        expect(tRoot.right - tChild.right, greaterThanOrEqualTo(20.0));
        expect(tChild.right - tGrand.right, greaterThanOrEqualTo(20.0));
      },
    );

    testWidgets(
      '9. Mixed RTL bullet and checklist items inside an LTR note position markers on the right matching resolved direction',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 960);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = Document.blank()
          ..insert(
            <int>[0],
            <Node>[
              paragraphNode(delta: Delta()..insert('Leading LTR paragraph')),
              bulletedListNode(delta: Delta()..insert('English bullet item')),
              bulletedListNode(
                delta: Delta()..insert('عنصر نقطة عربي داخل مستند إنجليزي'),
              ),
              todoListNode(
                checked: false,
                delta: Delta()..insert('English checklist item'),
              ),
              todoListNode(
                checked: false,
                delta: Delta()
                  ..insert('عنصر قائمة مهام عربي داخل مستند إنجليزي'),
              ),
            ],
          );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
            textDirection: TextDirection.ltr,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final ltrBulletRowFinder =
            listRowFinderContaining('English bullet item').first;
        final rtlBulletRowFinder =
            listRowFinderContaining('عنصر نقطة عربي داخل مستند إنجليزي').first;
        final ltrTodoRowFinder =
            listRowFinderContaining('English checklist item').first;
        final rtlTodoRowFinder =
            listRowFinderContaining('عنصر قائمة مهام عربي داخل مستند إنجليزي')
                .first;

        expect(
          tester.widget<Row>(ltrBulletRowFinder).textDirection,
          equals(TextDirection.ltr),
        );
        expect(
          tester.widget<Row>(rtlBulletRowFinder).textDirection,
          equals(TextDirection.rtl),
        );
        expect(
          tester
              .widget<AppFlowyRichText>(
                richTextFinderContaining('عنصر نقطة عربي داخل مستند إنجليزي'),
              )
              .textDirection,
          equals(TextDirection.rtl),
        );

        expect(
          tester.widget<Row>(ltrTodoRowFinder).textDirection,
          equals(TextDirection.ltr),
        );
        expect(
          tester.widget<Row>(rtlTodoRowFinder).textDirection,
          equals(TextDirection.rtl),
        );
        expect(
          tester
              .widget<AppFlowyRichText>(
                richTextFinderContaining(
                  'عنصر قائمة مهام عربي داخل مستند إنجليزي',
                ),
              )
              .textDirection,
          equals(TextDirection.rtl),
        );

        final paraRect =
            tester.getRect(richTextFinderContaining('Leading LTR paragraph'));
        final ltrBulletDot = tester.getRect(
          find.descendant(
            of: ltrBulletRowFinder,
            matching: bulletMarkerFinder(),
          ),
        );
        final ltrBulletText =
            tester.getRect(richTextFinderContaining('English bullet item'));
        final rtlBulletDot = tester.getRect(
          find.descendant(
            of: rtlBulletRowFinder,
            matching: bulletMarkerFinder(),
          ),
        );
        final rtlBulletText = tester.getRect(
          richTextFinderContaining('عنصر نقطة عربي داخل مستند إنجليزي'),
        );

        final ltrTodoIcon = tester.getRect(
          find.descendant(
            of: ltrTodoRowFinder,
            matching: find.byIcon(Icons.check_box_outline_blank_rounded),
          ),
        );
        final ltrTodoText =
            tester.getRect(richTextFinderContaining('English checklist item'));
        final rtlTodoIcon = tester.getRect(
          find.descendant(
            of: rtlTodoRowFinder,
            matching: find.byIcon(Icons.check_box_outline_blank_rounded),
          ),
        );
        final rtlTodoText = tester.getRect(
          richTextFinderContaining('عنصر قائمة مهام عربي داخل مستند إنجليزي'),
        );

        // LTR items stay left-aligned with marker on the left.
        expect(ltrBulletText.left, greaterThan(ltrBulletDot.right));
        expect(ltrTodoText.left, greaterThan(ltrTodoIcon.right));
        expect(ltrTodoIcon.left, greaterThanOrEqualTo(paraRect.left - 1.0));

        // RTL items inside an LTR note place markers on the right side.
        expect(rtlBulletDot.left, greaterThan(rtlBulletText.right));
        expect(rtlBulletDot.right, lessThanOrEqualTo(paraRect.right + 1.0));
        expect(rtlTodoIcon.left, greaterThan(rtlTodoText.right));
        expect(rtlTodoIcon.right, lessThanOrEqualTo(paraRect.right + 1.0));
        expect(
          (rtlTodoIcon.left - rtlTodoText.right - SharedDesignTokens.spacingSm)
              .abs(),
          lessThanOrEqualTo(1.5),
        );
      },
    );

    testWidgets(
      '10. Nested RTL bullet, checklist, and numbered lists indent leftward from the parent RTL text column',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 960);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = Document.blank()
          ..insert(
            <int>[0],
            <Node>[
              bulletedListNode(
                delta: Delta()..insert('نقطة رئيسية'),
                children: <Node>[
                  bulletedListNode(delta: Delta()..insert('نقطة فرعية')),
                ],
              ),
              todoListNode(
                checked: false,
                delta: Delta()..insert('مهمة رئيسية'),
                children: <Node>[
                  bulletedListNode(delta: Delta()..insert('نقطة تحت مهمة')),
                ],
              ),
              numberedListNode(
                number: 1,
                delta: Delta()..insert('بند مرقم رئيسي'),
                children: <Node>[
                  bulletedListNode(delta: Delta()..insert('نقطة تحت رقم')),
                ],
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
        expect(tester.takeException(), isNull);

        const pairs = <({String parent, String child})>[
          (parent: 'نقطة رئيسية', child: 'نقطة فرعية'),
          (parent: 'مهمة رئيسية', child: 'نقطة تحت مهمة'),
          (parent: 'بند مرقم رئيسي', child: 'نقطة تحت رقم'),
        ];

        for (final pair in pairs) {
          final parentText =
              tester.getRect(richTextFinderContaining(pair.parent));
          final childRow =
              tester.getRect(listRowFinderContaining(pair.child).first);
          expect(
            (childRow.right - parentText.right).abs(),
            lessThanOrEqualTo(1.5),
            reason:
                '${pair.child} leading slot should align to RTL parent ${pair.parent}',
          );
        }
      },
    );

    testWidgets(
      '11. Read and Edit modes preserve identical mixed RTL/LTR bullet and checklist alignment',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = Document.blank()
          ..insert(
            <int>[0],
            <Node>[
              bulletedListNode(delta: Delta()..insert('عنصر نقطة ثابت')),
              todoListNode(
                checked: false,
                delta: Delta()..insert('عنصر مهمة ثابت'),
              ),
            ],
          );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: false,
            textDirection: TextDirection.ltr,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final readBulletText =
            tester.getRect(richTextFinderContaining('عنصر نقطة ثابت'));
        final readBulletDot = tester.getRect(
          find.descendant(
            of: listRowFinderContaining('عنصر نقطة ثابت').first,
            matching: bulletMarkerFinder(),
          ),
        );
        final readTodoText =
            tester.getRect(richTextFinderContaining('عنصر مهمة ثابت'));
        final readTodoIcon = tester.getRect(
          find.descendant(
            of: listRowFinderContaining('عنصر مهمة ثابت').first,
            matching: find.byIcon(Icons.check_box_outline_blank_rounded),
          ),
        );

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
            textDirection: TextDirection.ltr,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final editBulletText =
            tester.getRect(richTextFinderContaining('عنصر نقطة ثابت'));
        final editBulletDot = tester.getRect(
          find.descendant(
            of: listRowFinderContaining('عنصر نقطة ثابت').first,
            matching: bulletMarkerFinder(),
          ),
        );
        final editTodoText =
            tester.getRect(richTextFinderContaining('عنصر مهمة ثابت'));
        final editTodoIcon = tester.getRect(
          find.descendant(
            of: listRowFinderContaining('عنصر مهمة ثابت').first,
            matching: find.byIcon(Icons.check_box_outline_blank_rounded),
          ),
        );

        expect((editBulletText.right - readBulletText.right).abs(),
            lessThanOrEqualTo(1.0));
        expect((editBulletDot.left - readBulletDot.left).abs(),
            lessThanOrEqualTo(1.0));
        expect((editBulletDot.top - readBulletDot.top).abs(),
            lessThanOrEqualTo(1.0));
        expect(editBulletDot.left, greaterThan(editBulletText.right));

        expect((editTodoText.right - readTodoText.right).abs(),
            lessThanOrEqualTo(1.0));
        expect((editTodoIcon.left - readTodoIcon.left).abs(),
            lessThanOrEqualTo(1.0));
        expect((editTodoIcon.top - readTodoIcon.top).abs(),
            lessThanOrEqualTo(1.0));
        expect(editTodoIcon.left, greaterThan(editTodoText.right));
      },
    );
  });
}
