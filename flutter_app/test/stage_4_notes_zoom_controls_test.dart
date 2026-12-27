import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/shared_foundation.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_settings_policy.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/domain/notes/note_models.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';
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

class _NonLinearTestTextScaler extends TextScaler {
  const _NonLinearTestTextScaler();

  @override
  double scale(double fontSize) =>
      fontSize <= 14.0 ? fontSize * 1.25 : fontSize * 1.1;

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => 1.25;
}

Widget _wrapEditorScreen({
  required NotesController controller,
  required NoteEntity note,
  TextScaler systemTextScaler = const TextScaler.linear(1.0),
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
    home: Builder(
      builder: (BuildContext context) {
        final baseMedia = MediaQuery.of(context);
        return MediaQuery(
          data: baseMedia.copyWith(textScaler: systemTextScaler),
          child: NoteEditorScreen(
            controller: controller,
            existingNote: note,
          ),
        );
      },
    ),
  );
}

Node _makeSampleTable({
  required int cols,
  required int rows,
  List<double>? colWidths,
}) {
  final grid = List<List<Node>>.generate(
    cols,
    (int c) => List<Node>.generate(
      rows,
      (int r) => paragraphNode(text: 'Cell $r-$c wrapped content'),
    ),
  );
  final node = TableNode.fromList<Node>(grid).node;
  if (colWidths != null) {
    final attrs = Map<String, dynamic>.from(node.attributes)
      ..[NoteDocumentCodec.tableColWidthsKey] = colWidths;
    return Node(type: node.type, attributes: attrs, children: node.children);
  }
  return node;
}

NoteEntity _makeSampleNote({required String id}) {
  final doc = Document.blank()
    ..insert(<int>[
      0
    ], <Node>[
      headingNode(level: 1, delta: Delta()..insert('Sample Heading')),
      paragraphNode(text: 'Body paragraph for bounded zoom testing.'),
      bulletedListNode(delta: Delta()..insert('Bullet entry')),
      numberedListNode(delta: Delta()..insert('Numbered entry')),
      todoListNode(checked: false, delta: Delta()..insert('Checklist entry')),
      Node(
        type: NoteDocumentCodec.codeBlockType,
        attributes: <String, dynamic>{
          'delta': (Delta()..insert('final zoom = 100;')).toJson(),
        },
      ),
    ]);
  return NoteEntity(
    id: id,
    title: 'Zoom Test Note',
    content: DaywellAppFlowyDocumentAdapter.encodeDocumentJson(doc),
    category: 'general',
  );
}

double? _findSpanFontSize(InlineSpan span, String targetSnippet) {
  if (span is TextSpan) {
    final text = span.text ?? '';
    if (text.contains(targetSnippet) && span.style?.fontSize != null) {
      return span.style!.fontSize;
    }
    final children = span.children;
    if (children != null) {
      for (final child in children) {
        final found = _findSpanFontSize(child, targetSnippet);
        if (found != null) return found;
      }
    }
  }
  return null;
}

double? _renderedFontSizeFor(WidgetTester tester, String snippet) {
  final richTextFinder = find.descendant(
    of: richTextFinderContaining(snippet),
    matching: find.byType(RichText),
  );
  if (richTextFinder.evaluate().isEmpty) return null;
  final richText = tester.widget<RichText>(richTextFinder.first);
  return _findSpanFontSize(richText.text, snippet) ??
      richText.text.style?.fontSize;
}

void main() {
  group('Stage 4 — Notes Bounded Zoom Controls', () {
    test(
      '1. Pure zoom normalization enforces 80%-200% bounds, 10% steps, and safe 100% fallback for invalid stored values',
      () {
        expect(NotesController.zoomPercentCacheKey,
            equals('local_cache_notes_zoom_percent'));
        expect(NotesController.minZoomPercent, equals(80));
        expect(NotesController.maxZoomPercent, equals(200));
        expect(NotesController.defaultZoomPercent, equals(100));
        expect(NotesController.zoomStepPercent, equals(10));

        expect(NotesController.clampZoomPercent(50), equals(80));
        expect(NotesController.clampZoomPercent(80), equals(80));
        expect(NotesController.clampZoomPercent(124), equals(120));
        expect(NotesController.clampZoomPercent(125), equals(130));
        expect(NotesController.clampZoomPercent(200), equals(200));
        expect(NotesController.clampZoomPercent(260), equals(200));

        expect(NotesController.tryParseStoredZoomPercent(null), isNull);
        expect(NotesController.tryParseStoredZoomPercent(''), isNull);
        expect(NotesController.tryParseStoredZoomPercent('abc'), isNull);
        expect(NotesController.tryParseStoredZoomPercent(double.nan), isNull);
        expect(
            NotesController.tryParseStoredZoomPercent(double.infinity), isNull);
        expect(NotesController.tryParseStoredZoomPercent(79), isNull);
        expect(NotesController.tryParseStoredZoomPercent(201), isNull);
        expect(NotesController.tryParseStoredZoomPercent('70'), isNull);
        expect(NotesController.tryParseStoredZoomPercent('250'), isNull);
        expect(NotesController.tryParseStoredZoomPercent('140'), equals(140));
        expect(NotesController.tryParseStoredZoomPercent(150.0), equals(150));

        expect(NotesController.normalizeStoredZoomPercent(null), equals(100));
        expect(NotesController.normalizeStoredZoomPercent('bad'), equals(100));
        expect(NotesController.normalizeStoredZoomPercent(10), equals(100));
        expect(NotesController.normalizeStoredZoomPercent(999), equals(100));
        expect(NotesController.normalizeStoredZoomPercent('160'), equals(160));
      },
    );

    test(
      '2. Zoom cache key is excluded from .daywell backups by AppSettingsBackupPolicy',
      () {
        expect(
          AppSettingsBackupPolicy.isExcludedFromAppSettingsArray(
            NotesController.zoomPercentCacheKey,
          ),
          isTrue,
        );
        expect(
          AppSettingsBackupPolicy.isExportableUserSetting(
            NotesController.zoomPercentCacheKey,
          ),
          isFalse,
        );
      },
    );

    test(
      '3. Controller zoom state steps, bounds, resets, persists across recreation, handles invalid stored values, and never mutates notes',
      () async {
        final repo = _TrackingNotesRepository()
          ..seed(_makeSampleNote(id: 'n1'));
        String? storedValue;

        final ctrl1 = NotesController(
          repository: repo,
          loadZoomPercent: () async =>
              NotesController.tryParseStoredZoomPercent(storedValue),
          saveZoomPercent: (int value) async {
            storedValue = value.toString();
          },
        );
        addTearDown(ctrl1.dispose);

        await ctrl1.loadNotes();
        expect(ctrl1.zoomPercent, equals(100));
        expect(ctrl1.canZoomOut, isTrue);
        expect(ctrl1.canZoomIn, isTrue);

        // Zoom out to lower bound (80%).
        ctrl1.zoomOut();
        expect(ctrl1.zoomPercent, equals(90));
        ctrl1.zoomOut();
        expect(ctrl1.zoomPercent, equals(80));
        expect(ctrl1.canZoomOut, isFalse);
        ctrl1.zoomOut();
        expect(ctrl1.zoomPercent, equals(80));

        // Reset directly to 100%.
        ctrl1.resetZoom();
        expect(ctrl1.zoomPercent, equals(100));

        // Zoom in to upper bound (200%).
        for (var i = 0; i < 12; i++) {
          ctrl1.zoomIn();
        }
        expect(ctrl1.zoomPercent, equals(200));
        expect(ctrl1.canZoomIn, isFalse);

        // Set to 150% and wait for async persistence callback.
        ctrl1.setZoomPercent(150);
        await Future<void>.delayed(Duration.zero);
        expect(storedValue, equals('150'));

        // Recreate controller — persisted zoom restores cleanly.
        final ctrl2 = NotesController(
          repository: repo,
          loadZoomPercent: () async =>
              NotesController.tryParseStoredZoomPercent(storedValue),
          saveZoomPercent: (int value) async {
            storedValue = value.toString();
          },
        );
        addTearDown(ctrl2.dispose);
        await ctrl2.loadNotes();
        expect(ctrl2.zoomPercent, equals(150));

        // Corrupted / out-of-range stored values fall back safely to 100%.
        for (final invalid in <String?>[null, 'oops', '50', '300']) {
          storedValue = invalid;
          await ctrl2.loadNotes();
          expect(ctrl2.zoomPercent, equals(100), reason: 'stored="$invalid"');
        }

        // Zero note mutations or autosave writes caused by zoom changes.
        expect(repo.createCalls, equals(0));
        expect(repo.updateCalls, equals(0));
      },
    );

    test(
      '4. DaywellNotesZoomTextScaler composes linearly and preserves non-linear ambient scalers',
      () {
        const nonLinear = _NonLinearTestTextScaler();
        const zoomed = DaywellNotesZoomTextScaler(
          base: nonLinear,
          zoomPercent: 150,
        );
        expect(zoomed.scale(14.0), closeTo(14.0 * 1.25 * 1.5, 0.001));
        expect(zoomed.scale(24.0), closeTo(24.0 * 1.1 * 1.5, 0.001));
        expect(
          zoomed,
          equals(
            const DaywellNotesZoomTextScaler(
              base: nonLinear,
              zoomPercent: 150,
            ),
          ),
        );
      },
    );

    testWidgets(
      '5. On-screen zoom controls scale only note content, preserve chrome scale, satisfy 48dp targets, persist across reopen, and avoid autosave/overflow',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = _TrackingNotesRepository();
        final note = _makeSampleNote(id: 'zoom_note');
        repo.seed(note);
        String? storedValue;

        final ctrl1 = NotesController(
          repository: repo,
          loadZoomPercent: () async =>
              NotesController.tryParseStoredZoomPercent(storedValue),
          saveZoomPercent: (int value) async {
            storedValue = value.toString();
          },
        );
        addTearDown(ctrl1.dispose);
        await ctrl1.loadNotes();

        await tester.pumpWidget(
          _wrapEditorScreen(
            controller: ctrl1,
            note: note,
            systemTextScaler: const TextScaler.linear(1.2),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final zoomOutFinder =
            find.byKey(NotesEditorSurfaceKeys.noteEditorZoomOutButtonKey);
        final zoomResetFinder =
            find.byKey(NotesEditorSurfaceKeys.noteEditorZoomResetButtonKey);
        final zoomInFinder =
            find.byKey(NotesEditorSurfaceKeys.noteEditorZoomInButtonKey);

        expect(zoomOutFinder, findsOneWidget);
        expect(zoomResetFinder, findsOneWidget);
        expect(zoomInFinder, findsOneWidget);
        expect(find.text('100%'), findsOneWidget);

        // Verify generous touch targets (>= 48dp).
        expect(tester.getSize(zoomOutFinder).width, greaterThanOrEqualTo(48.0));
        expect(
            tester.getSize(zoomOutFinder).height, greaterThanOrEqualTo(48.0));
        expect(
            tester.getSize(zoomResetFinder).height, greaterThanOrEqualTo(48.0));
        expect(tester.getSize(zoomInFinder).width, greaterThanOrEqualTo(48.0));
        expect(tester.getSize(zoomInFinder).height, greaterThanOrEqualTo(48.0));

        // Zoom in twice (100% -> 120%).
        await tester.tap(zoomInFinder);
        await tester.pumpAndSettle();
        await tester.tap(zoomInFinder);
        await tester.pumpAndSettle();
        expect(find.text('120%'), findsOneWidget);
        expect(storedValue, equals('120'));
        expect(tester.takeException(), isNull);

        // Only DaywellAppFlowyNoteEditor gets composed zoom scaling; chrome stays at ambient 1.2x.
        final BuildContext editorCtx =
            tester.element(find.byType(DaywellAppFlowyNoteEditor));
        final BuildContext toolbarCtx =
            tester.element(find.byType(DaywellNotesFormattingToolbar));
        final BuildContext titleCtx =
            tester.element(find.byType(TextField).first);
        final BuildContext appBarCtx = tester.element(find.byType(AppBar));
        final BuildContext controlsCtx = tester.element(
            find.byKey(NotesEditorSurfaceKeys.noteEditorZoomControlsKey));

        expect(
          MediaQuery.textScalerOf(editorCtx).scale(14.0),
          closeTo(14.0 * 1.2 * 1.2, 0.001),
        );
        expect(MediaQuery.textScalerOf(toolbarCtx).scale(14.0),
            closeTo(14.0 * 1.2, 0.001));
        expect(MediaQuery.textScalerOf(titleCtx).scale(14.0),
            closeTo(14.0 * 1.2, 0.001));
        expect(MediaQuery.textScalerOf(appBarCtx).scale(14.0),
            closeTo(14.0 * 1.2, 0.001));
        expect(MediaQuery.textScalerOf(controlsCtx).scale(14.0),
            closeTo(14.0 * 1.2, 0.001));

        // Zoom all the way to 200% — zoom-in disables.
        for (var i = 0; i < 8; i++) {
          await tester.tap(zoomInFinder);
          await tester.pumpAndSettle();
        }
        expect(find.text('200%'), findsOneWidget);
        expect(
          tester
              .widget<IconButton>(
                find.descendant(
                  of: zoomInFinder,
                  matching: find.byType(IconButton),
                ),
              )
              .onPressed,
          isNull,
        );

        // Reset directly to 100%.
        await tester.tap(zoomResetFinder);
        await tester.pumpAndSettle();
        expect(find.text('100%'), findsOneWidget);

        // Zoom down to 80% — zoom-out disables.
        await tester.tap(zoomOutFinder);
        await tester.pumpAndSettle();
        await tester.tap(zoomOutFinder);
        await tester.pumpAndSettle();
        expect(find.text('80%'), findsOneWidget);
        expect(
          tester
              .widget<IconButton>(
                find.descendant(
                  of: zoomOutFinder,
                  matching: find.byType(IconButton),
                ),
              )
              .onPressed,
          isNull,
        );

        // Reopen with a new controller — persisted 80% is restored.
        final ctrl2 = NotesController(
          repository: repo,
          loadZoomPercent: () async =>
              NotesController.tryParseStoredZoomPercent(storedValue),
          saveZoomPercent: (int value) async {
            storedValue = value.toString();
          },
        );
        addTearDown(ctrl2.dispose);
        await ctrl2.loadNotes();

        await tester.pumpWidget(
          _wrapEditorScreen(
            controller: ctrl2,
            note: note,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('80%'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Zoom interactions never trigger note saves.
        expect(repo.createCalls, equals(0));
        expect(repo.updateCalls, equals(0));
      },
    );

    testWidgets(
      '6. Headings, paragraphs, inline code, and code blocks scale consistently without double scaling in both Read and Edit modes',
      (WidgetTester tester) async {
        final doc = Document.blank()
          ..insert(<int>[
            0
          ], <Node>[
            headingNode(level: 1, delta: Delta()..insert('Scaled H1')),
            paragraphNode(text: 'Scaled body text'),
            Node(
              type: NoteDocumentCodec.codeBlockType,
              attributes: <String, dynamic>{
                'delta': (Delta()..insert('const a = 1;')).toJson(),
              },
            ),
          ]);
        final editorState = EditorState(document: doc);
        addTearDown(editorState.dispose);

        for (final bool editable in <bool>[false, true]) {
          await tester.pumpWidget(
            buildNotesBlockLayoutEditorHarness(
              editorState: editorState,
              editable: editable,
              textScaler: const DaywellNotesZoomTextScaler(
                base: TextScaler.linear(1.0),
                zoomPercent: 150,
              ),
              viewportHeight: 800,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Verify editorStyle body & inline code font sizes reflect 1.5x exactly (zero double scaling).
          expect(
            editorState.editorStyle.textStyleConfiguration.text.fontSize,
            closeTo(SharedDesignTokens.typeBody.fontSize * 1.5, 0.01),
          );
          expect(
            editorState.editorStyle.textStyleConfiguration.code.fontSize,
            closeTo(SharedDesignTokens.typeMono.fontSize * 1.5, 0.01),
          );

          // Verify rendered RichText font sizes reflect 1.5x exactly (zero double scaling).
          expect(
            _renderedFontSizeFor(tester, 'Scaled H1'),
            closeTo(SharedDesignTokens.typeDisplay.fontSize * 1.5, 0.01),
          );
          expect(
            _renderedFontSizeFor(tester, 'Scaled body text'),
            closeTo(SharedDesignTokens.typeBody.fontSize * 1.5, 0.01),
          );
          expect(
            _renderedFontSizeFor(tester, 'const a = 1;'),
            closeTo(SharedDesignTokens.typeMono.fontSize * 1.5, 0.01),
          );
        }
      },
    );

    testWidgets(
      '7. Tables scroll horizontally and resize column boundaries cleanly at 150% and 200% zoom',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(320, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final int zoomPercent in <int>[150, 200]) {
          final tableNode = _makeSampleTable(
            cols: 3,
            rows: 2,
            colWidths: const <double>[120.0, 120.0, 120.0],
          );
          final doc = Document.blank()..insert(<int>[0], <Node>[tableNode]);
          final editorState = EditorState(document: doc);
          addTearDown(editorState.dispose);

          await tester.pumpWidget(
            buildNotesBlockLayoutEditorHarness(
              editorState: editorState,
              editable: true,
              textScaler: DaywellNotesZoomTextScaler(
                base: const TextScaler.linear(1.0),
                zoomPercent: zoomPercent,
              ),
              viewportHeight: 640,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Horizontal scroll exists because 360dp table exceeds 320dp viewport.
          final scrollFinder = find.ancestor(
            of: find.byType(Table),
            matching: find.byType(SingleChildScrollView),
          );
          expect(scrollFinder, findsAtLeastNWidgets(1));

          // Drag boundary 0 by +24dp — widths remain in logical pixels and sum stays 360dp.
          final handleFinder = find.byKey(
            const ValueKey<String>('daywell_table_resize_handle_0_0'),
          );
          expect(handleFinder, findsOneWidget);
          await tester.drag(handleFinder, const Offset(24.0, 0.0));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final updatedTable = editorState.document.root.children.first;
          final widths = NoteDocumentCodec.normalizeTableColumnWidths(
            updatedTable.attributes[NoteDocumentCodec.tableColWidthsKey],
            colsLen: 3,
          );
          expect(widths[0], closeTo(144.0, 1.0));
          expect(widths[1], closeTo(96.0, 1.0));
          expect(widths[2], closeTo(120.0, 1.0));
        }
      },
    );

    testWidgets(
      '8. Stage 2 list alignment remains consistent at 80%, 100%, 150%, and 200% zoom',
      (WidgetTester tester) async {
        for (final int zoomPercent in <int>[80, 100, 150, 200]) {
          final doc = Document.blank()
            ..insert(<int>[
              0
            ], <Node>[
              bulletedListNode(delta: Delta()..insert('Aligned bullet item')),
              numberedListNode(delta: Delta()..insert('Aligned numbered item')),
              todoListNode(
                checked: false,
                delta: Delta()..insert('Aligned checklist item'),
              ),
            ]);
          final editorState = EditorState(document: doc);
          addTearDown(editorState.dispose);

          await tester.pumpWidget(
            buildNotesBlockLayoutEditorHarness(
              editorState: editorState,
              editable: true,
              textScaler: DaywellNotesZoomTextScaler(
                base: const TextScaler.linear(1.0),
                zoomPercent: zoomPercent,
              ),
              viewportHeight: 800,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final bulletRowLeft = tester
              .getRect(listRowFinderContaining('Aligned bullet item').first)
              .left;
          final numberedRowLeft = tester
              .getRect(listRowFinderContaining('Aligned numbered item').first)
              .left;
          final todoRowLeft = tester
              .getRect(listRowFinderContaining('Aligned checklist item').first)
              .left;
          final bulletTextLeft = tester
              .getRect(richTextFinderContaining('Aligned bullet item'))
              .left;
          final numberedTextLeft = tester
              .getRect(richTextFinderContaining('Aligned numbered item'))
              .left;
          final todoTextLeft = tester
              .getRect(richTextFinderContaining('Aligned checklist item'))
              .left;
          final markerFinder = find.text('1.');
          final markerWidget = tester.widget<Text>(markerFinder);
          final markerRect = tester.getRect(markerFinder);
          final markerContext = tester.element(markerFinder);
          final baseStyle = editorState.editorStyle.textStyleConfiguration.text;
          final expectedListLeadingWidth =
              DaywellNoteBlockMetrics.listLeadingWidth(
            markerContext,
            baseStyle,
          );
          final expectedNumberedLeadingWidth =
              DaywellNoteBlockMetrics.numberedListLeadingWidth(
            markerContext,
            baseStyle,
            maxNumber: 1,
            numberTextStyle: markerWidget.style!,
          );

          expect(
            todoTextLeft,
            closeTo(bulletTextLeft, 0.5),
            reason: 'bullet vs todo alignment at $zoomPercent%',
          );
          expect(
            bulletTextLeft - bulletRowLeft,
            closeTo(expectedListLeadingWidth, 0.5),
            reason: 'bullet leading width at $zoomPercent%',
          );
          expect(
            todoTextLeft - todoRowLeft,
            closeTo(expectedListLeadingWidth, 0.5),
            reason: 'todo leading width at $zoomPercent%',
          );
          expect(
            numberedTextLeft - numberedRowLeft,
            closeTo(expectedNumberedLeadingWidth, 0.5),
            reason: 'numbered leading width at $zoomPercent%',
          );
          expect(
            numberedTextLeft,
            greaterThanOrEqualTo(bulletTextLeft - 0.5),
            reason: 'numbered column never narrower than bullet at '
                '$zoomPercent%',
          );
          expect(
            (numberedTextLeft - markerRect.right - SharedDesignTokens.spacingSm)
                .abs(),
            lessThanOrEqualTo(1.5),
            reason: 'marker gap at $zoomPercent%',
          );
        }
      },
    );
  });
}
