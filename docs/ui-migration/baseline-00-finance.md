# Stage 0.6 — Finance-Only Baseline Scenarios & Regression Checklist

> **Date:** 2026-12-17  
> **Stage:** `0.6` — Baseline and verification preparation only (no runtime code, test, design token, dependency, or schema changes)  
> **Governing Authorities:** `PROJECT_CONSTITUTION.md`, `ADR-003`, `ADR-005`, `ADR-007`, `ADR-020`, `ADR-021` *(status: `proposed`; Finance-only pilot execution scope explicitly approved by owner)*, `docs/ui-migration/finance-pilot-track.md`, `docs/ui-migration/audit-00-shell-shared.md`, and `docs/ui-migration/audit-01-finance.md`

This baseline establishes repeatable before/after functional, accounting, cross-module, data-preservation, and visual-isolation verification scenarios for the **Finance-only UI migration pilot**. Every statement strictly reflects verified source code, governance rules, and repository test files; **zero Flutter tests, APK builds, or physical-device checks were executed in this environment** (`flutter`, `dart`, and `adb` are not installed in this container).

---

## 1. Baseline Scope and Limitations

1. **Pilot Boundary:** Baseline covers the currently implemented Flutter Android Finance module (`flutter_app/lib/ui/screens/finance_view.dart`, `ui/screens/finance/`, `ui/widgets/finance/`, `domain/finance/`, `application/finance/`, `data/repositories/finance_repository.dart`, `services/export/finance_export_service.dart`, `services/sms/android_sms_inbox_service.dart`), its **8 cross-module touchpoints**, and **visual-isolation checks** confirming non-Finance screens (`Today`, `Tasks`, `Projects`, `Notes`, `Calendar`, `Daily Rhythm`, `QuickCaptureDialog`, `More`, `Backup`, `NotificationsSettings`) remain visually untouched.
2. **Governance & Maturity Accuracy (`PROJECT_CONSTITUTION.md` §3):**
   - `ADR-021` remains **`proposed`** (owner controls acceptance after post-pilot phone review).
   - **Recovery Stage 2.1** is **Implemented** and conditionally accepted; **Finance v7** is **Partially implemented**; **Stage 2.2 ETB currency isolation** is implemented in code and remains awaiting full CI verification & acceptance per `ADR-003`.
   - Stages `0.4`, `0.5`, and `5–8` remain **Deferred**; Stage `1` has **not** started.
3. **Database & Fixture Safety Rule:** Never create dummy transactions or run destructive experiments in a user's real production database. Execute automated scenarios against isolated in-memory/temp SQLite fixtures (`NativeDatabase.memory()` or disposable `AppDatabase` files), and execute manual phone baseline checks only in a clean app profile or after creating and verifying a `.daywell` (`format_version: 2`) backup.
4. **Tooling & Specification Limitations Identified in This Environment:**
   - Local container supports Node.js 22 governance tooling (`npm run lint`) only; `flutter`, `dart`, Java/Android SDK, and `adb` are absent.
   - No live runtime Flutter screenshots or baseline frame-timing/APK metrics are committed in the repository. Historical `/design_assets/07 · Finance/` PNGs are pre-Flutter prototype assets superseded at ADR-005 Level 1 > Level 3 and MUST NOT be treated as live baseline screenshots.
   - Original standalone prompt-pack specification text for Stage `0.6` is not committed inside the repo; this document executes the Stage `0.6` requirements in the current task prompt reconciled with `docs/ui-migration/finance-pilot-track.md`.

---

## 2. Scenario Inventory

All 20 scenarios reflect verified, implemented capabilities in `flutter_app/lib/`. Scenarios requiring Android OS hardware/platform services (`READ_SMS`, `RECEIVE_SMS`, WorkManager, `POST_NOTIFICATIONS`, Android share intents, real-device keyboard/back gestures, dark/light visual inspection) are flagged for physical-device verification.

| ID | Scenario Name | Primary Surface / Entry Point | Device Req. | Current Status |
| :--- | :--- | :--- | :---: | :--- |
| `FIN-BASE-01` | Onboarding Setup Wizard & Account Initialization | `FinanceSetupWizard` (`!isSetupCompleted`) | Recommended | `Implemented` |
| `FIN-BASE-02` | Finance Workspace Navigation, Drawer/Sidebar & `FinanceDestinationHistory` Back Unwinding | `FinanceView`, `FinanceWorkspaceNavPanel`, `FinanceWorkspaceContentHost` | **Yes** | `Implemented` |
| `FIN-BASE-03` | Overview Safe Harbor, Obligations & Planning Horizon | `FinanceOverviewTab` | Visual check | `Implemented` |
| `FIN-BASE-04` | Recording Expense, Income & Account Transfer (With Bank Fee) | `FinanceComposerSheet` | Recommended | `Implemented` |
| `FIN-BASE-05` | Recording & Inspecting Manual Split Expense & Child Portions | `FinanceComposerSheet` (`split`), `FinanceTransactionsTab`, `FinanceTransactionDetailSheet` | Recommended | `Implemented` |
| `FIN-BASE-06` | All Transactions Search, Filters, Unified Rows & Daily Finance Close | `FinanceTransactionsTab` (`all`), `DailyFinanceCloseCard` | Recommended | `Implemented` |
| `FIN-BASE-07` | Transaction Detail, Correct/Replace, Partial/Full Refund, Void & Restore | `FinanceTransactionDetailSheet`, `FinanceComposerSheet` (`editingEntry`) | Visual check | `Implemented` |
| `FIN-BASE-08` | People & Balances: Add Balance (Lend/Borrow & Mode B Opening Debt) & Fee Isolation | `PeopleBalancesWorkspace`, `PeopleBalancesSheets`, `PeopleBalancesCards` | Recommended | `Implemented` |
| `FIN-BASE-09` | People & Balances: Cash Settlement, Non-Cash Settlement, Assign Unassigned & Write-Off | `PeopleBalancesDetailSheet`, `PeopleBalancesSheets` | Recommended | `Implemented` |
| `FIN-BASE-10` | SMS Drafts & Inbox Scanner: Android Permissions, Paste Import & Transfer-Pair / Duplicate Guard | `FinanceSmsDraftsSheet` (`embedded` & modal) | **Yes** (inbox/perm) | `Implemented` |
| `FIN-BASE-11` | SMS Draft Approval: Splits, Lend/Borrow, Repayment/Collection & Jump to Posted Entry | `FinanceSmsDraftsSheet` -> `FinanceTransactionDetailSheet` | **Yes** (on-device SMS) | `Implemented` |
| `FIN-BASE-12` | Accounts CRUD, Opening Balance Revision & Legacy Non-ETB Read-Only Isolation | `FinanceAccountsTab`, `FinanceOverviewTab`, `FinanceTransactionsTab` (`legacyOnly`) | Visual check | `Partially implemented` *(Stage 2.2 ETB awaiting CI acceptance)* |
| `FIN-BASE-13` | Planning Hub: Monthly Budgets, Commitments/Bills, Recurring Rules & Savings Goals | `FinancePlanTab` | Recommended | `Implemented` |
| `FIN-BASE-14` | Reports, Balance Check Reconciliation, Categories & Audit Exports | `FinanceReportsTab`, `FinanceMoreTab` (`categoriesOnly`, `balanceCheckOnly`, `all`) | **Yes** (share sheet) | `Implemented` |
| `FIN-BASE-15` | Today/Dashboard -> Finance Commitments, Finance Overview & Detail Sheet Return | `DashboardView` (`DashboardFinanceSection`) -> `FinanceTransactionDetailSheet` | **Yes** | `Implemented` |
| `FIN-BASE-16` | Quick Capture -> Direct Expense & `Open in Composer` Hand-Off | `QuickCaptureDialog` -> `MainDaywellScreen` -> `FinanceComposerSheet` | **Yes** | `Implemented` |
| `FIN-BASE-17` | More & Notifications Deep Links (`Voided Finance Entries`, `Finance & SMS settings`, Reminders) | `MoreView`, `NotificationsSettingsScreen` -> `MainDaywellScreen` -> `FinanceView` | **Yes** | `Implemented` |
| `FIN-BASE-18` | Offline Backup, `.daywell` v2 Restore, Database Epoch Rebind & Global Search Read Integrity | `BackupView`, `SearchRepository` | Recommended | `Implemented` |
| `FIN-BASE-19` | Adaptive Widths (`<900dp` Phone vs `>=900dp` Wide), Light/Dark Theme & Accessibility | `FinanceView`, `PeopleBalancesWorkspace`, all modals | **Yes** | `Implemented` |
| `FIN-BASE-20` | Cross-Module Visual Isolation & Non-Finance Shell Regression | `DaywellAdaptiveScaffold`, non-Finance tabs, `MoreView`, `BackupView` | **Yes** | `Implemented` *(pilot safeguard)* |

---

## 3. Detailed Scenario Steps and Expected Outcomes

### `FIN-BASE-01` — Onboarding Setup Wizard & Account Initialization
- **Starting Screen:** `Finance` tab when `financeState.isSetupCompleted == false` (`FinanceView` renders `FinanceSetupWizard`).
- **Preconditions:** Fresh database or setup reset; zero user accounts configured.
- **User Actions:**
  1. Verify onboarding step indicator (`Step 1 of 3` / `Onboarding Progress`) and `"Skip Setup"` action.
  2. Add an Everyday Cash/Bank ETB account (`Account Name`, `Account Kind`, `Initial Balance (ETB, optional)` e.g. `2500.00`) via `Add Account`, plus optionally a `Protected Vaults` account (`500.00`).
  3. Advance via `Continue`, review `Check Setup Details`, and tap `Initialize Ledger` (or alternatively test `Skip Setup`).
- **Expected Visible Result:** Setup completes cleanly, `FinanceView` unlocks the workspace header (`Overview` + `+ Record`), and Everyday Cash reflects `2,500.00 ETB` separately from Protected Vault Savings (`500.00 ETB`).
- **Navigation & Return Behavior:** Tapping `Back` inside `FinanceSetupWizard` (`handleBackStep`) steps backward through wizard steps before returning to root shell navigation. After completion, `Overview` is the active destination.
- **Accounting & Data Invariants:** Opening balances create balanced `EntryType.openingBalance` entries paired against `SystemControlAccounts.openingEquity` (`sys-opening-equity`), never fabricating income. Strict ETB-only validation rejects non-ETB currencies on new setup accounts.
- **Automated Tests:** `finance_controller_test.dart` (Test 1), `stage_f11c_finance_workspace_shell_test.dart` (Test 9), `app_back_navigation_test.dart`.
- **Physical-Device Verification:** Recommended (keyboard IME + scroll fit on `<400dp` phone).

### `FIN-BASE-02` — Finance Workspace Navigation, Drawer/Sidebar & Back Unwinding
- **Starting Screen:** `FinanceView` (`Overview`, `isSetupCompleted == true`).
- **Preconditions:** Setup completed; at least 1 active ETB account and 1 pending SMS draft / legacy non-ETB record (optional for conditional badges/items).
- **User Actions:**
  1. On phone (`<900dp`), tap the top-left menu icon (`FinanceView.navToggleButtonKey`, `'finance_nav_toggle_btn'`) to open Material `Drawer` hosting `FinanceWorkspaceNavPanel`. Verify visible sections across the 6 `FinanceNavGroup`s and 15 visible destinations (or 14 when no legacy non-ETB records exist, hiding `legacyArchive`).
  2. Select `All Transactions` -> `Budgets` -> `People & Balances` -> `Reports & Statements` -> `SMS Drafts`.
  3. Press Android system Back repeatedly.
  4. Repeat at wide viewport (`>=900dp`, `SharedDesignTokens.breakpointExpanded`), toggling collapse/expand on `finance_nav_toggle_btn`.
- **Expected Visible Result:** On phone, selecting a destination closes the drawer automatically and updates the AppBar title (`All Transactions`, `Budgets`, `People & Balances`, `Reports & Statements`, `SMS Drafts`); pending counts render as badges on `SMS Drafts` and `Bills & Commitments`. On wide screens, `260dp` persistent sidebar toggles smoothly without modal drawer.
- **Navigation & Return Behavior:** Priority back order (`FinanceView._handleModuleBack`): open `Drawer` closes first -> `PeopleBalancesWorkspace` person detail unwinds -> `FinanceDestinationHistory.pop()` unwinds visited Finance destinations without back-loops -> reaching root `Overview` delegates to `DaywellShellController` (previous primary tab or exit at Today).
- **Accounting & Data Invariants:** Pure navigation is strictly read-only (`0` SQLite ledger/table writes).
- **Automated Tests:** `stage_f2_workspace_nav_primitives_test.dart`, `stage_f4_finance_navigation_test.dart`, `stage_f5_finance_workspace_nav_panel_test.dart`, `stage_f11b_finance_workspace_content_host_test.dart`, `stage_f11c_finance_workspace_shell_test.dart`, `app_back_navigation_test.dart`.
- **Physical-Device Verification:** **Required** (Android edge-swipe / gesture back inside Material `Drawer` and multi-step `FinanceDestinationHistory`).

### `FIN-BASE-03` — Overview Safe Harbor, Obligations & Planning Horizon
- **Starting Screen:** `FinanceOverviewTab` (`Overview`).
- **Preconditions:** Seeded ETB checking/cash accounts, vault account, unpaid commitment due before planning end, virtual savings allocation, and receivable/payable debts.
- **User Actions:**
  1. Inspect top Safe Harbor card (`Available to Spend`), `Net Worth`, `Vault Savings`, `Owed to You`, and shortfall/legacy/SMS alert banners if triggered.
  2. Tap `Breakdown` to open the Safe Harbor explainer modal sheet; inspect rows (`Everyday Cash`, `+ Prepaid Card Credit`, `− Short-Term Credit Card Owed`, `− Due Payables`, `− Due Bills & Commitments`, `− Virtual Savings Reserves`) and tap `Close`.
  3. Change the Safe Harbor horizon via date picker (`pickCalendarDate`) and tap `Reset Month`.
  4. Verify quick actions (`Expense`, `Income`, `Transfer`, `Split Expense`, `Lend`, `Borrow`), `This Month` P&L snapshot + `Full Report`, `Accounts` preview + `Manage`, and `Recent Entries` rows.
- **Expected Visible Result:** All figures format cleanly in ETB with 2 decimals (`1 ETB = 100 cents`). Exceeding cash triggers `Upcoming Obligations Exceed Cash` warning tone. Quick action buttons launch `FinanceComposerSheet` pre-selected to the matching `FinanceComposerMode`.
- **Navigation & Return Behavior:** Breakdown modal closes cleanly via `Close` or Back to `Overview` without altering tab selection; `Full Report` / `Manage` switch `FinanceDestination`.
- **Accounting & Data Invariants:** Safe Harbor matches `DoubleEntryEngine.calculateAvailableToSpendBreakdown` exactly; vault savings and receivables are excluded from inflating `Available to Spend`; non-ETB accounts stay excluded in Read-Only archive block.
- **Automated Tests:** `double_entry_finance_test.dart` (Tests 14–15), `finance_controller_test.dart` (Test 4), `finance_stage_f4_test.dart`, `finance_stage3_etb_only_cleanup_test.dart`.
- **Physical-Device Verification:** Visual & contrast check (light/dark) required on real phone.

### `FIN-BASE-04` — Recording Expense, Income & Account Transfer (With Bank Fee)
- **Starting Screen:** `FinanceView` top bar `+ Record` (`FinanceView.recordButtonKey`) or `FinanceOverviewTab` quick actions.
- **Preconditions:** At least 2 active spendable ETB accounts (e.g., `CBE Bank`, `Cash Wallet`) and active expense/income categories.
- **User Actions:**
  1. Tap `+ Record` -> verify `FinanceComposerSheet` opens (`DraggableScrollableSheet`) with mode `ChoiceChip`s (`Expense`, `Income`, `Transfer`, `Split`, `Lend`, `Borrow`).
  2. Record an **Expense** (`450.00` ETB) with optional bank fee (`5.00` ETB) + Fee Category, toggle `Separate Movement Date` off/on to verify dual-date fields (`Occurrence Date` vs `Cash Movement Date`), enter Description (`"Team lunch"`), and save.
  3. Record an **Income** (`15000.00` ETB) into `CBE Bank`.
  4. Record an **Account Transfer** (`1000.00` ETB from `CBE Bank` to `Cash Wallet`) with `1.00` ETB `Bank / Service Fee` and save.
  5. Test dirty-form guard: type `"99"` into Amount, press system Back or drag down -> verify `DaywellUnsavedChangesDialog` prompts Save / Discard / Keep Editing.
- **Expected Visible Result:** Modal closes cleanly after each save; account balances, `This Month` totals, and `All Transactions` list update atomically (`CBE` decreases by transfer + fee, `Cash Wallet` increases by principal `1,000.00`, transfer principal creates zero Income/Expense, only the `1.00` fee affects Expenses).
- **Navigation & Return Behavior:** Submitting pops the `showModalBottomSheet` back to the invoking screen; discarding dirty changes via dialog returns without inserting ledger rows.
- **Accounting & Data Invariants:** Balanced postings ($\sum \text{Debits} == \sum \text{Credits}$); integer cents; dual-write `transactions_table` mirror stays synced; non-ETB and archived accounts are excluded from dropdowns (`No Eligible Active ETB Accounts Available` shown if none exist).
- **Automated Tests:** `finance_stage_f3_composer_test.dart`, `finance_stage1_transfer_and_expense_fees_test.dart`, `finance_stage2_remove_transaction_note_test.dart`, `double_entry_finance_test.dart` (Tests 3, 4, 18).
- **Physical-Device Verification:** Recommended (scrolling long composer sheet above soft keyboard on compact phone).

### `FIN-BASE-05` — Recording & Inspecting Manual Split Expense & Child Portions
- **Starting Screen:** `FinanceComposerSheet` (`Split` mode) or `FinanceOverviewTab` -> `Split Expense`.
- **Preconditions:** Active spendable ETB account and at least 1 counterparty `PartyModel` (or use inline `+ New Person`).
- **User Actions:**
  1. Select `Split` mode in `FinanceComposerSheet`.
  2. Enter total paid `1000.00` ETB, `Their Share / Receivable (ETB)` = `600.00` ETB (leaving Your Share = `400.00` ETB), optionally add `Bank / Service Fee` = `2.00` ETB, choose/create counterparty (or leave unassigned if allowed by dialog) + optional Due Date, enter `"Group dinner"`, and save.
  3. Navigate to `All Transactions`, search `"Group dinner"`, and observe parent/portion rows (`Manual Split Allocation`).
  4. Tap the personal expense portion card -> `FinanceTransactionDetailSheet` opens -> tap the sibling receivable portion (`View` / sibling chip) -> tap `Back to Parent Transaction` -> tap `Close portion detail` / Back.
- **Expected Visible Result:** Personal expense reflects `400.00` ETB (+ user bank fee `2.00` ETB if entered), while counterparty receivable debt is strictly `600.00` ETB (never `602.00` ETB). Sibling switching and `Back to Parent Transaction` render live status badges cleanly.
- **Navigation & Return Behavior:** Tapping portions navigates smoothly inside the detail sheet / child sheet and returns cleanly via `Close portion detail` or system Back with zero state loss.
- **Accounting & Data Invariants:** Single balanced multi-leg `JournalEntry` + linked `DebtModel` (`status: open`, `currencyCode: 'ETB'`). Fee leg stays isolated on user expense only.
- **Automated Tests:** `double_entry_finance_test.dart` (Test 10), `stage2b_unified_transaction_presenter_test.dart` (Test 6), `stage2e2_manual_split_portion_inspection_test.dart`, `stage3b3_split_portions_test.dart` (Tests 1–2).
- **Physical-Device Verification:** Recommended.

### `FIN-BASE-06` — All Transactions Search, Filters, Unified Rows & Daily Finance Close
- **Starting Screen:** `FinanceTransactionsTab` (`All Transactions`).
- **Preconditions:** Mix of active expenses, income, transfers, split portions, voided entry, pending SMS draft(s), and `DailyRhythmController` bound.
- **User Actions:**
  1. Inspect `DailyFinanceCloseCard` at the top (`Daily Finance review`), confirm close for today, then record a new same-day entry and verify status updates to `Needs Reconfirmation`.
  2. Verify `Pending SMS Review (N)` collapsible/summary card appears when pending drafts exist (`Not in ledger balances · Review before posting`); tap a pending draft or `Open SMS Drafts`.
  3. Exercise `DaywellSearchFilterBar` text search, filter chips (`All`, `Expenses`, `Income`, `Transfers`, `Loans & Debts`, `Refunds`, `Manual Splits`), and account filter dropdown.
  4. Switch via sidebar to `Voided Entries` (`voidedOnly`) and confirm independent filter state (`isolateFilterState: true`) does not clobber `All Transactions` search query.
- **Expected Visible Result:** Active rows show accurate signed amounts (`FinanceAmountText`), badges (`Edited`, `Refund`, `Partial Refund`, `Refunded`, `Pending`), and `>=48dp` touch targets. Voided entries never appear in `All Transactions` (`Voided Entries` lists them separately).
- **Navigation & Return Behavior:** Tapping `Pending SMS Review` draft jumps to `SMS Drafts` inspecting that draft, and system Back returns directly to `All Transactions`.
- **Accounting & Data Invariants:** Pending SMS drafts are clearly labeled outside ledger totals; voided entries stay excluded from account/period math; Daily Finance Close invalidates to `needs_reconfirmation` on same-day add/correct/void/restore.
- **Automated Tests:** `stage_f7b_finance_transactions_view_mode_test.dart`, `stage2c_unified_transaction_ui_test.dart`, `stage3b2_sms_draft_transactions_test.dart` (Test 3), `stage3b3_split_portions_test.dart`, `stagec_daily_rhythm_workflows_test.dart`.
- **Physical-Device Verification:** Recommended (scrolling performance on populated ledger list).

### `FIN-BASE-07` — Transaction Detail, Correct/Replace, Refund, Void & Restore
- **Starting Screen:** Any `UnifiedTransactionViewModel` row in `All Transactions`, `Accounts`, or `Voided Entries`.
- **Preconditions:** Active ETB expense (e.g. `500.00` ETB) and a voided ETB entry.
- **User Actions:**
  1. Tap the active expense to open `FinanceTransactionDetailSheet`. Inspect Sections A–E (signed amount, category, account movement, description, accounting lines).
  2. Tap `Refund Expense` -> enter partial refund `200.00` ETB -> `Record Expense Refund`. Verify entry now shows `Partial Refund` badge and refund history section (`200.00` refunded, `300.00` net).
  3. Tap `Correct / Edit` on an eligible entry -> `FinanceComposerSheet` opens in edit mode with mandatory `Correction Reason` -> save replacement -> verify original shows `Superseded` / replacement shows `Edited` & correction lineage.
  4. Tap `Void Entry` -> enter `Void Reason` in `AlertDialog` -> tap `Void`.
  5. Open the entry in `Voided Entries` -> tap `Restore Entry` to unvoid (for eligible ETB active-chain entry).
- **Expected Visible Result:** Every lifecycle transition (`Active` -> `Edited`/`Superseded` / `Partial Refund` / `Voided` -> `Restored`) updates detail sheets, account balances, and lists immediately without ghost duplicates. Debt-linked/complex entries display `Direct Correction Unavailable` guidance cleanly instead of silently mutating debt links.
- **Navigation & Return Behavior:** Sheet actions pop sub-sheets/dialogs smoothly (`FinanceModalDisposeScope` prevents controller disposal crashes); `Close` or Back dismisses to the calling list.
- **Accounting & Data Invariants:** Void/supersede chain is strictly append/flag-only (never deletes audit history); `unvoidJournalEntry` rejects excluded non-ETB or legacy offset entries; partial refunds credit destination account without over-refunding.
- **Automated Tests:** `stage2c_unified_transaction_ui_test.dart`, `finance_repository_test.dart` (Tests 3, 8), `finance_stage_f3_composer_test.dart`, `stage2b_unified_transaction_presenter_test.dart`.
- **Physical-Device Verification:** Visual check required across detail sections and dialogs.

### `FIN-BASE-08` — People & Balances: Add Balance (Lend/Borrow & Mode B Opening Debt) & Fee Isolation
- **Starting Screen:** `People & Balances` (`FinanceDestination.debtsParties` -> `PeopleBalancesWorkspace`).
- **Preconditions:** Active spendable ETB account; existing or new `PartyModel` (`person` / `organization`).
- **User Actions:**
  1. Inspect `Overview` KPI cards (`pb_overview_owed_to_me_card`, `pb_overview_i_owe_card`, `pb_overview_net_position_card`).
  2. Tap `New Person` (`pb_new_person_btn`) -> create `"Sara Tadesse"` (test duplicate-name warning if creating same name again).
  3. Tap `Add Balance` (`pb_add_balance_btn`) -> **Mode A (Money moved now / Lend)**: `1,000.00` ETB principal + `2.50` ETB `Optional Transaction Fee (ETB)` + Fee Category -> submit (`pb_add_balance_submit_btn`).
  4. Tap `Add Balance` -> **Mode B (Existing balance before / Borrow)**: `500.00` ETB -> submit.
- **Expected Visible Result:** Gross `Owed to Me` = `1,000.00 ETB` (strictly excluding `2.50` bank fee), gross `I Owe` = `500.00 ETB`, Net Position = `+500.00 ETB`. Bank cash decreased by `1,002.50` ETB for Mode A, and changed by `0.00` ETB for Mode B opening debt.
- **Navigation & Return Behavior:** Modal sheets pop back cleanly to `PeopleBalancesWorkspace`; `pb_*` ValueKeys resolve consistently.
- **Accounting & Data Invariants:** User transaction fees never inflate `DebtModel.originalAmountCents` or `outstandingCents`. Mode B opening debt pairs debt control against `sys-opening-equity` with zero P&L or cash movement.
- **Automated Tests:** `stage_p2_people_balances_hardening_test.dart`, `stage_p3_people_balances_schema_v18_test.dart`, `stage_p4_people_balances_engine_test.dart`, `stage_p5_people_balances_ui_test.dart` (Tests 1, 3, 4).
- **Physical-Device Verification:** Recommended.

### `FIN-BASE-09` — People & Balances: Settlements, Assign Unassigned & Write-Off
- **Starting Screen:** `PeopleBalancesWorkspace` -> `People` (`pb_person_tile_<id>`) -> `PeopleBalancesDetailSheet`.
- **Preconditions:** Active ETB receivable (`1,000.00`), payable (`500.00`), and 1 unassigned split receivable (`pb_overview_unassigned_card`).
- **User Actions:**
  1. Open `"Sara Tadesse"` -> open receivable card -> tap `Cash Settle` -> tap `50%` quick chip (`500.00`) + optional `Optional Interest (ETB)` = `25.00` + optional bank fee `1.00` -> `Record Cash Settlement`. Verify remaining balance = `500.00` ETB and interest/fee stay separate from principal reduction.
  2. Open another open balance -> tap `Non-Cash Settle` (`pb_non_cash_note_field`) -> enter settlement amount & note -> `Record Non-Cash Settlement`.
  3. Tap `Void Settlement` on a settlement row in `Settlement & Repayment History` -> verify outstanding balance restores accurately. Tap `Inspect transaction` (`pb_settlement_row_*` / `pb_origin_entry_*`) -> inspect inside `FinanceTransactionDetailSheet` -> return.
  4. Tap `Edit Info` (`pb_edit_debt_desc_field`) -> save description. Tap `Write Off` -> enter reason -> confirm.
  5. Open `Unassigned` section -> tap `Assign Person` -> link to existing or new person (`pb_assign_submit_btn`).
- **Expected Visible Result:** All settlement, void, write-off, and assignment operations reflect live in Person Detail, KPI totals, and unified transaction history without creating duplicate ledger entries on party assignment.
- **Navigation & Return Behavior:** On `<900dp` phone, `pb_person_back_btn` or system Back returns from Person Detail to People list before exiting `PeopleBalancesWorkspace`; `FinanceTransactionDetailSheet` closes directly back into `PeopleBalancesDetailSheet` preserving person scroll context.
- **Accounting & Data Invariants:** Partial/full settlements preserve strict principal vs interest vs user-fee separation; voiding restores outstanding debt atomically; `assignDebtParty` updates metadata without duplicate accounting postings; Historical NULL/non-ETB debts stay read-only.
- **Automated Tests:** `stage_p4_people_balances_engine_test.dart`, `stage_p5_people_balances_ui_test.dart` (Tests 2, 5, 6, 7), `stage2d5_people_balances_navigation_test.dart`.
- **Physical-Device Verification:** Recommended (`<900dp` master-detail Back vs `>=900dp` 2-pane split).

### `FIN-BASE-10` — SMS Drafts & Inbox Scanner: Permissions, Paste Import & Duplicate Guard
- **Starting Screen:** `SMS Drafts` (`FinanceDestination.smsDrafts` or modal `FinanceSmsDraftsSheet.show`).
- **Preconditions:** On device/test harness with Android SMS service or mock SMS payloads (`CBE`, `Telebirr`, `BOA`).
- **User Actions:**
  1. Expand `Scan & Paste` / `_buildAndroidInboxScanCard`: test `Allow SMS Inbox Reading`, `Daily background scan (~24h)` switch, `Allow Immediate Incoming SMS` permission, and `Sender Aliases` (`Save Alias` / remove alias). *(On real device without SMS permission, test `Open App Settings` denial flow.)*
  2. Paste a batch of sample strings (valid CBE outgoing with `0.50 + 0.08 + 0.03` fee breakdown, Telebirr payment, BOA notice, and an OTP/failed transaction notice) -> `Import as Drafts`.
  3. Paste an already-imported message -> verify deduplication rejects duplicate draft.
  4. Import two opposite-direction equal-amount SMS (e.g., outgoing `CBE` + incoming `Telebirr`) -> verify matched transfer pair card (`Approve Transfer` / `Ignore alert` / `Ignore both`) or `Confirm possible duplicate` warning surfaces cleanly.
  5. Tap `Ignore` then `Undo` / `Restore to Inbox`.
- **Expected Visible Result:** Valid drafts queue under `Needs Review` (`status: needs_review`); OTP/failed notices are ignored (`0` ledger impact); deduplication prevents duplicates; ignore/restore moves drafts smoothly without changing any account balance.
- **Navigation & Return Behavior:** Embedded mode returns via Finance back history; modal `FinanceSmsDraftsSheet.show` closes via `Close SMS drafts` or Back to caller.
- **Accounting & Data Invariants:** **Zero auto-posting** before explicit user approval; SHA-256 fingerprint dedup; per-message checkpoint rollback on DB errors; `device_sms_*` settings keys remain excluded from `.daywell` backups.
- **Automated Tests:** `stage5_finance_sms_test.dart`, `stage6_android_sms_inbox_test.dart`, `stage3b2_sms_draft_transactions_test.dart`, `stage_f10b_finance_sms_drafts_mode_test.dart`.
- **Physical-Device Verification:** **Required** (`READ_SMS` / `RECEIVE_SMS` Android permission dialogs, real inbox scan, background WorkManager toggle, live incoming SMS broadcast).

### `FIN-BASE-11` — SMS Draft Approval: Splits, Lend/Borrow, Repayment/Collection & Entry Jump
- **Starting Screen:** `FinanceSmsDraftsSheet` (`Needs Review` tab).
- **Preconditions:** Imported pending CBE/Telebirr/BOA drafts, active ETB accounts, and counterparties/debts.
- **User Actions:**
  1. On a Telebirr expense draft (`200.00 ETB + 1.00 ETB fee`), tap `Edit` -> switch classification/type -> enable split (`+ Add portion`): `120.00 ETB` `personalExpense` (with fee assigned) + `80.00 ETB` `receivable` (assigned or unassigned) -> verify `Save` preserves local buffered edits across rebuilds -> tap `Save & Approve`.
  2. On an outgoing draft, switch classification chip to `Lend Money`, use `+ New person` inline (`_InlineNewPartyDialog`), and approve; on an incoming draft, switch to `Borrow Money` or `Collect Repayment` (select open receivable debt, test overpayment block if principal exceeds debt balance).
  3. Switch to `Approved` tab, open Draft Detail (`_openDraftDetail`), and tap `Open Transaction` (or portion tile) to jump to `FinanceTransactionDetailSheet` -> tap `Close`.
  4. Verify `Open SMS Draft` inside `FinanceTransactionDetailSheet` navigates back to the source SMS draft.
- **Expected Visible Result:** Approving creates exact balanced double-entry entries (`allApprovedEntryIds` tracked cleanly even across split portions and superseded replacements), updates `Approved` tab, increments balances, and excludes fees from receivables/payables.
- **Navigation & Return Behavior:** Jumping between SMS Draft -> `FinanceTransactionDetailSheet` -> `Close` returns cleanly to SMS `Approved` tab without dropping navigation history.
- **Accounting & Data Invariants:** Direction-scoped classifications (`lend`/`repayDebt` on outgoing only; `borrow`/`collectDebt` on incoming only); explicit account & debt validation before approval; user fees isolated from debt principal; `schemaVersion => 18` compatibility preserved.
- **Automated Tests:** `finance_sms_split_test.dart`, `stage2d4_sms_approved_navigation_test.dart`, `stage3b3_split_portions_test.dart`, `stage3b4a_sms_lending_borrowing_test.dart`, `stage3b4b_sms_debt_repayment_collection_test.dart`.
- **Physical-Device Verification:** **Required** on real incoming bank/mobile-money SMS samples.

### `FIN-BASE-12` — Accounts CRUD, Opening Balance Revision & Legacy Non-ETB Isolation
- **Starting Screen:** `Accounts` (`FinanceAccountsTab`).
- **Preconditions:** Active ETB accounts (Everyday, Vault, Credit Card), optionally 1 archived or historical non-ETB (`USD`) account in test DB.
- **User Actions:**
  1. Tap `+ Add Account` -> create a new ETB account (`"Awash Checking"`, `2000.00 ETB`) -> verify non-ETB currencies cannot be created.
  2. Open an existing account card -> inspect `Account Details` sheet (`SMS Balance Check`, recent transactions tapping into `FinanceTransactionDetailSheet`, `Edit Account`, `Starting Balance History`, `Adjust Starting Balance`).
  3. Tap `Adjust Starting Balance` -> revise opening balance + `Reason for Adjustment` -> `Confirm Starting Balance Adjustment` -> verify `:rev:n` entry added to `Starting Balance History` and no fake income created.
  4. Attempt to delete an account with ledger entries (verify safe block / `Archive` option), and delete an unused account (`Delete Account?`).
  5. Verify `Legacy Non-ETB Archive (Read-Only)` / `Legacy Archive` (`legacyOnly`) displays historical foreign accounts/entries read-only without edit/unvoid/delete contamination of ETB Safe Harbor totals.
- **Expected Visible Result:** All account balances update accurately from active double-entry postings (`Excluded from ETB totals` clear on non-ETB). Sheet colors stay readable (note Stage 1 audit finding: `finance_accounts_tab.dart:592, 1027, 1278` currently bypass `ctx.daywellColors`).
- **Navigation & Return Behavior:** All 3 bottom sheets (`Details`, `Edit`, `Revise Opening Balance`) pop cleanly back to `Accounts`; dirty guard triggers on `_AccountFormSheet`.
- **Accounting & Data Invariants:** System control accounts never appear in user lists; starting balance revisions pair with `sys-opening-equity`; deleted-guard blocks referenced accounts; legacy non-ETB accounts stay strictly read-only.
- **Automated Tests:** `finance_repository_test.dart` (Test 7–8), `finance_controller_test.dart` (Test 2, 5), `finance_stage3_etb_only_cleanup_test.dart`, `stage2d3_dashboard_account_navigation_test.dart` (Test 5), `stage_f7b_finance_transactions_view_mode_test.dart`.
- **Physical-Device Verification:** Visual check (light/dark modal contrast).

### `FIN-BASE-13` — Planning Hub: Budgets, Commitments/Bills, Recurring Rules & Savings Goals
- **Starting Screen:** `Budgets`, `Bills & Commitments`, `Recurring Rules`, and `Savings Goals` destinations (`FinancePlanTab`).
- **Preconditions:** Active ETB accounts, expense categories, at least 1 upcoming commitment, 1 legacy unverified paid commitment (optional), 1 due recurring rule, and 1 vault account.
- **User Actions:**
  1. **Budgets:** Create/edit a category budget (`Monthly Limit (ETB)`, toggle `Enable Rollover`) -> verify progress bar `% used` updates immediately against active month expenses; test `PopScope` dirty prompt on Budgets & Commitments forms.
  2. **Commitments & Bills:** Create an outflow bill (`Link ETB Account`) -> settle partial then full (`Record Commitment Settlement` / mark paid) -> verify Safe Harbor drops paid portion without double counting. If legacy unverified paid exists, test verify-as-paid/unpaid flow.
  3. **Recurring Rules:** Create a monthly recurring rule (`Auto-Post Directly to Ledger` off vs on) -> test `Pause`, `Resume`, `Skip`, and `Process Due Schedules` -> verify deterministic Gregorian month clamping (`Jan 31` -> `Feb 28/29`) and idempotency on repeat runs.
  4. **Savings Goals:** Create 1 virtual goal (`Virtual Reservation`) + 1 vault-backed goal (`Vault Savings`), tap `Fund / Withdraw` -> verify vault-backed funding posts an `Account Transfer` (increasing vault balance) while virtual reservation lowers `Available to Spend` without altering bank balances.
- **Expected Visible Result:** All 4 planning sections preserve separate deep-link entry (`initialSection`), enforce ETB-only linked accounts, and avoid double-counting between paid commitments and recorded expenses.
- **Navigation & Return Behavior:** All 6 sheets and confirmation dialogs dismiss cleanly to the active Plan section; note currently Recurring & Savings Goal sheets lack `PopScope` dirty prompts (`audit-01` §5.2).
- **Accounting & Data Invariants:** Unique `(month, category)` per budget; integer cents; Safe Harbor subtracts only remaining unpaid due commitments and non-vault virtual reserves; `releaseAndArchiveSavingsGoal` updates status safely.
- **Automated Tests:** `stage_f6_finance_plan_initial_section_test.dart`, `finance_repository_test.dart` (Tests 4–6), `finance_controller_test.dart` (Tests 2, 5), `recurring_engine` covered via controller/repo tests, `finance_stage_f4_test.dart`.
- **Physical-Device Verification:** Recommended.

### `FIN-BASE-14` — Reports, Balance Check Reconciliation, Categories & Audit Exports
- **Starting Screen:** `Reports & Statements`, `Audit & Exports`, `Balance Check`, and `Categories` destinations.
- **Preconditions:** Seeded ETB income, expenses across categories, transfers, vault transfers, debts, and budgets.
- **User Actions:**
  1. In `Reports & Statements`, switch Gregorian period presets (`This Month`, `Last Month`, `Last 30 Days`, `This Quarter`, `Last Quarter`, `Year to Date`, `All Time`, custom dates) -> verify `Income Received`, `Total Expenses`, `Net Result`, `Cash Flow` vs `P&L` (`Earned Income` / `Incurred Expense` / `Net Savings`), `Category Rollup`, `Account Balances`, `Savings Vaults & Goals`, `Monthly Budget Progress`, and `Aligned Balance Sheet`.
  2. In `Audit & Exports`, tap `Refresh Audit` (double-entry & debt control balance check), `Export Finance-Only JSON`, `Analytical SQLite (.sql)`, and individual CSV buttons (`Accounts CSV`, `Journal Entries CSV`, `Debts CSV`, etc.) -> verify `Copy` and `Share` dialogs.
  3. In `Balance Check` (`FinanceMoreTab.balanceCheckOnly`), compare `SMS − Recorded` balance discrepancies (`Matched` vs `Differs`) and test `Add Missing Transaction` / `Open Accounts` shortcuts.
  4. In `Categories` (`FinanceMoreTab.categoriesOnly`), `+ Add Category`, edit, archive, and attempt to delete a referenced category (verify protection).
  5. Test `FinanceMoreTab` legacy `all` (`FinanceDestination.legacyMore`) fallback actions (`Re-open Account Setup?`).
- **Expected Visible Result:** Reports never freeze UI thread, deltas handle zero-prior-period cases safely (`calculateSafePercentageChange`), CSVs include UTF-8 BOM, and category delete guards protect ledger integrity.
- **Navigation & Return Behavior:** Export preview dialogs (`Copy`, `Share`, `Close`) pop cleanly back to `Audit & Exports`.
- **Accounting & Data Invariants:** Transfers excluded from Income/Expense reports; Balance Sheet assets − liabilities aligns with net worth; Finance-only JSON export preserves round-trip compatibility (`ADR-007`) and excludes private SMS scan checkpoints/notified-marker keys.
- **Automated Tests:** `stage_f8b_finance_reports_view_mode_test.dart`, `stage_f9b_finance_balance_check_mode_test.dart`, `stage_f9c_finance_categories_mode_test.dart`, `finance_stage3_legacy_backup_restore_test.dart`, `stage_p3_people_balances_schema_v18_test.dart` (export test).
- **Physical-Device Verification:** **Required** (`share_plus` Android Share Sheet export handoff for CSV/JSON/SQL).

### `FIN-BASE-15` — Today/Dashboard -> Finance Commitments, Overview & Detail Sheet Return
- **Starting Screen:** `Today` (`DashboardView`) tab in `MainDaywellScreen`.
- **Preconditions:** Seeded ETB accounts, pending commitment, and 2+ active recent ETB ledger entries (`JournalEntryModel` + optionally matched `TransactionModel` fallback).
- **User Actions:**
  1. Verify `DashboardCommitmentsMetricTile` (`Commitments` count + subtitle) and `DashboardFinanceSection` (`Finance Overview` card, Safe Harbor KPI, planning period picker, up to 2 pending commitments, up to 2 recent activity rows with accurate `+`/`−` signs).
  2. Tap one of the recent transactions on `DashboardView` -> `MainDaywellScreen._openDashboardTransactionDetail` launches `FinanceTransactionDetailSheet.show` directly **over Today**.
  3. Inspect detail, tap `Close` (and repeat on the second item pressing Android system **Back**).
  4. Re-open detail on a debt-linked / SMS-linked entry and tap `Open in People & Balances` or `SMS Drafts` -> verify tab switches cleanly to `Finance` at the exact target party/debt/draft.
- **Expected Visible Result:** Tapping a transaction row opens `FinanceTransactionDetailSheet` immediately over `Today` without switching away from the `Today` bottom-bar tab or losing Dashboard scroll state; tapping `Close` or Back returns directly to `Today` (`_isDashboardTransactionDetailOpen` resets cleanly; stale inspect state does not replay on later tab switches). Non-matching legacy rows remain non-tappable.
- **Navigation & Return Behavior:** Must stay on `Today` across sheet open/close; deep action buttons (`Open in People & Balances` / `SMS Drafts`) switch to `DaywellTabId.finance` via `DaywellShellController`, and pressing Back inside Finance unwinds cleanly.
- **Accounting & Data Invariants:** Voided & adjustment entries are excluded from Dashboard recent preview; amounts & `+` signs align 1:1 with `UnifiedTransactionPresenter`.
- **Automated Tests:** `dashboard_view_test.dart`, `stage2d3_dashboard_account_navigation_test.dart`, `stage2e1_dashboard_return_navigation_test.dart`, `stage2d2_reusable_detail_navigation_test.dart`.
- **Physical-Device Verification:** **Required** (visual parity of Today's Dashboard cards + smooth modal overlay open/Back over Today).

### `FIN-BASE-16` — Quick Capture -> Direct Expense & `Open in Composer` Hand-Off
- **Starting Screen:** Any primary tab (`Today`, `Tasks`, `Calendar`, `Notes`, `Finance`) -> Quick Capture trigger (`Icons.flash_on_rounded`).
- **Preconditions:** Finance initialized with active ETB accounts; Quick Capture dialog open (`QuickCaptureDialog`).
- **User Actions:**
  1. Select `Expense` chip (`ChoiceChip('Expense')`), type `"Coffee 120 ETB"` (also test rejecting non-ETB input like `"Coffee 50 USD"` -> `"Daywell Finance supports ETB only..."`).
  2. Test quick `Capture` (records ETB expense via `AppStateManager.recordDirectExpense` & Inbox) -> confirm snackbar `"Captured into Inbox & Expense"`.
  3. Open Quick Capture again, type `"Groceries 450"`, choose `Expense`, and tap `Open in Composer` (`_openExpenseInFinanceComposer`).
- **Expected Visible Result:** `QuickCaptureDialog` closes, `MainDaywellScreen` switches `DaywellShellController` to `DaywellTabId.finance`, and `FinanceComposerSheet.show` opens prefilled with `Expense` mode, `"Groceries"`, and `"450.00"`. `QuickCaptureDialog` itself keeps its unchanged pre-pilot appearance.
- **Navigation & Return Behavior:** Cancelling or saving `FinanceComposerSheet` returns to `Finance` tab cleanly; dirty edits trigger `DaywellUnsavedChangesDialog`.
- **Accounting & Data Invariants:** Quick Capture non-ETB rejection prevents USD/foreign expense recording; `recordDirectExpense` posts balanced double-entry ledger rows in ETB cents.
- **Automated Tests:** `app_back_navigation_test.dart`, `daywell_shared_patterns_test.dart`, `finance_controller_test.dart` (ETB validation), `MainDaywellScreen._openExpenseInFinanceComposer` (runtime inspected at `main.dart:560–581` — **no dedicated widget test covering `Open in Composer` callback wiring** -> see Section 11).
- **Physical-Device Verification:** **Required** (also test Android text-share intent into Quick Capture -> `Open in Composer`).

### `FIN-BASE-17` — More & Notifications Deep Links
- **Starting Screen:** `MoreView` (via top-right `Icons.tune_rounded` button) and Android Notification shade / `NotificationsSettingsScreen`.
- **Preconditions:** At least 1 voided Finance entry, 1 pending SMS draft, and notification permissions granted (on device).
- **User Actions:**
  1. Open `MoreView` -> verify Finance voided count subtitle (`"<N> voided entry/entries"`).
  2. Tap `Voided Finance Entries` (`onOpenVoidedFinance` -> `main.dart:842`) -> verify shell switches to `Finance` -> `Voided Entries`. Return to `MoreView`.
  3. Tap `Finance & SMS settings` (`onOpenFinancePreferences` -> `main.dart:852`, `tabIndex: 4`) -> verify shell opens `Finance` -> `FinanceMoreTab(viewMode: FinanceMoreViewMode.all)`.
  4. Dispatch/tap a Finance notification (`payload` for `NotificationCategory.finance` `daily_close` or `NotificationCategory.smsDrafts`) -> verify `MainDaywellScreen._drainPendingNotificationTapRoute` opens `Finance` at `All Transactions` or `SMS Drafts`.
- **Expected Visible Result:** All deep links open the exact target Finance destination cleanly without crashing or leaving stale nonces on subsequent tab switches. `MoreView` visuals remain completely unchanged.
- **Navigation & Return Behavior:** Pressing Back from a deep-linked Finance destination respects `FinanceDestinationHistory` / `DaywellShellController`.
- **Accounting & Data Invariants:** Notification tap routing and `MoreView` counts are strictly read-only; notification payloads never expose sensitive SMS balances/PII (`stage_n3`).
- **Automated Tests:** `stage_n3_finance_and_sms_notifications_test.dart`, `stage_f11c_finance_workspace_shell_test.dart` (Test 8), `post_f11c_finance_integration_corrections_test.dart`.
- **Physical-Device Verification:** **Required** (live Android notification tap cold/warm launch + `MoreView` visual stability check).

### `FIN-BASE-18` — Offline Backup, `.daywell` v2 Restore & Global Search Integrity
- **Starting Screen:** `BackupView` (`More` -> `Backup & Restore`) and Global Search.
- **Preconditions:** Populated Finance ledger (`accounts`, `entries`, `postings`, `debts`, `commitments`, `budgets`, `recurringRules`, `savingsGoals`), 100% airplane/offline mode.
- **User Actions:**
  1. Expand `"See everything included in a backup"` in `BackupView` and verify live Finance counts (`Finance Accounts`, `Active Ledger Entries`, `Ledger Postings`, `Category Budgets`, `Recurring Rules`, `Commitments & Bills`, `Savings Goals`).
  2. Tap `Generate .daywell Backup` -> `Copy Backup Text` -> paste into restore box (`Valid .daywell backup detected · Schema v18`) -> `Verify & Restore Backup` (on isolated test profile/DB only).
  3. Trigger Global Search via `SearchRepository` matching an account name, ledger entry description, commitment, and counterparty debt.
- **Expected Visible Result:** Offline backup & quarantine-swap restore succeed with zero network calls; `databaseEpoch` increments cleanly and `FinanceView` rebinds/reloads matching counts; legacy encrypted backups fail closed preserving existing data; Search returns Finance accounts (excluding `isSystem`), non-voided entries, commitments, and debts accurately.
- **Navigation & Return Behavior:** Returning from `BackupView` back to `Finance` reflects restored state without needing app restart.
- **Accounting & Data Invariants:** Drift SQLite `schemaVersion => 18` integrity + SHA-256 checksum validation (`ADR-018`); SMS device settings keys stay excluded from backup; zero unintended writes during export/search.
- **Automated Tests:** `stage6a_backup_settings_recovery_test.dart`, `stage6_backup_restore_test.dart`, `stage342_backup_snapshot_validation_test.dart`, `stage344_snapshot_fidelity_restore_test.dart`, `finance_stage3_legacy_backup_restore_test.dart`, `stage_p3_people_balances_schema_v18_test.dart`, `local_search_test.dart`.
- **Physical-Device Verification:** Recommended (verify offline airplane-mode `.daywell` share/restore flow).

### `FIN-BASE-19` — Adaptive Widths, Light/Dark Theme & Accessibility Baseline
- **Starting Screen:** `FinanceView` and all Finance destinations & sheets.
- **Preconditions:** Ability to toggle Light/Dark theme (`DaywellThemeController` in `MoreView`), resize width (`<600dp`, `600–899dp`, `>=900dp`), and toggle OS text scaling (`1.0x`, `1.3x+`).
- **User Actions:**
  1. Walk `Overview`, `All Transactions`, `Composer`, `Detail Sheet`, `People & Balances`, `SMS Drafts`, `Accounts`, `Plan`, and `Reports` in **Light Mode** (`#FAF9F5` / `#1B4D3E`) and **Dark Mode** (`#121816` / `#81C784`).
  2. Resize between phone (`360–412dp`), medium tablet (`700dp`, outer `NavigationRail` visible while Finance uses Drawer), and wide desktop/tablet (`>=900dp`, outer `NavigationRail` + Finance persistent `260dp` sidebar + `PeopleBalancesWorkspace` 2-pane split).
  3. Inspect touch target sizes (`>=48dp`), long Ethiopian Birr numbers (`1,250,000.00 ETB`), Amharic/Ethiopic descriptions (`ሰላም`), and text scaling (`1.3x`) for clipping or RenderFlex overflows.
- **Expected Visible Result:** Zero horizontal overflow, readable contrast in light & dark mode, `>=48dp` interactive targets, clean Amharic/Latin glyph rendering using system font fallbacks.
- **Navigation & Return Behavior:** Orientation/width changes preserve active `FinanceDestination` and bottom sheets cleanly.
- **Accounting & Data Invariants:** Pure presentation check; zero data mutations.
- **Automated Tests:** `daywell_theme_test.dart`, `daywell_shell_test.dart`, `stage_f11c_finance_workspace_shell_test.dart` (Tests 1–2), `stage_p5_people_balances_ui_test.dart` (Test 2), `stage2c_unified_transaction_ui_test.dart` (`>=48dp` check).
- **Physical-Device Verification:** **Required** (actual phone Dark/Light contrast, TalkBack/accessibility & system font scaling, Ethiopic script rendering).

### `FIN-BASE-20` — Cross-Module Visual Isolation & Non-Finance Shell Regression
- **Starting Screen:** Every non-Finance surface of Daywell before and after pilot changes.
- **Preconditions:** Pilot changes (Stages 1–4) are expected to touch Finance + additive theme/widget infrastructure only.
- **User Actions:**
  1. Visit `Today` (`DashboardView`), `Tasks` (`TasksView`), `Calendar` (`CalendarView`), `Notes` (`NotesView` + `AppFlowy` editor), `Projects` (`ProjectsWorkspaceScreen`, `ProjectDetailScreen`), `More` (`MoreView`), `Backup` (`BackupView`), `NotificationsSettingsScreen`, and open `QuickCaptureDialog`.
  2. Inspect outer `DaywellAdaptiveScaffold` bottom `NavigationBar` (`<600dp`) / `NavigationRail` (`>=600dp`), existing `DaywellCard` (`1dp` border), `DaywellButton`, `DaywellTextField`, `DaywellStatusBanner`, `DaywellStatusBadge`, and non-Finance `showModalBottomSheet` / `showDialog` styling.
- **Expected Visible Result:** Visual layout, typography, colors, spacing, corner radii, borders, pill indicators, and sheet/dialog appearance on every non-Finance screen and primitive match the pre-pilot baseline **pixel-for-pixel** (`0` unintended restyling).
- **Navigation & Return Behavior:** Switching into Finance and back to any non-Finance tab leaks zero Finance theme overrides into non-Finance widgets or root-`Navigator` dialogs triggered from non-Finance screens.
- **Accounting & Data Invariants:** Non-Finance repositories (`Tasks`, `Projects`, `Notes`, `Calendar`, `DailyRhythm`, `Inbox`) remain untouched.
- **Automated Tests:** `scripts/tests/ui_consistency_governance.test.mjs`, `dashboard_view_test.dart`, `daywell_shell_test.dart`, `daywell_shared_primitives_test.dart`, `daywell_shared_patterns_test.dart`, `stage_n31_notes_ui_compliance_test.dart`, `stage3e4_*` tests.
- **Physical-Device Verification:** **Required** (side-by-side comparison on owner phone between Finance tab and unchanged Today/Tasks/Notes/Calendar/More tabs).

---

## 4. Critical Accounting Regression Checklist

Pass criteria for every post-migration build (all verified via Dart/CI tests + manual spot checks):

| Check ID | Invariant | Verification Criteria | Primary Regression Tests |
| :---: | :--- | :--- | :--- |
| `ACC-01` | **ETB Minor-Unit Precision** | All money inputs, totals, balances, splits, fees, budgets, and reports calculate strictly in integer cents (`1 ETB = 100 cents`) via `FinancialEngine` / `DoubleEntryEngine`; zero floating-point rounding drift (`145.61 ETB` = `14561` cents). | `financial_engine_test.dart`, `double_entry_finance_test.dart`, `stage5_finance_sms_test.dart` |
| `ACC-02` | **Double-Entry Zero-Sum Balance** | Every `JournalEntryModel` satisfies $\sum \text{Debits} == \sum \text{Credits}$ across asset/liability/control accounts; unbalanced entries fail closed. | `double_entry_finance_test.dart` (#13), `finance_repository_test.dart` (#1–2) |
| `ACC-03` | **Stage 2.2 Strict ETB Isolation (`ADR-003`)** | New transactions, transfers, accounts, debts, commitments, recurring rules, and vaults permit verified `ETB` only; non-ETB / unverified legacy records stay read-only and excluded from Safe Harbor & active aggregates. *(Status: `Partially implemented`, awaiting full CI acceptance.)* | `finance_controller_test.dart`, `finance_repository_test.dart` (#8–9), `finance_stage3_etb_only_cleanup_test.dart` |
| `ACC-04` | **Lifecycle & Audit Lineage (`void` / `supersede` / `refund`)** | Voided (`isVoided = true`) and superseded (`isSuperseded = true`) entries never count toward balances or reports; edits append replacements (`correctedFromId`); refunds credit destination account without exceeding original amount. | `finance_repository_test.dart` (#3, #8), `stage2b_unified_transaction_presenter_test.dart` (#5, #8) |
| `ACC-05` | **Opening Balance Non-Income Rule** | Creating accounts or revising opening balances (`reviseOpeningBalance`) pairs solely with `sys-opening-equity` (`OpeningBalance`), never inflating Earned Income / Cash Inflow. | `double_entry_finance_test.dart`, `stage_p4_people_balances_engine_test.dart` (#1) |
| `ACC-06` | **Manual Split Parent/Portion Integrity** | Split parent (`My Share` + `Their Share` + optional `Fee`) creates 1 balanced entry + 1 `DebtModel`; child portions show accurate amounts (`200 ETB + 1 ETB fee` -> `80 ETB` receivable + `121 ETB` personal, or `120+1` fee) without double-counting totals. | `double_entry_finance_test.dart` (#10), `stage2b` (#6–7), `stage2e2_manual_split_portion_inspection_test.dart`, `stage3b3_split_portions_test.dart` |
| `ACC-07` | **People Payables & Receivables Separation** | Gross `Owed to Me` (Receivables) and gross `I Owe` (Payables) aggregate independently; Mode A moves cash (`EntryType`), Mode B (`recordOpeningDebt`) posts zero cash/P&L movement; Settlements update `SettlementAllocationModel` + debt `outstandingCents`. | `stage_p2`–`stage_p5` People & Balances tests |
| `ACC-08` | **User-Only Fee Isolation Invariant** | Bank/Telebirr service fees on `transfer`, `lend`, `borrow`, `cashSettlement`, or SMS splits always post to user expense fee legs (`isExpenseFeePosting`) and **never** inflate counterparty payable/receivable principals. | `finance_stage1_transfer_and_expense_fees_test.dart`, `stage_p4` (#6), `stage3b4a`, `stage3b4b` |
| `ACC-09` | **Manual SMS Approval Invariant** | Inbox scans (`READ_SMS`), `RECEIVE_SMS` broadcasts, and manual SMS pastes produce review drafts (`needs_review` / `unrecognized` / `ignored`) only; zero ledger postings occur until explicit user approval. | `stage5_finance_sms_test.dart` (#2), `stage6_android_sms_inbox_test.dart` (#3, #5, #8) |

---

## 5. Cross-Module Integration Checklist

Verify all 8 integration boundaries remain functionally identical before and after Stage 4:

- [ ] **`DashboardView` Metrics & Overview Card (`dashboard_view.dart:570–608, 735–1595`):** `DashboardCommitmentsMetricTile` and `DashboardFinanceSection` reflect live `FinanceController` state (excluding voided/adjustment/non-ETB from active previews) without visual changes to Dashboard cards.
- [ ] **`DashboardView` -> `FinanceTransactionDetailSheet` (`main.dart:583–619`):** Tapping either recent row opens exact detail sheet **over Today**, adopts Finance pilot styling (once wired cleanly in Stage 1.4/2.5), handles `Open in People & Balances` / `SMS Drafts` deep links, and dismisses via `Close` or Android Back directly back to `Today` (`_isDashboardTransactionDetailOpen` reset).
- [ ] **`QuickCaptureDialog` -> `FinanceComposerSheet` (`quick_capture_dialog.dart:111–127`, `main.dart:560–581`):** `Expense` capture logs ETB expense (rejects USD/foreign); `Open in Composer` switches to `Finance` and opens `FinanceComposerSheet` prefilled; `QuickCaptureDialog` stays visually unchanged.
- [ ] **Daily Rhythm Finance Close (`daily_rhythm_dashboard_widgets.dart`, `daily_rhythm_workflow_widgets.dart:336`, `finance_transactions_tab.dart:500`):** Confirming `DailyFinanceCloseCard` inside `All Transactions` updates Dashboard's Daily Rhythm card; adding/voiding/correcting a same-day entry transitions closed state to `needs_reconfirmation`.
- [ ] **Notifications & Foreground SMS Catch-Up (`main.dart:264–268, 428–446`):** App resume refreshes `syncFinanceDailyReminder()` & `runForegroundCatchUpSmsScanIfNeeded()`; tapping Finance daily-close or SMS-draft notification routes directly to `All Transactions` or `SMS Drafts`.
- [ ] **`MoreView` Deep Links (`more_view.dart:101–115, 582–600, 719–735`, `main.dart:842–860`):** Voided count displays accurately; `Voided Finance Entries` opens `FinanceDestination.voidedEntries`; `Finance & SMS settings` opens `FinanceDestination.legacyMore`.
- [ ] **`BackupView` & Global Search (`backup_view.dart:538–571`, `search_repository.dart:182–253`):** Live Finance counts match SQLite; `.daywell` v2 restore triggers clean `FinanceController` reload via `databaseEpoch`; `SearchRepository` indexes non-system accounts, active ledger entries, commitments, and debts.
- [ ] **`DaywellShellController` Back Unwinding (`main.dart`, `finance_view.dart:211–235`):** Hardware/gesture Back unwinds modals -> Finance Drawer -> wizard step -> People detail -> `FinanceDestinationHistory` -> `Overview` -> `DaywellShellController` previous primary tab -> `Today` double-back exit.

---

## 6. Data-Preservation and Offline Checklist

- [ ] **100% Offline Execution:** Turning device Wi-Fi and mobile data off (Airplane Mode) leaves all 20 scenarios, reports, SMS inbox reads, exports, and `.daywell` backups working with zero network calls or login walls.
- [ ] **Authoritative Local Store (`schemaVersion => 18`):** All persisted mutations write atomically to Drift SQLite (`personal_management.sqlite`, `schemaVersion == 18`, 28 tables, fail-closed `onUpgrade`); `npm run check-migrations` passes.
- [ ] **Dual-Write & Ledger Consistency:** Active `JournalEntriesTable` + `PostingsTable` + `DebtsTable` + `TransactionsTable` mirrors stay aligned across adds, edits, voids, restores, and SMS approvals.
- [ ] **Zero Unintended Writes on Read-Only Flows:** Opening `FinanceView`, switching all 15 sidebar destinations, inspecting details, filtering transactions, switching report presets, expanding breakdown sheets, and returning from Dashboard perform **zero** mutating SQLite writes.
- [ ] **Existing Data & Upgrade Compatibility (`ADR-007`):** Legacy `.daywell` v2 backups, v17->v18 People & Balances upgrades, Finance-only JSON round-trips, and read-only non-ETB historical records load cleanly without silent overwrites or truncation.
- [ ] **Error & Cancellation Safety:** Rejected operations (e.g., overpayment, non-ETB attempt, referenced delete, cancelled `DaywellUnsavedChangesDialog`) leave existing SQLite tables unchanged and keep `FinanceController.errorMessage` recoverable.

---

## 7. Non-Finance Visual-Isolation Checklist

Must be re-verified after Stages 1, 2, 3, 4, and 9–11 before phone review completion:

- [ ] **Global `DaywellTheme` / `DaywellComponentThemes` Unchanged:** Non-Finance screens retain Material 3 light (`#FAF9F5` / `#1B4D3E`) and dark (`#121816` / `#81C784`) defaults (`CardTheme`, `AppBarTheme`, `NavigationBarTheme`, `BottomSheetTheme`, `DialogTheme`, `ListTileTheme`).
- [ ] **Global Shell Unchanged:** `DaywellAdaptiveScaffold` bottom `NavigationBar` (`<600dp`), `NavigationRail` (`>=600dp`), pill indicators, and route transitions stay unchanged across non-Finance tabs.
- [ ] **Existing `Daywell*` Primitives Unchanged Outside Finance:** `DaywellCard`, `DaywellButton`, `DaywellTextField`, `DaywellStatusBadge`, `DaywellStatusBanner`, `DaywellSectionHeader`, `DaywellEmptyState`, `DaywellConfirmationDialog`, `DaywellUnsavedChangesDialog` render identically in `Tasks`, `Projects`, `Notes`, `Calendar`, `Dashboard`, `More`, `Backup`, and `QuickCaptureDialog`.
- [ ] **Additive Coexistence & Governance Gate:** `npm run check-ui` passes (`0 Color(0x...)` literals across all tracked UI Dart files, zero growth of `scripts/ui_consistency_allowlist.json`, all 16 canonical `Daywell*` primitive symbols intact).
- [ ] **Root-Navigator Leak Check:** Opening a Finance sheet/dialog (in Finance or via `DashboardView` -> Detail / `QuickCapture` -> Composer) and then opening a non-Finance dialog/sheet (`QuickCaptureDialog`, Task edit, Note folder sheet, Backup confirmation) produces **zero** visual contamination in the non-Finance modal.
- [ ] **`finance_accounts_tab.dart` Bypass Cleared:** Hardcoded `const DaywellSemanticColors.dark()` / `.light()` calls (`lines 592–593, 1027–1028, 1278–1279`) replaced with `ctx.daywellColors` so Finance ThemeExtension scoping never partially drops.

---

## 8. Visual Baseline and Screenshot Requirements

### 8.1 Current Baseline Evidence Status

- **Live Flutter Screenshots Available:** **None** in repository (`Unverified` visually in this Node-only container).
- **Golden Tests Available:** **0** (`matchesGoldenFile` count = `0` across all 170 `flutter_app/test/*_test.dart` files).
- **Historical Assets Notice:** Files under `/design_assets/07 · Finance/` (`Finance · Light.png`, `Finance · Dark.png`) are non-bundled legacy pre-Flutter design prototypes visually superseded per `ADR-021` §6 and MUST NOT be used as live baseline screenshots.

### 8.2 Reproducible Pre-Pilot Visual Capture Matrix (To Execute Before Stage 4 Code Changes)

When a local Flutter SDK + Android device/emulator is available, capture and store before-and-after pairs from the **exact seeded fixture / isolated profile** covering every item below:

| Capture ID | Screen / State | Light & Dark | Viewports | Key Visual Elements to Compare |
| :---: | :--- | :---: | :--- | :--- |
| `VIS-01` | `FinanceSetupWizard` (Step 1 populated + Step 2 review) | Light + Dark | Phone portrait (`<412dp`) | Progress bar, card borders, ETB input fields, CTA button spacing |
| `VIS-02` | `FinanceView` Shell & `FinanceWorkspaceNavPanel` Drawer / Sidebar | Light + Dark | Phone portrait + Wide (`>=900dp`) | AppBar (`+ Record` + menu), grouped 15 destinations, pending badges |
| `VIS-03` | `FinanceOverviewTab` (Populated + Shortfall banner + Breakdown modal) | Light + Dark | Phone portrait | Safe Harbor hero, `Net Worth` / `Vaults` / `Owed to You` row, Quick Actions, Recent Entries |
| `VIS-04` | `FinanceTransactionsTab` (`DailyFinanceCloseCard` + `Pending SMS Review` + Unified rows + Empty state) | Light + Dark | Phone portrait | Search/filter chips (`All`, `Expenses`, etc.), signed ETB figures, status badges |
| `VIS-05` | `FinanceTransactionDetailSheet` (Split parent/portion + Accounting lines + Refund + Void dialog) | Light + Dark | Phone portrait | Header badge, metadata rows, accounting breakdown, action buttons (`>=48dp`) |
| `VIS-06` | `FinanceComposerSheet` (Expense/Split modes + Edit/Replace mode + Error banner) | Light + Dark | Phone portrait (with IME) | Mode `ChoiceChip` bar, account/category selectors, dual dates, sticky save CTA |
| `VIS-07` | `PeopleBalancesWorkspace` & `PeopleBalancesDetailSheet` (Overview + Person Detail + Cash Settle sheet) | Light + Dark | Phone portrait + Wide (`>=900dp`) | Gross `Owed to Me`/`I Owe` cards, party tiles, timeline, settlement fee split box |
| `VIS-08` | `FinanceSmsDraftsSheet` (`Needs Review` inline split editor + Android scan card + Duplicate pair card) | Light + Dark | Phone portrait | Permission banner, `ChoiceChip` classification, multi-portion builder, `Save & Approve` |
| `VIS-09` | `FinanceAccountsTab`, `FinancePlanTab` (Budgets/Commitments), `FinanceReportsTab` (Period KPIs) | Light + Dark | Phone portrait | Account cards, legacy archive banner, progress bars, report preset chips |
| `VIS-10` | **Isolation Pair:** `DashboardView` (Today), `TasksView`, `NotesView`, `MoreView`, `QuickCaptureDialog` | Light + Dark | Phone portrait | Confirm 0 unintended color/card/typography/tab-bar changes outside Finance |

### 8.3 Pre-Pilot Quantitative & Runtime Metrics to Record Alongside Screenshots

1. **Governance Baseline (Verified Now):** `npm run lint` passes (19/19 Node governance tests, `196` Dart files clean in architecture check, `89` UI files with `0 Color(0x...)` in `check-ui`, `schemaVersion == 18`).
2. **Pre-Pilot CI / Device Baseline (Pending Flutter/Android SDK):**
   - Clean baseline `flutter analyze` & `flutter test` pass count and duration on pre-Stage-1 commit.
   - Clean baseline `flutter build apk --release --target-platform android-arm64` APK byte size prior to evaluating `pull_down_button` / `flutter_slidable` in Stage 1.7.
   - Profile-mode frame build/raster timing (`flutter run --profile` or DevTools frame overlay) while scrolling `All Transactions` (50+ entries) and opening/closing `FinanceComposerSheet`, `FinanceTransactionDetailSheet`, and `FinanceSmsDraftsSheet`.

---

## 9. Existing Automated Test References

### 9.1 Node.js Governance Suites (`scripts/tests/`, Executable Locally)

- `scripts/tests/foundation_governance.test.mjs` — Shared Foundation token/schema/rule parity, codegen freshness, and `ADR-007` baseline compatibility.
- `scripts/tests/architecture_and_migrations_governance.test.mjs` — Layer imports, retired-Web guard, Drift `schemaVersion => 18` upgrade monotonicity.
- `scripts/tests/ui_consistency_governance.test.mjs` — `0 Color(0x...)`, allowlist enforcement (`finance_overview_tab.dart` max `0`), and 16 `Daywell*` primitive symbol checks.

### 9.2 Flutter Unit, Domain, Repository, Controller & Migration Suites (`flutter_app/test/`)

- **Domain & Math:** `financial_engine_test.dart`, `double_entry_finance_test.dart` (12), `finance_contracts_v6_test.dart` (3), `finance_engine_v6_test.dart` (2), `finance_v7_domain_test.dart` (7), `stage4_finance_test.dart` (4), `stage2b_unified_transaction_presenter_test.dart` (10), `stage_p4_people_balances_engine_test.dart` (6), `finance_stage_a_compatibility_test.dart` (6), `finance_stage_b_test.dart` (4).
- **Repository, Controller, Migrations & Backups:** `finance_repository_test.dart` (9), `finance_controller_test.dart` (6), `finance_v6_migration_test.dart` (3), `finance_v7_migration_test.dart` (5), `stage_p2_people_balances_hardening_test.dart` (11), `stage_p3_people_balances_schema_v18_test.dart` (4), `stage6_backup_restore_test.dart`, `stage342_backup_snapshot_validation_test.dart`, `stage344_snapshot_fidelity_restore_test.dart`.
- **SMS Domain & Notifications:** `stage5_finance_sms_test.dart` (7), `stage6_android_sms_inbox_test.dart` (11), `stage3b4a_sms_lending_borrowing_test.dart` (7), `stage3b4b_sms_debt_repayment_collection_test.dart` (7), `stage_n3_finance_and_sms_notifications_test.dart` (8).

### 9.3 Flutter Widget & Cross-Module UI Integration Suites (`flutter_app/test/`)

- **Workspace Shell & Nav:** `stage_f2_workspace_nav_primitives_test.dart` (6), `stage_f4_finance_navigation_test.dart` (18 unit), `stage_f5_finance_workspace_nav_panel_test.dart` (10), `stage_f11b_finance_workspace_content_host_test.dart` (4), `stage_f11c_finance_workspace_shell_test.dart` (5), `post_f11c_finance_integration_corrections_test.dart` (7), `daywell_shell_test.dart` (16), `app_back_navigation_test.dart` (4).
- **Finance Tabs, Composer & Sheets:** `finance_stage_f3_composer_test.dart` (7), `finance_stage_f4_test.dart` (6), `finance_stage1_transfer_and_expense_fees_test.dart` (6), `finance_stage2_remove_transaction_note_test.dart` (5), `finance_stage3_etb_only_cleanup_test.dart` (5), `finance_stage3_legacy_backup_restore_test.dart` (3), `stage_f6_finance_plan_initial_section_test.dart` (7), `stage_f7b_finance_transactions_view_mode_test.dart` (6), `stage_f8b_finance_reports_view_mode_test.dart` (6), `stage_f9b_finance_balance_check_mode_test.dart` (5), `stage_f9c_finance_categories_mode_test.dart` (5), `stage_f10b_finance_sms_drafts_mode_test.dart` (4), `finance_v7_stage416_test.dart` (4).
- **Unified Presenter, Splits, People & Dashboard:** `stage2c_unified_transaction_ui_test.dart` (3), `stage2d2_reusable_detail_navigation_test.dart` (2), `stage2d3_dashboard_account_navigation_test.dart` (5), `stage2d4_sms_approved_navigation_test.dart` (2), `stage2d5_people_balances_navigation_test.dart` (2), `stage2e1_dashboard_return_navigation_test.dart` (4), `stage2e2_manual_split_portion_inspection_test.dart` (2), `stage3b2_sms_draft_transactions_test.dart` (3), `stage3b3_split_portions_test.dart` (3), `finance_sms_split_test.dart` (16), `stage_p5_people_balances_ui_test.dart` (7), `dashboard_view_test.dart` (8), `stagec_daily_rhythm_workflows_test.dart`, `staged_daily_rhythm_dashboard_calendar_test.dart` (4).

---

## 10. Physical-Device Verification Plan

Execute this lightweight checklist on the owner's actual Android phone **before** finalizing pre-pilot baseline notes and **again** during the Stage 11 phone review (on a dedicated test profile or after `.daywell` backup—never pollute live personal records):

1. **Install & APK Baseline:** Record signed release APK size (`arm64-v8a`) and cold-launch startup feel.
2. **Core Money Flows (`FIN-BASE-01`..`09`):** Complete setup or test profile -> verify Overview Safe Harbor & Breakdown sheet -> record Expense (with fee), Transfer (with fee), Split Expense, Lend, Cash Settle -> inspect `FinanceTransactionDetailSheet` & sibling portions -> void & unvoid.
3. **Real Android SMS Flow (`FIN-BASE-10`..`11`):** Verify `READ_SMS` + `RECEIVE_SMS` permission prompt/settings fallback, trigger `Scan Inbox`, edit & split a real CBE/Telebirr/BOA draft, confirm zero auto-posting before `Save & Approve`, and verify `Open Transaction` <-> `Open SMS Draft`.
4. **Cross-Module & Android System Behavior (`FIN-BASE-15`..`17`, `19`..`20`):**
   - Tap Today Dashboard recent transaction -> confirm overlay sheet & system Back returns to Today.
   - Launch Quick Capture -> `Expense` -> `Open in Composer` (plus inbound Android text share).
   - Tap a Finance daily-close / SMS draft notification -> confirm deep-link routing.
   - Walk Finance and all unchanged non-Finance tabs in **Light Mode** and **Dark Mode**, with system font scale increased, checking `>=48dp` targets, Amharic/Latin wrapping, scroll smoothness, and zero non-Finance visual drift.
5. **Expansion Gate Record:** Capture screenshot set (`VIS-01`–`VIS-10`), record owner feedback, deliver expansion recommendation (`docs/ui-migration/finance-pilot-track.md` §5), and **wait for explicit owner approval** before any non-Finance work.

---

## 11. Known Gaps, Unresolved Questions, and Deviation Assessment

### 11.1 Identified Baseline & Coverage Gaps

1. **Environment Tooling Gap (`Confirmed Finding`):** `flutter`, `dart`, Java/Android SDK, and `adb` are absent in this container; all Flutter unit/widget/migration suites (`44` Finance-related files) and APK size/profile baselines require CI or local Flutter SDK execution.
2. **Zero Golden / Visual Snapshot Tests (`Confirmed Finding`):** `matchesGoldenFile` count is `0` across all 170 test files; visual regression checks currently rely on manual screenshot capture (`Section 8.2`) and CI widget tree/primitive assertions.
3. **Widget Test Coverage Gaps (`Confirmed Finding`):**
   - `MainDaywellScreen._openExpenseInFinanceComposer` (`main.dart:560–581` triggered by `QuickCaptureDialog`'s `Open in Composer` button) is verified by source inspection, but lacks an end-to-end `MainDaywellScreen` widget test specifically tapping `Open in Composer` from `QuickCaptureDialog` (`app_back_navigation_test.dart` tests Quick Capture cancel/back).
   - Recurring Rule and Savings Goal sheets (`finance_plan_tab.dart`) and all 7 sheets in `people_balances_sheets.dart` lack `PopScope` + `DaywellUnsavedChangesDialog` dirty-edit guards (`audit-01-finance.md` §5.2).
4. **Missing Original Stage 0.6 Prompt Pack Text (`Confirmed Finding`):** No external prompt-pack markdown file exists in the repository; all requirements in this stage prompt and `docs/ui-migration/finance-pilot-track.md` are fully covered above.

### 11.2 Unresolved Questions (Carried Into Stages 1 & 4)

1. Where should captured pre/post-migration phone screenshots (`VIS-01`–`VIS-10`) be stored outside the bundled Flutter asset tree (e.g., external review folder or unbundled repo archive excluded by `check_architecture_boundaries.mjs`)?
2. Should Stage 4 add `PopScope` + `DaywellUnsavedChangesDialog` to Recurring Rules, Savings Goals, and `PeopleBalancesSheets` (and add a dedicated `Open in Composer` widget integration test in Stage 4/11)?
3. Should `finance-pilot-track.md` status tracking be updated to mark Stages `0.2`, `0.3`, and `0.6` complete as a housekeeping commit, or kept untouched until Stage 1 begins?

### 11.3 Deviation Assessment

- **Confirmed Finding:** **No unauthorized deviation is proposed or introduced.**
- **Prompt Pack vs. Pilot Track Reconciliation:** Original full-app Stage `0.6` expectations (measuring baselines across the entire app) were already formally adapted by the owner-approved `docs/ui-migration/finance-pilot-track.md` (`Stage 0.6 — Adapted to Finance Scenarios`). Accordingly, this baseline focuses on **Finance scenarios, Finance-adjacent cross-module touchpoints, and non-Finance visual isolation checks** without starting deferred Stages `0.4`, `0.5`, or `5–8`, without modifying `ADR-021`'s `proposed` status, and without touching any runtime code, tests, tokens, dependencies, or schema.
