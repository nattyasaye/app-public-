import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_notes_formatting_toolbar.dart';

void main() {
  const Key floatingToolbarKey = Key('daywell_mobile_clipboard_toolbar');
  final TargetPlatformVariant androidOnly =
      TargetPlatformVariant.only(TargetPlatform.android);

  String? platformClipboardText;
  bool throwOnClipboardRead = false;

  void installClipboardMock({String? initialText, bool failOnRead = false}) {
    platformClipboardText = initialText;
    throwOnClipboardRead = failOnRead;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      SystemChannels.platform,
      (MethodCall call) async {
        if (call.method == 'Clipboard.setData') {
          final Map<dynamic, dynamic>? args =
              call.arguments as Map<dynamic, dynamic>?;
          platformClipboardText = args?['text'] as String?;
          return null;
        }
        if (call.method == 'Clipboard.getData') {
          if (throwOnClipboardRead) {
            throw PlatformException(
              code: 'clipboard_denied',
              message: 'Clipboard unavailable',
            );
          }
          if (platformClipboardText == null) return null;
          return <String, dynamic>{'text': platformClipboardText};
        }
        if (call.method == 'Clipboard.hasStrings') {
          return <String, dynamic>{
            'value': platformClipboardText != null &&
                platformClipboardText!.isNotEmpty,
          };
        }
        return null;
      },
    );
  }

  tearDown(() {
    AppFlowyClipboard.mockSetData(null);
    AppFlowyClipboard.lastText = null;
    platformClipboardText = null;
    throwOnClipboardRead = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  EditorState createEditorState(List<String> paragraphs) {
    final Document doc = Document.blank()
      ..insert(
        <int>[0],
        paragraphs.map((String text) => paragraphNode(text: text)).toList(),
      );
    return EditorState(document: doc);
  }

  Future<void> pumpEditor(
    WidgetTester tester, {
    required EditorState editorState,
    bool editable = true,
    Widget? bottomBar,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: DaywellTheme.light,
        home: Scaffold(
          body: Column(
            children: <Widget>[
              Expanded(
                child: DaywellAppFlowyNoteEditor(
                  editorState: editorState,
                  editable: editable,
                  viewportHeight: 420,
                ),
              ),
              if (bottomBar != null) bottomBar,
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> setSelection(
    WidgetTester tester,
    EditorState editorState,
    Selection? selection, {
    SelectionUpdateReason reason = SelectionUpdateReason.uiEvent,
  }) async {
    final Future<void> pending = editorState.updateSelectionWithReason(
      selection,
      reason: reason,
    );
    tester.binding.scheduleFrame();
    await tester.pump();
    await pending;
    await tester.pump();
  }

  String readParagraphText(EditorState editorState, int index) {
    return editorState.document
            .nodeAtPath(<int>[index])
            ?.delta
            ?.toPlainText() ??
        '';
  }

  group('Stage 2B — Mobile floating selection clipboard toolbar', () {
    testWidgets(
      '1. Shows floating clipboard toolbar with 48dp targets on expanded selection in Android Edit mode',
      (WidgetTester tester) async {
        installClipboardMock();
        final EditorState editorState =
            createEditorState(<String>['Hello Daywell notes']);
        addTearDown(editorState.dispose);

        await pumpEditor(tester, editorState: editorState, editable: true);
        expect(find.byType(MobileFloatingToolbar), findsOneWidget);
        expect(find.byKey(floatingToolbarKey), findsNothing);

        await setSelection(
          tester,
          editorState,
          Selection.single(path: <int>[0], startOffset: 6, endOffset: 13),
        );

        expect(find.byKey(floatingToolbarKey), findsOneWidget);
        for (final String label in const <String>[
          'Copy',
          'Cut',
          'Paste',
          'Select all',
        ]) {
          final Finder buttonText = find.descendant(
            of: find.byKey(floatingToolbarKey),
            matching: find.text(label),
          );
          expect(buttonText, findsOneWidget);
          final Finder inkWell = find.ancestor(
            of: buttonText,
            matching: find.byType(InkWell),
          );
          expect(tester.widget<InkWell>(inkWell).onTap, isNotNull);
          expect(tester.getSize(inkWell).height, greaterThanOrEqualTo(48.0));
          expect(tester.getSize(inkWell).width, greaterThanOrEqualTo(48.0));
        }
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '2. Hides toolbar when selection is collapsed or cleared, and disables Copy/Cut on collapsed caret menu',
      (WidgetTester tester) async {
        installClipboardMock();
        final EditorState editorState =
            createEditorState(<String>['Alpha beta gamma']);
        addTearDown(editorState.dispose);

        await pumpEditor(tester, editorState: editorState, editable: true);

        // Expand -> visible.
        await setSelection(
          tester,
          editorState,
          Selection.single(path: <int>[0], startOffset: 0, endOffset: 5),
        );
        expect(find.byKey(floatingToolbarKey), findsOneWidget);

        // Collapse -> hidden.
        final Selection collapsed = Selection.collapsed(
          Position(path: <int>[0], offset: 5),
        );
        await setSelection(tester, editorState, collapsed);
        expect(find.byKey(floatingToolbarKey), findsNothing);

        // Re-tap same collapsed position -> menu opens for Paste / Select all,
        // with Copy and Cut explicitly disabled.
        await setSelection(tester, editorState, collapsed);
        expect(find.byKey(floatingToolbarKey), findsOneWidget);
        final Finder copyInkWell = find.ancestor(
          of: find.descendant(
            of: find.byKey(floatingToolbarKey),
            matching: find.text('Copy'),
          ),
          matching: find.byType(InkWell),
        );
        final Finder cutInkWell = find.ancestor(
          of: find.descendant(
            of: find.byKey(floatingToolbarKey),
            matching: find.text('Cut'),
          ),
          matching: find.byType(InkWell),
        );
        final Finder pasteInkWell = find.ancestor(
          of: find.descendant(
            of: find.byKey(floatingToolbarKey),
            matching: find.text('Paste'),
          ),
          matching: find.byType(InkWell),
        );
        expect(tester.widget<InkWell>(copyInkWell).onTap, isNull);
        expect(tester.widget<InkWell>(cutInkWell).onTap, isNull);
        expect(tester.widget<InkWell>(pasteInkWell).onTap, isNotNull);

        // Clear selection -> hidden.
        await setSelection(tester, editorState, null);
        expect(find.byKey(floatingToolbarKey), findsNothing);
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '3. Does not mount floating editing toolbar in Read mode and removes it when exiting Edit mode',
      (WidgetTester tester) async {
        installClipboardMock();
        final EditorState editorState =
            createEditorState(<String>['Read only content']);
        addTearDown(editorState.dispose);

        await pumpEditor(tester, editorState: editorState, editable: false);
        expect(find.byType(MobileFloatingToolbar), findsNothing);
        expect(find.byType(SelectionArea), findsOneWidget);
        expect(find.byKey(floatingToolbarKey), findsNothing);

        // Switch to Edit mode and expand selection -> toolbar appears.
        await pumpEditor(tester, editorState: editorState, editable: true);
        await setSelection(
          tester,
          editorState,
          Selection.single(path: <int>[0], startOffset: 0, endOffset: 4),
        );
        expect(find.byKey(floatingToolbarKey), findsOneWidget);

        // Switch back to Read mode -> toolbar is unmounted and removed cleanly.
        await pumpEditor(tester, editorState: editorState, editable: false);
        expect(find.byType(MobileFloatingToolbar), findsNothing);
        expect(find.byKey(floatingToolbarKey), findsNothing);
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '4. Copy copies selected text to clipboard without mutating document and preserves selection',
      (WidgetTester tester) async {
        installClipboardMock();
        final EditorState editorState =
            createEditorState(<String>['Hello Daywell notes']);
        addTearDown(editorState.dispose);

        await pumpEditor(tester, editorState: editorState, editable: true);
        final Selection targetSelection =
            Selection.single(path: <int>[0], startOffset: 6, endOffset: 13);
        await setSelection(tester, editorState, targetSelection);

        await tester.tap(
          find.descendant(
            of: find.byKey(floatingToolbarKey),
            matching: find.text('Copy'),
          ),
        );
        await tester.pumpAndSettle();

        expect(AppFlowyClipboard.lastText, 'Daywell');
        expect(platformClipboardText, 'Daywell');
        expect(readParagraphText(editorState, 0), 'Hello Daywell notes');
        expect(editorState.selection, targetSelection);
        expect(find.byKey(floatingToolbarKey), findsNothing);
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '5. Cut copies selected text and removes it from the document',
      (WidgetTester tester) async {
        installClipboardMock();
        final EditorState editorState =
            createEditorState(<String>['Hello Daywell notes']);
        addTearDown(editorState.dispose);

        await pumpEditor(tester, editorState: editorState, editable: true);
        await setSelection(
          tester,
          editorState,
          Selection.single(path: <int>[0], startOffset: 6, endOffset: 14),
        );

        await tester.tap(
          find.descendant(
            of: find.byKey(floatingToolbarKey),
            matching: find.text('Cut'),
          ),
        );
        await tester.pumpAndSettle();

        expect(AppFlowyClipboard.lastText, 'Daywell ');
        expect(platformClipboardText, 'Daywell ');
        expect(readParagraphText(editorState, 0), 'Hello notes');
        expect(editorState.selection?.isCollapsed, isTrue);
        expect(find.byKey(floatingToolbarKey), findsNothing);
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '6. Paste inserts valid clipboard content replacing the selected range',
      (WidgetTester tester) async {
        installClipboardMock(initialText: 'Offline');
        final EditorState editorState =
            createEditorState(<String>['Hello Daywell notes']);
        addTearDown(editorState.dispose);

        await pumpEditor(tester, editorState: editorState, editable: true);
        await setSelection(
          tester,
          editorState,
          Selection.single(path: <int>[0], startOffset: 6, endOffset: 13),
        );

        await tester.tap(
          find.descendant(
            of: find.byKey(floatingToolbarKey),
            matching: find.text('Paste'),
          ),
        );
        await tester.pumpAndSettle();

        expect(readParagraphText(editorState, 0), 'Hello Offline notes');
        expect(find.byKey(floatingToolbarKey), findsNothing);
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '7. Paste handles empty, null, and failing clipboard safely without exceptions or mutation',
      (WidgetTester tester) async {
        final EditorState editorState =
            createEditorState(<String>['Keep this text']);
        addTearDown(editorState.dispose);

        await pumpEditor(tester, editorState: editorState, editable: true);
        final Selection selection =
            Selection.single(path: <int>[0], startOffset: 5, endOffset: 9);

        // Null clipboard data.
        installClipboardMock(initialText: null);
        await setSelection(tester, editorState, selection);
        await tester.tap(
          find.descendant(
            of: find.byKey(floatingToolbarKey),
            matching: find.text('Paste'),
          ),
        );
        await tester.pumpAndSettle();
        expect(readParagraphText(editorState, 0), 'Keep this text');

        // Empty string clipboard data.
        installClipboardMock(initialText: '');
        await setSelection(tester, editorState, null);
        await setSelection(tester, editorState, selection);
        await tester.tap(
          find.descendant(
            of: find.byKey(floatingToolbarKey),
            matching: find.text('Paste'),
          ),
        );
        await tester.pumpAndSettle();
        expect(readParagraphText(editorState, 0), 'Keep this text');

        // PlatformException from clipboard channel.
        installClipboardMock(failOnRead: true);
        await setSelection(tester, editorState, null);
        await setSelection(tester, editorState, selection);
        await tester.tap(
          find.descendant(
            of: find.byKey(floatingToolbarKey),
            matching: find.text('Paste'),
          ),
        );
        await tester.pumpAndSettle();
        expect(readParagraphText(editorState, 0), 'Keep this text');
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '8. Select all selects the full editable note content across paragraphs',
      (WidgetTester tester) async {
        installClipboardMock();
        final EditorState editorState = createEditorState(<String>[
          'First line',
          'Second line',
        ]);
        addTearDown(editorState.dispose);

        await pumpEditor(tester, editorState: editorState, editable: true);
        await setSelection(
          tester,
          editorState,
          Selection.single(path: <int>[0], startOffset: 0, endOffset: 5),
        );

        await tester.tap(
          find.descendant(
            of: find.byKey(floatingToolbarKey),
            matching: find.text('Select all'),
          ),
        );
        await tester.pumpAndSettle();

        final Selection? updated = editorState.selection?.normalized;
        expect(updated, isNotNull);
        expect(updated!.start, Position(path: <int>[0], offset: 0));
        expect(updated.end, Position(path: <int>[1], offset: 11));
        expect(
          editorState.getTextInSelection(updated).join('\n'),
          'First line\nSecond line',
        );
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '9. Switching editor states between notes disposes old toolbar state without stale overlays or listener leaks',
      (WidgetTester tester) async {
        installClipboardMock();
        final EditorState noteA =
            createEditorState(<String>['First note content']);
        final EditorState noteB =
            createEditorState(<String>['Second note body']);
        bool noteADisposed = false;
        addTearDown(() {
          if (!noteADisposed) noteA.dispose();
          noteB.dispose();
        });

        await pumpEditor(tester, editorState: noteA, editable: true);
        final State toolbarStateA = tester.state(
          find.byType(MobileFloatingToolbar),
        );

        await setSelection(
          tester,
          noteA,
          Selection.single(path: <int>[0], startOffset: 0, endOffset: 5),
        );
        expect(find.byKey(floatingToolbarKey), findsOneWidget);

        // Swap to note B while editor remains mounted.
        await pumpEditor(tester, editorState: noteB, editable: true);
        final State toolbarStateB = tester.state(
          find.byType(MobileFloatingToolbar),
        );

        expect(toolbarStateB, isNot(same(toolbarStateA)));
        expect(toolbarStateA.mounted, isFalse);
        expect(find.byKey(floatingToolbarKey), findsNothing);

        // Mutating the old editorState must NOT trigger a stale toolbar overlay.
        await setSelection(
          tester,
          noteA,
          Selection.single(path: <int>[0], startOffset: 6, endOffset: 10),
        );
        expect(find.byKey(floatingToolbarKey), findsNothing);

        // Disposing noteA throws no disposed-notifier exceptions.
        noteA.dispose();
        noteADisposed = true;
        await tester.pumpAndSettle();

        // Active note B toolbar functions normally and copies note B text.
        await setSelection(
          tester,
          noteB,
          Selection.single(path: <int>[0], startOffset: 0, endOffset: 6),
        );
        expect(find.byKey(floatingToolbarKey), findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byKey(floatingToolbarKey),
            matching: find.text('Copy'),
          ),
        );
        await tester.pumpAndSettle();
        expect(platformClipboardText, 'Second');
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );

    testWidgets(
      '10. Existing docked DaywellNotesFormattingToolbar still formats and preserves selection alongside floating toolbar',
      (WidgetTester tester) async {
        installClipboardMock();
        final EditorState editorState =
            createEditorState(<String>['Format bold word']);
        addTearDown(editorState.dispose);

        void noop() {}

        final Widget dockedToolbar = DaywellNotesFormattingToolbar(
          snapshot: const DaywellAppFlowyToolbarSnapshot(),
          activeChecklist: null,
          showBottomSafeArea: false,
          onUndo: noop,
          onRedo: noop,
          onApplyFormat: (NoteToolbarFormatAction action) {
            DaywellAppFlowyEditorCommands.applyAction(editorState, action);
          },
          onToggleHeadingLevel: (_) {},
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

        await pumpEditor(
          tester,
          editorState: editorState,
          editable: true,
          bottomBar: dockedToolbar,
        );

        final Selection boldRange =
            Selection.single(path: <int>[0], startOffset: 7, endOffset: 11);
        await setSelection(tester, editorState, boldRange);
        expect(find.byKey(floatingToolbarKey), findsOneWidget);

        await tester.tap(find.byTooltip('Bold'));
        await tester.pumpAndSettle();

        expect(editorState.selection, boldRange);
        final Delta delta = editorState.document.nodeAtPath(<int>[0])!.delta!;
        final bool hasBoldSpan = delta.whereType<TextInsert>().any(
              (TextInsert op) =>
                  op.text == 'bold' &&
                  op.attributes?[BuiltInAttributeKey.bold] == true,
            );
        expect(hasBoldSpan, isTrue);
        expect(tester.takeException(), isNull);
      },
      variant: androidOnly,
    );
  });
}
