# Daywell — UI & Design System

> **Status Legend:** `Implemented` | `Partially implemented` | `Planned` | `Deprecated` | `Unverified`  
> Every UI specification, token discrepancy, asset status, and platform rule in this document is verified against live repository source as of the Permanent UI Consistency & Cross-Platform Design Governance stage.

---

## 1. Mandatory 5-Level UI Source-of-Truth Hierarchy

Per Rule 2.4 of [the Project Constitution](../../PROJECT_CONSTITUTION.md) and [ADR-005](./decisions/ADR-005-canonical-ui-authority-and-parity.md), whenever visual specifications, design mockups, component behaviors, or platform implementations conflict across Flutter Android and Google AI Studio Web Preview, resolution follows this strict top-down authority order:

| Priority | Source Layer | Repository Artifacts |
| :---: | :--- | :--- |
| **1** | **Approved Daywell Product & Visual Design Decisions** | [PROJECT_CONSTITUTION.md](../../PROJECT_CONSTITUTION.md), accepted UI ADRs in `/docs/architecture/decisions/` |
| **2** | **Canonical Shared Design Tokens & Design-System Contracts** | [`shared_foundation/design_tokens.json`](../../shared_foundation/design_tokens.json), generated [`SharedDesignTokens`](../../flutter_app/lib/core/shared_foundation.dart), [`SHARED_DESIGN_TOKENS`](../../src/domain/sharedFoundation.ts), and [`daywellTokens.css`](../../src/styles/daywellTokens.css) |
| **3** | **Approved Screen Specifications & Visual Design Assets / Mockups** | `/design_assets/` screen folders (`01`–`05`, `07`–`09`, `14`), `/design_assets/Daywell · Exact SVG icon assets.svg`, `/design_assets/asset_*.svg` |
| **4** | **Shared UI Component Specifications & Interaction Contracts** | This document (`ui-design-system.md`), `flutter_app/lib/ui/widgets/shared_ui_widgets.dart`, `src/components/ui/index.ts`, and validation/state contracts |
| **5** | **Platform-Specific Implementations** | Flutter Android UI (`flutter_app/lib/ui/` & `core/theme/`), Google AI Studio Web Preview (`src/App.tsx`, `src/index.css`, `src/components/`) |

### Conflict Transparency Rule
If an artifact at a lower or parallel level contradicts a higher canonical level (for example, legacy Flutter `Colors.*` in untouched screens or a static asset mockup vs. Finance v7 double-entry workflows), contributors MUST document the conflict explicitly and enforce the higher canonical authority rather than silently choosing one or drifting further.

---

## 2. Canonical Design Tokens (`design_tokens.json` v1.1.0)

**Status:** **Implemented** canonically in JSON & generated Dart / TypeScript / CSS (`src/styles/daywellTokens.css`); **Implemented** across `DaywellTheme` (Flutter) and Web Preview (`src/index.css`, `src/App.tsx`, `src/components/` — `0` unallowlisted hex literals). In Flutter UI, `MoreView`, `NotificationsSettingsScreen` (Stage N1), `DashboardView`, `BackupView` (Stage 6A, `maxCount: 0`), `NotesView`, `TasksView`, `DailyRhythmDashboardCard`, and `QuickCaptureDialog` have `0` literals; only `finance_overview_tab.dart` retains a single bounded `Colors.*` entry (`maxCount: 1`) tracked in [`scripts/ui_consistency_allowlist.json`](../../scripts/ui_consistency_allowlist.json).

### 2.1 Color System (`colors`)

| Group | Token | Hex Value | Intended Semantic Role |
| :--- | :--- | :--- | :--- |
| **Primary** | `emerald` | `#1B4D3E` | Primary brand accent (Light Mode) |
| | `emeraldDark` | `#153E32` | Pressed / deep brand accent |
| | `emeraldLight` | `#245E4D` | Lighter emerald accent (used for dark brand CSS `--dw-primary-brand`) |
| | `darkMode` | `#81C784` | Primary interactive accent on Dark surfaces (`--dw-primary` in `.dark`) |
| | `onLight` / `onDark` | `#FFFFFF` / `#0E241C` | Foreground on primary surfaces |
| **Secondary** | `mint` / `mintDark` / `mintLight` | `#E0EFE8` / `#1D382E` / `#F0F7F4` | Tinted primary containers & active nav indicator fills |
| | `onLight` / `onDark` | `#1B4D3E` / `#81C784` | Foreground on secondary containers |
| **Surface (Light)** | `canvasLight` / `subtleLight` / `cardLight` / `elevatedLight` | `#FAF9F5` / `#F2F0E8` / `#FFFFFF` / `#FFFFFF` | Warm cream canvas & crisp elevated card layering |
| **Surface (Dark)** | `canvasDark` / `subtleDark` / `cardDark` / `elevatedDark` | `#121816` / `#161E1B` / `#1A2320` / `#212C28` | Deep forest-charcoal surfaces |
| **Borders & Dividers** | `borderLight` / `borderDark` | `#E5E7EB` / `#2B3A34` | Hairline `1dp`/`1px` structural borders |
| | `dividerLight` / `dividerDark` | `#ECEAE3` / `#222E29` | Subtle horizontal/vertical separators |
| **Text** | `primaryLight` / `primaryDark` | `#111827` / `#F9FAFB` | High-contrast body & heading copy |
| | `secondaryLight` / `secondaryDark` | `#4B5563` / `#CBD5E1` | Secondary subtitles & captions |
| | `mutedLight` / `mutedDark` | `#6B7280` / `#9CA3AF` | Hints, uppercase eyebrows, inactive metadata |
| | `disabledLight` / `disabledDark` | `#9CA3AF` / `#5C6B64` | Disabled control labels & icons |
| **Semantic Finance & Status** | `income` | `#10B981` | Positive cashflow / income highlights (with Light & Dark containers) |
| | `expense` | `#EF4444` | Expense outflow highlights (with Light & Dark containers) |
| | `transfer` | `#0D9488` | Account transfers & tertiary accents (with Light & Dark containers) |
| | `success` / `error` / `warning` / `info` | `#15803D` / `#DC2626` / `#F59E0B` / `#3B82F6` | Feedback badges, banners, validation errors, Safe Harbor indicators |

### 2.2 Typography Scale (`typography`)

| Token | Size / Line Height | Weight | Letter Spacing | Family Role | Tabular Figures |
| :--- | :---: | :---: | :---: | :--- | :---: |
| `display` | `28 / 36` | `700` | `-0.5` | `serif` (`Newsreader, Georgia, serif`) | `false` |
| `heading` | `22 / 28` | `700` | `-0.3` | `serif` | `false` |
| `title` | `17 / 24` | `600` | `-0.1` | `sans` (`Inter, -apple-system, ...`) | `false` |
| `body` | `14 / 20` | `400` | `0` | `sans` | `false` |
| `bodyCompact` | `13 / 18` | `400` | `0` | `sans` | `false` |
| `label` | `12 / 16` | `600` | `0.2` | `sans` | `false` |
| `caption` | `11 / 14` | `500` | `0.2` | `sans` | `false` |
| `numericHero` | `32 / 38` | `700` | `-0.5` | `sans` | `true` (`tnum`) |
| `numericBody` | `15 / 20` | `600` | `0` | `sans` | `true` (`tnum`) |
| `mono` | `12 / 16` | `500` | `0` | `mono` (`JetBrains Mono, monospace`) | `true` (`tnum`) |

### 2.3 Spacing, Radii, Elevation & Breakpoints

- **Spacing (`dp` / `px`):** `xs = 4`, `sm = 8`, `compact = 12`, `md = 16`, `lg = 24`, `xl = 32`.
- **Corner Radii:** `sm = 8`, `md = 12`, `lg = 16`, `xl = 20`, `sheet = 24`, `full = 9999`.
- **Elevation:** `none = 0`, `low = 1`, `medium = 3`, `high = 6`.
- **Breakpoints:** `medium = 600`, `expanded = 840`, `maxContentWidth = 720`, `maxWideWidth = 1120`.

---

## 3. Flutter Android Theme Implementation

**Location:** `flutter_app/lib/core/theme/` (**Implemented**)

| Component | Symbol | Implementation Behavior |
| :--- | :--- | :--- |
| **Theme Entry Point** | `DaywellTheme` (`daywell_theme.dart`) | Material 3 (`useMaterial3: true`) `ThemeData.light` & `ThemeData.dark` driven 100% by `SharedDesignTokens`. Supports `ThemeMode.system` / `light` / `dark` via `DaywellThemeController`. |
| **Semantic Extension** | `DaywellSemanticColors` (`daywell_theme_extensions.dart`) | `ThemeExtension` carrying `income`, `expense`, `transfer`, `success`, `error`, `warning`, `info` (plus containers/foregrounds), `canvas`, `surfaceSubtle`, `card`, `elevated`, `border`, `divider`, and text hierarchy; accessed via `context.daywellColors`. |
| **Typography & Ethiopic Support** | `DaywellTypography` (`daywell_typography.dart`) | Maps `SharedTextStyleToken` with **zero bundled font files** to minimize APK footprint. Supplies fallback lists (`Roboto`, `Noto Sans`, `Noto Sans Ethiopic`, `Abyssinica SIL`, `Noto Serif Ethiopic`, `JetBrains Mono`) so Amharic/Ge'ez script renders cleanly on Android. Enforces `FontFeature.tabularFigures()` on numeric tokens. |
| **Component Themes** | `DaywellComponentThemes` (`daywell_component_themes.dart`) | Centralizes Material 3 defaults (`48dp` minimum touch targets, transparent `surfaceTintColor`, `1dp` outlined cards using `radiusLg`, pill-indicator `NavigationBar`, `radiusSheet` bottom sheets, floating snackbars). |

---

## 4. Shared UI Primitives, Composed Patterns & Navigation Shell

### 4.1 Flutter Shared Widget Library (`flutter_app/lib/ui/widgets/`)

**Status:** **Implemented** primitives and composed patterns re-exported via `shared_ui_widgets.dart`.

| Category | Primitives & Patterns | Responsibility |
| :--- | :--- | :--- |
| **Constants** | `DaywellIconSize` | Standard icon sizing tokens across widgets |
| **Buttons** | `DaywellButton` (`DaywellButtonVariant`: filled/primary, secondary, tonal, outlined, text, danger), `DaywellIconButton` | Accessible `48dp` touch-target buttons bound to theme |
| **Cards & Headers** | `DaywellCard`, `DaywellEmptyState`, `DaywellSectionHeader` | Elevated/outlined `radiusLg` cards, consistent empty states, section headings |
| **Feedback** | `DaywellStatusBadge`, `DaywellStatusBanner`, `DaywellStatusTone` | Semantic tone badges and alerts (`success`, `error`, `warning`, `info`, `income`, `expense`, `transfer`) |
| **Indicators** | `DaywellLoadingIndicator`, `DaywellProgressBar` | Canonical spinners and progress bars |
| **Inputs** | `DaywellTextField`, `DaywellSearchField`, `DaywellDropdownField` | Uniform filled inputs (`radiusMd`) with error/helper hierarchy |
| **Selection** | `daywell_selection_controls.dart` (`DaywellRadioTile`, etc.) | Canonical radio/checkbox selection controls |
| **Composed Patterns** | `DaywellContentState`, `DaywellSectionContainer`, `DaywellSearchFilterBar`, `DaywellConfirmationDialog`, `DaywellUnsavedChangesDialog` | Standardized loading/empty/error/ready switching, titled card containers, search + filter bars, destructive confirmations, and 3-way Save/Discard/Cancel unsaved-changes prompts |
| **Daily Rhythm Workflows (Stage C)** | `DailyFaithCheckInCard`, `DailyTaskReviewCard`, `DailyFinanceCloseCard` (`daily_rhythm_workflow_widgets.dart` ↔ `src/components/daily-rhythm/`) | Module-hosted Daily Rhythm check-in cards inside More, Tasks (`Today` & `My Day`), and Finance (`Transactions`) using `DaywellTheme` / `--dw-*` tokens and `Daywell*` primitives with zero raw hex or `Colors.*` literals |
| **Daily Rhythm Dashboard & Calendar (Stage D & Stage 2)** | `DailyRhythmDashboardCard`, `DailyRhythmCalendarCellMarker`, `DailyRhythmCalendarLegend`, `DailyRhythmCalendarDetailCard` (`daily_rhythm_dashboard_widgets.dart` ↔ `src/components/daily-rhythm/`) | Central Today Dashboard overview (`0–3` progress, next step CTA, unified Faith/Tasks/Finance grouped checklist, compact Streak & Freeze strip with expandable `Streak details` & freeze rules, provisional vs finalized callouts) and non-color-only Calendar month markers/legend + read-only date history inspection using `DaywellTheme` / `--dw-*` tokens and zero raw hex or `Colors.*` literals |
| **Quick Capture / Showcase** | `QuickCaptureDialog`, `daywell_theme_showcase.dart` | Input-first global Quick Capture dialog (defaulting to Inbox triage `'general'` with optional destination chips and zero raw hex or `Colors.*` literals) and internal design showcase |

### 4.2 Adaptive Shell Navigation (`flutter_app/lib/ui/shell/` & `more_view.dart`)

**Status:** **Code Implemented (`Unverified` locally on Flutter CI)**

- **`kDaywellPrimaryDestinations`** (`daywell_shell_routes.dart`): **Stage 1** streamlines primary navigation to 5 core destinations: `Today` (`today`), `Tasks` (`tasks`), `Calendar` (`calendar`), `Notes` (`notes`), and `Finance` (`finance`). `More & Settings` moves out of the primary bottom bar/rail into `DaywellSecondaryRoute.more`, alongside `DaywellSecondaryRoute.projects` (`ProjectsWorkspaceScreen`), `DaywellSecondaryRoute.backup` (`BackupView`), and Stage N1 `DaywellSecondaryRoute.notifications` (`NotificationsSettingsScreen`), coordinated as a deduplicated stack (`_secondaryRouteStack`) inside `DaywellShellController`.
- **`DaywellAdaptiveScaffold`** (`daywell_app_shell.dart`): Switches cleanly between a 5-destination bottom `NavigationBar` (`width < 600dp`) and a left `NavigationRail` (`width >= 600dp`, scrolling safely below `520dp` height) with a leading global `Quick Capture` action and trailing `Projects` and `More & Settings` workspace actions; all 5 primary screens (`DashboardView`, `TasksView`, `CalendarView`, `NotesView`, `FinanceView`) also expose global AppBar `Quick Capture` and `More & Settings` actions. Preserves visited tab state inside an `IndexedStack` at identical widget tree depth across layout transitions, scopes `HeroMode` to the active tab, and coordinates Android system back via root `PopScope` + `DaywellShellController` in strict priority order (open Navigator overlays/nested routes -> stacked secondary routes such as `NotificationsSettingsScreen -> MoreView` or `BackupView -> MoreView` -> registered module internal back handlers -> deduplicated main-tab history returning toward `Today` -> 2-second double-back-to-exit prompt at the `Today` root).
- **`ProjectsWorkspaceScreen`, `MoreView` (`more_view.dart`), `NotificationsSettingsScreen` (`notifications_settings_screen.dart`), & `BackupView` (`backup_view.dart`):** `Projects` is hosted both as a dedicated standalone workspace (`DaywellSecondaryRoute.projects` -> `ProjectsWorkspaceScreen`) and via convenient shortcut inside `Tasks`. In **Stage 6A**, `MoreView` organizes secondary destinations cleanly into **Workspaces** (`Projects` with live active count, `Inbox triage` with live waiting count), **Daily rhythm** (`DailyFaithCheckInCard`), **Backup & data** (dedicated `Backup & Restore` destination), **Recovery & archive** (4 direct per-module deep-links with live counts: `Notes Trash`, `Archived Tasks`, `Archived Projects` opening `ProjectsWorkspaceScreen` with `Archived` selected, and `Voided Finance Entries` opening `FinanceView > Transactions` with `Show Voided` ON, plus clear explanation that each module keeps its own recovery model), and **Settings** (`Appearance`, **Stage N1** `Notifications & reminders` opening `NotificationsSettingsScreen` with 5-state Android permission banner, rationale, direct OS settings redirect, 5 category switches, Ethiopia `UTC+3` quiet hours, `20:00` Finance reminder time, channel list, & `'Open Task Reminders'` link, `Finance & SMS settings` opening `FinanceView > More`, and `About Daywell`), omitting obsolete prototype tiles and redundant primary-tab duplicates. `BackupView` explains offline device storage, collapses detailed record counts & `Cross-device JSON exchange & technical details` by default, requires 2-step `.daywell` header inspection & explicit confirmation before overwriting device data, and renders 100% via `DaywellTheme` / `context.daywellColors` (`0` `Colors.*` literals). `NotificationsSettingsScreen` also renders 100% via `DaywellTheme` / `context.daywellColors` (`0` `Colors.*` literals).

### 4.3 Web Shared UI Primitives & CSS Token Layer (`src/styles/daywellTokens.css` & `src/components/ui/`)

**Status:** **Implemented**

- **CSS Custom Properties (`src/styles/daywellTokens.css`, generated by `npm run sync-foundation`):** Emits `:root` (Light) and `.dark` (Dark) `--dw-*` custom properties for primary, secondary, surface, border, divider, text hierarchy, and all 7 semantic roles + container/foreground pairs, spacing (`--dw-space-*`), corner radii (`--dw-radius-*`), breakpoints (`--dw-breakpoint-*`, `--dw-max-content-width`), and `.dw-type-*` typography utility classes. Imported by `src/index.css` (`@import "./styles/daywellTokens.css";`).
- **Web Shared Primitives & Patterns (`src/components/ui/index.ts`):** Symmetric React/TypeScript counterparts to `flutter_app/lib/ui/widgets/shared_ui_widgets.dart`, wired exclusively to `--dw-*` tokens and `SHARED_DESIGN_TOKENS`:
  - `DaywellButton`, `DaywellIconButton` (`DaywellButton.tsx`)
  - `DaywellCard` (`DaywellCard.tsx`)
  - `DaywellSectionHeader`, `DaywellEmptyState` (`DaywellSectionHeader.tsx`)
  - `DaywellStatusTone`, `DaywellStatusBadge`, `DaywellStatusBanner`, `DaywellLoadingIndicator`, `DaywellProgressBar` (`DaywellStatus.tsx`)
  - `DaywellTextField`, `DaywellSearchField`, `DaywellSelectField` (`DaywellInputs.tsx`)
  - `DaywellSectionContainer`, `DaywellContentState`, `DaywellConfirmationDialog`, `DeprecatedPrototypeBanner` (`DaywellPatterns.tsx`)
- **Stage 1 & Stage 6A Responsive App Shell, Navigation Rail, More Hub & Backup (`src/App.tsx`, `src/components/DaywellNotesModule.tsx`, & `src/components/projects/`):** `App.tsx` enforces a single navigation source of truth (`activeScreen`, removing the competing `currentTab` state and fixing `popstate` listeners via refs) around the 5 primary destinations (`Today`, `Tasks`, `Calendar`, `Notes`, `Finance`). In `Desktop` mode (default on viewports `>= 840px` / `breakpoints.expanded`, `max-w-[1120px]` matching `breakpoints.maxWideWidth` without phone chrome), a persistent Left Workspace Navigation Rail provides global `Quick Capture`, the 5 primary destinations, and dedicated secondary access to `Projects` (`'projects_workspace'`) and `More & Settings` (`'more'`); in compact/`Phone` (`390px`) and `Design Match` modes, a compact shell bar (`Projects`, `Capture`, `More & Settings`) pairs with a 5-destination `grid-cols-5` bottom bar. `ProjectsWorkspaceView` runs both in standalone `'projects_workspace'` and as a shortcut-linked `Tasks` tab. Under **Stage 6A**, `More & Settings` surfaces **Workspaces** (`Projects`, `Inbox triage`), **Daily rhythm** (`DailyFaithCheckInCard`), **Backup & data** (`Backup & Restore`), **Recovery & archive** (4 direct per-module deep-links with live counts: `Notes Trash`, `Archived Tasks`, `Archived Projects` via `requestedFilter: 'archived'`, and `Voided Finance Entries` via `requestedShowVoidedNonce`, plus per-module recovery explanation), and **Settings** (inline `System`/`Light`/`Dark` Appearance switcher, `Notifications & reminders`, `Finance & SMS settings`, and collapsible `About Daywell & setup` gating `Run Starter Setup` behind a `DaywellConfirmationDialog`); the Web Backup screen pairs plain-language local-storage explanation with 2-step pre-restore inspection (`SharedStateBridge.inspectSnapshotPreview`) and collapsed-by-default technical details & JSON copy/paste tools. Starting in **Stage N3.3**, Notes (`DaywellNotesModule` on Web and `NotesView` on Flutter) uses `breakpoints.expanded` (`840px` / `840dp`) to render a two-column master-detail workspace on wide screens (`720px` max editor pane) while keeping single-pane navigation in narrow viewports and compact preview frames (`layoutMode="compact"`).
- **Static Mockup Deprecation Discipline:** Non-live prototype routes (`goals`, `relationships`, `priorities`, `tools`, `history`) are removed from normal Stage 1 navigation menus/selectors in `src/App.tsx`; when rendered directly, they and the `Sync & backup` Sync/Telegram preview cards remain rendered in canonical `--dw-*` tokens and explicitly tagged via `<DeprecatedPrototypeBanner />` / `<DaywellStatusBadge tone="warning" label="Deprecated Prototype" />`. Legacy `projects`/`project_detail` routes redirect cleanly into standalone `'projects_workspace'`, and legacy `Today` sample cards remain replaced by live `DailyRhythmDashboardCard`.

---

## 5. Visual Design Assets & Iconography (`/design_assets/`)

**Status:** **Implemented as reference assets only**; **Not bundled** in Flutter runtime (`flutter_app/pubspec.yaml` declares only `uses-material-design: true`).

| Asset Type | Verified Inventory | Notes |
| :--- | :--- | :--- |
| **Screen Reference PNGs** | **9 screen folders** (`01 · Today `, `02 · Tasks `, `03 · Projects `, `04 · Project detail `, `05 · Goals `, `07 · Finance `, `08 · Relationships `, `09 · Priorities `, `14 · Quick capture `) — Light & Dark mode pairs | Notice numeric gaps (`06`, `10`, `11`, `12`, `13` folders do not exist in `/design_assets/`). |
| **SVG Icon Library** | `Daywell · Exact SVG icon assets.svg` + `193` extracted Lucide-style SVG files (`asset_001__signal.svg` through `asset_193__hard-drive.svg`) | Used conceptually alongside `lucide-react` in Web Preview and Material rounded/outlined `Icons.*` in Flutter. |

---

## 6. Documented UI Conflicts, Discrepancies & Drift

Per the **Conflict Transparency Rule**, all historical and remaining UI discrepancies are explicitly recorded here:

| # | Conflict / Drift | Source A | Source B | Status / Handling |
| :---: | :--- | :--- | :--- | :--- |
| **1** | **Web Preview token consumption & hex drift** | Historically `src/App.tsx` & `src/index.css` ignored `SHARED_DESIGN_TOKENS` and hardcoded non-token hex colors (`#18221E`, `#F2F1EC`, `#0C100E`, `#2563EB`). | `design_tokens.json` (`--dw-*` CSS vars via `src/styles/daywellTokens.css` + `src/components/ui/`). | **Implemented (Resolved)** — `src/App.tsx`, `src/index.css`, and `src/components/` now consume `--dw-*` / `SHARED_DESIGN_TOKENS` exclusively with **`0` hardcoded hex literals**, enforced by `npm run check-ui`. |
| **2** | **Web Preview header pill & static mockup clarity** | Historically `src/App.tsx` displayed a `"Figma Approved UI"` pill, `"14 Designed Screens..."`, and unlabeled static sample screens/cards. | Canonical hierarchy (Constitution §2.4 / `ADR-005`) + `/design_assets/` inventory (`9` folders). | **Implemented (Resolved)** — Header uses `<DaywellStatusBadge label="Canonical Design System" />`; Stage 1 routes standalone `'projects_workspace'` (redirecting legacy `projects`/`project_detail`) and hides `goals`, `relationships`, `priorities`, `tools`, `history` from normal navigation menus while preserving their explicitly badged **Deprecated Prototype** renders alongside Sync/Telegram cards on `Sync & backup`; `Today` sample cards remain replaced by `DailyRhythmDashboardCard`. |
| **3** | **Design Asset `07 · Finance` vs. Finance v7 Architecture & UI Redesign Stage 4** | `/design_assets/07 · Finance ` shows an earlier simplified finance layout. | Approved Finance v7 workflow structure (`Overview`, `Transactions`, `Accounts`, `Reports`, `More` + `FinancePlanTab` + `FinanceSetupWizard` + `FinanceComposerSheet`) is **Implemented** on Web Preview and **Code Implemented (`Unverified` locally pending CI)** on Flutter under **UI Redesign Stage 4: Finance**, decluttering everyday navigation into 5 focused tabs while keeping all double-entry ledger math, Safe Harbor breakdown/prepaid credit, and Planning/Advanced tools intact. | **Level 1 / approved Finance v7 decisions supersede** the pre-v7 mockup per Rule 2.4 Hierarchy Level 1 > Level 3. |
| **4** | **Flutter `MoreView`, `BackupView`, `NotesView`, `TasksView`, `Finance` & `QuickCaptureDialog` vs. Remaining Legacy `Colors.*` File** | Historically `more_view.dart`, `backup_view.dart`, `notes_view.dart`, `tasks_view.dart`, `finance_overview_tab.dart`, and `quick_capture_dialog.dart` used Material `Colors.*` and inline literals. | `DaywellTheme`, `DaywellTypography`, `context.daywellColors`, and `shared_ui_widgets.dart`. | **MoreView, BackupView (Stage 6A), Notes (Stages N3.1–N3.3, N6B.2, N6C.1, N6.2, & N7.1), TasksView (UI Redesign Stage 3), Finance (UI Redesign Stage 4 except 1 allowlisted `Colors.teal` in `finance_overview_tab.dart`), Projects, DailyRhythmDashboardCard & QuickCaptureDialog (Stage 2) Tokenized (`Unverified` locally on Flutter CI)** — `more_view.dart`, `dashboard_view.dart`, `backup_view.dart` (`maxCount: 0` in `scripts/ui_consistency_allowlist.json`), `notes_view.dart`, `tasks_view.dart`, `appflowy_markdown_codec.dart`, `daywell_appflowy_note_editor.dart`, `daywell_notes_formatting_toolbar.dart`, `quick_capture_dialog.dart`, `daily_rhythm_dashboard_widgets.dart`, `finance_view.dart`, `finance_accounts_tab.dart`, `finance_more_tab.dart`, `projects_workspace_screen.dart`, and `flutter_app/lib/ui/screens/projects/*.dart` have **`0` `Colors.*` and `0` `Color(0x...)` literals** (`src/App.tsx`, `src/components/*` have `0` hardcoded hex literals; legacy `note_markdown_preview.dart` was retired in Stage N6.2). Only `finance_overview_tab.dart` (`maxCount: 1`) remains in `rawColorsAllowlist`. |
| **5** | **Flutter Calendar UI vs. Web Calendar Module (incl. Stage 5A Calendar UI Simplification)** | Historically `flutter_app/lib/ui/shell/calendar_placeholder_view.dart` rendered a `Calendar workspace coming soon` placeholder. Stage 4, **Stage 3B**, & **Stage 5A** provide interactive `CalendarView` (`flutter_app/lib/ui/screens/calendar_view.dart`) in `MainDaywellScreen` with a single compact header (replacing heavy hero/jump banners), `Month`/`Week`/`Day`/`Agenda` views, `Gregorian`/`Ethiopian` primary calendar switcher (Pagume 5d/6d grid), Month/Year Jump dialog, `Selected Day Schedule` prioritized above `DailyRhythmCalendarDetailCard`, compact hairline `'Free'` rows for quiet unselected Week days, lighter hairline Agenda 30-day bar, and `"More details (Multi-day, Notes)"` progressive disclosure in Event modals consuming `DaywellTheme` / `context.daywellColors` / `SharedDesignTokens` / `shared_ui_widgets.dart` with **`0` `Colors.*` and `0` `Color(0x...)` literals**. | `src/components/DaywellCalendarModule.tsx` renders symmetric `Month`/`Week`/`Day`/`Agenda` views, `Gregorian`/`Ethiopian` 13-month grid switcher, single compact header, `Selected Day Schedule` above streamlined hairline `DailyRhythmCalendarDetailCard`, compact `'Free'` Week rows, hairline Agenda strip, progressive `"More details"` event modal disclosure, event CRUD, and symmetric `projectTasksForDateRange` task overlays with `0` hardcoded hex literals. | **Stage 4, Stage 3B & Stage 5A Implemented on Web (Node-verified); Code Implemented (`Unverified` locally pending CI) on Flutter** — Flutter `CalendarView` widget/analysis checks await CI alongside [Cross-Platform Parity](./cross-platform-parity.md) & [ADR-006](./decisions/ADR-006-unresolved-cross-platform-parity-and-sync.md). |
| **6** | **Flutter `Font` asset strategy vs. Web system CSS stack** | `design_tokens.json` specifies `Newsreader`, `Inter`, `JetBrains Mono`. | Flutter omits font files (`DaywellTypography` falls back to system Roboto/Noto/Ethiopic to keep APK compact); Web `src/index.css` uses the canonical `--dw-font-*` tokens with system font fallbacks (`Inter, -apple-system...`). | **Intentional adaptation** on Android (APK size) — typography *roles, sizes, weights, and tabular figures* remain governed by `design_tokens.json`. |
| **7** | **Stage F4 Finance Reports & Portability Delivery Surface** | Web `FinanceReportsTab.tsx` triggers browser `Blob` downloads for `.zip`, `.xlsx`, `.csv`, `.sql`, and `.json` files alongside `<input type="file">` import. | Flutter `FinanceReportsTab` (`finance_reports_tab.dart`) uses `share_plus` for 13 UTF-8 BOM CSV files & 13-table `.sql` script plus copy/paste dialogs for Finance-only JSON portability (no `file_picker` dependency added). | **Intentional platform adaptation** — both surfaces consume `DaywellButton`/`DaywellCard`/`DaywellStatusBanner`/`DaywellStatusBadge` and `--dw-*` / `DaywellTheme` semantic tokens with zero hardcoded hexes or new `Colors.*` literals. |
| **8** | **Stage 5–6, UI Redesign Stage 4, & Stage SMS-UX-B Finance SMS Drafts Review Surface** | Web `FinanceSmsDraftsModal.tsx` renders SMS import/review inside a responsive dialog launched via standardized `SMS Drafts` entry points (`FinanceOverviewTab`, `FinanceTransactionsTab`, `FinanceAccountsTab`, and top-level `FinanceMoreTab` card). | Flutter `FinanceSmsDraftsSheet` (`finance_sms_drafts_sheet.dart`) renders inside a modal bottom sheet launched via standardized `SMS Drafts` entry points (`FinanceOverviewTab`, `FinanceTransactionsTab`, `FinanceAccountsTab`, and top-level `FinanceMoreTab` card), consuming `DaywellTheme`, `context.daywellColors`, and `shared_ui_widgets.dart` with **`0` `Colors.*` and `0` `Color(0x...)` literals**. | **Implemented** on Web (Node-verified) / **Code Implemented (`Unverified` locally pending CI)** on Flutter — **Stage SMS-UX-B** reorganizes drafts into 4 clear tabs (`Inbox`, `Notices`, `Approved`, `Ignored`) with secondary collapsible `Import SMS` / Android scanning panels, prioritizes scannable headline/amount/fee/account info with severity levels (`Ready`, `Needs attention`, `Info`, `Duplicate / Pair`) without auto-expanding uncertain or estimated-date editors, enforces explicit unmatched account selection (never silently choosing the first account, clearing invalid transfer destinations on source change), groups verified 1-to-1 matched pending transfer pairs within 48h without auto-ignoring counterparts, provides buffered local-only `Cancel` / `Save` / `Save & Approve` editing, and supports reversible `Ignore` -> immediate `Undo` + `Ignored` `Restore to Inbox`. |
| **9** | **Stage 5B Continuous Notes Reading & Editing Surface + Stage N6C.1–N6.3 / N7.1 Flutter Unified `AppFlowyEditor` & Editorial UI Redesign + Stages 3E.1–3E.3.3.1 Workspace, Nested Folder Navigation, Quick Actions, Folder Rename & Move Folder** | Replaced legacy manual `Write` / `Preview` mode tabs across `src/components/DaywellNotesModule.tsx` and `flutter_app/lib/ui/screens/notes_view.dart`; **Stage N6.2** unified Flutter reading and editing around `DaywellAppFlowyNoteEditor` (`AppFlowyEditor` 6.2.0 `editable: false` vs `editable: true`) and retired Flutter's separate `NoteMarkdownPreview`; **Stage N6.3** completed practical Flutter document editing parity; **Stage N7.1** redesigns Flutter's surrounding chrome, typography (`SharedDesignTokens.typeDisplay` title, `1.55` editorial body line-height, aligned 20px reading gutters), list cards, open paper empty reading canvas, and sticky mobile-first `DaywellNotesFormattingToolbar` (10 everyday primary actions, 4 group dividers, consolidated smart `'Link note'` action, and expandable labeled `'More formatting'` drawer + slim contextual/table strips); **Stages 3E.1–3E.3.3.1** add `NotesWorkspaceNavPanel` inside Flutter `NotesView` (mobile `Drawer` <600dp, inline collapsible 248dp sidebar >=600dp) with Quick Access (`All Notes`, `Favorites`, `Recently Opened`), interactive multi-level nested folder expand/collapse (`NotesModuleState.visibleFlattenedFolders`, `expandedFolderIds`, independent `>=48dp` chevron expand/collapse with `AnimatedRotation`, depth guide lines), root-folder creation (`New Folder` icon action in `FOLDERS` header), compact per-folder quick actions (`New Note Here`, `New Subfolder`, plus `Rename Folder` and `Move Folder` on non-protected custom folders via bottom sheet on mobile/drawer and `PopupMenuButton` on wide layouts; folder delete remains a future substage), prepopulated rename dialog with inline validation (trimmed non-empty names, reserved root view names, per-parent case-insensitive sibling uniqueness, unchanged-name no-op, missing/system-folder protections, and double-submit prevention), `_NestedFolderMoveDialog` destination picker (`Root level` + indented eligible folders with breadcrumb context and `'Current'` / `Current location:` indicators, excluding the moved folder and all descendants via `NoteFolderTree.getDescendantIds` and omitting create/rename controls inside the picker) with cycle protection, sibling-name conflict validation, destination-ancestor auto-expansion, live nested breadcrumb updates, and preservation of stable IDs, `sortOrder`, child folders, assigned notes (active/archived/trashed), and open unsaved editors consuming `DaywellTheme` / `context.daywellColors` / `SharedDesignTokens` with `0` `Colors.*` or `Color(0x...)` literals. | Opening a non-empty note enters calm reading layout (Web `NoteMarkdownPreview` + clickable checklists/`[[internal links]]`; Flutter unified read-only `DaywellAppFlowyNoteEditor` with read-mode checklists, archived/trashed/missing-aware `[[internal links]]`, sanitized external links, unsupported-block fallback UI, and calm unboxed empty canvas), while new/blank drafts open directly editable. Tapping body text or `'Edit text'` reveals contextual formatting & inline editing (`Escape` / `'Finish editing'`, hardware editing shortcuts, scroll preservation, `600ms` debounced autosave, collapsible `'Filters'` & `'Organize & link'` panels, `0` hardcoded hexes / `Colors.*`). | **Implemented** on Web (Node-verified, Web Notes unchanged in N6.3–N7.1 & 3E.1–3E.3.3.1) / **Code Implemented (`Unverified` locally pending CI)** on Flutter (Stages N6C.1, N6.2, N6.3, **N7.1**, & **3E.1–3E.3.3.1**). |
| **10** | **Stage 6A Backup, Settings & Recovery UI Simplification** | Simplified `More & Settings` & `Backup & Restore` UI across Web (`src/App.tsx`, `ProjectsWorkspaceView.tsx`, `FinanceTransactionsTab.tsx`) and Flutter (`more_view.dart`, `backup_view.dart`, `projects_workspace_tab.dart`, `finance_transactions_tab.dart`, `main.dart`). | Web exports/inspects canonical JSON snapshots (`SharedStateBridge.inspectSnapshotPreview` 2-step summary + overwrite confirmation, collapsed JSON text & prototype Sync/Telegram cards); Flutter exports/inspects encrypted `.daywell` archives (`BackupView` pre-restore inspection, collapsed record counts & cross-device JSON exchange, `0` `Colors.*`). Both expose 4 distinct `Recovery & archive` deep-links with live counts (`Notes Trash`, `Archived Tasks`, `Archived Projects`, `Voided Finance Entries`) and `Finance & SMS settings`. | **Implemented** on Web (Node-verified) & **Code Implemented (`Unverified` locally on Android device; host Flutter tests verified)** — preserves `.daywell`, `SharedStateBridge`, Drift SQLite v14, and per-module recovery semantics unchanged. |

---

## 7. Automated Enforcement & Future Module Inheritance

### 7.1 Automated UI Gate (`npm run check-ui`)
- **Script:** `scripts/check_ui_consistency.mjs` (chained into `npm run lint` and `.github/workflows/android.yml`), paired with [`scripts/ui_consistency_allowlist.json`](../../scripts/ui_consistency_allowlist.json) and unit tests in `src/domain/uiConsistencyGovernance.test.ts`.
- **Blocks CI on:**
  1. Token drift between `/shared_foundation/design_tokens.json`, `src/styles/daywellTokens.css`, `src/domain/sharedFoundation.ts`, and `flutter_app/lib/core/shared_foundation.dart` (or missing `@import "./styles/daywellTokens.css"` in `src/index.css`).
  2. Any unallowlisted `#RGB`/`#RRGGBB` hex literal in `src/App.tsx`, `src/index.css`, or `src/components/**/*.{ts,tsx}` (comment-aware scan; `web.files` allowlist is `[]`).
  3. Any raw `Color(0x...)` literal or unallowlisted/exceeding Material `Colors.*` usage in `flutter_app/lib/ui/**/*.dart`.
  4. Missing export/class parity across the 16 shared primitive families between `flutter_app/lib/ui/widgets/` and `src/components/ui/`.

### 7.2 New Module & UI Change Checklist
Every future module or UI modification MUST:
1. Read `PROJECT_CONSTITUTION.md` §2.4, `ADR-005`, `ui-design-system.md`, and `cross-platform-parity.md`, and inspect both `flutter_app/lib/ui/` and `src/` before editing.
2. Edit `/shared_foundation/design_tokens.json` first (and run `npm run sync-foundation`) if a shared token is missing—never add raw hexes or `Color(0x...)` in UI files.
3. Consume `DaywellTheme` / `DaywellTypography` / `context.daywellColors` / `shared_ui_widgets.dart` on Flutter and `--dw-*` / `.dw-type-*` / `src/components/ui/` on Web.
4. Keep loading, empty, error, confirmation, and validation patterns symmetric (`DaywellContentState`, `DaywellStatusBanner`, `DaywellConfirmationDialog`, `DaywellEmptyState`), preserve accessibility (`48dp`/`44px` touch targets, contrast >= 4.5:1, text scaling), and mark any unbacked mockup views `Deprecated Prototype`.
5. Evaluate impact on **both** Flutter Android and Web Preview, run `npm run check-ui`, `npm run lint`, and `npm test`, and update `ui-design-system.md` and `cross-platform-parity.md` **within the same stage**.
