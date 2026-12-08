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

const ALLOWED_URL_SCHEMES = new Set(['http', 'https', 'mailto']);
const SCHEME_RE = /^[a-z][a-z0-9+.-]*$/;
const AUTHORITY_DELIM_RE = /[/?#]/;
const MAILTO_FORBIDDEN_RE = /[<>"']/;
const BACKTICK_RUN_RE = /`+/g;

function asRecord(value: unknown): Record<string, unknown> | null {
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as Record<string, unknown>;
}

function hasControlChars(value: string): boolean {
  for (let i = 0; i < value.length; i += 1) {
    const code = value.charCodeAt(i);
    if (code <= 0x1f || code === 0x7f) {
      return true;
    }
  }
  return false;
}

/**
 * Validates a Markdown link URL using a strict fail-closed scheme allowlist
 * matching `NoteMarkdownParser.sanitizeUrl` on Flutter.
 */
function sanitizeMarkdownUrl(rawUrl: unknown): string | null {
  if (typeof rawUrl !== 'string') return null;
  const trimmed = rawUrl.trim();
  if (!trimmed || hasControlChars(trimmed) || /\s/.test(trimmed) || /[\\<>"']/.test(trimmed)) {
    return null;
  }
  if (trimmed.startsWith('//')) {
    return null;
  }
  const colonIdx = trimmed.indexOf(':');
  if (colonIdx <= 0) {
    return null;
  }
  const scheme = trimmed.slice(0, colonIdx).toLowerCase();
  if (!SCHEME_RE.test(scheme) || !ALLOWED_URL_SCHEMES.has(scheme)) {
    return null;
  }
  if (scheme === 'http' || scheme === 'https') {
    const prefix = `${scheme}://`;
    if (!trimmed.toLowerCase().startsWith(prefix)) {
      return null;
    }
    const rest = trimmed.slice(prefix.length);
    const delimMatch = AUTHORITY_DELIM_RE.exec(rest);
    const authority = delimMatch ? rest.slice(0, delimMatch.index) : rest;
    if (!authority || authority.startsWith('@')) {
      return null;
    }
    try {
      const parsed = new URL(trimmed);
      if ((parsed.protocol !== 'http:' && parsed.protocol !== 'https:') || !parsed.hostname) {
        return null;
      }
      if (parsed.port) {
        const portNum = Number(parsed.port);
        if (!Number.isInteger(portNum) || portNum < 1 || portNum > 65535) {
          return null;
        }
      }
    } catch {
      return null;
    }
    return trimmed;
  }
  const target = trimmed.slice('mailto:'.length);
  if (!target || MAILTO_FORBIDDEN_RE.test(target)) {
    return null;
  }
  return trimmed;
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

function deltaPlainText(delta: unknown): string {
  if (!Array.isArray(delta)) return '';
  let out = '';
  for (const rawOp of delta) {
    const op = asRecord(rawOp) as AppFlowyDeltaOp | null;
    if (op && typeof op.insert === 'string') {
      out += op.insert;
    }
  }
  return out;
}

function longestBacktickRun(text: string): number {
  let maxRun = 0;
  const matches = text.match(BACKTICK_RUN_RE);
  if (!matches) return 0;
  for (const m of matches) {
    if (m.length > maxRun) maxRun = m.length;
  }
  return maxRun;
}

function inlineCodeDelimiter(text: string): string {
  return '`'.repeat(longestBacktickRun(text) + 1);
}

function padInlineCodeBody(text: string): string {
  if (!text) return text;
  if (text.startsWith('`') || text.endsWith('`')) {
    return ` ${text} `;
  }
  return text;
}

function shouldWrapInternalLink(
  attrs: Record<string, unknown>,
  text: string,
  safeHref: string | null
): boolean {
  if (attrs.code === true) return false;
  if (safeHref !== null) return false;
  const target = attrs.daywell_internal_link;
  if (typeof target !== 'string' || target.trim().length === 0) return false;
  return !(text.startsWith('[[') && text.endsWith(']]'));
}

function serializeInlineDelta(delta: unknown): string {
  if (!Array.isArray(delta)) return '';
  const parts: string[] = [];

  for (const rawOp of delta) {
    const op = asRecord(rawOp) as AppFlowyDeltaOp | null;
    if (!op || typeof op.insert !== 'string') continue;
    const text = op.insert;
    if (!text) continue;
    const attrs = asRecord(op.attributes);
    if (!attrs || Object.keys(attrs).length === 0) {
      parts.push(text);
      continue;
    }

    const isCode = attrs.code === true;
    const codeFence = isCode ? inlineCodeDelimiter(text) : '';
    const body = isCode ? padInlineCodeBody(text) : text;
    const safeHref = sanitizeMarkdownUrl(attrs.href);
    const wrapInternal = shouldWrapInternalLink(attrs, text, safeHref);

    const bold = attrs.bold === true;
    const italic = attrs.italic === true;
    const strikethrough = attrs.strikethrough === true;
    const underline = attrs.underline === true;

    let prefix = '';
    if (bold && italic) {
      prefix += '***';
    } else if (bold) {
      prefix += '**';
    } else if (italic) {
      prefix += '*';
    }
    if (strikethrough) prefix += '~~';
    if (underline) prefix += '<u>';
    if (codeFence) prefix += codeFence;
    if (safeHref !== null) {
      prefix += '[';
    } else if (wrapInternal) {
      prefix += '[[';
    }

    let suffix = '';
    if (safeHref !== null) {
      suffix += `](${safeHref})`;
    } else if (wrapInternal) {
      suffix += ']]';
    }
    if (codeFence) suffix += codeFence;
    if (underline) suffix += '</u>';
    if (strikethrough) suffix += '~~';
    if (bold && italic) {
      suffix += '***';
    } else if (bold) {
      suffix += '**';
    } else if (italic) {
      suffix += '*';
    }

    parts.push(`${prefix}${body}${suffix}`);
  }

  return parts.join('');
}

function escapeTablePipes(input: string): string {
  if (!input.includes('|')) return input;
  let out = '';
  let idx = 0;
  while (idx < input.length) {
    if (input[idx] === '\\' && idx + 1 < input.length) {
      out += input.slice(idx, idx + 2);
      idx += 2;
      continue;
    }
    out += input[idx] === '|' ? '\\|' : input[idx];
    idx += 1;
  }
  return out;
}

function serializeTableNode(
  node: AppFlowyNode,
  data: Record<string, unknown>
): string {
  const colsLen = typeof data.colsLen === 'number' ? data.colsLen : 0;
  const rowsLen = typeof data.rowsLen === 'number' ? data.rowsLen : 0;
  const children = Array.isArray(node.children) ? node.children : [];

  if (colsLen <= 0 || rowsLen <= 0) {
    return '';
  }

  const rowLines: string[] = [];
  for (let r = 0; r < rowsLen; r += 1) {
    const cells: string[] = [];
    for (let c = 0; c < colsLen; c += 1) {
      let cellNode: AppFlowyNode | null = null;
      for (const rawCell of children) {
        const candidate = asRecord(rawCell) as AppFlowyNode | null;
        if (!candidate) continue;
        const cellData = asRecord(candidate.data);
        if (cellData?.colPosition === c && cellData?.rowPosition === r) {
          cellNode = candidate;
          break;
        }
      }

      let cellText = '';
      if (cellNode) {
        const cellChildren = Array.isArray(cellNode.children)
          ? cellNode.children
          : [];
        if (cellChildren.length > 0) {
          const cellParts = cellChildren.map((child) => {
            const childObj = asRecord(child);
            const childData = childObj ? asRecord(childObj.data) : null;
            return childData ? serializeInlineDelta(childData.delta) : '';
          });
          cellText = cellParts.join(' ').replace(/\n/g, ' ').trim();
        }
      }
      cellText = escapeTablePipes(cellText);
      cells.push(cellText.length === 0 ? ' ' : cellText);
    }
    rowLines.push(`| ${cells.join(' | ')} |`);
  }

  const separator = `| ${Array.from({ length: colsLen }, () => '---').join(' | ')} |`;
  rowLines.splice(1, 0, separator);
  return rowLines.join('\n');
}

function isListType(type: string): boolean {
  return (
    type === 'bulleted_list' ||
    type === 'numbered_list' ||
    type === 'todo_list'
  );
}

function encodeNode(node: AppFlowyNode, explicitNumber: number): string {
  const type = typeof node.type === 'string' ? node.type : '';
  const data = asRecord(node.data) ?? {};
  const children = Array.isArray(node.children) ? node.children : [];

  switch (type) {
    case 'heading': {
      const rawLevel = typeof data.level === 'number' ? data.level : 1;
      const level = Math.max(1, Math.min(3, Math.round(rawLevel)));
      const text = serializeInlineDelta(data.delta);
      const childText =
        children.length > 0 ? encodeNodes(children, '  ') : '';
      const headingLine = `${'#'.repeat(level)} ${text}`;
      return childText ? `${headingLine}\n${childText}` : headingLine;
    }
    case 'paragraph': {
      const text = serializeInlineDelta(data.delta);
      const childText =
        children.length > 0 ? encodeNodes(children, '  ') : '';
      if (!text && !childText) {
        return '';
      }
      return childText ? `${text}\n${childText}` : text;
    }
    case 'bulleted_list': {
      const text = serializeInlineDelta(data.delta);
      const childText =
        children.length > 0 ? encodeNodes(children, '  ') : '';
      return childText ? `- ${text}\n${childText}` : `- ${text}`;
    }
    case 'todo_list': {
      const checked = data.checked === true;
      const prefix = checked ? '- [x]' : '- [ ]';
      const text = serializeInlineDelta(data.delta);
      const childText =
        children.length > 0 ? encodeNodes(children, '  ') : '';
      return childText ? `${prefix} ${text}\n${childText}` : `${prefix} ${text}`;
    }
    case 'numbered_list': {
      const text = serializeInlineDelta(data.delta);
      const childIndent = ' '.repeat(`${explicitNumber}. `.length);
      const childText =
        children.length > 0 ? encodeNodes(children, childIndent) : '';
      return childText
        ? `${explicitNumber}. ${text}\n${childText}`
        : `${explicitNumber}. ${text}`;
    }
    case 'quote': {
      const text = serializeInlineDelta(data.delta);
      const quoteLines = text
        .split('\n')
        .map((line) => `> ${line}`)
        .join('\n');
      const childText =
        children.length > 0 ? encodeNodes(children, '> ') : '';
      return childText ? `${quoteLines}\n${childText}` : quoteLines;
    }
    case 'divider': {
      return '---';
    }
    case 'code': {
      const lang = typeof data.language === 'string' ? data.language.trim() : '';
      let code = deltaPlainText(data.delta).replace(/\r\n/g, '\n');
      if (code.endsWith('\n')) {
        code = code.slice(0, -1);
      }
      const maxRun = longestBacktickRun(code);
      const fence = '`'.repeat(maxRun >= 3 ? maxRun + 1 : 3);
      return `${fence}${lang}\n${code}\n${fence}`;
    }
    case 'table': {
      return serializeTableNode(node, data);
    }
    default: {
      const fallbackText =
        serializeInlineDelta(data.delta) ||
        (typeof data.url === 'string' ? data.url : '') ||
        (typeof data.text === 'string' ? data.text : '');
      const childText =
        children.length > 0 ? encodeNodes(children, '  ') : '';
      if (!fallbackText) return childText;
      return childText ? `${fallbackText}\n${childText}` : fallbackText;
    }
  }
}

function encodeNodes(nodes: unknown[], indent = ''): string {
  const parts: string[] = [];
  let numberedIndex = 1;

  for (let i = 0; i < nodes.length; i += 1) {
    const node = asRecord(nodes[i]) as AppFlowyNode | null;
    if (!node) continue;
    const type = typeof node.type === 'string' ? node.type : '';
    const data = asRecord(node.data) ?? {};

    let currentNumber = 1;
    if (type === 'numbered_list') {
      currentNumber =
        typeof data.number === 'number' && Number.isFinite(data.number)
          ? Math.round(data.number)
          : numberedIndex;
      numberedIndex = currentNumber + 1;
    } else {
      numberedIndex = 1;
    }

    const encoded = encodeNode(node, currentNumber);
    if (!encoded) {
      continue;
    }

    if (parts.length > 0) {
      const prevNode = i > 0 ? (asRecord(nodes[i - 1]) as AppFlowyNode | null) : null;
      const prevType = prevNode && typeof prevNode.type === 'string' ? prevNode.type : '';
      if (isListType(type) && prevType === type) {
        parts.push('\n');
      } else if (type === 'quote' && prevType === 'quote') {
        parts.push('\n>\n');
      } else {
        parts.push('\n\n');
      }
    }

    if (!indent) {
      parts.push(encoded);
    } else {
      const indented = encoded
        .split('\n')
        .map((line) => (line.length === 0 ? line : `${indent}${line}`))
        .join('\n');
      parts.push(indented);
    }
  }

  return parts.join('');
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
    const encoded = encodeNodes(parsed.document.children, '');
    return encoded.replace(/\r\n/g, '\n').replace(/\n+$/, '');
  } catch {
    return raw;
  }
}
