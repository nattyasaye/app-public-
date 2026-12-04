import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import type { JSONContent } from '@tiptap/core';
import {
  createDaywellTipTapMarkdownManager,
  extractDaywellInternalLinksFromTipTapDoc,
  parseMarkdownToTipTapDoc,
  serializeTipTapDocToMarkdown,
} from '../components/notes/tiptapMarkdownCodec';

interface InteropExternalLink {
  label: string;
  url: string;
}

interface InteropCodeBlock {
  language: string;
  code: string;
}

interface ExchangeScenario {
  id: string;
  description: string;
  sourceMarkdown: string;
  flutterCanonicalMarkdown: string;
  webSerializedMarkdown: string;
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

function loadExchangeCorpus(): ExchangeScenario[] {
  const corpusPath = path.join(
    REPO_ROOT,
    'shared_foundation',
    'fixtures',
    'note_editor_interop_exchange_corpus.json'
  );
  const parsed = JSON.parse(fs.readFileSync(corpusPath, 'utf8')) as {
    scenarios: ExchangeScenario[];
  };
  return parsed.scenarios;
}

function loadBaseFixtureIds(): string[] {
  const fixturePath = path.join(
    REPO_ROOT,
    'shared_foundation',
    'fixtures',
    'note_editor_interop_fixtures.json'
  );
  const parsed = JSON.parse(fs.readFileSync(fixturePath, 'utf8')) as {
    fixtures: Array<{ id: string }>;
  };
  return parsed.fixtures.map((f) => f.id);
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
  if (node.type === 'text') return node.text ?? '';
  if (node.type === 'hardBreak') return '\n';
  if (!Array.isArray(node.content)) return '';
  return node.content.map((c) => collectNodePlainText(c)).join('');
}

function collectDocPlainText(doc: JSONContent): string {
  if (!Array.isArray(doc.content)) return '';
  return doc.content.map((c) => collectNodePlainText(c)).join('\n');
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

function assertDocMatchesScenario(
  doc: JSONContent,
  serializedMarkdown: string,
  scenario: ExchangeScenario,
  contextLabel: string
): void {
  const plainText = collectDocPlainText(doc);
  for (const substring of scenario.expectedPlainTextSubstrings) {
    assert.ok(
      plainText.includes(substring),
      `[${contextLabel}] Missing expected plain text "${substring}" in "${scenario.id}"`
    );
  }

  const internalLinks = extractDaywellInternalLinksFromTipTapDoc(doc);
  assert.deepEqual(
    internalLinks,
    scenario.expectedInternalLinks,
    `[${contextLabel}] Internal wiki links mismatch in "${scenario.id}"`
  );
  for (const target of scenario.expectedInternalLinks) {
    assert.ok(
      serializedMarkdown.includes(`[[${target}]]`),
      `[${contextLabel}] Missing unescaped [[${target}]] in "${scenario.id}"`
    );
    assert.equal(
      serializedMarkdown.includes('\\[\\['),
      false,
      `[${contextLabel}] Unexpected escaped wiki link in "${scenario.id}"`
    );
  }

  // Wiki links must remain strictly distinct from external link/code marks
  for (const node of flattenNodes(doc)) {
    if (
      node.type === 'text' &&
      Array.isArray(node.marks) &&
      node.marks.some((m) => m.type === 'daywellInternalLink')
    ) {
      assert.equal(
        node.marks.some((m) => m.type === 'link' || m.type === 'code'),
        false,
        `[${contextLabel}] daywellInternalLink collided with link/code mark in "${scenario.id}"`
      );
    }
  }

  assert.deepEqual(
    collectExternalLinks(doc),
    scenario.expectedExternalLinks,
    `[${contextLabel}] External links mismatch in "${scenario.id}"`
  );

  const checklistStates = flattenNodes(doc)
    .filter((n) => n.type === 'taskItem')
    .map((n) => Boolean(n.attrs?.checked));
  assert.deepEqual(
    checklistStates,
    scenario.expectedChecklistStates,
    `[${contextLabel}] Checklist states mismatch in "${scenario.id}"`
  );

  const headingLevels = flattenNodes(doc)
    .filter((n) => n.type === 'heading')
    .map((n) => Number(n.attrs?.level));
  assert.deepEqual(
    headingLevels,
    scenario.expectedHeadingLevels,
    `[${contextLabel}] Heading levels mismatch in "${scenario.id}"`
  );

  if (scenario.requiresQuote) {
    assert.ok(
      flattenNodes(doc).some((n) => n.type === 'blockquote'),
      `[${contextLabel}] Missing blockquote in "${scenario.id}"`
    );
  }
  if (scenario.requiresDivider) {
    assert.ok(
      flattenNodes(doc).some((n) => n.type === 'horizontalRule'),
      `[${contextLabel}] Missing horizontalRule in "${scenario.id}"`
    );
  }
  if (scenario.requiresUnderline) {
    assert.ok(
      flattenNodes(doc).some(
        (n) =>
          n.type === 'text' &&
          Array.isArray(n.marks) &&
          n.marks.some((m) => m.type === 'underline')
      ),
      `[${contextLabel}] Missing underline mark in "${scenario.id}"`
    );
    assert.ok(
      serializedMarkdown.includes('<u>'),
      `[${contextLabel}] Missing <u> underline tag in "${scenario.id}"`
    );
  }

  if (scenario.requiresTable) {
    const tableNode = flattenNodes(doc).find((n) => n.type === 'table');
    assert.ok(tableNode, `[${contextLabel}] Missing table in "${scenario.id}"`);
    const tableData = collectTableData(tableNode);
    assert.deepEqual(
      tableData.headers,
      scenario.expectedTableHeaders ?? [],
      `[${contextLabel}] Table headers mismatch in "${scenario.id}"`
    );
    assert.deepEqual(
      tableData.rows,
      scenario.expectedTableRows ?? [],
      `[${contextLabel}] Table rows mismatch in "${scenario.id}"`
    );
  }

  if (scenario.requiresCodeBlock) {
    const codeBlocks = flattenNodes(doc)
      .filter((n) => n.type === 'codeBlock')
      .map((n) => ({
        language: typeof n.attrs?.language === 'string' ? n.attrs.language : '',
        code: collectNodePlainText(n),
      }));
    assert.deepEqual(
      codeBlocks,
      scenario.expectedCodeBlocks ?? [],
      `[${contextLabel}] Code blocks mismatch in "${scenario.id}"`
    );
  }
}

function canonicalizeTipTapDoc(node: JSONContent): JSONContent {
  const clone: JSONContent = { ...node };
  if (Array.isArray(node.marks)) {
    clone.marks = [...node.marks].sort((a, b) => a.type.localeCompare(b.type));
  }
  if (Array.isArray(node.content)) {
    clone.content = node.content.map((child) => canonicalizeTipTapDoc(child));
  }
  return clone;
}

describe('Stage N6B.4 — Flutter <-> Web Markdown Interoperability (Web Side)', () => {
  it('1. Shared interop exchange corpus includes all N6B fixtures and matches live Web TipTap serialization', () => {
    const scenarios = loadExchangeCorpus();
    const baseIds = loadBaseFixtureIds();
    const scenarioIds = new Set(scenarios.map((s) => s.id));

    for (const id of baseIds) {
      assert.ok(scenarioIds.has(id), `Exchange corpus missing base fixture "${id}"`);
    }
    assert.equal(scenarios.length, 12);

    const manager = createDaywellTipTapMarkdownManager();
    for (const scenario of scenarios) {
      const webDoc = parseMarkdownToTipTapDoc(scenario.sourceMarkdown, manager);
      const liveWebMd = serializeTipTapDocToMarkdown(webDoc, manager);
      assert.equal(
        liveWebMd,
        scenario.webSerializedMarkdown,
        `webSerializedMarkdown in corpus is stale for "${scenario.id}"`
      );
      assertDocMatchesScenario(webDoc, liveWebMd, scenario, 'Web->Web corpus check');
    }
  });

  it('2. Direction A (Flutter -> Web): TipTap decodes Flutter canonical Markdown without semantic or structural loss', () => {
    const scenarios = loadExchangeCorpus();
    const manager = createDaywellTipTapMarkdownManager();
    const harmlessNormalizationDifferences = new Set([
      // Flutter compacts consecutive sibling checklists without a blank line; Web keeps two taskLists when separated by a blank line.
      'mixed_lists_loose_checklists_and_two_digit_ordered',
      // Flutter normalizes trailing two-space hard line breaks to single \n (documented limitation).
      'multiline_and_multi_para_blockquotes_plus_breaks',
    ]);

    for (const scenario of scenarios) {
      const docFromFlutter = parseMarkdownToTipTapDoc(
        scenario.flutterCanonicalMarkdown,
        manager
      );
      const webReSerialized = serializeTipTapDocToMarkdown(docFromFlutter, manager);

      assertDocMatchesScenario(
        docFromFlutter,
        webReSerialized,
        scenario,
        'Flutter->Web'
      );

      if (!harmlessNormalizationDifferences.has(scenario.id)) {
        assert.equal(
          webReSerialized,
          scenario.webSerializedMarkdown,
          `Flutter->Web converged to unexpected Web Markdown for "${scenario.id}"`
        );
      }
    }
  });

  it('3. Repeated exchange stability: Flutter -> Web -> ... and alternating Flutter <-> Web cycles converge with zero drift', () => {
    const scenarios = loadExchangeCorpus();
    const manager = createDaywellTipTapMarkdownManager();

    for (const scenario of scenarios) {
      // 3a. Multi-cycle convergence starting from Flutter's canonical Markdown
      let currentFromFlutter = scenario.flutterCanonicalMarkdown;
      let firstWebDoc: JSONContent | null = null;
      let firstWebMd = '';

      for (let cycle = 0; cycle < 4; cycle += 1) {
        const doc = parseMarkdownToTipTapDoc(currentFromFlutter, manager);
        const outMd = serializeTipTapDocToMarkdown(doc, manager);
        if (cycle === 0) {
          firstWebDoc = doc;
          firstWebMd = outMd;
        } else {
          assert.equal(
            outMd,
            firstWebMd,
            `Repeated Web serialization drifted on cycle ${cycle} for "${scenario.id}"`
          );
          if (cycle === 1) {
            assert.deepEqual(
              canonicalizeTipTapDoc(doc),
              canonicalizeTipTapDoc(firstWebDoc!),
              `Canonicalized TipTap AST drifted on cycle ${cycle} for "${scenario.id}"`
            );
          } else {
            assert.deepEqual(
              doc,
              parseMarkdownToTipTapDoc(firstWebMd, manager),
              `TipTap AST drifted on cycle ${cycle} for "${scenario.id}"`
            );
          }
        }
        currentFromFlutter = outMd;
      }

      // 3b. Alternating Flutter canonical Markdown <-> Web serialized Markdown hops
      let alternatingMd = scenario.flutterCanonicalMarkdown;
      const baselineCanonical = canonicalizeTipTapDoc(firstWebDoc!);
      for (let hop = 0; hop < 4; hop += 1) {
        const doc = parseMarkdownToTipTapDoc(alternatingMd, manager);
        const outMd = serializeTipTapDocToMarkdown(doc, manager);
        assert.equal(
          outMd,
          firstWebMd,
          `Alternating hop ${hop} drifted serialized Markdown for "${scenario.id}"`
        );
        assert.deepEqual(
          canonicalizeTipTapDoc(doc),
          baselineCanonical,
          `Alternating hop ${hop} drifted canonical AST for "${scenario.id}"`
        );
        alternatingMd =
          hop % 2 === 0 ? outMd : scenario.flutterCanonicalMarkdown;
      }
    }
  });

  it('4. Verifies targeted interop edge cases (two-digit ordered nesting, styled wiki marks, piped tables, and nested fences)', () => {
    const scenarios = loadExchangeCorpus();
    const byId = new Map(scenarios.map((s) => [s.id, s]));
    const manager = createDaywellTipTapMarkdownManager();

    // Mixed lists + 10. nested item
    const mixed = byId.get('mixed_lists_loose_checklists_and_two_digit_ordered')!;
    const mixedDoc = parseMarkdownToTipTapDoc(mixed.flutterCanonicalMarkdown, manager);
    const ordered = flattenNodes(mixedDoc).find((n) => n.type === 'orderedList');
    assert.ok(ordered);
    assert.equal(ordered.attrs?.start, 10);
    const nestedOrdered = flattenNodes(ordered).filter((n) => n.type === 'orderedList');
    assert.equal(nestedOrdered.length, 2, '10. Tenth item must preserve nested orderedList');

    // Styled wiki links preserve outer marks + targetTitle
    const styled = byId.get('styled_wikis_and_mixed_inline_marks')!;
    const styledDoc = parseMarkdownToTipTapDoc(styled.flutterCanonicalMarkdown, manager);
    const textNodes = flattenNodes(styledDoc).filter((n) => n.type === 'text');
    const boldUnderWiki = textNodes.find((n) => n.text === 'Bold Under Wiki')!;
    assert.ok(boldUnderWiki);
    const markTypes = new Set((boldUnderWiki.marks ?? []).map((m) => m.type));
    assert.ok(markTypes.has('daywellInternalLink'));
    assert.ok(markTypes.has('bold'));
    assert.ok(markTypes.has('underline'));

    // Tables with pipes & empty cells preserve both tables accurately
    const tablesScenario = byId.get('tables_with_pipes_empty_cells_and_links')!;
    const tablesDoc = parseMarkdownToTipTapDoc(
      tablesScenario.flutterCanonicalMarkdown,
      manager
    );
    const tables = flattenNodes(tablesDoc).filter((n) => n.type === 'table');
    assert.equal(tables.length, 2);
    assert.deepEqual(collectTableData(tables[0]), {
      headers: ['Key', 'Value'],
      rows: [],
    });
    assert.deepEqual(collectTableData(tables[1]), {
      headers: ['Item', 'Code', 'Notes'],
      rows: [
        ['Pipe A|B', 'x|y', 'Monthly Ledger'],
        ['', 'Active', 'ፋይናንስ'],
      ],
    });
  });
});
