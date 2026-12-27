import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';

import 'support/notes_block_layout_test_harness.dart';

void main() {
  group('Stage N7.3 — Document Blocks & Checklist Layout', () {
    testWidgets(
      '1. Checklist checkbox and single-line text align optically, flush with paragraphs, with compact row pitch',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          'Lead paragraph line\n\n- [ ] First checklist item\n- [ ] Second checklist item\n- [ ] Third checklist item',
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

        final paragraphRect =
            tester.getRect(richTextFinderContaining('Lead paragraph line'));
        final checkboxes = find.byIcon(Icons.check_box_outline_blank_rounded);
        expect(checkboxes, findsNWidgets(3));

        final box1 = tester.getRect(checkboxes.at(0));
        final box2 = tester.getRect(checkboxes.at(1));
        final box3 = tester.getRect(checkboxes.at(2));

        final text1 =
            tester.getRect(richTextFinderContaining('First checklist item'));
        final text2 =
            tester.getRect(richTextFinderContaining('Second checklist item'));
        final text3 =
            tester.getRect(richTextFinderContaining('Third checklist item'));

        // Checkbox icon starts flush with paragraph left edge.
        expect((box1.left - paragraphRect.left).abs(), lessThanOrEqualTo(2.0));

        // Horizontal spacing between checkbox icon and text is natural (8dp).
        final horizontalGap = text1.left - box1.right;
        expect(horizontalGap, greaterThanOrEqualTo(6.0));
        expect(horizontalGap, lessThanOrEqualTo(12.0));

        // Vertical optical alignment between checkbox and first-line centers.
        expect(
          (box1.center.dy - text1.center.dy).abs(),
          lessThanOrEqualTo(2.0),
        );
        expect(
          (box2.center.dy - text2.center.dy).abs(),
          lessThanOrEqualTo(2.0),
        );
        expect(
          (box3.center.dy - text3.center.dy).abs(),
          lessThanOrEqualTo(2.0),
        );

        // Consistent vertical spacing across consecutive checklist rows.
        final pitch12 = box2.center.dy - box1.center.dy;
        final pitch23 = box3.center.dy - box2.center.dy;
        expect((pitch12 - pitch23).abs(), lessThanOrEqualTo(1.5));
        expect(pitch12, greaterThanOrEqualTo(30.0));
        expect(pitch12, lessThanOrEqualTo(44.0));
      },
    );

    testWidgets(
      '2. Multiline checklist text wraps with continuation aligned under text and checkbox anchored to first line',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '- [ ] Short item\n- [ ] This is a deliberately long checklist item that should wrap cleanly onto multiple lines on a standard mobile viewport without flowing underneath the checkbox icon\n- [ ] Following item',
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

        final checkboxes = find.byIcon(Icons.check_box_outline_blank_rounded);
        final shortTextRect =
            tester.getRect(richTextFinderContaining('Short item'));
        final longTextRect =
            tester.getRect(richTextFinderContaining('deliberately long'));
        final followTextRect =
            tester.getRect(richTextFinderContaining('Following item'));
        final longBoxRect = tester.getRect(checkboxes.at(1));

        expect(longTextRect.height, greaterThan(shortTextRect.height * 1.8));
        expect(
          (longTextRect.left - shortTextRect.left).abs(),
          lessThanOrEqualTo(0.5),
        );
        expect(longTextRect.left, greaterThan(longBoxRect.right));

        final expectedFirstLineCenter =
            longTextRect.top + (shortTextRect.height / 2.0);
        expect(
          (longBoxRect.center.dy - expectedFirstLineCenter).abs(),
          lessThanOrEqualTo(2.5),
        );
        expect(longBoxRect.center.dy, lessThan(longTextRect.center.dy));

        final singleGap = longTextRect.top - shortTextRect.bottom;
        final multiGap = followTextRect.top - longTextRect.bottom;
        expect((multiGap - singleGap).abs(), lessThanOrEqualTo(2.0));
      },
    );

    testWidgets(
      '3. Nested checklists indent consistently beneath parent text column',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '- [ ] Parent task\n  - [ ] Child task\n    - [ ] Grandchild task',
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

        final checkboxes = find.byIcon(Icons.check_box_outline_blank_rounded);
        expect(checkboxes, findsNWidgets(3));

        final parentBox = tester.getRect(checkboxes.at(0));
        final childBox = tester.getRect(checkboxes.at(1));
        final grandBox = tester.getRect(checkboxes.at(2));

        final parentText =
            tester.getRect(richTextFinderContaining('Parent task'));
        final childText =
            tester.getRect(richTextFinderContaining('Child task'));
        final grandText =
            tester.getRect(richTextFinderContaining('Grandchild task'));

        final indent1 = childBox.left - parentBox.left;
        final indent2 = grandBox.left - childBox.left;
        expect(indent1, greaterThanOrEqualTo(20.0));
        expect((indent2 - indent1).abs(), lessThanOrEqualTo(1.0));

        expect((childBox.left - parentText.left).abs(), lessThanOrEqualTo(4.0));
        expect(childText.left, greaterThan(childBox.right));
        expect(grandText.left, greaterThan(grandBox.right));
      },
    );

    testWidgets(
      '4. Checked and unchecked states render distinct icons, colors, and strikethrough in light and dark themes',
      (WidgetTester tester) async {
        for (final theme in <ThemeData>[
          DaywellTheme.light,
          DaywellTheme.dark,
        ]) {
          final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
            '- [ ] Open task\n- [x] Done task',
          );
          final editorState = EditorState(document: doc);
          addTearDown(editorState.dispose);

          await tester.pumpWidget(
            buildNotesBlockLayoutEditorHarness(
              editorState: editorState,
              editable: false,
              theme: theme,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final uncheckedIcon = tester.widget<Icon>(
            find.byIcon(Icons.check_box_outline_blank_rounded),
          );
          final checkedIcon = tester.widget<Icon>(
            find.byIcon(Icons.check_box_rounded),
          );
          expect(checkedIcon.color, equals(theme.colorScheme.primary));
          expect(uncheckedIcon.color, isNot(equals(checkedIcon.color)));

          final doneRichText = tester.widget<AppFlowyRichText>(
            richTextFinderContaining('Done task'),
          );
          final decorated = doneRichText.textSpanDecorator
              ?.call(const TextSpan(text: 'Done task'));
          expect(
            decorated?.style?.decoration,
            equals(TextDecoration.lineThrough),
          );

          final openRichText = tester.widget<AppFlowyRichText>(
            richTextFinderContaining('Open task'),
          );
          final openDecorated = openRichText.textSpanDecorator
              ?.call(const TextSpan(text: 'Open task'));
          expect(
            openDecorated?.style?.decoration,
            isNot(equals(TextDecoration.lineThrough)),
          );
        }
      },
    );

    testWidgets(
      '5. Paragraph, heading, bulleted list, numbered list, quote, code, table, and divider align consistently',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 960);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '# Top Heading\n\nBody paragraph text.\n\n## Section Two\n\n- Bullet alpha\n  - Nested bullet\n- [ ] Checklist alpha\n1. Numbered one\n2. Numbered two\n\n> Quoted line\n\n```\nfinal value = 42;\n```\n\n| Col A | Col B |\n| --- | --- |\n| One | Two |\n\n---',
        );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 1400,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final h1Rect = tester.getRect(richTextFinderContaining('Top Heading'));
        final paraRect =
            tester.getRect(richTextFinderContaining('Body paragraph text.'));
        final h2Rect = tester.getRect(richTextFinderContaining('Section Two'));
        final bulletRect =
            tester.getRect(richTextFinderContaining('Bullet alpha'));
        final nestedBulletRect =
            tester.getRect(richTextFinderContaining('Nested bullet'));
        final todoRect =
            tester.getRect(richTextFinderContaining('Checklist alpha'));
        final num1Rect =
            tester.getRect(richTextFinderContaining('Numbered one'));

        expect((h1Rect.left - paraRect.left).abs(), lessThanOrEqualTo(1.0));
        expect((h2Rect.left - paraRect.left).abs(), lessThanOrEqualTo(1.0));
        expect(
          h2Rect.top - paraRect.bottom,
          greaterThan(bulletRect.top - h2Rect.bottom),
        );
        expect((bulletRect.left - todoRect.left).abs(), lessThanOrEqualTo(1.0));
        final bulletDotRect = tester.getRect(
          find.descendant(
            of: listRowFinderContaining('Bullet alpha').first,
            matching: bulletMarkerFinder(),
          ),
        );
        expect(
          (bulletDotRect.center.dy - bulletRect.center.dy).abs(),
          lessThanOrEqualTo(1.5),
        );
        expect(nestedBulletRect.left, greaterThan(bulletRect.left + 18.0));
        expect(num1Rect.left, greaterThan(paraRect.left + 12.0));

        final endSel = DaywellAppFlowyEditorCommands.buildEndSelection(doc);
        expect(endSel, isNotNull);
        final endNode = doc.nodeAtPath(endSel!.end.path);
        expect(endNode?.type, isNot(equals(DividerBlockKeys.type)));
      },
    );

    testWidgets(
      '6. Reading and editing modes preserve consistent checklist and paragraph layout without unexpected shifts',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '## Plan\n\nParagraph stability check.\n\n- Stable bullet row\n- [ ] Stable checklist row',
        );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: false,
          ),
        );
        await tester.pumpAndSettle();

        final readPara = tester
            .getRect(richTextFinderContaining('Paragraph stability check.'));
        final readBulletDot = tester.getRect(
          find.descendant(
            of: listRowFinderContaining('Stable bullet row').first,
            matching: bulletMarkerFinder(),
          ),
        );
        final readBulletText =
            tester.getRect(richTextFinderContaining('Stable bullet row'));
        final readBox =
            tester.getRect(find.byIcon(Icons.check_box_outline_blank_rounded));
        final readTodo =
            tester.getRect(richTextFinderContaining('Stable checklist row'));

        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: editorState,
            editable: true,
          ),
        );
        await tester.pumpAndSettle();

        final editPara = tester
            .getRect(richTextFinderContaining('Paragraph stability check.'));
        final editBulletDot = tester.getRect(
          find.descendant(
            of: listRowFinderContaining('Stable bullet row').first,
            matching: bulletMarkerFinder(),
          ),
        );
        final editBulletText =
            tester.getRect(richTextFinderContaining('Stable bullet row'));
        final editBox =
            tester.getRect(find.byIcon(Icons.check_box_outline_blank_rounded));
        final editTodo =
            tester.getRect(richTextFinderContaining('Stable checklist row'));

        expect((editPara.left - readPara.left).abs(), lessThanOrEqualTo(1.0));
        expect((editPara.top - readPara.top).abs(), lessThanOrEqualTo(1.0));
        expect(
          (editBulletDot.left - readBulletDot.left).abs(),
          lessThanOrEqualTo(1.0),
        );
        expect(
          (editBulletDot.top - readBulletDot.top).abs(),
          lessThanOrEqualTo(1.0),
        );
        expect(
          (editBulletText.left - readBulletText.left).abs(),
          lessThanOrEqualTo(1.0),
        );
        expect(
          (editBulletText.top - readBulletText.top).abs(),
          lessThanOrEqualTo(1.0),
        );
        expect((editBox.left - readBox.left).abs(), lessThanOrEqualTo(1.0));
        expect((editBox.top - readBox.top).abs(), lessThanOrEqualTo(1.0));
        expect((editTodo.left - readTodo.left).abs(), lessThanOrEqualTo(1.0));
        expect((editTodo.top - readTodo.top).abs(), lessThanOrEqualTo(1.0));
      },
    );

    testWidgets(
      '7. Responsive widths (320dp compact, 390dp mobile, 840dp tablet) and 1.5x text scale stay aligned with no overflow',
      (WidgetTester tester) async {
        final configs = <({Size size, double scale})>[
          (size: const Size(320, 720), scale: 1.0),
          (size: const Size(390, 844), scale: 1.0),
          (size: const Size(840, 900), scale: 1.0),
          (size: const Size(320, 720), scale: 1.5),
          (size: const Size(390, 844), scale: 1.5),
        ];

        for (final cfg in configs) {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = cfg.size;

          final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
            '# Responsive Check\n\n- Bullet item\n- [ ] Single\n- [ ] Long checklist item verifying graceful text wrapping on narrow compact Android viewports and scaled typography\n  - [ ] Nested item text\n\n> Quoted responsive line\n\n```\nconst longToken = "offline_first_daywell_notes_block";\n```',
          );
          final editorState = EditorState(document: doc);

          await tester.pumpWidget(
            buildNotesBlockLayoutEditorHarness(
              editorState: editorState,
              editable: true,
              textScaleFactor: cfg.scale,
              viewportHeight: 1000,
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow or exception at ${cfg.size} scale=${cfg.scale}',
          );

          final bulletDot = tester.getRect(
            find.descendant(
              of: listRowFinderContaining('Bullet item').first,
              matching: bulletMarkerFinder(),
            ),
          );
          final bulletText =
              tester.getRect(richTextFinderContaining('Bullet item'));
          final boxes = find.byIcon(Icons.check_box_outline_blank_rounded);
          final singleBox = tester.getRect(boxes.at(0));
          final singleText = tester.getRect(richTextFinderContaining('Single'));
          final longBox = tester.getRect(boxes.at(1));
          final longText = tester.getRect(
            richTextFinderContaining('graceful text wrapping'),
          );

          expect(bulletText.left, greaterThan(bulletDot.right));
          expect(
            (bulletText.left - singleText.left).abs(),
            lessThanOrEqualTo(1.0),
          );
          expect(
            (bulletDot.center.dy - bulletText.center.dy).abs(),
            lessThanOrEqualTo(2.0),
            reason: 'Bullet vertical drift at ${cfg.size} scale=${cfg.scale}',
          );
          expect(singleText.left, greaterThan(singleBox.right));
          expect(longText.left, greaterThan(longBox.right));
          expect(singleText.right, lessThanOrEqualTo(cfg.size.width));
          expect(longText.right, lessThanOrEqualTo(cfg.size.width));
          expect(
            (singleBox.center.dy - singleText.center.dy).abs(),
            lessThanOrEqualTo(2.5),
            reason: 'Vertical drift at ${cfg.size} scale=${cfg.scale}',
          );

          final tooltipRect =
              tester.getRect(find.byTooltip('Mark item complete').first);
          expect(tooltipRect.height, greaterThanOrEqualTo(32.0));
          expect(tooltipRect.width, greaterThanOrEqualTo(28.0));

          editorState.dispose();
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );

    testWidgets(
      '8. Toggling a checklist checkbox inside NotesView persists via autosave without opening a hidden keyboard',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = N73InMemoryNotesRepository()
          ..seed(
            NoteEntity(
              id: 'n73-persist',
              title: 'Checklist Persistence Note',
              content: NoteDocumentCodec.fromMarkdown(
                '- [ ] Verify checkbox persistence\n- [x] Already done',
              ),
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

        await tester.tap(find.text('Checklist Persistence Note'));
        await tester.pumpAndSettle();

        expect(find.text('Edit text'), findsNothing);
        expect(find.text('Finish editing'), findsNothing);
        expect(tester.testTextInput.isVisible, isFalse);
        await tester.tap(find.byTooltip('Mark item complete'));
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byTooltip('Mark item incomplete'), findsNWidgets(2));
        expect(tester.testTextInput.isVisible, isFalse);

        final saved = repo.store['n73-persist'];
        expect(saved, isNotNull);
        final summary = NoteDocumentCodec.inspectChecklists(saved!.content);
        expect(summary.totalCount, equals(2));
        expect(summary.checkedCount, equals(2));

        // Focusing body opens keyboard, dismissing it keeps it closed on checkbox tap
        await tester.tap(
          find.textContaining('Verify checkbox persistence',
              findRichText: true),
        );
        await tester.pumpAndSettle();
        expect(tester.testTextInput.isVisible, isTrue);
        tester.testTextInput.hide();
        await tester.pump();
        expect(tester.testTextInput.isVisible, isFalse);

        await tester.tap(find.byTooltip('Mark item incomplete').first);
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pumpAndSettle();

        expect(tester.testTextInput.isVisible, isFalse);
        final updated = repo.store['n73-persist'];
        expect(updated, isNotNull);
        final updatedSummary =
            NoteDocumentCodec.inspectChecklists(updated!.content);
        expect(updatedSummary.totalCount, equals(2));
        expect(updatedSummary.checkedCount, equals(1));
      },
    );
  });
}
