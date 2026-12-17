# Daywell — Finance-Only UI Migration Pilot Execution Track

> **Governance Anchor:** [`PROJECT_CONSTITUTION.md`](../../PROJECT_CONSTITUTION.md) · [`ADR-021` (`accepted` 2026-12-17)](../architecture/decisions/ADR-021-ios-design-principles-ui-migration.md) · [`ADR-003`](../architecture/decisions/ADR-003-finance-v7-double-entry-and-etb-isolation.md) · [`ADR-005`](../architecture/decisions/ADR-005-canonical-ui-authority-and-parity.md) · [`ADR-007`](../architecture/decisions/ADR-007-mandatory-backward-compatibility.md) · [`ADR-020`](../architecture/decisions/ADR-020-retire-web-preview-flutter-sole-app.md)  
> **Document Role:** Formal execution addendum recording the owner-approved **Finance-only UI migration pilot** (approved scope change dated **2026-12-17**; `ADR-021` accepted by the owner on **2026-12-17** with the Finance-only pilot restriction and owner-controlled expansion gate intact).  
> **Current Execution State:** **Stage 0 documentation/audits (`0.1`, `0.2`, `0.3`, `0.6`), `Stage 1.1` (14 semantic color roles), `Stage 1.2` (11 system-font semantic type roles + `amountTabular` monetary style + extended `DaywellThemeShowcase` specimen, with zero bundled fonts per owner approval), `Stage 1.3` Layout Metrics (`DaywellLayoutMetrics` + DPR-aware `DaywellHairline` + `floatingShadow`), `Stage 1.4` Finance-Scoped Theme Wiring (`DaywellFinanceTheme`, `FinanceThemeScope`, `finance_modal_theme.dart`, conditional `pickCalendarDate`, and `finance_accounts_tab.dart` bypass fixes), `Stage 1.5` Icon Approach & Semantic Mapping (`DaywellIcons` + `DaywellIconSize.compact`, infrastructure-only with zero visual screen edits and zero `cupertino_icons`/dependencies added), `Stage 1.6` Consistency Checks & Documentation (`iosMigrated` enforcement in `check_ui_consistency.mjs`, empty `iosMigrated` allowlist, Stage 1.6 Node governance tests, and updated `ui-design-system.md`), and `Stage 1.7` Approved Dependency Evaluation (`flutter_slidable: 4.0.3` pinned exact in `pubspec.yaml` + `THIRD_PARTY_NOTICES.md` + `ADR-021`; `pull_down_button` not added due to discontinuation & SF Pro/`CupertinoIcons` defaults) are complete in source (`npm run lint` passed locally; Flutter SDK `flutter pub get`/`flutter analyze`/`flutter test`, release APK size delta, Git branch/commit history, and real-device OEM testing pending CI / device verification).** **Stages `2+` have NOT started.** Non-Finance modules and global `DaywellTheme` / `DaywellComponentThemes` appearance remain completely unchanged.

---

## 1. Purpose & Approved Pilot Scope

On **2026-12-17**, the owner explicitly approved narrowing initial implementation of the Daywell iOS UI Migration (`ADR-021`) to a **Finance-only pilot**:

1. **Migrate Finance Only:** Apply classic **iOS 15–18 design principles** exclusively to the Finance module (`flutter_app/lib/ui/screens/finance_view.dart`, `flutter_app/lib/ui/screens/finance/`, `flutter_app/lib/ui/widgets/finance/`).
2. **Keep Every Other Module Visually Unchanged:** `Today` (`DashboardView`), `Tasks`, `Projects`, `Notes` (including `AppFlowyEditor`), `Daily Rhythm`, `Calendar`, `Inbox` / `QuickCaptureDialog`, `More & Settings`, `NotificationsSettingsScreen`, `BackupView`, and the global `DaywellAdaptiveScaffold` shell retain their current visual appearance.
3. **Preserve Brand, Android Behavior & Licensing Boundaries:** Keep Daywell's emerald and cream palette, Android-native system behavior (`PopScope`, permissions, notifications, `share_plus`, SAF pickers), and strict exclusions (no Liquid Glass, no SF Pro, no SF Symbols, no Apple branding, no fake iOS system bars/dialogs).
4. **Phone Review & Explicit Owner Approval Gate:** Build and install the Android APK after Finance pilot completion, evaluate the experience on the **owner's actual Android phone**, deliver an expansion recommendation, and **wait for explicit owner approval** before migrating any other module or global shell surface.

This addendum defines the adapted roadmap without removing or rewriting original whole-app roadmap requirements—every non-Finance stage is explicitly preserved as **Deferred** rather than discarded or falsely marked complete.

---

## 2. Status Discipline

All stages below use explicit classification labels aligned with `PROJECT_CONSTITUTION.md`:

- **Pilot-Active (Not Started):** Approved for the Finance-only pilot track, pending stage authorization and execution.
- **Deferred (Pending Expansion Approval):** Excluded from the initial Finance pilot; requires post-phone-review owner approval before any work begins.
- **Implemented:** Completed and verified in repository source (Stage `0` audit/baseline documents and `1.1 Preflight` planning artifacts are completed as documentation-only deliverables; **none** of implementation Stages `1.1–4` or `9–11` have started).

> **Important:** Completing this Finance pilot NEVER authorizes claiming whole-app UI migration completion.

---

## 3. Adapted Execution Roadmap (Stages 0–11)

### Stage 0 — Governance and Audit

| Sub-Stage | Pilot Disposition | Status | Scope & Execution Notes |
| :---: | :--- | :---: | :--- |
| **0.1** | **Retained (Pilot Scope Reflected)** | `Accepted (2026-12-17)` | Record the Finance-only pilot scope in `ADR-021` and formalize this execution addendum (`docs/ui-migration/finance-pilot-track.md`). Owner acceptance recorded on `2026-12-17` with the Finance-only pilot restriction and owner-controlled expansion gate intact. |
| **0.2** | **Retained** | `Audit Completed` | Shell and shared-widget audit recorded in [`audit-00-shell-shared.md`](./audit-00-shell-shared.md) (`DaywellAdaptiveScaffold`, `shared_ui_widgets.dart`, `DaywellTheme`, `DaywellComponentThemes`, `DaywellTypography`) establishing additive boundaries and non-interference risks. Investigation-only; zero runtime/token changes. |
| **0.3** | **Retained (Finance-Specific Audit)** | `Audit Completed` | Dedicated Finance audit recorded in [`audit-01-finance.md`](./audit-01-finance.md) covering all Finance screens, sheets, widgets, navigation, 8 cross-module boundaries, and theme-isolation hazards (`finance_accounts_tab.dart`, root Navigator sheets). Investigation-only; zero runtime/token changes. |
| **0.4** | **Deferred** | `Deferred` | Audit of non-Finance modules (`Tasks`, `Projects`, `Dashboard`, `Daily Rhythm`, `Calendar`, `Inbox`, `More & Settings`, `Backup`) is **deferred** until explicit owner approval to expand beyond Finance. |
| **0.5** | **Deferred** | `Deferred` | Audit of `Notes` (`NotesView`, `NotesWorkspaceNavPanel`, `DaywellAppFlowyNoteEditor`, `DaywellNotesFormattingToolbar`) is **deferred** until explicit owner approval to expand. |
| **0.6** | **Adapted to Finance Scenarios** | `Baseline Completed` | Baseline scenario inventory & regression checklist recorded in [`baseline-00-finance.md`](./baseline-00-finance.md) (`FIN-BASE-01`–`FIN-BASE-20`). *(Flutter test, runtime frame-timing, and physical-device baselines remain unverified locally pending CI / device testing.)* |

### Stage 1 — Design Foundations

| Sub-Stage | Pilot Disposition | Status | Scope & Execution Notes |
| :---: | :--- | :---: | :--- |
| **1.1** | **Retained** | `Code Implemented (Node governance verified; Flutter CI pending)` | Implemented 14 light/dark opaque `#RRGGBB` semantic color roles in `/shared_foundation/design_tokens.json`, regenerated `SharedDesignTokens` via `npm run sync-foundation`, exposed them additively with 38-arg backward compatibility in `DaywellSemanticColors`, added Node + Flutter theme/contrast tests, and recorded full audit details in [`stage-1-1-semantic-colors-report.md`](./stage-1-1-semantic-colors-report.md). |
| **1.2** | **Retained (System-Font Override)** | `Code Implemented (Node governance verified; Flutter CI & device check pending)` | Added 11 system-sans semantic type roles (`largeTitle`..`caption2`) plus `amountTabular` / `withTabularFigures` (`FontFeature.tabularFigures()`), preserved existing serif/legacy roles and Notes editorial typography, extended `DaywellThemeShowcase` with full Latin/Amharic/Ethiopian calendar & tabular ETB specimens, added zero bundled fonts/packages (`THIRD_PARTY_NOTICES.md` & `pubspec.yaml` unchanged), and documented details in [`stage-1-2-typography-report.md`](./stage-1-2-typography-report.md). |
| **1.3** | **Retained (Layout Metrics Completed)** | `Code Implemented (Node verified; Flutter CI pending)` | Added Stage 1.3 spacing (`2, 20, 40` alongside `4..32`), semantic layout tokens (`16` margins/insets, `8/12/12/20/9999` radii, `48` target, `44/56` row heights), `shadows.floating`, `DaywellHairline` physical-pixel helper (`1 / dpr`), and `DaywellLayoutMetrics` `ThemeExtension` (`context.daywellMetrics`, `context.daywellHairline`) without altering non-Finance screens or global Material component themes ([`stage-1-3-layout-metrics-report.md`](./stage-1-3-layout-metrics-report.md)). |
| **1.4** | **Adapted to Finance-Scoped Theme Wiring** | `Code Implemented (Node verified; Flutter CI pending)` | Wired `DaywellFinanceTheme`, `FinanceThemeScope`, `cupertinoOverrideTheme`, DPR-aware hairlines, root-Navigator Finance sheet/dialog/route/snackbar wrappers (`finance_modal_theme.dart`), conditional Finance date-picker scoping (`pickCalendarDate`), and `finance_accounts_tab.dart` semantic-color lookup fixes without altering global `DaywellTheme` or any non-Finance screen ([`stage-1-4-finance-theme-report.md`](./stage-1-4-finance-theme-report.md)). |
| **1.5** | **Retained as Infrastructure Only (Semantic Icons & Sizes)** | `Code Implemented (Node verified; Flutter CI pending)` | Evaluated Material `Icons` vs. `cupertino_icons`, rejected `cupertino_icons` under `ADR-021` "No SF Symbols" & §5 dependency freeze, introduced `DaywellIcons` (`daywell_icons.dart`, re-exported via `shared_ui_widgets.dart`) covering all shell, core shared-widget, Finance shared-widget, and common Finance semantic icons, added justified `DaywellIconSize.compact = 18.0`, and added `daywell_icons_test.dart` without changing any screen UI, existing `Icons.*` call sites, or dependencies ([`stage-1-5-icon-approach-report.md`](./stage-1-5-icon-approach-report.md)). |
| **1.6** | **Retained as Infrastructure & Governance Only (No Visual Changes)** | `Code Implemented (Node verified; Flutter CI pending)` | Added empty `flutter.iosMigrated` (`[]`) and `flutter.iosMigratedExemptions` (`{}`) to `scripts/ui_consistency_allowlist.json`, extended `scripts/check_ui_consistency.mjs` to reject `ListTile`, `AlertDialog`, `ElevatedButton`, `FilledButton`, `showModalBottomSheet`, `Colors.*`, and `Color(0x...)` inside listed `iosMigrated` files with clear remediation and strict reason validation, added governance tests in `scripts/tests/ui_consistency_governance.test.mjs`, and updated `docs/architecture/ui-design-system.md` ([`stage-1-6-consistency-report.md`](./stage-1-6-consistency-report.md)). |
| **1.7** | **Retained (Original Conditional Dependency Gate)** | `Evaluated & Pinned (Static verified; Flutter CI & APK size pending)` | Evaluated `flutter_slidable` and `pull_down_button` ([`stage-1-7-dependency-report.md`](./stage-1-7-dependency-report.md)): pinned **`flutter_slidable: 4.0.3`** exact in `flutter_app/pubspec.yaml` (MIT license, zero external transitive deps, `sdk >=3.6.0 <4.0.0`, `flutter >=3.27.0` compatible with CI `3.32.8`; `5.x` incompatible) and added MIT notice to `THIRD_PARTY_NOTICES.md`; **`pull_down_button` not added** (officially `Discontinued` on `pub.dev` and defaults to `'SF Pro'` / `CupertinoIcons.checkmark` — built-in Flutter `MenuAnchor`/`PopupMenuButton` deferred to Stage 3). `pubspec.lock`, `flutter pub get`, `flutter analyze`, `flutter test`, and release APK size delta remain CI-pending. |

### Stage 2 — Shell and Navigation

| Sub-Stage | Pilot Disposition | Status | Scope & Execution Notes |
| :---: | :--- | :---: | :--- |
| **2.1** | **Deferred** | `Deferred` | Global system-bar restyling (status bar / Android navigation bar across the whole app) is **deferred** until expansion approval. |
| **2.2** | **Deferred** | `Deferred` | Global bottom tab bar / `DaywellAdaptiveScaffold` (`NavigationBar` / `NavigationRail`) migration is **deferred** until expansion approval. |
| **2.3** | **Adapted to Finance** | `Planned` | Pilot iOS-inspired navigation-bar chrome and header/sidebar ergonomics strictly inside **Finance** (`FinanceView`, `FinanceWorkspaceNavPanel`, `FinanceNavigation`, and Finance destination headers), preserving `>=840dp` sidebar / `<840dp` drawer and Android `PopScope` back handling. |
| **2.4** | **Deferred** | `Deferred` | Global route transition changes across the shell/navigator are **deferred** until expansion approval. |
| **2.5** | **Adapted to Finance** | `Planned` | Pilot classic iOS 15–18 sheet presentation strictly for **Finance sheets and modals** (`FinanceComposerSheet`, `FinanceTransactionDetailSheet`, `FinanceSmsDraftsSheet`, `PeopleBalancesSheets`, Finance setup/filter/info modals) while preserving Android back dismissal and dirty-edit confirmations. |

### Stage 3 — Shared Components (Additive Coexistence)

| Sub-Stage | Pilot Disposition | Status | Scope & Execution Notes |
| :---: | :--- | :---: | :--- |
| **3.1–3.8** | **Retained as Additive Components** | `Planned` | Introduce new iOS-inspired shared components (grouped list sections, hairline cards, action buttons, segmented/pull-down menus, swipe-action rows, sheet headers, banners/badges, search/filter inputs) **additively** alongside existing `Daywell*` primitives in `flutter_app/lib/ui/widgets/`. Existing `Daywell*` primitives MUST keep their current contracts, symbol names (`npm run check-ui`), and visual rendering for all non-Finance modules. **Finance explicitly adopts** the new additive components. |

### Stage 4 — Finance (Main Pilot Implementation Stage)

| Sub-Stage | Pilot Disposition | Status | Scope & Execution Notes |
| :---: | :--- | :---: | :--- |
| **4.1–4.12** | **Retained in Full (Main Pilot Stage)** | `Planned` | Execute all original Finance UI migration prompts (`4.1–4.12`) across Finance Overview, Transactions, Unified Transaction Rows & Detail, Accounts, Reports, Plan/Budgets/Recurring, More/Settings, Setup Wizard, SMS Drafts & Splits, Composer, People & Balances, and Finance Workspace Shell/Responsive layouts—with **zero changes** to `ADR-003` accounting invariants, ETB currency isolation, double-entry postings, integer minor units, void/supersede audit history, or `AppDatabase` schema `v18`. |

### Stages 5–8 — Non-Finance Modules (Deferred)

| Stage | Module Scope | Pilot Disposition | Status |
| :---: | :--- | :--- | :---: |
| **Stage 5** | Tasks (`TasksView`, `MyDayPlanningView`, reminders/recurrence) | **Deferred** until phone review & explicit owner approval | `Deferred` |
| **Stage 6** | Projects (`ProjectsWorkspaceScreen`, `ProjectDetailScreen`, project forms/blocks) | **Deferred** until phone review & explicit owner approval | `Deferred` |
| **Stage 7** | Notes (`NotesView`, `NotesWorkspaceNavPanel`, `DaywellAppFlowyNoteEditor`, toolbar) | **Deferred** until phone review & explicit owner approval | `Deferred` |
| **Stage 8** | Dashboard (`Today`), Daily Rhythm, Calendar, Inbox/Quick Capture, and Settings (`More`, `NotificationsSettings`, `Backup`) | **Deferred** until phone review & explicit owner approval | `Deferred` |

### Stages 9–11 — Finance-Scoped Polish, Accessibility, Verification & Release

| Stage | Pilot Adaptation | Status | Scope & Execution Notes |
| :---: | :--- | :---: | :--- |
| **Stage 9** | **Finance & Finance-Used Shared Infrastructure Only** | `Planned` | Motion, gestures (e.g., swipe actions, sheet drag, scroll physics), and subtle Android haptics scoped strictly to Finance and Finance-used additive shared components. No global transition/shell gesture rewrites. |
| **Stage 10** | **Finance & Finance-Used Shared Infrastructure Only** | `Planned` | Accessibility (`>=48dp` touch targets, TalkBack semantics, text-scale resilience, Latin + Amharic/Ethiopic legibility) and dark-mode contrast/surface verification scoped strictly to Finance and its additive primitives. |
| **Stage 11** | **Finance-Scoped Regression, APK Build & Pilot Release** | `Planned` | Run `npm run lint`, Finance + shell + migration + widget test suites in CI, performance/jank checks on Finance lists/sheets, and build the signed/installable Android APK for the owner phone review. **Do NOT claim whole-app UI migration completion.** |

---

## 4. Mandatory Isolation Requirements & Safeguards

Every pilot stage (`Stages 0.2–4` and `Stages 9–11`) MUST enforce all eight non-negotiable safeguards:

1. **Non-Finance Visual Preservation:** Existing non-Finance screens (`DashboardView`, `TasksView`, `ProjectsWorkspaceScreen`, `ProjectDetailScreen`, `NotesView`, `CalendarView`, `DailyRhythm*`, `QuickCaptureDialog`, `MoreView`, `NotificationsSettingsScreen`, `BackupView`) MUST retain their current visual appearance throughout the pilot.
2. **No Unintentional Global `ThemeData` Restyling:** Global `DaywellTheme` / `DaywellComponentThemes` properties consumed by non-Finance screens MUST NOT be altered in ways that restyle other modules (`CardTheme`, `NavigationBarTheme`, `AppBarTheme`, `ListTileTheme`, `ElevatedButtonTheme`, `BottomSheetTheme`, etc.).
3. **Additive Component Coexistence:** New iOS-inspired shared components MUST coexist additively with existing `Daywell*` widgets in `flutter_app/lib/ui/widgets/`. Existing `Daywell*` symbols and default styling remain intact (`npm run check-ui` passes with `0 Color(0x...)` and `0 Colors.*`).
4. **Explicit Finance-Scoped Adoption:** Finance screens and sheets explicitly opt into Finance-scoped theme extensions/wrappers and additive iOS-inspired components rather than relying on implicit app-wide visual overrides.
5. **Android System Behavior Intact:** Root `PopScope` + `DaywellShellController` priority back unwinding, Android runtime permissions (`POST_NOTIFICATIONS`, `READ_SMS`/`RECEIVE_SMS`), 6 notification channels + `UTC+3` quiet hours, `share_plus` exports, inbound share intents, and SAF document pickers remain completely intact.
6. **Finance Domain, ETB & Schema v18 Invariants Intact:** Integer minor units (`1 ETB = 100 cents`), balanced double-entry `JournalEntry` postings, Stage 2.2 strict ETB currency isolation, immutable void/supersede chains, safe deletion/archive guards, `.daywell` v2 SHA-256 backups, and Drift SQLite `schemaVersion => 18` remain completely unchanged.
7. **Dependency Freeze Preserved:** No packages may be added beyond the conditional Stage 1.7 approval of `pull_down_button` and `flutter_slidable` (and neither is added prior to passing Stage 1.7 gates).
8. **No Global Shell Migration Without Separate Approval:** Global `DaywellAdaptiveScaffold` bottom bar / rail, global system bars (`2.1`), and global route transitions (`2.4`) MUST NOT be migrated without separate explicit owner approval after the Finance phone review.

---

## 5. Post-Implementation Phone Review & Expansion Gate

Completion of Pilot Stage 11 does **not** authorize Stage 5 or any non-Finance UI change. Moving beyond Finance requires passing all six steps of this mandatory expansion gate:

1. **Build & Install Android APK:** Produce the installable Android APK containing the completed Finance-only pilot and install it on the owner's actual Android phone.
2. **Real-Device Phone Testing:** Test live Finance workflows on the physical device alongside existing unchanged non-Finance tabs/workflows to verify clean isolation.
3. **Structured Evaluation:** Evaluate and document findings across:
   - **Readability & Visual Hierarchy** (ETB tabular figures, grouped surfaces, typography legibility in Latin & Amharic/Ethiopic)
   - **Navigation** (Finance workspace sidebar/drawer, header controls, Android system back behavior)
   - **Gestures & Interactions** (swipe actions, pull-down menus, modal sheet drag/dismissal)
   - **Accessibility** (`>=48dp` targets, system font scaling, contrast)
   - **Dark Mode** (emerald/forest-charcoal contrast, semantic income/expense/transfer clarity, hairline borders)
   - **Performance** (scroll smoothness, sheet open/close latency, APK size)
4. **Record Owner Feedback:** Capture the owner's explicit qualitative and functional feedback from the real-phone session.
5. **Deliver Expansion Recommendation:** Provide a clear engineering recommendation on whether to expand to `Stages 5–8` and the global shell (`2.1`, `2.2`, `2.4`), keep Finance-only, or refine Finance first.
6. **Wait for Explicit Owner Approval:** **STOP.** Do **not** automatically begin Stage 5 or migrate any other module (`Tasks`, `Projects`, `Notes`, `Dashboard`, `Daily Rhythm`, `Calendar`, `Inbox`, `Settings`) or global shell chrome until the owner gives explicit written approval to expand.
