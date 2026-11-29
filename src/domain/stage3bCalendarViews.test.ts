import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { CalendarDate } from './date';
import { SharedCalendarEvent } from './calendarContracts';
import {
  buildCalendarMonthGrid,
  buildMonthPickerOptions,
  buildWeekDates,
  filterCalendarEventsForDay,
  formatMonthHeaderPrimary,
  formatMonthHeaderSecondaryBadge,
  formatShortDateSpanForSystem,
  getMonthCoordinatesForSystem,
  groupEventsForDaySplit,
  normalizeMonthAnchor,
  resolveDateForMonthJump,
  stepMonthAnchor,
  stepWeekDate,
} from './calendarViewHelpers';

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

describe('Calendar Stage 3B — Week View, Ethiopian 13-Month Grid & Month/Year Jump', () => {
  it('1. Builds Mon–Sun weeks across Gregorian & Ethiopian New Year transitions and steps weeks accurately', () => {
    // 2026-12-30 (Wed) -> Mon 2026-12-28 .. Sun 2027-01-03
    const gregWeek = buildWeekDates(new CalendarDate(2026, 12, 30));
    assert.strictEqual(gregWeek.length, 7);
    assert.strictEqual(gregWeek[0].toIsoString(), '2026-12-28');
    assert.strictEqual(gregWeek[0].weekday, 1);
    assert.strictEqual(gregWeek[6].toIsoString(), '2027-01-03');
    assert.strictEqual(gregWeek[6].weekday, 7);
    assert.strictEqual(
      formatShortDateSpanForSystem(gregWeek[0], gregWeek[6], 'gregorian'),
      'Dec 28, 2026 – Jan 3, 2027'
    );

    // Ethiopian Pagume 5, 2018 E.C. (2026-09-10, Thu) -> crosses into Meskerem 2019 E.C.
    const pagume5 = CalendarDate.fromEthiopian(2018, 13, 5);
    assert.strictEqual(pagume5.toIsoString(), '2026-09-10');
    const ethTransitionWeek = buildWeekDates(pagume5);
    assert.strictEqual(ethTransitionWeek.length, 7);
    assert.strictEqual(ethTransitionWeek[0].toEthiopian().month, 13);
    assert.strictEqual(ethTransitionWeek[0].toEthiopian().day, 2);
    assert.strictEqual(ethTransitionWeek[3].toIsoString(), '2026-09-10');
    assert.strictEqual(ethTransitionWeek[4].toEthiopian().year, 2019);
    assert.strictEqual(ethTransitionWeek[4].toEthiopian().month, 1);
    assert.strictEqual(ethTransitionWeek[4].toEthiopian().day, 1);
    assert.strictEqual(
      formatShortDateSpanForSystem(
        ethTransitionWeek[0],
        ethTransitionWeek[6],
        'ethiopian'
      ),
      'Pagume 2, 2018 – Meskerem 3, 2019'
    );

    // Stepping weeks forward and backward
    const nextWeek = stepWeekDate(pagume5, 1);
    const prevWeek = stepWeekDate(nextWeek, -1);
    assert.strictEqual(nextWeek.toIsoString(), '2026-09-17');
    assert.strictEqual(prevWeek.toIsoString(), '2026-09-10');
  });

  it('2. Splits daily events cleanly into All-Day/Timeless vs Timed buckets with category & search filters', () => {
    const day = new CalendarDate(2026, 11, 29);
    const events: SharedCalendarEvent[] = [
      makeEvent({
        id: 'ev-timed-late',
        title: 'Dinner Review',
        date: '2026-11-29',
        startTime: '19:00',
        endTime: '20:00',
        category: 'family',
      }),
      makeEvent({
        id: 'ev-allday',
        title: 'Holiday',
        date: '2026-11-29',
        isAllDay: true,
        category: 'personal',
      }),
      makeEvent({
        id: 'ev-multiday',
        title: 'Workshop',
        date: '2026-11-28',
        endDate: '2026-11-30',
        startTime: '09:00',
        endTime: '17:00',
        category: 'work',
      }),
      makeEvent({
        id: 'ev-timed-early',
        title: 'Standup',
        date: '2026-11-29',
        startTime: '08:30',
        endTime: '09:00',
        category: 'work',
      }),
    ];

    const splitAll = groupEventsForDaySplit(events, day, 'all');
    assert.deepStrictEqual(
      splitAll.allDayEvents.map((e) => e.id),
      ['ev-allday']
    );
    assert.deepStrictEqual(
      splitAll.timedEvents.map((e) => e.id),
      ['ev-timed-early', 'ev-multiday', 'ev-timed-late']
    );

    const splitWork = groupEventsForDaySplit(events, day, 'work', 'workshop');
    assert.deepStrictEqual(splitWork.allDayEvents, []);
    assert.deepStrictEqual(
      splitWork.timedEvents.map((e) => e.id),
      ['ev-multiday']
    );
  });

  it('3. Builds genuine 13-month Ethiopian grids including Pagume 5d ordinary and 6d leap years with exact weekday alignment', () => {
    // Ordinary Ethiopian year 2018 -> Pagume has 5 days
    const pagume2018Anchor = CalendarDate.fromEthiopian(2018, 13, 1);
    const pagume2018Grid = buildCalendarMonthGrid(pagume2018Anchor, 'ethiopian');
    assert.strictEqual(pagume2018Grid.system, 'ethiopian');
    assert.strictEqual(pagume2018Grid.year, 2018);
    assert.strictEqual(pagume2018Grid.month, 13);
    assert.strictEqual(pagume2018Grid.monthName, 'Pagume');
    assert.strictEqual(pagume2018Grid.daysInMonth, 5);
    assert.strictEqual(pagume2018Grid.isLeapYear, false);
    assert.strictEqual(formatMonthHeaderPrimary(pagume2018Grid), 'Pagume 2018 E.C.');
    assert.strictEqual(formatMonthHeaderSecondaryBadge(pagume2018Grid), 'Sep 2026');
    assert.strictEqual(pagume2018Grid.cells.length % 7, 0);
    assert.strictEqual(
      pagume2018Grid.cells.filter((c) => c.isCurrentMonth).length,
      5
    );

    // Leap Ethiopian year 2019 (2019 % 4 === 3) -> Pagume has 6 days
    const pagume2019Anchor = CalendarDate.fromEthiopian(2019, 13, 1);
    const pagume2019Grid = buildCalendarMonthGrid(pagume2019Anchor, 'ethiopian');
    assert.strictEqual(pagume2019Grid.year, 2019);
    assert.strictEqual(pagume2019Grid.month, 13);
    assert.strictEqual(pagume2019Grid.daysInMonth, 6);
    assert.strictEqual(pagume2019Grid.isLeapYear, true);
    assert.strictEqual(pagume2019Grid.endDate.toIsoString(), '2027-09-11');

    // Weekday alignment: Meskerem 1, 2019 (2026-09-11) is Friday (weekday = 5)
    const meskerem2019Anchor = CalendarDate.fromEthiopian(2019, 1, 1);
    assert.strictEqual(meskerem2019Anchor.toIsoString(), '2026-09-11');
    assert.strictEqual(meskerem2019Anchor.weekday, 5);
    const meskeremGrid = buildCalendarMonthGrid(meskerem2019Anchor, 'ethiopian');
    assert.strictEqual(meskeremGrid.daysInMonth, 30);
    // Mon..Thu (4 leading cells from Pagume 2..5, 2018)
    assert.strictEqual(meskeremGrid.cells[0].isCurrentMonth, false);
    assert.strictEqual(meskeremGrid.cells[0].systemMonth, 13);
    assert.strictEqual(meskeremGrid.cells[0].systemDay, 2);
    assert.strictEqual(meskeremGrid.cells[4].isCurrentMonth, true);
    assert.strictEqual(meskeremGrid.cells[4].systemMonth, 1);
    assert.strictEqual(meskeremGrid.cells[4].systemDay, 1);
    assert.strictEqual(meskeremGrid.cells[4].date.toIsoString(), '2026-09-11');

    // Month stepping across Nehase -> Pagume -> Meskerem and reverse
    const nehase2018 = CalendarDate.fromEthiopian(2018, 12, 15);
    const steppedToPagume = stepMonthAnchor(nehase2018, 'ethiopian', 1);
    assert.deepStrictEqual(
      getMonthCoordinatesForSystem(steppedToPagume, 'ethiopian'),
      { year: 2018, month: 13 }
    );
    const steppedToMeskerem = stepMonthAnchor(steppedToPagume, 'ethiopian', 1);
    assert.deepStrictEqual(
      getMonthCoordinatesForSystem(steppedToMeskerem, 'ethiopian'),
      { year: 2019, month: 1 }
    );
    const steppedBackToPagume = stepMonthAnchor(steppedToMeskerem, 'ethiopian', -1);
    assert.deepStrictEqual(
      getMonthCoordinatesForSystem(steppedBackToPagume, 'ethiopian'),
      { year: 2018, month: 13 }
    );
  });

  it('4. Clamps selected days safely on Month/Year jumps and resolves identical event data across calendar systems', () => {
    const gregOptions = buildMonthPickerOptions('gregorian', 2026);
    assert.strictEqual(gregOptions.length, 12);

    const ethOrdinaryOptions = buildMonthPickerOptions('ethiopian', 2018);
    assert.strictEqual(ethOrdinaryOptions.length, 13);
    assert.strictEqual(ethOrdinaryOptions[12].isPagume, true);
    assert.strictEqual(ethOrdinaryOptions[12].daysInMonth, 5);

    const ethLeapOptions = buildMonthPickerOptions('ethiopian', 2019);
    assert.strictEqual(ethLeapOptions[12].daysInMonth, 6);

    // Gregorian clamp: Jan 31 -> Feb 28 (2026) and Feb 29 (2028)
    const jan31 = new CalendarDate(2026, 1, 31);
    assert.strictEqual(
      resolveDateForMonthJump({
        currentSelectedDate: jan31,
        system: 'gregorian',
        targetYear: 2026,
        targetMonth: 2,
      }).toIsoString(),
      '2026-02-28'
    );
    assert.strictEqual(
      resolveDateForMonthJump({
        currentSelectedDate: jan31,
        system: 'gregorian',
        targetYear: 2028,
        targetMonth: 2,
      }).toIsoString(),
      '2028-02-29'
    );

    // Ethiopian clamp: Nehase 30 -> Pagume 5 (2018) and Pagume 6 (2019)
    const nehase30 = CalendarDate.fromEthiopian(2018, 12, 30);
    const jumpPagume2018 = resolveDateForMonthJump({
      currentSelectedDate: nehase30,
      system: 'ethiopian',
      targetYear: 2018,
      targetMonth: 13,
    });
    assert.strictEqual(jumpPagume2018.toEthiopian().day, 5);
    assert.strictEqual(jumpPagume2018.toIsoString(), '2026-09-10');

    const jumpPagume2019 = resolveDateForMonthJump({
      currentSelectedDate: nehase30,
      system: 'ethiopian',
      targetYear: 2019,
      targetMonth: 13,
    });
    assert.strictEqual(jumpPagume2019.toEthiopian().day, 6);
    assert.strictEqual(jumpPagume2019.toIsoString(), '2027-09-11');

    // Canonical CalendarDate equality preserves exact same events when switching systems
    const ethCell = buildCalendarMonthGrid(
      normalizeMonthAnchor(jumpPagume2018, 'ethiopian'),
      'ethiopian'
    ).cells.find((c) => c.isCurrentMonth && c.systemDay === 5)!;
    const sampleEvent = makeEvent({
      id: 'ev-new-year-eve',
      title: 'Enkutatash Prep',
      date: '2026-09-10',
    });
    assert.strictEqual(ethCell.date.toIsoString(), '2026-09-10');
    assert.strictEqual(
      filterCalendarEventsForDay([sampleEvent], ethCell.date, 'all').length,
      1
    );
  });

  it('5. Enforces Stage 3B source parity and canonical design-token compliance across Web and Flutter', () => {
    const repoRoot = path.resolve(process.cwd());
    const webCal = fs.readFileSync(
      path.join(repoRoot, 'src/components/DaywellCalendarModule.tsx'),
      'utf8'
    );
    const appTsx = fs.readFileSync(
      path.join(repoRoot, 'src/App.tsx'),
      'utf8'
    );
    const flutterCal = fs.readFileSync(
      path.join(repoRoot, 'flutter_app/lib/ui/screens/calendar_view.dart'),
      'utf8'
    );

    // Zero hardcoded hex colors in Web calendar module & zero Colors.*/Color(0x...) in Flutter CalendarView
    assert.strictEqual(/#[0-9a-fA-F]{3,8}\b/.test(webCal), false);
    assert.strictEqual(/\bColors\./.test(flutterCal), false);
    assert.strictEqual(/Color\(0x/i.test(flutterCal), false);

    // Both platforms expose Month/Week/Day/Agenda, Gregorian/Ethiopian switcher, Pagume info, and Month/Year Jump
    assert.match(webCal, /\['month', 'week', 'day', 'agenda'\]/);
    assert.match(webCal, /buildCalendarMonthGrid/);
    assert.match(webCal, /buildMonthPickerOptions/);
    assert.match(webCal, /resolveDateForMonthJump/);
    assert.match(webCal, /Pagume/);
    assert.match(appTsx, /<DaywellCalendarModule[\s\S]*layoutMode=/);

    assert.match(flutterCal, /value: 'week'/);
    assert.match(flutterCal, /CalendarSystem\.ethiopian/);
    assert.match(flutterCal, /_showMonthYearJumpDialog/);
    assert.match(flutterCal, /_buildWeekViewSection/);
    assert.match(flutterCal, /Pagume/);
  });
});
