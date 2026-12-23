import { describe, it } from 'node:test';
import assert from 'node:assert';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { checkUiConsistency } from '../check_ui_consistency.mjs';

const REPO_ROOT = process.cwd();
const TASKS_VIEW_REL = path.join('flutter_app', 'lib', 'ui', 'screens', 'tasks_view.dart');
const HAS_TASKS_VIEW = fs.existsSync(path.join(REPO_ROOT, TASKS_VIEW_REL));

function copyMinimalUiFixtureRepo(tmpRoot) {
  const dirsToCopy = [path.join('flutter_app', 'lib', 'ui', 'widgets')];

  const filesToCopy = [
    path.join('shared_foundation', 'design_tokens.json'),
    path.join('scripts', 'ui_consistency_allowlist.json'),
    path.join('flutter_app', 'lib', 'core', 'shared_foundation.dart'),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'more_view.dart'),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'dashboard_view.dart'),
    ...(HAS_TASKS_VIEW ? [TASKS_VIEW_REL] : []),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'notes_view.dart'),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'backup_view.dart'),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'finance_view.dart'),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'finance', 'finance_accounts_tab.dart'),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'finance', 'finance_composer_sheet.dart'),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'finance', 'finance_more_tab.dart'),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'finance', 'finance_overview_tab.dart'),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'finance', 'finance_plan_tab.dart'),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'finance', 'finance_reports_tab.dart'),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'finance', 'finance_setup_wizard.dart'),
    path.join('flutter_app', 'lib', 'ui', 'screens', 'finance', 'finance_transactions_tab.dart'),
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
  it('1. Live repository passes checkUiConsistency with zero raw Color(0x...), bounded allowlist, Stage 4.1–4.8 + Stage 2C–2D iosMigrated, and complete Flutter primitives', () => {
    const result = checkUiConsistency({ rootDir: REPO_ROOT, silent: true });
    assert.strictEqual(result.passed, true);
    assert.ok(result.checkedFlutterFiles >= 20, 'Expected Flutter UI files to be scanned');
    assert.strictEqual(result.flutterAllowlistCount, 2);
    assert.strictEqual(result.iosMigratedCount, 22);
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

      // (c) Graduated TasksView (or DashboardView if tasks_view.dart is absent) also fails closed on unallowlisted Colors.*, and overflowing remaining allowlist fails closed
      fs.writeFileSync(moreViewPath, originalMore, 'utf8');
      const graduatedFileName = HAS_TASKS_VIEW ? 'tasks_view.dart' : 'dashboard_view.dart';
      const graduatedViewPath = path.join(tmpRoot, 'flutter_app', 'lib', 'ui', 'screens', graduatedFileName);
      const originalGraduated = fs.readFileSync(graduatedViewPath, 'utf8');
      fs.appendFileSync(graduatedViewPath, '\nfinal _extraLegacyColor = Colors.amber;\n', 'utf8');
      assert.throws(
        () => checkUiConsistency({ rootDir: tmpRoot, silent: true }),
        new RegExp(`\\[flutter-unallowlisted-colors\\] flutter_app\\/lib\\/ui\\/screens\\/${graduatedFileName.replace('.', '\\.')}`)
      );

      fs.writeFileSync(graduatedViewPath, originalGraduated, 'utf8');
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
    const tasksSourceEntries = HAS_TASKS_VIEW
      ? [['tasks_view.dart', fs.readFileSync(path.join(REPO_ROOT, TASKS_VIEW_REL), 'utf8')]]
      : [];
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
      ...tasksSourceEntries,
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

  it('7. Stage 1.6: Empty iosMigrated passes, and unlisted files preserve existing Material widget behavior', () => {
    const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'daywell-ui-gov-ios-empty-'));
    try {
      copyMinimalUiFixtureRepo(tmpRoot);

      const allowlistPath = path.join(tmpRoot, 'scripts', 'ui_consistency_allowlist.json');
      const allowlist = JSON.parse(fs.readFileSync(allowlistPath, 'utf8'));
      allowlist.flutter.iosMigrated = [];
      fs.writeFileSync(allowlistPath, JSON.stringify(allowlist, null, 2), 'utf8');

      const unlistedFileName = HAS_TASKS_VIEW ? 'tasks_view.dart' : 'dashboard_view.dart';
      const unlistedViewPath = path.join(tmpRoot, 'flutter_app', 'lib', 'ui', 'screens', unlistedFileName);
      fs.appendFileSync(
        unlistedViewPath,
        [
          '',
          'Widget _unlistedLegacyMaterialSample(BuildContext context) {',
          '  return Column(children: [',
          "    const ListTile(title: Text('Legacy')),",
          '    ElevatedButton(onPressed: () {}, child: const Text("Save")),',
          '    FilledButton(onPressed: () {}, child: const Text("Done")),',
          '    AlertDialog(title: const Text("Confirm")),',
          '  ]);',
          '}',
          'void _unlistedSheetSample(BuildContext context) {',
          '  showModalBottomSheet<void>(context: context, builder: (_) => const SizedBox());',
          '}',
        ].join('\n'),
        'utf8'
      );

      const result = checkUiConsistency({ rootDir: tmpRoot, silent: true });
      assert.strictEqual(result.passed, true);
      assert.strictEqual(result.iosMigratedCount, 0);
      assert.strictEqual(result.flutterAllowlistCount, 2);
    } finally {
      fs.rmSync(tmpRoot, { recursive: true, force: true });
    }
  });

  it('8. Stage 1.6: Listed iosMigrated file detects every prohibited raw Material pattern with file, pattern, and remediation', () => {
    const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'daywell-ui-gov-ios-patterns-'));
    try {
      copyMinimalUiFixtureRepo(tmpRoot);

      const allowlistPath = path.join(tmpRoot, 'scripts', 'ui_consistency_allowlist.json');
      const allowlist = JSON.parse(fs.readFileSync(allowlistPath, 'utf8'));
      const targetRel = 'flutter_app/lib/ui/screens/finance/finance_overview_tab.dart';
      const targetAbs = path.join(tmpRoot, targetRel);
      const cleanOriginal = fs.readFileSync(targetAbs, 'utf8');

      allowlist.flutter.iosMigrated = [targetRel];
      fs.writeFileSync(allowlistPath, JSON.stringify(allowlist, null, 2), 'utf8');

      // Clean listed file passes alongside existing maxCount: 0 rawColorsAllowlist entry
      const cleanRes = checkUiConsistency({ rootDir: tmpRoot, silent: true });
      assert.strictEqual(cleanRes.passed, true);
      assert.strictEqual(cleanRes.iosMigratedCount, 1);

      const patternCases = [
        {
          name: 'ListTile',
          snippet: "\nWidget _badTile() => const ListTile(title: Text('Row'));\n",
          expectedRegex: /\[ios-migrated-prohibited-pattern\].*finance_overview_tab\.dart.*ListTile.*Remediation:/,
        },
        {
          name: 'AlertDialog',
          snippet: "\nWidget _badDialog() => const AlertDialog(title: Text('Alert'));\n",
          expectedRegex: /\[ios-migrated-prohibited-pattern\].*finance_overview_tab\.dart.*AlertDialog.*Remediation:/,
        },
        {
          name: 'ElevatedButton',
          snippet: "\nWidget _badBtn() => ElevatedButton(onPressed: () {}, child: const Text('Go'));\n",
          expectedRegex: /\[ios-migrated-prohibited-pattern\].*finance_overview_tab\.dart.*ElevatedButton.*Remediation:/,
        },
        {
          name: 'FilledButton',
          snippet: "\nWidget _badFilled() => FilledButton(onPressed: () {}, child: const Text('Go'));\n",
          expectedRegex: /\[ios-migrated-prohibited-pattern\].*finance_overview_tab\.dart.*FilledButton.*Remediation:/,
        },
        {
          name: 'showModalBottomSheet',
          snippet: '\nvoid _badSheet(BuildContext c) => showModalBottomSheet<void>(context: c, builder: (_) => const SizedBox());\n',
          expectedRegex: /\[ios-migrated-prohibited-pattern\].*finance_overview_tab\.dart.*showModalBottomSheet.*Remediation:/,
        },
        {
          name: 'Colors.*',
          snippet: '\nfinal _badColor = Colors.red;\n',
          expectedRegex: /\[ios-migrated-prohibited-pattern\].*finance_overview_tab\.dart.*Colors\.\*.*Remediation:/,
        },
        {
          name: 'Color(0x...)',
          snippet: '\nfinal _badHex = Color(0xFF112233);\n',
          expectedRegex: /\[ios-migrated-prohibited-pattern\].*finance_overview_tab\.dart.*Color\(0x\.\.\.\).*Remediation:/,
        },
      ];

      for (const tc of patternCases) {
        fs.writeFileSync(targetAbs, `${cleanOriginal}${tc.snippet}`, 'utf8');
        assert.throws(
          () => checkUiConsistency({ rootDir: tmpRoot, silent: true }),
          tc.expectedRegex,
          `Expected ${tc.name} violation on iosMigrated file`
        );
      }
    } finally {
      fs.rmSync(tmpRoot, { recursive: true, force: true });
    }
  });

  it('9. Stage 1.6: Valid explicit exemptions work, while missing or meaningless exemption reasons fail closed', () => {
    const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'daywell-ui-gov-ios-exempt-'));
    try {
      copyMinimalUiFixtureRepo(tmpRoot);

      const allowlistPath = path.join(tmpRoot, 'scripts', 'ui_consistency_allowlist.json');
      const baseAllowlist = JSON.parse(fs.readFileSync(allowlistPath, 'utf8'));
      const targetRel = 'flutter_app/lib/ui/screens/finance/finance_overview_tab.dart';
      const targetAbs = path.join(tmpRoot, targetRel);
      const cleanOriginal = fs.readFileSync(targetAbs, 'utf8');

      fs.writeFileSync(
        targetAbs,
        `${cleanOriginal}\nWidget _safFallbackDialog() => const AlertDialog(title: Text('SAF'));\n`,
        'utf8'
      );

      // Valid narrow exemption with clear reason and maxCount passes
      const validAllowlist = structuredClone(baseAllowlist);
      validAllowlist.flutter.iosMigrated = [targetRel];
      validAllowlist.flutter.iosMigratedExemptions = {
        [targetRel]: {
          AlertDialog: {
            maxCount: 1,
            reason: 'Hosts Android-native SAF document export troubleshooting fallback until Stage 4.6 modal replacement.',
          },
        },
      };
      fs.writeFileSync(allowlistPath, JSON.stringify(validAllowlist, null, 2), 'utf8');
      assert.strictEqual(checkUiConsistency({ rootDir: tmpRoot, silent: true }).passed, true);

      // Exceeding narrow maxCount fails closed
      fs.appendFileSync(
        targetAbs,
        "\nWidget _extraDialog() => const AlertDialog(title: Text('Extra'));\n",
        'utf8'
      );
      assert.throws(
        () => checkUiConsistency({ rootDir: tmpRoot, silent: true }),
        /\[ios-migrated-exemption-overflow\].*AlertDialog/
      );

      // Restore single AlertDialog and reject bad/placeholder/missing reasons
      fs.writeFileSync(
        targetAbs,
        `${cleanOriginal}\nWidget _safFallbackDialog() => const AlertDialog(title: Text('SAF'));\n`,
        'utf8'
      );
      for (const badReason of ['', '   ', 'todo', 'exempt for now', 'too short', 'legacy reason']) {
        const badAllowlist = structuredClone(baseAllowlist);
        badAllowlist.flutter.iosMigrated = [targetRel];
        badAllowlist.flutter.iosMigratedExemptions = {
          [targetRel]: {
            AlertDialog: {
              reason: badReason,
            },
          },
        };
        fs.writeFileSync(allowlistPath, JSON.stringify(badAllowlist, null, 2), 'utf8');
        assert.throws(
          () => checkUiConsistency({ rootDir: tmpRoot, silent: true }),
          /\[ios-migrated-invalid-exemption\]/,
          `Expected exemption reason "${badReason}" to be rejected`
        );
      }

      // Missing reason property fails closed
      const missingReasonAllowlist = structuredClone(baseAllowlist);
      missingReasonAllowlist.flutter.iosMigrated = [targetRel];
      missingReasonAllowlist.flutter.iosMigratedExemptions = {
        [targetRel]: {
          AlertDialog: {},
        },
      };
      fs.writeFileSync(allowlistPath, JSON.stringify(missingReasonAllowlist, null, 2), 'utf8');
      assert.throws(
        () => checkUiConsistency({ rootDir: tmpRoot, silent: true }),
        /\[ios-migrated-invalid-exemption\]/
      );

      // Orphaned exemption for a file not listed in iosMigrated fails closed
      const orphanAllowlist = structuredClone(baseAllowlist);
      orphanAllowlist.flutter.iosMigrated = [];
      orphanAllowlist.flutter.iosMigratedExemptions = {
        [targetRel]: {
          AlertDialog: {
            reason: 'Clear technical reason that still should fail because the file is not listed in iosMigrated.',
          },
        },
      };
      fs.writeFileSync(allowlistPath, JSON.stringify(orphanAllowlist, null, 2), 'utf8');
      assert.throws(
        () => checkUiConsistency({ rootDir: tmpRoot, silent: true }),
        /\[ios-migrated-orphaned-exemption\]/
      );
    } finally {
      fs.rmSync(tmpRoot, { recursive: true, force: true });
    }
  });

  it('10. Stage 1.6: Comments, docstrings, string literals, Colors.transparent, and unrelated identifiers do not cause false positives on iosMigrated files', () => {
    const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'daywell-ui-gov-ios-falsepos-'));
    try {
      copyMinimalUiFixtureRepo(tmpRoot);

      const allowlistPath = path.join(tmpRoot, 'scripts', 'ui_consistency_allowlist.json');
      const allowlist = JSON.parse(fs.readFileSync(allowlistPath, 'utf8'));
      const targetRel = 'flutter_app/lib/ui/screens/finance/finance_overview_tab.dart';
      const targetAbs = path.join(tmpRoot, targetRel);
      allowlist.flutter.iosMigrated = [targetRel];
      fs.writeFileSync(allowlistPath, JSON.stringify(allowlist, null, 2), 'utf8');

      fs.appendFileSync(
        targetAbs,
        [
          '',
          '// Migrated away from ListTile, AlertDialog, ElevatedButton, FilledButton, showModalBottomSheet, Colors.red, Color(0xFF000000)',
          '/* Nested comment /* ListTile AlertDialog */ showModalBottomSheet Colors.white Color(0xFFABCDEF) */',
          '/// Docstring mentioning [ListTile], [ElevatedButton], [FilledButton], [showModalBottomSheet].',
          'class _DaywellListTileThemeBridge {',
          '  final ListTileThemeData? listTileTheme = null;',
          '  final ElevatedButtonThemeData? elevatedButtonTheme = null;',
          '  final FilledButtonThemeData? filledButtonTheme = null;',
          '  final Color clearFill = Colors.transparent;',
          "  final String label = 'Never use ListTile, AlertDialog, ElevatedButton, FilledButton, or showModalBottomSheet';",
          "  final String rawNote = r'Raw AlertDialog and ListTile documentation string';",
          '  final String multiLineDoc = """',
          '    Multiline doc string mentioning ListTile and showModalBottomSheet',
          '  """;',
          '  void showFinanceModalBottomSheet() {}',
          '  Widget buildCustomAlertDialogRow() => const SizedBox();',
          '}',
        ].join('\n'),
        'utf8'
      );

      const result = checkUiConsistency({ rootDir: tmpRoot, silent: true });
      assert.strictEqual(result.passed, true);
      assert.strictEqual(result.iosMigratedCount, 1);
    } finally {
      fs.rmSync(tmpRoot, { recursive: true, force: true });
    }
  });
});
