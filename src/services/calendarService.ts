import { calendarRepository } from '../data/calendarRepository';
import {
  CalendarEventCreateInput,
  CalendarEventUpdateInput,
  SharedCalendarEvent,
} from '../domain/calendarContracts';
import { SharedStateBridge } from './sharedStateBridge';

function dispatchCalendarSync(
  calendarEvents: readonly SharedCalendarEvent[],
  source?: string
): void {
  if (typeof window === 'undefined') return;
  window.dispatchEvent(
    new CustomEvent(SharedStateBridge.SYNC_EVENT_NAME, {
      detail: {
        calendarEvents,
        ...(source ? { source } : {}),
      },
    })
  );
}

export const calendarService = {
  loadEvents(): SharedCalendarEvent[] {
    return calendarRepository.getEvents();
  },

  getEventById(id: string): SharedCalendarEvent | undefined {
    return calendarRepository.getEventById(id);
  },

  saveEvents(
    events: readonly unknown[],
    options?: { emitSync?: boolean; source?: string }
  ): SharedCalendarEvent[] {
    const saved = calendarRepository.saveEvents(events);
    if (options?.emitSync !== false) {
      dispatchCalendarSync(saved, options?.source);
    }
    return saved;
  },

  createEvent(
    input: CalendarEventCreateInput,
    options?: { emitSync?: boolean; source?: string }
  ): SharedCalendarEvent {
    const created = calendarRepository.createEvent(input);
    if (options?.emitSync !== false) {
      dispatchCalendarSync(calendarRepository.getEvents(), options?.source);
    }
    return created;
  },

  updateEvent(
    event: CalendarEventUpdateInput,
    options?: { emitSync?: boolean; source?: string }
  ): SharedCalendarEvent {
    const updated = calendarRepository.updateEvent(event);
    if (options?.emitSync !== false) {
      dispatchCalendarSync(calendarRepository.getEvents(), options?.source);
    }
    return updated;
  },

  deleteEvent(
    id: string,
    options?: { emitSync?: boolean; source?: string }
  ): SharedCalendarEvent[] {
    const remaining = calendarRepository.deleteEvent(id);
    if (options?.emitSync !== false) {
      dispatchCalendarSync(remaining, options?.source);
    }
    return remaining;
  },
};
