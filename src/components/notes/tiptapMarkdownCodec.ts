import {
  Mark,
  Node,
  mergeAttributes,
  type Extensions,
  type JSONContent,
  type MarkdownToken,
  Editor,
} from '@tiptap/core';
import { TaskItem, TaskList } from '@tiptap/extension-list';
import { TableKit } from '@tiptap/extension-table';
import { MarkdownManager } from '@tiptap/markdown';
import { StarterKit } from '@tiptap/starter-kit';
import { sanitizeMarkdownUrl } from '../../domain/noteMarkdown';

/**
 * Supported constructs and documented format boundaries for Daywell's
 * TipTap v3 <-> canonical UTF-8 Markdown codec (Stage N6B).
 */
export const DAYWELL_TIPTAP_MARKDOWN_CAPABILITIES = {
  supportedConstructs: [
    'paragraphs',
    'headings_h1_to_h3',
    'bold',
    'italic',
    'underline_html_tag',
    'strikethrough',
    'bullet_list',
    'ordered_list',
    'checklist',
    'blockquote',
    'horizontal_rule',
    'hyperlink',
    'inline_code',
    'fenced_code_block',
    'gfm_table',
    'utf8_amharic_and_geez',
    'daywell_internal_wiki_link',
  ] as const,
  /**
   * Standard CommonMark/GFM has no native underline token, so underline is
   * preserved across TipTap and AppFlowy via inline `<u>...</u>` tags instead
   * of being silently discarded.
   */
  underlineRepresentation: '<u>...</u>' as const,
  /**
   * Headings deeper than H3 (H4-H6) are clamped to H3 on import so structure
   * stays aligned with Daywell's H1-H3 domain model rather than flattening to
   * plain paragraphs.
   */
  headingLevels: [1, 2, 3] as const,
  documentedLimitations: {
    underline:
      'CommonMark/GFM has no native underline token; underline is preserved via inline <u>...</u> HTML tags.',
    headings_h4_to_h6:
      'Headings deeper than H3 are clamped to H3 (level 3) to match Daywell Notes H1-H3 schema.',
    daywell_internal_wiki_link:
      'Represented in TipTap as the DaywellInternalLink mark (targetTitle attribute, mutually exclusive with external link/code marks) and serialized unescaped as [[Note Title]].',
    images:
      'Daywell Notes do not embed remote/unbounded image blocks; ![alt](url) degrades safely to inert alt-text paragraphs.',
    unsafe_links:
      'External links are filtered through Daywell sanitizeMarkdownUrl (http/https/mailto only); unsafe schemes degrade to plain text.',
  },
} as const;

const INTERNAL_LINK_RE = /^\[\[([^\]\r\n]+?)\]\]/;

/**
 * Custom TipTap Mark representing Daywell `[[Note Title]]` internal links.
 *
 * Uses `priority: 50` (lower than Bold/Italic/Strike/Underline default 100) so
 * styled links such as `**[[Note Title]]**` serialize their outer style marks
 * outside the `[[...]]` token and stay idempotent across parse/serialize loops.
 */
export const DaywellInternalLink = Mark.create({
  name: 'daywellInternalLink',
  priority: 50,
  inclusive: false,
  spanning: false,
  excludes: 'link code',

  addAttributes() {
    return {
      targetTitle: {
        default: '',
        parseHTML: (element) =>
          element.getAttribute('data-target-title') ?? element.textContent ?? '',
        renderHTML: (attributes) => ({
          'data-target-title': String(attributes.targetTitle ?? ''),
        }),
      },
    };
  },

  parseHTML() {
    return [{ tag: 'span[data-daywell-internal-link]' }];
  },

  renderHTML({ HTMLAttributes }) {
    return [
      'span',
      mergeAttributes(HTMLAttributes, { 'data-daywell-internal-link': 'true' }),
      0,
    ];
  },

  markdownTokenName: 'daywellInternalLink',

  markdownTokenizer: {
    name: 'daywellInternalLink',
    level: 'inline',
    start: (src: string) => src.indexOf('[['),
    tokenize(src: string) {
      const match = INTERNAL_LINK_RE.exec(src);
      if (!match) {
        return undefined;
      }
      const inner = match[1];
      if (!inner || inner.includes('[[') || inner.trim().length === 0) {
        return undefined;
      }
      return {
        type: 'daywellInternalLink',
        raw: match[0],
        text: inner,
        targetTitle: inner.trim(),
      };
    },
  },

  parseMarkdown(token: MarkdownToken, helpers) {
    const rawTarget =
      typeof token.targetTitle === 'string' && token.targetTitle.length > 0
        ? token.targetTitle
        : typeof token.text === 'string'
          ? token.text.trim()
          : '';
    if (!rawTarget) {
      return [];
    }
    return helpers.applyMark(
      'daywellInternalLink',
      [helpers.createTextNode(rawTarget)],
      { targetTitle: rawTarget }
    );
  },

  renderMarkdown(node, helpers) {
    const rendered = helpers.renderChildren(node);
    const fallback =
      typeof node.attrs?.targetTitle === 'string' ? node.attrs.targetTitle : '';
    const title = (rendered || fallback).trim();
    return `[[${title}]]`;
  },
});

function fenceForCodeBlockBody(body: string): string {
  let maxRun = 0;
  for (const match of body.matchAll(/`+/g)) {
    if (match[0].length > maxRun) {
      maxRun = match[0].length;
    }
  }
  return '`'.repeat(maxRun >= 3 ? maxRun + 1 : 3);
}

const DaywellStarterKit = StarterKit.extend({
  addExtensions() {
    const parentExtensions = this.parent?.() ?? [];
    return parentExtensions.map((ext) => {
      if (ext.name === 'codeBlock') {
        return (ext as Node).extend({
          renderMarkdown(node, helpers) {
            const language =
              typeof node.attrs?.language === 'string'
                ? node.attrs.language.trim()
                : '';
            if (!node.content || node.content.length === 0) {
              return `\`\`\`${language}\n\n\`\`\``;
            }
            const body = helpers.renderChildren(node.content);
            const fence = fenceForCodeBlockBody(body);
            return `${fence}${language}\n${body}\n${fence}`;
          },
        });
      }
      if (ext.name === 'link') {
        return (ext as Mark).extend({
          parseMarkdown(token, helpers) {
            const rawHref = typeof token.href === 'string' ? token.href : '';
            const safeHref = sanitizeMarkdownUrl(rawHref);
            const inlineTokens = Array.isArray(token.tokens) ? token.tokens : [];
            const children = helpers.parseInline(inlineTokens);
            if (!safeHref) {
              return children;
            }
            return helpers.applyMark('link', children, {
              href: safeHref,
              title: token.title || null,
            });
          },
        });
      }
      return ext;
    });
  },
});

export function createDaywellTipTapExtensions(): Extensions {
  return [
    DaywellStarterKit.configure({
      heading: {
        levels: [1, 2, 3],
      },
      link: {
        openOnClick: false,
        autolink: false,
      },
    }),
    TaskList,
    TaskItem.configure({
      nested: true,
    }),
    TableKit,
    DaywellInternalLink,
  ];
}

export function createDaywellTipTapMarkdownManager(): MarkdownManager {
  return new MarkdownManager({
    extensions: createDaywellTipTapExtensions(),
  });
}

const FENCE_OPEN_RE = /^ {0,3}(`{3,}|~{3,})/;
const CLAMP_H4_H6_RE = /^( {0,3})#{4,6}([ \t]+.*)$/;
const TASK_MARKER_RE = /^([ \t]*)[-*][ \t]+\[([ xX])\]([ \t]*.*)$/;

function findClosingBackticks(line: string, startIndex: number): number {
  let runLen = 0;
  while (startIndex + runLen < line.length && line[startIndex + runLen] === '`') {
    runLen += 1;
  }
  let idx = startIndex + runLen;
  while (idx < line.length) {
    if (line[idx] === '`') {
      let closeLen = 0;
      while (idx + closeLen < line.length && line[idx + closeLen] === '`') {
        closeLen += 1;
      }
      if (closeLen === runLen) {
        return idx + closeLen;
      }
      idx += closeLen;
      continue;
    }
    idx += 1;
  }
  return -1;
}

function unescapeInternalLinkSegment(segment: string): string {
  return segment
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/\\([\\`*_[\]~<>&])/g, '$1');
}

function normalizeProseLineOutsideCodeSpans(line: string): string {
  let out = '';
  let idx = 0;
  let proseBuffer = '';

  const flushProse = () => {
    if (!proseBuffer) return;
    let normalized = proseBuffer.replace(/&amp;/g, '&');
    // Guard against escaped `[[...]]` tokens and preserve internal link titles verbatim.
    normalized = normalized.replace(
      /\\\[\\\[([^\]\r\n]+?)\\\]\\\]/g,
      (_full, inner: string) => `[[${unescapeInternalLinkSegment(inner)}]]`
    );
    normalized = normalized.replace(
      /\[\[([^\]\r\n]+?)\]\]/g,
      (_full, inner: string) => `[[${unescapeInternalLinkSegment(inner)}]]`
    );
    out += normalized;
    proseBuffer = '';
  };

  while (idx < line.length) {
    if (line[idx] === '`') {
      const closeEnd = findClosingBackticks(line, idx);
      if (closeEnd !== -1) {
        flushProse();
        out += line.slice(idx, closeEnd);
        idx = closeEnd;
        continue;
      }
    }
    proseBuffer += line[idx];
    idx += 1;
  }

  flushProse();
  return out;
}

/**
 * Pre-normalizes Daywell Markdown before TipTap parses it so line endings are
 * canonical LF, H4-H6 headings clamp cleanly to H3, and `* [x]`/`- [X]`
 * checklists normalize to `- [x]` / `- [ ]`.
 */
export function prepareDaywellMarkdownForTipTap(markdown: string): string {
  const lf = markdown.replace(/\r\n/g, '\n').replace(/\r/g, '\n');
  const lines = lf.split('\n');
  const outLines: string[] = [];
  let fenceChar: string | null = null;
  let fenceLen = 0;

  for (const line of lines) {
    if (fenceChar === null) {
      const fenceMatch = FENCE_OPEN_RE.exec(line);
      if (fenceMatch) {
        const marker = fenceMatch[1];
        if (marker[0] !== '`' || !line.slice(fenceMatch[0].length).includes('`')) {
          fenceChar = marker[0];
          fenceLen = marker.length;
          outLines.push(line);
          continue;
        }
      }
      const hMatch = CLAMP_H4_H6_RE.exec(line);
      if (hMatch) {
        outLines.push(`${hMatch[1]}###${hMatch[2]}`);
        continue;
      }
      const taskMatch = TASK_MARKER_RE.exec(line);
      if (taskMatch) {
        const mark = taskMatch[2].toLowerCase() === 'x' ? 'x' : ' ';
        outLines.push(`${taskMatch[1]}- [${mark}]${taskMatch[3]}`);
        continue;
      }
      outLines.push(line);
    } else {
      outLines.push(line);
      const closeRe = new RegExp(`^ {0,3}${fenceChar}{${fenceLen},}\\s*$`);
      if (closeRe.test(line)) {
        fenceChar = null;
        fenceLen = 0;
      }
    }
  }

  return outLines.join('\n');
}

/**
 * Post-normalizes TipTap-serialized Markdown to preserve `[[Note Title]]`
 * tokens un-escaped, decode `&amp;` in prose without mutating code spans or
 * fenced code blocks, and prevent trailing/blank-line churn around tables.
 */
export function normalizeSerializedDaywellMarkdown(serialized: string): string {
  const lf = serialized.replace(/\r\n/g, '\n').replace(/\r/g, '\n');
  const lines = lf.split('\n');
  const outLines: string[] = [];
  let fenceChar: string | null = null;
  let fenceLen = 0;
  let consecutiveBlankLines = 0;

  for (const rawLine of lines) {
    if (fenceChar === null) {
      const fenceMatch = FENCE_OPEN_RE.exec(rawLine);
      if (fenceMatch) {
        const marker = fenceMatch[1];
        if (marker[0] !== '`' || !rawLine.slice(fenceMatch[0].length).includes('`')) {
          fenceChar = marker[0];
          fenceLen = marker.length;
          consecutiveBlankLines = 0;
          outLines.push(rawLine);
          continue;
        }
      }

      if (rawLine.trim().length === 0) {
        consecutiveBlankLines += 1;
        if (consecutiveBlankLines <= 1 && outLines.length > 0) {
          outLines.push('');
        }
        continue;
      }

      consecutiveBlankLines = 0;
      const normalizedProse = normalizeProseLineOutsideCodeSpans(rawLine);
      const hasHardBreak = / {2}$/.test(normalizedProse) && normalizedProse.trim().length > 0;
      const trimmed = normalizedProse.replace(/[ \t]+$/g, '');
      outLines.push(hasHardBreak ? `${trimmed}  ` : trimmed);
    } else {
      outLines.push(rawLine);
      const closeRe = new RegExp(`^ {0,3}${fenceChar}{${fenceLen},}\\s*$`);
      if (closeRe.test(rawLine)) {
        fenceChar = null;
        fenceLen = 0;
      }
    }
  }

  while (outLines.length > 0 && outLines[outLines.length - 1] === '') {
    outLines.pop();
  }

  return outLines.join('\n');
}

const TOP_LEVEL_INLINE_TYPES = new Set(['text', 'hardBreak']);

function normalizeTipTapDocBlocks(doc: JSONContent): JSONContent {
  if (!doc || doc.type !== 'doc' || !Array.isArray(doc.content)) {
    return {
      type: 'doc',
      content: [{ type: 'paragraph' }],
    };
  }

  const normalizedContent: JSONContent[] = [];
  let inlineBuffer: JSONContent[] = [];

  const flushInlineBuffer = () => {
    if (inlineBuffer.length === 0) return;
    const hasMeaningfulContent = inlineBuffer.some(
      (node) => node.type !== 'text' || (typeof node.text === 'string' && node.text.length > 0)
    );
    if (hasMeaningfulContent) {
      normalizedContent.push({
        type: 'paragraph',
        content: inlineBuffer,
      });
    }
    inlineBuffer = [];
  };

  for (const child of doc.content) {
    if (child && typeof child.type === 'string' && TOP_LEVEL_INLINE_TYPES.has(child.type)) {
      inlineBuffer.push(child);
    } else if (child) {
      flushInlineBuffer();
      normalizedContent.push(child);
    }
  }
  flushInlineBuffer();

  return {
    ...doc,
    content: normalizedContent.length > 0 ? normalizedContent : [{ type: 'paragraph' }],
  };
}

export function extractDaywellInternalLinksFromTipTapDoc(doc: JSONContent): string[] {
  const targets: string[] = [];
  const visit = (node: JSONContent | undefined) => {
    if (!node) return;
    if (Array.isArray(node.marks)) {
      for (const mark of node.marks) {
        if (mark.type === 'daywellInternalLink') {
          const raw =
            typeof mark.attrs?.targetTitle === 'string' && mark.attrs.targetTitle.trim().length > 0
              ? mark.attrs.targetTitle.trim()
              : typeof node.text === 'string'
                ? node.text.trim()
                : '';
          if (raw) {
            targets.push(raw);
          }
        }
      }
    }
    if (Array.isArray(node.content)) {
      for (const child of node.content) {
        visit(child);
      }
    }
  };
  visit(doc);
  return targets;
}

export function parseMarkdownToTipTapDoc(
  markdown: string,
  manager: MarkdownManager = createDaywellTipTapMarkdownManager()
): JSONContent {
  const prepared = prepareDaywellMarkdownForTipTap(markdown ?? '');
  if (prepared.trim().length === 0) {
    return {
      type: 'doc',
      content: [{ type: 'paragraph' }],
    };
  }
  return normalizeTipTapDocBlocks(manager.parse(prepared));
}

export function serializeTipTapDocToMarkdown(
  doc: JSONContent,
  manager: MarkdownManager = createDaywellTipTapMarkdownManager()
): string {
  const raw = manager.serialize(normalizeTipTapDocBlocks(doc));
  return normalizeSerializedDaywellMarkdown(raw);
}

export function serializeTipTapEditorToMarkdown(editor: Editor): string {
  if (typeof editor.getMarkdown === 'function') {
    return normalizeSerializedDaywellMarkdown(editor.getMarkdown());
  }
  return serializeTipTapDocToMarkdown(editor.getJSON());
}

export function normalizeDaywellMarkdownWithTipTap(
  markdown: string,
  manager: MarkdownManager = createDaywellTipTapMarkdownManager()
): string {
  const doc = parseMarkdownToTipTapDoc(markdown, manager);
  return serializeTipTapDocToMarkdown(doc, manager);
}
