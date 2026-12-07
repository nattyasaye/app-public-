# ADR-013: Tasks and Calendar Notification Integration via Centralized Coordinator (Stage N2)

- **Status:** accepted *(Code Implemented; Flutter/Android CI & physical device verification pending)*
- **Date / Version:** 2026-12-07 (`Stage N2`, builds on `ADR-012` without incrementing SQLite schema version)
- **Affected Docs:** [`docs/architecture/module-boundaries.md`](../module-boundaries.md), [`docs/architecture/cross-platform-parity.md`](../cross-platform-parity.md), [`docs/architecture/decisions/ADR-012-unified-android-notification-foundation.md`](./ADR-012-unified-android-notification-foundation.md)

---

## Context

Under Stage N1 (`ADR-012`), Daywell established `INotificationCoordinator`, `LocalNotificationService`, `NotificationPolicyEngine`, `NotificationsController`, persisted `notification_preferences_v1`, device-local `device_notification_scheduled_metadata_v1`, and tap routing—while keeping legacy module scheduling untouched:
- Tasks reminders (`LocalNotificationService.scheduleReminder`) relied on in-session stepped Dart `Timer`s (`_armTimerStep`), which drop whenever Android suspends or terminates the app process.
- Calendar event reminders (`LocalNotificationService.scheduleCalendarEventReminder`) already called OS `zonedSchedule`, but bypassed central category gates, `Africa/Addis_Ababa` quiet-hours evaluation, stale OS alarm cleanup, persisted metadata deduplication, and single next-occurrence scheduling for recurring events.
- Tapping a Calendar notification navigated only to the Calendar tab rather than focusing the matching occurrence date and event editor.

## Decision

1. **Upgrade Tasks Reminders to Persistent OS `zonedSchedule` (Zero In-Memory Timers):**
   - `LocalNotificationService.scheduleReminder(...)` replaces `_armTimerStep` with `scheduleCategorizedNotification` (`NotificationCategory.tasks`, `task_reminders_channel`, deterministic ID `'rem-task-<taskId>'`, `Africa/Addis_Ababa`, `AndroidScheduleMode.inexactAllowWhileIdle`, `QuietHoursHandling.suppressDuringQuietHours`).
   - `TaskReminderEngine.buildNotificationContent` produces concise, lock-screen-safe titles and timing summaries without leaking private `task.description` text.
   - `TasksController` injects `INotificationCoordinator` cleanly inside `application/` (preserving domain/application purity), skips/cancels triggers `<= nowUtc` without catch-up bursts, clears alarms immediately on completion/dismissal/archival/deletion, carries reminders over for recurring tasks (`toggleTaskWithRecurrence`) and reverses cleanly on undo, and prunes stale OS `task:` pending requests (`cancelStaleTaskReminders`).

2. **Unify Calendar Reminders & Bounded Rolling-Window Recurrence (`N2.1`):**
   - `CalendarReminderEngine.upcomingOccurrenceDatesForEvent` and `buildScheduleSpecs` schedule a bounded rolling window of future occurrences (`14` daily, `12` weekly, `6` monthly, `3` yearly; `1` for non-recurring) with month-end (`31st` -> `28/29/30` -> `31st`) and leap-day (`Feb 29` -> `Feb 28` -> `Feb 29`) clamping anchored to `event.startDate`.
   - Each recurring occurrence uses a stable per-occurrence key `'cal-evt-<eventId>-<YYYY-MM-DD>'` (non-recurring keeps `'cal-evt-<eventId>'`), occurrence-accurate notification body dates, and shared tap payload `'calendar:<eventId>'`.
   - `CalendarController` routes active specs through `INotificationCoordinator.scheduleCategorizedNotification` (`NotificationCategory.calendar`, `calendar_reminders_channel`) and prunes orphaned OS `calendar:` pending requests and obsolete occurrence metadata (`cancelStaleCalendarReminders(..., activeNotificationKeys: desiredKeys)`).
   - Because Android `ScheduledNotificationReceiver` delivers one-shot alarms while Daywell is closed without invoking Dart callbacks, the bounded rolling window ensures consecutive occurrences keep delivering without opening Daywell, and `AppStateManager`/startup/`AppLifecycleState.resumed` (`MainDaywellScreen`) replenish tail occurrences cleanly without duplicating already-armed future alarms.

3. **Policy-Reactive Reconciliation & Startup Ordering (`AppStateManager`):**
   - `AppStateManager._rehydrateAllControllers` loads `NotificationsController` **before** `TasksController` and `CalendarController` so saved category toggles, quiet hours, permission snapshot, and metadata are live prior to initial reconciliation.
   - Explicit Android permission denials (`denied`, `permanentlyDenied`, `disabledInSettings`) block OS scheduling while preserving user task/event reminder settings in SQLite; granting permission or toggling categories/quiet hours reactively reconciles active future reminders.
   - Startup recovery, canonical snapshot import, seed purge, and `.daywell` encrypted restore pass `clearTrackedFirst: true` to prune stale OS alarms cleanly.

4. **Calendar & Task Tap Routing + Web Preference Parity (`N2` Boundary):**
   - `MainDaywellScreen._drainPendingNotificationTapRoute` routes `task:<id>` to `TasksView` (`requestedTaskFocus`) and `calendar:<id>` to the event's next occurrence date and edit modal (`CalendarView` `requestedEventFocus`), falling back safely to the target tab when the item no longer exists.
   - Web Preview (`taskRemindersService.ts` & `App.tsx`) honors `notification_preferences_v1.tasksEnabled` and `isUtcInstantInQuietHours` (without catch-up delivery) while preserving foreground-only browser timer limits (`backgroundDeliverySupported: false`).
   - Finance daily check-ins, Finance SMS draft alerts, Daily Rhythm reminders, exact-alarm permissions, and cloud push remain strictly outside Stage N2.

## Alternatives Considered

- **Retaining Dart `Timer`s for Tasks or adding `WorkManager` polling for Tasks:** Rejected because OS `zonedSchedule` via `flutter_local_notifications` + boot/schedule manifest receivers already survives app termination and device reboot without background polling battery overhead.
- **Pre-scheduling unbounded occurrences vs. single next occurrence:** Pre-scheduling only 1 occurrence stops recurring Calendar reminders after a single delivery whenever Daywell remains closed because `flutter_local_notifications` does not run Dart callbacks on alarm delivery; pre-scheduling unbounded occurrences risks hitting Android `AlarmManager` quotas. A bounded rolling window (`14` daily / `12` weekly / `6` monthly / `3` yearly) replenished on startup, resume, and edits preserves month-end/leap-day clamping, quiet-hours evaluation, and quota safety.

## Consequences & Trade-Offs

- **Positive:** Tasks and Calendar now share one persistent OS scheduling pipeline, consistent quiet-hours suppression (zero catch-up storms), accurate permission recovery, restart deduplication, and safe lock-screen/tap behavior.
- **Trade-off / Pending Verification:** Host container lacks Flutter/Android SDK (`NO_FLUTTER_SDK`); `stage_n2_tasks_calendar_notifications_test.dart`, updated `stage3a_calendar_reminders_test.dart`, `flutter analyze`, `flutter test`, and on-device Android 26–34 delivery/reboot checks await CI and physical device verification.
