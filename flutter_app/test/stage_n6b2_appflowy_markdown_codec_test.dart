import 'dart:convert';
import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/ui/widgets/notes/appflowy_markdown_codec.dart';

Map<String, dynamic> _loadInteropFixtures() {
  const candidates = <String>[
    '../shared_foundation/fixtures/note_editor_interop_fixtures.json',
    'shared_foundation/fixtures/note_editor_interop_fixtures.json',
  ];
  for (final path in candidates) {
    final file = File(path);
    if (file.existsSync()) {
      return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    }
  }
  throw StateError(
    'Unable to locate shared_foundation/fixtures/note_editor_interop_fixtures.json from ${Directory.current.path}',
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
        const key = DaywellAppFlowyMarkdownCodec.internalLinkAttributeKey;
        final target = op.attributes?[key];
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

void main() {
  final interopPayload = _loadInteropFixtures();
  final rawFixtures = interopPayload['fixtures'] as List<dynamic>;
  final fixtures = rawFixtures.cast<Map<String, dynamic>>();

  group('Stage N6B.2 — AppFlowy Markdown Codec', () {
    test(
        'decodes, preserves semantics, and round-trips all shared N6B fixtures',
        () {
      expect(fixtures, isNotEmpty);

      for (final fixture in fixtures) {
        final id = fixture['id'] as String;
        final markdown = fixture['markdown'] as String;
        final doc1 = DaywellAppFlowyMarkdownCodec.decode(markdown);
        final roundTripped1 = DaywellAppFlowyMarkdownCodec.encode(doc1);
        final doc2 = DaywellAppFlowyMarkdownCodec.decode(roundTripped1);
        final roundTripped2 = DaywellAppFlowyMarkdownCodec.encode(doc2);

        // Idempotence: repeated conversions do not drift.
        expect(
          roundTripped2,
          roundTripped1,
          reason: 'Idempotence failed for $id',
        );
        expect(
          _snapshotNodes(doc2.root.children),
          _snapshotNodes(doc1.root.children),
          reason: 'Document structure drifted on round-trip for $id',
        );

        final plainText = _collectDocumentPlainText(doc1);
        final expectedSubstrings =
            (fixture['expectedPlainTextSubstrings'] as List<dynamic>)
                .cast<String>();
        for (final expected in expectedSubstrings) {
          expect(
            plainText,
            contains(expected),
            reason: 'Missing plain text "$expected" for $id',
          );
        }

        final expectedInternalLinks =
            (fixture['expectedInternalLinks'] as List<dynamic>).cast<String>();
        expect(
          _collectInternalLinkTargets(doc1),
          expectedInternalLinks,
          reason: 'Internal link targets mismatch for $id',
        );
        for (final target in expectedInternalLinks) {
          expect(
            roundTripped1,
            contains('[[$target]]'),
            reason: 'Unescaped wiki link [[$target]] missing for $id',
          );
          expect(
            roundTripped1,
            isNot(contains(r'\[\[')),
            reason: 'Wiki link was unexpectedly escaped for $id',
          );
        }

        final expectedExternalLinks =
            (fixture['expectedExternalLinks'] as List<dynamic>)
                .cast<Map<String, dynamic>>()
                .map(
                  (Map<String, dynamic> e) => <String, String>{
                    'label': e['label'] as String,
                    'url': e['url'] as String,
                  },
                )
                .toList();
        expect(
          _collectExternalLinks(doc1),
          expectedExternalLinks,
          reason: 'External links mismatch for $id',
        );

        final expectedChecklistStates =
            (fixture['expectedChecklistStates'] as List<dynamic>).cast<bool>();
        final actualChecklistStates = _flattenNodes(doc1.root.children)
            .where((Node n) => n.type == TodoListBlockKeys.type)
            .map((Node n) => n.attributes[TodoListBlockKeys.checked] == true)
            .toList();
        expect(
          actualChecklistStates,
          expectedChecklistStates,
          reason: 'Checklist state mismatch for $id',
        );

        final expectedHeadingLevels =
            (fixture['expectedHeadingLevels'] as List<dynamic>).cast<int>();
        final actualHeadingLevels = _flattenNodes(doc1.root.children)
            .where((Node n) => n.type == HeadingBlockKeys.type)
            .map((Node n) => n.attributes[HeadingBlockKeys.level] as int)
            .toList();
        expect(
          actualHeadingLevels,
          expectedHeadingLevels,
          reason: 'Heading level mismatch for $id',
        );

        if (fixture['requiresTable'] == true) {
          final tableNode = doc1.root.children.firstWhere(
            (Node n) => n.type == TableBlockKeys.type,
          );
          final expectedHeaders =
              (fixture['expectedTableHeaders'] as List<dynamic>).cast<String>();
          final expectedRows =
              (fixture['expectedTableRows'] as List<dynamic>)
                  .map((dynamic row) => (row as List<dynamic>).cast<String>())
                  .toList();
          expect(
            tableNode.attributes[TableBlockKeys.colsLen],
            expectedHeaders.length,
            reason: 'Table colsLen mismatch for $id',
          );
          expect(
            tableNode.attributes[TableBlockKeys.rowsLen],
            1 + expectedRows.length,
            reason: 'Table rowsLen mismatch for $id',
          );
        }

        if (fixture['requiresCodeBlock'] == true) {
          final expectedCodes =
              (fixture['expectedCodeBlocks'] as List<dynamic>)
                  .cast<Map<String, dynamic>>();
          const codeType = DaywellAppFlowyMarkdownCodec.codeBlockType;
          final actualCodes = _flattenNodes(doc1.root.children)
              .where((Node n) => n.type == codeType)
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
            reason: 'Code block mismatch for $id',
          );
        }
      }
    });

    test(
        'preserves every supported Markdown structure individually and across 4 round-trips',
        () {
      const source = '''
# Heading 1

## Heading 2

### Heading 3

Paragraph with **bold**, *italic*, ***both***, <u>underlined</u>, ~~strikethrough~~, `inline_code`, and [Daywell](https://daywell.example/path).

First line
Second line

- Bullet A
  - Nested bullet B
- Bullet C

1. Step one
2. Step two
   1. Sub step

- [ ] Unchecked item
- [x] Checked item

> Quoted line one
> Quoted line two

---

| Col A | Col B |
| --- | --- |
| Alpha | Beta |

```dart
final greeting = 'ሰላም ዓለም';
```

See [[Weekly Plan]] and **[[Sprint Goals]]**.
''';

      var current = source;
      String? firstNormalized;
      List<Map<String, Object?>>? firstDocSnapshot;

      for (var i = 0; i < 4; i++) {
        final doc = DaywellAppFlowyMarkdownCodec.decode(current);
        final encoded = DaywellAppFlowyMarkdownCodec.encode(doc);
        if (i == 0) {
          firstNormalized = encoded;
          firstDocSnapshot = _snapshotNodes(doc.root.children);
        } else {
          expect(encoded, firstNormalized, reason: 'Round-trip #$i drifted');
          expect(
            _snapshotNodes(doc.root.children),
            firstDocSnapshot,
            reason: 'Document tree drifted on round-trip #$i',
          );
        }
        current = encoded;
      }

      expect(firstNormalized, contains('# Heading 1'));
      expect(firstNormalized, contains('## Heading 2'));
      expect(firstNormalized, contains('### Heading 3'));
      expect(firstNormalized, contains('**bold**'));
      expect(firstNormalized, contains('*italic*'));
      expect(firstNormalized, contains('***both***'));
      expect(firstNormalized, contains('<u>underlined</u>'));
      expect(firstNormalized, contains('~~strikethrough~~'));
      expect(firstNormalized, contains('`inline_code`'));
      expect(
        firstNormalized,
        contains('[Daywell](https://daywell.example/path)'),
      );
      expect(firstNormalized, contains('- [ ] Unchecked item'));
      expect(firstNormalized, contains('- [x] Checked item'));
      expect(firstNormalized, contains('> Quoted line one\n> Quoted line two'));
      expect(firstNormalized, contains('---'));
      expect(firstNormalized, contains('| Col A | Col B |'));
      expect(firstNormalized, contains("final greeting = 'ሰላም ዓለም';"));
      expect(firstNormalized, contains('[[Weekly Plan]]'));
      expect(firstNormalized, contains('**[[Sprint Goals]]**'));
    });

    test(
        'keeps [[Note Title]] identifiable as Daywell link (never plain text or href) and ignores code tokens',
        () {
      const markdown =
          'Link [[የቤተሰብ በጀት]], bold **[[Q4 Goals]]**, external [Site](https://example.org), inline `` `[[NotALink]]` `` and `[[Literal]]`.';

      final doc = DaywellAppFlowyMarkdownCodec.decode(markdown);
      final p = doc.root.children.single;
      final ops = p.delta!.whereType<TextInsert>().toList();

      const linkKey = DaywellAppFlowyMarkdownCodec.internalLinkAttributeKey;
      final internalOps = ops.where(
        (TextInsert op) => op.attributes?[linkKey] != null,
      );
      expect(internalOps.length, 2);
      expect(
        internalOps
            .map(
              (TextInsert op) => op.attributes![
                  DaywellAppFlowyMarkdownCodec.internalLinkAttributeKey],
            )
            .toList(),
        <String>['የቤተሰብ በጀት', 'Q4 Goals'],
      );

      for (final op in internalOps) {
        expect(op.attributes![BuiltInAttributeKey.href], isNull);
      }

      final boldInternal = internalOps.last;
      expect(boldInternal.attributes![BuiltInAttributeKey.bold], isTrue);

      final codeOps = ops.where(
        (TextInsert op) => op.attributes?[BuiltInAttributeKey.code] == true,
      );
      expect(codeOps, isNotEmpty);
      for (final op in codeOps) {
        expect(
          op.attributes![DaywellAppFlowyMarkdownCodec.internalLinkAttributeKey],
          isNull,
        );
      }

      final encoded = DaywellAppFlowyMarkdownCodec.encode(doc);
      expect(encoded, contains('[[የቤተሰብ በጀት]]'));
      expect(encoded, contains('**[[Q4 Goals]]**'));
      expect(encoded, contains('[Site](https://example.org)'));
      expect(encoded, contains('`[[Literal]]`'));
    });

    test(
        'handles checklists (* [X], - [ ], nested) and preserves state across round-trips',
        () {
      const markdown = '''
* [X] Uppercase checked item
- [ ] Unchecked parent
  - [x] Nested checked child
''';
      final doc1 = DaywellAppFlowyMarkdownCodec.decode(markdown);
      final todos = _flattenNodes(doc1.root.children)
          .where((Node n) => n.type == TodoListBlockKeys.type)
          .toList();
      expect(todos.length, 3);
      expect(todos[0].attributes[TodoListBlockKeys.checked], isTrue);
      expect(todos[1].attributes[TodoListBlockKeys.checked], isFalse);
      expect(todos[2].attributes[TodoListBlockKeys.checked], isTrue);

      final out = DaywellAppFlowyMarkdownCodec.encode(doc1);
      expect(out, contains('- [x] Uppercase checked item'));
      expect(out, contains('- [ ] Unchecked parent'));
      expect(out, contains('  - [x] Nested checked child'));

      final doc2 = DaywellAppFlowyMarkdownCodec.decode(out);
      expect(
        _snapshotNodes(doc2.root.children),
        _snapshotNodes(doc1.root.children),
      );
    });

    test(
        'handles code backtick edges, GFM table pipes, and header-only tables safely',
        () {
      const markdown = '''
Inline ``a ` b`` and ``` ``nested`` ```.

````markdown
```dart
final x = 1;
```
````

| Key | Value |
| --- | --- |

| Expr | Meaning |
| --- | --- |
| `a\\|b` | Pipe A\\|B |
''';

      final doc1 = DaywellAppFlowyMarkdownCodec.decode(markdown);
      final encoded1 = DaywellAppFlowyMarkdownCodec.encode(doc1);
      final doc2 = DaywellAppFlowyMarkdownCodec.decode(encoded1);
      final encoded2 = DaywellAppFlowyMarkdownCodec.encode(doc2);

      expect(encoded2, encoded1);
      expect(
        _snapshotNodes(doc2.root.children),
        _snapshotNodes(doc1.root.children),
      );

      final tables = doc1.root.children
          .where((Node n) => n.type == TableBlockKeys.type)
          .toList();
      expect(tables.length, 2);
      expect(tables[0].attributes[TableBlockKeys.rowsLen], 1);
      expect(tables[1].attributes[TableBlockKeys.rowsLen], 2);
    });

    test(
        'handles empty, whitespace, Amharic/Ge\'ez, and malformed/unsupported inputs safely',
        () {
      for (final blank in <String>['', '   ', '\n\n\t\r\n']) {
        final doc = DaywellAppFlowyMarkdownCodec.decode(blank);
        expect(doc.root.children, isNotEmpty);
        expect(DaywellAppFlowyMarkdownCodec.encode(doc), '');
      }

      const malformed = '''
#### Heading Four Clamped
###### Heading Six Clamped

Unclosed **bold *italic ~~strike `code [[broken and [[]]

![Alt text only](https://example.org/image.png)

```python
unclosed_code = "ሰላም"
''';
      final doc = DaywellAppFlowyMarkdownCodec.decode(malformed);
      final headings = doc.root.children
          .where((Node n) => n.type == HeadingBlockKeys.type)
          .toList();
      expect(headings.length, 2);
      expect(headings[0].attributes[HeadingBlockKeys.level], 3);
      expect(headings[1].attributes[HeadingBlockKeys.level], 3);

      final encoded = DaywellAppFlowyMarkdownCodec.encode(doc);
      expect(encoded, contains('### Heading Four Clamped'));
      expect(encoded, contains('Alt text only'));
      expect(encoded, contains('unclosed_code = "ሰላም"'));
      expect(encoded, isNot(contains('![Alt text only]')));
      expect(DaywellAppFlowyMarkdownCodec.normalize(encoded), encoded);
    });
  });
}
