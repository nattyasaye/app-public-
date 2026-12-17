# Stage 1.1 Preflight — Semantic Color Role Mapping Plan (Finance-Only UI Pilot)

> **Date:** 17 December 2026  
> **Stage:** `1.1 Preflight` — Audit and Implementation Plan Only (**No code, token, generated file, theme, or test edits made**)  
> **Track Reference:** [`docs/ui-migration/finance-pilot-track.md`](./finance-pilot-track.md)  
> **Companion Audits:** [`docs/ui-migration/audit-00-shell-shared.md`](./audit-00-shell-shared.md) · [`docs/ui-migration/audit-01-finance.md`](./audit-01-finance.md) · [`docs/ui-migration/baseline-00-finance.md`](./baseline-00-finance.md)  
> **Governing Proposal:** [`docs/architecture/decisions/ADR-021-ios-design-principles-ui-migration.md`](../architecture/decisions/ADR-021-ios-design-principles-ui-migration.md) (`Status: proposed` — awaiting explicit owner acceptance; Finance-only pilot execution scope explicitly approved)  
> **Additional Authorities:** `PROJECT_CONSTITUTION.md` (§2.3, §2.4, §2.11), `ADR-002`, `ADR-003`, `ADR-005`, `ADR-007`, `ADR-020`, `docs/architecture/shared-foundation.md`, `docs/architecture/ui-design-system.md`

---

## 1. Objective & Scope Guardrails

Stage 1.1 prepares the additive semantic color roles needed for classic iOS 15–18 visual hierarchy (`grouped` surfaces, hairline/opaque separators, 3-level fills, 4-level labels, emerald `tint`, and `destructive`) inside Daywell's **Finance-only UI migration pilot**.

Every design choice in this plan obeys six non-negotiable constraints:
1. **Derive strictly from Daywell's existing palette:** Zero new brand hexes or hue inventions outside `shared_foundation/design_tokens.json` (`v1.1.0`).
2. **Preserve every existing token value and symbol:** All existing colors (`primary`, `secondary`, `surface`, `text`, `semantic`), `DaywellSemanticColors` fields, `DaywellTheme.light` / `.dark`, and `DaywellComponentThemes` remain intact (`ADR-007`, `npm run check-foundation`, `npm run check-ui`).
3. **Generate from Shared Foundation and expose via `DaywellSemanticColors`:** All new color roles flow through `shared_foundation/design_tokens.json` → `scripts/sync_foundation.mjs` → `flutter_app/lib/core/shared_foundation.dart` → `DaywellSemanticColors` (`context.daywellColors`).
4. **Honest WCAG contrast accounting:** Report exact light/dark text contrast ratios and document exceptions transparently rather than mutating Daywell's palette values to force passing numbers.
5. **Non-Finance isolation:** Non-Finance screens (`DashboardView`, `TasksView`, `CalendarView`, `NotesView`, `ProjectsWorkspaceScreen`, `MoreView`, `NotificationsSettingsScreen`, `BackupView`, `QuickCaptureDialog`) and existing `Daywell*` widgets do not consume the new roles and experience zero visual change.
6. **Status honesty:** `ADR-021` remains `proposed`; Stage 1.1 implementation has **not** started.

---

## 2. Inspected Artifacts & Pipeline Constraints

### 2.1 Inspected Source & Governance Files
- `shared_foundation/design_tokens.json` (`v1.1.0`: 58 color tokens across `primary`, `secondary`, `surface`, `text`, `semantic`, plus typography, spacing, radii, elevation, breakpoints).
- `scripts/sync_foundation.mjs` (`COLOR_SCHEMA`, `HEX_COLOR_REGEX`, `validateDesignTokens`, `buildDartFoundation`, `validateContractNonRegression`).
- `scripts/foundation_compatibility_baseline.json` (`protectedDesignTokens` baseline for `ADR-007`).
- `scripts/check_ui_consistency.mjs` (`verifyDesignTokenParity`, `verifyFlutterUiColorCompliance`) & `scripts/tests/ui_consistency_governance.test.mjs`.
- `flutter_app/lib/core/shared_foundation.dart` (`SharedDesignTokens`).
- `flutter_app/lib/core/theme/daywell_theme_extensions.dart` (`DaywellSemanticColors`, 38 existing `final Color` fields + `DaywellSemanticColorsContext`).
- `flutter_app/lib/core/theme/daywell_theme.dart`, `daywell_component_themes.dart`, `flutter_app/lib/ui/widgets/buttons/daywell_button.dart`, `flutter_app/lib/ui/widgets/feedback/daywell_status_tone.dart`, `flutter_app/lib/ui/screens/finance/finance_accounts_tab.dart`.
- `flutter_app/test/daywell_theme_test.dart`, `flutter_app/test/shared_design_tokens_test.dart`, `flutter_app/lib/ui/widgets/daywell_theme_showcase.dart`.

### 2.2 Critical Code-Generation Findings
1. **Rigid `#RRGGBB` Regex (`scripts/sync_foundation.mjs:11, 201–205`):**
   - `HEX_COLOR_REGEX = /^#[0-9A-Fa-f]{6}$/` validates every entry in `tokens.colors.{primary, secondary, surface, text, semantic}` as a 6-digit opaque hex string, and `hexToDartColor()` emits `Color(0xFF...)`.
   - `COLOR_SCHEMA` (`sync_foundation.mjs:13–84`) only reads those 5 color groups, and `buildDartFoundation` (`sync_foundation.mjs:1677–1833`) explicitly selects which keys become `SharedDesignTokens` constants.
   - **Implication:** Adding any new token role to `design_tokens.json` requires updating `COLOR_SCHEMA` and `buildDartFoundation` in `scripts/sync_foundation.mjs` (plus `verifyDesignTokenParity` in `scripts/check_ui_consistency.mjs`), then running `npm run sync-foundation`.
2. **Opaque `#RRGGBB` vs. Translucent `#AARRGGBB` Representation for `separator` & `fillLevel1–3`:**
   - **Opaque `#RRGGBB` (Recommended default for Stage 1.1):** Deriving `separator` and `fillLevel1–3` by pre-compositing an existing Daywell palette token over the theme's grouped card surface (`#FFFFFF` light / `#1A2320` dark) produces deterministic `#RRGGBB` hex values that keep `HEX_COLOR_REGEX` (`^#[0-9A-Fa-f]{6}$`) and `verifyDesignTokenParity` compatible without changing hex format parsing, and guarantees deterministic WCAG contrast values.
   - **Alternative — Translucent `#AARRGGBB` (Opt-in if multi-layer overlay fidelity is preferred):** Allows `separator` and `fillLevel1–3` to adapt dynamically over *both* `groupedSecondaryBackground` (`#1A2320` dark) and `groupedElevatedBackground` (`#212C28` dark), preventing `dividerDark`-like blending loss inside elevated sheets. However, it requires adding `#AARRGGBB` support (`^#([0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$`) in `sync_foundation.mjs` (for token colors only, leaving `cat.colorHex` strictly `#RRGGBB`) and updating `hexToDartColor` + `check_ui_consistency.mjs`.
   - Both representations use **only** existing Daywell palette source colors; Section 3 lists exact values for the recommended `#RRGGBB` representation alongside the exact Daywell palette anchor and alpha formula so either encoding is transparent.

---

## 3. Proposed 14-Role Semantic Color Mapping

### 3.1 Existing Daywell Palette Anchors Referenced (Unchanged)
- **Primary:** `emerald` `#1B4D3E`, `darkMode` `#81C784`
- **Surface (Light):** `canvasLight` `#FAF9F5`, `subtleLight` `#F2F0E8`, `cardLight` `#FFFFFF`, `elevatedLight` `#FFFFFF`, `borderLight` `#E5E7EB`, `dividerLight` `#ECEAE3`
- **Surface (Dark):** `canvasDark` `#121816`, `subtleDark` `#161E1B`, `cardDark` `#1A2320`, `elevatedDark` `#212C28`, `borderDark` `#2B3A34`, `dividerDark` `#222E29`
- **Text:** `primaryLight` `#111827`, `secondaryLight` `#4B5563`, `mutedLight` `#6B7280`, `disabledLight` `#9CA3AF`; `primaryDark` `#F9FAFB`, `secondaryDark` `#CBD5E1`, `mutedDark` `#9CA3AF`, `disabledDark` `#5C6B64`
- **Semantic:** `error` `#DC2626`, `onErrorContainerDark` `#FECACA`, `onExpenseContainerDark` `#FCA5A5`

### 3.2 Complete Role Mapping Table

| # | Requested Role | Proposed `DaywellSemanticColors` Property | Proposed `design_tokens.json` / `SharedDesignTokens` Keys (`*Light` / `*Dark`) | Light Mapping & Value | Dark Mapping & Value | Mapping Type & Derivation Formula | Intended Semantic Use (Finance Pilot) |
| :---: | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | **Grouped background** | `groupedBackground` | `surface.groupedBackgroundLight`<br>`surface.groupedBackgroundDark` | `surface.subtleLight`<br>`#F2F0E8` | `surface.canvasDark`<br>`#121816` | **Direct** *(Light: `subtleLight` yields `1.14:1` step behind `#FFFFFF` cards, matching classic iOS `#F2F2F7`/`#FFFFFF` `1.12:1` separation while preserving warm cream; Dark: `canvasDark`)* *(Alt: `canvasLight` `#FAF9F5` -> `1.05:1` step)* | Primary backdrop canvas behind inset grouped Finance sections and workspace panes. |
| 2 | **Secondary grouped background** | `groupedSecondaryBackground` | `surface.groupedSecondaryBackgroundLight`<br>`surface.groupedSecondaryBackgroundDark` | `surface.cardLight`<br>`#FFFFFF` | `surface.cardDark`<br>`#1A2320` | **Direct** *(Light: `cardLight`; Dark: `cardDark`, `1.12:1` step above `canvasDark`)* | Inset grouped card / list-section container background sitting on `groupedBackground`. |
| 3 | **Elevated grouped background** | `groupedElevatedBackground` | `surface.groupedElevatedBackgroundLight`<br>`surface.groupedElevatedBackgroundDark` | `surface.elevatedLight`<br>`#FFFFFF` | `surface.elevatedDark`<br>`#212C28` | **Direct** *(Light: `elevatedLight`; Dark: `elevatedDark`, `1.12:1` step above `cardDark`, `1.25:1` above `canvasDark`)* | Elevated Finance modal bottom sheets, popovers, and nested elevated grouped containers. |
| 4 | **Separator (hairline)** | `separator` | `surface.separatorLight`<br>`surface.separatorDark` | `#E2E3E5`<br>*(or translucent `0x1F111827`)* | `#39413F`<br>*(or translucent `0x24F9FAFB`)* | **Derived** *(Light: `text.primaryLight` `#111827` @ **12%** over `cardLight` `#FFFFFF` -> `#E2E3E5`; Dark: `text.primaryDark` `#F9FAFB` @ **14%** over `cardDark` `#1A2320` -> `#39413F`. Chosen because existing `dividerDark` `#222E29` virtually vanishes on `elevatedDark` `#212C28` at `1.02:1`, whereas `14%` `#F9FAFB` stays visible at `1.53:1`/`1.55:1`.)* | Thin inset row dividers inside grouped lists and between stacked Finance ledger items. |
| 5 | **Opaque separator** | `opaqueSeparator` | `surface.opaqueSeparatorLight`<br>`surface.opaqueSeparatorDark` | `surface.borderLight`<br>`#E5E7EB` | `surface.borderDark`<br>`#2B3A34` | **Direct** *(Light: `borderLight` [`1.24:1` on `cardLight`, `1.09:1` on `subtleLight`]; Dark: `borderDark` [`1.50:1` on `canvasDark`, `1.35:1` on `cardDark`, `1.21:1` on `elevatedDark`])* | Non-translucent structural borders, pinned sticky-header dividers, and drawer/sidebar `VerticalDivider`s where scroll content must not bleed through. |
| 6 | **Fill level 1** | `fillPrimary` | `surface.fillPrimaryLight`<br>`surface.fillPrimaryDark` | `#E4E6E8`<br>*(or `0x2E6B7280`)* | `#394242`<br>*(or `0x3D9CA3AF`)* | **Derived** *(Light: `text.mutedLight` `#6B7280` @ **18%** over `cardLight` `#FFFFFF`; Dark: `text.mutedDark` `#9CA3AF` @ **24%** over `cardDark` `#1A2320`)* | Strongest subtle neutral fill: clear/close icon wells, active segmented control pill (dark), prominent secondary icon containers. |
| 7 | **Fill level 2** | `fillSecondary` | `surface.fillSecondaryLight`<br>`surface.fillSecondaryDark` | `#EDEEF0`<br>*(or `0x1F6B7280`)* | `#2F3737`<br>*(or `0x299CA3AF`)* | **Derived** *(Light: `text.mutedLight` `#6B7280` @ **12%** over `cardLight` `#FFFFFF`; Dark: `text.mutedDark` `#9CA3AF` @ **16%** over `cardDark` `#1A2320`)* | Medium subtle neutral fill: segmented control outer track, inactive filter pills, compact count badges. |
| 8 | **Fill level 3** | `fillTertiary` | `surface.fillTertiaryLight`<br>`surface.fillTertiaryDark` | `#F3F4F5`<br>*(or `0x146B7280`)* | `#27302E`<br>*(or `0x1A9CA3AF`)* | **Derived** *(Light: `text.mutedLight` `#6B7280` @ **8%** over `cardLight` `#FFFFFF`; Dark: `text.mutedDark` `#9CA3AF` @ **10%** over `cardDark` `#1A2320`)* | Lightest neutral fill: Finance search-bar wells, grouped text-input wells, subtle pressed/hover washes. |
| 9 | **Primary label** | `labelPrimary` | `text.labelPrimaryLight`<br>`text.labelPrimaryDark` | `text.primaryLight`<br>`#111827` | `text.primaryDark`<br>`#F9FAFB` | **Direct** | Primary row titles, transaction descriptions, hero/row ETB amounts, sheet headings. |
| 10 | **Secondary label** | `labelSecondary` | `text.labelSecondaryLight`<br>`text.labelSecondaryDark` | `text.secondaryLight`<br>`#4B5563` | `text.secondaryDark`<br>`#CBD5E1` | **Direct** | Subtitles, account/category metadata, grouped section headers/footers, explanatory captions. |
| 11 | **Tertiary label** | `labelTertiary` | `text.labelTertiaryLight`<br>`text.labelTertiaryDark` | `text.mutedLight`<br>`#6B7280` | `text.mutedDark`<br>`#9CA3AF` | **Direct** | Quiet timestamps, secondary numeric labels inside white cards/dark surfaces, input hints (subject to Section 4 contrast rules). |
| 12 | **Quaternary label** | `labelQuaternary` | `text.labelQuaternaryLight`<br>`text.labelQuaternaryDark` | `text.disabledLight`<br>`#9CA3AF` | `text.disabledDark`<br>`#5C6B64` | **Direct** | Disabled controls, inactive chevrons/icons, non-informational decorative empty marks only (WCAG exempt when disabled). |
| 13 | **Tint (Daywell emerald)** | `tint` | `primary.tintLight`<br>`primary.tintDark` | `primary.emerald`<br>`#1B4D3E` | `primary.darkMode`<br>`#81C784` | **Direct** *(Matches `DaywellTheme.lightColorScheme.primary` & `darkColorScheme.primary`)* | Interactive Finance text CTAs, navigation bar action labels, active segment highlights, switch/checkmarks, links. |
| 14 | **Destructive** | `destructive` | `semantic.destructiveLight`<br>`semantic.destructiveDark` | `semantic.error`<br>`#DC2626` | `semantic.onErrorContainerDark`<br>`#FECACA` | **Direct** *(Matches `DaywellTheme.darkColorScheme.error` in `daywell_theme.dart:63`. Alternative dark option: `semantic.onExpenseContainerDark` `#FCA5A5` for deeper coral-red text while still passing `>= 4.5:1`.)* | Destructive row/action-sheet text & icons (`Void entry`, `Delete account`, `Discard changes`). *(Note: solid filled destructive buttons continue pairing `errorContainerDark` `#451215` + `onErrorContainerDark` `#FECACA` in dark mode, matching `DaywellButtonVariant.destructive`.)* |

---

## 4. WCAG 2.1 Text & Surface Contrast Audit

All ratios below are computed directly from sRGB relative luminance ($L = 0.2126R + 0.7152G + 0.0722B$) using WCAG formula $(L_{\max} + 0.05) / (L_{\min} + 0.05)$.  
- **WCAG AA Normal Text Target:** `>= 4.50:1`  
- **WCAG AA Large Text (`>= 18pt` or `>= 14pt` bold) / Non-Text UI Component Target:** `>= 3.00:1`

### 4.1 Light Theme Contrast Matrix

| Foreground Role | Hex | On `groupedBackground` (`#F2F0E8`) | On `canvasLight` (`#FAF9F5`) | On `groupedSecondaryBackground` / `groupedElevatedBackground` (`#FFFFFF`) | On `fillPrimary` (`#E4E6E8`) | On `fillSecondary` (`#EDEEF0`) | On `fillTertiary` (`#F3F4F5`) | Status (`4.5:1` Normal Text) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| **`labelPrimary`** (`primaryLight`) | `#111827` | **15.55:1** | **16.84:1** | **17.74:1** | **14.18:1** | **15.28:1** | **16.11:1** | **PASS** on all surfaces & fills |
| **`labelSecondary`** (`secondaryLight`) | `#4B5563` | **6.62:1** | **7.17:1** | **7.56:1** | **6.04:1** | **6.51:1** | **6.86:1** | **PASS** on all surfaces & fills |
| **`labelTertiary`** (`mutedLight`) | `#6B7280` | **4.24:1** *(FAIL)* | **4.59:1** | **4.83:1** | **3.86:1** *(FAIL)* | **4.16:1** *(FAIL)* | **4.39:1** *(FAIL)* | **PASS on white cards & `canvasLight`; BELOW 4.5:1 on `subtleLight` & Light fills** |
| **`labelQuaternary`** (`disabledLight`) | `#9CA3AF` | **2.23:1** *(FAIL)* | **2.41:1** *(FAIL)* | **2.54:1** *(FAIL)* | — | — | — | **BELOW 3.0:1 & 4.5:1** *(Disabled controls / decorative only)* |
| **`tint`** (`primaryEmerald`) | `#1B4D3E` | **8.45:1** | **9.15:1** | **9.64:1** | **7.71:1** | **8.31:1** | **8.76:1** | **PASS** on all surfaces & fills *(also `9.64:1` for `onLight` `#FFFFFF` on `tint`)* |
| **`destructive`** (`semanticError`) | `#DC2626` | **4.23:1** *(FAIL)* | **4.58:1** | **4.83:1** | **3.86:1** *(FAIL)* | **4.16:1** *(FAIL)* | **4.39:1** *(FAIL)* | **PASS on white cards & `canvasLight` (and `#FFFFFF` on `#DC2626` = `4.83:1`); BELOW 4.5:1 on `subtleLight` & Light fills** |

### 4.2 Dark Theme Contrast Matrix

| Foreground Role | Hex | On `groupedBackground` (`#121816`) | On `groupedSecondaryBackground` (`#1A2320`) | On `groupedElevatedBackground` (`#212C28`) | On `fillPrimary` *(on card `#394242` / on elev `#3F4948`)* | On `fillSecondary` *(on card `#2F3737` / on elev `#353F3E`)* | On `fillTertiary` *(on card `#27302E` / on elev `#2D3836`)* | Status (`4.5:1` Normal Text) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| **`labelPrimary`** (`primaryDark`) | `#F9FAFB` | **17.21:1** | **15.40:1** | **13.81:1** | **9.89:1 / 8.90:1** | **11.67:1 / 10.40:1** | **12.98:1 / 11.61:1** | **PASS** on all surfaces & fills |
| **`labelSecondary`** (`secondaryDark`) | `#CBD5E1` | **12.11:1** | **10.84:1** | **9.72:1** | **6.96:1 / 6.26:1** | **8.21:1 / 7.32:1** | **9.13:1 / 8.17:1** | **PASS** on all surfaces & fills |
| **`labelTertiary`** (`mutedDark`) | `#9CA3AF` | **7.08:1** | **6.34:1** | **5.68:1** | **4.07:1 / 3.66:1** *(FAIL)* | **4.80:1 / 4.28:1** *(elev FAIL)* | **5.34:1 / 4.78:1** | **PASS on all 3 grouped surfaces & `fillTertiary`; BELOW 4.5:1 on `fillPrimary` & `elevatedDark+fillSecondary`** |
| **`labelQuaternary`** (`disabledDark`) | `#5C6B64` | **3.20:1** *(>=3.0)* | **2.87:1** *(FAIL)* | **2.57:1** *(FAIL)* | — | — | — | **BELOW 4.5:1** *(Disabled controls / decorative only)* |
| **`tint`** (`primaryDarkMode`) | `#81C784` | **8.94:1** | **8.00:1** | **7.17:1** | **5.14:1 / 4.62:1** | **6.06:1 / 5.40:1** | **6.74:1 / 6.03:1** | **PASS** on all surfaces & fills *(also `8.10:1` for `onDark` `#0E241C` on `tint`)* |
| **`destructive`** (`onErrorContainerDark`) | `#FECACA` | **12.43:1** | **11.12:1** | **9.97:1** | **7.14:1 / 6.43:1** | **8.43:1 / 7.51:1** | **9.37:1 / 8.39:1** | **PASS** on all surfaces & fills *(also `10.75:1` on `errorContainerDark` `#451215`)* |
| *(Alt Dark `destructive`: `onExpenseContainerDark`)* | `#FCA5A5` | **9.47:1** | **8.48:1** | **7.60:1** | **5.45:1 / 4.90:1** | **6.42:1 / 5.73:1** | **7.15:1 / 6.39:1** | **PASS** on all surfaces & fills *(coral-red option preserving `>= 4.5:1`)* |
| *(Reference Rejected Dark Text: `semantic.error` / `semantic.expense`)* | `#DC2626` / `#EF4444` | `3.72:1` / `4.78:1` | `3.33:1` / `4.28:1` | `2.99:1` / `3.83:1` | — | — | — | **REJECTED for dark-mode text** *(Fails `< 4.5:1` on `cardDark` and `elevatedDark`)* |

### 4.3 Contrast Exceptions, Usage Rules & Assumptions
1. **Exception E1 — `labelQuaternary` (`#9CA3AF` light / `#5C6B64` dark):**
   - Below `4.5:1` on every surface (`2.23–2.54:1` light, `2.57–3.20:1` dark).
   - **Rule:** Restrict strictly to disabled control states (WCAG 2.1 §1.4.3 inactive-component exemption) and decorative dividers/icons paired with clear accessible labels. Never use `labelQuaternary` for placeholder hints inside text fields (`DaywellComponentThemes.inputDecorationTheme` already uses `textMuted`, which passes on `#FFFFFF` cards and all dark cards), empty-state copy, or numeric/date values.
2. **Exception E2 — Light `labelTertiary` (`#6B7280`) & Light `destructive` (`#DC2626`) on `groupedBackground` (`#F2F0E8`) and Light Fills:**
   - Because `subtleLight` (`#F2F0E8`) is warmer/darker than `canvasLight` (`#FAF9F5`), `#6B7280` (`4.24:1`) and `#DC2626` (`4.23:1`) sit slightly under `4.5:1` when placed directly on `#F2F0E8` or on `fillPrimary`–`fillTertiary` (`3.86–4.39:1`).
   - **Pairing Assumption & Rule:**
     - Grouped section headers/footers rendered directly on Light `groupedBackground` (`#F2F0E8`) MUST use **`labelSecondary`** (`#4B5563`, `6.62:1`) rather than `labelTertiary` (`#6B7280`).
     - Any destructive label directly on `groupedBackground` (`#F2F0E8`) or fill badges MUST either sit inside a white `groupedSecondaryBackground` row (`#FFFFFF`, `4.83:1`), use an `errorContainerLight` badge (`#FEE2E2` + `onErrorContainerLight` `#7F1D1D` at `8.20:1`), or use large/bold >= `14pt` bold (`18.67px`, passes `>= 3.0:1`).
     - Text placed inside `fillPrimary`/`fillSecondary`/`fillTertiary` wells (such as search inputs or segmented tracks) MUST use **`labelPrimary`**, **`labelSecondary`**, or **`tint`** (all `6.04–16.11:1`), not `labelTertiary`.
3. **Exception E3 — Dark `labelTertiary` (`#9CA3AF`) inside `fillPrimary` / `elevatedDark+fillSecondary`:**
   - Drops to `4.07:1` (card) / `3.66:1` (elevated) on `fillPrimary` and `4.28:1` on `elevatedDark + fillSecondary`.
   - **Rule:** Same pairing discipline—inside dark fill wells or dark sheet search fields, use `labelPrimary` (`#F9FAFB`) or `labelSecondary` (`#CBD5E1`) for normal text.
4. **Surface Step & Hairline Contrast Note (Non-Text):**
   - `groupedSecondaryBackground` over `groupedBackground`: `1.141:1` (Light `#FFFFFF` on `#F2F0E8`) and `1.117:1` (Dark `#1A2320` on `#121816`), matching classic iOS `#FFFFFF` on `#F2F2F7` (`1.116:1`) surface hierarchy.
   - Hairline `separator` (`1.28:1` light / `1.53–1.55:1` dark) and `opaqueSeparator` (`1.24:1` light / `1.21–1.50:1` dark) are non-interactive structural dividers exempt from the `3.0:1` interactive-control outline rule (interactive borders/outlines in `ColorScheme.outline` remain unchanged at `#6B7280` / `#9CA3AF`, already verified `>= 3.0:1` in `daywell_theme_test.dart:448`).

---

## 5. Compatibility & Pilot Isolation Assessment

### 5.1 `DaywellSemanticColors` Constructor & API Compatibility
A repository-wide search across `flutter_app/` confirms that only 4 files instantiate `DaywellSemanticColors`:
- `daywell_theme_extensions.dart` (`const DaywellSemanticColors(...)`, `.light()`, `.dark()`, `copyWith()`, `lerp()`, `BuildContext.daywellColors`)
- `daywell_theme.dart` (`const DaywellSemanticColors.light()`, `const DaywellSemanticColors.dark()`)
- `finance_accounts_tab.dart` (6 direct `.light()` / `.dark()` constructor calls inside modal sheets)
- `daywell_theme_test.dart` (`const DaywellSemanticColors.light()`, `const DaywellSemanticColors.dark()`)

Even though zero external callers currently invoke the unnamed `const DaywellSemanticColors(...)` constructor, Stage 1.1 MUST preserve full backward compatibility (`ADR-007`):
1. **Keep all 38 existing `final Color` fields unmodified.**
2. **Add the 14 new `final Color` fields** (`groupedBackground`, `groupedSecondaryBackground`, `groupedElevatedBackground`, `separator`, `opaqueSeparator`, `fillPrimary`, `fillSecondary`, `fillTertiary`, `labelPrimary`, `labelSecondary`, `labelTertiary`, `labelQuaternary`, `tint`, `destructive`).
3. **Make the 14 new parameters optional (`Color? ...`) in `const DaywellSemanticColors(...)`** with initializer-list fallbacks so any hypothetical 38-arg positional/named caller compiles unchanged:
   - Brightness-coupled pairs derive directly from the caller's own supplied fields: `groupedBackground = groupedBackground ?? surfaceSubtle`, `groupedSecondaryBackground = groupedSecondaryBackground ?? card`, `groupedElevatedBackground = groupedElevatedBackground ?? elevated`, `separator = separator ?? divider`, `opaqueSeparator = opaqueSeparator ?? border`, `labelPrimary = labelPrimary ?? textPrimary`, `labelSecondary = labelSecondary ?? textSecondary`, `labelTertiary = labelTertiary ?? textMuted`, `labelQuaternary = labelQuaternary ?? textDisabled`, `destructive = destructive ?? error`.
   - Palette/fill roles without a direct 38-field equivalent fall back to `SharedDesignTokens.*Light` defaults (`tint = tint ?? SharedDesignTokens.tintLight`, `fillPrimary = fillPrimary ?? SharedDesignTokens.fillPrimaryLight`, `fillSecondary = fillSecondary ?? SharedDesignTokens.fillSecondaryLight`, `fillTertiary = fillTertiary ?? SharedDesignTokens.fillTertiaryLight`).
4. **Explicitly assign all 14 light and dark `SharedDesignTokens` values in `DaywellSemanticColors.light()` and `DaywellSemanticColors.dark()`**.
5. **Add all 14 optional `Color?` arguments to `copyWith(...)`** and interpolate all 14 fields via `Color.lerp(..., t)!` in `lerp(...)` (preserving `AnimatedTheme` transition smoothness tested in `daywell_theme_test.dart:310`).

### 5.2 Generated Token & Governance Synchronization Requirements
When Stage 1.1 is authorized and implemented:
1. Update `shared_foundation/design_tokens.json` additively with the new keys (preserving every existing key and hex unchanged).
2. Update `scripts/sync_foundation.mjs`:
   - Add the new keys to `COLOR_SCHEMA` (`surface`, `text`, `primary`, `semantic`, or new validated schema keys).
   - Emit matching `static const Color ...` fields in `buildDartFoundation()`.
   - Keep `HEX_COLOR_REGEX` intact if using `#RRGGBB`, or add dedicated `ALPHA_HEX_COLOR_REGEX` only if translucent `#AARRGGBB` is chosen.
3. Run `npm run sync-foundation` to regenerate `flutter_app/lib/core/shared_foundation.dart`.
4. Extend `scripts/check_ui_consistency.mjs` (`verifyDesignTokenParity`) so parity between `design_tokens.json` and `shared_foundation.dart` covers the new token constants as well.
5. Update `scripts/foundation_compatibility_baseline.json` only additively (never removing any protected token). Note that `ADR-007` baseline checks pass automatically when additions are non-breaking; adding the new keys into `protectedDesignTokens` locks them against future accidental removal.
6. Check `SharedDesignTokens.tokenVersion`: bumping `1.1.0` → `1.2.0` requires updating `flutter_app/test/shared_design_tokens_test.dart:11` in the same Stage 1.1 change (CI would otherwise fail on `tokenVersion` mismatch).

### 5.3 Non-Finance Isolation Guarantees & Risks
- **Zero visual bleed to non-Finance screens:** Because `DaywellTheme.light`, `DaywellTheme.dark`, `ColorScheme`, `DaywellTypography`, and `DaywellComponentThemes` do **not** read the 14 new `DaywellSemanticColors` fields during Stage 1.1, every non-Finance screen (`Today`, `Tasks`, `Calendar`, `Notes`, `Projects`, `More`, `Notifications`, `Backup`, `QuickCaptureDialog`) and all 16 existing `Daywell*` widgets render identically pixel-for-pixel.
- **Stage 1.4 forward dependency (documented for Finance Pilot):** `finance_accounts_tab.dart` (`592–593`, `1027–1028`, `1278–1279`) directly calls `DaywellSemanticColors.dark()` / `.light()`. While Stage 1.1 automatically populates the 14 fields on those constructors, Stage 1.4 (`FinanceThemeScope`) must replace those 6 calls with `ctx.daywellColors` so any Finance-scoped theme overrides propagate into those sheets.
- **Risk of accidental non-Finance adoption:** Guarded during Stages 1–4 by pilot review rules (`finance-pilot-track.md` §4): only Finance (`screens/finance*`, `widgets/finance*`) and additive Stage 3 iOS-inspired widgets may reference the 14 new properties until post-phone-review expansion is explicitly approved.

---

## 6. Stage 1.1 Implementation File List & Test Plan

### 6.1 Planned Files for Stage 1.1 Execution *(Not Modified Today)*

| File | Planned Change in Stage 1.1 |
| :--- | :--- |
| `shared_foundation/design_tokens.json` | Add Light & Dark token entries for the 14 semantic roles (`grouped*`, `separator*`, `opaqueSeparator*`, `fillPrimary/Secondary/Tertiary*`, `labelPrimary/Secondary/Tertiary/Quaternary*`, `tint*`, `destructive*`); bump `version` to `1.2.0` (if approved). |
| `scripts/sync_foundation.mjs` | Extend `COLOR_SCHEMA` and `buildDartFoundation()` to validate and emit `SharedDesignTokens.*` constants for the new keys. |
| `flutter_app/lib/core/shared_foundation.dart` | **Regenerated automatically** via `npm run sync-foundation` (never hand-edited). |
| `flutter_app/lib/core/theme/daywell_theme_extensions.dart` | Add 14 `final Color` fields, optional backward-compatible constructor params, `.light()` / `.dark()` bindings, `copyWith(...)`, and `lerp(...)`. |
| `scripts/check_ui_consistency.mjs` & `scripts/foundation_compatibility_baseline.json` | Extend `verifyDesignTokenParity` (and optionally `protectedDesignTokens`) for the new keys. |
| `scripts/tests/ui_consistency_governance.test.mjs` & `scripts/tests/foundation_governance.test.mjs` | Add governance parity/non-regression assertions for the new tokens. |
| `flutter_app/test/shared_design_tokens_test.dart` | Update `tokenVersion` assertion (if bumped) and assert all new `SharedDesignTokens.*` ARGB values. |
| `flutter_app/test/daywell_theme_test.dart` | Assert all 14 `DaywellSemanticColors.light()` / `.dark()` fields, `copyWith`/`lerp` coverage, and contrast matrix checks (excluding documented `labelQuaternary` disabled exception & respecting E2/E3 surface rules). |
| `docs/architecture/ui-design-system.md` & `docs/architecture/shared-foundation.md` | Same-stage documentation updates (`AGENTS.md` §6) recording the new tokens and contrast rules. |

### 6.2 Planned Verification Commands (When Stage 1.1 Executes)
- **Local Node governance suite:** `npm run sync-foundation && npm run lint` (`check-foundation`, `check-architecture`, `check-migrations`, `check-ui`, `npm test`).
- **CI / Flutter SDK environment:** `flutter analyze`, `flutter test test/shared_design_tokens_test.dart test/daywell_theme_test.dart test/daywell_shared_primitives_test.dart test/daywell_shared_patterns_test.dart` (plus full Finance & shell test suite).

---

## 7. Unresolved Questions & Deviation Assessment

### 7.1 Unresolved Questions for Stage 1.1 Execution
1. **Opaque `#RRGGBB` vs. Translucent `#AARRGGBB` for `separator` & `fillLevel1–3`:**
   - Confirm whether Stage 1.1 should store pre-composited opaque `#RRGGBB` values in `design_tokens.json` (recommended: keeps `HEX_COLOR_REGEX` intact and contrast deterministic) or extend `sync_foundation.mjs` to support `#AARRGGBB` for `separator`/`fill*` (allows translucent adaptation on both `cardDark` `#1A2320` and `elevatedDark` `#212C28`).
2. **Light `groupedBackground` Surface (`subtleLight` `#F2F0E8` vs. `canvasLight` `#FAF9F5`):**
   - `subtleLight` (`#F2F0E8`) gives classic iOS inset-card contrast (`1.14:1` vs `#FFFFFF`) while keeping `canvasLight` (`#FAF9F5`) distinct for non-Finance `Scaffold`s, at the trade-off that Light `labelTertiary` (`#6B7280`) and `destructive` (`#DC2626`) sit at `4.24:1` / `4.23:1` directly on `#F2F0E8`. Confirm whether `#F2F0E8` with the Section 4.3 pairing rule (`labelSecondary` on `#F2F0E8`) is preferred over keeping `#FAF9F5` (`4.59:1` / `4.58:1`, `1.05:1` card separation).
3. **Dark `destructive` Shade (`onErrorContainerDark` `#FECACA` vs. `onExpenseContainerDark` `#FCA5A5`):**
   - Both exist in Daywell's palette and pass `>= 4.5:1` across all dark surfaces; `#FECACA` (`11.12:1` on `cardDark`) matches `DaywellTheme.darkColorScheme.error`, while `#FCA5A5` (`8.48:1` on `cardDark`) is a richer red closer to light-mode red semantics. Confirm preference prior to editing `design_tokens.json`.
4. **Bumping `design_tokens.json` `version` (`1.1.0` → `1.2.0`):**
   - Confirm incrementing `tokenVersion` to `'1.2.0'` alongside updating `shared_design_tokens_test.dart:11`.

### 7.2 Deviation Assessment
- **No architectural or governance deviation is proposed or required.** `ADR-021` remains `proposed`, all existing tokens and `DaywellTheme` defaults remain preserved, zero non-Finance UI changes are introduced, and Stage 1.1 implementation will not begin until explicitly authorized.
