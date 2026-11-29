import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { CalendarDate } from './date';
import { SharedCalendarEvent } from './calendarContracts';
import {
  buildDashboardTodayScheduleSummary,
  DEFAULT_DASHBOARD_CALENDAR_LIMIT,
  formatCalendarTime12Hour,
} from './calendarViewHelpers';
import { calendarService } from '../services/calendarService';

function makeEvent(
  overrides: Partial<SharedCalendarEvent> &
    Pick<SharedCalendarEvent, 'id' | 'title' | 'date'>
): SharedCalendarEvent {
  return {
    id: overrides.id,
    title: overrides.title,
    date: overrides.date,
    endDate: overrides.endDate,
    startTime: overrides.startTime ?? '10:00',
    endTime: overrides.endTime ?? '11:00',
    isAllDay: overrides.isAllDay ?? false,
    category: overrides.category ?? 'personal',
    colorHex: overrides.colorHex ?? '#1B4D3E',
    hasReminder: overrides.hasReminder ?? false,
    notes: overrides.notes,
    location: overrides.location,
    recurrence: overrides.recurrence,
    createdAt: overrides.createdAt ?? '2026-11-01T00:00:00.000Z',
    updatedAt: overrides.updatedAt ?? '2026-11-01T00:00:00.000Z',
  };
}

function withMockBrowserStorage(fn: () => void): void {
  const store = new Map<string, string>();
  const prevWindow = (globalThis as any).window;
  const prevLocalStorage = (globalThis as any).localStorage;
  const prevCustomEvent = (globalThis as any).CustomEvent;

  class MockCustomEvent {
    type: string;
    detail: unknown;
    constructor(type: string, init?: { detail?: unknown }) {
      this.type = type;
      this.detail = init?.detail;
    }
  }

  (globalThis as any).localStorage = {
    getItem: (key: string) => (store.has(key) ? store.get(key)! : null),
    setItem: (key: string, value: string) => {
      store.set(key, String(value));
    },
    removeItem: (key: string) => {
      store.delete(key);
    },
    clear: () => {
      store.clear();
    },
  };
  (globalThis as any).CustomEvent = MockCustomEvent;
  (globalThis as any).window = {
    dispatchEvent: () => true,
    CustomEvent: MockCustomEvent,
  };

  try {
    fn();
  } finally {
    (globalThis as any).window = prevWindow;
    (globalThis as any).localStorage = prevLocalStorage;
    (globalThis as any).CustomEvent = prevCustomEvent;
  }
}

describe('Calendar Stage 3A — Event Reminders & Dashboard Calendar Parity', () => {
  it('1. Distinguishes empty calendar store vs. non-empty store with no events today', () => {
    const today = new CalendarDate(2026, 11, 29);

    const emptyStore = buildDashboardTodayScheduleSummary([], today);
    assert.strictEqual(emptyStore.totalStoredCount, 0);
    assert.deepStrictEqual(emptyStore.todayEvents, []);
    assert.deepStrictEqual(emptyStore.visibleEvents, []);
    assert.strictEqual(emptyStore.remainingTodayCount, 0);

    const otherDayOnly = buildDashboardTodayScheduleSummary(
      [
        makeEvent({
          id: 'evt-tomorrow',
          title: 'Tomorrow Review',
          date: '2026-11-30',
        }),
      ],
      today
    );
    assert.strictEqual(otherDayOnly.totalStoredCount, 1);
    assert.deepStrictEqual(otherDayOnly.todayEvents, []);
    assert.deepStrictEqual(otherDayOnly.visibleEvents, []);
    assert.strictEqual(otherDayOnly.remainingTodayCount, 0);
  });

  it('2. Includes multi-day events active today, sorts All-Day first then startTime ascending, and enforces 3-row Dashboard cap', () => {
    const today = new CalendarDate(2026, 11, 29);
    assert.strictEqual(DEFAULT_DASHBOARD_CALENDAR_LIMIT, 3);

    const events = [
      makeEvent({
        id: 'evt-afternoon',
        title: 'Afternoon Clinic',
        date: '2026-11-29',
        startTime: '15:30',
        endTime: '16:30',
        hasReminder: true,
      }),
      makeEvent({
        id: 'evt-morning',
        title: 'Morning Standup',
        date: '2026-11-29',
        startTime: '09:00',
        endTime: '09:30',
      }),
      makeEvent({
        id: 'evt-multiday',
        title: 'Design Offsite',
        date: '2026-11-28',
        endDate: '2026-11-30',
        isAllDay: true,
        hasReminder: true,
      }),
      makeEvent({
        id: 'evt-evening',
        title: 'Family Dinner',
        date: '2026-11-29',
        startTime: '19:00',
        endTime: '20:30',
      }),
      makeEvent({
        id: 'evt-other',
        title: 'December Planning',
        date: '2026-12-02',
      }),
    ];

    const summary = buildDashboardTodayScheduleSummary(events, today);
    assert.strictEqual(summary.totalStoredCount, 5);
    assert.strictEqual(summary.todayEvents.length, 4);
    assert.deepStrictEqual(
      summary.visibleEvents.map((e) => e.id),
      ['evt-multiday', 'evt-morning', 'evt-afternoon']
    );
    assert.strictEqual(summary.remainingTodayCount, 1);
  });

  it('3. Formats 24-hour times cleanly into 12-hour labels matching Flutter', () => {
    assert.strictEqual(formatCalendarTime12Hour('00:05'), '12:05 AM');
    assert.strictEqual(formatCalendarTime12Hour('09:30'), '9:30 AM');
    assert.strictEqual(formatCalendarTime12Hour('12:00'), '12:00 PM');
    assert.strictEqual(formatCalendarTime12Hour('15:45'), '3:45 PM');
    assert.strictEqual(formatCalendarTime12Hour(undefined), null);
    assert.strictEqual(formatCalendarTime12Hour('bad'), null);
  });

  it('4. Web calendarService persists hasReminder creation and toggle updates without data loss', () => {
    withMockBrowserStorage(() => {
      const created = calendarService.createEvent({
        title: 'Quarterly Check',
        date: '2026-12-01',
        startTime: '10:00',
        endTime: '11:00',
        isAllDay: false,
        category: 'personal',
        colorHex: '#1B4D3E',
        hasReminder: true,
      });
      assert.strictEqual(created.hasReminder, true);

      const updated = calendarService.updateEvent({
        ...created,
        hasReminder: false,
      });
      assert.strictEqual(updated?.hasReminder, false);
      const reloaded = calendarService.loadEvents();
      assert.strictEqual(reloaded.length, 1);
      assert.strictEqual(reloaded[0].hasReminder, false);
    });
  });

  it('5. Enforces Web Dashboard Calendar & Reminder UI wiring and zero-hex design-token compliance', () => {
    const dashboardSectionSrc = fs.readFileSync(
      path.resolve(process.cwd(), 'src/components/calendar/DashboardCalendarSection.tsx'),
      'utf8'
    );
    const calendarModuleSrc = fs.readFileSync(
      path.resolve(process.cwd(), 'src/components/DaywellCalendarModule.tsx'),
      'utf8'
    );
    const appSrc = fs.readFileSync(
      path.resolve(process.cwd(), 'src/App.tsx'),
      'utf8'
    );

    // Zero hardcoded hex literals inside DashboardCalendarSection
    assert.strictEqual(/#[0-9a-fA-F]{3,8}\b/.test(dashboardSectionSrc), false);
    assert.match(dashboardSectionSrc, /Today's Schedule/);
    assert.match(dashboardSectionSrc, /No calendar events stored/);
    assert.match(dashboardSectionSrc, /No events scheduled for today\./);

    // Visible Reminder switch & honest Web Preview copy inside DaywellCalendarModule
    assert.match(calendarModuleSrc, /Reminder Preference Switch/);
    assert.match(calendarModuleSrc, /9:00 AM EAT on the start date/);
    assert.match(calendarModuleSrc, /ev\.hasReminder/);

    // Wired cleanly in Today Dashboard and Notifications & Reminders modal in App.tsx
    assert.match(appSrc, /<DashboardCalendarSection/);
    assert.match(appSrc, /Saved calendar reminders/);
  });
});
