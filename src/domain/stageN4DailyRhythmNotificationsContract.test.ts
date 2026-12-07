import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

import {
  DEFAULT_DAILY_RHYTHM_REMINDER_TIME,
  DEFAULT_FINANCE_REMINDER_TIME,
  FINANCE_REMINDER_TIMEZONE,
  createDefaultNotificationPreferences,
  normalizeNotificationPreferences,
  parseNotificationTapPayload,
  stableNotificationKey,
} from './notifications';

const repoRoot = path.resolve(process.cwd());

function readFile(relPath: string): string {
  return fs.readFileSync(path.join(repoRoot, relPath), 'utf8');
}

describe('Stage N4 — Daily Rhythm Notification Integration (Contracts & Layer Purity)', () => {
  it('1. Web NotificationPreferences defaults dailyRhythmReminderTime to 08:00 EAT while keeping financeReminderTime at 20:00 and backward compatibility', () => {
    const defaults = createDefaultNotificationPreferences();
    assert.equal(DEFAULT_DAILY_RHYTHM_REMINDER_TIME, '08:00');
    assert.equal(defaults.dailyRhythmReminderTime, '08:00');
    assert.equal(defaults.dailyRhythmEnabled, true);
    assert.equal(defaults.financeReminderTime, DEFAULT_FINANCE_REMINDER_TIME);
    assert.equal(defaults.financeReminderTime, '20:00');
    assert.equal(defaults.financeReminderTimeZone, FINANCE_REMINDER_TIMEZONE);

    // Legacy JSON without dailyRhythmReminderTime defaults safely to 08:00.
    const legacy = normalizeNotificationPreferences({
      schemaVersion: 1,
      financeReminderTime: '19:30',
      dailyRhythmEnabled: true,
    });
    assert.equal(legacy.dailyRhythmReminderTime, '08:00');
    assert.equal(legacy.financeReminderTime, '19:30');

    // Invalid time falls back safely to 08:00.
    const invalid = normalizeNotificationPreferences({
      dailyRhythmReminderTime: '99:99',
    });
    assert.equal(invalid.dailyRhythmReminderTime, '08:00');

    // Valid custom HH:mm time is preserved.
    const custom = normalizeNotificationPreferences({
      dailyRhythmReminderTime: '07:45',
    });
    assert.equal(custom.dailyRhythmReminderTime, '07:45');

    // Stable notification key & tap payload contract match Dart.
    assert.equal(
      stableNotificationKey('daily_rhythm', '2026-12-07'),
      'daily-rhythm-2026-12-07'
    );
    assert.deepEqual(parseNotificationTapPayload('daily_rhythm'), {
      category: 'daily_rhythm',
      targetType: 'daily_rhythm',
      targetId: '',
      rawPayload: 'daily_rhythm',
    });
    assert.deepEqual(parseNotificationTapPayload('daily_rhythm:2026-12-07'), {
      category: 'daily_rhythm',
      targetType: 'daily_rhythm',
      targetId: '2026-12-07',
      rawPayload: 'daily_rhythm:2026-12-07',
    });
  });

  it('2. Flutter pure-domain DailyRhythmNotificationEngine stays free of Flutter/Drift/plugin imports and enforces privacy-safe copy & eligibility rules', () => {
    const engine = readFile(
      'flutter_app/lib/domain/daily_rhythm/daily_rhythm_notification_engine.dart'
    );
    assert.doesNotMatch(engine, /package:flutter\//);
    assert.doesNotMatch(engine, /package:drift\//);
    assert.doesNotMatch(engine, /flutter_local_notifications/);
    assert.match(engine, /Your Daily Rhythm needs attention\./);
    assert.match(engine, /DailyRhythmDayStatuses\.freezeProtected/);
    assert.match(engine, /DailyRhythmDayStatuses\.complete/);
    assert.match(engine, /if \(!triggerUtc\.isAfter\(effectiveNow\)\)/);
  });

  it('3. Centralized coordinator, AppStateManager, NotificationsController, and resume/tap routing are wired cleanly', () => {
    const contracts = readFile(
      'flutter_app/lib/domain/notifications/notification_contracts.dart'
    );
    const service = readFile(
      'flutter_app/lib/services/notifications/local_notification_service.dart'
    );
    const notifController = readFile(
      'flutter_app/lib/application/notifications/notifications_controller.dart'
    );
    const appState = readFile('flutter_app/lib/ui/app_state.dart');
    const mainDart = readFile('flutter_app/lib/main.dart');
    const dashboardView = readFile(
      'flutter_app/lib/ui/screens/dashboard_view.dart'
    );

    assert.match(contracts, /cancelStaleDailyRhythmReminders\(/);
    assert.match(service, /Future<void> cancelStaleDailyRhythmReminders\(/);
    assert.match(notifController, /Future<void> setDailyRhythmReminderTime\(/);
    assert.match(appState, /Future<void> syncDailyRhythmReminder\(/);
    assert.match(appState, /_lastObservedDailyRhythmReminderTime/);
    assert.match(appState, /_lastObservedTodayDailyRhythmQualifies/);
    assert.match(appState, /cancelStaleDailyRhythmReminders\(/);
    assert.match(mainDart, /syncDailyRhythmReminder\(\)/);
    assert.match(mainDart, /requestedDailyRhythmFocusNonce/);
    assert.match(dashboardView, /requestedDailyRhythmFocusNonce/);
    assert.match(dashboardView, /Scrollable\.ensureVisible\(/);
  });

  it('4. Settings UI exposes Daily Rhythm reminder time on both Android and Web Preview with Android-only delivery note', () => {
    const androidSettings = readFile(
      'flutter_app/lib/ui/screens/notifications_settings_screen.dart'
    );
    const webApp = readFile('src/App.tsx');

    assert.match(androidSettings, /Daily Rhythm reminder/);
    assert.match(androidSettings, /setDailyRhythmReminderTime/);
    assert.match(androidSettings, /Default 08:00/);
    assert.match(webApp, /Daily Rhythm reminder/);
    assert.match(webApp, /dailyRhythmReminderTime/);
    assert.match(webApp, /Android notification delivery is unavailable in Web Preview/);
  });
});
