import { EthiopiaClock } from './date';
import {
  CANONICAL_CALENDAR_DEFAULT_CATEGORY,
  CANONICAL_CALENDAR_RECURRENCES,
  SharedCalendarEvent,
  SharedCalendarRecurrence,
} from './sharedFoundation';

export { CANONICAL_CALENDAR_RECURRENCES };
export type { SharedCalendarEvent, SharedCalendarRecurrence };

export const DAYWELL_CALENDAR_DEFAULT_CATEGORY = CANONICAL_CALENDAR_DEFAULT_CATEGORY;
export const DAYWELL_CALENDAR_DEFAULT_COLOR_HEX = '#1B4D3E';
export const MAX_CALENDAR_EVENT_TITLE_LENGTH = 250;
export const MAX_CALENDAR_EVENT_LOCATION_LENGTH = 500;

const CALENDAR_RECURRENCE_SET = new Set<string>(CANONICAL_CALENDAR_RECURRENCES);

export type CalendarEventCreateInput = Omit<
  SharedCalendarEvent,
  'id' | 'createdAt' | 'updatedAt'
> & {
  id?: string;
  createdAt?: string;
  updatedAt?: string;
};

export type CalendarEventUpdateInput = Omit<
  SharedCalendarEvent,
  'createdAt' | 'updatedAt'
> & {
  createdAt?: string;
  updatedAt?: string;
};

function normalizeDateIsoString(raw: unknown): string | undefined {
  if (typeof raw !== 'string') return undefined;
  const trimmed = raw.trim();
  if (!trimmed) return undefined;
  const direct = /^(\d{4})-(\d{2})-(\d{2})$/.exec(trimmed);
  if (direct) return `${direct[1]}-${direct[2]}-${direct[3]}`;
  const prefix = /^(\d{4})-(\d{2})-(\d{2})T/.exec(trimmed);
  if (prefix) return `${prefix[1]}-${prefix[2]}-${prefix[3]}`;
  return undefined;
}

function normalizeOptionalTimeString(raw: unknown): string | undefined {
  if (typeof raw !== 'string') return undefined;
  const trimmed = raw.trim();
  return trimmed.length > 0 ? trimmed : undefined;
}

function normalizeOptionalTimestampIso(raw: unknown): string | undefined {
  if (typeof raw !== 'string') return undefined;
  const trimmed = raw.trim();
  if (!trimmed) return undefined;
  const parsed = Date.parse(trimmed);
  if (Number.isNaN(parsed)) return undefined;
  return new Date(parsed).toISOString();
}

export function normalizeOptionalCalendarNotes(
  notesRaw: unknown,
  legacyDescriptionRaw?: unknown
): string | undefined {
  if (typeof notesRaw === 'string') {
    const trimmed = notesRaw.trim();
    if (trimmed.length > 0) return trimmed;
  }
  if (typeof legacyDescriptionRaw === 'string') {
    const trimmed = legacyDescriptionRaw.trim();
    if (trimmed.length > 0) return trimmed;
  }
  return undefined;
}

export function normalizeOptionalCalendarLocation(raw: unknown): string | undefined {
  if (typeof raw !== 'string') return undefined;
  const trimmed = raw.trim();
  return trimmed.length > 0 ? trimmed : undefined;
}

export function normalizeOptionalCalendarRecurrence(
  raw: unknown
): SharedCalendarRecurrence | undefined {
  if (typeof raw !== 'string') return undefined;
  const normalized = raw.trim().toLowerCase();
  if (!normalized || !CALENDAR_RECURRENCE_SET.has(normalized)) {
    return undefined;
  }
  return normalized as SharedCalendarRecurrence;
}

/**
 * Normalizes a raw or legacy Calendar event record (including old Web
 * `description` / `linkedTaskId` or Android `dateIso` / `endDateIso` payloads)
 * into one canonical `SharedCalendarEvent`.
 */
export function normalizeCalendarEventRecord(
  raw: unknown,
  fallbackNowIso: string = EthiopiaClock.nowUtc().toISOString()
): SharedCalendarEvent | null {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  const e = raw as Record<string, unknown>;

  const id = typeof e.id === 'string' ? e.id.trim() : '';
  const date = normalizeDateIsoString(e.dateIso ?? e.date);
  if (!id || !date) return null;

  const rawEndDate = normalizeDateIsoString(e.endDateIso ?? e.endDate);
  const endDate = rawEndDate && rawEndDate >= date ? rawEndDate : undefined;

  const rawTitle = typeof e.title === 'string' ? e.title.trim() : String(e.title ?? '').trim();
  const title = rawTitle || 'Untitled Event';

  const startTime = normalizeOptionalTimeString(e.startTime);
  const endTime = normalizeOptionalTimeString(e.endTime);
  const isAllDay = Boolean(e.isAllDay);
  const category =
    typeof e.category === 'string' && e.category.trim().length > 0
      ? e.category.trim()
      : DAYWELL_CALENDAR_DEFAULT_CATEGORY;
  const colorHex =
    typeof e.colorHex === 'string' && e.colorHex.trim().length > 0
      ? e.colorHex.trim()
      : DAYWELL_CALENDAR_DEFAULT_COLOR_HEX;
  const hasReminder = Boolean(e.hasReminder);

  const notes = normalizeOptionalCalendarNotes(e.notes, e.description);
  const location = normalizeOptionalCalendarLocation(e.location);
  const recurrence = normalizeOptionalCalendarRecurrence(e.recurrence);

  const createdAt =
    normalizeOptionalTimestampIso(e.createdAt) ?? fallbackNowIso;
  const updatedAt =
    normalizeOptionalTimestampIso(e.updatedAt) ?? createdAt;

  // Deprecated `linkedTaskId` and legacy `description` / `dateIso` / `endDateIso`
  // are intentionally omitted from the canonical serialized event.
  return {
    id,
    title,
    date,
    ...(endDate !== undefined ? { endDate } : {}),
    ...(startTime !== undefined ? { startTime } : {}),
    ...(endTime !== undefined ? { endTime } : {}),
    isAllDay,
    category,
    colorHex,
    hasReminder,
    ...(notes !== undefined ? { notes } : {}),
    ...(location !== undefined ? { location } : {}),
    ...(recurrence !== undefined ? { recurrence } : {}),
    createdAt,
    updatedAt,
  };
}

export function dedupeCalendarEventsById(
  events: readonly SharedCalendarEvent[]
): SharedCalendarEvent[] {
  const seen = new Set<string>();
  const out: SharedCalendarEvent[] = [];
  for (const ev of events) {
    if (!ev || typeof ev.id !== 'string' || !ev.id.trim()) continue;
    if (seen.has(ev.id)) continue;
    seen.add(ev.id);
    out.push(ev);
  }
  return out;
}
