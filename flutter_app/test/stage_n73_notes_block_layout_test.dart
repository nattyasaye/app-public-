import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/notes/note_contracts.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';

class _N73InMemoryNotesRepository implements INotesRepository {
  final Map<String, NoteEntity> store = <String, NoteEntity>{};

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
    return store.values
        .where(
          (NoteEntity n) =>
              n.linkedModule == linkedModule &&
              n.linkedId == linkedId &&
              (includeArchived || !n.isArchived) &&
              (includeTrashed || !n.isTrashed),
        )
        .toList();
  }

  @override
  Future<int> clearLinksForTarget({
    required String linkedModule,
    required String linkedId,
  }) async =>
      0;

  @override
  Future<List<NoteEntity>> searchNotes(String query) async {
    return store.values
        .where((NoteEntity n) => !n.isTrashed && n.matchesQuery(query))
        .toList();
  }

  @override
  Future<NoteEntity> updateNote(NoteEntity note) async {
    store[note.id] = note;
    return note;
  }
}

Widget _buildEditorHarness({
  required EditorState editorState,
  required bool editable,
  ThemeData? theme,
  double textScaleFactor = 1.0,
  double viewportHeight = 820.0,
  void Function(Node node)? onToggleTodoNode,
}) {
  return MaterialApp(
    theme: theme ?? DaywellTheme.light,
    home: Builder(
      builder: (BuildContext context) {
        final baseMedia = MediaQuery.of(context);
        return MediaQuery(
          data: baseMedia.copyWith(
            textScaler: TextScaler.linear(textScaleFactor),
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              child: DaywellAppFlowyNoteEditor(
                editorState: editorState,
                editable: editable,
                viewportHeight: viewportHeight,
                onToggleTodoNode: onToggleTodoNode,
              ),
            ),
          ),
        );
      },
    ),
  );
}

Finder _richTextFinderContaining(String snippet) {
  return find.byWidgetPredicate((Widget widget) {
    if (widget is! AppFlowyRichText) return false;
    return (widget.node.delta?.toPlainText() ?? '').contains(snippet);
  });
}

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
          _buildEditorHarness(editorState: editorState, editable: true),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final paragraphRect =
            tester.getRect(_richTextFinderContaining('Lead paragraph line'));
        final checkboxes = find.byIcon(Icons.check_box_outline_blank_rounded);
        expect(checkboxes, findsNWidgets(3));

        final box1 = tester.getRect(checkboxes.at(0));
        final box2 = tester.getRect(checkboxes.at(1));
        final box3 = tester.getRect(checkboxes.at(2));

        final text1 =
            tester.getRect(_richTextFinderContaining('First checklist item'));
        final text2 =
            tester.getRect(_richTextFinderContaining('Second checklist item'));
        final text3 =
            tester.getRect(_richTextFinderContaining('Third checklist item'));

        // Checkbox icon starts flush with paragraph left edge (no 14dp padded IconButton inset).
        expect((box1.left - paragraphRect.left).abs(), lessThanOrEqualTo(2.0));

        // Horizontal spacing between checkbox icon and text is natural (8dp token gutter, no overlap).
        final horizontalGap = text1.left - box1.right;
        expect(horizontalGap, greaterThanOrEqualTo(6.0));
        expect(horizontalGap, lessThanOrEqualTo(12.0));

        // Vertical optical alignment between checkbox center and first-line text center.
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

        // Consistent vertical spacing across consecutive single-line checklist rows
        // and no Material 48dp padded bloat (row pitch well under 46dp).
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
          _buildEditorHarness(editorState: editorState, editable: true),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final checkboxes = find.byIcon(Icons.check_box_outline_blank_rounded);
        final shortTextRect =
            tester.getRect(_richTextFinderContaining('Short item'));
        final longTextRect =
            tester.getRect(_richTextFinderContaining('deliberately long'));
        final followTextRect =
            tester.getRect(_richTextFinderContaining('Following item'));
        final longBoxRect = tester.getRect(checkboxes.at(1));

        // Multiline text actually wrapped to at least 2 lines.
        expect(longTextRect.height, greaterThan(shortTextRect.height * 1.8));

        // Wrapped continuation lines share the exact text column to the right of the checkbox.
        expect(
          (longTextRect.left - shortTextRect.left).abs(),
          lessThanOrEqualTo(0.5),
        );
        expect(longTextRect.left, greaterThan(longBoxRect.right));

        // Checkbox remains optically aligned with the first line, not vertically centered on the tall multiline block.
        final expectedFirstLineCenter =
            longTextRect.top + (shortTextRect.height / 2.0);
        expect(
          (longBoxRect.center.dy - expectedFirstLineCenter).abs(),
          lessThanOrEqualTo(2.5),
        );
        expect(longBoxRect.center.dy, lessThan(longTextRect.center.dy));

        // Symmetric vertical gap after multiline item matches single-line item gap.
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
          _buildEditorHarness(editorState: editorState, editable: true),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final checkboxes = find.byIcon(Icons.check_box_outline_blank_rounded);
        expect(checkboxes, findsNWidgets(3));

        final parentBox = tester.getRect(checkboxes.at(0));
        final childBox = tester.getRect(checkboxes.at(1));
        final grandBox = tester.getRect(checkboxes.at(2));

        final parentText =
            tester.getRect(_richTextFinderContaining('Parent task'));
        final childText =
            tester.getRect(_richTextFinderContaining('Child task'));
        final grandText =
            tester.getRect(_richTextFinderContaining('Grandchild task'));

        final indent1 = childBox.left - parentBox.left;
        final indent2 = grandBox.left - childBox.left;
        expect(indent1, greaterThanOrEqualTo(20.0));
        expect((indent2 - indent1).abs(), lessThanOrEqualTo(1.0));

        // Child checkbox left aligns closely with parent text start column.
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
            _buildEditorHarness(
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

          // Checked text applies lineThrough via AppFlowyRichText textSpanDecorator.
          final doneRichText = tester.widget<AppFlowyRichText>(
            _richTextFinderContaining('Done task'),
          );
          final decorated = doneRichText.textSpanDecorator
              ?.call(const TextSpan(text: 'Done task'));
          expect(
            decorated?.style?.decoration,
            equals(TextDecoration.lineThrough),
          );

          final openRichText = tester.widget<AppFlowyRichText>(
            _richTextFinderContaining('Open task'),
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
          _buildEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 1400,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final h1Rect = tester.getRect(_richTextFinderContaining('Top Heading'));
        final paraRect =
            tester.getRect(_richTextFinderContaining('Body paragraph text.'));
        final h2Rect = tester.getRect(_richTextFinderContaining('Section Two'));
        final bulletRect =
            tester.getRect(_richTextFinderContaining('Bullet alpha'));
        final nestedBulletRect =
            tester.getRect(_richTextFinderContaining('Nested bullet'));
        final todoRect =
            tester.getRect(_richTextFinderContaining('Checklist alpha'));
        final num1Rect =
            tester.getRect(_richTextFinderContaining('Numbered one'));

        // Headings and paragraphs share the same left alignment.
        expect((h1Rect.left - paraRect.left).abs(), lessThanOrEqualTo(1.0));
        expect((h2Rect.left - paraRect.left).abs(), lessThanOrEqualTo(1.0));

        // Section heading has clear separation above it relative to below it.
        expect(
          h2Rect.top - paraRect.bottom,
          greaterThan(bulletRect.top - h2Rect.bottom),
        );

        // Bulleted list text and checklist text share the exact same starting column.
        expect((bulletRect.left - todoRect.left).abs(), lessThanOrEqualTo(1.0));
        expect(nestedBulletRect.left, greaterThan(bulletRect.left + 18.0));

        // Numbered list text is indented to the right of paragraph text.
        expect(num1Rect.left, greaterThan(paraRect.left + 12.0));

        // Trailing divider is still skipped by buildEndSelection (N7.2 invariant).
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
          '## Plan\n\nParagraph stability check.\n\n- [ ] Stable checklist row',
        );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          _buildEditorHarness(editorState: editorState, editable: false),
        );
        await tester.pumpAndSettle();

        final readPara = tester
            .getRect(_richTextFinderContaining('Paragraph stability check.'));
        final readBox =
            tester.getRect(find.byIcon(Icons.check_box_outline_blank_rounded));
        final readTodo =
            tester.getRect(_richTextFinderContaining('Stable checklist row'));

        await tester.pumpWidget(
          _buildEditorHarness(editorState: editorState, editable: true),
        );
        await tester.pumpAndSettle();

        final editPara = tester
            .getRect(_richTextFinderContaining('Paragraph stability check.'));
        final editBox =
            tester.getRect(find.byIcon(Icons.check_box_outline_blank_rounded));
        final editTodo =
            tester.getRect(_richTextFinderContaining('Stable checklist row'));

        expect((editPara.left - readPara.left).abs(), lessThanOrEqualTo(1.0));
        expect((editPara.top - readPara.top).abs(), lessThanOrEqualTo(1.0));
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
            '# Responsive Check\n\n- [ ] Single\n- [ ] Long checklist item verifying graceful text wrapping on narrow compact Android viewports and scaled typography\n  - [ ] Nested item text\n\n> Quoted responsive line\n\n```\nconst longToken = "offline_first_daywell_notes_block";\n```',
          );
          final editorState = EditorState(document: doc);

          await tester.pumpWidget(
            _buildEditorHarness(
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

          final boxes = find.byIcon(Icons.check_box_outline_blank_rounded);
          final singleBox = tester.getRect(boxes.at(0));
          final singleText =
              tester.getRect(_richTextFinderContaining('Single'));
          final longBox = tester.getRect(boxes.at(1));
          final longText = tester.getRect(
            _richTextFinderContaining('graceful text wrapping'),
          );

          // No overlap between checkbox and text.
          expect(singleText.left, greaterThan(singleBox.right));
          expect(longText.left, greaterThan(longBox.right));

          // Content stays within screen width.
          expect(singleText.right, lessThanOrEqualTo(cfg.size.width));
          expect(longText.right, lessThanOrEqualTo(cfg.size.width));

          // Optical first-line alignment holds at both 1.0x and 1.5x text scaling.
          expect(
            (singleBox.center.dy - singleText.center.dy).abs(),
            lessThanOrEqualTo(2.5),
            reason: 'Vertical drift at ${cfg.size} scale=${cfg.scale}',
          );

          // Touch target remains usable at all scales.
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

        final repo = _N73InMemoryNotesRepository()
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

        // In Read mode, tapping the checkbox toggles & persists without opening keyboard or entering edit mode.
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

        // Also verify in Edit mode after keyboard dismissal that tapping a checkbox
        // does not unexpectedly reopen the keyboard and persists the updated state.
        await tester.tap(find.text('Edit text'));
        await tester.pumpAndSettle();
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
