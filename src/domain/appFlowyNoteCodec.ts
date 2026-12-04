/**
 * Pure TypeScript codec boundary for translating Flutter AppFlowy Document JSON
 * notes into clean Markdown / plain text when Web Preview imports an Android
 * snapshot or exchange JSON payload.
 *
 * Web Preview (`src/`) keeps Markdown/plain-text note bodies as its internal
 * storage contract while ensuring canonical AppFlowy JSON never leaks into
 * Web `localStorage` or the Web Notes editor.
 */

interface AppFlowyDeltaOp {
  insert?: unknown;
  attributes?: Record<string, unknown>;
}

interface AppFlowyNode {
  type?: unknown;
  data?: Record<string, unknown>;
  children?: unknown[];
}

function asRecord(value: unknown): Record<string, unknown> | null {
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as Record<string, unknown>;
}

/**
 * Returns true if [raw] is a JSON string matching the canonical AppFlowy
 * Document JSON root envelope: `{ "document": { "type": "page", "children": [...] } }`.
 */
export function isCanonicalAppFlowyDocumentJson(raw: string): boolean {
  const trimmed = raw.trim();
  if (!trimmed.startsWith('{') || !trimmed.endsWith('}')) {
    return false;
  }
  try {
    const parsed = JSON.parse(trimmed);
    const root = asRecord(parsed);
    if (!root) return false;
    const doc = asRecord(root.document);
    if (!doc) return false;
    return doc.type === 'page' && Array.isArray(doc.children);
  } catch {
    return false;
  }
}

function escapeMarkdownText(text: string): string {
  return text.replace(/\\n/g, '\n');
}

function serializeInlineDelta(delta: unknown): string {
  if (!Array.isArray(delta)) return '';
  const parts: string[] = [];

  for (const rawOp of delta) {
    const op = asRecord(rawOp) as AppFlowyDeltaOp | null;
    if (!op || typeof op.insert !== 'string') continue;
    const text = escapeMarkdownText(op.insert);
    if (!text) continue;
    const attrs = asRecord(op.attributes);
    if (!attrs) {
      parts.push(text);
      continue;
    }

    const internalTarget =
      typeof attrs.daywell_internal_link === 'string'
        ? attrs.daywell_internal_link.trim()
        : '';
    if (internalTarget) {
      parts.push(`[[${internalTarget}]]`);
      continue;
    }

    let formatted = text;
    if (attrs.code === true) {
      const escapedCode = formatted.includes('`')
        ? `\`\` ${formatted} \`\``
        : `\`${formatted}\``;
      formatted = escapedCode;
    } else {
      if (attrs.bold === true) {
        formatted = `**${formatted}**`;
      }
      if (attrs.italic === true) {
        formatted = `*${formatted}*`;
      }
      if (attrs.strikethrough === true) {
        formatted = `~~${formatted}~~`;
      }
    }

    const href = typeof attrs.href === 'string' ? attrs.href.trim() : '';
    if (href) {
      formatted = `[${formatted}](${href})`;
    }

    parts.push(formatted);
  }

  return parts.join('');
}

function serializeTableNode(
  node: AppFlowyNode,
  data: Record<string, unknown>
): string[] {
  const colsLen = typeof data.colsLen === 'number' ? data.colsLen : 0;
  const rowsLen = typeof data.rowsLen === 'number' ? data.rowsLen : 0;
  const children = Array.isArray(node.children) ? node.children : [];

  if (colsLen <= 0 || rowsLen <= 0 || children.length === 0) {
    return [];
  }

  const grid: string[][] = Array.from({ length: rowsLen }, () =>
    Array.from({ length: colsLen }, () => '')
  );

  for (const rawCell of children) {
    const cell = asRecord(rawCell) as AppFlowyNode | null;
    if (!cell) continue;
    const cellData = asRecord(cell.data);
    const colIdx =
      cellData && typeof cellData.colPosition === 'number'
        ? cellData.colPosition
        : -1;
    const rowIdx =
      cellData && typeof cellData.rowPosition === 'number'
        ? cellData.rowPosition
        : -1;
    if (rowIdx < 0 || rowIdx >= rowsLen || colIdx < 0 || colIdx >= colsLen) {
      continue;
    }

    const cellChildren = Array.isArray(cell.children) ? cell.children : [];
    const cellTexts = cellChildren
      .map((child) => {
        const childObj = asRecord(child);
        const childData = childObj ? asRecord(childObj.data) : null;
        return childData ? serializeInlineDelta(childData.delta).trim() : '';
      })
      .filter((t) => t.length > 0);
    grid[rowIdx][colIdx] = cellTexts.join(' ').replace(/\|/g, '\\|');
  }

  const formatRow = (cells: string[]): string => `| ${cells.join(' | ')} |`;
  const lines: string[] = [];
  lines.push(formatRow(grid[0]));
  lines.push(formatRow(Array.from({ length: colsLen }, () => '---')));
  for (let r = 1; r < rowsLen; r += 1) {
    lines.push(formatRow(grid[r]));
  }
  return lines;
}

function serializeBlockNodes(
  nodes: unknown[],
  indentDepth = 0
): string[] {
  const lines: string[] = [];
  const indent = '  '.repeat(indentDepth);
  let numberedIndex = 1;

  for (const rawNode of nodes) {
    const node = asRecord(rawNode) as AppFlowyNode | null;
    if (!node) continue;
    const type = typeof node.type === 'string' ? node.type : '';
    const data = asRecord(node.data) ?? {};
    const children = Array.isArray(node.children) ? node.children : [];

    if (type !== 'numbered_list') {
      numberedIndex = 1;
    }

    switch (type) {
      case 'paragraph': {
        const text = serializeInlineDelta(data.delta);
        lines.push(`${indent}${text}`);
        if (children.length > 0) {
          lines.push(...serializeBlockNodes(children, indentDepth + 1));
        }
        break;
      }
      case 'heading': {
        const rawLevel = typeof data.level === 'number' ? data.level : 1;
        const level = Math.max(1, Math.min(6, Math.round(rawLevel)));
        const text = serializeInlineDelta(data.delta);
        lines.push(`${indent}${'#'.repeat(level)} ${text}`);
        if (children.length > 0) {
          lines.push(...serializeBlockNodes(children, indentDepth + 1));
        }
        break;
      }
      case 'bulleted_list': {
        const text = serializeInlineDelta(data.delta);
        lines.push(`${indent}- ${text}`);
        if (children.length > 0) {
          lines.push(...serializeBlockNodes(children, indentDepth + 1));
        }
        break;
      }
      case 'numbered_list': {
        const explicitNum =
          typeof data.number === 'number' && Number.isFinite(data.number)
            ? Math.round(data.number)
            : numberedIndex;
        numberedIndex = explicitNum + 1;
        const text = serializeInlineDelta(data.delta);
        lines.push(`${indent}${explicitNum}. ${text}`);
        if (children.length > 0) {
          lines.push(...serializeBlockNodes(children, indentDepth + 1));
        }
        break;
      }
      case 'todo_list': {
        const checked = data.checked === true;
        const text = serializeInlineDelta(data.delta);
        lines.push(`${indent}- [${checked ? 'x' : ' '}] ${text}`);
        if (children.length > 0) {
          lines.push(...serializeBlockNodes(children, indentDepth + 1));
        }
        break;
      }
      case 'quote': {
        const text = serializeInlineDelta(data.delta);
        const quoteLines = text.split('\n');
        for (const ql of quoteLines) {
          lines.push(`${indent}> ${ql}`);
        }
        if (children.length > 0) {
          const childLines = serializeBlockNodes(children, 0);
          for (const cl of childLines) {
            lines.push(`${indent}> ${cl}`);
          }
        }
        break;
      }
      case 'divider': {
        lines.push(`${indent}---`);
        break;
      }
      case 'code': {
        const lang = typeof data.language === 'string' ? data.language.trim() : '';
        const codeText = serializeInlineDelta(data.delta);
        const fence = codeText.includes('```') ? '~~~~' : '```';
        lines.push(`${indent}${fence}${lang}`);
        if (codeText.length > 0) {
          for (const cl of codeText.split('\n')) {
            lines.push(`${indent}${cl}`);
          }
        }
        lines.push(`${indent}${fence}`);
        break;
      }
      case 'table': {
        const tableLines = serializeTableNode(node, data);
        for (const tl of tableLines) {
          lines.push(`${indent}${tl}`);
        }
        break;
      }
      default: {
        const fallbackText =
          serializeInlineDelta(data.delta) ||
          (typeof data.url === 'string' ? data.url : '') ||
          (typeof data.text === 'string' ? data.text : '');
        if (fallbackText) {
          lines.push(`${indent}${fallbackText}`);
        }
        if (children.length > 0) {
          lines.push(...serializeBlockNodes(children, indentDepth));
        }
        break;
      }
    }
  }

  return lines;
}

/**
 * Converts a canonical AppFlowy Document JSON string into Markdown for Web
 * Preview rendering/storage. If [raw] is not canonical AppFlowy Document JSON,
 * returns [raw] untouched.
 */
export function normalizeWebNoteBodyFromExchange(raw: string): string {
  if (!isCanonicalAppFlowyDocumentJson(raw)) {
    return raw;
  }
  try {
    const parsed = JSON.parse(raw) as {
      document: { type: string; children: unknown[] };
    };
    const lines = serializeBlockNodes(parsed.document.children, 0);
    return lines.join('\n').trimEnd();
  } catch {
    return raw;
  }
}
