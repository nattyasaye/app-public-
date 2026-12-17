# Stage 0.2 Audit — Application Shell and Shared UI Components (Finance-Only UI Pilot)

> **Date:** 17 December 2026  
> **Stage:** 0.2 — Shell and Shared-Widget Audit (Investigation & Documentation Only)  
> **Track Reference:** [`docs/ui-migration/finance-pilot-track.md`](./finance-pilot-track.md)  
> **Governing Proposal:** [`docs/architecture/decisions/ADR-021-ios-design-principles-ui-migration.md`](../architecture/decisions/ADR-021-ios-design-principles-ui-migration.md) (`Status: proposed` — Finance-only pilot execution scope approved by owner)  
> **Scope Guard:** Flutter Android (`flutter_app/`) only. Zero runtime code, test, token, schema, or dependency edits made in this stage.

---

## Legend: Evidence Discipline

Throughout this document, statements are explicitly distinguished as:
- **Confirmed Finding:** Directly verified in tracked source, config, test, or architecture files during this audit.
- **Assumption:** Bounded inference where runtime behavior or cross-file internals were not fully inspected or executed (e.g., Flutter/Android runtime unavailable in this Linux Node container).
- **Recommendation:** Proposed architectural or implementation approach for subsequent Finance pilot stages (`Stage 0.3`, `Stages 1–4`, `Stages 9–11`).

---

## 1. Audit Scope and Inspected Files

### 1.1 Objectives & Exclusions
Per Stage 0.2 and the adapted [`finance-pilot-track.md`](./finance-pilot-track.md), this audit establishes the baseline structure, ownership, callers, and isolation risks of Daywell's application shell, navigation, theming, and shared UI primitives **before** any Finance UI refactoring or iOS-inspired design token/component work begins.

**Explicitly excluded from deep audit in this stage:**
- Deep internal auditing of **Finance** screens and widgets (`flutter_app/lib/ui/screens/finance/**`, `flutter_app/lib/ui/widgets/finance/**` internals) — deferred to **Stage 0.3**. Inspected only at shell/cross-module integration boundaries (`FinanceView`, `FinanceComposerSheet.show`, `FinanceTransactionDetailSheet.show`, `finance_shared_widgets.dart` API surface).
- Detailed auditing of **Notes**, **Tasks**, **Projects**, **Dashboard**, **Daily Rhythm**, **Calendar**, **Inbox**, and **Settings** — deferred until explicit owner approval of post-pilot expansion.

### 1.2 Inspected Files

| Category | Inspected Files |
| :--- | :--- |
| **Governing & Architecture Docs** | `PROJECT_CONSTITUTION.md`, `docs/architecture/decisions/ADR-005-canonical-ui-authority-and-parity.md`, `docs/architecture/decisions/ADR-020-retire-web-preview-flutter-sole-app.md`, `docs/architecture/decisions/ADR-021-ios-design-principles-ui-migration.md` (`proposed`), `docs/architecture/decisions/README.md`, `docs/ui-migration/finance-pilot-track.md`, `docs/architecture/overview.md`, `docs/architecture/module-boundaries.md`, `docs/architecture/ui-design-system.md` |
| **Entry Point & App Shell** | `flutter_app/lib/main.dart`, `flutter_app/lib/ui/shell/daywell_app_shell.dart`, `flutter_app/lib/ui/shell/daywell_shell_routes.dart`, `flutter_app/lib/ui/shell/daywell_theme_controller.dart`, `flutter_app/lib/ui/shell/daywell_shell_status_view.dart`, `flutter_app/lib/ui/shell/calendar_placeholder_view.dart` |
| **Theme & Design System** | `flutter_app/lib/core/theme/daywell_theme.dart`, `flutter_app/lib/core/theme/daywell_component_themes.dart`, `flutter_app/lib/core/theme/daywell_theme_extensions.dart`, `flutter_app/lib/core/theme/daywell_typography.dart`, `flutter_app/pubspec.yaml` |
| **Shared UI Primitives & Patterns** | `flutter_app/lib/ui/widgets/shared_ui_widgets.dart`, `constants/daywell_icon_size.dart`, `buttons/daywell_button.dart`, `cards/daywell_card.dart`, `cards/daywell_empty_state.dart`, `cards/daywell_section_header.dart`, `feedback/daywell_status_tone.dart`, `feedback/daywell_status_badge.dart`, `feedback/daywell_status_banner.dart`, `indicators/daywell_loading_indicator.dart`, `indicators/daywell_progress_bar.dart`, `inputs/daywell_dropdown_field.dart`, `inputs/daywell_search_field.dart`, `inputs/daywell_text_field.dart`, `patterns/daywell_confirmation_dialog.dart`, `patterns/daywell_content_state.dart`, `patterns/daywell_search_filter_bar.dart`, `patterns/daywell_section_container.dart`, `patterns/daywell_unsaved_changes_dialog.dart`, `patterns/daywell_workspace_nav_primitives.dart`, `selection/daywell_selection_controls.dart`, `quick_capture_dialog.dart`, `daywell_theme_showcase.dart` |
| **Boundary & Caller Checks** | `flutter_app/lib/ui/screens/finance_view.dart`, `flutter_app/lib/ui/screens/finance/finance_composer_sheet.dart` (lines 1–65), `flutter_app/lib/ui/screens/finance/finance_more_tab.dart` (route usage), `flutter_app/lib/ui/screens/more_view.dart` (lines 1–100), `flutter_app/lib/ui/screens/backup_view.dart` (lines 1–45), `flutter_app/lib/ui/screens/dashboard_view.dart` (sheet/route calls), `flutter_app/lib/ui/widgets/daily_rhythm_workflow_widgets.dart` (lines 1–120), `flutter_app/lib/ui/widgets/finance/finance_shared_widgets.dart` (lines 1–120 + class inventory), `flutter_app/lib/ui/widgets/finance/finance_transaction_detail_sheet.dart` (lines 1–65 + sheet callers) |
| **Android Native Host** | `flutter_app/android/app/src/main/AndroidManifest.xml`, `MainActivity.kt`, `values/styles.xml`, `values-night/styles.xml` |
| **Tests & Governance Tooling** | `flutter_app/test/daywell_shell_test.dart`, `flutter_app/test/app_back_navigation_test.dart`, `flutter_app/test/daywell_theme_test.dart`, `flutter_app/test/daywell_shared_primitives_test.dart`, `flutter_app/test/daywell_shared_patterns_test.dart`, `scripts/check_ui_consistency.mjs`, `scripts/ui_consistency_allowlist.json`, `scripts/check_architecture_boundaries.mjs` |

---

## 2. Existing Application Shell Architecture

### 2.1 Structural Hierarchy (`main.dart` & `ui/shell/`)

**Confirmed Findings:**
1. **`DaywellApp` (`flutter_app/lib/main.dart:56`):**
   - Root `StatefulWidget` hosting `ListenableBuilder` over `DaywellThemeController` (defaults to `ThemeMode.system`; injectable `themeController` or `themeMode` for widget tests).
   - Builds `MaterialApp` (`debugShowCheckedModeBanner: false`, `title: 'Daywell'`) with:
     - `theme: DaywellTheme.light`, `darkTheme: DaywellTheme.dark`, `themeMode: _themeController.themeMode`.
     - `localizationsDelegates`: `GlobalMaterialLocalizations.delegate`, `GlobalWidgetsLocalizations.delegate`, `GlobalCupertinoLocalizations.delegate`, and `DaywellAppFlowyEditorLocalizationsDelegate.delegate`.
     - `supportedLocales`: `Locale('en', 'US')`, `Locale('am', 'ET')`.
     - `home: MainDaywellScreen(...)`.
   - `MaterialApp` defines **no** custom `pageTransitionsTheme`, **no** named route table (`routes` / `onGenerateRoute`), and **no** global `navigatorObservers`.
2. **`MainDaywellScreen` (`flutter_app/lib/main.dart:148`):**
   - Composition root implementing `WidgetsBindingObserver`.
   - Owns or consumes `AppStateManager` (`_state`) and `DaywellShellController` (`_shellController`).
   - Registers lifecycle, Quick Capture/Share Intent `MethodChannel` (`com.example.personalmanagement/quick_capture`), and `NotificationsController` tap callbacks.
   - **Pre-initialization & Failure Host:** When `!_state.isInitialized`, renders `DaywellShellStatusView` (loading spinner during startup; error recovery screen with `Retry`, `Export Recovery Vault`, `Restore Vault Snapshot` when `initializationError != null`, backed by `_confirmColdRecoveryRestore` `AlertDialog` in `main.dart:918`).
   - **Initialized Host:** Renders `DaywellAdaptiveScaffold` wired with `tabBuilder` (`today`, `tasks`, `calendar`, `notes`, `finance`) and `secondaryRouteBuilder` (`projects`, `more`, `backup`).
3. **`DaywellAdaptiveScaffold` (`flutter_app/lib/ui/shell/daywell_app_shell.dart:18`):**
   - Pure layout/navigation host parameterized by `DaywellShellController`, primary destinations (`kDaywellPrimaryDestinations`), `tabBuilder`, `secondaryRouteBuilder`, optional `onOpenQuickCapture`, and `onExitApp`.
   - **Does NOT render a shared top `AppBar`.** Every primary tab and secondary view renders its own internal `Scaffold` and `AppBar` (Confirmed for `FinanceView`, `DashboardView`, `TasksView`, `CalendarView`, `NotesView`, `MoreView`, `BackupView`, `ProjectsWorkspaceScreen`).
4. **Snackbar, Dialog, and Bottom Sheet Infrastructure:**
   - **Snackbars:** Routed through `MaterialApp`'s root `ScaffoldMessenger` (`ScaffoldMessenger.maybeOf(context)` in `daywell_app_shell.dart:164` for back-exit prompt, `QuickCaptureDialog`, `BackupView`, etc.). Styled globally by `DaywellComponentThemes.snackBarTheme` (`SnackBarBehavior.floating`).
   - **Dialogs:** Invoked via `showDialog` against root `Navigator` (`QuickCaptureDialog`, `DaywellConfirmationDialog`, `DaywellUnsavedChangesDialog`, `FinanceInfoButton`, cold recovery dialog in `main.dart`, Appearance picker in `MoreView`).
   - **Bottom Sheets:** 40 `showModalBottomSheet` call sites across the UI (24 Finance, 16 non-Finance; see Section 3.3). All inherit global `DaywellComponentThemes.bottomSheetTheme` unless explicitly overridden per call site.

### 2.2 Shell Component Status Summary

| Component / Capability | File | Status (Constitution) | Role |
| :--- | :--- | :--- | :--- |
| `DaywellApp` | `main.dart` | `Implemented` | Root `MaterialApp`, localization, light/dark `DaywellTheme` wiring |
| `MainDaywellScreen` | `main.dart` | `Implemented` | State/lifecycle host, MethodChannels, notification routing, shell builder |
| `DaywellAdaptiveScaffold` | `daywell_app_shell.dart` | `Implemented` | `<600dp` `NavigationBar`, `>=600dp` `NavigationRail`, `IndexedStack`, `PopScope` |
| `DaywellShellController` & Registry | `daywell_shell_routes.dart` | `Implemented` | 5 primary tabs, 3 secondary routes, back priority stack, double-back exit |
| `DaywellShellStatusView` | `daywell_shell_status_view.dart` | `Implemented` | Boot loading & DB recovery UI |
| `CalendarPlaceholderView` | `calendar_placeholder_view.dart` | `Implemented` (test-used) | Fallback/test placeholder view; live app uses `CalendarView` |
| `DaywellThemeController` | `daywell_theme_controller.dart` | `Partially implemented` | Live in-memory `ThemeMode` notifier; doc comment notes persistence not yet wired |

---

## 3. Navigation and Adaptive-Layout Behavior

### 3.1 Destinations & Breakpoint Rules

**Confirmed Findings (`daywell_shell_routes.dart` & `daywell_app_shell.dart`):**
- **Primary Destinations (`kDaywellPrimaryDestinations`, 5 items):**
  1. `today` (`Today`, `Icons.home_outlined` / `Icons.home`)
  2. `tasks` (`Tasks`, `Icons.check_circle_outline` / `Icons.check_circle`)
  3. `calendar` (`Calendar`, `Icons.calendar_today_outlined` / `Icons.calendar_today`)
  4. `notes` (`Notes`, `Icons.article_outlined` / `Icons.article`)
  5. `finance` (`Finance`, `Icons.account_balance_wallet_outlined` / `Icons.account_balance_wallet`)
- **Secondary Routes (`DaywellSecondaryRoute`):** `projects`, `more`, `backup` (reached via Dashboard cards, tab `AppBar` action icons, or wide `NavigationRail` trailing actions; `Projects` and `More` appear in `NavigationRail` trailing actions, whereas compact phone `<600dp` exposes them via `More & Settings` / `Backup & Restore` AppBar buttons or Dashboard cards).
- **Breakpoints:**
  - `DaywellAdaptiveScaffold.wideBreakpoint = 600.0` (`MediaQuery.sizeOf(context).width >= 600.0`):
    - **`< 600dp` (Phone/Compact):** `Scaffold` with `SafeArea(bottom: false)` + Material 3 `NavigationBar`.
    - **`>= 600dp` (Wide/Tablet/Landscape):** `Scaffold` with `SafeArea(bottom: true)` + `Row(NavigationRail, VerticalDivider(width: 1), Expanded(contentHost))`. Rail uses `NavigationRailLabelType.all`, leading `48x48` Quick Capture `+` button (`semantic.primary` fill), and trailing `Projects` / `More` pills. When viewport height `< 520dp + (hasSecondaryActions ? 110 : 0)`, the rail wraps in a `SingleChildScrollView` + `ConstrainedBox` + `IntrinsicHeight`.
  - **Module-internal wide breakpoint (`FinanceView`):** Inside `FinanceView`, `layoutWidth >= 840` switches Finance's secondary navigation from a modal `Drawer` (`_scaffoldKey.currentState?.openDrawer()`) to a persistent 256px inline `FinanceWorkspaceNavPanel` + `VerticalDivider` (`finance_view.dart:495`).

### 3.2 `IndexedStack` State Preservation & `HeroMode`

**Confirmed Findings (`daywell_app_shell.dart:238–278`):**
- `DaywellAdaptiveScaffold` keeps a **single stable `contentHost`** across `<600dp` and `>=600dp` transitions (verified by `daywell_shell_test.dart:499` confirming `identical(stateBefore, stateAfter)` across `412x840` ↔ `900x700` resizes).
- `contentHost` is a `Stack(fit: StackFit.expand)`:
  1. `Visibility(visible: !hasSecondary, maintainState: true, child: IndexedStack(index: selectedIndex, children: ...))`
     - Lazy activation: unvisited tabs render `SizedBox.shrink()` until `shellController.hasVisited(tab)` is `true` (only `today` is visited at boot).
     - Each visited tab is wrapped in `HeroMode(enabled: isActiveTab)` to prevent default FAB Hero tag collisions across `TasksView` and `NotesView` inside the `IndexedStack` and when a secondary route overlays the stack.
  2. `if (hasSecondary) widget.secondaryRouteBuilder(secondaryRoute)`
     - Secondary routes overlay the `IndexedStack` and are **unmounted** when popped.

### 3.3 Route Transitions & Modal Presentations

**Confirmed Findings:**
- **Navigator pushes (`MaterialPageRoute` only — 7 sites total, zero `CupertinoPageRoute`, zero `PageRouteBuilder`):**
  1. `finance_more_tab.dart:376`: `FinancePlanTab` fallback push when `onOpenPlan == null`.
  2. `dashboard_view.dart:2304`: `ProjectDetailScreen`.
  3. `tasks_view.dart:1943`: `ProjectDetailScreen`.
  4. `projects_workspace_tab.dart:174`: `ProjectDetailScreen`.
  5. `notes_view.dart:789` & `notes_editor_surface.dart:2217`: Note editor mobile route.
  6. `more_view.dart:195`: `NotificationsSettingsScreen`.
- **Bottom sheets (`showModalBottomSheet` — 40 call sites total across `flutter_app/lib/`):**
  - **Finance (24 call sites):** `finance_transaction_detail_sheet.dart` (`106`, `1355`, `1930`), `finance_composer_sheet.dart` (`44`), `people_balances_sheets.dart` (`72`, `276`, `874`, `1239`, `1432`, `1587`, `1941`), `finance_plan_tab.dart` (`1236`, `1536`, `1651`, `2109`, `2274`, `2408`), `finance_accounts_tab.dart` (`555`, `1260`, `1605`), `finance_sms_drafts_sheet.dart` (`204`, `4414`), `finance_overview_tab.dart` (`675`), and `finance_more_tab.dart` (`898`).
  - **Non-Finance (16 call sites):** Notes (`10` across `notes_pinned_folder_nav_row.dart`, `notes_folder_delete_modals.dart`, `notes_editor_surface.dart`, `notes_note_folder_picker.dart`, `notes_folder_actions_menu.dart`), Tasks (`3`), Calendar (`2`), and Projects (`1`).
  - **Critical Cross-Module Boundary:** `MainDaywellScreen._openDashboardTransactionDetail` (`main.dart:587`) invokes `FinanceTransactionDetailSheet.show(context, ...)` from `DashboardView` (`Today` tab), and `MainDaywellScreen._openExpenseInFinanceComposer` (`main.dart:572`) invokes `FinanceComposerSheet.show(context, ...)` from Quick Capture using `MainDaywellScreen`'s `BuildContext` — **above** `FinanceView` in the widget tree!

### 3.4 Android Back Behavior (`PopScope` & `DaywellShellController`)

**Confirmed Findings (`daywell_app_shell.dart:145–176`, `daywell_shell_routes.dart:298–340`):**
- Root modal routes (pushed `MaterialPageRoute`, `showDialog`, `showModalBottomSheet`) sit on `MaterialApp`'s root `Navigator` **above** `DaywellAdaptiveScaffold`'s `PopScope(canPop: false)`. Therefore, system back dismisses active modals/pushed routes **first** (Priority 1).
- When root `Navigator` has nothing to pop, `DaywellAdaptiveScaffold`'s `PopScope(canPop: false)` intercepts back and delegates to `shellController.handleSystemBack()` in strict priority order:
  - **Priority 2:** Active secondary route (`_secondaryBackHandlers[secondary]` → else pops `_secondaryRouteStack`).
  - **Priority 3:** Active primary tab's internal back handler (`_tabBackHandlers[_currentTab]`). Finance registers `_handleFinanceBack` (`finance_view.dart:175`): closes open `Drawer` → steps back `FinanceSetupWizard` → clears `PeopleBalancesTab` selection → pops `_destinationHistory` back to `FinanceDestination.overview`.
  - **Priority 4:** Shell deduplicated main-tab history (`popTabHistory()`, returning toward `DaywellTabId.today`).
  - **Priority 5:** Double-back-to-exit at `Today` root within `exitConfirmWindow = Duration(seconds: 2)`. First press shows floating `SnackBar('Press back again to exit')`; second press within 2s invokes `onExitApp ?? () => SystemNavigator.pop()`.

---

## 4. Shared Component Inventory

> **Note on Caller Counts:** Call-site counts below reflect verified `grep` occurrences across `flutter_app/lib/ui/` excluding each widget's own definition file, split into **Finance** (`screens/finance*`, `widgets/finance*`) vs. **Non-Finance** (`screens/` & `widgets/` outside Finance, including `daywell_theme_showcase.dart`, `quick_capture_dialog.dart`, `daily_rhythm_*`, `main.dart`).

### 4.1 Core Shared Primitives (`flutter_app/lib/ui/widgets/shared_ui_widgets.dart`)

| Component & File | Public API & Key Parameters | Visual & Behavioral Responsibility | Theme Dependencies | Finance / Non-Finance Callers | Existing Tests | Usage Scope |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **`DaywellIconSize`**<br>`constants/daywell_icon_size.dart` | Static constants: `xs=14`, `sm=16`, `md=20`, `lg=24`, `xl=36`, `hero=48` | Canonical icon sizing scale | None | **8** Finance / **166** Non-Finance | Indirect (`daywell_shared_primitives_test.dart`) | **Both** |
| **`DaywellButton`**<br>`buttons/daywell_button.dart` | `label`, `onPressed`, `variant` (`primary`, `secondary`, `outlined`, `text`, `destructive`), `size` (`regular`, `compact`), `leadingIcon`, `trailingIcon`, `isLoading`, `fullWidth`, `semanticLabel` | Unified button rendering `FilledButton`, `FilledButton.tonal`, `OutlinedButton`, or `TextButton`; merges `ButtonStyle` with `48dp` (`regular`) / `40dp` (`compact`) height and `MaterialTapTargetSize.padded`; single merged `Semantics` node | `Theme.colorScheme` (`primary`, `onPrimary`, `secondaryContainer`, `error`, `onError`), `textTheme`, `SharedDesignTokens` (`radiusSm`, `spacing*`) | **202** Finance / **156** Non-Finance | `daywell_shared_primitives_test.dart` (all 5 variants, 48x48 hit box, semantics, loading/disabled) | **Both** (must stay exported for `check-ui`) |
| **`DaywellIconButton`**<br>`buttons/daywell_button.dart` | `icon`, `selectedIcon`, `isSelected`, `onPressed`, `tooltip`, `semanticLabel`, `foregroundColor`, `backgroundColor`, `iconSize`, `isDestructive` | Enforced `48x48` icon button (`IconButton`, `constraints: 48x48`, `radiusSm`, `MaterialTapTargetSize.padded`, explicit `Semantics`) | `Theme.colorScheme`, `context.daywellColors` (`error`, `textSecondary`) | **25** Finance / **89** Non-Finance | `daywell_shared_primitives_test.dart` | **Both** (must stay exported for `check-ui`) |
| **`DaywellCard`**<br>`cards/daywell_card.dart` | `child`, `padding`, `margin`, `color`, `borderColor`, `borderRadius`, `elevation`, `onTap`, `onLongPress`, `semanticLabel` | Flat `Card` (`elevationNone = 0`, `1px` `semantic.border` outline, `radiusMd = 12` default) with optional `InkWell` hit surface | `context.daywellColors` (`card`, `border`), `SharedDesignTokens.radiusMd` | **80** Finance / **94** Non-Finance | `daywell_shared_primitives_test.dart`, `daywell_shell_test.dart`, `daywell_shared_patterns_test.dart` | **Both** (must stay exported for `check-ui`) |
| **`DaywellSectionHeader`**<br>`cards/daywell_section_header.dart` | `title`, `count`, `actionLabel`, `onActionPressed`, `padding`, `actionKey`, `trailing` | `Semantics(header: true)` section title + optional count pill (`surfaceSubtle` + `1px border`) + optional `DaywellButton(text, compact)` or custom `trailing` (`Wrap` prevents overflow at 2.0x text scale) | `context.daywellColors`, `textTheme.titleMedium` (`serif` fallback!), `SharedDesignTokens` | **17** Finance / **25** Non-Finance | `daywell_shared_primitives_test.dart`, `daywell_shell_test.dart` | **Both** (must stay exported for `check-ui`) |
| **`DaywellEmptyState`**<br>`cards/daywell_empty_state.dart` | `icon`, `message`, `subtitle`, `actionLabel`, `onActionPressed`, `iconColor`, `padding` | Centered scrollable empty state (`DaywellIconSize.hero = 48`, `titleMedium` bold message, optional subtitle + `DaywellButton`) | `context.daywellColors` (`textMuted`, `textSecondary`), `textTheme` | **18** Finance / **26** Non-Finance | `daywell_shared_primitives_test.dart` | **Both** (must stay exported for `check-ui`) |
| **`DaywellStatusTone`** & `DaywellStatusTonePalette`<br>`feedback/daywell_status_tone.dart` | Enum: `neutral`, `info`, `success`, `warning`, `error`, `income`, `expense`, `transfer`; `.resolve(context)` | Maps semantic statuses & Finance directions to `foreground`, `background`, `border`, `icon`, and `accessibilityPrefix` | `context.daywellColors` | **235** Finance / **219** Non-Finance | `daywell_shared_primitives_test.dart` | **Both** (`DaywellStatusTone` must stay for `check-ui`) |
| **`DaywellStatusBadge`**<br>`feedback/daywell_status_badge.dart` | `label`, `tone`, `icon`, `showIcon`, `compact`, `semanticLabel` | Inline rounded badge (`radiusSm = 8`, translucent tinted surface + `1px` border + icon + compact text) | `DaywellStatusTonePalette`, `textTheme.labelSmall`, `SharedDesignTokens` | **89** Finance / **77** Non-Finance | `daywell_shared_primitives_test.dart` | **Both** (must stay exported for `check-ui`) |
| **`DaywellStatusBanner`**<br>`feedback/daywell_status_banner.dart` | `message`, `title`, `tone`, `icon`, `actionLabel`, `onActionPressed`, `onDismiss`, `padding`, `margin` | Alert/error/info card (`radiusMd = 12`, tinted background + border, icon, wrapped body, `48dp` `TextButton` action, optional dismiss `DaywellIconButton`) | `DaywellStatusTonePalette`, `textTheme` | **82** Finance / **63** Non-Finance | `daywell_shared_primitives_test.dart`, `daywell_shell_test.dart` | **Both** (must stay exported for `check-ui`) |
| **`DaywellLoadingIndicator`**<br>`indicators/daywell_loading_indicator.dart` | `label`, `inline`, `size`, `semanticLabel` | Centered or inline `CircularProgressIndicator` with optional muted label; non-live-region `Semantics` | `Theme.colorScheme.primary`, `context.daywellColors.textSecondary`, `textTheme` | **0** Finance / **5** Non-Finance | `daywell_shared_primitives_test.dart`, `daywell_shell_test.dart` | **Non-Finance / Shell** (must stay for `check-ui`) |
| **`DaywellProgressBar`**<br>`indicators/daywell_progress_bar.dart` | `value` (0..1 clamped, NaN-safe), `label`, `valueText`, `tone`, `height=8`, `semanticLabel` | Optional top label + tabular value row + rounded `LinearProgressIndicator` (`ClipRRect(radiusFull)`) | `DaywellStatusTonePalette`, `context.daywellColors.surfaceSubtle`, `DaywellTypography.tabularFigures` | **8** Finance / **19** Non-Finance | `daywell_shared_primitives_test.dart` | **Both** (must stay for `check-ui`) |
| **`DaywellTextField`**<br>`inputs/daywell_text_field.dart` | `controller`, `initialValue`, `focusNode`, `label`, `isRequired`, `hintText`, `helperText`, `errorText`, `prefixIcon`, `suffixIcon`, `keyboardType`, `textInputAction`, `inputFormatters`, `obscureText`, `enabled`, `readOnly`, `maxLines`, `minLines`, `maxLength`, `autofocus`, `onChanged`, `onSubmitted`, `onTap`, `validator`, `textCapitalization`, `semanticLabel` | Labelled `TextFormField` with required `*` indicator; relies directly on global `Theme.of(context).inputDecorationTheme` for fill, padding, and borders | Global `InputDecorationTheme`, `textTheme`, `context.daywellColors`, `Theme.colorScheme.error` | **53** Finance / **39** Non-Finance | `daywell_shared_primitives_test.dart` | **Both** (must stay for `check-ui`) |
| **`DaywellSearchField`**<br>`inputs/daywell_search_field.dart` | `controller`, `focusNode`, `hintText`, `enabled`, `autofocus`, `onChanged`, `onSubmitted`, `onCleared`, `semanticLabel` | `TextField` with search icon and `DaywellIconButton(Icons.clear)` clear control (handles external/internal controller swaps safely); uses global `InputDecorationTheme` | Global `InputDecorationTheme`, `context.daywellColors` | **2** Finance / **11** Non-Finance | `daywell_shared_primitives_test.dart` | **Both** (must stay for `check-ui`) |
| **`DaywellDropdownField<T>`**<br>`inputs/daywell_dropdown_field.dart` | `value`, `items`, `onChanged`, `label`, `isRequired`, `hintText`, `helperText`, `errorText`, `prefixIcon`, `enabled`, `isExpanded`, `validator`, `semanticLabel` | Labelled `DropdownButtonFormField<T>`; uses global `InputDecorationTheme` and `dropdownColor: semantic.elevated` | Global `InputDecorationTheme`, `context.daywellColors.elevated`, `textTheme` | **42** Finance / **25** Non-Finance | `daywell_shared_primitives_test.dart` | **Both** (must stay for `check-ui`) |
| **`DaywellSwitchTile` / `DaywellCheckboxTile` / `DaywellRadioTile<T>`**<br>`selection/daywell_selection_controls.dart` | Standard Material tile wrappers (`title`, `subtitle`, `value`, `onChanged`, `secondary`, `enabled`, `contentPadding`, `controlAffinity`, `tristate`/`groupValue`, `semanticLabel`) | Thinly wraps Material `SwitchListTile`, `CheckboxListTile`, `RadioListTile` (`radiusSm`, `Theme.colorScheme.primary`, `minVerticalPadding: 8`) | `Theme.colorScheme`, `context.daywellColors`, `textTheme`, `SharedDesignTokens` | Switch: **4**/11; Checkbox: **1**/4; Radio: **0**/5 | `daywell_shared_primitives_test.dart`, `daywell_shell_test.dart`, `app_back_navigation_test.dart` | **Both** (Radio currently non-Finance only) |

### 4.2 Composed Shared Patterns (`flutter_app/lib/ui/widgets/patterns/`)

| Pattern & File | Public API & Key Parameters | Visual & Behavioral Responsibility | Theme Dependencies | Finance / Non-Finance Callers | Existing Tests | Usage Scope |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **`DaywellConfirmationDialog`**<br>`patterns/daywell_confirmation_dialog.dart` | `title`, `message`, `icon`, `confirmLabel`, `cancelLabel`, `isDestructive`, plus static `.show(...) -> Future<bool>` | Scrollable `AlertDialog` with optional icon + semantic header + `DaywellButton` (`text` cancel, `destructive` or `primary` confirm) | Global `DialogThemeData`, `context.daywellColors`, `textTheme` | **10** Finance / **22** Non-Finance | `daywell_shared_patterns_test.dart` | **Both** (must stay for `check-ui`) |
| **`DaywellUnsavedChangesDialog`**<br>`patterns/daywell_unsaved_changes_dialog.dart` | `title`, `message`, `saveLabel`, `discardLabel`, `cancelLabel`, `showSave`, `isSaveDestructive`, `isDiscardDestructive`, plus `.show(...)` & `.confirm(...)` | 2- or 3-action `AlertDialog` returning `DaywellUnsavedChangesAction` (`save`/`discard`/`cancel`) | Global `DialogThemeData`, `context.daywellColors`, `textTheme`, `DaywellButton` | **5** Finance / **7** Non-Finance | `app_back_navigation_test.dart` (QuickCapture, Task, Calendar, FinanceComposer, Notes) | **Both** |
| **`DaywellContentState`**<br>`patterns/daywell_content_state.dart` | `status` (`loading`, `empty`, `error`, `content`), `loadingLabel`, `emptyIcon`/`Message`/`Subtitle`/`ActionLabel`/`onEmptyAction`, `errorTitle`/`Message`/`retryLabel`/`onRetry`, `child`/`contentBuilder` | Standard 4-state switcher delegating to `DaywellLoadingIndicator`, `DaywellEmptyState`, `DaywellStatusBanner`, or lazy `contentBuilder` | Inherits from child primitives | **2** Finance / **17** Non-Finance | `daywell_shared_patterns_test.dart` | **Both** (must stay for `check-ui`) |
| **`DaywellSearchFilterBar`**<br>`patterns/daywell_search_filter_bar.dart` | `searchController`, `searchHintText`, `onSearchChanged`, `onSearchCleared`, `trailingAction`, `filterControls`, `filterLayout` (`wrap`, `horizontalScroll`), `hasActiveFilters`, `activeSummary`, `clearFiltersLabel`, `onClearFilters`, `showDivider` | Composes `DaywellSearchField` + optional trailing icon + chip/filter strip + active count summary & `Clear filters` button + bottom `Divider` | `DaywellSearchField`, `DaywellButton`, `context.daywellColors`, `DividerThemeData` | **1** Finance / **3** Non-Finance | `daywell_shared_patterns_test.dart` | **Both** |
| **`DaywellSectionContainer`**<br>`patterns/daywell_section_container.dart` | `title`, `count`, `actionLabel`, `onActionPressed`, `subtitle`, `headerTrailing`, `useCard`, `padding`, `margin`, `footer`, `child` | Composes `DaywellSectionHeader` + subtitle + optional `DaywellCard` wrapper + optional footer | `DaywellSectionHeader`, `DaywellCard`, `context.daywellColors` | **0** Finance / **13** Non-Finance | `daywell_shared_patterns_test.dart` | **Non-Finance** (must stay for `check-ui`) |
| **`DaywellWorkspaceNavPrimitives`**<br>`patterns/daywell_workspace_nav_primitives.dart` | `DaywellWorkspaceNavSectionHeader`, `DaywellWorkspaceNavRow` (`title`, `subtitle`, `icon`, `badgeCount`, `badgeTone`, `selected`, `onTap`), `DaywellWorkspaceActionSheetTile` | Shared sidebar rows & folder/workspace sheet tiles (`minHeight: 48`, `radiusSm`, `1px` border when selected, optional count/status badge) | `context.daywellColors`, `Theme.colorScheme`, `DaywellStatusBadge` | Header: **4** Finance / **4** Notes;<br>Row: **3** Finance / **6** Notes;<br>ActionSheetTile: **0** Finance / **7** Notes | `stage_f2_workspace_nav_primitives_test.dart` | **Finance & Notes** (`ActionSheetTile` Notes-only) |

### 4.3 Other Shared / Cross-Boundary Widgets Under `flutter_app/lib/ui/widgets/`

| Widget / Group | File | Callers & Cross-Module Boundary |
| :--- | :--- | :--- |
| **`QuickCaptureDialog`** | `quick_capture_dialog.dart` | Opened globally by `MainDaywellScreen` (`_quickCaptureChannel` & widget/share intents) and from `AppBar`s / wide `NavigationRail` across **all** primary tabs (`Today`, `Tasks`, `Calendar`, `Notes`, `Finance`, `More`). Uses `Dialog`, `TextField`, `ChoiceChip`, `DaywellButton`, `DaywellStatusBanner`, `DaywellUnsavedChangesDialog`. Routes parsed expense drafts (`onOpenExpenseComposer`) to `FinanceComposerSheet.show` via `MainDaywellScreen`. |
| **`DaywellThemeShowcase`** | `daywell_theme_showcase.dart` | Dev/test verification widget exercised directly by `daywell_theme_test.dart`, `daywell_shared_primitives_test.dart`, and `daywell_shared_patterns_test.dart`. Must continue compiling and passing contrast/2.0x text-scale showcase tests. |
| **`DailyFinanceCloseCard`** | `daily_rhythm_workflow_widgets.dart` | Defined alongside `DailyFaithCheckInCard` and `DailyTaskReviewCard` (`DaywellCard(radiusLg)` + `DaywellStatusBadge` + `DaywellButton`). **Hosted inside `FinanceTransactionsTab` (`finance_transactions_tab.dart:500`)** while Daily Rhythm domain/workflows belong to Dashboard & Calendar (`DailyRhythmDashboardCard`, `DailyRhythmCalendarCellMarker`, `DailyRhythmCalendarDetailCard`). |
| **`FinanceTransactionDetailSheet`** & **`FinanceComposerSheet`** | `widgets/finance/finance_transaction_detail_sheet.dart`, `screens/finance/finance_composer_sheet.dart` | Primarily Finance, **but also launched outside `FinanceView`** by `MainDaywellScreen` (`DashboardView` transaction tap → `FinanceTransactionDetailSheet.show`; `QuickCaptureDialog` expense route → `FinanceComposerSheet.show`), plus `DashboardView` calls `FinanceTransactionDetailSheet.formatVmSignedAmount`. |
| **`finance_shared_widgets.dart`** | `widgets/finance/finance_shared_widgets.dart` | Contains `FinanceInfoButton`, `FinanceAmountText`, `FinanceMetricRow`, `FinanceStatCell`, `FinanceSectionBar`, `FinanceCollapsibleCard`, `FinanceOverflowMenuButton<T>`. **Assumption (to verify in Stage 0.3):** Primarily used inside Finance views/modals; detail audit belongs to Stage 0.3, though its primitives wrap `DaywellCard`, `DaywellIconButton`, `AlertDialog`, and `DaywellTypography.numericHero`. |

---

## 5. Component Classifications and Reasoning

Classifications follow the Stage 0.2 taxonomy:
- **KEEP:** Retain implementation, visual appearance, and behavior unchanged.
- **RESTYLE LATER:** Retain unchanged during Finance pilot; eligible for restyling only in a post-pilot approved expansion.
- **REPLACE ADDITIVELY:** Keep existing `Daywell*` component intact for all non-Finance modules (and `check-ui` compliance), while introducing new iOS-inspired additive component(s) in Stage 3 for explicit Finance adoption.
- **INVESTIGATE:** Deferred to Stage 0.3 or needs targeted cross-module inspection before deciding.

| Component / Group | Classification | Reasoning |
| :--- | :--- | :--- |
| `DaywellApp`, `MainDaywellScreen`, `DaywellShellStatusView`, `DaywellThemeController` | **KEEP** | Global root wiring, DB recovery, lifecycle/MethodChannel handling, and light/dark switching must remain stable and visually neutral for non-Finance modules. |
| `DaywellAdaptiveScaffold`, `DaywellShellController`, `kDaywellPrimaryDestinations` | **RESTYLE LATER** | Global tab bar (2.2), system bars (2.1), and route transitions (2.4) are explicitly deferred per `finance-pilot-track.md`. Restyling `NavigationBar` or `NavigationRail` now would visibly change every module. |
| `CalendarPlaceholderView`, `DaywellThemeShowcase` | **KEEP** | Test/dev harnesses tied directly to existing shell, theme, and primitive test suites (`daywell_shell_test.dart`, `daywell_theme_test.dart`). |
| `QuickCaptureDialog` | **KEEP** | Triggered globally from Android home widget, `ACTION_SEND` share intents, rail, and every screen's `AppBar`. Keeping it untouched honors isolation rule #1; its `onOpenExpenseComposer` handoff into `FinanceComposerSheet` naturally enters Finance's scoped styling when launched. |
| `DaywellButton`, `DaywellIconButton` | **REPLACE ADDITIVELY** | Used heavily in both Finance (`202` / `25`) and non-Finance (`156` / `89`), enforced by `check-ui` (`DaywellButton`, `DaywellIconButton`) and `daywell_shared_primitives_test.dart`. Keep `DaywellButton`/`DaywellIconButton` visually unchanged; add iOS-style pill/tinted/capsule button or action primitives for explicit Finance adoption in Stage 3. |
| `DaywellCard`, `DaywellSectionHeader`, `DaywellEmptyState` | **REPLACE ADDITIVELY** | Used in non-Finance (`94` / `25` / `26`) and enforced by `check-ui`. Modifying `DaywellCard`'s `1px` border or `radiusMd` directly would alter `DashboardView`, `TasksView`, `NotesView`, and `MoreView`. Introduce additive iOS-inspired grouped list section / inset grouped card / hairline header primitives (`Stage 3.1–3.2`) for Finance, leaving `DaywellCard` untouched. |
| `DaywellStatusTone`, `DaywellStatusBadge`, `DaywellStatusBanner`, `DaywellProgressBar`, `DaywellLoadingIndicator` | **KEEP** (or **REPLACE ADDITIVELY** only where Finance wants iOS pills/meters) | `DaywellStatusTone` defines canonical Finance semantic colors (`income`, `expense`, `transfer`, `warning`, `error`, `success`); all 5 symbols are gated by `check-ui` and used across non-Finance modules (`219` tone hits, `77` badges, `63` banners). Keep core primitives intact; if Finance needs capsule tags or segmented progress meters in Stage 4, add Finance-specific/additive variants rather than changing `DaywellStatusBadge`/`DaywellStatusBanner`. |
| `DaywellTextField`, `DaywellSearchField`, `DaywellDropdownField` | **REPLACE ADDITIVELY** | Heavily shared (`39` / `11` / `25` non-Finance callers), gated by `check-ui`, and directly tied to global `Theme.of(context).inputDecorationTheme`. Introduce additive iOS-style borderless/grouped form rows, picker rows, and Cupertino-inspired search bars in Stage 3 (`3.4`, `3.5`) for Finance, keeping existing field widgets untouched. |
| `DaywellSwitchTile`, `DaywellCheckboxTile`, `DaywellRadioTile` | **REPLACE ADDITIVELY** | Used by `MoreView` (`Appearance` radio dialog, settings switches) and Tasks/Daily Rhythm (`11` / `4` / `5` non-Finance hits). Keep existing Material tiles unchanged; add iOS-style grouped switch/selection rows (e.g., adaptive/Cupertino-styled switch inside Finance grouped list row) in Stage 3 for Finance. |
| `DaywellConfirmationDialog`, `DaywellUnsavedChangesDialog` | **REPLACE ADDITIVELY** | Shared by Quick Capture, Tasks, Calendar, Notes, Backup, and Finance (`22` & `7` non-Finance hits), plus tested in `app_back_navigation_test.dart` and `daywell_shared_patterns_test.dart`. Keep `AlertDialog` behavior unchanged for non-Finance; add additive iOS-inspired confirmation / action sheet (`Stage 3.6`) for Finance while preserving 3-option `Save`/`Discard`/`Cancel` semantics. |
| `DaywellContentState`, `DaywellSearchFilterBar` | **REPLACE ADDITIVELY** | `DaywellContentState` (`17` non-Finance) is `check-ui`-gated; `DaywellSearchFilterBar` (`3` non-Finance) embeds Material `TextField` + `Divider`. Keep intact for other modules; Finance may adopt additive iOS search/filter header & state primitives in Stage 3–4. |
| `DaywellSectionContainer` | **KEEP** | `0` Finance callers (`13` non-Finance callers), `check-ui`-gated. No reason to touch during Finance pilot. |
| `DaywellWorkspaceNavSectionHeader`, `DaywellWorkspaceNavRow` | **REPLACE ADDITIVELY** (or **RESTYLE LATER** for Notes) | Shared cleanly only between Finance (`FinanceWorkspaceNavPanel`) and Notes (`NotesWorkspaceNavPanel`). Changing `DaywellWorkspaceNavRow` directly would restyle Notes sidebar. Either introduce a Finance-scoped additive sidebar row/section primitive or pass explicit style/config in Finance without changing defaults. |
| `DaywellWorkspaceActionSheetTile` | **KEEP** | `0` Finance callers (`7` Notes callers). Outside Finance pilot scope. |
| `DaywellIconSize` | **KEEP** | Pure numeric size constants (`14`, `16`, `20`, `24`, `36`, `48`), zero visual coupling to Material borders/colors. |
| `DailyFinanceCloseCard` (`daily_rhythm_workflow_widgets.dart`) | **INVESTIGATE** | Defined inside `daily_rhythm_workflow_widgets.dart` alongside `DailyFaithCheckInCard` & `DailyTaskReviewCard`, yet rendered inside `FinanceTransactionsTab` (`finance_transactions_tab.dart:500`). Stage 0.3 / Stage 4 must decide whether to leave `DailyFinanceCloseCard` visually consistent with Daily Rhythm, wrap it in a Finance-scoped adapter/card slot, or provide an opt-in Finance presentation without changing `DailyFaithCheckInCard`/`DailyTaskReviewCard`. |
| `finance_shared_widgets.dart`, `FinanceTransactionDetailSheet`, `FinanceComposerSheet` | **INVESTIGATE** (Stage 0.3) | Belong to Finance Stage 0.3 deep audit, **with one confirmed cross-module constraint:** `FinanceTransactionDetailSheet.show` and `FinanceComposerSheet.show` are also invoked from `MainDaywellScreen` outside `FinanceView`'s widget subtree (see Section 7.2). |

---

## 6. Theme and Styling Ownership

**Confirmed Findings (`flutter_app/lib/core/theme/` & `android/`):**
1. **Token Source of Truth (`shared_foundation/design_tokens.json` → `shared_foundation.dart`):**
   - Generated `SharedDesignTokens` supplies all palette hexes, spacing (`4, 8, 12, 16, 24, 32, 48`), radii (`sm=8, md=12, lg=16, xl=24, full=9999`), typography specs (`display, heading, title, body, bodyCompact, label, caption, numericHero, numericBody, mono`), and elevation (`0, 2, 6`).
   - `scripts/check_ui_consistency.mjs` blocks CI if `shared_foundation.dart` drifts from `design_tokens.json` or if any file in `flutter_app/lib/ui/**/*.dart` uses raw `Color(0x...)` or unallowlisted `Colors.*`.
2. **`DaywellTheme` (`daywell_theme.dart`):**
   - Exposes `static final ThemeData light` and `static final ThemeData dark` (Material 3 `useMaterial3: true`), `forBrightness(...)`, and `resolve(...)`.
   - Registers `DaywellSemanticColors` (`ThemeExtension`) accessible via `context.daywellColors`.
   - Sets `scaffoldBackgroundColor` (`canvasLight = #F8FAFC`, `canvasDark = #0B1120`), `cardColor`, `dividerColor`, `colorScheme`, `textTheme`, and all 14 component themes from `DaywellComponentThemes`.
3. **`DaywellComponentThemes` (`daywell_component_themes.dart`):**
   - Centrally defines global Material styling for: `appBarTheme` (flat `elevationNone`, bottom `1px` `border` underline via `shape`), `cardTheme` (`radiusMd = 12`, `1px` `border`, `elevationNone`), `elevatedButtonTheme`, `filledButtonTheme`, `outlinedButtonTheme`, `textButtonTheme` (explicit `inherit: false` for `AnimatedTheme` safety), `inputDecorationTheme` (filled `surfaceSubtle`, `OutlineInputBorder(radiusMd)`), `dialogTheme` (`radiusLg = 16`, `1px` `border`), `bottomSheetTheme` (`elevated` bg, top `radiusXl = 24`, drag handle), `navigationBarTheme` (`card` bg, `primaryContainer` pill indicator), `chipTheme` (`primaryContainer` selected pill), `dividerTheme` (`1px` `border`), `popupMenuTheme`, `snackBarTheme` (`floating`, `radiusMd`), and `tooltipTheme`.
4. **`DaywellTypography` (`daywell_typography.dart`):**
   - Builds `TextTheme` from `SharedDesignTokens`, mapping `display*`, `headline*`, and `titleLarge` to serif family (`fontFamily: 'serif'` when `fontFamilyRole == 'serif'`, with `Noto Serif Ethiopic` fallback), and `titleMedium`/`titleSmall`/`body*`/`label*` to system default sans (`fontFamily: null`, `Noto Sans Ethiopic` fallback).
   - **Important Constraint:** Omitted bundled TTF fonts (`pubspec.yaml` declares no custom `fonts:` assets per APK size optimization), relying on Android system Roboto/Noto Sans + Noto Serif + Ethiopic fallbacks.
5. **Android System Bars (`MainActivity.kt`, `values/styles.xml`, `values-night/styles.xml`):**
   - **Zero** `SystemChrome.setSystemUIOverlayStyle` or `AnnotatedRegion<SystemUiOverlayStyle>` calls exist anywhere in `flutter_app/lib/` or Kotlin.
   - `MainActivity.kt` simply subclasses `FlutterActivity` and uses `LaunchTheme`/`NormalTheme` (`Theme.Black.NoTitleBar` / `Theme.Light.NoTitleBar`). System status bar icons/colors rely entirely on Material 3 `AppBar` defaults + Android `NormalTheme`.
6. **Theme Persistence Gap (`DaywellThemeController`):**
   - `DaywellThemeController` holds `ThemeMode` solely in memory (`ValueNotifier`-style `ChangeNotifier`); restarting the app resets `ThemeMode` to `ThemeMode.system`.

---

## 7. Finance Isolation Risks

The Finance-only pilot must preserve all non-Finance screens identically (`finance-pilot-track.md` Safeguards 1–5). Below are the concrete isolation hazards identified in the current codebase and the required containment mechanisms.

### Risk 1 — Mutating Global `DaywellTheme` or `DaywellComponentThemes`
- **Source:** `DaywellTheme.light` / `DaywellTheme.dark` (`daywell_theme.dart`), `DaywellComponentThemes` (`daywell_component_themes.dart`).
- **Affected Modules:** **All** (`Today`/`DashboardView`, `TasksView`, `CalendarView`, `NotesView`, `Projects`, `MoreView`, `BackupView`, `NotificationsSettingsScreen`, `QuickCaptureDialog`, `DaywellShellStatusView`) + `daywell_theme_test.dart` assertions (which assert `cardTheme`, `inputDecorationTheme`, `navigationBarTheme`, `bottomSheetTheme`, `dialogTheme`, `chipTheme`, `textTheme` exact values).
- **Safe Finance Adoption:** Keep `DaywellTheme.light`, `DaywellTheme.dark`, and `DaywellComponentThemes` **100% unchanged** globally.
- **Recommended Mechanism:** Build an opt-in **`DaywellFinanceTheme`** (or `FinanceThemeScope` widget) that derives a scoped `ThemeData` via `Theme.of(context).copyWith(...)` plus a `ThemeExtension` (e.g., `DaywellFinanceSurfaceTokens` or Finance-scoped tokens inside `DaywellSemanticColors` additive fields / separate `ThemeExtension`) and wraps `FinanceView`'s subtree inside `Theme(data: ..., child: ...)`. All new iOS-inspired surfaces, grouped list backgrounds, borderless inputs, and sheet themes live inside this Finance scope.

### Risk 2 — Cross-Boundary Finance Modal Launchers Using Root `BuildContext` Outside `FinanceView`
- **Source:** `MainDaywellScreen._openDashboardTransactionDetail` (`main.dart:587` → `FinanceTransactionDetailSheet.show`) and `MainDaywellScreen._openExpenseInFinanceComposer` (`main.dart:572` → `FinanceComposerSheet.show`). Also *any* `showModalBottomSheet` or `showDialog` called inside `FinanceView` uses root `Navigator` overlay, which inherits `MaterialApp`'s root `Theme` unless wrapped in the dialog/sheet `builder`!
- **Affected Modules:** `DashboardView` (`Today` tab tapping a recent transaction), `QuickCaptureDialog` (tapping expense handoff from *any* tab), plus any `FinanceView` modal (`FinanceComposerSheet`, `FinanceTransactionDetailSheet`, `FinanceSmsDraftsSheet`, `PeopleBalancesSheets`, `FinanceAccountsTab`, `FinancePlanTab`, `FinanceMoreTab`).
- **Safe Finance Adoption:** Both modals opened *from* non-Finance contexts (`Today`, `QuickCaptureDialog`) and modals opened *from* `FinanceView` need Finance's scoped theme when opened, **without** altering `DaywellComponentThemes.bottomSheetTheme` globally for Tasks, Calendar, Notes, or Projects sheets.
- **Recommended Mechanism:**
  1. Every Finance modal launcher (`FinanceComposerSheet.show`, `FinanceTransactionDetailSheet.show`, `FinanceSmsDraftsSheet.show`, etc.) **must wrap its modal `builder` output in `FinanceThemeScope`** (e.g., `builder: (sheetCtx) => FinanceThemeScope(child: ...)`).
  2. Pass explicit Finance-scoped `backgroundColor`, `shape`, and `useSafeArea` arguments directly to `showModalBottomSheet(...)` (Stage 2.5 Finance sheet presenter helper, e.g., `showFinanceModalSheet<T>(...)`) rather than mutating global `ThemeData.bottomSheetTheme`.
  3. Confirm with owner in Stage 0.3 whether tapping a Dashboard transaction (`Today` tab) should intentionally open the newly styled Finance detail sheet (recommended: yes, as a Finance-owned modal, so Finance detail inspection stays unified).

### Risk 3 — Mutating Shared `Daywell*` Primitives (`shared_ui_widgets.dart`)
- **Source:** `DaywellButton`, `DaywellIconButton`, `DaywellCard`, `DaywellSectionHeader`, `DaywellEmptyState`, `DaywellTextField`, `DaywellSearchField`, `DaywellDropdownField`, `DaywellStatusBadge`, `DaywellStatusBanner`, `DaywellConfirmationDialog`, `DaywellUnsavedChangesDialog`, `DaywellSwitchTile`, `DaywellWorkspaceNavRow`.
- **Affected Modules:** Every non-Finance screen (`94` `DaywellCard` call sites, `156` `DaywellButton` call sites, `39` `DaywellTextField` call sites, `22` `DaywellConfirmationDialog` call sites, `6` `DaywellWorkspaceNavRow` calls in Notes, etc.), plus `daywell_shared_primitives_test.dart`, `daywell_shared_patterns_test.dart`, and `check-ui`'s 16-symbol contract.
- **Safe Finance Adoption:** Existing `Daywell*` widgets remain frozen visually and contractually; Finance explicitly adopts **new additive Stage 3 components** (grouped list cards, inset list rows, Cupertino-style segmented controls/action sheets/search headers/switches).
- **Recommended Mechanism:** Keep all 16+ existing `Daywell*` widgets untouched in `ui/widgets/`; introduce additive widgets under `ui/widgets/` (e.g., `ios/` or `finance/` / `shared_ui_widgets.dart` additive exports) that read from `DaywellFinanceTheme` / `SharedDesignTokens` and pass `check-ui` zero-literal-color checks.

### Risk 4 — Mutating Global `DaywellTypography.buildTextTheme` (Serif Headings vs. iOS Sans Chrome)
- **Source:** `DaywellTypography.buildTextTheme` (`daywell_typography.dart:11`) sets `fontFamily: 'serif'` (`SharedDesignTokens.typeDisplay` / `typeHeading`) on `display*`, `headline*`, and `titleLarge` in global `ThemeData.textTheme`.
- **Affected Modules:** `DashboardView`, `TasksView`, `CalendarView`, `NotesView`, `MoreView`, `BackupView`, plus `daywell_theme_test.dart` assertions (`displaySmall.fontFamilyFallback` contains `Noto Serif Ethiopic`, exact font sizes matching `SharedDesignTokens.type*`).
- **Safe Finance Adoption:** If iOS-inspired Finance navigation headers (`largeTitle` / `titleLarge`) use clean sans-serif display typography while non-Finance preserves serif display/headline tokens, modifying `DaywellTypography.buildTextTheme` globally would break isolation and fail `daywell_theme_test.dart`.
- **Recommended Mechanism:** Keep `DaywellTypography.buildTextTheme` intact; define additive Finance/iOS typography roles in `design_tokens.json` (Stage 1.1–1.2) and apply them only within `DaywellFinanceTheme.wrap(baseTheme)` (`textTheme.copyWith(...)`) and Finance-only widgets.

### Risk 5 — Mutating `DaywellAdaptiveScaffold` (`NavigationBar`, `NavigationRail`, System Bars, Transitions)
- **Source:** `DaywellAdaptiveScaffold` (`daywell_app_shell.dart`), `MaterialApp` (`main.dart`).
- **Affected Modules:** Global bottom tab bar across all 5 primary tabs, wide `NavigationRail`, all pushed routes (`Notes`, `Projects`, `Dashboard`, `Tasks`, `More`), and status/nav bar appearance across all screens.
- **Safe Finance Adoption:** Stages 2.1, 2.2, and 2.4 are deferred (`finance-pilot-track.md`). Finance pilot navigation changes (Stage 2.3) stay strictly *inside* `FinanceView`'s own `Scaffold`, `AppBar`, drawer/sidebar, and Finance-internal pushed sub-routes (`FinancePlanTab` fallback or Finance sub-pages).
- **Recommended Mechanism:** Keep `DaywellAdaptiveScaffold` completely unchanged during the Finance pilot; do **not** attach global `SystemChrome.setSystemUIOverlayStyle` or `MaterialApp.theme.pageTransitionsTheme`. Any Stage 2.3 nav bar restyle lives inside `FinanceView` (its own `AppBar` / navigation bar / sidebar) and any Stage 2.3/2.5 transition customization applies only to Finance-initiated `PageRoute` / modal helper calls.

### Risk 6 — Cross-Hosted `DailyFinanceCloseCard` and `MaterialPageRoute` Sub-Views
- **Source:** `DailyFinanceCloseCard` (`daily_rhythm_workflow_widgets.dart:336`) and `FinanceMoreTab` (`finance_more_tab.dart:376`) fallback `MaterialPageRoute` push to `FinancePlanTab`.
- **Affected Modules:** `DailyRhythmWorkflowWidgets` (visually paired with `DailyFaithCheckInCard` in `MoreView` and `DailyTaskReviewCard` in `TasksView`); `FinancePlanTab` if pushed outside `FinanceView`'s `Theme` subtree.
- **Safe Finance Adoption:** Avoid modifying shared styling inside `daily_rhythm_workflow_widgets.dart`; ensure `FinancePlanTab` push wraps its route `Scaffold` in `FinanceThemeScope`.
- **Recommended Mechanism:** Wrap `FinanceMoreTab`'s pushed `Scaffold` in `FinanceThemeScope`; inspect `DailyFinanceCloseCard` in Stage 0.3 to decide whether Finance wraps/presents Daily Close using a Finance-scoped card variant or preserves its `DaywellCard` semantics inside Finance.

---

## 8. Existing Behavior and Compatibility Requirements

All Finance pilot changes **must** preserve the following verified behaviors (`Implemented` unless noted):

| Requirement Area | Current Verified Implementation | Compatibility Constraint for Pilot |
| :--- | :--- | :--- |
| **Android Back Navigation** | `PopScope(canPop: false)` in `DaywellAdaptiveScaffold` + `DaywellShellController.handleSystemBack()` enforcing 5-tier priority (modal/navigator → secondary route → module handler → tab history → double-back exit at `Today`). Finance registers `_handleFinanceBack` (drawer → setup wizard step → people balances selection → `_destinationHistory`). | Never break `PopScope(canPop: false)`, `AppStateManager`/`FinanceView` back handler registration, or modal root-Navigator back dismissal (including dirty-form `DaywellUnsavedChangesDialog` protection in `FinanceComposerSheet`). |
| **Android Permissions & SMS** | `AndroidManifest.xml` declares `POST_NOTIFICATIONS`, `SCHEDULE_EXACT_ALARM`, `USE_EXACT_ALARM`, `RECEIVE_BOOT_COMPLETED`, `VIBRATE`, `READ_SMS`, `RECEIVE_SMS`. `AndroidSmsInboxService` (`com.example.personalmanagement/sms_inbox`) + `SmsReceivedBroadcastReceiver` + `SmsInboxScanWorker` / `SmsImmediateScanWorker` scan CBE/Telebirr/BOA drafts locally. | Preserve runtime SMS permission request/status UI (`FinanceSmsDraftsSheet`), local draft review flows, and `MainActivity` foreground catch-up scan hooks on app resume. |
| **Local Notifications & Deep-Link Tap Routing** | `LocalNotificationService` (`flutter_local_notifications` + `com.example.personalmanagement/notifications`) + `NotificationsController` route notification taps in `MainDaywellScreen` (`_drainPendingNotificationTapRoute`) into `finance`, `smsDrafts`, `tasks`, `calendar`, and `dailyRhythm`. | Keep `FinanceView` destination switching and `smsDrafts` opening reachable via `AppStateManager`/`FinanceView` callbacks triggered from `MainDaywellScreen`. |
| **Share Sheets & Android Intents** | `MainActivity` (`launchMode="singleTop"`) handles `android.intent.action.SEND` (`text/plain`) and Home-Screen `QuickCaptureWidgetProvider` via `com.example.personalmanagement/quick_capture`. `BackupView`, `NoteMarkdownIoService`, and `ProjectPackageIoService` use `share_plus` (`Share.shareXFiles` / `Share.share`). | Keep `QuickCaptureDialog` buffering/dedup and `onOpenExpenseComposer` handoff to `FinanceComposerSheet` intact. Do not alter `MainActivity` intent handling or `share_plus` file sharing. |
| **SAF File Pickers** | `file_picker` is **not** used in `flutter_app/`. Android SAF `ACTION_OPEN_DOCUMENT` is implemented natively via `MethodChannel('com.example.personalmanagement/project_package')` (`openDocument`) in `MainActivity.kt` & `ProjectPackageIoService`. | Do not assume `file_picker` exists or alter `com.example.personalmanagement/project_package` without explicit approval. |
| **100% Offline-First Persistence & Finance Invariants** | Authoritative Drift SQLite (`schemaVersion => 18`), integer minor-unit `cents` (`1 ETB = 100 cents`), balanced double-entry `JournalEntry` postings, immutable void/supersede chains, ETB currency isolation (Stage 2.2), and `.daywell` v2 SHA-256 backups. | Zero schema, Drift table, controller, double-entry engine, ETB rule, or backup format changes are allowed in UI migration stages (`ADR-021`, `finance-pilot-track.md`). |
| **Module State Preservation** | `DaywellAdaptiveScaffold` preserves visited tab `State` inside `Visibility(maintainState: true, child: IndexedStack(...))` across tab switches and `<600dp` ↔ `>=600dp` resizes (`HeroMode(enabled: isActiveTab)`). | Preserve exact `IndexedStack` structure and `HeroMode` wrapping in `DaywellAdaptiveScaffold`; if `FinanceView` adopts `FinanceThemeScope`, ensure the wrapper sits cleanly inside `FinanceView` so `FinanceView`'s `State` identity never resets across breakpoint resizes. |
| **Phone & Wide-Screen Responsiveness + Accessibility** | Shell switches `<600dp` `NavigationBar` ↔ `>=600dp` `NavigationRail` (scrollable on `<520dp` height); `FinanceView` switches `<840dp` `Drawer` ↔ `>=840dp` inline `FinanceWorkspaceNavPanel`; `48dp` minimum interactive targets; verified up to `2.0x` text scale & `320dp` width + TalkBack semantics & keyboard Tab focus. | Maintain `<600dp` shell, `<840dp` Finance workspace drawer/sidebar parity, `48dp` touch targets, `>= 4.5:1` text / `>= 3.0:1` outline contrast, Ethiopic script fallbacks (`Noto Sans Ethiopic` / `Noto Serif Ethiopic`), and clean semantics on every new Finance component. |
| **UI Consistency Gate (`npm run check-ui`)** | `scripts/check_ui_consistency.mjs` requires zero raw `Color(0x...)`, zero unallowlisted `Colors.*` across `flutter_app/lib/ui/**/*.dart`, exact `design_tokens.json` ↔ `shared_foundation.dart` parity, and presence of all 16 `Daywell*` widget declarations under `ui/widgets/`. | Every new token must be added to `shared_foundation/design_tokens.json` and synced via `npm run sync-foundation`; zero raw hex colors or `Colors.*` (except `Colors.transparent`) in any new/edited Finance Dart file; keep all 16 `Daywell*` declarations intact. |

---

## 9. Relevant Tests and Verification Status

### 9.1 Existing Shell, Theme & Shared-UI Test Suites (`flutter_app/test/`)

| Test File | Verified Coverage | Isolation Sensitivity to Future Pilot Changes |
| :--- | :--- | :--- |
| `daywell_shell_test.dart` (1,267 lines) | `DaywellThemeController`, `DaywellShellController`, destination registry order, `DaywellShellStatusView` failure/retry, FAB `HeroMode` across Tasks/Notes/Backup, `State` preservation across `412x840` ↔ `900x700` resizes, Dashboard/More/Backup/Projects routing, `PopScope` back unwinding, short wide landscape `NavigationRail` (`700x380`), `QuickCaptureDialog` cold/warm buffering & dedup, `CalendarPlaceholderView`, Stage 4 double-back exit | Fails if `DaywellAdaptiveScaffold` loses `IndexedStack` state identity, breaks `HeroMode`, changes `MoreView`/`NavigationRail` labels, or modifies `NavigationBar` destinations. |
| `app_back_navigation_test.dart` (840 lines) | App-wide Android back priority order across Tasks/Projects/Calendar/More/Backup/Notes and **Finance** (`FinanceSetupWizard` step-back, `FinanceWorkspaceNavPanel` drawer toggle, `FinanceOverviewTab`/`TransactionsTab`/`ReportsTab` history back), plus `DaywellUnsavedChangesDialog` protection for `QuickCaptureDialog`, Task modal, Calendar modal, `FinanceComposerSheet`, and Notes split-view | Fails if `FinanceView` back handler stops unwinding setup/drawer/tabs, or if `FinanceComposerSheet` drops `DaywellUnsavedChangesDialog` (or changes Discard button/semantics without updating its flow). |
| `daywell_theme_test.dart` (564 lines) | `DaywellTheme.light`/`dark` `ColorScheme` & `DaywellSemanticColors` token values, `DaywellTypography` font sizes & `Noto Sans/Serif Ethiopic` fallbacks, all 14 `DaywellComponentThemes` properties (`elevationNone`, `RoundedRectangleBorder`, `InputDecorationTheme.filled`, `SnackBarBehavior.floating`, `inherit: false`), `AnimatedTheme` switching, **WCAG AA contrast (`>=4.5:1` text, `>=3.0:1` outline)**, `DaywellThemeShowcase` light/dark & `2.0x` text scale | Fails **immediately** if global `DaywellTheme`, `DaywellTypography.buildTextTheme`, or `DaywellComponentThemes` are altered without preserving existing assertions. Reinforces keeping global `DaywellTheme` untouched and scoping Finance theme overrides. |
| `daywell_shared_primitives_test.dart` (1,208 lines) | All `DaywellButton` variants (`48dp` target, loading/disabled), `DaywellIconButton` (`48x48`), `DaywellCard`, `DaywellSectionHeader`, `DaywellEmptyState`, `DaywellTextField`, `DaywellSearchField` controller lifecycle, `DaywellDropdownField`, `DaywellSwitchTile`/`CheckboxTile`/`RadioTile`, `DaywellStatusBadge`, `DaywellStatusBanner`, `DaywellLoadingIndicator`, `DaywellProgressBar` (NaN/clamp), SemanticsNodes, unbounded horizontal constraints, `320px` @ `2.0x` text scale, keyboard Tab/Enter focus | Fails if existing `Daywell*` primitives change behavior, minimum hit sizes, or semantics. Confirms additive components in Stage 3 are safer than mutating existing primitives. |
| `daywell_shared_patterns_test.dart` (769 lines) | `DaywellSectionContainer`, `DaywellContentState` (4 states), `DaywellSearchFilterBar` (`wrap` & `horizontalScroll`), `DaywellConfirmationDialog`, `DaywellThemeShowcase` Stage 3.5 @ `2.0x` text scale, `568x320` compact landscape dialog scrollability | Protects composed shared patterns across light/dark and extreme viewport/text-scale edges. |
| Finance & Workspace Navigation Tests (discovered, not deeply audited per Stage 0.2 scope) | `stage_f2_workspace_nav_primitives_test.dart`, `stage_f4_finance_navigation_test.dart`, `stage_f5_finance_workspace_nav_panel_test.dart`, `stage_f6_finance_plan_initial_section_test.dart`, `stage_f7b_finance_transactions_view_mode_test.dart`, `stage_f8b_finance_reports_view_mode_test.dart`, `stage_f9b_finance_balance_check_mode_test.dart`, `stage_f9c_finance_categories_mode_test.dart`, `stage_f10b_finance_sms_drafts_mode_test.dart`, `stage_f11b_finance_workspace_content_host_test.dart`, `stage_f11c_finance_workspace_shell_test.dart`, `post_f11c_finance_integration_corrections_test.dart`, `shared_design_tokens_test.dart` | Should be audited/checked in Stage 0.3 and updated only alongside Finance UI changes in Stage 4. |

### 9.2 Verification Status (Honest Environment Reporting)
- **Node.js Governance Checks (Available Locally):** `npm run check-foundation`, `npm run check-architecture`, `npm run check-migrations`, `npm run check-ui`, `npm test`, `npm run lint` run in this Linux container (`Node.js` environment).
- **Flutter / Dart / Android SDK (Unavailable Locally — `Unverified` at runtime in this session):** `which flutter dart java` confirmed neither `flutter`, `dart`, nor `java` is installed in this container. Therefore, all Flutter code findings (`flutter_app/lib/**`, `flutter_app/test/**`) are verified via **static inspection only**; `flutter analyze`, `flutter test`, and Gradle APK builds run exclusively in `.github/workflows/android.yml` or local Android/Flutter dev machines.

---

## 10. Recommendations for Subsequent Finance Pilot Stages

1. **Stage 0.3 (Finance-Specific Audit):**
   - Deep-audit `flutter_app/lib/ui/screens/finance/**`, `flutter_app/lib/ui/widgets/finance/**`, `finance_shared_widgets.dart`, `finance_navigation.dart`, `FinanceView`, and Finance widget tests.
   - Map every Finance call site of shared `Daywell*` primitives (`202` `DaywellButton`, `80` `DaywellCard`, `53` `DaywellTextField`, `42` `DaywellDropdownField`, `89` `DaywellStatusBadge`, `82` `DaywellStatusBanner`, `10` `DaywellConfirmationDialog`, `5` `DaywellUnsavedChangesDialog`) and `showModalBottomSheet` (`24` Finance sheet calls) so Stage 4 replacement is exhaustive.
   - Explicitly audit `DailyFinanceCloseCard` inside `FinanceTransactionsTab` and Dashboard's `FinanceTransactionDetailSheet.show` entry point.
2. **Stage 1 (Design Foundations — Finance-Scoped):**
   - **1.1–1.3:** Add iOS-inspired grouped-surface, hairline separator, inset padding, corner-radius, and clean sans-serif display/navigation typography tokens into `/shared_foundation/design_tokens.json` and run `npm run sync-foundation` so `check-ui` parity stays green without breaking existing `SharedDesignTokens` entries.
   - **1.4 (`DaywellFinanceTheme` / `FinanceThemeScope`):** Implement a Finance-scoped theme wrapper deriving light/dark iOS-inspired Finance surfaces, typography, and component overrides *only* for subtrees wrapped in `FinanceThemeScope`, leaving `DaywellTheme.light`/`dark` and `daywell_theme_test.dart` completely intact.
   - **1.7 (Conditional Dependencies):** Evaluate whether `pull_down_button` (noting potential discontinued/maintenance status) or `flutter_slidable` is genuinely needed vs. lightweight native Flutter widgets (`Cupertino*` / `Dismissible` / `MenuAnchor`), and defer any dependency addition until explicit owner approval of the exact package and version.
3. **Stage 2 (Shell & Navigation — Pilot 2.3 & 2.5 Only):**
   - Leave `DaywellAdaptiveScaffold` (`NavigationBar`, `NavigationRail`, `PopScope`), `MainDaywellScreen`, and `MaterialApp` theme/system bars untouched (deferring `2.1`, `2.2`, `2.4`).
   - **2.3 (Finance Navigation Bar):** Redesign `FinanceView`'s internal `AppBar` + drawer/sidebar header inside `FinanceView` & `FinanceWorkspaceNavPanel` (keeping `<840dp` drawer / `>=840dp` sidebar + `NavToggle` / `QuickCapture` / `More & Settings` parity).
   - **2.5 (Finance Sheet Presentation):** Create a centralized `showFinanceModalSheet<T>(...)` helper that wraps modal content in `FinanceThemeScope` and sets explicit iOS-inspired rounded sheet shape, drag handle, header bar, and background color — solving the root-`Navigator` `BuildContext` boundary for both `FinanceView` modals and Dashboard/QuickCapture-triggered Finance sheets.
4. **Stage 3 (Additive Shared Components for Finance):**
   - Introduce additive components (e.g., `DaywellGroupedSection`, `DaywellGroupedRow`, `DaywellSheetHeader`, `DaywellSegmentedSwitch`, `DaywellIosActionSheet` / confirmation sheet, `DaywellSearchBarIos`) alongside existing `shared_ui_widgets.dart` widgets.
   - **Never** modify, rename, or remove the 16 `Daywell*` classes enforced by `scripts/check_ui_consistency.mjs`, and never break `Colors.*` / hex-literal lint rules.
   - Preserve `48dp` interactive hit boxes, `2.0x` text scaling without overflow, TalkBack semantics, and `DailyRhythm` / non-Finance tests.
5. **Stage 4 (Finance Implementation):**
   - Wrap `FinanceView`'s `Scaffold` and `FinanceMoreTab`'s pushed `MaterialPageRoute` in `FinanceThemeScope`.
   - Migrate Finance screens and modals (`Overview`, `Transactions`, `Accounts`, `Plan`, `Reports`, `Categories`, `Balance Check`, `SMS Drafts`, `People & Balances`, `Setup Wizard`, `ComposerSheet`, `TransactionDetailSheet`) onto the additive Stage 3 components while preserving all double-entry ledger, ETB, SMS draft, and back-stack invariants (`app_back_navigation_test.dart`, `stage_f*` tests).
6. **Stages 9–11 (Polish, Testing & Owner Phone Review Gate):**
   - Add Finance-scoped contrast (`>=4.5:1`), `2.0x` text scale, `320dp` narrow, `<600dp` vs `>=840dp`, dark mode, and back-navigation widget tests alongside a clean regression sweep showing **zero** visual or behavioral changes to non-Finance modules.
   - Require device testing on the owner's actual Android phone and explicit owner approval before expanding Stages 2.1/2.2/2.4 or Stages 5–8.

---

## 11. Unresolved Questions and Limitations

1. **Cross-Boundary Modal Appearance (`DashboardView` & `QuickCaptureDialog`):**
   - *Finding:* Tapping a transaction on `Today` (`DashboardView`) calls `FinanceTransactionDetailSheet.show` via `MainDaywellScreen`, and routing an expense from `QuickCaptureDialog` opens `FinanceComposerSheet.show`.
   - *Question for Stage 0.3 / Owner:* Should those two entry points adopt the new iOS-inspired Finance sheet styling even when opened from `Today` or non-Finance tabs (recommended, since they are Finance-owned workflows), or remain visually identical to non-Finance sheets when triggered outside the Finance tab?
2. **Design System & Typography Conflict (`ADR-005` / `ui-design-system.md` vs. `ADR-021`):**
   - `SharedDesignTokens` currently ties `typeDisplay` and `typeHeading` to `serif` (`Noto Serif Ethiopic`), whereas iOS-inspired navigation headers typically favor clean sans-serif display/title weights. Confirm in Stage 1.1–1.2 whether Finance pilot adds opt-in iOS typography tokens inside `design_tokens.json` (while preserving existing serif tokens for non-Finance) and update `docs/architecture/ui-design-system.md` in the same stage as required by `AGENTS.md`.
3. **Conditional Package Status (`Stage 1.7`):**
   - `ADR-021` conditionally cites `pull_down_button` and `flutter_slidable ^4.0.3` as candidate packages pending pub.dev status and owner approval. Verify current `pub.dev` maintenance status (`pull_down_button` vs. native `MenuAnchor` / `CupertinoContextMenu`) and Android APK size impact before requesting approval.
4. **Root-Only `showModalBottomSheet` Context Inheritance:**
   - Because Flutter's `showModalBottomSheet` uses the root `Navigator`'s overlay above `FinanceView`, **every** Finance sheet and dialog (`showDialog`, `showModalBottomSheet`, `Navigator.push`) must explicitly re-inject `FinanceThemeScope` (or explicit styling) rather than assuming `FinanceView`'s `Theme` descendant propagates automatically.
5. **`DaywellThemeController` Persistence:**
   - `DaywellThemeController` (`daywell_theme_controller.dart`) does not yet persist `ThemeMode` across cold app restarts. Keep this out of Finance pilot scope unless explicitly requested, but note it during dark-mode phone testing (Stage 10/11).
6. **Runtime Verification Limitation in This Container:**
   - Local environment lacks Flutter SDK, Dart CLI, Java/Android SDK, and an Android device/emulator. Dynamic widget layout, `ThemeExtension` lerping, TalkBack focus traversal, and real Android status/navigation-bar contrast remain `Unverified` until run in CI (`.github/workflows/android.yml`) and on the owner's Android phone.
