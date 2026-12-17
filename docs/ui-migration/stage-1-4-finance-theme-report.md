# Stage 1.4 Completion Report — Finance-Scoped Theme Wiring (Finance-Only UI Pilot)

> **Date:** 17 December 2026  
> **Stage:** `1.4` — Finance-Scoped Theme Wiring (`ADR-021`, `Status: accepted` 2026-12-17)  
> **Scope:** Opt-in `DaywellFinanceTheme` & `FinanceThemeScope` (`core/theme/`), root-Navigator Finance modal/dialog/route/snackbar/date-picker wrappers (`finance_modal_theme.dart` + conditional `pickCalendarDate`), Finance screen/tab adoption, constructor bypass fixes (`finance_accounts_tab.dart`), and isolation tests (`daywell_finance_theme_test.dart`). Global `DaywellTheme` / `DaywellComponentThemes` and all non-Finance screens remain completely unchanged; zero domain/DB/dependency changes.  
> **Flutter CI Status:** Flutter/Dart SDK, Android SDK, and `.git` history are unavailable in this local container; Node.js governance & consistency checks ran locally, while `dart format`, `flutter analyze`, and `flutter test` remain **CI-pending**.

---

## 1. Mandatory Preflight Findings (Pre-Edit Inventory)

1. **Global Light & Dark Theme Construction:**
   - `DaywellTheme.light` and `DaywellTheme.dark` (`daywell_theme.dart`) build Material 3 `ThemeData` from `DaywellTheme.lightColorScheme` / `darkColorScheme`, `DaywellTypography.buildTextTheme` (serif headings), `DaywellComponentThemes`, `DaywellSemanticColors`, and `DaywellLayoutMetrics` (`cupertinoOverrideTheme: null`). `DaywellApp` applies them via `DaywellThemeController` inside `MaterialApp`.
2. **How Finance Obtained Its Theme & Semantic Colors:**
   - `FinanceView` and all Finance tabs/sheets inherited `MaterialApp`'s global `DaywellTheme` via `Theme.of(context)` and `context.daywellColors`.
   - **Three explicit constructor bypasses** existed in `finance_accounts_tab.dart` (lines 591–593, 1026–1028, 1277–1279), instantiating `const DaywellSemanticColors.dark()` / `.light()` directly from `Theme.of(ctx).brightness` instead of reading `ctx.daywellColors` (which would have ignored `DaywellFinanceTheme`'s semantic surface mappings).
3. **Material & Cupertino Components Scoped to Finance:**
   - Scoped Material component themes: `appBarTheme`, `dividerTheme` (DPR-aware `DaywellHairline`), `cardTheme` (`groupedSecondaryBackground` + `cardRadius: 12` + hairline border), `listTileTheme` (`standardRowMinHeight: 44.0`, `screenHorizontalPadding`, `groupedSectionRadius: 12`), `switchTheme`, `inputDecorationTheme`, `dialogTheme` (`groupedElevatedBackground`, `sheetTopRadius: 20`), `bottomSheetTheme` (`groupedElevatedBackground`, `sheetTopRadius: 20`, `showDragHandle: false`), and `snackBarTheme`.
   - Scoped Cupertino override: `cupertinoOverrideTheme` set to `CupertinoThemeData` synchronized with `brightness`, `semantic.tint`, `groupedSecondaryBackground` bar fill, `groupedBackground` scaffold fill, and system-sans `CupertinoTextThemeData`.
4. **How Modals & Pushed Routes Obtain Their Themes:**
   - `showModalBottomSheet`, `showDialog`, `showDatePicker`, and `Navigator.of(context).push(MaterialPageRoute(...))` all push above `FinanceView` onto `MaterialApp`'s root `Navigator`, so wrapping `FinanceView` alone does **not** theme sheets, dialogs, pushed routes, or pickers. Explicit Finance route/overlay wrappers are mandatory.
5. **External Finance Entry Points Outside `FinanceView`:**
   - `MainDaywellScreen._openDashboardTransactionDetail` opens `FinanceTransactionDetailSheet.show(...)` from `DashboardView` (`Today`).
   - `MainDaywellScreen._openExpenseInFinanceComposer` opens `FinanceComposerSheet.show(...)` from `QuickCaptureDialog`.
   - Conversely, shared `FinanceUiFormatters.pickCalendarDate` is called both by Finance screens and by non-Finance `DashboardView` (`dashboard_view.dart:846`).
6. **Snackbars & Feedback Surfaces:**
   - `ScaffoldMessenger.of(context)` normally resolves to `MaterialApp`'s root `ScaffoldMessenger`—especially inside root-`Navigator` sheets/dialogs or external callbacks. Wrapping `FinanceView` in a local `ScaffoldMessenger` + routing modal/dialog/tab snackbars through `showFinanceSnackBar` ensures Finance snackbar styling without mutating global `DaywellTheme.snackBarTheme`.
7. **Non-Finance Isolation Guarantee:**
   - Zero modifications to `DaywellTheme.light`, `DaywellTheme.dark`, `DaywellComponentThemes`, `MaterialApp`, `DaywellAdaptiveScaffold`, `DashboardView`, `Tasks`, `Projects`, `Notes`, `Calendar`, `DailyRhythm`, `QuickCaptureDialog`, `MoreView`, `BackupView`, or `NotificationsSettingsScreen`.

---

## 2. Finance-Scoped Theme Architecture (`DaywellFinanceTheme` & `FinanceThemeScope`)

- **`flutter_app/lib/core/theme/daywell_finance_theme.dart`** (re-exported via `daywell_theme.dart`):
  - `DaywellFinanceThemeMarker` (`ThemeExtension`) enabling `DaywellFinanceTheme.isActive(context)`.
  - `DaywellFinanceTheme.fromTheme(base, {devicePixelRatio})`, `.fromContext(context)`, `.light()`, `.dark()`, `.forBrightness(...)`:
    - Reuses Stage 1.1 `DaywellSemanticColors` roles, mapping `canvas` -> `groupedBackground`, `card` -> `groupedSecondaryBackground`, `elevated` -> `groupedElevatedBackground`, `divider` -> `separator`, `border` -> `opaqueSeparator`, and `text*` -> `label*` while keeping Finance income/expense/transfer and badge semantics intact.
    - Reuses Stage 1.2 system-sans typography (`DaywellTypography.largeTitle`..`caption2` with `'Noto Sans Ethiopic'` fallbacks, zero bundled font files) while leaving `DaywellTheme`'s Newsreader/serif headings untouched for non-Finance screens (`Notes`, etc.). Sets `inherit: false` on `componentTextTheme` entries so `AnimatedTheme` interpolation matches Material 3 defaults without exceptions.
    - Reuses Stage 1.3 `DaywellLayoutMetrics` (`cardRadius: 12`, `groupedSectionRadius: 12`, `sheetTopRadius: 20`, `screenHorizontalPadding: 16`, `standardRowMinHeight: 44.0`) and `DaywellHairline` (`1.0 / devicePixelRatio`).
    - Registers synchronized `CupertinoThemeData` via `cupertinoOverrideTheme`.
  - `FinanceThemeScope`: wraps `FinanceView` cleanly respecting active `Theme.of(context).brightness` and `MediaQuery` / `View` DPR.

---

## 3. Root-Navigator Modals, External Callers, Date Picker & Snackbar Bridge

- **`flutter_app/lib/ui/widgets/finance/finance_modal_theme.dart`:**
  - `showFinanceModalBottomSheet<T>`: explicitly supplies `backgroundColor: semantic.groupedElevatedBackground`, `shape` with top radius `metrics.sheetTopRadius` (`20.0`), `showDragHandle: false`, and wraps the modal `builder` in `Theme(data: financeTheme, ...)`. Applies cleanly even when launched from external non-Finance hosts (`DashboardView` -> `FinanceTransactionDetailSheet.show`, `QuickCaptureDialog` -> `FinanceComposerSheet.show`).
  - `showFinanceDialog<T>`, `showFinanceConfirmationDialog`, `showFinanceUnsavedChangesDialog`: wrap Finance `AlertDialog`, `DaywellConfirmationDialog`, and `DaywellUnsavedChangesDialog` calls across root `Navigator` without touching shared `Daywell*` dialogs.
  - `pushFinanceRoute<T>`: wraps `MaterialPageRoute` (used by `FinanceMoreTab` `'Planning & Budgets'` route) in `DaywellFinanceTheme`.
  - `showFinanceSnackBar`: applies `DaywellFinanceTheme.fromContext(context).snackBarTheme` explicitly to `SnackBar` instances across both Finance-local `ScaffoldMessenger` and root-`ScaffoldMessenger` modal/dialog contexts.
- **`FinanceUiFormatters.pickCalendarDate` (`finance_formatters.dart`):**
  - Inspects `scopeToFinance ?? DaywellFinanceTheme.isActive(context)`: passes Finance-themed `builder` only when called inside `FinanceThemeScope` (or explicitly opted in), leaving `DashboardView`'s non-Finance date picker completely unchanged.
- **Constructor Bypass Resolution (`finance_accounts_tab.dart`):**
  - Replaced all 3 raw `const DaywellSemanticColors.dark() / .light()` calls with `sheetCtx.daywellColors` / `ctx.daywellColors` / `context.daywellColors`.

---

## 4. Expected Visible Differences on Phone (Finance Only)

When viewing Finance in Light or Dark mode after CI/APK build, only Finance surfaces show these intentional Stage 1.4 changes:
- Grouped cream/charcoal canvas background (`groupedBackground`: `#F2F0E8` light / `#121816` dark) paired with flat crisp hairline cards (`groupedSecondaryBackground`: `#FFFFFF` / `#1A2320`, `12dp` radius, DPR `1px` border, zero surface-tint shadow).
- System sans-serif headings (`TitleLarge`, `TitleMedium`, etc.) replacing serif editorial headings inside Finance while preserving Ethiopic script support (`Noto Sans Ethiopic`).
- Flatter AppBar with DPR-aware bottom hairline divider, grouped input field styling (`12dp` radius), `20dp` top-radius bottom sheets without default Material drag handle pill, and `groupedElevatedBackground` dialog/sheet surfaces.
- Every non-Finance module (`Today`, `Tasks`, `Calendar`, `Notes`, `Projects`, `More & Settings`, `Backup`, `NotificationsSettings`, `QuickCaptureDialog`) and global `DaywellAdaptiveScaffold` shell remain visually identical.

---

## 5. Modified & Created Files Inventory

| File | Change Summary |
| :--- | :--- |
| `flutter_app/lib/core/theme/daywell_finance_theme.dart` | **Created:** `DaywellFinanceThemeMarker`, `DaywellFinanceTheme` (Light/Dark + DPR hairline + Material + `CupertinoThemeData`), and `FinanceThemeScope` |
| `flutter_app/lib/core/theme/daywell_theme.dart` | Exported `daywell_finance_theme.dart` alongside global theme modules |
| `flutter_app/lib/ui/widgets/finance/finance_modal_theme.dart` | **Created:** `showFinanceModalBottomSheet`, `showFinanceDialog`, `showFinanceConfirmationDialog`, `showFinanceUnsavedChangesDialog`, `pushFinanceRoute`, `showFinanceSnackBar` |
| `flutter_app/lib/ui/screens/finance_view.dart` | Wrapped `FinanceView` in `FinanceThemeScope` + Finance-local `ScaffoldMessenger`, consuming scoped theme tokens & `daywellHairline` divider thickness |
| `flutter_app/lib/ui/screens/finance/finance_formatters.dart` | Scoped `pickCalendarDate` date picker conditionally via `DaywellFinanceTheme.isActive(context)` (keeping `DashboardView` untouched) |
| `flutter_app/lib/ui/screens/finance/finance_accounts_tab.dart` | Fixed 3 `DaywellSemanticColors` constructor bypasses; adopted `finance_modal_theme` sheets/dialogs/snackbars |
| `flutter_app/lib/ui/screens/finance/finance_composer_sheet.dart` | Adopted `showFinanceModalBottomSheet` & `showFinanceUnsavedChangesDialog` |
| `flutter_app/lib/ui/widgets/finance/finance_transaction_detail_sheet.dart` | Adopted `showFinanceModalBottomSheet`, `showFinanceDialog`, & `showFinanceSnackBar` |
| `flutter_app/lib/ui/widgets/finance/finance_shared_widgets.dart` | Updated `FinanceInfoButton` to use `showFinanceDialog` |
| `flutter_app/lib/ui/screens/finance/finance_sms_drafts_sheet.dart` | Adopted `showFinanceModalBottomSheet` & `showFinanceDialog` |
| `flutter_app/lib/ui/screens/finance/people_balances_sheets.dart` | Adopted `showFinanceModalBottomSheet` & `showFinanceDialog` |
| `flutter_app/lib/ui/screens/finance/people_balances_workspace.dart` | Adopted `showFinanceDialog` & `showFinanceConfirmationDialog` |
| `flutter_app/lib/ui/screens/finance/finance_overview_tab.dart` | Adopted `showFinanceModalBottomSheet` |
| `flutter_app/lib/ui/screens/finance/finance_more_tab.dart` | Adopted `pushFinanceRoute`, `showFinanceModalBottomSheet`, `showFinanceConfirmationDialog`, & `showFinanceUnsavedChangesDialog` |
| `flutter_app/lib/ui/screens/finance/finance_reports_tab.dart` | Adopted `showFinanceDialog` & `showFinanceSnackBar` |
| `flutter_app/lib/ui/screens/finance/finance_plan_tab.dart` | Adopted `showFinanceModalBottomSheet`, `showFinanceDialog`, `showFinanceConfirmationDialog`, `showFinanceUnsavedChangesDialog`, & `showFinanceSnackBar` |
| `flutter_app/lib/ui/screens/finance/finance_transactions_tab.dart` | Adopted `showFinanceSnackBar` |
| `flutter_app/test/daywell_finance_theme_test.dart` | **Created:** Stage 1.4 unit & widget tests covering Light/Dark tokens, Cupertino sync, `AnimatedTheme`, global theme preservation, sibling isolation, external sheets, dialogs, pushed routes, snackbars, and `pickCalendarDate` scope |
| `docs/architecture/ui-design-system.md` | Documented `DaywellFinanceTheme` & `FinanceThemeScope` in §3 |
| `docs/ui-migration/finance-pilot-track.md` | Marked Stage `1.4` `Code Implemented (Node verified; Flutter CI pending)` while leaving Stages `1.5+` and `2+` `Planned`/`Deferred` |
| `docs/ui-migration/stage-1-4-finance-theme-report.md` | **Created:** This Stage 1.4 completion report |

---

## 6. Verification & Current Limitations

- **Verified Locally (Node Governance):** Verified `0` `Color(0x...)` and `0` unallowlisted `Colors.*` across Flutter UI (`npm run check-ui` / `npm run lint` — see final run summary).
- **Unavailable Locally (Pending GitHub Actions CI & Real Device):** `flutter`, `dart`, Java/Android SDK, and Android emulators are absent in this container; `dart format`, `flutter analyze`, `flutter test test/daywell_finance_theme_test.dart`, and APK builds must run in CI.
- **Root `ScaffoldMessenger` Boundary:** If an external non-Finance host ever triggers a `ScaffoldMessenger` snackbar through `showFinanceSnackBar`, styling comes from the explicit `SnackBar` properties rather than mutating global `MaterialApp.theme.snackBarTheme`. All in-Finance tabs sit inside `FinanceView`'s local `ScaffoldMessenger` subtree.
