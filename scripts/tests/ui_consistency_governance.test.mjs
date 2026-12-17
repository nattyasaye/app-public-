import { describe, it } from 'node:test';
import assert from 'node:assert';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { checkUiConsistency } from '../check_ui_consistency.mjs';

const REPO_ROOT = process.cwd();

function copyMinimalUiFixtureRepo(tmpRoot) {
  const dirsToCopy = [path.join('flutter_app', 'lib', 'ui', 'widgets')];

  const filesToCopy = [
    path.join('shared_foundation', 'design_tokens.json'),
    path.join('scripts', 'ui_consistency_allowlist.json'),
    path.join('flutter_app', 'lib', 'core', 'shared_foundation.dart'),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'more_view.dart'),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'dashboard_view.dart'),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'tasks_view.dart'),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'notes_view.dart'),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'backup_view.dart'),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'finance', 'finance_overview_tab.dart'),
  ];

  for (const relDir of dirsToCopy) {
    fs.cpSync(path.join(REPO_ROOT, relDir), path.join(tmpRoot, relDir), { recursive: true });
  }
  for (const relFile of filesToCopy) {
    const src = path.join(REPO_ROOT, relFile);
    const dest = path.join(tmpRoot, relFile);
    fs.mkdirSync(path.dirname(dest), { recursive: true });
    fs.copyFileSync(src, dest);
  }
}

describe('PERMANENT FLUTTER UI CONSISTENCY & DESIGN SYSTEM GOVERNANCE', () => {
  it('1. Live repository passes checkUiConsistency with zero raw Color(0x...), bounded allowlist, and complete Flutter primitives', () => {
    const result = checkUiConsistency({ rootDir: REPO_ROOT, silent: true });
    assert.strictEqual(result.passed, true);
    assert.ok(result.checkedFlutterFiles >= 20, 'Expected Flutter UI files to be scanned');
    assert.strictEqual(result.flutterAllowlistCount, 2);
  });

  it('2. Enforces canonical Dart design token parity against design_tokens.json (fails closed on token drift)', () => {
    const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'daywell-ui-gov-dartdrift-'));
    try {
      copyMinimalUiFixtureRepo(tmpRoot);

      const dartTokensPath = path.join(tmpRoot, 'flutter_app', 'lib', 'core', 'shared_foundation.dart');
      const originalDart = fs.readFileSync(dartTokensPath, 'utf8');
      fs.writeFileSync(
        dartTokensPath,
        originalDart.replace('primaryEmerald = Color(0xFF1B4D3E)', 'primaryEmerald = Color(0xFF111111)'),
        'utf8'
      );

      assert.throws(
        () => checkUiConsistency({ rootDir: tmpRoot, silent: true }),
        /\[token-drift\] flutter_app\/lib\/core\/shared_foundation\.dart primaryEmerald expected Color\(0xFF1B4D3E\)/
      );

      fs.writeFileSync(
        dartTokensPath,
        originalDart.replace('spacingMd = 16.0;', 'spacingMd = 12.0;'),
        'utf8'
      );

      assert.throws(
        () => checkUiConsistency({ rootDir: tmpRoot, silent: true }),
        /\[token-drift\] flutter_app\/lib\/core\/shared_foundation\.dart spacingMd expected 16\.0/
      );

      fs.writeFileSync(
        dartTokensPath,
        originalDart.replace('separatorLight = Color(0xFFE2E3E5)', 'separatorLight = Color(0xFF000000)'),
        'utf8'
      );

      assert.throws(
        () => checkUiConsistency({ rootDir: tmpRoot, silent: true }),
        /\[token-drift\] flutter_app\/lib\/core\/shared_foundation\.dart separatorLight expected Color\(0xFFE2E3E5\)/
      );

      fs.writeFileSync(
        dartTokensPath,
        originalDart.replace('typeLargeTitle = SharedTextStyleToken(\n    fontSize: 34.0,', 'typeLargeTitle = SharedTextStyleToken(\n    fontSize: 30.0,'),
        'utf8'
      );

      assert.throws(
        () => checkUiConsistency({ rootDir: tmpRoot, silent: true }),
        /\[token-drift\] flutter_app\/lib\/core\/shared_foundation\.dart typeLargeTitle does not match design_tokens\.json typography\.scale\.largeTitle/
      );

      fs.writeFileSync(
        dartTokensPath,
        originalDart.replace('layoutCardRadius = 12.0;', 'layoutCardRadius = 10.0;'),
        'utf8'
      );

      assert.throws(
        () => checkUiConsistency({ rootDir: tmpRoot, silent: true }),
        /\[token-drift\] flutter_app\/lib\/core\/shared_foundation\.dart layoutCardRadius expected 12\.0/
      );

      fs.writeFileSync(
        dartTokensPath,
        originalDart.replace('shadowFloatingBlurRadius = 12.0;', 'shadowFloatingBlurRadius = 4.0;'),
        'utf8'
      );

      assert.throws(
        () => checkUiConsistency({ rootDir: tmpRoot, silent: true }),
        /\[token-drift\] flutter_app\/lib\/core\/shared_foundation\.dart shadowFloatingBlurRadius expected 12\.0/
      );
    } finally {
      fs.rmSync(tmpRoot, { recursive: true, force: true });
    }
  });

  it('3. Enforces Flutter UI compliance: rejects raw Color(0x...), unallowlisted Colors.*, and allowlist growth', () => {
    const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'daywell-ui-gov-flutter-'));
    try {
      copyMinimalUiFixtureRepo(tmpRoot);

      // (a) Raw Color(0x...) literal fails closed
      const moreViewPath = path.join(tmpRoot, 'flutter_app', 'lib', 'ui', 'screens', 'more_view.dart');
      const originalMore = fs.readFileSync(moreViewPath, 'utf8');
      fs.writeFileSync(moreViewPath, `${originalMore}\n// test\nfinal _badHex = Color(0xFF123456);\n`, 'utf8');

      assert.throws(
        () => checkUiConsistency({ rootDir: tmpRoot, silent: true }),
        /\[flutter-raw-color-hex\] flutter_app\/lib\/ui\/screens\/more_view\.dart:/
      );

      // (b) Unallowlisted Colors.* on migrated screen fails closed
      fs.writeFileSync(moreViewPath, `${originalMore}\nfinal _badMat = Colors.red;\n`, 'utf8');
      assert.throws(
        () => checkUiConsistency({ rootDir: tmpRoot, silent: true }),
        /\[flutter-unallowlisted-colors\] flutter_app\/lib\/ui\/screens\/more_view\.dart/
      );

      // (c) Graduated TasksView also fails closed on unallowlisted Colors.*, and overflowing remaining allowlist fails closed
      fs.writeFileSync(moreViewPath, originalMore, 'utf8');
      const tasksViewPath = path.join(tmpRoot, 'flutter_app', 'lib', 'ui', 'screens', 'tasks_view.dart');
      const originalTasks = fs.readFileSync(tasksViewPath, 'utf8');
      fs.appendFileSync(tasksViewPath, '\nfinal _extraLegacyColor = Colors.amber;\n', 'utf8');
      assert.throws(
        () => checkUiConsistency({ rootDir: tmpRoot, silent: true }),
        /\[flutter-unallowlisted-colors\] flutter_app\/lib\/ui\/screens\/tasks_view\.dart/
      );

      fs.writeFileSync(tasksViewPath, originalTasks, 'utf8');
      const backupViewPath = path.join(tmpRoot, 'flutter_app', 'lib', 'ui', 'screens', 'backup_view.dart');
      fs.appendFileSync(backupViewPath, '\nfinal _extraBackupColor = Colors.amber;\n', 'utf8');
      assert.throws(
        () => checkUiConsistency({ rootDir: tmpRoot, silent: true }),
        /\[flutter-allowlist-overflow\] flutter_app\/lib\/ui\/screens\/backup_view\.dart/
      );
    } finally {
      fs.rmSync(tmpRoot, { recursive: true, force: true });
    }
  });

  it('4. Enforces shared Flutter UI primitive symbol presence in widgets/shared_ui_widgets.dart family', () => {
    const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'daywell-ui-gov-primitives-'));
    try {
      copyMinimalUiFixtureRepo(tmpRoot);

      const dartBtnPath = path.join(tmpRoot, 'flutter_app', 'lib', 'ui', 'widgets', 'buttons', 'daywell_button.dart');
      const originalBtn = fs.readFileSync(dartBtnPath, 'utf8');
      fs.writeFileSync(
        dartBtnPath,
        originalBtn.replace('class DaywellButton', 'class LegacyRenamedButton'),
        'utf8'
      );

      assert.throws(
        () => checkUiConsistency({ rootDir: tmpRoot, silent: true }),
        /\[ui-primitives\] Missing Flutter shared UI primitive "class DaywellButton"/
      );
    } finally {
      fs.rmSync(tmpRoot, { recursive: true, force: true });
    }
  });

  it('5. Migrated Flutter MoreView, DashboardView, NotesView, TasksView, QuickCaptureDialog, and DailyRhythmDashboardWidgets contain zero raw Colors.* or Color(0x...) literals', () => {
    const moreSource = fs.readFileSync(
      path.join(REPO_ROOT, 'flutter_app', 'lib', 'ui', 'screens', 'more_view.dart'),
      'utf8'
    );
    const dashboardSource = fs.readFileSync(
      path.join(REPO_ROOT, 'flutter_app', 'lib', 'ui', 'screens', 'dashboard_view.dart'),
      'utf8'
    );
    const notesSource = fs.readFileSync(
      path.join(REPO_ROOT, 'flutter_app', 'lib', 'ui', 'screens', 'notes_view.dart'),
      'utf8'
    );
    const notesWidgetEntries = [
      'notes_editor_surface.dart',
      'notes_editor_modals.dart',
      'notes_note_card.dart',
      'notes_note_folder_picker.dart',
      'notes_workspace_empty_state.dart',
      'notes_folder_dialogs.dart',
      'notes_folder_delete_modals.dart',
      'notes_workspace_nav_panel.dart',
    ].map((fileName) => [
      fileName,
      fs.readFileSync(
        path.join(REPO_ROOT, 'flutter_app', 'lib', 'ui', 'widgets', 'notes', fileName),
        'utf8'
      ),
    ]);
    const notesCombinedSource = [
      notesSource,
      ...notesWidgetEntries.map(([, src]) => src),
    ].join('\n');
    const tasksSource = fs.readFileSync(
      path.join(REPO_ROOT, 'flutter_app', 'lib', 'ui', 'screens', 'tasks_view.dart'),
      'utf8'
    );
    const quickCaptureSource = fs.readFileSync(
      path.join(REPO_ROOT, 'flutter_app', 'lib', 'ui', 'widgets', 'quick_capture_dialog.dart'),
      'utf8'
    );
    const dailyRhythmDashboardSource = fs.readFileSync(
      path.join(REPO_ROOT, 'flutter_app', 'lib', 'ui', 'widgets', 'daily_rhythm_dashboard_widgets.dart'),
      'utf8'
    );

    for (const [name, src] of [
      ['more_view.dart', moreSource],
      ['dashboard_view.dart', dashboardSource],
      ['notes_view.dart', notesSource],
      ...notesWidgetEntries,
      ['tasks_view.dart', tasksSource],
      ['quick_capture_dialog.dart', quickCaptureSource],
      ['daily_rhythm_dashboard_widgets.dart', dailyRhythmDashboardSource],
    ]) {
      assert.strictEqual(/Color\(\s*0x/i.test(src), false, `${name} must contain zero Color(0x...) literals`);
      const materialColors = (src.match(/\bColors\.[a-zA-Z0-9_]+/g) || []).filter(
        (m) => m !== 'Colors.transparent'
      );
      assert.strictEqual(
        materialColors.length,
        0,
        `${name} must contain zero Material Colors.* literals, found: ${materialColors.join(', ')}`
      );
    }

    assert.ok(moreSource.includes('DaywellCard'), 'MoreView must use DaywellCard');
    assert.ok(moreSource.includes('DaywellSectionHeader'), 'MoreView must use DaywellSectionHeader');
    assert.ok(moreSource.includes('context.daywellColors'), 'MoreView must use context.daywellColors');
    assert.ok(moreSource.includes('DaywellTypography'), 'MoreView must use DaywellTypography');
    assert.ok(notesCombinedSource.includes('DaywellCard'), 'NotesView must use DaywellCard');
    assert.ok(notesCombinedSource.includes('DaywellSearchFilterBar'), 'NotesView must use DaywellSearchFilterBar');
    assert.ok(notesCombinedSource.includes('DaywellConfirmationDialog'), 'NotesView must use DaywellConfirmationDialog');
    assert.ok(notesCombinedSource.includes('context.daywellColors'), 'NotesView must use context.daywellColors');
    assert.ok(notesCombinedSource.includes('DaywellTypography'), 'NotesView must use DaywellTypography');
  });

  it('6. Design tokens JSON and generated Dart constants match on primary, surface, spacing, radii, and breakpoints', () => {
    const tokens = JSON.parse(
      fs.readFileSync(path.join(REPO_ROOT, 'shared_foundation', 'design_tokens.json'), 'utf8')
    );
    const dartSource = fs.readFileSync(
      path.join(REPO_ROOT, 'flutter_app', 'lib', 'core', 'shared_foundation.dart'),
      'utf8'
    );

    const toDartColor = (hex) => `Color(0xFF${hex.slice(1).toUpperCase()})`;
    assert.ok(dartSource.includes(`primaryEmerald = ${toDartColor(tokens.colors.primary.emerald)};`));
    assert.ok(dartSource.includes(`canvasLight = ${toDartColor(tokens.colors.surface.canvasLight)};`));
    assert.ok(dartSource.includes(`canvasDark = ${toDartColor(tokens.colors.surface.canvasDark)};`));
    assert.ok(dartSource.includes(`spacingMd = ${tokens.spacing.md}.0;`));
    assert.ok(dartSource.includes(`radiusLg = ${tokens.radii.lg}.0;`));
    assert.ok(
      dartSource.includes(`breakpointMaxContentWidth = ${tokens.breakpoints.maxContentWidth}.0;`)
    );

    const semanticColorPairs = [
      ['tintLight', tokens.colors.primary.tintLight],
      ['tintDark', tokens.colors.primary.tintDark],
      ['groupedBackgroundLight', tokens.colors.surface.groupedBackgroundLight],
      ['groupedBackgroundDark', tokens.colors.surface.groupedBackgroundDark],
      ['groupedSecondaryBackgroundLight', tokens.colors.surface.groupedSecondaryBackgroundLight],
      ['groupedSecondaryBackgroundDark', tokens.colors.surface.groupedSecondaryBackgroundDark],
      ['groupedElevatedBackgroundLight', tokens.colors.surface.groupedElevatedBackgroundLight],
      ['groupedElevatedBackgroundDark', tokens.colors.surface.groupedElevatedBackgroundDark],
      ['separatorLight', tokens.colors.surface.separatorLight],
      ['separatorDark', tokens.colors.surface.separatorDark],
      ['opaqueSeparatorLight', tokens.colors.surface.opaqueSeparatorLight],
      ['opaqueSeparatorDark', tokens.colors.surface.opaqueSeparatorDark],
      ['fillPrimaryLight', tokens.colors.surface.fillPrimaryLight],
      ['fillPrimaryDark', tokens.colors.surface.fillPrimaryDark],
      ['fillSecondaryLight', tokens.colors.surface.fillSecondaryLight],
      ['fillSecondaryDark', tokens.colors.surface.fillSecondaryDark],
      ['fillTertiaryLight', tokens.colors.surface.fillTertiaryLight],
      ['fillTertiaryDark', tokens.colors.surface.fillTertiaryDark],
      ['labelPrimaryLight', tokens.colors.text.labelPrimaryLight],
      ['labelPrimaryDark', tokens.colors.text.labelPrimaryDark],
      ['labelSecondaryLight', tokens.colors.text.labelSecondaryLight],
      ['labelSecondaryDark', tokens.colors.text.labelSecondaryDark],
      ['labelTertiaryLight', tokens.colors.text.labelTertiaryLight],
      ['labelTertiaryDark', tokens.colors.text.labelTertiaryDark],
      ['labelQuaternaryLight', tokens.colors.text.labelQuaternaryLight],
      ['labelQuaternaryDark', tokens.colors.text.labelQuaternaryDark],
      ['destructiveLight', tokens.colors.semantic.destructiveLight],
      ['destructiveDark', tokens.colors.semantic.destructiveDark],
    ];
    for (const [dartName, hex] of semanticColorPairs) {
      assert.ok(
        dartSource.includes(`${dartName} = ${toDartColor(hex)};`),
        `Expected ${dartName} = ${toDartColor(hex)} in shared_foundation.dart`
      );
    }

    const stage12TypographyRoles = [
      'largeTitle',
      'title1',
      'title2',
      'title3',
      'headline',
      'semanticBody',
      'callout',
      'subhead',
      'footnote',
      'caption1',
      'caption2',
      'amountTabular',
    ];
    for (const role of stage12TypographyRoles) {
      const dartConst = `type${role.charAt(0).toUpperCase()}${role.slice(1)}`;
      assert.ok(
        dartSource.includes(`static const SharedTextStyleToken ${dartConst} =`),
        `Expected ${dartConst} in shared_foundation.dart`
      );
      assert.ok(
        tokens.typography.scale[role],
        `Expected typography.scale.${role} in design_tokens.json`
      );
    }

    for (const [key, dartName] of [
      ['xxs', 'spacingXxs'],
      ['xs', 'spacingXs'],
      ['sm', 'spacingSm'],
      ['compact', 'spacingCompact'],
      ['md', 'spacingMd'],
      ['comfortable', 'spacingComfortable'],
      ['lg', 'spacingLg'],
      ['xl', 'spacingXl'],
      ['xxl', 'spacingXxl'],
    ]) {
      assert.ok(
        dartSource.includes(`${dartName} = ${tokens.spacing[key]}.0;`),
        `Expected ${dartName} = ${tokens.spacing[key]}.0 in shared_foundation.dart`
      );
    }

    for (const [key, dartName] of [
      ['screenMarginHorizontal', 'layoutScreenMarginHorizontal'],
      ['groupedListInsetHorizontal', 'layoutGroupedListInsetHorizontal'],
      ['smallRadius', 'layoutSmallRadius'],
      ['groupedSectionRadius', 'layoutGroupedSectionRadius'],
      ['cardRadius', 'layoutCardRadius'],
      ['sheetTopRadius', 'layoutSheetTopRadius'],
      ['pillRadius', 'layoutPillRadius'],
      ['minTouchTarget', 'layoutMinTouchTarget'],
      ['standardRowMinHeight', 'layoutStandardRowMinHeight'],
      ['twoLineRowMinHeight', 'layoutTwoLineRowMinHeight'],
    ]) {
      assert.ok(
        new RegExp(`${dartName}\\s*=\\s*\\n?\\s*${tokens.layout[key]}\\.0;`).test(dartSource),
        `Expected ${dartName} = ${tokens.layout[key]}.0 in shared_foundation.dart`
      );
    }

    assert.ok(dartSource.includes(`shadowFloatingColorLight = Color(0x14111827);`));
    assert.ok(dartSource.includes(`shadowFloatingColorDark = Color(0x3D090D16);`));
  });
});
