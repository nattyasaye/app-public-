import {
  CalendarDate,
  CalendarSystem,
  DateRange,
  ETHIOPIAN_AMHARIC_MONTHS,
  ETHIOPIAN_ENGLISH_MONTHS,
  EthiopianDate,
  GREGORIAN_FULL_MONTHS,
  GREGORIAN_SHORT_MONTHS,
} from './date';
import {
  DAYWELL_CALENDAR_DEFAULT_CATEGORY,
  SharedCalendarEvent,
} from './calendarContracts';

export const AGENDA_HORIZON_DAYS = 30;

export interface CalendarCategoryOption {
  key: string;
  label: string;
}

export const STANDARD_CALENDAR_CATEGORIES: readonly CalendarCategoryOption[] = [
  { key: 'personal', label: 'Personal' },
  { key: 'work', label: 'Work' },
  { key: 'finance', label: 'Finance' },
  { key: 'health', label: 'Health' },
  { key: 'family', label: 'Family' },
];

const STANDARD_CATEGORY_LABELS = new Map<string, string>(
  STANDARD_CALENDAR_CATEGORIES.map((c) => [c.key, c.label])
);

export function normalizeCalendarCategoryKey(
  category?: string | null
): string {
  const trimmed = (category ?? '').trim().toLowerCase();
  return trimmed.length > 0 ? trimmed : DAYWELL_CALENDAR_DEFAULT_CATEGORY;
}

export function formatCalendarCategoryLabel(
  category?: string | null
): string {
  const key = normalizeCalendarCategoryKey(category);
  const standard = STANDARD_CATEGORY_LABELS.get(key);
  if (standard) return standard;
  if (key === 'general') return 'General';
  if (key === 'holiday') return 'Holiday';
  const words = key.replace(/[_-]+/g, ' ').trim();
  if (!words) return 'Personal';
  return words.charAt(0).toUpperCase() + words.slice(1);
}

export function matchesCalendarCategoryFilter(
  eventCategory: string | null | undefined,
  filter: string
): boolean {
  const normalizedFilter = (filter ?? '').trim().toLowerCase();
  if (!normalizedFilter || normalizedFilter === 'all') {
    return true;
  }
  return normalizeCalendarCategoryKey(eventCategory) === normalizedFilter;
}

export function buildCalendarCategoryFilterOptions(
  events: readonly SharedCalendarEvent[]
): CalendarCategoryOption[] {
  const seen = new Set<string>();
  const options: CalendarCategoryOption[] = [];

  for (const standard of STANDARD_CALENDAR_CATEGORIES) {
    seen.add(standard.key);
    options.push(standard);
  }

  for (const ev of events) {
    const key = normalizeCalendarCategoryKey(ev.category);
    if (!seen.has(key)) {
      seen.add(key);
      options.push({
        key,
        label: formatCalendarCategoryLabel(ev.category),
      });
    }
  }

  return options;
}

export function getCalendarEventDateRange(
  event: Pick<SharedCalendarEvent, 'date' | 'endDate'>
): DateRange | null {
  const start = CalendarDate.tryParse(event.date);
  if (!start) return null;
  const end = event.endDate ? CalendarDate.tryParse(event.endDate) : null;
  if (end && !end.isBefore(start)) {
    return new DateRange(start, end);
  }
  return new DateRange(start, start);
}

export function calendarEventOccursOnDate(
  event: Pick<SharedCalendarEvent, 'date' | 'endDate'>,
  day: CalendarDate
): boolean {
  const range = getCalendarEventDateRange(event);
  if (!range) return event.date === day.toIsoString();
  return range.contains(day);
}

export function formatShortDateSpan(
  start: CalendarDate,
  end: CalendarDate
): string {
  if (start.isSameDay(end)) {
    return `${start.gregorianShortMonthName} ${start.day}`;
  }
  if (start.year !== end.year) {
    return `${start.gregorianShortMonthName} ${start.day}, ${start.year} – ${end.gregorianShortMonthName} ${end.day}, ${end.year}`;
  }
  if (start.month === end.month) {
    return `${start.gregorianShortMonthName} ${start.day} – ${end.day}`;
  }
  return `${start.gregorianShortMonthName} ${start.day} – ${end.gregorianShortMonthName} ${end.day}`;
}

export type MultiDayEventPosition = 'single' | 'start' | 'middle' | 'end';

export interface MultiDayEventDescription {
  isMultiDay: boolean;
  spanDays: number;
  startDate: CalendarDate | null;
  endDate: CalendarDate | null;
  dateSpanLabel: string;
  dayIndex?: number;
  position: MultiDayEventPosition;
  dayProgressLabel?: string;
  contextTimeLabel: string;
}

export function describeMultiDayEvent(
  event: Pick<
    SharedCalendarEvent,
    'date' | 'endDate' | 'isAllDay' | 'startTime' | 'endTime'
  >,
  targetDate?: CalendarDate
): MultiDayEventDescription {
  const range = getCalendarEventDateRange(event);
  const startDate = range?.start ?? null;
  const endDate = range?.end ?? startDate;
  const spanDays = range ? range.lengthInDays : 1;
  const isMultiDay = spanDays > 1 && startDate !== null && endDate !== null;
  const dateSpanLabel =
    startDate && endDate ? formatShortDateSpan(startDate, endDate) : event.date;

  const baseTimeLabel = event.isAllDay
    ? 'All Day'
    : event.startTime
    ? `${event.startTime}${event.endTime ? ` – ${event.endTime}` : ''}`
    : 'All Day';

  if (!isMultiDay || !startDate || !endDate) {
    return {
      isMultiDay: false,
      spanDays: 1,
      startDate,
      endDate,
      dateSpanLabel,
      position: 'single',
      contextTimeLabel: baseTimeLabel,
    };
  }

  let dayIndex: number | undefined;
  let position: MultiDayEventPosition = 'start';
  if (targetDate && range && range.contains(targetDate)) {
    dayIndex = targetDate.differenceInDays(startDate) + 1;
    if (dayIndex === 1) {
      position = 'start';
    } else if (dayIndex === spanDays) {
      position = 'end';
    } else {
      position = 'middle';
    }
  }

  const dayProgressLabel =
    dayIndex !== undefined ? `Day ${dayIndex} of ${spanDays}` : undefined;

  let contextTimeLabel: string;
  if (event.isAllDay) {
    contextTimeLabel =
      position === 'middle' ? 'All Day · Continues' : 'All Day';
  } else if (dayIndex === undefined) {
    contextTimeLabel = baseTimeLabel;
  } else if (position === 'start') {
    contextTimeLabel = event.startTime ? `Starts ${event.startTime}` : 'Starts today';
  } else if (position === 'middle') {
    contextTimeLabel = 'Continues all day';
  } else {
    contextTimeLabel = event.endTime ? `Ends ${event.endTime}` : 'Ends today';
  }

  return {
    isMultiDay: true,
    spanDays,
    startDate,
    endDate,
    dateSpanLabel,
    dayIndex,
    position,
    dayProgressLabel,
    contextTimeLabel,
  };
}

export function calendarEventMatchesSearchQuery(
  event: Pick<SharedCalendarEvent, 'title' | 'notes' | 'location'>,
  searchQuery: string
): boolean {
  const q = searchQuery.trim().toLowerCase();
  if (!q) return true;
  return (
    event.title.toLowerCase().includes(q) ||
    (event.notes ? event.notes.toLowerCase().includes(q) : false) ||
    (event.location ? event.location.toLowerCase().includes(q) : false)
  );
}

export function filterCalendarEventsForDay(
  events: readonly SharedCalendarEvent[],
  day: CalendarDate,
  categoryFilter: string,
  searchQuery: string = ''
): SharedCalendarEvent[] {
  return events
    .filter(
      (ev) =>
        calendarEventOccursOnDate(ev, day) &&
        matchesCalendarCategoryFilter(ev.category, categoryFilter) &&
        calendarEventMatchesSearchQuery(ev, searchQuery)
    )
    .sort((a, b) => {
      if (a.isAllDay && !b.isAllDay) return -1;
      if (!a.isAllDay && b.isAllDay) return 1;
      return (a.startTime || '00:00').localeCompare(b.startTime || '00:00');
    });
}

export interface MonthCellEventIndicators {
  events: SharedCalendarEvent[];
  hasEvents: boolean;
  hasSingleDayEvents: boolean;
  hasMultiDayEvents: boolean;
  multiDayContinuesFromPrev: boolean;
  multiDayContinuesToNext: boolean;
}

export function filterCalendarEventsForMonthCell(
  events: readonly SharedCalendarEvent[],
  day: CalendarDate,
  categoryFilter: string
): MonthCellEventIndicators {
  const matching = events.filter(
    (ev) =>
      calendarEventOccursOnDate(ev, day) &&
      matchesCalendarCategoryFilter(ev.category, categoryFilter)
  );
  let hasSingleDayEvents = false;
  let hasMultiDayEvents = false;
  let multiDayContinuesFromPrev = false;
  let multiDayContinuesToNext = false;

  for (const ev of matching) {
    const range = getCalendarEventDateRange(ev);
    if (range && range.lengthInDays > 1) {
      hasMultiDayEvents = true;
      if (range.start.isBefore(day)) {
        multiDayContinuesFromPrev = true;
      }
      if (range.end.isAfter(day)) {
        multiDayContinuesToNext = true;
      }
    } else {
      hasSingleDayEvents = true;
    }
  }

  return {
    events: matching,
    hasEvents: matching.length > 0,
    hasSingleDayEvents,
    hasMultiDayEvents,
    multiDayContinuesFromPrev,
    multiDayContinuesToNext,
  };
}

export function buildAgendaWindowRange(
  anchorDate: CalendarDate,
  horizonDays: number = AGENDA_HORIZON_DAYS
): DateRange {
  return new DateRange(anchorDate, anchorDate.addDays(horizonDays));
}

export interface AgendaEventEntry {
  event: SharedCalendarEvent;
  effectiveSortDate: string;
  continuesFromBeforeWindow: boolean;
}

export interface AgendaEventFilterResult {
  inRange: AgendaEventEntry[];
  earlierCount: number;
  laterCount: number;
  latestEarlierDate: CalendarDate | null;
  earliestLaterDate: CalendarDate | null;
}

export function filterCalendarEventsForAgenda(params: {
  events: readonly SharedCalendarEvent[];
  range: DateRange;
  categoryFilter: string;
  searchQuery?: string;
}): AgendaEventFilterResult {
  const { events, range, categoryFilter, searchQuery = '' } = params;
  const inRange: AgendaEventEntry[] = [];
  let earlierCount = 0;
  let laterCount = 0;
  let latestEarlierDate: CalendarDate | null = null;
  let earliestLaterDate: CalendarDate | null = null;

  for (const ev of events) {
    if (!matchesCalendarCategoryFilter(ev.category, categoryFilter)) continue;
    if (!calendarEventMatchesSearchQuery(ev, searchQuery)) continue;

    const evRange = getCalendarEventDateRange(ev);
    if (!evRange) continue;

    if (evRange.overlaps(range)) {
      const continuesFromBeforeWindow = evRange.start.isBefore(range.start);
      const effectiveDate = continuesFromBeforeWindow
        ? range.start
        : evRange.start;
      inRange.push({
        event: ev,
        effectiveSortDate: effectiveDate.toIsoString(),
        continuesFromBeforeWindow,
      });
    } else if (evRange.end.isBefore(range.start)) {
      earlierCount += 1;
      if (latestEarlierDate === null || evRange.start.isAfter(latestEarlierDate)) {
        latestEarlierDate = evRange.start;
      }
    } else if (evRange.start.isAfter(range.end)) {
      laterCount += 1;
      if (earliestLaterDate === null || evRange.start.isBefore(earliestLaterDate)) {
        earliestLaterDate = evRange.start;
      }
    }
  }

  inRange.sort((a, b) => {
    const dateCmp = a.effectiveSortDate.localeCompare(b.effectiveSortDate);
    if (dateCmp !== 0) return dateCmp;
    const aTime = a.event.isAllDay ? '00:00' : a.event.startTime || '00:00';
    const bTime = b.event.isAllDay ? '00:00' : b.event.startTime || '00:00';
    return aTime.localeCompare(bTime);
  });

  return {
    inRange,
    earlierCount,
    laterCount,
    latestEarlierDate,
    earliestLaterDate,
  };
}

export const DEFAULT_DASHBOARD_CALENDAR_LIMIT = 3;

export interface DashboardTodayScheduleSummary {
  totalStoredCount: number;
  todayEvents: SharedCalendarEvent[];
  visibleEvents: SharedCalendarEvent[];
  remainingTodayCount: number;
}

export function buildDashboardTodayScheduleSummary(
  events: readonly SharedCalendarEvent[],
  today: CalendarDate = CalendarDate.today(),
  limit: number = DEFAULT_DASHBOARD_CALENDAR_LIMIT
): DashboardTodayScheduleSummary {
  const safeLimit = Math.max(0, limit);
  const todayEvents = filterCalendarEventsForDay(events, today, 'all');
  const visibleEvents = todayEvents.slice(0, safeLimit);
  return {
    totalStoredCount: events.length,
    todayEvents,
    visibleEvents,
    remainingTodayCount: Math.max(0, todayEvents.length - visibleEvents.length),
  };
}

export function formatCalendarTime12Hour(timeStr?: string): string | null {
  if (!timeStr) return null;
  const trimmed = timeStr.trim();
  const match = /^([01]\d|2[0-3]):([0-5]\d)$/.exec(trimmed);
  if (!match) return null;
  const hour24 = Number(match[1]);
  const minute = Number(match[2]);
  const period = hour24 >= 12 ? 'PM' : 'AM';
  const hour12 = hour24 % 12 === 0 ? 12 : hour24 % 12;
  return `${hour12}:${String(minute).padStart(2, '0')} ${period}`;
}

export interface CalendarMonthCell {
  date: CalendarDate;
  ethiopian: EthiopianDate;
  isCurrentMonth: boolean;
  systemYear: number;
  systemMonth: number;
  systemDay: number;
  secondaryDay: number;
  secondaryShortMonth: string;
}

export interface CalendarMonthGrid {
  system: CalendarSystem;
  year: number;
  month: number;
  startDate: CalendarDate;
  endDate: CalendarDate;
  daysInMonth: number;
  isLeapYear: boolean;
  monthName: string;
  amharicMonthName: string;
  cells: CalendarMonthCell[];
}

export interface CalendarMonthOption {
  month: number;
  name: string;
  shortName: string;
  amharicName?: string;
  daysInMonth: number;
  isPagume: boolean;
}

export interface DayEventSplit {
  allDayEvents: SharedCalendarEvent[];
  timedEvents: SharedCalendarEvent[];
}

export function getMonthCoordinatesForSystem(
  date: CalendarDate,
  system: CalendarSystem
): { year: number; month: number } {
  if (system === 'ethiopian') {
    const eth = date.toEthiopian();
    return { year: eth.year, month: eth.month };
  }
  return { year: date.year, month: date.month };
}

export function normalizeMonthAnchor(
  date: CalendarDate,
  system: CalendarSystem
): CalendarDate {
  return system === 'ethiopian'
    ? date.startOfEthiopianMonth
    : date.startOfGregorianMonth;
}

export function stepMonthAnchor(
  anchor: CalendarDate,
  system: CalendarSystem,
  deltaMonths: number
): CalendarDate {
  let cursor = normalizeMonthAnchor(anchor, system);
  const steps = Math.abs(deltaMonths);
  for (let i = 0; i < steps; i++) {
    cursor =
      deltaMonths < 0
        ? system === 'ethiopian'
          ? cursor.previousEthiopianMonth()
          : cursor.previousGregorianMonth()
        : system === 'ethiopian'
        ? cursor.nextEthiopianMonth()
        : cursor.nextGregorianMonth();
    cursor = normalizeMonthAnchor(cursor, system);
  }
  return cursor;
}

export function resolveDateForMonthJump(params: {
  currentSelectedDate: CalendarDate;
  system: CalendarSystem;
  targetYear: number;
  targetMonth: number;
}): CalendarDate {
  const { currentSelectedDate, system, targetYear, targetMonth } = params;
  const maxMonth = system === 'ethiopian' ? 13 : 12;
  const clampedMonth = Math.min(Math.max(1, targetMonth), maxMonth);
  const maxDays = CalendarDate.daysInMonthFor(system, targetYear, clampedMonth);
  const currentDayInSystem =
    system === 'ethiopian'
      ? currentSelectedDate.toEthiopian().day
      : currentSelectedDate.day;
  const clampedDay = Math.min(Math.max(1, currentDayInSystem), maxDays);

  return system === 'ethiopian'
    ? CalendarDate.fromEthiopian(targetYear, clampedMonth, clampedDay)
    : new CalendarDate(targetYear, clampedMonth, clampedDay);
}

export function buildMonthPickerOptions(
  system: CalendarSystem,
  year: number
): CalendarMonthOption[] {
  if (system === 'ethiopian') {
    return Array.from({ length: 13 }, (_, idx) => {
      const month = idx + 1;
      const name = ETHIOPIAN_ENGLISH_MONTHS[idx];
      return {
        month,
        name,
        shortName: name.slice(0, 3),
        amharicName: ETHIOPIAN_AMHARIC_MONTHS[idx],
        daysInMonth: CalendarDate.daysInMonthFor('ethiopian', year, month),
        isPagume: month === 13,
      };
    });
  }
  return Array.from({ length: 12 }, (_, idx) => {
    const month = idx + 1;
    return {
      month,
      name: GREGORIAN_FULL_MONTHS[idx],
      shortName: GREGORIAN_SHORT_MONTHS[idx],
      daysInMonth: CalendarDate.daysInMonthFor('gregorian', year, month),
      isPagume: false,
    };
  });
}

export function buildCalendarMonthGrid(
  anchorDate: CalendarDate,
  system: CalendarSystem
): CalendarMonthGrid {
  const { year, month } = getMonthCoordinatesForSystem(anchorDate, system);
  const monthDates = CalendarDate.monthDaysGrid(system, year, month);
  const startDate = monthDates[0];
  const endDate = monthDates[monthDates.length - 1];
  const leadingCount = startDate.weekday - 1;
  const rawDates: Array<{ date: CalendarDate; isCurrentMonth: boolean }> = [];

  for (let i = leadingCount; i > 0; i--) {
    rawDates.push({
      date: startDate.subtractDays(i),
      isCurrentMonth: false,
    });
  }
  for (const d of monthDates) {
    rawDates.push({ date: d, isCurrentMonth: true });
  }
  const trailingCount = (7 - (rawDates.length % 7)) % 7;
  for (let i = 1; i <= trailingCount; i++) {
    rawDates.push({
      date: endDate.addDays(i),
      isCurrentMonth: false,
    });
  }

  const cells: CalendarMonthCell[] = rawDates.map(({ date, isCurrentMonth }) => {
    const eth = date.toEthiopian();
    if (system === 'ethiopian') {
      return {
        date,
        ethiopian: eth,
        isCurrentMonth,
        systemYear: eth.year,
        systemMonth: eth.month,
        systemDay: eth.day,
        secondaryDay: date.day,
        secondaryShortMonth: date.gregorianShortMonthName,
      };
    }
    return {
      date,
      ethiopian: eth,
      isCurrentMonth,
      systemYear: date.year,
      systemMonth: date.month,
      systemDay: date.day,
      secondaryDay: eth.day,
      secondaryShortMonth: eth.englishMonthName.slice(0, 3),
    };
  });

  const isEthiopian = system === 'ethiopian';
  return {
    system,
    year,
    month,
    startDate,
    endDate,
    daysInMonth: monthDates.length,
    isLeapYear: CalendarDate.isLeapYearFor(system, year),
    monthName: isEthiopian
      ? ETHIOPIAN_ENGLISH_MONTHS[month - 1]
      : GREGORIAN_FULL_MONTHS[month - 1],
    amharicMonthName: isEthiopian
      ? ETHIOPIAN_AMHARIC_MONTHS[month - 1]
      : startDate.toEthiopian().amharicMonthName,
    cells,
  };
}

export function formatMonthHeaderPrimary(grid: CalendarMonthGrid): string {
  return grid.system === 'ethiopian'
    ? `${grid.monthName} ${grid.year} E.C.`
    : `${grid.monthName} ${grid.year}`;
}

export function formatMonthHeaderSecondaryBadge(
  grid: CalendarMonthGrid
): string {
  if (grid.system === 'ethiopian') {
    const startG = grid.startDate;
    const endG = grid.endDate;
    if (startG.year === endG.year && startG.month === endG.month) {
      return `${startG.gregorianShortMonthName} ${startG.year}`;
    }
    if (startG.year === endG.year) {
      return `${startG.gregorianShortMonthName} – ${endG.gregorianShortMonthName} ${startG.year}`;
    }
    return `${startG.gregorianShortMonthName} ${startG.year} – ${endG.gregorianShortMonthName} ${endG.year}`;
  }
  const startEth = grid.startDate.toEthiopian();
  const endEth = grid.endDate.toEthiopian();
  if (startEth.year === endEth.year && startEth.month === endEth.month) {
    return `${startEth.amharicMonthName} ${startEth.year} ዓ.ም`;
  }
  if (startEth.year === endEth.year) {
    return `${startEth.amharicMonthName} – ${endEth.amharicMonthName} ${startEth.year} ዓ.ም`;
  }
  return `${startEth.amharicMonthName} ${startEth.year} – ${endEth.amharicMonthName} ${endEth.year} ዓ.ም`;
}

export function formatShortDateSpanForSystem(
  start: CalendarDate,
  end: CalendarDate,
  system: CalendarSystem
): string {
  if (system === 'gregorian') {
    return formatShortDateSpan(start, end);
  }
  const startEth = start.toEthiopian();
  const endEth = end.toEthiopian();
  if (start.isSameDay(end)) {
    return `${startEth.englishMonthName} ${startEth.day}`;
  }
  if (startEth.year !== endEth.year) {
    return `${startEth.englishMonthName} ${startEth.day}, ${startEth.year} – ${endEth.englishMonthName} ${endEth.day}, ${endEth.year}`;
  }
  if (startEth.month === endEth.month) {
    return `${startEth.englishMonthName} ${startEth.day} – ${endEth.day}`;
  }
  return `${startEth.englishMonthName} ${startEth.day} – ${endEth.englishMonthName} ${endEth.day}`;
}

export function buildWeekDates(anchorDate: CalendarDate): CalendarDate[] {
  const monday = anchorDate.subtractDays(anchorDate.weekday - 1);
  return Array.from({ length: 7 }, (_, i) => monday.addDays(i));
}

export function stepWeekDate(date: CalendarDate, deltaWeeks: number): CalendarDate {
  return date.addDays(deltaWeeks * 7);
}

export function groupEventsForDaySplit(
  events: readonly SharedCalendarEvent[],
  day: CalendarDate,
  categoryFilter: string,
  searchQuery: string = ''
): DayEventSplit {
  const filtered = filterCalendarEventsForDay(
    events,
    day,
    categoryFilter,
    searchQuery
  );
  const allDayEvents: SharedCalendarEvent[] = [];
  const timedEvents: SharedCalendarEvent[] = [];
  for (const ev of filtered) {
    if (ev.isAllDay || !ev.startTime || !ev.startTime.trim()) {
      allDayEvents.push(ev);
    } else {
      timedEvents.push(ev);
    }
  }
  return { allDayEvents, timedEvents };
}

