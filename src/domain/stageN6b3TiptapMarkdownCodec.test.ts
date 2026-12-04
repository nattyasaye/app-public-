import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { getSchema, type Editor, type JSONContent } from '@tiptap/core';
import {
  createDaywellTipTapExtensions,
  createDaywellTipTapMarkdownManager,
  DAYWELL_TIPTAP_MARKDOWN_CAPABILITIES,
  DaywellInternalLink,
  extractDaywellInternalLinksFromTipTapDoc,
  normalizeDaywellMarkdownWithTipTap,
  parseMarkdownToTipTapDoc,
  serializeTipTapDocToMarkdown,
  serializeTipTapEditorToMarkdown,
} from '../components/notes/tiptapMarkdownCodec';

interface InteropExternalLink {
  label: string;
  url: string;
}

interface InteropCodeBlock {
  language: string;
  code: string;
}

interface InteropFixture {
  id: string;
  description: string;
  markdown: string;
  expectedPlainTextSubstrings: string[];
  expectedInternalLinks: string[];
  expectedExternalLinks: InteropExternalLink[];
  expectedChecklistStates: boolean[];
  expectedHeadingLevels: number[];
  requiresTable: boolean;
  expectedTableHeaders?: string[];
  expectedTableRows?: string[][];
  requiresCodeBlock: boolean;
  expectedCodeBlocks?: InteropCodeBlock[];
  requiresQuote: boolean;
  requiresDivider: boolean;
  requiresUnderline: boolean;
}

const REPO_ROOT = process.cwd();

function loadInteropFixtures(): InteropFixture[] {
  const fixturePath = path.join(
    REPO_ROOT,
    'shared_foundation',
    'fixtures',
    'note_editor_interop_fixtures.json'
  );
  const parsed = JSON.parse(fs.readFileSync(fixturePath, 'utf8')) as {
    fixtures: InteropFixture[];
  };
  return parsed.fixtures;
}

function flattenNodes(root: JSONContent | undefined): JSONContent[] {
  if (!root) return [];
  const out: JSONContent[] = [root];
  if (Array.isArray(root.content)) {
    for (const child of root.content) {
      out.push(...flattenNodes(child));
    }
  }
  return out;
}

function collectNodePlainText(node: JSONContent | undefined): string {
  if (!node) return '';
  if (node.type === 'text') {
    return node.text ?? '';
  }
  if (node.type === 'hardBreak') {
    return '\n';
  }
  if (!Array.isArray(node.content)) {
    return '';
  }
  return node.content.map((child) => collectNodePlainText(child)).join('');
}

function collectDocPlainText(doc: JSONContent): string {
  if (!Array.isArray(doc.content)) return '';
  return doc.content.map((child) => collectNodePlainText(child)).join('\n');
}

function collectExternalLinks(doc: JSONContent): InteropExternalLink[] {
  const links: InteropExternalLink[] = [];
  for (const node of flattenNodes(doc)) {
    if (node.type !== 'text' || !Array.isArray(node.marks)) continue;
    const linkMark = node.marks.find((m) => m.type === 'link');
    if (linkMark && typeof linkMark.attrs?.href === 'string') {
      links.push({
        label: node.text ?? '',
        url: linkMark.attrs.href,
      });
    }
  }
  return links;
}

function collectTableData(tableNode: JSONContent): {
  headers: string[];
  rows: string[][];
} {
  const tableRows = (tableNode.content ?? []).filter((n) => n.type === 'tableRow');
  const headers: string[] = [];
  const rows: string[][] = [];

  for (const row of tableRows) {
    const cells = row.content ?? [];
    const isHeaderRow =
      cells.length > 0 && cells.every((cell) => cell.type === 'tableHeader');
    const cellTexts = cells.map((cell) =>
      (cell.content ?? []).map((p) => collectNodePlainText(p)).join('\n').trim()
    );
    if (isHeaderRow && headers.length === 0) {
      headers.push(...cellTexts);
    } else {
      rows.push(cellTexts);
    }
  }

  return { headers, rows };
}

describe('Stage N6B.3 — Web TipTap v3 Markdown Codec', () => {
  it('1. Decodes, preserves semantics, and round-trips every shared N6B fixture', () => {
    const fixtures = loadInteropFixtures();
    assert.ok(fixtures.length >= 6);

    const manager = createDaywellTipTapMarkdownManager();

    for (const fixture of fixtures) {
      const doc1 = parseMarkdownToTipTapDoc(fixture.markdown, manager);
      const md1 = serializeTipTapDocToMarkdown(doc1, manager);
      const doc2 = parseMarkdownToTipTapDoc(md1, manager);
      const md2 = serializeTipTapDocToMarkdown(doc2, manager);

      assert.equal(
        md2,
        md1,
        `Round-trip M->D->M->D drifted for fixture "${fixture.id}"`
      );
      assert.deepEqual(
        doc2,
        doc1,
        `TipTap JSONContent AST drifted for fixture "${fixture.id}"`
      );

      const plainText = collectDocPlainText(doc1);
      for (const substring of fixture.expectedPlainTextSubstrings) {
        assert.ok(
          plainText.includes(substring),
          `Missing expected plain text "${substring}" in fixture "${fixture.id}"`
        );
      }

      const internalLinks = extractDaywellInternalLinksFromTipTapDoc(doc1);
      assert.deepEqual(
        internalLinks,
        fixture.expectedInternalLinks,
        `Internal links mismatch for fixture "${fixture.id}"`
      );
      for (const target of fixture.expectedInternalLinks) {
        assert.ok(
          md1.includes(`[[${target}]]`),
          `Serialized markdown missing unescaped [[${target}]] for "${fixture.id}"`
        );
        assert.equal(
          md1.includes('\\[\\['),
          false,
          `Serialized markdown unexpectedly escaped wiki link for "${fixture.id}"`
        );
      }

      assert.deepEqual(
        collectExternalLinks(doc1),
        fixture.expectedExternalLinks,
        `External links mismatch for fixture "${fixture.id}"`
      );

      const checklistStates = flattenNodes(doc1)
        .filter((n) => n.type === 'taskItem')
        .map((n) => Boolean(n.attrs?.checked));
      assert.deepEqual(
        checklistStates,
        fixture.expectedChecklistStates,
        `Checklist states mismatch for fixture "${fixture.id}"`
      );

      const headingLevels = flattenNodes(doc1)
        .filter((n) => n.type === 'heading')
        .map((n) => Number(n.attrs?.level));
      assert.deepEqual(
        headingLevels,
        fixture.expectedHeadingLevels,
        `Heading levels mismatch for fixture "${fixture.id}"`
      );

      if (fixture.requiresQuote) {
        assert.ok(
          flattenNodes(doc1).some((n) => n.type === 'blockquote'),
          `Missing blockquote in fixture "${fixture.id}"`
        );
      }
      if (fixture.requiresDivider) {
        assert.ok(
          flattenNodes(doc1).some((n) => n.type === 'horizontalRule'),
          `Missing horizontalRule in fixture "${fixture.id}"`
        );
      }
      if (fixture.requiresUnderline) {
        assert.ok(
          flattenNodes(doc1).some(
            (n) =>
              n.type === 'text' &&
              Array.isArray(n.marks) &&
              n.marks.some((m) => m.type === 'underline')
          ),
          `Missing underline mark in fixture "${fixture.id}"`
        );
        assert.ok(
          md1.includes('<u>'),
          `Missing canonical <u> underline tag in fixture "${fixture.id}"`
        );
      }

      if (fixture.requiresTable) {
        const tableNode = flattenNodes(doc1).find((n) => n.type === 'table');
        assert.ok(tableNode, `Missing table node in fixture "${fixture.id}"`);
        const tableData = collectTableData(tableNode);
        assert.deepEqual(
          tableData.headers,
          fixture.expectedTableHeaders ?? [],
          `Table headers mismatch in fixture "${fixture.id}"`
        );
        assert.deepEqual(
          tableData.rows,
          fixture.expectedTableRows ?? [],
          `Table rows mismatch in fixture "${fixture.id}"`
        );
      }

      if (fixture.requiresCodeBlock) {
        const codeBlocks = flattenNodes(doc1)
          .filter((n) => n.type === 'codeBlock')
          .map((n) => ({
            language: typeof n.attrs?.language === 'string' ? n.attrs.language : '',
            code: collectNodePlainText(n),
          }));
        assert.deepEqual(
          codeBlocks,
          fixture.expectedCodeBlocks ?? [],
          `Code blocks mismatch in fixture "${fixture.id}"`
        );
      }
    }
  });

  it('2. Preserves every supported Markdown structure across 4 consecutive round-trips', () => {
    const source = [
      '# Heading 1',
      '',
      '## Heading 2',
      '',
      '### Heading 3',
      '',
      'Paragraph with **bold**, *italic*, ***both***, <u>underlined</u>, ~~strikethrough~~, `inline_code`, and [Daywell](https://daywell.example/path).',
      '',
      'First line  ',
      'Second line',
      '',
      '- Bullet A',
      '  - Nested bullet B',
      '- Bullet C',
      '',
      '1. Step one',
      '2. Step two',
      '   1. Sub step',
      '',
      '- [ ] Unchecked item',
      '- [x] Checked item',
      '',
      '> Quoted line one',
      '> Quoted line two',
      '',
      '---',
      '',
      '| Col A | Col B |',
      '| --- | --- |',
      '| Alpha | Beta |',
      '',
      '```dart',
      "final greeting = 'ሰላም ዓለም';",
      '```',
      '',
      'See [[Weekly Plan]] and **[[Sprint Goals]]**.',
    ].join('\n');

    const manager = createDaywellTipTapMarkdownManager();
    let current = source;
    let firstMarkdown = '';
    let firstDoc: JSONContent | null = null;

    for (let i = 0; i < 4; i += 1) {
      const doc = parseMarkdownToTipTapDoc(current, manager);
      const serialized = serializeTipTapDocToMarkdown(doc, manager);
      if (i === 0) {
        firstMarkdown = serialized;
        firstDoc = doc;
      } else {
        assert.equal(serialized, firstMarkdown, `Markdown drifted on cycle ${i}`);
        assert.deepEqual(doc, firstDoc, `AST drifted on cycle ${i}`);
      }
      current = serialized;
    }

    assert.ok(firstMarkdown.includes('# Heading 1'));
    assert.ok(firstMarkdown.includes('## Heading 2'));
    assert.ok(firstMarkdown.includes('### Heading 3'));
    assert.ok(firstMarkdown.includes('**bold**'));
    assert.ok(firstMarkdown.includes('*italic*'));
    assert.ok(firstMarkdown.includes('***both***'));
    assert.ok(firstMarkdown.includes('<u>underlined</u>'));
    assert.ok(firstMarkdown.includes('~~strikethrough~~'));
    assert.ok(firstMarkdown.includes('`inline_code`'));
    assert.ok(firstMarkdown.includes('[Daywell](https://daywell.example/path)'));
    assert.ok(firstMarkdown.includes('First line  \nSecond line'));
    assert.ok(firstMarkdown.includes('- Bullet A\n  - Nested bullet B\n- Bullet C'));
    assert.ok(firstMarkdown.includes('1. Step one\n2. Step two\n   1. Sub step'));
    assert.ok(firstMarkdown.includes('- [ ] Unchecked item'));
    assert.ok(firstMarkdown.includes('- [x] Checked item'));
    assert.ok(firstMarkdown.includes('> Quoted line one\n> Quoted line two'));
    assert.ok(firstMarkdown.includes('---'));
    assert.ok(firstMarkdown.includes('| Col A | Col B |'));
    assert.ok(firstMarkdown.includes("final greeting = 'ሰላም ዓለም';"));
    assert.ok(firstMarkdown.includes('[[Weekly Plan]]'));
    assert.ok(firstMarkdown.includes('**[[Sprint Goals]]**'));
  });

  it('3. Represents [[Note Title]] via DaywellInternalLink mark, preserves styling, excludes code, and avoids href', () => {
    const schema = getSchema(createDaywellTipTapExtensions());
    const internalLinkMark = schema.marks[DaywellInternalLink.name];
    assert.ok(internalLinkMark, 'DaywellInternalLink mark must be registered in schema');
    assert.equal(DaywellInternalLink.config.excludes, 'link code');

    const markdown =
      'Link [[የቤተሰብ በጀት]], special [[R&D & Plan]], formatted **[[Q4 Goals]]**, *[[Italic Note]]*, <u>[[Underlined Note]]</u>, external [Site](https://example.org), inline `` `[[NotALink]]` `` and `[[Literal]]`.\n\n```\n[[FenceLiteral]]\n```';

    const doc = parseMarkdownToTipTapDoc(markdown);
    const textNodes = flattenNodes(doc).filter((n) => n.type === 'text');

    const internalNodes = textNodes.filter(
      (n) => Array.isArray(n.marks) && n.marks.some((m) => m.type === 'daywellInternalLink')
    );
    assert.deepEqual(
      internalNodes.map(
        (n) => n.marks!.find((m) => m.type === 'daywellInternalLink')!.attrs?.targetTitle
      ),
      ['የቤተሰብ በጀት', 'R&D & Plan', 'Q4 Goals', 'Italic Note', 'Underlined Note']
    );

    // Must never carry external href or code marks
    for (const node of internalNodes) {
      const markTypes = node.marks!.map((m) => m.type);
      assert.equal(markTypes.includes('link'), false);
      assert.equal(markTypes.includes('code'), false);
    }

    // Outer formatting marks stay intact
    const boldLink = internalNodes.find((n) => n.text === 'Q4 Goals')!;
    assert.ok(boldLink.marks!.some((m) => m.type === 'bold'));

    const italicLink = internalNodes.find((n) => n.text === 'Italic Note')!;
    assert.ok(italicLink.marks!.some((m) => m.type === 'italic'));

    const underlinedLink = internalNodes.find((n) => n.text === 'Underlined Note')!;
    assert.ok(underlinedLink.marks!.some((m) => m.type === 'underline'));

    // Code spans and fenced code blocks must not emit daywellInternalLink marks
    const codeNodes = textNodes.filter(
      (n) => Array.isArray(n.marks) && n.marks.some((m) => m.type === 'code')
    );
    assert.ok(codeNodes.length >= 2);
    for (const codeNode of codeNodes) {
      assert.equal(
        codeNode.marks!.some((m) => m.type === 'daywellInternalLink'),
        false
      );
    }

    const roundTripped = serializeTipTapDocToMarkdown(doc);
    assert.ok(roundTripped.includes('[[የቤተሰብ በጀት]]'));
    assert.ok(roundTripped.includes('[[R&D & Plan]]'));
    assert.ok(roundTripped.includes('**[[Q4 Goals]]**'));
    assert.ok(roundTripped.includes('*[[Italic Note]]*'));
    assert.ok(roundTripped.includes('<u>[[Underlined Note]]</u>'));
    assert.ok(roundTripped.includes('[Site](https://example.org)'));
    assert.ok(roundTripped.includes('`[[Literal]]`'));
    assert.ok(roundTripped.includes('```\n[[FenceLiteral]]\n```'));
    assert.equal(roundTripped.includes('\\[\\['), false);
    assert.equal(normalizeDaywellMarkdownWithTipTap(roundTripped), roundTripped);
  });

  it('4. Normalizes * [X] / - [ ] / nested checklists and preserves checked state accurately', () => {
    const markdown = [
      '* [X] Uppercase checked item',
      '- [ ] Unchecked parent',
      '  - [x] Nested checked child',
      '  - [ ] Nested unchecked child',
    ].join('\n');

    const doc1 = parseMarkdownToTipTapDoc(markdown);
    const taskItems = flattenNodes(doc1).filter((n) => n.type === 'taskItem');
    assert.deepEqual(
      taskItems.map((item) => Boolean(item.attrs?.checked)),
      [true, false, true, false]
    );

    const serialized = serializeTipTapDocToMarkdown(doc1);
    assert.equal(
      serialized,
      [
        '- [x] Uppercase checked item',
        '- [ ] Unchecked parent',
        '  - [x] Nested checked child',
        '  - [ ] Nested unchecked child',
      ].join('\n')
    );

    const doc2 = parseMarkdownToTipTapDoc(serialized);
    assert.deepEqual(doc2, doc1);
  });

  it('5. Handles GFM table pipes, code-span pipes, backtick code spans, nested code fences, and header-only tables', () => {
    const markdown = [
      'Inline `` `[[literal]]` `` and ``` ``nested`` ```.',
      '',
      '````markdown',
      '```dart',
      'final x = 1;',
      '```',
      '````',
      '',
      '| Key | Value |',
      '| --- | --- |',
      '',
      '| Expr | Meaning |',
      '| --- | --- |',
      '| `x\\|y` | Pipe A\\|B |',
    ].join('\n');

    const doc1 = parseMarkdownToTipTapDoc(markdown);
    const md1 = serializeTipTapDocToMarkdown(doc1);
    const doc2 = parseMarkdownToTipTapDoc(md1);
    const md2 = serializeTipTapDocToMarkdown(doc2);

    assert.equal(md2, md1);
    assert.deepEqual(doc2, doc1);

    const tables = flattenNodes(doc1).filter((n) => n.type === 'table');
    assert.equal(tables.length, 2);
    assert.deepEqual(collectTableData(tables[0]), {
      headers: ['Key', 'Value'],
      rows: [],
    });
    assert.deepEqual(collectTableData(tables[1]), {
      headers: ['Expr', 'Meaning'],
      rows: [['x|y', 'Pipe A|B']],
    });

    const codeBlocks = flattenNodes(doc1).filter((n) => n.type === 'codeBlock');
    assert.equal(codeBlocks.length, 1);
    assert.equal(codeBlocks[0].attrs?.language, 'markdown');
    assert.equal(collectNodePlainText(codeBlocks[0]), '```dart\nfinal x = 1;\n```');
  });

  it('6. Handles empty, malformed, unsafe URL, image, raw HTML, and editor wrapper paths safely', () => {
    for (const blank of ['', '   ', '\n\n\t\r\n']) {
      const doc = parseMarkdownToTipTapDoc(blank);
      assert.equal(doc.type, 'doc');
      assert.ok(Array.isArray(doc.content) && doc.content.length === 1);
      assert.equal(doc.content[0].type, 'paragraph');
      assert.equal(serializeTipTapDocToMarkdown(doc), '');
    }

    const tricky = [
      '#### Level Four Clamped',
      '###### Level Six Clamped',
      '',
      '[Unsafe](javascript:alert(1)) and [Safe](mailto:team@example.org)',
      '',
      '![Alt text only](https://example.org/image.png)',
      '',
      '<script>alert(1)</script> plain text',
      '',
      'Unclosed **bold and `code and [[]] and [[   ]] and [[unclosed',
    ].join('\n');

    const doc1 = parseMarkdownToTipTapDoc(tricky);
    // Root children must strictly be block nodes, never bare inline text
    assert.ok(
      (doc1.content ?? []).every(
        (node) => node.type !== 'text' && node.type !== 'hardBreak'
      )
    );

    const headings = flattenNodes(doc1).filter((n) => n.type === 'heading');
    assert.deepEqual(
      headings.map((h) => h.attrs?.level),
      [3, 3]
    );

    assert.deepEqual(collectExternalLinks(doc1), [
      { label: 'Safe', url: 'mailto:team@example.org' },
    ]);
    assert.deepEqual(extractDaywellInternalLinksFromTipTapDoc(doc1), []);

    // Nested `[[a [[b]]]]` should safely ignore outer `[[a ` and extract valid inner `b`
    const nestedWikiDoc = parseMarkdownToTipTapDoc('Nested [[a [[b]]]] example');
    assert.deepEqual(extractDaywellInternalLinksFromTipTapDoc(nestedWikiDoc), ['b']);

    const md1 = serializeTipTapDocToMarkdown(doc1);
    const doc2 = parseMarkdownToTipTapDoc(md1);
    const md2 = serializeTipTapDocToMarkdown(doc2);
    assert.equal(md2, md1);
    assert.deepEqual(doc2, doc1);
    assert.equal(md1.includes('javascript:'), false);
    assert.equal(md1.includes('<script>'), false);
    assert.ok(md1.includes('Alt text only'));
    assert.ok(md1.includes('### Level Four Clamped'));

    // Verify serializeTipTapEditorToMarkdown supports both Editor.getMarkdown() and getJSON() fallback
    const editorWithMarkdown = {
      getMarkdown: () => 'Hello **[[Sprint Notes]]**  \nLine two',
      getJSON: () => ({ type: 'doc', content: [] }),
    } as unknown as Editor;
    assert.equal(
      serializeTipTapEditorToMarkdown(editorWithMarkdown),
      'Hello **[[Sprint Notes]]**  \nLine two'
    );

    const editorJsonOnly = {
      getJSON: () => parseMarkdownToTipTapDoc('# Title\n\n- [x] Done'),
    } as unknown as Editor;
    assert.equal(serializeTipTapEditorToMarkdown(editorJsonOnly), '# Title\n\n- [x] Done');
  });

  it('7. Stays isolated from Notes UI, state, persistence, and browser globals', () => {
    const codecSource = fs.readFileSync(
      path.join(REPO_ROOT, 'src', 'components', 'notes', 'tiptapMarkdownCodec.ts'),
      'utf8'
    );
    assert.equal(/notesService|DaywellNotesModule|localStorage|window|document\b/.test(codecSource), false);
    assert.equal(
      DAYWELL_TIPTAP_MARKDOWN_CAPABILITIES.underlineRepresentation,
      '<u>...</u>'
    );
    assert.deepEqual([...DAYWELL_TIPTAP_MARKDOWN_CAPABILITIES.headingLevels], [1, 2, 3]);
  });
});
