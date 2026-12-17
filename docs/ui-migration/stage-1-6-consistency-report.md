# Stage 1.6 Completion Report — Consistency Checks and Documentation (Finance-Only UI Pilot)

> **Date:** 17 December 2026  
> **Stage:** `1.6` — Consistency Checks and Documentation (`ADR-021`, `Status: accepted` 2026-12-17)  
> **Scope:** Governance & documentation only (`scripts/ui_consistency_allowlist.json`, `scripts/check_ui_consistency.mjs`, `scripts/tests/ui_consistency_governance.test.mjs`, `docs/architecture/ui-design-system.md`, `docs/ui-migration/finance-pilot-track.md`). Zero files added to `iosMigrated`, zero production screen/widget/theme/token changes, zero dependency additions (`Stage 1.7` NOT started).  
> **Flutter CI Status:** Flutter/Dart SDK, Android SDK, and `.git` history are unavailable in this local container; Node.js governance & consistency checks ran locally, while `dart format`, `flutter analyze`, and `flutter test` remain **CI-pending**.

---

## 1. Existing Checker & Allowlist Findings (Pre-Edit Inventory)

1. **`scripts/check_ui_consistency.mjs`:**
   - Implemented three gates chained into `npm run lint` and `.github/workflows/android.yml`:
     1. `verifyDesignTokenParity()`: 1:1 literal parity between `shared_foundation/design_tokens.json` and `flutter_app/lib/core/shared_foundation.dart` (colors, spacing, radii, layout metrics, elevation, floating shadows, breakpoints, typography scale).
     2. `verifyFlutterUiColorCompliance()`: scans `flutter_app/lib/ui/**/*.dart` (excluding `*.g.dart` and `*_test.dart`) via `stripCommentsPreservingStringsAndLines()` for raw `Color(0x...)` literals and Material `Colors.*` calls (`Colors.transparent` exempted when `exemptColorsTransparent: true`).
     3. `verifyFlutterUiPrimitives()`: ensures all 16 canonical `Daywell*` widget class/enum symbols exist under `flutter_app/lib/ui/widgets/`.
   - **No `iosMigrated` list or raw Material pattern check existed prior to Stage 1.6.**
2. **`scripts/ui_consistency_allowlist.json`:**
   - `version`: `"1.0.0"`
   - `flutter.exemptColorsTransparent`: `true`
   - `flutter.forbiddenAllowlistFiles`: 5 migrated files (`more_view.dart`, `dashboard_view.dart`, `notes_view.dart`, `tasks_view.dart`, `quick_capture_dialog.dart`) blocked from appearing in `rawColorsAllowlist`.
   - `flutter.rawColorsAllowlist`: 2 zero-regression `maxCount: 0` entries (`backup_view.dart`, `finance_overview_tab.dart`), each carrying `maxCount` and `reason`.
   - **No `iosMigrated` or `iosMigratedExemptions` field existed prior to Stage 1.6.**

---

## 2. Rules Added or Extended

1. **Allowlist Schema Extensions (`scripts/ui_consistency_allowlist.json` + `loadAllowlist`):**
   - Added `flutter.iosMigrated: []` (initially empty) and `flutter.iosMigratedExemptions: {}`.
   - All existing `forbiddenAllowlistFiles`, `rawColorsAllowlist` (`maxCount: 0` entries), and `exemptColorsTransparent` remain preserved verbatim.
   - `loadAllowlist()` validates that `flutter.iosMigrated` is an array of unique normalized repo-relative paths (no wildcards; also supports `{ path, exemptions }` objects for future flexibility) and validates `flutter.iosMigratedExemptions` entries cleanly.
2. **Prohibited Raw Material Pattern Enforcement (`verifyFlutterIosMigratedCompliance`):**
   - Scans every file listed in `flutter.iosMigrated` after stripping comments (`//` and nested `/* ... */`) and Dart string literals (`'...'`, `"..."`, `'''...'''`, `"""..."""`, and raw `r'...'`/`r"..."`) via `stripCommentsAndStringsPreservingLines()` while preserving line numbers.
   - Detects all 7 required raw Material patterns using identifier/word boundaries so unrelated symbols (`ListTileThemeData`, `ElevatedButtonThemeData`, `FilledButtonThemeData`, `showFinanceModalBottomSheet`, `buildCustomAlertDialogRow`) do not false-trigger:
     - `ListTile`
     - `AlertDialog`
     - `ElevatedButton`
     - `FilledButton`
     - `showModalBottomSheet`
     - `Colors.*` (continuing to honor `exemptColorsTransparent` for `Colors.transparent`, and blocking `rawColorsAllowlist` conflicts with `maxCount > 0`)
     - `Color(0x...)`
   - Failure diagnostics emit `[ios-migrated-prohibited-pattern]`, the offending file path and line numbers, exact pattern name, actionable Daywell remediation guidance, and exemption instructions.
3. **Narrow Justified Exemption Validation:**
   - Rejects unknown pattern names, path wildcards, stale/missing file paths (`[ios-migrated-missing-file]`), orphaned exemptions for files not in `iosMigrated` (`[ios-migrated-orphaned-exemption]`), non-integer `maxCount < 1`, and missing/meaningless `reason` strings (`[ios-migrated-invalid-exemption]` — requires `>= 20` characters, `>= 4` meaningful words, and rejects placeholders like `"todo"`, `"exempt for now"`, `"temporary"`, `"n/a"`, `"skip for now"`).
   - If optional `maxCount` is recorded on an exemption, exceeding that count fails closed with `[ios-migrated-exemption-overflow]`.
   - Global `verifyFlutterUiColorCompliance` remains completely unweakened (e.g., raw `Color(0x...)` remains prohibited repo-wide under Constitution §2.4).

---

## 3. Exact Behavior of `iosMigrated`

- **When `flutter.iosMigrated` is `[]` (Stage 1.6 baseline):** Zero files are subjected to the raw Material pattern restriction; all existing color, token-parity, and 16-primitive checks continue operating identically across all `91` Flutter UI Dart files.
- **Unlisted files:** Non-Finance screens and not-yet-migrated Finance screens retain their exact pre-Stage 1.6 rules without forced migration.
- **When future Pilot Stages 2–4 add a migrated file to `flutter.iosMigrated`:** That file fails CI if any unexempted `ListTile`, `AlertDialog`, `ElevatedButton`, `FilledButton`, `showModalBottomSheet`, `Colors.*`, or `Color(0x...)` appears in code, preventing silent Material regression while keeping unmigrated files undisturbed.

---

## 4. Tests Added & Results

Extended [`scripts/tests/ui_consistency_governance.test.mjs`](../../scripts/tests/ui_consistency_governance.test.mjs) (all executed locally via `npm test` / `npm run lint`):

- **Test 1 (extended):** Verifies live repository passes `checkUiConsistency` with `iosMigratedCount === 0`, `flutterAllowlistCount === 2`, and complete token/primitive compliance.
- **Test 7:** Verifies empty `iosMigrated` passes and unlisted files containing `ListTile`, `AlertDialog`, `ElevatedButton`, `FilledButton`, and `showModalBottomSheet` preserve their existing allowed behavior.
- **Test 8:** Verifies a clean file listed in `iosMigrated` passes, and injecting any of the 7 required patterns (`ListTile`, `AlertDialog`, `ElevatedButton`, `FilledButton`, `showModalBottomSheet`, `Colors.*`, `Color(0x...)`) fails with `[ios-migrated-prohibited-pattern]`, file path, pattern name, and `Remediation:`.
- **Test 9:** Verifies a valid explicit exemption (`AlertDialog` with `maxCount: 1` and clear technical `reason`) passes, overflow fails with `[ios-migrated-exemption-overflow]`, missing/empty/short/placeholder reasons fail with `[ios-migrated-invalid-exemption]`, and orphaned exemptions fail with `[ios-migrated-orphaned-exemption]`.
- **Test 10:** Verifies `//` comments, nested `/* ... */` comments, `///` docstrings, single/multi-line/raw strings, `Colors.transparent`, and unrelated identifiers (`ListTileThemeData`, `ElevatedButtonThemeData`, `FilledButtonThemeData`, `showFinanceModalBottomSheet`, `buildCustomAlertDialogRow`) inside an `iosMigrated` file produce zero false positives.

**Result:** All 23 Node.js governance tests across 3 suites passed locally (expanded from 19 to 23 tests in `npm test`).

---

## 5. Documentation Updated

- **`docs/architecture/ui-design-system.md`:** Documented Stage 1.1–1.6 foundations in §3, §4.1, §7.1, and §7.2, explicitly recording:
  - Semantic color roles and `E1`–`E3` contrast guardrails;
  - Semantic typography roles and owner-confirmed system-font-only decision (no bundled fonts, no SF Pro);
  - Tabular figures (`FontFeature.tabularFigures()`) and Ethiopic font fallbacks (`1.24x–1.41x` line heights, `Noto Sans Ethiopic` / `Abyssinica SIL`, unverified OEM `tnum` caveat);
  - Layout metrics, `44dp`/`56dp` row heights vs. `48dp` interactive touch targets, and DPR-aware `DaywellHairline`;
  - Material `Icons` strategy and `DaywellIcons` registry (`DaywellIconSize.compact`, zero `cupertino_icons`);
  - `iosMigrated` enforcement rules and how to document narrow, specifically justified exemptions under `flutter.iosMigratedExemptions`;
  - Explicit non-Finance preservation rule prohibiting visual changes to non-Finance modules via shared components without owner approval (`ADR-021`).
- **`docs/ui-migration/finance-pilot-track.md`:** Recorded Stage `1.6` as `Code Implemented (Node verified; Flutter CI pending)` while keeping Stages `1.7+` and `2+` `Planned` / `Deferred`.
- **`docs/ui-migration/stage-1-6-consistency-report.md`:** This completion report.

---

## 6. Files Changed

- **Modified:** `scripts/ui_consistency_allowlist.json` — Added `"iosMigrated": []` and `"iosMigratedExemptions": {}` under `flutter`, preserving all existing allowlist fields.
- **Modified:** `scripts/check_ui_consistency.mjs` — Added `stripCommentsAndStringsPreservingLines`, `IOS_MIGRATED_RULES`, allowlist/exemption validation, and `verifyFlutterIosMigratedCompliance`.
- **Modified:** `scripts/tests/ui_consistency_governance.test.mjs` — Updated Test 1 and added Tests 7–10 covering all Stage 1.6 requirements.
- **Modified:** `docs/architecture/ui-design-system.md` — Updated §3, §4.1, §7.1, and §7.2 with complete Stage 1.1–1.6 contracts and governance rules.
- **Modified:** `docs/ui-migration/finance-pilot-track.md` — Updated execution state and Stage 1.6 row.
- **Created:** `docs/ui-migration/stage-1-6-consistency-report.md` — This completion report.

---

## 7. Checks Executed & Checks Still Pending

- **Executed Locally (Node.js 22):**
  - `npm run check-foundation` (`node scripts/sync_foundation.mjs --check`) — Passed.
  - `npm run check-architecture` (`node scripts/check_architecture_boundaries.mjs`) — Passed (`201` Dart files checked, `14` documented allowlist edges).
  - `npm run check-migrations` (`node scripts/check_migration_compatibility.mjs`) — Passed (`schemaVersion=18`, `17` ascending upgrade steps).
  - `npm run check-ui` (`node scripts/check_ui_consistency.mjs`) — Passed (`91` Flutter UI files, `0 Color(0x...)`, `2` bounded legacy `Colors.*` entries, `0 iosMigrated` files).
  - `npm test` (`node --test scripts/tests/*.test.mjs`) — Passed (`23/23` tests across `3` suites).
  - `npm run lint` (`check-foundation && check-architecture && check-migrations && check-ui && npm test`) + `compile_applet` — Passed on final edits.
- **Pending CI (Flutter/Dart/Android SDK Unavailable Locally):**
  - `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`, and Android APK build remain **unverified locally** and pending `.github/workflows/android.yml`.

---

## 8. Limitations & Risks

1. **Regex-Based Dart Pattern Scanning:** While `stripCommentsAndStringsPreservingLines()` removes comments and string literal bodies cleanly and regex word boundaries prevent identifier collisions (`ListTileThemeData`, `showFinanceModalBottomSheet`), Dart string interpolation expressions `${...}` inside string literals are also stripped; UI widget calls should never live inside string interpolation, though developers should keep widget construction in normal expressions.
2. **Future Stage Adoption Discipline:** `iosMigrated` only protects files explicitly added to `scripts/ui_consistency_allowlist.json`; Pilot Stages 2–4 must add each migrated Finance file as it lands, keeping non-Finance files unlisted until post-pilot expansion approval.
3. **CI Flutter Execution Pending:** Flutter test suites added in Stages 1.1–1.5 remain pending CI confirmation alongside Stage 1.6.
