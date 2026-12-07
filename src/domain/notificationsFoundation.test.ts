import { afterEach, beforeEach, describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {
  countEnabledCategories,
  createDefaultNotificationPreferences,
  DEFAULT_FINANCE_REMINDER_TIME,
  DEFAULT_QUIET_HOURS_END,
  DEFAULT_QUIET_HOURS_START,
  deterministicNotificationId,
  FINANCE_REMINDER_TIMEZONE,
  isCategoryEnabled,
  isMinuteInQuietHours,
  isUtcInstantInQuietHours,
  nextAllowedUtcAfterQuietHours,
  NOTIFICATION_CATEGORY_METADATA,
  NOTIFICATION_PREFERENCES_SETTING_KEY,
  normalizeNotificationPreferences,
  parseNotificationPreferencesJson,
  parseNotificationTapPayload,
  resolvePermissionStatus,
  setCategoryEnabled,
  stableNotificationKey,
} from './notifications';
import { notificationsService } from '../services/notificationsService';
import { SharedStateBridge } from '../services/sharedStateBridge';
import { createTaskRecord } from './taskOperations';
import { taskRemindersService, WebTaskReminderAlert } from '../services/taskRemindersService';

function installMockBrowserGlobals() {
  const store = new Map<string, string>();
  const events: string[] = [];

  (globalThis as unknown as { localStorage: Storage }).localStorage = {
    get length() {
      return store.size;
    },
    clear() {
      store.clear();
    },
    getItem(key: string) {
      return store.has(key) ? store.get(key)! : null;
    },
    key(index: number) {
      return Array.from(store.keys())[index] ?? null;
    },
    removeItem(key: string) {
      store.delete(key);
    },
    setItem(key: string, value: string) {
      store.set(key, String(value));
    },
  };

  (globalThis as unknown as { window: Record<string, unknown> }).window = {
    dispatchEvent(evt: { type?: string }) {
      if (evt?.type) events.push(evt.type);
      return true;
    },
  };

  (globalThis as unknown as { CustomEvent: unknown }).CustomEvent = class {
    type: string;
    constructor(type: string) {
      this.type = type;
    }
  };

  return { store, events };
}

describe('N1 Unified Android Notification Foundation (Web Domain & Sync Parity)', () => {
  const originalLocalStorage = (globalThis as unknown as { localStorage?: Storage }).localStorage;
  const originalWindow = (globalThis as unknown as { window?: unknown }).window;
  const originalCustomEvent = (globalThis as unknown as { CustomEvent?: unknown }).CustomEvent;

  beforeEach(() => {
    installMockBrowserGlobals();
  });

  afterEach(() => {
    if (originalLocalStorage !== undefined) {
      (globalThis as unknown as { localStorage: Storage }).localStorage = originalLocalStorage;
    } else {
      delete (globalThis as unknown as { localStorage?: Storage }).localStorage;
    }
    if (originalWindow !== undefined) {
      (globalThis as unknown as { window: unknown }).window = originalWindow;
    } else {
      delete (globalThis as unknown as { window?: unknown }).window;
    }
    if (originalCustomEvent !== undefined) {
      (globalThis as unknown as { CustomEvent: unknown }).CustomEvent = originalCustomEvent;
    } else {
      delete (globalThis as unknown as { CustomEvent?: unknown }).CustomEvent;
    }
  });

  it('provides restrained channels for all 5 categories and sensible default preferences', () => {
    assert.equal(NOTIFICATION_CATEGORY_METADATA.length, 5);
    assert.deepEqual(
      NOTIFICATION_CATEGORY_METADATA.map((c) => c.channelId),
      [
        'task_reminders_channel',
        'calendar_reminders_channel',
        'commitment_reminders_channel',
        'finance_sms_drafts_channel',
        'daily_rhythm_reminders_channel',
      ]
    );

    const defaults = createDefaultNotificationPreferences();
    assert.equal(defaults.tasksEnabled, true);
    assert.equal(defaults.calendarEnabled, true);
    assert.equal(defaults.financeEnabled, true);
    assert.equal(defaults.smsDraftsEnabled, true);
    assert.equal(defaults.dailyRhythmEnabled, true);
    assert.equal(defaults.quietHoursEnabled, false);
    assert.equal(defaults.quietHoursStart, DEFAULT_QUIET_HOURS_START);
    assert.equal(defaults.quietHoursEnd, DEFAULT_QUIET_HOURS_END);
    assert.equal(defaults.financeReminderTime, DEFAULT_FINANCE_REMINDER_TIME);
    assert.equal(defaults.financeReminderTime, '20:00');
    assert.equal(defaults.financeReminderTimeZone, FINANCE_REMINDER_TIMEZONE);
    assert.equal(countEnabledCategories(defaults), 5);
  });

  it('normalizes malformed JSON and updates category toggles safely', () => {
    const fallback = parseNotificationPreferencesJson('{not valid json');
    assert.deepEqual(fallback, createDefaultNotificationPreferences());

    const sanitized = normalizeNotificationPreferences({
      tasksEnabled: false,
      quietHoursEnabled: true,
      quietHoursStart: '99:99',
      quietHoursEnd: '06:30',
      financeReminderTime: 'bad',
      financeReminderTimeZone: 'America/New_York',
    });
    assert.equal(sanitized.tasksEnabled, false);
    assert.equal(sanitized.quietHoursEnabled, true);
    assert.equal(sanitized.quietHoursStart, '22:00');
    assert.equal(sanitized.quietHoursEnd, '06:30');
    assert.equal(sanitized.financeReminderTime, '20:00');
    assert.equal(sanitized.financeReminderTimeZone, 'Africa/Addis_Ababa');

    const toggled = setCategoryEnabled(sanitized, 'sms_drafts', false);
    assert.equal(isCategoryEnabled(toggled, 'sms_drafts'), false);
    assert.equal(countEnabledCategories(toggled), 3);
  });

  it('resolves Android API 33+ and legacy permission states accurately', () => {
    assert.equal(
      resolvePermissionStatus({
        sdkInt: 34,
        areNotificationsEnabled: false,
        postNotificationsGranted: false,
        requestedBefore: false,
        shouldShowRationale: false,
      }),
      'notRequested'
    );

    assert.equal(
      resolvePermissionStatus({
        sdkInt: 34,
        areNotificationsEnabled: false,
        postNotificationsGranted: false,
        requestedBefore: true,
        shouldShowRationale: true,
      }),
      'denied'
    );

    assert.equal(
      resolvePermissionStatus({
        sdkInt: 34,
        areNotificationsEnabled: false,
        postNotificationsGranted: false,
        requestedBefore: true,
        shouldShowRationale: false,
      }),
      'permanentlyDenied'
    );

    assert.equal(
      resolvePermissionStatus({
        sdkInt: 34,
        areNotificationsEnabled: false,
        postNotificationsGranted: true,
        requestedBefore: true,
        shouldShowRationale: false,
      }),
      'disabledInSettings'
    );

    assert.equal(
      resolvePermissionStatus({
        sdkInt: 34,
        areNotificationsEnabled: true,
        postNotificationsGranted: true,
        requestedBefore: true,
        shouldShowRationale: false,
      }),
      'enabled'
    );

    assert.equal(
      resolvePermissionStatus({
        sdkInt: 31,
        areNotificationsEnabled: false,
        postNotificationsGranted: true,
        requestedBefore: false,
        shouldShowRationale: false,
      }),
      'disabledInSettings'
    );
  });

  it('evaluates Ethiopia UTC+3 quiet hours across midnight and same-day windows cleanly', () => {
    const overnight = { enabled: true, startTime: '22:00', endTime: '07:00' };
    // 22:00 EAT == 19:00 UTC
    assert.equal(isUtcInstantInQuietHours(new Date('2026-12-01T19:00:00.000Z'), overnight), true);
    // 06:59 EAT == 03:59 UTC
    assert.equal(isUtcInstantInQuietHours(new Date('2026-12-02T03:59:00.000Z'), overnight), true);
    // 07:00 EAT == 04:00 UTC (exact boundary is allowed)
    assert.equal(isUtcInstantInQuietHours(new Date('2026-12-02T04:00:00.000Z'), overnight), false);
    // 21:59 EAT == 18:59 UTC (just before start)
    assert.equal(isUtcInstantInQuietHours(new Date('2026-12-01T18:59:00.000Z'), overnight), false);

    // Deferring 23:30 EAT (20:30 UTC Dec 1) lands at 07:00 EAT (04:00 UTC Dec 2)
    const nextAllowed = nextAllowedUtcAfterQuietHours(
      new Date('2026-12-01T20:30:00.000Z'),
      overnight
    );
    assert.equal(nextAllowed.toISOString(), '2026-12-02T04:00:00.000Z');

    // Same-day quiet window 13:00 -> 15:00
    const afternoon = { enabled: true, startTime: '13:00', endTime: '15:00' };
    assert.equal(isMinuteInQuietHours(13 * 60, afternoon), true);
    assert.equal(isMinuteInQuietHours(14 * 60 + 59, afternoon), true);
    assert.equal(isMinuteInQuietHours(15 * 60, afternoon), false);

    // Equal start and end is treated as inactive
    assert.equal(
      isMinuteInQuietHours(10 * 60, { enabled: true, startTime: '22:00', endTime: '22:00' }),
      false
    );
  });

  it('produces deterministic IDs, preserves existing key prefixes, and parses tap payloads', () => {
    const id1 = deterministicNotificationId('rem-task-task-123');
    const id2 = deterministicNotificationId('rem-task-task-123');
    assert.equal(id1, id2);
    assert.ok(id1 > 0 && id1 <= 0x7fffffff);

    assert.equal(stableNotificationKey('tasks', 't1'), 'rem-task-t1');
    assert.equal(stableNotificationKey('tasks', 'rem-task-t1'), 'rem-task-t1');
    assert.equal(stableNotificationKey('calendar', 'evt-1'), 'cal-evt-evt-1');
    assert.equal(stableNotificationKey('calendar', 'cal-evt-evt-1'), 'cal-evt-evt-1');
    assert.equal(stableNotificationKey('sms_drafts', 'd1'), 'sms-draft-d1');
    assert.equal(stableNotificationKey('daily_rhythm', '2026-12-01'), 'daily-rhythm-2026-12-01');

    assert.deepEqual(parseNotificationTapPayload('task:t-42'), {
      category: 'tasks',
      targetType: 'task',
      targetId: 't-42',
      rawPayload: 'task:t-42',
    });
    assert.deepEqual(parseNotificationTapPayload('calendar:evt-9'), {
      category: 'calendar',
      targetType: 'calendar_event',
      targetId: 'evt-9',
      rawPayload: 'calendar:evt-9',
    });
    assert.deepEqual(parseNotificationTapPayload('finance'), {
      category: 'finance',
      targetType: 'finance',
      targetId: '',
      rawPayload: 'finance',
    });
    assert.deepEqual(parseNotificationTapPayload('sms_drafts:draft-5'), {
      category: 'sms_drafts',
      targetType: 'sms_drafts',
      targetId: 'draft-5',
      rawPayload: 'sms_drafts:draft-5',
    });
    assert.deepEqual(parseNotificationTapPayload('daily_rhythm'), {
      category: 'daily_rhythm',
      targetType: 'daily_rhythm',
      targetId: '',
      rawPayload: 'daily_rhythm',
    });
    assert.equal(parseNotificationTapPayload('unknown:123'), null);
  });

  it('persists preferences cleanly and preserves notification_preferences_v1 across SharedStateBridge exchange', () => {
    const saved = notificationsService.savePreferences({
      ...createDefaultNotificationPreferences(),
      smsDraftsEnabled: false,
      quietHoursEnabled: true,
      quietHoursStart: '21:30',
      quietHoursEnd: '06:45',
      financeReminderTime: '19:30',
    });
    assert.equal(saved.smsDraftsEnabled, false);
    assert.equal(saved.quietHoursEnabled, true);
    assert.equal(saved.financeReminderTime, '19:30');

    const exportedJson = SharedStateBridge.exportToAndroidJson();
    const exported = JSON.parse(exportedJson) as {
      appSettings?: Array<{ key: string; value: string }>;
    };
    const prefEntry = exported.appSettings?.find(
      (entry) => entry.key === NOTIFICATION_PREFERENCES_SETTING_KEY
    );
    assert.ok(prefEntry, 'notification_preferences_v1 should be included in canonical export');

    localStorage.clear();
    const importRes = SharedStateBridge.importFromAndroidJson(exportedJson);
    assert.equal(importRes.success, true);

    const reloaded = notificationsService.loadPreferences();
    assert.equal(reloaded.smsDraftsEnabled, false);
    assert.equal(reloaded.quietHoursEnabled, true);
    assert.equal(reloaded.quietHoursStart, '21:30');
    assert.equal(reloaded.quietHoursEnd, '06:45');
    assert.equal(reloaded.financeReminderTime, '19:30');
  });

  it('keeps Web Notifications modal honest about browser vs Android capabilities', () => {
    const appSource = fs.readFileSync(path.resolve('src/App.tsx'), 'utf8');
    assert.match(appSource, /Notifications &(?:amp;)? [Rr]eminders/);
    assert.match(appSource, /Unsupported in Web Preview/);
    assert.match(appSource, /20:00 EAT|financeReminderTime/);
    assert.match(appSource, /Quiet hours/);
  });

  it('N2 Web parity: taskRemindersService enforces tasksEnabled and quiet hours without catch-up floods', () => {
    taskRemindersService.resetSchedulerStateForTesting();
    try {
      const created = createTaskRecord(
        {
          id: 'n2-web-task-1',
          title: 'Evening check-in',
          dueDate: '2026-12-01',
          hasReminder: true,
        },
        new Date('2026-12-01T06:00:00.000Z')
      );
      assert.ok(created.ok);
      const task = created.task;
      localStorage.setItem('daywell_tasks', JSON.stringify([task]));

      // Reminder at 23:00 EAT (20:00 UTC), now is 12:00 UTC (15:00 EAT)
      const quietTriggerIso = '2026-12-01T20:00:00.000Z';
      const nowOutsideQuiet = new Date('2026-12-01T12:00:00.000Z');
      taskRemindersService.setTaskReminder(task, quietTriggerIso, {
        emitSync: false,
        nowUtc: nowOutsideQuiet,
      });
      assert.equal(taskRemindersService.getActiveScheduledTimerCount(), 1);

      // Turning quiet hours ON (22:00-07:00 EAT) suppresses the 23:00 EAT timer cleanly
      notificationsService.savePreferences({
        ...createDefaultNotificationPreferences(),
        quietHoursEnabled: true,
        quietHoursStart: '22:00',
        quietHoursEnd: '07:00',
      });
      const countWhileQuiet = taskRemindersService.syncWebTaskNotifications({
        tasks: [task],
        nowUtc: nowOutsideQuiet,
      });
      assert.equal(countWhileQuiet, 0);
      assert.equal(taskRemindersService.getActiveScheduledTimerCount(), 0);

      // If due within grace window DURING quiet hours, zero catch-up/immediate delivery occurs
      const dueAlerts: WebTaskReminderAlert[] = [];
      taskRemindersService.setReminderDueListener((a) => dueAlerts.push(a));
      taskRemindersService.syncWebTaskNotifications({
        tasks: [task],
        nowUtc: new Date('2026-12-01T20:01:00.000Z'), // 23:01 EAT
      });
      assert.equal(dueAlerts.length, 0);

      // Disabling tasks category cancels timers and re-enabling + disabling quiet hours re-arms future items
      notificationsService.savePreferences({
        ...createDefaultNotificationPreferences(),
        tasksEnabled: false,
        quietHoursEnabled: false,
      });
      assert.equal(
        taskRemindersService.syncWebTaskNotifications({
          tasks: [task],
          nowUtc: nowOutsideQuiet,
        }),
        0
      );

      notificationsService.savePreferences({
        ...createDefaultNotificationPreferences(),
        tasksEnabled: true,
        quietHoursEnabled: false,
      });
      assert.equal(
        taskRemindersService.syncWebTaskNotifications({
          tasks: [task],
          nowUtc: nowOutsideQuiet,
        }),
        1
      );
      assert.equal(taskRemindersService.getActiveScheduledTimerCount(), 1);
    } finally {
      taskRemindersService.resetSchedulerStateForTesting();
      localStorage.clear();
    }
  });
});
