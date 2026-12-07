import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const repoRoot = path.resolve(process.cwd());

function readFile(relPath: string): string {
  return fs.readFileSync(path.join(repoRoot, relPath), 'utf8');
}

describe('Stage N5 — Final Notification Lifecycle, Reliability & Cross-Module Integration', () => {
  it('1. AndroidManifest declares singleTop MainActivity, POST_NOTIFICATIONS, RECEIVE_BOOT_COMPLETED, and plugin boot/update receivers without Notification Access', () => {
    const manifest = readFile('flutter_app/android/app/src/main/AndroidManifest.xml');

    assert.match(manifest, /android:launchMode="singleTop"/);
    assert.match(manifest, /android\.permission\.POST_NOTIFICATIONS/);
    assert.match(manifest, /android\.permission\.RECEIVE_BOOT_COMPLETED/);
    assert.match(
      manifest,
      /com\.dexterous\.flutterlocalnotifications\.ScheduledNotificationBootReceiver/
    );
    assert.match(manifest, /android\.intent\.action\.BOOT_COMPLETED/);
    assert.match(manifest, /android\.intent\.action\.MY_PACKAGE_REPLACED/);
    assert.match(manifest, /android\.intent\.action\.QUICKBOOT_POWERON/);
    assert.match(
      manifest,
      /com\.dexterous\.flutterlocalnotifications\.ScheduledNotificationReceiver/
    );
    assert.doesNotMatch(manifest, /BIND_NOTIFICATION_LISTENER_SERVICE/);
  });

  it('2. DailyRhythmNotificationEngine implements bounded 7-day rolling window with pure-domain isolation', () => {
    const engine = readFile(
      'flutter_app/lib/domain/daily_rhythm/daily_rhythm_notification_engine.dart'
    );
    assert.match(engine, /static const int dailyReminderWindowCount = 7;/);
    assert.match(
      engine,
      /static List<DailyRhythmReminderSpec> buildDailyReminderSpecs\(/
    );
    assert.match(engine, /if \(offset == 0\)/);
    assert.doesNotMatch(engine, /package:flutter\//);
    assert.doesNotMatch(engine, /package:drift\//);
  });

  it('3. AppStateManager tracks blockedChannelIds per category and reconciles all 4 scheduled categories on resume', () => {
    const appState = readFile('flutter_app/lib/ui/app_state.dart');
    const mainDart = readFile('flutter_app/lib/main.dart');

    assert.match(appState, /_lastObservedBlockedChannelIds/);
    assert.match(appState, /tasksChannelChanged/);
    assert.match(appState, /calendarChannelChanged/);
    assert.match(appState, /financeChannelChanged/);
    assert.match(appState, /dailyRhythmChannelChanged/);
    assert.match(
      appState,
      /DailyRhythmNotificationEngine\.buildDailyReminderSpecs\(/
    );

    // Resume lifecycle reconciles permissions + Tasks + Calendar + Finance + Daily Rhythm.
    assert.match(mainDart, /refreshPermissionStatus\(\)/);
    assert.match(mainDart, /tasksController\.syncTaskReminders\(\)/);
    assert.match(mainDart, /calendarController\.reconcileReminders\(\)/);
    assert.match(mainDart, /syncFinanceDailyReminder\(\)/);
    assert.match(mainDart, /syncDailyRhythmReminder\(\)/);
  });

  it('4. Device-local notification metadata and SMS dedupe markers stay excluded from canonical backups while user preferences are exported', () => {
    const policy = readFile(
      'flutter_app/lib/data/database/app_settings_policy.dart'
    );
    const notifModels = readFile(
      'flutter_app/lib/domain/notifications/notification_models.dart'
    );
    const finEngine = readFile(
      'flutter_app/lib/domain/finance/finance_notification_engine.dart'
    );

    assert.match(policy, /'device_'/);
    assert.match(policy, /'notification_preferences_v1'/);
    assert.match(notifModels, /'device_notification_scheduled_metadata_v1'/);
    assert.match(notifModels, /'device_notification_permission_requested_v1'/);
    assert.match(finEngine, /'device_sms_notified_draft_ids_v1'/);
  });
});
