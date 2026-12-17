# Stage 1.5 Completion Report — Icon Approach and Semantic Mapping (Finance-Only UI Pilot)

> **Date:** 17 December 2026  
> **Stage:** `1.5` — Icon Approach and Semantic Mapping (`ADR-021`, `Status: accepted` 2026-12-17)  
> **Scope:** Infrastructure-only semantic icon registry (`DaywellIcons`) and `DaywellIconSize` audit (`compact = 18.0`), re-exported via `shared_ui_widgets.dart`, plus unit/widget coverage (`daywell_icons_test.dart`). Zero existing `Icons.*` call sites replaced, zero visual changes to Finance or non-Finance screens, zero dependencies added, and `/design_assets/` remains unbundled.  
> **Flutter CI Status:** Flutter/Dart SDK, Android SDK, and `.git` history are unavailable in this local container; Node.js governance & consistency checks ran locally, while `dart format`, `flutter analyze`, and `flutter test` remain **CI-pending**.

---

## 1. Existing Icon Usage Findings (Pre-Edit Inventory)

Static inspection across `flutter_app/lib/`, `flutter_app/pubspec.yaml`, `THIRD_PARTY_NOTICES.md`, and `/design_assets/` established the following baseline:

1. **Dependencies & Bundled Icon Assets:**
   - `flutter_app/pubspec.yaml` declares only `uses-material-design: true`.
   - `0` `cupertino_icons`, `0` `flutter_svg`, `0` custom icon fonts, and `0` `/design_assets/` imports or bundles exist in `flutter_app/`.
2. **Codebase `Icons.*` Usage & Style Mix:**
   - Across `flutter_app/lib/`, there are **`250` unique Material `Icons.*` constants**: `110` `_outlined` / `_outline`, `76` `_rounded`, `0` `_sharp`, and `64` baseline un-suffixed constants.
   - `0` `CupertinoIcons.*` and `0` SVG asset loads appear in Dart code.
   - Style mixing exists in legacy widgets (for example `Icons.close` vs. `Icons.close_rounded` and `Icons.info_outline` vs. `Icons.info_outline_rounded`), which Stage 1.5 preserves without touching existing call sites while giving future Finance stages a single semantic API.
3. **Scoped Inventory Covered by Stage 1.5:**
   - **Shell & `main.dart` (`19` unique `Icons.*`):** Primary/secondary destination icon pairs (`home_outlined`/`home_rounded`, `check_circle_outline_rounded`/`check_circle_rounded`, `calendar_today_outlined`/`calendar_today_rounded`, `menu_book_outlined`/`menu_book_rounded`, `account_balance_wallet_outlined`/`account_balance_wallet_rounded`, `layers_outlined`/`layers_rounded`, `tune_outlined`/`tune_rounded`) plus `flash_on_rounded`, `calendar_month_outlined`, `refresh`, `restore_page_outlined`, and `save_alt`.
   - **Core Shared Widgets (`ui/widgets/` excl. `notes/` & `finance/`, `40` unique `Icons.*`):** Feedback/banner/empty-state/input/Daily Rhythm/Quick Capture/Showcase icons (`add`, `archive_outlined`, `arrow_forward`, `check`, `check_circle`, `check_circle_outline`, `clear`, `close`, `delete_outline`, `error_outline`, `event_available_outlined`, `expand_less`, `expand_more`, `fact_check_outlined`, `filter_list`, `inbox_outlined`, `info_outline`, `local_fire_department_outlined`, `lock_outline`, `ac_unit`, `radio_button_unchecked`, `search`, `shield_outlined`, `verified_outlined`, `volunteer_activism_outlined`, `warning_amber_rounded`, etc.).
   - **Finance Shared Widgets (`ui/widgets/finance/`, `22` unique `Icons.*`):** `add_circle_outline`, `archive_outlined`, `arrow_back`, `block`, `chevron_right`, `close`, `close_rounded`, `edit_note_outlined`, `edit_outlined`, `expand_less`, `expand_more`, `handshake_outlined`, `history_outlined`, `info_outline_rounded`, `more_horiz_rounded`, `payments_outlined`, `people_outline`, `person_add_outlined`, `person_search_outlined`, `restore`, `unarchive_outlined`, `undo_outlined`.
   - **Finance Screens (`finance_view.dart` & `ui/screens/finance/`, `67` unique `Icons.*`):** Core domain metaphors (`account_balance_outlined`, `credit_card_outlined`, `savings_outlined`, `swap_horiz`, `call_split`, `receipt_long_outlined`, `sms_outlined`, `mark_email_read_outlined`, `analytics_outlined`, `pie_chart_outline`, `category_outlined`, `balance_outlined`, `settings_outlined`, `share_outlined`, `download_outlined`, `upload_outlined`, etc.).
4. **Historical `/design_assets/` Inventory (Reference Only):**
   - `/design_assets/` contains `193` `asset_*.svg` icons plus `Daywell · Exact SVG icon assets.svg` (Lucide-style 1.7px stroke SVGs plus mock iOS status-bar SVGs `asset_001`–`asset_003`). Under `ADR-021`, these remain unbundled historical design references, and mock status-bar glyphs remain strictly prohibited.
5. **Icon Size Distribution:**
   - `DaywellIconSize` currently had `190` call-site references (`xs = 14.0` × 39, `sm = 16.0` × 70, `md = 20.0` × 59, `lg = 24.0` × 18, `xl = 36.0` × 0, `hero = 48.0` × 2).
   - Hardcoded `size:` literals still appear across screens and sheets, notably **`18.0`** in Finance (`finance_transaction_detail_sheet.dart:1323, 1812`; `finance_sms_drafts_sheet.dart:3375, 5344`) and Tasks (`7+` places) for compact disclosure chevrons and inline row controls. (`32.0` in `daywell_shell_status_view.dart:167` is a `DaywellLoadingIndicator` spinner diameter, not an `Icon` size.)

---

## 2. Material `Icons` vs. `cupertino_icons` Evaluation

| Dimension | Flutter Material `Icons` (`uses-material-design: true`) | `cupertino_icons` (`pub.dev/packages/cupertino_icons`) |
| :--- | :--- | :--- |
| **License** | Material Icons (Apache-2.0 via Flutter SDK `uses-material-design: true`) | MIT License (`cupertino_icons` package; no license incompatibility on its own, though upstream glyph semantics mirror SF Symbols) |
| **`ADR-021` "No SF Symbols" Compliance** | **Compliant** — Material glyphs do not copy Apple SF Symbols or introduce Apple-trademarked/SF-derived iconography (`ADR-021` §3, §6 Tension #4). | **Non-compliant / Rejected** — `cupertino_icons` 1.x intentionally mirrors Apple SF Symbols glyph shapes; using Cupertino symbol replacements conflicts with `ADR-021`'s strict **No SF Symbols** rule. |
| **`ADR-021` §5 Dependency Freeze** | **Compliant** — Zero new packages; already enabled in `flutter_app/pubspec.yaml`. | **Non-compliant** — Would add an unapproved package outside Stage 1.7's conditional 2-package gate (`pull_down_button`, `flutter_slidable`). |
| **APK Footprint & Build Tooling** | Minimal: Flutter's release APK builds (`--tree-shake-icons`) strip unused Material glyphs from `MaterialIcons-Regular.otf` automatically. | Bundles an extra `CupertinoIcons.ttf` font (~250–300 KB pre-subsetting) even if only a handful of glyphs are rendered. |
| **Domain Coverage & Visual Tone** | Broad productivity/accounting/People coverage (`wallet`, `handshake`, `payments`, `sms`, `call_split`, `receipt_long`, `balance`, Ethiopian/calendar icons) with clean `_outlined` and `_rounded` variants suited to classic iOS 15–18 restraint. | Narrower financial/accounting coverage; mixing sparse Cupertino glyphs with Material fallbacks creates stroke-weight and corner-radius inconsistency. |
| **RTL & Accessibility** | Native `IconData.matchTextDirection` RTL support on directional Material icons (`arrow_back`, `arrow_forward`, `chevron_left`, `chevron_right`). | Same Flutter `IconData` widget mechanics, but lacks equivalent semantic breadth for Daywell's Finance/Tasks workflows. |

**Decision:** **Select Flutter Material `Icons` (`uses-material-design: true`) as Daywell's sole primary icon set, accessed through `DaywellIcons`. Reject `cupertino_icons`.**

---

## 3. Selected Primary Style & Fallback Strategy

1. **Primary Family & Stroke Character:**
   - Default to Material **outlined** (`Icons.*_outlined`) and **rounded** (`Icons.*_rounded`) glyphs for calm, lightweight line clarity compatible with classic iOS 15–18 aesthetic restraint, reserving filled/solid `_rounded` variants for selected navigation destinations (`navTodaySelected`..`navMoreSelected`) and active status emphasis (`checkCircle`, `radioChecked`).
2. **Strict Priority Fallback Chain (Zero Unapproved Dependencies):**
   - **Priority 1:** Material `Icons.*_outlined` or `Icons.*_rounded` semantic mapping in `DaywellIcons`.
   - **Priority 2:** Baseline Material `Icons.*` when Flutter offers no `_outlined`/`_rounded` counterpart (e.g., `Icons.add`, `Icons.close`, `Icons.search`, `Icons.check`, `Icons.chevron_right`, `Icons.arrow_back`, `Icons.ac_unit`).
   - **Priority 3:** Existing `DaywellIcons` semantic alias to the closest Material metaphor (documented inline in `DaywellIcons`).
   - **Priority 4 (Future Approved Stage Exception Only):** Minimal repo-owned `CustomPainter` vector widget only if a domain symbol has no legible Material glyph — **never** `cupertino_icons`, `flutter_svg`, or `/design_assets/` bundling.
3. **Screen Adoption Timing (Stage Boundary):**
   - Screens and shared widgets do **not** migrate off direct `Icons.*` references in Stage 1.5. Finance adopts `DaywellIcons` cleanly in Pilot Stages 2–4, while non-Finance modules remain untouched until post-phone-review expansion approval.

---

## 4. `DaywellIcons` Coverage Summary

`flutter_app/lib/ui/widgets/constants/daywell_icons.dart` (re-exported from `shared_ui_widgets.dart`) defines **`118` named semantic `IconData` constants** (including semantic aliases such as `calendar`, `wallet`, `home`, `projects`, `faithBook`) in `DaywellIcons.semanticRegistry`, covering:

- **100% of Shell & `main.dart` icons (`19/19` unique `Icons.*`):** `navToday`/`navTodaySelected`, `navTasks`/`navTasksSelected`, `navCalendar`/`navCalendarSelected`, `navNotes`/`navNotesSelected`, `navFinance`/`navFinanceSelected`, `navProjects`/`navProjectsSelected`, `navMore`/`navMoreSelected`, `quickCapture`, `calendarMonth`, `refresh`, `restoreBackup`, `exportBackup`, `menu`, `menuOpen`.
- **100% of Core Shared Widget icons (`40/40` unique `Icons.*`):** `add`, `archive`, `forward`, `bookmark`, `check`, `checkCircle`, `checkCircleOutline`, `clear`, `close`, `delete`, `error`, `eventAvailable`, `expandLess`, `expandMore`, `taskReview`, `filter`, `inbox`, `info`, `label`, `streak`, `lock`, `noteEdit`, `palette`, `paletteSelected`, `radioUnchecked`, `search`, `shield`, `typography`, `typographySelected`, `tune`, `verified`, `faithSupport`, `warning`, `freeze`, plus shell overlap.
- **100% of Finance Shared Widget icons (`22/22` unique `Icons.*`):** `addCircle`, `archive`, `back`, `voided`, `chevronRight`, `close`, `closeRounded`, `editNote`, `edit`, `expandLess`, `expandMore`, `handshake`, `history`, `infoRounded`, `moreActions`, `payments`, `people`, `personAdd`, `personSearch`, `restore`, `unarchive`, `undo`.
- **Common Core & Finance Semantic Mappings:** Includes `add`, `delete`, `edit`, `calendar`, `wallet`, `search`, `settings`, `back`, `forward`, `close`, `chevronLeft`, `chevronRight`, `arrowUp`, `arrowDown`, `radioChecked`, `bank`, `card`, `savings`, `transfer`, `sortOrder`, `split`, `incomeArrow`, `expenseArrow`, `repeat`, `receipt`, `sms`, `smsApproved`, `analytics`, `pieChart`, `category`, `balanceScale`, `share`, `download`, `upload`, `copy`, `paste`, `link`, `notifications`, `dashboard`, `scheduleEvent`, `eventNote`, `removeCircle`, `sync`, `reset`, `smartphone`, `play`, and `accountTree`.

*(Note: Both `close` [`Icons.close`] and `closeRounded` [`Icons.close_rounded`], and `info` [`Icons.info_outline`] and `infoRounded` [`Icons.info_outline_rounded`], are present temporarily so existing shared widgets have 100% coverage while Stage 3–4 Finance components standardize on a single semantic slot.)*

---

## 5. `DaywellIconSize` Audit & Additions

| Token | Value (`dp`) | Status | Rationale / Usage Scope |
| :--- | :---: | :--- | :--- |
| `DaywellIconSize.xs` | `14.0` | **Preserved** | Micro badges, inline chip leading glyphs (`39` existing call sites). |
| `DaywellIconSize.sm` | `16.0` | **Preserved** | Small button icons, banner badges, compact metadata (`70` existing call sites). |
| `DaywellIconSize.compact` | `18.0` | **Added (Stage 1.5)** | Justified by `11+` recurring `size: 18` compact disclosure chevrons and inline row-control icons (including Finance `finance_transaction_detail_sheet.dart` & `finance_sms_drafts_sheet.dart`), filling the gap between `sm` (`16.0`) and `md` (`20.0`) with zero duplicate values. |
| `DaywellIconSize.md` | `20.0` | **Preserved** | Navigation bar & standard leading list-row icons (`59` existing call sites). |
| `DaywellIconSize.lg` | `24.0` | **Preserved** | Default `AppBar` / standard interactive control icons (`18` existing call sites). |
| `DaywellIconSize.xl` | `36.0` | **Preserved** | Prominent empty-state / status header icons. |
| `DaywellIconSize.hero` | `48.0` | **Preserved** | Full-screen empty/onboarding hero glyphs (`2` existing call sites). |

No duplicate token (e.g., `nav = 20.0`) was added because `DaywellIconSize.md` already defines `20.0`. `DaywellIconSize.compact = 18.0` is purely additive (`ADR-007`).

---

## 6. Files Changed

- **Created:** `flutter_app/lib/ui/widgets/constants/daywell_icons.dart` — Pure `const` semantic `DaywellIcons` icon class + `semanticRegistry` (`0` `Color(0x...)`, `0` `Colors.*`, `0` visual side effects).
- **Modified:** `flutter_app/lib/ui/widgets/constants/daywell_icon_size.dart` — Added `DaywellIconSize.compact = 18.0`; all existing size constants unchanged.
- **Modified:** `flutter_app/lib/ui/widgets/shared_ui_widgets.dart` — Exported `constants/daywell_icons.dart`.
- **Created:** `flutter_app/test/daywell_icons_test.dart` — Verified `MaterialIcons` font family / valid `codePoint`, 100% shell & shared-widget coverage, core semantic getters, `DaywellIconSize` uniqueness/ordering, and themed widget rendering.
- **Modified:** `docs/architecture/ui-design-system.md` — Documented Stage 1.5 `DaywellIcons` / `DaywellIconSize.compact`, Material vs. `cupertino_icons` decision, and `ADR-021` §6 Tension #4 infrastructure resolution.
- **Modified:** `docs/ui-migration/finance-pilot-track.md` — Recorded Stage 1.5 completion in source while keeping Stages `1.6+` and deferred non-Finance modules unchanged.
- **Created:** `docs/ui-migration/stage-1-5-icon-approach-report.md` — This Stage 1.5 completion report.
- **Unchanged (Explicit Check):** `flutter_app/pubspec.yaml`, `THIRD_PARTY_NOTICES.md`, `/shared_foundation/*.json`, `DaywellTheme`, `DaywellComponentThemes`, `DaywellFinanceTheme`, all screens, all existing `Icons.*` references, and all non-Finance modules.

---

## 7. Tests & Checks Executed

*(Exact local vs. CI verification results recorded after final edits.)*

- **Local Node.js Governance Checks (`npm run lint` + `compile_applet`):** Executed and verified on final edits (`check-foundation`, `check-architecture`, `check-migrations`, `check-ui`, `npm test` covering `90` Flutter UI Dart files with `0` `Color(0x...)` / `0` unallowlisted `Colors.*` and zero `cupertino_icons` / `/design_assets/` violations).
- **Static Line-Width & Symbol Check:** Verified all added/edited Dart lines stay within `<= 80` characters and all Material `Icons.*` constants used in `DaywellIcons` already compile in `flutter_app/lib/`.

---

## 8. Unverified Checks & Remaining Risks

- **CI-Pending Flutter Checks (Not Installed Locally):** `dart format --output=none --set-exit-if-changed`, `flutter analyze`, and `flutter test test/daywell_icons_test.dart` (alongside the full Flutter test suite) could not execute in this container because Flutter/Dart SDKs are absent and must pass in `.github/workflows/android.yml`.
- **Remaining Iconography Drift in Existing Screens (Expected / Deferred to Stages 2–4):** Existing Finance and non-Finance screens still reference `Icons.*` and numeric `size:` literals directly (`250` unique `Icons.*`, `82` numeric `size:` literals) because Stage 1.5 is strictly infrastructure-only; Finance adoption occurs in Pilot Stages 2–4, while non-Finance screens remain visually frozen per `ADR-021`.
- **Real-Device Visual Review:** Physical-device rendering at Android system font/display scales remains deferred until the Pilot Stage 11 APK phone review.
