import { EthiopiaClock } from '../domain/date';
import {
  CalendarEventCreateInput,
  CalendarEventUpdateInput,
  dedupeCalendarEventsById,
  normalizeCalendarEventRecord,
  SharedCalendarEvent,
} from '../domain/calendarContracts';

export const DAYWELL_CALENDAR_EVENTS_STORAGE_KEY = 'daywell_calendar_events';

export interface IWebCalendarRepository {
  getEvents(): SharedCalendarEvent[];
  getEventById(id: string): SharedCalendarEvent | undefined;
  saveEvents(events: readonly unknown[]): SharedCalendarEvent[];
  createEvent(input: CalendarEventCreateInput): SharedCalendarEvent;
  updateEvent(event: CalendarEventUpdateInput): SharedCalendarEvent;
  deleteEvent(id: string): SharedCalendarEvent[];
}

export class WebCalendarRepository implements IWebCalendarRepository {
  private readonly storageKey: string;

  constructor(storageKey: string = DAYWELL_CALENDAR_EVENTS_STORAGE_KEY) {
    this.storageKey = storageKey;
  }

  getEvents(): SharedCalendarEvent[] {
    if (typeof localStorage === 'undefined') return [];
    try {
      const raw = localStorage.getItem(this.storageKey);
      if (!raw) return [];
      const parsed: unknown = JSON.parse(raw);
      if (!Array.isArray(parsed)) return [];
      const nowIso = EthiopiaClock.nowUtc().toISOString();
      const normalized = parsed
        .map((item) => normalizeCalendarEventRecord(item, nowIso))
        .filter((item): item is SharedCalendarEvent => item !== null);
      return dedupeCalendarEventsById(normalized);
    } catch {
      return [];
    }
  }

  getEventById(id: string): SharedCalendarEvent | undefined {
    const trimmed = id.trim();
    if (!trimmed) return undefined;
    return this.getEvents().find((ev) => ev.id === trimmed);
  }

  saveEvents(events: readonly unknown[]): SharedCalendarEvent[] {
    const nowIso = EthiopiaClock.nowUtc().toISOString();
    const normalized = dedupeCalendarEventsById(
      events
        .map((item) => normalizeCalendarEventRecord(item, nowIso))
        .filter((item): item is SharedCalendarEvent => item !== null)
    );
    if (typeof localStorage !== 'undefined') {
      try {
        localStorage.setItem(this.storageKey, JSON.stringify(normalized));
      } catch (err) {
        console.error('[WebCalendarRepository] Failed to save calendar events:', err);
      }
    }
    return normalized;
  }

  createEvent(input: CalendarEventCreateInput): SharedCalendarEvent {
    const nowIso = EthiopiaClock.nowUtc().toISOString();
    const candidate: Record<string, unknown> = {
      ...input,
      id:
        typeof input.id === 'string' && input.id.trim().length > 0
          ? input.id.trim()
          : `evt-${Date.now()}`,
      createdAt: input.createdAt ?? nowIso,
      updatedAt: input.updatedAt ?? nowIso,
    };
    const normalized = normalizeCalendarEventRecord(candidate, nowIso);
    if (!normalized) {
      throw new Error('Invalid Calendar event payload: id and valid date are required.');
    }
    const existing = this.getEvents().filter((ev) => ev.id !== normalized.id);
    this.saveEvents([normalized, ...existing]);
    return normalized;
  }

  updateEvent(event: CalendarEventUpdateInput): SharedCalendarEvent {
    const nowIso = EthiopiaClock.nowUtc().toISOString();
    const currentEvents = this.getEvents();
    const existing = currentEvents.find((ev) => ev.id === event.id);
    const candidate: Record<string, unknown> = {
      ...event,
      createdAt: event.createdAt ?? existing?.createdAt ?? nowIso,
      updatedAt: event.updatedAt ?? nowIso,
    };
    const normalized = normalizeCalendarEventRecord(candidate, nowIso);
    if (!normalized) {
      throw new Error(`Invalid Calendar event update for id "${event.id}".`);
    }

    const foundIndex = currentEvents.findIndex((ev) => ev.id === normalized.id);
    const nextEvents =
      foundIndex >= 0
        ? currentEvents.map((ev) => (ev.id === normalized.id ? normalized : ev))
        : [normalized, ...currentEvents];
    this.saveEvents(nextEvents);
    return normalized;
  }

  deleteEvent(id: string): SharedCalendarEvent[] {
    const trimmed = id.trim();
    const nextEvents = this.getEvents().filter((ev) => ev.id !== trimmed);
    return this.saveEvents(nextEvents);
  }
}

export const calendarRepository = new WebCalendarRepository();
