import { DayTimeOfDay, LocalDateTime } from './date';

export type NotificationCategory =
  | 'tasks'
  | 'calendar'
  | 'finance'
  | 'sms_drafts'
  | 'daily_rhythm';

export const NOTIFICATION_PREFERENCES_SETTING_KEY = 'notification_preferences_v1';
export const DEFAULT_QUIET_HOURS_START = '22:00';
export const DEFAULT_QUIET_HOURS_END = '07:00';
export const DEFAULT_FINANCE_REMINDER_TIME = '20:00';
export const DEFAULT_DAILY_RHYTHM_REMINDER_TIME = '08:00';
export const FINANCE_REMINDER_TIMEZONE = 'Africa/Addis_Ababa';

export const NOTIFICATION_CATEGORY_METADATA: ReadonlyArray<{
  id: NotificationCategory;
  label: string;
  description: string;
  channelId: string;
}> = [
  {
    id: 'tasks',
    label: 'Tasks',
    description: 'Task reminders and due check-ins.',
    channelId: 'task_reminders_channel',
  },
  {
    id: 'calendar',
    label: 'Calendar',
    description: 'Upcoming Calendar event alerts.',
    channelId: 'calendar_reminders_channel',
  },
  {
    id: 'finance',
    label: 'Finance',
    description: 'Daily Finance review and due commitment reminders.',
    channelId: 'commitment_reminders_channel',
  },
  {
    id: 'sms_drafts',
    label: 'SMS drafts',
    description: 'Alerts when new bank SMS drafts need review.',
    channelId: 'finance_sms_drafts_channel',
  },
  {
    id: 'daily_rhythm',
    label: 'Daily Rhythm',
    description: 'Gentle check-ins for your daily focus rhythm.',
    channelId: 'daily_rhythm_reminders_channel',
  },
];

export type NotificationPermissionStatus =
  | 'enabled'
  | 'notRequested'
  | 'denied'
  | 'permanentlyDenied'
  | 'disabledInSettings';

export interface NotificationPermissionDiagnostics {
  sdkInt: number;
  areNotificationsEnabled: boolean;
  postNotificationsGranted: boolean;
  requestedBefore: boolean;
  shouldShowRationale: boolean;
  isIgnoringBatteryOptimizations?: boolean;
  isBackgroundRestricted?: boolean;
  blockedChannelIds?: string[];
}

export interface NotificationPreferences {
  schemaVersion: number;
  tasksEnabled: boolean;
  calendarEnabled: boolean;
  financeEnabled: boolean;
  smsDraftsEnabled: boolean;
  dailyRhythmEnabled: boolean;
  quietHoursEnabled: boolean;
  quietHoursStart: string;
  quietHoursEnd: string;
  financeReminderTime: string;
  dailyRhythmReminderTime: string;
  financeReminderTimeZone: string;
}

export interface QuietHoursConfig {
  enabled: boolean;
  startTime: string;
  endTime: string;
}

export interface NotificationTapRoute {
  category: NotificationCategory;
  targetType: string;
  targetId: string;
  rawPayload: string;
}

export function createDefaultNotificationPreferences(): NotificationPreferences {
  return {
    schemaVersion: 1,
    tasksEnabled: true,
    calendarEnabled: true,
    financeEnabled: true,
    smsDraftsEnabled: true,
    dailyRhythmEnabled: true,
    quietHoursEnabled: false,
    quietHoursStart: DEFAULT_QUIET_HOURS_START,
    quietHoursEnd: DEFAULT_QUIET_HOURS_END,
    financeReminderTime: DEFAULT_FINANCE_REMINDER_TIME,
    dailyRhythmReminderTime: DEFAULT_DAILY_RHYTHM_REMINDER_TIME,
    financeReminderTimeZone: FINANCE_REMINDER_TIMEZONE,
  };
}

export function normalizeHhMm(raw: unknown, fallback: string): string {
  if (typeof raw === 'string') {
    const parsed = DayTimeOfDay.tryParse(raw);
    if (parsed) return parsed.toIsoString();
  }
  const fb = DayTimeOfDay.tryParse(fallback);
  return fb ? fb.toIsoString() : DEFAULT_FINANCE_REMINDER_TIME;
}

export function normalizeNotificationPreferences(raw: unknown): NotificationPreferences {
  const defaults = createDefaultNotificationPreferences();
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    return defaults;
  }
  const obj = raw as Record<string, unknown>;
  return {
    schemaVersion:
      typeof obj.schemaVersion === 'number' && Number.isInteger(obj.schemaVersion)
        ? obj.schemaVersion
        : 1,
    tasksEnabled: typeof obj.tasksEnabled === 'boolean' ? obj.tasksEnabled : true,
    calendarEnabled: typeof obj.calendarEnabled === 'boolean' ? obj.calendarEnabled : true,
    financeEnabled: typeof obj.financeEnabled === 'boolean' ? obj.financeEnabled : true,
    smsDraftsEnabled: typeof obj.smsDraftsEnabled === 'boolean' ? obj.smsDraftsEnabled : true,
    dailyRhythmEnabled:
      typeof obj.dailyRhythmEnabled === 'boolean' ? obj.dailyRhythmEnabled : true,
    quietHoursEnabled:
      typeof obj.quietHoursEnabled === 'boolean' ? obj.quietHoursEnabled : false,
    quietHoursStart: normalizeHhMm(obj.quietHoursStart, DEFAULT_QUIET_HOURS_START),
    quietHoursEnd: normalizeHhMm(obj.quietHoursEnd, DEFAULT_QUIET_HOURS_END),
    financeReminderTime: normalizeHhMm(
      obj.financeReminderTime,
      DEFAULT_FINANCE_REMINDER_TIME
    ),
    dailyRhythmReminderTime: normalizeHhMm(
      obj.dailyRhythmReminderTime,
      DEFAULT_DAILY_RHYTHM_REMINDER_TIME
    ),
    financeReminderTimeZone: FINANCE_REMINDER_TIMEZONE,
  };
}

export function parseNotificationPreferencesJson(raw: string | null | undefined): NotificationPreferences {
  if (!raw || !raw.trim()) {
    return createDefaultNotificationPreferences();
  }
  try {
    return normalizeNotificationPreferences(JSON.parse(raw));
  } catch {
    return createDefaultNotificationPreferences();
  }
}

export function isCategoryEnabled(
  prefs: NotificationPreferences,
  category: NotificationCategory
): boolean {
  switch (category) {
    case 'tasks':
      return prefs.tasksEnabled;
    case 'calendar':
      return prefs.calendarEnabled;
    case 'finance':
      return prefs.financeEnabled;
    case 'sms_drafts':
      return prefs.smsDraftsEnabled;
    case 'daily_rhythm':
      return prefs.dailyRhythmEnabled;
  }
}

export function setCategoryEnabled(
  prefs: NotificationPreferences,
  category: NotificationCategory,
  enabled: boolean
): NotificationPreferences {
  switch (category) {
    case 'tasks':
      return { ...prefs, tasksEnabled: enabled };
    case 'calendar':
      return { ...prefs, calendarEnabled: enabled };
    case 'finance':
      return { ...prefs, financeEnabled: enabled };
    case 'sms_drafts':
      return { ...prefs, smsDraftsEnabled: enabled };
    case 'daily_rhythm':
      return { ...prefs, dailyRhythmEnabled: enabled };
  }
}

export function countEnabledCategories(prefs: NotificationPreferences): number {
  let count = 0;
  if (prefs.tasksEnabled) count += 1;
  if (prefs.calendarEnabled) count += 1;
  if (prefs.financeEnabled) count += 1;
  if (prefs.smsDraftsEnabled) count += 1;
  if (prefs.dailyRhythmEnabled) count += 1;
  return count;
}

export function deterministicNotificationId(key: string): number {
  let hash = 0x811c9dc5;
  for (let i = 0; i < key.length; i += 1) {
    hash ^= key.charCodeAt(i);
    hash = Math.imul(hash, 0x01000193) >>> 0;
  }
  const positive = hash & 0x7fffffff;
  return positive === 0 ? 1 : positive;
}

export function stableNotificationKey(
  category: NotificationCategory,
  entityId: string
): string {
  const trimmed = entityId.trim();
  switch (category) {
    case 'tasks':
      return trimmed.startsWith('rem-task-') ? trimmed : `rem-task-${trimmed}`;
    case 'calendar':
      return trimmed.startsWith('cal-evt-') ? trimmed : `cal-evt-${trimmed}`;
    case 'finance':
      return trimmed.startsWith('fin-') || trimmed.startsWith('commitment-')
        ? trimmed
        : `fin-rem-${trimmed}`;
    case 'sms_drafts':
      return trimmed.startsWith('sms-draft-') ? trimmed : `sms-draft-${trimmed}`;
    case 'daily_rhythm':
      return trimmed.startsWith('daily-rhythm-') ? trimmed : `daily-rhythm-${trimmed}`;
  }
}

export function resolvePermissionStatus(
  diag: NotificationPermissionDiagnostics
): NotificationPermissionStatus {
  if (diag.sdkInt >= 33) {
    if (diag.postNotificationsGranted) {
      return diag.areNotificationsEnabled ? 'enabled' : 'disabledInSettings';
    }
    if (!diag.requestedBefore) return 'notRequested';
    if (diag.shouldShowRationale) return 'denied';
    return 'permanentlyDenied';
  }
  return diag.areNotificationsEnabled ? 'enabled' : 'disabledInSettings';
}

export function isMinuteInQuietHours(
  minuteOfDay: number,
  config: QuietHoursConfig
): boolean {
  if (!config.enabled) return false;
  const start = DayTimeOfDay.tryParse(config.startTime);
  const end = DayTimeOfDay.tryParse(config.endTime);
  if (!start || !end) return false;
  const startMin = start.totalMinutes;
  const endMin = end.totalMinutes;
  if (startMin === endMin) return false;
  if (startMin < endMin) {
    return minuteOfDay >= startMin && minuteOfDay < endMin;
  }
  return minuteOfDay >= startMin || minuteOfDay < endMin;
}

export function isUtcInstantInQuietHours(
  utcDate: Date,
  config: QuietHoursConfig
): boolean {
  if (!config.enabled) return false;
  const local = LocalDateTime.fromUtcInstant(utcDate);
  return isMinuteInQuietHours(local.hour * 60 + local.minute, config);
}

export function nextAllowedUtcAfterQuietHours(
  utcDate: Date,
  config: QuietHoursConfig
): Date {
  if (!isUtcInstantInQuietHours(utcDate, config)) {
    return new Date(utcDate.getTime());
  }
  const end = DayTimeOfDay.tryParse(config.endTime) ?? new DayTimeOfDay(7, 0);
  const local = LocalDateTime.fromUtcInstant(utcDate);
  const currentMinute = local.hour * 60 + local.minute;
  const targetDate =
    currentMinute < end.totalMinutes ? local.date : local.date.addDays(1);
  return new LocalDateTime(targetDate, end.hour, end.minute, 0).toUtcInstant();
}

export function parseNotificationTapPayload(
  rawPayload: string | null | undefined
): NotificationTapRoute | null {
  if (!rawPayload) return null;
  const trimmed = rawPayload.trim();
  if (!trimmed) return null;
  if (trimmed === 'finance') {
    return { category: 'finance', targetType: 'finance', targetId: '', rawPayload: trimmed };
  }
  if (trimmed === 'sms_drafts') {
    return { category: 'sms_drafts', targetType: 'sms_drafts', targetId: '', rawPayload: trimmed };
  }
  if (trimmed === 'daily_rhythm') {
    return { category: 'daily_rhythm', targetType: 'daily_rhythm', targetId: '', rawPayload: trimmed };
  }
  const colonIdx = trimmed.indexOf(':');
  if (colonIdx <= 0) return null;
  const prefix = trimmed.slice(0, colonIdx).toLowerCase();
  const rest = trimmed.slice(colonIdx + 1).trim();
  switch (prefix) {
    case 'task':
      return { category: 'tasks', targetType: 'task', targetId: rest, rawPayload: trimmed };
    case 'calendar':
      return {
        category: 'calendar',
        targetType: 'calendar_event',
        targetId: rest,
        rawPayload: trimmed,
      };
    case 'finance': {
      const subIdx = rest.indexOf(':');
      if (subIdx > 0) {
        return {
          category: 'finance',
          targetType: rest.slice(0, subIdx).trim(),
          targetId: rest.slice(subIdx + 1).trim(),
          rawPayload: trimmed,
        };
      }
      return { category: 'finance', targetType: 'finance', targetId: rest, rawPayload: trimmed };
    }
    case 'sms_drafts':
      return { category: 'sms_drafts', targetType: 'sms_drafts', targetId: rest, rawPayload: trimmed };
    case 'daily_rhythm':
      return { category: 'daily_rhythm', targetType: 'daily_rhythm', targetId: rest, rawPayload: trimmed };
    default:
      return null;
  }
}
