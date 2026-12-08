import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_notes_formatting_toolbar.dart';

class _Stage2DInMemoryNotesRepository implements INotesRepository {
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
    return store.values.where((NoteEntity n) {
      if (n.linkedModule != linkedModule || n.linkedId != linkedId) {
        return false;
      }
      if (!includeArchived && n.isArchived) return false;
      if (!includeTrashed && n.isTrashed) return false;
      return true;
    }).toList();
  }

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

  @override
  Future<int> clearLinksForTarget({
    required String linkedModule,
    required String linkedId,
  }) async {
    return 0;
  }
}

void main() {
  final TargetPlatformVariant androidOnly =
      TargetPlatformVariant.only(TargetPlatform.android);

  void noop() {}

  Widget buildToolbar({
    DaywellAppFlowyToolbarSnapshot snapshot =
        const DaywellAppFlowyToolbarSnapshot(),
    NoteChecklistLineStatus? activeChecklist,
    bool showBottomSafeArea = true,
    ValueChanged<NoteToolbarFormatAction>? onApplyFormat,
    ValueChanged<int>? onToggleHeadingLevel,
    VoidCallback? onConvertToBody,
  }) {
    return DaywellNotesFormattingToolbar(
      snapshot: snapshot,
      activeChecklist: activeChecklist,
      showBottomSafeArea: showBottomSafeArea,
      onUndo: noop,
      onRedo: noop,
      onApplyFormat: onApplyFormat ?? (_) {},
      onToggleHeadingLevel: onToggleHeadingLevel ?? (_) {},
      onConvertToBody: onConvertToBody,
      onToggleUnderline: noop,
      onInsertDivider: noop,
      onInsertTable: noop,
      onIndentList: noop,
      onOutdentList: noop,
      onPreviousTableCell: noop,
      onNextTableCell: noop,
      onInsertTableRow: noop,
      onRemoveTableRow: noop,
      onInsertTableColumn: noop,
      onRemoveTableColumn: noop,
      onDeleteTable: noop,
      onOpenInternalLinkPicker: noop,
      onSmartInternalLink: noop,
      onOpenActiveInternalLink: (_) {},
      onRemoveInternalLink: noop,
      onOpenExternalLinkDialog: noop,
      onToggleActiveChecklist: noop,
    );
  }

  group('Stage 2D — Docked formatting toolbar reachability, a11y & safe area',
      () {
    testWidgets(
      '1. Pinned Format toggle is immediately visible and tappable at 360dp width (and 320dp @ 1.5x scale) with zero overflow',
      (WidgetTester tester) async {
        Future<void> verifyWidth(double width, {double textScale = 1.0}) async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 640),
                  textScaler: TextScaler.linear(textScale),
                ),
                child: Scaffold(
                  body: Align(
                    alignment: Alignment.bottomCenter,
                    child: SizedBox(
                      width: width,
                      child: buildToolbar(onConvertToBody: noop),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final Finder formatToggle = find.byTooltip('More formatting');
          expect(formatToggle, findsOneWidget);
          final Rect toolbarRect = tester.getRect(
            find.byType(DaywellNotesFormattingToolbar),
          );
          expect(toolbarRect.width, closeTo(width, 0.5));
          final Rect rect = tester.getRect(formatToggle);
          expect(rect.left, greaterThanOrEqualTo(toolbarRect.left));
          expect(rect.right, lessThanOrEqualTo(toolbarRect.right + 0.5));
          expect(rect.height, greaterThanOrEqualTo(48.0));

          // Tappable immediately WITHOUT scrolling first.
          await tester.tap(formatToggle);
          await tester.pumpAndSettle();
          expect(find.byTooltip('Heading 1'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }

        await verifyWidth(360.0);
        await verifyWidth(320.0, textScale: 1.5);
      },
      variant: androidOnly,
    );

    testWidgets(
      '2. Primary toolbar actions preserve order and scroll cleanly at 360dp without overflow',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: SizedBox(
                  width: 360.0,
                  child: buildToolbar(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        const List<String> expectedTooltips = <String>[
          'Undo',
          'Redo',
          'Bold',
          'Italic',
          'Checklist',
          'Bulleted list',
          'Numbered list',
          'Link note',
          'External link',
        ];
        double previousLeft = -1.0;
        for (final String tooltip in expectedTooltips) {
          final Finder btn = find.byTooltip(tooltip);
          expect(btn, findsOneWidget);
          final double left = tester.getTopLeft(btn).dx;
          expect(left, greaterThan(previousLeft));
          previousLeft = left;
          final Size size = tester.getSize(btn);
          expect(size.width, greaterThanOrEqualTo(48.0));
          expect(size.height, greaterThanOrEqualTo(48.0));
        }

        // Scroll to reach trailing External link action while Format stays pinned.
        final Rect formatBefore = tester.getRect(
          find.byTooltip('More formatting'),
        );
        await tester.ensureVisible(find.byTooltip('External link'));
        await tester.pumpAndSettle();
        final Rect formatAfter = tester.getRect(
          find.byTooltip('More formatting'),
        );
        expect(formatAfter, formatBefore);
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '3. Format drawer actions provide >= 48x48dp touch targets',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: SizedBox(
                  width: 360.0,
                  child: buildToolbar(
                    snapshot: const DaywellAppFlowyToolbarSnapshot(
                      heading1: true,
                      canIndent: true,
                      canOutdent: true,
                    ),
                    onConvertToBody: noop,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('More formatting'));
        await tester.pumpAndSettle();

        for (final String tooltip in const <String>[
          'Heading 1',
          'Heading 2',
          'Heading 3',
          'Body text',
          'Underline',
          'Strikethrough',
          'Inline code',
          'Blockquote',
          'Code block',
          'Divider',
          'Insert table',
          'Outdent list item',
          'Indent list item',
        ]) {
          final Finder button = find.descendant(
            of: find.byTooltip(tooltip),
            matching: find.byType(TextButton),
          );
          expect(button, findsOneWidget, reason: 'Missing "$tooltip" button');
          final Size size = tester.getSize(button);
          expect(size.width, greaterThanOrEqualTo(48.0), reason: tooltip);
          expect(size.height, greaterThanOrEqualTo(48.0), reason: tooltip);
        }
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '4. Contextual link, checklist, and table controls provide >= 48x48dp touch targets',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: SizedBox(
                  width: 600.0,
                  child: buildToolbar(
                    snapshot: const DaywellAppFlowyToolbarSnapshot(
                      inTable: true,
                      tableRowIndex: 0,
                      tableColIndex: 0,
                      tableRowsLen: 2,
                      tableColsLen: 2,
                      isInsideEmptyWikiBrackets: true,
                      activeInternalLinkTarget: 'Target Spec',
                      activeExternalLinkUrl: 'https://daywell.app',
                    ),
                    activeChecklist: const NoteChecklistLineStatus(
                      lineIndex: 0,
                      checked: false,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        for (final String chipTooltip in const <String>[
          'Choose note to link',
          'Open linked note "Target Spec"',
          'Edit external link',
          'Mark item complete',
        ]) {
          final Finder inkWell = find.descendant(
            of: find.byTooltip(chipTooltip),
            matching: find.byType(InkWell),
          );
          expect(inkWell, findsOneWidget, reason: chipTooltip);
          final Size size = tester.getSize(inkWell);
          expect(size.width, greaterThanOrEqualTo(48.0), reason: chipTooltip);
          expect(size.height, greaterThanOrEqualTo(48.0), reason: chipTooltip);
        }

        for (final String tableTooltip in const <String>[
          'Previous cell',
          'Next cell',
          'Add row below',
          'Remove row',
          'Add column right',
          'Remove column',
          'Delete table',
        ]) {
          final Finder btn = find.byTooltip(tableTooltip);
          expect(btn, findsOneWidget, reason: tableTooltip);
          final Size size = tester.getSize(btn);
          expect(size.width, greaterThanOrEqualTo(48.0), reason: tableTooltip);
          expect(size.height, greaterThanOrEqualTo(48.0), reason: tableTooltip);
        }
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '5. H2 uses onToggleHeadingLevel(2) consistently with H1 and H3',
      (WidgetTester tester) async {
        final List<int> headingLevels = <int>[];
        final List<NoteToolbarFormatAction> appliedActions =
            <NoteToolbarFormatAction>[];

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: buildToolbar(
                  onToggleHeadingLevel: headingLevels.add,
                  onApplyFormat: appliedActions.add,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('More formatting'));
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Heading 1'));
        await tester.tap(find.byTooltip('Heading 2'));
        await tester.tap(find.byTooltip('Heading 3'));
        await tester.pump();

        expect(headingLevels, <int>[1, 2, 3]);
        expect(appliedActions, isEmpty);
      },
      variant: androidOnly,
    );

    testWidgets(
      '6. Body reset converts H1-H3 to plain paragraph and leaves non-heading blocks unchanged',
      (WidgetTester tester) async {
        final Document doc = Document.blank()
          ..insert(<int>[
            0
          ], <Node>[
            headingNode(level: 2, text: 'Heading line'),
            bulletedListNode(text: 'Bullet item'),
            paragraphNode(text: 'Normal body'),
          ]);
        final EditorState editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                final DaywellAppFlowyToolbarSnapshot snapshot =
                    DaywellAppFlowyEditorCommands.inspectSelection(editorState);
                return Scaffold(
                  body: Column(
                    children: <Widget>[
                      Expanded(
                        child: DaywellAppFlowyNoteEditor(
                          editorState: editorState,
                          editable: true,
                          viewportHeight: 300,
                        ),
                      ),
                      buildToolbar(
                        snapshot: snapshot,
                        onConvertToBody: () async {
                          await DaywellAppFlowyEditorCommands
                              .convertSelectionToParagraph(editorState);
                          setState(() {});
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Select heading line -> Body is enabled and converts H2 -> paragraph.
        final Future<void> selHeading = editorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[0], offset: 3)),
          reason: SelectionUpdateReason.uiEvent,
        );
        tester.binding.scheduleFrame();
        await tester.pump();
        await selHeading;
        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                return Scaffold(
                  body: Column(
                    children: <Widget>[
                      Expanded(
                        child: DaywellAppFlowyNoteEditor(
                          editorState: editorState,
                          editable: true,
                          viewportHeight: 300,
                        ),
                      ),
                      buildToolbar(
                        snapshot:
                            DaywellAppFlowyEditorCommands.inspectSelection(
                          editorState,
                        ),
                        onConvertToBody: () async {
                          await DaywellAppFlowyEditorCommands
                              .convertSelectionToParagraph(editorState);
                          setState(() {});
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('More formatting'));
        await tester.pumpAndSettle();

        final Finder bodyButton = find.descendant(
          of: find.byTooltip('Body text'),
          matching: find.byType(TextButton),
        );
        expect(tester.widget<TextButton>(bodyButton).onPressed, isNotNull);

        await tester.tap(bodyButton);
        await tester.pumpAndSettle();

        final Node converted = editorState.document.nodeAtPath(<int>[0])!;
        expect(converted.type, ParagraphBlockKeys.type);
        expect(
            converted.attributes.containsKey(HeadingBlockKeys.level), isFalse);
        expect(converted.delta!.toPlainText(), 'Heading line');

        // Bulleted list remains untouched even if convertSelectionToParagraph runs.
        final Future<void> selBullet = editorState.updateSelectionWithReason(
          Selection.collapsed(Position(path: <int>[1], offset: 2)),
          reason: SelectionUpdateReason.uiEvent,
        );
        tester.binding.scheduleFrame();
        await tester.pump();
        await selBullet;
        await DaywellAppFlowyEditorCommands.convertSelectionToParagraph(
          editorState,
        );
        expect(
          editorState.document.nodeAtPath(<int>[1])!.type,
          BulletedListBlockKeys.type,
        );
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '7. Bottom safe area protects both new and existing notes when keyboard is hidden and avoids double-inset when keyboard is visible',
      (WidgetTester tester) async {
        // Direct toolbar check: keyboard hidden -> SafeArea(bottom: true);
        // keyboard visible -> SafeArea(bottom: false).
        Future<bool> pumpWithInsets(double viewInsetBottom) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: MediaQuery(
                data: MediaQueryData(
                  size: const Size(360, 640),
                  padding: const EdgeInsets.only(bottom: 34),
                  viewInsets: EdgeInsets.only(bottom: viewInsetBottom),
                ),
                child: Scaffold(
                  resizeToAvoidBottomInset: false,
                  body: Align(
                    alignment: Alignment.bottomCenter,
                    child: buildToolbar(showBottomSafeArea: true),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final SafeArea safeArea = tester.widget<SafeArea>(
            find.descendant(
              of: find.byType(DaywellNotesFormattingToolbar),
              matching: find.byType(SafeArea),
            ),
          );
          return safeArea.bottom;
        }

        expect(await pumpWithInsets(0), isTrue);
        expect(await pumpWithInsets(280), isFalse);

        // Full NotesView check: existing note passes showBottomSafeArea: true.
        final _Stage2DInMemoryNotesRepository repo =
            _Stage2DInMemoryNotesRepository();
        repo.seed(
          NoteEntity(
            id: 'note-existing',
            title: 'Existing Note',
            content: NoteDocumentCodec.fromMarkdown('Saved body text'),
            category: 'general',
          ),
        );
        final NotesController controller = NotesController(repository: repo);
        addTearDown(controller.dispose);
        await controller.loadNotes();

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: NotesView(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Existing Note').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit text'));
        await tester.pumpAndSettle();

        final DaywellNotesFormattingToolbar existingToolbar =
            tester.widget<DaywellNotesFormattingToolbar>(
          find.byType(DaywellNotesFormattingToolbar),
        );
        expect(existingToolbar.showBottomSafeArea, isTrue);
        expect(existingToolbar.onConvertToBody, isNotNull);
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '8. Selection preservation and Stage 2B floating clipboard toolbar continue working with pinned Format drawer',
      (WidgetTester tester) async {
        const Key floatingToolbarKey = Key('daywell_mobile_clipboard_toolbar');
        final EditorState editorState = EditorState(
          document: Document.blank()
            ..insert(
              <int>[0],
              <Node>[paragraphNode(text: 'Polish mobile toolbar')],
            ),
        );
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: SizedBox(
                width: 360.0,
                child: Column(
                  children: <Widget>[
                    Expanded(
                      child: DaywellAppFlowyNoteEditor(
                        editorState: editorState,
                        editable: true,
                        viewportHeight: 320,
                      ),
                    ),
                    buildToolbar(
                      onApplyFormat: (NoteToolbarFormatAction action) {
                        DaywellAppFlowyEditorCommands.applyAction(
                          editorState,
                          action,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final Selection range = Selection.single(
          path: <int>[0],
          startOffset: 7,
          endOffset: 13,
        );
        final Future<void> selUpdate = editorState.updateSelectionWithReason(
          range,
          reason: SelectionUpdateReason.uiEvent,
        );
        tester.binding.scheduleFrame();
        await tester.pump();
        await selUpdate;
        await tester.pump();

        expect(find.byKey(floatingToolbarKey), findsOneWidget);

        // Open pinned Format toggle and apply Strikethrough -> selection preserved.
        await tester.tap(find.byTooltip('More formatting'));
        await tester.pumpAndSettle();
        expect(editorState.selection, range);

        await tester.tap(find.byTooltip('Strikethrough'));
        await tester.pumpAndSettle();
        expect(editorState.selection, range);
        expect(find.byKey(floatingToolbarKey), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );
  });
}
