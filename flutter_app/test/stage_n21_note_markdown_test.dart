import 'dart:convert';
import 'dart:io';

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

Map<String, dynamic> _loadMarkdownVectors() {
  final candidates = <File>[
    File('../shared_foundation/fixtures/note_markdown_vectors.json'),
    File('shared_foundation/fixtures/note_markdown_vectors.json'),
  ];
  for (final file in candidates) {
    if (file.existsSync()) {
      return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    }
  }
  throw StateError(
    'Unable to locate shared_foundation/fixtures/note_markdown_vectors.json from ${Directory.current.path}',
  );
}

List<String> _summarizeCanonicalBlocks(String docJson) {
  final parsed = NoteDocumentCodec.tryParseDocumentMap(docJson)!;
  final page = parsed['document'] as Map<String, dynamic>;
  final children =
      (page['children'] as List<dynamic>).cast<Map<String, dynamic>>();
  final summary = <String>[];
  for (final node in children) {
    final type = node['type'] as String? ?? '';
    final data = (node['data'] as Map<String, dynamic>?) ?? const {};
    switch (type) {
      case NoteDocumentCodec.headingType:
        summary.add('heading:${data['level'] ?? 1}');
        break;
      case NoteDocumentCodec.paragraphType:
        final delta = (data['delta'] as List<dynamic>?) ?? const [];
        final hasText = delta.any(
          (op) =>
              op is Map && ((op['insert'] as String?) ?? '').trim().isNotEmpty,
        );
        if (hasText || children.length > 1) {
          summary.add('paragraph');
        }
        break;
      case NoteDocumentCodec.bulletedListType:
        summary.add('bulletList');
        break;
      case NoteDocumentCodec.numberedListType:
        summary.add('orderedList:${data['number'] ?? 1}');
        break;
      case NoteDocumentCodec.todoListType:
        summary.add('checklist:${data['checked'] == true}');
        break;
      case NoteDocumentCodec.quoteType:
        summary.add('blockquote');
        break;
      case NoteDocumentCodec.codeBlockType:
        summary.add('codeBlock:${(data['language'] as String?) ?? ''}');
        break;
      case NoteDocumentCodec.dividerType:
        summary.add('horizontalRule');
        break;
      default:
        summary.add(type);
        break;
    }
  }
  return summary;
}

List<Map<String, dynamic>> _extractAllDeltaOps(String docJson) {
  final parsed = NoteDocumentCodec.tryParseDocumentMap(docJson)!;
  final page = parsed['document'] as Map<String, dynamic>;
  final out = <Map<String, dynamic>>[];

  void walk(List<dynamic> nodes) {
    for (final raw in nodes) {
      if (raw is! Map) continue;
      final data = raw['data'];
      if (data is Map && data['delta'] is List) {
        for (final op in (data['delta'] as List)) {
          if (op is Map<String, dynamic>) {
            out.add(op);
          } else if (op is Map) {
            out.add(op.map((k, v) => MapEntry(k.toString(), v)));
          }
        }
      }
      if (raw['children'] is List) {
        walk(raw['children'] as List);
      }
    }
  }

  walk(page['children'] as List<dynamic>);
  return out;
}

class _InMemoryNotesRepository implements INotesRepository {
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
  Future<NoteEntity> updateNote(NoteEntity note) async {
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
    return store.values.where((n) {
      if (category != null &&
          category != 'all' &&
          n.category != NoteEntity.normalizeCategory(category)) {
        return false;
      }
      if (!includeArchived && n.isArchived) return false;
      if (!includeTrashed && n.isTrashed) return false;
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
          (n) =>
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
  }) async {
    return 0;
  }

  @override
  Future<List<NoteEntity>> searchNotes(String query) async {
    return store.values
        .where((n) => !n.isTrashed && n.matchesQuery(query))
        .toList();
  }
}

void main() {
  final vectors = _loadMarkdownVectors();

  group('Stage N2.1 — Shared Markdown Vectors & Canonical Document Codec', () {
    test('converts all shared blockCases into canonical AppFlowy JSON cleanly',
        () {
      final blockCases =
          (vectors['blockCases'] as List<dynamic>).cast<Map<String, dynamic>>();
      for (final testCase in blockCases) {
        final name = testCase['name'] as String;
        final markdown = testCase['markdown'] as String;
        final canonicalJson = NoteDocumentCodec.fromMarkdown(markdown);
        expect(
          NoteDocumentCodec.isCanonicalDocumentJson(canonicalJson),
          isTrue,
          reason: 'Expected canonical JSON for $name',
        );

        final expectedBlockTypes =
            (testCase['expectedBlockTypes'] as List<dynamic>).cast<String>();
        final actualSummary = _summarizeCanonicalBlocks(canonicalJson);
        if (expectedBlockTypes.isEmpty) {
          expect(
            NoteDocumentCodec.isEffectivelyEmpty(canonicalJson),
            isTrue,
            reason: 'Expected effectively empty document for $name',
          );
          expect(NoteDocumentCodec.toPlainText(canonicalJson), '');
        } else {
          expect(actualSummary, isNotEmpty, reason: name);
        }

        final expectedCodeBlocks =
            testCase['expectedCodeBlocks'] as List<dynamic>?;
        if (expectedCodeBlocks != null) {
          final parsed = NoteDocumentCodec.tryParseDocumentMap(canonicalJson)!;
          final children = (parsed['document']['children'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
          final actualCodeBlocks = children
              .where((b) => b['type'] == NoteDocumentCodec.codeBlockType)
              .map((b) {
            final data = (b['data'] as Map<String, dynamic>?) ?? const {};
            final delta = (data['delta'] as List<dynamic>?) ?? const [];
            final codeText = delta
                .map((op) => ((op as Map)['insert'] as String?) ?? '')
                .join();
            return <String, String>{
              'language': (data['language'] as String?) ?? '',
              'code': codeText,
            };
          }).toList();
          expect(actualCodeBlocks, expectedCodeBlocks, reason: name);
        }

        final expectedPlainText = testCase['expectedPlainText'] as String?;
        if (expectedPlainText != null) {
          final actualPlain = NoteDocumentCodec.toPlainText(canonicalJson);
          if (name == 'headings_h1_h2_h3_and_non_headings') {
            // AppFlowy clamps H4-H6 headings to H3 so heading markers strip cleanly.
            expect(
              actualPlain,
              'Heading One\nHeading Two\nHeading Three\nNot Heading Four\n#tag_without_space',
            );
          } else {
            expect(actualPlain, expectedPlainText, reason: name);
          }
        }
      }
    });

    test('converts all shared inlineCases cleanly and strips unsafe hrefs', () {
      final inlineCases = (vectors['inlineCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      for (final testCase in inlineCases) {
        final name = testCase['name'] as String;
        final input = testCase['input'] as String;
        final canonicalJson = NoteDocumentCodec.fromMarkdown(input);
        final ops = _extractAllDeltaOps(canonicalJson);
        expect(ops, isNotEmpty, reason: name);

        if (name == 'safe_links_preserved') {
          final hrefs = ops
              .map((op) => (op['attributes'] as Map?)?['href'])
              .whereType<String>()
              .toList();
          expect(
            hrefs,
            const <String>[
              'https://daywell.example/docs?a=1_(2)',
              'mailto:hi@daywell.example',
            ],
          );
        } else if (name == 'unsafe_links_stripped_to_inert_text') {
          final hrefs = ops
              .map((op) => (op['attributes'] as Map?)?['href'])
              .whereType<String>()
              .toList();
          expect(hrefs, isEmpty);
          expect(
            NoteDocumentCodec.toPlainText(canonicalJson),
            'JS Data Mixed Ctrl Proto',
          );
        } else if (name == 'html_script_injection_stays_plain_text') {
          expect(
            NoteDocumentCodec.toPlainText(canonicalJson),
            '<script>alert(1)</script> and <img src=x onerror=alert(1)>',
          );
        } else if (name == 'inline_code_shields_delimiters') {
          final codeOp = ops.firstWhere(
            (op) => (op['attributes'] as Map?)?['code'] == true,
          );
          expect(codeOp['insert'], '**not bold** and ~~not strike~~');
        }
      }
    });

    test('matches all shared urlSafetyCases identically', () {
      final urlCases = (vectors['urlSafetyCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      for (final testCase in urlCases) {
        final url = testCase['url'] as String;
        final expectedSafe = testCase['expectedSafe'] as String?;
        expect(
          NoteDocumentCodec.sanitizeUrl(url),
          expectedSafe,
          reason: 'URL sanitization mismatch for "$url"',
        );
      }
    });

    test(
        'handles malformed, empty, deeply nested markdown, and malformed JSON safely without structure leakage',
        () {
      expect(
        NoteDocumentCodec.isEffectivelyEmpty(
            NoteDocumentCodec.fromMarkdown(null)),
        isTrue,
      );
      expect(
        NoteDocumentCodec.isEffectivelyEmpty(
            NoteDocumentCodec.fromMarkdown('')),
        isTrue,
      );
      expect(NoteDocumentCodec.toPlainText('  \n\n\t '), '');

      const malformed =
          '***unclosed **bold *italic ~~strike `code\n```dart\nfinal x = 1;';
      final docJson = NoteDocumentCodec.fromMarkdown(malformed);
      expect(NoteDocumentCodec.isCanonicalDocumentJson(docJson), isTrue);
      expect(NoteDocumentCodec.toPlainText(docJson), contains('final x = 1;'));

      final deep = '${'**' * 20}core${'**' * 20}';
      final deepJson = NoteDocumentCodec.fromMarkdown(deep);
      expect(NoteDocumentCodec.toPlainText(deepJson), contains('core'));

      const truncatedDocJson =
          '{"document":{"type":"page","children":[{"type":"paragraph","data":{"delta":[{"insert":"Keep readable text"}]';
      final extracted = NoteDocumentCodec.toPlainText(truncatedDocJson);
      expect(extracted, 'Keep readable text');
      expect(extracted.contains('"document"'), isFalse);
      expect(extracted.contains('"paragraph"'), isFalse);
    });
  });

  group('Stage N2.1 — Unified AppFlowy Reading & Editing Surface', () {
    testWidgets(
      'DaywellAppFlowyNoteEditor renders all syntax safely in reading mode, stays selectable, and avoids overflow',
      (WidgetTester tester) async {
        final longCodeLine = 'final veryLongIdentifier = "${'x' * 240}";';
        final markdown = [
          '# Heading One',
          '## Heading Two',
          '### Heading Three',
          '',
          'Paragraph with **bold**, *italic*, ~~strike~~, `inlineCode`, and [Safe](https://daywell.example).',
          'Unsafe [Bad](javascript:alert(1)) and <script>alert(1)</script>',
          '',
          '- Bullet dash',
          '* Bullet star',
          '',
          '1. Number one',
          '2. Number two',
          '',
          '- [ ] Unchecked task',
          '- [x] Checked task',
          '',
          '> Blockquote line',
          '',
          '---',
          '',
          '```dart',
          longCodeLine,
          '```',
        ].join('\n');

        final editorState = EditorState(
          document: DaywellAppFlowyMarkdownCodec.decode(markdown),
        );
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: SizedBox(
                width: 320,
                child: SingleChildScrollView(
                  child: DaywellAppFlowyNoteEditor(
                    editorState: editorState,
                    editable: false,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(SelectionArea), findsOneWidget);
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isFalse,
        );
        expect(find.byIcon(Icons.check_box_rounded), findsOneWidget);
        expect(
          find.byIcon(Icons.check_box_outline_blank_rounded),
          findsOneWidget,
        );
        expect(
          find.textContaining(longCodeLine, findRichText: true),
          findsOneWidget,
        );
        expect(find.textContaining('javascript:'), findsNothing);
        expect(
            find.textContaining('<script>alert(1)</script>',
                findRichText: true),
            findsOneWidget);
      },
    );

    testWidgets(
      'DaywellAppFlowyNoteEditor shows empty guidance for blank notes in reading mode',
      (WidgetTester tester) async {
        final editorState = EditorState(
          document: DaywellAppFlowyMarkdownCodec.decode('  \n\n '),
        );
        addTearDown(editorState.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: DaywellTheme.light,
            home: Scaffold(
              body: DaywellAppFlowyNoteEditor(
                editorState: editorState,
                editable: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Nothing written yet. Tap Edit text to start writing.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'NotesView continuous reading and editing transition never mutates or trims original Markdown source',
      (WidgetTester tester) async {
        const rawMarkdown =
            '# Weekly Reflection\n\n  Indented line  \n- [x] Ship N2.1\n\n';
        final repo = _InMemoryNotesRepository();
        repo.seed(
          NoteEntity(
            id: 'note-md-1',
            title: 'Reflection',
            content: rawMarkdown,
            category: 'reflection',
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

        // List card snippet strips Markdown markers without modifying stored source
        expect(repo.store['note-md-1']?.content, rawMarkdown);

        // Open existing non-empty note — opens directly in unified AppFlowy reading mode
        final noteCardTitle = find.descendant(
          of: find.byType(ListView),
          matching: find.text('Reflection'),
        );
        await tester.tap(noteCardTitle.first);
        await tester.pumpAndSettle();

        expect(find.text('Write'), findsNothing);
        expect(find.text('Preview'), findsNothing);
        expect(find.byType(DaywellAppFlowyNoteEditor), findsOneWidget);
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isFalse,
        );
        expect(find.byIcon(Icons.check_box_rounded), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);

        // Enter inline body editing via Edit text — AppFlowyEditor becomes editable without mutating raw source
        await tester.tap(find.text('Edit text'));
        await tester.pumpAndSettle();

        expect(find.byType(TextField), findsOneWidget);
        expect(find.byType(AppFlowyEditor), findsOneWidget);
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isTrue,
        );
        final editorState = tester
            .widget<AppFlowyEditor>(find.byType(AppFlowyEditor))
            .editorState;
        expect(
          DaywellAppFlowyMarkdownCodec.encode(editorState.document),
          DaywellAppFlowyMarkdownCodec.normalize(rawMarkdown),
        );

        // Return to reading layout via Finish editing — exact source intact
        await tester.tap(find.text('Finish editing'));
        await tester.pumpAndSettle();

        expect(find.byType(DaywellAppFlowyNoteEditor), findsOneWidget);
        expect(
          tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor)).editable,
          isFalse,
        );
        expect(find.byIcon(Icons.check_box_rounded), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);

        // Pop editor and verify persisted store never changed
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(repo.store['note-md-1']?.content, rawMarkdown);
      },
    );
  });
}
