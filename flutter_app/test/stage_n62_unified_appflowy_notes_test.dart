import 'dart:async';
import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/application/notes/notes_controller.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/data/database/app_database.dart';
import 'package:personal_management_app/data/repositories/notes_repository.dart';
import 'package:personal_management_app/domain/notes/note_document_codec.dart';
import 'package:personal_management_app/ui/screens/notes_view.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';
import 'package:personal_management_app/ui/widgets/notes/daywell_appflowy_note_editor.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

import 'support/sqlite_test_helper.dart';

class _N62InMemoryNotesRepository implements INotesRepository {
  final Map<String, NoteEntity> store = <String, NoteEntity>{};
  int updateCalls = 0;
  bool failUpdates = false;
  Completer<void>? nextUpdateGate;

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
    updateCalls++;
    if (nextUpdateGate != null) {
      final gate = nextUpdateGate!;
      nextUpdateGate = null;
      await gate.future;
    }
    if (failUpdates) {
      throw Exception('Simulated SQLite write error');
    }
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
  setUpAll(configureSqliteForHostTests);

  group('Stage N6.2 — Unified AppFlowy Notes Reading and Editing Experience',
      () {
    testWidgets(
      '1. Non-empty note opens directly in editable AppFlowy WYSIWYG surface while keeping title/metadata separate and scroll offset stable',
      (WidgetTester tester) async {
        final richDocJson = NoteDocumentCodec.fromMarkdown(
          [
            '# Heading One',
            '## Heading Two',
            '### Heading Three',
            '',
            'Paragraph with **bold**, *italic*, <u>underlined</u>, ~~struck~~, `inlineCode`, [Safe Link](https://daywell.example/docs), and [[Target Note]].',
            '',
            '- Bullet item',
            '1. Numbered item',
            '- [ ] Open checklist',
            '',
            '> Meaningful quote',
            '',
            '---',
            '',
            '```dart',
            'print("code block");',
            '```',
            '',
            '| Col A | Col B |',
            '| --- | --- |',
            '| Cell 1 | Cell 2 |',
            '',
            ...List<String>.generate(
              18,
              (int i) =>
                  'Extra paragraph line $i for scroll stability testing.',
            ),
          ].join('\n'),
        );

        final repo = _N62InMemoryNotesRepository();
        repo.seed(
          NoteEntity(
            id: 'note-unified-rich',
            title: 'Unified Rich Note',
            content: richDocJson,
            category: 'reference',
            tags: const <String>['n62', 'design'],
          ),
        );
        repo.seed(
          NoteEntity(
            id: 'note-target',
            title: 'Target Note',
            content: NoteDocumentCodec.fromMarkdown('Target note body.'),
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

        await tester.tap(find.text('Unified Rich Note'));
        await tester.pumpAndSettle();

        // Opens directly in unified editable AppFlowyEditor without mode-switch chrome
        expect(find.byType(DaywellAppFlowyNoteEditor), findsOneWidget);
        expect(find.byType(AppFlowyEditor), findsOneWidget);
        final directEditor =
            tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor));
        expect(directEditor.editable, isTrue);
        expect(find.text('Tap text to edit'), findsNothing);
        expect(find.text('Edit text'), findsNothing);
        expect(find.text('Editing Rich Text'), findsNothing);
        expect(find.text('Finish editing'), findsNothing);
        expect(find.byTooltip('Bold'), findsOneWidget);

        // Title and tags sit outside AppFlowy document
        expect(
          find.widgetWithText(TextField, 'Unified Rich Note'),
          findsOneWidget,
        );
        expect(find.text('#n62'), findsOneWidget);

        // Supported N6.1 blocks render cleanly
        expect(find.textContaining('Heading One', findRichText: true),
            findsOneWidget);
        expect(find.textContaining('Meaningful quote', findRichText: true),
            findsOneWidget);
        expect(find.textContaining('print("code block");', findRichText: true),
            findsOneWidget);
        expect(
            find.textContaining('Cell 1', findRichText: true), findsOneWidget);

        // Scroll offset remains stable with zero spurious writes
        final scrollable = tester.widget<SingleChildScrollView>(
          find
              .descendant(
                of: find.byType(Scaffold),
                matching: find.byType(SingleChildScrollView),
              )
              .first,
        );
        scrollable.controller!.jumpTo(140);
        await tester.pump();
        expect(scrollable.controller!.offset, closeTo(140, 1));
        expect(repo.updateCalls, 0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. New blank note opens directly editable in WYSIWYG mode without Finish editing chrome',
      (WidgetTester tester) async {
        final repo = _N62InMemoryNotesRepository();
        final controller = NotesController(repository: repo);
        addTearDown(controller.dispose);
        await controller.loadNotes();

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.dark,
            locale: const Locale('am', 'ET'),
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
            home: NotesView(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('New Note'));
        await tester.pumpAndSettle();

        expect(find.byType(DaywellAppFlowyNoteEditor), findsOneWidget);
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isTrue,
        );
        expect(find.byTooltip('Bold'), findsOneWidget);
        expect(find.text('Finish editing'), findsNothing);
        expect(find.text('Edit text'), findsNothing);
        expect(
          find.text('Nothing written yet. Tap Edit text to start writing.'),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. Checklists toggle directly in WYSIWYG surface, preserve neighbors, and persist via serialized pipeline',
      (WidgetTester tester) async {
        final repo = _N62InMemoryNotesRepository();
        repo.seed(
          NoteEntity(
            id: 'note-todos',
            title: 'Checklist Parity',
            content: NoteDocumentCodec.fromMarkdown(
              'Lead paragraph\n\n- [ ] Task alpha\n- [x] Task beta\n\nTail paragraph',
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

        await tester.tap(find.text('Checklist Parity'));
        await tester.pumpAndSettle();

        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isTrue,
        );

        await tester.tap(find.byTooltip('Mark item complete'));
        await tester.pump();

        expect(find.byTooltip('Mark item incomplete'), findsNWidgets(2));

        // Wait past 600ms autosave debounce
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pumpAndSettle();

        expect(repo.updateCalls, 1);
        final savedMd =
            NoteDocumentCodec.toMarkdown(repo.store['note-todos']?.content);
        expect(savedMd, contains('Lead paragraph'));
        expect(savedMd, contains('- [x] Task alpha'));
        expect(savedMd, contains('- [x] Task beta'));
        expect(savedMd, contains('Tail paragraph'));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '4. Internal links resolve/warn cleanly and external link sanitization blocks javascript:/data: while keeping https: safe',
      (WidgetTester tester) async {
        String? copiedClipboardText;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (MethodCall methodCall) async {
            if (methodCall.method == 'Clipboard.setData') {
              final args = methodCall.arguments as Map<dynamic, dynamic>?;
              copiedClipboardText = args?['text'] as String?;
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });

        final docWithLinks = jsonEncode(<String, dynamic>{
          'document': <String, dynamic>{
            'type': 'page',
            'children': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'paragraph',
                'data': <String, dynamic>{
                  'delta': <Map<String, dynamic>>[
                    <String, dynamic>{'insert': 'Open '},
                    <String, dynamic>{
                      'insert': 'Target Note',
                      'attributes': <String, dynamic>{
                        DaywellAppFlowyMarkdownCodec.internalLinkAttributeKey:
                            'Target Note',
                      },
                    },
                    <String, dynamic>{'insert': ' or '},
                    <String, dynamic>{
                      'insert': 'Missing Target',
                      'attributes': <String, dynamic>{
                        DaywellAppFlowyMarkdownCodec.internalLinkAttributeKey:
                            'Missing Target',
                      },
                    },
                    <String, dynamic>{'insert': ' plus '},
                    <String, dynamic>{
                      'insert': 'SafeHttpsLink',
                      'attributes': <String, dynamic>{
                        'href': 'https://example.org/notes',
                      },
                    },
                    <String, dynamic>{'insert': ' and '},
                    <String, dynamic>{
                      'insert': 'UnsafeJsLink',
                      'attributes': <String, dynamic>{
                        'href': 'javascript:alert(1)',
                      },
                    },
                    <String, dynamic>{'insert': '.'},
                  ],
                },
              },
            ],
          },
        });

        final repo = _N62InMemoryNotesRepository();
        repo.seed(
          NoteEntity(
            id: 'note-links-host',
            title: 'Links Host',
            content: docWithLinks,
            category: 'reference',
          ),
        );
        repo.seed(
          NoteEntity(
            id: 'note-target',
            title: 'Target Note',
            content: NoteDocumentCodec.fromMarkdown('Reached target cleanly.'),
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

        await tester.tap(find.text('Links Host'));
        await tester.pumpAndSettle();

        // Missing link provides gentle notice without crashing or creating a note
        final editorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;
        final paragraphNode = editorState.document.nodeAtPath(<int>[0])!;
        final paragraphText = paragraphNode.delta!.toPlainText();
        final selectMissing = editorState.updateSelectionWithReason(
          Selection.collapsed(
            Position(
              path: <int>[0],
              offset: paragraphText.indexOf('Missing Target') + 2,
            ),
          ),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await selectMissing;
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Open Missing Target'));
        await tester.tap(find.text('Open Missing Target'));
        await tester.pumpAndSettle();
        expect(find.text('No active note matches "Missing Target".'),
            findsOneWidget);
        expect(repo.store.length, 2);
        ScaffoldMessenger.of(
          tester.element(find.byType(AppFlowyEditor)),
        ).clearSnackBars();
        await tester.pumpAndSettle();

        // Verify unsafe href is stripped of recognizer / primary link styling
        // while safe https href keeps primary underline link styling.
        final richTextFinder = find.byType(RichText);
        var sawUnsafePlain = false;
        var sawSafePrimary = false;
        for (final element in richTextFinder.evaluate()) {
          final rich = element.widget as RichText;
          rich.text.visitChildren((InlineSpan span) {
            if (span is TextSpan) {
              if (span.text == 'UnsafeJsLink') {
                expect(span.recognizer, isNull);
                expect(span.style?.decoration, isNot(TextDecoration.underline));
                sawUnsafePlain = true;
              }
              if (span.text == 'SafeHttpsLink') {
                expect(span.style?.decoration, TextDecoration.underline);
                sawSafePrimary = true;
              }
            }
            return true;
          });
        }
        expect(sawUnsafePlain, isTrue);
        expect(sawSafePrimary, isTrue);

        // Selecting an unsafe href exposes no Open link contextual action.
        final selectUnsafe = editorState.updateSelectionWithReason(
          Selection.collapsed(
            Position(
              path: <int>[0],
              offset: paragraphText.indexOf('UnsafeJsLink') + 2,
            ),
          ),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await selectUnsafe;
        await tester.pumpAndSettle();
        expect(find.text('Open link'), findsNothing);

        // Selecting a safe https href exposes Open link in the toolbar strip.
        final selectSafe = editorState.updateSelectionWithReason(
          Selection.collapsed(
            Position(
              path: <int>[0],
              offset: paragraphText.indexOf('SafeHttpsLink') + 2,
            ),
          ),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await selectSafe;
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Open link'));
        await tester.tap(find.text('Open link'));
        await tester.pumpAndSettle();
        expect(
          find.text('External link: https://example.org/notes'),
          findsOneWidget,
        );
        await tester.tap(find.text('Copy URL'));
        await tester.pumpAndSettle();
        expect(copiedClipboardText, 'https://example.org/notes');
        ScaffoldMessenger.of(
          tester.element(find.byType(AppFlowyEditor)),
        ).clearSnackBars();
        await tester.pumpAndSettle();

        // Navigate via resolved internal link
        final selectTarget = editorState.updateSelectionWithReason(
          Selection.collapsed(
            Position(
              path: <int>[0],
              offset: paragraphText.indexOf('Target Note') + 2,
            ),
          ),
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await selectTarget;
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Open Target Note'));
        await tester.tap(find.text('Open Target Note'));
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(TextField, 'Target Note'),
          findsOneWidget,
        );
        expect(find.text('BACKLINKS (1)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '5. Unsupported block nodes, unsupported attributes, and malformed JSON render visibly with warning banner and preserve content across edits',
      (WidgetTester tester) async {
        final unsupportedDocJson = jsonEncode(<String, dynamic>{
          'document': <String, dynamic>{
            'type': 'page',
            'children': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'paragraph',
                'data': <String, dynamic>{
                  'delta': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'insert': 'Normal intro with custom attr',
                      'attributes': <String, dynamic>{
                        'custom_highlight': 'amber'
                      },
                    },
                  ],
                },
              },
              <String, dynamic>{
                'type': 'custom_callout',
                'data': <String, dynamic>{
                  'tone': 'info',
                  'delta': <Map<String, dynamic>>[
                    <String, dynamic>{'insert': 'Preserved callout text'},
                  ],
                },
              },
            ],
          },
        });

        const malformedJson = '{"document":{"type":"page","children":"bad"}}';

        final repo = _N62InMemoryNotesRepository();
        repo.seed(
          NoteEntity(
            id: 'note-unsupported',
            title: 'Unsupported Content Note',
            content: unsupportedDocJson,
            category: 'general',
          ),
        );
        repo.seed(
          NoteEntity(
            id: 'note-malformed',
            title: 'Malformed JSON Note',
            content: malformedJson,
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

        // Open note with unsupported block + unsupported inline attribute
        await tester.tap(find.text('Unsupported Content Note'));
        await tester.pumpAndSettle();

        expect(find.byType(DaywellStatusBanner), findsOneWidget);
        expect(
          find.text('Unsupported note formatting preserved'),
          findsOneWidget,
        );
        expect(
          find.text('Unsupported block (custom_callout)'),
          findsOneWidget,
        );
        expect(find.text('Preserved callout text'), findsOneWidget);

        // Edit the title & verify canonical JSON keeps unsupported block intact on save
        await tester.enterText(
          find.widgetWithText(TextField, 'Unsupported Content Note'),
          'Unsupported Content Edited',
        );
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pumpAndSettle();

        final savedContent = repo.store['note-unsupported']?.content ?? '';
        expect(savedContent.contains('"custom_callout"'), isTrue);
        expect(savedContent.contains('Preserved callout text'), isTrue);
        expect(savedContent.contains('"custom_highlight"'), isTrue);

        // Open malformed JSON note -> shows recovery warning & hides raw JSON
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Malformed JSON Note'));
        await tester.pumpAndSettle();

        expect(find.text('Recovered malformed note document'), findsOneWidget);
        expect(find.text('Recovered unparsed note block'), findsOneWidget);
        expect(
          find.textContaining(malformedJson, findRichText: true),
          findsNothing,
        );
        expect(
          NoteDocumentCodec.extractPreservedMalformedPayloads(
            NoteDocumentCodec.ensureDocumentJson(malformedJson),
          ),
          <String>[malformedJson],
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '6. Toolbar actions preserve text selection and formatting in editing mode, and archive/trash/delete flush and dispose cleanly',
      (WidgetTester tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        await db.ensureInitialized();
        final repo = DriftNotesRepository(db);
        await repo.createNote(
          NoteEntity(
            id: 'note-toolbar-test',
            title: 'Toolbar Preservation',
            content: NoteDocumentCodec.fromMarkdown('Select target word'),
            category: 'general',
          ),
        );
        final ctrl = NotesController(repository: repo);
        await ctrl.loadNotes();

        await tester.binding.setSurfaceSize(const Size(1100, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: DaywellTheme.light,
              home: NotesView(controller: ctrl),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Toolbar Preservation'));
          await tester.pumpAndSettle();

          final editorState = tester
              .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
              .editorState;
          final initialSelection = Selection(
            start: Position(path: <int>[0], offset: 7),
            end: Position(path: <int>[0], offset: 13),
          );
          unawaited(
            editorState.updateSelectionWithReason(
              initialSelection,
              reason: SelectionUpdateReason.uiEvent,
            ),
          );
          await tester.pump();

          await tester.tap(find.byTooltip('Bold'));
          await tester.pump();
          expect(editorState.selection, initialSelection);

          await tester.tap(find.byTooltip('More formatting'));
          await tester.pumpAndSettle();
          expect(editorState.selection, initialSelection);

          await tester.tap(find.byTooltip('Strikethrough'));
          await tester.pump();
          expect(editorState.selection, initialSelection);

          await tester.tap(find.byTooltip('Blockquote'));
          await tester.pump();
          expect(editorState.selection, initialSelection);

          final encoded =
              DaywellAppFlowyMarkdownCodec.encode(editorState.document);
          expect(encoded, contains('> Select **~~target~~** word'));

          // Immediately Archive before 600ms debounce expires -> pending edit flushes first
          await tester.tap(find.byTooltip('Archive note'));
          await tester.pumpAndSettle();

          final archived = await repo.getNoteById('note-toolbar-test');
          expect(archived?.isArchived, isTrue);
          expect(
            NoteDocumentCodec.toMarkdown(archived?.content),
            contains('> Select **~~target~~** word'),
          );
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 20));
          ctrl.dispose();
          await db.close();
        }
      },
    );

    testWidgets(
      '7. Raw image block nodes route to unsupported-block fallback, preserve node data, keep supported blocks rendering, and preserve Markdown image fallback',
      (WidgetTester tester) async {
        final rawImageDocJson = jsonEncode(<String, dynamic>{
          'document': <String, dynamic>{
            'type': 'page',
            'children': <Map<String, dynamic>>[
              <String, dynamic>{
                'type': 'heading',
                'data': <String, dynamic>{
                  'level': 2,
                  'delta': <Map<String, dynamic>>[
                    <String, dynamic>{'insert': 'Image Contract Heading'},
                  ],
                },
              },
              <String, dynamic>{
                'type': 'paragraph',
                'data': <String, dynamic>{
                  'delta': <Map<String, dynamic>>[
                    <String, dynamic>{'insert': 'Supported body paragraph'},
                  ],
                },
              },
              <String, dynamic>{
                'type': 'todo_list',
                'data': <String, dynamic>{
                  'checked': false,
                  'delta': <Map<String, dynamic>>[
                    <String, dynamic>{'insert': 'Supported checklist item'},
                  ],
                },
              },
              <String, dynamic>{
                'type': ImageBlockKeys.type,
                'data': <String, dynamic>{
                  'url': 'https://example.org/photo.png',
                  'width': 320,
                  'alt': 'Offline test image',
                },
              },
            ],
          },
        });

        final inspection = NoteDocumentCodec.inspectContent(rawImageDocJson);
        expect(inspection.unsupportedNodeTypes, contains(ImageBlockKeys.type));

        final repo = _N62InMemoryNotesRepository();
        repo.seed(
          NoteEntity(
            id: 'note-raw-image',
            title: 'Raw Image Block Note',
            content: rawImageDocJson,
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

        await tester.tap(find.text('Raw Image Block Note'));
        await tester.pumpAndSettle();

        final editor = tester.widget<AppFlowyEditor>(
          find.byType(AppFlowyEditor),
        );
        final imageBuilder = editor.blockComponentBuilders[ImageBlockKeys.type];
        expect(imageBuilder, isNotNull);
        expect(imageBuilder, isNot(isA<ImageBlockComponentBuilder>()));
        expect(
          identical(
            imageBuilder,
            standardBlockComponentBuilderMap[ImageBlockKeys.type],
          ),
          isFalse,
        );
        expect(find.byType(Image), findsNothing);

        expect(
          find.text('Unsupported note formatting preserved'),
          findsOneWidget,
        );
        expect(find.text('Unsupported block (image)'), findsOneWidget);
        expect(
          find.text('Content preserved in note storage.'),
          findsOneWidget,
        );

        // Supported sibling blocks continue to render normally.
        expect(
          find.text('Image Contract Heading', findRichText: true),
          findsOneWidget,
        );
        expect(
          find.text('Supported body paragraph', findRichText: true),
          findsOneWidget,
        );
        expect(
          find.text('Supported checklist item', findRichText: true),
          findsOneWidget,
        );

        // Editing title preserves the raw image node payload in storage.
        await tester.enterText(
          find.widgetWithText(TextField, 'Raw Image Block Note'),
          'Raw Image Block Edited',
        );
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pumpAndSettle();

        final saved = repo.store['note-raw-image']?.content ?? '';
        expect(saved, contains('"type":"image"'));
        expect(saved, contains('https://example.org/photo.png'));
        expect(saved, contains('"width":320'));
        expect(saved, contains('Offline test image'));

        // Direct buildBlockComponentBuilders map also excludes built-in image renderer.
        final directBuilders = DaywellAppFlowyTheme.buildBlockComponentBuilders(
          tester.element(find.byType(AppFlowyEditor)),
        );
        expect(
          directBuilders[ImageBlockKeys.type],
          isNot(isA<ImageBlockComponentBuilder>()),
        );

        // Existing Markdown image fallback remains literal paragraph text.
        const markdownWithImage =
            'Before\n\n![Alt label](https://example.org/banner.png)\n\nAfter';
        final decodedFromMd = NoteDocumentCodec.fromMarkdown(markdownWithImage);
        expect(decodedFromMd, isNot(contains('"type":"image"')));
        expect(
          NoteDocumentCodec.toPlainText(decodedFromMd),
          contains('![Alt label](https://example.org/banner.png)'),
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
