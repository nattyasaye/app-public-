# Stage 1.2 Completion Report — Semantic Type Scale & System-Font Typography (Finance-Only UI Pilot)

> **Date:** 17 December 2026  
> **Stage:** `1.2` — Semantic Type Scale & System-Font Typography (`ADR-021`, `Status: accepted` 2026-12-17)  
> **Scope:** Finance-Only UI Migration Pilot typography tokens (`design_tokens.json` -> `SharedDesignTokens`), `DaywellTypography` API additions, and `DaywellThemeShowcase` specimen (`Stage 1.3+` NOT started; zero production screen redesigns; zero non-Finance visual changes)  
> **Owner Override Applied:** **Use Android system fonts only; do NOT bundle `Inter` or any other font file** (reconsider `Inter` only after real-phone specimen evaluation and explicit owner request).  
> **Git / CI Status:** `.git` is **not** initialized in `/app/applet` (`git status` -> `fatal: not a git repository`), and neither Flutter/Dart SDK nor CI API access is available in this container. Stage 1.1 commit history, branch creation (`ui/ios-1-2`), and Stage 1.1 Flutter CI results are **unavailable / unverified locally**. **Neither Stage 1.1 nor Stage 1.2 may be merged until CI verifies both stages.**

---

## 1. Pre-Modification Git & CI Gate Findings

1. `git status && git branch -a && git log -n 5` in `/app/applet` returned `fatal: not a git repository (or any of the parent directories): .git`.
2. `which flutter dart adb` returned empty (no local Flutter SDK, Dart analyzer/formatter/test runner, Android SDK, or `adb`).
3. Stage 1.1 source modifications are present on disk and documented in [`stage-1-1-semantic-colors-report.md`](./stage-1-1-semantic-colors-report.md), and Node governance checks pass locally, **but Stage 1.1 Flutter compilation (`flutter analyze`) and Flutter tests (`flutter test`) remain unverified locally**.
4. Per Stage 1.2 instructions, this report does **not** fabricate any branch name, commit SHA, or CI pass. Stage 1.2 proceeded transparently on source/Node-governance basis only, with a hard merge block pending full CI verification of Stage 1.1 and Stage 1.2.

---

## 2. Pre-Edit Typography Inspection Findings

1. **Token Structure (`shared_foundation/design_tokens.json` v1.1.0):**
   - `typography` declares `fontFamilySerif` (`"Newsreader, Georgia, serif"`), `fontFamilySans` (`"Inter, -apple-system, BlinkMacSystemFont, sans-serif"`), `fontFamilyMono` (`"JetBrains Mono, monospace"`), and 10 `scale` entries (`display`, `heading`, `title`, `body`, `bodyCompact`, `label`, `caption`, `numericHero`, `numericBody`, `mono`).
   - Each `scale` object carries `fontSize`, `lineHeight`, `fontWeight`, `letterSpacing`, `fontFamily` (`serif|sans|mono`), and `tabularFigures` (`boolean`).
2. **Generated Dart & Fallback Mechanics (`flutter_app/lib/core/shared_foundation.dart` & `flutter_app/lib/core/theme/daywell_typography.dart`):**
   - `scripts/sync_foundation.mjs` validates `TYPOGRAPHY_SCALE_KEYS` and emits `SharedDesignTokens.type<CapitalizedKey>` (`SharedTextStyleToken`).
   - `SharedTextStyleToken.toTextStyle()` converts `tabularFigures == true` into `fontFeatures: const [FontFeature.tabularFigures()]`.
   - `DaywellTypography.fontFamilyForRole()` intentionally resolves `'sans'` to `null` (letting Flutter select Android's system sans-serif font) paired with `sansFallback`: `['Roboto', 'Noto Sans', 'Noto Sans Ethiopic', 'Abyssinica SIL', 'sans-serif']`.
   - `'serif'` resolves to `'serif'` (`serifFallback`: `['Noto Serif', 'Georgia', 'Noto Serif Ethiopic', 'Noto Sans Ethiopic', 'serif']`), and `'mono'` resolves to `'monospace'` (`monoFallback`).
3. **Preserved Editorial Serif Usage & `buildTextTheme`:**
   - Notes (`DaywellAppFlowyTheme` in `flutter_app/lib/ui/widgets/notes/daywell_appflowy_theme.dart` and `notes_editor_surface.dart`) consumes `SharedDesignTokens.typeDisplay` (`28/36`, `w700`, `serif`) and `SharedDesignTokens.typeHeading` (`22/28`, `w700`, `serif`).
   - `DaywellTypography.buildTextTheme()` binds Material `TextTheme` slots (`display*`, `headline*`, `titleLarge` -> `serif`; `titleMedium`, `body*`, `label*` -> `sans`), tested explicitly by `flutter_app/test/daywell_theme_test.dart`.
4. **Theme Showcase (`flutter_app/lib/ui/widgets/daywell_theme_showcase.dart`):**
   - Internal dev/test widget (not registered in `DaywellShellRoutes`, `DaywellAdaptiveScaffold`, or production routes) exercised by `daywell_theme_test.dart`, `daywell_shared_primitives_test.dart` (at `320x640` and `2.0x` textScale), and `daywell_shared_patterns_test.dart`.
5. **Existing Date & Currency Utilities (`flutter_app/lib/core/date/`):**
   - `EthiopianDate`, `SharedDateFormatter.formatEthiopian`, and `CalendarMetadata.ethiopianAmharicMonths` / `ethiopianEnglishMonths` live inside `core/date/`, enabling `DaywellThemeShowcase` to exercise live Ethiopian date formatting without DB, repository, or `domain/` coupling.

---

## 3. Owner-Approved System-Font Strategy (Zero Bundled Fonts)

- **No `Inter`, No SF Pro, No Bundled `.ttf`/`.otf` Files:** Per explicit owner approval overriding the original Inter bundling step, all 11 new semantic roles and `amountTabular` emit `fontFamilyRole: 'sans'`, resolving at runtime to `fontFamily: null` + `DaywellTypography.sansFallback` (`Roboto`, `Noto Sans`, `Noto Sans Ethiopic`, `Abyssinica SIL`, `sans-serif`).
- `flutter_app/pubspec.yaml` remains untouched (`uses-material-design: true` only; zero font entries, zero added packages).
- `THIRD_PARTY_NOTICES.md` remains untouched.

---

## 4. Task A — Added Semantic Type Roles & Tabular-Figures Monetary Style

To preserve strict `ADR-007` backward compatibility with existing `typography.scale.body` (`14/20 w400`) and `typography.scale.caption` (`11/14 w500`), **no existing token key or value was renamed or overwritten**. The two colliding iOS-inspired names (`Body` 17 Regular and `Caption` 12 Regular) use unambiguous additive names (`semanticBody` and `caption1`), alongside `caption2` and `amountTabular`:

| # | Spec Role | Token Key | `SharedDesignTokens` Constant | `DaywellTypography` API | Size / Line Height (Ratio) | Weight | Letter Spacing | Family Role | `tabularFigures` |
| :-: | :--- | :--- | :--- | :--- | :---: | :---: | :---: | :---: | :---: |
| 1 | Large title | `largeTitle` | `typeLargeTitle` | `largeTitle({color})` | `34 / 42` (`1.24x`) | `w400` | `-0.2` | `sans` | `false` |
| 2 | Title 1 | `title1` | `typeTitle1` | `title1({color})` | `28 / 35` (`1.25x`) | `w400` | `-0.1` | `sans` | `false` |
| 3 | Title 2 | `title2` | `typeTitle2` | `title2({color})` | `22 / 28` (`1.27x`) | `w400` | `0.0` | `sans` | `false` |
| 4 | Title 3 | `title3` | `typeTitle3` | `title3({color})` | `20 / 26` (`1.30x`) | `w400` | `0.0` | `sans` | `false` |
| 5 | Headline | `headline` | `typeHeadline` | `headline({color})` | `17 / 24` (`1.41x`) | `w600` | `-0.1` | `sans` | `false` |
| 6 | Body | `semanticBody` | `typeSemanticBody` | `semanticBody({color})` | `17 / 24` (`1.41x`) | `w400` | `0.0` | `sans` | `false` |
| 7 | Callout | `callout` | `typeCallout` | `callout({color})` | `16 / 22` (`1.38x`) | `w400` | `0.0` | `sans` | `false` |
| 8 | Subhead | `subhead` | `typeSubhead` | `subhead({color})` | `15 / 21` (`1.40x`) | `w400` | `0.0` | `sans` | `false` |
| 9 | Footnote | `footnote` | `typeFootnote` | `footnote({color})` | `13 / 18` (`1.38x`) | `w400` | `0.0` | `sans` | `false` |
| 10 | Caption | `caption1` | `typeCaption1` | `caption1({color})` | `12 / 16` (`1.33x`) | `w400` | `0.1` | `sans` | `false` |
| 11 | Caption 2 | `caption2` | `typeCaption2` | `caption2({color})` | `11 / 15` (`1.36x`) | `w400` | `0.1` | `sans` | `false` |
| 12 | Tabular Money | `amountTabular` | `typeAmountTabular` | `amountTabular({color, fontWeight})` | `17 / 24` (`1.41x`) | `w400` *(opt)* | `0.0` | `sans` | **`true`** |

- Additionally, `DaywellTypography.withTabularFigures(TextStyle style)` applies `FontFeature.tabularFigures()` cleanly to any semantic role (e.g., `largeTitle`, `title1`, `headline`, `subhead`, `footnote`) without dropping existing font fallbacks or features.
- **Ethiopic Line-Height Rationale:** Line heights span `1.24x–1.41x` with restrained letter spacing (`-0.2..+0.1`) so Amharic / Ge'ez diacritics and tall ascenders render without clipping or crowding.

---

## 5. Task B — Serif Typography & Non-Finance Preservation

Verified by source inspection and assertions added to `shared_design_tokens_test.dart` and `daywell_theme_test.dart`:
- `typography.fontFamilySerif`, `typography.scale.display`, and `typography.scale.heading` remain byte-for-byte unchanged (`serif`, `28/36 w700` and `22/28 w700`).
- All 10 pre-existing scale tokens (`display`, `heading`, `title`, `body`, `bodyCompact`, `label`, `caption`, `numericHero`, `numericBody`, `mono`) and their `DaywellTypography` helpers remain untouched.
- `DaywellTypography.buildTextTheme()` is completely untouched, so `DaywellTheme.light` / `DaywellTheme.dark`, `DaywellAppFlowyTheme`, `NotesView`, `DashboardView`, `TasksView`, `CalendarView`, `ProjectsWorkspaceScreen`, `MoreView`, `BackupView`, `NotificationsSettingsScreen`, and all production Finance views retain their exact existing appearance.

---

## 6. Task C — Tabular Figures & Android OEM Font Behavior

- **Flutter Implementation:** `SharedTextStyleToken.toTextStyle()` and `DaywellTypography.amountTabular()` / `withTabularFigures()` attach `FontFeature.tabularFigures()` (`OpenType 'tnum'`).
- **AOSP Roboto vs. OEM Font Risk:**
  - Standard AOSP **Roboto** includes `tnum` OpenType tables in its Latin digit set, so `FontFeature.tabularFigures()` aligns digits (`1` vs `8`), commas, decimals, and `ETB` vertically in right-aligned columns.
  - **OEM Custom System Fonts (Unverified Without Device Testing):** Some Android OEMs replace or theme the default system sans-serif font (e.g., Samsung One UI Sans / SamsungOne, Xiaomi MiSans / HyperOS fonts, Tecno/Infinix HiOS/XOS custom themes) or apply user-selected third-party fonts whose `tnum` OpenType table may be missing or ignored by Skia/HarfBuzz shaping.
  - **Honest Verification Boundary:** Tabular alignment is **not** assumed across OEM skins; physical-device inspection on the owner's phone is mandatory using the aligned `1,111,111.11 ETB` / `8,888,888.88 ETB` specimen row.

---

## 7. Task D — `DaywellThemeShowcase` Extension

Extended `flutter_app/lib/ui/widgets/daywell_theme_showcase.dart` with `_Stage12TypographySpecimenCard` (`Stage 1.2 · Semantic Type Scale & Tabular ETB Specimen`), strictly isolated inside the dev/test showcase widget:
1. **All 11 Semantic Roles:** Rendered sequentially with visible role labels and size/line-height/weight tags (`Large title · 34 / 42 Regular` down to `Caption 2 · 11 / 15 Regular`).
2. **Representative Amharic & Multi-Line Copy:** Bilingual English + Amharic single-line headings and multi-line paragraphs across `Body`, `Callout`, `Subhead`, and `Footnote` so vertical rhythm, line height, and hierarchy can be judged visually.
3. **Live Ethiopian Calendar Month Specimen:** Calls `SharedDateFormatter.formatEthiopian` across `EthiopianDate(year: 2019, month: 1/4/7/10/13, ...)` in both Amharic and English transliteration, plus displays all 13 `CalendarMetadata.ethiopianAmharicMonths` / `ethiopianEnglishMonths` names with zero database calls or side effects.
4. **Vertically Aligned Tabular ETB Column:** 11 right-aligned monetary rows (`0.00 ETB`, `8.50 ETB`, `-45.00 ETB`, `-310.25 ETB`, `1,250.00 ETB`, `+12,480.75 ETB`, `125,000.00 ETB`, `1,250,480.90 ETB`, `1,111,111.11 ETB`, `8,888,888.88 ETB`, `+45,670.50 ብር`) styled with `DaywellTypography.amountTabular()`.
5. **Light & Dark Themes + Narrow `2.0x` Text-Scale Safety:** Uses Stage 1.1 `DaywellSemanticColors` (`groupedSecondaryBackground`, `groupedBackground`, `separator`, `opaqueSeparator`, `labelPrimary`, `labelSecondary`, `labelTertiary`, `tint`, `onIncomeContainer`, `onExpenseContainer`) with `0 Color(0x...)` and `0 Colors.*`, switching tabular rows cleanly to stacked `Column` above `1.5x` text scale so `320dp` + `2.0x` widget tests cannot overflow.

---

## 8. Task E — Zero Font Assets, Zero Packages & APK Impact

- **Bundled Font Assets Added:** `0` (`flutter_app/pubspec.yaml` unmodified).
- **Packages Added:** `0`.
- **`THIRD_PARTY_NOTICES.md` Changes:** None.
- **APK Size Impact:** Expected `0 B` font/dependency bloat (small constant/widget bytecode increase only); **actual APK size comparison: not measured** because Android/Gradle/Flutter toolchains are absent in this container.

---

## 9. Modified & Created Files Inventory

| File | Role in Stage 1.2 |
| :--- | :--- |
| `shared_foundation/design_tokens.json` | Added 11 semantic `sans` roles (`largeTitle`..`caption2`) + `amountTabular` (`tabularFigures: true`); preserved `version: "1.1.0"` and all existing tokens untouched. |
| `scripts/sync_foundation.mjs` | Extended `TYPOGRAPHY_SCALE_KEYS` for codegen & strict validation of all 12 new tokens. |
| `scripts/foundation_compatibility_baseline.json` | Added all 12 new typography scale keys under `protectedDesignTokens.typography.scale` (`ADR-007`). |
| `scripts/check_ui_consistency.mjs` | Extended `verifyDesignTokenParity()` to verify 1:1 literal Dart `SharedTextStyleToken` parity against `design_tokens.json` `typography.scale`. |
| `flutter_app/lib/core/shared_foundation.dart` | **Regenerated via `npm run sync-foundation`** (never hand-edited). |
| `flutter_app/lib/core/theme/daywell_typography.dart` | Added `largeTitle`, `title1`, `title2`, `title3`, `headline`, `semanticBody`, `callout`, `subhead`, `footnote`, `caption1`, `caption2`, `amountTabular`, and `withTabularFigures` while preserving existing helpers and `buildTextTheme`. |
| `flutter_app/lib/ui/widgets/daywell_theme_showcase.dart` | Added `_Stage12TypographySpecimenCard` and `_TabularAmountRow` displaying all 11 roles, multi-line bilingual copy, live Ethiopian month formatting, and aligned tabular ETB amounts in light & dark themes. |
| `scripts/tests/ui_consistency_governance.test.mjs` | Added Stage 1.2 typography token-drift failure assertion (`typeLargeTitle`) and parity assertions for all 12 tokens. |
| `scripts/tests/foundation_governance.test.mjs` | Added `ADR-007` undocumented removal rejection assertion for `typography.scale.largeTitle`. |
| `flutter_app/test/shared_design_tokens_test.dart` | Added assertions for all 12 new `SharedDesignTokens.type*` constants plus preserved serif/legacy tokens. |
| `flutter_app/test/daywell_theme_test.dart` | Added Stage 1.2 `DaywellTypography` unit tests, serif/`buildTextTheme` preservation checks, and `DaywellThemeShowcase` widget tests across Light & Dark themes. |
| `docs/architecture/shared-foundation.md` | Same-stage documentation update reflecting Stage 1.2 tokens in `design_tokens.json`. |
| `docs/architecture/ui-design-system.md` | Same-stage documentation update listing the 12 Stage 1.2 scale entries and system-font `DaywellTypography` status. |
| `docs/ui-migration/finance-pilot-track.md` | Recorded Stage `1.2` as `Code Implemented (Node governance verified; Flutter CI & device check pending)` while keeping Stages `1.3+` `Planned` / `Deferred`. |
| `docs/ui-migration/stage-1-2-typography-report.md` | This completion report. |

---

## 10. Verification Executed vs. Unverified Pending Checks

| Check | Status | Details |
| :--- | :---: | :--- |
| `npm run sync-foundation` | **Passed** | Regenerated `shared_foundation_core.dart` and `shared_foundation.dart` cleanly (`baselineDiff=skipped-no-git`). |
| `npm run lint` (`check-foundation`, `check-architecture`, `check-migrations`, `check-ui`, `npm test`) | **Passed** | `196` Dart files architecture-checked; `schemaVersion=18` migrations checked; `89` Flutter UI files checked (`0 Color(0x...)`, `2` bounded legacy allowlist entries, typography parity checked); `19/19` Node governance tests passed across `3` suites. |
| `git status / branch / Stage 1.1 CI` | **Unavailable locally** | `.git` absent in `/app/applet`; commit history and CI workflow status cannot be read locally. |
| `dart format --output=none --set-exit-if-changed lib test` | **Unverified locally (CI pending)** | Must run in `.github/workflows/android.yml` or local Flutter SDK. |
| `flutter analyze` | **Unverified locally (CI pending)** | Must run in `.github/workflows/android.yml` or local Flutter SDK. |
| `flutter test test/shared_design_tokens_test.dart test/daywell_theme_test.dart test/daywell_shared_primitives_test.dart test/daywell_shared_patterns_test.dart` | **Unverified locally (CI pending)** | Must run in `.github/workflows/android.yml` or local Flutter SDK before merging Stage 1.1 or Stage 1.2. |
| APK Size Comparison & Real Android Device Test | **Not measured / Pending device** | No local Gradle/Android build or physical device connected. |

---

## 11. Real-Device Verification Instructions (Owner Phone Review)

Once CI verifies Stage 1.1 + Stage 1.2 and a debug/harness build mounts `DaywellThemeShowcase` (for example via a temporary local harness or widget preview without adding it to production routes):

1. **Inspect Light & Dark Themes:** Toggle Android system Dark Theme on/off and verify the Stage 1.2 card backgrounds, hairline separators, and label hierarchy stay sharp and legible in both modes.
2. **Verify All 11 Roles & Line Height:** Scroll through `Large title (34)` -> `Caption 2 (11)` and confirm comfortable step sizing, clean spacing, and zero Amharic top/bottom clipping across multi-line `Body`, `Callout`, `Subhead`, and `Footnote` blocks.
3. **Verify Ethiopian Calendar & Ge'ez Glyphs:** Inspect all 13 Ethiopian month names and formatted dates (`መስከረም 1, 2019 ዓ.ም.`, `ጳጉሜ 6, 2019 ዓ.ም.`) for crisp Ethiopic system fallback rendering.
4. **Verify Tabular Figures on Your OEM Font:** Compare **`1,111,111.11 ETB`** directly above **`8,888,888.88 ETB`** (and check `+12,480.75 ETB` / `1,250,480.90 ETB`) inside the `Tabular ETB Amount Alignment` box:
   - **Pass:** Every comma, decimal point, digit column, and `ETB` suffix lines up vertically pixel-for-pixel.
   - **OEM Warning Sign:** If `1,111,111.11` looks noticeably narrower/shifted left compared to `8,888,888.88`, your phone's OEM sans-serif font overrides/ignores `tnum` — record the phone model/OS and report it before approving Stage 4 Finance screens or revisiting an open-licensed font choice.
5. **Confirm Zero Collateral Changes:** Open **Notes** (confirm serif headings remain unchanged), **Dashboard**, **Tasks**, **Calendar**, and **Finance** to verify zero unexpected visual changes occurred.

---

## 12. Next Authorized Step

Stage `1.2` stops cleanly here per `ADR-021` stage discipline. Stage `1.3` (iconography conventions), Stage `1.4` (Finance-scoped theme wiring), and all later stages remain **`Planned` / `Deferred`** and have **not** started. **Merge Gate:** Commit/review Stage 1.1 and Stage 1.2 in Git and require passing Flutter CI before merging.
