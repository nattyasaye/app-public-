# ADR-014: Finance Daily Reminder & SMS Draft Notifications (Stage N3)

- **Status:** accepted *(Code Implemented; Flutter/Android CI & physical device verification pending)*
- **Date / Version:** 2026-12-07 (`Stage N3`, builds on `ADR-012` and `ADR-013`; no SQLite schema increment; stays at `schemaVersion = 16`)
- **Affected Docs:** [`docs/architecture/decisions/ADR-012-unified-android-notification-foundation.md`](./ADR-012-unified-android-notification-foundation.md), [`docs/architecture/decisions/ADR-013-tasks-calendar-notification-integration.md`](./ADR-013-tasks-calendar-notification-integration.md), [`docs/architecture/decisions/README.md`](./README.md)

---

## Context

After establishing the centralized N1 notification coordinator (`ADR-012`) and integrating Tasks and Calendar reminders (`ADR-013`), Finance still lacked:
1. A scheduled daily Finance close reminder driven by the persisted `notification_preferences_v1.financeReminderTime` preference (default `20:00`, `Africa/Addis_Ababa`, `UTC+3`) that suppresses and cancels stale alerts when the user has already completed their daily close (`closed_with_transactions` or `closed_no_transactions`).
2. Low-noise, privacy-safe Android notifications when genuinely new, eligible CBE / Telebirr / BOA SMS drafts are successfully persisted via `SMS_RECEIVED` (`SmsImmediateScanWorker`) or scheduled/foreground inbox scanning (`SmsInboxScanWorker` / `FinanceController`).

---

## Decision

1. **Pure-Domain Planner (`FinanceNotificationEngine`):**
   - Added `flutter_app/lib/domain/finance/finance_notification_engine.dart` with zero Flutter widget, Drift, or plugin imports.
   - Daily reminder uses a bounded **7-day rolling window** (`fin-daily-close-YYYY-MM-DD`, payload `'finance:daily_close'`, channel `commitment_reminders_channel`, `NotificationCategory.finance`) anchored to `Africa/Addis_Ababa` (`UTC+3`), matching the N2.1 continuity pattern so consecutive days keep firing if Daywell stays closed.
   - `isFinanceCloseComplete` treats `closed_with_transactions`, `closed_no_transactions`, and defensive alias `closed` as complete; `open` and `needs_reconfirmation` remain eligible.
   - Only activates once `financeController.state.isSetupCompleted` is `true` so fresh/unconfigured installs are not nagged.

2. **Reliable Stale-Reminder Prevention (No Delivery Callback Assumed):**
   - Each day has a distinct deterministic key (`fin-daily-close-YYYY-MM-DD`) and 31-bit FNV-1a platform ID.
   - `AppStateManager` observes `dailyRhythmController` (`_onDailyRhythmStateChanged`), `notificationsController` (`financeEnabled`, `financeReminderTime`, quiet hours, permission snapshot), startup, `AppLifecycleState.resumed`, and backup restore/import/purge.
   - Because daily close status can only change inside Daywell (100% offline-first), confirming Finance close immediately triggers `syncFinanceDailyReminder()` → `LocalNotificationService.cancelStaleFinanceDailyReminders(desiredKeys)`, cancelling today's exact `AlarmManager` entry before delivery while keeping tomorrow and subsequent open days armed.
   - If a ledger mutation reverts today to `needs_reconfirmation` before the configured reminder time, today's alarm is re-armed; if past the reminder time, no catch-up notification is fired.

3. **Post-Persistence, Grouped, Privacy-Safe SMS Draft Alerts:**
   - Wired **exclusively after** `importInboxSmsBatchWithCheckpoint` commits in:
     - `FinanceController._executeIncomingSmsEvent` (foreground `SMS_RECEIVED`)
     - `FinanceController._executeInboxScan` (manual, permission-grant, foreground catch-up, foreground WorkManager)
     - `AppStateManager.runHeadlessBackgroundSmsScan` (terminated periodic WorkManager)
     - `AppStateManager.runHeadlessIncomingSmsProcess` (terminated `SMS_RECEIVED` direct & fallback inbox)
   - Eligible drafts require `status == SmsDraftStatus.needsReview`, `isNonLedgerNotice == false`, and `provider` in `{cbe, telebirr, boa}`. Parsing failures (`unrecognized`), ignored/OTP notices, duplicates, existing drafts, edited/reopened drafts, and failed persistence runs never emit alerts.
   - Persistent deduplication markers (`id:<draftId>`, `fp:<fingerprint>`) are stored in `app_settings` under `device_sms_notified_draft_ids_v1` (capped at 500 entries, automatically excluded from `.daywell` backups and canonical snapshots by `AppSettingsBackupPolicy`'s `device_` prefix rule). Markers are recorded both on delivery and on intentional policy suppression (category off, quiet hours, permission denied, channel blocked) so suppressed drafts never accumulate into a backlog flood.
   - Multiple new drafts in a batch collapse into **one** grouped notification (`sms-draft-review-summary`, channel `finance_sms_drafts_channel`, low importance, no sound/vibration, payload `'sms_drafts'`). Subsequent distinct single-draft arrivals replace the grouped alert cleanly in place rather than being dropped as duplicate copy.
   - Lock-screen copy is strictly generic (`"A new Finance SMS draft is ready for review."` / `"<N> new Finance SMS drafts are ready for review."`) with zero raw SMS text, account numbers, descriptions, counterparty names, references, or amounts.
   - Notifications **never** approve drafts, post transactions, or modify balances/reports/debts.

4. **Tap Routing & Web Preview Honesty:**
   - `MainDaywellScreen._drainPendingNotificationTapRoute()` routes `finance:daily_close` to Finance `Transactions` tab (index `1`, hosting `DailyFinanceCloseCard`), other `finance` payloads to `Overview` (index `0`), and `sms_drafts` to `FinanceView` with `requestedSmsDraftsNonce`, opening `FinanceSmsDraftsSheet.show(...)`.
   - Web Preview continues exposing `notification_preferences_v1.financeReminderTime` (default `20:00 EAT`) as a synced preference explicitly labeled `"Synced preference; delivered on Android"` with no browser push or fake SMS scanning.

---

## Alternatives Considered

- **Android WorkManager pre-delivery check worker at 20:00:** Unnecessary because Daywell is 100% offline-first; daily close can only be completed inside the app, so immediate OS alarm cancellation on close-commit prevents stale reminders without spawning a background Flutter engine every evening.
- **Native Kotlin SMS notification builder inside `SmsInboxScanWorker`/`SmsImmediateScanWorker`:** Unnecessary duplication because both workers already boot the headless Dart entrypoints (`smsBackgroundScanMain` / `smsBackgroundImmediateProcessMain`) where `flutter_local_notifications` is registered and `NotificationPolicyEngine` enforces unified preferences and quiet hours.

---

## Consequences & Trade-Offs

- **Positive:** Single N1 notification pipeline, zero schema changes, zero duplicate SMS alerts across `SMS_RECEIVED` + `WorkManager`, privacy-safe lock-screen text, reliable stale daily-close cancellation without background polling overhead, and zero auto-posting risk.
- **Limitations / Pending Verification:** Local Linux container lacks Flutter/Android SDK (`NO_FLUTTER_SDK`), so `stage_n3_finance_and_sms_notifications_test.dart`, `flutter analyze`, `flutter test`, and physical Android 26–34 delivery/reboot/headless-worker checks require Android CI and on-device testing. In headless WorkManager isolates where `MainActivity`'s `NotificationPlatformBridge` is unattached, `LocalNotificationService` falls back to `AndroidFlutterLocalNotificationsPlugin.areNotificationsEnabled()`.
