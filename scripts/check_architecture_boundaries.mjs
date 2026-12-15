#!/usr/bin/env node
import fs from 'fs';
import path from 'path';
import { fileURLToPath, pathToFileURL } from 'url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const defaultRootDir = path.resolve(__dirname, '..');

const GENERATED_FILES = new Set([
  'flutter_app/lib/core/shared_foundation.dart',
  'flutter_app/lib/core/shared_foundation_core.dart',
]);

const DART_PACKAGE_NAME = 'personal_management_app';

function normalizeRelPath(relPath) {
  return relPath.replace(/\\/g, '/').replace(/^\/+/, '');
}

function isWildcardOrBroadPattern(value) {
  return /[*?[\]{}!]/.test(value) || value.endsWith('/');
}

function isPlainObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

/**
 * Character-level lexer for TypeScript and Dart.
 * Strips single-line and block comments (including Dart nested block comments)
 * WITHOUT modifying or being fooled by string literals.
 * Emits tokens { type: 'ident' | 'string' | 'punct', value, line }.
 */
export function tokenizeSource(source, { language }) {
  const isDart = language === 'dart';
  const tokens = [];
  const len = source.length;
  let i = 0;
  let line = 1;

  // Stack for TS template literal `${ ... }` brace nesting:
  // each entry stores brace depth at which the template expression resumes.
  const templateBraceDepths = [];
  let braceDepth = 0;

  const isIdentStart = (ch) => /[A-Za-z_$]/.test(ch);
  const isIdentPart = (ch) => /[A-Za-z0-9_$]/.test(ch);

  const readQuoted = (quote, { multiline = false, raw = false } = {}) => {
    const startLine = line;
    let value = '';
    while (i < len) {
      if (multiline) {
        if (source.slice(i, i + 3) === quote.repeat(3)) {
          i += 3;
          return { type: 'string', value, line: startLine };
        }
      } else if (source[i] === quote) {
        i += 1;
        return { type: 'string', value, line: startLine };
      }

      const ch = source[i];
      if (!raw && ch === '\\' && i + 1 < len) {
        const next = source[i + 1];
        if (next === '\n') line += 1;
        value += next;
        i += 2;
        continue;
      }
      if (!multiline && (ch === '\n' || ch === '\r')) {
        // Unterminated single-line string; stop safely at line boundary
        return { type: 'string', value, line: startLine };
      }
      if (ch === '\n') line += 1;
      value += ch;
      i += 1;
    }
    return { type: 'string', value, line: startLine };
  };

  const readTsTemplateChunk = (startLine) => {
    let value = '';
    while (i < len) {
      const ch = source[i];
      if (ch === '`') {
        i += 1;
        return { type: 'string', value, line: startLine, terminated: true };
      }
      if (ch === '$' && source[i + 1] === '{') {
        i += 2;
        braceDepth += 1;
        templateBraceDepths.push(braceDepth);
        return { type: 'string', value, line: startLine, terminated: false };
      }
      if (ch === '\\' && i + 1 < len) {
        if (source[i + 1] === '\n') line += 1;
        value += source[i + 1];
        i += 2;
        continue;
      }
      if (ch === '\n') line += 1;
      value += ch;
      i += 1;
    }
    return { type: 'string', value, line: startLine, terminated: true };
  };

  while (i < len) {
    const ch = source[i];

    // Whitespace
    if (ch === ' ' || ch === '\t' || ch === '\r' || ch === '\n') {
      if (ch === '\n') line += 1;
      i += 1;
      continue;
    }

    // Line comment
    if (ch === '/' && source[i + 1] === '/') {
      i += 2;
      while (i < len && source[i] !== '\n') {
        i += 1;
      }
      continue;
    }

    // Block comment (nested in Dart, flat in TS)
    if (ch === '/' && source[i + 1] === '*') {
      i += 2;
      let depth = 1;
      while (i < len && depth > 0) {
        if (isDart && source[i] === '/' && source[i + 1] === '*') {
          depth += 1;
          i += 2;
          continue;
        }
        if (source[i] === '*' && source[i + 1] === '/') {
          depth -= 1;
          i += 2;
          continue;
        }
        if (source[i] === '\n') line += 1;
        i += 1;
      }
      continue;
    }

    // Dart raw strings: r'...', r"...", r'''...''', r"""..."""
    if (isDart && ch === 'r' && (source[i + 1] === "'" || source[i + 1] === '"')) {
      const q = source[i + 1];
      if (source.slice(i + 1, i + 4) === q.repeat(3)) {
        i += 4;
        tokens.push(readQuoted(q, { multiline: true, raw: true }));
      } else {
        i += 2;
        tokens.push(readQuoted(q, { multiline: false, raw: true }));
      }
      continue;
    }

    // Standard / triple strings
    if (ch === "'" || ch === '"') {
      if (isDart && source.slice(i, i + 3) === ch.repeat(3)) {
        i += 3;
        tokens.push(readQuoted(ch, { multiline: true, raw: false }));
      } else {
        i += 1;
        tokens.push(readQuoted(ch, { multiline: false, raw: false }));
      }
      continue;
    }

    // TypeScript template literals
    if (!isDart && ch === '`') {
      const startLine = line;
      i += 1;
      const chunk = readTsTemplateChunk(startLine);
      tokens.push({ type: 'string', value: chunk.value, line: chunk.line });
      continue;
    }

    // Braces (including template literal continuation)
    if (ch === '{') {
      braceDepth += 1;
      tokens.push({ type: 'punct', value: '{', line });
      i += 1;
      continue;
    }
    if (ch === '}') {
      if (
        !isDart &&
        templateBraceDepths.length > 0 &&
        templateBraceDepths[templateBraceDepths.length - 1] === braceDepth
      ) {
        templateBraceDepths.pop();
        braceDepth -= 1;
        i += 1;
        const startLine = line;
        const nextChunk = readTsTemplateChunk(startLine);
        tokens.push({ type: 'string', value: nextChunk.value, line: nextChunk.line });
        continue;
      }
      braceDepth = Math.max(0, braceDepth - 1);
      tokens.push({ type: 'punct', value: '}', line });
      i += 1;
      continue;
    }

    // Identifiers
    if (isIdentStart(ch)) {
      const startLine = line;
      let j = i + 1;
      while (j < len && isIdentPart(source[j])) j += 1;
      tokens.push({ type: 'ident', value: source.slice(i, j), line: startLine });
      i = j;
      continue;
    }

    // Numeric literal (consume cleanly so dots inside floats aren't confused with member access)
    if (/[0-9]/.test(ch)) {
      const startLine = line;
      let j = i + 1;
      while (j < len && /[0-9A-Za-z_.]/.test(source[j])) j += 1;
      tokens.push({ type: 'number', value: source.slice(i, j), line: startLine });
      i = j;
      continue;
    }

    // Punctuation
    tokens.push({ type: 'punct', value: ch, line });
    i += 1;
  }

  return tokens;
}

export function extractDartDirectives(source) {
  const tokens = tokenizeSource(source, { language: 'dart' });
  const directives = [];

  for (let i = 0; i < tokens.length; i += 1) {
    const tok = tokens[i];
    const prev = tokens[i - 1];
    const next = tokens[i + 1];
    if (
      tok.type === 'ident' &&
      (tok.value === 'import' || tok.value === 'export' || tok.value === 'part') &&
      !(prev?.type === 'punct' && prev.value === '.') &&
      next?.type === 'string'
    ) {
      const kind = tok.value;
      let j = i + 1;
      for (; j < tokens.length; j += 1) {
        const inner = tokens[j];
        if (inner.type === 'punct' && inner.value === ';') {
          break;
        }
        if (inner.type === 'string') {
          directives.push({
            kind,
            specifier: inner.value,
            line: inner.line,
          });
        }
      }
      i = j;
    }
  }

  return { tokens, directives };
}

function resolveDartImport(sourceRelPath, specifier) {
  if (specifier.startsWith('dart:')) {
    return { type: 'sdk', name: specifier };
  }
  if (specifier.startsWith('package:')) {
    const rest = specifier.slice('package:'.length);
    const slashIdx = rest.indexOf('/');
    const pkgName = slashIdx === -1 ? rest : rest.slice(0, slashIdx);
    const innerPath = slashIdx === -1 ? '' : rest.slice(slashIdx + 1);
    if (pkgName === DART_PACKAGE_NAME) {
      return {
        type: 'repo-file',
        path: normalizeRelPath(path.posix.join('flutter_app/lib', innerPath)),
      };
    }
    return { type: 'package', name: specifier, packageName: pkgName };
  }
  const baseDir = path.posix.dirname(sourceRelPath);
  return {
    type: 'repo-file',
    path: normalizeRelPath(path.posix.normalize(path.posix.join(baseDir, specifier))),
  };
}

function listFilesRecursively(dirPath, predicate) {
  if (!fs.existsSync(dirPath)) return [];
  const results = [];
  for (const entry of fs.readdirSync(dirPath, { withFileTypes: true })) {
    const full = path.join(dirPath, entry.name);
    if (entry.isDirectory()) {
      results.push(...listFilesRecursively(full, predicate));
    } else if (predicate(entry.name, full)) {
      results.push(full);
    }
  }
  return results;
}

export function loadAndValidateAllowlist(rootDir, { requireAllowlist = true } = {}) {
  const allowlistPath = path.join(rootDir, 'scripts', 'architecture_allowlist.json');
  if (!fs.existsSync(allowlistPath)) {
    if (requireAllowlist) {
      throw new Error(`Missing architecture allowlist: ${allowlistPath}`);
    }
    return new Map();
  }

  let parsed;
  try {
    parsed = JSON.parse(fs.readFileSync(allowlistPath, 'utf8'));
  } catch (err) {
    throw new Error(`Invalid JSON in scripts/architecture_allowlist.json: ${err.message}`);
  }

  if (!isPlainObject(parsed) || !Array.isArray(parsed.exceptions)) {
    throw new Error('scripts/architecture_allowlist.json must be an object with an "exceptions" array.');
  }

  const byKey = new Map();
  for (let i = 0; i < parsed.exceptions.length; i += 1) {
    const entry = parsed.exceptions[i];
    const prefix = `exceptions[${i}]`;
    if (!isPlainObject(entry)) {
      throw new Error(`Invalid ${prefix} in scripts/architecture_allowlist.json: expected object.`);
    }
    for (const field of ['source', 'target', 'rule', 'responsibleLayer', 'reason', 'adrOrDoc']) {
      if (typeof entry[field] !== 'string' || entry[field].trim().length === 0) {
        throw new Error(
          `Invalid scripts/architecture_allowlist.json entry "${prefix}.${field}": expected non-empty string.`
        );
      }
    }
    if (isWildcardOrBroadPattern(entry.source) || isWildcardOrBroadPattern(entry.target)) {
      throw new Error(
        `Overly broad or wildcard exception rejected in scripts/architecture_allowlist.json (${prefix}): ` +
          `source="${entry.source}", target="${entry.target}". Exact file/import boundaries are required.`
      );
    }

    const docAbs = path.resolve(rootDir, entry.adrOrDoc);
    const docRel = path.relative(rootDir, docAbs);
    if (docRel.startsWith('..') || path.isAbsolute(docRel) || !fs.existsSync(docAbs)) {
      throw new Error(
        `Invalid ${prefix}.adrOrDoc in scripts/architecture_allowlist.json: ` +
          `"${entry.adrOrDoc}" does not resolve to an existing documentation or ADR file.`
      );
    }

    const sourceNorm = normalizeRelPath(entry.source);
    const targetNorm = normalizeRelPath(entry.target);
    const key = `${entry.rule}::${sourceNorm}::${targetNorm}`;
    if (byKey.has(key)) {
      throw new Error(`Duplicate allowlist entry in scripts/architecture_allowlist.json: ${key}`);
    }
    byKey.set(key, { ...entry, source: sourceNorm, target: targetNorm });
  }

  return byKey;
}

function getFlutterLayer(relPath) {
  if (relPath === 'flutter_app/lib/main.dart') return 'entry';
  if (relPath.startsWith('flutter_app/lib/domain/')) return 'domain';
  if (relPath.startsWith('flutter_app/lib/application/')) return 'application';
  if (relPath.startsWith('flutter_app/lib/data/')) return 'data';
  if (relPath.startsWith('flutter_app/lib/services/')) return 'services';
  if (relPath.startsWith('flutter_app/lib/ui/')) return 'presentation';
  if (relPath.startsWith('flutter_app/lib/core/theme/')) return 'core-theme';
  if (relPath.startsWith('flutter_app/lib/core/')) return 'core';
  return 'other';
}

function isExcludedDartFile(relPath) {
  if (GENERATED_FILES.has(relPath)) return true;
  if (relPath.endsWith('_test.dart') || relPath.endsWith('.g.dart')) return true;
  return false;
}

export function checkArchitectureBoundaries({
  rootDir = defaultRootDir,
  silent = false,
  requireAllowlist = true,
} = {}) {
  const allowlist = loadAndValidateAllowlist(rootDir, { requireAllowlist });
  const violations = [];
  let checkedDartFiles = 0;

  const recordViolation = ({ rule, source, target, line, message }) => {
    const key = `${rule}::${normalizeRelPath(source)}::${normalizeRelPath(target)}`;
    if (allowlist.has(key)) {
      return;
    }
    violations.push(`[${rule}] ${source}:${line} -> ${target}: ${message}`);
  };

  // 1. Flutter boundary analysis
  const flutterLibDir = path.join(rootDir, 'flutter_app', 'lib');
  const dartFiles = listFilesRecursively(flutterLibDir, (name) => name.endsWith('.dart'));
  for (const absPath of dartFiles) {
    const relPath = normalizeRelPath(path.relative(rootDir, absPath));
    if (isExcludedDartFile(relPath)) continue;
    checkedDartFiles += 1;

    const layer = getFlutterLayer(relPath);
    const source = fs.readFileSync(absPath, 'utf8');
    const { directives } = extractDartDirectives(source);

    for (const dir of directives) {
      const resolved = resolveDartImport(relPath, dir.specifier);
      const targetStr = resolved.type === 'repo-file' ? resolved.path : dir.specifier;

      // Global Flutter isolation: never import Web src/ or design_assets/
      if (
        (resolved.type === 'repo-file' &&
          (resolved.path.startsWith('src/') || resolved.path.startsWith('design_assets/'))) ||
        dir.specifier.includes('/src/') ||
        dir.specifier.includes('/design_assets/')
      ) {
        recordViolation({
          rule: 'flutter-cross-platform-isolation',
          source: relPath,
          target: targetStr,
          line: dir.line,
          message: 'Flutter library code must never import Web src/ or design_assets/.',
        });
        continue;
      }

      if (layer === 'domain') {
        const isForbiddenSdk = dir.specifier === 'dart:ui';
        const isForbiddenPkg =
          dir.specifier.startsWith('package:flutter/') ||
          dir.specifier.startsWith('package:drift/') ||
          dir.specifier.startsWith('package:sqflite/') ||
          dir.specifier.startsWith('package:sqlite3/');
        const isForbiddenRepo =
          resolved.type === 'repo-file' &&
          (resolved.path.startsWith('flutter_app/lib/ui/') ||
            resolved.path.startsWith('flutter_app/lib/application/') ||
            resolved.path.startsWith('flutter_app/lib/data/') ||
            resolved.path.startsWith('flutter_app/lib/services/') ||
            resolved.path === 'flutter_app/lib/core/shared_foundation.dart' ||
            resolved.path === 'flutter_app/lib/core/shared_foundation_bridge.dart' ||
            resolved.path.startsWith('flutter_app/lib/core/theme/'));
        if (isForbiddenSdk || isForbiddenPkg || isForbiddenRepo) {
          recordViolation({
            rule: 'flutter-domain-purity',
            source: relPath,
            target: targetStr,
            line: dir.line,
            message:
              'Flutter domain code must not depend on UI frameworks, Drift/SQLite, presentation, application, data, or services.',
          });
        }
      } else if (layer === 'application') {
        const isForbiddenUiPkg =
          dir.specifier === 'dart:ui' ||
          dir.specifier === 'package:flutter/material.dart' ||
          dir.specifier === 'package:flutter/cupertino.dart' ||
          dir.specifier === 'package:flutter/widgets.dart';
        const isForbiddenDbPkg =
          dir.specifier.startsWith('package:drift/') ||
          dir.specifier.startsWith('package:sqflite/') ||
          dir.specifier.startsWith('package:sqlite3/');
        const isForbiddenRepo =
          resolved.type === 'repo-file' &&
          (resolved.path.startsWith('flutter_app/lib/ui/') ||
            resolved.path.startsWith('flutter_app/lib/data/') ||
            resolved.path.startsWith('flutter_app/lib/services/') ||
            resolved.path === 'flutter_app/lib/core/shared_foundation.dart' ||
            resolved.path === 'flutter_app/lib/core/shared_foundation_bridge.dart' ||
            resolved.path.startsWith('flutter_app/lib/core/theme/'));
        if (isForbiddenUiPkg || isForbiddenDbPkg || isForbiddenRepo) {
          recordViolation({
            rule: 'flutter-application-boundary',
            source: relPath,
            target: targetStr,
            line: dir.line,
            message:
              'Flutter application controllers must not depend on presentation UI, AppStateManager, or database implementations.',
          });
        }
      } else if (layer === 'data' || layer === 'services') {
        const isForbiddenUiPkg =
          dir.specifier === 'package:flutter/material.dart' ||
          dir.specifier === 'package:flutter/cupertino.dart' ||
          dir.specifier === 'package:flutter/widgets.dart';
        const isForbiddenRepo =
          resolved.type === 'repo-file' &&
          (resolved.path.startsWith('flutter_app/lib/ui/') ||
            resolved.path.startsWith('flutter_app/lib/application/') ||
            resolved.path === 'flutter_app/lib/core/shared_foundation.dart' ||
            resolved.path.startsWith('flutter_app/lib/core/theme/'));
        if (isForbiddenUiPkg || isForbiddenRepo) {
          recordViolation({
            rule: `flutter-${layer}-boundary`,
            source: relPath,
            target: targetStr,
            line: dir.line,
            message: `Flutter ${layer} layer must not depend on UI widgets, presentation, or application controllers.`,
          });
        }
      } else if (layer === 'presentation' || layer === 'entry') {
        const isForbiddenDbPkg =
          dir.specifier.startsWith('package:drift/') ||
          dir.specifier.startsWith('package:sqflite/') ||
          dir.specifier.startsWith('package:sqlite3/');
        const isForbiddenData =
          resolved.type === 'repo-file' && resolved.path.startsWith('flutter_app/lib/data/');
        if (isForbiddenDbPkg || isForbiddenData) {
          recordViolation({
            rule: 'flutter-ui-no-data',
            source: relPath,
            target: targetStr,
            line: dir.line,
            message:
              'Presentation layer must use controllers/contracts rather than importing Drift or data/ directly (outside narrow composition-root allowlist).',
          });
        }
      } else if (layer === 'core' || layer === 'core-theme') {
        const isForbiddenRepo =
          resolved.type === 'repo-file' &&
          (resolved.path.startsWith('flutter_app/lib/ui/') ||
            resolved.path.startsWith('flutter_app/lib/application/') ||
            resolved.path.startsWith('flutter_app/lib/data/') ||
            resolved.path.startsWith('flutter_app/lib/services/') ||
            resolved.path.startsWith('flutter_app/lib/domain/'));
        if (isForbiddenRepo) {
          recordViolation({
            rule: 'flutter-core-isolation',
            source: relPath,
            target: targetStr,
            line: dir.line,
            message: 'Flutter core layer must remain independent of UI, application, data, services, and domain.',
          });
        }
      }
    }
  }

  // Check flutter_app/pubspec.yaml does not bundle src/ or design_assets/
  const pubspecPath = path.join(rootDir, 'flutter_app', 'pubspec.yaml');
  if (fs.existsSync(pubspecPath)) {
    const pubspecLines = fs.readFileSync(pubspecPath, 'utf8').split('\n');
    for (let idx = 0; idx < pubspecLines.length; idx += 1) {
      const lineText = pubspecLines[idx].replace(/#.*$/, '');
      if (/(^|\s|['"])(\.\.\/)?(src|design_assets)\//.test(lineText)) {
        recordViolation({
          rule: 'flutter-cross-platform-isolation',
          source: 'flutter_app/pubspec.yaml',
          target: lineText.trim(),
          line: idx + 1,
          message: 'flutter_app/pubspec.yaml must never bundle src/ or design_assets/.',
        });
      }
    }
  }

  // 2. Guard against reintroducing retired Web Preview artifacts (ADR-020)
  for (const retiredRel of ['src', 'public', 'index.html', 'vite.config.ts', 'tsconfig.json']) {
    if (fs.existsSync(path.join(rootDir, retiredRel))) {
      violations.push(
        `[retired-web-preview] ${retiredRel}:1 -> ADR-020: Web Preview has been retired; Flutter Android is the sole Daywell application.`
      );
    }
  }

  if (violations.length > 0) {
    throw new Error(
      `Architecture dependency-boundary violation(s) detected (${violations.length}):\n  - ${violations.join('\n  - ')}`
    );
  }

  if (!silent) {
    console.log(
      `[check_architecture_boundaries] Passed (${checkedDartFiles} Dart files checked, ${allowlist.size} documented allowlist edges).`
    );
  }

  return {
    passed: true,
    checkedDartFiles,
    allowlistCount: allowlist.size,
  };
}

const isCliEntry =
  Boolean(process.argv[1]) &&
  pathToFileURL(fs.realpathSync(process.argv[1])).href === pathToFileURL(fs.realpathSync(__filename)).href;

if (isCliEntry) {
  try {
    const rootFlagIdx = process.argv.indexOf('--root');
    const cliRootDir =
      rootFlagIdx !== -1 && process.argv[rootFlagIdx + 1]
        ? path.resolve(process.argv[rootFlagIdx + 1])
        : defaultRootDir;
    checkArchitectureBoundaries({ rootDir: cliRootDir });
  } catch (err) {
    console.error(`[check_architecture_boundaries] ERROR: ${err.message}`);
    process.exit(1);
  }
}
