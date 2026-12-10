import { describe, it } from 'node:test';
import assert from 'node:assert';
import fs from 'node:fs';
import path from 'node:path';

const REPO_ROOT = process.cwd();

function readRepoFile(relPath: string): string {
  return fs.readFileSync(path.join(REPO_ROOT, relPath), 'utf8');
}

describe('STAGE N3.1 — FLUTTER NOTES UI DESIGN-SYSTEM COMPLIANCE', () => {
  const notesViewPath = 'flutter_app/lib/ui/screens/notes_view.dart';
  const notesWidgetPaths = [
    'flutter_app/lib/ui/widgets/notes/notes_editor_surface.dart',
    'flutter_app/lib/ui/widgets/notes/notes_editor_modals.dart',
    'flutter_app/lib/ui/widgets/notes/notes_note_card.dart',
    'flutter_app/lib/ui/widgets/notes/notes_note_folder_picker.dart',
    'flutter_app/lib/ui/widgets/notes/notes_workspace_empty_state.dart',
    'flutter_app/lib/ui/widgets/notes/notes_folder_dialogs.dart',
    'flutter_app/lib/ui/widgets/notes/notes_folder_delete_modals.dart',
    'flutter_app/lib/ui/widgets/notes/notes_workspace_nav_panel.dart',
    'flutter_app/lib/ui/widgets/notes/notes_workspace_nav_primitives.dart',
    'flutter_app/lib/ui/widgets/notes/notes_folder_nav_row.dart',
    'flutter_app/lib/ui/widgets/notes/notes_pinned_folder_nav_row.dart',
    'flutter_app/lib/ui/widgets/notes/notes_folder_actions_menu.dart',
    'flutter_app/lib/ui/widgets/notes/daywell_notes_formatting_toolbar.dart',
  ];
  const unifiedEditorPath =
    'flutter_app/lib/ui/widgets/notes/daywell_appflowy_note_editor.dart';
  const appFlowyThemePath =
    'flutter_app/lib/ui/widgets/notes/daywell_appflowy_theme.dart';
  const codecPath =
    'flutter_app/lib/ui/widgets/notes/appflowy_markdown_codec.dart';
  const allowlistPath = 'scripts/ui_consistency_allowlist.json';
  const flutterTestPath = 'flutter_app/test/stage_n31_notes_ui_compliance_test.dart';

  it('1. NotesView, extracted Notes widgets, DaywellAppFlowyNoteEditor, AppFlowy theme, and AppFlowy codec contain zero raw Color(0x...) and zero Material Colors.* literals', () => {
    for (const relPath of [notesViewPath, ...notesWidgetPaths, unifiedEditorPath, appFlowyThemePath, codecPath]) {
      const src = readRepoFile(relPath);
      assert.strictEqual(
        /Color\(\s*0x/i.test(src),
        false,
        `${relPath} must not contain raw Color(0x...) literals`
      );
      const materialColors = (src.match(/\bColors\.[a-zA-Z0-9_]+/g) || []).filter(
        (m) => m !== 'Colors.transparent'
      );
      assert.strictEqual(
        materialColors.length,
        0,
        `${relPath} must contain zero Material Colors.* literals, found: ${materialColors.join(', ')}`
      );
    }
  });

  it('2. NotesView is retired from rawColorsAllowlist into forbiddenAllowlistFiles', () => {
    const allowlist = JSON.parse(readRepoFile(allowlistPath));
    assert.ok(
      allowlist.flutter.forbiddenAllowlistFiles.includes(notesViewPath),
      'notes_view.dart must be in forbiddenAllowlistFiles'
    );
    assert.strictEqual(
      Object.prototype.hasOwnProperty.call(allowlist.flutter.rawColorsAllowlist, notesViewPath),
      false,
      'notes_view.dart must be removed from rawColorsAllowlist'
    );
  });

  it('3. NotesView and extracted Notes UI widgets consume canonical Daywell shared primitives and design tokens', () => {
    const allNotesUiSources = [notesViewPath, ...notesWidgetPaths].map((relPath) => ({
      relPath,
      src: readRepoFile(relPath),
    }));
    const combinedSrc = allNotesUiSources.map((entry) => entry.src).join('\n');
    const requiredTokensAndPrimitives = [
      'DaywellSearchFilterBar',
      'DaywellCard',
      'DaywellEmptyState',
      'DaywellLoadingIndicator',
      'DaywellStatusBanner',
      'DaywellStatusBadge',
      'DaywellConfirmationDialog',
      'DaywellButton',
      'DaywellIconButton',
      'DaywellTextField',
      'DaywellTypography',
      'context.daywellColors',
      'SharedDesignTokens.breakpointMaxWideWidth',
      'SharedDesignTokens.breakpointMaxContentWidth',
      'SharedDesignTokens.breakpointExpanded',
      'SharedDesignTokens.spacingMd',
      'SharedDesignTokens.radiusLg',
    ];
    const normalized = combinedSrc.replace(/\s+/g, '');
    for (const symbol of requiredTokensAndPrimitives) {
      assert.ok(normalized.includes(symbol), `Notes UI modules must consume ${symbol}`);
    }

    // Ensure raw hardcoded light-only palette constants are not left in NotesView or extracted widgets
    for (const { relPath, src } of allNotesUiSources) {
      assert.strictEqual(
        src.includes('SharedDesignTokens.primaryEmerald'),
        false,
        `${relPath} must use Theme colorScheme.primary instead of light-only primaryEmerald`
      );
      assert.strictEqual(
        src.includes('SharedDesignTokens.secondaryMint'),
        false,
        `${relPath} must use Theme colorScheme.primaryContainer instead of light-only secondaryMint`
      );
    }
  });

  it('4. Unified AppFlowy surface uses canonical tokens and accessible checklist tap targets', () => {
    const editorSrc = readRepoFile(unifiedEditorPath);
    const themeSrc = readRepoFile(appFlowyThemePath);
    assert.ok(editorSrc.includes('DaywellTypography'), 'DaywellAppFlowyNoteEditor must use DaywellTypography');
    assert.ok(editorSrc.includes('context.daywellColors'), 'DaywellAppFlowyNoteEditor must use context.daywellColors');
    assert.ok(themeSrc.includes('DaywellTypography'), 'daywell_appflowy_theme.dart must use DaywellTypography');
    assert.ok(
      themeSrc.includes('DaywellNoteBlockMetrics.minCheckboxTouchHeight') &&
        themeSrc.includes('checked: isChecked') &&
        themeSrc.includes('canRequestFocus: false'),
      'Interactive checklist checkboxes must retain dedicated, accessible, non-focusable tap targets'
    );
  });

  it('5. Stage N3.1 Flutter compliance widget test suite covers theme modes, viewports, text scaling, and primitives', () => {
    const flutterTestSrc = readRepoFile(flutterTestPath);
    assert.ok(flutterTestSrc.includes('DaywellTheme.light'));
    assert.ok(flutterTestSrc.includes('DaywellTheme.dark'));
    assert.ok(flutterTestSrc.includes('TextScaler.linear(1.6)'));
    assert.ok(flutterTestSrc.includes('Size(320, 720)'));
    assert.ok(flutterTestSrc.includes('Size(960, 800)'));
    assert.ok(flutterTestSrc.includes('DaywellConfirmationDialog'));
    assert.ok(flutterTestSrc.includes('DaywellSearchFilterBar'));
    assert.ok(flutterTestSrc.includes('DaywellLoadingIndicator'));
    assert.ok(flutterTestSrc.includes('DaywellEmptyState'));
  });
});
