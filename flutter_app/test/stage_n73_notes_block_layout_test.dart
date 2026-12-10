import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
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
  TextDirection textDirection = TextDirection.ltr,
  void Function(Node node)? onToggleTodoNode,
}) {
  return MaterialApp(
    theme: theme ?? DaywellTheme.light,
    home: Directionality(
      textDirection: textDirection,
      child: Builder(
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
    ),
  );
}

Row _numberedRowForMarker(WidgetTester tester, String markerLabel) {
  final rowFinder = find.ancestor(
    of: find.text(markerLabel),
    matching: find.byType(Row),
  );
  return tester.widget<Row>(rowFinder.first);
}

Finder _richTextFinderContaining(String snippet) {
  return find.byWidgetPredicate((Widget widget) {
    if (widget is! AppFlowyRichText) return false;
    return (widget.node.delta?.toPlainText() ?? '').contains(snippet);
  });
}

List<BoxDecoration> _bulletMarkerDecorations(WidgetTester tester) {
  final finder = find.byWidgetPredicate((Widget widget) {
    if (widget is! Container) return false;
    final decoration = widget.decoration;
    if (decoration is! BoxDecoration) return false;
    final constraints = widget.constraints;
    if (constraints == null ||
        constraints.maxWidth > 10.0 ||
        constraints.maxHeight > 10.0) {
      return false;
    }
    return decoration.shape == BoxShape.circle ||
        decoration.borderRadius == BorderRadius.circular(1.5);
  });
  final result = <BoxDecoration>[];
  for (final Container container in tester.widgetList<Container>(finder)) {
    final decoration = container.decoration;
    if (decoration is BoxDecoration) {
      result.add(decoration);
    }
  }
  return result;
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
          _buildEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 1100,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final paraRect =
            tester.getRect(_richTextFinderContaining('Lead paragraph'));
        final m1 = tester.getRect(find.text('1.'));
        final m9 = tester.getRect(find.text('9.'));
        final m10 = tester.getRect(find.text('10.'));
        final t1 = tester.getRect(_richTextFinderContaining('Item one'));
        final t9 = tester.getRect(_richTextFinderContaining('Item nine'));
        final t10 = tester.getRect(_richTextFinderContaining('Item ten'));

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
            tester.getRect(_richTextFinderContaining('Ninety-eight item'));
        final t100 = tester.getRect(_richTextFinderContaining('Hundred item'));

        expect((t100.left - t98.left).abs(), lessThanOrEqualTo(0.5));
        expect((m100.right - m98.right).abs(), lessThanOrEqualTo(0.5));
        expect(t100.left - m100.right, greaterThanOrEqualTo(6.0));

        // Verify live transition from 1..9 to 1..10 updates sibling leading widths.
        final liveDoc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '1. Live one\n2. Live two\n3. Live three\n4. Live four\n5. Live five\n6. Live six\n7. Live seven\n8. Live eight\n9. Live nine',
        );
        final liveState = EditorState(document: liveDoc);
        addTearDown(liveState.dispose);

        await tester.pumpWidget(
          _buildEditorHarness(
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

        final liveT1 = tester.getRect(_richTextFinderContaining('Live one'));
        final liveT10 = tester.getRect(_richTextFinderContaining('Live ten'));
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
          _buildEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 900,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final shortText =
            tester.getRect(_richTextFinderContaining('Short item'));
        final long2Text = tester.getRect(
          _richTextFinderContaining('deliberately long numbered list item'),
        );
        final long10Text = tester.getRect(
          _richTextFinderContaining('tenth numbered item is also deliberately'),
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
          _buildEditorHarness(editorState: editorState, editable: true),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final paraRect =
            tester.getRect(_richTextFinderContaining('Paragraph baseline'));
        final bulletRect =
            tester.getRect(_richTextFinderContaining('Bullet alpha'));
        final todoRect =
            tester.getRect(_richTextFinderContaining('Checklist alpha'));
        final num1Rect =
            tester.getRect(_richTextFinderContaining('Numbered alpha'));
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
          _buildEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 1150,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final num0 =
            tester.getRect(_richTextFinderContaining('Num level zero'));
        final num1 = tester.getRect(_richTextFinderContaining('Num level one'));
        final num2 = tester.getRect(_richTextFinderContaining('Num level two'));

        final numIndent1 = num1.left - num0.left;
        final numIndent2 = num2.left - num1.left;
        expect(numIndent1, greaterThanOrEqualTo(20.0));
        expect((numIndent2 - numIndent1).abs(), lessThanOrEqualTo(1.0));

        // Mixed Bullet -> Numbered -> Bullet indentation & checklist -> Numbered -> Bullet.
        final bulletRoot =
            tester.getRect(_richTextFinderContaining('Bullet root'));
        final numUnderBullet =
            tester.getRect(_richTextFinderContaining('Num under bullet'));
        final bulletUnderNumUnderBullet = tester.getRect(
          _richTextFinderContaining('Bullet under num under bullet'),
        );
        expect(
            numUnderBullet.left - bulletRoot.left, greaterThanOrEqualTo(20.0));
        expect(
          bulletUnderNumUnderBullet.left - bulletRoot.left,
          greaterThanOrEqualTo(40.0),
        );

        final todoRoot = tester.getRect(_richTextFinderContaining('Todo root'));
        final numUnderTodo =
            tester.getRect(_richTextFinderContaining('Num under todo'));
        final bulletUnderNumUnderTodo = tester.getRect(
          _richTextFinderContaining('Bullet under num under todo'),
        );
        expect(numUnderTodo.left - todoRoot.left, greaterThanOrEqualTo(20.0));
        expect(
          bulletUnderNumUnderTodo.left - todoRoot.left,
          greaterThanOrEqualTo(40.0),
        );

        // Verify _listNestingDepth across mixed parents via rendered bullet shapes:
        // 0: Bullet under num (depth 1 -> hollow circle)
        // 1: Bullet under bullet under num (depth 2 -> filled rounded square)
        // 2: Bullet root (depth 0 -> solid circle)
        // 3: Bullet under num under bullet (depth 2 -> filled rounded square)
        // 4: Bullet under num under todo (depth 2 -> filled rounded square)
        final decorations = _bulletMarkerDecorations(tester);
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
            _buildEditorHarness(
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
          final editT1 = tester.getRect(_richTextFinderContaining('Alpha'));
          final editT10 = tester
              .getRect(_richTextFinderContaining('Wrapped numbered item'));
          final nestedBullet =
              tester.getRect(_richTextFinderContaining('Nested mixed bullet'));
          final nestedTodo =
              tester.getRect(_richTextFinderContaining('Nested checklist'));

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
            _buildEditorHarness(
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
          final readT10 = tester
              .getRect(_richTextFinderContaining('Wrapped numbered item'));
          expect((readM10.left - editM10.left).abs(), lessThanOrEqualTo(1.0));
          expect((readT10.left - editT10.left).abs(), lessThanOrEqualTo(1.0));

          editorState.dispose();
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );
  });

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
          _buildEditorHarness(
            editorState: editorState,
            editable: true,
            textDirection: TextDirection.ltr,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(
          _numberedRowForMarker(tester, '1.').textDirection,
          equals(TextDirection.ltr),
        );
        expect(
          tester.widget<Text>(find.text('1.')).textDirection,
          equals(TextDirection.ltr),
        );
        expect(
          tester
              .widget<AppFlowyRichText>(
                  _richTextFinderContaining('First LTR item'))
              .textDirection,
          equals(TextDirection.ltr),
        );

        final paraRect =
            tester.getRect(_richTextFinderContaining('Lead LTR paragraph'));
        final m1 = tester.getRect(find.text('1.'));
        final m2 = tester.getRect(find.text('2.'));
        final t1 = tester.getRect(_richTextFinderContaining('First LTR item'));
        final t2 = tester.getRect(_richTextFinderContaining('Second LTR item'));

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
          _buildEditorHarness(
            editorState: editorState,
            editable: true,
            textDirection: TextDirection.rtl,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(
          _numberedRowForMarker(tester, '1.').textDirection,
          equals(TextDirection.rtl),
        );
        expect(
          _numberedRowForMarker(tester, '2.').textDirection,
          equals(TextDirection.rtl),
        );
        final m1Widget = tester.widget<Text>(find.text('1.'));
        expect(m1Widget.textDirection, equals(TextDirection.rtl));
        expect(
          tester
              .widget<AppFlowyRichText>(
                  _richTextFinderContaining('العنصر الأول'))
              .textDirection,
          equals(TextDirection.rtl),
        );

        final paraRect =
            tester.getRect(_richTextFinderContaining('فقرة تمهيدية عربية'));
        final m1 = tester.getRect(find.text('1.'));
        final m2 = tester.getRect(find.text('2.'));
        final t1 = tester.getRect(_richTextFinderContaining('العنصر الأول'));
        final t2 = tester.getRect(_richTextFinderContaining('العنصر الثاني'));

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
          _buildEditorHarness(
            editorState: editorState,
            editable: true,
            textDirection: TextDirection.ltr,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(
          _numberedRowForMarker(tester, '1.').textDirection,
          equals(TextDirection.ltr),
        );
        expect(
          _numberedRowForMarker(tester, '2.').textDirection,
          equals(TextDirection.rtl),
        );
        expect(
          _numberedRowForMarker(tester, '3.').textDirection,
          equals(TextDirection.ltr),
        );
        expect(
          tester.widget<Text>(find.text('2.')).textDirection,
          equals(TextDirection.rtl),
        );
        expect(
          tester
              .widget<AppFlowyRichText>(
                _richTextFinderContaining('عنصر عربي داخل مستند إنجليزي'),
              )
              .textDirection,
          equals(TextDirection.rtl),
        );

        final paraRect = tester
            .getRect(_richTextFinderContaining('Leading English paragraph'));
        final m1 = tester.getRect(find.text('1.'));
        final m2 = tester.getRect(find.text('2.'));
        final m3 = tester.getRect(find.text('3.'));
        final t1 =
            tester.getRect(_richTextFinderContaining('English item one'));
        final t2 = tester.getRect(
          _richTextFinderContaining('عنصر عربي داخل مستند إنجليزي'),
        );
        final t3 =
            tester.getRect(_richTextFinderContaining('Another English item'));

        // LTR siblings remain left-aligned with markers on the left.
        expect(t1.left, greaterThan(m1.right));
        expect(
          (t1.left - m1.right - SharedDesignTokens.spacingSm).abs(),
          lessThanOrEqualTo(1.5),
        );
        expect((m3.right - m1.right).abs(), lessThanOrEqualTo(0.5));
        expect((t3.left - t1.left).abs(), lessThanOrEqualTo(0.5));

        // RTL item inside the LTR document places its marker on the right side of its text.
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
          _buildEditorHarness(
            editorState: mixedState,
            editable: true,
            textDirection: TextDirection.ltr,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Item 1 (RTL text + embedded LTR digits) resolves to RTL even inside an LTR doc.
        expect(
          _numberedRowForMarker(tester, '1.').textDirection,
          equals(TextDirection.rtl),
        );
        expect(
          tester.widget<Text>(find.text('1.')).textDirection,
          equals(TextDirection.rtl),
        );
        expect(
          tester
              .widget<AppFlowyRichText>(
                _richTextFinderContaining('المرحلة 2026 للتقرير العربي'),
              )
              .textDirection,
          equals(TextDirection.rtl),
        );
        final m1 = tester.getRect(find.text('1.'));
        final t1 = tester.getRect(
          _richTextFinderContaining('المرحلة 2026 للتقرير العربي'),
        );
        expect(m1.left, greaterThan(t1.right));
        expect(
          (m1.left - t1.right - SharedDesignTokens.spacingSm).abs(),
          lessThanOrEqualTo(1.5),
        );

        // Item 2 (leading LTR digits + RTL text) always keeps Row, marker Text, and RichText synchronized.
        final row2Dir = _numberedRowForMarker(tester, '2.').textDirection;
        final text2Dir = tester.widget<Text>(find.text('2.')).textDirection;
        final rich2Dir = tester
            .widget<AppFlowyRichText>(
              _richTextFinderContaining('2026 مرحبا بالعالم'),
            )
            .textDirection;
        expect(row2Dir, equals(rich2Dir));
        expect(text2Dir, equals(rich2Dir));
        final m2 = tester.getRect(find.text('2.'));
        final t2 =
            tester.getRect(_richTextFinderContaining('2026 مرحبا بالعالم'));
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

        // Case B: Leading LTR digits + RTL text in an RTL document always resolves RTL.
        await tester.pumpWidget(
          _buildEditorHarness(
            editorState: mixedState,
            editable: true,
            textDirection: TextDirection.rtl,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(
          _numberedRowForMarker(tester, '2.').textDirection,
          equals(TextDirection.rtl),
        );
        expect(
          tester.widget<Text>(find.text('2.')).textDirection,
          equals(TextDirection.rtl),
        );
        final rtlM2 = tester.getRect(find.text('2.'));
        final rtlT2 =
            tester.getRect(_richTextFinderContaining('2026 مرحبا بالعالم'));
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
          _buildEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 1100,
            textDirection: TextDirection.rtl,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final paraRect =
            tester.getRect(_richTextFinderContaining('فقرة مرجعية عربية'));
        final m1 = tester.getRect(find.text('1.'));
        final m9 = tester.getRect(find.text('9.'));
        final m10 = tester.getRect(find.text('10.'));
        final t1 = tester.getRect(_richTextFinderContaining('البند الأول'));
        final t9 = tester.getRect(_richTextFinderContaining('البند التاسع'));
        final t10 = tester.getRect(_richTextFinderContaining('البند العاشر'));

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
            tester.getRect(_richTextFinderContaining('البند ثمانية وتسعون'));
        final t100 = tester.getRect(_richTextFinderContaining('البند مئة'));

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
          _buildEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 900,
            textDirection: TextDirection.rtl,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final shortText =
            tester.getRect(_richTextFinderContaining('عنصر قصير'));
        final long2Text = tester.getRect(
          _richTextFinderContaining('هذا عنصر طويل جدا في القائمة المرقمة'),
        );
        final long10Text = tester.getRect(
          _richTextFinderContaining(
              'هذا البند العاشر طويل ايضا باللغة العربية'),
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
        expect(
          (long2Text.left - shortText.left).abs(),
          lessThanOrEqualTo(0.5),
        );
        expect(long2Text.right, lessThan(m2.left));
        expect(long10Text.right, lessThan(m10.left));
        expect(
          (m2.left - long2Text.right - SharedDesignTokens.spacingSm).abs(),
          lessThanOrEqualTo(1.5),
        );
        expect(
          (m10.left - long10Text.right - SharedDesignTokens.spacingSm).abs(),
          lessThanOrEqualTo(1.5),
        );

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

        final mixedDoc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '1. English item stable\n2. عنصر عربي ثابت في القراءة والتحرير',
        );
        final mixedState = EditorState(document: mixedDoc);
        addTearDown(mixedState.dispose);

        await tester.pumpWidget(
          _buildEditorHarness(
            editorState: mixedState,
            editable: false,
            textDirection: TextDirection.ltr,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final readM1 = tester.getRect(find.text('1.'));
        final readM2 = tester.getRect(find.text('2.'));
        final readT1 =
            tester.getRect(_richTextFinderContaining('English item stable'));
        final readT2 = tester.getRect(
          _richTextFinderContaining('عنصر عربي ثابت في القراءة والتحرير'),
        );

        await tester.pumpWidget(
          _buildEditorHarness(
            editorState: mixedState,
            editable: true,
            textDirection: TextDirection.ltr,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final editM1 = tester.getRect(find.text('1.'));
        final editM2 = tester.getRect(find.text('2.'));
        final editT1 =
            tester.getRect(_richTextFinderContaining('English item stable'));
        final editT2 = tester.getRect(
          _richTextFinderContaining('عنصر عربي ثابت في القراءة والتحرير'),
        );

        expect((editM1.left - readM1.left).abs(), lessThanOrEqualTo(1.0));
        expect((editM1.right - readM1.right).abs(), lessThanOrEqualTo(1.0));
        expect((editM1.top - readM1.top).abs(), lessThanOrEqualTo(1.0));
        expect((editT1.left - readT1.left).abs(), lessThanOrEqualTo(1.0));
        expect((editT1.top - readT1.top).abs(), lessThanOrEqualTo(1.0));

        expect((editM2.left - readM2.left).abs(), lessThanOrEqualTo(1.0));
        expect((editM2.right - readM2.right).abs(), lessThanOrEqualTo(1.0));
        expect((editM2.top - readM2.top).abs(), lessThanOrEqualTo(1.0));
        expect((editT2.left - readT2.left).abs(), lessThanOrEqualTo(1.0));
        expect((editT2.right - readT2.right).abs(), lessThanOrEqualTo(1.0));
        expect((editT2.top - readT2.top).abs(), lessThanOrEqualTo(1.0));
        expect(editM2.left, greaterThan(editT2.right));
      },
    );
  });

  group('Stage 1D.3 — Numbered List Mutation and Stale-Numbering Protection',
      () {
    List<int?> storedNumbers(List<Node> nodes) {
      return nodes
          .where((Node n) => n.type == NumberedListBlockKeys.type)
          .map((Node n) => n.attributes[NumberedListBlockKeys.number] as int?)
          .toList();
    }

    Future<bool> dispatchCharShortcut(
      WidgetTester tester,
      EditorState editorState,
      String character,
    ) async {
      final editor = tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor));
      for (final event in editor.characterShortcutEvents) {
        if (event.character == character) {
          if (await event.handler(editorState)) {
            await tester.pumpAndSettle();
            return true;
          }
        }
      }
      await tester.pumpAndSettle();
      return false;
    }

    Future<KeyEventResult> dispatchCommandByKey(
      WidgetTester tester,
      EditorState editorState,
      String key,
    ) async {
      final editor = tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor));
      final cmd = editor.commandShortcutEvents.firstWhere(
        (CommandShortcutEvent e) => e.key == key,
      );
      final result = cmd.handler(editorState);
      await tester.pumpAndSettle();
      return result;
    }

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
          _buildEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 1100,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          storedNumbers(editorState.document.root.children),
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
          storedNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3, 4, 5, 6, 7, 8, 9]),
        );
        for (var n = 1; n <= 9; n++) {
          expect(find.text('$n.'), findsOneWidget);
        }
        expect(find.text('10.'), findsNothing);
        expect(_richTextFinderContaining('Item two'), findsNothing);
        expect(
          DaywellAppFlowyDocumentAdapter.toMarkdown(editorState.document),
          contains('9. Item ten'),
        );

        // Deleting item 1 must reset surviving head item ("Item three") to 1.
        final item1 = editorState.document.nodeAtPath(<int>[0])!;
        final deleteOneTx = editorState.transaction..deleteNode(item1);
        await editorState.apply(deleteOneTx);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(
          storedNumbers(editorState.document.root.children),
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
          _buildEditorHarness(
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
          storedNumbers(editorState.document.root.children),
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
          _buildEditorHarness(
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

        expect(await dispatchCharShortcut(tester, editorState, '\n'), isTrue);
        expect(tester.takeException(), isNull);

        expect(
          storedNumbers(editorState.document.root.children),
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

        expect(await dispatchCharShortcut(tester, editorState, '\n'), isTrue);
        expect(tester.takeException(), isNull);
        expect(
          storedNumbers(editorState.document.root.children),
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
          _buildEditorHarness(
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

        expect(await dispatchCharShortcut(tester, editorState, '\n'), isTrue);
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
          _buildEditorHarness(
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
          await dispatchCommandByKey(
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
          storedNumbers(editorState.document.root.children),
          equals(<int>[1, 2]),
        );
        expect(find.text('1.'), findsOneWidget);
        expect(find.text('2.'), findsOneWidget);
        expect(find.text('3.'), findsNothing);

        // Backspace at offset 0 of the first item exits it to paragraph and resets Gamma to 1.
        await editorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[0], offset: 0)),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pumpAndSettle();

        expect(
          await dispatchCommandByKey(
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

    testWidgets(
      '6. Undo and redo after insertion and deletion restore exact stored attributes and rendered numbers',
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
          _buildEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 820,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Step 1: Insert between One and Two.
        final insertTx = editorState.transaction
          ..insertNode(
            <int>[1],
            numberedListNode(delta: Delta()..insert('Inserted')),
          );
        await editorState.apply(insertTx);
        await tester.pumpAndSettle();
        // Allow UndoManager's 50ms debounce window to seal Step 1 as its own entry.
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          storedNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3, 4]),
        );
        expect(find.text('4.'), findsOneWidget);

        // Step 2: Delete Two at path [2].
        final twoNode = editorState.document.nodeAtPath(<int>[2])!;
        final deleteTx = editorState.transaction..deleteNode(twoNode);
        await editorState.apply(deleteTx);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          storedNumbers(editorState.document.root.children),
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
        await tester.pumpAndSettle();
        expect(
          storedNumbers(editorState.document.root.children),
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
        await tester.pumpAndSettle();
        expect(
          storedNumbers(editorState.document.root.children),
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
        await tester.pumpAndSettle();
        expect(
          storedNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3, 4]),
        );
        expect(find.text('4.'), findsOneWidget);

        // Redo deletion -> restores [1, 2, 3].
        expect(DaywellAppFlowyEditorCommands.redo(editorState), isTrue);
        await tester.pumpAndSettle();
        expect(
          storedNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3]),
        );
        expect(
          editorState.document.root.children
              .map((Node n) => n.delta?.toPlainText())
              .toList(),
          equals(<String>['One', 'Inserted', 'Three']),
        );
        expect(find.text('4.'), findsNothing);
      },
    );

    testWidgets(
      '7. Explicit non-1 starts (3, 4, 5) are preserved across insertions, deletions, appends, and round-trip export',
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
          _buildEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 820,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          storedNumbers(editorState.document.root.children),
          equals(<int>[3, 4, 5]),
        );
        expect(find.text('3.'), findsOneWidget);
        expect(find.text('4.'), findsOneWidget);
        expect(find.text('5.'), findsOneWidget);
        expect(find.text('1.'), findsNothing);

        // Insert item between 3. Three and 4. Four -> explicit start 3 stays 3 -> [3, 4, 5, 6].
        final insertTx = editorState.transaction
          ..insertNode(
            <int>[1],
            numberedListNode(delta: Delta()..insert('Inserted')),
          );
        await editorState.apply(insertTx);
        await tester.pumpAndSettle();
        expect(
          storedNumbers(editorState.document.root.children),
          equals(<int>[3, 4, 5, 6]),
        );
        expect(find.text('3.'), findsOneWidget);
        expect(find.text('6.'), findsOneWidget);

        // Delete inserted item [1] -> back to [3, 4, 5].
        final inserted = editorState.document.nodeAtPath(<int>[1])!;
        final deleteTx = editorState.transaction..deleteNode(inserted);
        await editorState.apply(deleteTx);
        await tester.pumpAndSettle();
        expect(
          storedNumbers(editorState.document.root.children),
          equals(<int>[3, 4, 5]),
        );
        expect(find.text('6.'), findsNothing);

        // Append with Enter on 5. Five -> [3, 4, 5, 6].
        final fiveNode = editorState.document.nodeAtPath(<int>[2])!;
        await editorState.updateSelectionWithReason(
          Selection.collapsed(
            Position(path: <int>[2], offset: fiveNode.delta?.length ?? 0),
          ),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pumpAndSettle();
        expect(await dispatchCharShortcut(tester, editorState, '\n'), isTrue);
        expect(
          storedNumbers(editorState.document.root.children),
          equals(<int>[3, 4, 5, 6]),
        );
        expect(find.text('3.'), findsOneWidget);
        expect(find.text('6.'), findsOneWidget);
        expect(
          DaywellAppFlowyDocumentAdapter.toMarkdown(editorState.document),
          startsWith('3. Three\n4. Four\n5. Five\n6.'),
        );
      },
    );

    testWidgets(
      '8. Nested numbered lists preserve independent numbering across deletions, insertions, indent, and outdent',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 900);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final doc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '1. Parent one\n   1. Child one\n   2. Child two\n2. Parent two\n   1. Second child one',
        );
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          _buildEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 860,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Delete Child one [0, 0] -> Child two becomes 1 while root stays [1, 2].
        final childOne = editorState.document.nodeAtPath(<int>[0, 0])!;
        final deleteChildTx = editorState.transaction..deleteNode(childOne);
        await editorState.apply(deleteChildTx);
        await tester.pumpAndSettle();

        expect(
          storedNumbers(editorState.document.root.children),
          equals(<int>[1, 2]),
        );
        expect(
          storedNumbers(editorState.document.nodeAtPath(<int>[0])!.children),
          equals(<int>[1]),
        );
        expect(
          storedNumbers(editorState.document.nodeAtPath(<int>[1])!.children),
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
        await tester.pumpAndSettle();

        expect(
          storedNumbers(editorState.document.nodeAtPath(<int>[0])!.children),
          equals(<int>[1, 2]),
        );
        expect(
          storedNumbers(editorState.document.root.children),
          equals(<int>[1, 2]),
        );

        // Indent Parent two via keyboard Tab command -> becomes child 3 of Parent one.
        await editorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[1], offset: 0)),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pumpAndSettle();
        expect(
          await dispatchCommandByKey(tester, editorState, indentCommand.key),
          equals(KeyEventResult.handled),
        );

        expect(
          storedNumbers(editorState.document.root.children),
          equals(<int>[1]),
        );
        expect(
          storedNumbers(editorState.document.nodeAtPath(<int>[0])!.children),
          equals(<int>[1, 2, 3]),
        );
        expect(find.text('3.'), findsOneWidget);

        // Outdent Parent two back via Shift+Tab command -> restores root [1, 2].
        await editorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[0, 2], offset: 0)),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pumpAndSettle();
        expect(
          await dispatchCommandByKey(tester, editorState, outdentCommand.key),
          equals(KeyEventResult.handled),
        );

        expect(
          storedNumbers(editorState.document.root.children),
          equals(<int>[1, 2]),
        );
        expect(
          storedNumbers(editorState.document.nodeAtPath(<int>[0])!.children),
          equals(<int>[1, 2]),
        );
        expect(
          storedNumbers(editorState.document.nodeAtPath(<int>[1])!.children),
          equals(<int>[1]),
        );
      },
    );

    testWidgets(
      '9. Converting between numbered, bulleted, checklist, paragraph, and promoting nested children preserves valid numbering',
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
          _buildEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 860,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Numbered -> Bulleted on middle item resets Three to 1.
        await editorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[1], offset: 1)),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pumpAndSettle();
        await DaywellAppFlowyEditorCommands.applyAction(
          editorState,
          NoteToolbarFormatAction.bulletList,
        );
        await tester.pumpAndSettle();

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
        await tester.pumpAndSettle();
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
        await tester.pumpAndSettle();
        expect(
          storedNumbers(editorState.document.root.children),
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
        await tester.pumpAndSettle();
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

        // Converting a numbered parent WITH nested numbered children into Paragraph
        // continues numbering from promoted children into the trailing sibling.
        final nestedDoc = DaywellAppFlowyDocumentAdapter.fromMarkdown(
          '1. Parent\n   1. Nested A\n   2. Nested B\n2. Following',
        );
        final nestedState = EditorState(document: nestedDoc);
        addTearDown(nestedState.dispose);

        await tester.pumpWidget(
          _buildEditorHarness(
            editorState: nestedState,
            editable: true,
            viewportHeight: 860,
          ),
        );
        await tester.pumpAndSettle();
        await nestedState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[0], offset: 1)),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pumpAndSettle();
        await DaywellAppFlowyEditorCommands.applyAction(
          nestedState,
          NoteToolbarFormatAction.numberedList,
        );
        await tester.pumpAndSettle();

        expect(
          nestedState.document.nodeAtPath(<int>[0])?.type,
          equals(ParagraphBlockKeys.type),
        );
        expect(
          storedNumbers(nestedState.document.root.children),
          equals(<int>[1, 2, 3]),
        );
        expect(find.text('1.'), findsOneWidget);
        expect(find.text('2.'), findsOneWidget);
        expect(find.text('3.'), findsOneWidget);
      },
    );

    testWidgets(
      '10. Programmatic reordering via Transaction.moveNode normalizes numbering and supports single-step undo',
      (WidgetTester tester) async {
        // Daywell Note editor does not currently expose drag handles or
        // move-up/move-down UI controls; reordering is supported through
        // AppFlowy Transaction.moveNode mutations.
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
          _buildEditorHarness(
            editorState: editorState,
            editable: true,
            viewportHeight: 820,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Move "3. Gamma" to the top of the list.
        final gamma = editorState.document.nodeAtPath(<int>[2])!;
        final moveUpTx = editorState.transaction..moveNode(<int>[0], gamma);
        await editorState.apply(moveUpTx);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          editorState.document.root.children
              .map((Node n) => n.delta?.toPlainText())
              .toList(),
          equals(<String>['Gamma', 'Alpha', 'Beta', 'Delta']),
        );
        expect(
          storedNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3, 4]),
        );
        for (var n = 1; n <= 4; n++) {
          expect(find.text('$n.'), findsOneWidget);
        }

        // Move "4. Delta" to position 1 (between Gamma and Alpha).
        final delta = editorState.document.nodeAtPath(<int>[3])!;
        final moveMidTx = editorState.transaction..moveNode(<int>[1], delta);
        await editorState.apply(moveMidTx);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          editorState.document.root.children
              .map((Node n) => n.delta?.toPlainText())
              .toList(),
          equals(<String>['Gamma', 'Delta', 'Alpha', 'Beta']),
        );
        expect(
          storedNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3, 4]),
        );

        // Single undo restores [Gamma, Alpha, Beta, Delta] with [1, 2, 3, 4].
        expect(DaywellAppFlowyEditorCommands.undo(editorState), isTrue);
        await tester.pumpAndSettle();
        expect(
          editorState.document.root.children
              .map((Node n) => n.delta?.toPlainText())
              .toList(),
          equals(<String>['Gamma', 'Alpha', 'Beta', 'Delta']),
        );
        expect(
          storedNumbers(editorState.document.root.children),
          equals(<int>[1, 2, 3, 4]),
        );
      },
    );
  });
}
