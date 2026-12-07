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

2. **Unify Calendar Reminders & Recurring Single-Next-Occurrence Resolution:**
   - `CalendarReminderEngine.nextOccurrenceDateForEvent` and `resolveTriggerUtc(..., nowUtc: ...)` resolve the single next future occurrence for `daily`, `weekly`, `monthly`, and `yearly` events (clamping month/year days such as `Jan 31` or `Feb 29`).
   - `CalendarController` routes active reminders through `INotificationCoordinator.scheduleCategorizedNotification` (`NotificationCategory.calendar`, `calendar_reminders_channel`, deterministic ID `'cal-evt-<eventId>'`, payload `'calendar:<eventId>'`) and prunes orphaned OS `calendar:` pending requests (`cancelStaleCalendarReminders`).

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
- **Pre-scheduling multiple recurring Calendar occurrences in OS:** Rejected to prevent Android alarm quota bloat and stale drift; scheduling only the single next future occurrence keeps `pendingNotificationRequests()` minimal and deterministic.

## Consequences & Trade-Offs

- **Positive:** Tasks and Calendar now share one persistent OS scheduling pipeline, consistent quiet-hours suppression (zero catch-up storms), accurate permission recovery, restart deduplication, and safe lock-screen/tap behavior.
- **Trade-off / Pending Verification:** Host container lacks Flutter/Android SDK (`NO_FLUTTER_SDK`); `stage_n2_tasks_calendar_notifications_test.dart`, updated `stage3a_calendar_reminders_test.dart`, `flutter analyze`, `flutter test`, and on-device Android 26–34 delivery/reboot checks await CI and physical device verification.
