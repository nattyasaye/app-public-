#!/usr/bin/env node
import fs from 'fs';
import path from 'path';
import { fileURLToPath, pathToFileURL } from 'url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const defaultRootDir = path.resolve(__dirname, '..');

function normalizeRelPath(relPath) {
  return relPath.replace(/\\/g, '/').replace(/^\/+/, '');
}

function isPlainObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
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

/**
 * Strips comments while preserving line numbers (replacing comment characters with spaces,
 * preserving newlines) and preserving string literals verbatim so Tailwind classes or
 * Dart code patterns inside strings/templates are still scanned cleanly.
 */
function stripCommentsPreservingStringsAndLines(source, { language }) {
  const isDart = language === 'dart';
  const len = source.length;
  let out = '';
  let i = 0;

  while (i < len) {
    const ch = source[i];

    // Line comment (TS/Dart; CSS uses /* ... */ only)
    if (!language.startsWith('css') && ch === '/' && source[i + 1] === '/') {
      out += '  ';
      i += 2;
      while (i < len && source[i] !== '\n') {
        out += ' ';
        i += 1;
      }
      continue;
    }

    // Block comment
    if (ch === '/' && source[i + 1] === '*') {
      out += '  ';
      i += 2;
      let depth = 1;
      while (i < len && depth > 0) {
        if (isDart && source[i] === '/' && source[i + 1] === '*') {
          depth += 1;
          out += '  ';
          i += 2;
          continue;
        }
        if (source[i] === '*' && source[i + 1] === '/') {
          depth -= 1;
          out += '  ';
          i += 2;
          continue;
        }
        out += source[i] === '\n' ? '\n' : ' ';
        i += 1;
      }
      continue;
    }

    // Preserve string quotes so comments inside strings don't look like code comments
    if (ch === "'" || ch === '"' || (!isDart && !language.startsWith('css') && ch === '`')) {
      const quote = ch;
      const isTripleDart = isDart && source.slice(i, i + 3) === quote.repeat(3);
      if (isTripleDart) {
        out += quote.repeat(3);
        i += 3;
        while (i < len) {
          if (source.slice(i, i + 3) === quote.repeat(3)) {
            out += quote.repeat(3);
            i += 3;
            break;
          }
          if (source[i] === '\\' && i + 1 < len) {
            out += source[i] + source[i + 1];
            i += 2;
            continue;
          }
          out += source[i];
          i += 1;
        }
        continue;
      }

      out += quote;
      i += 1;
      while (i < len) {
        const sc = source[i];
        if (sc === '\\' && i + 1 < len) {
          out += sc + source[i + 1];
          i += 2;
          continue;
        }
        out += sc;
        i += 1;
        if (sc === quote) break;
      }
      continue;
    }

    out += ch;
    i += 1;
  }

  return out;
}

function loadAllowlist(rootDir) {
  const allowlistPath = path.join(rootDir, 'scripts', 'ui_consistency_allowlist.json');
  if (!fs.existsSync(allowlistPath)) {
    throw new Error(`Missing UI consistency allowlist: ${allowlistPath}`);
  }
  const parsed = JSON.parse(fs.readFileSync(allowlistPath, 'utf8'));
  if (!isPlainObject(parsed) || !isPlainObject(parsed.flutter)) {
    throw new Error('scripts/ui_consistency_allowlist.json must contain a "flutter" object.');
  }
  const forbiddenAllowlist = new Set(
    (parsed.flutter.forbiddenAllowlistFiles || []).map((f) => normalizeRelPath(f))
  );
  const rawColorsAllowlist = new Map();
  for (const [rel, meta] of Object.entries(parsed.flutter.rawColorsAllowlist || {})) {
    const norm = normalizeRelPath(rel);
    if (/[*?[\]{}!]/.test(norm)) {
      throw new Error(`Invalid wildcard in ui_consistency_allowlist.json flutter.rawColorsAllowlist: ${rel}`);
    }
    if (forbiddenAllowlist.has(norm)) {
      throw new Error(
        `Migrated screen "${norm}" is forbidden from ui_consistency_allowlist.json flutter.rawColorsAllowlist.`
      );
    }
    if (!isPlainObject(meta) || typeof meta.maxCount !== 'number' || meta.maxCount < 0) {
      throw new Error(`Invalid allowlist maxCount for "${norm}" in ui_consistency_allowlist.json.`);
    }
    rawColorsAllowlist.set(norm, meta);
  }
  return {
    exemptColorsTransparent: Boolean(parsed.flutter.exemptColorsTransparent),
    rawColorsAllowlist,
  };
}

function toDartDoubleLiteral(value) {
  const num = Number(value);
  return Number.isInteger(num) ? `${num}.0` : String(num);
}

function verifyDesignTokenParity(rootDir, errors) {
  const tokensJsonPath = path.join(rootDir, 'shared_foundation', 'design_tokens.json');
  const dartTokensPath = path.join(rootDir, 'flutter_app', 'lib', 'core', 'shared_foundation.dart');

  for (const p of [tokensJsonPath, dartTokensPath]) {
    if (!fs.existsSync(p)) {
      errors.push(`[token-drift] Missing required design token file: ${normalizeRelPath(path.relative(rootDir, p))}`);
      return;
    }
  }

  const tokens = JSON.parse(fs.readFileSync(tokensJsonPath, 'utf8'));
  const dartText = fs.readFileSync(dartTokensPath, 'utf8');

  if (!dartText.includes(`tokenVersion = '${tokens.version}';`)) {
    errors.push(`[token-drift] flutter_app/lib/core/shared_foundation.dart tokenVersion does not match design_tokens.json (${tokens.version}).`);
  }

  const expectedDartColors = {
    primaryEmerald: tokens.colors.primary.emerald,
    primaryEmeraldDark: tokens.colors.primary.emeraldDark,
    primaryEmeraldLight: tokens.colors.primary.emeraldLight,
    primaryDarkMode: tokens.colors.primary.darkMode,
    onPrimaryLight: tokens.colors.primary.onLight,
    onPrimaryDark: tokens.colors.primary.onDark,
    tintLight: tokens.colors.primary.tintLight,
    tintDark: tokens.colors.primary.tintDark,
    secondaryMint: tokens.colors.secondary.mint,
    secondaryMintDark: tokens.colors.secondary.mintDark,
    secondaryMintLight: tokens.colors.secondary.mintLight,
    onSecondaryLight: tokens.colors.secondary.onLight,
    onSecondaryDark: tokens.colors.secondary.onDark,
    canvasLight: tokens.colors.surface.canvasLight,
    canvasDark: tokens.colors.surface.canvasDark,
    surfaceSubtleLight: tokens.colors.surface.subtleLight,
    surfaceSubtleDark: tokens.colors.surface.subtleDark,
    cardLight: tokens.colors.surface.cardLight,
    cardDark: tokens.colors.surface.cardDark,
    elevatedLight: tokens.colors.surface.elevatedLight,
    elevatedDark: tokens.colors.surface.elevatedDark,
    borderLight: tokens.colors.surface.borderLight,
    borderDark: tokens.colors.surface.borderDark,
    dividerLight: tokens.colors.surface.dividerLight,
    dividerDark: tokens.colors.surface.dividerDark,
    groupedBackgroundLight: tokens.colors.surface.groupedBackgroundLight,
    groupedBackgroundDark: tokens.colors.surface.groupedBackgroundDark,
    groupedSecondaryBackgroundLight: tokens.colors.surface.groupedSecondaryBackgroundLight,
    groupedSecondaryBackgroundDark: tokens.colors.surface.groupedSecondaryBackgroundDark,
    groupedElevatedBackgroundLight: tokens.colors.surface.groupedElevatedBackgroundLight,
    groupedElevatedBackgroundDark: tokens.colors.surface.groupedElevatedBackgroundDark,
    separatorLight: tokens.colors.surface.separatorLight,
    separatorDark: tokens.colors.surface.separatorDark,
    opaqueSeparatorLight: tokens.colors.surface.opaqueSeparatorLight,
    opaqueSeparatorDark: tokens.colors.surface.opaqueSeparatorDark,
    fillPrimaryLight: tokens.colors.surface.fillPrimaryLight,
    fillPrimaryDark: tokens.colors.surface.fillPrimaryDark,
    fillSecondaryLight: tokens.colors.surface.fillSecondaryLight,
    fillSecondaryDark: tokens.colors.surface.fillSecondaryDark,
    fillTertiaryLight: tokens.colors.surface.fillTertiaryLight,
    fillTertiaryDark: tokens.colors.surface.fillTertiaryDark,
    textPrimaryLight: tokens.colors.text.primaryLight,
    textPrimaryDark: tokens.colors.text.primaryDark,
    textSecondaryLight: tokens.colors.text.secondaryLight,
    textSecondaryDark: tokens.colors.text.secondaryDark,
    textMutedLight: tokens.colors.text.mutedLight,
    textMutedDark: tokens.colors.text.mutedDark,
    textDisabledLight: tokens.colors.text.disabledLight,
    textDisabledDark: tokens.colors.text.disabledDark,
    labelPrimaryLight: tokens.colors.text.labelPrimaryLight,
    labelPrimaryDark: tokens.colors.text.labelPrimaryDark,
    labelSecondaryLight: tokens.colors.text.labelSecondaryLight,
    labelSecondaryDark: tokens.colors.text.labelSecondaryDark,
    labelTertiaryLight: tokens.colors.text.labelTertiaryLight,
    labelTertiaryDark: tokens.colors.text.labelTertiaryDark,
    labelQuaternaryLight: tokens.colors.text.labelQuaternaryLight,
    labelQuaternaryDark: tokens.colors.text.labelQuaternaryDark,
    semanticIncome: tokens.colors.semantic.income,
    semanticExpense: tokens.colors.semantic.expense,
    semanticTransfer: tokens.colors.semantic.transfer,
    semanticSuccess: tokens.colors.semantic.success,
    semanticError: tokens.colors.semantic.error,
    semanticWarning: tokens.colors.semantic.warning,
    semanticInfo: tokens.colors.semantic.info,
    destructiveLight: tokens.colors.semantic.destructiveLight,
    destructiveDark: tokens.colors.semantic.destructiveDark,
  };

  for (const [dartConst, hex] of Object.entries(expectedDartColors)) {
    const dartHex = `Color(0xFF${String(hex).slice(1).toUpperCase()})`;
    const re = new RegExp(`${dartConst}\\s*=\\s*\\n?\\s*${dartHex.replace(/[()]/g, '\\$&')}`);
    if (!re.test(dartText)) {
      errors.push(
        `[token-drift] flutter_app/lib/core/shared_foundation.dart ${dartConst} expected ${dartHex}.`
      );
    }
  }

  const expectedNumericConstants = {
    spacingXxs: tokens.spacing.xxs,
    spacingXs: tokens.spacing.xs,
    spacingSm: tokens.spacing.sm,
    spacingCompact: tokens.spacing.compact,
    spacingMd: tokens.spacing.md,
    spacingComfortable: tokens.spacing.comfortable,
    spacingLg: tokens.spacing.lg,
    spacingXl: tokens.spacing.xl,
    spacingXxl: tokens.spacing.xxl,
    radiusSm: tokens.radii.sm,
    radiusMd: tokens.radii.md,
    radiusLg: tokens.radii.lg,
    radiusXl: tokens.radii.xl,
    radiusSheet: tokens.radii.sheet,
    radiusFull: tokens.radii.full,
    layoutScreenMarginHorizontal: tokens.layout.screenMarginHorizontal,
    layoutGroupedListInsetHorizontal: tokens.layout.groupedListInsetHorizontal,
    layoutSmallRadius: tokens.layout.smallRadius,
    layoutGroupedSectionRadius: tokens.layout.groupedSectionRadius,
    layoutCardRadius: tokens.layout.cardRadius,
    layoutSheetTopRadius: tokens.layout.sheetTopRadius,
    layoutPillRadius: tokens.layout.pillRadius,
    layoutMinTouchTarget: tokens.layout.minTouchTarget,
    layoutStandardRowMinHeight: tokens.layout.standardRowMinHeight,
    layoutTwoLineRowMinHeight: tokens.layout.twoLineRowMinHeight,
    elevationNone: tokens.elevation.none,
    elevationLow: tokens.elevation.low,
    elevationMedium: tokens.elevation.medium,
    elevationHigh: tokens.elevation.high,
    shadowFloatingOpacityLight: tokens.shadows.floating.opacityLight,
    shadowFloatingOpacityDark: tokens.shadows.floating.opacityDark,
    shadowFloatingOffsetX: tokens.shadows.floating.offsetX,
    shadowFloatingOffsetY: tokens.shadows.floating.offsetY,
    shadowFloatingBlurRadius: tokens.shadows.floating.blurRadius,
    shadowFloatingSpreadRadius: tokens.shadows.floating.spreadRadius,
    breakpointMedium: tokens.breakpoints.medium,
    breakpointExpanded: tokens.breakpoints.expanded,
    breakpointMaxContentWidth: tokens.breakpoints.maxContentWidth,
    breakpointMaxWideWidth: tokens.breakpoints.maxWideWidth,
  };

  for (const [dartConst, numVal] of Object.entries(expectedNumericConstants)) {
    const expectedLiteral = toDartDoubleLiteral(numVal);
    const re = new RegExp(`${dartConst}\\s*=\\s*\\n?\\s*${expectedLiteral.replace('.', '\\.')};`);
    if (!re.test(dartText)) {
      errors.push(
        `[token-drift] flutter_app/lib/core/shared_foundation.dart ${dartConst} expected ${expectedLiteral}.`
      );
    }
  }

  const floatingShadow = tokens.shadows?.floating;
  if (floatingShadow) {
    const toAlphaHex = (opacity) =>
      Math.round(Number(opacity) * 255)
        .toString(16)
        .padStart(2, '0')
        .toUpperCase();
    const expectedShadowColors = {
      shadowFloatingColorLight: `Color(0x${toAlphaHex(floatingShadow.opacityLight)}${String(floatingShadow.colorLight).slice(1).toUpperCase()})`,
      shadowFloatingColorDark: `Color(0x${toAlphaHex(floatingShadow.opacityDark)}${String(floatingShadow.colorDark).slice(1).toUpperCase()})`,
    };
    for (const [dartConst, dartColorExpr] of Object.entries(expectedShadowColors)) {
      const re = new RegExp(`${dartConst}\\s*=\\s*\\n?\\s*${dartColorExpr.replace(/[()]/g, '\\$&')}`);
      if (!re.test(dartText)) {
        errors.push(
          `[token-drift] flutter_app/lib/core/shared_foundation.dart ${dartConst} expected ${dartColorExpr}.`
        );
      }
    }
  }

  for (const [role, spec] of Object.entries(tokens.typography?.scale ?? {})) {
    const fieldName = `type${role.charAt(0).toUpperCase()}${role.slice(1)}`;
    const expectedBlock =
      `static const SharedTextStyleToken ${fieldName} = SharedTextStyleToken(\n` +
      `    fontSize: ${toDartDoubleLiteral(spec.fontSize)},\n` +
      `    lineHeight: ${toDartDoubleLiteral(spec.lineHeight)},\n` +
      `    fontWeight: FontWeight.w${spec.fontWeight},\n` +
      `    letterSpacing: ${toDartDoubleLiteral(spec.letterSpacing)},\n` +
      `    fontFamilyRole: '${spec.fontFamily}',\n` +
      `    tabularFigures: ${spec.tabularFigures},\n` +
      `  );`;
    if (!dartText.includes(expectedBlock)) {
      errors.push(
        `[token-drift] flutter_app/lib/core/shared_foundation.dart ${fieldName} does not match design_tokens.json typography.scale.${role}.`
      );
    }
  }
}

function verifyFlutterUiColorCompliance(rootDir, allowlist, errors) {
  const uiDir = path.join(rootDir, 'flutter_app', 'lib', 'ui');
  const dartFiles = listFilesRecursively(uiDir, (name) => name.endsWith('.dart'));
  let checkedCount = 0;

  const rawColorHexRe = /Color\(\s*0x[0-9a-fA-F]+\s*\)/g;
  const materialColorsRe = /\bColors\.[a-zA-Z0-9_]+/g;

  for (const absPath of dartFiles) {
    const relPath = normalizeRelPath(path.relative(rootDir, absPath));
    if (relPath.endsWith('.g.dart') || relPath.endsWith('_test.dart')) continue;
    checkedCount += 1;

    const raw = fs.readFileSync(absPath, 'utf8');
    const stripped = stripCommentsPreservingStringsAndLines(raw, { language: 'dart' });
    const lines = stripped.split('\n');

    let materialColorHits = [];
    for (let idx = 0; idx < lines.length; idx += 1) {
      const hexHits = lines[idx].match(rawColorHexRe);
      if (hexHits && hexHits.length > 0) {
        errors.push(
          `[flutter-raw-color-hex] ${relPath}:${idx + 1} contains forbidden raw Color(0x...) literal: ${hexHits.join(', ')}. Use SharedDesignTokens or context.daywellColors.`
        );
      }
      const colorsHits = lines[idx].match(materialColorsRe) || [];
      for (const hit of colorsHits) {
        if (allowlist.exemptColorsTransparent && hit === 'Colors.transparent') {
          continue;
        }
        materialColorHits.push({ hit, line: idx + 1 });
      }
    }

    const allowedEntry = allowlist.rawColorsAllowlist.get(relPath);
    if (!allowedEntry) {
      if (materialColorHits.length > 0) {
        const preview = materialColorHits.slice(0, 4).map((m) => `${m.hit}@L${m.line}`).join(', ');
        errors.push(
          `[flutter-unallowlisted-colors] ${relPath} uses ${materialColorHits.length} unallowlisted Material Colors.* literal(s) (${preview}). Use Theme.of(context).colorScheme or context.daywellColors.`
        );
      }
    } else if (materialColorHits.length > allowedEntry.maxCount) {
      errors.push(
        `[flutter-allowlist-overflow] ${relPath} has ${materialColorHits.length} Material Colors.* literal(s), exceeding allowlist maxCount=${allowedEntry.maxCount}. Do not introduce new Colors.* literals.`
      );
    }
  }

  return checkedCount;
}

function verifyFlutterUiPrimitives(rootDir, errors) {
  const flutterWidgetsDir = path.join(rootDir, 'flutter_app', 'lib', 'ui', 'widgets');
  const flutterBarrelPath = path.join(flutterWidgetsDir, 'shared_ui_widgets.dart');

  if (!fs.existsSync(flutterBarrelPath)) {
    errors.push('[ui-primitives] Missing Flutter barrel flutter_app/lib/ui/widgets/shared_ui_widgets.dart.');
    return;
  }

  const flutterCombined = listFilesRecursively(flutterWidgetsDir, (n) => n.endsWith('.dart'))
    .map((f) => fs.readFileSync(f, 'utf8'))
    .join('\n');

  const requiredSharedFamilies = [
    { name: 'Button', flutterSymbol: 'class DaywellButton' },
    { name: 'IconButton', flutterSymbol: 'class DaywellIconButton' },
    { name: 'Card', flutterSymbol: 'class DaywellCard' },
    { name: 'SectionHeader', flutterSymbol: 'class DaywellSectionHeader' },
    { name: 'EmptyState', flutterSymbol: 'class DaywellEmptyState' },
    { name: 'StatusTone', flutterSymbol: 'enum DaywellStatusTone' },
    { name: 'StatusBadge', flutterSymbol: 'class DaywellStatusBadge' },
    { name: 'StatusBanner', flutterSymbol: 'class DaywellStatusBanner' },
    { name: 'LoadingIndicator', flutterSymbol: 'class DaywellLoadingIndicator' },
    { name: 'ProgressBar', flutterSymbol: 'class DaywellProgressBar' },
    { name: 'TextField', flutterSymbol: 'class DaywellTextField' },
    { name: 'SearchField', flutterSymbol: 'class DaywellSearchField' },
    { name: 'SelectOrDropdown', flutterSymbol: 'class DaywellDropdownField' },
    { name: 'SectionContainer', flutterSymbol: 'class DaywellSectionContainer' },
    { name: 'ContentState', flutterSymbol: 'class DaywellContentState' },
    { name: 'ConfirmationDialog', flutterSymbol: 'class DaywellConfirmationDialog' },
  ];

  for (const fam of requiredSharedFamilies) {
    if (!flutterCombined.includes(fam.flutterSymbol)) {
      errors.push(`[ui-primitives] Missing Flutter shared UI primitive "${fam.flutterSymbol}" for family ${fam.name}.`);
    }
  }
}

export function checkUiConsistency({ rootDir = defaultRootDir, silent = false } = {}) {
  const allowlist = loadAllowlist(rootDir);
  const errors = [];

  verifyDesignTokenParity(rootDir, errors);
  const checkedFlutterFiles = verifyFlutterUiColorCompliance(rootDir, allowlist, errors);
  verifyFlutterUiPrimitives(rootDir, errors);

  if (errors.length > 0) {
    throw new Error(
      `UI design-system consistency check failed (${errors.length} violation(s)):\n  - ${errors.join('\n  - ')}`
    );
  }

  if (!silent) {
    console.log(
      `[check_ui_consistency] Passed (${checkedFlutterFiles} Flutter UI files [0 Color(0x...)], ${allowlist.rawColorsAllowlist.size} bounded legacy Flutter Colors.* allowlist entries, full primitive parity).`
    );
  }

  return {
    passed: true,
    checkedFlutterFiles,
    flutterAllowlistCount: allowlist.rawColorsAllowlist.size,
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
    checkUiConsistency({ rootDir: cliRootDir });
  } catch (err) {
    console.error(`[check_ui_consistency] ERROR: ${err.message}`);
    process.exit(1);
  }
}
