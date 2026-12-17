# Stage 0.3 — Finance-Specific UI Audit (Finance-Only UI Migration Pilot)

> **Date:** 2026-12-17  
> **Stage:** `0.3` — Finance-specific investigation and documentation only (no code or test edits)  
> **Governing Authorities:** `PROJECT_CONSTITUTION.md`, `ADR-003`, `ADR-005`, `ADR-007`, `ADR-020`, `ADR-021` *(status: `proposed`; Finance-only pilot execution scope explicitly approved by owner)*, and `docs/ui-migration/finance-pilot-track.md`  
> **Companion Audit:** `docs/ui-migration/audit-00-shell-shared.md`

Every statement below is tagged with its epistemic basis: **Confirmed Finding** (directly verified in inspected files), **Assumption** (inferred where runtime execution or missing spec files prevented direct observation), or **Recommendation** (actionable guidance for Stages 1–4). Feature maturity uses the five constitutional labels (`Implemented`, `Partially implemented`, `Planned`, `Deprecated`, `Unverified`).

---

## 1. Audit Scope and Inspected Files

### 1.1 Dedicated Finance Dart Codebase (35 Files, 56,836 Lines via `wc -l`)

**Confirmed Finding:** The Finance module spans **56,836 lines** of Dart across 35 dedicated files (`18,387` domain, `3,568` application, `7,484` repository, `927` services, `26,470` UI):

| Layer | File | `wc -l` | Primary Role |
| :--- | :--- | ---: | :--- |
| Domain | `flutter_app/lib/domain/finance/double_entry_engine.dart` | 7,515 | Pure-Dart double-entry ledger builder, account/net-position/Safe Harbor/ETB-isolation math, reports, People & Balances timeline & rollups |
| Domain | `flutter_app/lib/domain/finance/unified_transaction_presenter.dart` | 3,952 | Stage 2B/2E pure-Dart mapper from `JournalEntryModel` & `FinanceSmsDraftModel` into `UnifiedTransactionViewModel`, split-portion inspection, debt history |
| Domain | `flutter_app/lib/domain/finance/finance_sms_parsers.dart` | 2,810 | Deterministic CBE/Telebirr/BOA SMS parsers, SHA-256 fingerprinting, deduplication, split initialization & fee math |
| Domain | `flutter_app/lib/domain/finance/finance_reconciliation.dart` | 993 | Balance check reconciliation, debt-control balance audits, SMS review severity & transfer-pair detection |
| Domain | `flutter_app/lib/domain/finance/finance_sms_models.dart` | 896 | Pure-Dart SMS draft, split allocation, approval classification, checkpoint & scan result models |
| Domain | `flutter_app/lib/domain/finance/finance_models.dart` | 722 | Categories, legacy `TransactionModel` mirror, commitments, settlements, savings goals, budgets, recurring rules, `AvailableToSpendBreakdown` |
| Domain | `flutter_app/lib/domain/finance/finance_contracts.dart` | 505 | Shared Finance wire/migration contracts (`IFinanceRepository`, diagnostic reports, enums) |
| Domain | `flutter_app/lib/domain/finance/finance_sms_inbox_scanner.dart` | 422 | Stage 6 pure-Dart SMS inbox windowing, checkpoint overlap, sender identification, failed/declined filtering |
| Domain | `flutter_app/lib/domain/finance/finance_notification_engine.dart` | 326 | Daily close reminder rolling window specs & SMS draft alert deduplication |
| Domain | `flutter_app/lib/domain/finance/financial_engine.dart` | 140 | Integer minor-unit formatting (`formatBirr`), cent parsing (`parseToCents`), `FinancialSnapshot` |
| Domain | `flutter_app/lib/domain/finance/recurring_engine.dart` | 106 | Deterministic Gregorian month-clamped recurring rule recurrence date calculator |
| Application | `flutter_app/lib/application/finance/finance_controller.dart` | 2,974 | `ChangeNotifier` state coordinator, DB/JSON mutation queue, optimistic/error state, Android SMS permission/inbox/WorkManager orchestration |
| Application | `flutter_app/lib/application/finance/finance_state.dart` | 594 | Immutable `FinanceModuleState` snapshot + cached `computePeopleBalances` / classification selectors |
| Data | `flutter_app/lib/data/repositories/finance_repository.dart` | 7,484 | `DriftFinanceRepository` atomic SQLite transactions, ETB guards, dual-write mirrors, void/unvoid/correct, SMS draft & checkpoint persistence |
| Service | `flutter_app/lib/services/export/finance_export_service.dart` | 603 | Finance CSV & canonical JSON audit export service |
| Service | `flutter_app/lib/services/sms/android_sms_inbox_service.dart` | 324 | Android `MethodChannel` (`daywell/sms_inbox`) wrapper for `READ_SMS` / `RECEIVE_SMS`, inbox queries, WorkManager background trigger |
| UI Shell | `flutter_app/lib/ui/screens/finance_view.dart` | 578 | Top-level Finance tab shell, setup gate, responsive drawer/sidebar switcher, `FinanceDestinationHistory`, `DaywellShellController` back registration |
| UI Screen | `flutter_app/lib/ui/screens/finance/finance_sms_drafts_sheet.dart` | 5,842 | SMS Inbox scanner controls, triage tabs, inline buffered draft/split/debt/fee editor, detail sheet, modal & embedded host modes |
| UI Screen | `flutter_app/lib/ui/screens/finance/people_balances_sheets.dart` | 2,638 | Add Balance, Lend/Borrow, New/Edit Party, Cash & Non-Cash Settlements, Assign Unassigned Debt, Edit Debt, Write-off, `PeopleBalancesDetailSheet` |
| UI Screen | `flutter_app/lib/ui/screens/finance/finance_plan_tab.dart` | 2,447 | 4-section Plan hub (`budgets`, `commitments`, `recurring`, `savings`) + 6 modal sheets + delete/void/pause dialogs |
| UI Screen | `flutter_app/lib/ui/screens/finance/finance_reports_tab.dart` | 1,652 | 7-preset period selector, `reportsOnly` / `auditOnly` modes, CSV/JSON export & share dialogs |
| UI Screen | `flutter_app/lib/ui/screens/finance/finance_accounts_tab.dart` | 1,616 | Accounts list & balance/opening-balance history, Add/Edit/Archive/Delete Account, Revise Opening Balance sheets |
| UI Screen | `flutter_app/lib/ui/screens/finance/finance_transactions_tab.dart` | 1,519 | Ledger list (`all`, `voidedOnly`, `legacyOnly` modes), `DailyFinanceCloseCard`, search + filters, Unified Presenter cards & manual split chips |
| UI Screen | `flutter_app/lib/ui/screens/finance/finance_composer_sheet.dart` | 1,504 | Unified 6-mode (`expense`, `income`, `transfer`, `split`, `lend`, `borrow`) composer & Replace/Correct editor |
| UI Screen | `flutter_app/lib/ui/screens/finance/people_balances_workspace.dart` | 1,410 | People & Balances master workspace (Phone drilldown vs `>=900dp` 2-pane split across Overview, People, Payables, Receivables, History) |
| UI Screen | `flutter_app/lib/ui/screens/finance/finance_more_tab.dart` | 909 | `categoriesOnly`, `balanceCheckOnly`, and legacy `all` modes, category manager, reconciliation check, and Finance/SMS preference helpers |
| UI Screen | `flutter_app/lib/ui/screens/finance/finance_overview_tab.dart` | 771 | Setup status banner, Safe Harbor & Obligations hero/grid, planning date picker, Quick Actions, Recent Entries preview |
| UI Screen | `flutter_app/lib/ui/screens/finance/finance_setup_wizard.dart` | 565 | Initial multi-account ETB onboarding wizard (Checking/Bank, Cash, Savings Vault, Card/Wallet, Cash Loan) |
| UI Screen | `flutter_app/lib/ui/screens/finance/finance_formatters.dart` | 425 | Currency formatting, cent parsing, date/category formatting, `pickCalendarDate`, `FinanceModalDisposeScope` |
| UI Screen | `flutter_app/lib/ui/screens/finance/finance_navigation.dart` | 335 | 15 visible `FinanceDestination`s across 6 `FinanceNavGroup`s + compatibility-only `legacyMore`, `FinanceDestinationHistory`, legacy tab resolvers |
| UI Widget | `flutter_app/lib/ui/widgets/finance/finance_transaction_detail_sheet.dart` | 2,117 | Reusable ledger detail sheet (accounting lines, refund history, split portions, correction chain, SMS link, edit/refund/void/restore) |
| UI Widget | `flutter_app/lib/ui/widgets/finance/people_balances_cards.dart` | 1,263 | Overview KPI tiles, person list rows, person detail header/summary, expandable debt cards |
| UI Widget | `flutter_app/lib/ui/widgets/finance/finance_shared_widgets.dart` | 424 | `FinanceAmountText`, `FinanceMetricRow`, `FinanceSectionBar`, `FinanceCollapsibleCard`, `FinanceInfoButton`, `FinanceOverflowMenuButton`, `FinanceStatCell` |
| UI Widget | `flutter_app/lib/ui/widgets/finance/finance_workspace_content_host.dart` | 257 | Direct destination switch host assigning `ValueKey<FinanceDestination>` for all 16 enum values under a `ListenableBuilder` |
| UI Widget | `flutter_app/lib/ui/widgets/finance/finance_workspace_nav_panel.dart` | 198 | Grouped Material `Drawer` / persistent `260dp` left navigation panel (`FinanceWorkspaceNavPanel`) |

### 1.2 Inspected Governance, Cross-Module, and Test Files

- **Governance & Architecture Docs:** `PROJECT_CONSTITUTION.md`, `docs/architecture/decisions/ADR-003*`, `ADR-005*`, `ADR-007*`, `ADR-020*`, `ADR-021*`, `docs/architecture/module-boundaries.md`, `docs/architecture/cross-platform-parity.md`, `docs/architecture/ui-design-system.md`, `docs/architecture/data-and-persistence.md`, `docs/architecture/testing-standards.md`, `docs/ui-migration/finance-pilot-track.md`, `docs/ui-migration/audit-00-shell-shared.md`, `scripts/ui_consistency_allowlist.json`, and historical `FINANCE_UI_AUDIT.md`.
- **Cross-Module & Shared Source Files:** `flutter_app/lib/main.dart`, `flutter_app/lib/ui/app_state.dart`, `flutter_app/lib/ui/screens/dashboard_view.dart`, `flutter_app/lib/ui/screens/more_view.dart`, `flutter_app/lib/ui/screens/backup_view.dart`, `flutter_app/lib/ui/widgets/quick_capture_dialog.dart`, `flutter_app/lib/ui/widgets/daily_rhythm_dashboard_widgets.dart`, `flutter_app/lib/ui/widgets/daily_rhythm_workflow_widgets.dart`, `flutter_app/lib/data/repositories/search_repository.dart`, `flutter_app/lib/ui/widgets/shared_ui_widgets.dart`, `flutter_app/lib/core/theme/daywell_theme.dart`.
- **Tests:** Automated scan across all 170 `*_test.dart` files under `flutter_app/test/`, identifying **44 Finance and Finance-adjacent test files**, with deeper source inspection of `app_back_navigation_test.dart`, `finance_stage_f3_composer_test.dart`, `stage_f7b_finance_transactions_view_mode_test.dart`, `stage_f11c_finance_workspace_shell_test.dart`, `post_f11c_finance_integration_corrections_test.dart`, `stage_f5_finance_workspace_nav_panel_test.dart`, and `stage_p5_people_balances_ui_test.dart`.

---

## 2. Finance Module Architecture

### 2.1 Layering and Boundary Discipline

**Confirmed Finding:** Finance follows strict unidirectional layering matching `docs/architecture/module-boundaries.md`:
1. **`core/`**: `SharedDesignTokens`, `DaywellTheme` / `DaywellSemanticColors`, `CalendarDate`, `EthiopiaClock`, `SharedDateFormatter`.
2. **`domain/finance/`**: Pure Dart with zero Flutter widget or Drift SQLite imports. Houses `DoubleEntryEngine` (all balanced ledger construction, integer-cent math, ETB classification, Safe Harbor math, reporting, debt aggregation), `UnifiedTransactionPresenter`, `FinanceSmsParsers`, `FinanceSmsInboxScanner`, `FinanceReconciliation`, `FinanceNotificationEngine`, and `RecurringEngine`.
3. **`application/finance/`**: `FinanceController` (`ChangeNotifier`, `2,974` lines) exposes an immutable `FinanceModuleState` snapshot (`finance_state.dart`), serializes repository mutations, tracks `isLoading` / `isMutating` / `errorMessage` / `lastAuditReport`, and owns Android SMS permission/scan/WorkManager callbacks.
4. **`data/` & `services/`**: `DriftFinanceRepository` (`7,484` lines) executes atomic SQLite v18 transactions, maintains `transactions_table` dual-write mirrors alongside canonical `journal_entries_table` + `postings_table`, enforces ETB write guards, and stores SMS scan checkpoints in app settings. `FinanceExportService` and `AndroidSmsInboxService` sit behind clean service interfaces.
5. **`ui/`**: `FinanceView` (`finance_view.dart`) receives `AppStateManager`, `FinanceController`, `DailyRhythmController`, `DaywellShellController`, and callbacks from `MainDaywellScreen`.

### 2.2 State & Workspace Navigation Ownership

**Confirmed Finding:** `FinanceModuleState` (`finance_state.dart`) holds canonical in-memory lists (`accounts`, `categories`, `parties`, `journalEntries`, `postings`, `debts`, `settlementAllocations`, `transactions`, `commitments`, `commitmentSettlements`, `savingsGoals`, `budgets`, `recurringRules`, `smsDrafts`, `planningPeriodEnd`, `smsScanCheckpoint`), caches `peopleBalances` (`computePeopleBalances`) and `classificationsByEntryId` (`classifyAllEntries`), and derives all Safe Harbor & currency-isolation KPIs synchronously from `DoubleEntryEngine`.

Inside `FinanceView`:
- **Workspace Navigation (`FinanceNavigation` + `FinanceWorkspaceNavPanel` + `FinanceWorkspaceContentHost`):** Maintains `_destinationHistory` (`FinanceDestinationHistory`), `_userSidebarCollapsedOverride`, and external handoff nonces (`requestedTab`, `requestedShowVoidedNonce`, `requestedSmsDraftsNonce`, `requestedTransactionInspect`, `requestedPeopleFocus`).
- **Route Switching & State:** While `MainDaywellScreen` preserves top-level tabs in an `IndexedStack`, `FinanceWorkspaceContentHost` builds the single active `FinanceDestination` inside a `ListenableBuilder` subscribed to `FinanceController` (`_buildDestination()`), assigning `ValueKey<FinanceDestination>` per destination. Tab-internal filter controllers live in each destination widget's `State` (e.g., `isolateFilterState: true` keeps `voidedEntries` and `legacyArchive` filters isolated from `allTransactions`).
- **Back Handling (`DaywellShellController` + `FinanceDestinationHistory` + `PopScope`):** `FinanceView` registers `_handleModuleBack` with `DaywellShellController.registerTabBackHandler(DaywellTabId.finance, _handleModuleBack)` (and wraps itself in `PopScope<Object?>` only in standalone test/embed mode when `shellController == null` at `finance_view.dart:563–574`). Android Back closes an open Material `Drawer` first, then delegates to `_setupWizardKey.handleBackStep()` (if incomplete), then unwinds `PeopleBalancesWorkspace` drilldown (`_peopleBackHandler`), then pops `_destinationHistory` back to previous Finance destinations before reaching root `overview` and yielding to `DaywellShellController`.
- **Subordinate Workspace PopScope:** `PeopleBalancesWorkspace` (`people_balances_workspace.dart:1359`) adds a nested `PopScope` when used standalone so compact phone drilldowns into `PeopleBalancesPersonDetail` pop cleanly back to the list.

### 2.3 Modal Lifecycle & `FinanceModalDisposeScope`

**Confirmed Finding:** Non-stateful functional modal builders across Finance wrap their subtree in `FinanceModalDisposeScope` (`finance_formatters.dart:399–425`, referenced at 13 modal/dialog call sites) so `TextEditingController`s are disposed after the Navigator pop transition completes instead of throwing post-frame `"used after being disposed"` errors during route animations. Dedicated `StatefulWidget` sheets (`FinanceComposerSheet`, `FinanceSmsDraftsSheet`, `_AccountFormSheet`, `_Plan*Sheet` classes) dispose their own controllers in `State.dispose()`.

---

## 3. Screen and Destination Inventory

### 3.1 Gate & Primary Shell (`FinanceView`)

| Surface | Trigger / Condition | Width Breakpoint Behavior |
| :--- | :--- | :--- |
| `FinanceSetupWizard` (`finance_setup_wizard.dart`) | Shown in place of workspace when `!financeState.isSetupCompleted` (`finance_view.dart:482`) | Centered setup wizard with multi-account ETB balance setup and `"Skip for now"` option (`markSetupCompletedOnly()`). |
| `FinanceView` Workspace Shell (`finance_view.dart:373–561`) | Active when `isSetupCompleted == true` | **Compact (`<900dp`, `SharedDesignTokens.breakpointExpanded`):** Material `Scaffold` with top `AppBar` (`finance_nav_toggle_btn`, title, `+ Record` `finance_record_btn`, optional Quick Capture & More icons) + Material `Drawer` (`width: (viewportWidth * 0.82).clamp(248.0, 304.0)`).<br>**Wide (`>=900dp`):** Persistent collapsible `260dp` (`FinanceWorkspaceNavPanel.sidebarWidth`) left `FinanceWorkspaceNavPanel` beside `FinanceWorkspaceContentHost` separated by a `VerticalDivider`. |

### 3.2 All 16 `FinanceDestination` Entries (`finance_navigation.dart` & `finance_workspace_content_host.dart`)

Every Finance workspace destination maps onto `FinanceDestination`: **15 visible sidebar destinations** (`kFinanceVisibleDestinations`) across **6** `FinanceNavGroup`s, plus **1 compatibility-only destination** (`legacyMore`):

| Group | `FinanceDestination` (`id`) | Label | Host Widget / Mode (`finance_workspace_content_host.dart`) |
| :--- | :--- | :--- | :--- |
| `quickAccess` | `overview` (`overview`) | Overview | `FinanceOverviewTab` |
| `quickAccess` | `allTransactions` (`all_transactions`) | All Transactions | `FinanceTransactionsTab(viewMode: FinanceTransactionsViewMode.all)` |
| `quickAccess` | `smsDrafts` (`sms_drafts`) | SMS Drafts *(badged with pending count)* | `FinanceSmsDraftsSheet(presentationMode: FinanceSmsDraftsPresentationMode.embedded)` |
| `accountsAndMoney` | `accounts` (`accounts`) | Accounts | `FinanceAccountsTab` |
| `accountsAndMoney` | `categories` (`categories`) | Categories | `FinanceMoreTab(viewMode: FinanceMoreViewMode.categoriesOnly)` |
| `planning` | `budgets` (`budgets`) | Budgets | `FinancePlanTab(initialSection: 'budgets')` |
| `planning` | `billsCommitments` (`bills_commitments`) | Bills & Commitments *(badged with pending count)* | `FinancePlanTab(initialSection: 'commitments')` |
| `planning` | `recurringRules` (`recurring_rules`) | Recurring Rules | `FinancePlanTab(initialSection: 'recurring')` |
| `planning` | `savingsGoals` (`savings_goals`) | Savings Goals | `FinancePlanTab(initialSection: 'savings')` |
| `debtsAndParties` | `debtsParties` (`debts_parties`) | People & Balances | `PeopleBalancesWorkspace` (responsive overview / people / payables / receivables / history) |
| `reviewAndReconciliation` | `balanceCheck` (`balance_check`) | Balance Check | `FinanceMoreTab(viewMode: FinanceMoreViewMode.balanceCheckOnly)` |
| `reviewAndReconciliation` | `voidedEntries` (`voided_entries`) | Voided Entries | `FinanceTransactionsTab(viewMode: FinanceTransactionsViewMode.voidedOnly, isolateFilterState: true)` |
| `reviewAndReconciliation` | `legacyArchive` (`legacy_archive`) | Legacy Archive *(hidden unless legacy non-ETB records exist or active)* | `FinanceTransactionsTab(viewMode: FinanceTransactionsViewMode.legacyOnly, isolateFilterState: true)` |
| `reportsAndTools` | `reportsStatements` (`reports_statements`) | Reports & Statements | `FinanceReportsTab(viewMode: FinanceReportsViewMode.reportsOnly)` |
| `reportsAndTools` | `auditExports` (`audit_exports`) | Audit & Exports | `FinanceReportsTab(viewMode: FinanceReportsViewMode.auditOnly)` |
| *(Compatibility-only)* | `legacyMore` (`legacy_more`) | *(Excluded from sidebar)* | `FinanceMoreTab(viewMode: FinanceMoreViewMode.all)` — target of `resolveFinanceDestinationFromLegacyTabIndex(4)` and legacy string keys `'more'` / `'advanced'`. |

*Note on `MoreView` deep links (`main.dart:842–860`, `more_view.dart:101–115`):* `"Voided Finance Entries"` requests `tabIndex: 1` + `requestedShowVoidedNonce`, which resolves via `resolveFinanceDestinationFromLegacyTabIndex` to `FinanceDestination.voidedEntries`. `"Finance & SMS settings"` requests `tabIndex: 4`, which resolves to `FinanceDestination.legacyMore` (`FinanceMoreTab(viewMode: FinanceMoreViewMode.all)`), giving users access to Categories, Balance Check, Preferences, and SMS Drafts launch. Separately, `FinanceMoreTab` (`finance_more_tab.dart:376`) retains a fallback `MaterialPageRoute` pushing `Scaffold(body: FinancePlanTab(...))` if `onOpenPlan == null`.

### 3.3 Modals, Bottom Sheets, and Dialogs (24 Sheets + 9 Dialogs + 1 Pushed Route)

**Confirmed Finding:** Across the 19 Finance UI files, secondary workflows are presented via **24 `showModalBottomSheet` calls**, **9 `showDialog` / `AlertDialog` calls**, **10 `DaywellConfirmationDialog.show` calls**, **5 `DaywellUnsavedChangesDialog.show` calls**, and **1 `MaterialPageRoute`**:

| Host File | Count & Flows |
| :--- | :--- |
| `people_balances_sheets.dart` | **7 bottom sheets + 2 dialogs:** `showPartySheet` (New/Edit Party), `showLendBorrowSheet` (Add Balance / Lend / Borrow), `_showCashSettlementSheet`, `_showNonCashSettlementSheet`, `showEditDebtSheet`, `showAssignPartySheet`, `PeopleBalancesDetailSheet.show` (person timeline & expandable debt history cards) + Write-off `AlertDialog` & Void Settlement/Origin `AlertDialog`. |
| `finance_plan_tab.dart` | **6 bottom sheets + 1 dialog + 4 confirmation dialogs:** Category Budget add/edit sheet (`PopScope` + dirty check), Recurring Rule create/edit sheet, Recurring Rule history/details sheet, Commitment add/edit sheet (`PopScope` + dirty check), Commitment payment/receipt settlement sheet, Savings Goal add/edit sheet + Fund/Release Savings Goal dialog. |
| `finance_accounts_tab.dart` | **3 bottom sheets + 3 confirmation dialogs:** Opening Balance History sheet, `_AccountFormSheet` (Add/Edit Account with `PopScope` + dirty check), Revise Opening Balance sheet. |
| `finance_transaction_detail_sheet.dart` | **3 bottom sheets + 1 dialog:** `FinanceTransactionDetailSheet.show` (primary detail inspector), Refund Expense sheet, Void Confirmation `AlertDialog`, Split Group parent/sibling drilldown sheet. |
| `finance_sms_drafts_sheet.dart` | **2 bottom sheets + 1 dialog:** `FinanceSmsDraftsSheet.show` (`DraggableScrollableSheet` modal entry), `_openDraftDetail` inspection sheet, `_InlineNewPartyDialog` (`AlertDialog`). *(Plus `presentationMode: fullScreen` inside `FinanceWorkspaceContentHost`.)* |
| `finance_composer_sheet.dart` | **1 bottom sheet:** `FinanceComposerSheet.show` (`DraggableScrollableSheet` + `PopScope` + `DaywellUnsavedChangesDialog`). |
| `finance_overview_tab.dart` | **1 bottom sheet:** Safe Harbor formula explainer sheet (`showModalBottomSheet`). |
| `finance_more_tab.dart` | **1 bottom sheet + 1 dialog route + 2 confirmations:** Add/Edit Category sheet (`PopScope` + dirty check), Archive/Delete confirmation dialogs, `MaterialPageRoute` fallback to `FinancePlanTab`. |
| `finance_reports_tab.dart` | **2 dialogs:** Audit Export Format/Confirm dialog (`AlertDialog`), Export Preview / Summary dialog. |
| `people_balances_workspace.dart` | **1 dialog + 1 confirmation:** Sort / Filter option dialog, Archive/Unarchive party confirmation. |
| `finance_shared_widgets.dart` | **1 dialog:** `FinanceInfoButton` explanatory info dialog (`showDialog`). |

---

## 4. Finance Workflows and Navigation

**Confirmed Finding:** All core Finance workflows operate 100% offline against local Drift SQLite v18 via `FinanceController`:

1. **Onboarding (`FinanceSetupWizard`):** Multi-row ETB account builder (`Checking/Bank`, `Cash Wallet`, `Savings Vault`, `Card/Prepaid`, `Cash Loan/Liability`), integer-cent opening balances, validation (`isValidEtb`), creates accounts + non-income `openingBalance` ledger entries, or skips with `isSetupCompleted = true`.
2. **Overview Dashboard (`FinanceOverviewTab`):** Renders setup-incomplete alert banner, Safe Harbor & Obligations summary (`Available to Spend`, `Liquid Cash`, `Prepaid Card`, `Due Obligations`, `Virtual Savings`, `Vault Savings`, `Receivables`), `Planning Period End` calendar picker (`pickCalendarDate`), shortfall warning banner, unverified legacy-paid banner, Quick Action buttons (`+ Expense`, `+ Income`, `Transfer`, `SMS Drafts`, `People & Balances`), and recent ledger activity rows tapping into `FinanceTransactionDetailSheet.show`.
3. **Recording & Correcting Ledger Entries (`FinanceComposerSheet` & `FinanceTransactionDetailSheet`):**
   - `FinanceComposerSheet` uses horizontal `ChoiceChip`s to switch modes (`expense`, `income`, `transfer`, `split`, `lend`, `borrow`)—or locks to Edit/Correct mode (`editingEntry != null`).
   - Supports ETB-only spendable accounts (excluding archived & non-ETB accounts), optional bank fee + fee category on `expense` & `transfer`, dual dates (`Occurrence Date` and independent `Cash Movement Date` when synced switch is toggled off), manual split (`Your Share` + `Their Share` + counterparty + due date), and mandatory correction reason when replacing an active entry.
   - `FinanceTransactionDetailSheet` presents `UnifiedTransactionPresenter` output: hero signed amount, structural category/account metadata, split breakdown & sibling/portion navigation, refund history & `"Record Refund"` flow, immutable voiding with reason, unvoiding, and `"Edit / Replace"` handoff back to `FinanceComposerSheet`.
4. **Transactions Feed & Daily Close (`FinanceTransactionsTab`):**
   - Embeds `DailyFinanceCloseCard` (`daily_rhythm_workflow_widgets.dart`) at the top in `active` mode so users review/confirm Daily Finance Close right alongside today's entries.
   - Provides search bar, filter chips (`All`, `Expenses`, `Income`, `Transfers`, `Loans & Debts`, `Refunds`, `Manual Splits`), account dropdown, `All Active` vs `Voided` view modes, and manual split portion feed items (`UnifiedManualSplitPortionFeedItem`) matching portion queries.
5. **SMS Inbox Scanning & Draft Approval (`FinanceSmsDraftsSheet`):**
   - Dual modes: `FinanceSmsDraftsPresentationMode.embedded` inside `FinanceWorkspaceContentHost` and modal `DraggableScrollableSheet`.
   - Top card (`_buildAndroidInboxScanCard`) surfaces `READ_SMS` & `RECEIVE_SMS` permission status, `"Scan Inbox"` button, WorkManager daily background scan toggle (`DaywellSwitchTile`), checkpoint telemetry, scan summary banner, and collapsible Sender Aliases editor.
   - Triage tabs filter drafts (`Needs Review`, `Approved`, `Ignored`, `All`).
   - **Inline Buffered Editor (`_buildInlineEditor`, lines 2036–3659):** Preserves local edits in a buffer map across rebuilds; lets user switch `SmsApprovalClassification` (`ChoiceChip` gated by `isAllowedForDirection`), toggle `Fee included in SMS amount`, split an expense into weighted `SmsSplitAllocationModel` portions (`personalExpense` / `receivable` / `transfer`) with fee assignment radio selector, create a counterparty inline (`_InlineNewPartyDialog`), inspect duplicate/transfer-pair warnings from `FinanceReconciliation`, and execute `Save` or `Save & Approve`.
   - `_openDraftDetail` shows raw SMS body in `FinanceCollapsibleCard`, approved `JournalEntryModel` portion links jumping straight to `FinanceTransactionDetailSheet.show`, and Ignore / Restore / Approve controls.
6. **People & Balances (`PeopleBalancesWorkspace`, `Cards`, `Sheets`):**
   - 5 workspace sections: `Overview` (`Owed to Me`, `I Owe`, `Net Position`, unassigned debts banner, historical totals), `People` (searchable party list), `Payables`, `Receivables`, and `History` (unified `DebtTimelineItem`s).
   - Responsive split: `<900dp` navigates Master -> `PeopleBalancesPersonDetail`; `>=900dp` renders Master sidebar alongside live Detail pane.
   - Supports Add Balance (new or opening balance without fake income), Cash Settlement (with optional bank fee isolated from principal debt reduction), Non-Cash Settlement, Assign Unassigned Debt, Edit Metadata, Void Settlement/Origin, and Write-off.
7. **Planning (`FinancePlanTab`):** Combines 4 subsections (`Budgets` with category spend progress & rollover toggle; `Recurring Rules` with Pause/Resume/Skip/Run Due Catch-Up; `Commitments & Bills` with Outflow/Inflow partial/full settlement & Legacy Paid verification; `Savings Goals` supporting both virtual allocations and real Vault account transfers).
8. **Reports, Balance Check & Categories (`FinanceReportsTab`, `FinanceAccountsTab`, `FinanceMoreTab`):**
   - `FinanceReportsTab` renders 7 Gregorian period presets (`This Month`, `Last Month`, `Last 30 Days`, `This Quarter`, `Last Quarter`, `Year to Date`, `All Time`) + custom period + previous-period delta percentages across Category Spend, Account Balances, Savings Vaults & Goals, Monthly Budget Progress, and Aligned Balance Sheet (`reportsOnly`), plus Audit CSV/JSON export (`auditOnly`, `FinanceExportService`).
   - `FinanceAccountsTab` handles Accounts CRUD and Revise Opening Balance (immutable non-income adjustment chain).
   - `FinanceMoreTab` handles Category CRUD/archiving (`categoriesOnly`), Balance Check reconciliation (`balanceCheckOnly`: Reconciled vs Ledger per account + `DebtControlAuditReport`), Legacy Archive triggers, and Finance/SMS preference helpers (`all`).

---

## 5. Finance Presentation and Component Inventory

### 5.1 Quantitative UI Primitive & Widget Counts Across All 19 Finance UI Files

**Confirmed Finding:** Automated regex inventory across all 19 Finance UI files (`26,470` lines):

| Category | Symbol / Widget | Call Sites | Primary Files / Notes |
| :--- | :--- | ---: | :--- |
| Design Tokens | `SharedDesignTokens` | 986 | Spacing, radii, border widths across all 19 files |
| Theme Colors | `context.daywellColors` | 69 | Semantic surface/text/tone colors |
| Theme Literal | `DaywellSemanticColors` | 12 | Typed helper signatures + **6 hardcoded constructors** in `finance_accounts_tab.dart` |
| Typography | `DaywellTypography` | 7 | Explicit helper calls (remainder use `Theme.of(context).textTheme`) |
| Shared Buttons | `DaywellButton(` | 202 | Primary, secondary, outlined, text CTAs (`48dp` targets) |
| Shared Cards | `DaywellCard(` | 80 | Flat `1dp`-bordered containers across tabs & cards |
| Shared Fields | `DaywellTextField(` | 53 | Forms, search bars, amount/note inputs (`DaywellDropdownField`: 0 — forms use Material `DropdownButtonFormField` / `DropdownButton<`) |
| Shared Status | `DaywellStatusBadge(` / `DaywellStatusBanner(` | 89 / 82 | Transaction types, reconciliation states, ETB warnings, SMS triage badges |
| Shared Layout | `DaywellSectionHeader(` / `DaywellEmptyState(` | 17 / 18 | Section headings & empty states |
| Shared Misc | `DaywellProgressBar(` / `DaywellSwitchTile(` / `DaywellIconButton(` | 8 / 4 / 25 | Budget/goal meters, boolean switches, icon actions |
| Shared Search/Nav | `DaywellSearchField(` / `DaywellSearchFilterBar(` / `DaywellWorkspaceNavRow(` | 2 / 1 / 2 | Search inputs + left workspace nav |
| Finance Widgets | `FinanceMetricRow(` | 80 | Label/value breakdown rows across Overview, Plan, Detail, Reports |
| Finance Widgets | `FinanceAmountText(` | 21 | Tabular signed/formatted ETB text |
| Finance Widgets | `FinanceInfoButton(` / `FinanceCollapsibleCard(` / `FinanceSectionBar(` / `FinanceStatCell(` | 13 / 9 / 8 / 7 | Explanatory info dialogs, expandable cards, sub-section headers, KPI grid cells |
| Modals & Sheets | `showModalBottomSheet` / `DraggableScrollableSheet` | 24 / 2 | Every modal editor, detail view, SMS modal, Safe Harbor explainer |
| Dialogs | `showDialog` (`AlertDialog(`) / `DaywellConfirmationDialog` / `DaywellUnsavedChangesDialog` | 9 (9) / 10 / 5 | Void, write-off, info, export, delete, dirty-discard prompts |
| Date Picking | `pickCalendarDate` (`showDatePicker`) | 28 (1) | Central Ethiopian/Gregorian date picker helper (`finance_formatters.dart`) |
| Lifecycle / Back | `PopScope` / `FinanceModalDisposeScope(` | 7 / 15 | Workspace back handling, form discard guards, safe controller disposal |
| Raw Material UI | `Divider(` / `ChoiceChip(` / `FilterChip(` / `DropdownButton<` / `ListTile(` / `ExpansionTile(` / `CheckboxListTile(` | 39 / 21 / 5 / 2 / 2 / 2 / 1 | Heavy Material `ChoiceChip` usage for selectors/modes and raw `Divider` inside cards |
| Notifications/Nav | `ScaffoldMessenger` / `Navigator.of` / `MaterialPageRoute` | 11 / 83 / 1 | Bottom snackbars, modal pops, 1 legacy Plan route push |

### 5.2 UX & Layout Observations Relevant to Stage 4 Pilot

1. **Horizontal `ChoiceChip` / `FilterChip` Overload:** Modes (`FinanceComposerSheet`), SMS classifications (`FinanceSmsDraftsSheet`), report presets (`FinanceReportsTab`), and People & Balances filters rely on 26 raw Material `ChoiceChip` / `FilterChip` bars—a prime candidate for additive iOS segmented controls / clean pillless filter rows in Stage 3–4 (respecting `audit-00` zero-pill direction where non-essential chips are replaced cleanly).
2. **Dense Inline Forms Inside `DaywellCard`s:** `FinanceSmsDraftsSheet._buildInlineEditor` (`1,623` lines of nested widget builders), `FinancePlanTab`, and `PeopleBalancesSheets` stack multiple full-width borders (`DaywellCard` inside `DaywellCard` + `Divider`), creating visual heaviness on `<400dp` Android phones.
3. **Missing Unsaved-Changes `PopScope` Guards (Dirty-Form Gap):** `FinanceComposerSheet`, `FinanceAccountsTab` (`_AccountFormSheet`), `FinanceMoreTab` (Category editor), and `FinancePlanTab` (Budgets + Commitments) guard edits with `PopScope` + `DaywellUnsavedChangesDialog`, whereas **Recurring Rules**, **Savings Goals** (`finance_plan_tab.dart`), and all **7 bottom sheets in `people_balances_sheets.dart`** lack `PopScope` / `DaywellUnsavedChangesDialog` protection on accidental swipe-down or system Back dismissal.

---

## 6. Finance-Specific Theme and Styling Dependencies

### 6.1 Token Compliance vs. Raw Material Leaks

**Confirmed Finding:** Zero raw `Color(0x...)` or non-exempt `Colors.*` usages exist in the Finance UI files audited (`scripts/ui_consistency_allowlist.json` locks `finance_overview_tab.dart` at `maxCount: 0`, and `npm run check-ui` passes). Almost all Finance widgets resolve styling via `Theme.of(context)` (`colorScheme`, `textTheme`) and `context.daywellColors` (`DaywellSemanticColors`), while drawer/modal scrims use standard `Scaffold` / `showModalBottomSheet` theme defaults.

### 6.2 Two Critical Theme-Isolation Hazards for Stage 1–2 Pilot

1. **Hazard #1 — Direct `DaywellSemanticColors` Constructor Bypass (`finance_accounts_tab.dart`):**
   - **Confirmed Finding:** `finance_accounts_tab.dart` instantiates `Theme.of(ctx).brightness == Brightness.dark ? const DaywellSemanticColors.dark() : const DaywellSemanticColors.light()` directly at lines **592–593**, **1027–1028**, and **1278–1279** inside `showModalBottomSheet` builders instead of reading `ctx.daywellColors`.
   - **Impact:** Any Stage 1.4 Finance-scoped `Theme` / `ThemeExtension<DaywellSemanticColors>` override will be silently ignored by those three sheets (`Account Details`, `Account History`, and `Revise Opening Balance` in `finance_accounts_tab.dart`). They must be switched to `ctx.daywellColors`.

2. **Hazard #2 — Root `Navigator` Escape Hatch for All Modals, Dialogs, Date Pickers, and Fallback Routes:**
   - **Confirmed Finding:** All **24 `showModalBottomSheet`** calls, **9 `showDialog`** calls, **10 `DaywellConfirmationDialog.show`**, **5 `DaywellUnsavedChangesDialog.show`**, **28 `pickCalendarDate`** (`showDatePicker`) calls, **11 `ScaffoldMessenger`** calls, and **1 `MaterialPageRoute`** resolve against `MaterialApp`'s root `Navigator` / `ScaffoldMessenger` (located above `MainDaywellScreen` and above any local `Theme` wrapper placed around `FinanceView`).
   - **Impact:** Simply wrapping `FinanceView` in a `FinanceThemeScope` in Stage 1.4 will style the Finance tab body, **but every Finance bottom sheet, confirmation dialog, unsaved-changes prompt, date picker, and SMS modal would revert to global non-Finance Material styling** unless Finance uses a dedicated scoped modal helper (`FinanceModalThemeBridge` / `showFinanceModalBottomSheet` / `showFinanceDialog`) that wraps sheet builders, dialogs, and date-picker `builder:` callbacks in the Finance `ThemeData`.

---

## 7. Cross-Module Presentation Boundaries

**Confirmed Finding:** Finance interacts with **8** non-Finance surfaces. Preserving the owner's Finance-only pilot requires strict isolation at every boundary:

| # | Boundary | Exact Code Location | Current Coupling | Pilot Isolation Rule (Stages 1–4) |
| :--- | :--- | :--- | :--- | :--- |
| 1 | **Dashboard Finance Overview & KPI Tile** | `dashboard_view.dart:570–608, 735–1595` | `DashboardCommitmentsMetricTile` + `DashboardFinanceSection` render Safe Harbor breakdown, shortfall/setup/legacy banners, pending commitments, and 2 recent `UnifiedTransactionPresenter` activity rows on Today tab. | **Keep visually unchanged** in non-Finance Dashboard (`audit-01` scope rule). Only the tapped transaction row handoff into `FinanceTransactionDetailSheet` adopts Finance pilot visuals. |
| 2 | **Dashboard -> Transaction Detail Modal** | `main.dart:583–619` (`_openDashboardTransactionDetail`) -> `FinanceTransactionDetailSheet.show` | Opens Finance's detail sheet directly from Today's Dashboard (outside `FinanceView`), with callbacks back into Finance (`onOpenSmsDrafts`, `onOpenPeopleBalances`). | Ensure `FinanceTransactionDetailSheet.show` self-applies `FinanceThemeScope` internally so tapping a recent transaction from Today still opens the migrated Finance sheet cleanly without restyling `DashboardView`. |
| 3 | **Quick Capture -> Finance Expense Composer** | `quick_capture_dialog.dart:111–127` -> `main.dart:560–581` (`_openExpenseInFinanceComposer`) | Accessible from any module; `'expense'` chip can post quick expense or switch to `DaywellTabId.finance` and open `FinanceComposerSheet.show`. | Keep `QuickCaptureDialog` visually unchanged (shared non-Finance widget); `FinanceComposerSheet.show` self-applies `FinanceThemeScope`. |
| 4 | **Dashboard Daily Rhythm <-> Finance Close** | `daily_rhythm_dashboard_widgets.dart:29–466, 939–1060` & `daily_rhythm_workflow_widgets.dart:336–460` | `DailyRhythmDashboardWidgets` renders Finance close status on Today (`DashboardView` unchanged); `FinanceTransactionsTab:500` embeds `DailyFinanceCloseCard`. | Keep `DailyRhythmDashboardWidgets` unchanged; when `DailyFinanceCloseCard` appears inside `FinanceTransactionsTab`, ensure it inherits `FinanceThemeScope` cleanly or gets a Finance-scoped variant without altering Dashboard's `DailyRhythmDashboardWidgets`. |
| 5 | **Notification Tap Routing & Foreground SMS Catch-Up** | `main.dart:264–268, 428–446` | Tapping `NotificationCategory.finance` / `smsDrafts` switches `DaywellShellController` to `DaywellTabId.finance` and increments `_financeTabNonce` / `_requestedFinanceSmsDraftsNonce`. Foreground resume calls `runForegroundCatchUpSmsScanIfNeeded()`. | Keep routing contracts identical; verify `MainDaywellScreen` nonce handoffs still open `FinanceSmsDraftsSheet` / `FinanceTransactionsTab` after Stage 4 UI updates. |
| 6 | **More / Settings Deep Links** | `more_view.dart:23–24, 101–115, 330–331, 582–600, 719–735` & `main.dart:842–860` | `MoreView` stays outside Finance; exposes `"Voided Finance Entries"` and `"Finance & SMS settings"` rows that navigate into `DaywellTabId.finance` (`voidedEntries` / `legacyMore`). | Keep `MoreView` visually unchanged (`forbiddenAllowlistFiles` in `ui_consistency_allowlist.json`); preserve deep-link callbacks (`onOpenVoidedFinance`, `onOpenFinancePreferences`). |
| 7 | **Backup & Restore View** | `backup_view.dart:395–397, 538–571` | Displays live Finance counts (`Accounts`, `Active Ledger Entries`, `Postings`, `Budgets`, `Recurring Rules`, `Commitments`, `Savings Goals`) and restores SQLite + `.daywell` v2 / canonical JSON. | Keep `BackupView` untouched; preserve all `FinanceController` reload / `databaseEpoch` rebind flows in `FinanceView`. |
| 8 | **Global Search Repository** | `search_repository.dart:182–253` | Pure SQL/repository queries indexing non-system Accounts, non-voided Journal Entries, Commitments, and Debts. | Data-layer only; zero UI impact, must remain compatible with Stage 4 UI changes. |

---

## 8. Accounting and Data Behavior Invariants

**Confirmed Finding:** Zero accounting logic, SQLite schema definitions, or ledger mutations may be altered during Stages 1–4. All UI components MUST continue honoring these invariants:

1. **Integer Minor Units Only:** All currency math uses integer cents (`1 ETB = 100 cents`) via `FinancialEngine` and `DoubleEntryEngine`. Never compute totals in UI using `double` arithmetic.
2. **Double-Entry Balance & System Control Accounts:** Every `JournalEntryModel` maintains $\sum \text{Debits} == \sum \text{Credits}$ using `SystemControlAccounts` (`sys-expense`, `sys-income`, `sys-receivables`, `sys-payables`, `sys-opening-equity`). Never display or offer system control accounts as user-selectable bank/cash accounts.
3. **Immutable Audit & Void/Supersede Lineage:** Active entries are corrected via voiding (`isVoided = true`) + replacement (`correctedFromId` / `supersedes`), never destructive in-place deletion or silent balance overwrites. `MoreView` and `FinanceTransactionsTab` rely on `Voided Entries` visibility.
4. **Opening Balance Non-Income Invariant:** Creating an account or revising opening balance (`reviseOpeningBalance`) posts against `sys-opening-equity` (`EntryType.openingBalance`), never fabricating income.
5. **Stage 2.2 Strict ETB First-Release Isolation (`ADR-003`):** **Status: `Partially implemented` (implemented in code, awaiting full CI verification & acceptance per `ADR-003`).** UI must enforce ETB-only selection for new transactions, transfers, debts, commitments, recurring rules, and vaults, while preserving read-only visibility and classification badges/banners for legacy non-ETB or unverified records.
6. **Counterparty Fee Isolation (`DoubleEntryEngine` & `FinanceSmsParsers`):** User bank/Telebirr transfer fees are routed strictly to an expense fee leg (`isExpenseFeePosting`) and MUST NEVER inflate counterparty `DebtModel` principal balances on `lend`, `borrow`, or `repayDebt` / `collectDebt` flows.
7. **Manual SMS Approval Invariant:** Incoming SMS messages (`AndroidSmsInboxService` / `FinanceSmsParsers`) produce only reviewable `FinanceSmsDraftModel` records (`needsReview` / `unrecognized`). Ledger entries MUST only be posted upon explicit user approval in `FinanceSmsDraftsSheet`.
8. **Safe Harbor & Dual-Write Consistency:** `AvailableToSpendBreakdown` (`liquidCash + prepaidCardCredit - shortTermCreditOwed - duePayables - dueNonDebtCommitments - virtualSavingsReserved` for ETB-only within `planningPeriodEnd`) and `transactions_table` mirrors stay strictly inside `DoubleEntryEngine` + `DriftFinanceRepository` (SQLite `schemaVersion => 18`).

---

## 9. Existing Tests and Regression Coverage

### 9.1 Quantitative Coverage Summary

**Confirmed Finding:** Out of **170** test files in `flutter_app/test/`, **44 files** target Finance or Finance-shell/dashboard integration directly:
- **Pure Domain / Migration / Repository / Engine Unit & DB Tests (20+ files):** e.g., `double_entry_finance_test.dart` (12 tests), `finance_controller_test.dart` (6), `finance_repository_test.dart` (9), `finance_v7_domain_test.dart` (7), `finance_v7_migration_test.dart` (5), `stage2b_unified_transaction_presenter_test.dart` (10), `stage3b4a_sms_lending_borrowing_test.dart`, `stage3b4b_sms_debt_repayment_collection_test.dart`, `stage_p2`–`stage_p4` People & Balances tests, `stage_f4_finance_navigation_test.dart` (18), `stage5_finance_sms_test.dart`, `stage6_android_sms_inbox_test.dart`, `stage_n3_finance_and_sms_notifications_test.dart`.
- **Finance & Integration Widget Tests (24+ files):** Including `stage_f2_workspace_nav_primitives_test.dart` (6 widget tests), `stage_f5_finance_workspace_nav_panel_test.dart` (10), `stage_f6_finance_plan_initial_section_test.dart` (7), `stage_f7b_finance_transactions_view_mode_test.dart` (6), `stage_f8b_finance_reports_view_mode_test.dart` (6), `stage_f9b_finance_balance_check_mode_test.dart` (5), `stage_f9c_finance_categories_mode_test.dart` (5), `stage_f10b_finance_sms_drafts_mode_test.dart` (4), `stage_f11b_finance_workspace_content_host_test.dart` (4), `stage_f11c_finance_workspace_shell_test.dart` (5), `post_f11c_finance_integration_corrections_test.dart` (5), `stage_p5_people_balances_ui_test.dart` (7), `stage2c_unified_transaction_ui_test.dart` (3), `stage2d2`–`stage2e2` navigation & split inspection suites (15), `finance_sms_split_test.dart` (2), `finance_stage_f3_composer_test.dart` (1), `finance_stage_f4_test.dart` (1), `finance_stage1`/`2`/`3` widget tests (6), `app_back_navigation_test.dart` (4), and `dashboard_view_test.dart` (8).

### 9.2 Test Fragility & Gaps Affecting Stage 4 UI Migration

**Confirmed Finding:**
1. **Heavy Material Type Coupling in Selectors:** Widget tests directly assert Material types such as `find.byType(ChoiceChip)` (e.g., `finance_stage_f3_composer_test.dart`: 5, `stage_f9c`: 4, `stage_f6`: 3, `stage_f8b`: 3, `stage3b3`: 3), `find.byType(FilterChip)` (`stage_f7b`: 6, `stage_f11b`: 4, `stage_f10b`: 3), and `find.byType(DaywellStatusBanner)` / `DaywellCard` (`stage3b4b`, `finance_sms_split_test`). Replacing `ChoiceChip` / `FilterChip` with iOS segmented controls or custom filter pills during Stage 4 will break those assertions unless updated alongside the UI changes.
2. **`ValueKey` Contracts Must Be Preserved:** Tests depend heavily on explicit `ValueKey`s—especially `FinanceView.navToggleButtonKey`, `FinanceView.recordButtonKey`, `FinanceWorkspaceNavPanel.panelKey / itemKey(...) / sectionKey(...)`, `pb_*` keys (`stage_p5_people_balances_ui_test.dart` uses **83** `ValueKey` lookups; `post_f11c` uses **30**), and `ValueKey<FinanceDestination>`.
3. **Literal Text & Icon Coupling:** High usage of `find.text(...)` (50+ occurrences in `stage2d4`, `finance_sms_split_test`, `stage3b2`, `stage_f8b`) and `find.byIcon(...)` (`stage_f9b`, `stage_f9c`, `stage_f10b`) means copy or iconography tweaks require coordinated widget test updates.
4. **Coverage Gaps (`Unverified` Visually):**
   - **Zero golden / pixel-snapshot tests** (`matchesGoldenFile` count: `0` across all 170 test files).
   - **No theme-isolation / dark-mode contrast tests** verifying that Finance dark/light tokens work without leaking to non-Finance tabs.
   - **Missing dirty-form `PopScope` tests** for Recurring Rules, Savings Goals, and `PeopleBalancesSheets` (where those guards do not yet exist).
   - **Container Runtime Gap:** Flutter SDK, Dart, and Android emulators are absent in this Node container; all Flutter test/analyze checks run only via CI (`.github/workflows/android.yml`) or a local Flutter SDK environment.

---

## 10. Migration Recommendations for Stages 1–4

Following `docs/ui-migration/finance-pilot-track.md`, apply changes strictly inside Finance + additive shared infrastructure:

### Stage 1 — Finance-Scoped Design Foundations
- **Recommendation (Stage 1.1–1.4):** Introduce an additive `FinanceThemeScope` / `DaywellFinanceTheme` helper in `flutter_app/lib/core/theme/` providing iOS-inspired light/dark surface grouping (`groupedBackground`, `groupedCard`, hairline `divider`, typography scale, tabular figures) without changing `DaywellTheme.light()` / `DaywellTheme.dark()` for non-Finance tabs.
- **Recommendation (Fix Constructor Bypass):** Replace the 6 direct `const DaywellSemanticColors.dark()` / `light()` calls in `finance_accounts_tab.dart` (`592–593`, `1027–1028`, `1278–1279`) with `ctx.daywellColors` so modal sheets respect scoped `ThemeExtension` overrides.
- **Recommendation (Modal Theme Bridge):** Create a Finance-only sheet/dialog presenter helper (wrapping `showModalBottomSheet`, `showDialog`, and `pickCalendarDate`'s `builder` inside `FinanceThemeScope`) and apply it in `FinanceView`, `FinanceTransactionDetailSheet.show`, and `FinanceComposerSheet.show` (including cross-module openings from `DashboardView` and `QuickCaptureDialog`).

### Stage 2 — Pilot Navigation & Sheet Chrome (Finance-Only)
- **Recommendation (Stage 2.3 Navigation Bar):** Migrate `FinanceView`'s top bar and compact drawer header onto an additive iOS-inspired Finance navigation bar while preserving `FinanceView.navToggleButtonKey`, `FinanceView.recordButtonKey`, `FinanceWorkspaceNavPanel` keys, `PopScope` back behavior, and desktop `>=900dp` persistent sidebar ergonomics. Keep global `DaywellNavigationBar` / `NavigationRail` visually unchanged for all non-Finance tabs.
- **Recommendation (Stage 2.5 Sheets):** Standardize Finance's 24 bottom sheets onto an additive `FinanceSheetContainer` (rounded top corners `radiusXl`+, subtle drag handle, sticky header with `Cancel` / title / primary action, bottom keyboard padding, `FinanceModalDisposeScope` retained).

### Stage 3 — Additive iOS-Inspired Components
- **Recommendation (Stage 3.1–3.8):** Build **additive** primitives (e.g., `DaywellGroupedSection`, `DaywellGroupedRow`, `DaywellSegmentedControl`, `DaywellInsetDivider`, `DaywellAmountDisplay`, `DaywellSheetScaffold`) rather than mutating `DaywellCard`, `DaywellButton`, or `DaywellTextField` globally, ensuring zero visual drift in Tasks, Notes, Calendar, Dashboard, Daily Rhythm, More, and Backup.

### Stage 4 — Sequenced Finance Screen Rollout (4.1–4.12)
- **Recommendation (Order & Hygiene):**
  1. Refactor `FinanceOverviewTab` (already clean at `maxCount: 0`), `FinanceNavigation` / `FinanceView` header, and `FinanceSharedWidgets` (`FinanceMetricRow`, `FinanceAmountText`, `FinanceCollapsibleCard`).
  2. Migrate `FinanceTransactionsTab` (`DailyFinanceCloseCard` styled consistently inside Finance without altering Dashboard's `DailyRhythmDashboardWidgets`) and `FinanceTransactionDetailSheet`.
  3. Migrate `FinanceComposerSheet`, replacing horizontal `ChoiceChip` rows with `DaywellSegmentedControl` (and updating `finance_stage_f3_composer_test.dart` finders in the same commit).
  4. Migrate `PeopleBalancesWorkspace`, `PeopleBalancesCards`, and `PeopleBalancesSheets` while keeping every `pb_*` `ValueKey` intact and adding missing `PopScope` + `DaywellUnsavedChangesDialog` guards where appropriate.
  5. Refactor `FinanceSmsDraftsSheet` incrementally—extracting `_AndroidInboxScanCard`, `_InlineDraftEditor`, and `_DraftDetailSheet` into smaller sub-files before restyling (`5,842` lines in one file creates high regression risk).
  6. Migrate `FinanceAccountsTab`, `FinancePlanTab` (adding dirty-form guards to Recurring Rules & Savings Goals if safe), `FinanceReportsTab`, `FinanceMoreTab` (removing or scoping the unused fallback `MaterialPageRoute`), and `FinanceSetupWizard`.

---

## 11. Risks, Missing Information, and Unresolved Questions

### 11.1 Technical & Process Risks

1. **Missing Original 4.1–4.12 Prompt Specifications (`Confirmed Finding`):** `docs/ui-migration/` contains only `finance-pilot-track.md` and `audit-00-shell-shared.md`; the original detailed prompt specifications for Steps `4.1`–`4.12` (and `1.1`–`1.7`, `3.1`–`3.8`) are **not checked into the repository**. Exact visual layout specs (e.g., exact Safe Harbor hero metrics, chart/bar treatments, or grouped row rules per 4.x sub-step) must be supplied or confirmed before implementing Stage 4 screens.
2. **Test Breakage During Chip/Modal Refactoring (`Confirmed Finding`):** Over 30 Finance widget tests query `ChoiceChip`, `FilterChip`, exact copy (`find.text`), or `IconData` directly. Coordinated test-finder updates (without weakening behavioral assertions) will be mandatory whenever Finance adopts `DaywellSegmentedControl` or additive sheet wrappers.
3. **Oversized Monolith Files (`Confirmed Finding`):** `finance_sms_drafts_sheet.dart` (`5,842` lines), `people_balances_sheets.dart` (`2,638` lines), `finance_plan_tab.dart` (`2,447` lines), and `finance_transaction_detail_sheet.dart` (`2,117` lines) pack complex state buffers, nested `showModalBottomSheet` flows, and double-entry validation callbacks into single files. Refactoring them blindly risks breaking buffered SMS edits, transfer-pair detection, or controller disposal.
4. **Pending Acceptance Gates (`Confirmed Finding`):**
   - `ADR-021` remains `proposed` (owner retains acceptance decision until phone review completes).
   - Stage 2.2 ETB currency isolation remains awaiting full CI & acceptance per `ADR-003`.
   - `flutter analyze`, `flutter test`, and Android APK builds cannot run inside this Node-only container and require CI / local Flutter SDK execution.

### 11.2 Unresolved Questions for Stages 1 & 4

1. **Original Prompt Pack Availability:** Should the detailed screen-by-screen prompts for `4.1`–`4.12` (and `1.1`–`3.8`) be provided or committed under `docs/ui-migration/` before starting Stage 1?
2. **`DailyFinanceCloseCard` Inside `FinanceTransactionsTab`:** Should `DailyFinanceCloseCard` (`daily_rhythm_workflow_widgets.dart:336`) adopt the Finance pilot card styling when rendered inside `FinanceTransactionsTab` while keeping `DailyRhythmDashboardWidgets` on `DashboardView` visually unchanged?
3. **`FinanceDestination.legacyMore` Target (`main.dart:852`):** `MoreView`'s `"Finance & SMS settings"` currently triggers `tabIndex: 4` -> `resolveFinanceDestinationFromLegacyTabIndex(4)` -> `FinanceDestination.legacyMore` (`FinanceMoreTab(viewMode: FinanceMoreViewMode.all)`). During Stage 4.11, should Preferences stay hosted via `FinanceMoreTab` or gain a dedicated settings sheet/visible sidebar entry?
4. **Dirty-Form `PopScope` Additions (`PeopleBalancesSheets`, Recurring, Goals):** Adding `PopScope` + `DaywellUnsavedChangesDialog` on dismiss matches `FinanceComposerSheet` UX, but may require checking whether any existing widget tests swipe/pop those sheets directly without tapping Cancel.

### 11.3 Deviation Assessment

- **Confirmed Finding:** **No architectural or governance deviation** is required or proposed by this Stage 0.3 audit.
- `ADR-021` remains `proposed`; the Finance-only pilot execution scope matches the owner-approved `docs/ui-migration/finance-pilot-track.md`; `ADR-003` accounting/ETB invariants, `ADR-005`/`ADR-020` Flutter-sole-app boundaries, `ADR-007` backward compatibility, and zero non-Finance UI changes remain strictly intact.
