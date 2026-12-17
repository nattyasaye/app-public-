# ADR-021: iOS Design Principles UI Migration

- **Status:** `accepted` *(Owner-accepted 2026-12-17 with the Finance-only UI migration pilot restriction and owner-controlled expansion gate intact; Stage 1.1 implementation not yet started)*
- **Date / Version:** 2026-12-17 / Daywell iOS UI Migration — Stage 0.1 (Finance-Only Pilot Scope Recorded; `AppDatabase.schemaVersion = 18` unchanged)
- **Affected Docs *(when accepted)*:** [`PROJECT_CONSTITUTION.md`](../../../PROJECT_CONSTITUTION.md) (Rule 2.4), [`AGENTS.md`](../../../AGENTS.md), [`GEMINI.md`](../../../GEMINI.md), [`.github/copilot-instructions.md`](../../../.github/copilot-instructions.md), [`flutter_app/README.md`](../../../flutter_app/README.md), [`THIRD_PARTY_NOTICES.md`](../../../THIRD_PARTY_NOTICES.md), [`docs/architecture/overview.md`](../overview.md), [`docs/architecture/ui-design-system.md`](../ui-design-system.md), [`docs/architecture/cross-platform-parity.md`](../cross-platform-parity.md), [`docs/architecture/testing-standards.md`](../testing-standards.md), [`docs/architecture/decisions/README.md`](./README.md), [`docs/ui-migration/finance-pilot-track.md`](../../ui-migration/finance-pilot-track.md)

---

## Context

Per [ADR-020](./ADR-020-retire-web-preview-flutter-sole-app.md) (Stage 3B.7), the legacy browser-based Web Preview (`src/`) has been permanently retired and **Flutter Android (`flutter_app/`) is the sole supported Daywell application**.

Today, Daywell's Flutter Android UI (`flutter_app/lib/ui/` and `flutter_app/lib/core/theme/`) consumes canonical design tokens from `/shared_foundation/design_tokens.json` (`v1.1.0`) through `DaywellTheme` (`useMaterial3: true`), `DaywellSemanticColors`, `DaywellTypography`, and centralized primitives in `flutter_app/lib/ui/widgets/shared_ui_widgets.dart`. While token governance (`npm run check-ui`, `0 Color(0x...)` and `0 Colors.*`) is established, the visual styling across shell navigation, cards, lists, sheets, and module chrome relies heavily on Material 3 defaults and mixes visual conventions inherited from earlier `/design_assets/` mockups and rapid cross-platform stages.

The owner proposes migrating Daywell's visual design toward **classic iOS 15–18 design principles** while preserving **Android-native system behavior**, **Daywell's existing emerald and cream brand identity**, and **100% of existing offline-first domain, persistence, and module boundaries**. Stage 0.1 records this architectural proposal in `proposed` status prior to any design-token edit, dependency addition, or UI code change.

On **2026-12-17**, the owner explicitly approved a scope refinement to execute this migration first as an **isolated Finance-only pilot** (documented in [`docs/ui-migration/finance-pilot-track.md`](../../ui-migration/finance-pilot-track.md)): implement the classic iOS 15–18 visual design in **Finance only**, keep **every other module visually unchanged**, review the completed Finance APK on the **owner's actual Android phone**, recommend whether to expand, and require **explicit owner approval** before migrating any non-Finance module or global shell chrome. This approved scope change is not permission to redesign the entire application, and Stage 0.2 has not yet started.

---

## Proposed Decision

### 1. Design Direction

- **iOS Visual Design with Android Behavior:** Daywell adopts classic iOS Human Interface Guidelines visual clarity, hierarchy, grouped surfaces, spacing rhythm, and interactive sheet/menu ergonomics on Flutter Android, while preserving Android OS behavior.
- **Classic iOS 15–18 Principles Only:** Adopt restrained, solid/opaque or subtly hairline-bordered grouped surfaces, clean typographic hierarchy, focused navigation bars, contextual pull-down menus, and swipe-action patterns representative of **iOS 15–18**.
- **No Liquid Glass:** Translucent refraction, floating glass capsules, and iOS 26 "Liquid Glass" chrome are explicitly excluded.
- **Preserve Emerald and Cream Brand Palette:** Daywell retains its canonical emerald accent palette (`#1B4D3E`, dark-mode `#81C784`, mint tinted containers `#E0EFE8` / `#1D382E` / `#F0F7F4`) and warm cream light (`#FAF9F5`) / deep forest-charcoal dark (`#121816`) surfaces defined in `/shared_foundation/design_tokens.json`.
- **Phone Portrait Primary Target:** Phone portrait viewports (`<600dp`) are the primary layout target for visual hierarchy, spacing, and ergonomics.
- **Preserve Existing Wide-Screen Layouts:** Existing adaptive tablet/wide layouts (`>=600dp` `NavigationRail` in `DaywellAdaptiveScaffold`, `>=840dp` collapsible `FinanceWorkspaceNavPanel` sidebar in `FinanceView`, and `>=600dp` master-detail `NotesWorkspaceNavPanel` in `NotesView`) MUST continue working cleanly without functional regression.

### 2. Native Android Behavior

All Android-native platform mechanics and user-expectation contracts remain preserved without iOS behavioral mimicry:

- **System Back Navigation:** Preserve priority-ordered root `PopScope` + `DaywellShellController` unwinding (open Navigator overlays/nested routes → stacked `DaywellSecondaryRoute` destinations → module internal back handlers → deduplicated primary-tab history toward `Today` → 2-second double-back-to-exit at `Today` root), alongside hardware/gesture back closing drawers, sheets, and dirty-edit confirmations (`DaywellUnsavedChangesDialog`).
- **Permissions:** Preserve Android runtime permission prompts and 5-state diagnostics (`NotificationPlatformBridge.kt` / `POST_NOTIFICATIONS` on Android 13+, and Android `READ_SMS` / `RECEIVE_SMS` permission flows in `AndroidSmsInboxService` / `FinanceSmsDraftsSheet`).
- **Notifications:** Preserve `LocalNotificationService`, `NotificationPolicyEngine`, the 6 Android notification channels (`NotificationChannelCatalog`), Ethiopia civil-time quiet hours (`Africa/Addis_Ababa`, `UTC+3`), and `zonedSchedule` delivery ([ADR-012](./ADR-012-unified-android-notification-foundation.md)–[ADR-016](./ADR-016-final-notification-lifecycle-and-reliability.md)).
- **Share Sheet:** Preserve Android system share-sheet exports (`share_plus` in `FinanceExportService`, `NoteMarkdownIoService`, `.daywell` v2, `.daywellproject`) and inbound Android share-intent handling (`MainActivity.kt` `MethodChannel` → `QuickCaptureDialog`).
- **System Pickers:** Preserve Android-native document/file pickers (SAF `ACTION_OPEN_DOCUMENT` `MethodChannel` in `ProjectPackageIoService` / `MainActivity.kt` for `.daywellproject` imports, alongside existing Android clipboard and `share_plus` flows for `.daywell` and Markdown I/O) and Android system input/IME behavior, alongside Ethiopian dual-calendar date precision.

### 3. Licensing and Design Restrictions

To prevent proprietary IP/licensing violations and deceptive OS impersonation on Android:

- **No SF Pro Font:** Do NOT bundle, distribute, or reference Apple's proprietary SF Pro / SF Compact / SF Mono font families. Android font handling continues respecting Daywell's compact-APK omitted-font fallback strategy (supporting Latin and Amharic/Ethiopic scripts cleanly via system fallbacks) unless an open-licensed font decision is separately approved.
- **No SF Symbols:** Do NOT bundle, trace, or copy Apple's proprietary SF Symbols icon assets.
- **No Apple Marks or Branding:** Do NOT include Apple logos, Apple trademarks, or Apple/iOS device branding anywhere in UI copy, icons, or assets.
- **No Imitation of iOS System Dialogs or Status Bars:** Do NOT render fake iOS status bars (e.g., signal/Wi-Fi/battery notch headers shown in historical `/design_assets/asset_001`–`asset_003` mockups) or spoof iOS system permission/alert dialogs on Android.

### 4. Migration Roadmap (Stages 0–11)

Work proceeds sequentially in dependency-ordered stages under Constitution §2.7 & §2.10:

| Stage | Scope |
| :---: | :--- |
| **Stage 0** | Governance and audit |
| **Stage 1** | Tokens, typography, icons and theme wiring |
| **Stage 2** | App shell and navigation |
| **Stage 3** | Shared component library |
| **Stage 4** | Finance |
| **Stage 5** | Tasks |
| **Stage 6** | Projects |
| **Stage 7** | Notes and AppFlowy editor |
| **Stage 8** | Dashboard, Daily Rhythm, Calendar, Inbox and Settings |
| **Stage 9** | Motion, gestures and haptics |
| **Stage 10** | Accessibility and dark mode |
| **Stage 11** | Performance, regression, cleanup and release |

### 4A. Approved Initial Implementation Scope: Finance-Only Pilot (2026-12-17)

While the full 12-stage roadmap (Stages 0–11) remains preserved above as the complete architectural target, the **owner-approved initial implementation scope** is strictly narrowed to a **Finance-Only UI Migration Pilot** governed by [`docs/ui-migration/finance-pilot-track.md`](../../ui-migration/finance-pilot-track.md):

- **Active Pilot Track (Planned / Not Yet Started beyond Stage 0.1):**
  - **Stage 0 (Adapted):** `0.1` (Finance pilot scope recorded in ADR-021, status still `proposed`), `0.2` (shell & shared-widget audit — **not yet started**), `0.3` (Finance-specific audit), and `0.6` (Finance-scoped baseline measurements). `0.4` (other-module audit) and `0.5` (Notes audit) are **deferred** until expansion approval.
  - **Stage 1 (Adapted):** `1.1–1.3` retained (additive tokens/typography/iconography); `1.4` adapted to **Finance-scoped theme wiring**; `1.5–1.6` retained as shared infrastructure without global visual changes; `1.7` retained with original conditional dependency gate (`pull_down_button` & `flutter_slidable`).
  - **Stage 2 (Adapted):** `2.3` (navigation bar pilot) and `2.5` (sheet presentation pilot) adapted strictly to **Finance**; `2.1` (global system-bar restyling), `2.2` (global bottom tab bar / `DaywellAdaptiveScaffold` migration), and `2.4` (global route transition changes) are **deferred** until expansion approval.
  - **Stage 3 (Additive Coexistence):** `3.1–3.8` retained as **additive** iOS-inspired shared components coexisting alongside existing `Daywell*` primitives (`shared_ui_widgets.dart`). Non-Finance modules keep existing primitives and current visuals unchanged; Finance explicitly adopts the new components.
  - **Stage 4 (Main Pilot Implementation):** Retain all original Finance work (`4.1–4.12`) with all existing `ADR-003` double-entry, integer-cents ETB isolation, void/supersede audit trail, People & Balances `v18`, and SMS draft invariants unchanged.
  - **Stages 9–11 (Finance-Scoped Polish & Verification):** Adapt motion, gestures, haptics, accessibility, dark mode, performance, and regression verification strictly to **Finance and the shared infrastructure actually used by Finance**. Never claim whole-app UI migration completion at the end of the pilot.
- **Explicitly Deferred Scope (`Stages 5–8` + Global Shell):**
  - `Tasks` (Stage 5), `Projects` (Stage 6), `Notes` and AppFlowy editor (Stage 7), `Dashboard`/`Today`, `Daily Rhythm`, `Calendar`, `Inbox`, and `More & Settings`/`Backup` (Stage 8), plus global shell navigation/transitions (`2.1`, `2.2`, `2.4`) remain **visually unchanged and deferred** until post-pilot owner approval.
- **Mandatory Pilot Isolation Safeguards:**
  1. Existing non-Finance screens retain their current visual appearance.
  2. Global `ThemeData` changes must not unintentionally restyle other modules.
  3. New shared components coexist additively with existing `Daywell*` components.
  4. Finance uses explicit Finance-scoped styling and component adoption.
  5. Existing Android navigation (`PopScope`, `DaywellShellController`), permissions, notifications, share sheets, SAF pickers, and system behavior remain intact.
  6. Finance accounting, ETB isolation rules, double-entry logic, and SQLite `schemaVersion => 18` remain unchanged.
  7. No new dependencies beyond the original conditional approval (`pull_down_button`, `flutter_slidable` subject to Stage 1.7 gate).
  8. No global shell migration without separate owner approval.
- **Post-Implementation Phone Review & Expansion Gate:**
  - After completing the Finance pilot, build and install the Android APK and test it on the **owner's actual Android phone** (evaluating readability, navigation, gestures, accessibility, dark mode, and performance).
  - Record the owner's feedback and recommend whether to expand.
  - **Wait for explicit owner approval** before starting Stage 5 or migrating any other module or global shell surface. Do **not** automatically advance into Stage 5.

### 5. Dependency Approval Policy

- **Conditionally Approved Packages (Exact Scope):** The repository owner explicitly approves **only** these two packages for this migration:
  - `pull_down_button`
  - `flutter_slidable`
- **Stage 1.7 Pre-Integration Gate:** This approval is strictly **conditional** on both packages passing **licence verification, Flutter compatibility (`>=3.32.0`, CI `3.32.8`), Dart compatibility (`>=3.6.0 <4.0.0`), and APK-size impact checks in Stage 1.7** (and updating `THIRD_PARTY_NOTICES.md` if adopted).
- **Pre-Gate SDK & `pub.dev` Compatibility Findings (Stage 0.1 Review):**
  - `flutter_app/pubspec.yaml` declares `sdk: ">=3.6.0 <4.0.0"` and `flutter: ">=3.32.0"` (with no `pubspec.lock` committed), and `.github/workflows/android.yml` pins Flutter **`3.32.8`**. Because Flutter/Dart are not installed in this container, `flutter pub get` resolution remains unverified locally until CI/Flutter execution.
  - `pull_down_button` (MIT License; latest `0.10.2` declares Dart `>=3.3.0 <4.0.0`, Flutter `>=3.19.0`, matching declared SDK bounds) is marked **`Discontinued`** on `pub.dev`.
  - `flutter_slidable` (MIT License): its latest `5.x` line (`5.2.0`) requires **Flutter `>=3.47.0` and Dart `>=3.13.0`** (incompatible with Daywell's declared `>=3.32.0` / CI `3.32.8`), whereas **`^4.0.3`** declares Dart `>=3.6.0 <4.0.0` and Flutter `>=3.27.0`.
- **Strict Freeze on All Other Dependencies:** Every other new package or dependency remains **unapproved** unless explicitly authorized in a separate decision. Neither package was added to `flutter_app/pubspec.yaml` in Stage 0.1.
- **Stage 1.7 Gate Outcome (2026-12-17 — [`stage-1-7-dependency-report.md`](../../ui-migration/stage-1-7-dependency-report.md)):**
  - **`flutter_slidable: 4.0.3` — Approved & Pinned Exact (`flutter_app/pubspec.yaml`; CI Flutter & APK size verification pending):**
    - *Compatibility:* Latest `5.2.0` (`2026-11-01`) requires Dart `^3.13.0`, Flutter `>=3.47.0`, and `material_ui: ^1.0.0` (incompatible with repo `sdk: >=3.6.0 <4.0.0`, `flutter: >=3.32.0`, CI `3.32.8`). Newest compatible release **`4.0.3`** (`2025-09-27`) declares `sdk: ">=3.6.0 <4.0.0"` and `flutter: ">=3.27.0"`, matching Daywell without upgrading Flutter, Dart, or unrelated dependencies.
    - *Licence:* **MIT License** (`Copyright (c) 2018 Romain Rastel`), verified via `pub.dev/packages/flutter_slidable/license`, `github.com/letsar/flutter_slidable`, and the `4.0.3` archive `LICENSE`; recorded in [`THIRD_PARTY_NOTICES.md`](../../../THIRD_PARTY_NOTICES.md).
    - *Transitive Dependencies & Safety:* Depends strictly on `flutter` SDK (`flutter: { sdk: flutter }`) with **zero** third-party runtime packages, zero native Android code/permissions, and zero `CupertinoIcons` or SF Pro references.
    - *Pending Checks:* Because Flutter/Dart/Android SDKs are unavailable locally (`pubspec.lock` is not committed), `flutter pub get`, `flutter analyze`, `flutter test`, and before/after release APK size delta remain CI-pending in `.github/workflows/android.yml`.
  - **`pull_down_button` (`0.10.2`) — Not Added (Failed Stage 1.7 Maintenance & ADR-021 Compliance Gate):**
    - *Compatibility & Licence:* `0.10.2` (`2024-09-30`, MIT License `Copyright (c) 2022 https://github.com/notDmDrl`, deps `flutter` + `meta: ^1.11.0`) meets `sdk: ">=3.3.0 <4.0.0"` and `flutter: ">=3.19.0"`, though an unpublished `1.0.0-beta.0` exists on `main`.
    - *Blocking Risks:* Marked **Discontinued** on `pub.dev` (`isDiscontinued: true`, `replacedBy: cupertino_ui`; upstream README cites Flutter 3.44+ `CupertinoMenuAnchor` instead). In addition, `0.10.2` source defaults font fallbacks in `lib/src/theme/_fonts.dart` to `'SF Pro'` / `'.SF Pro Text'` and defaults checkmarks in `lib/src/theme/item_theme.dart:271` to `CupertinoIcons.checkmark` (while `cupertino_icons` was rejected in Stage 1.5 under §3). Neither `cupertino_ui` nor any other replacement package is substituted.
    - *Built-In Alternative (deferred to Stage 3):* Implement pull-down/anchor menus using Flutter built-in primitives (`MenuAnchor`, `PopupMenuButton`, or `showMenu`/`OverlayEntry`) styled with `DaywellFinanceTheme` and `DaywellIcons`.

### 6. Relationship to Existing Architecture Decisions & Conflicts

#### Interaction with ADR-005 and ADR-020

- [ADR-005](./ADR-005-canonical-ui-authority-and-parity.md) (`accepted`, with Web Preview clauses superseded by [ADR-020](./ADR-020-retire-web-preview-flutter-sole-app.md)) establishes the **5-Level UI Source-of-Truth Hierarchy** (`Level 1: Approved Product & Visual Decisions` > `Level 2: /shared_foundation/design_tokens.json` > `Level 3: /design_assets/` > `Level 4: ui-design-system.md & shared_ui_widgets.dart` > `Level 5: flutter_app/lib/ui/`) and the `npm run check-ui` gate (`0 Color(0x...)` / `0 Colors.*`).
- Once accepted, **ADR-021 operates at Level 1** of ADR-005's hierarchy for Flutter Android (`flutter_app/`): it preserves ADR-005's single-token pipeline (`design_tokens.json` → `sync_foundation.mjs` → `SharedDesignTokens`), centralized shared primitives (`flutter_app/lib/ui/widgets/shared_ui_widgets.dart`), and `npm run check-ui` enforcement, while directing coordinated updates at Level 2 (Stage 1 tokens) and Level 4 (Stages 1–3 components & `ui-design-system.md`).

#### Visual Supersession of `/design_assets/` Screens

Per [`docs/architecture/ui-design-system.md`](../ui-design-system.md) §5, `/design_assets/` contains 9 non-bundled screen folders (`01 · Today `, `02 · Tasks `, `03 · Projects `, `04 · Project detail `, `05 · Goals `, `07 · Finance `, `08 · Relationships `, `09 · Priorities `, `14 · Quick capture `) and 193 SVG assets (`asset_001`–`asset_193`). Once ADR-021 is accepted and implemented (scoped initially to the **Finance-only pilot**):

- **Pilot-Targeted Reference Screen Visually Superseded:**
  - `07 · Finance ` (`Finance` — already structurally superseded by Finance v7 / Stage 4 / F11C / Stage 1–3B.4B decisions; also visually superseded by classic iOS 15–18 design principles within the Finance pilot).
- **Deferred Live-Module Reference Screens (Visually Unchanged Until Owner-Approved Expansion):**
  - `01 · Today ` (`Today dashboard`), `02 · Tasks ` (`Tasks`), `03 · Projects ` (`Projects`), `04 · Project detail ` (`Portfolio refresh`), and `14 · Quick capture ` (`Quick capture`) remain unchanged/deferred during the Finance-only pilot and would become visually superseded only if their corresponding deferred stages (`Stages 5–8`) are explicitly authorized after the phone review.
- **Non-Live / Prototype Screens Remaining Superseded Archive Only:**
  - `05 · Goals `, `08 · Relationships `, and `09 · Priorities ` (already outside active Flutter primary navigation and retired from Web Preview under `ADR-020`), together with mock status-bar SVGs (`asset_001__signal.svg`–`asset_003__battery-full.svg`, `asset_018`–`asset_020`) and general `/design_assets/` SVG references, remain unbundled historical archive artifacts superseded at Level 1 > Level 3.

#### Existing Architectural Decisions That Remain Unchanged

ADR-021 is strictly a **visual/presentation migration**. It does **NOT** authorize changes to domain logic, persistence schemas, module boundaries, backup contracts, or Android architecture committed in:

- [ADR-001](./ADR-001-offline-first-dual-persistence.md) & [ADR-020](./ADR-020-retire-web-preview-flutter-sole-app.md) (100% offline-first Flutter Android sole app; Web Preview retirement; `scripts/check_architecture_boundaries.mjs`).
- [ADR-002](./ADR-002-shared-foundation-single-source-of-truth.md) (canonical `/shared_foundation/*.json` specs and `npm run sync-foundation` Dart codegen).
- [ADR-003](./ADR-003-finance-v7-double-entry-and-etb-isolation.md) (Finance v7 balanced double-entry postings, integer ETB cents, void/supersede audit chains, and Stage 2.2 ETB currency isolation).
- [ADR-007](./ADR-007-mandatory-backward-compatibility.md) (mandatory backward compatibility across SQLite `AppDatabase.onUpgrade`, `.daywell` v2, `.daywellproject`, and Shared Foundation contracts).
- [ADR-008](./ADR-008-retire-account-isactive-and-schema-v8.md), [ADR-009](./ADR-009-projects-stage1-tracking-foundation-and-schema-v9.md), [ADR-010](./ADR-010-projects-stage3-portable-project-package.md), [ADR-011](./ADR-011-flexible-sms-splitting-and-schema-v16.md), [ADR-017](./ADR-017-notes-nested-folders-and-schema-v17.md), [ADR-019](./ADR-019-people-balances-schema-v18.md) (Drift SQLite `schemaVersion => 18` 28-table schema, project portability, SMS splitting, nested Notes folders, People & Balances).
- [ADR-012](./ADR-012-unified-android-notification-foundation.md)–[ADR-016](./ADR-016-final-notification-lifecycle-and-reliability.md) (Android notification foundation, channels, permission diagnostics, quiet hours, and lifecycle reliability).
- [ADR-018](./ADR-018-unencrypted-daywell-backup-and-sha256-validation.md) (unencrypted `.daywell` `format_version: 2` SHA-256 backup/restore).
- [`docs/architecture/module-boundaries.md`](../module-boundaries.md) (strict `core/` → `domain/` → `application/` → `data/` & `services/` → `ui/` layering, pure domain, 8 controllers, `AppStateManager`).

#### Identified Conflicts & Unresolved Questions with Accepted ADRs / Constitution

Per the Conflict Transparency Rule, the following tensions between ADR-021's proposed direction and existing accepted authority require explicit resolution in Stage 0 audit / ADR acceptance and Stages 1–3 rather than silent reinterpretation:

1. **Material 3 Chrome Commitments vs. iOS 15–18 Styling (`PROJECT_CONSTITUTION.md` §2.4, `ADR-005` Alternatives #2, `ui-design-system.md` §3–4):**
   - `PROJECT_CONSTITUTION.md` §2.4 cites `NavigationBar`/`NavigationRail`, `ADR-005` explicitly cites *"Material 3 Android ergonomics (`NavigationBar`/`NavigationRail`, `PopScope`, system font fallbacks)"*, and `ui-design-system.md` §3–4 documents `useMaterial3: true`, pill-indicator `NavigationBar`, `1dp` Material cards, and `48dp` touch targets.
   - **Open Resolution:** When ADR-021 is accepted and refined in Stages 1–3, Constitution §2.4 and `ui-design-system.md` must clarify which Material/Android invariants remain mandatory (`Scaffold`, `PopScope`, `48dp` minimum touch targets, system accessibility/text scaling) versus which visual surfaces/indicators (`useMaterial3` surface tints, pill indicators, card/sheet/list styling) migrate to classic iOS 15–18 visual grammar.
2. **Level 3 Precedence of `/design_assets/` (`ADR-005` §2 & `PROJECT_CONSTITUTION.md` §2.4):**
   - Current Constitution §2.4 and `ui-design-system.md` §1/§5 still label `/design_assets/` screens as *"Approved screen specifications"*. Accepting ADR-021 requires formally documenting in Constitution §2.4 and `ui-design-system.md` that `/design_assets/` visual layouts are visually superseded (historical archive only) under Level 1 > Level 3 precedence.
3. **Typography Tokens vs. Omitted-Font Policy & Serif Headings (`shared_foundation/design_tokens.json`, `ui-design-system.md` §2.2 & §6 Row 6):**
   - `design_tokens.json` specifies `fontFamilySerif` (`Newsreader`) for `display`/`heading`, while Android intentionally omits bundled font files (`Roboto` / `Noto` / Ethiopic fallbacks) and ADR-021 prohibits SF Pro. Classic iOS 15–18 hierarchy favors bold sans-serif titles in navigation chrome, creating an open Stage 1 decision on `display`/`heading` `fontFamilyRole` (`serif` vs. `sans` across editorial Notes vs. app chrome) without bundling proprietary fonts.
4. **Iconography Scope Under "No SF Symbols" & Dependency Freeze (`ui-design-system.md` §5 & `flutter_app/pubspec.yaml`):**
   - `ui-design-system.md` §5 states Flutter uses Material rounded/outlined `Icons.*` while `/design_assets/` holds Lucide-style SVGs; `flutter_app/pubspec.yaml` does **not** include `cupertino_icons` (and adding any dependency beyond `pull_down_button` and `flutter_slidable` is unapproved; moreover, `cupertino_icons` reproduces SF Symbols shapes). Stage 1 must explicitly settle compliant icon style (`Icons.*` rounded/outlined variants or explicitly approved open-licensed assets) without violating "No SF Symbols" or the dependency freeze.
5. **Backward-Compatibility Guard on Token & Primitive Refactors (`ADR-007`, `scripts/sync_foundation.mjs`, `scripts/check_ui_consistency.mjs`):**
   - `ADR-007` and `scripts/foundation_compatibility_baseline.json` reject undocumented removal/renaming of existing `design_tokens.json` keys (`npm run check-foundation`), and `npm run check-ui` enforces presence of all 16 canonical `Daywell*` shared UI primitive symbols (`DaywellButton`, `DaywellCard`, `DaywellStatusTone`, etc.) plus `0 Color(0x...)` / bounded `Colors.*`. Stage 1 & Stage 3 updates must remain additive/compatible with existing token keys and `Daywell*` widget class names unless an explicit `ADR-007` removal workflow is separately approved.
6. **Maintenance Status of `pull_down_button` & Version Pinning of `flutter_slidable` (Stage 1.7 Gate):**
   - **Resolved in Stage 1.7 (2026-12-17, static verification; CI/APK check pending):** (a) `pull_down_button` is **not added** due to its `Discontinued` status on `pub.dev` and default `'SF Pro'` / `CupertinoIcons.checkmark` references; Stage 3 will build pull-down menus using built-in Flutter primitives (`MenuAnchor` / `PopupMenuButton` / `OverlayEntry`) with zero third-party dependencies, and (b) `flutter_slidable` is pinned to exact **`4.0.3`** (not `5.x`) in `flutter_app/pubspec.yaml`, pending CI `flutter pub get`, `flutter analyze`, `flutter test`, and release APK size comparison.

### 7. Documentation Updates Required When ADR-021 Is Accepted

Accepting ADR-021 (and completing its subsequent stages) requires updating the following documents synchronously in the corresponding stage per Constitution §2.9 & §3:

1. [`docs/architecture/decisions/ADR-021-ios-design-principles-ui-migration.md`](./ADR-021-ios-design-principles-ui-migration.md) — Advance `Status` from `proposed` to `accepted` upon explicit owner approval.
2. [`docs/architecture/decisions/README.md`](./README.md) — Update `ADR-021` status row to `accepted` and add a cross-reference note on the `ADR-005` row (keeping `ADR-005`'s body immutable per ADR Governance Rule 1) noting visual supersession scope (`Finance-only pilot` initially, expanding only upon explicit owner approval).
3. [`docs/ui-migration/finance-pilot-track.md`](../../ui-migration/finance-pilot-track.md) — Track pilot stage progression, audit outputs, isolation checks, and post-implementation phone-review outcomes without overclaiming whole-app completion.
4. [`PROJECT_CONSTITUTION.md`](../../../PROJECT_CONSTITUTION.md) — Update Section 2.4 (`Single Source of Truth — UI & Design`) to reference `ADR-021` at Hierarchy Level 1, clarify Finance-pilot visual scope vs. preserved non-Finance modules (updating `/design_assets/` classification per authorized scope), and reconcile classic iOS 15–18 visual design with native Android behavior (`48dp` targets, adaptive layouts, `PopScope`, omitted bundled fonts).
5. [`AGENTS.md`](../../../AGENTS.md), [`GEMINI.md`](../../../GEMINI.md), and [`.github/copilot-instructions.md`](../../../.github/copilot-instructions.md) — Update the 5-level UI authority summary and Flutter UI governance checklist to cite `ADR-021` alongside `ADR-005` and `ADR-020`.
6. [`docs/architecture/ui-design-system.md`](../ui-design-system.md) — Update Level 1/3 hierarchy, mark `07 · Finance ` and status-bar SVGs as visually superseded for the pilot (leaving deferred module screens unchanged until expansion), and document Stage 1–4 and pilot Stage 9–11 token, Finance-scoped theme, additive `shared_ui_widgets.dart`, motion, dark mode, and accessibility updates as each stage lands.
7. [`docs/architecture/overview.md`](../overview.md) — Update System Topology / UI governance ADR citations where UI architecture is summarized.
8. [`docs/architecture/cross-platform-parity.md`](../cross-platform-parity.md) — Update Finance UI capability status summaries during the pilot (and non-Finance modules only if post-pilot expansion is explicitly approved).
9. [`docs/architecture/testing-standards.md`](../testing-standards.md) — Update UI verification rules/test inventories when pilot Stage 1–4 and Stage 9–11 tests or `check-ui` checks are updated.
10. [`THIRD_PARTY_NOTICES.md`](../../../THIRD_PARTY_NOTICES.md) — Record license notices for `pull_down_button` and `flutter_slidable` during Stage 1.7 if those packages pass verification and are added to `flutter_app/pubspec.yaml` (and broaden its header scope beyond the Notes Editor Toolchain).
11. [`flutter_app/README.md`](../../../flutter_app/README.md) — Update the `main.dart` / UI structure description once Finance-scoped theme wiring (and any later global shell migration if approved) lands.

---

## Alternatives Considered

1. **Maintain Pure Material 3 Visual Defaults Everywhere:** Rejected by product design direction seeking calmer, classic iOS 15–18 visual hierarchy and density while staying exclusively on Android.
2. **Adopt Full Cupertino / iOS Platform Mechanics (or Liquid Glass):** Rejected because replacing Android `PopScope` back navigation, Android runtime permission flows, Android notifications/share sheets/SAF pickers, or adopting translucent Liquid Glass chrome violates Android user expectations and classic iOS 15–18 design restraint.
3. **Adopt SF Pro Fonts, SF Symbols, or Arbitrary Third-Party UI Packages:** Rejected due to Apple font/icon licensing restrictions, APK footprint impact, and Constitutional §2.10 dependency discipline.

---

## Consequences & Trade-Offs

- **Positive:** Sets an explicit, inspectable visual direction (classic iOS 15–18 with emerald/cream identity and Android-native behavior), draws hard legal/licensing boundaries (no SF Pro, no SF Symbols, no Apple branding, no fake iOS system chrome), constrains third-party dependency scope strictly to `pull_down_button` and `flutter_slidable` pending Stage 1.7 gates, and prevents UI migration stages from altering SQLite schemas, domain engines, or offline-first invariants.
- **Trade-Offs / Risks:** Requires resolving documented Material 3 vs. iOS styling tensions in Constitution §2.4 and `ui-design-system.md` upon acceptance, maintaining strict backward compatibility (`ADR-007` and `npm run check-ui`) across 11 staged rollouts, and verifying adaptive `>=600dp`/`>=840dp` wide layouts and `48dp` Android touch targets throughout portrait-first redesigns.
