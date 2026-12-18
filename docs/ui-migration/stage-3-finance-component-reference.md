# Daywell — Stage 3 Finance Pilot Component Library Reference

> **Governance Anchor:** [`PROJECT_CONSTITUTION.md`](../../PROJECT_CONSTITUTION.md) · [`ADR-021`](../architecture/decisions/ADR-021-ios-design-principles-ui-migration.md) · [`finance-pilot-track.md`](./finance-pilot-track.md) · [`ui-design-system.md`](../architecture/ui-design-system.md)
> **Scope:** Additive Stage `3.1`–`3.8` Shared Component Library for the **Finance-only UI migration pilot**.
> **Status:** **Code Implemented (`Unverified` locally on Flutter CI)** — Node governance checks (`npm run check-ui`, `npm run lint`) pass locally; Flutter `dart format`, `flutter analyze`, `flutter test`, and physical Android OEM verification run in CI / device review.

---

## 1. Non-Finance Preservation & Opt-In Scoping Rules

1. **Preserve Global Defaults:** Never mutate existing `Daywell*` default constructors (`DaywellButton`, `DaywellTextField`, `DaywellSearchField`, `DaywellDropdownField`, `DaywellSwitchTile`, `DaywellCheckboxTile`, `DaywellRadioTile`, `DaywellSegmentedControl`, `DaywellStepper`, `DaywellDatePickerField`, `DaywellTimePickerField`, `DaywellCalendarMonthSelector`, `DaywellOptionPicker`, `DaywellConfirmationDialog`, `DaywellUnsavedChangesDialog`, `DaywellMessageDialog`, `DaywellContextMenuButton`, `DaywellActionSheet`, `DaywellStatusBadge`, `DaywellStatusBanner`, `DaywellLoadingIndicator`, `DaywellProgressBar`, `DaywellEmptyState`, `DaywellErrorState`, `DaywellContentState`) outside `FinanceThemeScope` / `DaywellFinanceTheme`.
2. **Use `.finance` Constructors Explicitly in Finance:** When migrating Finance screens and sheets (`Stage 4`), wrap subtrees in `FinanceThemeScope` (or modal/route `DaywellFinanceTheme.fromContext`) and use `.finance` constructors or `DaywellGroupedSection` / `DaywellListRow` / `DaywellFinanceFeedback`.
3. **Zero Non-Token Colors & Dependency Discipline:** Never add raw `Color(0x...)` or `Colors.*` literals (`Colors.transparent` is explicitly allowlisted only where Material surface transparency requires it). Never add `cupertino_icons`, `pull_down_button`, SF Pro, or SF Symbols.
4. **Barrel Exports & Developer Showcase:**
   - Runtime barrel: `package:personal_management_app/ui/widgets/shared_ui_widgets.dart`
   - Developer-only showcase (not a production route): `flutter_app/lib/ui/widgets/finance/daywell_finance_showcase.dart` (`DaywellFinanceShowcase`, reachable from `DaywellThemeShowcase`'s `AppBar` action for developer inspection and widget testing)

---

## 2. Stage 3 Component Inventory (Stages 3.1–3.8)

### 2.1 Stage 3.1 — Grouped Lists & Cards
- **Widgets (`widgets/cards/`, `widgets/patterns/`):**
  - `DaywellGroupedSection`: Inset-grouped container with optional header (`title`, `subtitle`, `actionLabel`/`onActionPressed`, `headerTrailing`), `groupedSecondaryBackground`, DPR-aware `DaywellHairline` separators (`leadingIconSeparatorIndent`), and `footerText`/`footer`.
  - `DaywellListRow`: Domain-agnostic row supporting optional `leadingIcon`/`leading`, `title`, `subtitle`, `supportingText`, tabular `trailingValue` + `trailingSubtitle`, `statusIndicator` (`DaywellStatusBadge`), `trailingAccessory`, `showChevron`, `onTap`/`onLongPress`, `enabled`, and narrow/`2.0x` text-scale stacking.
  - `DaywellCard`, `DaywellSectionHeader`, `DaywellSectionContainer`: Existing Stage 1–3 primitives extended additively without breaking non-Finance cards.
- **Usage:**
  ```dart
  DaywellGroupedSection(
    title: 'Active Accounts',
    separatorIndent: DaywellGroupedSection.leadingIconSeparatorIndent(context),
    children: <Widget>[
      DaywellListRow(
        leadingIcon: DaywellIcons.bank,
        title: 'CBE Savings',
        subtitle: 'ETB •• 4412',
        trailingValue: '12,450.00 ETB',
        showChevron: true,
        onTap: () {},
      ),
    ],
  )
  ```
- **When to use / not use:** Use `DaywellGroupedSection` + `DaywellListRow` for Finance lists, settings, account cards, and sheet option lists. Do not replace non-Finance screen cards or `ListTile` layouts outside Finance.

### 2.2 Stage 3.2 — Buttons
- **Widgets (`widgets/buttons/daywell_button.dart`):**
  - `DaywellButton.finance(label:, onPressed:, variant:, size:, leadingIcon:, trailingIcon:, isLoading:, fullWidth:, enabled:, semanticLabel:, tooltip:)`
  - `DaywellFinanceButtonVariant`: `filled`, `tinted`, `gray`, `plain`, `destructive`.
  - `DaywellFinanceButtonSize`: `large`, `medium`, `small` (all enforce `>= 48dp` padded touch targets).
  - `DaywellIconButton`: Preserved shared `>= 48x48dp` icon action button with tooltip and `isDestructive` tinting.
- **Behavior & A11y:** When `isLoading == true` or `enabled == false` or `onPressed == null`, callbacks are suppressed and semantics expose disabled/busy state cleanly.

### 2.3 Stage 3.3 — Text Fields, Search & Dropdowns
- **Widgets (`widgets/inputs/`):**
  - `DaywellTextField.finance(..., style: DaywellFinanceTextFieldStyle.borderless | .filled)` (`style: borderless` for grouped form rows inside `DaywellGroupedSection`; `style: filled` for standalone inputs).
  - `DaywellSearchField.finance(...)`: Managed controller lifecycle, `Clear search` button, `showCancelButton` invoking `onCancelled` without clearing or popping routes automatically, and `LayoutBuilder` narrow-width wrap fallback.
  - `DaywellDropdownField.finance(..., style: DaywellFinanceDropdownStyle.borderless | .filled)`: Supports either caller-managed picker rows (`onTap` + `selectedLabel`) or native `items` + `onChanged`, with optional explicit `allowClear` / `onCleared`.
- **When not to use:** Do not replace non-Finance forms or `DaywellSearchFilterBar` on Tasks/Notes/Calendar.

### 2.4 Stage 3.4 — Selection Controls
- **Widgets (`widgets/selection/`):**
  - `DaywellSwitchTile.finance`, `DaywellCheckboxTile.finance` (`tristate` supported), `DaywellRadioTile<T>.finance`: Grouped-row controls avoiding Material `ListTile` defaults inside Finance while enforcing `>= 48dp` targets and `MergeSemantics`.
  - `DaywellSegmentedControl<T>.finance` (`DaywellSegmentOption<T>`): Compact 2–4 option mutually exclusive switch with automatic stacked vertical fallback on narrow viewports or large text scaling (`>= 1.6x`). **Never use for primary shell destination navigation.**
  - `DaywellStepper.finance`: Bounded integer stepper (`min`, `max`, `step`, `valueFormatter`) with fail-closed invalid-range guards and tabular readout.

### 2.5 Stage 3.5 — Date, Time & Option Pickers
- **Widgets (`widgets/pickers/`):**
  - `DaywellDatePickerField.finance(..., style: DaywellFinancePickerStyle.borderless | .filled)`: Preserves `CalendarDate` (`YYYY-MM-DD`, Ethiopia `UTC+3` anchoring via `CalendarDate.today()`), dual Ethiopian/Gregorian formatting, and native Android `showDatePicker` scoped to `DaywellFinanceTheme`.
  - `DaywellTimePickerField.finance`: Preserves `DayTimeOfDay`, `use24HourFormat`, and optional `showEthiopiaTimeZone` (`EAT`) label under Finance-scoped `showTimePicker`.
  - `DaywellCalendarMonthSelector.finance`: Real `CalendarDate` / `EthiopianDate` 13-month + Pagume (5/6-day leap `year % 4 == 3`) and Gregorian leap month stepper + `showDaywellOptionPicker` month jump.
  - `DaywellOptionPicker<T>.finance` & `showDaywellOptionPicker<T>(..., useFinanceTheme: true)`: Searchable inset-grouped option picker (`showDaywellSheet`), returning `null` on Cancel/Back/dismiss and `DaywellEmptyState.finance(compact: true, grouped: true)` on empty/no-match results.

### 2.6 Stage 3.6 — Dialogs, Menus & Feedback
- **Widgets (`widgets/patterns/`, `widgets/menus/`, `widgets/feedback/`):**
  - `DaywellConfirmationDialog.finance` / `showFinance`: Safe & destructive confirmations resolving `Future<bool>`.
  - `DaywellUnsavedChangesDialog.finance` / `showFinance`: 3-way Save/Discard/Cancel form protection (`DaywellUnsavedChangesAction`).
  - `DaywellMessageDialog.finance` / `showFinanceInfo` / `showFinanceError`: Calm informational & validation alerts.
  - `DaywellContextMenuButton<T>.finance` (`DaywellMenuAction<T>`): Native `PopupMenuButton` with destructive divider grouping and zero third-party packages.
  - `DaywellActionSheet<T>.finance` / `showDaywellActionSheet<T>`: Grouped modal sheet (`showDaywellSheet`) separating standard and destructive `DaywellMenuAction` rows above an explicit `Cancel` action.
  - `DaywellFinanceFeedback` (`.show`, `.success`, `.info`, `.warning`, `.error`) & `DaywellFinanceFeedbackToast`: Floating hairline toast resolved on the nearest `ScaffoldMessenger` with `liveRegion` semantics.
  - `DaywellStatusBadge.finance` / `.financeStatus` (`DaywellFinanceStatusKind`: `draft`, `needsReview`, `approved`, `pending`, `completed`, `warning`, `error`, `info`, `neutral`) & `DaywellStatusBanner.finance`: Non-color-only semantic status badges (icon + label) and inline dismissible/actionable banners.

### 2.7 Stage 3.7 — Loading, Empty & Error States
- **Widgets (`widgets/indicators/`, `widgets/cards/`, `widgets/patterns/`):**
  - `DaywellLoadingIndicator.finance(presentation: DaywellFinanceLoadingPresentation.inline | .section | .fullContent, grouped:)`: Calm token-colored loading feedback (skeleton placeholders intentionally omitted for synchronous SQLite tab switches).
  - `DaywellProgressBar.finance`: Determinate & indeterminate progress tracks with NaN/bounds guards and tabular percentages.
  - `DaywellEmptyState.finance`: Full-content or `compact: true, grouped: true` empty views with optional icon, subtitle, and `DaywellButton.finance` primary/secondary actions.
  - `DaywellErrorState.finance`: Separates failure from zero states, sanitizes SQL/stack/path internals (`sanitizeDisplayMessage`), and renders `Retry` only when `onRetry != null`.
  - `DaywellContentState.finance`: Pure view-state switch (`loading`, `empty`, `error`, `content`) owning zero controller or database logic.

---

## 3. Known Limitations & Pending Verification

- **Swipe-Action Rows Deferred Cleanly (`flutter_slidable`):** Stage 1.7 pinned `flutter_slidable: 4.0.3` cleanly for row swipe adoption in `Stage 4` / `Stage 9` when Finance transaction/draft rows are redesigned; Stage 3.8 completed the component showcase, audit, tests, and consolidated docs without adding swipe wrappers prematurely.
- **Flutter CI / Physical Device Verification Pending:** Because Flutter/Dart SDK and Android hardware are unavailable inside this local Node governance container, `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, `flutter test`, and OEM Android phone testing remain **CI pending / Unverified locally**.
