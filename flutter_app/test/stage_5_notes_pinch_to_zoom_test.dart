import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_theme.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_notes_formatting_toolbar.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_editor_surface.dart';

import 'support/notes_block_layout_test_harness.dart';

class _TrackingNotesRepository extends N73InMemoryNotesRepository {
  int updateCalls = 0;
  int createCalls = 0;

  @override
  Future<NoteEntity> createNote(NoteEntity note) async {
    createCalls++;
    return super.createNote(note);
  }

  @override
  Future<NoteEntity> updateNote(NoteEntity note) async {
    updateCalls++;
    return super.updateNote(note);
  }
}

NoteEntity _makeRichNote({required String id}) {
  final children = <Node>[
    headingNode(level: 1, delta: Delta()..insert('Pinch Heading')),
    paragraphNode(text: 'Primary body line for pinch testing.'),
    bulletedListNode(delta: Delta()..insert('Bullet aligned item')),
    numberedListNode(delta: Delta()..insert('Numbered aligned item')),
    todoListNode(
        checked: false, delta: Delta()..insert('Checklist aligned item')),
    for (var i = 0; i < 20; i++)
      paragraphNode(text: 'Scrollable filler paragraph line $i'),
  ];
  final doc = Document.blank()..insert(<int>[0], children);
  return NoteEntity(
    id: id,
    title: 'Pinch Test Note',
    content: DaywellAppFlowyDocumentAdapter.encodeDocumentJson(doc),
    category: 'general',
  );
}

Node _makeSampleTable() {
  final grid = List<List<Node>>.generate(
    3,
    (int c) => List<Node>.generate(
      2,
      (int r) => paragraphNode(text: 'T$r-$c cell'),
    ),
  );
  final node = TableNode.fromList<Node>(grid).node;
  final attrs = Map<String, dynamic>.from(node.attributes)
    ..[NoteDocumentCodec.tableColWidthsKey] = const <double>[
      120.0,
      120.0,
      120.0
    ];
  return Node(type: node.type, attributes: attrs, children: node.children);
}

Widget _wrapEditorScreen({
  required NotesController controller,
  required NoteEntity note,
}) {
  return MaterialApp(
    theme: DaywellTheme.light,
    localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
      DaywellAppFlowyEditorLocalizationsDelegate(),
    ],
    supportedLocales: const <Locale>[
      Locale('en', 'US'),
      Locale('am', 'ET'),
    ],
    home: NoteEditorScreen(
      controller: controller,
      existingNote: note,
    ),
  );
}

Future<void> _performPinch(
  WidgetTester tester, {
  required Offset center,
  required double startHalfSpan,
  required double endHalfSpan,
  int steps = 5,
  bool liftSequentially = false,
  int pointerA = 10,
  int pointerB = 11,
}) async {
  final g1 = await tester.startGesture(
    center - Offset(startHalfSpan, 0),
    pointer: pointerA,
    kind: PointerDeviceKind.touch,
  );
  final g2 = await tester.startGesture(
    center + Offset(startHalfSpan, 0),
    pointer: pointerB,
    kind: PointerDeviceKind.touch,
  );
  await tester.pump();

  for (var i = 1; i <= steps; i++) {
    final t = i / steps;
    final halfSpan = startHalfSpan + (endHalfSpan - startHalfSpan) * t;
    await g1.moveTo(center - Offset(halfSpan, 0));
    await g2.moveTo(center + Offset(halfSpan, 0));
    await tester.pump();
  }

  await g1.up();
  await tester.pump();
  if (liftSequentially) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  await g2.up();
  await tester.pumpAndSettle();
}

void main() {
  group('Stage 5 — Notes Pinch-to-Zoom', () {
    test(
      '1. Controller pinch lifecycle updates responsively in 10% steps, preserves base zoom, respects bounds, ignores invalid scales, and writes storage once on end',
      () async {
        final repo = _TrackingNotesRepository()..seed(_makeRichNote(id: 'n1'));
        final savedValues = <int>[];
        String? storedValue;

        final controller = NotesController(
          repository: repo,
          loadZoomPercent: () async =>
              NotesController.tryParseStoredZoomPercent(storedValue),
          saveZoomPercent: (int value) async {
            savedValues.add(value);
            storedValue = value.toString();
          },
        );
        addTearDown(controller.dispose);
        await controller.loadNotes();

        // Pinch outward from 100% through several steps.
        controller.beginPinchZoom();
        controller.updatePinchZoom(1.10);
        controller.updatePinchZoom(1.20);
        controller.updatePinchZoom(1.30);
        expect(controller.zoomPercent, equals(130));
        expect(savedValues, isEmpty);

        // Invalid scale inputs are ignored.
        controller.updatePinchZoom(double.nan);
        controller.updatePinchZoom(double.infinity);
        controller.updatePinchZoom(0);
        controller.updatePinchZoom(-1.5);
        expect(controller.zoomPercent, equals(130));

        // End gesture — exactly ONE write persists 130%.
        controller.endPinchZoom();
        await Future<void>.delayed(Duration.zero);
        expect(savedValues, equals(<int>[130]));
        expect(storedValue, equals('130'));

        // Starting another pinch preserves 130% (never resets to 100%).
        controller.beginPinchZoom();
        controller.updatePinchZoom(1.0);
        expect(controller.zoomPercent, equals(130));
        controller.updatePinchZoom(2.5);
        expect(controller.zoomPercent, equals(200));
        controller.endPinchZoom();
        await Future<void>.delayed(Duration.zero);
        expect(savedValues, equals(<int>[130, 200]));

        // Pinching inward hits lower bound (80%).
        controller.beginPinchZoom();
        controller.updatePinchZoom(0.2);
        expect(controller.zoomPercent, equals(80));
        controller.endPinchZoom();
        await Future<void>.delayed(Duration.zero);
        expect(savedValues, equals(<int>[130, 200, 80]));

        // Starting and ending at same level performs zero writes.
        controller.beginPinchZoom();
        controller.updatePinchZoom(1.2);
        controller.updatePinchZoom(1.0);
        controller.endPinchZoom();
        await Future<void>.delayed(Duration.zero);
        expect(savedValues, equals(<int>[130, 200, 80]));

        expect(repo.createCalls, equals(0));
        expect(repo.updateCalls, equals(0));
      },
    );

    testWidgets(
      '2. Two-finger pinch outward/inward synchronizes controls, respects 80%-200% bounds, persists once on release, supports reset, and scales only note content',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = _TrackingNotesRepository();
        final note = _makeRichNote(id: 'pinch_note');
        repo.seed(note);
        final savedValues = <int>[];
        String? storedValue;

        final ctrl1 = NotesController(
          repository: repo,
          loadZoomPercent: () async =>
              NotesController.tryParseStoredZoomPercent(storedValue),
          saveZoomPercent: (int value) async {
            savedValues.add(value);
            storedValue = value.toString();
          },
        );
        addTearDown(ctrl1.dispose);
        await ctrl1.loadNotes();

        await tester
            .pumpWidget(_wrapEditorScreen(controller: ctrl1, note: note));
        await tester.pumpAndSettle();

        final editorFinder = find.byType(DaywellAppFlowyNoteEditor);
        final editorCenter = tester.getCenter(editorFinder);

        // Minor movement inside deadzone does not change zoom or write storage.
        await _performPinch(
          tester,
          center: editorCenter,
          startHalfSpan: 60.0,
          endHalfSpan: 62.0,
          steps: 3,
        );
        expect(ctrl1.zoomPercent, equals(100));
        expect(find.text('100%'), findsOneWidget);
        expect(savedValues, isEmpty);

        // Pinch outward 1.5x (halfSpan 60 -> 90) => 150%, persisted ONCE on release.
        final g1 = await tester.startGesture(
          editorCenter - const Offset(60.0, 0),
          pointer: 20,
          kind: PointerDeviceKind.touch,
        );
        final g2 = await tester.startGesture(
          editorCenter + const Offset(60.0, 0),
          pointer: 21,
          kind: PointerDeviceKind.touch,
        );
        await tester.pump();
        for (final halfSpan in <double>[66.0, 72.0, 78.0, 84.0, 90.0]) {
          await g1.moveTo(editorCenter - Offset(halfSpan, 0));
          await g2.moveTo(editorCenter + Offset(halfSpan, 0));
          await tester.pump();
        }
        expect(ctrl1.zoomPercent, equals(150));
        expect(find.text('150%'), findsOneWidget);
        expect(savedValues, isEmpty); // Zero writes during active gesture!

        // Release both pointers — exactly ONE write persists 150%.
        await g1.up();
        await g2.up();
        await tester.pumpAndSettle();
        expect(savedValues, equals(<int>[150]));
        expect(storedValue, equals('150'));

        // Content scales at 1.5x; chrome remains at ambient 1.0x.
        expect(
          MediaQuery.textScalerOf(tester.element(editorFinder)).scale(14.0),
          closeTo(21.0, 0.01),
        );
        expect(
          MediaQuery.textScalerOf(tester.element(find.byType(AppBar)))
              .scale(14.0),
          closeTo(14.0, 0.01),
        );
        expect(
          MediaQuery.textScalerOf(
            tester.element(find.byType(DaywellNotesFormattingToolbar)),
          ).scale(14.0),
          closeTo(14.0, 0.01),
        );
        expect(
          MediaQuery.textScalerOf(
            tester.element(
              find.byKey(NotesEditorSurfaceKeys.noteEditorZoomControlsKey),
            ),
          ).scale(14.0),
          closeTo(14.0, 0.01),
        );

        // Second pinch starts at 150% and clamps to 200%.
        await _performPinch(
          tester,
          center: editorCenter,
          startHalfSpan: 50.0,
          endHalfSpan: 110.0,
          steps: 4,
          pointerA: 22,
          pointerB: 23,
        );
        expect(ctrl1.zoomPercent, equals(200));
        expect(find.text('200%'), findsOneWidget);
        expect(savedValues, equals(<int>[150, 200]));

        // Pinch inward strongly clamps to 80%.
        await _performPinch(
          tester,
          center: editorCenter,
          startHalfSpan: 100.0,
          endHalfSpan: 25.0,
          steps: 4,
          pointerA: 24,
          pointerB: 25,
        );
        expect(ctrl1.zoomPercent, equals(80));
        expect(find.text('80%'), findsOneWidget);
        expect(savedValues, equals(<int>[150, 200, 80]));

        // Reset button works cleanly after pinching.
        await tester.tap(
          find.byKey(NotesEditorSurfaceKeys.noteEditorZoomResetButtonKey),
        );
        await tester.pumpAndSettle();
        expect(ctrl1.zoomPercent, equals(100));
        expect(find.text('100%'), findsOneWidget);
        expect(savedValues, equals(<int>[150, 200, 80, 100]));

        // Pinch to 140% and reopen with fresh controller to confirm persistence.
        await _performPinch(
          tester,
          center: editorCenter,
          startHalfSpan: 50.0,
          endHalfSpan: 70.0,
          steps: 4,
          pointerA: 26,
          pointerB: 27,
        );
        expect(storedValue, equals('140'));

        final ctrl2 = NotesController(
          repository: repo,
          loadZoomPercent: () async =>
              NotesController.tryParseStoredZoomPercent(storedValue),
          saveZoomPercent: (int value) async {
            savedValues.add(value);
            storedValue = value.toString();
          },
        );
        addTearDown(ctrl2.dispose);
        await ctrl2.loadNotes();
        await tester
            .pumpWidget(_wrapEditorScreen(controller: ctrl2, note: note));
        await tester.pumpAndSettle();
        expect(find.text('140%'), findsOneWidget);

        expect(repo.createCalls, equals(0));
        expect(repo.updateCalls, equals(0));
      },
    );

    testWidgets(
      '3. Two-finger pinch does not activate editor, reopen dismissed keyboard, or alter selection; sequential lift does not trigger tap; single-finger tap works after',
      (WidgetTester tester) async {
        final doc = Document.blank()
          ..insert(<int>[
            0
          ], <Node>[
            paragraphNode(text: 'Protected paragraph text'),
            paragraphNode(text: 'Second line for selection check'),
          ]);
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        var surfaceTapCount = 0;
        var pinchUpdates = 0;
        var pinchEnds = 0;
        var focusDismissToken = 0;
        late StateSetter rebuildHost;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (BuildContext context, StateSetter setState) {
              rebuildHost = setState;
              return MaterialApp(
                theme: DaywellTheme.light,
                home: Scaffold(
                  body: DaywellAppFlowyNoteEditor(
                    editorState: editorState,
                    editable: true,
                    focusDismissToken: focusDismissToken,
                    viewportHeight: 600,
                    onEditableSurfaceTapped: () => surfaceTapCount++,
                    onPinchUpdate: (_) => pinchUpdates++,
                    onPinchEnd: () => pinchEnds++,
                  ),
                ),
              );
            },
          ),
        );
        await tester.pumpAndSettle();

        // Dismiss editor focus & keyboard first (real _focusDismissed = true path).
        rebuildHost(() => focusDismissToken = 1);
        await tester.pumpAndSettle();

        final initialSelection = editorState.selection;
        final center = tester.getCenter(find.byType(DaywellAppFlowyNoteEditor));

        await _performPinch(
          tester,
          center: center,
          startHalfSpan: 60.0,
          endHalfSpan: 90.0,
          liftSequentially: true,
          pointerA: 30,
          pointerB: 31,
        );

        expect(pinchUpdates, greaterThan(0));
        expect(pinchEnds, equals(1));
        expect(surfaceTapCount, equals(0));
        expect(editorState.selection, equals(initialSelection));
        final primaryFocusCtx = FocusManager.instance.primaryFocus?.context;
        final focusInsideEditor = primaryFocusCtx != null &&
            find
                .ancestor(
                  of: find.byElementPredicate(
                    (Element element) => identical(element, primaryFocusCtx),
                  ),
                  matching: find.byType(DaywellAppFlowyNoteEditor),
                )
                .evaluate()
                .isNotEmpty;
        expect(focusInsideEditor, isFalse);

        // Subsequent single-finger tap still activates the editor normally.
        await tester.tapAt(center);
        await tester.pumpAndSettle();
        expect(surfaceTapCount, equals(1));
      },
    );

    testWidgets(
      '4. Read mode supports pinch-to-zoom without firing onTapBodyToEdit',
      (WidgetTester tester) async {
        final doc = Document.blank()
          ..insert(<int>[
            0
          ], <Node>[
            paragraphNode(text: 'Read mode note paragraph'),
          ]);
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        var readToEditTaps = 0;
        double? lastScale;
        var pinchEnds = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: DaywellAppFlowyNoteEditor(
                editorState: editorState,
                editable: false,
                viewportHeight: 600,
                onTapBodyToEdit: () => readToEditTaps++,
                onPinchUpdate: (double scale) => lastScale = scale,
                onPinchEnd: () => pinchEnds++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final center = tester.getCenter(find.byType(DaywellAppFlowyNoteEditor));
        await _performPinch(
          tester,
          center: center,
          startHalfSpan: 60.0,
          endHalfSpan: 90.0,
          liftSequentially: true,
          pointerA: 40,
          pointerB: 41,
        );

        expect(lastScale, closeTo(1.5, 0.05));
        expect(pinchEnds, equals(1));
        expect(readToEditTaps, equals(0));
      },
    );

    testWidgets(
      '5. Single-finger vertical scrolling, table horizontal scrolling/resizing, and Stage 2 list alignment remain functional with pinch enabled',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = _TrackingNotesRepository();
        final note = _makeRichNote(id: 'scroll_note');
        repo.seed(note);
        final controller = NotesController(repository: repo);
        addTearDown(controller.dispose);
        await controller.loadNotes();

        await tester
            .pumpWidget(_wrapEditorScreen(controller: controller, note: note));
        await tester.pumpAndSettle();

        // Single-finger vertical drag on the visible editor surface (where
        // pinch is attached) scrolls cleanly. Edit mode embeds AppFlowyEditor
        // with its own vertical Scrollable inside the outer
        // SingleChildScrollView, so dragging the editor scrolls the inner
        // Scrollable (or the outer one if the inner has no scroll extent).
        final scrollViewFinder = find.byType(SingleChildScrollView).first;
        final editorFinder = find.byType(DaywellAppFlowyNoteEditor);
        final allScrollables = tester.stateList<ScrollableState>(
          find.descendant(
            of: scrollViewFinder,
            matching: find.byType(Scrollable),
          ),
        );
        final verticalScrollables = <ScrollableState>[
          for (final state in allScrollables)
            if (state.widget.axisDirection == AxisDirection.down ||
                state.widget.axisDirection == AxisDirection.up)
              state,
        ];
        expect(verticalScrollables, isNotEmpty);
        for (final state in verticalScrollables) {
          expect(state.position.pixels, equals(0.0));
        }
        final scrollRect = tester.getRect(scrollViewFinder);
        final editorRect = tester.getRect(editorFinder);
        final visibleEditorRect = scrollRect.intersect(editorRect);
        expect(visibleEditorRect.height, greaterThan(40.0));
        await tester.dragFrom(
          visibleEditorRect.center,
          const Offset(0.0, -180.0),
        );
        await tester.pumpAndSettle();
        final anyScrolled = verticalScrollables.any(
          (ScrollableState state) => state.position.pixels > 0.0,
        );
        expect(anyScrolled, isTrue);

        // Verify Stage 3 table resizing & horizontal scroll still work at 150% zoom.
        final tableDoc = Document.blank()
          ..insert(<int>[0], <Node>[_makeSampleTable()]);
        final tableEditorState = EditorState(document: tableDoc);
        addTearDown(tableEditorState.dispose);
        await tester.pumpWidget(
          buildNotesBlockLayoutEditorHarness(
            editorState: tableEditorState,
            editable: true,
            textScaler: const DaywellNotesZoomTextScaler(
              base: TextScaler.linear(1.0),
              zoomPercent: 150,
            ),
            viewportHeight: 560,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.ancestor(
            of: find.byType(Table),
            matching: find.byType(SingleChildScrollView),
          ),
          findsAtLeastNWidgets(1),
        );
        final handleFinder = find.byKey(
          const ValueKey<String>('daywell_table_resize_handle_0_0'),
        );
        await tester.drag(handleFinder, const Offset(24.0, 0.0));
        await tester.pumpAndSettle();
        final widths = NoteDocumentCodec.normalizeTableColumnWidths(
          tableEditorState.document.root.children.first
              .attributes[NoteDocumentCodec.tableColWidthsKey],
          colsLen: 3,
        );
        expect(widths[0], closeTo(144.0, 1.0));
        expect(widths[1], closeTo(96.0, 1.0));

        // Verify Stage 2 list alignment remains consistent at 80%, 150%, and 200%.
        for (final int zoomPercent in <int>[80, 150, 200]) {
          final listDoc = Document.blank()
            ..insert(<int>[
              0
            ], <Node>[
              bulletedListNode(delta: Delta()..insert('Bullet row')),
              numberedListNode(delta: Delta()..insert('Numbered row')),
              todoListNode(checked: false, delta: Delta()..insert('Todo row')),
            ]);
          final listState = EditorState(document: listDoc);
          addTearDown(listState.dispose);
          await tester.pumpWidget(
            buildNotesBlockLayoutEditorHarness(
              editorState: listState,
              editable: true,
              textScaler: DaywellNotesZoomTextScaler(
                base: const TextScaler.linear(1.0),
                zoomPercent: zoomPercent,
              ),
              viewportHeight: 640,
            ),
          );
          await tester.pumpAndSettle();
          final bulletRowLeft =
              tester.getRect(listRowFinderContaining('Bullet row').first).left;
          final numberedRowLeft = tester
              .getRect(listRowFinderContaining('Numbered row').first)
              .left;
          final todoRowLeft =
              tester.getRect(listRowFinderContaining('Todo row').first).left;
          final bulletLeft =
              tester.getRect(richTextFinderContaining('Bullet row')).left;
          final numberedLeft =
              tester.getRect(richTextFinderContaining('Numbered row')).left;
          final todoLeft =
              tester.getRect(richTextFinderContaining('Todo row')).left;
          final markerFinder = find.text('1.');
          final markerWidget = tester.widget<Text>(markerFinder);
          final markerRect = tester.getRect(markerFinder);
          final markerContext = tester.element(markerFinder);
          final baseStyle = listState.editorStyle.textStyleConfiguration.text;
          final expectedListLeading = DaywellNoteBlockMetrics.listLeadingWidth(
            markerContext,
            baseStyle,
          );
          final expectedNumberedLeading =
              DaywellNoteBlockMetrics.numberedListLeadingWidth(
            markerContext,
            baseStyle,
            maxNumber: 1,
            numberTextStyle: markerWidget.style!,
          );
          expect(todoLeft, closeTo(bulletLeft, 0.5));
          expect(
            bulletLeft - bulletRowLeft,
            closeTo(expectedListLeading, 0.5),
          );
          expect(
            todoLeft - todoRowLeft,
            closeTo(expectedListLeading, 0.5),
          );
          expect(
            numberedLeft - numberedRowLeft,
            closeTo(expectedNumberedLeading, 0.5),
          );
          expect(numberedLeft, greaterThanOrEqualTo(bulletLeft - 0.5));
          expect(
            (numberedLeft - markerRect.right - SharedDesignTokens.spacingSm)
                .abs(),
            lessThanOrEqualTo(1.5),
          );
        }
      },
    );
  });
}
