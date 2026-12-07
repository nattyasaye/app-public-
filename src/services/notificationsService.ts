import {
  createDefaultNotificationPreferences,
  NotificationPreferences,
  NOTIFICATION_PREFERENCES_SETTING_KEY,
  normalizeNotificationPreferences,
  parseNotificationPreferencesJson,
} from '../domain/notifications';
import { SharedAppSetting } from '../domain/sharedFoundation';
import { SharedStateBridge } from './sharedStateBridge';

function readAppSettingsList(): SharedAppSetting[] {
  if (typeof localStorage === 'undefined') return [];
  const raw = localStorage.getItem(SharedStateBridge.APP_SETTINGS_STORAGE_KEY);
  if (!raw) return [];
  try {
    const parsed = JSON.parse(raw);
    if (!Array.isArray(parsed)) return [];
    return parsed.filter(
      (entry): entry is SharedAppSetting =>
        Boolean(entry) &&
        typeof entry === 'object' &&
        typeof entry.key === 'string' &&
        typeof entry.value === 'string'
    );
  } catch {
    return [];
  }
}

function writeAppSettingsList(items: SharedAppSetting[]): void {
  if (typeof localStorage === 'undefined') return;
  localStorage.setItem(
    SharedStateBridge.APP_SETTINGS_STORAGE_KEY,
    JSON.stringify(items)
  );
  if (typeof window !== 'undefined' && typeof window.dispatchEvent === 'function') {
    window.dispatchEvent(new CustomEvent(SharedStateBridge.SYNC_EVENT_NAME));
  }
}

export const notificationsService = {
  loadPreferences(): NotificationPreferences {
    const settings = readAppSettingsList();
    const match = settings.find(
      (entry) => entry.key === NOTIFICATION_PREFERENCES_SETTING_KEY
    );
    if (!match) {
      return createDefaultNotificationPreferences();
    }
    return parseNotificationPreferencesJson(match.value);
  },

  savePreferences(next: NotificationPreferences): NotificationPreferences {
    const normalized = normalizeNotificationPreferences(next);
    const settings = readAppSettingsList();
    const filtered = settings.filter(
      (entry) => entry.key !== NOTIFICATION_PREFERENCES_SETTING_KEY
    );
    filtered.push({
      key: NOTIFICATION_PREFERENCES_SETTING_KEY,
      value: JSON.stringify(normalized),
      updatedAt: new Date().toISOString(),
    });
    filtered.sort((a, b) => (a.key < b.key ? -1 : a.key > b.key ? 1 : 0));
    writeAppSettingsList(filtered);
    return normalized;
  },
};
