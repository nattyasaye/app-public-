# Daywell — Finance-Only UI Migration Pilot Execution Track

> **Governance Anchor:** [`PROJECT_CONSTITUTION.md`](../../PROJECT_CONSTITUTION.md) · [`ADR-021` (`accepted` 2026-12-17)](../architecture/decisions/ADR-021-ios-design-principles-ui-migration.md) · [`ADR-003`](../architecture/decisions/ADR-003-finance-v7-double-entry-and-etb-isolation.md) · [`ADR-005`](../architecture/decisions/ADR-005-canonical-ui-authority-and-parity.md) · [`ADR-007`](../architecture/decisions/ADR-007-mandatory-backward-compatibility.md) · [`ADR-020`](../architecture/decisions/ADR-020-retire-web-preview-flutter-sole-app.md)  
> **Document Role:** Formal execution addendum recording the owner-approved **Finance-only UI migration pilot** (approved scope change dated **2026-12-17**; `ADR-021` accepted by the owner on **2026-12-17** with the Finance-only pilot restriction and owner-controlled expansion gate intact), amended on **2026-12-17** with (a) the owner-approved **Finance Phone Navigation Design** (`§3A`, Stage 2.3) and (b) the owner-approved **Stage 4 SMS Workflow Amendment** (`§3B`, documentation-only planning amendment; Stage 4 has **not** started and zero application code changed for Stage 4).  
> **Current Execution State:** **Stage 0 documentation/audits (`0.1`, `0.2`, `0.3`, `0.6`), `Stage 1` (`1.1`–`1.7`), `Stage 2` (`2.3` & `2.5`), `Stage 3` (`3.1`–`3.8`), `Stage 4.1` (Finance Workspace & Shared Finance Widgets, `§3L`), `Stage 4.2` (Finance Overview Tab, `§3M`), `Stage 4.3` (Finance Transactions Tab & Detail Sheet, `§3N`), `Stage 4.4` (Transaction Composer & Account Setup Wizard, `§3O`), `Stage 4.5a` (Finance Account Carousel & Account Cards, `§3P`), `Stage 4.5b` (Swipeable Account Workspace & Embedded Account Transaction History, `§3Q`), `Stage 4.5c` (Accounts Workspace Assembly and Polish, `§3R`), the separately approved Finance-Specific Header Cleanup (`§3S`), `Stage 4.6` (Plan Workspace UI Migration — Bills & Commitments, Budgets, Savings Goals, and Recurring Rules, `§3T`), `Stage 4.7` (Reports Workspace UI Migration — Period Comparisons, Category Rollups, Budgets/Savings Snapshots, Detailed Statements, Audit & Export Hub, `§3U`), `Stage 4.8` (Finance More Workspace UI Migration — Planning/SMS Entry Cards, Balance Check, Categories Manager, Advanced Tools & Setup, `§3V`), `Stage 4.9` — SMS Drafts Consolidation (`§3Y`, Unified SMS Review Experience), `Stage 4.9` — People & Balances (`§3Z`, Unified Payables & Receivables Workspace), and `Stage 4.10` — People & Balances Refinement (`§3AA`) are implemented in source/docs (Flutter SDK `flutter pub get`/`flutter analyze`/`flutter test`, release APK size delta, Git branch/commit history, and real-device OEM testing pending CI / device verification).** **Stage `4.11+` has NOT started.** Non-Finance modules and global `DaywellTheme` / `DaywellComponentThemes` / non-Finance `DaywellAdaptiveScaffold` appearance remain completely unchanged.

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
| **2.2** | **Deferred** | `Deferred` | Global bottom tab bar / `DaywellAdaptiveScaffold` (`NavigationBar` `<600dp`, `NavigationRail` `>=600dp`, 5 primary destinations: `Today`, `Tasks`, `Calendar`, `Notes`, `Finance`) stays visually and behaviorally unchanged until expansion approval. |
| **2.3** | **Adapted to Finance (Amended 2026-12-17)** | `Code Implemented (Node verified; Flutter CI & device check pending)` | Implemented Finance-scoped `<840dp` phone navigation per **§3A Approved Finance Phone Navigation Amendment** (`finance_phone_navigation.dart`, `finance_view.dart`, `finance_navigation.dart`, contextual shortcuts in `finance_overview_tab.dart` / `finance_accounts_tab.dart` / `finance_workspace_content_host.dart`, plus `stage23_finance_phone_navigation_test.dart`): kept the 5-tab global bottom bar (`NavigationBar` `<600dp` / `NavigationRail` `>=600dp`) visible and unchanged; kept `>=840dp` `FinanceWorkspaceNavPanel` 15-destination sidebar unchanged; on `<840dp`, replaced the hamburger/drawer with Finance Large Title + `More` action + 4-section segmented control (`Overview`, `Transactions`, `Accounts`, `Plan`, with accessible picker fallback at narrow widths / large text scales), dedicated `More` screen (`People & Balances`, `SMS Drafts` badge, `Reports & Statements`, `Categories`, `Balance Check`, `Voided Entries`, conditional `Legacy Archive`, `Audit & Exports`, `Re-open Account Setup`), contextual shortcuts (`Owed to You` -> `People & Balances`, `Accounts` -> `Balance Check`, `Transactions` -> `SMS Drafts`), non-push primary switching, and predictable Android `PopScope` / `PeopleBalancesBackHandler` / `FinanceSetupWizard` unwinding. *(Supersedes the earlier Stage 0/2.3 `<840dp` drawer-header assumption without modifying `ADR-021`.)* |
| **2.4** | **Deferred** | `Deferred` | Global route transition changes across the shell/navigator are **deferred** until expansion approval. |
| **2.5** | **Adapted to Finance** | `Code Implemented (Node verified; Flutter CI & device check pending)` | Implemented reusable token-driven `showDaywellSheet<T>` helper (`flutter_app/lib/ui/widgets/patterns/daywell_sheet.dart`, exported via `shared_ui_widgets.dart`) with grabber, `sheetTopRadius`, scrim barrier, `SafeArea`, keyboard inset adaptation, `DraggableScrollableSheet` detents, `Future<T?>` return preservation, and unified Back/drag/overscroll unsaved-edit confirmation (`DaywellUnsavedChangesDialog`), and piloted it on **one** Finance sheet (`FinanceOverviewTab._showBreakdownSheet`, see `§3C`) while keeping the remaining 23 Finance sheets, global `BottomSheetThemeData`, and all non-Finance sheets unchanged. *(Note: per **§3B**, Stage 4 everyday SMS draft review uses a **dedicated review screen** in the `Transactions` flow rather than a bottom sheet.)* |

### Stage 3 — Shared Components (Additive Coexistence)

| Sub-Stage | Pilot Disposition | Status | Scope & Execution Notes |
| :---: | :--- | :---: | :--- |
| **3.1** | **Retained as Additive Components (Grouped Lists & Cards)** | `Code Implemented (Node verified; Flutter CI pending)` | Implemented additive `DaywellGroupedSection` (`daywell_grouped_section.dart`) and `DaywellListRow` (`daywell_list_row.dart`) exported via `shared_ui_widgets.dart`, plus backward-compatible options on `DaywellCard`, `DaywellSectionHeader`, and `DaywellSectionContainer` (`§3D`) with dedicated widget tests (`daywell_grouped_list_and_card_test.dart`). Existing non-Finance defaults, accounting/SMS behavior, and Stage `3.3–3.8` remain untouched. |
| **3.2** | **Retained as Additive Components (Buttons)** | `Code Implemented (Node verified; Flutter CI pending)` | Improved `DaywellButton` (`daywell_button.dart`, exported via `shared_ui_widgets.dart`) additively with `DaywellButton.finance`, `DaywellFinanceButtonVariant` (`filled`, `tinted`, `gray`, `plain`, `destructive`), `DaywellFinanceButtonSize` (`large`, `medium`, `small`), `enabled`, callback-suppressing `isLoading`, `>=48dp` padded touch targets, and dedicated widget tests (`daywell_finance_button_test.dart`), plus small isolated adoption on `FinanceOverviewTab._showBreakdownSheet` `'Close'` (`§3E`). Existing `DaywellButton` callers, non-Finance FABs, and `DaywellIconButton` remain unchanged. |
| **3.3** | **Retained as Additive Components (Text Fields, Search & Dropdowns)** | `Code Implemented (Node verified; Flutter CI pending)` | Extended `DaywellTextField`, `DaywellSearchField`, and `DaywellDropdownField` (`§3F`, exported via `shared_ui_widgets.dart`) additively with Finance-scoped constructors (`DaywellTextField.finance`, `DaywellFinanceTextFieldStyle`, `DaywellSearchField.finance`, `DaywellDropdownField.finance`, `DaywellFinanceDropdownStyle`), Cancel callback isolation, caller-picker & native-items dropdown modes, clear controls, and dedicated widget tests (`daywell_finance_inputs_test.dart`). Existing non-Finance defaults, `DaywellSearchFilterBar`, Finance forms, accounting/SMS workflows, and Stage `3.4–3.8` remain untouched. |
| **3.4** | **Retained as Additive Components (Selection Controls)** | `Code Implemented (Node verified; Flutter CI pending)` | Extended `DaywellSwitchTile`, `DaywellCheckboxTile`, and `DaywellRadioTile` additively with `.finance` grouped-row constructors, and added `DaywellSegmentedControl` (`DaywellSegmentOption`) and `DaywellStepper` (`§3G`, exported via `shared_ui_widgets.dart`, plus `DaywellIcons.remove`) with dedicated widget tests (`daywell_finance_selection_controls_test.dart`). Existing non-Finance defaults, `FinancePhoneSectionControl`, Finance forms, accounting/SMS workflows, and Stage `3.5–3.8` remain untouched. |
| **3.5** | **Retained as Additive Components (Date, Time & Option Pickers)** | `Code Implemented (Node verified; Flutter CI pending)` | Added Finance-scoped `datePickerTheme`/`timePickerTheme` in `DaywellFinanceTheme`, anchored `FinanceUiFormatters.pickCalendarDate` `currentDate` to Ethiopia `UTC+3` (`CalendarDate.today()`) + added `pickTimeOfDay`, and created additive `DaywellDatePickerField`, `DaywellTimePickerField`, `DaywellCalendarMonthSelector` (Ethiopian 13-month + Pagume `5/6` & Gregorian leap support via `CalendarDate`/`EthiopianDate`), `DaywellOptionPicker`/`DaywellOptionItem`/`showDaywellOptionPicker`, and `DaywellIcons.time` (`§3H`, exported via `shared_ui_widgets.dart`, tested in `daywell_finance_pickers_test.dart`). Global `DaywellTheme`, `CalendarView`, `TasksView`, `NotificationsSettingsScreen`, and Stages `3.6–3.8` remain untouched. |
| **3.6** | **Retained as Additive Components (Dialogs, Menus & Notifications)** | `Code Implemented (Node verified; Flutter CI pending)` | Added Finance-scoped `popupMenuTheme`, `DaywellConfirmationDialog.finance`, `DaywellUnsavedChangesDialog.finance`, `DaywellMessageDialog` (`.finance` / `showFinanceInfo` / `showFinanceError`), `DaywellMenuAction`, `DaywellContextMenuButton` (`.finance` over native `PopupMenuButton`, zero `pull_down_button`), `DaywellActionSheet` (`.finance` / `showDaywellActionSheet` over `showDaywellSheet`), `DaywellFinanceFeedbackToast` / `DaywellFinanceFeedback`, `DaywellStatusBadge.finance` / `.financeStatus` (`DaywellFinanceStatusKind`), `DaywellStatusBanner.finance`, and `finance_modal_theme.dart` helpers (`§3I`), adopted cleanly at small representative Finance call sites (`FinanceInfoButton`, `FinanceAccountsTab` card overflow/badges, `FinanceTransactionsTab` Daily Finance Close toast, `FinanceOverviewTab` banners, `showDaywellSheet` dirty prompt) with dedicated widget tests (`daywell_finance_dialogs_menus_feedback_test.dart`). Notification scheduling/channels, accounting/SMS workflows, non-Finance defaults, and Stages `3.7–3.8` remain untouched. |
| **3.7** | **Retained as Additive Components (Loading, Empty & Error States)** | `Code Implemented (Node verified; Flutter CI pending)` | Added Finance-scoped `DaywellLoadingIndicator.finance` (`DaywellFinanceLoadingPresentation`: `inline`, `section`, `fullContent`), `DaywellProgressBar.finance`, `DaywellEmptyState.finance` (optional icon, description, primary/secondary `DaywellButton.finance` actions, `compact` / `grouped` variants), `DaywellErrorState` / `.finance` (`DaywellErrorState.sanitizeDisplayMessage` filtering internal SQL/stack/path leaks, optional Retry only when supported), and `DaywellContentState.finance` (`§3J`), adopted at a small representative Finance set (`FinanceView`, `PeopleBalancesWorkspace`, `FinanceAccountsTab`, `PeopleBalancesCards`, `FinanceSetupWizard`) with focused tests (`daywell_finance_states_test.dart`). Skeleton placeholders were intentionally omitted because Finance hydrates local SQLite once before setup-vs-workspace branching and switches tabs synchronously. Non-Finance defaults and Stage `3.8` remain untouched. |
| **3.8** | **Component Showcase, Tests and Documentation** | `Code Implemented (Node verified; Flutter CI pending)` | Audited Stages `3.1`–`3.7`, aligned `DaywellOptionPicker` Finance empty/no-match states onto `DaywellEmptyState.finance(compact: true, grouped: true)`, added developer-only `DaywellFinanceShowcase` (`daywell_finance_showcase.dart`, reachable from `DaywellThemeShowcase` without altering ordinary navigation or theme settings), added consolidated regression/showcase suite `daywell_finance_stage3_consolidated_test.dart`, and published `docs/ui-migration/stage-3-finance-component-reference.md` (`§3K`). *(Note: earlier table wording referenced additive swipe-action row adoption via Stage 1.7's pinned `flutter_slidable: 4.0.3`; swipe-action row integration remains preserved cleanly for Stage `4` / Stage `9` when transaction/draft rows are migrated.)* |

### Stage 4 — Finance (Main Pilot Implementation Stage)

| Sub-Stage | Pilot Disposition | Status | Scope & Execution Notes |
| :---: | :--- | :---: | :--- |
| **4.1** | **Retained (Finance Workspace & Shared Finance Widgets)** | `Code Implemented (Node governance verified; Flutter CI pending)` | Added Finance-scoped `DaywellNavBar.finance`, updated `FinanceView` phone/wide navigation chrome (Stage 4.1 originally preserved `+ Record`, `Quick Capture`, and `More & Settings` visibility; header `+ Record` & `Quick Capture` were subsequently hidden in the separately approved Finance-Specific Header Cleanup, `§3S`), backed `FinancePhoneSectionControl` with `DaywellSegmentedControl.finance` (+ Finance picker fallback), migrated `FinancePhoneMoreScreen` onto `DaywellGroupedSection`/`DaywellListRow`/`DaywellStatusBadge.finance`, aligned `FinanceWorkspaceNavPanel` onto Finance grouped/hairline tokens, restyled `FinanceSharedWidgets` (`FinanceInfoButton`, `FinanceAmountText`, `FinanceMetricRow`, `FinanceStatCell`, `FinanceSectionBar`, `FinanceCollapsibleCard`, `FinanceOverflowMenuButton`, plus additive `FinanceAmountTone` and `FinanceSummaryTile`) using Stage 3 primitives and `tabularFigures()`, registered all 6 Stage 4.1 files under `flutter.iosMigrated`, and added `stage41_finance_workspace_and_shared_widgets_test.dart` (`§3L`). |
| **4.2** | **Retained (Finance Overview Tab)** | `Code Implemented (Node governance verified; Flutter CI pending)` | Restyled `FinanceOverviewTab` (`flutter_app/lib/ui/screens/finance/finance_overview_tab.dart`) onto `groupedBackground`/`groupedSecondaryBackground` surfaces, DPR-aware `DaywellHairline` borders, `DaywellButton.finance` horizon/Breakdown/Reset/Quick Actions (`>=48dp` targets), `DaywellStatusBadge.finance` shortfall & `SMS differs` indicators, `DaywellProgressBar.finance` Top Spending bars, `DaywellEmptyState.finance` empty Accounts state, `DaywellGroupedSection` + `DaywellListRow` Accounts snapshot (+ `View All N Accounts` row), `FinanceCollapsibleCard` Legacy Archive, polished `showDaywellSheet` Breakdown dialog, standalone `FinanceThemeScope` safety, `flutter.iosMigrated` registration, and `stage42_finance_overview_tab_test.dart` (`§3M`). Preserves all calculations, `Owed to You` key, existing Overview SMS draft triggers (until `4.3`/`4.9`), and non-Finance isolation. |
| **4.3** | **Retained (Finance Transactions Tab & Detail Sheet)** | `Code Implemented (Node governance verified; Flutter CI pending)` | Restyled `FinanceTransactionsTab` (`flutter_app/lib/ui/screens/finance/finance_transactions_tab.dart`) and `FinanceTransactionDetailSheet` (`flutter_app/lib/ui/widgets/finance/finance_transaction_detail_sheet.dart`) onto Finance grouped surfaces, `DaywellSearchField.finance`, `DaywellSegmentedControl.finance`, `showDaywellOptionPicker`, `DaywellSwitchTile.finance`, `DaywellGroupedSection`/`DaywellListRow`, `DaywellStatusBadge.finance`/`DaywellStatusBanner.finance`, `FinanceAmountText`, `FinanceCollapsibleCard`, `DaywellLoadingIndicator.finance`/`DaywellErrorState.finance`/`DaywellEmptyState.finance`, and `showDaywellSheet(useFinanceTheme: true)` (detail, manual split portion, dirty-guarded void, and dirty-guarded refund sheets), registered both files under `flutter.iosMigrated` (zero exemptions), updated affected tests, and added `stage43_finance_transactions_and_detail_test.dart` (`§3N`). Preserves all existing filtering, date grouping, voided/legacy view modes, SMS draft entry point (`4.9`), accounting invariants, and non-Finance isolation. |
| **4.4** | **Retained (Transaction Composer & Account Setup Wizard)** | `Code Implemented (Node governance verified; Flutter CI pending)` | Restyled `FinanceComposerSheet` (`flutter_app/lib/ui/screens/finance/finance_composer_sheet.dart`) onto `showDaywellSheet(useFinanceTheme: true)` with dirty-exit interception (`hasUnsavedChanges` / `onSaveUnsavedChanges` + standalone `PopScope`), two grouped `DaywellSegmentedControl<FinanceComposerMode>.finance` selectors (`Everyday` + `Shared & Loans`), Amount hero `DaywellGroupedSection` with tabular `FinanceAmountText` preview, conditional Account/Destination/Category/Fee/Party/Due-Date/Dates sections (`DaywellTextField.finance`, `DaywellDropdownField.finance`, `DaywellDatePickerField.finance`, `DaywellButton.finance`, `DaywellStatusBanner.finance`, `DaywellIcons`), and sticky hairline footer; restyled `FinanceSetupWizard` (`flutter_app/lib/ui/screens/finance/finance_setup_wizard.dart`) into a Finance-scoped guided 4-step flow (`Step 1` add/quick-start prompt -> `Step 2` per-account details -> `Step 3` staged accounts/add-another -> `Step 4` starting-balance summary & confirmation) preserving step-back, zero-balance skipping, non-premature posting, and retry idempotency; registered both files under `flutter.iosMigrated` (zero exemptions; `iosMigratedCount == 11`), updated affected existing composer/back-nav tests, and added `stage44_finance_composer_and_setup_wizard_test.dart` (`§3O`). Preserves all double-entry posting builders, fee responsibility, ETB isolation, SMS, People & Balances accounting, and non-Finance isolation. |
| **4.5a** | **Retained (Finance Account Carousel & Account Cards)** | `Code Implemented (Node governance verified; Flutter CI pending)` | Added `FinanceAccountCarousel` & `FinanceAccountCard` (`flutter_app/lib/ui/widgets/finance/finance_account_carousel.dart`) using built-in `PageView.builder` + `PageController` (zero carousel packages), adaptive `viewportFraction`, `>=48dp` Previous/Next `DaywellIconButton`s, restrained page-position indicator dots, `Switch` `showDaywellOptionPicker(useFinanceTheme: true)` picker, and selected-account `DaywellGroupedSection` / `DaywellListRow` action rows; restyled `FinanceAccountsTab` (`flutter_app/lib/ui/screens/finance/finance_accounts_tab.dart`) summary card, `DaywellStatusBanner.finance`, `FinanceSectionBar`, `DaywellButton.finance` actions, archived cards, and legacy read-only rows while preserving `Available to Spend`, Vault protection, credit-card liability/prepaid rules, SMS discrepancy badges, and existing detail/edit/starting-balance/archive/delete workflows; wired selected-account preservation across destination navigation via `FinanceView` + `FinanceWorkspaceContentHost` + `PageStorage`; registered `finance_account_carousel.dart` under `flutter.iosMigrated` (`iosMigratedCount == 12`; `finance_accounts_tab.dart` deferred to `4.5b`/`4.5c` while legacy detail-sheet `ListTile` remains); and added `stage45a_finance_account_carousel_test.dart` (`§3P`). |
| **4.5b** | **Retained (Swipeable Account Workspace & Account Transaction History)** | `Code Implemented (Node governance verified; Flutter CI pending)` | Upgraded `FinanceAccountsTab` (`flutter_app/lib/ui/screens/finance/finance_accounts_tab.dart`), `FinanceAccountCarousel` (`flutter_app/lib/ui/widgets/finance/finance_account_carousel.dart`), and new `FinanceAccountTransactionHistory` (`flutter_app/lib/ui/widgets/finance/finance_account_transaction_history.dart`) into a unified `CustomScrollView` workspace (`§3Q`): pinned collapsing `SliverPersistentHeader` (`FinanceAccountHeaderSliverDelegate`) transitioning smoothly between prominent `DAYWELL`-branded `FinanceAccountCard`s and `FinanceAccountStickySummaryBar` (with horizontal swipe + `Switch` picker + `Selected account actions` menu), preserved `Available to Spend` / `Shortfall` / SMS discrepancy banner / `FinanceSelectedAccountActionsSection`, embedded account-scoped `FinanceAccountTransactionHistory` + `FinanceAccountHistoryBuilder` delegating to `UnifiedTransactionPresenter` and computing per-account posting net impact (`PostingModel`), `Show Voided & Superseded` toggle, `Load More` pagination, read-only `Legacy Entries`, empty-state `+ Record` CTA, and direct `FinanceTransactionDetailSheet.show` opening (including `initialInspectManualPortionIndex` for manual split portions). Registered `finance_account_transaction_history.dart` under `flutter.iosMigrated` (`iosMigratedCount == 13`; `finance_accounts_tab.dart` deferred to `4.5c` while legacy detail-sheet `ListTile` remains) and added `stage45b_finance_account_workspace_test.dart`. |
| **4.5c** | **Retained (Accounts Workspace Assembly & Polish)** | `Code Implemented (Node governance verified; Flutter CI pending)` | Finalized the Accounts workspace (`§3R`): tightened collapsed sticky header extents (`76dp -> 66dp` standard, `116dp -> 112dp` compact) to reclaim vertical transaction space while preserving `>=48dp` targets, guarded sticky picker callbacks against redundant same-account selection, reset expanded `Legacy Entries` state on account switch, enriched transaction/split-portion TalkBack semantics with subtitle/origin/status tags, tightened spacing between the pinned header and `Account Balances`, and migrated `_openAccountDetailSheet`, `_openOpeningBalanceRevisionSheet`, and `_openAccountEditorSheet` onto `showDaywellSheet(useFinanceTheme: true)` with `SingleChildScrollView` fit-detent wrapping, `DaywellGroupedSection`, `DaywellListRow` (zero raw `ListTile`), `FinanceMetricRow`, `DaywellTextField.finance`, `DaywellDropdownField.finance<AccountSubType>`, `DaywellDatePickerField.finance`, `DaywellButton.finance`, `DaywellStatusBadge.finance`, `DaywellStatusBanner.finance`, `DaywellTypography`, `DaywellIcons`, Close tooltip buttons, and unified dirty-edit guards. Registered `finance_accounts_tab.dart` under `flutter.iosMigrated` (zero exemptions; `iosMigratedCount == 14`) and added `stage45c_finance_accounts_workspace_polish_test.dart`. |
| **4.6** | **Retained (Plan Workspace UI Migration)** | `Code Implemented (Node governance verified; Flutter CI pending)` | Migrated `FinancePlanTab` (`flutter_app/lib/ui/screens/finance/finance_plan_tab.dart`) across all four planning areas (**Budgets**, **Commitments & Upcoming Bills**, **Recurring Rules & Schedules**, **Savings Goals & Vaults**) onto `FinanceThemeScope`, `groupedBackground`/`groupedSecondaryBackground` surfaces, DPR-aware `DaywellHairline` borders, `DaywellSegmentedControl<String>.finance` (replacing `ChoiceChip`), `FinanceSectionBar`, `DaywellGroupedSection`, `DaywellProgressBar.finance`, `DaywellStatusBadge.finance`, `DaywellEmptyState.finance`, `DaywellButton.finance`, `FinanceAmountText`, `DaywellIcons`, and `showDaywellSheet(useFinanceTheme: true)` across all 7 modals (including replacing raw `AlertDialog` in `_promptLinkCommitmentAccount` and `ChoiceChip` in `_openFundSavingsGoalSheet` with `DaywellSegmentedControl<bool>.finance`, and adding dirty-edit guards on Recurring/Savings/Fund sheets). Registered `finance_plan_tab.dart` under `flutter.iosMigrated` (zero exemptions; `iosMigratedCount == 15`), updated `stage_f6_finance_plan_initial_section_test.dart`, and added `stage46_finance_plan_workspace_test.dart` (`§3T`). Zero domain, controller, accounting, ETB, or SQLite `v18` changes. |
| **4.7** | **Retained (Reports Workspace UI Migration)** | `Code Implemented (Node governance verified; Flutter CI pending)` | Migrated `FinanceReportsTab` (`flutter_app/lib/ui/screens/finance/finance_reports_tab.dart`) onto `FinanceThemeScope`, `groupedBackground`/`groupedSecondaryBackground` surfaces, DPR-aware `DaywellHairline` borders, two `DaywellSegmentedControl<ReportPeriodMode>.finance` period selector rows (replacing `ChoiceChip`) + Ethiopian month stepper, `FinanceSectionBar`, `DaywellGroupedSection`, `FinanceAmountText`, `FinanceMetricRow`, `DaywellProgressBar.finance`, `DaywellEmptyState.finance`, `DaywellStatusBadge.finance`, `DaywellStatusBanner.finance`, `DaywellButton.finance`, `DaywellIcons`, `FinanceCollapsibleCard` (13 CSV tables), and `showDaywellSheet(useFinanceTheme: true)` for both Export Preview and Finance-Only JSON Restore sheets (replacing raw `AlertDialog`s). Preserved `DaywellSectionHeader` + `Show`/`Hide` toggles for `Detailed Financial Statements` and `Diagnostics & Data Exports`, all `FinanceReportsViewMode` modes (`all`, `reportsOnly`, `auditOnly`), `DoubleEntryEngine` calculations, `FinanceExportService` exports, and SQLite `v18`. Registered `finance_reports_tab.dart` under `flutter.iosMigrated` (zero exemptions; `iosMigratedCount == 16`), updated `stage_f8b_finance_reports_view_mode_test.dart`, and added `stage47_finance_reports_workspace_test.dart` (`§3U`). |
| **4.8** | **Retained (Finance More Workspace UI Migration)** | `Code Implemented (Node governance verified; Flutter CI pending)` | Migrated `FinanceMoreTab` (`flutter_app/lib/ui/screens/finance/finance_more_tab.dart`) across all `FinanceMoreViewMode` modes (`all`, `balanceCheckOnly`, `categoriesOnly`) onto `FinanceThemeScope`, `groupedBackground`/`groupedSecondaryBackground` surfaces, DPR-aware `DaywellHairline` borders, responsive highlighted `SMS Drafts` & `Planning: Budgets, Bills & Goals` cards, `FinanceCollapsibleCard` (`Balance Check & Reconciliation`, `Categories`), `DaywellGroupedSection` + `DaywellListRow` (reconciliation rows, hierarchical category rows, and `Advanced Tools & Setup` destination rows), `DaywellSegmentedControl<String>.finance` (replacing `ChoiceChip`), `DaywellEmptyState.finance`, `DaywellStatusBadge.finance`, `DaywellStatusBanner.finance`, `DaywellButton.finance`, `DaywellIcons`, and `showDaywellSheet(useFinanceTheme: true)` category editor sheet with borderless `.finance` inputs and accessible token-ring color swatches. Preserved Stage 4.1 `FinancePhoneMoreScreen` unchanged with all 8 secondary destinations, conditional `Legacy Archive`, and `Re-open Account Setup`. Registered `finance_more_tab.dart` under `flutter.iosMigrated` (zero exemptions; `iosMigratedCount == 17`), updated `stage_f9c_finance_categories_mode_test.dart`, and added `stage48_finance_more_workspace_test.dart` (`§3V`). Zero domain, controller, SMS, backup/export, or SQLite `v18` changes. |
| **4.9–4.12** | **Retained in Full (Main Pilot Stage · Amended 2026-12-17 for Stage 4 SMS Workflow)** | `Planned` | Execute remaining Finance UI migration substages (`4.9–4.12`) across SMS Draft Review & Splits (`§3B`: everyday SMS-extracted drafts inside **Transactions** → dedicated draft review screen, retiring everyday SMS draft processing from `More`), People & Balances, and remaining Finance Workspace responsive polish per **§3A** & **§3B** — with **zero changes** to `ADR-003` accounting invariants, ETB currency isolation, double-entry postings, integer minor units, void/supersede audit history, fee responsibility rules, or `AppDatabase` schema `v18`. |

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

## 3A. Approved Finance Phone Navigation Amendment (Stage 2.3 Pilot Specification)

On **2026-12-17**, the owner approved a narrowly scoped phone-navigation amendment strictly for the **Finance-only UI migration pilot** (`Stage 2.3`). This amendment is **not** authorization for global shell migration (`Stage 2.2` remains **Deferred**) or changes to non-Finance modules (`Stages 5–8` remain **Deferred**).

### 3A.1 App-Level Shell Navigation Preserved (Stage 2.2 Deferred)

- **Keep All 5 Primary Destinations Visible Inside Finance:** `DaywellAdaptiveScaffold` (`flutter_app/lib/ui/shell/daywell_app_shell.dart`) and `kDaywellPrimaryDestinations` (`flutter_app/lib/ui/shell/daywell_shell_routes.dart`) remain untouched. On `<600dp`, the bottom `NavigationBar` stays visible inside Finance with its exact live tab order: **`Today`**, **`Tasks`**, **`Calendar`**, **`Notes`**, **`Finance`** *(note: `Notes` precedes `Finance` in `kDaywellPrimaryDestinations`)*.
- **No Module Switcher or Global Drawer Replacement:** Do **not** hide the app-level bottom navigation inside Finance, and do **not** introduce a grid-icon module launcher, module-switcher sheet, or hamburger replacement for global app navigation.
- **Keep Existing Wide Shell & Breakpoints Intact:** `DaywellAdaptiveScaffold.wideBreakpoint` (`600.0dp`) continues switching `NavigationBar` ↔ `NavigationRail` globally, while `FinanceView` continues using `SharedDesignTokens.breakpointExpanded` (`840.0dp`) for Finance's compact (`<840dp`) vs. wide (`>=840dp`) layout boundary. At `600dp–839dp`, the global shell shows `NavigationRail` alongside Finance's compact `<840dp` navigation.

### 3A.2 Wide-Screen Finance Sidebar Unchanged (`>= 840dp`)

- **`FinanceWorkspaceNavPanel` Preserved:** At `>=840dp` (`isWideLayout`), `FinanceView` retains its collapsible `248.0dp` inline `FinanceWorkspaceNavPanel` sidebar, `FinanceView.navToggleButtonKey`, all 6 `FinanceNavGroup` headers, and all **15 visible sidebar destinations** (`kFinanceVisibleDestinations`), including conditional `Legacy Archive` visibility and live badges (`SMS Drafts`, `Bills & Commitments`, `Legacy Archive`).

### 3A.3 Finance Phone Navigation (`< 840dp`): 4 Primary Sections + `More`

Replace the `<840dp` Material `Drawer` and hamburger toggle (`openDrawer()`) inside `FinanceView` with a classic iOS 15–18 two-layer Finance phone structure while keeping `FinanceSetupWizard` standalone when `!isSetupCompleted`:

1. **Finance Large Navigation Title + `More` Bar Action:**
   - Top Finance navigation bar uses Finance-scoped iOS-inspired chrome (without modifying non-Finance `AppBarTheme`), preserving quick actions (`+ Record` via `FinanceView.recordButtonKey`, `Quick Capture`, and shell `More & Settings` where applicable) alongside a dedicated **`More`** action in the Finance navigation bar that opens Finance's dedicated secondary/maintenance screen.
2. **Four Primary Finance Sections (Segmented Control Beneath Large Title):**
   - Present a 4-option segmented control immediately beneath the Finance large navigation title:
     1. **`Overview`** → `FinanceDestination.overview` (`FinanceOverviewTab`)
     2. **`Transactions`** → `FinanceDestination.allTransactions` (`FinanceTransactionsTab`)
     3. **`Accounts`** → `FinanceDestination.accounts` (`FinanceAccountsTab`)
     4. **`Plan`** → `FinanceDestination.budgets` / `FinancePlanTab` container
   - **Accessible Text-Scaling Fallback:** When large accessibility text scaling or narrow viewport widths prevent the 4 segments from fitting comfortably without clipping, truncation, or font shrinking, adapt to a clean picker-style control (or compact dropdown/menu selector keeping `>=48dp` targets) rather than clipping labels or shrinking text below accessible minimums.
3. **`Plan` Primary Section Contents (4 Existing Subsections):**
   - `Plan` preserves access to all 4 existing Planning destinations/subsections in `FinancePlanTab` (`budgets`, `commitments` / `Bills & Commitments`, `recurring` / `Recurring Rules`, and `savings` / `Savings Goals`), plus the Safe Harbor Planning Horizon control, preserving all calculations, destination IDs (`FinanceDestination.budgets`, `billsCommitments`, `recurringRules`, `savingsGoals`), and functionality.
4. **Dedicated `More` Screen Contents (Secondary, Occasional, Review & Maintenance):**
   - Opening the Finance `More` navigation-bar action presents a dedicated Finance `More` screen hosting the remaining secondary, review, and maintenance destinations/actions verified against `finance_navigation.dart`, `finance_reports_tab.dart`, and `finance_more_tab.dart`:
     - **Secondary & Review Destinations (8 existing `FinanceDestination` targets):**
       1. **`People & Balances`** (`FinanceDestination.debtsParties` → `PeopleBalancesWorkspace`) — direct person assignment during transaction entry (`FinanceComposerSheet` Split/Lend/Borrow party selector + `+ New Person`, and `FinanceSmsDraftsSheet` party picker) remains completely intact.
       2. **`SMS Drafts`** (`FinanceDestination.smsDrafts` → `FinanceSmsDraftsSheet`, preserving live `pendingSmsDraftCount` when `> 0`) — *pre-Stage-4 Stage 2.3 baseline placement; per **§3B**, Stage 4 (`4.2` / `4.7` / `4.9`) moves everyday SMS draft review into **Transactions** and retires everyday SMS draft processing from `More`*.
       3. **`Reports & Statements`** (`FinanceDestination.reportsStatements` → `FinanceReportsTab(viewMode: reportsOnly)`).
       4. **`Categories`** (`FinanceDestination.categories` → `FinanceMoreTab(viewMode: categoriesOnly)`).
       5. **`Balance Check`** (`FinanceDestination.balanceCheck` → `FinanceMoreTab(viewMode: balanceCheckOnly)`).
       6. **`Voided Entries`** (`FinanceDestination.voidedEntries` → `FinanceTransactionsTab(viewMode: voidedOnly)`).
       7. **`Legacy Archive`** (`FinanceDestination.legacyArchive` → `FinanceTransactionsTab(viewMode: legacyOnly)`, shown conditionally via `hasLegacyNonEtbRecords` or active destination, matching `FinanceWorkspaceNavPanel`).
       8. **`Audit & Exports`** (`FinanceDestination.auditExports` → `FinanceReportsTab(viewMode: auditOnly)`, which hosts Ledger Integrity & v7 Audit, Finance-Only JSON Export/Restore, 13-table SQLite export, and 13 CSV exports).
     - **Verified Maintenance Actions Inside `More` (Reconciled With Source):**
       - **`Finance-only Backup & Restore`:** Source inspection confirms Finance-only JSON export and restore (`exportFinanceOnlyJson` / `FinanceOnlyImportDialog`) live inside `FinanceReportsTab(auditOnly)` (`Audit & Exports`), not as a separate `FinanceDestination`. The `More` screen may expose a direct entry to `Audit & Exports` (or directly trigger the existing portability flows) without creating duplicate engines or altering `.daywell` v2 full-app backup in `BackupView`.
       - **`Re-open Account Setup`:** Source inspection confirms `controller.resetSetup()` (with confirmation dialog) currently lives only inside legacy `FinanceMoreTab(viewMode: all)` (`FinanceDestination.legacyMore`) and was absent from `kFinanceVisibleDestinations`. Surface **`Re-open Account Setup`** cleanly inside the Finance `More` screen invoking the existing confirmation + `controller.resetSetup()` flow.
       - **Compatibility Route (`FinanceDestination.legacyMore`):** Existing external deep links to `legacyMore` (e.g. `MoreView` → `Finance & SMS settings` via `tabIndex: 4`) remain supported cleanly without exposing a duplicate legacy catch-all menu.

### 3A.4 Contextual Shortcuts (Existing Calculations Only)

Preserve and complete contextual shortcuts using **only** existing controller state, reconciliation helpers, and callbacks—never invent synthetic metrics or fake badges:

- **Transactions → Pending SMS Drafts:** Preserve `FinanceTransactionsTab`'s existing SMS Drafts toolbar button (highlighted when `pendingSmsDraftCount > 0`) and collapsible `Pending SMS Review (N)` / status banner shortcut into `SMS Drafts` for the Stage 2.3 baseline; once **Stage 4 (`§3B`)** executes, **Transactions** directly hosts the conditional `Needs review` section and navigates straight into the dedicated draft review screen rather than jumping out to `More` → `SMS Drafts`.
- **Overview → Alerts, Full Report & People & Balances:** Preserve `FinanceOverviewTab`'s existing actionable banners (`isShortfall` → Plan, `pendingSmsDraftCount > 0` → `SMS Drafts`, `discrepancies.isNotEmpty` → `Accounts`, `unverifiedLegacyPaidCount > 0` → Plan, `migrationReport` → Audit, `Full Report` → `Reports & Statements`, `Legacy Archive`), and add the missing Overview shortcut callback to **`People & Balances`** (`debtsParties`, alongside existing `Owed to You` / receivables visibility—source check confirmed `FinanceOverviewTab` currently lacks `onOpenPeopleBalances`).
- **Accounts → Balance Check:** Wire an explicit account-card / reconciliation shortcut in `FinanceAccountsTab` using the existing (currently uninvoked) `onOpenMoreReconciliation` callback to open **`Balance Check`** (`FinanceDestination.balanceCheck`), complementing each account detail sheet's inline `SMS Balance Check` card.

### 3A.5 Navigation Stack, History & Android Back Behavior

- **Non-Push Primary Section Switching:** Switching among `Overview`, `Transactions`, `Accounts`, and `Plan` on phone swaps the active Finance section **without** pushing detail routes onto the Flutter `Navigator` stack and without creating redundant multi-tab back loops or duplicate history entries.
- **Clear `More` & Secondary Back Behavior:** Navigating from the `More` bar button into the dedicated Finance `More` screen, and from `More` (or a contextual shortcut) into a secondary destination (e.g., `People & Balances`, `SMS Drafts`, `Balance Check`, `Audit & Exports`, `Reports & Statements`), must unwind cleanly and predictably back to `More` / the originating primary section without duplicate history entries or getting trapped.
- **Preserve Existing Models, Cross-Module Handoffs & Android Back:**
  - Preserve the `FinanceDestination` enum (all 15 visible IDs + `legacyMore`), `FinanceDestinationHistory`, `resolveFinanceDestinationFromLegacyTabIndex`, and `resolveFinanceDestinationFromKey`.
  - Preserve all external handoffs into Finance: `DashboardView` (`onOpenFinanceTab`, `onOpenFinanceTransaction` + `FinanceTransactionDetailSheet` → `SMS Drafts` / `People & Balances`), `QuickCaptureDialog` (`_openExpenseInFinanceComposer`), and `MoreView` (`Voided Finance Entries` + `Finance & SMS settings`).
  - Preserve Android system Back and predictive Back (`PopScope` + `DaywellShellController` priority unwinding, `PeopleBalancesBackHandler` internal selection unwinding, `FinanceSetupWizard` step-back, and dirty-edit `DaywellUnsavedChangesDialog` guards).
  - **Drawer Back-Handling Inspection Note:** Because `<840dp` no longer uses a Material `Drawer` once Stage 2.3 lands, inspect `_handleModuleBack()` and `_scaffoldKey` drawer checks (`finance_view.dart:144-301`) during Stage 2.3 implementation to remove dead phone drawer-close branches while preserving all non-drawer back targets and updating `FinanceView` widget-test drawer assumptions in the same Stage 2.3/Stage 4 commit.

### 3A.6 Stage 2.2 / Stage 2.3 Reconciliation & Source Discrepancies Recorded

- **Stage 2.2 vs. Stage 2.3:** Stage 2.2 (`DaywellAdaptiveScaffold` global bottom bar/rail) stays **Deferred**; Stage 2.3 applies exclusively inside Finance (`<840dp` phone presentation + Finance navigation-bar chrome, keeping `>=840dp` sidebar unchanged).
- **Audit Note (`audit-01-finance.md` & `ADR-021`):** `ADR-021` §1 & §4A require preserving `>=600dp` `NavigationRail`, `>=840dp` `FinanceWorkspaceNavPanel` sidebar, and `PopScope`—it does **not** mandate a `<840dp` drawer, so **`ADR-021` requires no amendment**. Earlier Stage 0 wording in `audit-01-finance.md` (§10 Stage 2.3, which also cited `>=900dp` rather than `SharedDesignTokens.breakpointExpanded = 840.0dp`) and the earlier parenthetical `<840dp drawer` note in `§3` above are superseded by this section (`§3A`).

---

## 3B. Approved Stage 4 SMS Workflow Amendment (Stage 4 Pilot Specification)

On **2026-12-17**, the owner approved an updated **Stage 4 SMS draft workflow direction** for the **Finance-only UI migration pilot** (`Stage 4`, prompts `4.2`, `4.3`, `4.7`, `4.9`, and `4.12`). **Status: `Planned` (not started)**—this section amends Stage 4 planning/UX requirements only and leaves Stage 2.3 (`§3A`) untouched until Stage 4 is authorized and executed.

### 3B.1 Core Workflow Decisions (Stage 4 Target Experience)

1. **`Transactions` Is the Everyday SMS Draft Review Destination (`4.2`, `4.9`):**
   - SMS-extracted drafts appear directly inside the **Transactions** experience (`FinanceTransactionsTab` / `Transactions` primary section on `<840dp`, and `All Transactions` on `>=840dp`).
   - Display pending drafts in a distinct **`Needs review`** section clearly separated from the approved chronological transaction history.
   - **Conditional Visibility:** Render the `Needs review` section **only when pending drafts exist** (`pendingSmsDraftCount > 0`). When zero pending drafts remain, omit `Needs review` completely so recorded transaction history remains clean and uncluttered.
2. **Drafts Are Not Transactions Yet:**
   - Every unapproved item in `Needs review` must be clearly labeled and visually distinguished as an unapproved **draft** (not a posted transaction).
   - Pending drafts must **never** affect account balances, `Available to Spend` / Safe Harbor totals, reports, category spending totals, budgets, or recorded transaction history.
   - **Explicit User Approval Mandatory:** Zero automatic ledger posting—ledger entries (`JournalEntryModel`, postings, and counterparty `DebtModel` updates) are created only after explicit user confirmation on a valid draft.
3. **Dedicated Draft Review Screen Within `Transactions` Flow (`4.9`):**
   - Opening a draft from `Needs review` navigates to a **dedicated draft review screen** inside the **Transactions** navigation flow (preserving clean Android `PopScope` / Back return directly to **Transactions**).
   - **No Cramped Bottom-Sheet Complete Review Workflow:** Do **not** host the full SMS draft review/split/debt/classification editor inside a cramped modal bottom sheet (`DraggableScrollableSheet` / `showModalBottomSheet`).
   - **Required Review Screen Contents:**
     - **Extracted Fields & Editable Information:** Present parsed fields (amount, direction/transaction type, fee if extracted, account/institution match, date/time, merchant/counterparty, classification, split allocations, category, notes) in clear, editable grouped controls.
     - **Uncertain or Missing Fields Surfaced Explicitly:** Clearly mark missing or low-confidence fields (e.g., unresolved account, missing category, unknown counterparty, unconfirmed transfer match, or ambiguous classification) as needing user input/verification before approval.
     - **Collapsible Original SMS / Source Section:** Provide the original raw SMS body and source metadata (sender, timestamp, raw fingerprint/match context) inside a **collapsible** section so provenance stays inspectable on demand without crowding the main form.
     - **Never Invent or Silently Assume Missing Financial Information:** Do **not** fabricate missing amounts, silently pick unverified accounts/counterparties, or auto-fill guessed financial facts behind the user's back; require explicit user selection or confirmation wherever information is missing or uncertain.
4. **Approval, Conversion & Chronological Integration (`4.2`, `4.3`, `4.9`):**
   - Upon valid explicit approval (all required fields satisfied and accounting guards passing), convert the draft into a normal recorded transaction (`EntryType` / `JournalEntryModel` + dual-write `TransactionModel` mirror as established).
   - Remove the approved item from `Needs review` (collapsing/hiding the `Needs review` section automatically once the last pending draft is approved or ignored) and place the recorded transaction in its normal **chronological position** inside **Transactions** history.
   - Preserve SMS provenance (`smsDraftId` / source metadata) and all existing detail/navigation relationships (e.g., tapping the posted entry opens `FinanceTransactionDetailSheet`, manual/SMS split portion navigation works seamlessly, People & Balances links resolve accurately, and `FinanceTransactionDetailSheet` keeps inspectable SMS provenance without redirecting users into a second everyday draft queue).
5. **Accounting, Classification & Data Safeguards Preserved (`ADR-003`, `ADR-011`, `ADR-018`):**
   - **Duplicate Detection & Double-Post Prevention:** Preserve SHA-256 SMS fingerprinting, inbox scan checkpointing, matched transfer-pair / possible-duplicate detection (`FinanceReconciliation`), and fail-closed approval guards preventing duplicate posting.
   - **Classification & Flow Safeguards:** Preserve all direction-scoped and domain safeguards for **transfer**, **income**, **expense**, **borrowing**, **repayment**, **lending**, and **split** approvals (including overpayment checks, valid counterparty checks, and non-empty account constraints).
   - **User-Only Transaction Fee Rule:** Preserve the strict invariant that **transaction/bank fees are always the user's responsibility** (`isExpenseFeePosting`) and MUST **never** be added to another person's payable or receivable principal (`DebtModel`).
   - **Ledger, ETB & Storage Constraints Unchanged:** Integer minor units (`1 ETB = 100 cents`), balanced double-entry postings ($\sum \text{Debits} == \sum \text{Credits}$), Stage 2.2 strict **ETB currency isolation** (`ADR-003`), immutable void/supersede audit history, 100% **offline-first** execution, `.daywell` v2 SHA-256 backup exclusion of private `device_sms_*` settings, and Drift SQLite **`schemaVersion => 18`** remain completely untouched.
6. **`More` Destination Consolidation (`4.7`, `4.12`):**
   - In Stage 4's target experience, **`SMS Drafts` must no longer be described or surfaced as a separate everyday draft-processing destination under `More`** (retiring `More` → `SMS Drafts` as a second everyday triage workspace).
   - **Secondary Reference-Only Technical/Diagnostic Access (If Needed):** If Android SMS inbox-scan controls/permissions (`READ_SMS`/`RECEIVE_SMS`), sender alias settings, scan checkpoints, or ignored/historical SMS source reference still require a home outside individual draft review, host them strictly as a **secondary reference-only / diagnostic or SMS settings function** (not a second everyday draft-processing queue). *(Note: `MoreView` → `"Finance & SMS settings"` external deep link and `NotificationCategory.smsDrafts` / `Overview` pending-SMS alert routing must be reconciled cleanly during Stage 4 so pending-draft alerts route into **Transactions** → `Needs review` / dedicated draft review screen rather than a duplicate `More` processing screen.)*

### 3B.2 Roadmap Alignment & Conflict Reconciliation Notes

To avoid silent contradictions across earlier pilot documents without retroactively altering `ADR-021`, `§3A` Stage 2.3 records, or Stage 0 snapshots:

1. **Stage 2.3 (`§3A`) vs. Stage 4 (`§3B`) Transition:**
   - `§3A.3` item 4 and `§3A.4` accurately document the **already implemented Stage 2.3 code**, where `FinancePhoneMoreScreen` exposes `SMS Drafts` (`FinanceDestination.smsDrafts`) and `Transactions` links out to `FinanceSmsDraftsSheet`. That pre-Stage-4 layout stays unchanged right now (this amendment is documentation-only). When **Stage 4** executes (`4.2`, `4.3`, `4.7`, `4.9`, `4.12`), everyday SMS draft review consolidates inside **Transactions** (`Needs review` + dedicated draft review screen) and `More` drops everyday `SMS Drafts` processing.
2. **Stage 2.5 Bottom-Sheet Scope vs. Dedicated Review Screen:**
   - Stage 2.5 (`§3` row `2.5`) scopes bottom sheets inside Finance (`FinanceComposerSheet`, `FinanceTransactionDetailSheet`, `PeopleBalancesSheets`). Stage 4's everyday SMS draft review explicitly rejects a cramped bottom sheet in favor of a **dedicated draft review screen** within the **Transactions** flow; any auxiliary SMS scan/source-reference modal (if retained) remains secondary only.
3. **Stage 0 Audit/Baseline References (`audit-01-finance.md` & `baseline-00-finance.md`):**
   - Point-in-time Stage 0.3/0.6 documents describe the pre-migration `FinanceSmsDraftsSheet` inline buffered editor and modal detail sheet (`audit-01-finance.md` §4 item 5, §10 Recommendation #5; `baseline-00-finance.md` `FIN-BASE-10` / `FIN-BASE-11` / `VIS-08`). Those pre-pilot snapshots remain untouched as pre-Stage-4 baselines; during Stage 4 & Stage 11 verification, `FIN-BASE-10` / `FIN-BASE-11` / `VIS-08` and SMS widget tests (`stage_f10b`, `stage2d4`, `stage3b2`–`3b4b`) will be updated alongside the Stage 4 implementation to match **Transactions** `Needs review` + dedicated draft review screen.
4. **Wide-Screen Sidebar (`>= 840dp`) & Deep-Link Continuity (`ADR-007`):**
   - During Stage 4 (`4.12`), update `FinanceWorkspaceNavPanel` (`>=840dp`), `FinanceDestination` / compatibility resolvers (`ADR-007`), `Overview` pending-SMS alert shortcuts, `NotificationCategory.smsDrafts` (`requestedSmsDraftsNonce`), and `FinanceTransactionDetailSheet` source-SMS inspection so every entry point converges cleanly on **Transactions** (`Needs review` / dedicated draft review screen) without breaking back navigation, `ADR-021` isolation, or persisted ledger data.

---

## 3C. Stage 2.5 Finance Bottom-Sheet Presentation Pilot Record

On **2026-12-17**, Stage `2.5` implemented the reusable bottom-sheet presentation helper and piloted it on **one** existing Finance sheet while keeping global `DaywellTheme`, global `DaywellComponentThemes.bottomSheetTheme`, non-Finance modules, `showFinanceModalBottomSheet` (remaining 23 Finance sheets), and Stage `3`/`4` workflows unchanged.

### 3C.1 Reusable Helper API (`showDaywellSheet<T>`)

- **Source & Export:** `flutter_app/lib/ui/widgets/patterns/daywell_sheet.dart`, re-exported via `flutter_app/lib/ui/widgets/shared_ui_widgets.dart`.
- **Public Symbols:**
  - `showDaywellSheet<T>({ ... }) -> Future<T?>`
  - `DaywellSheetDetent` (`fit`, `medium` `0.58`/`0.36`–`0.92`, `large` `0.92`/`0.50`–`0.96` using `DraggableScrollableSheet` with snap detents and `DaywellSheetScrollableBuilder` or automatic `SingleChildScrollView` fallback)
  - `DaywellSheetGrabber` (`36dp x 4dp` `ExcludeSemantics` rounded handle styled via `semantic.labelQuaternary` and `metrics.pillRadius`)
  - `DaywellSheetKeys` (`surfaceKey`, `grabberKey`)
- **Token-Driven Presentation & Keyboard/SafeArea Behavior:**
  - Top corners use `BorderRadius.vertical(top: Radius.circular(metrics.sheetTopRadius))` (`SharedDesignTokens.layoutSheetTopRadius = 20.0`) with `Clip.antiAlias`.
  - Barrier scrim uses `resolvedTheme.colorScheme.scrim.withValues(alpha: isDark ? 0.52 : 0.36)` (`0` raw `Color(0x...)` and `0` non-transparent `Colors.*`).
  - Finance scoping: `useFinanceTheme: true` (or automatic when called inside `FinanceThemeScope`) resolves `DaywellFinanceTheme.fromContext(context)` and paints `semantic.groupedElevatedBackground`; non-Finance callers (`useFinanceTheme: false` or outside `FinanceThemeScope`) preserve their ambient `ThemeData` and `semantic.elevated` without modifying `DaywellComponentThemes.bottomSheetTheme`.
  - Applies bottom `SafeArea` when the keyboard is closed (`viewInsets.bottom == 0`), shifts cleanly above `MediaQuery.viewInsetsOf(context).bottom` when the IME is open, and strips bottom `viewInsets` inside the sheet child (`MediaQuery.removeViewInsets`) to prevent double bottom padding.

### 3C.2 Selected Pilot Sheet & Safety Rationale

- **Converted Pilot:** `FinanceOverviewTab._showBreakdownSheet` (`flutter_app/lib/ui/screens/finance/finance_overview_tab.dart`).
- **Contract Inspection Across Candidates (`audit-01-finance.md`):**
  - Inspected small Finance sheet candidates (`FinanceOverviewTab._showBreakdownSheet`, `FinancePlanTab._openFundSavingsGoalSheet`, `PeopleBalancesSheets.showEditDebtMetadataSheet`, `FinanceMoreTab._openCategoryEditorSheet`, and `FinanceAccountsTab._openReviseOpeningBalanceSheet`).
  - **`_showBreakdownSheet`** is both the smallest sheet (`~95` lines, single call site from the Overview `'Breakdown'` button) and safest first live adoption target:
    - **Return-Value Contract:** `Future<void>` (caller awaits dismissal without inspecting a typed payload).
    - **Dismissal Behavior:** Non-destructive read-only disclosure dismissed cleanly via `'Close'`, barrier tap, downward drag, or Android Back.
    - **Keyboard Requirements:** None (read-only Safe Harbor metrics, `Divider`, and helper text).
    - **Unsaved Edits:** None (no text controllers, pickers, or mutable form state).
  - Editable/typed-return sheets such as `PeopleBalancesSheets.showEditDebtMetadataSheet` (`Future<DebtModel?>`, unguarded dirty-form edits noted in `audit-01-finance.md §5.2`) and `FinancePlanTab._openFundSavingsGoalSheet` are intentionally deferred until Stage `4` conversion.

### 3C.3 Dismissal & Unsaved-Edit Interception

- **Clean Sheets (`hasUnsavedChanges == null && onConfirmDismiss == null`):** `PopScope(canPop: true)` and native `BottomSheet` drag-to-dismiss (`enableDrag: true`, plus scrollable top-overscroll detection on `DraggableScrollableSheet` past `minExtent`) dismiss cleanly and resolve `null` (or programmatic `Navigator.pop(result)` `T?` unchanged).
- **Protected Sheets (`hasUnsavedChanges` / `onConfirmDismiss` provided):**
  - `PopScope<T?>` intercepts Android system Back and barrier taps, checking `hasUnsavedChanges?.call()` live at dismissal time (so `TextField` edits that do not rebuild the outer route cannot bypass protection).
  - Passing `enableDrag: false` to Material `showModalBottomSheet` prevents Material `BottomSheet.onClosing` from calling `Navigator.pop()` past `PopScope`; instead `_DaywellSheetHost` tracks downward drag on the grabber/header (`GestureDetector`) and downward top-overscroll on scrollables (`OverscrollNotification`), prompting when dirty rather than discarding edits.
  - Confirmation defaults to `DaywellUnsavedChangesDialog` wrapped in the resolved sheet theme (`showSave: onSaveUnsavedChanges != null`), keeping edits intact on `Cancel`, popping `discardResult` (`null` by default) on `Discard`, and invoking `onSaveUnsavedChanges` on `Save` while leaving programmatic `Navigator.of(sheetContext).pop(result)` return values unchanged.

### 3C.4 Verification Status & Limitations

- **Implemented & Verified Locally:**
  - `flutter_app/lib/ui/widgets/patterns/daywell_sheet.dart`, `flutter_app/lib/ui/widgets/shared_ui_widgets.dart`, `flutter_app/lib/ui/screens/finance/finance_overview_tab.dart`, and `flutter_app/test/daywell_sheet_pilot_test.dart`.
  - Node governance suite (`npm run lint`: `check-foundation`, `check-architecture`, `check-migrations`, `check-ui`, and governance tests) executed locally (`0` `Colors.*` / `Color(0x...)` violations; all 16 `Daywell*` classes preserved; `iosMigrated` allowlist untouched).
- **Pending Flutter CI & Physical-Device Verification (Blocked by Container Tooling):**
  - `flutter analyze`, `dart format`, `flutter_app/test/daywell_sheet_pilot_test.dart`, `flutter_app/test/daywell_finance_theme_test.dart`, `flutter_app/test/stage_2c_modal_selection_preservation_test.dart`, and full Finance regression suites could not execute locally because Flutter/Dart SDK and Android SDK are absent in this container; they require GitHub Actions CI and physical-device IME/drag/predictive-back verification.
- **Known Scope Limits:**
  - Only `FinanceOverviewTab._showBreakdownSheet` uses `showDaywellSheet`; the other 23 Finance sheets continue using `showFinanceModalBottomSheet` until Stage `4`.

---

## 3D. Stage 3.1 Grouped Lists and Cards Record

On **2026-12-17**, Stage `3.1` implemented reusable grouped-list and card primitives additively for the Finance-only pilot without modifying accounting logic, SQLite schema `v18`, repositories, domain models, SMS workflows, or non-Finance module appearance.

### 3D.1 Deliverables & APIs

- **`DaywellGroupedSection`** (`flutter_app/lib/ui/widgets/cards/daywell_grouped_section.dart`, exported via `shared_ui_widgets.dart`):
  - Optional header (`title` with `Semantics(header: true)`, optional `subtitle` using `labelSecondary` over `groupedBackground` per contrast Rule E2, optional `actionLabel`/`onActionPressed`/`actionKey` with `>= 48dp` target, and optional `headerTrailing`), responsive stacking under narrow widths (`<260dp`) or `>=1.6x` text scaling.
  - Rounded grouped surface (`groupedSecondaryBackground`, `metrics.groupedSectionRadius`, DPR-aware `DaywellHairline` border with `semantic.separator`, `flatShadow`) and configurable hairline `Divider` separators between `children` (`leadingIconSeparatorIndent` helper included), plus optional `footerText` / `footer`.
- **`DaywellListRow`** (`flutter_app/lib/ui/widgets/cards/daywell_list_row.dart`, exported via `shared_ui_widgets.dart`):
  - Supports optional `leading` / `leadingIcon`, `title` / `titleWidget`, `subtitle` / `subtitleWidget`, `supportingText` / `supportingWidget`, `trailingValue` (with `FontFeature.tabularFigures()`) / `trailingSubtitle` / `trailing`, `statusIndicator`, `trailingAccessory` / `showChevron` (`DaywellIcons.chevronRight`), `onTap` / `onLongPress`, `selected`, `enabled` disabled state (ignoring taps and attenuating to `labelQuaternary` + disabled semantics), `>= 48dp` interactive minimum height, and narrow/2.0x text-scale stacking without overflow.
  - Flexible generic composition supports multi-field Finance list entries (including future review rows showing payee, amount, account, category, and review status) without introducing SMS-specific types or logic.
- **Backward-Compatible Existing Component Extensions:**
  - `DaywellCard` (`daywell_card.dart`): optional `borderWidth`, `onLongPress`, `semanticLabel`, `clipBehavior`.
  - `DaywellSectionHeader` (`daywell_section_header.dart`): optional `subtitle`, `trailing`, `padding`, `actionKey`.
  - `DaywellSectionContainer` (`daywell_section_container.dart`): optional `headerTrailing`, `actionKey`, `margin`, `cardColor`, `cardBorderColor`, `cardBorderRadius`, `cardBorderWidth`.
  - All existing constructor defaults and non-Finance visual appearances remain unchanged.

### 3D.2 Verification Status & Limitations

- **Verified Locally (Node Governance):** `npm run lint` (`check-foundation`, `check-architecture`, `check-migrations`, `check-ui`, and Node governance test suites) with `0` `Colors.*` / `Color(0x...)` violations and preserved `Daywell*` primitive symbols.
- **Pending Flutter CI Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, `flutter_app/test/daywell_grouped_list_and_card_test.dart`, `daywell_shared_primitives_test.dart`, and `daywell_shared_patterns_test.dart` could not execute locally because Flutter/Dart SDK is absent in this container and require CI execution.

---

## 3E. Stage 3.2 Buttons Record

On **2026-12-17**, Stage `3.2` extended `DaywellButton` (`flutter_app/lib/ui/widgets/buttons/daywell_button.dart`, exported via `shared_ui_widgets.dart`) additively with Finance-scoped iOS 15–18 button variants and size tiers while keeping all existing non-Finance callers, `DaywellButtonVariant`/`DaywellButtonSize` enums, `DaywellIconButton`, and global `DaywellTheme` completely unchanged.

### 3E.1 Deliverables & APIs

- **`DaywellButton.finance(...)` & Supporting Enums:**
  - `DaywellFinanceButtonVariant`:
    - `filled`: Primary Finance action (`semantic.tint` surface / `colorScheme.onPrimary` foreground).
    - `tinted`: Secondary Finance action (`colorScheme.primaryContainer` surface / `semantic.tint` foreground).
    - `gray`: Neutral secondary action (`semantic.fillSecondary` surface / `semantic.labelPrimary` foreground with DPR-aware `semantic.separator` hairline border).
    - `plain`: Minimally decorated text action (`Colors.transparent` / `semantic.tint` foreground).
    - `destructive`: Calm soft-red destructive container (`semantic.errorContainer` surface / `semantic.onErrorContainer` foreground + subtle `semantic.error` hairline border, preserving `>= 4.5:1` AA contrast in light and dark modes without heavy saturated fill).
  - `DaywellFinanceButtonSize`:
    - `large`: `52dp` min surface height, `headline` typography, `cardRadius` (`12dp`), `DaywellIconSize.md` (`20dp`).
    - `medium` (default): `48dp` min surface height, `subhead` (`w600`) typography, `cardRadius` (`12dp`), `DaywellIconSize.compact` (`18dp`).
    - `small`: `36dp` compact surface height with `MaterialTapTargetSize.padded` enforcing a `>= 48x48dp` interactive hit target, `footnote` (`w600`) typography, `smallRadius` (`8dp`), `DaywellIconSize.sm` (`16dp`).
  - **Capabilities & Safety:** Supports `label`, optional `leadingIcon` and `trailingIcon`, optional `onPressed`, `enabled` flag (`true` by default on both `DaywellButton` and `DaywellButton.finance`), `isLoading` (suppresses callbacks, exposes spinner + `'$label, loading'` disabled semantics, keeps variant surface contrast when `enabled`), `fullWidth`, `semanticLabel`, `tooltip`, and `inherit: false` button text styles safe across `AnimatedTheme` transitions.
- **Small Isolated Pilot Adoption:**
  - `FinanceOverviewTab._showBreakdownSheet` (`flutter_app/lib/ui/screens/finance/finance_overview_tab.dart`): updated the `'Close'` dismissal button inside the Stage 2.5 `showDaywellSheet` pilot to `DaywellButton.finance(variant: DaywellFinanceButtonVariant.gray, size: DaywellFinanceButtonSize.large, fullWidth: true, ...)`.

### 3E.2 Existing Finance Button & FAB Usage Audit

- **Raw Material / Cupertino Buttons in Finance:** `0` (`ElevatedButton = 0`, `FilledButton = 0`, `OutlinedButton = 0`, `TextButton = 0`, `IconButton = 0`, `FloatingActionButton = 0`, `CupertinoButton = 0`).
- **Existing `DaywellButton` / `DaywellIconButton` Usage:** `205` `DaywellButton` call sites across 14 Finance files (`DaywellButtonSize.compact = 159`) and `29` `DaywellIconButton` call sites across 11 Finance files (vs. `165` `DaywellButton` and `92` `DaywellIconButton` call sites outside Finance). Bulk conversion of existing Finance action surfaces remains scheduled for Stage `4`.
- **App-Wide `FloatingActionButton` Audit (`3` total, all non-Finance):** `notes_view.dart:2595`, `projects_workspace_screen.dart:111`, and `tasks_view.dart:3417` remain completely untouched; Finance uses top-bar `+ Record` (`FinanceView.recordButtonKey`) rather than adding a FAB.

### 3E.3 Verification Status & Limitations

- **Verified Locally (Node Governance):** `npm run lint` (`check-foundation`, `check-architecture`, `check-migrations`, `check-ui`, and Node governance test suites) with `0` `Colors.*` / `Color(0x...)` violations and preserved `Daywell*` primitive symbols.
- **Pending Flutter CI Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, `flutter_app/test/daywell_finance_button_test.dart`, `daywell_shared_primitives_test.dart`, and `daywell_sheet_pilot_test.dart` could not execute locally because Flutter/Dart SDK is absent in this container and require CI execution.

---

## 3F. Stage 3.3 Text Fields, Search and Dropdowns Record

On **2026-12-17**, Stage `3.3` extended `DaywellTextField`, `DaywellSearchField`, and `DaywellDropdownField` additively for the Finance-only pilot (exported via `shared_ui_widgets.dart`) while preserving 100% backward compatibility on every default non-Finance constructor, controller lifecycle, validation contract, and existing Finance screen.

### 3F.1 Deliverables & APIs

- **`DaywellTextField.finance(...)` & `DaywellFinanceTextFieldStyle`** (`flutter_app/lib/ui/widgets/inputs/daywell_text_field.dart`):
  - `DaywellFinanceTextFieldStyle.borderless`: In-row grouped-form text field for `DaywellGroupedSection` (`InputBorder.none`, transparent fill, DPR-aware spacing, `>=48dp` interactive height, tint-colored focus label).
  - `DaywellFinanceTextFieldStyle.filled` (default): Standalone Finance field (`semantic.fillTertiary` fill, `metrics.cardRadius` (`12dp`), hairline `semantic.separator` border, `1.5dp` `semantic.tint` focus border, `1.5dp` `semantic.destructive` error border, `semantic.labelQuaternary` disabled treatment, calm focus border when `readOnly: true`).
  - Preserves existing `controller`, `initialValue`, `focusNode`, `keyboardType`, `textInputAction`, `inputFormatters`, `validator`, `onChanged`, `onFieldSubmitted`, `onTap`, `readOnly`, `enabled`, `obscureText`, `autofocus`, `maxLines`, `minLines`, `prefixIcon`, `suffixIcon`, and `semanticLabel`, while additively exposing `prefix`, `suffix`, `maxLength`, `autovalidateMode`, `onSaved`, and `semanticHint` cleanly across both standard and Finance constructors.
- **`DaywellSearchField.finance(...)`** (`flutter_app/lib/ui/widgets/inputs/daywell_search_field.dart`):
  - Styles the search bar via `DaywellFinanceTheme` (`fillTertiary`, `cardRadius`, `DaywellIcons.search`, `DaywellIcons.clear`, `>=48dp` height & button targets), preserves external controller swap/non-disposal lifecycle, and additively exposes `showCancelButton`, `cancelLabel`, `onCancelled`, `clearTooltip`, and `semanticHint` (with a `LayoutBuilder` narrow/large-text-scale wrap fallback alongside Stage 3.2 `DaywellButton.finance(variant: DaywellFinanceButtonVariant.plain, size: DaywellFinanceButtonSize.small)`).
  - **Cancel Isolation Contract:** Tapping `Cancel` strictly invokes `onCancelled` without mutating controller text, firing `onChanged('')` / `onCleared`, or popping `Navigator` routes; tapping `Clear search` explicitly clears text and invokes `onChanged('')` + `onCleared` once.
- **`DaywellDropdownField<T>.finance(...)` & `DaywellFinanceDropdownStyle`** (`flutter_app/lib/ui/widgets/inputs/daywell_dropdown_field.dart`):
  - Supports `DaywellFinanceDropdownStyle.borderless` (inside `DaywellGroupedSection`) and `DaywellFinanceDropdownStyle.filled` (`semantic.fillTertiary` + hairline border).
  - Supports **both** caller-supplied picker workflows (`onTap` + `selectedLabel`, displaying `leadingIcon` / `trailingIcon ?? DaywellIcons.chevronRight` in an accessible `>=48dp` row) **and** native `DropdownButtonFormField<T>` menus (`items` + `onChanged`).
  - Keeps **selecting**, **clearing** (`allowClear` + `onCleared` / `onChanged(null)` via sibling `DaywellIconButton`), and **cancelling** (dismissing a picker or menu leaves `value` intact) strictly distinct, with explicit `Semantics(label, value, hint)` announcements separate from the clear button.

### 3F.2 Existing Finance Input Audit & Stage 4 Adoption Candidates

- **Existing Finance Input Inventory (`101` call sites across 10 Finance files; all left untouched in Stage `3.3`):**
  - `DaywellTextField`: `53` (`finance_accounts_tab.dart` `4`, `finance_composer_sheet.dart` `7`, `finance_more_tab.dart` `1`, `finance_plan_tab.dart` `9`, `finance_setup_wizard.dart` `3`, `finance_sms_drafts_sheet.dart` `8`, `people_balances_sheets.dart` `19`, `finance_transaction_detail_sheet.dart` `2`).
  - `DaywellDropdownField`: `42` (`finance_accounts_tab.dart` `1`, `finance_composer_sheet.dart` `5`, `finance_more_tab.dart` `1`, `finance_plan_tab.dart` `14`, `finance_setup_wizard.dart` `1`, `finance_sms_drafts_sheet.dart` `12`, `people_balances_sheets.dart` `7`, `finance_transaction_detail_sheet.dart` `1`).
  - `DaywellSearchField`: `2` (`people_balances_workspace.dart` lines `578`, `739`).
  - `DaywellSearchFilterBar`: `1` (`finance_transactions_tab.dart` line `412`, left unchanged).
  - Raw `TextField`: `1` (`finance_reports_tab.dart` line `1420`, multiline JSON paste dialog).
  - Raw `DropdownButton`: `2` (`finance_transactions_tab.dart` lines `881`, `901` account/date filters).
- **Non-Finance Call Sites (100% Untouched):** `DaywellTextField` (`40`), `DaywellSearchField` (`14`), `DaywellDropdownField` (`26`), `DaywellSearchFilterBar` (`4`), and raw Material inputs (`16`).
- **Stage 4 Adoption Candidates:** `FinanceComposerSheet`, `FinanceSetupWizard`, `FinanceAccountsTab`, `FinancePlanTab`, `FinanceMoreTab`, `PeopleBalancesSheets` (grouped `borderless` fields + `filled` standalone/modal fields), `PeopleBalancesWorkspace` & `FinanceTransactionsTab` (`DaywellSearchField.finance`), and `FinanceSmsDraftsSheet` dedicated draft review form (`4.9`). Stage `3.5` pickers/selection controls remain deferred.

### 3F.3 Verification Status & Limitations

- **Verified Locally (Node Governance):** `npm run check-ui` and `npm run lint` passed locally (`0` `Colors.*` / `Color(0x...)` violations; all `Daywell*` primitive symbols intact; `iosMigrated` allowlist unchanged).
- **Cross-Stage Dependency & Pending Flutter CI Verification (Blocked by Container Tooling):** `DaywellSearchField.finance` reuses Stage 3.2 `DaywellButton.finance`, whose Flutter CI run (`daywell_finance_button_test.dart`, `daywell_grouped_list_and_card_test.dart`, `flutter analyze`, `dart format`) could not execute locally because Flutter/Dart SDK is absent in this container; `flutter_app/test/daywell_finance_inputs_test.dart`, `daywell_shared_primitives_test.dart`, `flutter analyze`, and `dart format` require CI execution before claiming runtime verification.

---

## 3G. Stage 3.4 Selection Controls Record

On **2026-12-17**, Stage `3.4` extended `DaywellSwitchTile`, `DaywellCheckboxTile`, and `DaywellRadioTile` additively for Finance and introduced `DaywellSegmentedControl` and `DaywellStepper` (exported via `shared_ui_widgets.dart`, plus `DaywellIcons.remove`) while preserving all existing non-Finance rendering, global themes, state ownership, accounting invariants, and Stage `3.5–3.8` boundaries.

### 3G.1 Deliverables, APIs & State Ownership

- **`DaywellSwitchTile.finance(...)`** (`flutter_app/lib/ui/widgets/selection/daywell_selection_controls.dart`):
  - Parent-controlled boolean `value` + `onChanged`, optional `subtitle`, `leading` / `leadingIcon`, `enabled`, `semanticLabel`, `semanticHint`, `contentPadding`, `>=48dp` row height & `MaterialTapTargetSize.padded` `Switch`, and `MergeSemantics` toggled announcements without using Material `SwitchListTile`.
- **`DaywellCheckboxTile.finance(...)`** (`flutter_app/lib/ui/widgets/selection/daywell_selection_controls.dart`):
  - Parent-controlled `bool? value`, optional `tristate` cycle (`false -> true -> null -> false`), `subtitle`, `secondary` / `leadingIcon`, `controlAffinity`, `enabled`, `semanticLabel`, `semanticHint`, `>=48dp` row height, and `MergeSemantics` checked/mixed announcements without `CheckboxListTile`.
- **`DaywellRadioTile<T>.finance(...)`** (`flutter_app/lib/ui/widgets/selection/daywell_selection_controls.dart`):
  - Parent-controlled `value` / `groupValue` (zero internal selection state), `onChanged`, `subtitle`, `secondary` / `leadingIcon`, `controlAffinity`, `enabled`, `semanticLabel`, `semanticHint`, `>=48dp` row height, and `MergeSemantics` mutually-exclusive group announcements without `RadioListTile`.
- **`DaywellSegmentedControl<T>` / `.finance` & `DaywellSegmentOption<T>`** (`flutter_app/lib/ui/widgets/selection/daywell_segmented_control.dart`):
  - Compact grouped track (`fillTertiary`, `groupedSecondaryBackground` selected thumb, DPR hairline `separator` border) supporting `options`, `selectedValue`, `onChanged`, global `enabled` and per-option `option.enabled`, optional leading icons, `expand`, `semanticLabel`, `semanticHint`, and `>=48dp` per-segment touch targets.
  - **Responsive Overflow Prevention:** Switches cleanly from horizontal `Row` to a vertical stacked grouped layout when labels exceed available width (outside test Ahem metrics), at `<260dp`, or at `>=1.6x` text scaling (`2.0x` supported cleanly) rather than clipping text.
  - **Usage Guidance:** Intended strictly for compact in-page/in-sheet mutually exclusive choice sets (`2–5` options); primary `<840dp` Finance navigation continues using `FinancePhoneSectionControl` (`§3A`).
- **`DaywellStepper` / `.finance`** (`flutter_app/lib/ui/widgets/selection/daywell_stepper.dart`):
  - Parent-owned integer `value`, `min` (`0`), `max` (`100`), `step` (`1`), `onChanged`, optional `label`, `supportingText`, `valueFormatter`, `enabled`, `semanticLabel`, `semanticHint`, `decrementTooltip`, `incrementTooltip`, tabular figure readout, `>=48x48dp` `-`/`+` hit targets (`DaywellIcons.remove` / `DaywellIcons.add`), and vertical stacking on narrow widths (`<280dp`) or `>=1.6x` text scale.
  - **Boundary & Invalid-Config Contract:** Never emits values outside `[min, max]` (`(value +/- step).clamp(min, max)`), disables decrement when `value <= min`, disables increment when `value >= max`, preserves caller's `value` as source of truth without hidden state, and safely disables both buttons without crashing when `min > max` or `step <= 0`.

### 3G.2 Existing Finance Selection-Control Audit & Stage 4 Adoption Candidates

- **Switches (`5` call sites across 4 files; untouched in Stage `3.4`):** `finance_plan_tab.dart` (`Enable Rollover`, `Auto-Post Directly to Ledger`), `finance_sms_drafts_sheet.dart` (`Daily background scan (~24h)`), `people_balances_sheets.dart` (`Leave unassigned (identify person later)`), all currently `DaywellSwitchTile` with parent `setState`/`setModalState` or controller mutations.
- **Checkboxes (`2` call sites across 2 files; untouched):** `finance_setup_wizard.dart:328` (`DaywellCheckboxTile` account selection) and `finance_sms_drafts_sheet.dart:2640` (raw `CheckboxListTile` for `'Fee included in SMS amount'`).
- **Radios (`0` Finance call sites; untouched):** Finance currently uses `ChoiceChip` groups (`22` occurrences across `finance_composer_sheet.dart`, `finance_more_tab.dart`, `finance_plan_tab.dart`, `finance_reports_tab.dart`, `finance_sms_drafts_sheet.dart`, `finance_transactions_tab.dart`, and `people_balances_sheets.dart`).
- **Steppers & Navigation Controls (`0` steppers; `1` nav segmented control untouched):** `FinancePhoneSectionControl` (`finance_phone_navigation.dart`) stays strictly reserved for Finance `<840dp` primary sections; `finance_plan_tab.dart:1961` (`Repeat Every N Cycles`) is a Stage 4 `DaywellStepper.finance` adoption candidate alongside `DaywellSwitchTile.finance`, `DaywellCheckboxTile.finance`, and `DaywellSegmentedControl.finance` across Stage 4 forms (`4.2`, `4.6`–`4.11`).
- **Non-Finance Call Sites (100% Untouched):** `12` `DaywellSwitchTile`, `4` `SwitchListTile`, `3` `DaywellCheckboxTile`, `6` `Checkbox`, `5` `DaywellRadioTile`, and `2` `SegmentedButton` usages outside Finance remain untouched.

### 3G.3 Verification Status & Limitations

- **Verified Locally (Node Governance):** `npm run check-ui` and `npm run lint` passed locally (`0` `Colors.*` / `Color(0x...)` violations; all `Daywell*` primitive symbols intact; `iosMigrated` allowlist unchanged).
- **Pending Flutter CI Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, `flutter_app/test/daywell_finance_selection_controls_test.dart`, `daywell_shared_primitives_test.dart`, and `daywell_icons_test.dart` (alongside Stages `3.1`–`3.3` Flutter tests) require CI execution because Flutter/Dart SDK is absent in this container.

---

## 3H. Stage 3.5 Date, Time & Option Pickers Record

On **2026-12-18**, Stage `3.5` improved Finance-scoped native Android date/time picker theming and Ethiopia `UTC+3` anchoring, and introduced `DaywellDatePickerField`, `DaywellTimePickerField`, `DaywellCalendarMonthSelector`, `DaywellOptionPicker`, `DaywellOptionItem`, and `showDaywellOptionPicker` (exported via `shared_ui_widgets.dart`, plus `DaywellIcons.time`) while preserving all Ethiopian/Gregorian invariants, stored `YYYY-MM-DD` dates, accounting/SMS workflows, global `DaywellTheme`, non-Finance pickers, and Stage `3.6–3.8` boundaries.

### 3H.1 Native vs. Custom Picker Strategy & APIs

- **Native Android Date & Time Pickers (Preserved & Finance-Scoped):**
  - `DaywellFinanceTheme.fromTheme(...)` (`flutter_app/lib/core/theme/daywell_finance_theme.dart`) registers Finance-only `DatePickerThemeData` and `TimePickerThemeData` overrides (`groupedElevatedBackground`, `tint`, `separator`, `sheetTopRadius`, `DaywellTypography`, tabular digits, and `>=48dp` Confirm/Cancel button hit targets) without modifying global `DaywellTheme` / `DaywellComponentThemes`.
  - `FinanceUiFormatters.pickCalendarDate` (`flutter_app/lib/ui/screens/finance/finance_formatters.dart`) preserves native Android `showDatePicker` behavior while anchoring `currentDate` to Ethiopia `UTC+3` (`CalendarDate.today()`), and `FinanceUiFormatters.pickTimeOfDay` adds Finance-scoped native `showTimePicker` returning `DayTimeOfDay?`.
- **`DaywellDatePickerField` / `.finance` & `DaywellTimePickerField` / `.finance`** (`flutter_app/lib/ui/widgets/pickers/daywell_date_time_picker_fields.dart`):
  - Finance grouped `borderless` / `filled` field rows (`DaywellFinancePickerStyle`) displaying dual-calendar or single-system `CalendarDate` (`SharedDateFormatter`) and tabular `DayTimeOfDay` (`12h` / `24h` + optional `UTC+3`), preserving current values on Cancel/Dismiss, offering explicit `allowClear`, enforcing `>=48dp` touch targets, and exposing clean button/value semantics.
- **`DaywellCalendarMonthSelector` / `.finance`** (`flutter_app/lib/ui/widgets/pickers/daywell_date_time_picker_fields.dart`):
  - Custom Ethiopian (`13` months: `12 x 30d + Pagume 5/6d`, leap years `year % 4 == 3`) and Gregorian (`12` months, `4/100/400` leap years) month/year stepping control plus tap-to-jump 13-month `showDaywellOptionPicker` sheet, delegating 100% of math and formatting to `CalendarDate`, `EthiopianDate`, `CalendarEngine`, `CalendarMetadata`, and `SharedDateFormatter`.
- **`DaywellOptionPicker<T>` / `.finance`, `DaywellOptionItem<T>`, & `showDaywellOptionPicker<T>`** (`flutter_app/lib/ui/widgets/pickers/daywell_option_picker.dart`):
  - Grouped selection lists built on `DaywellGroupedSection`, `DaywellListRow`, `DaywellSearchField.finance` (optional `enableSearch`), `DaywellButton.finance`, `DaywellEmptyState`, and `showDaywellSheet`: checkmark (`DaywellIcons.check`) + `SemanticsFlag.isSelected` state, disabled option suppression, optional Clear callback, and `null` return on Cancel/barrier/Back dismissal without accidental selection or state mutation.

### 3H.2 Existing Finance Date/Time/Option Picker Audit & Stage 4 Candidates

- **Finance Date Pickers (`22` call sites across 9 Finance files + `1` shared helper; untouched):** `finance_overview_tab.dart` (`1`), `finance_plan_tab.dart` (`5`), `finance_composer_sheet.dart` (`3`), `finance_transactions_tab.dart` (`2`), `finance_reports_tab.dart` (`2` custom dates + Ethiopian Month `<` `label` `>` switcher at line `249`), `finance_accounts_tab.dart` (`2`), `finance_setup_wizard.dart` (`1`), `finance_sms_drafts_sheet.dart` (`4`), `people_balances_sheets.dart` (`6` — 3 fields with start/due/settlement pickers), `finance_transaction_detail_sheet.dart` (`1`). Note: `dashboard_view.dart:846` also invokes `FinanceUiFormatters.pickCalendarDate` outside `FinanceThemeScope`, where `scopeToFinance` stays `false` and global `DaywellTheme` applies.
- **Finance Time Pickers (`0` inside Finance screens):** Finance persists `YYYY-MM-DD` civil dates; its `20:00 (UTC+3)` daily reminder time picker lives inside non-Finance `NotificationsSettingsScreen` (kept completely untouched).
- **Stage 4 Adoption Candidates:** `DaywellDatePickerField.finance` for transaction/bill/debt/filter date rows (`4.2`, `4.4`–`4.6`, `4.8`–`4.11`), `DaywellCalendarMonthSelector.finance` for Reports Ethiopian Month selection (`4.5`), and `showDaywellOptionPicker` for searchable Account/Category/Person & transaction filter selection (`4.2`, `4.6`, `4.9`–`4.11`).
- **Non-Finance Call Sites (100% Untouched):** `CalendarView` custom Ethiopian/Gregorian month/year jump dialog, `TasksView` & `task_reminder_widgets.dart`, `project_ui_helpers.dart`, `NotificationsSettingsScreen`, and `DashboardView` remain unchanged.

### 3H.3 Verification Status & Limitations

- **Verified Locally (Node Governance):** `npm run check-ui` and `npm run lint` passed locally (`0` `Colors.*` / `Color(0x...)` violations; all `Daywell*` primitive symbols intact; `iosMigrated` allowlist unchanged).
- **Pending Flutter CI Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, `flutter_app/test/daywell_finance_pickers_test.dart`, `daywell_finance_theme_test.dart`, and `daywell_icons_test.dart` (alongside Stages `3.1`–`3.4` Flutter tests) require CI execution because Flutter/Dart SDK is absent in this container.

---

## 3I. Stage 3.6 Dialogs, Menus & Notifications Record

On **2026-12-18**, Stage `3.6` added Finance-scoped dialog, contextual menu, modal action sheet, toast/snackbar feedback, restrained status badge, and inline banner primitives (`§3I`), adopted them cleanly at a small representative set of Finance call sites, and preserved all accounting invariants, notification scheduling/channels/quiet hours/permissions, non-Finance screens, global `DaywellTheme`, `DaywellStatusTone` values, and Stage `3.7–3.8` boundaries.

### 3I.1 Menu & Presentation Decision (`PopupMenuButton` + `showDaywellSheet`, Zero New Dependencies)

- Under `ADR-021` Stage `1.7` (`pull_down_button` discontinued and bound to `SF Pro` / `CupertinoIcons`), Stage `3.6` uses Flutter's built-in `PopupMenuButton` for anchored contextual menus (`DaywellContextMenuButton.finance`) and `showDaywellSheet` + `DaywellGroupedSection` + `DaywellListRow` + `DaywellButton.finance` for grouped modal action sheets (`DaywellActionSheet.finance` / `showDaywellActionSheet`), adding zero packages and zero Cupertino dialog chrome (`CupertinoAlertDialog` / `CupertinoActionSheet` avoided to preserve Android system Back, scrim dismissal, font scaling, and Daywell typography).

### 3I.2 Stage 3.6 Component APIs, Safeguards & Theme Scoping

- **Finance Popup Menu Theme:** `DaywellFinanceTheme.fromTheme(...)` registers `popupMenuTheme` (`groupedElevatedBackground`, `cardRadius`, DPR hairline `separator`, `elevationMedium`, `DaywellTypography.subhead`, disabled `labelQuaternary`) without modifying global `DaywellTheme` / `DaywellComponentThemes`.
- **Confirmation, Unsaved-Changes & Message Dialogs:**
  - `DaywellConfirmationDialog.finance` / `.showFinance` (`daywell_confirmation_dialog.dart`) and `showFinanceConfirmationDialog` (`finance_modal_theme.dart`): retain `AlertDialog` compatibility + `DaywellButton.finance` (`plain` Cancel, `filled` Confirm, `destructive` + `warning` icon & semantic label for destructive flows) and `Future<bool>` return (`false` on Cancel/barrier/Back).
  - `DaywellUnsavedChangesDialog.finance` / `.showFinance` (`daywell_unsaved_changes_dialog.dart`), `showFinanceUnsavedChangesDialog`, and `DaywellSheetHost._showUnsavedChangesPrompt`: preserve 3-way `DaywellUnsavedChangesAction` (`save`, `discard`, `cancel`, resolving barrier/Back to `.cancel`).
  - `DaywellMessageDialog` / `.finance` / `showFinance` / `showFinanceInfo` / `showFinanceError` (`daywell_message_dialog.dart`) + `finance_modal_theme.dart` wrappers: info (`'Got it'`, barrier-dismissible) and error (`'OK'`, `barrierDismissible: false` by default for explicit acknowledgement, optional secondary button).
- **Menus & Action Sheets (`menus/`):**
  - `DaywellMenuAction<T>` (`daywell_menu_action.dart`): immutable descriptor with `value`, `label`, `subtitle`, `icon`, `isDestructive`, `enabled`, `selected`, `semanticLabel`.
  - `DaywellContextMenuButton<T>` / `.finance` (`daywell_context_menu.dart`): `>=48dp` trigger and menu items, automatic `PopupMenuDivider` before destructive actions, selected checkmark, disabled suppression, and `onCancelled` callback.
  - `DaywellActionSheet<T>` / `.finance` / `showDaywellActionSheet<T>` (`daywell_action_sheet.dart`): inset grouped standard + destructive sections with explicit full-width `Cancel` resolving Cancel/scrim/Back to `null`.
- **Feedback, Status Badges & Status Banners (`feedback/`):**
  - `DaywellFinanceFeedbackToast` & `DaywellFinanceFeedback` (`success`, `info`, `warning`, `error`, `show`) (`daywell_finance_feedback.dart`): calm `groupedElevatedBackground` toast card with hairline `separator`, `floatingShadow`, semantic tone icon badge, optional action (`>=48dp` `DaywellButton.finance`), optional dismiss button, `320dp` + `>=1.6x` text-scale wrapping, `Semantics(liveRegion: true)`, and nearest `ScaffoldMessenger` resolution (honoring `FinanceView`'s local `ScaffoldMessenger`); `showFinanceSnackBar` additively bridges optional `tone`, `actionLabel`, `onAction`, and `hideCurrent` backward compatibly.
  - `DaywellStatusBadge.finance` / `.financeStatus` + `DaywellFinanceStatusKind` (`draft`, `needsReview`, `approved`, `pending`, `completed`, `warning`, `error`, `info`, `neutral`) (`daywell_status_badge.dart`): restrained `fillTertiary`/`labelSecondary` neutral/draft surface and hairline semantic badges (`DaywellStatusTonePalette.resolveFromSemantic`) preserving non-Finance `DaywellStatusBadge` and `enum DaywellStatusTone`.
  - `DaywellStatusBanner.finance` (`daywell_status_banner.dart`): hairline banners with `DaywellButton.finance` (`plain`) action, `DaywellIconButton` dismiss, and preserved `liveRegion`/`semanticLabel`.

### 3I.3 Representative Call-Site Adoption vs. Stage 4 Deferral

- **Adopted in Stage 3.6 (Small Representative Set):**
  - `finance_modal_theme.dart`: `showFinanceConfirmationDialog`, `showFinanceUnsavedChangesDialog`, `showFinanceMessageDialog`/`Info`/`Error`, and semantic `showFinanceSnackBar`.
  - `DaywellSheetHost`: Finance-scoped `DaywellUnsavedChangesDialog.finance` when `useFinanceTheme == true`.
  - `FinanceInfoButton` (`finance_shared_widgets.dart`): calls `DaywellMessageDialog.showFinanceInfo`.
  - `FinanceAccountsTab` (`finance_accounts_tab.dart`): account card menu uses `DaywellContextMenuButton<String>.finance`, and the 3 account card status chips (`Prepaid Credit`, `SMS differs`, `N SMS pending`) use `DaywellStatusBadge.finance`.
  - `FinanceTransactionsTab` (`finance_transactions_tab.dart`): Daily Finance Close confirmation uses `DaywellFinanceFeedback.success`.
  - `FinanceOverviewTab` (`finance_overview_tab.dart`): overview alert banners use `DaywellStatusBanner.finance`.
- **Deferred to Stage 4 (`4.1–4.12`):** Remaining `AlertDialog` sites (`finance_reports_tab`, `finance_more_tab`, `finance_composer_sheet`, `people_balances_sheets`, `finance_accounts_tab`), remaining `FinanceOverflowMenuButton` / `_FinanceSectionPickerFallback` menus (`finance_plan_tab`, `people_balances_cards`, `finance_phone_navigation`), remaining `showFinanceSnackBar` calls (`14` other sites), remaining `DaywellStatusBadge` / `DaywellStatusBanner` instances across `Transactions`, `Plan`, `Reports`, `More`, `SMS Drafts`, and `People & Balances`, plus all non-Finance screens (`DashboardView`, `MoreView`, `NotificationsSettingsScreen`, `BackupView`, `TasksView`, `NotesView`).

### 3I.4 Verification Status & Limitations

- **Verified Locally (Node Governance):** `npm run check-ui` and `npm run lint` passed locally (`0` `Colors.*` / `Color(0x...)` violations; all `Daywell*` primitive symbols intact; `iosMigrated` allowlist unchanged).
- **Pending Flutter CI Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, `flutter_app/test/daywell_finance_dialogs_menus_feedback_test.dart`, `daywell_finance_theme_test.dart`, `stage23_finance_phone_navigation_test.dart`, `stage_f6_finance_plan_initial_section_test.dart`, and Stages `3.1`–`3.5` Flutter tests require CI execution because Flutter/Dart SDK is absent in this container.

---

## 3J. Stage 3.7 Loading, Empty and Error States Record

On **2026-12-18**, Stage `3.7` added Finance-scoped loading, linear progress, empty-state, and recoverable/non-recoverable error-state primitives (`§3J`), adopted them cleanly at a small representative set of Finance call sites, and preserved all loading/controller/repository async logic, double-entry/ETB invariants, non-Finance modules, global `DaywellTheme`, and Stage `3.8` / `Stage 4` boundaries.

### 3J.1 Skeleton Placeholder Rationale

- **Omitted Intentionally (Verified Against Live Finance Data Flow):** `FinanceController.loadAll()` hydrates the full local Drift SQLite snapshot once on entry (`isLoading: true -> false`) before branching between `FinanceSetupWizard` (`!isSetupCompleted`) and `FinanceWorkspaceContentHost`. Subsequent switches across `Overview`, `Transactions`, `Accounts`, `Plan`, `Reports`, `More`, and `People & Balances` render synchronously from `FinanceModuleState` without per-tab shimmer waits or fixed pre-known row geometries. Adding speculative skeleton placeholders would misrepresent onboarding vs. empty vs. populated layouts and contradict `ADR-021` restraint.

### 3J.2 Stage 3.7 Component APIs, Safeguards & Theme Scoping

- **Loading & Progress (`indicators/`):**
  - `DaywellLoadingIndicator.finance` & `DaywellFinanceLoadingPresentation` (`inline`, `section`, `fullContent`) (`daywell_loading_indicator.dart`): quiet proportional spinners (`semantic.tint`, `18/22/26dp`), optional `label`/`subtitle`, optional `grouped` hairline container for section-level loading, `320dp` + `2.0x` text-scale bounds, opt-in `liveRegion` (default `false`), and zero fake progress percentages, while preserving `DaywellLoadingIndicator(...)` globally.
  - `DaywellProgressBar.finance` (`daywell_progress_bar.dart`): refined `6dp` bar over `semantic.fillSecondary` / `semantic.tint` (or `DaywellStatusTonePalette.resolveFromSemantic` when `tone != null`), `DaywellTypography.footnote` + `tabularFigures` readout, `NaN`/infinity and `0.0..1.0` clamping, `>=1.6x` `Wrap` layout, and indeterminate (`value: null`) support without fabricated percentages.
  - `DaywellButton.finance(isLoading: true)`: already implemented in Stage `3.2` and regression-tested alongside Stage `3.7` loading states.
- **Empty States (`cards/daywell_empty_state.dart`):**
  - `DaywellEmptyState.finance`: supports nullable `icon` (`IconData?` — optional, omitted cleanly when `null`), `message` title, optional concise `subtitle` description, optional primary (`DaywellFinanceButtonVariant.tinted`) and secondary (`DaywellFinanceButtonVariant.plain`) `DaywellButton.finance` actions (whitespace-only labels or null callbacks omit buttons cleanly), and `compact` + `grouped` hairline surface variants, while preserving `DaywellEmptyState(required IconData icon, ...)` identically for all non-Finance screens.
- **Error States & Sanitization (`patterns/daywell_error_state.dart`, `patterns/daywell_content_state.dart`):**
  - `DaywellErrorState` / `DaywellErrorState.finance` (exported via `shared_ui_widgets.dart`): visually and semantically separated from neutral empty states (`Error:` semantic prefix, `DaywellStatusTone.error` hairline border/badge), supporting `title`, optional `message`, optional `icon` (`showIcon`), optional `onRetry` (Retry renders **only** when `onRetry != null && retryLabel.trim().isNotEmpty`), optional `onSecondaryAction`, optional `onDismiss` (`'Dismiss'`), and `compact` / `grouped` variants.
  - `DaywellErrorState.sanitizeDisplayMessage(...)`: filters internal SQL/Drift (`SqliteException`, `SELECT ... FROM`, `no such table`, `constraint failed`), stack frames (`#0 ...`), `package:` / `.dart:` / device filesystem paths (`/data/user/...`), and raw runtime exception dumps into `defaultUserSafeMessage` while preserving clean user-facing domain messages and stripping trivial `'Exception: '` / `'Bad state: '` prefixes.
  - `DaywellContentState.finance`: delegates `loading`, `empty`, and `error` to `DaywellLoadingIndicator.finance`, `DaywellEmptyState.finance`, and `DaywellErrorState.finance` while leaving non-Finance `DaywellContentState(...)` (and its `DaywellStatusBanner` error output) unchanged.

### 3J.3 Representative Call-Site Adoption vs. Stage 4 Deferral

- **Adopted in Stage 3.7 (Small Representative Set):**
  - `FinanceView` (`finance_view.dart`): initial ledger load uses `DaywellContentState.finance` and top action-error banner uses `DaywellStatusBanner.finance` with `DaywellErrorState.sanitizeDisplayMessage(financeState.errorMessage!)` (preserving `'Finance Action Error'`, `'Reload'`, and `'Dismiss'`).
  - `PeopleBalancesWorkspace` (`people_balances_workspace.dart`): initial workspace loading uses `DaywellContentState.finance`, and the deduplicated `pb_error_banner` helper uses `DaywellErrorState.finance(..., compact: true)`.
  - `FinanceAccountsTab` (`finance_accounts_tab.dart`): empty active accounts view uses full-content `DaywellEmptyState.finance`.
  - `PeopleBalancesCards` (`people_balances_cards.dart`): empty active person balances card uses compact grouped `DaywellEmptyState.finance(compact: true, grouped: true)`.
  - `FinanceSetupWizard` (`finance_setup_wizard.dart`): `Onboarding Progress` bar uses `DaywellProgressBar.finance`.
- **Deferred to Stage 4 (`4.1–4.12`):** Remaining `DaywellEmptyState` sites (`FinanceTransactionsTab`, `FinancePlanTab`, `FinanceMoreTab`, `FinanceSmsDraftsSheet`, remaining sections in `PeopleBalancesWorkspace`; `DaywellOptionPicker` Finance empty/no-match branches completed in Stage `3.8`), remaining `DaywellProgressBar` charts/bars (`FinancePlanTab`, `FinanceReportsTab`, `PeopleBalancesCards`), remaining inline `DaywellStatusBanner` error sites (`FinanceReportsTab`, `FinanceAccountsTab`, `FinanceSmsDraftsSheet`, detail/composer sheets), and all non-Finance screens (`Today`, `Tasks`, `Projects`, `Notes`, `Calendar`, `Daily Rhythm`, `More`, `Backup`, `NotificationsSettings`).

### 3J.4 Verification Status & Limitations

- **Verified Locally (Node Governance):** `npm run check-ui` and `npm run lint` passed locally (`0` `Colors.*` / `Color(0x...)` violations; all `Daywell*` primitive symbols intact; `iosMigrated` allowlist unchanged).
- **Pending Flutter CI Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, `flutter_app/test/daywell_finance_states_test.dart`, `daywell_shared_primitives_test.dart`, `daywell_shared_patterns_test.dart`, `stage_f11c_finance_workspace_shell_test.dart`, `post_f11c_finance_integration_corrections_test.dart`, `stage_p5_people_balances_ui_test.dart`, and Stages `3.1`–`3.6` Flutter tests require CI execution because Flutter/Dart SDK is absent in this container.

---

## 3K. Stage 3.8 Component Showcase, Audit & Test Consolidation Record

On **2026-12-18**, Stage `3.8` completed the Shared Component Library phase (`Stages 3.1`–`3.8`) without expanding migration to non-Finance screens or starting `Stage 4`:

### 3K.1 Cross-Stage Audit & Compatibility Fix

- **Audited All Stages `3.1`–`3.7` Exports & Call Sites:** Verified `shared_ui_widgets.dart` barrel exports, `.finance` vs global constructor isolation, `DaywellFinanceTheme` scoping, accessibility (`>= 48dp` targets, `MergeSemantics`, live regions), narrow `320dp` and `2.0x` text-scale safety, and zero raw color literals (`0 Color(0x...)` and `0` unallowlisted `Colors.*`).
- **`DaywellOptionPicker` Empty-State Consistency (`daywell_option_picker.dart`):** Updated `useFinance` empty and no-match branches from standard Material `DaywellEmptyState` (`DaywellButtonVariant.primary`) to Stage `3.7` `DaywellEmptyState.finance(..., compact: true, grouped: true)` while leaving non-Finance `DaywellOptionPicker(...)` rendering untouched and keeping all Stage `3.5` assertions (`'No options available'`, `'No matching options'`, `'Clear search'`) intact.

### 3K.2 Developer Finance Component Showcase & Consolidated Tests

- **Developer-Only `DaywellFinanceShowcase` (`flutter_app/lib/ui/widgets/finance/daywell_finance_showcase.dart`):** Standalone local-state developer widget (not registered in production app routes, zero controller/database/network access) linked additively via `DaywellThemeShowcase`'s `AppBar` action (`DaywellThemeShowcase.financeShowcaseButtonKey`).
  - **Developer Preview Controls:** Local Light/Dark `DaywellFinanceTheme` toggle (isolated from saved user theme settings), `1.0x`/`2.0x` `TextScaler` preview, and `Full`/`390dp`/`320dp` width framing.
  - **All 6 Stage 3 Component Families Demonstrated:** Grouped lists & cards (`DaywellGroupedSection`, `DaywellListRow`, `DaywellCard`, `DaywellSectionHeader`, `DaywellSectionContainer`), Finance buttons (`DaywellButton.finance` across all 5 variants, 3 sizes, disabled, loading, `DaywellIconButton`), text fields & selection (`DaywellTextField.finance` filled/borderless, `DaywellSearchField.finance`, `DaywellDropdownField.finance`, `DaywellSwitchTile.finance`, `DaywellCheckboxTile.finance`, `DaywellRadioTile.finance`, `DaywellSegmentedControl.finance`, `DaywellStepper.finance`), pickers (`DaywellDatePickerField.finance`, `DaywellTimePickerField.finance`, `DaywellCalendarMonthSelector.finance` demonstrating real `CalendarDate`/`EthiopianDate` 13-month + Pagume leap and Gregorian switching, inline + modal `DaywellOptionPicker.finance`), dialogs/menus/feedback (`DaywellConfirmationDialog.showFinance`, `DaywellUnsavedChangesDialog.showFinance`, `DaywellMessageDialog.showFinanceInfo`/`.showFinanceError`, `DaywellContextMenuButton.finance`, `showDaywellActionSheet`, `DaywellFinanceFeedback`, `DaywellFinanceFeedbackToast`, `DaywellStatusBadge.finance`/`.financeStatus`, `DaywellStatusBanner.finance`), and states (`DaywellLoadingIndicator.finance`, `DaywellProgressBar.finance`, `DaywellEmptyState.finance`, `DaywellErrorState.finance`, interactive `DaywellContentState.finance`).
- **Consolidated Regression & Showcase Tests (`flutter_app/test/daywell_finance_stage3_consolidated_test.dart`):** Verifies showcase sections across Light/Dark, `2.0x` text scale, `320dp` narrow viewport, Ethiopian Pagume 6-day leap & Gregorian switching, modal option picker + empty search recovery, dialog/menu/toast triggers, `DaywellThemeShowcase` developer navigation, `shared_ui_widgets.dart` exports, and non-Finance `DaywellTheme` isolation.
- **Stage 3 Component Reference Documentation:** Published [`stage-3-finance-component-reference.md`](./stage-3-finance-component-reference.md) covering purpose, APIs, tokens, accessibility, usage boundaries, and swipe-action deferral (`Stage 4` / `Stage 9`).

### 3K.3 Verification Status & Limitations

- **Verified Locally (Node Governance):** `npm run check-ui` and `npm run lint` passed locally (`0` `Colors.*` / `Color(0x...)` violations; all `Daywell*` primitive symbols intact; `iosMigrated` allowlist unchanged).
- **Pending Flutter CI Verification (Blocked by Container Tooling):** `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, `flutter_app/test/daywell_finance_stage3_consolidated_test.dart`, and Stages `3.1`–`3.7` Flutter test suites require CI execution because Flutter/Dart SDK is absent in this container.

---

## 3L. Stage 4.1 Finance Workspace and Shared Finance Widgets Record

On **2026-12-18**, Stage `4.1` applied the Stage 3 component library to the shared Finance workspace shell and reusable `FinanceSharedWidgets` without beginning Stage `4.2+` screen migrations, moving SMS drafts (`4.2`/`4.9`), changing `+ Record` / `Quick Capture` / `More & Settings` header visibility, or altering any accounting, ETB, SQLite `v18`, or non-Finance module behavior:

### 3L.1 Finance Workspace Navigation & Chrome

- **`DaywellNavBar` / `.finance` (`flutter_app/lib/ui/widgets/patterns/daywell_nav_bar.dart`, exported via `shared_ui_widgets.dart`):**
  - Additive Finance-scoped navigation bar supporting compact bar mode (`DaywellTypography.headline`) and large-title mode (`DaywellTypography.largeTitle`), optional `leading` and `actions` with narrow/`2.0x` text-scale wrap safety, optional `bottom` slot, `groupedBackground` fill, and DPR-aware `DaywellHairline` bottom `separator` without altering global `DaywellTheme.appBarTheme`.
- **`FinanceView` (`flutter_app/lib/ui/screens/finance_view.dart`):**
  - Phone (`< 840dp`) header delegates to `DaywellNavBar.finance` for primary large-title sections, `More` screen, and secondary destination bars; wide (`>= 840dp`) `AppBar` adopts `groupedBackground`, `labelPrimary`, `separator` hairline bottom border, `DaywellTypography.title3`, and `DaywellIcons`.
  - `+ Record` adopts `DaywellButton.finance(variant: DaywellFinanceButtonVariant.filled, size: DaywellFinanceButtonSize.small)` while strictly preserving `+ Record`, `Quick Capture`, and `More & Settings` visibility and all keys (`navToggleButtonKey`, `recordButtonKey`, `quickCaptureButtonKey`, `moreSettingsButtonKey`, `phoneMoreButtonKey`, `phoneBackButtonKey`).
- **`FinancePhoneSectionControl` & `FinancePhoneMoreScreen` (`flutter_app/lib/ui/widgets/finance/finance_phone_navigation.dart`):**
  - `FinancePhoneSectionControl` delegates its 4-segment bar to `DaywellSegmentedControl<FinancePrimarySection>.finance` while keeping `FinancePhoneSectionControl.segmentKey(...)` and the Finance-styled `PopupMenuButton` fallback (`pickerButtonKey`) on `< 308dp` or `> 1.3x` scale.
  - `FinancePhoneMoreScreen` replaces duplicated custom grouped cards/rows with Stage 3 `DaywellGroupedSection` (`leadingIconSeparatorIndent`), `DaywellListRow`, and `DaywellStatusBadge.finance` while retaining all secondary items (`SMS Drafts` pending badge retained until Stage `4.2`/`4.9`), `destinationKey(...)`, and `reopenSetupKey`.
- **`FinanceWorkspaceNavPanel` (`flutter_app/lib/ui/widgets/finance/finance_workspace_nav_panel.dart`):**
  - Retains `DaywellWorkspaceNavSectionHeader`, `DaywellWorkspaceNavRow`, `248dp` collapsible sidebar width, and all 15 visible destinations under `groupedBackground` + DPR-aware `DaywellHairline` `separator` dividers and `DaywellIcons.closeRounded`.

### 3L.2 Shared Finance Widgets (`flutter_app/lib/ui/widgets/finance/finance_shared_widgets.dart`)

- **`FinanceAmountTone` & `FinanceAmountText`:** Enforces `FontFeature.tabularFigures()` via `DaywellTypography.withTabularFigures` across hero, prominent, and standard amounts while adding optional `FinanceAmountTone` (`neutral`, `income`, `expense`, `transfer`, `muted`) and `maxLines` with 100% backward compatibility.
- **`FinanceMetricRow`:** Adopts Finance typography, right-aligned tabular figures, optional `leadingIcon`, `valueTone`, `showDivider`, unbounded `Row` compatibility, and clean vertical stacking under `< 240dp` or `>= 1.6x` text scaling.
- **`FinanceStatCell` & Additive `FinanceSummaryTile`:** Aligns label/primary tabular figure/optional `supportingText`/optional `icon`/optional `statusBadge`, and adds `FinanceSummaryTile` built on `DaywellCard` + hairline border.
- **`FinanceSectionBar`, `FinanceCollapsibleCard`, & `FinanceOverflowMenuButton<T>`:** Adopts `DaywellStatusBadge.finance` count pills, optional `subtitle`, `DaywellCard` + `DaywellHairline` collapsible framing (`leadingIcon` optional, `>=48dp` touch target), `DaywellIcons`, and Finance popup menu styling (`groupedElevatedBackground`, `separator` hairline, `>=48dp`).

### 3L.3 Governance, Tests & Limitations

- **Allowlist (`scripts/ui_consistency_allowlist.json`):** Registered all 6 Stage 4.1 files under `flutter.iosMigrated` with zero exemptions (`finance_view.dart`, `finance_phone_navigation.dart`, `finance_shared_widgets.dart`, `finance_workspace_content_host.dart`, `finance_workspace_nav_panel.dart`, `daywell_nav_bar.dart`).
- **Tests (`flutter_app/test/stage41_finance_workspace_and_shared_widgets_test.dart`):** Added Stage 4.1 widget coverage across `DaywellNavBar.finance`, phone/wide `FinanceView`, `FinancePhoneMoreScreen`, all `FinanceSharedWidgets`, Light/Dark modes, `320dp` + `2.0x` text scale, and non-Finance `DaywellTheme` isolation.
- **Pending Flutter CI Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, and Flutter test execution (`stage41_finance_workspace_and_shared_widgets_test.dart` and existing Finance/shell suites) require CI because Flutter/Dart SDK is absent in this container.

---

## 3M. Stage 4.2 Finance Overview Tab Record

On **2026-12-18**, Stage `4.2` migrated `FinanceOverviewTab` (`flutter_app/lib/ui/screens/finance/finance_overview_tab.dart`) onto the Finance design system, Stage 3 component library, and Stage 4.1 shared Finance widgets without starting Stage `4.3+` or altering any calculations, ETB isolation invariants, navigation routes, or non-Finance screens:

### 3M.1 Overview Sections Migrated

- **Finance Theme & Grouped Canvas:** Wraps `FinanceOverviewTab` inside `FinanceThemeScope` automatically when mounted standalone (`!DaywellFinanceTheme.isActive(context)`) and renders the `ListView` on `semantic.groupedBackground` using `context.daywellMetrics` spacing (`screenMarginHorizontal`, `spacingCompact`, `spacingLg`, `spacingXl`).
- **Available to Spend Hero Card:** Uses `DaywellCard` (`groupedSecondaryBackground`, DPR-aware `DaywellHairline` border / `error` border tint during `isShortfall`, `groupedSectionRadius`), `DaywellTypography`, tabular `FinanceAmountText`, `DaywellStatusBadge.finance(label: 'Shortfall', tone: error, compact: true)`, `DaywellButton.finance` actions (`Through ...`, `Breakdown`, `Reset Month`) with `DaywellIcons`, `FinanceMetricRow` (`+ Prepaid Card Credit`), and `FinanceStatCell`s (`Net Worth`, `Vault Savings`, and `>=48dp` interactive `Owed to You` preserving `ValueKey('finance_overview_owed_to_you_btn')`).
- **Alerts & Quick Actions:** Retains all 6 actionable `DaywellStatusBanner.finance` alerts and moves Quick Actions under `FinanceSectionBar(title: 'Quick Actions')` with `>=48dp` `DaywellButton.finance` (`medium`) triggers (`Expense`, `Income`, `Transfer`, `More`/`Less`, `Split Expense`, `Lend`, `Borrow`, `SMS Drafts`).
- **This Month & Accounts Snapshot:** Pairs `FinanceSectionBar` (`Full Report`, `Manage`, count badge) with hairline `DaywellCard` (`FinanceMetricRow` Income/Expenses/Net + `DaywellProgressBar.finance` Top Spending bars) and `DaywellEmptyState.finance(compact: true, grouped: true)` or `DaywellGroupedSection` + `DaywellListRow` (with `DaywellStatusBadge.finance` `'SMS differs'` and `'View All N Accounts'` row when `> 6`).
- **Legacy Non-ETB Archive & Breakdown Sheet:** Adopts `DaywellIcons.archive` + `DaywellButton.finance` inside `FinanceCollapsibleCard` (`'Legacy Non-ETB Archive (Read-Only)'`), and frames `_showBreakdownSheet` inside `showDaywellSheet(useFinanceTheme: true)` with `DaywellGroupedSection` + `FinanceMetricRow`s + full-width `DaywellButton.finance` `'Close'`.

### 3M.2 Governance, Tests & Limitations

- **Allowlist (`scripts/ui_consistency_allowlist.json` & `scripts/tests/ui_consistency_governance.test.mjs`):** Added `flutter_app/lib/ui/screens/finance/finance_overview_tab.dart` to `flutter.iosMigrated` (zero exemptions; `iosMigratedCount == 7`).
- **Tests (`flutter_app/test/stage42_finance_overview_tab_test.dart`):** Covers Hero figures, shortfall badge/banner, horizon reset, `showDaywellSheet` Breakdown, Quick Actions (`FinanceComposerSheet`, `More`/`Less`, `SMS Drafts`), all status banners + dismissal, `This Month` Top Spending `DaywellProgressBar.finance`, empty & `>6` `Accounts` (`DaywellGroupedSection`, `DaywellListRow`, `'SMS differs'`), `Legacy Non-ETB Archive`, Light/Dark modes, `320dp` + `2.0x` text scale, `1024dp` wide layout, `tabularFigures()`, and non-Finance `DaywellTheme` isolation.
- **Pending Flutter CI Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, and Flutter widget test runs (`stage42_finance_overview_tab_test.dart` and existing Finance/shell suites) require CI because Flutter/Dart SDK is absent in this container.

---

## 3N. Stage 4.3 Finance Transactions Tab and Detail Sheet Record

On **2026-12-18**, Stage `4.3` migrated `FinanceTransactionsTab` (`flutter_app/lib/ui/screens/finance/finance_transactions_tab.dart`) and `FinanceTransactionDetailSheet` (`flutter_app/lib/ui/widgets/finance/finance_transaction_detail_sheet.dart`) onto the Finance design system, Stage 3 component library, and Stage 4.1 shared Finance widgets without starting Stage `4.4+` or altering any transaction filtering, date-grouping calculations, ETB/double-entry accounting invariants, void/refund behavior, or non-Finance screens:

### 3N.1 Transactions Tab (`FinanceTransactionsTab`)

- **Finance Theme, Header & View Modes:** Wraps `FinanceTransactionsTab` inside `FinanceThemeScope` when mounted standalone (`!DaywellFinanceTheme.isActive(context)`), renders on `semantic.groupedBackground`, preserves `all`, `voidedOnly`, and `legacyOnly` view modes, and frames `DaywellLoadingIndicator.finance`, `DaywellErrorState.finance`, `DaywellEmptyState.finance`, and `DaywellStatusBanner.finance` (`Pending SMS Drafts` / `Daily Finance Close`).
- **Search & Filter Controls:** Replaces Material search/filter controls with `DaywellSearchField.finance`, primary `DaywellSegmentedControl<String>.finance` (`All`, `Expenses`, `Income`, `Transfers`, `Needs Review`) + secondary `DaywellSegmentedControl<String>.finance` (`All` / `Manual` / `SMS` when `showAdvancedFilters` is active), `DaywellButton.finance` (`Filters`, `Clear Filters`, `Review Drafts`), `showDaywellOptionPicker` for account/category/date filters, and `DaywellSwitchTile.finance` (`Show Voided`).
- **Date-Grouped Transaction History:** Groups existing rows into `FinanceSectionBar` date headings + `DaywellGroupedSection` / `DaywellListRow` items with semantic direction icons (`DaywellIcons`) paired with tabular `FinanceAmountText`, category/account/time metadata, and `DaywellStatusBadge.finance` indicators (`Voided`, `Correction`, `SMS`, `Pending`, `Legacy`).

### 3N.2 Transaction Detail Sheet (`FinanceTransactionDetailSheet`)

- **`showDaywellSheet` Presentation:** Migrates `FinanceTransactionDetailSheet.show`, `_showManualSplitPortionSheet`, `_promptVoidReason`, and `_openExpenseRefundSheet` onto `showDaywellSheet(..., useFinanceTheme: true)` with zero `AlertDialog`, `ListTile`, `ElevatedButton`, `FilledButton`, `showModalBottomSheet`, `Colors.*`, or `Color(0x...)`.
- **Structured Sections & Dirty Guards:** Presents hero tabular `FinanceAmountText` + non-color-only direction badge (`Money In`, `Money Out`, `Internal Transfer`, `Non-Cash Record`), `DaywellStatusBadge.finance` status/type/SMS pills, `DaywellGroupedSection` + `FinanceMetricRow` details, collapsed-by-default `FinanceCollapsibleCard` sections (`Original SMS message` and `Accounting details`), sibling split `DaywellListRow` navigation, `DaywellButton.finance` actions (`Refund Expense` / `Partial Refund`, `Void Entry`), and `hasUnsavedChanges` guards on both the void reason and expense refund sheets.

### 3N.3 Governance, Tests & Limitations

- **Allowlist (`scripts/ui_consistency_allowlist.json` & `scripts/tests/ui_consistency_governance.test.mjs`):** Added `flutter_app/lib/ui/screens/finance/finance_transactions_tab.dart` and `flutter_app/lib/ui/widgets/finance/finance_transaction_detail_sheet.dart` to `flutter.iosMigrated` (zero exemptions; `iosMigratedCount == 9`).
- **Tests:** Updated Material chip selectors in `stage_f7b_finance_transactions_view_mode_test.dart`, `stage_f11b_finance_workspace_content_host_test.dart`, and `stage3b3_split_portions_test.dart`, and added `flutter_app/test/stage43_finance_transactions_and_detail_test.dart` covering Light/Dark Finance themes, standalone `FinanceThemeScope`, search/segmented/picker/switch filters, date-grouped rows, loading/error/empty states, detail/split/void/refund sheets with `hasUnsavedChanges`, `320dp` at `2.0x` text scale + `1024dp` wide layout, `>=48dp` targets, `tabularFigures()`, and non-Finance `DaywellTheme` isolation.
- **Pending Flutter CI Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, and Flutter widget test runs (`stage43_finance_transactions_and_detail_test.dart` and existing Finance/shell suites) require CI because Flutter/Dart SDK is absent in this container.

---

## 3O. Stage 4.4 Transaction Composer and Account Setup Wizard Record

On **2026-12-18**, Stage `4.4` migrated `FinanceComposerSheet` (`flutter_app/lib/ui/screens/finance/finance_composer_sheet.dart`) and `FinanceSetupWizard` (`flutter_app/lib/ui/screens/finance/finance_setup_wizard.dart`) onto the Finance design system and Stage 3 shared components without starting Stage `4.5+` or altering accounting invariants, ETB currency isolation, fee responsibility rules, SMS parsing/workflows, People & Balances logic, SQLite `v18`, or non-Finance screens:

### 3O.1 Transaction Composer (`FinanceComposerSheet`)

- **`showDaywellSheet` & Unsaved-Edit Guard:** `FinanceComposerSheet.show` delegates to `showDaywellSheet<bool>(useFinanceTheme: true, detent: DaywellSheetDetent.large, initialChildSize: 0.92, handleKeyboardInsets: true, hasUnsavedChanges: ..., onSaveUnsavedChanges: ..., discardResult: false)`, while standalone `FinanceComposerSheet(...)` embeds cleanly with `FinanceThemeScope`, `PopScope`, `SafeArea`, keyboard inset padding, and bounded/unbounded `LayoutBuilder` fallback.
- **Mode Controls & Focused Amount Hero:** Replaces `ChoiceChip` with two grouped `DaywellSegmentedControl<FinanceComposerMode>.finance` bars (`Everyday`: `Expense` / `Income` / `Transfer`; `Shared & Loans`: `Split Expense` / `Lend` / `Borrow`), and makes the `Amount` `DaywellGroupedSection` with right-aligned tabular `FinanceAmountText` preview (`_amountToneForMode`) and `DaywellTextField.finance(style: borderless)` the top form hero (preserving split-expense `Total Paid` summary and existing `.first` text-field assumptions).
- **Grouped Sections & Preserved Workflows:** Uses `DaywellGroupedSection`, `DaywellDropdownField.finance`, `DaywellTextField.finance`, `DaywellDatePickerField.finance`, `DaywellButton.finance`, `DaywellStatusBanner.finance`, `DaywellStatusBadge.finance`, and `DaywellIcons` across Account & Category, Bank/Service Fee (preserving user-expense fee handling and `Total deduction`), Split/Lend/Borrow Counterparty & Repayment Due Date, Details & Dates (Occurrence + synced/separate Cash Movement Date, plus Correction Reason in edit mode), and a sticky hairline bottom CTA footer.

### 3O.2 Account Setup Wizard (`FinanceSetupWizard`)

- **Finance-Scoped Guided 4-Step Flow:** Wraps automatically inside `FinanceThemeScope` when needed and presents explicit `DaywellStatusBadge.finance` + `DaywellProgressBar.finance` progression across `Step 1 of 4` (Add an Account + Quick Start Account presets + Skip Setup), `Step 2 of 4` (Account Details with `DaywellTextField.finance`, `DaywellDropdownField.finance`, and `DaywellDatePickerField.finance`), `Step 3 of 4` (Staged Accounts `DaywellListRow` list with tap-to-edit & delete + `Add Another Account` + `Continue`), and `Step 4 of 4` (Starting Balance Summary + Accounts to Confirm with `'Zero balance'` badge + `Confirm Setup`).
- **Safeguards & Retry Idempotency Preserved:** Keeps draft accounts strictly in widget state until `Confirm Setup` invokes `controller.completeSetup(models)`, uses `allocator`-assigned stable account IDs so post-failure retries recover without duplicates, surfaces `controller.state.errorMessage` via `DaywellStatusBanner.finance`, lets users edit any earlier draft without losing others, skips opening-balance entries on zero-balance accounts, and preserves `FinanceSetupWizardState.canStepBack` / `handleBackStep()` for Android Back navigation.

### 3O.3 Governance, Tests & Limitations

- **Allowlist (`scripts/ui_consistency_allowlist.json` & `scripts/tests/ui_consistency_governance.test.mjs`):** Added `flutter_app/lib/ui/screens/finance/finance_composer_sheet.dart` and `flutter_app/lib/ui/screens/finance/finance_setup_wizard.dart` to `flutter.iosMigrated` (zero exemptions; `iosMigratedCount == 11`).
- **Tests:** Updated `ChoiceChip` / `Step 1 of 3` test selectors in `finance_stage_f3_composer_test.dart`, `finance_stage1_transfer_and_expense_fees_test.dart`, `finance_stage2_remove_transaction_note_test.dart`, and `app_back_navigation_test.dart`, and added `flutter_app/test/stage44_finance_composer_and_setup_wizard_test.dart` covering all 6 modes, conditional sections, tabular figures, fee handling, Split totals, `showDaywellSheet` dirty/clean Close/Back guards, decimal validation, edit correction, keyboard `viewInsets`, Dark mode, `320dp` at `2.0x` scale, `>=48dp` Close target, non-Finance `DaywellTheme` isolation, guided 4-step wizard flow, zero-balance vs positive opening entries, edit-without-loss, non-premature confirmation, fail-once idempotent retry, and Skip Setup.
- **Pending Flutter CI Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, and Flutter widget test runs (`stage44_finance_composer_and_setup_wizard_test.dart` and existing Finance/shell suites) require CI because Flutter/Dart SDK is absent in this container.

---

## 3P. Stage 4.5a Finance Account Carousel and Account Cards Record

On **2026-12-18**, Stage `4.5a` introduced `FinanceAccountCarousel` and `FinanceAccountCard` (`flutter_app/lib/ui/widgets/finance/finance_account_carousel.dart`) and restyled the Accounts tab card/carousel surfaces in `FinanceAccountsTab` (`flutter_app/lib/ui/screens/finance/finance_accounts_tab.dart`) without starting Stage `4.5b+` or altering accounting invariants, `Available to Spend` calculations, Vault exclusion, credit-card liability/prepaid rules, ETB currency isolation, SMS reconciliation logic, SQLite `v18`, or non-Finance screens:

### 3P.1 Account Carousel & Card Presentation (`FinanceAccountCarousel`, `FinanceAccountCard`)

- **Built-in `PageView` Carousel (Zero Packages):** Renders each eligible active ETB account from `state.activeEtbUserAccounts` cleanly on Flutter's `PageView.builder` + `PageController` (`viewportFraction: 1.0` for 1 account, `0.90` on `<680dp`, `(340 / width).clamp(0.46, 0.56)` on `>=680dp` wide layouts), retiring replaced controllers post-frame once unattached (`!hasClients`, `keepPage: false`) instead of disposing synchronously during `build()`, and visually highlighting the active card with a `1.5dp` `semantic.tint` border vs. hairline `semantic.separator`.
- **Non-Swipe Controls & Selection Sync:** Pairs horizontal swiping with `>=48dp` `Previous` / `Next` `DaywellIconButton`s, restrained page-position indicator dots (`N of M` tabular counter), and a `Switch` `DaywellButton.finance` launching `showDaywellOptionPicker(useFinanceTheme: true)` with `FinanceView` + `FinanceWorkspaceContentHost` + `PageStorage` selection persistence across tab navigation and automatic fallback to an eligible account on archive/delete.
- **Tabulated Card Content & Status Badges:** Displays account subtype icon, name, subtype label, `Current Balance` / `Amount Owed` / `Prepaid Card Credit` / `Protected Vault Balance` caption, prominent `FinanceAmountText` (`tabularFigures()`), `DaywellStatusBadge.finance` indicators (`Prepaid Credit`, `Liability · Deducted`, `Vault · Protected`, `SMS differs`, `SMS matched`, `N SMS pending`), footer reconciliation/opening note, `DaywellContextMenuButton<FinanceAccountCardAction>.finance`, and `DaywellGroupedSection` `'Selected Account · ...'` quick-action rows (`View Details & Balance Check`, `Edit / Starting Balance`, `Adjust Starting Balance`, `Open Balance Check Workspace`).

### 3P.2 Governance, Tests & Limitations

- **Allowlist (`scripts/ui_consistency_allowlist.json` & `scripts/tests/ui_consistency_governance.test.mjs`):** Added `flutter_app/lib/ui/widgets/finance/finance_account_carousel.dart` to `flutter.iosMigrated` (zero exemptions; `iosMigratedCount == 12`). `flutter_app/lib/ui/screens/finance/finance_accounts_tab.dart` stays outside `iosMigrated` until Stage `4.5b`/`4.5c` migrates the untouched legacy `ListTile` inside `_openAccountDetailSheet`.
- **Tests:** `flutter_app/test/stage45a_finance_account_carousel_test.dart` (Tests `1`–`9`) covers multi-account carousel rendering, `Available to Spend` / `Shortfall` / Vault / credit-card liability & prepaid rules, SMS discrepancy & `SMS matched` badges, swipe + Previous/Next + `Switch` option picker selection sync, compact & wide `FinanceView` selection persistence across tabs, standalone `PageStorage` fallback, dynamic account count transitions (`1->2`, `3->2`, `2->1`) & archive/delete selection fallback, `680dp` responsive resize `PageController` replacement, active-card detail opening vs. unselected-card selection, Selected Account action rows (`View Details & Balance Check`, `Edit / Starting Balance`, `Adjust Starting Balance`, `Open Balance Check Workspace`), card `Archive`/`Restore`/Delete confirmation flows, archived & legacy non-ETB sections, empty state, `320dp` at `2.0x` text scale, Light & Dark modes, `>=48dp` interactive targets, TalkBack semantics, and non-Finance `DaywellTheme` isolation.
- **Pending Flutter CI Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, and Flutter widget test runs (`stage45a_finance_account_carousel_test.dart` and existing Finance/shell suites) require CI because Flutter/Dart SDK is absent in this container.

---

## 3Q. Stage 4.5b Swipeable Account Workspace and Account-Specific Transaction History Record

On **2026-12-18**, Stage `4.5b` unified `FinanceAccountsTab` (`flutter_app/lib/ui/screens/finance/finance_accounts_tab.dart`), `FinanceAccountCarousel` (`flutter_app/lib/ui/widgets/finance/finance_account_carousel.dart`), and new `FinanceAccountTransactionHistory` (`flutter_app/lib/ui/widgets/finance/finance_account_transaction_history.dart`) into a single swipeable, scroll-collapsing Accounts workspace without starting Stage `4.5c+` (including preserving `_openAccountDetailSheet`'s legacy `ListTile` untouched until `4.5c`) or altering `ADR-003` accounting invariants, ETB currency isolation, SQLite `v18`, or non-Finance screens:

### 3Q.1 Collapsible Account Header & Prominent Daywell Cards

- **Single `CustomScrollView` + Pinned `SliverPersistentHeader`:** `FinanceAccountsTab` replaces its outer `ListView` with `CustomScrollView(key: FinanceAccountsTab.scrollViewKey)` hosting a pinned `FinanceAccountHeaderSliverDelegate` bounded safely via `computeFinanceAccountHeaderExtents(...)`, transitioning smoothly from the expanded `DAYWELL`-branded `FinanceAccountCard` carousel + `_CarouselNavigationStrip` (`t < 0.72`) into `FinanceAccountStickySummaryBar` (`t >= 0.72`) and restoring cleanly on scroll back to top.
- **Interactive Sticky Summary Bar:** Displays the active account icon, name, subtype, position indicator (`N of M`), `Protected`/`SMS differs` cue, tabular balance/owed amount, tap-to-open account details, horizontal swipe switching across accounts while collapsed, `>=48dp` `Switch` button (`showFinanceAccountSwitchPicker`), and `>=48dp` `DaywellContextMenuButton<FinanceAccountCardAction>.finance` (`Selected account actions`).
- **Workspace Continuity:** Preserves `Available to Spend`, `Shortfall`, `Everyday Cash`, `Vaults`, `Credit Cards Owed`/`Prepaid Card Credit`, conditional SMS discrepancy banner, `FinanceSelectedAccountActionsSection`, `Show Archived`, and `Legacy Non-ETB Archive` in the same scroll surface while keeping scroll position intact across account switches (resetting only `_txDisplayLimit = 30`).

### 3Q.2 Account-Specific Transaction History (`FinanceAccountTransactionHistory` & `FinanceAccountHistoryBuilder`)

- **Ledger-Accurate Account Attribution:** `FinanceAccountHistoryBuilder.buildForAccount(...)` delegates formatting/classification to `UnifiedTransactionPresenter.presentAll(...)` and `buildManualSplitPortionFeedItems(...)` (omitting parent manual-split rows to avoid double-counting) and computes exact per-account net posting impact (`sum(debit) - sum(credit)` over `PostingModel`) across income, expenses, refunds, outgoing/incoming transfers (`To <Destination>` / `From <Source>` + source fee hints), SMS splits, borrow/lend/settlements, credit-card charges & payments, opening balances, voided & superseded audit entries (`Show Voided & Superseded` toggle with strikethrough + status badges), and read-only legacy non-ETB entries touching the selected account.
- **Stage 3/4.1 Primitives & Direct Detail Sheet:** Renders `FinanceSectionBar`, `DaywellSwitchTile.finance`, date-grouped `DaywellGroupedSection` + `DaywellListRow` rows with `FinanceAmountText` (`tabularFigures()`), `DaywellStatusBadge.financeStatus`, `FinanceCollapsibleCard`, `DaywellButton.finance` (`Load More` pagination + empty-state `Record Transaction` / `Show Voided`), and taps directly into `FinanceTransactionDetailSheet.show(...)` (passing `initialInspectManualPortionIndex` on manual split portion rows).

### 3Q.3 Governance, Tests & Limitations

- **Allowlist (`scripts/ui_consistency_allowlist.json` & `scripts/tests/ui_consistency_governance.test.mjs`):** Added `flutter_app/lib/ui/widgets/finance/finance_account_transaction_history.dart` to `flutter.iosMigrated` (zero exemptions; `iosMigratedCount == 13`). `flutter_app/lib/ui/screens/finance/finance_accounts_tab.dart` remains outside `iosMigrated` until Stage `4.5c` migrates `_openAccountDetailSheet`.
- **Tests:** `flutter_app/test/stage45b_finance_account_workspace_test.dart` (Tests `1`–`5`) verifies live transaction history synchronization across horizontal swipe / `Next` / `Switch` picker (income, manual splits, directional transfers with fees, refunds, lend/borrow/settlements, SMS splits, credit card spend & repayment, voided/superseded toggle, read-only legacy collapsible, empty-state `+ Record`, and detail sheet opening), scroll collapse to sticky bar + collapsed swipe/`Switch`/menu + scroll-back restoration, compact/wide `FinanceView` + `PageStorage` selection retention, `320dp` at `2.0x` text scale across Light/Dark modes, `>=48dp` sticky bar targets, TalkBack semantics, `Load More` pagination, non-Finance `DaywellTheme` isolation, and `FinanceAccountHistoryBuilder` unit invariants.
- **Pending Flutter CI Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, and Flutter widget/unit test runs (`stage45b_finance_account_workspace_test.dart`, `stage45a_finance_account_carousel_test.dart`, and existing Finance/shell suites) require CI because Flutter/Dart SDK is absent in this container.

---

## 3R. Stage 4.5c Accounts Workspace Assembly and Polish Record

On **2026-12-18**, Stage `4.5c` completed the Finance Accounts workspace assembly and polish across `FinanceAccountsTab` (`flutter_app/lib/ui/screens/finance/finance_accounts_tab.dart`), `FinanceAccountCarousel` / `FinanceAccountHeaderSliverDelegate` (`flutter_app/lib/ui/widgets/finance/finance_account_carousel.dart`), and `FinanceAccountTransactionHistory` (`flutter_app/lib/ui/widgets/finance/finance_account_transaction_history.dart`) without starting Stage `4.6+`, the separately approved Finance header cleanup, or global navigation auto-hide, and without altering `ADR-003` accounting invariants, ETB currency isolation, SQLite `v18`, or non-Finance screens:

### 3R.1 Header, History & Workspace Assembly Refinements

- **Tighter Collapsed Sticky Header & Picker Guard (`finance_account_carousel.dart`):** Reduced `computeFinanceAccountHeaderExtents(...)` `minExtent` from `76.0 -> 66.0` (standard) and `116.0 -> 112.0` (compact stacked) to leave more viewport space for transaction history while preserving `>=48dp` interactive targets and zero clipping across `320dp` and `2.0x` text scale; skipped redundant `onSelectedAccountChanged` calls when picking the already-selected account in the sticky `Switch` picker.
- **Account-History State Hygiene & TalkBack Parity (`finance_account_transaction_history.dart`):** Added `didUpdateWidget` resetting `_showLegacyEntries = false` when `widget.account.id` changes so legacy disclosure expansion does not carry unexpectedly across accounts; enriched `semanticLabel` on both standard ledger rows and manual split portion rows with subtitle/category/account context, SMS/split origin tags, and active/inactive/refund/legacy status labels while keeping all posting attribution math untouched.
- **Cohesive Workspace Spacing (`finance_accounts_tab.dart`):** Tightened vertical gap between the pinned collapsing header and `Account Balances` (`spacingCompact -> spacingSm`), preserving the tested hierarchy (`header` → `Account Balances` / `Available to Spend` → `SMS discrepancy` banner → `Selected Account · <name>` actions → `Account Transactions` → `Show Archived` & `Legacy Non-ETB Archive`).

### 3R.2 Migrated Accounts Secondary Sheets (Zero Legacy Primitives)

- **Account Detail Sheet (`_openAccountDetailSheet`):** Migrated onto `showDaywellSheet(useFinanceTheme: true, detent: DaywellSheetDetent.large, initialChildSize: 0.78, minChildSize: 0.5, maxChildSize: 0.94, scrollableBuilder: ...)`, `DaywellTypography`, `FinanceAmountText`, `DaywellStatusBadge.finance`, `DaywellButton.finance`, `DaywellIcons.close`, and `DaywellGroupedSection` + `DaywellListRow` (replacing the last raw `ListTile` while preserving `'Recent Transactions'`, `'Close'` tooltip, `dismissAccountSheet`, and `FinanceTransactionDetailSheet.show`).
- **Starting Balance Revision Sheet (`_openOpeningBalanceRevisionSheet`):** Migrated onto `showDaywellSheet(useFinanceTheme: true, detent: DaywellSheetDetent.fit, handleKeyboardInsets: true, hasUnsavedChanges: ...)` wrapped in `SingleChildScrollView` with Close tooltip button, `DaywellGroupedSection` + `FinanceMetricRow` adjustment preview (`showDivider: true` replacing raw `Divider`), `DaywellStatusBanner.finance`, `DaywellTextField.finance`, `DaywellDatePickerField.finance`, `DaywellButton.finance`, `DaywellIcons.balanceScale`, Discard/Cancel unsaved-edit guard (without bypassing confirmation), and `DaywellGroupedSection` + `DaywellListRow` adjustment history; deleted unused `_previewAmountRow`.
- **Account Editor Sheet (`_openAccountEditorSheet`):** Migrated onto `showDaywellSheet(useFinanceTheme: true, detent: DaywellSheetDetent.fit, handleKeyboardInsets: true, hasUnsavedChanges: ..., onSaveUnsavedChanges: ...)` wrapped in `SingleChildScrollView` (removing inner duplicate `PopScope` and double `viewInsets`), with Close tooltip button, `DaywellStatusBanner.finance`, `DaywellGroupedSection`, `DaywellTextField.finance` (keeping Account Name as the first `TextFormField`), `DaywellDropdownField.finance<AccountSubType>`, `DaywellDatePickerField.finance`, `DaywellButton.finance`, and `DaywellIcons.balanceScale`, preserving legacy locked-currency guards and starting-balance confirmation dialog.

### 3R.3 Governance, Tests & Limitations

- **Allowlist (`scripts/ui_consistency_allowlist.json` & `scripts/tests/ui_consistency_governance.test.mjs`):** Added `flutter_app/lib/ui/screens/finance/finance_accounts_tab.dart` to `flutter.iosMigrated` (zero exemptions; `iosMigratedCount == 14`).
- **Tests:** Added `flutter_app/test/stage45c_finance_accounts_workspace_polish_test.dart` (Tests `1`–`5`) covering tightened collapsed extents, complete section hierarchy ordering, migrated Account Detail (`showDaywellSheet` + `DaywellListRow` + zero `ListTile` + `FinanceTransactionDetailSheet`), Starting Balance Revision & Account Editor (`showDaywellSheet`, Finance inputs, dirty-edit guards, `Close`), legacy disclosure reset on account switch, enriched row TalkBack semantics, `320dp` at `2.0x` text scale + wide `960x800` + Light/Dark themes, and non-Finance `DaywellTheme` isolation.
- **Pending Flutter CI Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, and Flutter widget/unit test runs (`stage45c_finance_accounts_workspace_polish_test.dart`, `stage45b_finance_account_workspace_test.dart`, `stage45a_finance_account_carousel_test.dart`, `stage2d3_dashboard_account_navigation_test.dart`, and existing Finance/shell suites) require CI because Flutter/Dart SDK is absent in this container.

---

## 3S. Finance-Specific Header Cleanup Record (Pre-Stage 4.6)

On **2026-12-18**, the separately approved **Finance-Specific Header Cleanup** was executed before Stage `4.6` without modifying any non-Finance module header, global 5-destination navigation, global More/Settings behavior, Finance composer/transaction workflows, accounting/ETB/SMS logic, SQLite `v18`, or dependencies:

- **App-Shell Rail (`flutter_app/lib/ui/shell/daywell_app_shell.dart`):** `DaywellAdaptiveScaffold._buildNavigationRail` hides its `leading` prominent global `Quick Capture` shortcut strictly when `!hasSecondary && widget.shellController.currentTab == DaywellTabId.finance`, leaving zero empty leading slot while preserving trailing `Projects` and `More` actions. On `Today`, `Tasks`, `Calendar`, `Notes`, and all secondary routes (including `Projects`, `More`, `Backup`, and `Notifications`), the rail stays completely unchanged. *(Daywell has no separate global top `AppBar` / action strip above tabs.)*
- **Finance Header (`flutter_app/lib/ui/screens/finance_view.dart`):** Removes `+ Record` (`FinanceView.recordButtonKey`) and `Quick Capture` (`FinanceView.quickCaptureButtonKey`) from both `_buildTrailingActionBar` (phone `< 840dp` `DaywellNavBar.finance`) and wide (`>= 840dp`) `AppBar.actions`, and removes the unused `FinanceComposerSheet` import while preserving the public static key constants and constructor parameter `onOpenQuickCapture` for backward compatibility (`ADR-007`). Finance `More` (`phoneMoreButtonKey`), global `More & Settings` (`moreSettingsButtonKey`), sidebar toggle (`navToggleButtonKey`), `Transactions` tab's own `+ Record` button (`FinanceTransactionsTab`), and `Overview` Quick Actions remain fully intact.
- **Tests:** Updated `stage41_finance_workspace_and_shared_widgets_test.dart`, `stage_f11c_finance_workspace_shell_test.dart`, and `stage23_finance_phone_navigation_test.dart` to match the approved Finance header cleanup (routing composer-entry assertions through `FinanceTransactionsTab`'s `+ Record` button), and added `flutter_app/test/finance_header_cleanup_test.dart` covering phone (`< 600dp`), medium (`700dp`), and wide (`1024dp`) Finance active states, non-Finance isolation (`Today`, `Tasks`, `Calendar`, `Notes`), switching, and back-navigation unwinding.
- **Pending Flutter CI Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, and Flutter widget test runs (`finance_header_cleanup_test.dart`, `stage41_finance_workspace_and_shared_widgets_test.dart`, `stage_f11c_finance_workspace_shell_test.dart`, `stage23_finance_phone_navigation_test.dart`, `daywell_shell_test.dart`, and `app_back_navigation_test.dart`) require CI because Flutter/Dart SDK is absent in this container.

---

## 3T. Stage 4.6 — Plan Workspace UI Migration Record

On **2026-12-18**, Stage `4.6` migrated `FinancePlanTab` (`flutter_app/lib/ui/screens/finance/finance_plan_tab.dart`) onto Daywell Finance's canonical tokens and `ADR-021` iOS-inspired grouped design language across all four planning areas without changing any Finance domain models, `FinanceController` logic, double-entry accounting, ETB isolation, SQLite `v18`, global navigation, or non-Finance modules:

### 3T.1 Cohesive Plan Workspace Structure

- **Standalone Theme Safety & Grouped Surface:** Wrapped standalone `FinancePlanTab` renders in `FinanceThemeScope` when `!DaywellFinanceTheme.isActive(context)` on a `semantic.groupedBackground` canvas with `screenMarginHorizontal` spacing.
- **Safe Harbor Planning Horizon Card:** Styled onto `DaywellCard` (`groupedSecondaryBackground`, DPR-aware `DaywellHairline`, `groupedSectionRadius`), `DaywellTypography`, `FinanceInfoButton`, and `DaywellButton.finance` (`Set Date`, conditional `Reset`).
- **Section Switcher:** Replaced raw `ChoiceChip`s with `DaywellSegmentedControl<String>.finance` (`All`, `Budgets`, `Bills`, `Recurring`, `Savings`) exposing stable `FinancePlanTab.sectionSegmentKey(id)` keys while preserving `defaultSection`, `supportedSections` (no `'debts'`), `normalizeSection`, and `didUpdateWidget` month/selection preservation.

### 3T.2 Four Planning Areas (Preserved Capabilities & Calm Presentation)

- **Monthly Category Budgets:** Kept `DoubleEntryEngine.calculateCanonicalCategorySpend` and `getCanonicalBudgetSpentCents` intact; styled month navigation (`Previous month` / `Next month` tooltips) inside a grouped hairline bar; grouped budgets in `DaywellGroupedSection` with `DaywellProgressBar.finance`, calm `warning` over-limit tone (`> 1.0`), `Rollover` badge, tabular remaining / over-limit readouts, and `FinanceOverflowMenuButton` (`plan_budget_more_${budget.id}`).
- **Commitments & Upcoming Bills:** Preserved unpaid-first `dueDate.jdn` sorting, `resolveCommitmentCurrency`, dual due dates, `Due` / `Overdue` / `Paid` / `Partial` / `Legacy` / `Account Needed` badges, partial-settlement readout, resolved account/category/debt/recurring metadata, `Mark Paid` / `Record Receipt` / `Link ETB Account` actions, and overflow Edit/Delete menu.
- **Recurring Rules & Schedules:** Preserved ETB/non-ETB eligibility guards, `Process Due Schedules`, `Active` / `Paused` / `Legacy` badges, cadence/interval display (`Every N ...`), `Auto-post` vs `Generates bill`, resolved account/destination/category metadata, `Pause` / `Resume`, and overflow Edit/Delete menu.
- **Savings Goals & Vaults:** Preserved Vault vs Virtual Reserve balance/eligibility rules, `DaywellProgressBar.finance`, tabular remaining amount (`Goal reached` + `Completed` badge when target met), optional dual target date, `Fund / Withdraw`, and overflow Edit/Delete menu.

### 3T.3 All Seven Modals Migrated onto `showDaywellSheet(useFinanceTheme: true)`

- Migrated `_openBudgetEditorSheet`, `_openCommitmentEditorSheet`, `_promptLinkCommitmentAccount` (eliminating raw `AlertDialog`), `_openMarkCommitmentPaidSheet`, `_openRecurringRuleSheet` (adding dirty-edit guard), `_openSavingsGoalEditorSheet` (adding dirty-edit guard), and `_openFundSavingsGoalSheet` (replacing `ChoiceChip` with `DaywellSegmentedControl<bool>.finance` + adding dirty-edit guard) onto `showDaywellSheet(useFinanceTheme: true, detent: DaywellSheetDetent.fit)` with Close tooltip buttons, `DaywellGroupedSection`, borderless `.finance` inputs/dropdowns/pickers/switches, `DaywellStatusBanner.finance`, and `DaywellButton.finance`.

### 3T.4 Governance, Tests & Known Scope Notes

- **Allowlist (`scripts/ui_consistency_allowlist.json` & `scripts/tests/ui_consistency_governance.test.mjs`):** Added `flutter_app/lib/ui/screens/finance/finance_plan_tab.dart` under `flutter.iosMigrated` (zero exemptions; `iosMigratedCount == 15`).
- **Tests:** Updated `flutter_app/test/stage_f6_finance_plan_initial_section_test.dart` (`ChoiceChip` → `DaywellSegmentedControl<String>` without weakening assertions) and added `flutter_app/test/stage46_finance_plan_workspace_test.dart` (Tests `1`–`6`).
- **Observed Domain-Model Gaps (Unchanged; Deferred Outside Stage 4.6 UI Scope):** `CommitmentModel` currently has no standalone note or party link fields (only `linkedDebtId`), `SavingsGoalModel` keeps archived/active status internal without an archive action in UI, and `RecurringRuleModel.endDate` is not exposed in the editor form; left untouched per strict UI-only stage boundary.
- **Pending Flutter CI Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, and Flutter widget/unit tests (`stage46_finance_plan_workspace_test.dart`, `stage_f6_finance_plan_initial_section_test.dart`, `post_f11c_finance_integration_corrections_test.dart`, `stage_f11b_finance_workspace_content_host_test.dart`, `finance_stage2_remove_transaction_note_test.dart`, `finance_stage3_etb_only_cleanup_test.dart`) require CI because Flutter/Dart SDK is absent in this container.

---

## 3U. Stage 4.7 — Reports Workspace UI Migration Record

On **2026-12-19**, Stage `4.7` migrated `FinanceReportsTab` (`flutter_app/lib/ui/screens/finance/finance_reports_tab.dart`) onto Daywell Finance's canonical tokens and `ADR-021` iOS-inspired grouped design language across all `FinanceReportsViewMode` modes (`all`, `reportsOnly`, `auditOnly`) without changing any Finance domain models, `FinanceController`, `FinanceRepository`, `DoubleEntryEngine`, `FinanceExportService`, SMS workflows, SQLite `schemaVersion => 18`, global navigation/shell, or non-Finance modules:

### 3U.1 Cohesive Reports & Statements Workspace

- **Standalone Theme Safety & Grouped Canvas:** Wrapped standalone `FinanceReportsTab` renders in `FinanceThemeScope` when `!DaywellFinanceTheme.isActive(context)` over `semantic.groupedBackground`, keeping `ListView(key: ValueKey<FinanceReportsViewMode>(widget.viewMode))` scroll-reset behavior intact across scoped modes.
- **Period Controls:** Replaced raw `ChoiceChip` selectors with two calm `DaywellSegmentedControl<ReportPeriodMode>.finance` rows (`[This Month | Last 30 Days | This Year]` and `[Ethiopian Month | Custom]`) inside a hairline-bordered `DaywellCard` (`groupedSecondaryBackground`), plus a Finance-styled Ethiopian month stepper (`DaywellIconButton` with `DaywellIcons.chevronLeft`/`chevronRight`, `Previous Ethiopian month` / `Next Ethiopian month` tooltips) that keeps all 5 period modes directly tappable without cramped 5-column layouts.
- **Grouped Report Sections & Empty States:** Migrated `Income vs. Expenses`, `Cash Flow (Liquid ETB Movement)`, `Occurrence P&L (Economic Date)`, `Balance Sheet Snapshot (ETB)`, `Account Balances (ETB)`, `Savings Vaults & Goals`, `Monthly Budget Progress`, `Category Expense Breakdown`, `Ledger Integrity & v7 Audit`, and `Reports Export & Finance-Only Portability Hub` onto `FinanceSectionBar`, `DaywellGroupedSection`, `FinanceAmountText`, `FinanceMetricRow`, `DaywellProgressBar.finance`, `DaywellStatusBadge.finance`, `DaywellStatusBanner.finance`, `DaywellButton.finance`, `DaywellEmptyState.finance(compact: true, grouped: true)`, and `FinanceCollapsibleCard` (for the 13 UTF-8 BOM CSV tables).
- **Preserved Collapsible Headers & Compatibility:** Kept `DaywellSectionHeader` with `trailing: DaywellButton.finance(label: isExpanded ? 'Hide' : 'Show', variant: DaywellFinanceButtonVariant.plain, size: DaywellFinanceButtonSize.small, ...)` on `Detailed Financial Statements` and `Diagnostics & Data Exports` so existing tests (`finance_stage_f4_test.dart`, `stage_f8b_finance_reports_view_mode_test.dart`) continue matching unchanged.
- **Responsive Stacking & Tabular Figures:** Preserved wide-layout two-column `Row` pairing for `Monthly Budget Progress` / `Savings Vaults & Goals` (`>=680dp`) and `Cash Flow` / `Occurrence P&L` (`>=640dp`), and stacked delta metric rows vertically at narrow widths (`<280dp`) or large text scales (`>=1.5x`). All ETB amounts and deltas use tabular figures (`DaywellTypography.withTabularFigures`).

### 3U.2 Export Preview & Finance-Only Restore Sheets

- **Export Preview Sheet (`_showExportPreviewSheet`):** Replaced raw `AlertDialog` with `showDaywellSheet<void>(useFinanceTheme: true, detent: DaywellSheetDetent.large, initialChildSize: 0.78, minChildSize: 0.45, maxChildSize: 0.94, scrollableBuilder: ...)`, featuring a sticky filename header with `Semantics(header: true)` and `Close` tooltip button, tabular monospace `SelectableText` inside `DaywellGroupedSection`, and a sticky `Wrap` footer (`Copy` / `Share` / `Close`).
- **Finance-Only JSON Restore Sheet (`_openFinanceOnlyImportSheet`):** Replaced raw `AlertDialog` with `showDaywellSheet<String>(useFinanceTheme: true, detent: DaywellSheetDetent.fit, handleKeyboardInsets: true)` wrapped in `FinanceModalDisposeScope`, featuring `Close` tooltip button, `DaywellTextField.finance` (`filled`), `Paste from Clipboard`, `Cancel` / `Restore Finance` buttons, and inline `DaywellStatusBanner.finance` success/error feedback with dismissal.

### 3U.3 Governance, Tests, Limitations & Pending Verification

- **Allowlist (`scripts/ui_consistency_allowlist.json` & `scripts/tests/ui_consistency_governance.test.mjs`):** Added `flutter_app/lib/ui/screens/finance/finance_reports_tab.dart` under `flutter.iosMigrated` (zero exemptions; `iosMigratedCount == 16`).
- **Tests:** Updated `flutter_app/test/stage_f8b_finance_reports_view_mode_test.dart` (`ChoiceChip` → `DaywellSegmentedControl<ReportPeriodMode>` without weakening assertions) and added `flutter_app/test/stage47_finance_reports_workspace_test.dart` (Tests `1`–`5`: Finance theme scope & zero legacy widgets, empty/unavailable states, period selectors & transfer exclusion & Ethiopian month stepping, export preview & JSON restore sheets + error banner, wide `1024dp` / narrow `320dp` + `2.0x` Light & Dark / `>=48dp` target / non-Finance isolation).
- **Pre-Existing Limitations Observed (Intentionally Left Unchanged Outside Stage 4.7 UI Scope):**
  - `FinanceReportsTab` has no standalone category or account filter controls (period-only; category/account filtering lives in `FinanceTransactionsTab`).
  - `Share.share` silently falls back to clipboard copy on error without surfacing a snackbar or banner.
  - `FinanceReportsTab` has no internal loading state (`FinanceView` gates initial hydration; `controller.state` updates synchronously).
  - Finance-only JSON restore uses text-paste input rather than an Android SAF document picker.
  - `FinanceSectionBar` truncates single-line titles (`maxLines: 1`) when `trailing == null` (no overflow, though long titles such as `'Reports Export & Finance-Only Portability Hub'` may ellipsize at `320dp` / `2.0x` text scale).
- **SQLite Schema:** `schemaVersion` remains `18` (zero migrations or schema changes).
- **Pending Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, Flutter widget/unit tests (`stage47_finance_reports_workspace_test.dart`, `stage_f8b_finance_reports_view_mode_test.dart`, `finance_stage_f4_test.dart`, `finance_v7_stage416_test.dart`), and physical Android phone review require CI / device execution because Flutter/Dart SDK is absent in this container.

---

## 3V. Stage 4.8 — Finance More Workspace UI Migration Record

On **2026-12-19**, Stage `4.8` migrated `FinanceMoreTab` (`flutter_app/lib/ui/screens/finance/finance_more_tab.dart`) onto Daywell Finance's canonical tokens and `ADR-021` iOS-inspired grouped design language across all `FinanceMoreViewMode` modes (`all`, `balanceCheckOnly`, `categoriesOnly`), while preserving Stage `4.1`'s already-migrated `FinancePhoneMoreScreen` (`flutter_app/lib/ui/widgets/finance/finance_phone_navigation.dart`) and wide `FinanceWorkspaceNavPanel` unchanged:

### 3V.1 Preserved Destinations & Workflows

- **`FinancePhoneMoreScreen` (`<840dp`, already migrated in Stage 4.1, unchanged):** `People & Balances`, `SMS Drafts` (live pending badge), `Reports & Statements`, `Categories`, `Balance Check`, `Voided Entries`, conditional `Legacy Archive` (with non-ETB count badge), `Audit & Exports` (Finance-only JSON backup & restore, SQLite & CSV exports), and `Re-open Account Setup` confirmation (`controller.resetSetup()`).
- **`FinanceMoreTab(viewMode: all)` (`legacyMore`, global `More & Settings` → `Finance & SMS settings`, `tabIndex: 4`):** `SMS Drafts` card (`onOpenSmsDrafts` / `FinanceSmsDraftsSheet`), `Planning: Budgets, Bills & Goals` card (`onOpenPlan` / pushed `FinancePlanTab`), collapsible `Balance Check & Reconciliation` (auto-expanded on discrepancy), collapsible `Categories (N)`, and grouped `Advanced Tools & Setup` rows (`Reports, Audit & Exports`, `SMS Drafts`, `Re-open Account Setup`).
- **Standalone Modes:** `balanceCheckOnly` and `categoriesOnly` render immediately expanded inside hairline-bordered `DaywellCard` containers with `Semantics(header: true)` headings, zero collapse chevrons, zero `InkWell` header wrappers, and preserved `ValueKey<FinanceMoreViewMode>`.

### 3V.2 Migrated Components & Modal Sheet

- **Standalone Theme Scope & Grouped Canvas:** Wrapped standalone `FinanceMoreTab` renders in `FinanceThemeScope` when `!DaywellFinanceTheme.isActive(context)` over `semantic.groupedBackground`.
- **Balance Check & Reconciliation:** Replaced raw subtle `Container` account rows with `DaywellGroupedSection` + `DaywellListRow` featuring tabular ETB recorded/SMS/difference readouts, `DaywellStatusBadge.finance` (`All Matched`, `N Difference(s)`, `Matched`, `Differs`), `DaywellEmptyState.finance(compact: true, grouped: true)` for empty accounts, and `DaywellButton.finance` actions (`SMS Drafts (N)` / `Open SMS Drafts`, `Add Missing Transaction`, conditional `Open Accounts`).
- **Categories Manager:** Replaced `ChoiceChip` filters with `DaywellSegmentedControl<String>.finance` (`Expense Categories`, `Income Categories`) + responsive `+ Add Category` `DaywellButton.finance`, replaced `ListTile` rows with `DaywellListRow` inside `DaywellGroupedSection` (preserving parent/child indentation, color dots, strikethrough archived state, non-color-only `Archived` subtitle, and `Wrap`-safe `>=48dp` `Edit category`, `Archive`/`Restore`, and non-default `Delete category` icon buttons), and added `DaywellEmptyState.finance(compact: true, grouped: true)` for empty categories.
- **Category Editor Sheet (`_openCategoryEditorSheet`):** Replaced `showFinanceModalBottomSheet` + manual `PopScope` / double `viewInsets` with `showDaywellSheet<void>(useFinanceTheme: true, detent: DaywellSheetDetent.fit, handleKeyboardInsets: true, hasUnsavedChanges: ..., onSaveUnsavedChanges: ...)` wrapped in `FinanceModalDisposeScope`, featuring `Close` button, `DaywellStatusBanner.finance`, `DaywellSegmentedControl<String>.finance` (`Expense`, `Income`), `DaywellGroupedSection` with borderless `DaywellTextField.finance` & `DaywellDropdownField<String?>.finance`, accessible token-ring color swatches (`>=48dp`, brightness-adaptive checkmark, semantic labels), and `DaywellButton.finance`.

### 3V.3 Governance, Tests, Pre-Existing Limitations & Pending Verification

- **Allowlist (`scripts/ui_consistency_allowlist.json` & `scripts/tests/ui_consistency_governance.test.mjs`):** Added `flutter_app/lib/ui/screens/finance/finance_more_tab.dart` under `flutter.iosMigrated` (zero exemptions; `iosMigratedCount == 17`).
- **Tests:** Updated `flutter_app/test/stage_f9c_finance_categories_mode_test.dart` (`ChoiceChip` → `DaywellSegmentedControl<String>`, `ListTile` → `DaywellListRow` without weakening assertions) and added `flutter_app/test/stage48_finance_more_workspace_test.dart` (Tests `1`–`5`: Finance theme scope & zero legacy widgets, combined sections & conditional callbacks, category editor sheet validation/swatches/dirty dialog, `FinancePhoneMoreScreen` destinations/back-stack/selected-account preservation/`Audit & Exports`/`Re-open Account Setup`, `320dp` + `2.0x` Light & Dark / `>=48dp` targets / `1024dp` wide layout / non-Finance isolation).
- **Pre-Existing Limitations Observed (Unchanged Outside Stage 4.8 UI Scope):**
  - `FinanceMoreTab(viewMode: all)` still exposes two `SMS Drafts` entry points (the top card and the row in `Advanced Tools & Setup`) pending Stage `4.9`'s SMS workflow consolidation (`§3B`).
  - `FinanceMoreTab` has no standalone loading state (`FinanceView` gates initial hydration; `controller.state` updates synchronously).
  - Finance-only JSON backup & restore remains hosted inside `Audit & Exports` (`FinanceReportsTab(auditOnly)`) rather than a separate route.
  - `FinancePhoneMoreScreen` retains Stage `4.1` copy unchanged (including `'Finance-only JSON backup & restore'` substring asserted by `stage23_finance_phone_navigation_test.dart`).
- **SQLite Schema:** `schemaVersion` remains `18` (zero migrations or schema changes).
- **Pending Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, Flutter widget/unit tests (`stage48_finance_more_workspace_test.dart`, `stage_f9b_finance_balance_check_mode_test.dart`, `stage_f9c_finance_categories_mode_test.dart`, `stage23_finance_phone_navigation_test.dart`, `stage_f11b_finance_workspace_content_host_test.dart`, `stage_f11c_finance_workspace_shell_test.dart`, `stage6a_backup_settings_recovery_test.dart`), and physical Android phone review require CI / device execution because Flutter/Dart SDK is absent in this container.

---

## 3W. Visual Refinement V2 — Shared Visual Foundation & Chrome Refinement Record

On **2026-12-19**, **Visual Refinement V2** implemented the shared visual foundation for **Quiet Ledger — Calm Emerald & Warm Paper** (strictly UI-only, additive, and Finance-scoped, leaving V3 screen-by-screen polish and Stage `4.9` **unstarted**):

### 3W.1 Shared Components Changed & Finance-Specific Variants Introduced

- **`DaywellCard.finance` (`flutter_app/lib/ui/widgets/cards/daywell_card.dart`):** Added explicit Finance-scoped borderless inset surface (`groupedSecondaryBackground`, `0.0` border in light mode, subtle `0.55`-alpha DPR-aware hairline in dark mode, opt-in `bordered: true`). Default `DaywellCard` remains unchanged (`1.0dp` border).
- **`DaywellGroupedSection.finance` (`flutter_app/lib/ui/widgets/cards/daywell_grouped_section.dart`):** Added explicit Finance-scoped borderless light / subtle dark hairline grouped section with quiet `footnote w500` header (`quietHeader: true`) and softer internal separators. Default `DaywellGroupedSection` remains unchanged.
- **`DaywellStatusBadge.finance` / `.financeStatus` (`flutter_app/lib/ui/widgets/feedback/daywell_status_badge.dart`):** Removed outer borders on neutral/draft/routine badges, added `quiet: true` unboxed inline metadata mode, kept soft borders strictly on `warning`/`error` exception badges, and preserved all labels, icons, and accessibility prefixes. Default `DaywellStatusBadge` remains unchanged.
- **`DaywellStatusBanner.finance` / `.financeCompact` (`flutter_app/lib/ui/widgets/feedback/daywell_status_banner.dart`):** Added `compact: true` / `DaywellStatusBanner.financeCompact` slim inline strip with small icon, concise copy, optional trailing inline action (wraps cleanly at `<260dp` or `>=1.6x`), and softer light-mode `info`/`success` surfaces. Preserved full `DaywellStatusBanner.finance` and default non-Finance `DaywellStatusBanner`.
- **`DaywellSegmentedControl.finance` (`flutter_app/lib/ui/widgets/selection/daywell_segmented_control.dart`):** Refined Finance segmented track to borderless `36dp` visual height / `32dp` elevated-shadow thumb inside `>=48dp` interactive hit targets (expanding organically at `>=1.35x` text scale). Plan/Reports horizontal-scroll redesign deferred to V3. Default non-Finance `DaywellSegmentedControl` remains unchanged.
- **`DaywellButton.finance` (`flutter_app/lib/ui/widgets/buttons/daywell_button.dart`):** Refined `small` visual height (`32dp`) and vertical padding while retaining `MaterialTapTargetSize.padded` (`>=48×48dp` hit targets), removed borders on `gray` and light-mode `destructive` buttons, and softened small `plain`/`gray` font weight to `w500`. Default `DaywellButton` remains unchanged.
- **`DaywellSearchField.finance` (`flutter_app/lib/ui/widgets/inputs/daywell_search_field.dart`):** Switched to borderless calm inset fill in light mode (subtle hairline in dark mode), compact `38dp` visual input with `15dp subhead` text inside a `>=48dp` tap wrapper, and clear focus ring. Default `DaywellSearchField` remains unchanged.
- **`FinanceSectionBar`, `FinanceCollapsibleCard`, `FinanceAmountText` (`flutter_app/lib/ui/widgets/finance/finance_shared_widgets.dart`):** Quieted `FinanceSectionBar` (`13dp w500 labelSecondary`, unboxed tabular `· N` count, opt-in `prominent: true`); migrated `FinanceCollapsibleCard` to borderless `DaywellCard.finance` with calmer collapsed icon/title weight; added `isSectionTotal` and calmer weights on `FinanceAmountText` (`hero w700`, `sectionTotal`/`prominent w600`, list `w500`, all `tabularFigures()`).
- **`DailyFinanceCloseCard.finance` (`flutter_app/lib/ui/widgets/daily_rhythm_workflow_widgets.dart`):** Added explicit compact Finance-scoped strip (`52–60dp` target when content permits) with inline `Today` / `Confirm` / `Reconfirm` actions, single-surface `needsReconfirmation` state, and compact error strip. Default `DailyFinanceCloseCard` outside Finance remains unchanged.
- **`DaywellNavBar.finance` & `FinancePhoneSectionControl` (`daywell_nav_bar.dart`, `finance_phone_navigation.dart`):** Lowered Finance expanded header scale from `largeTitle (34dp)` to `title1 (28dp)` with tighter bottom chrome and softer divider; matched `_FinanceSectionPickerFallback` to borderless light-mode inset styling. Non-Finance `DaywellNavBar` and wide `NavigationRail` / `FinanceWorkspaceNavPanel` remain unchanged.

### 3W.2 Non-Finance Isolation, Boundaries, Tests & Pending Verification

- **Strict Isolation:** Every change is gated behind explicit `.finance` constructors or `DaywellFinanceTheme` scoping; Today, Tasks, Calendar, Notes, Projects, Daily Rhythm, and global More/Settings remain visually untouched.
- **Unchanged Domain & Schema:** Zero changes to Finance domain models, controllers, repositories, `DoubleEntryEngine`, SMS logic, Daily Rhythm persistence, routes, dependencies, or Drift SQLite `schemaVersion => 18`. No V3 screen-level redesign or Stage `4.9` work started.
- **Tests Added:** `flutter_app/test/finance_visual_refinement_v2_test.dart` covering borderless/bordered cards and grouped sections, neutral/quiet/exception badges, compact banners (`320dp` + `2.0x`), segmented controls, small buttons, search field, section/collapsible/amount hierarchy, compact `DailyFinanceCloseCard.finance`, Finance nav chrome, and non-Finance isolation.
- **Unresolved Issues / Deferred to V3:** Screen-level adoption of `DaywellCard.finance`, `DaywellGroupedSection.finance`, `DaywellStatusBanner.financeCompact`, `DailyFinanceCloseCard.finance`, Overview/Transactions/Accounts visual simplification, Plan/Reports horizontal filter strips, and More alignment remain intentionally deferred to **V3** (pending review/authorization).
- **Pending Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, Flutter widget tests (`finance_visual_refinement_v2_test.dart` and affected Stage 3/4/Daily Rhythm suites), and physical Android phone APK review require CI / device execution because Flutter/Dart SDK is absent in this container.

---

## 3X. Visual Refinement V3.1 — Finance Overview Screen Record

On **2026-12-19**, **Visual Refinement V3.1** refined **`FinanceOverviewTab`** (`flutter_app/lib/ui/screens/finance/finance_overview_tab.dart`) onto the V2 **Quiet Ledger — Calm Emerald & Warm Paper** foundation while leaving V3.2+, Stage `4.9`, all other Finance tabs, shared widgets, design tokens, domain models, controllers, repositories, routes, and SQLite `schemaVersion => 18` untouched:

### 3X.1 Overview Refinements

- **Hero Summary & Meta Row:** Replaced the bordered `DaywellCard` with borderless `DaywellCard.finance` (retaining subtle error border only on `state.isShortfall`), softened `'Available to Spend'` label (`footnote w500`) and tabular hero ink (`semantic.labelPrimary` when non-negative, `semantic.error` when negative), and replaced 3 heavy pill buttons with a calm inline `'Through <date>'` horizon link (`horizonButtonKey`, `>=48dp`), plain `'Breakdown ›'` link, and conditional `'Reset Month'` link.
- **Balanced Summary Statistics:** Removed the filled `fillTertiary` box around `'Owed to You'`; laid out `Net Worth`, `Vault Savings`, and `Owed to You` evenly with tabular `footnote w600` figures (`Row` on `>=312dp` inner width, calm `Wrap` on `320–360dp` or `textScale >= 1.35`). Preserved `ValueKey('finance_overview_owed_to_you_btn')`, `>=48dp` target, and `People & Balances` navigation.
- **Consolidated Alert Strip & Disclosure Sheet:** Replaced up to 6 stacked `DaywellStatusBanner` blocks with **1** urgency-ordered `DaywellStatusBanner.financeCompact` strip (errors → discrepancies → legacy verification → migration warnings → actionable SMS drafts → dismissible legacy non-ETB notice) plus a quiet `>=48dp` `'N more notice(s)'` / `'· M need attention'` link (`moreAlertsButtonKey`) opening a live `ListenableBuilder`-backed `'Attention & Notices'` `showDaywellSheet(useFinanceTheme: true)` listing every active alert with full actions and dismiss controls.
- **Restrained Tonal Quick Actions:** Replaced competing filled/tinted/gray pill buttons with 4 balanced circular tonal icon tiles (`quickActionKey(id)`, `>=48×48dp` targets, `Wrap` at `<280dp` or `>=1.5x`). Only **Expense** uses filled emerald; **Income** is soft tinted; **Transfer**, **More/Less**, **Split Expense**, **Lend**, **Borrow**, and **SMS Drafts** stay calm and neutral/tonal.
- **This Month, Accounts & Breakdown Sheet:** Switched `'This Month'`, `'Accounts'`, and the `'Available to Spend Breakdown'` sheet to borderless `DaywellCard.finance` / `DaywellGroupedSection.finance` with `0.65`-alpha internal dividers, `32dp` soft tinted account icon circles, `w500` account titles, and replaced the repeated `'SMS differs'` warning pill with a `6dp` `semantic.warning` dot + high-contrast `semantic.onWarningContainer` inline `'SMS differs'` caption (non-color-only, WCAG AA compliant). Preserved header cleanup (`§3S`), `FinanceCollapsibleCard` Legacy Archive, empty states, and `>6` `'View All'` row.

### 3X.2 Tests, Governance & Pending Verification

- **Tests Updated:** `flutter_app/test/stage42_finance_overview_tab_test.dart` updated for consolidated alert disclosure sheet and tonal Quick Action keys, plus `360dp` phone-width, exception-count disclosure, and `>=48dp` hit-target assertions.
- **Pending Verification (Blocked by Container Tooling):** `dart format`, `flutter analyze`, Flutter widget tests (`stage42_finance_overview_tab_test.dart`, `finance_v7_stage416_test.dart`, `finance_stage3_etb_only_cleanup_test.dart`, `finance_stage3_legacy_backup_restore_test.dart`, `post_f11c_finance_integration_corrections_test.dart`, `stage23_finance_phone_navigation_test.dart`), APK build, and physical Android phone review await CI / device execution.
- **Next Stage Boundary:** **V3.2+ and Stage `4.9` remain unstarted.**

---

## 3Y. Stage 4.9 — SMS Drafts Consolidation (Unified SMS Review Experience)

- **Transactions Workspace (`finance_transactions_tab.dart`):** Renamed the review queue to **`Needs Review (N)`** (`ValueKey('tx_needs_review_section')`, rows `ValueKey('tx_needs_review_<draftId>')`), expanded by default when drafts exist and hidden completely when zero drafts exist, with a clear **`History`** section bar separating unapproved SMS suggestions (`'Suggested from SMS · Not in balances yet'`) from chronological posted entries. Empty-list fallback uses `DaywellCard.finance`, header SMS icon tooltip reports `'Needs Review (N)'` or `'Import & Manage SMS'`, and the compact banner (`DaywellStatusBanner.financeCompact`) opens full-screen SMS import/management.
- **Full-Screen Review Experience (`finance_sms_drafts_sheet.dart`):** Added `FinanceSmsDraftsPresentationMode.fullScreen`, `startInSingleDraftReview`, and `FinanceSmsDraftsSheet.openReviewScreen(...)` using `pushFinanceRoute<void>`, `FinanceThemeScope`, `PopScope`, `SafeArea`, and `DaywellNavBar.finance(includeSafeAreaTop: false)` (`ValueKey('sms_review_back_btn')`). Renders a dedicated single-draft review screen with a collapsible **`Original SMS & Source`** card (UTC transaction/received timestamps, fingerprint, reference, receipt URL, parse notes, raw SMS), existing approved-transaction links, inline duplicate confirmation, and in-place full-screen editing reusing `_buildInlineEditor(...)`. All SMS parsing, matching, approval, rejection, split, lending/borrowing, user-only fee, and duplicate-protection logic plus SQLite `schemaVersion => 18` remain unchanged.
- **Consolidated Entry Points (`finance_view.dart`, `finance_workspace_content_host.dart`, `finance_phone_navigation.dart`, `finance_overview_tab.dart`, `finance_accounts_tab.dart`, `finance_more_tab.dart`):**
  - Overview, Accounts, Categories, People & Balances, Balance Check, Voided Entries, and Legacy Archive link contextually to **`Transactions`** (`'Review in Transactions'`).
  - Phone `More` removes the duplicate everyday `'SMS Drafts'` row, pending count badge, and header semantics count; secondary **`'SMS Import & Settings'`** (under `'Audit, Backup & Setup'`, preserving `destinationKey(FinanceDestination.smsDrafts)`) opens the full-screen SMS import/settings screen.
  - Desktop/More (`FinanceMoreTab`) removes the duplicate top-level highlighted SMS Drafts card and places **`'SMS Import & Settings'`** in `'Advanced Tools & Setup'`.
  - Wide-screen (`>=840dp`) 15-destination sidebar compatibility (`FinanceDestination.smsDrafts` embedded mode) is preserved per `stage_f11b`/`stage_f11c`.
- **Stage Boundary & Verification:** **Web Preview remains permanently retired per `ADR-020`.** Flutter widget tests updated (`stage23`, `stage3b2`, `stage41`, `stage42`, `stage43`, `stage45a`, `stage48`, `stage_f9b`, `post_f11c`), while `dart format`, `flutter analyze`, `flutter test`, APK build, and physical Android review remain pending CI/device execution. **People & Balances Stage `4.9+` and later stages remain unstarted.**

---

## 3Z. Stage 4.9 — People & Balances (Unified Payables & Receivables Workspace)

- **Unified Person-Level Overview (`people_balances_cards.dart`):** Added `PeopleBalancesUiHelpers.netRelationshipLabel` / `netRelationshipTone` displaying plain-language relationship status (**`Owes you <amount>`**, **`You owe <amount>`**, **`Even (offsetting)`**, or **`Settled`**) on both `PersonSummaryTile` and `PersonDetailContent` while keeping underlying gross **`Owed to me`** and **`I owe`** amounts individually accessible (`netPositionCents = grossReceivablesCents - grossPayablesCents`, integer cents, display-only, never auto-offsetting obligations).
- **Person Detail & Progressive-Disclosure Financial History (`people_balances_cards.dart`, `people_balances_workspace.dart`):** Added a collapsible **`Financial History (N)`** `FinanceCollapsibleCard` (`DaywellGroupedSection.finance`, `ValueKey('pb_person_financial_history_card')`) built exclusively from **`UnifiedTransactionPresenter.resolveDebtHistoryTransactions`** across all obligations for that person (lent, borrowed, opening balances, SMS splits, cash repayments, non-cash settlements, write-offs). Tapping any linked event opens **`FinanceTransactionDetailSheet.show`** directly (preserving Back return to that person); debt-only records fall back to `showDebtDetailHistorySheet`. Individual **`They owe me`** / **`I owe them`** obligations, **`Closed records`**, and read-only **`Historical & Non-ETB`** sections remain intact with `SMS` provenance badges and `'Linked transaction · Tap for history'` cues.
- **Calm Workspace & Phone Deduplication (`people_balances_workspace.dart`, `people_balances_cards.dart`):** Switched overview, summary metric, person tile, debt card, and person detail surfaces to calm borderless `DaywellCard.finance`, and added `showActivePeopleList: false` on phone Overview so the phone layout no longer duplicates the same people list directly above `Search & Filter People`. Preserved the protected 15-destination wide-screen Finance sidebar.
- **Bidirectional Navigation Fixes (`finance_sms_drafts_sheet.dart`, `finance_view.dart`):** Fixed `Open in People & Balances` from approved SMS transaction details so **`FinanceSmsDraftsSheet`** pops in **`fullScreen`** mode as well as `modalSheet` mode (avoiding stranding behind the full-screen SMS route), and cleared stale `_pendingSmsDraftInspect` / `_moreReturnAnchorLength` in `FinanceView._openPeopleBalances`. Added plain-language direction/effect copy inside `showAddBalanceSheet` and `showCashSettlementSheet` (`people_balances_sheets.dart`) with user-only fee wording intact.
- **Safeguards & Stage Boundary:** Zero changes to SMS parsing/matching/consolidation, `DoubleEntryEngine`, settlement/write-off math, user-only fee isolation, SQLite `schemaVersion => 18`, or non-Finance modules. Web Preview remains retired per `ADR-020`. Added Test 9 in `stage_p5_people_balances_ui_test.dart`; `dart format`, `flutter analyze`, `flutter test`, APK build, and physical Android review await CI/device execution (distinct from the previously running SMS consolidation CI run).

---

## 3AA. Stage 4.10 — People & Balances Refinement

- **Overview & Person Summary Deduplication (`people_balances_cards.dart`, `people_balances_workspace.dart`):**
  - Removed the duplicated `Net (Display)` metric column and standalone `Active` count column from `PersonSummaryTile`; each tile now shows one concise `DaywellStatusBadge.finance` net relationship indicator, moves `N active` into the quiet metadata line, keeps gross **`Owed to me`** and **`I owe`** tabular figures visible whenever open ETB balances exist, adds a trailing chevron when no archive toggle is shown, and includes the net relationship status in TalkBack semantics.
  - Set `showActivePeopleList: !isWide` on `PeopleBalancesOverviewView` so **both** phone and wide layouts avoid duplicating the people directory (`PEOPLE DIRECTORY` sidebar on wide, `Search & Filter People` on phone).
  - Converted `pb_overview_unassigned_card` (`bordered: true`, subtle warning hairline) and `pb_overview_historical_card` (`DaywellCard.finance`) to responsive `Wrap` layouts using `DaywellStatusBadge.finance` / `DaywellButton.finance` to eliminate narrow-width (`320dp` / `2.0x`) overflow risks.
  - Capped the wide-screen detail pane to `maxWidth: 860` aligned top-center, and switched the phone navigation section wrapper to borderless `DaywellCard.finance`.
- **Person Detail & Debt Card Hierarchy (`people_balances_cards.dart`):**
  - Moved non-`'person'` party type out of a badge pill into the quiet metadata line, switched archived warning to `DaywellStatusBanner.financeCompact`, and eliminated empty boxed `DaywellCard` placeholders for zero-item `They owe me` / `I owe them` sections (replacing them with one calm caption when both are empty).
  - Converted **`Closed records (N)`** into a progressive-disclosure **`FinanceCollapsibleCard`** (`ValueKey('pb_person_closed_records_card')`) that starts collapsed while active ETB obligations exist and automatically expands when active obligations become empty.
  - Restrained `DebtTimelineCard` badges onto `DaywellStatusBadge.finance` (`quiet: true` for direction/`SMS`, `neutral: true` for `Active`, soft warning borders only on real exceptions such as `Overdue`, `Unassigned`, and `Read-only`), switched progress bars to `DaywellProgressBar.finance`, dropped redundant `'Created '` prefix, and tightened `'Linked transaction · Tap for history'` to `'History ›'`.
- **Financial History Readability (`people_balances_cards.dart`, `people_balances_workspace.dart`):**
  - Reuses **`UnifiedTransactionPresenter.resolveDebtHistoryTransactions`** unchanged while distinguishing **`Cash Repayment`** vs **`Non-Cash Settlement`** labels, adding `32dp` semantic leading circular icons, coloring cash repayments directionally (income/expense) with strikethrough muted styling for voided entries, rendering `SMS`/`Non-cash`/`Voided`/`Edited`/`Debt-only` tags in a `Wrap` `supportingWidget`, and adding clear `semanticHint` strings.
- **Add & Settlement Workflow Clarity (`people_balances_sheets.dart`):**
  - Added a live pre-confirm direction preview (`pb_add_balance_preview_text`) in `showAddBalanceSheet` that updates dynamically with principal, party, direction, mode, and optional user-only fee; shortened opening-mode and non-cash banners onto `DaywellStatusBanner.financeCompact`.
  - Updated `showCashSettlementSheet` submit button text to **`Record Repayment Received`** / **`Record Repayment Made`** and switched breakdown card to `DaywellCard.finance`.
  - Added direction copy and a **`50%`** quick-fill button to `showNonCashSettlementSheet`, and refined `showDebtDetailHistorySheet` settlement rows onto `DaywellCard.finance` + `DaywellStatusBadge.finance` with **`Repayment received`** / **`Repayment made`** / **`Non-cash settlement`** labels.
- **Tests, Safeguards & Stage Boundary:** Added Test 10 in `stage_p5_people_balances_ui_test.dart`. Zero changes to ETB/integer-cent/double-entry accounting, user-only fee rule, SMS parsing/matching/consolidation, `schemaVersion => 18`, protected 15-destination wide sidebar, or non-Finance modules. Web Preview remains retired per `ADR-020`. Local Flutter/Dart SDK is absent; `dart format`, `flutter analyze`, `flutter test`, APK build, and physical Android phone review remain pending CI/device execution (separate from prior stage CI runs). **Stage `4.11+` has NOT started.**

---

## 3AB. Pre-Stage 4.11 — Accounts Workspace Refinement (Card-First Experience)

- **Payment-Card-Inspired Account Card (`finance_account_carousel.dart`):**
  - Redesigned `FinanceAccountCard` using payment-card proportions (`~1.62:1` base, scaled cleanly across viewports & `2.0x` text scale), rounded corners (`metrics.sheetTopRadius`), subtle decorative geometric circles, and canonical Daywell gradient palettes (`SharedDesignTokens.primaryEmeraldDark/Emerald/Light` for liquid accounts, teal-emerald for Savings Vaults, muted crimson-slate for credit liabilities with amount owed, emerald-income for prepaid credit, and muted neutral surface for archived cards).
  - Strictly Daywell-branded (`DAYWELL` wordmark, `ETB` currency indicator, account-type icon, real account balance, account name, type/status subtitle) with zero Visa branding/logos and zero fabricated card numbers, expiry dates, or CVVs.
  - Kept active everyday cards free of the overflow menu (`showActionsMenu: false`); archived cards retain their menu for quick restore/delete.
- **Circular Looping Swipe Navigation & Switch Removal (`finance_account_carousel.dart`):**
  - Implemented virtual circular/looping `PageView.builder` (`_loopHalfCycles = 500`) so forward swiping past the last account wraps seamlessly to the first, and backward swiping past the first wraps seamlessly to the last, updating both the card and account-specific transaction history together.
  - Removed the prominent `Switch` button from both the expanded carousel strip and the collapsed `FinanceAccountStickySummaryBar`.
  - Replaced the boxed carousel strip with a minimal borderless indicator row (`<` / `>` `48dp` circular chevrons + indicator dots + tappable `1 of N` account picker) for non-swipe accessibility, and hid the entire strip when only one account exists.
  - Updated `FinanceAccountStickySummaryBar` horizontal swipe (`onHorizontalDragEnd`) to wrap circularly while preserving vertical collapse/restore on scroll.
- **Simplified Everyday Accounts Workspace (`finance_accounts_tab.dart`):**
  - Removed the separate `Account Balances` summary card (`Available to Spend`, `Everyday Cash`, `Vaults`, `Credit Cards Owed` / `Prepaid Card Credit`), the everyday `Add Account` action, and the `Selected Account` 4-action section from the primary populated Accounts screen.
  - Everyday layout is now: (1) main circularly swipeable account card (collapsing to sticky summary on scroll), (2) compact SMS discrepancy banner only when discrepancies exist, (3) selected account's `FinanceAccountTransactionHistory`, and (4) unobtrusive collapsible archived/legacy sections only when present. Empty-state `Add Account` remains only when zero active accounts exist so users are never stranded.
  - All underlying `Available to Spend`, `Everyday Cash`, and `Vaults` calculations remain intact in `FinanceModuleState` / `DoubleEntryEngine` and remain accessible in `Overview` (`Available to Spend Breakdown`) and `Reports` (`Account Balances (ETB)` / `Savings Vaults & Goals`).
- **Shared Sheets & Finance Settings Account Management (`finance_account_sheets.dart`, `finance_account_management_screen.dart`, `finance_phone_navigation.dart`, `finance_more_tab.dart`, `finance_workspace_content_host.dart`, `finance_view.dart`):**
  - Extracted account detail, opening-balance adjustment, account editor, and archive/restore/delete confirmation flows into `FinanceAccountSheets` with identical validation, dirty-edit guards, and accounting invariants.
  - Added `FinanceAccountManagementScreen` reachable from a single `Account Management` entry in `FinancePhoneMoreScreen` (`<840dp`), a single entry in `FinanceMoreTab(all)` (`legacyMore`), and a wide-screen (`>=840dp`) Accounts AppBar settings button (`FinanceView.accountManagementButtonKey`), leaving `FinanceDestination` IDs and the protected 15-destination wide sidebar completely unchanged.
  - `FinanceAccountManagementScreen` houses `Add Account`, an explicit selected-account selector synced with the Accounts carousel, the four moved actions (`View Details & Balance Check`, `Edit / Starting Balance`, `Adjust Starting Balance`, `Open Balance Check Workspace`), `Archive Account` / `Delete Account`, and collapsible archived/legacy read-only disclosures.
- **Governance, Tests & Stage Boundary:**
  - Registered `finance_account_management_screen.dart` and `finance_account_sheets.dart` in `scripts/ui_consistency_allowlist.json` `iosMigrated` (`17 -> 19`, zero raw `Color(0x...)`, zero unallowlisted `Colors.*`, zero legacy Material widgets).
  - Updated `stage45a`, `stage45b`, `stage45c`, `stage23`, and `ui_consistency_governance.test.mjs`. Zero changes to DB `schemaVersion => 18`, double-entry/ETB accounting, non-Finance modules, or `/shared_foundation/design_tokens.json`. Local Flutter/Dart SDK is absent; `dart format`, `flutter analyze`, `flutter test`, APK build, and physical Android review remain pending CI/device execution. **Stage `4.11+` has NOT started.**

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
   - **Navigation** (Finance `>=840dp` workspace sidebar, phone 4-section segmented control + `More` screen & contextual shortcuts, header controls, Android system/predictive back behavior, and unchanged 5-tab global bottom bar)
   - **Gestures & Interactions** (swipe actions, pull-down menus, modal sheet drag/dismissal)
   - **Accessibility** (`>=48dp` targets, system font scaling, contrast)
   - **Dark Mode** (emerald/forest-charcoal contrast, semantic income/expense/transfer clarity, hairline borders)
   - **Performance** (scroll smoothness, sheet open/close latency, APK size)
4. **Record Owner Feedback:** Capture the owner's explicit qualitative and functional feedback from the real-phone session.
5. **Deliver Expansion Recommendation:** Provide a clear engineering recommendation on whether to expand to `Stages 5–8` and the global shell (`2.1`, `2.2`, `2.4`), keep Finance-only, or refine Finance first.
6. **Wait for Explicit Owner Approval:** **STOP.** Do **not** automatically begin Stage 5 or migrate any other module (`Tasks`, `Projects`, `Notes`, `Dashboard`, `Daily Rhythm`, `Calendar`, `Inbox`, `Settings`) or global shell chrome until the owner gives explicit written approval to expand.
