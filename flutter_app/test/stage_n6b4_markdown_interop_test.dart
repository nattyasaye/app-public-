import 'dart:convert';
import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';

Map<String, dynamic> _loadExchangeCorpus() {
  const candidates = <String>[
    '../shared_foundation/fixtures/note_editor_interop_exchange_corpus.json',
    'shared_foundation/fixtures/note_editor_interop_exchange_corpus.json',
  ];
  for (final path in candidates) {
    final file = File(path);
    if (file.existsSync()) {
      return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    }
  }
  throw StateError(
    'Unable to locate shared_foundation/fixtures/note_editor_interop_exchange_corpus.json from ${Directory.current.path}',
  );
}

List<Node> _flattenNodes(List<Node> roots) {
  final out = <Node>[];
  void visit(Node node) {
    out.add(node);
    for (final child in node.children) {
      visit(child);
    }
  }

  for (final root in roots) {
    visit(root);
  }
  return out;
}

String _collectDocumentPlainText(Document document) {
  final buffer = StringBuffer();
  for (final node in _flattenNodes(document.root.children)) {
    final delta = node.delta;
    if (delta != null) {
      final text = delta.toPlainText();
      if (text.isNotEmpty) {
        if (buffer.isNotEmpty) {
          buffer.write('\n');
        }
        buffer.write(text);
      }
    }
  }
  return buffer.toString();
}

List<String> _collectInternalLinkTargets(Document document) {
  final targets = <String>[];
  for (final node in _flattenNodes(document.root.children)) {
    final delta = node.delta;
    if (delta == null) continue;
    for (final op in delta) {
      if (op is TextInsert) {
        const linkKey = DaywellAppFlowyMarkdownCodec.internalLinkAttributeKey;
        final target = op.attributes?[linkKey];
        if (target is String && target.isNotEmpty) {
          targets.add(target);
        }
      }
    }
  }
  return targets;
}

List<Map<String, String>> _collectExternalLinks(Document document) {
  final links = <Map<String, String>>[];
  for (final node in _flattenNodes(document.root.children)) {
    final delta = node.delta;
    if (delta == null) continue;
    for (final op in delta) {
      if (op is TextInsert) {
        final href = op.attributes?[BuiltInAttributeKey.href];
        if (href is String && href.isNotEmpty) {
          links.add(<String, String>{
            'label': op.text,
            'url': href,
          });
        }
      }
    }
  }
  return links;
}

List<Map<String, Object?>> _snapshotNodes(List<Node> nodes) {
  return nodes.map((Node node) {
    final normalizedAttrs = <String, Object?>{};
    for (final entry in node.attributes.entries) {
      if (entry.key == blockComponentDelta) {
        normalizedAttrs[entry.key] = node.delta?.toJson();
      } else {
        normalizedAttrs[entry.key] = entry.value;
      }
    }
    return <String, Object?>{
      'type': node.type,
      'attributes': normalizedAttrs,
      'children': _snapshotNodes(node.children),
    };
  }).toList();
}

void _assertDocumentMatchesScenario(
  Document document,
  String encodedMarkdown,
  Map<String, dynamic> scenario,
  String label,
) {
  final id = scenario['id'] as String;
  final plainText = _collectDocumentPlainText(document);
  final expectedSubstrings =
      (scenario['expectedPlainTextSubstrings'] as List<dynamic>).cast<String>();
  for (final expected in expectedSubstrings) {
    expect(
      plainText,
      contains(expected),
      reason: '[$label] Missing plain text "$expected" for $id',
    );
  }

  final expectedInternalLinks =
      (scenario['expectedInternalLinks'] as List<dynamic>).cast<String>();
  expect(
    _collectInternalLinkTargets(document),
    expectedInternalLinks,
    reason: '[$label] Internal link targets mismatch for $id',
  );
  for (final target in expectedInternalLinks) {
    expect(
      encodedMarkdown,
      contains('[[$target]]'),
      reason: '[$label] Missing unescaped [[$target]] for $id',
    );
    expect(
      encodedMarkdown,
      isNot(contains(r'\[\[')),
      reason: '[$label] Wiki link unexpectedly escaped for $id',
    );
  }

  // Internal wiki links must never carry external href or inline code attributes.
  for (final node in _flattenNodes(document.root.children)) {
    final delta = node.delta;
    if (delta == null) continue;
    for (final op in delta) {
      const linkKey = DaywellAppFlowyMarkdownCodec.internalLinkAttributeKey;
      if (op is TextInsert && op.attributes?[linkKey] != null) {
        expect(
          op.attributes?[BuiltInAttributeKey.href],
          isNull,
          reason: '[$label] Internal link must not set href for $id',
        );
        expect(
          op.attributes?[BuiltInAttributeKey.code],
          isNull,
          reason: '[$label] Internal link must not set code for $id',
        );
      }
    }
  }

  final expectedExternalLinks =
      (scenario['expectedExternalLinks'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .map(
            (Map<String, dynamic> e) => <String, String>{
              'label': e['label'] as String,
              'url': e['url'] as String,
            },
          )
          .toList();
  expect(
    _collectExternalLinks(document),
    expectedExternalLinks,
    reason: '[$label] External links mismatch for $id',
  );

  final expectedChecklistStates =
      (scenario['expectedChecklistStates'] as List<dynamic>).cast<bool>();
  final actualChecklistStates = _flattenNodes(document.root.children)
      .where((Node n) => n.type == TodoListBlockKeys.type)
      .map((Node n) => n.attributes[TodoListBlockKeys.checked] == true)
      .toList();
  expect(
    actualChecklistStates,
    expectedChecklistStates,
    reason: '[$label] Checklist state mismatch for $id',
  );

  final expectedHeadingLevels =
      (scenario['expectedHeadingLevels'] as List<dynamic>).cast<int>();
  final actualHeadingLevels = _flattenNodes(document.root.children)
      .where((Node n) => n.type == HeadingBlockKeys.type)
      .map((Node n) => n.attributes[HeadingBlockKeys.level] as int)
      .toList();
  expect(
    actualHeadingLevels,
    expectedHeadingLevels,
    reason: '[$label] Heading levels mismatch for $id',
  );

  if (scenario['requiresQuote'] == true) {
    expect(
      _flattenNodes(document.root.children)
          .any((Node n) => n.type == QuoteBlockKeys.type),
      isTrue,
      reason: '[$label] Missing quote block for $id',
    );
  }
  if (scenario['requiresDivider'] == true) {
    expect(
      _flattenNodes(document.root.children)
          .any((Node n) => n.type == DividerBlockKeys.type),
      isTrue,
      reason: '[$label] Missing divider block for $id',
    );
  }
  if (scenario['requiresUnderline'] == true) {
    final hasUnderline = _flattenNodes(document.root.children).any((Node n) {
      final delta = n.delta;
      if (delta == null) return false;
      for (final op in delta) {
        if (op is TextInsert &&
            op.attributes?[BuiltInAttributeKey.underline] == true) {
          return true;
        }
      }
      return false;
    });
    expect(hasUnderline, isTrue, reason: '[$label] Missing underline for $id');
    expect(encodedMarkdown, contains('<u>'));
  }

  if (scenario['requiresTable'] == true) {
    final tableNode = _flattenNodes(document.root.children).firstWhere(
      (Node n) => n.type == TableBlockKeys.type,
    );
    final expectedHeaders =
        (scenario['expectedTableHeaders'] as List<dynamic>).cast<String>();
    final expectedRows = (scenario['expectedTableRows'] as List<dynamic>)
        .map((dynamic r) => (r as List<dynamic>).cast<String>())
        .toList();
    expect(
      tableNode.attributes[TableBlockKeys.colsLen],
      expectedHeaders.length,
      reason: '[$label] Table colsLen mismatch for $id',
    );
    expect(
      tableNode.attributes[TableBlockKeys.rowsLen],
      1 + expectedRows.length,
      reason: '[$label] Table rowsLen mismatch for $id',
    );
  }

  if (scenario['requiresCodeBlock'] == true) {
    final expectedCodes = (scenario['expectedCodeBlocks'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final actualCodes = _flattenNodes(document.root.children)
        .where(
          (Node n) => n.type == DaywellAppFlowyMarkdownCodec.codeBlockType,
        )
        .map(
          (Node n) => <String, String>{
            'language': (n.attributes['language'] as String?) ?? '',
            'code': n.delta?.toPlainText() ?? '',
          },
        )
        .toList();
    expect(
      actualCodes,
      expectedCodes,
      reason: '[$label] Code block mismatch for $id',
    );
  }
}

void main() {
  final corpusPayload = _loadExchangeCorpus();
  final rawScenarios = corpusPayload['scenarios'] as List<dynamic>;
  final scenarios = rawScenarios.cast<Map<String, dynamic>>();

  group(
      'Stage N6B.4 — Flutter <-> Web Markdown Interoperability (Flutter Side)',
      () {
    test(
        '1. Verifies Flutter canonical Markdown matches shared exchange corpus',
        () {
      expect(scenarios.length, 12);

      for (final scenario in scenarios) {
        final id = scenario['id'] as String;
        final source = scenario['sourceMarkdown'] as String;
        final expectedFlutter = scenario['flutterCanonicalMarkdown'] as String;

        final doc = DaywellAppFlowyMarkdownCodec.decode(source);
        final actualFlutter = DaywellAppFlowyMarkdownCodec.encode(doc);

        expect(
          actualFlutter,
          expectedFlutter,
          reason: 'Flutter canonical Markdown mismatch for $id',
        );
        _assertDocumentMatchesScenario(
          doc,
          actualFlutter,
          scenario,
          'Flutter->Flutter corpus check',
        );
      }
    });

    test(
        '2. Direction B (Web -> Flutter) & repeated convergence: Flutter decodes TipTap Markdown without loss and converges cleanly',
        () {
      for (final scenario in scenarios) {
        final id = scenario['id'] as String;
        final webMd = scenario['webSerializedMarkdown'] as String;
        final expectedFlutterMd =
            scenario['flutterCanonicalMarkdown'] as String;

        final docFromWeb1 = DaywellAppFlowyMarkdownCodec.decode(webMd);
        final flutterFromWebMd1 =
            DaywellAppFlowyMarkdownCodec.encode(docFromWeb1);

        _assertDocumentMatchesScenario(
          docFromWeb1,
          flutterFromWebMd1,
          scenario,
          'Web->Flutter',
        );

        // Web -> Flutter output must converge to Flutter's canonical Markdown
        // and identical AppFlowy Document AST across repeated exchange hops.
        expect(
          flutterFromWebMd1,
          expectedFlutterMd,
          reason: 'Web->Flutter did not converge cleanly for $id',
        );

        var currentMd = flutterFromWebMd1;
        final baselineSnapshot = _snapshotNodes(docFromWeb1.root.children);
        for (var hop = 0; hop < 3; hop++) {
          final nextDoc = DaywellAppFlowyMarkdownCodec.decode(
            hop.isEven ? currentMd : webMd,
          );
          final nextMd = DaywellAppFlowyMarkdownCodec.encode(nextDoc);
          expect(
            nextMd,
            flutterFromWebMd1,
            reason:
                'Repeated Web<->Flutter exchange drifted at hop $hop for $id',
          );
          expect(
            _snapshotNodes(nextDoc.root.children),
            baselineSnapshot,
            reason: 'AppFlowy AST drifted at hop $hop for $id',
          );
          currentMd = nextMd;
        }
      }
    });

    test(
        '3. Regression tests for N6B.4 fixes: loose checklists, 10.+ ordered list indentation, and prose HTML entities',
        () {
      // Regression 1: Loose checklist emitted by Web TipTap (`- [x] Done\n\n- [ ] Open`)
      const looseChecklist = '- [x] Done item\n\n- [ ] Open item';
      final looseDoc = DaywellAppFlowyMarkdownCodec.decode(looseChecklist);
      final todos = _flattenNodes(looseDoc.root.children)
          .where((Node n) => n.type == TodoListBlockKeys.type)
          .toList();
      expect(todos.length, 2);
      expect(todos[0].attributes[TodoListBlockKeys.checked], isTrue);
      expect(todos[0].delta?.toPlainText(), 'Done item');
      expect(todos[1].attributes[TodoListBlockKeys.checked], isFalse);
      expect(todos[1].delta?.toPlainText(), 'Open item');

      // Regression 2: 2-digit ordered list nested indentation (`10. ` -> 4 spaces)
      const orderedTen =
          '10. Tenth item\n    1. Nested item\n11. Eleventh item';
      final orderedDoc = DaywellAppFlowyMarkdownCodec.decode(orderedTen);
      expect(orderedDoc.root.children.length, 2);
      expect(orderedDoc.root.children[0].children.length, 1);
      expect(
        DaywellAppFlowyMarkdownCodec.encode(orderedDoc),
        orderedTen,
      );

      // Regression 3: HTML entities emitted by TipTap in prose/links/underline
      // while inline code keeps literal entity syntax untouched.
      const webEntities =
          'Compare a &lt; b and c &gt; d with AT&amp;T, <u>x &lt; y</u>, [A &lt; B](https://example.org), and `&lt;raw&gt;`.';
      final entityDoc = DaywellAppFlowyMarkdownCodec.decode(webEntities);
      final delta = entityDoc.root.children.single.delta!;
      final ops = delta.whereType<TextInsert>().toList();
      final fullPlain = delta.toPlainText();
      expect(
        fullPlain,
        'Compare a < b and c > d with AT&T, x < y, A < B, and &lt;raw&gt;.',
      );
      final codeOp = ops.firstWhere(
        (TextInsert op) => op.attributes?[BuiltInAttributeKey.code] == true,
      );
      expect(codeOp.text, '&lt;raw&gt;');

      // Regression 4: Multi-table Web payload (header-only + piped/empty cells)
      final multiTableScenario = scenarios.firstWhere(
        (Map<String, dynamic> s) =>
            s['id'] == 'tables_with_pipes_empty_cells_and_links',
      );
      final multiTableDoc = DaywellAppFlowyMarkdownCodec.decode(
        multiTableScenario['webSerializedMarkdown'] as String,
      );
      final tables = multiTableDoc.root.children
          .where((Node n) => n.type == TableBlockKeys.type)
          .toList();
      expect(tables.length, 2);
      expect(tables[0].attributes[TableBlockKeys.colsLen], 2);
      expect(tables[0].attributes[TableBlockKeys.rowsLen], 1);
      expect(tables[1].attributes[TableBlockKeys.colsLen], 3);
      expect(tables[1].attributes[TableBlockKeys.rowsLen], 3);
    });
  });
}
