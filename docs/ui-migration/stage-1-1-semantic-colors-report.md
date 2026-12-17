# Stage 1.1 Completion Report — iOS-Inspired Semantic Color Roles (Finance-Only UI Pilot)

> **Date:** 17 December 2026  
> **Stage:** `1.1` — Add iOS-Inspired Semantic Color Roles (`ADR-021`, `Status: accepted` 2026-12-17)  
> **Scope:** Finance-Only UI Migration Pilot design-token and `DaywellSemanticColors` foundation (`Stage 1.2` NOT started; zero screen redesigns; zero non-Finance visual changes)  
> **Branch Status:** Requested branch `ui/ios-1-1` could not be created locally because `.git` is not initialized in `/app/applet` (`git status` -> `fatal: not a git repository`).  
> **Verification Summary:** `Code Implemented` — Node governance (`npm run sync-foundation`, `npm run lint`, `19/19` governance tests) passed locally; **Flutter SDK checks (`flutter analyze`, `flutter test`) are `Unverified` locally** because `flutter` / `dart` / `adb` binaries are not installed in this container (must run in CI / local Flutter SDK).

---

## 1. Pre-Edit Inspection Findings

1. **Token Structure & Naming (`shared_foundation/design_tokens.json` v1.1.0):**
   - `colors` organizes tokens under five top-level groups: `primary`, `secondary`, `surface`, `text`, and `semantic`.
   - Brightness-coupled tokens use camelCase `<role>Light` / `<role>Dark` suffixes (e.g. `surface.canvasLight/Dark`, `text.primaryLight/Dark`, `primary.onLight/Dark`).
   - All color values are strict opaque 6-digit `#RRGGBB` strings validated by `HEX_COLOR_REGEX = /^#[0-9A-Fa-f]{6}$/` in `scripts/sync_foundation.mjs`.
2. **Code Generation & Parity Enforcement (`scripts/sync_foundation.mjs`, `scripts/check_ui_consistency.mjs`, `scripts/foundation_compatibility_baseline.json`):**
   - `COLOR_SCHEMA` (`scripts/sync_foundation.mjs`) whitelists and requires every color key per group; `buildDartFoundation()` emits `SharedDesignTokens` constants in `flutter_app/lib/core/shared_foundation.dart`.
   - `verifyDesignTokenParity()` (`scripts/check_ui_consistency.mjs`) verifies 1:1 literal parity between `design_tokens.json` and `shared_foundation.dart`, while `verifyFlutterUiColorCompliance()` enforces zero raw `Color(0x...)` literals and zero unallowlisted `Colors.*` calls across `flutter_app/lib/ui/`.
   - `foundation_compatibility_baseline.json` locks `protectedDesignTokens` against undocumented removals (`ADR-007`).
3. **Existing `DaywellSemanticColors` (`flutter_app/lib/core/theme/daywell_theme_extensions.dart`):**
   - Previously defined 38 `final Color` fields (28 finance/status + 6 surface + 4 text), all `required` in the unnamed `const DaywellSemanticColors(...)` constructor, plus `.light()`, `.dark()`, `copyWith()`, and `lerp()`.
   - Only `daywell_theme.dart`, `finance_accounts_tab.dart` (6 direct `.light()`/`.dark()` calls), and `daywell_theme_test.dart` instantiate `DaywellSemanticColors`.
4. **Existing Test Coverage:**
   - `flutter_app/test/shared_design_tokens_test.dart` asserts `SharedDesignTokens.tokenVersion == '1.1.0'` and exact ARGB values.
   - `flutter_app/test/daywell_theme_test.dart` asserts theme token mapping, `copyWith`/`lerp`, `BuildContext.daywellColors`, `AnimatedTheme` transitions, and WCAG `>= 4.5:1` / `>= 3.0:1` contrast via `_contrastRatio()`.
5. **Preflight vs. Live Repository Discrepancies Resolved:**
   - `docs/ui-migration/stage-1-1-color-role-plan.md` predated owner acceptance of `ADR-021` and left four open questions (§7.1). With `ADR-021` now `accepted`:
     1. **Opaque `#RRGGBB` format** is used (`HEX_COLOR_REGEX` intact; zero 8-digit `#AARRGGBB` hexes).
     2. **Light `groupedBackground`** maps to `surface.subtleLight` (`#F2F0E8`), keeping `canvasLight` (`#FAF9F5`) untouched for non-Finance screens while pairing grouped headers with `labelSecondary`.
     3. **Dark `destructive`** maps to `semantic.onErrorContainerDark` (`#FECACA`), matching `DaywellTheme.darkColorScheme.error`.
     4. **`design_tokens.json` `version` remains `'1.1.0'`** because repository rules do not require a semver bump for backward-compatible additive keys (`shared_design_tokens_test.dart:11`).
   - Minor math clarification vs. preflight §4.2: pre-composited opaque `separatorDark` (`#39413F`, 14% `#F9FAFB` over `#1A2320`) yields `1.53:1` over `cardDark` (`#1A2320`) and `1.38:1` over `elevatedDark` (`#212C28`), vs. `1.55:1` noted in preflight for a live translucent overlay on `elevatedDark` (still substantially clearer than `dividerDark` at `1.02:1`).

---

## 2. Added Semantic Color Roles (Light & Dark)

Every existing token value in `shared_foundation/design_tokens.json` is preserved byte-for-byte. All 14 roles below are derived from Daywell's existing palette:

| # | Semantic Role | `design_tokens.json` Key (`*Light` / `*Dark`) | `SharedDesignTokens` Constant | `DaywellSemanticColors` Property | Light (`#RRGGBB`) | Dark (`#RRGGBB`) | Derivation from Existing Daywell Palette |
| :-: | :--- | :--- | :--- | :--- | :---: | :---: | :--- |
| 1 | Grouped background | `surface.groupedBackgroundLight` / `Dark` | `groupedBackgroundLight` / `Dark` | `groupedBackground` | `#F2F0E8` | `#121816` | Direct: `surface.subtleLight` / `surface.canvasDark` |
| 2 | Secondary grouped background | `surface.groupedSecondaryBackgroundLight` / `Dark` | `groupedSecondaryBackgroundLight` / `Dark` | `groupedSecondaryBackground` | `#FFFFFF` | `#1A2320` | Direct: `surface.cardLight` / `surface.cardDark` |
| 3 | Elevated grouped background | `surface.groupedElevatedBackgroundLight` / `Dark` | `groupedElevatedBackgroundLight` / `Dark` | `groupedElevatedBackground` | `#FFFFFF` | `#212C28` | Direct: `surface.elevatedLight` / `surface.elevatedDark` |
| 4 | Separator (hairline) | `surface.separatorLight` / `Dark` | `separatorLight` / `Dark` | `separator` | `#E2E3E5` | `#39413F` | Pre-composited: `12%` `#111827` (`text.primaryLight`) on `#FFFFFF` / `14%` `#F9FAFB` (`text.primaryDark`) on `#1A2320` |
| 5 | Opaque separator | `surface.opaqueSeparatorLight` / `Dark` | `opaqueSeparatorLight` / `Dark` | `opaqueSeparator` | `#E5E7EB` | `#2B3A34` | Direct: `surface.borderLight` / `surface.borderDark` |
| 6 | Fill level 1 | `surface.fillPrimaryLight` / `Dark` | `fillPrimaryLight` / `Dark` | `fillPrimary` | `#E4E6E8` | `#394242` | Pre-composited: `18%` `#6B7280` (`text.mutedLight`) on `#FFFFFF` / `24%` `#9CA3AF` (`text.mutedDark`) on `#1A2320` |
| 7 | Fill level 2 | `surface.fillSecondaryLight` / `Dark` | `fillSecondaryLight` / `Dark` | `fillSecondary` | `#EDEEF0` | `#2F3737` | Pre-composited: `12%` `#6B7280` on `#FFFFFF` / `16%` `#9CA3AF` on `#1A2320` |
| 8 | Fill level 3 | `surface.fillTertiaryLight` / `Dark` | `fillTertiaryLight` / `Dark` | `fillTertiary` | `#F3F4F5` | `#27302E` | Pre-composited: `8%` `#6B7280` on `#FFFFFF` / `10%` `#9CA3AF` on `#1A2320` |
| 9 | Primary label | `text.labelPrimaryLight` / `Dark` | `labelPrimaryLight` / `Dark` | `labelPrimary` | `#111827` | `#F9FAFB` | Direct: `text.primaryLight` / `text.primaryDark` |
| 10 | Secondary label | `text.labelSecondaryLight` / `Dark` | `labelSecondaryLight` / `Dark` | `labelSecondary` | `#4B5563` | `#CBD5E1` | Direct: `text.secondaryLight` / `text.secondaryDark` |
| 11 | Tertiary label | `text.labelTertiaryLight` / `Dark` | `labelTertiaryLight` / `Dark` | `labelTertiary` | `#6B7280` | `#9CA3AF` | Direct: `text.mutedLight` / `text.mutedDark` |
| 12 | Quaternary label | `text.labelQuaternaryLight` / `Dark` | `labelQuaternaryLight` / `Dark` | `labelQuaternary` | `#9CA3AF` | `#5C6B64` | Direct: `text.disabledLight` / `text.disabledDark` |
| 13 | Tint | `primary.tintLight` / `Dark` | `tintLight` / `Dark` | `tint` | `#1B4D3E` | `#81C784` | Direct: `primary.emerald` / `primary.darkMode` |
| 14 | Destructive | `semantic.destructiveLight` / `Dark` | `destructiveLight` / `Dark` | `destructive` | `#DC2626` | `#FECACA` | Direct: `semantic.error` / `semantic.onErrorContainerDark` |

---

## 3. WCAG 2.1 Contrast Verification & Documented Exceptions

Computed directly via sRGB relative luminance (`(Lmax + 0.05) / (Lmin + 0.05)`):

### 3.1 Light Theme Ratios (Target: `>= 4.50:1` Normal Text)

| Foreground Role | Hex | `groupedBackground` (`#F2F0E8`) | `groupedSecondaryBackground` / `groupedElevatedBackground` (`#FFFFFF`) | `fillPrimary` (`#E4E6E8`) | `fillSecondary` (`#EDEEF0`) | `fillTertiary` (`#F3F4F5`) | Result |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| `labelPrimary` | `#111827` | **15.55:1** | **17.74:1** | **14.18:1** | **15.28:1** | **16.11:1** | **PASS** all |
| `labelSecondary` | `#4B5563` | **6.62:1** | **7.56:1** | **6.04:1** | **6.51:1** | **6.86:1** | **PASS** all |
| `labelTertiary` | `#6B7280` | `4.24:1` *(E2)* | **4.83:1** | `3.86:1` *(E2)* | `4.16:1` *(E2)* | `4.39:1` *(E2)* | **PASS** on white cards (`#FFFFFF`); **E2** on `#F2F0E8` & fills |
| `labelQuaternary` | `#9CA3AF` | `2.23:1` *(E1)* | `2.54:1` *(E1)* | `2.03:1` | `2.19:1` | `2.31:1` | **E1** (disabled/decorative only) |
| `tint` | `#1B4D3E` | **8.45:1** | **9.64:1** | **7.71:1** | **8.31:1** | **8.76:1** | **PASS** all (`primary.onLight` `#FFFFFF` on `tint` = **9.64:1**) |
| `destructive` | `#DC2626` | `4.23:1` *(E2)* | **4.83:1** | `3.86:1` *(E2)* | `4.16:1` *(E2)* | `4.39:1` *(E2)* | **PASS** on white cards (`#FFFFFF`) & `#FFFFFF` on `#DC2626` (**4.83:1**); **E2** on `#F2F0E8` & fills |

### 3.2 Dark Theme Ratios (Target: `>= 4.50:1` Normal Text)

| Foreground Role | Hex | `groupedBackground` (`#121816`) | `groupedSecondaryBackground` (`#1A2320`) | `groupedElevatedBackground` (`#212C28`) | `fillPrimary` (`#394242`) | `fillSecondary` (`#2F3737`) | `fillTertiary` (`#27302E`) | Result |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| `labelPrimary` | `#F9FAFB` | **17.21:1** | **15.40:1** | **13.81:1** | **9.89:1** | **11.67:1** | **12.98:1** | **PASS** all |
| `labelSecondary` | `#CBD5E1` | **12.11:1** | **10.84:1** | **9.72:1** | **6.96:1** | **8.21:1** | **9.13:1** | **PASS** all |
| `labelTertiary` | `#9CA3AF` | **7.08:1** | **6.34:1** | **5.68:1** | `4.07:1` *(E3)* | **4.80:1** | **5.34:1** | **PASS** on all 3 grouped surfaces + `fillSecondary`/`fillTertiary`; **E3** on `fillPrimary` |
| `labelQuaternary` | `#5C6B64` | `3.20:1` *(E1)* | `2.87:1` *(E1)* | `2.57:1` *(E1)* | `1.84:1` | `2.17:1` | `2.42:1` | **E1** (disabled/decorative only) |
| `tint` | `#81C784` | **8.94:1** | **8.00:1** | **7.17:1** | **5.14:1** | **6.06:1** | **6.74:1** | **PASS** all (`primary.onDark` `#0E241C` on `tint` = **8.10:1**) |
| `destructive` | `#FECACA` | **12.43:1** | **11.12:1** | **9.97:1** | **7.14:1** | **8.43:1** | **9.37:1** | **PASS** all (`onErrorContainerDark` on `errorContainerDark` `#451215` = **10.75:1**) |

### 3.3 Documented Exceptions & Substitute Label Rules
- **Exception E1 (`labelQuaternary`):** Below `4.5:1` across all surfaces (`2.03–2.54:1` light, `1.84–3.20:1` dark). Restricted strictly to disabled controls (WCAG 2.1 §1.4.3 inactive exemption) and decorative non-informational marks. Never use for input placeholders, empty-state copy, or numeric/date metadata.
- **Exception E2 (Light `labelTertiary` & Light `destructive` on `#F2F0E8` and Light fills):**
  - Grouped section headers/footers sitting directly on Light `groupedBackground` (`#F2F0E8`) MUST use **`labelSecondary`** (`#4B5563`, `6.62:1`).
  - Text inside Light `fillPrimary` / `fillSecondary` / `fillTertiary` (search bars, segmented tracks, neutral pills) MUST use **`labelPrimary`**, **`labelSecondary`**, or **`tint`** (`6.04–16.11:1`), never `labelTertiary`.
  - Destructive text in Light mode sits inside white `groupedSecondaryBackground` rows (`4.83:1`), uses `errorContainer` / `onErrorContainer` (`8.20:1`), or uses large/bold `>= 14pt bold` (`>= 3.0:1`).
- **Exception E3 (Dark `labelTertiary` on `fillPrimary` `#394242`):** Sits at `4.07:1`. Inside dark `fillPrimary` containers, substitute **`labelPrimary`** (`9.89:1`) or **`labelSecondary`** (`6.96:1`).
- **Non-text surface hierarchy:** `groupedSecondaryBackground` vs `groupedBackground` steps at `1.141:1` (light) and `1.117:1` (dark); `dark groupedElevatedBackground` vs `groupedSecondaryBackground` steps at `1.115:1`. Structural dividers (`separator` `1.28:1` light / `1.53:1` on `cardDark` / `1.38:1` on `elevatedDark`; `opaqueSeparator` `1.24:1` light / `1.21–1.50:1` dark) are non-interactive boundaries exempt from interactive `3.0:1` focus/control border contrast.

---

## 4. Backward Compatibility & Non-Finance Isolation

- **38-Argument Constructor Preservation (`ADR-007`):** All 14 new fields are optional (`Color? ...`) on `const DaywellSemanticColors(...)` with initializer fallbacks (`groupedBackground = groupedBackground ?? surfaceSubtle`, `groupedSecondaryBackground = groupedSecondaryBackground ?? card`, `groupedElevatedBackground = groupedElevatedBackground ?? elevated`, `separator = separator ?? divider`, `opaqueSeparator = opaqueSeparator ?? border`, `labelPrimary = labelPrimary ?? textPrimary`, `labelSecondary = labelSecondary ?? textSecondary`, `labelTertiary = labelTertiary ?? textMuted`, `labelQuaternary = labelQuaternary ?? textDisabled`, `destructive = destructive ?? error`, and `SharedDesignTokens.*Light` defaults for `fillPrimary`/`fillSecondary`/`fillTertiary`/`tint`).
- **Full `ThemeExtension` Support:** `.light()`, `.dark()`, `copyWith(...)`, and `lerp(...)` cover all 52 fields (38 existing + 14 new).
- **Zero Non-Finance Visual Impact:** `DaywellTheme.light`, `DaywellTheme.dark`, `DaywellComponentThemes`, `DaywellTypography`, existing `Daywell*` shared widgets, and all non-Finance screens do not read the 14 new properties and remain visually unchanged.

---

## 5. Modified & Created Files

| File | Role in Stage 1.1 |
| :--- | :--- |
| `shared_foundation/design_tokens.json` | Added 14 light/dark opaque `#RRGGBB` semantic color tokens (`28` entries); preserved `version: "1.1.0"` and all existing token values. |
| `scripts/sync_foundation.mjs` | Extended `COLOR_SCHEMA` and `buildDartFoundation()` for the 28 new color constants. |
| `scripts/check_ui_consistency.mjs` | Extended `verifyDesignTokenParity()` to enforce JSON-to-Dart parity on all 28 new constants. |
| `scripts/foundation_compatibility_baseline.json` | Additively registered the 28 new color keys under `protectedDesignTokens.colors`. |
| `flutter_app/lib/core/shared_foundation.dart` | **Regenerated via `npm run sync-foundation`** (not hand-edited). |
| `flutter_app/lib/core/theme/daywell_theme_extensions.dart` | Added the 14 `final Color` fields, optional backward-compatible constructor fallbacks, `.light()`, `.dark()`, `copyWith()`, and `lerp()`. |
| `scripts/tests/ui_consistency_governance.test.mjs` | Added token-drift check for `separatorLight` and parity assertions for all 28 new Dart constants. |
| `scripts/tests/foundation_governance.test.mjs` | Added `ADR-007` removal test for `colors.surface.separatorLight`. |
| `flutter_app/test/shared_design_tokens_test.dart` | Added `SharedDesignTokens` ARGB assertions for all 28 new color constants while keeping all existing assertions intact. |
| `flutter_app/test/daywell_theme_test.dart` | Added assertions for all 14 `DaywellSemanticColors` light/dark fields, 38-arg legacy constructor fallback behavior, `copyWith`/`lerp`, `BuildContext.daywellColors`, and WCAG contrast verification with documented exceptions `E1`–`E3`. |
| `docs/architecture/shared-foundation.md` | Same-stage documentation update (`AGENTS.md` §6) reflecting the additive Stage 1.1 tokens in `design_tokens.json`. |
| `docs/architecture/ui-design-system.md` | Same-stage documentation update (`AGENTS.md` §6) reflecting Stage 1.1 status and semantic roles on `DaywellSemanticColors`. |
| `docs/ui-migration/finance-pilot-track.md` | Recorded Stage `1.1` as `Code Implemented (Node governance verified; Flutter SDK CI pending)` while keeping Stages `1.2+` `Planned` / `Deferred`. |
| `docs/ui-migration/stage-1-1-semantic-colors-report.md` | This completion report. |

---

## 6. Verification Executed & Pending CI Checks

| Check | Outcome | Notes |
| :--- | :---: | :--- |
| `npm run sync-foundation` | **Passed** | Regenerated `shared_foundation_core.dart` & `shared_foundation.dart` cleanly (`baselineDiff=skipped-no-git`). |
| `npm run lint` (`check-foundation`, `check-architecture`, `check-migrations`, `check-ui`, `npm test`) | **Passed** | `196` Dart files architecture-checked; `89` Flutter UI files checked (`0 Color(0x...)`, `2` bounded legacy allowlist files); `19/19` tests passed across `3` Node governance suites. |
| `which flutter dart adb` | **Not installed locally** | Container has no Flutter/Dart SDK or Android tooling. |
| `flutter analyze` | **Unverified locally (CI pending)** | Must be executed in `.github/workflows/android.yml` or local Flutter SDK. |
| `flutter test test/shared_design_tokens_test.dart test/daywell_theme_test.dart` | **Unverified locally (CI pending)** | Must be executed in `.github/workflows/android.yml` or local Flutter SDK before merging Stage 1.1. |

---

## 7. Next Authorized Step

Stage `1.1` stops here cleanly per `ADR-021` stage discipline. Stage `1.2` (typography scale refinements) and Stage `1.4` (Finance-scoped theme wrapper) have **not** started.
