import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { CalendarDate } from './date';
import {
  AGENDA_HORIZON_DAYS,
  buildAgendaWindowRange,
  buildCalendarCategoryFilterOptions,
  describeMultiDayEvent,
  filterCalendarEventsForAgenda,
  filterCalendarEventsForDay,
  filterCalendarEventsForMonthCell,
  formatCalendarCategoryLabel,
  formatShortDateSpan,
} from './calendarViewHelpers';
import { SharedCalendarEvent } from './calendarContracts';
import { projectTasksForDateRange } from './taskCalendar';
import { calendarService } from '../services/calendarService';

function makeEvent(
  overrides: Partial<SharedCalendarEvent> & Pick<SharedCalendarEvent, 'id' | 'title' | 'date'>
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

describe('Calendar Stage 2B — Agenda Range, Category Filter, Multi-Day, Notes Clearing & Navigation Parity', () => {
  it('1. Bounds Agenda events to the same 30-day window as tasks, includes overlapping ongoing multi-day events once, and tracks earlier/later windows', () => {
    const anchor = new CalendarDate(2026, 11, 28);
    const range = buildAgendaWindowRange(anchor);
    assert.strictEqual(AGENDA_HORIZON_DAYS, 30);
    assert.strictEqual(range.start.toIsoString(), '2026-11-28');
    assert.strictEqual(range.end.toIsoString(), '2026-12-28');

    const historical = makeEvent({
      id: 'evt-past',
      title: 'Past October Review',
      date: '2026-10-15',
    });
    const ongoingMultiDay = makeEvent({
      id: 'evt-ongoing',
      title: 'Addis Summit',
      date: '2026-11-26',
      endDate: '2026-11-30',
      location: 'Skylight Hotel',
    });
    const upcoming = makeEvent({
      id: 'evt-upcoming',
      title: 'Team Sync',
      date: '2026-12-05',
      location: 'Bole Office',
    });
    const farFuture = makeEvent({
      id: 'evt-far',
      title: '2027 Annual Retreat',
      date: '2027-02-10',
    });

    const result = filterCalendarEventsForAgenda({
      events: [historical, ongoingMultiDay, upcoming, farFuture],
      range,
      categoryFilter: 'all',
    });

    assert.deepStrictEqual(
      result.inRange.map((e) => e.event.id),
      ['evt-ongoing', 'evt-upcoming']
    );
    assert.strictEqual(result.inRange[0].continuesFromBeforeWindow, true);
    assert.strictEqual(result.inRange[0].effectiveSortDate, '2026-11-28');
    assert.strictEqual(result.inRange[1].continuesFromBeforeWindow, false);
    assert.strictEqual(result.earlierCount, 1);
    assert.strictEqual(result.laterCount, 1);
    assert.strictEqual(result.latestEarlierDate?.toIsoString(), '2026-10-15');
    assert.strictEqual(result.earliestLaterDate?.toIsoString(), '2027-02-10');

    // Search matches location too
    const locMatch = filterCalendarEventsForAgenda({
      events: [historical, ongoingMultiDay, upcoming, farFuture],
      range,
      categoryFilter: 'all',
      searchQuery: 'skylight',
    });
    assert.deepStrictEqual(
      locMatch.inRange.map((e) => e.event.id),
      ['evt-ongoing']
    );

    // Task projection uses identical window dates
    const tasks = projectTasksForDateRange(
      [
        { id: 't1', title: 'Old Due', dueDate: '2026-10-15', completed: false },
        { id: 't2', title: 'In Window', dueDate: '2026-12-10', completed: false },
        { id: 't3', title: 'Far Task', dueDate: '2027-02-10', completed: false },
      ],
      range.start.toIsoString(),
      range.end.toIsoString()
    );
    assert.deepStrictEqual(
      tasks.map((t) => t.sourceTaskId),
      ['t2']
    );
  });

  it('2. Filters Month indicators, Day events, and Agenda events consistently by category while preserving general and custom categories', () => {
    const day = new CalendarDate(2026, 11, 29);
    const events: SharedCalendarEvent[] = [
      makeEvent({ id: 'e-work', title: 'Standup', date: '2026-11-29', category: 'work' }),
      makeEvent({ id: 'e-gen', title: 'Legacy General', date: '2026-11-29', category: 'general' }),
      makeEvent({ id: 'e-pers', title: 'Errands', date: '2026-11-29', category: 'personal' }),
      makeEvent({
        id: 'e-custom-span',
        title: 'Holiday Trip',
        date: '2026-11-28',
        endDate: '2026-11-30',
        category: 'holiday',
      }),
    ];

    const filterOptions = buildCalendarCategoryFilterOptions(events);
    assert.ok(filterOptions.some((o) => o.key === 'personal' && o.label === 'Personal'));
    assert.ok(filterOptions.some((o) => o.key === 'general' && o.label === 'General'));
    assert.ok(filterOptions.some((o) => o.key === 'holiday' && o.label === 'Holiday'));
    assert.strictEqual(formatCalendarCategoryLabel('general'), 'General');
    assert.strictEqual(formatCalendarCategoryLabel(''), 'Personal');

    // Month cell dots/bars obey category filter
    const workCell = filterCalendarEventsForMonthCell(events, day, 'work');
    assert.strictEqual(workCell.hasEvents, true);
    assert.strictEqual(workCell.hasSingleDayEvents, true);
    assert.strictEqual(workCell.hasMultiDayEvents, false);

    const financeCell = filterCalendarEventsForMonthCell(events, day, 'finance');
    assert.strictEqual(financeCell.hasEvents, false);
    assert.strictEqual(financeCell.hasSingleDayEvents, false);
    assert.strictEqual(financeCell.hasMultiDayEvents, false);

    const holidayCell = filterCalendarEventsForMonthCell(events, day, 'holiday');
    assert.strictEqual(holidayCell.hasEvents, true);
    assert.strictEqual(holidayCell.hasSingleDayEvents, false);
    assert.strictEqual(holidayCell.hasMultiDayEvents, true);
    assert.strictEqual(holidayCell.multiDayContinuesFromPrev, true);
    assert.strictEqual(holidayCell.multiDayContinuesToNext, true);

    // Day & Agenda apply identical rules
    assert.deepStrictEqual(
      filterCalendarEventsForDay(events, day, 'general').map((e) => e.id),
      ['e-gen']
    );
    const agendaGeneral = filterCalendarEventsForAgenda({
      events,
      range: buildAgendaWindowRange(new CalendarDate(2026, 11, 28)),
      categoryFilter: 'general',
    });
    assert.deepStrictEqual(
      agendaGeneral.inRange.map((e) => e.event.id),
      ['e-gen']
    );
  });

  it('3. Produces accurate multi-day span labels and day progress descriptions for start, middle, and end days', () => {
    const multiDayEvent = makeEvent({
      id: 'evt-span',
      title: 'Conference',
      date: '2026-12-30',
      endDate: '2027-01-01',
      startTime: '09:00',
      endTime: '17:00',
      isAllDay: false,
    });

    const d1 = describeMultiDayEvent(
      multiDayEvent,
      new CalendarDate(2026, 12, 30)
    );
    assert.strictEqual(d1.isMultiDay, true);
    assert.strictEqual(d1.spanDays, 3);
    assert.strictEqual(d1.position, 'start');
    assert.strictEqual(d1.dayProgressLabel, 'Day 1 of 3');
    assert.strictEqual(d1.contextTimeLabel, 'Starts 09:00');
    assert.strictEqual(d1.dateSpanLabel, 'Dec 30, 2026 – Jan 1, 2027');

    const d2 = describeMultiDayEvent(
      multiDayEvent,
      new CalendarDate(2026, 12, 31)
    );
    assert.strictEqual(d2.position, 'middle');
    assert.strictEqual(d2.dayProgressLabel, 'Day 2 of 3');
    assert.strictEqual(d2.contextTimeLabel, 'Continues all day');

    const d3 = describeMultiDayEvent(
      multiDayEvent,
      new CalendarDate(2027, 1, 1)
    );
    assert.strictEqual(d3.position, 'end');
    assert.strictEqual(d3.dayProgressLabel, 'Day 3 of 3');
    assert.strictEqual(d3.contextTimeLabel, 'Ends 17:00');

    assert.strictEqual(
      formatShortDateSpan(
        new CalendarDate(2026, 11, 28),
        new CalendarDate(2026, 11, 30)
      ),
      'Nov 28 – 30'
    );
  });

  it('4. Allows clearing existing event notes cleanly on Web without losing location, recurrence, or category', () => {
    withMockBrowserStorage(() => {
      const created = calendarService.createEvent({
        title: 'Clinic Checkup',
        date: '2026-12-01',
        startTime: '08:30',
        endTime: '09:30',
        isAllDay: false,
        category: 'general',
        colorHex: '#1B4D3E',
        hasReminder: true,
        notes: 'Bring lab paperwork',
        location: 'Bole Clinic',
        recurrence: 'monthly',
      });
      assert.strictEqual(created.notes, 'Bring lab paperwork');

      // Clear notes while preserving location, recurrence, and general category
      const cleared = calendarService.updateEvent({
        ...created,
        notes: undefined,
      });
      assert.ok(cleared);
      assert.strictEqual(cleared.notes, undefined);
      assert.strictEqual(cleared.location, 'Bole Clinic');
      assert.strictEqual(cleared.recurrence, 'monthly');
      assert.strictEqual(cleared.category, 'general');

      const reloaded = calendarService.loadEvents();
      assert.strictEqual(reloaded.length, 1);
      assert.strictEqual(reloaded[0].notes, undefined);
      assert.strictEqual(reloaded[0].location, 'Bole Clinic');
    });
  });

  it('5. Enforces Stage 2B Flutter and Web source-level parity and UI token compliance', () => {
    const repoRoot = path.resolve(process.cwd());
    const flutterCal = fs.readFileSync(
      path.join(repoRoot, 'flutter_app/lib/ui/screens/calendar_view.dart'),
      'utf8'
    );
    const flutterTasks = fs.readFileSync(
      path.join(repoRoot, 'flutter_app/lib/ui/screens/tasks_view.dart'),
      'utf8'
    );
    const flutterCalCtrl = fs.readFileSync(
      path.join(repoRoot, 'flutter_app/lib/application/calendar/calendar_controller.dart'),
      'utf8'
    );
    const flutterMain = fs.readFileSync(
      path.join(repoRoot, 'flutter_app/lib/main.dart'),
      'utf8'
    );
    const webCal = fs.readFileSync(
      path.join(repoRoot, 'src/components/DaywellCalendarModule.tsx'),
      'utf8'
    );

    // Notes clearing + form category preservation in Flutter
    assert.ok(flutterCal.includes('clearNotes: trimmedNotes.isEmpty'));
    assert.ok(flutterCal.includes('clearStartTime: isAllDay'));
    assert.ok(flutterCal.includes('buildFormCategoryOptions'));
    assert.ok(flutterCal.includes('filterEventsForMonthCell'));
    assert.ok(flutterCal.includes('filterEventsForAgenda'));
    assert.ok(flutterCal.includes('describeMultiDayEvent'));

    // Navigation parity in Flutter
    assert.ok(flutterCalCtrl.includes('openDateFromNavigation'));
    assert.ok(flutterMain.includes('openDateFromNavigation'));
    assert.ok(flutterTasks.includes('widget.onOpenCalendarDate!(task.scheduledDate!)'));
    assert.ok(flutterTasks.includes('widget.onOpenCalendarDate!(task.dueDate!)'));

    // Zero Colors.* or Color(0x...) in Flutter calendar_view.dart
    assert.strictEqual(/\bColors\./.test(flutterCal), false);
    assert.strictEqual(/Color\(0x/i.test(flutterCal), false);

    // Web module uses shared helpers
    assert.ok(webCal.includes('filterCalendarEventsForMonthCell'));
    assert.ok(webCal.includes('filterCalendarEventsForAgenda'));
    assert.ok(webCal.includes('describeMultiDayEvent'));
  });
});
