# Stage 1.3 Completion Report — Spacing, Insets, Radii, Separators, Touch Targets & Elevation Metrics (Finance-Only UI Pilot)

> **Date:** 17 December 2026  
> **Stage:** `1.3` — Spacing, Insets, Radii, Separators, Touch Targets & Elevation Tokens (`ADR-021`, `Status: accepted` 2026-12-17)  
> **Scope:** Shared-foundation tokens (`design_tokens.json` -> `SharedDesignTokens`), DPR-aware physical hairline helper (`DaywellHairline`), `DaywellLayoutMetrics` `ThemeExtension` registered on Light & Dark `DaywellTheme`, and unit/widget/governance tests. Zero production screen redesigns; zero global Material component visual changes; zero new dependencies.  
> **Flutter CI Status:** Flutter/Dart SDK, Android SDK, and `.git` history are unavailable in this local container; Node.js governance & token parity tests ran locally, while `dart format`, `flutter analyze`, and `flutter test` remain **CI-pending**.

---

## 1. Mandatory Preflight Findings (Pre-Edit Inventory)

1. **Existing Metrics Already in `design_tokens.json` & `SharedDesignTokens`:**
   - `spacing`: `xs: 4.0`, `sm: 8.0`, `compact: 12.0`, `md: 16.0`, `lg: 24.0`, `xl: 32.0` (`SharedDesignTokens.spacingXs`..`spacingXl`).
   - `radii`: `sm: 8.0`, `md: 12.0`, `lg: 16.0`, `xl: 20.0`, `sheet: 24.0`, `full: 9999.0` (`SharedDesignTokens.radiusSm`..`radiusFull`).
   - `elevation`: `none: 0.0`, `low: 1.0`, `medium: 3.0`, `high: 6.0` (`SharedDesignTokens.elevationNone`..`elevationHigh`).
   - `breakpoints`: `medium: 600.0`, `expanded: 840.0`, `maxContentWidth: 720.0`, `maxWideWidth: 1120.0`.
   - Un-tokenized widget/theme literals in existing code: `48.0` touch targets (`DaywellButton`, `DaywellIconButton`, `DaywellComponentThemes`, `FinanceCollapsibleCard`, `FinanceOverflowMenuButton`) and `1.0` logical border/divider thickness (`DaywellCard`, `DaywellComponentThemes.dividerTheme`).
2. **Naming & Unit Conventions:**
   - JSON uses camelCase sections/keys (`spacing.*`, `radii.*`, `elevation.*`) representing Flutter logical pixels (`dp`/`px`), exported into flat `SharedDesignTokens` `static const double` fields (`spacingMd`, `radiusMd`, `elevationNone`).
   - `design_tokens.json` preserves `"version": "1.1.0"` per `shared_design_tokens_test.dart` (`SharedDesignTokens.tokenVersion == '1.1.0'`) and `ADR-007`.
3. **Genuinely Missing Metrics:**
   - Spacing steps `2`, `20`, and `40` (`xxs`, `comfortable`, `xxl`).
   - Named semantic layout metrics (`screenMarginHorizontal`, `groupedListInsetHorizontal`, `smallRadius`, `groupedSectionRadius`, `cardRadius`, `sheetTopRadius`, `pillRadius`, `minTouchTarget`, `standardRowMinHeight`, `twoLineRowMinHeight`).
   - Physical-pixel hairline thickness helper (`1.0 / devicePixelRatio`).
   - One minimal shadow specification (`BoxShadow` token) for floating elements.
4. **`BuildContext` Token Exposure:**
   - `DaywellTheme._buildTheme` (`daywell_theme.dart`) registers `ThemeExtension` instances in `ThemeData.extensions`; `DaywellSemanticColorsContext` (`daywell_theme_extensions.dart`) exposes `context.daywellColors` with a `Theme.of(this).brightness` fallback.
5. **Extension Architecture Decision:**
   - **Created a dedicated `ThemeExtension<DaywellLayoutMetrics>` (`daywell_layout_metrics.dart`, `context.daywellMetrics` + `context.daywellHairline`, re-exported from `daywell_theme.dart`)** instead of adding layout/shadow fields into `DaywellSemanticColors`:
     - Preserves `DaywellSemanticColors` (`52` color fields + legacy `38`-argument constructor tested in `daywell_theme_test.dart`) with zero API disruption.
     - Separates color `lerp` from numeric/`BoxShadow.lerpList` interpolation and cleanly supports Stage `1.4` Finance-scoped theme overrides.
   - *(Note on track documentation: `docs/ui-migration/finance-pilot-track.md` previously mapped Stage `1.3` to iconography and `1.5–1.6` to shared spacing/surface infrastructure; there is no code conflict, and track documentation was updated honestly keeping iconography `Planned`.)*

---

## 2. Spacing Scale, Semantic Metrics & Range Decisions

### Spacing Scale (`spacing`)
Preserved all 6 existing tokens and added 3 missing steps (`xxs`, `comfortable`, `xxl`) matching Daywell's existing `compact` (`12`) naming symmetry:

| Key | Value | `SharedDesignTokens` | Status |
| :--- | :---: | :--- | :--- |
| `xxs` | `2` | `spacingXxs` | **Added (Stage 1.3)** |
| `xs` | `4` | `spacingXs` | Reused |
| `sm` | `8` | `spacingSm` | Reused |
| `compact` | `12` | `spacingCompact` | Reused |
| `md` | `16` | `spacingMd` | Reused |
| `comfortable` | `20` | `spacingComfortable` | **Added (Stage 1.3)** |
| `lg` | `24` | `spacingLg` | Reused |
| `xl` | `32` | `spacingXl` | Reused |
| `xxl` | `40` | `spacingXxl` | **Added (Stage 1.3)** |

### Semantic Layout Metrics (`layout`)

| Metric | Value | `SharedDesignTokens` | `DaywellLayoutMetrics` Field | Rationale / Reuse |
| :--- | :---: | :--- | :--- | :--- |
| Screen horizontal margin | `16` | `layoutScreenMarginHorizontal` | `screenMarginHorizontal` | Matches `spacing.md` (`16`) |
| Grouped-list horizontal inset | `16` | `layoutGroupedListInsetHorizontal` | `groupedListHorizontalInset` | Matches `spacing.md` (`16`) |
| Small radius | `8` | `layoutSmallRadius` | `smallRadius` | Matches `radii.sm` (`8`) |
| Grouped section radius | **`12`** | `layoutGroupedSectionRadius` | `groupedSectionRadius` | Chosen within `10–12` to unify with `radii.md` (`12`) and `DaywellCard` default (`12`), avoiding an isolated `10` radius step |
| Card radius | `12` | `layoutCardRadius` | `cardRadius` | Matches `radii.md` (`12`) |
| Sheet top radius | **`20`** | `layoutSheetTopRadius` | `sheetTopRadius` | Chosen within `16–20` to reuse `radii.xl` (`20`) cleanly while preserving `radii.sheet` (`24`) intact for global `BottomSheetThemeData` |
| Pill radius | `9999` | `layoutPillRadius` | `pillRadius` | Matches `radii.full` (`9999`) |
| Minimum touch target | `48` | `layoutMinTouchTarget` | `minTouchTarget` | Android accessibility standard (`48dp`) |
| Standard row visual min height | `44` | `layoutStandardRowMinHeight` | `standardRowMinHeight` | Classic iOS 15–18 single-line list row visual height (`44dp`; interactive hit areas expand to `minTouchTarget = 48dp`) |
| Two-line row min height | `56` | `layoutTwoLineRowMinHeight` | `twoLineRowMinHeight` | Two-line row visual height (`56dp`) |

---

## 3. Physical-Pixel Hairlines (`DaywellHairline`)

- **Implementation (`flutter_app/lib/core/theme/daywell_layout_metrics.dart`):**
  - `DaywellHairline.forDevicePixelRatio(double devicePixelRatio)` computes `1.0 / devicePixelRatio`, falling back safely to `1.0` when `devicePixelRatio` is non-finite or `<= 0`.
  - `DaywellHairline.of(BuildContext context)` reads `MediaQuery.maybeDevicePixelRatioOf(context) ?? View.maybeOf(context)?.devicePixelRatio ?? 1.0`.
  - Accessible directly via `context.daywellHairline` and `context.daywellMetrics.hairlineThickness(context)`.
- **Global Theme Preservation:** Existing `DaywellComponentThemes.dividerTheme` (`thickness: 1.0`, `space: 1.0`) was **not** modified so non-Finance modules keep identical rendering; later Finance stages adopt `context.daywellHairline` explicitly.

---

## 4. Elevation & Minimal Floating Shadow Token

- Existing `elevation` tokens (`none=0, low=1, medium=3, high=6`) and all `DaywellComponentThemes` elevations remain completely unchanged (`ADR-007` + pilot safeguard #2).
- Added a single minimal `shadows.floating` token (`offset: (0, 4)`, `blurRadius: 12`, `spreadRadius: 0`, `opacityLight: 0.08` over `#111827` -> `Color(0x14111827)`, `opacityDark: 0.24` over `#090D16` -> `Color(0x3D090D16)`).
- Exposed on `DaywellLayoutMetrics` as `floatingShadow` (1-element `List<BoxShadow>`) alongside `flatShadow` (`const <BoxShadow>[]`) so flat surfaces carry zero shadow by default.

---

## 5. Modified & Created Files Inventory

| File | Role |
| :--- | :--- |
| `shared_foundation/design_tokens.json` | Added `spacing` (`xxs`, `comfortable`, `xxl`), `layout` (10 metrics), and `shadows.floating` (`version` kept `1.1.0`) |
| `scripts/sync_foundation.mjs` | Validated and generated all Stage 1.3 `SharedDesignTokens` constants and `ADR-007` baseline guards |
| `scripts/foundation_compatibility_baseline.json` | Protected `spacing` (`xxs..xxl`), `layout`, and `shadows.floating` |
| `scripts/check_ui_consistency.mjs` | Verified Dart token parity for all new spacing, layout, and shadow constants |
| `flutter_app/lib/core/shared_foundation.dart` | **Regenerated via `npm run sync-foundation`** |
| `flutter_app/lib/core/theme/daywell_layout_metrics.dart` | Added `DaywellHairline` and `DaywellLayoutMetrics` + `BuildContext.daywellMetrics` / `daywellHairline` |
| `flutter_app/lib/core/theme/daywell_theme.dart` | Exported `daywell_layout_metrics.dart` and registered `DaywellLayoutMetrics.light()` / `.dark()` in `ThemeData.extensions` |
| `scripts/tests/foundation_governance.test.mjs` | Added `ADR-007` removal tests for `layout.screenMarginHorizontal` and `shadows.floating` |
| `scripts/tests/ui_consistency_governance.test.mjs` | Added Stage 1.3 token drift and parity tests |
| `flutter_app/test/shared_design_tokens_test.dart` | Verified all spacing, layout, shadow, radius, and elevation constants |
| `flutter_app/test/daywell_theme_test.dart` | Verified `DaywellLayoutMetrics` registration, `copyWith`/`lerp`, `DaywellHairline` across DPR `1.0..4.0` + edge cases, `BuildContext` lookup, and unchanged global component themes |
| `docs/architecture/shared-foundation.md` | Updated §2.1 token inventory |
| `docs/architecture/ui-design-system.md` | Updated §2.3 & §3 theme/layout metrics documentation |
| `docs/ui-migration/finance-pilot-track.md` | Recorded Stage 1.3 layout metrics completion while keeping iconography & Stages 1.4+ `Planned` |
| `docs/ui-migration/stage-1-3-layout-metrics-report.md` | This completion report |

---

## 6. Verification Scope (Executed vs. Pending CI)

- **Executed Locally (Node.js 22):**
  - `npm run sync-foundation` — regenerated `shared_foundation.dart` and `shared_foundation_core.dart`.
  - `npm run check-foundation` and `npm run lint` (`check-foundation`, `check-architecture`, `check-migrations`, `check-ui`, `npm test`) — verify token schemas, parity, `0 Color(0x...)` / `0` unallowlisted `Colors.*`, and Node governance suites.
  - Line-length inspection (`<= 80` cols for Dart `>=3.6.0`).
- **Pending CI / Local Flutter SDK Unavailable:**
  - `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, and `flutter test` could not run locally because Flutter/Dart SDKs are absent in this container and remain **CI-pending**.
