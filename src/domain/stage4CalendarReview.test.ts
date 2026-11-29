import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { CalendarDate } from './date';
import {
  buildCalendarMonthGrid,
  groupEventsForDaySplit,
  normalizeMonthAnchor,
} from './calendarViewHelpers';
import { SharedCalendarEvent } from './calendarContracts';
import { projectTasksForDateRange } from './taskCalendar';
import { DaywellTaskRecord as DaywellTask } from './taskOperations';

function readRepoFile(relativePath: string): string {
  return fs.readFileSync(path.resolve(process.cwd(), relativePath), 'utf8');
}

function makeEvent(
  overrides: Partial<SharedCalendarEvent> &
    Pick<SharedCalendarEvent, 'id' | 'title' | 'date'>
): SharedCalendarEvent {
  return {
    id: overrides.id,
    title: overrides.title,
    date: overrides.date,
    endDate: overrides.endDate,
    startTime: overrides.startTime ?? '09:00',
    endTime: overrides.endTime ?? '10:00',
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

describe('Calendar Stage 4 — Final Integration & Practical Usability Review', () => {
  it('1. Scopes search queries exclusively to Agenda while keeping Month/Week/Day unfiltered and month anchor synced on event creation', () => {
    const events: SharedCalendarEvent[] = [
      makeEvent({ id: 'ev-alpha', title: 'Alpha Standup', date: '2026-11-29' }),
      makeEvent({ id: 'ev-beta', title: 'Dentist Visit', date: '2026-11-29' }),
    ];
    const targetDay = new CalendarDate(2026, 11, 29);

    // Non-agenda views pass empty effectiveSearchQuery so unrelated items are never ghost-filtered
    const nonAgendaSplit = groupEventsForDaySplit(events, targetDay, 'all', '');
    assert.deepStrictEqual(
      nonAgendaSplit.timedEvents.map((e) => e.id),
      ['ev-alpha', 'ev-beta']
    );

    const agendaFiltered = groupEventsForDaySplit(events, targetDay, 'all', 'dentist');
    assert.deepStrictEqual(
      agendaFiltered.timedEvents.map((e) => e.id),
      ['ev-beta']
    );

    // Creating an event on another Ethiopian/Gregorian month normalizes current month anchor cleanly
    const futureDate = CalendarDate.parse('2027-02-14');
    const gregAnchor = normalizeMonthAnchor(futureDate, 'gregorian');
    const ethAnchor = normalizeMonthAnchor(futureDate, 'ethiopian');
    assert.strictEqual(buildCalendarMonthGrid(gregAnchor, 'gregorian').month, 2);
    assert.strictEqual(buildCalendarMonthGrid(gregAnchor, 'gregorian').year, 2027);
    assert.strictEqual(
      buildCalendarMonthGrid(ethAnchor, 'ethiopian').month,
      futureDate.toEthiopian().month
    );
    assert.strictEqual(
      buildCalendarMonthGrid(ethAnchor, 'ethiopian').year,
      futureDate.toEthiopian().year
    );
  });

  it('2. Enforces Web Stage 4 UI invariants in DaywellCalendarModule without hardcoded hexes', () => {
    const webCalendar = readRepoFile('src/components/DaywellCalendarModule.tsx');

    // 1. Primary calendar system toggle does not re-trigger external requestedFocusDate reset
    assert.match(webCalendar, /const primarySystemRef = useRef/);
    assert.match(webCalendar, /primarySystemRef\.current = primarySystem/);

    // 2. Search query is scoped to Agenda only
    assert.match(
      webCalendar,
      /const effectiveSearchQuery = viewMode === 'agenda' \? searchQuery : '';/
    );

    // 3. Creating an event aligns currentDate month anchor cleanly
    assert.match(
      webCalendar,
      /setCurrentDate\(normalizeMonthAnchor\(createdDate, primarySystem\)\)/
    );

    // 4. Compact Week view task rows support open/toggle + recurrence indicator
    assert.match(webCalendar, /<Repeat className="w-3 h-3/);
    assert.match(webCalendar, /!occ\.isProjectedOccurrence && onToggleTask/);

    // 5. Agenda metadata line uses min-w-0 + truncate alongside badges
    assert.match(webCalendar, /flex items-center gap-2 min-w-0/);
    assert.match(webCalendar, /<span className="truncate min-w-0">/);

    // 6. Unsaved event edits guard before opening/creating linked notes
    assert.match(webCalendar, /const runAfterUnsavedCheck =/);
    assert.match(webCalendar, /pendingPostDiscardActionRef/);

    // Token discipline: zero hardcoded hex colors in Calendar Web UI
    assert.strictEqual(webCalendar.match(/#[0-9a-fA-F]{3,8}\b/g), null);
  });

  it('3. Enforces Flutter Stage 4 UI invariants in calendar_view.dart with zero raw Colors.* or Color(0x...)', () => {
    const flutterCalendar = readRepoFile(
      'flutter_app/lib/ui/screens/calendar_view.dart'
    );

    // 1. Search query scoped exclusively to _viewMode == 'agenda'
    const scopedMatches = flutterCalendar.match(
      /final effectiveSearchQuery =\s*_viewMode == 'agenda' \? _searchQuery : '';/g
    );
    assert.ok(
      scopedMatches && scopedMatches.length >= 4,
      'Expected effectiveSearchQuery guard in Day/Week/build paths'
    );

    // 2. Unsaved changes confirmation before leaving event modal via linked note open/create
    assert.match(flutterCalendar, /Future<bool> confirmNavigateToNote\(\) async/);
    assert.match(flutterCalendar, /onConfirmBeforeNavigate: confirmNavigateToNote/);
    assert.match(flutterCalendar, /Future<void> handleOpenLinkedNote\(String noteId\) async/);

    // 3. Compact Week view task rows expose toggle fallback and recurrence indicator
    assert.match(
      flutterCalendar,
      /occ\.isProjectedOccurrence\s*\?\s*Icons\.repeat/
    );
    assert.match(
      flutterCalendar,
      /!occ\.isProjectedOccurrence &&\s*widget\.tasksController != null/
    );

    // Token discipline: zero raw Color(0x...) or Colors.* literals in calendar_view.dart
    assert.strictEqual(flutterCalendar.match(/\bColor\(0x[0-9a-fA-F]+\)/g), null);
    assert.strictEqual(flutterCalendar.match(/\bColors\.[a-zA-Z0-9_]+/g), null);
  });

  it('4. Projects stored vs recurring task occurrences consistently across compact Week range', () => {
    const tasks: DaywellTask[] = [
      {
        id: 't-stored',
        title: 'Weekly Team Sync',
        status: 'not_started',
        completed: false,
        hasReminder: false,
        subtasks: [],
        priority: 'medium',
        scheduledDate: '2026-11-30',
        isRecurring: true,
        recurrenceRule: 'weekly',
        recurrenceConfig: {
          frequency: 'weekly',
          interval: 1,
          repeatFrom: 'due_date',
        },
        createdAt: '2026-11-01T00:00:00.000Z',
        updatedAt: '2026-11-01T00:00:00.000Z',
      },
    ];
    const occurrences = projectTasksForDateRange(
      tasks,
      '2026-11-30',
      '2026-12-13'
    );
    assert.strictEqual(occurrences.length, 2);
    assert.strictEqual(occurrences[0].isProjectedOccurrence, false);
    assert.strictEqual(occurrences[1].isProjectedOccurrence, true);
    assert.strictEqual(occurrences[1].occurrenceDate, '2026-12-07');
  });

  it('5. Steps Day view cleanly across Ethiopian Pagume (5d & 6d) and Gregorian month boundaries', () => {
    const ymd = (d: CalendarDate) => {
      const e = d.toEthiopian();
      return { year: e.year, month: e.month, day: e.day };
    };

    // 2018 E.C. is non-leap (Pagume 1..5): Pagume 5 -> Meskerem 1, 2019 E.C.
    const pagume5NonLeap = CalendarDate.fromEthiopian(2018, 13, 5);
    const nextDayNonLeap = pagume5NonLeap.addDays(1);
    assert.deepStrictEqual(ymd(nextDayNonLeap), {
      year: 2019,
      month: 1,
      day: 1,
    });
    assert.deepStrictEqual(ymd(nextDayNonLeap.addDays(-1)), {
      year: 2018,
      month: 13,
      day: 5,
    });

    // 2019 E.C. is Ethiopian leap year (2019 % 4 == 3, Pagume 1..6): Pagume 5 -> Pagume 6 -> Meskerem 1, 2020 E.C.
    const pagume5Leap = CalendarDate.fromEthiopian(2019, 13, 5);
    const pagume6Leap = pagume5Leap.addDays(1);
    assert.deepStrictEqual(ymd(pagume6Leap), {
      year: 2019,
      month: 13,
      day: 6,
    });
    assert.deepStrictEqual(ymd(pagume6Leap.addDays(1)), {
      year: 2020,
      month: 1,
      day: 1,
    });

    // Gregorian month/year boundary preserves anchor normalization
    const dec31 = new CalendarDate(2026, 12, 31);
    const jan1 = dec31.addDays(1);
    assert.strictEqual(jan1.toIsoString(), '2027-01-01');
    const gregAnchor = normalizeMonthAnchor(jan1, 'gregorian');
    assert.strictEqual(gregAnchor.year, 2027);
    assert.strictEqual(gregAnchor.month, 1);
  });

  it('6. Enforces Web Stage 4 Day navigation, shared Week/Day task cards, and responsive modal grids', () => {
    const webCalendar = readRepoFile('src/components/DaywellCalendarModule.tsx');

    // Day view exposes stepDay controls matching Previous Day / Next Day
    assert.match(webCalendar, /const stepDay = \(deltaDays: number\) =>/);
    assert.match(webCalendar, /label="Previous Day"[\s\S]*?onClick=\{\(\) => stepDay\(-1\)\}/);
    assert.match(webCalendar, /label="Next Day"[\s\S]*?onClick=\{\(\) => stepDay\(1\)\}/);

    // Week Selected Day and Month/Day Selected Day share renderSelectedDayTaskCard
    const sharedTaskRenderers = webCalendar.match(/selectedDayItems\.tasks\.map\(renderSelectedDayTaskCard\)/g);
    assert.ok(
      sharedTaskRenderers && sharedTaskRenderers.length === 2,
      'Expected Week and Month/Day Selected Day sections to share renderSelectedDayTaskCard'
    );

    // Narrow mobile viewports stack date and location/repeat inputs cleanly
    const responsiveGrids = webCalendar.match(/grid grid-cols-1 sm:grid-cols-2 gap-2\.5/g);
    assert.ok(
      responsiveGrids && responsiveGrids.length >= 2,
      'Expected responsive grid-cols-1 sm:grid-cols-2 on modal Start/End Date and Location/Repeat rows'
    );

    // Token discipline: still zero hardcoded hex colors
    assert.strictEqual(webCalendar.match(/#[0-9a-fA-F]{3,8}\b/g), null);
  });

  it('7. Enforces Flutter Stage 4 Day header, location overflow protection, Dashboard nav, and backup reminder sweep', () => {
    const flutterCalendar = readRepoFile(
      'flutter_app/lib/ui/screens/calendar_view.dart'
    );
    const flutterDashboard = readRepoFile(
      'flutter_app/lib/ui/screens/dashboard_view.dart'
    );
    const flutterAppState = readRepoFile('flutter_app/lib/ui/app_state.dart');

    // Day view header exposes _stepDay controls
    assert.match(flutterCalendar, /void _stepDay\(int deltaDays\)/);
    assert.match(flutterCalendar, /tooltip:\s*'Previous Day'[\s\S]*?onPressed:\s*\(\)\s*=>\s*_stepDay\(-1\)/);
    assert.match(flutterCalendar, /tooltip:\s*'Next Day'[\s\S]*?onPressed:\s*\(\)\s*=>\s*_stepDay\(1\)/);

    // _buildEventCard protects long single-token locations with Flexible + TextOverflow.ellipsis
    assert.match(
      flutterCalendar,
      /Flexible\(\s*child:\s*Text\(\s*ev\.location!\.trim\(\),\s*maxLines:\s*1,\s*overflow:\s*TextOverflow\.ellipsis/
    );

    // Dashboard Daily Rhythm -> Calendar uses openDateFromNavigation
    assert.match(
      flutterDashboard,
      /onOpenCalendarHistory:\s*\(\)\s*\{[\s\S]*?openDateFromNavigation\(CalendarDate\.today\(\)\)/
    );

    // AppStateManager import, purge, and encrypted restore all clear tracked reminders first
    const clearTrackedCalls = flutterAppState.match(
      /calendarController\.reconcileReminders\(clearTrackedFirst:\s*true\)/g
    );
    assert.ok(
      clearTrackedCalls && clearTrackedCalls.length >= 4,
      'Expected clearTrackedFirst: true across startup recovery, snapshot import, seed purge, and encrypted restore'
    );

    // Token discipline in Flutter calendar UI
    assert.strictEqual(flutterCalendar.match(/\bColor\(0x[0-9a-fA-F]+\)/g), null);
    assert.strictEqual(flutterCalendar.match(/\bColors\.[a-zA-Z0-9_]+/g), null);
  });
});

