# ADR-012: Unified Android Notification Foundation, Permission Diagnostics, and Centralized Preferences (Stage N1)

- **Status:** accepted *(Code Implemented; Flutter/Android CI & physical device verification pending)*
- **Date / Version:** 2026-12-07 (`Stage N1`, no SQLite schema increment; uses `AppSettings` `notification_preferences_v1` & `device_notification_scheduled_metadata_v1`)
- **Affected Docs:** [`docs/architecture/module-boundaries.md`](../module-boundaries.md), [`docs/architecture/data-and-persistence.md`](../data-and-persistence.md), [`docs/architecture/ui-design-system.md`](../ui-design-system.md), [`docs/architecture/cross-platform-parity.md`](../cross-platform-parity.md)

---

## Context

Daywell accumulated fragmented local notification behavior across modules:
- Calendar event reminders scheduled via `flutter_local_notifications` `zonedSchedule` under `calendar_reminders_channel` in `Africa/Addis_Ababa`.
- Tasks reminders scheduled via in-session Dart `Timer`s under `task_reminders_channel` (`rem-task-<id>`).
- Finance due-commitment checks using `commitment_reminders_channel`.
- Upcoming N2+ notification triggers (Tasks, Calendar, daily Finance check-in at `20:00 EAT`, SMS draft review alerts, and Daily Rhythm check-ins) needed a single coherent foundation for permissions, channels, quiet hours, duplicate prevention, tap routing, and user preferences—without duplicating module business rules or changing SQLite table schemas unnecessarily.
- Android 13+ (`API 33+`) also creates a UX pitfall: `NotificationManagerCompat.areNotificationsEnabled()` returns `false` before `POST_NOTIFICATIONS` has ever been requested, which naively misclassifies a fresh install as "disabled in settings" and does not detect permanent denial or blocked channels.

## Decision

1. **Central Notification Manager & Pure Domain Policy Engine (Layer-Pure):**
   - Pure domain layer (`flutter_app/lib/domain/notifications/` & `src/domain/notifications.ts`) defines `NotificationCategory` (`tasks`, `calendar`, `finance`, `smsDrafts`, `dailyRhythm`), `NotificationChannelCatalog` (preserving legacy `task_reminders_channel`, `calendar_reminders_channel`, `commitment_reminders_channel`, `custom_reminders_channel` while adding `finance_sms_drafts_channel` and `daily_rhythm_reminders_channel` with restrained non-alarm defaults), `NotificationPreferences`, `QuietHoursConfig`, `ScheduledNotificationMetadata`, `INotificationCoordinator`, and `NotificationPolicyEngine`.
   - `LocalNotificationService` implements both `ICalendarNotificationService` and `INotificationCoordinator`, preserving backward compatibility with existing `INotificationService` doubles while enforcing category gates, channel blocks, duplicate signature suppression, quiet hours (without catch-up floods), and tap payload broadcast + cold-start launch detection.
   - `NotificationsController` (`flutter_app/lib/application/notifications/`) owns state, lifecycle permission refresh, category cancellation on toggle-off, quiet hours updates, Finance daily reminder time (`20:00` `Africa/Addis_Ababa` default), and pending tap route delivery to `MainDaywellScreen`.

2. **Accurate Android Permission Diagnostics & Native Settings Bridge (`NotificationPlatformBridge.kt`):**
   - Expose `MethodChannel('com.example.personalmanagement/notifications')` in `MainActivity.kt` implementing `getPermissionDiagnostics`, `requestNotificationPermission`, and `openNotificationSettings`.
   - `NotificationPolicyEngine.resolvePermissionSnapshot` distinguishes 5 states accurately: `enabled`, `notRequested`, `denied`, `permanentlyDenied`, and `disabledInSettings`, while surfacing `blockedChannelIds`, `isBackgroundRestricted`, and `isIgnoringBatteryOptimizations`.
   - When `permanentlyDenied` or `disabledInSettings`, `NotificationsController.requestPermission()` does not re-trigger useless OS dialogs and the Settings UI offers a direct `Open Android settings` action. `MainDaywellScreen.didChangeAppLifecycleState(AppLifecycleState.resumed)` refreshes permission state automatically when returning from OS settings.

3. **Backup-Safe `AppSettings` Persistence (No Schema Migration Required):**
   - Store user preferences in `app_settings` under `notification_preferences_v1` (`AppSettingsBackupPolicy.documentedUserOwnedKeys`) so category switches, quiet hours, and Finance reminder time (`20:00 EAT`) survive backups and Web/Android `SharedStateBridge` snapshots.
   - Store device-local active OS schedule tracking under `device_notification_scheduled_metadata_v1`, automatically excluded from snapshots and backups by the `device_` prefix policy in `AppSettingsBackupPolicy`.

4. **Restrained Quiet Hours & Anti-Flood Policy:**
   - Quiet hours evaluate in Ethiopia civil time (`Africa/Addis_Ababa`, `UTC+3`, zero DST), supporting midnight-crossing ranges such as `22:00`–`07:00`.
   - Default `QuietHoursHandling.suppressDuringQuietHours` suppresses alerts during quiet hours rather than queuing catch-up bursts when quiet hours end; scheduled triggers configured with `deferFutureTriggerToEnd` shift cleanly to the quiet-hours end instant.

5. **Strict Stage Boundary (`N1` Only):**
   - N1 establishes the centralized foundation, native permission bridge, preferences persistence, tap routing, and centralized Settings UI (`NotificationsSettingsScreen` / Web Notifications modal). Module-specific notification behaviors for Tasks, Calendar expansions, Finance daily check-ins, SMS draft alerts, and Daily Rhythm check-ins remain deferred to N2+.
   - No `BIND_NOTIFICATION_LISTENER_SERVICE`, no exact-alarm (`SCHEDULE_EXACT_ALARM`) requirement, no browser push servers, and no background Web delivery are added.

## Alternatives Considered

- **Adding a dedicated Drift SQLite table (`v17`):** Unnecessary for a single normalized user preferences document and device-local metadata list; using `app_settings` with `AppSettingsBackupPolicy` avoids schema migration churn while preserving backup portability for user settings and local isolation for `device_*` tracking.
- **Rebuilding Calendar & Task reminders inside N1:** Explicitly avoided to preserve stability of existing `zonedSchedule` Calendar reminders and Tasks timer reminders while layering central policy gates compatibly underneath them.

## Consequences & Trade-Offs

- **Positive:** Single policy gate for all 5 future notification categories, accurate API 33+ permission UX, cross-platform preference portability via `notification_preferences_v1`, zero regression to existing Calendar/Tasks reminders, and zero hardcoded hex/`Colors.*` violations.
- **Trade-off / Pending Verification:** Kotlin (`NotificationPlatformBridge.kt` / `MainActivity.kt`), `flutter analyze`, and `flutter test` require Android CI and physical API 26–34 device testing (`NO_FLUTTER_SDK` in local Linux container).
