# ADR-015: Daily Rhythm Notification Integration

- **Status:** `accepted` *(CI pending — Flutter/Android runtime verification requires Flutter SDK outside this container)*
- **Date / Version:** 2026-12-07 / Stage N4 (`schemaVersion = 16`, unchanged)
- **Affected Docs:** [`PROJECT_CONSTITUTION.md`](../../../PROJECT_CONSTITUTION.md), [`ADR-012`](./ADR-012-unified-android-notification-foundation.md), [`ADR-013`](./ADR-013-tasks-calendar-notification-integration.md), [`ADR-014`](./ADR-014-finance-daily-reminder-and-sms-draft-notifications.md)

---

## Context

With the centralized N1 notification foundation (`ADR-012`), N2 Tasks/Calendar reminders (`ADR-013`), and N3 Finance daily close + SMS draft notifications (`ADR-014`) in place, Daily Rhythm needed a single, quiet, consolidated daily reminder that:

1. Alerts the user once when today's Daily Rhythm routine still needs attention.
2. Uses existing `DailyRhythmEngine` completion and 15-qualifying-day streak freeze rules as the sole source of truth without inventing a parallel completion status or notification data model.
3. Complements — rather than duplicates — individual Tasks reminders and the 20:00 Finance daily close reminder.
4. Keeps lock-screen copy short and general without exposing personal checklist details.
5. Preserves backward compatibility (`ADR-007`) and Drift SQLite `schemaVersion = 16`.

---

## Decision

1. **Pure-Domain Planner (`DailyRhythmNotificationEngine`):**
   - Added `flutter_app/lib/domain/daily_rhythm/daily_rhythm_notification_engine.dart` with zero Flutter, Drift, or plugin imports.
   - Evaluates eligibility strictly via `DailyRhythmEngine.evaluateTimeline` and `DailyRhythmDayStatuses`:
     - `untouched` and `partial` on `today` (`Africa/Addis_Ababa`, `UTC+3`) are **eligible**. Partial completion (e.g., Bible study without Prayer, or Tasks confirmed with Finance `open`/`needs_reconfirmation`) never suppresses the reminder.
     - `complete` (`qualifies == true` — Faith [Bible study + Prayer], Tasks review confirmed, AND Finance closed) is **ineligible**.
     - `freeze_protected` (including past days protected under the 15-qualifying-day freeze rule), `missed`, past days (`date < today`), and future days (`date > today`) are **ineligible**. When yesterday holds a provisional streak freeze (`provisionalFreezeActive == true`), `today` itself remains eligible if `untouched`/`partial` because completing today finalizes that protection.
   - Schedules **one consolidated reminder** for the current eligible civil day (`daily-rhythm-YYYY-MM-DD`, channel `daily_rhythm_reminders_channel`, category `NotificationCategory.dailyRhythm`, payload `daily_rhythm`).
   - Strictly skips triggers `<= nowUtc` so past reminder times never generate catch-up notifications.
   - Uses lock-screen-safe copy: title `'Daily Rhythm'`, body `'Your Daily Rhythm needs attention.'`.

2. **Backward-Compatible Preference Field (`dailyRhythmReminderTime`):**
   - Extended existing `NotificationPreferences` (`notification_preferences_v1`, `schemaVersion = 1`) in both Dart and Web TypeScript with `dailyRhythmReminderTime` defaulting to `'08:00'` (`Africa/Addis_Ababa`).
   - Legacy serialized payloads omitting `dailyRhythmReminderTime` automatically default to `'08:00'`.
   - Existing `financeReminderTime` (`'20:00'`) and all N1/N2/N3 fields remain unchanged.

3. **Targeted Stale Cancellation & Reconciliation:**
   - Added `cancelStaleDailyRhythmReminders(Set<String> activeNotificationKeys)` to `INotificationCoordinator` and `LocalNotificationService` so previous-date, completed, disabled, quiet-hours-suppressed, or permission-revoked Daily Rhythm reminders are cancelled cleanly without touching Tasks, Calendar, Finance, or SMS draft reminders.
   - Reconciled `AppStateManager.syncDailyRhythmReminder()` on app initialization, resume (`AppLifecycleState.resumed`), Daily Rhythm state/date changes, notification preference/quiet-hours/permission changes, and restore/import/purge flows (`clearTrackedFirst: true`).

4. **Tap Routing & Settings UI:**
   - Tapping `daily_rhythm` (or `daily_rhythm:YYYY-MM-DD`) selects `DaywellTabId.today` via `DaywellShellController.selectTab` (avoiding duplicate stacked routes) and passes an incremented `requestedDailyRhythmFocusNonce` to `DashboardView`, which calls `Scrollable.ensureVisible` on `DashboardDailyRhythmSection` when mounted.
   - Exposed the configurable time picker inside the existing Android `NotificationsSettingsScreen` and mirrored the synced preference in Web Preview's Notifications modal with an explicit note that Android notification delivery is unavailable in Web Preview.

---

## Alternatives Considered

- **Pre-scheduling a multi-day rolling window of future Daily Rhythm reminders:** Deferred because Stage N4 explicitly specifies scheduling one reminder for the current eligible day and suppressing/cancelling on date transition without assuming unstarted future days remain incomplete while terminated.
- **Per-checklist-item reminders (Bible study, Prayer, Task review, Finance close):** Rejected to prevent notification fatigue and avoid duplicating existing Tasks and 20:00 Finance close reminders.
- **New `schemaVersion = 17` table for Daily Rhythm notifications:** Rejected; reusing `notification_preferences_v1` and `device_notification_scheduled_metadata_v1` preserves backward compatibility and zero schema churn.

---

## Consequences & Trade-Offs

- **Positive:** One calm, predictable, privacy-safe daily nudge; strict independence from Tasks/Calendar/Finance alerts; zero new permissions or background services; 100% backward compatible with existing backups and tests.
- **Trade-Off / Limitation:** Because only the current eligible civil day is armed, rolling over to a new civil day while Daywell remains completely closed waits until the next app startup/resume reconciliation to schedule that new day's reminder.
- **Verification Obligation:** Flutter unit/widget tests (`stage_n4_daily_rhythm_notifications_test.dart`) and Android API 26–34 device delivery/tap-routing checks must be run in CI or on device.
