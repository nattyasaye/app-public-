# ADR-016: Final Notification Lifecycle, Reliability & Cross-Module Hardening

- **Status:** `accepted` *(CI pending — Flutter/Android runtime verification requires Flutter SDK outside this container)*
- **Date / Version:** 2026-12-07 / Stage N5 (`schemaVersion = 16`, unchanged)
- **Affected Docs:** [`PROJECT_CONSTITUTION.md`](../../../PROJECT_CONSTITUTION.md), [`ADR-012`](./ADR-012-unified-android-notification-foundation.md), [`ADR-013`](./ADR-013-tasks-calendar-notification-integration.md), [`ADR-014`](./ADR-014-finance-daily-reminder-and-sms-draft-notifications.md), [`ADR-015`](./ADR-015-daily-rhythm-notification-integration.md)

---

## Context

Stages N1–N4 established the centralized `LocalNotificationService` coordinator, `NotificationPolicyEngine`, `NotificationsController`, Tasks/Calendar reminders (including N2.1 rolling recurring Calendar windows), Finance daily close + privacy-safe grouped SMS draft alerts, and Daily Rhythm consolidated reminders. Stage N5 completed the end-to-end lifecycle audit across Android receivers, permission/channel recovery, timezone handling, cross-module consistency, and tap routing, resolving three verified gaps:

1. **Daily Rhythm midnight continuity (documented N4 limitation):** Scheduling only `today` meant tomorrow's 08:00 `Africa/Addis_Ababa` reminder was not armed if Daywell remained closed past midnight.
2. **Per-channel Android block/unblock recovery:** On Android 8+ (API 26+), silencing or re-enabling an individual notification channel leaves global `POST_NOTIFICATIONS` granted (`permEnabled == true`), so `AppStateManager._onNotificationsStateChanged` previously did not trigger reconciliation for the affected category upon returning from Android Settings.
3. **Uniform resume reconciliation:** `MainDaywellScreen.didChangeAppLifecycleState(AppLifecycleState.resumed)` reconciled Calendar, Finance, and Daily Rhythm, but omitted `tasksController.syncTaskReminders()`.

---

## Decision

1. **Daily Rhythm Bounded 7-Day Rolling Window (`dailyReminderWindowCount = 7`):**
   - Added `DailyRhythmNotificationEngine.buildDailyReminderSpecs(...)` (and `buildDailyReminderSpecsFromSummary(...)`), aligning with N3's 7-day Finance daily close horizon:
     - `offset == 0` (**today**): strictly gated by `DailyRhythmEngine.evaluateTimeline` + `evaluateDayEligibility(...)` (`untouched`/`partial` eligible; `complete`, `freeze_protected`, `missed` skipped).
     - `offset == 1..6` (**upcoming future days**): because Daily Rhythm completion is strictly current-day-only, future civil days are pre-armed at `preferences.dailyRhythmReminderTime` (default `08:00` `Africa/Addis_Ababa`) with stable `daily-rhythm-YYYY-MM-DD` keys **without** creating database records or claiming future completion status.
     - Triggers `<= nowUtc` are skipped (zero catch-up floods).
   - Completing today cancels **only** `daily-rhythm-<today>`, leaving tomorrow and subsequent days armed. Reopening or resuming replenishes the horizon idempotently without duplicating already-pending alarms.

2. **Retain Plugin Boot & App-Update Recovery (No Duplicate Boot Receiver):**
   - Confirmed `AndroidManifest.xml` already declares `RECEIVE_BOOT_COMPLETED` and `com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver` (`android:exported="false"`) handling `BOOT_COMPLETED`, `MY_PACKAGE_REPLACED`, `QUICKBOOT_POWERON`, and `com.htc.intent.action.QUICKBOOT_POWERON`, alongside `ScheduledNotificationReceiver`.
   - Retained `LocalNotificationService.scheduleCategorizedNotification`'s live OS check (`pendingNotificationRequests()`): if an OS restart or update drops an alarm while `device_notification_scheduled_metadata_v1` remains stored, startup/resume reconciliation detects `stillInOs == false` and re-registers the alarm without duplicates.

3. **Per-Channel Block/Unblock Recovery:**
   - Added `_lastObservedBlockedChannelIds` tracking to `AppStateManager`. When `refreshPermissionStatus()` detects a channel entering or exiting `blockedChannelIds`, only that category's scheduler reconciles (`tasksController.syncTaskReminders`, `calendarController.reconcileReminders`, `syncFinanceDailyReminder`, or `syncDailyRhythmReminder`).

4. **Uniform Resume Reconciliation:**
   - Added `tasksController.syncTaskReminders()` to `MainDaywellScreen.didChangeAppLifecycleState(AppLifecycleState.resumed)` so all four scheduled categories reconcile idempotently on resume alongside `refreshPermissionStatus()` and foreground SMS catch-up scanning.

5. **Device-Local Metadata Backup Exclusion Preserved:**
   - Confirmed `AppSettingsBackupPolicy` exports `notification_preferences_v1` while excluding `device_notification_scheduled_metadata_v1`, `device_notification_permission_requested_v1`, and `device_sms_notified_draft_ids_v1` via the `device_` prefix policy.

---

## Alternatives Considered

- **Custom Kotlin `BOOT_COMPLETED` / `MY_PACKAGE_REPLACED` receiver launching a headless Flutter engine:** Rejected as unnecessary duplication; `flutter_local_notifications`'s native `ScheduledNotificationBootReceiver` already re-registers persisted alarms without booting Dart on device unlock, and startup/resume reconciliation handles any OEM-dropped alarms.
- **WorkManager midnight alarm arming for Daily Rhythm:** Rejected in favor of the deterministic 7-day rolling window, avoiding extra background wakeups and staying consistent with N2.1 and N3.

---

## Consequences & Trade-Offs

- **Positive:** All five notification categories now share a cohesive, offline-first, idempotent lifecycle with midnight continuity, single-channel recovery, reboot/update resilience, privacy-safe copy, and zero duplicate routes (`MainActivity` `singleTop` + `DaywellShellController.selectTab`).
- **Trade-Off / Horizon Limit:** Rolling windows (7 days for Finance daily close and Daily Rhythm, bounded horizon for recurring Calendar events) require the user to open Daywell at least once within the horizon to replenish subsequent occurrences.
- **Verification Obligation:** Flutter tests (`stage_n1`–`stage_n5`), `flutter analyze`, Android Gradle compilation, and physical Android 26–34 device checks (reboot, `MY_PACKAGE_REPLACED`, channel blocking, Doze/OEM battery optimization, cold-start tap routing) remain required in CI and on real hardware.
